"""v2: split a watercolour into 7 days of animated brush strokes.

How a painter works, and how we mimic it:
  1. Broad washes first (low-frequency density), light to dark, top to bottom.
  2. Then details and accents (high-frequency density), light to dark.
Each pass is cut into stroke-sized superpixels oriented along the forms.
Strokes are then distributed over 7 days so that every day adds the same
amount of *visible* change (CIE Lab ΔE), which keeps the reveal gradual.

Per day we output, ready for the app:
  layer_<k>.png  transmittance (white = no paint), multiply over paper
  time_<k>.png   reveal-time map, 0 (black) = painted first, 255 = last;
                 the app's shader shows a pixel once progress > time
plus previews: stage_<k>.jpg, week.gif, sheet.jpg and stats.json.

Usage:
  python stroke_layers.py <image.jpg> <out_dir> [--sunday-weight 1.0]
  python stroke_layers.py --batch <downloads_dir> <out_dir>
"""

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage
from skimage.color import rgb2lab
from skimage.filters import gaussian, sobel_h, sobel_v
from skimage.segmentation import slic

from painting_layers import APP_PAPER, estimate_paper, save_rgb, to_density, to_image

DAYS = 7
WASH_GLAZES = 12
DAY_NAMES = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]


def stroke_orientations(lum, segments, sigma=3):
    """Angle along the forms (perpendicular to the luminance gradient) per segment."""
    gx, gy = sobel_v(lum), sobel_h(lum)
    jxx, jxy, jyy = (gaussian(a, sigma) for a in (gx * gx, gx * gy, gy * gy))
    n = segments.max() + 1
    sxx, sxy, syy = (np.bincount(segments.ravel(), a.ravel(), n) for a in (jxx, jxy, jyy))
    theta = 0.5 * np.arctan2(2 * sxy, sxx - syy) + np.pi / 2
    coherence = np.sqrt((sxx - syy) ** 2 + 4 * sxy ** 2) / (sxx + syy + 1e-9)
    return np.where(coherence > 0.25, theta, 0.0)  # flat areas: horizontal sweep


def build_strokes(D, seg, theta, pass_name, min_mass=0.0):
    h, w = D.shape[:2]
    n = seg.max() + 1
    flat = seg.ravel()
    area = np.bincount(flat, minlength=n)
    mass = np.bincount(flat, D.sum(2).ravel(), n)
    ys = np.bincount(flat, np.repeat(np.arange(h), w), n) / np.maximum(area, 1) / h
    strokes = []
    for i in range(n):
        if area[i] == 0 or mass[i] <= min_mass * area[i]:
            continue
        strokes.append({"pass": pass_name, "seg": i, "area": int(area[i]), "dark": float(mass[i] / area[i]),
                        "y": float(ys[i]), "theta": float(theta[i])})
    return strokes


def glaze_bands(wash, count):
    """Split the wash into light-to-dark glazes: band k holds the density between
    two thresholds, so each band's edge follows a contour of the blurred wash."""
    d = wash.mean(axis=2)
    painted = d[d > 0.01]
    thresholds = np.concatenate([[0.0], np.quantile(painted, np.linspace(0, 1, count + 1)[1:])]) if painted.size else np.linspace(0, 1, count + 1)
    thresholds[-1] = d.max() + 1e-6
    safe_d = np.where(d > 1e-6, d, 1.0)
    return [wash * ((np.clip(d, lo, hi) - lo) / safe_d)[..., None] for lo, hi in zip(thresholds[:-1], thresholds[1:])]


def order_strokes(wash, detail):
    # Glaze by glaze; within a glaze, sweep top to bottom like a wash on a tilted board.
    wash = sorted(wash, key=lambda s: (int(s["pass"][4:]), s["y"]))
    detail = sorted(detail, key=lambda s: s["dark"])
    return wash + detail


