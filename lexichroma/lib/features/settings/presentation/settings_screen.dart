import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n.dart';
import '../../../app/theme.dart';
import '../../debug/debug_panel.dart';
import '../../reminders/reminders.dart';
import '../../words/domain/word_entry.dart';
import '../application/settings.dart';

const appVersion = 'Lexichroma 1.0.0 · V1';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final settings = ref.watch(settingsProvider).value;
    final controller = ref.read(settingsProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: p.paper,
        surfaceTintColor: Colors.transparent,
        foregroundColor: p.ink,
        title: Text(t.settings, style: LexiText.title(p.ink, size: 28)),
      ),
      body: settings == null
          ? const SizedBox.shrink()
          : ListView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 40),
              children: [
                _SectionLabel(t.languagesFollowed),
                Text(t.languagesHint, style: LexiText.ui(p.inkSoft, size: 14)),
                const SizedBox(height: 8),
                for (final lang in WordLang.values)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(t.langName(lang), style: LexiText.ui(p.ink, size: 16)),
                    value: settings.languages.contains(lang),
                    // The last followed language can't be switched off.
                    onChanged: settings.languages.length == 1 && settings.languages.contains(lang)
                        ? null
                        : (_) => controller.toggleLanguage(lang),
                  ),
                const SizedBox(height: 24),
                _SectionLabel(t.dailyReminder),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(t.dailyReminder, style: LexiText.ui(p.ink, size: 16)),
                  value: settings.reminderOn,
                  onChanged: (on) async {
                    final allowed = !on || await Reminders.requestPermission();
                    await controller.edit((s) => s.copyWith(reminderOn: on && allowed));
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  enabled: settings.reminderOn,
                  title: Text(t.reminderTime, style: LexiText.ui(p.ink, size: 16)),
                  trailing: Text(settings.reminderTime.format(context),
                      style: LexiText.ui(p.inkSoft, size: 16, weight: FontWeight.w600)),
                  onTap: () async {
                    final picked = await showTimePicker(context: context, initialTime: settings.reminderTime);
                    if (picked != null) await controller.edit((s) => s.copyWith(reminderTime: picked));
                  },
                ),
                const SizedBox(height: 24),
                _SectionLabel(t.about),
                Text(t.credits, style: LexiText.definition(p.inkSoft, size: 18)),
                const SizedBox(height: 12),
                Text(appVersion, style: LexiText.ui(p.muted, size: 13)),
                if (kDebugMode) const DebugPanel(),
              ],
            ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text.toUpperCase(), style: LexiText.label(Palette.of(context).muted)),
      );
}
