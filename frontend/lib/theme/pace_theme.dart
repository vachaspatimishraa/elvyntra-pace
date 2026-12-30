import 'package:material_ui/material_ui.dart';

/// Exact Elvyntra Pace palette from `elvyntra-pace-app-prototype.html`
/// 95% Carbon/Slate/Off-White/Lime base + 5% subtle per-tab accents.
class PaceColors {
  PaceColors._();

  static const carbon = Color(0xFF111827);
  static const lime = Color(0xFFA3E635);
  static const limeInk = Color(0xFF111827);
  static const limeSoft = Color(0xFFBEF264);
  static const limeWashLight = Color(0xFFECFCCB);
  static const limeInkLight = Color(0xFF3F6212);

  static const slate50 = Color(0xFFF8FAFC);
  static const slate100 = Color(0xFFF1F5F9);
  static const slate200 = Color(0xFFE2E8F0);
  static const slate300 = Color(0xFFCBD5E1);
  static const slate400 = Color(0xFF94A3B8);
  static const slate500 = Color(0xFF64748B);
  static const slate600 = Color(0xFF475569);
  static const slate700 = Color(0xFF334155);
  static const slate800 = Color(0xFF1E293B);
  static const slateElevatedDark = Color(0xFF273549);
  static const barTrackDark = Color(0xFF2B3B52);

  // 5% per-tab accents
  static const todoLight = Color(0xFF6366F1);
  static const todoDark = Color(0xFF818CF8);
  static const syllabusLight = Color(0xFF0EA5E9);
  static const syllabusDark = Color(0xFF38BDF8);
  static const systemsLight = Color(0xFFD97706);
  static const systemsDark = Color(0xFFFBBF24);
  static const settingsLight = Color(0xFF4D7C0F);
  static const settingsDark = Color(0xFFA3E635);

  static const dangerLight = Color(0xFFDC2626);
  static const dangerDark = Color(0xFFF87171);

  static Color tabAccent(int index, Brightness b) {
    final d = b == Brightness.dark;
    return switch (index) {
      0 => d ? todoDark : todoLight,
      1 => d ? syllabusDark : syllabusLight,
      2 => d ? systemsDark : systemsLight,
      _ => d ? settingsDark : settingsLight,
    };
  }

  static Color tabSoft(int index, Brightness b) {
    final d = b == Brightness.dark;
    return switch (index) {
      0 => (d ? todoDark : todoLight).withValues(alpha: d ? 0.15 : 0.10),
      1 => (d ? syllabusDark : syllabusLight).withValues(alpha: d ? 0.15 : 0.10),
      2 => (d ? systemsDark : systemsLight).withValues(alpha: d ? 0.14 : 0.10),
      _ => d ? const Color(0x24A3E635) : limeWashLight,
    };
  }
}

/// Custom ThemeExtension exposing exact prototype CSS custom properties cleanly.
@immutable
class PaceTokens extends ThemeExtension<PaceTokens> {
  const PaceTokens({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.surface3,
    required this.text,
    required this.textMuted,
    required this.textSoft,
    required this.border,
    required this.borderStrong,
    required this.limeTint,
    required this.limeText,
    required this.doneBg,
    required this.doneBorder,
    required this.doneText,
    required this.barTrack,
    required this.barFill,
    required this.danger,
    required this.dangerBg,
  });

  final Color bg;
  final Color surface;
  final Color surface2;
  final Color surface3;
  final Color text;
  final Color textMuted;
  final Color textSoft;
  final Color border;
  final Color borderStrong;
  final Color limeTint;
  final Color limeText;
  final Color doneBg;
  final Color doneBorder;
  final Color doneText;
  final Color barTrack;
  final Color barFill;
  final Color danger;
  final Color dangerBg;

