> **Read [PARITY.md](PARITY.md) first.** The phase-0 export below was too flat (five still backdrops); the parity pass replaces it with every layer of the scene, its motion and the real inner screens.

# Easel revamp: porting the aquarelle Atelier to Flutter

This folder is the Flutter port's source of truth for the **Easel** design (the aquarelle home screen, Pip, and the daily letter). It was produced from the design prototype, so nothing here needs to be eyeballed: the art is exported from the prototype's own drawing code, and every motion is sampled from the exact curves the prototype plays.

- `easel_motion.json`: every motion, sampled at 60 fps, plus the timeline.
- `reference/home_*.webp`: the home screen at each time of day (dawn, noon, golden hour, dusk, night) at 3x, for visual comparison.
- `../../lexichroma/assets/easel/`: the art the app ships (registered in `pubspec.yaml` as `assets/easel/pip/`, `letter/`, `paper/`, `scene/`).

The work is planned as stacked branches, each one usable on its own:

| Branch | Builds on | What lands |
|---|---|---|
| `easel/0-assets-spec` | `master` | This spec, the art, the motion data (no Dart changes) |
| `easel/1-home` | 0 | Static Easel home: backdrop by time of day, the canvas hosting the existing `PaintingHero`, the week tray, the bottom paper section (word, IPA, speaker, Learn), the painted tab bar |
| `easel/2-pip` | 1 | Pip on the canvas: idle life by day (blinks, tilts, wing beats, hops, turns, walks), asleep at night |
| `easel/3-arrival` | 2 | The daily arrival: flight, letter spiral, tap to open, paper into the bottom section, the reveal |
| `easel/4-inner` | 3 | Inner screens follow the hour: Wet Page by day, Nocturne by night |

Phases 1 to 4 need a Flutter toolchain to build and to look at on a device, so they are best done in Claude Code (or locally) where `flutter run` works.

---

## 1. Layout: the design's coordinate space

The design is laid out on a **390 x 844** logical screen (origin top-left). In Flutter, wrap the Easel home in a `FittedBox(fit: BoxFit.cover)` around a `SizedBox(390, 844)`, or scale positions by `width / 390`. Everything below is in those units.

| Element | Where |
|---|---|
| Date ("Thursday 24") | left 24, top ~44; Cormorant Garamond italic 600, 32 px |
| Settings (sun glyph) | right 24, top ~50 |
| Canvas | a 320 x 223 box drawn with `matrix3d(0.777053, 0.097850, 0, 0.000297, -0.009833, 0.732434, 0, -0.000150, 0, 0, 1, 0, 82.779507, 180.963614, 0, 1)`, transform origin top-left. In Flutter: `Transform(transform: Matrix4.fromList([...same 16 numbers, column-major...]), alignment: Alignment.topLeft)`. Put `PaintingHero`'s painting inside it, corners rounded ~10 px. |
| Week tray marks | seven marks at (18,32) (68,14) (118,36) (170,16) (222,34) (272,14) (322,30) relative to the tray, letters below in Caveat 700, 15 px. Painted day = opaque watercolour daub in that day's pigment; today = cream ring; future = painted cream ring; missed = a dried water-mark. |
| Bottom paper | `easel/paper/band.webp`, spans the full width, its painted top edge at y ~612, centre y 728 |
| Word block | left 24, top 674, width 342. Headword Cormorant Garamond 36 px over `easel/paper/word_stroke.webp` (stroke at left -8, top -12, tinted with the word's stone colour, 55 % opacity, multiply). IPA row 2 px below: IPA 15 px at 70 % + speaker button (34 x 34). |
| Learn button | left 246, top 664, 124 x 60, coral wash `#e8916f`, Young Serif 18 px, book glyph |
| Tab bar | left/right 24, bottom 18; three 84 x 60 items; the active one sits on a painted blob in the tab's colour |

### Time of day
The backdrop follows the clock: dawn (sunrise to +2 h), noon, golden hour (last 2 h before sunset), dusk, night. Ship the five `easel/scene/backdrop_*.webp` images (3x, UI and Pip removed) as phase 1's backdrop and cross-fade between neighbours over ~20 minutes around each boundary. The prototype animates the clouds drifting and the birds in the distance; in Flutter that is a later polish layer (slow horizontal drift on two cloud strips, an `AnimatedBuilder` at 0.2 px/s), not phase 1.

At night: Pip sleeps (`perch_sleep`), fireflies drift over the meadow, and a warm lantern glow lights the canvas (radial gradient `#ffd9a0` → transparent, ~260 px, screen blend). The backdrop images already include the lantern glow and fireflies at their positions.

### Note on the backdrops
The exported backdrops showed the prototype's sample week marks and letters on the tray. The shipped ones have them painted out by `tools/easel/clean_tray.py` (each masked pixel takes the median of its own tilted tray row, with the lantern's light divided out, then gets the grain back), and the app paints the real marks and the localized letters itself. The lantern on the canvas corner is lifted into `scene/lantern_*.webp` by `tools/easel/lift_lantern.py` so the week's painting can go under it. Both scripts run on the original exports (PNG): `python clean_tray.py backdrop.png out.png preview.png`.

