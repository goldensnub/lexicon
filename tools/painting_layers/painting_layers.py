"""Split a public-domain watercolour into 7 paint layers and rebuild it.

Watercolour is transparent, so a painting behaves like paper x transmittance.
We convert the image to optical density (D = -ln(I / paper)), split D into
7 layers, and store each layer as its own transmittance image (white = no
paint). Any subset of layers rebuilds by multiplying them over paper, which is
exactly what the app does with BlendMode.multiply: a missed day just leaves
that layer out.

Two splitting methods are produced for comparison:
  glaze   - light-to-dark density bands. Day 1 is the palest wash over the
            whole picture, later days deepen only the darker passages.
  regions - colour regions (k-means), painted from lightest to darkest with
            feathered edges. Day 1 is e.g. the sky, day 7 the darkest accents.

Usage:
  python painting_layers.py fetch <aic_artwork_id> <out_dir>
  python painting_layers.py split <image.jpg> <out_dir>
"""

import json
import sys
import urllib.request
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

AIC_API = "https://api.artic.edu/api/v1/artworks/{id}?fields=id,title,artist_title,date_display,medium_display,image_id,is_public_domain,credit_line"
AIC_IIIF = "https://www.artic.edu/iiif/2/{image_id}/full/843,/0/default.jpg"
USER_AGENT = "Lexichroma-prototype (painting layer test)"
LAYERS = 7
APP_PAPER = np.array([0xF6, 0xF1, 0xE7], dtype=np.float32) / 255.0


def http_get(url):
    # AIC's image server rejects requests without its own AIC-User-Agent header.
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "AIC-User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=30) as res:
        return res.read()


def fetch(artwork_id, out_dir):
    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    meta = json.loads(http_get(AIC_API.format(id=artwork_id)))["data"]
    if not meta.get("is_public_domain"):
        sys.exit(f"Artwork {artwork_id} is not public domain, refusing.")
    (out / "meta.json").write_text(json.dumps(meta, indent=2, ensure_ascii=False))
    (out / "source.jpg").write_bytes(http_get(AIC_IIIF.format(image_id=meta["image_id"])))
    print(f"{meta['artist_title']}, {meta['title']} ({meta['date_display']}) -> {out / 'source.jpg'}")


# --- optics -----------------------------------------------------------------

def estimate_paper(rgb):
    """Paper colour = median of the lightest 2% of pixels."""
    lum = rgb.mean(axis=2)
    mask = lum >= np.quantile(lum, 0.98)
    return np.median(rgb[mask], axis=0)


def to_density(rgb, paper):
    t = np.clip(rgb / paper, 1e-3, 1.0)
    return -np.log(t)  # per channel, >= 0


def to_image(density, paper):
    return np.clip(paper * np.exp(-density), 0, 1)


def save_rgb(arr, path):
    Image.fromarray((np.clip(arr, 0, 1) * 255 + 0.5).astype(np.uint8)).save(path)


# --- splitting --------------------------------------------------------------

def split_glaze(D):
    """Density bands of equal pixel share, light to dark."""
    d = D.mean(axis=2)
    painted = d[d > 0.02]
    thresholds = np.concatenate([[0.0], np.quantile(painted, np.linspace(0, 1, LAYERS + 1)[1:])])
    thresholds[-1] = d.max() + 1e-6
    safe_d = np.where(d > 1e-6, d, 1.0)
    layers = []
    for k in range(LAYERS):
        lo, hi = thresholds[k], thresholds[k + 1]
        share = (np.clip(d, lo, hi) - lo) / safe_d
        layers.append(D * share[..., None])
    return layers


def kmeans(x, k, iters=25, seed=0):
    rng = np.random.default_rng(seed)
    centres = x[rng.choice(len(x), k, replace=False)]
    for _ in range(iters):
        labels = ((x[:, None, :] - centres[None]) ** 2).sum(-1).argmin(1)
        for j in range(k):
            if np.any(labels == j):
                centres[j] = x[labels == j].mean(0)
    return centres


def feather(mask, radius):
    img = Image.fromarray((mask * 255).astype(np.uint8))
    return np.asarray(img.filter(ImageFilter.GaussianBlur(radius)), dtype=np.float32) / 255.0


