# Weekly painting — layer pipeline (V1)

Lexichroma's streak reward: every week the user paints one real watercolour, one stage per day of practice. By Sunday the painting is complete. A missed day leaves that stage unpainted; the painting stays pleasant, just lighter in places.

This folder turns a public-domain watercolour into **7 daily paint layers plus 7 stroke-animation maps** that the app plays back with a single shader.

Status: **V1 prototype, validated on 7 paintings** (Homer ×2, Sargent ×2, Cézanne, Signac, Weir).

---

## 1. Quick start

```bash
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt

# 1. Fetch a painting (refuses anything not public domain)
.venv/bin/python painting_layers.py fetch 38666 downloads/aic-38666

# 2. Split it into 7 days (V2 = current method)
.venv/bin/python stroke_layers.py downloads/aic-38666/source.jpg out/aic-38666
#    optional: --sunday-weight 1.3  (gives Sunday a bigger share of the change)

# Or a whole folder of downloads/aic-*/source.jpg, plus a comparison overview.jpg
.venv/bin/python stroke_layers.py --batch downloads out
```

`painting_layers.py split` still produces the first-generation methods (glaze / regions / balanced / pigments), kept for comparison only.

---

## 2. Source of paintings

**Art Institute of Chicago API** (chosen)
- `https://api.artic.edu/api/v1/artworks/search` (Elasticsearch query: `is_public_domain: true` + `medium_display` match "watercolor"). About 2,100 public-domain watercolours matched "Winslow Homer" alone.
- Images via IIIF: `https://www.artic.edu/iiif/2/{image_id}/full/843,/0/default.jpg` (843 px is AIC's recommended width).
- **Gotcha:** the image server returns **403** unless the request carries an `AIC-User-Agent` header. `http_get()` sends it.
- Licence: metadata CC0; public-domain images free to use, including commercially. We still credit artist, title, date and "Art Institute of Chicago" (stored in `meta.json`).

Alternatives checked
- **The Met**: `/public/collection/v1/search` was retired on 2026-10-01; the replacement `/v1.1/search` is paginated. Medium filtering returned 0 results in our test, and `isPublicDomain` must be checked per object. Usable as a second source, not primary.
- Smithsonian Open Access and Rijksmuseum need API keys (free). National Gallery of Art publishes open data on GitHub (CSV). Not wired yet.
- Later: **local artists**. Ask them to paint each stage on a separate sheet of the same paper and scan them; that gives perfect layers with no splitting needed (see §8).

---

## 3. How it works (V2, `stroke_layers.py`)

Optics: watercolour is transparent, so an image is `paper × transmittance`. We work in **optical density** `D = −ln(image / paper)` per RGB channel. Densities add; transmittances multiply. Any subset of layers rebuilds by multiplying them over paper.

Pipeline:

1. **Paper.** `paper = max(estimated paper, app paper #F6F1E7)` per channel. The estimate is the median of the lightest 2 % of pixels. The clamp forces the painting to start from bare paper even when the original has none showing (otherwise a pale sky was taken for "paper" and the week started on a blue canvas).
2. **Wash vs detail.** `wash = min(gaussian(D, σ = width/80), D)`; `detail = D − wash`. Painters lay broad washes first, details last.
3. **Wash glazes.** The wash is split into **12 light-to-dark glazes** by density threshold. Edges of a thresholded blurred field are organic, which avoids puzzle-piece holes.
4. **Stroke units.** SLIC superpixels in Lab: 140 for washes (compactness 20), 900 for detail (compactness 10). Every (glaze, superpixel) and every detail superpixel becomes a stroke unit, with an orientation from the structure tensor (along the forms; horizontal where there's no clear direction).
5. **Painting order.** Washes glaze by glaze, top to bottom within a glaze (a wash running down a tilted board). Then details from lightest to darkest.
6. **Even daily change.** We simulate the painting stroke by stroke and measure each stroke's **visible change** (sum of CIE Lab ΔE over its pixels). The cumulative change is cut into 7 equal parts, so every day adds ~1/7 of what the eye perceives. (`--sunday-weight` skews this.)
7. **Day layers.** Each day's strokes are rasterised into soft masks: Gaussian feather `max(2, width/150)` px, times `1 + 0.8 × smooth noise` (σ = width/60) so day boundaries wander like hand-painted edges. Masks are renormalised so the 7 days sum **exactly** to the original. Leftovers go to Sunday.
8. **Stroke animation (time maps).** Per day, curved brush strokes in the spirit of Hertzmann's *Painterly Rendering with Curved Brush Strokes* (1998):
   - seeds sampled proportionally to that day's paint, about 1.6× coverage;
   - each stroke traced along the orientation field, 8 segments, length = 5 × brush width;
   - brush width interpolates from width/30 (wash days) to width/130 (detail days) by the day's detail share;
   - strokes are scheduled in painting order and rasterised so the first stroke wins;
   - each pixel's time = its stroke's start + its progress along the stroke;
   - **even pacing:** time is remapped by the cumulative share of paint laid, so paint arrives at a steady rate.

### Outputs per painting

| File | Use |
|---|---|
| `layer_1..7.png` | **App asset.** Transmittance (white = no paint). Draw with `BlendMode.multiply` over the paper and previous days. |
| `time_1..7.png` | **App asset.** Reveal time, 0 (black) = first, 255 = last. |
| `stage_1..7.jpg` | Preview: the painting at the end of each day. |
| `missed_saturday.jpg` | Preview: the week with day 6 skipped. |
| `week.gif` | Preview: the whole week animated. |
| `sheet.jpg` | Preview: the 7 stages next to the original. |
| `stats.json` | Change share per day, evenness, rebuild PSNR, stroke counts. |

---

## 4. App contract (Flutter)

**Implemented** in `lexichroma/lib/features/painting/` with `shaders/watercolor_reveal.frag`. Bundled paintings are built with:

```bash
.venv/bin/python export_app.py ../../lexichroma/assets/paintings 38666 16779 14792 133456 25838
```

It writes flat `aic-<id>_layer_<k>.webp` (lossy q92) and `aic-<id>_time_<k>.webp` (lossless) plus `catalog.json`, about 0.5 MB per painting. The app rotates through the catalog one painting per week (same for everyone), and a newly painted day brushes in once, the next time the Atelier is on screen (`painting_revealed` setting). The shipped shader adds a wet-edge darkening and a little grain on the reveal front.

Per day, one shader draws that day's layer at animation progress `p ∈ [0, 1 + edge]`:

```glsl
#include <flutter/runtime_effect.glsl>
uniform vec2 uSize;
uniform float uProgress;      // 0 → 1.04 over the animation
uniform sampler2D uLayer;     // layer_k.png (transmittance)
uniform sampler2D uTime;      // time_k.png
out vec4 fragColor;

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  float a = clamp((uProgress - texture(uTime, uv).r) / 0.04, 0.0, 1.0);
  // Partial paint = partial density: T^a == exp(-D * a)
  fragColor = vec4(pow(texture(uLayer, uv).rgb, vec3(a)), 1.0);
}
```

Composite: paper colour → multiply each completed day's layer → multiply today's shader output. A missed day = skip its layer. Rendering is cheap enough to do live; cache completed days into one image.

Data model fields per weekly painting: `source` (aic/met/artist), `source_id`, `artist`, `title`, `date`, `credit`, `paper_rgb`, `layers[7]`, `times[7]`, `stats`.

---

## 5. Results on the test set

Ideal daily share = 14.3 %. Evenness = smallest day ÷ largest day.

| Painting | Daily visible change (%) | Evenness | Rebuild PSNR |
|---|---|---|---|
| Homer, *The Water Fan* (38666) | 14.4 14.2 14.4 14.4 14.3 14.2 14.0 | 0.97 | 57.5 dB |
| Homer, *Breaking Storm, Coast of Maine* (16779) | 14.4 14.3 14.4 14.3 14.1 14.4 14.1 | 0.98 | 56.2 dB |
| Sargent, *Olive Trees, Corfu* (14792) | 14.2 14.7 14.5 14.1 14.4 14.3 13.8 | 0.94 | 58.0 dB |
| Sargent, *Tarragona Terrace and Garden* (133456) | 14.4 14.3 14.3 14.5 14.3 14.3 13.8 | 0.95 | 57.9 dB |
| Cézanne, *Pistachio Tree at Château Noir* (25838) | 14.5 14.2 14.2 14.5 14.4 14.3 13.8 | 0.95 | 53.5 dB |
| Signac, *Notre Dame* (66033) | 14.2 14.5 14.3 14.3 14.2 15.2 13.3 | 0.88 | 55.4 dB |
| Weir, *Flowers* (14817) | 14.3 14.4 14.5 14.2 14.3 14.3 13.9 | 0.96 | 56.7 dB |

PSNR > 50 dB means visually identical (only 8-bit rounding lost). About 8 s per painting at 843 px on a laptop. Previews: `samples/v2/` and `samples/water-fan/` (V1 methods).

---

## 6. Choices and why

| Decision | Why | Rejected alternatives |
|---|---|---|
| One painting per **week**, one stage per day | Incentive to practise all week; Sunday completes something | One full painting per day (no build-up) |
| Light → dark, washes → details | That's how watercolour is actually painted; looks authentic | **Glaze only** (whole picture fades in, washed-out, no surprise); **colour regions** (k-means, light → dark: front-loaded, Sat/Sun almost nothing); **pigment unmixing** (one colour per day: lovely idea but monotone paintings give 4 "teal days", and colour loss of 36 dB) |
| Balance days by **perceived change (ΔE)** | Every day feels worth it, gradual reveal | Equal pixel area or equal density (front/back-loaded) |
| Glazes on a blurred wash | Organic edges, no blocky holes | Superpixel holes looked digital |
| Clamp paper to app paper | Always start from bare paper | Estimated paper alone (pale skies taken for paper) |
| Ship **transmittance + time map** | One generic shader, any subset of days, tiny runtime cost | Video per day (heavy, can't skip days); vector strokes (complex) |
| Public domain first, local artists later | Free, rich cultural content now; signature series later (premium) | AI-generated paintings (authenticity, unclear rights) |

---

## 7. Known limitations

1. **Animation is still a bit patchy.** Strokes are scheduled by region, so areas fill in clumps rather than one continuous gesture. Edges are hard-ish; no wet-edge darkening, granulation or bloom yet.
2. **Top-down sweep on Mon/Tue** can read like a loading bar.
3. **Tinted papers** (e.g. Cézanne's warm paper) spend early days painting the paper tone itself.
4. **Very pale or pointillist paintings** (Signac) change subtly every day; less rewarding.
5. **Sunday** has no special treatment beyond an equal share (handled by app VFX for now, see §8).
6. **Asset size:** 14 PNGs ≈ 2.7 MB per painting at 843 px. Too heavy for weekly download as-is.
7. **8-bit time maps** give 256 time steps; fine at phone size, may band on large strokes.
8. **No automatic curation:** sketchy, monochrome or damaged scans aren't filtered yet. Frames and mounts in scans (e.g. Weir) are painted like paint.
9. **Single source wired** (AIC). Met v1.1 not integrated.
10. **Previews are not committed-friendly:** `samples/v2/` holds ~45 MB of GIFs. Keep them out of git (add to `.gitignore`) or regenerate on demand.

---

## 8. Potential improvements

**Look and feel (mostly in the app shader)**
- Wet-edge darkening at the reveal front, paper-grain modulation, slight bloom/backrun when a stroke lands.
- Brush texture: sample a scanned bristle texture along stroke direction (store orientation in a spare channel of the time map).
- **Sunday finale:** last strokes + lifted highlights (brightening foam/whites), pull-back reveal with museum caption, the week's 7 words written as marginalia, gold ℓ seal, haptic.

**Pipeline**
- Order strokes by spatial continuity (nearest-neighbour walk within a glaze) for gesture-like animation instead of clumps.
- Vary the wash direction per painting (diagonal, centre-out, following light) instead of always top-down.
- Detect tinted paper (low-chroma, uniform margins) and start from the painting's own paper colour.
- Crop frames and mounts automatically (border detection) before splitting.
- Hybrid with pigment unmixing for colourful paintings: name each day's dominant pigment ("Wednesday: ultramarine") for storytelling, even when the split is by stroke.
- 16-bit time maps (or two 8-bit channels) if banding appears.

**Curation and scale**
- Batch over hundreds of AIC watercolours and auto-score: evenness ≥ 0.9, minimum per-day ΔE, colourfulness, aspect ratio suits phone, no large frame. Keep the top set and review by hand.
- Add Met (v1.1), Smithsonian, NGA sources.
- Curated themes by season or by word topics of the week.

**Delivery**
- Export WebP (lossless for time maps, high-quality lossy for layers), scale to phone resolution (~1080 px long edge), and expect a few hundred KB per painting. Prefetch next week's painting.
- Store per-painting metadata + asset URLs in the `weekly_paintings` table (Appwrite), assets in Appwrite Storage.

**Local artists (signature series)**
- Brief: postcard size, same paper, each stage on its own sheet, 7 stages light to dark, scan at fixed settings. Convert each scan to transmittance (`scan / paper`) and reuse the same time-map step for animation. No splitting needed, perfect layers, and the series can become premium content.
