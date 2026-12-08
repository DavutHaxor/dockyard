import 'package:flutter_riverpod/flutter_riverpod.dart';

class DebugOptions {
  const DebugOptions({this.fakeApi = false});

  final bool fakeApi;

  static DebugOptions parse(Iterable<String> arguments) {
    final enabled = <String>{};
    for (final argument in arguments) {
      if (!argument.startsWith('--debug=')) continue;
      for (final value in argument.substring('--debug='.length).split(',')) {
        final option = value.trim();
        if (option.isEmpty) continue;
        if (option != 'fake_api') {
          throw FormatException('Unknown debug option: $option');
        }
        enabled.add(option);
      }
    }
    return DebugOptions(fakeApi: enabled.contains('fake_api'));
  }
}

final debugOptionsProvider = Provider<DebugOptions>(
  (ref) => const DebugOptions(),
);

final fakeApiProvider = Provider<bool>(
  (ref) => ref.watch(debugOptionsProvider).fakeApi,
);