---

## 2. Pip

Sprites: `easel/pip/*.webp`, each drawn in a 200 x 200 box with 24 units of bleed on every side (so the image is 248 x 248 units at 3x = 744 px). **On screen Pip is 128 px**: a sprite unit is 0.64 px, so draw the image at 158.7 px square, offset by -15.4 px (the bleed). Perched, Pip's top-left is `pip.perch_topleft` in the JSON (200, 73).

| Sprite | Use |
|---|---|
| `perch_open` | default perched |
| `perch_blink` | blink frames (0.14 s), and the "pleased" face |
| `perch_smile` | the moment after he lets the letter go |
| `perch_sleep` | night, breathing in stop-motion: two poses, scale (1, 1) and (1.025, 0.975) about his feet, 2.4 s cycle |
| `perch_wings_up` / `perch_wings_down` | batting wings on the spot |
| `perch_hold_letter` | landed, letter still in the beak |
| `fly_up_letter` / `fly_down_letter` / `fly_tucked_letter` | the arrival flight |

### Idle life (phase 2)
`pip_idle` in the JSON is a 96 s loop with seeded-random timing so it never feels cyclic:
- `position`: `[t, x, y, facing]` keyframes (top-left of the 128 px box; facing -1 = mirrored). Interpolate linearly between keyframes; consecutive keyframes 1 ms apart are instant flips. Hops are already sampled (5 points per hop, 0.15 s each).
- `wings_up` / `wings_down`: `[start, end]` windows when that sprite shows. `blink` and `head_tilt` likewise (tilt = `perch_open` rotated -7 deg about (110, 120) in sprite units).
- Everything else: `perch_open`.
- Poses swap in stop-motion (no cross-fade); position moves smoothly. Start the loop ~15 s after the arrival ends.

---

## 3. The arrival (phase 3)

Plays the first time the app is opened each day (decide: once a day, or every cold start). Times are seconds from the start unless stated.

### 3.1 Flight, 0 → 4.8 s
`pip.fly.frames`: `[t, cx, cy, rot, facing]`, centre of the 128 px box. Apply in this order: translate to (cx, cy), rotate `rot` degrees, then scale x by `facing`. The sprites' "up" (tail to crown) is turned onto the direction of travel, so the top of his head leads; he rights himself in the last 10 %.
- `pip.wings.segments`: which flying sprite shows when (`up`, `dn`, `tk` = tucked). Two beats into the dive, tucked down the dive, steady beats on the climb, wings up to brake.
- **Behind the canvas**: until `behind_canvas_until` (1.98 s) Pip is drawn *under* the canvas and easel; after that, above everything. Two copies of the flying widget in the stack, one visible before the switch and one after.

### 3.2 Landing, 4.8 → 6.1 s
`pip.land.frames`: `[t, rot, sx, sy]` from touchdown, sprite `perch_hold_letter`, pivot at 50 % x, 94 % y (his feet). Squash, rebound, a held beat, then a lean to let the letter go.

### 3.3 The letter, 6.1 → 12.5 s
`letter.fall.frames`: `[t, cx, cy, scale, rotX, rotY, rotZ]` from release. Sprite `envelope_closed` (165 x 100 design units; image has 12 units of bleed). Build the matrix as:
```dart
final m = Matrix4.identity()
  ..setEntry(3, 2, 1 / 900)          // perspective
  ..translate(cx, cy)
  ..rotateY(rotY * pi / 180)
  ..rotateX(rotX * pi / 180)
  ..rotateZ(rotZ * pi / 180)
  ..scale(scale);
// child: the envelope centred on (0, 0)
```
A wide counter-clockwise spiral down: far from the beak, closer at the left edge, very close in the middle, farther on the right, far in the middle, closer on the left, super close in the middle, then it settles as the bottom of the screen at `rest_center` (195, 735), scale 2.18.

