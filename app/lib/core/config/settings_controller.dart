/// Compatibility shim for the pre-multi-session settings API.
///
/// Connection settings now belong to individual sessions and are owned by
/// `SessionController`; existing imports of this file keep working.
library;

export 'session_controller.dart'
    show
        activeSessionIdProvider,
        activeSessionProvider,
        activeSettingsProvider,
        sessionControllerProvider,
        sessionProvider,
        sessionSettingsProvider,
        sharedPreferencesProvider;
