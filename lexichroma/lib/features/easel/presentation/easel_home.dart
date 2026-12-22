import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/l10n.dart';
import '../../../app/providers.dart';
import '../../../app/stroke_icons.dart';
import '../../../app/theme.dart';
import '../../../core/audio.dart';
import '../../atelier/application/hub_stats.dart';
import '../../painting/application/gallery.dart';
import '../../painting/application/painting_providers.dart';
import '../../painting/presentation/painting_canvas.dart';
import '../../painting/presentation/painting_card.dart' show paintedLayers;
import '../../words/application/today_controller.dart';
import '../../words/domain/word_entry.dart';
import '../../words/presentation/lang_toggle.dart';
import '../application/sky.dart';
import 'easel_paint.dart';
import 'easel_tab_bar.dart';
import 'pip.dart';
import 'scene_life.dart';
import 'week_tray.dart';

/// The design's coordinate space: a 390 × 844 screen.
const designWidth = 390.0;
const designHeight = 844.0;

/// The 320 × 223 canvas sits on the easel through this projective transform
/// (the prototype's CSS matrix3d, column-major, origin top-left).
final canvasTransform = Matrix4.fromList(const [
  0.777053, 0.097850, 0, 0.000297, //
  -0.009833, 0.732434, 0, -0.000150,
  0, 0, 1, 0,
  82.779507, 180.963614, 0, 1,
]);
const canvasSize = Size(320, 223);

/// The Easel: the home tab. A watercolour scene that follows the hour, the
/// week's painting on the easel, the week on its tray, and today's word on
/// the paper at the bottom.
///
/// Laid out in design units scaled to the screen width. The scene (backdrop,
/// canvas, tray) hangs from the top; the paper section and the tab bar sit
/// on the bottom, so on a shorter screen the paper covers the easel's legs.
class EaselHome extends ConsumerWidget {
  const EaselHome({
    super.key,
    this.overlay,
    this.underlay,
    this.reveal = const EaselReveal.shown(),
    this.pip = const PipLayer(),
  });

  /// Stacked over the backdrop but under the canvas and easel (Pip's first
  /// stretch of flight), in design units.
  final Widget Function(BuildContext context, double stageHeight)? underlay;

  /// Pip on the canvas (hidden while the daily arrival flies him in).
  final Widget? pip;

  /// Stacked over the whole stage, bottom section included (the arrival).
  final Widget Function(BuildContext context, double stageHeight)? overlay;

