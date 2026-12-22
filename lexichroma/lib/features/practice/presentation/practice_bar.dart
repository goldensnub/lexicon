import 'package:flutter/material.dart';

import '../../../app/l10n.dart';
import '../../../app/theme.dart';
import '../../collection/data/collection_repository.dart';

/// Today's bottom bar: practising is the main action (it's what paints the
/// day); saving is a bookmark and "I know this one" deals a bonus word.
/// Use as `Scaffold.bottomNavigationBar` with `extendBody: true`.
class PinnedPracticeBar extends StatelessWidget {
  const PinnedPracticeBar({
    super.key,
    required this.practised,
    required this.status,
    required this.onPractise,
    required this.onSave,
    required this.onKnow,
  });

  final bool practised;
  final WordStatus? status;
  final VoidCallback onPractise;
  final VoidCallback onSave;
  final VoidCallback onKnow;

  /// Bottom padding a scroll view under this bar needs.
  static double clearance(BuildContext context) {
    final safe = MediaQuery.paddingOf(context).bottom;
    return 16 + 1 + 12 + 48 + 6 + 40 + (safe > 8 ? safe : 8) + 24;
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final saved = status == WordStatus.saved;
    final known = status == WordStatus.known;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IgnorePointer(
          child: Container(
            height: 16,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [p.paper.withValues(alpha: 0), p.paper],
              ),
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(color: p.paper, border: Border(top: BorderSide(color: p.border))),
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 48,
                    child: practised
                        ? OutlinedButton.icon(
                            onPressed: onPractise,
                            icon: Icon(Icons.check_circle, size: 20, color: p.viridian),
                            label: Text(t.practisedToday),
                          )
                        : FilledButton.icon(
                            onPressed: onPractise,
                            icon: const Icon(Icons.brush_outlined, size: 20),
                            label: Text(t.practiseWord),
                          ),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 40,
                    child: Row(
                      children: [
                        Expanded(
                          child: TextButton.icon(
                            onPressed: known ? null : onSave,
                            icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border, size: 18),
                            label: Text(saved ? t.savedInChroma : t.saveToChroma,
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                        ),
                        Expanded(
                          child: TextButton.icon(
                            onPressed: onKnow,
                            icon: Icon(known ? Icons.check_circle : Icons.check_circle_outline, size: 18),
                            label: Text(known ? t.known : t.iKnowThis, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