def simulate_change(strokes, comps, segs, paper):
    """Visible change (sum of ΔE over pixels) each stroke adds, in painting order."""
    h, w = segs["detail"].shape
    canvas = np.zeros((h, w, 3), dtype=np.float32)
    lab_now = rgb2lab(to_image(canvas, paper))
    by_array = {}
    objects = {name: by_array.setdefault(id(seg), ndimage.find_objects(seg + 1)) for name, seg in segs.items()}
    for s in strokes:
        sl = objects[s["pass"]][s["seg"]]
        mask = segs[s["pass"]][sl] == s["seg"]
        canvas[sl][mask] += comps[s["pass"]][sl][mask]
        lab_new = rgb2lab(to_image(canvas[sl], paper))
        s["change"] = float(np.linalg.norm(lab_new - lab_now[sl], axis=2)[mask].sum())
        lab_now[sl] = lab_new
    return strokes


def assign_days(strokes, sunday_weight):
    weights = np.ones(DAYS)
    weights[-1] = sunday_weight
    bounds = np.cumsum(weights) / weights.sum()
    change = np.array([s["change"] for s in strokes])
    mid = (np.cumsum(change) - change / 2) / change.sum()
    for s, m in zip(strokes, mid):
        s["day"] = int(np.searchsorted(bounds, m, side="right").clip(0, DAYS - 1))
    return strokes


def smooth_noise(shape, sigma, seed):
    n = gaussian(np.random.default_rng(seed).standard_normal(shape), sigma)
    return n / (np.abs(n).max() + 1e-9)


def day_layers_and_times(strokes, comps, segs, feather_px, wobble=0.8):
    h, w = segs["detail"].shape
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    layers, times = [], []
    for day in range(DAYS):
        D_day = np.zeros((h, w, 3), dtype=np.float32)
        # Low-frequency noise makes day boundaries wander like a hand-painted edge.
        warp = 1 + wobble * smooth_noise((h, w), sigma=w / 60, seed=day)
        for name, seg in segs.items():
            in_day = np.zeros(seg.max() + 1, dtype=bool)
            for s in strokes:
                if s["day"] == day and s["pass"] == name:
                    in_day[s["seg"]] = True
            if not in_day.any():
                continue
            soft = gaussian(in_day[seg].astype(np.float32), feather_px) * warp
            D_day += comps[name] * np.clip(soft, 0, None)[..., None]
        layers.append(D_day)

        # Reveal times: strokes start in painting order, each sweeps along its angle.
        day_strokes = [s for s in strokes if s["day"] == day]
        t = np.full((h, w), np.nan, dtype=np.float32)
        total = sum(s["area"] for s in day_strokes) or 1
        done = 0
        for s in day_strokes:
            mask = (segs[s["pass"]] == s["seg"]) & np.isnan(t)  # a pixel starts with its first stroke
            start = 0.85 * done / total
            done += s["area"]
            if not mask.any():
                continue
            proj = xx[mask] * np.cos(s["theta"]) + yy[mask] * np.sin(s["theta"])
            span = proj.max() - proj.min()
            t[mask] = start + 0.15 * ((proj - proj.min()) / span if span > 0 else 0)
        # Pixels painted only through feathering take the time of the nearest stroke.
        holes = np.isnan(t)
        if holes.all():
            t[:] = 0
        elif holes.any():
            idx = ndimage.distance_transform_edt(holes, return_distances=False, return_indices=True)
            t = t[tuple(idx)]
        times.append(t)
    # Feathering and wobble leak density across segments; renormalise so days sum to D exactly.
    total = sum(layers)
    full = sum(comps.values())
    scale = np.where(total > 1e-6, full / np.maximum(total, 1e-6), 0)
    layers = [L * scale for L in layers]
    # Anything no day picked up (fully wobbled away) goes to the last day.
    layers[-1] = layers[-1] + np.maximum(full - sum(layers), 0)
    return layers, times


