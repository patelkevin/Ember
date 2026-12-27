import 'package:flutter/material.dart';

import '../../controllers/font_controller.dart';
import 'motion.dart';

/// Material 3 Expressive light and dark theme adapted from the Material Theme
/// Builder export (blue-slate palette with plum tertiary accents).
class AppM3Theme {
  AppM3Theme._();

  static const Color seedColor = Color(0xFF415F91);

  static const ColorScheme _lightScheme = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF415F91),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFD6E3FF),
    onPrimaryContainer: Color(0xFF284777),
    secondary: Color(0xFF565F71),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFDAE2F9),
    onSecondaryContainer: Color(0xFF3E4759),
    tertiary: Color(0xFF705575),
    onTertiary: Color(0xFFFFFFFF),
    tertiaryContainer: Color(0xFFFAD8FD),
    onTertiaryContainer: Color(0xFF573E5C),
    error: Color(0xFFBA1A1A),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFFFDAD6),
    onErrorContainer: Color(0xFF93000A),
    surface: Color(0xFFF9F9FF),
    onSurface: Color(0xFF191C20),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFF3F3FA),
    surfaceContainer: Color(0xFFEDEDF4),
    surfaceContainerHigh: Color(0xFFE7E8EE),
    surfaceContainerHighest: Color(0xFFE2E2E9),
    surfaceDim: Color(0xFFD9D9E0),
    surfaceBright: Color(0xFFF9F9FF),
    onSurfaceVariant: Color(0xFF44474E),
    outline: Color(0xFF74777F),
    outlineVariant: Color(0xFFC4C6D0),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFF2E3036),
    onInverseSurface: Color(0xFFF0F0F7),
    inversePrimary: Color(0xFFAAC7FF),
  );

  static const Color surfaceContainerPlayer = Color(0xFF22242A);

  static const ColorScheme _darkScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFFAAC7FF),
    onPrimary: Color(0xFF0A305F),
    primaryContainer: Color(0xFF284777),
    onPrimaryContainer: Color(0xFFD6E3FF),
    secondary: Color(0xFFBEC6DC),
    onSecondary: Color(0xFF283141),
    secondaryContainer: Color(0xFF3F4759),
    onSecondaryContainer: Color(0xFFDAE2F9),
    tertiary: Color(0xFFDDBCE0),
    onTertiary: Color(0xFF3F2844),
    tertiaryContainer: Color(0xFF573E5C),
    onTertiaryContainer: Color(0xFFFAD8FD),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF690005),
    errorContainer: Color(0xFF93000A),
    onErrorContainer: Color(0xFFFFDAD6),
    surface: Color(0xFF0C0D11),
    onSurface: Color(0xFFE2E2E9),
    surfaceContainerLowest: Color(0xFF08090C),
    surfaceContainerLow: Color(0xFF15171B),
    surfaceContainer: Color(0xFF1E2025),
    surfaceContainerHigh: Color(0xFF2B2D33),
    surfaceContainerHighest: Color(0xFF363840),
    surfaceDim: Color(0xFF0C0D11),
    surfaceBright: Color(0xFF2B2D33),
    onSurfaceVariant: Color(0xFFC4C6D0),
    outline: Color(0xFF8E909A),
    outlineVariant: Color(0xFF363840),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFFE2E2E9),
    onInverseSurface: Color(0xFF15171B),
    inversePrimary: Color(0xFF415F91),
  );

  static ThemeData light([AppFont font = AppFont.googleSans]) =>
      _build(Brightness.light, font);

  static ThemeData dark([AppFont font = AppFont.googleSans]) =>
      _build(Brightness.dark, font);

  static ThemeData _build(Brightness brightness, AppFont font) {
    final scheme = brightness == Brightness.dark ? _darkScheme : _lightScheme;

    final baseTheme = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
    );

    final fontText = font.applyTextTheme(baseTheme.textTheme);
    final expressiveText = fontText.copyWith(
      displayLarge: fontText.displayLarge?.copyWith(
        fontSize: 56,
        fontWeight: FontWeight.w800,
        letterSpacing: -1.0,
        height: 1.05,
        color: scheme.onSurface,
      ),
      displayMedium: fontText.displayMedium?.copyWith(
        fontSize: 32,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
        height: 38 / 32,
        color: scheme.onSurface,
      ),
      displaySmall: fontText.displaySmall?.copyWith(
        fontSize: 36,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
        height: 1.12,
        color: scheme.onSurface,
      ),
      headlineLarge: fontText.headlineLarge?.copyWith(
        fontSize: 28,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        height: 34 / 28,
        color: scheme.onSurface,
      ),
      headlineMedium: fontText.headlineMedium?.copyWith(
        fontSize: 28,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        height: 34 / 28,
        color: scheme.onSurface,
      ),
      headlineSmall: fontText.headlineSmall?.copyWith(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.25,
        height: 28 / 22,
        color: scheme.onSurface,
      ),
      titleLarge: fontText.titleLarge?.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.15,
        height: 26 / 20,
        color: scheme.onSurface,
      ),
      titleMedium: fontText.titleMedium?.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
        height: 22 / 16,
        color: scheme.onSurface,
      ),
      titleSmall: fontText.titleSmall?.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
        height: 20 / 14,
        color: scheme.onSurface,
      ),
      bodyLarge: fontText.bodyLarge?.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w400,
        letterSpacing: 0,
        height: 24 / 16,
        color: scheme.onSurface,
      ),
      bodyMedium: fontText.bodyMedium?.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        letterSpacing: 0.1,
        height: 20 / 14,
        color: scheme.onSurfaceVariant,
      ),
      bodySmall: fontText.bodySmall?.copyWith(
        fontSize: 12,
        fontWeight: FontWeight.w400,
        letterSpacing: 0.2,
        height: 16 / 12,
        color: scheme.onSurfaceVariant,
      ),
      labelLarge: fontText.labelLarge?.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.1,
        height: 20 / 14,
      ),
      labelMedium: fontText.labelMedium?.copyWith(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.2,
        height: 16 / 12,
      ),
      labelSmall: fontText.labelSmall?.copyWith(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.3,
        height: 14 / 12,
      ),
    );

    const pillShape = StadiumBorder();
    final cardShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
    );
    final sheetShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(28),
    );

    return baseTheme.copyWith(
      textTheme: expressiveText,
      scaffoldBackgroundColor: scheme.surface,
      splashFactory: InkSparkle.splashFactory,
      splashColor: scheme.onSurface.withValues(alpha: 0.08),
      highlightColor: scheme.onSurface.withValues(alpha: 0.04),
      hoverColor: scheme.onSurface.withValues(alpha: 0.04),
      focusColor: scheme.onSurface.withValues(alpha: 0.06),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        year2023: false,
        color: scheme.primary,
        linearTrackColor: scheme.secondaryContainer,
        circularTrackColor: scheme.secondaryContainer,
        stopIndicatorColor: scheme.primary,
      ),
      sliderTheme: const SliderThemeData(
        trackShape: RoundedRectSliderTrackShape(),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        shape: cardShape,
        clipBehavior: Clip.antiAlias,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.secondary,
          foregroundColor: scheme.onSecondary,
          shape: pillShape,
          textStyle: expressiveText.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          shape: pillShape,
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: pillShape,
          side: BorderSide(color: scheme.outline),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(shape: pillShape),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.tertiary,
        foregroundColor: scheme.onTertiary,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
      ),
      chipTheme: baseTheme.chipTheme.copyWith(
        shape: pillShape,
        side: BorderSide(color: scheme.outlineVariant),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        shape: sheetShape,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHigh,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(28),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(28),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(28),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        backgroundColor: scheme.surfaceContainer,
        indicatorColor: scheme.secondaryContainer,
        indicatorShape: pillShape,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeThroughPageTransitionsBuilder(),
          TargetPlatform.iOS: FadeThroughPageTransitionsBuilder(),
          TargetPlatform.fuchsia: FadeThroughPageTransitionsBuilder(),
          TargetPlatform.linux: FadeThroughPageTransitionsBuilder(),
          TargetPlatform.macOS: FadeThroughPageTransitionsBuilder(),
          TargetPlatform.windows: FadeThroughPageTransitionsBuilder(),
        },
      ),
    );
  }
}