### 3.4 Waiting for the tap
The envelope breathes (translateY 0 → -3 → 0 over 4.2 s); a soft glow pulses on the seal (`#ffd9a0`, screen blend, 3.2 s); "tap to open" fades in above it (Cormorant italic 17 px, letter-spacing 0.12 em, `#5b4636`, breathing 0.9 ↔ 0.45 opacity over 3.4 s). The whole envelope is the tap target. Tab bar, word and Learn stay hidden.

### 3.5 After the tap (times from the tap; `timeline_s.after_tap`)
- **Flap** (0 → 0.34 s): `envelope_flap` scales Y 1 → -0.85 about its top edge (hinge).
- **Seal** pops off and tumbles away (0 → 0.9 s): arc up 70 px, fall 300 px, 420 deg spin, fade in the last 30 %.
- **Envelope** (0.32 → 1.27 s): `envelope_back` + `envelope_pocket` slide down 460 px, accelerating (`t^2.4`).
- **Paper** (0 → 3.45 s): `paper.after_tap.frames` `[t, cx, cy, scale, rotX, rotZ, opacity]`, perspective 1/1000. Z-order: back, flap, **paper**, pocket, so the paper comes out of the envelope. It stays narrower than the envelope (scale 0.82) until the envelope has gone, opens out to full width while it floats, then drops into place.
- **Hand-off** (3.45 s): the real bottom section appears underneath; the paper fades out over 0.6 s from 3.8 s.

### 3.6 The reveal (easing `cubic-bezier(.16, 1, .3, 1)` = `Cubic(.16, 1, .3, 1)` everywhere)
- The paper's centred word lifts away: opacity 1 → 0, blur 0 → 6, up 8 px (3.35 → 4.45 s).
- The word's brushstroke is swept in left to right with a feathered edge (3.65 → 4.8 s): a `ShaderMask` with a horizontal `LinearGradient` (opaque to 40 %, clear from 60 %), its offset sliding from fully clear to fully opaque.
- The headword's letters settle one by one from 3.9 s, 0.055 s apart, each 1.1 s: opacity 0 → 1 (by 55 %), blur 8 → 0, translateY 12 → 0, scale 1.04 → 1. Use one `Text` per glyph in a `Row` (or a `TextPainter` per glyph) with `ImageFiltered(ImageFilter.blur)` for the blur.
- IPA row rises into focus (4.5 → 5.4 s): opacity, blur 5 → 0, translateY 10 → 0.
- Learn opens from its centre (4.7 → 5.8 s): a radial `ShaderMask` growing from 0 to 320 %, blur 4 → 0.
- Tab items rise into focus left to right (5.0 s, then +0.11 s each), 0.9 s each.

### 3.7 Reduced motion
When `MediaQuery.disableAnimations` is on: skip the flight and the spiral, show the envelope at rest with the prompt, and on tap cross-fade straight to the home screen.

---

## 4. Inner screens (phase 4)

Wet Page by day, Nocturne by night, switched by the same clock as the backdrop. The design boards for each screen are in the Lexichroma design canvas, pages "Easel", "v3 · The full app" (W3 = Wet Page, N3 = Nocturne). Moving between tabs uses a paint-bleed transition in the target tab's colour (~0.9 s): the colour floods from the tapped tab, then the new screen's content appears once the paint covers the screen.

---

## 5. Fonts

Cormorant Garamond (headword, date, IPA in the design), Young Serif (Learn), Caveat (tray letters), Karla (tab labels). All on Google Fonts through `google_fonts`. Keeping the app's existing `LexiText.ipa` (Noto Serif) for IPA is fine: it covers every phonetic symbol.

## 6. Watercolour in Flutter: what to avoid

The prototype gets its watercolour from SVG turbulence filters applied live to every shape. Do not try to recreate that per frame in Flutter. The art is pre-rendered (these sprites); only motion, opacity, blur and masks are live. The repo's existing `shaders/watercolor_reveal.frag` already shows the pattern for the one place a shader earns its cost (the weekly painting).
