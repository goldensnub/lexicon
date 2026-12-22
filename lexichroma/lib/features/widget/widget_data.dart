import '../../app/l10n.dart';
import '../../core/day_key.dart';
import '../words/data/word_pools.dart';
import '../words/domain/word_entry.dart';
import 'widget_sync.dart';

/// Upcoming shared words for the home-screen widget: [days] days from today
/// for every followed language, so the widget can roll over at midnight
/// without the app being opened.
List<WidgetWord> upcomingWidgetWords({
  required Set<WordLang> languages,
  required Map<WordLang, WordPools> pools,
  int days = 14,
}) {
  final today = DayKey.today();
  return [
    for (var i = 0; i < days; i++)
      for (final lang in WordLang.values)
        if (languages.contains(lang) && pools[lang] != null)
          _toWidgetWord(today.addDays(i), lang, pools[lang]!.dailyFor(today.addDays(i))),
  ];
}

WidgetWord _toWidgetWord(DayKey day, WordLang lang, WordEntry e) {
  final gloss = e.shortGloss;
  return WidgetWord(
    date: '$day',
    lang: lang.name,
    word: e.word,
    ipa: e.ipa.isEmpty ? '' : e.ipa.first.ipa,
    pos: posName(e.primaryPos, lang),
    gloss: gloss.length <= 140 ? gloss : '${gloss.substring(0, 139).trimRight()}…',
    rarity: e.rarity.stone,
  );
}
