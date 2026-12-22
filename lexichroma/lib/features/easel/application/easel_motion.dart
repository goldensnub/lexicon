import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The Easel's motion, sampled at 60 fps from the design prototype
/// (docs/easel-port/easel_motion.json, shipped as an asset). Coordinates in
/// design units, angles in degrees, times in seconds.
class EaselMotion {
  EaselMotion._(Map<String, dynamic> j)
      : idle = PipIdle._(j['pip_idle'] as Map<String, dynamic>),
        flight = _rows(j['pip']['fly']['frames']),
        wings = [
          for (final s in j['pip']['wings']['segments'] as List)
            (start: (s[0] as num).toDouble(), end: (s[1] as num).toDouble(), pose: s[2] as String),
        ],
        land = _rows(j['pip']['land']['frames']),
        behindCanvasUntil = (j['pip']['behind_canvas_until'] as num).toDouble(),
        perch = _offset(j['pip']['perch_topleft']),
        letterFall = _rows(j['letter']['fall']['frames']),
        letterRest = _offset(j['letter']['rest_center']),
        letterRestScale = (j['letter']['rest_scale'] as num).toDouble(),
        paper = _rows(j['paper']['after_tap']['frames']),
        timeline = j['timeline_s'] as Map<String, dynamic>;

  static Future<EaselMotion> load(AssetBundle bundle) async =>
      EaselMotion._(jsonDecode(await bundle.loadString('assets/easel/motion/easel_motion.json')) as Map<String, dynamic>);

  final PipIdle idle;

  /// `[t, cx, cy, rot, facing]`: Pip's centre on the arrival flight.
  final Frames flight;

  /// Which flying sprite shows when: `up`, `dn` or `tk` (tucked).
  final List<({double start, double end, String pose})> wings;

  /// `[t, rot, sx, sy]` from touchdown.
  final Frames land;
  final double behindCanvasUntil;
  final Offset perch;

  /// `[t, cx, cy, scale, rotX, rotY, rotZ]` from release.
  final Frames letterFall;
  final Offset letterRest;
  final double letterRestScale;

  /// `[t, cx, cy, scale, rotX, rotZ, opacity]` from the tap.
  final Frames paper;
  final Map<String, dynamic> timeline;

  double at(String key) => (timeline[key] as num).toDouble();
  (double, double) afterTap(String key) {
    final v = (timeline['after_tap'] as Map<String, dynamic>)[key];
    if (v is num) return (v.toDouble(), v.toDouble());
    final l = v as List;
    return ((l[0] as num).toDouble(), (l[1] as num).toDouble());
  }

  static Frames _rows(dynamic rows) => Frames([
        for (final r in rows as List) [for (final v in r as List) (v as num).toDouble()],
      ]);

  static Offset _offset(dynamic l) => Offset(((l as List)[0] as num).toDouble(), (l[1] as num).toDouble());
}

/// Rows of samples whose first column is time; [sample] interpolates linearly
/// (clamped at both ends).
class Frames {
  Frames(this.rows);
  final List<List<double>> rows;

  double get duration => rows.last.first;

  /// Index of the last row at or before [t].
  int indexAt(double t) {
    var lo = 0, hi = rows.length - 1;
    if (t <= rows.first.first) return 0;
    if (t >= rows[hi].first) return hi;
    while (lo < hi - 1) {
      final mid = (lo + hi) >> 1;
      rows[mid].first <= t ? lo = mid : hi = mid;
    }
    return lo;
  }

  List<double> sample(double t) {
    final i = indexAt(t);
    if (i >= rows.length - 1) return rows.last;
    final a = rows[i], b = rows[i + 1];
    final span = b.first - a.first;
    final k = span <= 0 ? 0.0 : ((t - a.first) / span).clamp(0.0, 1.0);
    return [for (var c = 0; c < a.length; c++) a[c] + (b[c] - a[c]) * k];
  }
}

/// Pip's 96 s idle loop: where he stands, and when each pose shows.
class PipIdle {
  PipIdle._(Map<String, dynamic> j)
      : loop = (j['loop_s'] as num).toDouble(),
        position = EaselMotion._rows(j['position']),
        wingsUp = _windows(j['wings_up']),
        wingsDown = _windows(j['wings_down']),
        blink = _windows(j['blink']),
        headTilt = _windows(j['head_tilt']);

  final double loop;

  /// `[t, x, y, facing]`, top-left of the 128 px box; facing -1 = mirrored.
  final Frames position;
  final List<(double, double)> wingsUp, wingsDown, blink, headTilt;

  static List<(double, double)> _windows(dynamic l) => [
        for (final w in l as List) (((w as List)[0] as num).toDouble(), (w[1] as num).toDouble()),
      ];

  static bool _within(List<(double, double)> windows, double t) => windows.any((w) => t >= w.$1 && t < w.$2);

  /// The pose at loop time [t]. Poses swap in stop-motion; position glides.
  PipPose poseAt(double t) {
    if (_within(wingsUp, t)) return PipPose.wingsUp;
    if (_within(wingsDown, t)) return PipPose.wingsDown;
    if (_within(blink, t)) return PipPose.blink;
    if (_within(headTilt, t)) return PipPose.tilt;
    return PipPose.open;
  }

  /// Top-left and facing at loop time [t]. Facing flips instantly (keyframes
  /// 1 ms apart), so it is read from the keyframe at or before [t].
  (Offset, double) placeAt(double t) {
    final p = position.sample(t);
    final facing = position.rows[position.indexAt(t)][3];
    return (Offset(p[1], p[2]), facing);
  }
}

enum PipPose {
  open('perch_open'),
  blink('perch_blink'),
  tilt('perch_open'),
  smile('perch_smile'),
  sleep('perch_sleep'),
  wingsUp('perch_wings_up'),
  wingsDown('perch_wings_down'),
  holdLetter('perch_hold_letter'),
  flyUp('fly_up_letter'),
  flyDown('fly_down_letter'),
  flyTucked('fly_tucked_letter');

  const PipPose(this.sprite);
  final String sprite;
  String get asset => 'assets/easel/pip/$sprite.webp';
}

final easelMotionProvider = FutureProvider<EaselMotion>((ref) => EaselMotion.load(rootBundle));
