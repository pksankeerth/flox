import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flox/changelog_data.dart';
import 'package:flox/flox_services_rail.dart';
import 'package:flox/flox_version_service.dart';
import 'package:flox/services/ott_catalog_repository.dart';

void main() {
  group('Wave 11 OTT Logo & Dynamic Per-OTT Catalog Fetching', () {
    test('JioHotstar binds local brand PNG asset and 122|220 IN provider mapping', () {
      final jio = FloxWatchProviderCatalog.indianOttServices
          .firstWhere((s) => s.id == 'jiohotstar');
      expect(jio.localLogoAsset, 'assets/images/ott/jiohotstar.png');
      expect(File(jio.localLogoAsset!).existsSync(), isTrue);
      expect(jio.defaultProviderIds, [122, 220]);
      expect(jio.defaultRegion, 'IN');
      expect(jio.providerQueryForRegion('IN'), '122|220');

      final pubspecText = File('pubspec.yaml').readAsStringSync();
      expect(pubspecText, contains('assets/images/ott/'));
    });

    test('Distinct OTT tiles generate separate TMDB discover requests and isolated cache states', () {
      final repo = FloxOttCatalogRepository.instance;
      repo.clearCache();

      final jio = FloxWatchProviderCatalog.indianOttServices
          .firstWhere((s) => s.id == 'jiohotstar');
      final sony = FloxWatchProviderCatalog.indianOttServices
          .firstWhere((s) => s.id == 'sonyliv');

      final jioReq = FloxOttCatalogRepository.buildDiscoverRequest(
        service: jio,
        watchRegion: 'IN',
        isTv: false,
        apiKeyOrToken: 'test_tmdb_key',
      );
      final sonyReq = FloxOttCatalogRepository.buildDiscoverRequest(
        service: sony,
        watchRegion: 'IN',
        isTv: false,
        apiKeyOrToken: 'test_tmdb_key',
      );

      expect(jioReq.uri.path, '/3/discover/movie');
      expect(jioReq.uri.queryParameters['with_watch_providers'], '122|220');
      expect(jioReq.uri.queryParameters['watch_region'], 'IN');
      expect(jioReq.uri.queryParameters['sort_by'], 'popularity.desc');

      expect(sonyReq.uri.path, '/3/discover/movie');
      expect(sonyReq.uri.queryParameters['with_watch_providers'], '237');
      expect(sonyReq.uri.queryParameters['watch_region'], 'IN');
      expect(sonyReq.uri.queryParameters['sort_by'], 'popularity.desc');

      // Store isolated catalog states for JioHotstar vs SonyLIV
      repo.putCached(
        providerId: jio.id,
        watchRegion: 'IN',
        mediaType: 'movie',
        pageData: const FloxOttCatalogPage(
          statusCode: 200,
          results: [
            {'id': 101, 'title': 'JioHotstar Exclusive'},
          ],
          totalPages: 1,
          effectiveRegion: 'IN',
        ),
      );
      repo.putCached(
        providerId: sony.id,
        watchRegion: 'IN',
        mediaType: 'movie',
        pageData: const FloxOttCatalogPage(
          statusCode: 200,
          results: [
            {'id': 202, 'title': 'SonyLIV Original'},
          ],
          totalPages: 1,
          effectiveRegion: 'IN',
        ),
      );

      final cachedJio = repo.getCached(
        providerId: jio.id,
        watchRegion: 'IN',
        mediaType: 'movie',
      );
      final cachedSony = repo.getCached(
        providerId: sony.id,
        watchRegion: 'IN',
        mediaType: 'movie',
      );

      expect(cachedJio, isNotNull);
      expect(cachedSony, isNotNull);
      expect(cachedJio!.results.first['title'], 'JioHotstar Exclusive');
      expect(cachedSony!.results.first['title'], 'SonyLIV Original');
      expect(
        repo.getCached(providerId: jio.id, watchRegion: 'IN', mediaType: 'tv'),
        isNull,
      );
    });

    test('All OTT tiles use OR-separated combined provider IDs and TV supports with_networks fallback', () {
      final allInReq = FloxOttCatalogRepository.buildDiscoverRequest(
        service: FloxWatchProviderCatalog.allIndianOttSpec,
        watchRegion: 'IN',
        isTv: true,
        apiKeyOrToken: 'test_tmdb_key',
      );
      expect(allInReq.uri.path, '/3/discover/tv');
      expect(allInReq.uri.queryParameters['watch_region'], 'IN');
      expect(
        allInReq.uri.queryParameters['with_watch_providers'],
        contains('122|220|119|8|232|237'),
      );

      final allWorldReq = FloxOttCatalogRepository.buildDiscoverRequest(
        service: FloxWatchProviderCatalog.allWorldOttSpec,
        watchRegion: 'US',
        isTv: false,
        apiKeyOrToken: 'test_tmdb_key',
      );
      expect(allWorldReq.uri.path, '/3/discover/movie');
      expect(allWorldReq.uri.queryParameters['watch_region'], 'US');
      expect(
        allWorldReq.uri.queryParameters['with_watch_providers'],
        contains('8|350|1899'),
      );

      final jio = FloxWatchProviderCatalog.indianOttServices
          .firstWhere((s) => s.id == 'jiohotstar');
      final netReq = FloxOttCatalogRepository.buildNetworkFallbackRequest(
        service: jio,
        apiKeyOrToken: 'test_tmdb_key',
      );
      expect(netReq, isNotNull);
      expect(netReq!.uri.path, '/3/discover/tv');
      expect(netReq.uri.queryParameters['with_networks'], '3919|6703');
    });

    test('all 4 version locations are synced to 1.2.12+41', () {
      expect(FloxVersionService.appVersion, '1.2.12');
      expect(FloxVersionService.appBuildNumber, '41');
      expect(FloxChangelogData.releases.first.version, 'v1.2.12');

      final pubspecText = File('pubspec.yaml').readAsStringSync();
      expect(pubspecText, contains('version: 1.2.12+41'));

      final rootVer = jsonDecode(File('version.json').readAsStringSync())
          as Map<String, dynamic>;
      expect(rootVer['version'], '1.2.12');
      expect(rootVer['build_number'], '41');
      expect(rootVer['buildNumber'], 41);

      final webVer = jsonDecode(File('web/version.json').readAsStringSync())
          as Map<String, dynamic>;
      expect(webVer['version'], '1.2.12');
      expect(webVer['build_number'], '41');
      expect(webVer['buildNumber'], 41);
    });
  });
}
