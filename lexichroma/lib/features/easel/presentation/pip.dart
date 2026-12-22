import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/easel_motion.dart';
import '../application/sky.dart';

/// Pip on screen is a 128 px box; his sprites are drawn in a 200-unit box
/// with 24 units of bleed, so one sprite unit is 0.64 px.
abstract final class PipSize {
  static const box = 128.0;
  static const unit = box / 200;
  static const bleed = 24 * unit;
  static const image = 248 * unit;

  /// A point given in sprite units (0–200 box) as an [Alignment] on the image.
  static Alignment pivot(double sx, double sy) =>
      Alignment(((sx + 24) * unit / image) * 2 - 1, ((sy + 24) * unit / image) * 2 - 1);

  /// His feet (50 % x, 94 % y): squash, stretch and breathing happen about them.
  static final feet = pivot(100, 188);

  /// The head tilt turns about (110, 120).
  static final neck = pivot(110, 120);
}

/// One frame of Pip: [pose] with its top-left at [topLeft] (design units).
/// [facing] -1 mirrors him; [rotation] (degrees) and [scale] apply about
/// [pivot] in sprite space, before the mirror.
class PipSprite extends StatelessWidget {
  const PipSprite({
    super.key,
    required this.pose,
    required this.topLeft,
    this.facing = 1,
    this.rotation = 0,
    this.scale = const Offset(1, 1),
    this.pivot = Alignment.center,
  });

  final PipPose pose;
  final Offset topLeft;
  final double facing;
  final double rotation;
  final Offset scale;
  final Alignment pivot;

  @override
  Widget build(BuildContext context) {
    Widget img = Image.asset(
      pose.asset,
      width: PipSize.image,
      height: PipSize.image,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
    );
    if (rotation != 0 || scale != const Offset(1, 1)) {
      img = Transform(
        alignment: pivot,
        transform: Matrix4.identity()
          ..rotateZ(rotation * math.pi / 180)
          ..scaleByDouble(scale.dx, scale.dy, 1, 1),
        child: img,
      );
    }
    if (facing < 0) {
      img = Transform(alignment: Alignment.center, transform: Matrix4.diagonal3Values(-1, 1, 1), child: img);
    }
    return Positioned(
      left: topLeft.dx - PipSize.bleed,
      top: topLeft.dy - PipSize.bleed,
      width: PipSize.image,
      height: PipSize.image,
      child: img,
    );
  }
}

/// Loads every Pip sprite once so pose swaps never flash.
void precachePip(BuildContext context) {
  for (final p in PipPose.values) {
    precacheImage(AssetImage(p.asset), context);
  }
}

/// Pip living on the canvas: by day the 96 s idle loop (blinks, head tilts,
/// wing beats, hops, turns, walks along the top of the canvas); at night
/// asleep on the right perch, breathing in stop-motion. A tap by day makes
/// him beat his wings and look pleased.
///
/// [idleDelay]: how long he stays still, perched, before the loop starts
/// (the daily arrival hands over with ~15 s).
class PipLayer extends ConsumerStatefulWidget {
  const PipLayer({super.key, this.idleDelay = Duration.zero});
  final Duration idleDelay;

  @override
  ConsumerState<PipLayer> createState() => _PipLayerState();
}

class _PipLayerState extends ConsumerState<PipLayer> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  Duration _now = Duration.zero;
  Duration? _pokedAt;
  var _precached = false;

  static const _sleepCycle = 2.4;

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_precached) {
      _precached = true;
      precachePip(context);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) => setState(() => _now = elapsed);

  double get _seconds => _now.inMicroseconds / 1e6;

  @override
  Widget build(BuildContext context) {
    final motion = ref.watch(easelMotionProvider).value;
    final asleep = ref.watch(skyProvider.select((s) => s.main == DayPhase.night));
    if (motion == null) return const SizedBox.shrink();
    final still = MediaQuery.disableAnimationsOf(context);
    final perch = motion.idle.position.rows.first;

    if (asleep) {
      // Two poses, 1.2 s each: the in-breath stretches him wider and lower.
      final inBreath = !still && (_seconds % _sleepCycle) >= _sleepCycle / 2;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          PipSprite(
            pose: PipPose.sleep,
            topLeft: motion.perch,
            scale: inBreath ? const Offset(1.025, 0.975) : const Offset(1, 1),
            pivot: PipSize.feet,
          ),
        ],
      );
    }

    final idle = motion.idle;
    final t = still ? 0.0 : math.max(0.0, _seconds - widget.idleDelay.inMicroseconds / 1e6) % idle.loop;
    var (topLeft, facing) = idle.placeAt(t);
    if (still) (topLeft, facing) = (Offset(perch[1], perch[2]), perch[3]);
    var pose = still ? PipPose.open : idle.poseAt(t);

    // Poked: three wing beats (0.11 s a pose), then a pleased face.
    final poked = _pokedAt;
    if (poked != null && !still) {
      final since = (_now - poked).inMicroseconds / 1e6;
      if (since < 0.66) {
        pose = (since / 0.11).floor().isEven ? PipPose.wingsUp : PipPose.wingsDown;
      } else if (since < 1.5) {
        pose = PipPose.blink;
      } else {
        _pokedAt = null;
      }
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        PipSprite(
          pose: pose,
          topLeft: topLeft,
          facing: facing,
          rotation: pose == PipPose.tilt ? -7 : 0,
          pivot: PipSize.neck,
        ),
        Positioned(
          left: topLeft.dx + 20,
          top: topLeft.dy + 10,
          width: PipSize.box - 40,
          height: PipSize.box - 10,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => setState(() => _pokedAt = _now),
            child: Semantics(label: 'Pip', child: const SizedBox.expand()),
          ),
        ),
      ],
    );
  }
}
