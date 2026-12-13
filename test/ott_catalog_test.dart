import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flox/changelog_data.dart';
import 'package:flox/flox_services_rail.dart';
import 'package:flox/flox_version_service.dart';
import 'package:flox/profile_storage.dart';
import 'package:flox/services/ott_catalog_repository.dart';
import 'package:flox/settings_screen.dart';
import 'package:flox/settings_theme_store.dart';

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

    test('all 4 version locations are synced to 1.2.14+43', () {
      expect(FloxVersionService.appVersion, '1.2.14');
      expect(FloxVersionService.appBuildNumber, '43');
      expect(FloxChangelogData.releases.first.version, 'v1.2.14');

      final pubspecText = File('pubspec.yaml').readAsStringSync();
      expect(pubspecText, contains('version: 1.2.14+43'));

      final rootVer = jsonDecode(File('version.json').readAsStringSync())
          as Map<String, dynamic>;
      expect(rootVer['version'], '1.2.14');
      expect(rootVer['build_number'], '43');
      expect(rootVer['buildNumber'], 43);

      final webVer = jsonDecode(File('web/version.json').readAsStringSync())
          as Map<String, dynamic>;
      expect(webVer['version'], '1.2.14');
      expect(webVer['build_number'], '43');
      expect(webVer['buildNumber'], 43);
    });
  });

  group('Wave 11.1 Global OTT Directory, Connection Backup & Cloud Vault D-Pad', () {
    test('Global OTT directory includes MGM+, Starz & regional tiers while excluding MEA', () {
      final world = FloxWatchProviderCatalog.restOfWorldOttServices;
      final ids = world.map((s) => s.id).toSet();
      final namesLower = world.map((s) => s.name.toLowerCase()).toList();

      // US / Global Majors
      expect(ids, containsAll([
        'netflix',
        'prime_video',
        'disney_plus',
        'apple_tv_plus',
        'max',
        'hulu',
        'paramount_plus',
        'peacock',
        'mgm_plus',
        'starz',
        'crunchyroll',
        'mubi',
        'criterion_channel',
        'shudder',
        'britbox',
        'acorn_tv',
      ]));

      final mgm = world.firstWhere((s) => s.id == 'mgm_plus');
      expect(mgm.defaultProviderIds, containsAll([34, 636]));

      final starz = world.firstWhere((s) => s.id == 'starz');
      expect(starz.defaultProviderIds, [43]);

      // FAST, UK & Europe, APAC, Americas, Niche & Sports
      expect(ids, containsAll([
        'tubi',
        'pluto_tv',
        'plex',
        'roku_channel',
        'samsung_tv_plus',
        'bbc_iplayer',
        'itvx',
        'channel_4',
        'now_sky',
        'canal_plus',
        'arte',
        'viaplay',
        'movistar_plus',
        'rtl_plus',
        'rakuten_viki',
        'iqiyi',
        'wetv',
        'viu',
        'bilibili',
        'tving',
        'wavve',
        'coupang_play',
        'u_next',
        'stan',
        'binge',
        'tvnz_plus',
        'crave',
        'cbc_gem',
        'globoplay',
        'vix',
        'claro_video',
        'mercado_play',
        'dazn',
        'espn_plus',
        'f1_tv',
        'nba_league_pass',
        'curiosity_stream',
        'nebula',
      ]));

      // Explicit exclusion of Middle East & Africa platforms
      for (final forbidden in const [
        'shahid',
        'osn',
        'starzplay',
        'showmax',
        'dstv',
      ]) {
        expect(
          namesLower.any((n) => n.contains(forbidden)),
          isFalse,
          reason: 'MEA platform $forbidden must be excluded',
        );
      }
    });

    test('flox_connections_backup.json snapshot round-trip serializes and restores connections', () async {
      SharedPreferences.setMockInitialValues({});

      FloxSettingsStore.tmdbApiKey = 'tmdb_test_v3_key_12345';
      FloxExtendedSettingsStore.subtitleFontFamily = 'Inter';
      final rd = FloxSettingsStore.connectionById('real_debrid');
      rd.apiKey = 'rd_secret_token';
      rd.isConnected = true;
      rd.statusText = 'Connected';
      FloxSettingsStore.iptvSources
        ..clear()
        ..add(
          IptvPlaylistSource(
            id: 'test_m3u_1',
            loginType: IptvSourceLoginType.fromUrl,
            name: 'Test IPTV',
            serverOrUrl: 'https://example.com/playlist.m3u',
            isEnabled: true,
          ),
        );

      final snapshot = FloxProfileStorage.buildConnectionsBackupSnapshot();
      final encoded = jsonEncode(snapshot);

      // Wipe in-memory state to simulate fresh install
      FloxSettingsStore.tmdbApiKey = '';
      FloxExtendedSettingsStore.subtitleFontFamily = 'Roboto';
      rd.apiKey = '';
      rd.isConnected = false;
      rd.statusText = 'Not connected';
      FloxSettingsStore.iptvSources.clear();

      final decoded = jsonDecode(encoded) as Map<String, dynamic>;
      final count = await FloxProfileStorage.restoreConnectionsFromBackupMap(
        decoded,
        persist: true,
      );

      expect(count, greaterThanOrEqualTo(1));
      expect(FloxSettingsStore.tmdbApiKey, 'tmdb_test_v3_key_12345');
      expect(FloxExtendedSettingsStore.subtitleFontFamily, 'Inter');
      expect(FloxSettingsStore.connectionById('real_debrid').apiKey, 'rd_secret_token');
      expect(FloxSettingsStore.connectionById('real_debrid').isConnected, isTrue);
      expect(FloxSettingsStore.iptvSources.length, 1);
      expect(FloxSettingsStore.iptvSources.first.name, 'Test IPTV');
    });

    testWidgets('Shared Cloud Vault modal supports 4-way D-pad traversal without leaking focus', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  showDialog<void>(
                    context: context,
                    builder: (_) => const FloxFirebaseVaultDialog(),
                  );
                },
                child: const Text('Open Vault'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Vault'));
      await tester.pumpAndSettle();

      expect(find.text('Shared Cloud Vault (Firebase)'), findsOneWidget);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'fb_vault_email');

      // Email -> Down -> Password
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'fb_vault_pass');

      // Password -> Up -> Email
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'fb_vault_email');

      // Email -> Down -> Password -> Down -> Sign In & Pull
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'fb_vault_signin');

      // Sign In & Pull -> Right -> Create Account -> Right -> Close
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'fb_vault_signup');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'fb_vault_close');

      // Close -> Up -> Password
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'fb_vault_pass');

      // Escape closes the modal cleanly
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Shared Cloud Vault (Firebase)'), findsNothing);
    });
  });
}