def orientation_field(lum, sigma):
    """Per-pixel stroke direction along the forms (structure tensor)."""
    gx, gy = sobel_v(lum), sobel_h(lum)
    jxx, jxy, jyy = (gaussian(a, sigma) for a in (gx * gx, gx * gy, gy * gy))
    return 0.5 * np.arctan2(2 * jxy, jxx - jyy) + np.pi / 2


def brush_time_map(mass, theta, order_hint, brush_w, stroke_len, seed):
    """Curved brush strokes (in the spirit of Hertzmann's painterly rendering):
    seeds are sampled where this day adds paint, each stroke follows the
    orientation field, and strokes are scheduled in painting order (order_hint).
    Returns per-pixel reveal time in [0, 1], paced so paint arrives evenly."""
    h, w = mass.shape
    rng = np.random.default_rng(seed)
    painted = mass > 1e-3
    if not painted.any():
        return np.zeros((h, w), dtype=np.float32)
    count = int(1.6 * painted.sum() / (brush_w * stroke_len)) + 1
    p = (mass * painted).ravel()
    picks = rng.choice(h * w, size=count, p=p / p.sum())
    seeds = np.column_stack(np.unravel_index(picks, (h, w))).astype(np.float32)
    seeds = seeds[np.argsort(order_hint[seeds[:, 0].astype(int), seeds[:, 1].astype(int)] + rng.uniform(0, 0.02, count))]

    segments_per_stroke = 8
    step = stroke_len / segments_per_stroke
    canvas = Image.new("I", (w, h), -1)
    draw = ImageDraw.Draw(canvas)
    # Draw the last stroke first so earlier strokes end up on top (first paint wins).
    for idx in range(len(seeds) - 1, -1, -1):
        y, x = seeds[idx]
        path = [(x, y)]
        direction = None
        for _ in range(segments_per_stroke):
            a = theta[int(np.clip(y, 0, h - 1)), int(np.clip(x, 0, w - 1))]
            d = np.array([np.cos(a), np.sin(a)])
            if direction is not None and d @ direction < 0:
                d = -d  # keep heading the same way along the line field
            direction = d
            x, y = x + step * d[0], y + step * d[1]
            if not (0 <= x < w and 0 <= y < h) or mass[int(y), int(x)] <= 1e-3:
                break
            path.append((x, y))
        if len(path) == 1:
            path.append((path[0][0] + 1, path[0][1]))
        for j in range(len(path) - 1):
            draw.line([path[j], path[j + 1]], fill=idx * segments_per_stroke + j, width=max(1, int(brush_w)))
        draw.ellipse([path[0][0] - brush_w / 2, path[0][1] - brush_w / 2, path[0][0] + brush_w / 2, path[0][1] + brush_w / 2],
                     fill=idx * segments_per_stroke)

    code = np.asarray(canvas, dtype=np.int64)
    covered = code >= 0
    stroke_idx, seg_idx = code // segments_per_stroke, code % segments_per_stroke
    t = np.where(covered, (stroke_idx + seg_idx / segments_per_stroke) / len(seeds), np.nan).astype(np.float32)
    if (~covered).any():
        idx = ndimage.distance_transform_edt(~covered, return_distances=False, return_indices=True)
        t = t[tuple(idx)]
    # Even pacing: remap time by the cumulative share of paint already laid down.
    order = np.argsort(t.ravel())
    cum = np.cumsum(mass.ravel()[order])
    paced = np.empty(h * w, dtype=np.float32)
    paced[order] = cum / cum[-1]
    return paced.reshape(h, w)


def stage_change(stages):
    labs = [rgb2lab(s) for s in stages]
    return [float(np.linalg.norm(labs[k + 1] - labs[k], axis=2).mean()) for k in range(len(stages) - 1)]


