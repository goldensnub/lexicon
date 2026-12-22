import 'package:flutter_test/flutter_test.dart';
import 'package:lexichroma/features/easel/application/sky.dart';

void main() {
  test('the day goes dawn → noon → golden → dusk → night', () {
    final day = DateTime(2026, 6, 21);
    final sun = sunTimes(day);
    DateTime at(double minutes) => day.add(Duration(seconds: (minutes * 60).round()));

    expect(skyAt(at(sun.sunrise - 60)).phase, DayPhase.night);
    expect(skyAt(at(sun.sunrise + 60)).phase, DayPhase.dawn);
    expect(skyAt(at(sun.sunrise + 240)).phase, DayPhase.noon);
    expect(skyAt(at(sun.sunset - 60)).phase, DayPhase.golden);
    expect(skyAt(at(sun.sunset + 30)).phase, DayPhase.dusk);
    expect(skyAt(at(sun.sunset + 120)).phase, DayPhase.night);
  });

  test('a boundary cross-fades over 20 minutes', () {
    final day = DateTime(2026, 3, 1);
    final sunset = sunTimes(day).sunset;
    final at = skyAt(day.add(Duration(seconds: (sunset * 60).round())));
    expect(at.phase, DayPhase.golden);
    expect(at.next, DayPhase.dusk);
    expect(at.mix, closeTo(0.5, 0.01));
    expect(skyAt(day.add(Duration(seconds: ((sunset + 11) * 60).round()))).next, isNull);
  });

  test('summer days are longer than winter days', () {
    final summer = sunTimes(DateTime(2026, 6, 21)), winter = sunTimes(DateTime(2026, 12, 21));
    expect(summer.sunset - summer.sunrise, greaterThan(winter.sunset - winter.sunrise + 180));
  });
}