  /// How far each part of the bottom section has come into view.
  final EaselReveal reveal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ColoredBox(
      color: EaselColors.paper,
      child: LayoutBuilder(
        builder: (context, box) {
          final s = box.maxWidth / designWidth;
          final h = box.maxHeight / s;
          // The design leaves 47 pt for the status bar; taller insets push the header down.
          final extraTop = ((MediaQuery.paddingOf(context).top / s) - 47).clamp(0.0, 40.0);
          return FittedBox(
            fit: BoxFit.fitWidth,
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: designWidth,
              height: h,
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                removeBottom: true,
                child: _Stage(
                  height: h,
                  extraTop: extraTop,
                  overlay: overlay,
                  underlay: underlay,
                  reveal: reveal,
                  pip: pip,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Visibility (0 → 1) of the bottom section's parts, driven by the daily
/// arrival. All 1 when the home simply shows.
class EaselReveal {
  const EaselReveal({
    required this.band,
    required this.stroke,
    required this.glyphs,
    required this.ipa,
    required this.learn,
    required this.tabs,
  });
  const EaselReveal.shown() : band = 1, stroke = 1, glyphs = null, ipa = 1, learn = 1, tabs = null;

  final double band;

  /// Left-to-right sweep of the brushstroke under the word.
  final double stroke;

  /// Per-letter settle progress, or null when all letters are in place.
  final List<double>? glyphs;
  final double ipa;
  final double learn;

  /// Per tab item, or null when all are in.
  final List<double>? tabs;
}

class _Stage extends ConsumerWidget {
  const _Stage({
    required this.height,
    required this.extraTop,
    required this.overlay,
    required this.underlay,
    required this.reveal,
    required this.pip,
  });
  final Widget? pip;
  final Widget Function(BuildContext context, double stageHeight)? underlay;
  final double height;
  final double extraTop;
  final Widget Function(BuildContext context, double stageHeight)? overlay;
  final EaselReveal reveal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sky = ref.watch(skyProvider);
    final week = ref.watch(hubStatsProvider).value?.week;
    final bottom = height - designHeight; // offset for bottom-anchored parts
    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned(
          key: const ValueKey('backdrop'),
          left: 0,
          top: 0,
          width: designWidth,
          height: designHeight,
          child: _SkyImage(sky: sky, asset: (p) => p.backdrop),
        ),
        Positioned(
          key: const ValueKey('life'),
          left: 0,
          top: 0,
          width: designWidth,
          height: designHeight,
          child: SceneLife(sky: sky),
        ),
        if (underlay != null) Positioned.fill(key: const ValueKey('underlay'), child: underlay!(context, height)),
        if (week != null)
          Positioned(
            key: const ValueKey('canvas'),
            left: 0,
            top: 0,
            child: Transform(
              transform: canvasTransform,
              child: SizedBox.fromSize(
                size: canvasSize,
                child: _CanvasPainting(week: week, sky: sky),
              ),
            ),
          ),
        Positioned(
          key: const ValueKey('lantern'),
          left: 278,
          top: 324,
          width: 24,
          height: 34,
          child: _SkyImage(sky: sky, asset: (p) => p.lantern),
        ),
        if (week != null)
          Positioned.fromRect(
            rect: TrayGeometry.rect,
            child: WeekTray(week: week),
          ),
        if (pip != null)
          Positioned(
            key: const ValueKey('pip'),
            left: 0,
            top: 0,
            width: designWidth,
            height: designHeight,
            child: pip!,
          ),
        Positioned(
          left: 24,
          top: 40 + extraTop,
          right: 70,
          child: _DateLine(dark: sky.main.dark),
        ),
        Positioned(
          right: 14,
          top: 41 + extraTop,
          child: _SettingsButton(dark: sky.main.dark),
        ),
        Positioned(left: 20, top: 92 + extraTop, child: const _SignTag()),
        // The paper: a torn sheet across the bottom, its painted edge at y ≈ 612.
        Positioned(
          left: 0,
          right: 0,
          top: 612 + bottom,
          bottom: 0,
          child: IgnorePointer(
            child: Opacity(
              opacity: reveal.band,
              child: Image.asset('assets/easel/paper/band.webp', fit: BoxFit.fill, gaplessPlayback: true),
            ),
          ),
        ),
        Positioned(
          left: 24,
          top: 674 + bottom,
          width: 216,
          child: _WordBlock(reveal: reveal),
        ),
        Positioned(
          left: 246,
          top: 664 + bottom,
          width: 124,
          height: 60,
          child: _OpenFromCentre(value: reveal.learn, child: const _LearnButton()),
        ),
        Positioned(
          left: 24,
          right: 24,
          bottom: 18,
          height: EaselTabBar.height,
          child: EaselTabBar(
            index: 0,
            reveal: reveal.tabs,
            onSelect: (i) => StatefulNavigationShell.maybeOf(context)?.goBranch(i, initialLocation: i == 0),
          ),
        ),
        if (overlay != null) Positioned.fill(key: const ValueKey('overlay'), child: overlay!(context, height)),
      ],
    );
  }
}

/// One of the five lights' images, cross-fading around each boundary of the day.
class _SkyImage extends StatefulWidget {
  const _SkyImage({required this.sky, required this.asset});
  final Sky sky;
  final String Function(DayPhase) asset;

  @override
  State<_SkyImage> createState() => _SkyImageState();
}

class _SkyImageState extends State<_SkyImage> {
  var _cached = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_cached) return;
    _cached = true;
    for (final p in DayPhase.values) {
      precacheImage(AssetImage(widget.asset(p)), context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sky = widget.sky;
    Widget image(DayPhase p) =>
        Image.asset(widget.asset(p), fit: BoxFit.fill, gaplessPlayback: true, filterQuality: FilterQuality.medium);
    return ExcludeSemantics(
      child: IgnorePointer(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 900),
          child: Stack(
            key: ValueKey(sky.phase),
            fit: StackFit.expand,
            children: [
              image(sky.phase),
              if (sky.next != null) Opacity(opacity: sky.mix, child: image(sky.next!)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Multiply tints that match the canvas paper to each backdrop's light
/// (sampled from the backdrops); night is lit by the lantern instead.
Color _canvasTint(DayPhase p) => switch (p) {
  DayPhase.dawn => const Color(0xFFF8E5DD),
  DayPhase.golden => const Color(0xFFF9E8DA),
  DayPhase.dusk => const Color(0xFFF6EEE2),
  DayPhase.night => const Color(0xFFFFF3DA),
  DayPhase.noon => const Color(0xFFFFFFFF),
};

/// This week's painting on the canvas, each painted day one layer; a newly
/// painted day brushes in while the home is on screen. Taps open the painting.
class _CanvasPainting extends ConsumerWidget {
  const _CanvasPainting({required this.week, required this.sky});
  final List<DayMark> week;
  final Sky sky;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = L10n.of(context);
    final current = ref.watch(galleryProvider).value?.where((w) => w.isCurrent).firstOrNull;
    final revealed = ref.watch(revealedDaysProvider).value;
    if (current == null || revealed == null) return const SizedBox.shrink();
    final painted = paintedLayers(week);
    final animate = painted.difference(revealed).toList()..sort();
    final painting = current.painting;
    final tint = sky.next == null
        ? _canvasTint(sky.phase)
        : Color.lerp(_canvasTint(sky.phase), _canvasTint(sky.next!), sky.mix)!;
    final glow = sky.phase == DayPhase.night
        ? 1 - (sky.next == null ? 0 : sky.mix)
        : (sky.next == DayPhase.night ? sky.mix : 0.0);
    return Semantics(
      button: true,
      label:
          '${t.weeklyPainting}: ${current.signed ? '${painting.artist}, ${painting.title}' : t.unsigned}. '
          '${t.layersPainted(painted.length)}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => context.push('/painting'),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: CustomPaint(
            foregroundPainter: _CanvasLight(tint: tint, glow: glow.toDouble()),
            child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: canvasSize.width,
                height: canvasSize.width / painting.aspectRatio,
                child: PaintingCanvas(
                  painting: painting,
                  painted: painted,
                  animate: animate,
                  onRevealed: (d) => ref.read(revealedDaysProvider.notifier).markRevealed(d),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CanvasLight extends CustomPainter {
  _CanvasLight({required this.tint, required this.glow});
  final Color tint;
  final double glow;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (tint != const Color(0xFFFFFFFF)) {
      canvas.drawRect(
        rect,
        Paint()
          ..color = tint
          ..blendMode = BlendMode.multiply,
      );
    }
    // Edges of the sheet catch less light.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          radius: 0.9,
          colors: [const Color(0x00000000), const Color(0xFF5B4636).withValues(alpha: 0.10)],
        ).createShader(rect)
        ..blendMode = BlendMode.multiply,
    );
    if (glow > 0) {
      final c = Offset(size.width - 18, size.height - 8);
      canvas.drawCircle(
        c,
        260,
        Paint()
          ..shader = RadialGradient(
            colors: [
              EaselColors.lantern.withValues(alpha: 0.6 * glow),
              EaselColors.lantern.withValues(alpha: 0.2 * glow),
              EaselColors.lantern.withValues(alpha: 0),
            ],
            stops: const [0, 0.45, 1],
          ).createShader(Rect.fromCircle(center: c, radius: 260))
          ..blendMode = BlendMode.screen,
      );
    }
  }

  @override
  bool shouldRepaint(_CanvasLight old) => old.tint != tint || old.glow != glow;
}

class _DateLine extends ConsumerWidget {
  const _DateLine({required this.dark});
  final bool dark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(todayProvider);
    final locale = Localizations.localeOf(context).languageCode;
    String date;
    try {
      date = DateFormat('EEEE d', locale).format(day.date);
    } catch (_) {
      date = DateFormat('EEEE d').format(day.date);
    }
    date = date.isEmpty ? date : date[0].toUpperCase() + date.substring(1);
    return Text(
      date,
      maxLines: 1,
      overflow: TextOverflow.fade,
      softWrap: false,
      style: GoogleFonts.cormorantGaramond(
        fontSize: 33,
        fontWeight: FontWeight.w700,
        fontFeatures: const [FontFeature.liningFigures()],
        fontStyle: FontStyle.italic,
        height: 1.15,
        color: dark ? EaselColors.cream : EaselColors.ink,
        shadows: dark ? const [Shadow(color: Color(0x66000000), blurRadius: 6)] : null,
      ),
    );
  }
}

class _SettingsButton extends StatelessWidget {
  const _SettingsButton({required this.dark});
  final bool dark;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: L10n.of(context).settings,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => context.push('/settings'),
      child: SizedBox.square(
        dimension: 44,
        child: Center(
          child: CustomPaint(
            size: const Size.square(24),
            painter: SunGlyph(dark ? EaselColors.cream : EaselColors.ink),
          ),
        ),
      ),
    ),
  );
}

/// While a week's quiz is open (this week's or last week's), a quiet
/// handwritten note under the date leads to it.
class _SignTag extends ConsumerWidget {
  const _SignTag();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final weeks = ref.watch(galleryProvider).value;
    final open = weeks?.where((w) => w.quizOpen).firstOrNull;
    if (open == null) return const SizedBox.shrink();
    final dark = ref.watch(skyProvider.select((s) => s.main.dark));
    final color = dark ? EaselColors.cream : EaselColors.inkSoft;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => context.push('/quiz?week=${open.weekStart}'),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            StrokeIcon(StrokeIcons.feather, color: color, size: 18),
            const SizedBox(width: 6),
            Text(
              L10n.of(context).signThePainting,
              style: GoogleFonts.cormorantGaramond(
                fontSize: 18,
                fontStyle: FontStyle.italic,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The word shown on the paper: today's shared word in the active language.
WordEntry? easelWord(WidgetRef ref) {
  final lang = activeLang(ref);
  return ref.watch(todayWordsProvider(lang)).value?.daily;
}

Color stoneColor(Rarity r) => switch (r) {
  Rarity.literate => const Color(0xFF3E9A7E),
  Rarity.rare => const Color(0xFFD04A30),
  Rarity.deepCut => const Color(0xFF2E4A9E),
};

class _WordBlock extends ConsumerWidget {
  const _WordBlock({required this.reveal});
  final EaselReveal reveal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entry = easelWord(ref);
    if (entry == null) return const SizedBox(height: 70);
    final ipa = entry.ipa.isEmpty ? null : entry.ipa.first.ipa;
    final audio = entry.audio.isEmpty ? null : entry.audio.first.url;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: -8,
              top: -22,
              width: 260,
              height: 80,
              child: WordStroke(color: stoneColor(entry.rarity), sweep: reveal.stroke),
            ),
            Headword(word: entry.word, glyphs: reveal.glyphs),
          ],
        ),
        const SizedBox(height: 2),
        FocusIn(
          value: reveal.ipa,
          blur: 5,
          rise: 10,
          child: Row(
            children: [
              if (ipa != null)
                Flexible(
                  child: Text(
                    ipa.startsWith('/') || ipa.startsWith('[') ? ipa : '/$ipa/',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: LexiText.ipa(
                      EaselColors.ink.withValues(alpha: 0.7),
                      size: 15,
                    ).copyWith(fontStyle: FontStyle.normal),
                  ),
                ),
              if (audio != null) ...[const SizedBox(width: 8), _SpeakerButton(url: audio)],
            ],
          ),
        ),
      ],
    );
  }
}

/// The headword in Cormorant Garamond 36, one glyph per box so the arrival
/// can settle the letters one by one; long words shrink to fit.
class Headword extends StatelessWidget {
  const Headword({super.key, required this.word, this.glyphs});
  final String word;
  final List<double>? glyphs;

  static TextStyle get style =>
      GoogleFonts.cormorantGaramond(fontSize: 36, fontWeight: FontWeight.w500, height: 1.0, color: EaselColors.ink);

  @override
  Widget build(BuildContext context) {
    final letters = word.characters.toList();
    final g = glyphs;
    return Semantics(
      label: word,
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: g == null
            ? Text(word, style: style, maxLines: 1)
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < letters.length; i++) _Glyph(letter: letters[i], value: i < g.length ? g[i] : 1),
                ],
              ),
      ),
    );
  }
}

