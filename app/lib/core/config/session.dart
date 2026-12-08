import 'settings.dart';

/// One Dockyard daemon connection.
///
/// A session owns its own server URL, admin token, API client, WebSocket, and
/// UI state. Sessions are displayed as tabs in the shell and can all stay
/// connected at the same time.
class DockyardSession {
  const DockyardSession({
    required this.id,
    required this.settings,
    this.name = '',
  });

  final String id;
  final String name;
  final DockyardSettings settings;

  /// The label shown in the session tab. A custom name wins; the default
  /// session uses Dockyard, and other sessions fall back to their daemon host.
  String get displayName {
    final custom = name.trim();
    if (custom.isNotEmpty) return custom;
    if (id == 'default') return 'Dockyard';
    final uri = Uri.tryParse(settings.normalizedServerUrl);
    if (uri == null || uri.host.isEmpty) return 'Dockyard';
    return uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
  }

  String get hostLabel {
    final uri = Uri.tryParse(settings.normalizedServerUrl);
    if (uri == null || uri.host.isEmpty) {
      return settings.normalizedServerUrl;
    }
    return uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
  }

  DockyardSession copyWith({String? name, DockyardSettings? settings}) =>
      DockyardSession(
        id: id,
        name: name ?? this.name,
        settings: settings ?? this.settings,
      );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'server_url': settings.serverUrl,
    'admin_token': settings.adminToken,
    'warning_threshold': settings.warningThreshold,
    'critical_threshold': settings.criticalThreshold,
    'show_server_url': settings.showServerUrl,
    'display_accent_color_on_sorted_stats':
        settings.displayAccentColorOnSortedStats,
    'process_sort': settings.processSort.name,
    'process_sort_ascending': settings.processSortAscending,
  };

  factory DockyardSession.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! String || id.isEmpty) {
      throw const FormatException('Session id is missing.');
    }

    final rawName = json['name'];
    final rawServerUrl = json['server_url'];
    final rawAdminToken = json['admin_token'];
    final rawShowServerUrl = json['show_server_url'];
    final rawDisplayAccent = json['display_accent_color_on_sorted_stats'];
    final rawProcessSortAscending = json['process_sort_ascending'];

    var warningThreshold = DockyardSettings.readThreshold(
      json['warning_threshold'],
      DockyardSettings.defaultWarningThreshold,
    );
    var criticalThreshold = DockyardSettings.readThreshold(
      json['critical_threshold'],
      DockyardSettings.defaultCriticalThreshold,
    );
    if (criticalThreshold - warningThreshold < DockyardSettings.thresholdGap) {
      warningThreshold = DockyardSettings.defaultWarningThreshold;
      criticalThreshold = DockyardSettings.defaultCriticalThreshold;
    }

    return DockyardSession(
      id: id,
      name: rawName is String ? rawName : '',
      settings: DockyardSettings(
        serverUrl: rawServerUrl is String
            ? rawServerUrl
            : DockyardSettings.defaultServerUrl,
        adminToken: rawAdminToken is String ? rawAdminToken : '',
        warningThreshold: warningThreshold,
        criticalThreshold: criticalThreshold,
        showServerUrl: rawShowServerUrl is bool
            ? rawShowServerUrl
            : DockyardSettings.defaultShowServerUrl,
        displayAccentColorOnSortedStats: rawDisplayAccent is bool
            ? rawDisplayAccent
            : DockyardSettings.defaultDisplayAccentColorOnSortedStats,
        processSort: ProcessSort.read(json['process_sort']),
        processSortAscending: rawProcessSortAscending is bool
            ? rawProcessSortAscending
            : false,
      ).normalized(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DockyardSession &&
      other.id == id &&
      other.name == name &&
      other.settings.serverUrl == settings.serverUrl &&
      other.settings.adminToken == settings.adminToken &&
      other.settings.warningThreshold == settings.warningThreshold &&
      other.settings.criticalThreshold == settings.criticalThreshold &&
      other.settings.showServerUrl == settings.showServerUrl &&
      other.settings.displayAccentColorOnSortedStats ==
          settings.displayAccentColorOnSortedStats &&
      other.settings.processSort == settings.processSort &&
      other.settings.processSortAscending == settings.processSortAscending;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    settings.serverUrl,
    settings.adminToken,
    settings.warningThreshold,
    settings.criticalThreshold,
    settings.showServerUrl,
    settings.displayAccentColorOnSortedStats,
    settings.processSort,
    settings.processSortAscending,
  );
}
