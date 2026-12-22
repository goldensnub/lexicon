import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/l10n.dart';
import '../application/arrival.dart';
import '../application/easel_motion.dart';
import 'easel_home.dart';
import 'easel_paint.dart';
import 'pip.dart';

/// The home tab. Most days it is simply the Easel; the first time it opens
/// each day, Pip flies in with a letter, drops it in a wide spiral to the
/// bottom of the screen, and waits. Tapping it opens the envelope; the paper
/// inside becomes the bottom section and today's word settles in.
class EaselScreen extends ConsumerWidget {
  const EaselScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(arrivalProvider).value;
    final motion = ref.watch(easelMotionProvider).value;
    final word = easelWord(ref);
    // Wait for the motion, the word and the decision before choosing: the
    // first frame must not flash the finished home and then hide it.
    if (pending == null || (pending && (motion == null || word == null))) {
      return const ColoredBox(color: EaselColors.paper, child: SizedBox.expand());
    }
    return _Arrival(playing: pending, motion: motion, word: word?.word ?? '');
  }
}

/// Pip keeps his place in the idle loop when the arrival hands over to the
/// plain home.
final _pipKey = GlobalKey(debugLabel: 'pip');

/// The reveal easing everywhere: cubic-bezier(.16, 1, .3, 1).
const _ease = Cubic(.16, 1, .3, 1);

double _progress(double t, double start, double end) => ((t - start) / (end - start)).clamp(0.0, 1.0);
double _eased(double t, double start, double end) => _ease.transform(_progress(t, start, end));

/// Envelope sprites: 165 × 100 design units plus 12 units of bleed.
const _envFrame = Size(189, 124);

/// `--dart-define=EASEL_AUTOOPEN=2` opens the letter 2 s after it comes to
/// rest (design review and screenshots; debug builds only).
const _autoOpen = int.fromEnvironment('EASEL_AUTOOPEN', defaultValue: -1);

/// Where the seal sits on the envelope frame, and its sprite's size.
const _sealCentre = Offset(92.5, 68.4);
const _sealSize = 52.0;

class _Arrival extends ConsumerStatefulWidget {
  const _Arrival({required this.playing, required this.motion, required this.word});

  /// False once the letter is delivered: the same tree then shows the plain
  /// home, so nothing on screen restarts at the hand-off.
  final bool playing;
  final EaselMotion? motion;
  final String word;

  @override
  ConsumerState<_Arrival> createState() => _ArrivalState();
}

