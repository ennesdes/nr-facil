import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:nrfacil/core/services/analytics_service.dart';

import '../../support/fake_analytics_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(Get.reset);

  group('AnalyticsService', () {
    test('sem Firebase inicializado todos os métodos são no-op', () async {
      final service = AnalyticsService();

      await service.logScreen(AnalyticsService.screenReader);
      await service.logOpenNr('nr-06', source: AnalyticsService.sourceNormas);
      await service.logSearch('epi', 3);
      await service.logFavorite('nr-06', added: true);
      await service.logOpenOfficialPdf('nr-06');
      await service.logOpenUpdates();
    });

    test('maybe retorna null sem registro e a instância quando registrada', () {
      expect(AnalyticsService.maybe, isNull);
      final service = Get.put<AnalyticsService>(FakeAnalyticsService());
      expect(AnalyticsService.maybe, same(service));
    });

    test('logSearch trunca termo e ignora termo vazio', () async {
      final fake = FakeAnalyticsService();

      await fake.logSearch('   ', 0);
      await fake.logSearch('  ${'a' * 150}  ', 7);

      expect(fake.events, hasLength(1));
      final (name, params) = fake.events.single;
      expect(name, AnalyticsService.eventSearch);
      expect(
        params[AnalyticsService.paramSearchTerm],
        'a' * AnalyticsService.maxParamLength,
      );
      expect(params[AnalyticsService.paramResultCount], 7);
    });

    test('logFavorite usa evento de add/remove', () async {
      final fake = FakeAnalyticsService();

      await fake.logFavorite('nr-06', added: true);
      await fake.logFavorite('nr-06', added: false);

      expect(fake.events.map((e) => e.$1), [
        AnalyticsService.eventFavoriteAdd,
        AnalyticsService.eventFavoriteRemove,
      ]);
      expect(fake.events.first.$2, {AnalyticsService.paramNrId: 'nr-06'});
    });

    test('logOpenNr envia nr_id e source', () async {
      final fake = FakeAnalyticsService();

      await fake.logOpenNr('nr-35', source: AnalyticsService.sourceBusca);

      final (name, params) = fake.events.single;
      expect(name, AnalyticsService.eventOpenNr);
      expect(params, {
        AnalyticsService.paramNrId: 'nr-35',
        AnalyticsService.paramSource: AnalyticsService.sourceBusca,
      });
    });

    test('countBucket agrupa contagens para GA4', () {
      expect(AnalyticsService.countBucket(0), '0');
      expect(AnalyticsService.countBucket(1), '1');
      expect(AnalyticsService.countBucket(5), '2_5');
      expect(AnalyticsService.countBucket(10), '6_10');
      expect(AnalyticsService.countBucket(99), '11_plus');
    });

    test('sync e download emitem parâmetros esperados', () async {
      final fake = FakeAnalyticsService();

      await fake.logSyncMetadataStarted();
      await fake.logSyncMetadataResult(
        success: true,
        updatesAvailableCount: 3,
      );
      await fake.logNrDownloadSuccess('nr-06');
      await fake.logNrDownloadFail(
        'nr-99',
        errorCode: AnalyticsService.errorCodeNotFound,
      );
      await fake.logVerifyUpdatesTap();
      await fake.logUpdatesCardShown(2);

      expect(fake.events.map((e) => e.$1), [
        AnalyticsService.eventSyncMetadataStarted,
        AnalyticsService.eventSyncMetadataResult,
        AnalyticsService.eventNrDownloadSuccess,
        AnalyticsService.eventNrDownloadFail,
        AnalyticsService.eventVerifyUpdatesTap,
        AnalyticsService.eventUpdatesCardShown,
      ]);
      expect(fake.events[1].$2[AnalyticsService.paramSuccess], true);
      expect(
        fake.events[1].$2[AnalyticsService.paramUpdatesAvailableCount],
        3,
      );
    });

    test('refreshUserProperties envia buckets e flags', () async {
      final fake = FakeAnalyticsService();

      await fake.refreshUserProperties(
        downloadedNrCount: 7,
        favoriteCount: 2,
        hasCompanyProfile: true,
      );

      expect(fake.userProperties, {
        AnalyticsService.userPropDownloadedNrBucket: '6_10',
        AnalyticsService.userPropFavoriteCountBucket: '2_5',
        AnalyticsService.userPropHasCompanyProfile: 'true',
        AnalyticsService.userPropAdsRemoved: 'false',
      });
    });

    test('eventos PR2 checklist, leitor, settings e ads', () async {
      final fake = FakeAnalyticsService();

      await fake.logCompanyProfileSaved(
        segmentoId: 'industria',
        porteLabel: '11 a 50 funcionários',
        riskFactorCount: 2,
      );
      await fake.logChecklistItemToggle(
        nrId: 'nr-28',
        itemNumber: '1.1',
        checked: true,
      );
      await fake.logChecklistInfoOpen();
      await fake.logReaderInDocSearch('nr-06', 0);
      await fake.logSettingsChanged(
        setting: AnalyticsService.settingTheme,
        value: 'dark',
      );
      await fake.logAdImpression(adFormat: AnalyticsService.adFormatBanner);

      expect(fake.events.map((e) => e.$1), [
        AnalyticsService.eventCompanyProfileSaved,
        AnalyticsService.eventChecklistItemToggle,
        AnalyticsService.eventChecklistInfoOpen,
        AnalyticsService.eventReaderInDocSearch,
        AnalyticsService.eventSettingsChanged,
        AnalyticsService.eventAdImpression,
      ]);
      expect(
        fake.events[0].$2[AnalyticsService.paramPorte],
        '11_50',
      );
      expect(fake.events[3].$2[AnalyticsService.paramResultCount], 0);
    });

    test('logNotificationPrompt envia action', () async {
      final fake = FakeAnalyticsService();
      await fake.logNotificationPrompt(AnalyticsService.notificationPromptShown);
      expect(fake.events.single.$1, AnalyticsService.eventNotificationPrompt);
      expect(
        fake.events.single.$2[AnalyticsService.paramAction],
        AnalyticsService.notificationPromptShown,
      );
    });

    test('companyPorteSlug e readerFontSizeValue', () {
      expect(
        AnalyticsService.companyPorteSlug('Acima de 500 funcionários'),
        'above_500',
      );
      expect(AnalyticsService.companyPorteSlug('desconhecido'), 'unknown');
      expect(AnalyticsService.readerFontSizeValue(18), 'size_18');
      expect(AnalyticsService.readerFontSizeValue(15), 'unknown');
    });
  });
}
