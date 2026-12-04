import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/session_controller.dart';
import 'theme_settings.dart';

const _themeKey = 'dockyard.theme.v1';

/// Owns the app-wide background and accent selection.
class ThemeController extends StateNotifier<AppThemeState> {
  ThemeController(this._preferences) : super(_load(_preferences));

  final SharedPreferences _preferences;
  Future<void> _pendingWrite = Future<void>.value();

  Future<void> selectBackground(ThemeColorChoice choice) async {
    if (choice.id == state.background.id) return;
    state = state.copyWith(background: choice);
    await _persist();
  }

  Future<void> selectAccent(ThemeColorChoice choice) async {
    if (choice.id == state.accent.id) return;
    state = state.copyWith(accent: choice);
    await _persist();
  }

  Future<void> setBackgroundIntensity(double value) async {
    final next = _quantize(value, AppThemeState.maxBackgroundIntensity, 20);
    if (next == state.backgroundIntensity) return;
    state = state.copyWith(backgroundIntensity: next);
    await _persist();
  }

  Future<void> setAccentIntensity(double value) async {
    final next = _quantize(value, AppThemeState.maxAccentIntensity, 2);
    if (next == state.accentIntensity) return;
    state = state.copyWith(accentIntensity: next);
    await _persist();
  }

  static AppThemeState _load(SharedPreferences preferences) {
    final raw = preferences.getString(_themeKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final background = decoded['background'];
          final accent = decoded['accent'];
          final backgroundIntensity = decoded['backgroundIntensity'];
          final accentIntensity = decoded['accentIntensity'];
          return AppThemeState(
            background: ThemePalette.background(
              background is String ? background : null,
            ),
            accent: ThemePalette.accent(accent is String ? accent : null),
            backgroundIntensity: _intensity(
              backgroundIntensity,
              AppThemeState.defaultBackgroundIntensity,
              AppThemeState.maxBackgroundIntensity,
              20,
            ),
            accentIntensity: _intensity(
              accentIntensity,
              AppThemeState.defaultAccentIntensity,
              AppThemeState.maxAccentIntensity,
              2,
            ),
          );
        }
      } catch (_) {
        // Fall back to the defaults when the stored value is malformed.
      }
    }
    return const AppThemeState();
  }

  static double _intensity(
    Object? value,
    double fallback,
    double max,
    double stepsPerUnit,
  ) {
    if (value is num) {
      return _quantize(value.toDouble(), max, stepsPerUnit);
    }
    return fallback;
  }

  static double _quantize(double value, double max, double stepsPerUnit) {
    final clamped = value.clamp(0.0, max);
    return ((clamped * stepsPerUnit).round() / stepsPerUnit)
        .clamp(0.0, max)
        .toDouble();
  }

  Future<void> _persist() {
    final write = _pendingWrite.then(
      (_) => _preferences.setString(
        _themeKey,
        jsonEncode({
          'background': state.background.id,
          'accent': state.accent.id,
          'backgroundIntensity': state.backgroundIntensity,
          'accentIntensity': state.accentIntensity,
        }),
      ),
    );
    _pendingWrite = write.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return write;
  }
}

final themeControllerProvider =
    StateNotifierProvider<ThemeController, AppThemeState>(
      (ref) => ThemeController(ref.watch(sharedPreferencesProvider)),
    );
