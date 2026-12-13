import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:flox/addons_screen.dart';
import 'package:flox/changelog_data.dart';
import 'package:flox/flox_media_engine.dart';
import 'package:flox/flox_services_rail.dart';
import 'package:flox/flox_version_service.dart';
import 'package:flox/iptv_ingestion.dart';
import 'package:flox/iptv_screen.dart';
import 'package:flox/iptv_service.dart';
import 'package:flox/playback_provider_service.dart';
import 'package:flox/profile_storage.dart';
import 'package:flox/services/content_rating_service.dart';
import 'package:flox/services/home_layout_store.dart';
import 'package:flox/services/subtitle_autoselect_service.dart';
import 'package:flox/services/trailer_service.dart';
import 'package:flox/services/webdav_sync_manager.dart';
import 'package:flox/settings_screen.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Unified Stream Aggregator, Services/Genres & v1.1.6+17 Sync', () {
    test('normalizes movie/series/tv/episode media types', () {
      expect(FloxPlaybackProviderService.normalizeMediaType('movie'), 'movie');
      expect(FloxPlaybackProviderService.normalizeMediaType('series'), 'series');
      expect(FloxPlaybackProviderService.normalizeMediaType('tv'), 'series');
      expect(FloxPlaybackProviderService.normalizeMediaType('TV'), 'series');
      expect(
        FloxPlaybackProviderService.normalizeMediaType('episode'),
        'series',
      );
    });

    test('preserves percent-encoded config segments in Stremio stream URLs', () {
      const encodedManifest =
          'https://aiostreams.elfhosted.com/stremio/abc%2Fdef%2B123%3D%3D/manifest.json?lang=en';
      final streamUrl = FloxPlaybackProviderService.buildStremioResourceUrl(
        encodedManifest,
        resource: 'stream',
        mediaType: 'series',
        targetId: 'tt0903747:1:1',
      );
      expect(
        streamUrl,
        'https://aiostreams.elfhosted.com/stremio/abc%2Fdef%2B123%3D%3D/stream/series/tt0903747:1:1.json?lang=en',
      );

      final stremioScheme = FloxPlaybackProviderService.buildStremioResourceUrl(
        'stremio://torrentio.strem.fun/realdebrid=KEY%7Csort=quality/manifest.json',
        resource: 'stream',
        mediaType: 'movie',
        targetId: 'tt1375666',
      );
      expect(
        stremioScheme,
        'https://torrentio.strem.fun/realdebrid=KEY%7Csort=quality/stream/movie/tt1375666.json',
      );
    });

    test('resolves IMDb and TMDB target IDs based on addon idPrefixes & types', () {
      final tmdbOnlyAddon = FloxExtensionItem(
        id: 'tmdb-streams',
        name: 'TMDB Streams',
        version: 'v1.0.0',
        categoryLabel: 'Streams',
        badges: const ['STREAMS'],
        description: 'TMDB prefixed stream addon',
        url: 'https://example-addon.test/manifest.json',
        resources: const ['stream'],
        types: const ['movie', 'tv'],
        idPrefixes: const ['tmdb:'],
      );

      expect(
        tmdbOnlyAddon.resolveStreamTargetId(
          mediaType: 'tv',
          imdbId: 'tt0903747',
          tmdbId: '1396',
          season: 2,
          episode: 3,
        ),
        'tmdb:1396:2:3',
      );

      final imdbAddon = FloxExtensionItem(
        id: 'imdb-streams',
        name: 'IMDb Streams',
        version: 'v1.0.0',
        categoryLabel: 'Streams',
        badges: const ['STREAMS'],
        description: 'IMDb prefixed stream addon',
        url: 'https://example-addon.test/manifest.json',
        resources: const ['stream'],
        types: const ['movie', 'series'],
        idPrefixes: const ['tt'],
      );

      expect(
        imdbAddon.resolveStreamTargetId(
          mediaType: 'movie',
          imdbId: 'tt1375666',
          tmdbId: '27205',
        ),
        'tt1375666',
      );
    });

    test('caches TMDB-to-IMDb mappings locally in memory', () async {
      await FloxPlaybackProviderService.cacheTmdbToImdbMapping(
        mediaType: 'tv',
        tmdbId: '1399',
        imdbId: 'tt0944947',
      );
      expect(
        FloxPlaybackProviderService.lookupCachedImdbId(
          mediaType: 'series',
          tmdbId: '1399',
        ),
        'tt0944947',
      );
    });

    test('registers all 4 Debrid services and EasyNews + curated External addons', () {
      final connIds = FloxSettingsStore.connections.map((c) => c.id).toSet();
      expect(
        connIds,
        containsAll(<String>[
          'real_debrid',
          'torbox',
          'alldebrid',
          'premiumize',
          'easynews',
          'jackett_prowlarr',
        ]),
      );

      final externals = FloxPlaybackProviderService.curatedExternalCommunityAddons();
      final extNames = externals.map((e) => e.name.toLowerCase()).toList();
      expect(extNames.any((n) => n.contains('umax')), isTrue);
      expect(extNames.any((n) => n.contains('flixstreams')), isTrue);
      expect(extNames.any((n) => n.contains('easynews')), isTrue);
      expect(externals.every((e) => !e.isEnabled && !e.isInstalled), isTrue);
    });

    test('has 23 OTT services with official logo URLs and TV genre mappings', () {
      expect(FloxWatchProviderCatalog.services.length, 23);
      for (final svc in FloxWatchProviderCatalog.services) {
        final logo = FloxWatchProviderCatalog.logoUrlForService(
          svc,
          FloxWatchProviderCatalog.verifiedFallbackLogos,
        );
        expect(logo, isNotNull, reason: '${svc.name} must have a fallback logo URL');
        expect(logo!.startsWith('https://'), isTrue);
      }
      expect(FloxWatchProviderCatalog.tvGenreIdForMovieGenre(28), 10759);
      expect(FloxWatchProviderCatalog.tvGenreIdForMovieGenre(878), 10765);
      expect(FloxWatchProviderCatalog.tvGenreIdForMovieGenre(10752), 10768);
    });

    test('computeSportsClassification tags regions and leagues consistently', () {
      final nfl = computeSportsClassification('US: NFL RedZone HD', 'USA Sports');
      expect(nfl.regionTag, 'US');
      expect(nfl.sportsTags.contains('SPORTS'), isTrue);
      expect(nfl.sportsTags.contains('NFL'), isTrue);

      final cricket =
          computeSportsClassification('IN | Star Sports 1 HD', 'India Sports');
      expect(cricket.regionTag, 'IN');
      expect(cricket.sportsTags.contains('CRICKET'), isTrue);
    });

    test('enforces strict tt\\d+ IMDb IDs and blocks tmdb: fallback on non-tmdb addons', () {
      expect(FloxPlaybackProviderService.isValidImdbId('tt0903747'), isTrue);
      expect(
        FloxPlaybackProviderService.normalizeValidImdbId('tt0903747:1:2'),
        'tt0903747',
      );
      expect(FloxPlaybackProviderService.isValidImdbId('27205'), isFalse);
      expect(FloxPlaybackProviderService.isValidImdbId('tmdb:27205'), isFalse);
      expect(FloxPlaybackProviderService.isValidImdbId('ttabc'), isFalse);

      final emptyPrefixAddon = FloxExtensionItem(
        id: 'comet-test',
        name: 'Comet',
        version: 'v1.0.0',
        categoryLabel: 'Debrid',
        badges: const ['STREAMS'],
        description: 'IMDb-expecting addon with omitted idPrefixes',
        url: 'https://comet.example.test/manifest.json',
        resources: const ['stream'],
        types: const ['movie', 'series'],
        idPrefixes: const [],
      );
      expect(
        emptyPrefixAddon.resolveStreamTargetId(
          mediaType: 'movie',
          imdbId: '27205',
          tmdbId: '27205',
        ),
        isNull,
      );
      expect(
        emptyPrefixAddon.resolveStreamTargetId(
          mediaType: 'movie',
          imdbId: 'tt1375666',
          tmdbId: '27205',
        ),
        'tt1375666',
      );
    });

    test('parses Debrify stream tags, size, seeders, leechers, tracker & age', () {
      const release =
          'Dune.Part.Two.2024.2160p.IMAX.BluRay.REMUX.DV.HDR10+.HEVC.TrueHD.Atmos.DD+\n'
          '👤 142 · ↓ 18 · 💾 48.2 GB · ⚙️ YTS · 3d';
      final badges = FloxPlaybackProviderService.extractQualityBadges(release);
      expect(
        badges,
        containsAll(<String>[
          '4K',
          'REMUX',
          'BluRay',
          'Dolby Vision',
          'HDR10+',
          'IMAX',
          'HEVC',
          'Atmos',
          'DD+',
        ]),
      );
      expect(FloxPlaybackProviderService.extractSeedersCount(release), 142);
      expect(FloxPlaybackProviderService.extractLeechersCount(release), 18);
      expect(
        FloxPlaybackProviderService.extractFileSizeLabel(release),
        '48.2 GB',
      );
      expect(
        FloxPlaybackProviderService.parseFileSizeBytes('48.2 GB'),
        greaterThan(40 * 1024 * 1024 * 1024),
      );
      expect(
        FloxPlaybackProviderService.extractTrackerName(release),
        'YTS',
      );
      expect(FloxPlaybackProviderService.extractAgeLabel(release), '3d');
    });

    test('excludes Live IPTV channels completely from Movie/TV streams', () async {
      final prevEntries = List<IptvChannelEntry>.from(
        FloxIptvIngestionStore.entries,
      );
      try {
        FloxIptvIngestionStore.entries = [
          const IptvChannelEntry(
            id: 'live-1',
            number: '1',
            name: 'Dune Live 24/7',
            group: 'Live TV',
            mediaKind: 'live',
            isLive: true,
            streamUrl: 'https://iptv.example.com/live/101.m3u8',
            currentProgram: 'Live Broadcast',
            currentTimeRange: '00:00-23:59',
            nextProgram: '',
            epgSynopsis: '',
          ),
          const IptvChannelEntry(
            id: 'vod-1',
            number: '2',
            name: 'Dune.Part.Two.2024.1080p.WEB-DL',
            group: 'VOD Movies',
            mediaKind: 'movie',
            isLive: false,
            streamUrl: 'https://iptv.example.com/movie/user/pass/555.mkv',
            currentProgram: '',
            currentTimeRange: '',
            nextProgram: '',
            epgSynopsis: '',
          ),
        ];

        final results =
            await FloxPlaybackProviderService.resolvePersonalMediaServerStreams(
          title: 'Dune Part Two',
          mediaType: 'movie',
        );
        expect(results.any((r) => r.title.contains('Live')), isFalse);
        expect(results.length, 1);
        expect(
          results.first.url,
          'https://iptv.example.com/movie/user/pass/555.mkv',
        );
      } finally {
        FloxIptvIngestionStore.entries = prevEntries;
      }
    });

    test('falls back to Cinemeta /top/search when TMDB /external_ids fails and queries empty/top-level idPrefixes manifests', () async {
      final prevKey = FloxSettingsStore.tmdbApiKey;
      final prevHook = FloxPlaybackProviderService.debugHttpGetOverride;
      final requestedUrls = <String>[];
      try {
        FloxSettingsStore.tmdbApiKey = 'bad_tmdb_key_test';
        FloxPlaybackProviderService.debugHttpGetOverride = (
          url, {
          extraHeaders,
          timeout = const Duration(seconds: 6),
        }) async {
          requestedUrls.add(url);
          if (url.contains('api.themoviedb.org')) {
            return http.Response('{"status_message":"Invalid API key"}', 401);
          }
          if (url.contains('v3-cinemeta.strem.io/catalog/movie/top/search=')) {
            return http.Response(
              jsonEncode({
                'metas': [
                  {
                    'id': 'tt0087182',
                    'name': 'Dune',
                    'releaseInfo': '1984',
                  },
                  {
                    'id': 'tt15239678',
                    'name': 'Dune: Part Two',
                    'releaseInfo': '2024',
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('Not found', 404);
        };

        final resolved = await FloxPlaybackProviderService.resolveImdbId(
          mediaId: '693134',
          title: 'Dune: Part Two',
          mediaType: 'movie',
          releaseYear: '2024',
        );
        expect(resolved, 'tt15239678');
        expect(
          requestedUrls.any(
            (u) => u.contains('/3/movie/693134/external_ids'),
          ),
          isTrue,
        );
        expect(
          requestedUrls.any(
            (u) => u.contains(
              'https://v3-cinemeta.strem.io/catalog/movie/top/search=Dune%3A%20Part%20Two.json',
            ),
          ),
          isTrue,
        );
        expect(
          FloxPlaybackProviderService.lastImdbResolutionTrace,
          contains('via Cinemeta'),
        );

        // Parse manifest declaring types/idPrefixes inside resources[] or omitted
        final resMeta = FloxExtensionItem.parseStremioManifestMetadata({
          'id': 'org.aiostreams.test',
          'name': 'AIOStreams',
          'version': '2.0.0',
          'resources': [
            {
              'name': 'stream',
              'types': ['movie', 'series'],
              'idPrefixes': ['tt'],
            },
          ],
        });
        expect(resMeta.idPrefixes, contains('tt'));
        expect(resMeta.types, containsAll(['movie', 'series']));

        final topLevelMeta = FloxExtensionItem.parseStremioManifestMetadata({
          'id': 'org.comet.test',
          'name': 'Comet',
          'version': '2.0.0',
          'resources': ['stream'],
          'types': ['movie', 'series'],
          'idPrefixes': ['tt'],
        });
        final emptyManifestAddon = FloxExtensionItem(
          id: topLevelMeta.id,
          name: topLevelMeta.name,
          version: topLevelMeta.version,
          categoryLabel: 'Debrid',
          badges: const ['STREAMS'],
          description: 'Omitted idPrefixes',
          url: FloxExtensionItem.normalizeAddonUrl(
            'stremio://comet.example.test/abc%2Fcfg/manifest.json',
          ),
          resources: const [],
          types: const [],
          idPrefixes: const [],
        );
        expect(
          emptyManifestAddon.url,
          'https://comet.example.test/abc%2Fcfg/manifest.json',
        );
        final target = emptyManifestAddon.resolveStreamTargetId(
          mediaType: 'movie',
          imdbId: resolved,
          tmdbId: '693134',
        );
        expect(target, 'tt15239678');
        expect(
          FloxPlaybackProviderService.buildStremioResourceUrl(
            emptyManifestAddon.url,
            resource: 'stream',
            mediaType: 'movie',
            targetId: target!,
          ),
          'https://comet.example.test/abc%2Fcfg/stream/movie/tt15239678.json',
        );
      } finally {
        FloxSettingsStore.tmdbApiKey = prevKey;
        FloxPlaybackProviderService.debugHttpGetOverride = prevHook;
      }
    });

    test('buildPlaybackHeaders injects VLC defaults and preserves overrides', () {
      final defaults = FloxPlayerService.buildPlaybackHeaders();
      expect(defaults['User-Agent'], 'VLC/3.0.20 LibVLC/3.0.20');
      expect(defaults['Accept'], '*/*');

      final merged = FloxPlayerService.buildPlaybackHeaders(
        headers: {
          'User-Agent': 'CustomPlayer/1.0',
          'Referer': 'https://example.com',
        },
      );
      expect(merged['User-Agent'], 'CustomPlayer/1.0');
      expect(merged['Accept'], '*/*');
      expect(merged['Referer'], 'https://example.com');
    });

    test('FloxIptvSportsFilter matches multi-level Region + Sport across playlist', () {
      const channels = [
        IptvChannelEntry(
          id: '1',
          number: '101',
          name: 'US: NFL RedZone HD',
          group: 'USA Sports',
          streamUrl: 'http://ex.test/1.ts',
          currentProgram: 'NFL Sunday',
          currentTimeRange: 'Now',
          nextProgram: 'Postgame',
          epgSynopsis: '',
        ),
        IptvChannelEntry(
          id: '2',
          number: '102',
          name: 'IN | Star Sports 1 HD',
          group: 'India Entertainment',
          streamUrl: 'http://ex.test/2.ts',
          currentProgram: 'Live Cricket',
          currentTimeRange: 'Now',
          nextProgram: 'Highlights',
          epgSynopsis: '',
        ),
        IptvChannelEntry(
          id: '3',
          number: '103',
          name: 'beIN Sports Tennis HD',
          group: 'Global Sports',
          streamUrl: 'http://ex.test/3.ts',
          currentProgram: 'ATP Masters',
          currentTimeRange: 'Now',
          nextProgram: 'WTA Tour',
          epgSynopsis: '',
        ),
        IptvChannelEntry(
          id: '4',
          number: '104',
          name: 'UK: Sky Sports News',
          group: 'UK General',
          streamUrl: 'http://ex.test/4.ts',
          currentProgram: 'News',
          currentTimeRange: 'Now',
          nextProgram: 'News',
          epgSynopsis: '',
        ),
      ];

      final usNfl = FloxIptvSportsFilter.filterSportsChannels(
        channels,
        region: 'US',
        sport: 'NFL',
      );
      expect(usNfl.map((c) => c.id).toList(), ['1']);

      final inCricket = FloxIptvSportsFilter.filterSportsChannels(
        channels,
        region: 'India',
        sport: 'Cricket',
      );
      expect(inCricket.map((c) => c.id).toList(), ['2']);

      final allTennis = FloxIptvSportsFilter.filterSportsChannels(
        channels,
        region: 'All Regions',
        sport: 'Tennis',
      );
      expect(allTennis.map((c) => c.id).toList(), ['3']);

      final allSports = FloxIptvSportsFilter.filterSportsChannels(channels);
      expect(allSports.length, 4);
    });

    test('Link to TV profile sync renames default Admin, switches existing, or creates new', () async {
      SharedPreferences.setMockInitialValues({});
      FloxProfileStorage.cachedProfiles = [];
      FloxProfileStorage.activeProfileId = 'admin';

      // Case 1: Only default Admin + Kids exist -> renames default Admin to Kam
      final renamed = await FloxProfileStorage.applySyncedProfileMetadata({
        'profile': {
          'id': 'kam',
          'name': 'Kam',
          'avatarId': 'wolf',
          'color1Value': 0xFF0284C7,
          'color2Value': 0xFF38BDF8,
        },
      });
      expect(renamed, isNotNull);
      expect(renamed!.name, 'Kam');
      expect(renamed.avatarId, 'wolf');
      expect(FloxProfileStorage.activeProfileNotifier.value?.name, 'Kam');

      // Case 2: Existing profile with matching name -> switches & preserves
      final existing = await FloxProfileStorage.applySyncedProfileMetadata({
        'profileName': 'Kam',
        'avatarId': 'eagle',
      });
      expect(existing, isNotNull);
      expect(existing!.id, renamed.id);
      expect(existing.avatarId, 'eagle');

      // Case 3: Custom profile already exists -> creates new profile & activates it
      final created = await FloxProfileStorage.applySyncedProfileMetadata({
        'profile': {
          'id': 'alex',
          'name': 'Alex',
          'avatarId': 'lion',
          'color1Value': 0xFF059669,
          'color2Value': 0xFF34D399,
        },
      });
      expect(created, isNotNull);
      expect(created!.name, 'Alex');
      expect(FloxProfileStorage.activeProfileId, created.id);
      expect(FloxProfileStorage.activeProfileNotifier.value?.name, 'Alex');
    });

    test('WebDavSyncManager pushes PUT and pulls GET with Basic Auth & validation', () async {
      SharedPreferences.setMockInitialValues({});
      FloxProfileStorage.activeProfileId = 'admin';
      final rd = FloxSettingsStore.connectionById('real_debrid');
      rd.apiKey = 'RD_TEST_TOKEN_123';
      rd.isConnected = true;
      rd.statusText = 'Connected';

      String? uploadedBody;
      String? seenAuthHeader;
      final mockClient = MockClient((req) async {
        seenAuthHeader = req.headers['Authorization'];
        if (req.method == 'PUT') {
          uploadedBody = req.body;
          return http.Response('', 201);
        }
        if (req.method == 'GET') {
          return http.Response(uploadedBody ?? '{}', 200);
        }
        return http.Response('Method Not Allowed', 405);
      });

      final pushRes = await WebDavSyncManager.instance.pushConfig(
        fileUrl: 'https://dav.example.com/flox_config.json',
        username: 'alice',
        password: 'app-password',
        client: mockClient,
      );
      expect(pushRes.ok, isTrue);
      expect(
        seenAuthHeader,
        WebDavSyncManager.buildBasicAuthHeader('alice', 'app-password'),
      );
      expect(uploadedBody, isNotNull);
      expect(uploadedBody, contains('RD_TEST_TOKEN_123'));

      // Wipe in-memory token and pull it back from WebDAV
      rd.apiKey = '';
      rd.isConnected = false;

      final pullRes = await WebDavSyncManager.instance.pullConfig(
        fileUrl: 'https://dav.example.com/flox_config.json',
        username: 'alice',
        password: 'app-password',
        client: mockClient,
      );
      expect(pullRes.ok, isTrue);
      expect(FloxSettingsStore.connectionById('real_debrid').apiKey, 'RD_TEST_TOKEN_123');
      expect(FloxSettingsStore.connectionById('real_debrid').isConnected, isTrue);

      final savedCfg = await WebDavSyncManager.instance.loadConfig();
      expect(savedCfg.fileUrl, 'https://dav.example.com/flox_config.json');
      expect(savedCfg.username, 'alice');
      expect(savedCfg.password, 'app-password');
    });

    test('Wave 2.1 Indian OTT catalog, ZEE5 logo fix, JioHotstar dedup & TMDB v3/v4 auth', () {
      expect(FloxWatchProviderCatalog.indianOttServices.length, 21);
      expect(FloxWatchProviderCatalog.restOfWorldOttServices.length, 12);

      // Single merged JioHotstar entry (122 | 220) — no duplicate disney_hotstar_in
      final hotstarEntries = FloxWatchProviderCatalog.indianOttServices
          .where((s) => s.name.toLowerCase().contains('hotstar'))
          .toList();
      expect(hotstarEntries.length, 1);
      expect(hotstarEntries.first.id, 'jiohotstar');
      expect(hotstarEntries.first.defaultProviderIds, [122, 220]);

      // Saved-order migration collapses legacy duplicates into one jiohotstar
      expect(
        FloxHomeLayoutStore.migrateIndianOttOrder(
          ['disney_hotstar_in', 'zee5', 'jiohotstar', 'aha'],
        ),
        ['jiohotstar', 'zee5', 'aha'],
      );

      // ZEE5 uses provider_id 232 and never the Microsoft Store clapperboard hash
      final zee5Logo = FloxWatchProviderCatalog.verifiedFallbackLogos[232] ?? '';
      expect(zee5Logo, isNot(contains('5vfrJQgNe9UnHVgVNAwZTy0Jo9o')));

      // TMDB v3 vs v4 JWT request routing
      final v3Req = FloxIptvIngestionService.buildTmdbRequest(
        '/3/discover/movie',
        apiKeyOrToken: '  abcd1234efgh5678ijkl9012mnop3456 \n',
      );
      expect(v3Req.uri.queryParameters['api_key'], 'abcd1234efgh5678ijkl9012mnop3456');
      expect(v3Req.headers.containsKey('Authorization'), isFalse);

      final v4Req = FloxIptvIngestionService.buildTmdbRequest(
        '/3/discover/movie',
        apiKeyOrToken: 'eyJhbGciOiJIUzI1NiJ9.payload.signature1234567890',
      );
      expect(v4Req.uri.queryParameters.containsKey('api_key'), isFalse);
      expect(
        v4Req.headers['Authorization'],
        'Bearer eyJhbGciOiJIUzI1NiJ9.payload.signature1234567890',
      );

      // Firestore metadata.tmdbApiKey extraction
      expect(
        FloxProfileStorage.extractTmdbKeyFromMap({
          'metadata': {'tmdbApiKey': '  my_vault_key_999 \n'},
        }),
        'my_vault_key_999',
      );

      final genreIds = FloxWatchProviderCatalog.genres.map((g) => g.id).toSet();
      expect(genreIds, containsAll(['reality', 'romance', 'history']));
      final reality = FloxWatchProviderCatalog.genres.firstWhere((g) => g.id == 'reality');
      final romance = FloxWatchProviderCatalog.genres.firstWhere((g) => g.id == 'romance');
      final history = FloxWatchProviderCatalog.genres.firstWhere((g) => g.id == 'history');
      expect(reality.tmdbTvGenreId, 10764);
      expect(romance.tmdbMovieGenreId, 10749);
      expect(history.tmdbMovieGenreId, 36);
    });

    test('Wave 2.2 ContentRatingService parses IN -> US -> fallback ratings and maps badge colors', () {
      // Movie release_dates: IN prioritized over US
      expect(
        FloxContentRatingService.parseMovieReleaseDates({
          'results': [
            {
              'iso_3166_1': 'US',
              'release_dates': [
                {'certification': 'R'},
              ],
            },
            {
              'iso_3166_1': 'IN',
              'release_dates': [
                {'certification': 'U/A 16+'},
              ],
            },
          ],
        }),
        'UA 16+',
      );

      // TV content_ratings: falls back to US when IN missing, then first non-empty
      expect(
        FloxContentRatingService.parseTvContentRatings({
          'results': [
            {'iso_3166_1': 'DE', 'rating': '18'},
            {'iso_3166_1': 'US', 'rating': 'TV-MA'},
          ],
        }),
        'TV-MA',
      );
      expect(
        FloxContentRatingService.parseTvContentRatings({
          'results': [
            {'iso_3166_1': 'SG', 'rating': '21'},
          ],
        }),
        '21',
      );

      // Color palette verification
      expect(
        FloxContentRatingService.badgeColorForRating('TV-MA').toARGB32(),
        0xFFDC2626,
      );
      expect(
        FloxContentRatingService.badgeColorForRating('21').toARGB32(),
        0xFFDC2626,
      );
      expect(
        FloxContentRatingService.badgeColorForRating('UA 16+').toARGB32(),
        0xFFD97706,
      );
      expect(
        FloxContentRatingService.badgeColorForRating('PG').toARGB32(),
        0xFF2563EB,
      );
      expect(
        FloxContentRatingService.badgeColorForRating('U').toARGB32(),
        0xFF059669,
      );
    });

    test('Wave 3 picks English audio/subtitles, parses OpenSubtitles and best trailer', () {
      FloxAudioTrack a(int i, String lang, String label, {bool sel = false, int ch = 2}) =>
          FloxAudioTrack(
            groupIndex: i,
            trackIndex: 0,
            id: 'a$i',
            label: label,
            language: lang,
            codecs: 'ac3',
            channelCount: ch,
            bitrate: -1,
            selected: sel,
          );
      FloxSubtitleTrack s(int i, String lang, String label, {bool sel = false}) =>
          FloxSubtitleTrack(
            groupIndex: i,
            trackIndex: 0,
            id: 's$i',
            label: label,
            language: lang,
            mimeType: 'text/vtt',
            selected: sel,
          );

      // Multi-audio: non-English selected -> picks English
      final pickAudio = FloxSubtitleAutoSelect.pickEnglishAudio([
        a(0, 'hin', 'Hindi', sel: true),
        a(1, 'eng', 'English', ch: 6),
      ]);
      expect(pickAudio?.groupIndex, 1);
      // Single audio track -> no change; English already selected -> no change
      expect(FloxSubtitleAutoSelect.pickEnglishAudio([a(0, 'hin', 'Hindi')]), isNull);
      expect(
        FloxSubtitleAutoSelect.pickEnglishAudio([
          a(0, 'en', 'English', sel: true),
          a(1, 'hin', 'Hindi'),
        ]),
        isNull,
      );

      // Subtitles: prefers non-forced English over forced/SDH
      final pickSub = FloxSubtitleAutoSelect.pickEnglishSubtitle([
        s(0, 'en', 'English (Forced)'),
        s(1, 'eng', 'English SDH'),
        s(2, 'en', 'English'),
        s(3, 'es', 'Spanish'),
      ]);
      expect(pickSub?.groupIndex, 2);
      expect(FloxSubtitleAutoSelect.pickEnglishSubtitle([s(0, 'es', 'Spanish')]), isNull);
      expect(FloxSubtitleAutoSelect.hasEnglishSubtitle([s(0, 'fr', 'French')]), isFalse);

      // OpenSubtitles payload + target ids
      expect(
        FloxSubtitleAutoSelect.parseBestEnglishSubtitleUrl({
          'subtitles': [
            {'lang': 'spa', 'url': 'https://x/es.srt'},
            {'lang': 'eng', 'url': 'https://x/en.srt'},
          ],
        }),
        'https://x/en.srt',
      );
      expect(
        FloxSubtitleAutoSelect.subtitleTargetId(
          imdbId: 'tt1234567',
          isSeries: true,
          season: 1,
          episode: 2,
        ),
        'tt1234567:1:2',
      );
      expect(FloxSubtitleAutoSelect.mimeForUrl('https://x/a.vtt?x=1'), 'text/vtt');

      // Trailer selection: official Trailer beats Teaser; YouTube only
      expect(
        FloxTrailerService.pickBestTrailerKey({
          'results': [
            {'site': 'Vimeo', 'type': 'Trailer', 'official': true, 'key': 'vim'},
            {'site': 'YouTube', 'type': 'Teaser', 'official': true, 'key': 'teaser'},
            {'site': 'YouTube', 'type': 'Trailer', 'official': false, 'key': 'fan'},
            {'site': 'YouTube', 'type': 'Trailer', 'official': true, 'key': 'best'},
          ],
        }),
        'best',
      );
      expect(FloxTrailerService.pickBestTrailerKey({'results': []}), isNull);
      expect(FloxTrailerService.extractNumericId('tmdb:603'), '603');
      expect(FloxTrailerService.extractNumericId('tt0133093'), isNull);
      expect(
        FloxTrailerService.embedUrl('abc'),
        'https://www.youtube-nocookie.com/embed/abc?autoplay=1&controls=1&rel=0&playsinline=1',
      );
    });

    test('all 4 version locations are synced to 1.2.11+40', () {
      expect(FloxVersionService.appVersion, '1.2.11');
      expect(FloxVersionService.appBuildNumber, '40');
      expect(FloxChangelogData.releases.first.version, 'v1.2.11');
      expect(
        FloxChangelogData.releases.map((r) => r.version).take(5).toList(),
        ['v1.2.11', 'v1.2.10', 'v1.2.9', 'v1.2.8', 'v1.2.7'],
      );

      final pubspecText = File('pubspec.yaml').readAsStringSync();
      expect(pubspecText, contains('version: 1.2.11+40'));

      final rootVer = jsonDecode(File('version.json').readAsStringSync())
          as Map<String, dynamic>;
      expect(rootVer['version'], '1.2.11');
      expect(rootVer['build_number'], '40');
      expect(rootVer['buildNumber'], 40);

      final webVer = jsonDecode(File('web/version.json').readAsStringSync())
          as Map<String, dynamic>;
      expect(webVer['version'], '1.2.11');
      expect(webVer['build_number'], '40');
      expect(webVer['buildNumber'], 40);
    });
  });
}
