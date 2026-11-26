import 'package:flutter_riverpod/flutter_riverpod.dart';

enum AppSection { overview, containers, logs, metrics, settings }

final selectedSectionProvider = StateProvider<AppSection>(
  (ref) => AppSection.overview,
);
