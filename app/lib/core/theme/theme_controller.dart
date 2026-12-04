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
    if (AppThemeState.isDisallowedColorPair(choice, state.accent)) return;
    final intensity = _quantizeBackgroundIntensity(
      state.backgroundIntensity,
      choice,
    );
    state = state.copyWith(background: choice, backgroundIntensity: intensity);
    await _persist();
  }

  Future<void> selectAccent(ThemeColorChoice choice) async {
    if (choice.id == state.accent.id) return;
    if (AppThemeState.isDisallowedColorPair(state.background, choice)) return;
    state = state.copyWith(accent: choice);
    await _persist();
  }

  Future<void> setBackgroundIntensity(double value) async {
    final next = _quantizeBackgroundIntensity(value, state.background);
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
          final backgroundChoice = ThemePalette.background(
            background is String ? background : null,
          );
          final storedAccentChoice = ThemePalette.accent(
            accent is String ? accent : null,
          );
          final accentChoice =
              AppThemeState.isDisallowedColorPair(
                backgroundChoice,
                storedAccentChoice,
              )
              ? ThemePalette.defaultAccent
              : storedAccentChoice;
          final defaultBackgroundIntensity = AppThemeState
              .defaultBackgroundIntensity
              .clamp(
                AppThemeState.minBackgroundIntensityFor(backgroundChoice),
                AppThemeState.maxBackgroundIntensityFor(backgroundChoice),
              )
              .toDouble();
          return AppThemeState(
            background: backgroundChoice,
            accent: accentChoice,
            backgroundIntensity: _backgroundIntensity(
              backgroundIntensity,
              backgroundChoice,
              defaultBackgroundIntensity,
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

  static double _backgroundIntensity(
    Object? value,
    ThemeColorChoice background,
    double fallback,
  ) => _quantizeBackgroundIntensity(
    value is num ? value.toDouble() : fallback,
    background,
  );

  static double _quantizeBackgroundIntensity(
    double value,
    ThemeColorChoice background,
  ) {
    final min = AppThemeState.minBackgroundIntensityFor(background);
    final max = AppThemeState.maxBackgroundIntensityFor(background);
    final divisions = AppThemeState.backgroundIntensityDivisionsFor(background);
    final clamped = value.clamp(min, max);
    final fraction = (clamped - min) / (max - min);
    final step = (fraction * divisions).round() / divisions;
    return (min + (max - min) * step).clamp(min, max).toDouble();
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
