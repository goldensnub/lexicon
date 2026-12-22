import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The five lights of the Easel backdrop, in the order the day goes through them.
enum DayPhase {
  dawn,
  noon,
  golden,
  dusk,
  night;

  String get backdrop => 'assets/easel/scene/backdrop_$name.webp';

  /// The lantern on the canvas corner, lifted out of [backdrop] so the
  /// week's painting can go under it.
  String get lantern => 'assets/easel/scene/lantern_$name.webp';

  /// Dusk and night are dark enough to want cream text over them.
  bool get dark => this == dusk || this == night;

  static DayPhase? tryParse(String s) => values.where((p) => p.name == s).firstOrNull;
}

/// What the sky shows now: [phase], fading into [next] by [mix] (0 → 1) in
/// the ~20 minutes around a boundary.
class Sky {
  const Sky(this.phase, {this.next, this.mix = 0});
  final DayPhase phase;
  final DayPhase? next;
  final double mix;

  /// The phase that dominates (for text colour, Pip asleep or not).
  DayPhase get main => next != null && mix > 0.5 ? next! : phase;

  @override
  bool operator ==(Object other) => other is Sky && other.phase == phase && other.next == next && other.mix == mix;

  @override
  int get hashCode => Object.hash(phase, next, mix);
}

/// Sunrise and sunset in minutes after local midnight. There is no location,
/// so this assumes a mid-northern latitude and solar noon at 12:00 standard
/// time (13:00 under daylight saving): close enough to light a watercolour.
({double sunrise, double sunset}) sunTimes(DateTime now, {double latitude = 45.5}) {
  final dayOfYear = now.difference(DateTime(now.year)).inDays + 1;
  final decl = 23.44 * math.sin(2 * math.pi * (284 + dayOfYear) / 365) * math.pi / 180;
  final lat = latitude * math.pi / 180;
  final cosH = (-math.tan(lat) * math.tan(decl)).clamp(-1.0, 1.0);
  final halfDay = math.acos(cosH) * 180 / math.pi / 15 * 60; // minutes
  final jan = DateTime(now.year, 1, 1).timeZoneOffset, jul = DateTime(now.year, 7, 1).timeZoneOffset;
  final standard = jan < jul ? jan : jul;
  final noon = 12 * 60 + (now.timeZoneOffset - standard).inMinutes.toDouble();
  return (sunrise: noon - halfDay, sunset: noon + halfDay);
}

/// Dawn is sunrise to +2 h, golden hour the last 2 h before sunset, dusk the
/// hour after it, night until sunrise; noon is the rest.
Sky skyAt(DateTime now) {
  final sun = sunTimes(now);
  final m = now.hour * 60 + now.minute + now.second / 60;
  final bounds = <(double, DayPhase)>[
    (sun.sunrise, DayPhase.dawn),
    (sun.sunrise + 120, DayPhase.noon),
    (sun.sunset - 120, DayPhase.golden),
    (sun.sunset, DayPhase.dusk),
    (sun.sunset + 60, DayPhase.night),
  ];
  var phase = DayPhase.night;
  for (final (at, p) in bounds) {
    if (m >= at) phase = p;
  }
  // Cross-fade over 20 minutes centred on each boundary.
  const half = 10.0;
  for (final (at, p) in bounds) {
    final d = m - at;
    if (d.abs() < half) {
      final before = DayPhase.values[(p.index - 1) % DayPhase.values.length];
      final t = (d + half) / (2 * half);
      final eased = t * t * (3 - 2 * t);
      return Sky(before, next: p, mix: eased);
    }
  }
  return Sky(phase);
}

/// `--dart-define=EASEL_PHASE=night` pins the light (screenshots, design review).
const _pinnedPhase = String.fromEnvironment('EASEL_PHASE');

/// The current sky, re-read every 30 s. Debug builds can pin a phase
/// (Settings → Developer, or EASEL_PHASE).
class SkyNotifier extends Notifier<Sky> {
  DayPhase? _pinned = DayPhase.tryParse(_pinnedPhase);
  DayPhase? get pinned => _pinned;

  @override
  Sky build() {
    final timer = Timer.periodic(const Duration(seconds: 30), (_) => _tick());
    ref.onDispose(timer.cancel);
    return _read();
  }

  Sky _read() => _pinned != null ? Sky(_pinned!) : skyAt(DateTime.now());

  void _tick() {
    final s = _read();
    if (s != state) state = s;
  }

  void pin(DayPhase? phase) {
    if (!kDebugMode && _pinnedPhase.isEmpty) return;
    _pinned = phase;
    _tick();
  }
}

final skyProvider = NotifierProvider<SkyNotifier, Sky>(SkyNotifier.new);
