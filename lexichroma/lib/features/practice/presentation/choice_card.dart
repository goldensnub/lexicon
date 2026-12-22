import 'package:flutter/material.dart';

import '../../../app/theme.dart';

enum ChoiceState { idle, wrong, right }

/// One answer in a multiple-choice step. A wrong pick greys out (it stays
/// readable); the right one takes the pigment and its [label].
class ChoiceCard extends StatelessWidget {
  const ChoiceCard({
    super.key,
    required this.text,
    required this.state,
    required this.onTap,
    this.label,
    this.serif = true,
  });

  final String text;
  final ChoiceState state;
  final VoidCallback? onTap;

  /// Shown on the right answer ("Misused", "The impostor"…).
  final String? label;

  /// Sentences read best in the serif; short options too.
  final bool serif;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final (border, fill, ink) = switch (state) {
      ChoiceState.idle => (p.border, p.card, p.ink),
      ChoiceState.wrong => (p.border, p.paperDeep, p.muted),
      ChoiceState.right => (p.vermilion, p.vermilion.withValues(alpha: 0.08), p.ink),
    };
    return Semantics(
      button: onTap != null,
      label: [text, ?label].join('. '),
      excludeSemantics: true,
      child: Material(
        color: fill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: border, width: state == ChoiceState.right ? 1.6 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (label != null && state == ChoiceState.right) ...[
                    Text(label!.toUpperCase(), style: LexiText.label(p.vermilion, size: 11)),
                    const SizedBox(height: 4),
                  ],
                  Text(
                    text,
                    style: serif ? LexiText.definition(ink, size: 19) : LexiText.ui(ink, size: 16, weight: FontWeight.w500),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A short explanation under a solved step.
class WhyNote extends StatelessWidget {
  const WhyNote(this.text, {super.key, this.icon = Icons.lightbulb_outline});
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: p.paperDeep, borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: p.sepia),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: LexiText.ui(p.inkSoft, size: 15))),
        ],
      ),
    );
  }
}

/// Progress through a sitting or quiz: one small brushstroke per step.
class StepDots extends StatelessWidget {
  const StepDots({super.key, required this.count, required this.done});
  final int count;
  final int done;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            margin: const EdgeInsets.only(left: 6),
            width: i < done ? 22 : 14,
            height: 8,
            decoration: BoxDecoration(
              color: i < done ? p.ultramarine.withValues(alpha: 0.75) : p.border,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
      ],
    );
  }
}
