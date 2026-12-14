import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../core/settings_models.dart';

ThemeData oplTheme(AppSettings settings, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final accent = Color(settings.accent).withAlpha(255);
  final onAccent =
      accent.computeLuminance() > .18 ? Colors.black : Colors.white;
  final scheme = ColorScheme.fromSeed(seedColor: accent, brightness: brightness)
      .copyWith(
          surface: dark ? const Color(0xff202020) : const Color(0xfff3f3f3));
  const radius = BorderRadius.all(Radius.circular(6));
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    dividerColor: scheme.onSurface.withValues(alpha: .10),
    appBarTheme: AppBarThemeData(
        centerTitle: false,
        scrolledUnderElevation: 0,
        backgroundColor: Colors.transparent,
        titleTextStyle: TextStyle(
            color: scheme.onSurface,
            fontSize: 23,
            fontWeight: FontWeight.w600)),
    cardTheme: CardThemeData(
        elevation: 0,
        margin: const EdgeInsets.symmetric(vertical: 4),
        color: dark ? const Color(0xff2d2d2d) : const Color(0xfffdfdfd),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: scheme.onSurface.withValues(alpha: .10)))),
    dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
    filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
            backgroundColor: accent,
            foregroundColor: onAccent,
            shape: const RoundedRectangleBorder(borderRadius: radius))),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
            foregroundColor: scheme.onSurface,
            shape: const RoundedRectangleBorder(borderRadius: radius))),
    inputDecorationTheme: const InputDecorationThemeData(
        border: OutlineInputBorder(borderRadius: radius)),
    listTileTheme: const ListTileThemeData(
        minLeadingWidth: 20,
        contentPadding: EdgeInsets.symmetric(horizontal: 14)),
  );
}

class OplBackdrop extends StatelessWidget {
  const OplBackdrop(this.settings, {super.key});
  final AppSettings settings;
  @override
  Widget build(BuildContext context) {
    final sigma = settings.blur.clamp(0, 40).toDouble();
    return ClipRect(
        child: Opacity(
            opacity: settings.imageOpacity.clamp(0, 100) / 100,
            child: ImageFiltered(
                enabled: sigma > 0,
                imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                child: Image.file(File(settings.wallpaper),
                    cacheWidth: 1600,
                    fit: const [
                      BoxFit.cover,
                      BoxFit.contain,
                      BoxFit.fill
                    ][settings.fit.clamp(0, 2)],
                    errorBuilder: (_, __, ___) => const SizedBox.shrink()))));
  }
}
