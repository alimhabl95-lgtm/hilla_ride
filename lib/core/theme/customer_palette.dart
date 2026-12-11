import 'package:flutter/material.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';

/// Orange and navy palette for the customer application.
class CustomerPalette {
  CustomerPalette._();

  static const background = Color(0xFFFFFBF7);
  static const orange = Color(0xFFF97316);
  static const orangeDark = Color(0xFFEA580C);
  static const navy = Color(0xFF0F172A);
  static const navySecondary = Color(0xFF1E293B);
  static const cardBorder = Color(0xFFFDE6D8);
  static const text = Color(0xFF0F172A);
  static const textSecondary = Color(0xFF475569);
  static const card = Color(0xFFFFFFFF);
}

class CustomerTheme {
  CustomerTheme._();

  static ThemeData get light {
    final base = AppThemeCopy.light(
      primary: CustomerPalette.orange,
      onPrimary: Colors.white,
      secondary: CustomerPalette.navy,
      surface: CustomerPalette.card,
      background: CustomerPalette.background,
      text: CustomerPalette.text,
      border: CustomerPalette.cardBorder,
    );
    return base.copyWith(
      scaffoldBackgroundColor: CustomerPalette.background,
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(54),
          backgroundColor: CustomerPalette.orange,
          foregroundColor: Colors.white,
          disabledBackgroundColor: CustomerPalette.orange.withValues(alpha: 0.55),
          disabledForegroundColor: Colors.white,
          elevation: 0,
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.field),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(54),
          foregroundColor: CustomerPalette.orangeDark,
          side: const BorderSide(color: CustomerPalette.orange, width: 1.5),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.field),
          ),
        ),
      ),
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: CustomerPalette.navy,
        foregroundColor: Colors.white,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: CustomerPalette.orange,
      ),
    );
  }
}

/// Builds the shared light theme with a caller-supplied palette.
class AppThemeCopy {
  AppThemeCopy._();

  static ThemeData light({
    required Color primary,
    required Color onPrimary,
    required Color secondary,
    required Color surface,
    required Color background,
    required Color text,
    required Color border,
  }) {
    final colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: primary,
      onPrimary: onPrimary,
      secondary: secondary,
      onSecondary: Colors.white,
      error: AppBrandAssets.brandDanger,
      onError: Colors.white,
      surface: surface,
      onSurface: text,
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: background,
      dividerColor: border,
      cardTheme: CardThemeData(
        elevation: 0,
        color: surface,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.lg),
          side: BorderSide(color: border),
        ),
      ),
    );
    final textTheme = base.textTheme.apply(
      fontFamily: 'Roboto',
      fontFamilyFallback: const ['Noto Naskh Arabic', 'sans-serif'],
      bodyColor: text,
      displayColor: text,
    );
    return base.copyWith(textTheme: textTheme, primaryTextTheme: textTheme);
  }
}