  static const light = PaceTokens(
    bg: Color(0xFFF8FAFC),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFF1F5F9),
    surface3: Color(0xFFE2E8F0),
    text: Color(0xFF111827),
    textMuted: Color(0xFF64748B),
    textSoft: Color(0xFF475569),
    border: Color(0x14111827), // rgba(17,24,39,0.08)
    borderStrong: Color(0x29111827), // rgba(17,24,39,0.16)
    limeTint: Color(0xFFECFCCB),
    limeText: Color(0xFF3F6212),
    doneBg: Color(0xFFECFCCB),
    doneBorder: Color(0xFFA3E635),
    doneText: Color(0xFF3F6212),
    barTrack: Color(0xFFE2E8F0),
    barFill: Color(0xFFA3E635),
    danger: Color(0xFFDC2626),
    dangerBg: Color(0x17DC2626),
  );

  static const dark = PaceTokens(
    bg: Color(0xFF111827),
    surface: Color(0xFF1E293B),
    surface2: Color(0xFF273549),
    surface3: Color(0xFF334155),
    text: Color(0xFFF8FAFC),
    textMuted: Color(0xFF94A3B8),
    textSoft: Color(0xFFCBD5E1),
    border: Color(0x1AF8FAFC), // rgba(248,250,252,0.10)
    borderStrong: Color(0x33F8FAFC), // rgba(248,250,252,0.20)
    limeTint: Color(0x24A3E635), // rgba(163,230,53,0.14)
    limeText: Color(0xFFBEF264),
    doneBg: Color(0x2EA3E635), // rgba(163,230,53,0.18)
    doneBorder: Color(0xFFA3E635),
    doneText: Color(0xFFBEF264),
    barTrack: Color(0xFF2B3B52),
    barFill: Color(0xFFA3E635),
    danger: Color(0xFFF87171),
    dangerBg: Color(0x24F87171),
  );

  @override
  PaceTokens copyWith({Color? bg}) => this;

  @override
  PaceTokens lerp(ThemeExtension<PaceTokens>? other, double t) => this;
}

extension PaceTokenX on BuildContext {
  PaceTokens get tk =>
      Theme.of(this).extension<PaceTokens>() ??
      (Theme.of(this).brightness == Brightness.dark ? PaceTokens.dark : PaceTokens.light);
}

class PaceTheme {
  PaceTheme._();

  static ThemeData light() => _build(PaceTokens.light, isDark: false);
  static ThemeData dark() => _build(PaceTokens.dark, isDark: true);

  static ThemeData _build(PaceTokens tk, {required bool isDark}) {
    final scheme = isDark
        ? ColorScheme.dark(
            primary: PaceColors.lime,
            onPrimary: PaceColors.carbon,
            secondary: PaceColors.limeSoft,
            onSecondary: PaceColors.carbon,
            surface: tk.bg,
            onSurface: tk.text,
            onSurfaceVariant: tk.textSoft,
            outline: tk.borderStrong,
            error: tk.danger,
          )
        : ColorScheme.light(
            primary: PaceColors.carbon,
            onPrimary: PaceColors.slate50,
            secondary: PaceColors.limeInkLight,
            onSecondary: Colors.white,
            surface: tk.bg,
            onSurface: tk.text,
            onSurfaceVariant: tk.textSoft,
            outline: tk.borderStrong,
            error: tk.danger,
          );

    return ThemeData(
      useMaterial3: true,
      brightness: scheme.brightness,
      colorScheme: scheme,
      extensions: [tk],
      scaffoldBackgroundColor: tk.bg,
      appBarTheme: AppBarTheme(
        backgroundColor: tk.surface,
        foregroundColor: tk.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.02,
          color: tk.text,
        ),
      ),
      cardTheme: CardThemeData(
        color: tk.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: tk.border, width: 1),
        ),
      ),
      dividerTheme: DividerThemeData(color: tk.border, thickness: 1, space: 1),
      chipTheme: ChipThemeData(
        showCheckmark: false,
        backgroundColor: tk.surface,
        selectedColor: tk.limeTint,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        side: BorderSide(color: tk.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        labelStyle: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: tk.textSoft),
        secondaryLabelStyle: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: tk.limeText),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          textStyle: WidgetStateProperty.all(const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? tk.text : tk.textMuted,
          ),
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? tk.surface : tk.surface2,
          ),
          side: WidgetStateProperty.all(BorderSide(color: tk.border)),
          shape: WidgetStateProperty.all(RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? PaceColors.carbon : Colors.white,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? PaceColors.lime : tk.barTrack,
        ),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tk.surface2,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
        hintStyle: TextStyle(color: tk.textMuted, fontSize: 13),
        labelStyle: TextStyle(color: tk.textSoft, fontSize: 12.5, fontWeight: FontWeight.w600),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(9),
          borderSide: BorderSide(color: tk.borderStrong),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(9),
          borderSide: BorderSide(color: tk.borderStrong),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(9),
          borderSide: const BorderSide(color: PaceColors.lime, width: 1.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          elevation: 0,
          minimumSize: const Size(0, 38),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: tk.text,
          backgroundColor: tk.surface2,
          side: BorderSide(color: tk.border),
          minimumSize: const Size(0, 38),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: tk.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: tk.border),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: tk.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
      ),
      textTheme: TextTheme(
        titleLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: tk.text, letterSpacing: -0.02),
        titleMedium: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: tk.text, letterSpacing: -0.015),
        bodyLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: tk.text, height: 1.45),
        bodyMedium: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w400, color: tk.text, height: 1.45),
        bodySmall: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: tk.textMuted, height: 1.4),
      ),
    );
  }
}
