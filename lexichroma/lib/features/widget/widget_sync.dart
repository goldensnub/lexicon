import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

/// One upcoming word as the home-screen widget sees it.
class WidgetWord {
  const WidgetWord({
    required this.date,
    required this.lang,
    required this.word,
    required this.ipa,
    required this.pos,
    required this.gloss,
    required this.rarity,
  });

  final String date; // YYYY-MM-DD, local
  final String lang; // en | fr
  final String word, ipa, pos, gloss, rarity;

  Map<String, dynamic> toJson() => {
        'date': date,
        'lang': lang,
        'word': word,
        'ipa': ipa,
        'pos': pos,
        'gloss': gloss,
        'rarity': rarity,
      };
}

/// Hands the next days' words to the native widget (iOS WidgetKit extension
/// `LexichromaWidget`, via the shared App Group). The widget builds one
/// timeline entry per local midnight, so it turns the page without the app.
class HomeWidgetSync {
  static const appGroupId = 'group.com.lexichroma.app';
  static const dataKey = 'lexichroma_words';
  static const iOSName = 'LexichromaWidget';

  static Future<void> publish(List<WidgetWord> upcoming) async {
    try {
      await HomeWidget.setAppGroupId(appGroupId);
      await HomeWidget.saveWidgetData<String>(dataKey, jsonEncode([for (final w in upcoming) w.toJson()]));
      await HomeWidget.updateWidget(iOSName: iOSName);
    } catch (e) {
      // No widget on this platform yet (Android), or the app group isn't provisioned.
      debugPrint('HomeWidgetSync.publish skipped: $e');
    }
  }
}
