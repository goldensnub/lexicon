# Easel: parity pass

Phases 1 to 3 work, but they are not yet the design. The first export (phase 0) flattened the scene into five still backdrops, so everything alive in the prototype had to be reinvented or went missing. This branch replaces that export with the design itself, layer by layer, and lists what has to change to match it.

What is new here:

| Where | What |
|---|---|
| `lexichroma/assets/easel/layers/` | Every piece of the home scene as its own sprite (3x WebP) |
| `lexichroma/assets/easel/layers.json` | For each sprite: file, rect (design px), blend mode, draw order, group |
| `lexichroma/assets/easel/motion/scene_motion.json` | The clock (sky colours, sun and moon arcs, night tint, lamp), every loop (clouds, birds, petals, butterfly, grass, stars, fireflies, lamp flicker), the week's paint-in, the tray marks, the tab flood |
| `lexichroma/assets/easel/inner/<screen>/` + `inner.json` | Each inner screen, day (Wet Page) and night (Nocturne): its full-screen painted backdrop and each painted piece (cards, buttons, blobs, washes) with rects and blend modes |
| `docs/easel-port/boards/` | Every board of the design, 3x render (`.webp`) and its exact rendered structure (`.html`: sizes, colours, fonts, spacing) |

**The rule for this pass: compose, don't redraw.** Every visual piece now exists as art. Where the current code paints something procedurally (tray marks, birds, fireflies, the tab blobs, the inner screens), replace it with the exported sprite, placed at its rect, drawn with its blend mode, in its order.

The export was checked: recomposing the scene from these sprites with the rules in `scene_motion.json` matches the prototype to under 1 % mean pixel difference at dawn, dusk and night.

---

## 1. How to draw a layer

`layers.json` groups sprites by the page they were cut from:
- `day`: the whole day scene, **in draw order** (sky and sun first, the tall grass last)
- `sky_keys`: the sky at each of the nine colour keys of the day
- `sun_warm`: the sun's warm (morning/evening) version
- `night`: the lit lantern, the moon, the fireflies, the stars (as an image; the stars are also given as data)
- `tray_marks`, `tabs`, `buttons`, `flood`, `word_stroke`: the UI's painted pieces

Each entry: `{"name", "file", "blend", "rect": [x, y, w, h]}` in design px (390 x 844). The image is 3x, so `rect.w * 3` px wide. Draw it with `canvas.drawImageRect(img, src, rect, Paint()..blendMode = mode..filterQuality = FilterQuality.medium)`:

| `blend` | Flutter |
|---|---|
| `normal` | `BlendMode.srcOver` |
| `multiply` | `BlendMode.multiply` |
| `screen` | `BlendMode.screen` |
| `soft-light` | `BlendMode.softLight` |

The scene is one `CustomPainter` (or a `Stack` of painters) over the paper colour `#f5efe2`, drawing the `day` list in order. Insert the canvas painting where `easel_back` ends and `easel_front` begins, and the night overlays where `scene_motion.json > draw_order` puts them. A sprite with `"anim"` (the sun's and the moon's outer glow) was exported at full opacity: apply its pulse (0.28 → 0.42 → 0.28).

Sprites whose name has a `.N` suffix are consecutive runs of one piece split by blend mode (for example the easel front is wood, then a multiply glaze, then the paint box, then its glaze...). Draw them in order; never merge them.

## 2. Replace the five backdrops with the clock

`sky.dart`'s five `DayPhase`s and cross-faded backdrops go. The prototype runs on a continuous hour:
- `time.keys`: nine colour keys (sky top/mid/low, night tint and its opacity, night level). Between two keys everything mixes linearly; the sky image is a cross-fade of the two `sky_keys` sprites.
- `lamp`, `lamp_art`, `sun`, `moon`, `header` and `pip` are formulas of the hour (in the JSON). Sun and moon move along arcs; the sun's colour switches between the day and warm sprites.
- `time.check` lists the expected values at 6.5, 12.5, 17.6, 19.4 and 22.5 h: use it as a unit test.

