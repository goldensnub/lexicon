import 'package:flutter/widgets.dart';

import '../features/words/domain/word_entry.dart';

/// UI strings. The interface follows the device language (French if the
/// device is French, English otherwise). Word content always stays in the
/// word's own language track, whatever the interface language.
class L10n {
  const L10n._(this.fr);
  final bool fr;

  static L10n of(BuildContext context) => L10n._(Localizations.localeOf(context).languageCode == 'fr');

  String _(String en, String frText) => fr ? frText : en;

  // Navigation
  String get today => _('Today', 'Aujourd’hui');
  String get chroma => _('Chroma', 'Chroma');
  String get settings => _('Settings', 'Réglages');

  // Language tracks (named in the interface language)
  String langName(WordLang l) => switch (l) {
        WordLang.en => _('English', 'Anglais'),
        WordLang.fr => _('French', 'Français'),
      };
  String langShort(WordLang l) => l.name.toUpperCase();

  // Today
  String get wordOfTheDay => _('Word of the day', 'Mot du jour');
  String get bonusWord => _('Your bonus word', 'Ton mot bonus');
  String get saveToChroma => _('Save to my Chroma', 'Ajouter à mon Chroma');
  String get savedInChroma => _('Saved', 'Ajouté');
  String get iKnowThis => _('I know this one', 'Je le connais');
  String get known => _('Known', 'Connu');
  String get alreadyKnown => _('Already in your Chroma as known.', 'Déjà connu, dans ton Chroma.');
  String get noMoreBonus => _('That was the last bonus word for now.', 'C’était le dernier mot bonus pour l’instant.');
  String get playPronunciation => _('Play pronunciation', 'Écouter la prononciation');
  String get etymology => _('Etymology', 'Étymologie');
  String get synonyms => _('Synonyms', 'Synonymes');
  String get antonyms => _('Antonyms', 'Antonymes');
  String get sourceCredit => _('Wiktionary · CC BY-SA 4.0', 'Wiktionnaire · CC BY-SA 4.0');

  /// Rarity grade label, e.g. "Lapis · deep cut".
  String rarity(Rarity r) => switch (r) {
        Rarity.literate => _('Malachite · literate', 'Malachite · lettré'),
        Rarity.rare => _('Cinnabar · rare', 'Cinabre · rare'),
        Rarity.deepCut => _('Lapis · deep cut', 'Lapis · introuvable'),
      };

  // Chroma
  String get filterAll => _('All', 'Tous');
  String get filterSaved => _('Saved', 'Ajoutés');
  String get filterKnown => _('Known', 'Connus');
  String get filterSeen => _('Seen', 'Vus');
  String collectionCount(int words, int known) => fr
      ? '$words mot${words > 1 ? 's' : ''} · $known connu${known > 1 ? 's' : ''}'
      : '$words word${words == 1 ? '' : 's'} · $known known';
  String get emptyChroma => _(
      'Your Chroma is still blank paper. Words you meet, save or know will gather here.',
      'Ton Chroma est encore une feuille blanche. Les mots rencontrés, ajoutés ou connus viendront s’y poser.');

  // Settings & onboarding
  String get languagesFollowed => _('Languages you follow', 'Langues suivies');
  String get languagesHint => _('Each language is its own track: its own daily word and collection.',
      'Chaque langue est un parcours à part : son mot du jour, sa collection.');
  String get dailyReminder => _('Daily reminder', 'Rappel quotidien');
  String get reminderTime => _('Reminder time', 'Heure du rappel');
  String get about => _('About', 'À propos');
  String get credits => _(
      'Definitions from Wiktionary (CC BY-SA 4.0) via kaikki.org. Word frequencies from wordfreq.',
      'Définitions du Wiktionnaire (CC BY-SA 4.0) via kaikki.org. Fréquences des mots : wordfreq.');
  String get onboardingTitle => _('Words, in full colour.', 'Des mots en couleur.');
  String get onboardingBody => _('One rare word a day, in English, in French, or both.',
      'Un mot rare par jour, en anglais, en français, ou les deux.');
  String get start => _('Start', 'Commencer');

  // Atelier (home hub)
  String get atelier => _('Atelier', 'Atelier');
  String daysPainted(int n) => fr
      ? '$n jour${n > 1 ? 's' : ''} peint${n > 1 ? 's' : ''} cette semaine'
      : '$n day${n == 1 ? '' : 's'} painted this week';
  String get thisWeek => _('This week', 'Cette semaine');

