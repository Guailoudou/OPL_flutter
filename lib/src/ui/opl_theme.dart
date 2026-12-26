import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/platform_support.dart';
import '../core/settings_models.dart';

/// 与 WPF 版 OPL 对齐的 Fluent 风格主题（支持自定义壁纸半透明卡片与深浅色自适应）。
ThemeData oplTheme(AppSettings settings, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final hasWallpaper = settings.wallpaper.isNotEmpty && !PlatformSupport.isWeb;
  final accent = Color(settings.accent).withAlpha(255);
  final onAccent = accent.computeLuminance() > 0.36 ? Colors.black : Colors.white;

  final baseSurface = dark ? const Color(0xff1c1e22) : const Color(0xfff3f4f6);
  final cardSolid = dark ? const Color(0xff1e2128) : const Color(0xffffffff);
  final contentAlpha = (settings.contentOpacity.clamp(15, 95) / 100.0);
  final cardColor = hasWallpaper
      ? cardSolid.withValues(alpha: contentAlpha)
      : (dark
          ? Colors.white.withValues(alpha: 0.045)
          : Colors.white.withValues(alpha: 0.86));
  final borderColor = dark
      ? Colors.white.withValues(alpha: hasWallpaper ? 0.14 : 0.08)
      : Colors.black.withValues(alpha: hasWallpaper ? 0.10 : 0.07);
  final inputFill = dark
      ? Colors.black.withValues(alpha: hasWallpaper ? 0.30 : 0.22)
      : Colors.black.withValues(alpha: 0.04);

  final scheme = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: brightness,
  ).copyWith(
    primary: accent,
    onPrimary: onAccent,
    surface: baseSurface,
    surfaceContainerHighest:
        dark ? const Color(0xff2d313a) : const Color(0xffe9ecf0),
  );

  const btnRadius = BorderRadius.all(Radius.circular(6));
  const cardRadius = BorderRadius.all(Radius.circular(8));

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Colors.transparent,
    dividerColor: borderColor,
    fontFamilyFallback: const ['Microsoft YaHei UI', 'Segoe UI', 'PingFang SC'],
    appBarTheme: AppBarThemeData(
      centerTitle: false,
      scrolledUnderElevation: 0,
      elevation: 0,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 22,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 4),
      color: cardColor,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: cardRadius,
        side: BorderSide(color: borderColor, width: 1),
      ),
    ),
    dialogTheme: DialogThemeData(
      elevation: 4,
      backgroundColor: cardSolid,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(10)),
        side: BorderSide(color: borderColor, width: 1),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: onAccent,
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 0),
        shape: const RoundedRectangleBorder(borderRadius: btnRadius),
        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: scheme.onSurface,
        backgroundColor: dark
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.white.withValues(alpha: 0.72),
        side: BorderSide(color: borderColor, width: 1),
        minimumSize: const Size(0, 34),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
        shape: const RoundedRectangleBorder(borderRadius: btnRadius),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: const RoundedRectangleBorder(borderRadius: btnRadius),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: inputFill,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: btnRadius,
        borderSide: BorderSide(color: borderColor),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: btnRadius,
        borderSide: BorderSide(color: borderColor),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: btnRadius,
        borderSide: BorderSide(color: accent, width: 1.5),
      ),
    ),
    switchTheme: SwitchThemeData(
      trackOutlineColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return Colors.transparent;
        return borderColor;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return accent;
        return dark
            ? Colors.white.withValues(alpha: 0.10)
            : Colors.black.withValues(alpha: 0.12);
      }),
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return onAccent;
        return dark ? Colors.white70 : Colors.white;
      }),
    ),
    listTileTheme: const ListTileThemeData(
      minLeadingWidth: 20,
      contentPadding: EdgeInsets.symmetric(horizontal: 14),
    ),
  );
}

class OplBackdrop extends StatelessWidget {
  const OplBackdrop(this.settings, {super.key});
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    if (PlatformSupport.isWeb || settings.wallpaper.isEmpty) {
      return const SizedBox.shrink();
    }
    final sigma = settings.blur.clamp(0, 40).toDouble();
    return ClipRect(
      child: Opacity(
        opacity: settings.imageOpacity.clamp(0, 100) / 100,
        child: ImageFiltered(
          enabled: sigma > 0,
          imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: Image.file(
            File(settings.wallpaper),
            cacheWidth: 1600,
            fit: const [
              BoxFit.cover,
              BoxFit.contain,
              BoxFit.fill,
            ][settings.fit.clamp(0, 2)],
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}
