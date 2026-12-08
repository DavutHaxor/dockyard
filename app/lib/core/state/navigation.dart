import 'package:flutter_riverpod/flutter_riverpod.dart';

enum AppSection {
  overview,
  containers,
  logs,
  processes,
  metrics,
  events,
  settings,
}

extension AppSectionLabel on AppSection {
  String get label => switch (this) {
    AppSection.overview => 'Overview',
    AppSection.containers => 'Containers',
    AppSection.logs => 'Logs',
    AppSection.processes => 'Processes',
    AppSection.metrics => 'Metrics',
    AppSection.events => 'Events',
    AppSection.settings => 'Settings',
  };
}

/// Pages use this id for section navigation while their data remains attached
/// to the parent main session.
final navigationTabIdProvider = Provider<String>(
  (ref) => throw StateError('navigationTabIdProvider must be overridden'),
);
