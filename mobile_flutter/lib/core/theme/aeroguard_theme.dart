import 'package:flutter/material.dart';

/// Safety colours that are not part of Material's [ColorScheme].
/// One place to change them; every screen reads them from the theme.
@immutable
class SafetyColors extends ThemeExtension<SafetyColors> {
  const SafetyColors({
    required this.safe,
    required this.safeContainer,
    required this.warning,
    required this.warningContainer,
    required this.danger,
    required this.dangerContainer,
    required this.outline,
  });

  final Color safe;
  final Color safeContainer;
  final Color warning;
  final Color warningContainer;
  final Color danger;
  final Color dangerContainer;
  final Color outline;

  /// Warna status diturunkan dengan algoritma tonal M3 (HCT) dari seed tetap,
  /// jadi nada & kontrasnya mengikuti aturan M3 untuk terang maupun gelap.
  /// Hijau/kuning sengaja tidak ikut seed aplikasi: makna status harus tetap.
  /// Merah memakai peran `error` bawaan M3.
  factory SafetyColors.fromScheme(ColorScheme scheme) {
    ColorScheme tonal(Color seed) => ColorScheme.fromSeed(
          seedColor: seed,
          brightness: scheme.brightness,
          dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
        );
    final safe = tonal(const Color(0xFF2E7D32));
    final warn = tonal(const Color(0xFFF9A825));
    return SafetyColors(
      safe: safe.primary,
      safeContainer: safe.primaryContainer,
      warning: warn.primary,
      warningContainer: warn.primaryContainer,
      danger: scheme.error,
      dangerContainer: scheme.errorContainer,
      outline: scheme.outlineVariant,
    );
  }

  @override
  SafetyColors copyWith({
    Color? safe,
    Color? safeContainer,
    Color? warning,
    Color? warningContainer,
    Color? danger,
    Color? dangerContainer,
    Color? outline,
  }) {
    return SafetyColors(
      safe: safe ?? this.safe,
      safeContainer: safeContainer ?? this.safeContainer,
      warning: warning ?? this.warning,
      warningContainer: warningContainer ?? this.warningContainer,
      danger: danger ?? this.danger,
      dangerContainer: dangerContainer ?? this.dangerContainer,
      outline: outline ?? this.outline,
    );
  }

  @override
  SafetyColors lerp(ThemeExtension<SafetyColors>? other, double t) {
    if (other is! SafetyColors) return this;
    return SafetyColors(
      safe: Color.lerp(safe, other.safe, t)!,
      safeContainer: Color.lerp(safeContainer, other.safeContainer, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningContainer: Color.lerp(warningContainer, other.warningContainer, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerContainer: Color.lerp(dangerContainer, other.dangerContainer, t)!,
      outline: Color.lerp(outline, other.outline, t)!,
    );
  }
}

extension SafetyColorsX on BuildContext {
  SafetyColors get safety => Theme.of(this).extension<SafetyColors>()!;
}

class AeroGuardTheme {
  static const _seed = Color(0xFF1B6EF3);
  // Bentuk mengikuti skala M3: kartu = large (16), hero = extra-large (28).
  static final BorderRadius heroRadius = BorderRadius.circular(28);
  static final BorderRadius cardRadius = BorderRadius.circular(16);
  static const Duration expressiveDuration = Duration(milliseconds: 360);
  static const Curve expressiveCurve = Curves.easeOutCubic;

  // Data grafik memakai warna tetap supaya seri yang sama selalu sewarna.
  static const Color tempSeries = Color(0xFFE8710A);
  static const Color flameSeries = Color(0xFFE65100);

  // Tanpa override surface: semua nada diturunkan dari seed oleh M3.
  static ThemeData get light =>
      _build(ColorScheme.fromSeed(seedColor: _seed, brightness: Brightness.light));

  static ThemeData get dark =>
      _build(ColorScheme.fromSeed(seedColor: _seed, brightness: Brightness.dark));

  /// Satu pembangun untuk kedua mode: tombol, input, nav bar, dsb. identik,
  /// hanya palet warnanya yang berbeda (sebelumnya mode gelap kehilangan
  /// gaya tombol/input sehingga tampilannya tidak konsisten).
  static ThemeData _build(ColorScheme scheme) {
    final safety = SafetyColors.fromScheme(scheme);
    final base = ThemeData(
      useMaterial3: true,
      brightness: scheme.brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
    );

    return base.copyWith(
      textTheme: _textTheme(base.textTheme),
      extensions: [safety],
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: base.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          color: scheme.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainer,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: cardRadius),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          textStyle: base.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: const StadiumBorder(),
          side: BorderSide(color: scheme.outlineVariant),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: base.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          textStyle: base.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: false,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: BorderSide(color: scheme.error),
        ),
        labelStyle: base.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 76,
        indicatorColor: scheme.primaryContainer.withValues(
          alpha: scheme.brightness == Brightness.dark ? 0.45 : 0.7,
        ),
        indicatorShape: const StadiumBorder(),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => base.textTheme.labelSmall?.copyWith(
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: states.contains(WidgetState.selected) ? scheme.primary : scheme.onSurfaceVariant,
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          shape: const StadiumBorder(),
          selectedBackgroundColor: scheme.primaryContainer,
          selectedForegroundColor: scheme.primary,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant, thickness: 1, space: 1),
    );
  }

  static TextTheme _textTheme(TextTheme base) {
    // Tight, high-contrast heading scale with tabular figures for live numbers.
    const tabular = [FontFeature.tabularFigures()];
    return base.copyWith(
      displaySmall: base.displaySmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -1, fontFeatures: tabular),
      headlineMedium: base.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.6, fontFeatures: tabular),
      headlineSmall: base.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.4, fontFeatures: tabular),
      titleLarge: base.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2, fontFeatures: tabular),
      titleMedium: base.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      bodyLarge: base.bodyLarge?.copyWith(height: 1.45),
      bodyMedium: base.bodyMedium?.copyWith(height: 1.45),
      labelLarge: base.labelLarge?.copyWith(letterSpacing: 0.1),
      labelSmall: base.labelSmall?.copyWith(letterSpacing: 0.2),
    );
  }
}