def render_week_gif(paper, layers, times, path, width=420, frames_per_day=12, hold=5):
    h, w = layers[0].shape[:2]
    size = (width, int(width * h / w))
    canvas = np.zeros_like(layers[0])
    edge = 0.04
    frames = []
    for D_day, t in zip(layers, times):
        for f in range(1, frames_per_day + 1):
            p = f / frames_per_day * (1 + edge)
            alpha = np.clip((p - t) / edge, 0, 1)[..., None]
            frames.append(Image.fromarray((to_image(canvas + D_day * alpha, paper) * 255).astype(np.uint8)).resize(size))
        canvas = canvas + D_day
        frames += [frames[-1]] * hold
    frames[0].save(path, save_all=True, append_images=frames[1:], duration=70, loop=0, optimize=True)


def font(size):
    try:
        return ImageFont.truetype("/System/Library/Fonts/Supplemental/Georgia.ttf", size)
    except OSError:
        return ImageFont.load_default()


def fit(arr, box_w, box_h):
    im = Image.fromarray((np.clip(arr, 0, 1) * 255).astype(np.uint8))
    im.thumbnail((box_w, box_h))
    cell = Image.new("RGB", (box_w, box_h), (246, 241, 231))
    cell.paste(im, ((box_w - im.width) // 2, (box_h - im.height) // 2))
    return cell


def strip(row, labels, path, box_w=220, box_h=170):
    sheet = Image.new("RGB", (len(row) * (box_w + 6) + 6, box_h + 34), (230, 224, 212))
    draw = ImageDraw.Draw(sheet)
    for j, (arr, text) in enumerate(zip(row, labels)):
        sheet.paste(fit(arr, box_w, box_h), (6 + j * (box_w + 6), 6))
        draw.text((10 + j * (box_w + 6), box_h + 12), text, fill=(31, 35, 64), font=font(14))
    sheet.save(path, quality=90)
    return sheet


def split(image_path, out_dir, sunday_weight=1.0):
    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    rgb = np.asarray(Image.open(image_path).convert("RGB"), dtype=np.float32) / 255.0
    h, w = rgb.shape[:2]
    # Always start from bare paper: if a painting has no paper left showing, its
    # lightest paint (a pale sky) must still be painted, not mistaken for paper.
    paper = np.maximum(estimate_paper(rgb), APP_PAPER)
    D = to_density(rgb, paper)
    lab = rgb2lab(rgb)

    wash = np.minimum(gaussian(D, sigma=w / 80, channel_axis=2), D)
    comps = {f"wash{k}": band for k, band in enumerate(glaze_bands(wash, WASH_GLAZES))}
    comps["detail"] = D - wash
    seg_w = slic(lab, n_segments=140, compactness=20, start_label=0, channel_axis=2)
    seg_d = slic(lab, n_segments=900, compactness=10, start_label=0, channel_axis=2)
    theta_w, theta_d = stroke_orientations(lab[..., 0] / 100, seg_w), stroke_orientations(lab[..., 0] / 100, seg_d)
    segs = {name: seg_w for name in comps if name.startswith("wash")}
    segs["detail"] = seg_d
    strokes_w = [s for name in segs if name.startswith("wash")
                 for s in build_strokes(comps[name], seg_w, theta_w, name, min_mass=1e-3)]
    strokes_d = build_strokes(comps["detail"], seg_d, theta_d, "detail")

    strokes = order_strokes(strokes_w, strokes_d)
    strokes = simulate_change(strokes, comps, segs, paper)
    strokes = assign_days(strokes, sunday_weight)
    layers, region_times = day_layers_and_times(strokes, comps, segs, feather_px=max(2.0, w / 150))

    # Replace region sweeps by curved brush strokes: wide brushes on wash days,
    # finer ones as the day's paint shifts to detail.
    theta = orientation_field(lab[..., 0] / 100, sigma=max(2.0, w / 120))
    times = []
    for day, (L, hint) in enumerate(zip(layers, region_times)):
        day_change = [s["change"] for s in strokes if s["day"] == day]
        detail_share = sum(s["change"] for s in strokes if s["day"] == day and s["pass"] == "detail") / (sum(day_change) or 1)
        brush = (w / 30) * (1 - detail_share) + (w / 130) * detail_share
        times.append(brush_time_map(L.sum(2), theta, hint, brush_w=brush, stroke_len=brush * 5, seed=day))

    T = []
    for k, (L, t) in enumerate(zip(layers, times), 1):
        save_rgb(np.exp(-L), out / f"layer_{k}.png")
        Image.fromarray((np.clip(t, 0, 1) * 255).astype(np.uint8)).save(out / f"time_{k}.png")
        T.append(np.asarray(Image.open(out / f"layer_{k}.png"), dtype=np.float32) / 255.0)

    stages = [np.ones_like(rgb) * paper]
    for t_img in T:
        stages.append(stages[-1] * t_img)
    for k, s in enumerate(stages[1:], 1):
        save_rgb(s, out / f"stage_{k}.jpg")
    missed = paper * np.prod([t_img for i, t_img in enumerate(T) if i != 5], axis=0)
    save_rgb(missed, out / "missed_saturday.jpg")

    changes = stage_change(stages)
    share = [round(100 * c / sum(changes), 1) for c in changes]
    psnr = round(float(10 * np.log10(1 / max(((stages[-1] - rgb) ** 2).mean(), 1e-12))), 1)
    stats = {"size": [w, h], "strokes": {"wash": len(strokes_w), "detail": len(strokes_d)},
             "strokes_per_day": [sum(1 for s in strokes if s["day"] == d) for d in range(DAYS)],
             "visible_change_share_pct": share, "rebuild_psnr_db": psnr,
             "evenness": round(min(share) / max(share), 2)}
    (out / "stats.json").write_text(json.dumps(stats, indent=2))

    strip(stages[1:] + [rgb, missed], [f"{d} · {s}%" for d, s in zip(DAY_NAMES, share)] + ["Original", "Sat missed"],
          out / "sheet.jpg")
    render_week_gif(paper, layers, times, out / "week.gif")
    print(f"{Path(image_path).parent.name}: change per day {share} evenness {stats['evenness']} psnr {psnr}")
    return stats, stages[1:], rgb


def batch(downloads_dir, out_dir):
    rows = []
    for src in sorted(Path(downloads_dir).glob("aic-*/source.jpg")):
        meta = json.loads((src.parent / "meta.json").read_text())
        stats, stages, rgb = split(src, Path(out_dir) / src.parent.name)
        rows.append((meta, stats, stages, rgb))
    box_w, box_h, label_h = 200, 150, 44
    sheet = Image.new("RGB", (8 * (box_w + 6) + 6, len(rows) * (box_h + label_h + 6) + 6), (230, 224, 212))
    draw = ImageDraw.Draw(sheet)
    for i, (meta, stats, stages, rgb) in enumerate(rows):
        y = 6 + i * (box_h + label_h + 6)
        for j, arr in enumerate(stages + [rgb]):
            sheet.paste(fit(arr, box_w, box_h), (6 + j * (box_w + 6), y))
            text = "Original" if j == DAYS else f"{DAY_NAMES[j]} {stats['visible_change_share_pct'][j]}%"
            draw.text((10 + j * (box_w + 6), y + box_h + 4), text, fill=(31, 35, 64), font=font(13))
        draw.text((10, y + box_h + 22), f"{meta['artist_title']}, {meta['title'][:48]} · evenness {stats['evenness']}",
                  fill=(110, 76, 54), font=font(13))
    sheet.save(Path(out_dir) / "overview.jpg", quality=88)


if __name__ == "__main__":
    args = sys.argv[1:]
    if len(args) == 3 and args[0] == "--batch":
        batch(args[1], args[2])
    elif len(args) in (2, 4):
        weight = float(args[3]) if len(args) == 4 and args[2] == "--sunday-weight" else 1.0
        split(args[0], args[1], weight)
    else:
        sys.exit(__doc__)
