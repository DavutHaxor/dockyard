import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'preferences.dart';
import 'session_controller.dart';

/// Whether sensitive connection fields are revealed in their text fields.
///
/// These are UI preferences rather than connection settings: changing them
/// never reconnects the daemon. They are stored globally because the settings
/// form and the add-session dialog share the same fields.
class FieldVisibility {
  const FieldVisibility({
    this.showServerUrl = defaultShowServerUrl,
    this.showAdminToken = defaultShowAdminToken,
  });

  static const defaultShowServerUrl = true;
  static const defaultShowAdminToken = false;

  final bool showServerUrl;
  final bool showAdminToken;

  FieldVisibility copyWith({bool? showServerUrl, bool? showAdminToken}) =>
      FieldVisibility(
        showServerUrl: showServerUrl ?? this.showServerUrl,
        showAdminToken: showAdminToken ?? this.showAdminToken,
      );
}

/// Loads and persists which connection fields are currently revealed.
class FieldVisibilityController extends StateNotifier<FieldVisibility> {
  FieldVisibilityController(this._preferences) : super(_load(_preferences));

  final Preferences _preferences;
  Future<void> _pendingWrite = Future<void>.value();

  Future<void> setShowServerUrl(bool value) async {
    if (value == state.showServerUrl) return;
    state = state.copyWith(showServerUrl: value);
    await _persist();
  }

  Future<void> setShowAdminToken(bool value) async {
    if (value == state.showAdminToken) return;
    state = state.copyWith(showAdminToken: value);
    await _persist();
  }

  static FieldVisibility _load(Preferences preferences) {
    final stored = preferences.read(ConfigKeys.visibility);
    if (stored is Map) {
      final showServerUrl = stored['serverUrl'];
      final showAdminToken = stored['adminToken'];
      return FieldVisibility(
        showServerUrl: showServerUrl is bool
            ? showServerUrl
            : FieldVisibility.defaultShowServerUrl,
        showAdminToken: showAdminToken is bool
            ? showAdminToken
            : FieldVisibility.defaultShowAdminToken,
      );
    }
    return const FieldVisibility();
  }

  Future<void> _persist() {
    final write = _pendingWrite.then(
      (_) => _preferences.write({
        ConfigKeys.visibility: {
          'serverUrl': state.showServerUrl,
          'adminToken': state.showAdminToken,
        },
      }),
    );
    _pendingWrite = write.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return write;
  }
}

final fieldVisibilityProvider =
    StateNotifierProvider<FieldVisibilityController, FieldVisibility>(
      (ref) => FieldVisibilityController(ref.watch(preferencesProvider)),
    );