The current `sunTimes()` (real sunrise and sunset for the date) is a good idea and can stay: map the real day onto the prototype's hours (sunrise → 6.0, sunset → 19.4) before reading the keys. Keep the debug light picker, but make it pick an hour.

## 3. The scene paints itself over the week

Missing entirely today. Each day of the week owns a layer (`week_layers` in the JSON): Monday the mountains, Tuesday the trees, Wednesday the clouds, Thursday the flowers, Friday the tall grass, Saturday a second flock, Sunday a golden light. While a day is not painted its pencil sketch shows instead (`d0_sketch`, `d2_sketch`; days without a sketch simply aren't there yet). When a day gets painted its layer is revealed left to right (`paint_in`).

## 4. What moves

All in `scene_motion.json > loops`, with each layer's own duration and delay:
- two big clouds sway slowly; three smaller ones pass right across the sky; their shadows slide over the meadow
- two flocks of far birds cross with stop-motion wingbeats (given as stroke paths: draw them with `Path`, not a sprite)
- the butterfly (two frames, stop-motion) zigzags over the meadow and back
- six petals blow across, turning
- the tall grass sways
- at night: stars and sparkles twinkle (dimmed to 16 % behind a passing cloud), the moon glows, eighteen fireflies drift and blink, the lamp flickers

Replace `scene_life.dart`'s procedural birds and fireflies with these.

## 5. UI pieces

- **Tray marks**: use `mark{i}_{state}.{run}`. Runs drawn black are the pigment: tint with the day's pigment (`ColorFilter.mode(pigment, BlendMode.srcIn)`) and keep the run's blend mode. Today's dot twinkles.
- **Tab bar**: `tab_blob_{tab}` under the active tab (multiply), `tab_icon_{tab}` tinted ink. Inactive tabs at 50 %.
- **Learn and the speaker**: `learn_wash`, `speaker_wash` (multiply), `icon_book`, `icon_speaker`.
- **Word stroke**: `word_stroke` (black: tint with the word's stone colour, multiply).
- **Tab change**: the flood, three blobs grown from the tapped tab (`flood` in the JSON), then the new screen fades in from a 3 px blur.

## 6. Inner screens: use the real ones

Phase 4 designed Wet Page and Nocturne from a description; the real designs are now here. For each screen (`word`, `quiz0..4`, `sit0..3`, `chroma`, `gallery`, `painting`, `settings`, `onboard`, each with a `_night` version):
- `docs/easel-port/boards/<screen>.webp`: how it must look
- `docs/easel-port/boards/<screen>.html`: the rendered structure, with every position, size, font, colour and spacing (read it like a spec; filters are referenced by id and are what the sprites already contain)
- `assets/easel/inner/<screen>/backdrop.webp`: the full-screen painted background (opaque)
- `assets/easel/inner/<screen>/pieceNN.webp`: each painted piece, labelled in `inner.json` with the text or aria-label of what it belongs to ("Practise", "Open preceptory", "Mon"...)

Text, icons and photos are not in the sprites: lay them out from the `.html`. One known flaw: on `sit3` ("Thursday is painted") the per-day pieces picked up a few neighbouring marks; use that board's render as the reference there.

## 7. Checklist against the current branches

- [ ] `sky.dart`: continuous hour + nine keys instead of five phases (section 2)
- [ ] `easel_home.dart`: draw the `day` layers in order instead of `backdrop_*.webp` + `lantern_*.webp`; drop the phase-0 backdrops, `tools/easel/clean_tray.py` and `lift_lantern.py`
- [ ] Week layers with sketches and the paint-in (section 3)
- [ ] `scene_life.dart` → the loops in section 4
- [ ] Night: tint, lit painting, lamp glow, lit lantern, stars, moon, fireflies, in that order, above the scene and below the tray marks
- [ ] `week_tray.dart` → the exported marks
- [ ] `easel_tab_bar.dart` → the exported blobs and icons; the flood transition
- [ ] Phase 4 (not pushed yet): rebuild Wet Page and Nocturne from section 6
- [ ] Compare each screen side by side with `docs/easel-port/boards/` on the simulator, day and night, before calling it done