class _ArrivalState extends ConsumerState<_Arrival> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  Duration _elapsed = Duration.zero;

  /// When the letter was tapped (ticker time), null while waiting.
  Duration? _tappedAt;
  var _done = false;
  var _precached = false;

  EaselMotion get m => widget.motion!;

  @override
  void initState() {
    super.initState();
    if (widget.playing) _ticker.start();
  }

  @override
  void didUpdateWidget(_Arrival old) {
    super.didUpdateWidget(old);
    if (widget.playing && !old.playing) {
      // Brought again (developer replay): start over.
      _tappedAt = null;
      _done = false;
      _elapsed = Duration.zero;
      _ticker
        ..stop()
        ..start();
    } else if (!widget.playing && old.playing) {
      _ticker.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_precached) return;
    _precached = true;
    precachePip(context);
    for (final n in ['envelope_closed', 'envelope_back', 'envelope_flap', 'envelope_pocket', 'seal']) {
      precacheImage(AssetImage('assets/easel/letter/$n.webp'), context);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    setState(() => _elapsed = elapsed);
    final waited = _still ? _elapsed.inMicroseconds / 1e6 : _t - m.at('letter_rest');
    if (kDebugMode && _autoOpen >= 0 && _tappedAt == null && waited >= _autoOpen) _open();
    final a = _afterTap;
    if (a != null && !_done && a >= _finish) {
      _done = true;
      ref.read(arrivalProvider.notifier).delivered();
    }
  }

  bool get _still => MediaQuery.disableAnimationsOf(context);

  /// Seconds since the arrival started (the pre-tap timeline). Reduced motion
  /// starts with the letter already at rest.
  double get _t => _still ? m.at('prompt_in') + 1 : _elapsed.inMicroseconds / 1e6;

  double? get _afterTap => _tappedAt == null ? null : (_elapsed - _tappedAt!).inMicroseconds / 1e6;

  double get _finish => _still ? 0.45 : _navWindows.last.$2 + 0.25;

  List<(double, double)> get _navWindows => [
    for (final n in (m.timeline['after_tap'] as Map<String, dynamic>)['nav_items'] as List)
      ((n[0] as num).toDouble(), (n[1] as num).toDouble()),
  ];

  bool get _resting => _t >= m.at('letter_rest');

  void _open() {
    if (_tappedAt != null || !_resting) return;
    setState(() => _tappedAt = _elapsed);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.playing) return EaselHome(pip: PipLayer(key: _pipKey));
    final t = _t;
    final a = _afterTap;
    final idleFrom = m.at('pip_idle_from');
    return EaselHome(
      pip: t >= idleFrom ? PipLayer(key: _pipKey) : null,
      underlay: (context, h) =>
          Stack(clipBehavior: Clip.none, children: [if (!_still && t < m.behindCanvasUntil) _flyingPip(t)]),
      overlay: (context, h) => Stack(
        clipBehavior: Clip.none,
        children: [
          if (!_still && t >= m.behindCanvasUntil && t < idleFrom) _perchingPip(t),
          ..._letter(t, a, h - designHeight),
        ],
      ),
      reveal: _reveal(a),
    );
  }

  // ---- Pip ------------------------------------------------------------------

  Widget _flyingPip(double t) => _flight(t);

  Widget _perchingPip(double t) {
    final flyEnd = m.at('fly_end');
    if (t < flyEnd) return _flight(t);
    final landEnd = m.at('land_end');
    final perch = m.perch;
    if (t < landEnd) {
      final f = m.land.sample(t - flyEnd);
      return PipSprite(
        pose: PipPose.holdLetter,
        topLeft: perch,
        rotation: f[1],
        scale: Offset(f[2], f[3]),
        pivot: PipSize.feet,
      );
    }
    // He has let the letter go: pleased, then the idle loop takes over.
    return PipSprite(pose: PipPose.smile, topLeft: perch);
  }

  Widget _flight(double t) {
    final f = m.flight.sample(t);
    final facing = m.flight.rows[m.flight.indexAt(t)][4];
    final seg = m.wings.where((w) => t >= w.start && t < w.end).firstOrNull?.pose ?? 'up';
    final pose = switch (seg) {
      'dn' => PipPose.flyDown,
      'tk' => PipPose.flyTucked,
      _ => PipPose.flyUp,
    };
    // Translate to the centre, rotate, then mirror.
    final mat = Matrix4.translationValues(f[1], f[2], 0)
      ..rotateZ(f[3] * math.pi / 180)
      ..scaleByDouble(facing, 1, 1, 1);
    return _centred(
      mat,
      const Size.square(PipSize.image),
      Image.asset(pose.asset, gaplessPlayback: true, filterQuality: FilterQuality.medium),
    );
  }

  // ---- The letter -------------------------------------------------------------

  List<Widget> _letter(double t, double? a, double bottom) {
    final release = m.at('letter_release');
    if (t < release) return const [];
    // Lower parts of the screen hang from the bottom on taller screens.
    double y(double v) => v + bottom * ((v - 400) / 300).clamp(0.0, 1.0);

    if (a == null) {
      final f = m.letterFall.sample(t - release);
      final resting = t >= m.at('letter_rest');
      final breathe = resting && !_still
          ? -3 * (0.5 - 0.5 * math.cos(2 * math.pi * (t - m.at('letter_rest')) / 4.2))
          : 0.0;
      final mat = _perspective(f[1], y(f[2]) + breathe, 900, rotX: f[4], rotY: f[5], rotZ: f[6], scale: f[3]);
      final promptIn = m.at('prompt_in');
      final rest = m.letterRest;
      final restScale = m.letterRestScale;
      return [
        _centred(
          mat,
          _envFrame,
          Semantics(
            button: true,
            label: L10n.of(context).todaysLetter,
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _open,
              child: Stack(
                children: [
                  Image.asset('assets/easel/letter/envelope_closed.webp', gaplessPlayback: true),
                  if (resting) Positioned.fill(child: CustomPaint(painter: _SealGlow(_still ? 0.5 : _pulse(t, 3.2)))),
                ],
              ),
            ),
          ),
        ),
        if (t >= promptIn)
          Positioned(
            left: 0,
            right: 0,
            top: y(rest.dy) - _envFrame.height / 2 * restScale - 18,
            child: IgnorePointer(
              child: Opacity(
                opacity:
                    _progress(t, promptIn, promptIn + 0.8) *
                    (_still ? 0.9 : 0.45 + 0.45 * (1 - _pulse(t - promptIn, 3.4))),
                child: Text(
                  L10n.of(context).tapToOpen,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.cormorantGaramond(
                    fontSize: 17,
                    fontStyle: FontStyle.italic,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 17 * 0.12,
                    color: EaselColors.inkSoft,
                  ),
                ),
              ),
            ),
          ),
      ];
    }

    // Opened.
    final rest = Offset(m.letterRest.dx, y(m.letterRest.dy));
    final s = m.letterRestScale;
    if (_still) {
      final fade = 1 - _progress(a, 0, 0.4);
      return [
        _centred(
          _perspective(rest.dx, rest.dy, 900, scale: s),
          _envFrame,
          Opacity(opacity: fade, child: Image.asset('assets/easel/letter/envelope_closed.webp')),
        ),
      ];
    }
    final (dropStart, dropEnd) = m.afterTap('envelope_down');
    final drop = 460 * math.pow(_progress(a, dropStart, dropEnd), 2.4).toDouble();
    final env = _perspective(rest.dx, rest.dy + drop, 900, scale: s);
    final (flapStart, flapEnd) = m.afterTap('flap_open');
    final flap = 1 - 1.85 * Curves.easeInOut.transform(_progress(a, flapStart, flapEnd));
    final gone = drop > 440;

    return [
      if (!gone) _centred(env, _envFrame, Image.asset('assets/easel/letter/envelope_back.webp', gaplessPlayback: true)),
      if (!gone)
        _centred(
          env,
          _envFrame,
          Transform(
            // The flap hinges on the envelope's top edge.
            alignment: const Alignment(0, -1 + 2 * 12.3 / 124),
            transform: Matrix4.diagonal3Values(1, flap, 1),
            child: Image.asset('assets/easel/letter/envelope_flap.webp', gaplessPlayback: true),
          ),
        ),
      _paper(a, bottom),
      if (!gone)
        _centred(env, _envFrame, Image.asset('assets/easel/letter/envelope_pocket.webp', gaplessPlayback: true)),
      _seal(a, rest, s),
    ];
  }

  Widget _paper(double a, double bottom) {
    final (_, paperEnd) = m.afterTap('paper');
    final (fadeStart, fadeEnd) = m.afterTap('paper_fade');
    if (a >= fadeEnd) return const SizedBox.shrink();
    final f = m.paper.sample(math.min(a, paperEnd));
    final opacity = f[6] * (1 - _progress(a, fadeStart, fadeEnd));
    if (opacity <= 0) return const SizedBox.shrink();
    final yy = f[2] + bottom * ((f[2] - 400) / 300).clamp(0.0, 1.0);
    final (sinkStart, sinkEnd) = m.afterTap('paper_word_sink');
    final sink = _eased(a, sinkStart, sinkEnd);
    return _centred(
      _perspective(f[1], yy, 1000, rotX: f[4], rotZ: f[5], scale: f[3]),
      const Size(designWidth, 232),
      Opacity(
        opacity: opacity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset('assets/easel/paper/band.webp', fit: BoxFit.fill, gaplessPlayback: true),
            // The word written on the paper, centred: it lifts away as the real one settles.
            Align(
              alignment: const Alignment(0, 0.08),
              child: Opacity(
                opacity: 1 - sink,
                child: Transform.translate(
                  offset: Offset(0, -8 * sink),
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 6 * sink + 0.001, sigmaY: 6 * sink + 0.001),
                    child: Text(widget.word, style: Headword.style.copyWith(fontSize: 40)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The wax seal pops off: up 70, down 300, spinning 420°, fading at the end.
  Widget _seal(double a, Offset rest, double s) {
    final (start, end) = m.afterTap('seal_pop');
    final u = _progress(a, start, end);
    if (u >= 1) return const SizedBox.shrink();
    final centre = rest + (_sealCentre - _envFrame.center(Offset.zero)) * s;
    // A projectile through y = -70 at its peak and +300 at the end.
    final dy = 761.9 * u * u - 461.9 * u;
    final mat = Matrix4.translationValues(centre.dx + 46 * u, centre.dy + dy, 0)
      ..rotateZ(420 * u * math.pi / 180)
      ..scaleByDouble(s, s, 1, 1);
    return _centred(
      mat,
      const Size.square(_sealSize),
      Opacity(
        opacity: 1 - _progress(u, 0.7, 1),
        child: Image.asset('assets/easel/letter/seal.webp', gaplessPlayback: true),
      ),
    );
  }

  // ---- The reveal -----------------------------------------------------------------

  EaselReveal _reveal(double? a) {
    final letters = widget.word.characters.length;
    if (a == null) {
      return EaselReveal(band: 0, stroke: 0, glyphs: List.filled(letters, 0), ipa: 0, learn: 0, tabs: const [0, 0, 0]);
    }
    if (_still) {
      final v = _progress(a, 0, 0.4);
      return EaselReveal(band: v, stroke: v, glyphs: List.filled(letters, v), ipa: v, learn: v, tabs: [v, v, v]);
    }
    final (strokeStart, strokeEnd) = m.afterTap('stroke_sweep');
    final glyphsFrom = m.afterTap('glyphs_from').$1;
    final stagger = m.afterTap('glyph_stagger').$1;
    final glyphDur = m.afterTap('glyph_dur').$1;
    final (ipaStart, ipaEnd) = m.afterTap('ipa');
    final (learnStart, learnEnd) = m.afterTap('learn');
    final navs = _navWindows;
    return EaselReveal(
      band: a >= m.afterTap('band_on').$1 ? 1 : 0,
      stroke: _progress(a, strokeStart, strokeEnd),
      glyphs: [
        for (var i = 0; i < letters; i++) _eased(a, glyphsFrom + i * stagger, glyphsFrom + i * stagger + glyphDur),
      ],
      ipa: _eased(a, ipaStart, ipaEnd),
      learn: _eased(a, learnStart, learnEnd),
      tabs: [for (final (s, e) in navs) _eased(a, s, e)],
    );
  }

  // ---- Helpers ----------------------------------------------------------------------

  /// 0 → 1 → 0 over [period] seconds.
  static double _pulse(double t, double period) => 0.5 - 0.5 * math.cos(2 * math.pi * t / period);

  /// Translate to (cx, cy), then perspective about the element's own centre,
  /// then rotY, rotX, rotZ, scale (the prototype's transform order).
  static Matrix4 _perspective(
    double cx,
    double cy,
    double depth, {
    double rotX = 0,
    double rotY = 0,
    double rotZ = 0,
    double scale = 1,
  }) {
    final p = Matrix4.identity()..setEntry(3, 2, -1 / depth);
    return Matrix4.translationValues(cx, cy, 0)
      ..multiply(p)
      ..rotateY(rotY * math.pi / 180)
      ..rotateX(rotX * math.pi / 180)
      ..rotateZ(rotZ * math.pi / 180)
      ..scaleByDouble(scale, scale, scale, 1);
  }

  /// [child] of [size], centred on the origin, then placed by [m].
  static Widget _centred(Matrix4 m, Size size, Widget child) => Positioned(
    left: 0,
    top: 0,
    child: Transform(
      transform: m,
      child: Transform.translate(
        offset: Offset(-size.width / 2, -size.height / 2),
        child: SizedBox.fromSize(size: size, child: child),
      ),
    ),
  );
}

/// A soft lantern-coloured glow breathing on the seal while the letter waits.
class _SealGlow extends CustomPainter {
  _SealGlow(this.level);
  final double level;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(_sealCentre.dx / _envFrame.width * size.width, _sealCentre.dy / _envFrame.height * size.height);
    const r = 26.0;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [
            EaselColors.lantern.withValues(alpha: 0.2 + 0.45 * level),
            EaselColors.lantern.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r))
        ..blendMode = BlendMode.screen,
    );
  }

  @override
  bool shouldRepaint(_SealGlow old) => old.level != level;
}
