enum ProcessSort {
  cpu,
  memory,
  runtime,
  pid,
  user,
  command;

  static ProcessSort read(Object? raw) {
    for (final sort in values) {
      if (sort.name == raw) return sort;
    }
    return ProcessSort.cpu;
  }
}

class DockyardSettings {
  const DockyardSettings({
    required this.serverUrl,
    required this.adminToken,
    this.warningThreshold = defaultWarningThreshold,
    this.criticalThreshold = defaultCriticalThreshold,
    this.showServerUrl = defaultShowServerUrl,
    this.displayAccentColorOnSortedStats =
        defaultDisplayAccentColorOnSortedStats,
    this.processSort = ProcessSort.cpu,
    this.processSortAscending = false,
  });

  static const defaultServerUrl = 'http://127.0.0.1:8080';
  static const minTokenLength = 16;
  static const defaultWarningThreshold = 75.0;
  static const defaultCriticalThreshold = 90.0;
  static const defaultShowServerUrl = false;
  static const defaultDisplayAccentColorOnSortedStats = false;
  static const minThreshold = 0.0;
  static const maxThreshold = 100.0;
  static const thresholdStep = 5.0;
  static const thresholdGap = 5.0;

  final String serverUrl;
  final String adminToken;

  /// Host resource percentage at which the overview starts warning.
  final double warningThreshold;

  /// Host resource percentage at which the overview turns critical.
  final double criticalThreshold;

  /// Whether the server URL is shown in menus outside Settings.
  final bool showServerUrl;

  /// Whether the currently sorted process column uses the accent color.
  final bool displayAccentColorOnSortedStats;

  /// The process-list sort column and direction.
  final ProcessSort processSort;
  final bool processSortAscending;

  bool get isConfigured =>
      normalizedServerUrl.isNotEmpty && adminToken.trim().isNotEmpty;

  String get endpointLabel =>
      showServerUrl ? normalizedServerUrl : 'Address hidden';

  String get normalizedServerUrl {
    var value = serverUrl.trim();
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  DockyardSettings normalized() => DockyardSettings(
    serverUrl: normalizedServerUrl,
    adminToken: adminToken.trim(),
    warningThreshold: warningThreshold,
    criticalThreshold: criticalThreshold,
    showServerUrl: showServerUrl,
    displayAccentColorOnSortedStats: displayAccentColorOnSortedStats,
    processSort: processSort,
    processSortAscending: processSortAscending,
  );

  DockyardSettings copyWith({
    String? serverUrl,
    String? adminToken,
    double? warningThreshold,
    double? criticalThreshold,
    bool? showServerUrl,
    bool? displayAccentColorOnSortedStats,
    ProcessSort? processSort,
    bool? processSortAscending,
  }) => DockyardSettings(
    serverUrl: serverUrl ?? this.serverUrl,
    adminToken: adminToken ?? this.adminToken,
    warningThreshold: warningThreshold ?? this.warningThreshold,
    criticalThreshold: criticalThreshold ?? this.criticalThreshold,
    showServerUrl: showServerUrl ?? this.showServerUrl,
    displayAccentColorOnSortedStats:
        displayAccentColorOnSortedStats ?? this.displayAccentColorOnSortedStats,
    processSort: processSort ?? this.processSort,
    processSortAscending: processSortAscending ?? this.processSortAscending,
  );

  /// Reads a stored percentage, falling back to [fallback] when the value is
  /// missing or outside a usable range.
  static double readThreshold(Object? raw, double fallback) {
    if (raw is num && raw.isFinite) {
      final value = raw.toDouble();
      if (value >= minThreshold && value <= maxThreshold) return value;
    }
    return fallback;
  }

  static double? parseThreshold(String? value) {
    var raw = value?.trim() ?? '';
    if (raw.endsWith('%')) {
      raw = raw.substring(0, raw.length - 1).trim();
    }
    return double.tryParse(raw);
  }

  static String? validateWarningThreshold(
    String? value, {
    double? criticalThreshold,
  }) {
    final threshold = parseThreshold(value);
    if (threshold == null ||
        threshold < minThreshold ||
        threshold > maxThreshold) {
      return 'Enter a percentage between 0 and 100.';
    }
    if (criticalThreshold != null &&
        criticalThreshold - threshold < thresholdGap) {
      return 'Must stay at least ${thresholdGap.toStringAsFixed(0)}% below '
          'the critical threshold.';
    }
    return null;
  }

  static String? validateCriticalThreshold(
    String? value, {
    double? warningThreshold,
  }) {
    final threshold = parseThreshold(value);
    if (threshold == null ||
        threshold < minThreshold ||
        threshold > maxThreshold) {
      return 'Enter a percentage between 0 and 100.';
    }
    if (warningThreshold != null &&
        threshold - warningThreshold < thresholdGap) {
      return 'Must stay at least ${thresholdGap.toStringAsFixed(0)}% above '
          'the warning threshold.';
    }
    return null;
  }

  static String? validateServerUrl(String? value) {
    final raw = value?.trim() ?? '';
    if (raw.isEmpty) return 'Server URL is required.';

    final uri = Uri.tryParse(raw);
    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return 'Use a full URL, for example https://dockyard.example.com';
    }
    if (uri.hasQuery || uri.hasFragment) {
      return 'Remove the query string and fragment from the URL.';
    }
    return null;
  }

  static String? validateAdminToken(String? value) {
    final token = value?.trim() ?? '';
    if (token.isEmpty) return 'Admin token is required.';
    if (token.length < minTokenLength) {
      return 'The token must be at least $minTokenLength characters.';
    }
    return null;
  }
}
