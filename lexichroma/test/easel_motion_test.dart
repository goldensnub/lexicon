import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lexichroma/features/easel/application/easel_motion.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the motion data loads and reads as the spec describes', () async {
    final m = await EaselMotion.load(rootBundle);
    expect(m.perch, const Offset(200, 73));
    expect(m.idle.loop, 96);
    final (start, facing) = m.idle.placeAt(0);
    expect(start, const Offset(200, 73));
    expect(facing, 1);
    // He turns round on a hop at ~16.16 s.
    expect(m.idle.placeAt(16.5).$2, -1);
    // Pose windows.
    final (b0, b1) = m.idle.blink.first;
    expect(m.idle.poseAt((b0 + b1) / 2), PipPose.blink);
    expect(m.idle.poseAt(0.2), PipPose.open);
    expect(m.flight.duration, closeTo(4.8, 0.01));
    expect(m.afterTap('band_on').$1, closeTo(3.45, 0.001));
  });

  test('frames interpolate and clamp', () {
    final f = Frames([
      [0, 0, 10],
      [1, 10, 20],
    ]);
    expect(f.sample(0.5), [0.5, 5, 15]);
    expect(f.sample(-1), [0, 0, 10]);
    expect(f.sample(2), [1, 10, 20]);
  });
}
