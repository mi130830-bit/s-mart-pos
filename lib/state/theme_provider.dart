import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../theme/app_theme.dart';
import '../services/customer_display_service.dart';

class ThemeState {
  final ThemeMode themeMode;
  final String fontFamily;
  final AppColorTheme colorTheme;

  ThemeState({
    this.themeMode = ThemeMode.light,
    this.fontFamily = 'Sarabun',
    this.colorTheme = AppColorTheme.classicBlue,
  });

  bool get isDarkMode => themeMode == ThemeMode.dark;

  ThemeState copyWith({
    ThemeMode? themeMode,
    String? fontFamily,
    AppColorTheme? colorTheme,
  }) {
    return ThemeState(
      themeMode: themeMode ?? this.themeMode,
      fontFamily: fontFamily ?? this.fontFamily,
      colorTheme: colorTheme ?? this.colorTheme,
    );
  }
}

final themeProvider = AutoDisposeNotifierProvider<ThemeNotifier, ThemeState>(
  () => ThemeNotifier(),
);

class ThemeNotifier extends AutoDisposeNotifier<ThemeState> {
  static const String colorThemePrefKey = 'app_color_theme';

  @override
  ThemeState build() {
    ref.keepAlive(); // Global state should be kept alive
    _loadTheme();
    return ThemeState();
  }

  Future<void> _loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    final isDark = prefs.getBool('dark_mode') ?? false;
    final fontFamily = prefs.getString('app_font_family') ?? 'Sarabun';
    final colorTheme =
        AppColorTheme.fromKey(prefs.getString(colorThemePrefKey));
    final themeMode = isDark ? ThemeMode.dark : ThemeMode.light;
    state = state.copyWith(
      themeMode: themeMode,
      fontFamily: fontFamily,
      colorTheme: colorTheme,
    );
  }

  void toggleTheme(bool isDark) {
    debugPrint('ThemeNotifier: Toggling theme to isDark=$isDark');
    final themeMode = isDark ? ThemeMode.dark : ThemeMode.light;
    state = state.copyWith(themeMode: themeMode);
    _saveTheme(isDark);
  }

  Future<void> setFontFamily(String family) async {
    state = state.copyWith(fontFamily: family);
    await _saveFont(family);
    try {
      await CustomerDisplayService().reloadSettings();
    } catch (_) {}
  }

  Future<void> setColorTheme(AppColorTheme colorTheme) async {
    state = state.copyWith(colorTheme: colorTheme);
    await _saveColorTheme(colorTheme);
    try {
      await CustomerDisplayService().reloadSettings();
    } catch (_) {}
  }

  Future<void> _saveTheme(bool isDark) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('dark_mode', isDark);
  }

  Future<void> _saveFont(String family) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('app_font_family', family);
  }

  Future<void> _saveColorTheme(AppColorTheme colorTheme) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(colorThemePrefKey, colorTheme.storageKey);
  }
}
