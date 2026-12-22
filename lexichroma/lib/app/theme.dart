import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Lexichroma design tokens, from the style tile (Lexichroma style tile canvas).
/// Paper, ink and named historical pigments; each part of speech owns one.
class Palette {
  const Palette._({
    required this.paper,
    required this.card,
    required this.paperDeep,
    required this.ink,
    required this.inkSoft,
    required this.muted,
    required this.border,
    required this.sepia,
    required this.gold,
    required this.ultramarine,
    required this.vermilion,
    required this.viridian,
    required this.ochre,
    required this.roseMadder,
    required this.washBlend,
  });

  final Color paper, card, paperDeep, ink, inkSoft, muted, border, sepia, gold;

  /// Pigments as *text* grades (pass 4.5:1 on paper). Washes use [washOf].
  final Color ultramarine, vermilion, viridian, ochre, roseMadder;

  /// multiply on paper, screen on night paper.
  final BlendMode washBlend;

  static const light = Palette._(
    paper: Color(0xFFF6F1E7),
    card: Color(0xFFFBF8F1),
    paperDeep: Color(0xFFEDE5D5),
    ink: Color(0xFF1F2340),
    inkSoft: Color(0xFF474B66),
    muted: Color(0xFF6B665A),
    border: Color(0xFFE3D9C6),
    sepia: Color(0xFF6E4C36),
    gold: Color(0xFF7A5C17),
    ultramarine: Color(0xFF2E4A9E),
    vermilion: Color(0xFFB23A24),
    viridian: Color(0xFF256656),
    ochre: Color(0xFF8A5F12),
    roseMadder: Color(0xFF9E4058),
    washBlend: BlendMode.multiply,
  );

  static const dark = Palette._(
    paper: Color(0xFF14182A),
    card: Color(0xFF1C2135),
    paperDeep: Color(0xFF232943),
    ink: Color(0xFFEDE6D6),
    inkSoft: Color(0xFFB9B3A4),
    muted: Color(0xFFA39D8F),
    border: Color(0xFF2A3048),
    sepia: Color(0xFFC9A27E),
    gold: Color(0xFFD9B865),
    ultramarine: Color(0xFF8FA6E8),
    vermilion: Color(0xFFEE8A6E),
    viridian: Color(0xFF6FC2A8),
    ochre: Color(0xFFE2B65A),
    roseMadder: Color(0xFFE08AA0),
    washBlend: BlendMode.screen,
  );

  static Palette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  /// Text colour for a part of speech: noun ultramarine, verb vermilion,
  /// adjective viridian, adverb ochre.
  Color posColor(String pos) => switch (pos) {
        'verb' => vermilion,
        'adj' => viridian,
        'adv' => ochre,
        _ => ultramarine,
      };

  /// Brighter wash pigment for a part of speech (painted, never text).
  Color washOf(String pos) => identical(this, dark)
      ? posColor(pos)
      : switch (pos) {
          'verb' => const Color(0xFFD04A30),
          'adj' => const Color(0xFF2D7A68),
          'adv' => const Color(0xFFC9962F),
          _ => const Color(0xFF2E4A9E),
        };
}

/// Type roles: Cormorant Garamond for words, Figtree for interface,
/// Noto Serif for IPA (full phonetic coverage).
class LexiText {
  static TextStyle headword(Color c, {double size = 52}) =>
      GoogleFonts.cormorantGaramond(fontSize: size, fontWeight: FontWeight.w500, height: 1.0, color: c);
  static TextStyle title(Color c, {double size = 32}) =>
      GoogleFonts.cormorantGaramond(fontSize: size, fontWeight: FontWeight.w600, height: 1.1, color: c);
  static TextStyle definition(Color c, {double size = 21}) =>
      GoogleFonts.cormorantGaramond(fontSize: size, height: 1.32, color: c);
  static TextStyle quote(Color c, {double size = 18}) =>
      GoogleFonts.cormorantGaramond(fontSize: size, fontStyle: FontStyle.italic, height: 1.35, color: c);
  static TextStyle ipa(Color c, {double size = 17}) =>
      GoogleFonts.notoSerif(fontSize: size, fontStyle: FontStyle.italic, color: c);
  static TextStyle ui(Color c, {double size = 15, FontWeight weight = FontWeight.w400}) =>
      GoogleFonts.figtree(fontSize: size, fontWeight: weight, color: c);

  /// Tracked uppercase label (12 pt, +14 %).
  static TextStyle label(Color c, {double size = 12}) => GoogleFonts.figtree(
      fontSize: size, fontWeight: FontWeight.w600, letterSpacing: size * 0.14, color: c);
}

ThemeData lexiTheme(Brightness brightness) {
  final p = brightness == Brightness.dark ? Palette.dark : Palette.light;
  final base = ThemeData(brightness: brightness, useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: p.paper,
    colorScheme: ColorScheme.fromSeed(
      seedColor: Palette.light.ultramarine,
      brightness: brightness,
      surface: p.paper,
      onSurface: p.ink,
      primary: p.ink,
      onPrimary: p.paper,
      secondary: p.ultramarine,
      outline: p.border,
    ),
    // google_fonts 9 builds on material_ui, whose TextTheme differs from ThemeData's: use the family name.
    textTheme: base.textTheme.apply(fontFamily: GoogleFonts.figtree().fontFamily, bodyColor: p.ink, displayColor: p.ink),
    dividerColor: p.border,
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.card,
      indicatorColor: p.paperDeep,
      height: 72,
      labelTextStyle: WidgetStatePropertyAll(LexiText.ui(p.ink, size: 12, weight: FontWeight.w600)),
      iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(color: s.contains(WidgetState.selected) ? p.ink : p.muted)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.ink,
        foregroundColor: p.paper,
        minimumSize: const Size(48, 48),
        shape: const StadiumBorder(),
        textStyle: LexiText.ui(p.paper, weight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.ink,
        side: BorderSide(color: p.ink),
        minimumSize: const Size(48, 48),
        shape: const StadiumBorder(),
        textStyle: LexiText.ui(p.ink, weight: FontWeight.w600),
      ),
    ),
  );
}
