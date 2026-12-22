import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/l10n.dart';
import '../../../app/stroke_icons.dart';
import 'easel_paint.dart';

/// The painted tab bar: three 84 × 60 items; the active one sits on a blob
/// of its tab's colour. [reveal] (0 → 1 per item) lets the daily arrival
/// bring the items up into focus one by one.
class EaselTabBar extends StatelessWidget {
  const EaselTabBar({super.key, required this.index, required this.onSelect, this.reveal});
  final int index;
  final ValueChanged<int> onSelect;
  final List<double>? reveal;

  static const itemSize = Size(84, 60);
  static const height = 60.0;

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final items = [(StrokeIcons.easel, t.atelier), (StrokeIcons.book, t.chroma), (StrokeIcons.frame, t.gallery)];
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (var i = 0; i < items.length; i++)
          FocusIn(
            value: reveal?[i] ?? 1,
            blur: 4,
            rise: 10,
            child:
            _TabItem(
              icon: items[i].$1,
              label: items[i].$2,
              color: EaselColors.tabs[i],
              active: i == index,
              seed: 40 + i * 13,
              onTap: () => onSelect(i),
            ),
          ),
      ],
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({
    required this.icon,
    required this.label,
    required this.color,
    required this.active,
    required this.seed,
    required this.onTap,
  });
  final StrokeIcons icon;
  final String label;
  final Color color;
  final bool active;
  final int seed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = active ? EaselColors.ink : EaselColors.muted;
    return Semantics(
      button: true,
      selected: active,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox.fromSize(
          size: EaselTabBar.itemSize,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              if (active)
                Positioned(
                  left: 12,
                  right: 13,
                  top: 10,
                  bottom: 9,
                  child: WashBlob(color: color, seed: seed, opacity: 0.78, wobble: 0.12),
                ),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon == StrokeIcons.book)
                    CustomPaint(size: const Size.square(22), painter: OpenBookGlyph(fg))
                  else
                    StrokeIcon(icon, color: fg, size: 22),
                  const SizedBox(height: 3),
                  Text(label, style: GoogleFonts.karla(fontSize: 13, letterSpacing: 1, color: fg, height: 1.1)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
