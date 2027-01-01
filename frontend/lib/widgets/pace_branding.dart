import 'package:material_ui/material_ui.dart';
import '../theme/pace_theme.dart';

/// Compact dual-tone `pace.` wordmark for mobile/tablet app bar & sidebar.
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

/// New `PC` monogram app icon (matched light & dark geometric mark).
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
            ? 'assets/brand/pace_pc_icon_dark.png'
            : 'assets/brand/pace_pc_icon_light.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        semanticLabel: 'Pace icon',
      ),
    );
  }
}

/// Subtle `powered by elvyntra` attribution line.
class PoweredByElvyntra extends StatelessWidget {
  const PoweredByElvyntra({super.key, this.fontSize = 10.5, this.centered = true});
  final double fontSize;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    return Text(
      'powered by elvyntra',
      textAlign: centered ? TextAlign.center : TextAlign.left,
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.3,
        color: tk.textMuted,
      ),
    );
  }
}

/// Desktop sidebar brand header: `PC` icon + `pace.` + subtle `powered by elvyntra`.
class PaceSidebarBrand extends StatelessWidget {
  const PaceSidebarBrand({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const PaceAppIcon(size: 32),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: const [
              PaceWordmark(height: 17),
              SizedBox(height: 1),
              PoweredByElvyntra(fontSize: 9.5, centered: false),
            ],
          ),
        ),
      ],
    );
  }
}