/// One letter settling: opacity in by 55 %, blur 8 → 0, 12 px down, 1.04 → 1.
class _Glyph extends StatelessWidget {
  const _Glyph({required this.letter, required this.value});
  final String letter;
  final double value;

  @override
  Widget build(BuildContext context) {
    final text = Text(letter, style: Headword.style);
    if (value >= 1) return text;
    final o = (value / 0.55).clamp(0.0, 1.0);
    return Opacity(
      opacity: o,
      child: FocusIn(value: value <= 0 ? 0.001 : value, blur: 8, rise: 12, scaleFrom: 1.04, child: text),
    );
  }
}

/// The painted brushstroke under the headword, in the word's stone colour,
/// swept in left to right with a feathered edge as [sweep] goes 0 → 1.
class WordStroke extends StatelessWidget {
  const WordStroke({super.key, required this.color, this.sweep = 1});
  final Color color;
  final double sweep;

  @override
  Widget build(BuildContext context) {
    if (sweep <= 0) return const SizedBox.shrink();
    // Keep the image's alpha (the brush), paint it in the stone colour, watered down.
    final tone = Color.lerp(color, const Color(0xFFFFFFFF), 0.18)!;
    Widget w = ColorFiltered(
      colorFilter: ColorFilter.matrix([
        0, 0, 0, 0, tone.r * 255, //
        0, 0, 0, 0, tone.g * 255,
        0, 0, 0, 0, tone.b * 255,
        0, 0, 0, 1.9, 0,
      ]),
      child: Image.asset('assets/easel/paper/word_stroke.webp', fit: BoxFit.fill, gaplessPlayback: true),
    );
    w = Opacity(opacity: 0.55, child: w);
    if (sweep < 1) {
      // Opaque to 40 %, clear from 60 %: slide the feather across.
      final shift = -0.6 + 1.6 * sweep; // gradient's 40–60 % band crosses the image
      w = ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => LinearGradient(
          colors: const [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF), Color(0x00FFFFFF)],
          stops: [0, (0.4 + shift).clamp(0, 1), (0.6 + shift).clamp(0, 1), 1],
        ).createShader(r),
        child: w,
      );
    }
    return IgnorePointer(child: w);
  }
}

