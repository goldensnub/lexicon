/// A calendar day in the user's local time zone, as `YYYY-MM-DD`.
///
/// The old app keyed days in UTC (`toISOString`), so the word changed at
/// 19:00 in Montréal. Lexichroma always uses the local date.
class DayKey implements Comparable<DayKey> {
  DayKey(DateTime date) : date = DateTime(date.year, date.month, date.day);

  factory DayKey.today() => DayKey(DateTime.now());

  factory DayKey.parse(String key) {
    final p = key.split('-').map(int.parse).toList();
    return DayKey(DateTime(p[0], p[1], p[2]));
  }

  final DateTime date;

  DayKey addDays(int days) => DayKey(DateTime(date.year, date.month, date.day + days));

  /// Whole days from [other] to this day (DST-safe: counts calendar days).
  int daysSince(DayKey other) =>
      DateTime.utc(date.year, date.month, date.day)
          .difference(DateTime.utc(other.date.year, other.date.month, other.date.day))
          .inDays;

  @override
  String toString() =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  @override
  bool operator ==(Object other) => other is DayKey && other.date == date;

  @override
  int get hashCode => date.hashCode;

  @override
  int compareTo(DayKey other) => date.compareTo(other.date);
}
