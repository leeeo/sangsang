import 'package:flutter/material.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';

abstract final class AppColors {
  static const primary = Color(0xFF285C50);
  static const canvas = Color(0xFFF6F5F0);
  static const ink = Color(0xFF243C34);
  static const muted = Color(0xFF5F7067);
  static const line = Color(0xFFDCE3DC);
  static const soft = Color(0xFFE8EEE7);
  static const sent = Color(0xFF526789);
  static const received = Color(0xFF28675A);
  static const danger = Color(0xFFB33F3D);
  static const recordSkeletonDark = Color(0xFF6D8175);

  static Color sentOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFFB3C6E7)
      : sent;

  static Color receivedOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFFA4CBB3)
      : received;
}

/// 상부상조 테마 = leeeo 공통 테마(`LeeeoTheme`) + 상부상조 팔레트 재정의.
/// 색은 [lightScheme]/[darkScheme], 카드·입력창 등 모양은 `customize`에서 예전 그대로 만든다.
abstract final class AppTheme {
  static final LeeeoThemeConfig config = LeeeoThemeConfig(
    seedColor: AppColors.primary,
    lightScheme: _scheme(Brightness.light),
    darkScheme: _scheme(Brightness.dark),
    customize: _customize,
  );

  static ThemeData get light => LeeeoTheme.light(config);
  static ThemeData get dark => LeeeoTheme.dark(config);

  /// The shared skeleton uses outlineVariant; override it only for its
  /// decorative shapes, without recoloring separators or actual controls.
  static Widget recordSkeleton(BuildContext context, Widget child) {
    final theme = Theme.of(context);
    if (theme.brightness != Brightness.dark) return child;
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(
          outlineVariant: AppColors.recordSkeletonDark,
        ),
      ),
      child: child,
    );
  }

  static ColorScheme _scheme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    return ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      brightness: brightness,
    ).copyWith(
      primary: dark ? const Color(0xFFA4CBB3) : AppColors.primary,
      onPrimary: dark ? const Color(0xFF17231F) : Colors.white,
      primaryContainer: dark ? const Color(0xFF334B40) : AppColors.soft,
      onPrimaryContainer: dark ? const Color(0xFFECF1EA) : AppColors.ink,
      surface: dark ? const Color(0xFF22332C) : Colors.white,
      onSurface: dark ? const Color(0xFFECF1EA) : AppColors.ink,
      onSurfaceVariant: dark ? const Color(0xFFB6C4BA) : AppColors.muted,
      outlineVariant: dark ? const Color(0xFF43554A) : AppColors.line,
      outline: dark ? const Color(0xFF85998A) : const Color(0xFF7B8B80),
      error: dark ? const Color(0xFFFFB4AB) : AppColors.danger,
    );
  }

  /// `base`는 LeeeoTheme이 만든 테마(Material 3, 48dp 터치 규칙, 위 팔레트).
  static ThemeData _customize(ThemeData base, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final scheme = base.colorScheme;
    final canvas = dark ? const Color(0xFF17231F) : AppColors.canvas;
    return base.copyWith(
      scaffoldBackgroundColor: canvas,
      textTheme: base.textTheme.copyWith(
        bodyLarge: base.textTheme.bodyLarge?.copyWith(height: 1.5),
        bodyMedium: base.textTheme.bodyMedium?.copyWith(height: 1.45),
        bodySmall: base.textTheme.bodySmall?.copyWith(height: 1.4),
        titleLarge: base.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: canvas,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LeeeoRadius.medium),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: LeeeoSpace.lg,
          vertical: LeeeoSpace.lg,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(LeeeoRadius.control),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(LeeeoRadius.control),
          borderSide: BorderSide(color: scheme.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(LeeeoRadius.control),
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(LeeeoRadius.control),
          ),
          textStyle: const TextStyle(
            fontSize: LeeeoType.body,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        indicatorColor: scheme.primary.withAlpha(28),
        elevation: 0,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 0,
        highlightElevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LeeeoRadius.control),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        side: BorderSide.none,
        selectedColor: scheme.primary.withAlpha(28),
        padding: const EdgeInsets.all(LeeeoSpace.sm),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LeeeoRadius.control),
        ),
      ),
    );
  }
}
