import 'package:flutter_test/flutter_test.dart';
import 'package:lexichroma/core/day_key.dart';

void main() {
  test('DayKey uses the local calendar date and counts whole days', () {
    final start = DayKey.parse('2026-01-01');
    final day = DayKey(DateTime(2026, 3, 29, 23, 59)); // across a DST change
    expect('$day', '2026-03-29');
    expect(day.daysSince(start), 87);
    expect(start.addDays(365).toString(), '2027-01-01');
  });
}