def split_regions(D):
    """Colour regions ordered light to dark, with feathered (soft-sum) masks."""
    h, w, _ = D.shape
    flat = D.reshape(-1, 3)
    sample = flat[np.random.default_rng(1).choice(len(flat), min(40000, len(flat)), replace=False)]
    centres = kmeans(sample, LAYERS)
    order = np.argsort(centres.mean(1))  # lightest (least dense) first
    labels = ((flat[:, None, :] - centres[order][None]) ** 2).sum(-1).argmin(1).reshape(h, w)
    soft = np.stack([feather((labels == k).astype(np.float32), radius=max(2, w // 220)) for k in range(LAYERS)])
    soft /= soft.sum(0, keepdims=True) + 1e-6  # partition of unity: layers still sum to D
    return [D * soft[k][..., None] for k in range(LAYERS)]


def split_balanced(D, clusters=18):
    """Like regions, but many small colour regions are grouped so each day adds
    a similar amount of paint (density mass) instead of front-loading."""
    h, w, _ = D.shape
    flat = D.reshape(-1, 3)
    sample = flat[np.random.default_rng(1).choice(len(flat), min(40000, len(flat)), replace=False)]
    centres = kmeans(sample, clusters)
    centres = centres[np.argsort(centres.mean(1))]
    labels = ((flat[:, None, :] - centres[None]) ** 2).sum(-1).argmin(1)
    mass = np.array([flat[labels == j].sum() for j in range(clusters)])
    cum = np.cumsum(mass) / mass.sum()
    group_of_cluster = np.minimum((cum - mass / mass.sum() / 2) * LAYERS, LAYERS - 1).astype(int)
    groups = group_of_cluster[labels].reshape(h, w)
    soft = np.stack([feather((groups == k).astype(np.float32), radius=max(2, w // 220)) for k in range(LAYERS)])
    soft /= soft.sum(0, keepdims=True) + 1e-6
    return [D * soft[k][..., None] for k in range(LAYERS)]


def find_pigments(D, count):
    """Pigment = a direction in density space (its colour), found by k-means on
    the normalised density of painted pixels, plus one neutral dark."""
    flat = D.reshape(-1, 3)
    strength = flat.sum(1)
    painted = flat[strength > 0.08]
    sample = painted[np.random.default_rng(2).choice(len(painted), min(40000, len(painted)), replace=False)]
    dirs = sample / np.linalg.norm(sample, axis=1, keepdims=True)
    centres = kmeans(dirs, count - 1, seed=3)
    centres /= np.linalg.norm(centres, axis=1, keepdims=True)
    neutral = np.ones((1, 3), dtype=np.float32) / np.sqrt(3)
    return np.vstack([centres, neutral]).astype(np.float32)


def unmix(D, pigments, iters=300):
    """Non-negative amounts of each pigment per pixel (projected gradient NNLS)."""
    flat = D.reshape(-1, 3)
    P = pigments  # (k, 3)
    A = np.full((len(flat), len(P)), 0.0, dtype=np.float32)
    step = 1.0 / np.linalg.norm(P @ P.T, 2)
    for _ in range(iters):
        grad = (A @ P - flat) @ P.T
        A = np.maximum(A - step * grad, 0)
    return A


def hue_name(rgb):
    r, g, b = rgb
    mx, mn = max(rgb), min(rgb)
    if mx - mn < 0.08:
        return "grey" if mx > 0.35 else "dark"
    h = 0.0
    if mx == r:
        h = ((g - b) / (mx - mn)) % 6
    elif mx == g:
        h = (b - r) / (mx - mn) + 2
    else:
        h = (r - g) / (mx - mn) + 4
    h *= 60
    for limit, name in ((15, "red"), (45, "orange"), (70, "ochre"), (160, "green"), (200, "teal"), (255, "blue"), (290, "violet"), (335, "rose"), (361, "red")):
        if h < limit:
            return name


def split_pigments(D):
    """One pigment per day, light pigments first. Whatever the 7 pigments
    can't explain is added to the last day as finishing touches."""
    h, w, _ = D.shape
    P = find_pigments(D, LAYERS)
    A = unmix(D, P)
    # Lighter pigments first: order by how dark a unit of pigment looks.
    darkness = 1 - np.exp(-P).mean(1)
    order = np.argsort(darkness)
    order = np.concatenate([order[order != LAYERS - 1], [LAYERS - 1]])  # neutral dark always last
    layers = [(A[:, k:k + 1] * P[k]).reshape(h, w, 3) for k in order]
    residual = np.maximum(D - sum(layers), 0)
    layers[-1] = layers[-1] + residual
    split_pigments.names = [hue_name(np.exp(-P[k] * 1.2)) for k in order]
    return layers


# --- output -----------------------------------------------------------------

def label(img, text):
    draw = ImageDraw.Draw(img)
    try:
        font = ImageFont.truetype("/System/Library/Fonts/Supplemental/Georgia.ttf", 16)
    except OSError:
        font = ImageFont.load_default()
    draw.rectangle([0, img.height - 26, img.width, img.height], fill=(246, 241, 231))
    draw.text((8, img.height - 22), text, fill=(31, 35, 64), font=font)
    return img


def contact_sheet(rows, path, thumb_w=300):
    thumbs = []
    for row in rows:
        thumbs.append([label(Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).resize(
            (thumb_w, int(thumb_w * a.shape[0] / a.shape[1]))), t) for t, a in row])
    th = thumbs[0][0].height
    cols = max(len(r) for r in thumbs)
    sheet = Image.new("RGB", (cols * (thumb_w + 8) + 8, len(thumbs) * (th + 8) + 8), (230, 224, 212))
    for i, row in enumerate(thumbs):
        for j, im in enumerate(row):
            sheet.paste(im, (8 + j * (thumb_w + 8), 8 + i * (th + 8)))
    sheet.save(path, quality=90)


def split(image_path, out_dir):
    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    rgb = np.asarray(Image.open(image_path).convert("RGB"), dtype=np.float32) / 255.0
    paper = estimate_paper(rgb)
    D = to_density(rgb, paper)
    print(f"size {rgb.shape[1]}x{rgb.shape[0]}, estimated paper rgb {np.round(paper * 255).astype(int)}")

    report = {}
    for name, splitter in (("glaze", split_glaze), ("regions", split_regions), ("balanced", split_balanced),
                           ("pigments", split_pigments)):
        layers = splitter(D)
        mdir = out / name
        mdir.mkdir(exist_ok=True)
        for k, Dk in enumerate(layers, 1):
            save_rgb(np.exp(-Dk), mdir / f"layer_{k}.png")  # transmittance, multiply-ready

        # Rebuild from the saved PNGs, like the app would.
        T = [np.asarray(Image.open(mdir / f"layer_{k}.png"), dtype=np.float32) / 255.0 for k in range(1, LAYERS + 1)]
        stages = [np.ones_like(rgb) * paper]
        for t in T:
            stages.append(stages[-1] * t)
        full = stages[-1]
        mse = float(((full - rgb) ** 2).mean())
        report[name] = round(10 * np.log10(1 / max(mse, 1e-12)), 1)

        missed = paper * np.prod([t for i, t in enumerate(T) if i != 5], axis=0)  # Saturday skipped
        on_app_paper = APP_PAPER * np.prod(T, axis=0)
        for k, s in enumerate(stages[1:], 1):
            save_rgb(s, mdir / f"stage_{k}.jpg")
        save_rgb(missed, mdir / "missed_saturday.jpg")
        save_rgb(on_app_paper, mdir / "on_lexichroma_paper.jpg")

        days = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        names = getattr(splitter, "names", None) or [f"layer {k + 1}" for k in range(LAYERS)]
        contact_sheet(
            [[(f"{days[k]} - stage {k + 1}", stages[k + 1]) for k in range(4)],
             [(f"{days[k]} - stage {k + 1}", stages[k + 1]) for k in range(4, 7)] + [("Original", rgb)],
             [(f"{days[k]} alone - {names[k]}", paper * T[k]) for k in range(4)],
             [(f"{days[k]} alone - {names[k]}", paper * T[k]) for k in range(4, 7)] + [("Saturday missed", missed)]],
            out / f"sheet_{name}.jpg")

    print("rebuild PSNR (dB, higher = closer to original):", report)


if __name__ == "__main__":
    if len(sys.argv) != 4 or sys.argv[1] not in ("fetch", "split"):
        sys.exit(__doc__)
    (fetch if sys.argv[1] == "fetch" else split)(sys.argv[2], sys.argv[3])
