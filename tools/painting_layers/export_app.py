"""Package weekly paintings as Flutter app assets.

For each AIC artwork id: fetch (public domain only), split into 7 days with
stroke_layers.py, then write compact app assets:

  <assets>/<slug>_layer_<k>.webp  transmittance, lossy WebP (q 92)
  <assets>/<slug>_time_<k>.webp   reveal-time map, lossless greyscale WebP
  <assets>/catalog.json           every painting's credit + paper colour

Files stay flat in one folder because pubspec asset folders aren't recursive.
The app picks the painting of a week by rotating through the catalog in order.

Usage:
  python export_app.py <assets_dir> <aic_id> [<aic_id> ...]
"""

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

from painting_layers import APP_PAPER, estimate_paper, fetch
from stroke_layers import DAYS, split

WORK = Path(__file__).parent / "downloads"
OUT = Path(__file__).parent / "out"


def export(aic_id, assets):
    src_dir = WORK / f"aic-{aic_id}"
    if not (src_dir / "source.jpg").exists():
        fetch(aic_id, src_dir)
    split_dir = OUT / f"aic-{aic_id}"
    stats, _, rgb = split(src_dir / "source.jpg", split_dir)
    meta = json.loads((src_dir / "meta.json").read_text())

    slug = f"aic-{aic_id}"
    for k in range(1, DAYS + 1):
        Image.open(split_dir / f"layer_{k}.png").convert("RGB").save(assets / f"{slug}_layer_{k}.webp", quality=92, method=6)
        Image.open(split_dir / f"time_{k}.png").convert("L").save(assets / f"{slug}_time_{k}.webp", lossless=True, method=6)

    paper = np.maximum(estimate_paper(rgb), APP_PAPER)
    w, h = stats["size"]
    return {
        "id": slug,
        "source": "aic",
        "sourceId": aic_id,
        "artist": meta.get("artist_title") or "Unknown artist",
        "title": meta["title"],
        "date": meta.get("date_display") or "",
        "medium": meta.get("medium_display") or "",
        "credit": f"Art Institute of Chicago · {meta.get('credit_line') or 'Public domain'}",
        "width": w,
        "height": h,
        "paper": "#" + "".join(f"{round(c * 255):02X}" for c in paper),
        "dayShare": stats["visible_change_share_pct"],
    }


def main(assets_dir, ids):
    assets = Path(assets_dir)
    assets.mkdir(parents=True, exist_ok=True)
    catalog = [export(int(i), assets) for i in ids]
    (assets / "catalog.json").write_text(json.dumps({"paintings": catalog}, indent=2, ensure_ascii=False))
    total = sum(f.stat().st_size for f in assets.glob("*.webp"))
    print(f"{len(catalog)} paintings, {total / 1e6:.1f} MB of assets -> {assets}")


if __name__ == "__main__":
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2:])