  /// Monday-first single-letter day initials.
  List<String> get dayInitials =>
      fr ? const ['L', 'M', 'M', 'J', 'V', 'S', 'D'] : const ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  List<String> get dayShort => fr
      ? const ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim']
      : const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  String streakLine(int current, int best) =>
      fr ? 'Série $current · record $best' : 'Streak $current · best $best';
  String get paintTodayPrompt => _('Save or know today’s word to paint today.',
      'Ajoute ou reconnais le mot du jour pour peindre aujourd’hui.');
  String get todayPainted => _('Today is painted.', 'Aujourd’hui est peint.');
  String dayStatus(bool painted, bool isToday, bool isFuture) => switch ((painted, isToday, isFuture)) {
        (true, _, _) => _('painted', 'peint'),
        (false, true, _) => _('today, not painted yet', 'aujourd’hui, pas encore peint'),
        (false, _, true) => _('to come', 'à venir'),
        _ => _('missed', 'manqué'),
      };
  String get todaysWords => _('Today’s words', 'Mots du jour');
  String get statusNew => _('New', 'Nouveau');
  String get statusSaved => _('Saved', 'Ajouté');
  String get statusKnown => _('Known', 'Connu');
  String bonusCount(int n) => fr ? '+$n bonus' : '+$n bonus';
  String get yourChroma => _('Your Chroma', 'Ton Chroma');
  String get wordsMet => _('words met', 'mots rencontrés');
  String get wordsKnown => _('known', 'connus');
  String get bestStreak => _('best streak', 'meilleure série');
  String get thisWeeksWords => _('This week’s words', 'Les mots de la semaine');
  String get practiceTitle => _('Review your words', 'Réviser tes mots');
  String get practiceBody => _('2 minutes · deepens their wash', '2 minutes · approfondit leur lavis');
  String get soon => _('Soon', 'Bientôt');
  String get hubError => _('The atelier is still drying. Try again.', 'L’atelier sèche encore. Réessaie.');
  String get retry => _('Try again', 'Réessayer');

  // Weekly painting
  String get weeklyPainting => _('This week’s painting', 'La peinture de la semaine');
  String layersPainted(int n) => fr ? '$n couche${n > 1 ? 's' : ''} sur 7' : '$n of 7 layers';
  String get paintingComplete => _('Complete', 'Achevée');
  String get paintingBlank =>
      _('Each day you paint adds a layer. By Sunday, the painting is whole.',
          'Chaque jour peint ajoute une couche. Dimanche, la peinture est entière.');
  String get paintingMissedNote =>
      _('A missed day leaves its layer unpainted: the painting stays lighter there.',
          'Un jour manqué laisse sa couche vierge : la peinture reste plus claire à cet endroit.');
  String get replayWeek => _('Replay the week', 'Rejouer la semaine');
  String get fromTheCollection => _('Public domain', 'Domaine public');
  String get gallery => _('Gallery', 'Galerie');
  String get onTheEasel => _('On the easel', 'Sur le chevalet');
  String get finishedWeeks => _('Past weeks', 'Semaines passées');
  String get galleryEmpty => _('Each finished week hangs here, painted as far as you took it.',
      'Chaque semaine terminée est accrochée ici, peinte aussi loin que tu l’as menée.');
  String galleryStats(int begun, int complete) => fr
      ? '$begun peinture${begun > 1 ? 's' : ''} commencée${begun > 1 ? 's' : ''} · $complete achevée${complete > 1 ? 's' : ''}'
      : '$begun painting${begun == 1 ? '' : 's'} begun · $complete complete';
  String get nextLayerToday => _('Today’s layer is waiting: save or know a word.',
      'La couche du jour t’attend : ajoute ou reconnais un mot.');
  String get nextLayerTomorrow => _('Today’s layer is down. Next one tomorrow.',
      'La couche du jour est posée. La suivante demain.');
  String dayLayer(int i) => fr ? 'Couche ${i + 1}' : 'Layer ${i + 1}';

  // Notification (title / body use the word itself)
  String get reminderTitle => _('Your word of the day', 'Ton mot du jour');
}

/// Part-of-speech names, in the *word's* language.
String posName(String pos, WordLang lang) => switch ((pos, lang)) {
      ('noun', WordLang.en) => 'noun',
      ('verb', WordLang.en) => 'verb',
      ('adj', WordLang.en) => 'adjective',
      ('adv', WordLang.en) => 'adverb',
      ('noun', WordLang.fr) => 'nom',
      ('verb', WordLang.fr) => 'verbe',
      ('adj', WordLang.fr) => 'adjectif',
      ('adv', WordLang.fr) => 'adverbe',
      _ => pos,
    };
