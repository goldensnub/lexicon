import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/painting_providers.dart';
import '../domain/weekly_painting.dart';

/// The weekly watercolour: paper, then every painted day's layer multiplied on
/// top. Days listed in [animate] are brushed in one after another with the
/// reveal shader, then [onRevealed] reports each one.
class PaintingCanvas extends ConsumerStatefulWidget {
  const PaintingCanvas({
    super.key,
    required this.painting,
    required this.painted,
    this.animate = const [],
    this.onRevealed,
    this.dayDuration = const Duration(milliseconds: 5200),
  });

  final WeeklyPainting painting;

  /// Days with paint, 0 = Monday.
  final Set<int> painted;

  /// Painted days still to brush in, in order.
  final List<int> animate;
  final ValueChanged<int>? onRevealed;
  final Duration dayDuration;

  @override
  ConsumerState<PaintingCanvas> createState() => PaintingCanvasState();
}

class PaintingCanvasState extends ConsumerState<PaintingCanvas> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: widget.dayDuration);
  final List<int> _queue = [];
  final Set<int> _played = {};
  int? _current;
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    _enqueue(widget.animate);
  }

  @override
  void didUpdateWidget(PaintingCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.painting.id != widget.painting.id) {
      _controller.stop();
      _queue.clear();
      _played.clear();
      _current = null;
    }
    _enqueue(widget.animate);
  }

  @override
  void dispose() {
    _controller.dispose();
    _shader?.dispose();
    super.dispose();
  }

  /// Brushes [days] in again from blank paper (the painting screen's replay).
  void replay(List<int> days) {
    _controller.stop();
    setState(() {
      _current = null;
      _queue
        ..clear()
        ..addAll(days);
    });
    _next();
  }

  void _enqueue(Iterable<int> days) {
    final fresh = days.where((d) => widget.painted.contains(d) && d != _current && !_queue.contains(d) && !_played.contains(d));
    if (fresh.isEmpty) return;
    _queue.addAll(fresh);
    WidgetsBinding.instance.addPostFrameCallback((_) => _next());
  }

  bool get _ready =>
      ref.read(paintingImagesProvider(widget.painting)).hasValue && ref.read(revealShaderProvider).hasValue;

  Future<void> _next() async {
    if (!mounted || _current != null || _queue.isEmpty || !_ready) return;
    final day = _queue.removeAt(0);
    setState(() => _current = day);
    try {
      await _controller.forward(from: 0).orCancel;
    } on TickerCanceled {
      return; // replaced by a replay or disposed
    }
    if (!mounted || _current != day) return;
    _played.add(day);
    setState(() => _current = null);
    widget.onRevealed?.call(day);
    _next();
  }

  @override
  Widget build(BuildContext context) {
    final images = ref.watch(paintingImagesProvider(widget.painting));
    final program = ref.watch(revealShaderProvider);
    // Start the queue once assets arrive.
    ref.listen(paintingImagesProvider(widget.painting), (_, _) => _next());
    ref.listen(revealShaderProvider, (_, _) => _next());

    return AspectRatio(
      aspectRatio: widget.painting.aspectRatio,
      child: switch ((images.value, program.value)) {
        (final PaintingImages img, final ui.FragmentProgram prog) => CustomPaint(
            painter: _PaintingPainter(
              paper: widget.painting.paper,
              images: img,
              done: widget.painted.where((d) => d != _current && !_queue.contains(d)).toList()..sort(),
              current: _current,
              progress: _controller,
              shader: _shader ??= prog.fragmentShader(),
            ),
          ),
        _ => ColoredBox(color: widget.painting.paper),
      },
    );
  }
}

class _PaintingPainter extends CustomPainter {
  _PaintingPainter({
    required this.paper,
    required this.images,
    required this.done,
    required this.current,
    required this.progress,
    required this.shader,
  }) : super(repaint: progress);

  static const _edge = 0.05; // matches EDGE in watercolor_reveal.frag

  final Color paper;
  final PaintingImages images;
  final List<int> done;
  final int? current;
  final Animation<double> progress;
  final ui.FragmentShader shader;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = paper);
    final layerPaint = Paint()
      ..blendMode = BlendMode.multiply
      ..filterQuality = FilterQuality.medium;
    for (final d in done) {
      final img = images.layers[d];
      canvas.drawImageRect(img, Offset.zero & Size(img.width.toDouble(), img.height.toDouble()), rect, layerPaint);
    }
    final day = current;
    if (day == null) return;
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, progress.value * (1 + _edge))
      ..setImageSampler(0, images.layers[day], filterQuality: FilterQuality.medium)
      ..setImageSampler(1, images.times[day], filterQuality: FilterQuality.medium);
    canvas.drawRect(rect, Paint()
      ..shader = shader
      ..blendMode = BlendMode.multiply);
  }

  @override
  bool shouldRepaint(_PaintingPainter old) =>
      old.images != images || old.current != current || old.paper != paper || !_sameDays(old.done, done);

  static bool _sameDays(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
