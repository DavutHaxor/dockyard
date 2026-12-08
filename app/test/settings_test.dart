import 'package:dockyard/core/config/settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DockyardSettings', () {
    test('normalizes trailing slashes and token whitespace', () {
      const settings = DockyardSettings(
        serverUrl: '  http://192.168.1.10:8080///  ',
        adminToken: '  0123456789abcdef  ',
      );

      final normalized = settings.normalized();
      expect(normalized.serverUrl, 'http://192.168.1.10:8080');
      expect(normalized.adminToken, '0123456789abcdef');
      expect(normalized.isConfigured, isTrue);
    });

    test('is not configured without a token', () {
      expect(
        const DockyardSettings(
          serverUrl: 'http://127.0.0.1:8080',
          adminToken: '   ',
        ).isConfigured,
        isFalse,
      );
    });

    test('validates the server URL', () {
      expect(DockyardSettings.validateServerUrl(''), 'Server URL is required.');
      expect(
        DockyardSettings.validateServerUrl('not-a-url'),
        contains('full URL'),
      );
      expect(
        DockyardSettings.validateServerUrl('ftp://example.test'),
        contains('full URL'),
      );
      expect(
        DockyardSettings.validateServerUrl('http://example.test:8080/?a=1'),
        contains('query string'),
      );
      expect(
        DockyardSettings.validateServerUrl('http://example.test:8080/#top'),
        contains('query string'),
      );
      expect(
        DockyardSettings.validateServerUrl('https://dockyard.example.test'),
        isNull,
      );
    });

    test('validates the admin token', () {
      expect(
        DockyardSettings.validateAdminToken(''),
        'Admin token is required.',
      );
      expect(
        DockyardSettings.validateAdminToken('short'),
        contains('at least 16'),
      );
      expect(DockyardSettings.validateAdminToken('0123456789abcdef'), isNull);
    });

    test('copyWith keeps unrelated fields', () {
      const settings = DockyardSettings(
        serverUrl: 'http://example.test:8080',
        adminToken: '0123456789abcdef',
      );

      final cleared = settings.copyWith(adminToken: '');
      expect(cleared.serverUrl, settings.serverUrl);
      expect(cleared.adminToken, isEmpty);
      expect(cleared.isConfigured, isFalse);
    });

    test('uses sensible alert thresholds by default', () {
      const settings = DockyardSettings(
        serverUrl: 'http://example.test:8080',
        adminToken: '0123456789abcdef',
      );

      expect(settings.warningThreshold, 75);
      expect(settings.criticalThreshold, 90);
      expect(settings.displayAccentColorOnSortedStats, isFalse);
      expect(settings.processSort, ProcessSort.cpu);
      expect(settings.processSortAscending, isFalse);
    });

    test('validates alert thresholds', () {
      expect(
        DockyardSettings.validateWarningThreshold('74', criticalThreshold: 90),
        isNull,
      );
      expect(DockyardSettings.validateWarningThreshold('0'), isNull);
      expect(
        DockyardSettings.validateWarningThreshold('95', criticalThreshold: 90),
        contains('5% below'),
      );
      expect(
        DockyardSettings.validateCriticalThreshold('90', warningThreshold: 75),
        isNull,
      );
      expect(DockyardSettings.validateCriticalThreshold('100'), isNull);
      expect(
        DockyardSettings.validateCriticalThreshold('75', warningThreshold: 75),
        contains('5% above'),
      );
      expect(
        DockyardSettings.validateCriticalThreshold('abc'),
        contains('between 0 and 100'),
      );
    });

    test('copyWith keeps custom thresholds', () {
      const settings = DockyardSettings(
        serverUrl: 'http://example.test:8080',
        adminToken: '0123456789abcdef',
        warningThreshold: 60,
        criticalThreshold: 85,
      );

      final renamed = settings.copyWith(adminToken: '');

      expect(renamed.warningThreshold, 60);
      expect(renamed.criticalThreshold, 85);
    });

    test('copyWith keeps and updates process display preferences', () {
      const settings = DockyardSettings(
        serverUrl: 'http://example.test:8080',
        adminToken: '0123456789abcdef',
        displayAccentColorOnSortedStats: true,
        processSort: ProcessSort.memory,
        processSortAscending: true,
      );

      final updated = settings.copyWith(processSortAscending: false);

      expect(updated.displayAccentColorOnSortedStats, isTrue);
      expect(updated.processSort, ProcessSort.memory);
      expect(updated.processSortAscending, isFalse);
    });

    test('hides server URL by default outside settings', () {
      const settings = DockyardSettings(
        serverUrl: 'http://example.test:8080',
        adminToken: '0123456789abcdef',
      );

      expect(settings.showServerUrl, isFalse);
      expect(settings.endpointLabel, 'Address hidden');
      expect(
        settings.copyWith(showServerUrl: true).endpointLabel,
        'http://example.test:8080',
      );
    });
  });
}
