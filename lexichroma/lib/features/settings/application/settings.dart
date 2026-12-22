import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../words/domain/word_entry.dart';

class AppSettings {
  const AppSettings({
    required this.onboarded,
    required this.languages,
    required this.reminderOn,
    required this.reminderTime,
    required this.tiers,
  });

  final bool onboarded;

  /// Language tracks the user follows (at least one).
  final Set<WordLang> languages;
  final bool reminderOn;
  final TimeOfDay reminderTime;

  /// Preferred bonus tier per language, nudged up by "I know this one".
  final Map<WordLang, int> tiers;

  AppSettings copyWith({
    bool? onboarded,
    Set<WordLang>? languages,
    bool? reminderOn,
    TimeOfDay? reminderTime,
    Map<WordLang, int>? tiers,
  }) =>
      AppSettings(
        onboarded: onboarded ?? this.onboarded,
        languages: languages ?? this.languages,
        reminderOn: reminderOn ?? this.reminderOn,
        reminderTime: reminderTime ?? this.reminderTime,
        tiers: tiers ?? this.tiers,
      );
}

class SettingsController extends AsyncNotifier<AppSettings> {
  @override
  Future<AppSettings> build() async {
    final db = ref.watch(localDbProvider);
    final langs = (await db.getSetting('languages'))?.split(',').where((s) => s.isNotEmpty).map(WordLang.parse).toSet();
    final time = (await db.getSetting('reminder_time'))?.split(':').map(int.parse).toList();
    return AppSettings(
      onboarded: await db.getSetting('onboarded') == 'true',
      languages: (langs == null || langs.isEmpty) ? {WordLang.en} : langs,
      reminderOn: await db.getSetting('reminder_on') == 'true',
      reminderTime: time == null ? const TimeOfDay(hour: 8, minute: 30) : TimeOfDay(hour: time[0], minute: time[1]),
      tiers: {for (final l in WordLang.values) l: int.tryParse(await db.getSetting('tier_${l.name}') ?? '') ?? 2},
    );
  }

  Future<void> _save(AppSettings s) async {
    final db = ref.read(localDbProvider);
    await db.setSetting('onboarded', '${s.onboarded}');
    await db.setSetting('languages', s.languages.map((l) => l.name).join(','));
    await db.setSetting('reminder_on', '${s.reminderOn}');
    await db.setSetting('reminder_time', '${s.reminderTime.hour}:${s.reminderTime.minute}');
    for (final e in s.tiers.entries) {
      await db.setSetting('tier_${e.key.name}', '${e.value}');
    }
    state = AsyncData(s);
  }

  // Named `edit` because AsyncNotifier already defines `update`.
  Future<void> edit(AppSettings Function(AppSettings) change) async => _save(change(await future));

  Future<void> toggleLanguage(WordLang lang) => edit((s) {
        final next = {...s.languages};
        next.contains(lang) ? next.remove(lang) : next.add(lang);
        return next.isEmpty ? s : s.copyWith(languages: next);
      });

  /// "I know this one" on a word at or above the current tier → aim one notch harder.
  Future<void> knewWordAtTier(WordLang lang, int tier) => edit((s) {
        final current = s.tiers[lang] ?? 2;
        if (tier < current || current >= 3) return s;
        return s.copyWith(tiers: {...s.tiers, lang: current + 1});
      });
}

final settingsProvider = AsyncNotifierProvider<SettingsController, AppSettings>(SettingsController.new);
