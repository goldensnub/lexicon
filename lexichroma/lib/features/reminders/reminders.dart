import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../core/day_key.dart';
import '../../core/local_db.dart';
import '../settings/application/settings.dart';
import '../words/data/word_pools.dart';
import '../words/domain/word_entry.dart';

/// Daily reminder naming the actual word(s) of the day. Words are known in
/// advance (fixed calendar), so we schedule 14 days ahead without a server;
/// iOS keeps at most 64 pending notifications, well above that.
class Reminders {
  Reminders._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static const _daysAhead = 14;

  static Future<void> init() async {
    if (_ready || kIsWeb) return;
    try {
      tzdata.initializeTimeZones();
      final local = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(local.identifier));
    } catch (_) {
      // Unknown zone name: fall back to UTC rather than failing startup.
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        // Permission is asked only when the user turns the reminder on.
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestSoundPermission: false,
          requestBadgePermission: false,
        ),
      ),
    );
    _ready = true;
  }

  /// Asks the OS for permission; returns whether reminders may be shown.
  static Future<bool> requestPermission() async {
    await init();
    if (Platform.isIOS) {
      final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
      return await ios?.requestPermissions(alert: true, sound: true, badge: false) ?? false;
    }
    if (Platform.isAndroid) {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      return await android?.requestNotificationsPermission() ?? false;
    }
    return false;
  }
}

/// Cancels pending reminders, then (if enabled) schedules the next 14 days.
/// [fr] picks the interface language for the title (word content stays in
/// its own language). [spreadMinutes] delays this install's reminder a little
/// past the chosen time, so not every user opens the app (and calls the
/// shared AI quota) in the same minute.
Future<void> rescheduleReminders({
  required AppSettings settings,
  required Map<WordLang, WordPools> pools,
  required bool fr,
  int spreadMinutes = 0,
}) async {
  await Reminders.init();
  final plugin = Reminders._plugin;
  await plugin.cancelAll();
  if (!settings.reminderOn || pools.isEmpty) return;

  final langs = WordLang.values.where((l) => settings.languages.contains(l) && pools.containsKey(l)).toList();
  if (langs.isEmpty) return;
  final now = tz.TZDateTime.now(tz.local);
  final today = DayKey.today();

  for (var i = 0; i < Reminders._daysAhead; i++) {
    final day = today.addDays(i);
    final at = tz.TZDateTime(tz.local, day.date.year, day.date.month, day.date.day,
        settings.reminderTime.hour, settings.reminderTime.minute + spreadMinutes);
    if (!at.isAfter(now)) continue;

    final words = [for (final l in langs) (l, pools[l]!.dailyFor(day))];
    final body = words.length == 1
        ? '${words.first.$2.word} — ${_short(words.first.$2.shortGloss, 110)}'
        : words.map((w) => '${w.$1.name.toUpperCase()} ${w.$2.word}').join(' · ');

    await plugin.zonedSchedule(
      id: i,
      scheduledDate: at,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails('daily_word', 'Word of the day',
            channelDescription: 'Daily reminder with the word of the day'),
        iOS: DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      title: fr ? 'Ton mot du jour' : 'Your word of the day',
      body: body,
    );
  }
}

/// This install's fixed reminder delay, 0–14 minutes, drawn once.
Future<int> reminderSpread(LocalDb db) async {
  const key = 'reminder_spread';
  final stored = int.tryParse(await db.getSetting(key) ?? '');
  if (stored != null) return stored;
  final spread = math.Random().nextInt(15);
  await db.setSetting(key, '$spread');
  return spread;
}

String _short(String s, int max) => s.length <= max ? s : '${s.substring(0, max - 1).trimRight()}…';