class _SpeakerButton extends ConsumerWidget {
  const _SpeakerButton({required this.url});
  final String url;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Semantics(
    button: true,
    label: L10n.of(context).listen,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => ref.read(audioPlayerProvider).play(url),
      child: SizedBox.square(
        dimension: 34,
        child: WashBlob(
          color: EaselColors.ochre,
          seed: 7,
          opacity: 0.8,
          wobble: 0.08,
          child: Center(
            child: CustomPaint(size: const Size.square(18), painter: SpeakerGlyph(EaselColors.ink)),
          ),
        ),
      ),
    ),
  );
}

class _LearnButton extends ConsumerWidget {
  const _LearnButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = L10n.of(context);
    return Semantics(
      button: true,
      label: t.learn,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          ref.read(activeLangProvider.notifier).select(activeLang(ref));
          context.push('/today');
        },
        child: WashBlob(
          color: EaselColors.coral,
          seed: 23,
          opacity: 0.62,
          wobble: 0.11,
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CustomPaint(size: const Size.square(20), painter: OpenBookGlyph(EaselColors.ink)),
                const SizedBox(width: 9),
                Text(t.learn, style: GoogleFonts.youngSerif(fontSize: 17.5, color: const Color(0xFF3A2E26), height: 1)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens [child] from its centre: a radial mask growing 0 → 320 %, blur 4 → 0.
class _OpenFromCentre extends StatelessWidget {
  const _OpenFromCentre({required this.value, required this.child});
  final double value;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (value >= 1) return child;
    if (value <= 0) return IgnorePointer(child: Opacity(opacity: 0, child: child));
    final r = 3.2 * value;
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (rect) => RadialGradient(
        radius: r.clamp(0.001, 10),
        colors: const [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
        stops: const [0, 0.7, 1],
      ).createShader(rect),
      child: FocusIn(value: value, blur: 4, rise: 0, child: child),
    );
  }
}
