import 'package:flutter/material.dart';

/// GitHub label pill, colored from the label's own color like github.com.
class LabelPill extends StatelessWidget {
  const LabelPill({
    super.key,
    required this.name,
    required this.hex,
    required this.dark,
    this.fontSize = 12,
  });

  final String name;

  /// GitHub label color without `#`; `null` renders a neutral gray pill.
  final String? hex;
  final bool dark;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final base = Color(
      int.tryParse('ff${hex ?? '8b949e'}', radix: 16) ?? 0xff8b949e,
    );
    final r = (base.r * 255).round();
    final g = (base.g * 255).round();
    final b = (base.b * 255).round();
    final perceived = (r * 0.2126 + g * 0.7152 + b * 0.0722) / 255;

    final Color background;
    final Color foreground;
    final Color border;
    if (dark) {
      // Primer dark: translucent fill, text lightened until readable.
      final hsl = HSLColor.fromColor(base);
      final lighten = (0.6 - perceived).clamp(0.0, 1.0);
      final light = hsl
          .withLightness((hsl.lightness + lighten).clamp(0.0, 1.0))
          .toColor();
      background = base.withValues(alpha: 0.18);
      foreground = light;
      border = light.withValues(alpha: 0.3);
    } else {
      background = base;
      foreground = perceived > 0.453 ? Colors.black : Colors.white;
      border = Colors.transparent;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
      decoration: BoxDecoration(
        color: background,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        name,
        style: TextStyle(
          color: foreground,
          fontSize: fontSize,
          fontWeight: FontWeight.w500,
          height: 1.4,
        ),
      ),
    );
  }
}
