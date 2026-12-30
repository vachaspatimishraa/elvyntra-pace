import 'package:material_ui/material_ui.dart';

/// Compact dual-tone `pace.` wordmark for mobile/tablet app bar left corner.
class PaceWordmark extends StatelessWidget {
  const PaceWordmark({super.key, this.height = 22});
  final double height;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Image.asset(
      isDark
          ? 'assets/brand/pace_duotone_dark_transparent.png'
          : 'assets/brand/pace_duotone_light_transparent.png',
      height: height,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      semanticLabel: 'pace.',
    );
  }
}

/// Pure two-color `elvyntra | pace.` wordmark for desktop sidebar (>=1024px).
class ElvyntraPaceFullLogo extends StatelessWidget {
  const ElvyntraPaceFullLogo({super.key, this.height = 18});
  final double height;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Image.asset(
      isDark
          ? 'assets/brand/logo_dark_transparent.png'
          : 'assets/brand/logo_light_transparent.png',
      height: height,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      semanticLabel: 'elvyntra pace.',
    );
  }
}

/// `EP` monogram strictly for app icon, login badge, lock screen, and About.
class PaceAppIcon extends StatelessWidget {
  const PaceAppIcon({super.key, this.size = 52});
  final double size;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.24),
      child: Image.asset(
        isDark
            ? 'assets/brand/elvyntra_pace_icon_dark.jpg'
            : 'assets/brand/elvyntra_pace_icon_light.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        semanticLabel: 'Elvyntra Pace icon',
      ),
    );
  }
}
