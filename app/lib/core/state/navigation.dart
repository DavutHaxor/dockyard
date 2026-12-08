import 'package:flutter_riverpod/flutter_riverpod.dart';

enum AppSection {
  overview,
  containers,
  logs,
  processes,
  metrics,
  events,
  alerts,
  settings,
}

/// Each session remembers which section was open when the user last viewed it.
final selectedSectionProvider = StateProvider.family<AppSection, String>(
  (ref, sessionId) => AppSection.overview,
);
