import 'package:flutter/material.dart';

/// GitHub label pill, colored from the label's own color like github.com.
class LabelPill extends StatelessWidget {
  const LabelPill({
    super.key,
    required this.name,
    required this.hex,
    required this.dark,
    this.fontSize = 12,
    this.count,
    this.leading,
    this.showName = true,
  });

  final String name;

  /// GitHub label color without `#`; `null` renders a neutral gray pill.
  final String? hex;
  final bool dark;
  final double fontSize;

  /// Shown after the name in a small rounded counter, like GitHub's
  /// "Open 21" count.
  final int? count;

  /// Shown before the name, e.g. an avatar.
  final Widget? leading;

  /// False keeps just [leading] and the count (the name goes in a tooltip
  /// around the pill instead).
  final bool showName;

  static Color _base(String? hex) =>
      Color(int.tryParse('ff${hex ?? '8b949e'}', radix: 16) ?? 0xff8b949e);

  static double _perceived(Color base) {
    final r = (base.r * 255).round();
    final g = (base.g * 255).round();
    final b = (base.b * 255).round();
    return (r * 0.2126 + g * 0.7152 + b * 0.0722) / 255;
  }

  /// Primer dark: [hex] lightened until readable on a dark background.
  static Color _lightened(Color base) {
    final hsl = HSLColor.fromColor(base);
    final lighten = (0.6 - _perceived(base)).clamp(0.0, 1.0);
    return hsl
        .withLightness((hsl.lightness + lighten).clamp(0.0, 1.0))
        .toColor();
  }

  /// The text color on a [hex] pill: an icon in [leading] uses it too.
  static Color foregroundFor(String? hex, {required bool dark}) {
    final base = _base(hex);
    if (dark) return _lightened(base);
    return _perceived(base) > 0.453 ? Colors.black : Colors.white;
  }

  /// [hex] for an icon on the page itself (outside a pill): the pill's
  /// own color, lightened in dark mode like its text.
  static Color iconColorFor(String? hex, {required bool dark}) =>
      dark ? _lightened(_base(hex)) : _base(hex);

  @override
  Widget build(BuildContext context) {
    final base = _base(hex);
    final foreground = foregroundFor(hex, dark: dark);
    final Color background;
    final Color border;
    if (dark) {
      // Primer dark: translucent fill, text lightened until readable.
      background = base.withValues(alpha: 0.18);
      border = foreground.withValues(alpha: 0.3);
    } else {
      background = base;
      border = Colors.transparent;
    }

    // One line; a long name ends in "…" where its pill is given a width.
    final label = Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: foreground,
        fontSize: fontSize,
        fontWeight: FontWeight.w500,
        height: 1.4,
      ),
    );
    final count = this.count;
    final leading = this.leading;
    return Container(
      padding: EdgeInsets.fromLTRB(
        leading == null ? 7 : 2,
        1,
        count == null ? 7 : 2,
        1,
      ),
      decoration: BoxDecoration(
        color: background,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: count == null && leading == null
          ? label
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ?leading,
                if (showName) ...[
                  if (leading != null) const SizedBox(width: 4),
                  // Shrinks (ends in "…") so the count always shows.
                  Flexible(child: label),
                ],
                if (count != null) ...[
                  const SizedBox(width: 4),
                  // Tinted with the label's own text color so it reads on any
                  // label color.
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 3.5),
                    decoration: BoxDecoration(
                      color: foreground.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    // Smaller and regular weight: secondary to the name.
                    child: Text(
                      '$count',
                      style: TextStyle(
                        color: foreground,
                        fontSize: fontSize - 3,
                        fontWeight: FontWeight.w400,
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
