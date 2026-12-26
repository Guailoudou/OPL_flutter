import 'url_config.dart';

enum AppThemeMode { system, light, dark }

class AppSettings {
  const AppSettings({
    required this.themeMode,
    required this.coreVersion,
    required this.easytierVersion,
    required this.lastNoticeTime,
    required this.runInBackground,
    required this.askBeforeMinimize,
    required this.useGiteeMirror,
    required this.apiBase,
    required this.autoStart,
    required this.autoStartCore,
    required this.ispWarning,
    this.clearLogs = false,
    this.autoUpdate = false,
    this.fit = 0,
    this.blur = 0,
    this.contentOpacity = 65,
    this.tabOpacity = 45,
    this.imageOpacity = 60,
    this.wallpaper = '',
    this.accent = 0xff0078d4,
    this.dualCoreHostCompat = false,
  });

  final AppThemeMode themeMode;
  final String? coreVersion;
  final String? easytierVersion;
  final String? lastNoticeTime;
  final bool runInBackground;
  final bool askBeforeMinimize;
  final bool useGiteeMirror;
  final String apiBase;
  final bool autoStart;
  final bool autoStartCore;
  final bool ispWarning;
  final bool clearLogs;
  final bool autoUpdate;
  final int fit;
  final int blur;
  final int contentOpacity;
  final int tabOpacity;
  final int imageOpacity;
  final String wallpaper;
  final int accent;
  final bool dualCoreHostCompat;

  factory AppSettings.defaults() {
    return const AppSettings(
      themeMode: AppThemeMode.system,
      coreVersion: null,
      easytierVersion: null,
      lastNoticeTime: null,
      runInBackground: false,
      askBeforeMinimize: true,
      useGiteeMirror: false,
      apiBase: UrlConfig.defaultApiBase,
      autoStart: false,
      autoStartCore: false,
      ispWarning: true,
    );
  }

  AppSettings copyWith({
    AppThemeMode? themeMode,
    String? coreVersion,
    String? easytierVersion,
    String? lastNoticeTime,
    bool? runInBackground,
    bool? askBeforeMinimize,
    bool? useGiteeMirror,
    String? apiBase,
    bool? autoStart,
    bool? autoStartCore,
    bool? ispWarning,
    bool? clearLogs,
    bool? autoUpdate,
    int? fit,
    int? blur,
    int? contentOpacity,
    int? tabOpacity,
    int? imageOpacity,
    String? wallpaper,
    int? accent,
    bool? dualCoreHostCompat,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      coreVersion: coreVersion ?? this.coreVersion,
      easytierVersion: easytierVersion ?? this.easytierVersion,
      lastNoticeTime: lastNoticeTime ?? this.lastNoticeTime,
      runInBackground: runInBackground ?? this.runInBackground,
      askBeforeMinimize: askBeforeMinimize ?? this.askBeforeMinimize,
      useGiteeMirror: useGiteeMirror ?? this.useGiteeMirror,
      apiBase: apiBase ?? this.apiBase,
      autoStart: autoStart ?? this.autoStart,
      autoStartCore: autoStartCore ?? this.autoStartCore,
      ispWarning: ispWarning ?? this.ispWarning,
      clearLogs: clearLogs ?? this.clearLogs,
      autoUpdate: autoUpdate ?? this.autoUpdate,
      fit: fit ?? this.fit,
      blur: blur ?? this.blur,
      contentOpacity: contentOpacity ?? this.contentOpacity,
      tabOpacity: tabOpacity ?? this.tabOpacity,
      imageOpacity: imageOpacity ?? this.imageOpacity,
      wallpaper: wallpaper ?? this.wallpaper,
      accent: accent ?? this.accent,
      dualCoreHostCompat: dualCoreHostCompat ?? this.dualCoreHostCompat,
    );
  }

  static AppThemeMode _themeFromString(String? v) {
    switch (v) {
      case 'light':
        return AppThemeMode.light;
      case 'dark':
        return AppThemeMode.dark;
      case 'system':
      default:
        return AppThemeMode.system;
    }
  }

  static String _themeToString(AppThemeMode m) {
    switch (m) {
      case AppThemeMode.light:
        return 'light';
      case AppThemeMode.dark:
        return 'dark';
      case AppThemeMode.system:
        return 'system';
    }
  }

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    return AppSettings(
      themeMode: _themeFromString(json['themeMode'] as String?),
      coreVersion: json['coreVersion'] as String?,
      easytierVersion: json['easytierVersion'] as String?,
      lastNoticeTime: json['lastNoticeTime'] as String?,
      runInBackground: json['runInBackground'] as bool? ?? false,
      askBeforeMinimize: json['askBeforeMinimize'] as bool? ?? true,
      useGiteeMirror: json['useGiteeMirror'] as bool? ?? false,
      apiBase: json['apiBase'] as String? ?? UrlConfig.defaultApiBase,
      autoStart: json['autoStart'] as bool? ?? false,
      autoStartCore: json['autoStartCore'] as bool? ?? false,
      ispWarning: json['ispWarning'] as bool? ?? true,
      clearLogs: json['clearLogs'] as bool? ?? false,
      autoUpdate: json['autoUpdate'] as bool? ?? false,
      fit: (json['fit'] as int? ?? 0).clamp(0, 2),
      blur: (json['blur'] as int? ?? 0).clamp(0, 40),
      contentOpacity: (json['contentOpacity'] as int? ?? 65).clamp(0, 100),
      tabOpacity: (json['tabOpacity'] as int? ?? 45).clamp(0, 100),
      imageOpacity: (json['imageOpacity'] as int? ?? 60).clamp(0, 100),
      wallpaper: json['wallpaper'] as String? ?? '',
      accent: ((json['accent'] as int? ?? 0xff0078d4) & 0xffffff) | 0xff000000,
      dualCoreHostCompat: json['dualCoreHostCompat'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
        'themeMode': _themeToString(themeMode),
        'coreVersion': coreVersion,
        'easytierVersion': easytierVersion,
        'lastNoticeTime': lastNoticeTime,
        'runInBackground': runInBackground,
        'askBeforeMinimize': askBeforeMinimize,
        'useGiteeMirror': useGiteeMirror,
        'apiBase': apiBase,
        'autoStart': autoStart,
        'autoStartCore': autoStartCore,
        'ispWarning': ispWarning,
        'clearLogs': clearLogs,
        'autoUpdate': autoUpdate,
        'fit': fit,
        'blur': blur,
        'contentOpacity': contentOpacity,
        'tabOpacity': tabOpacity,
        'imageOpacity': imageOpacity,
        'wallpaper': wallpaper,
        'accent': accent,
        'dualCoreHostCompat': dualCoreHostCompat,
      };
}
