import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flox/addons_screen.dart';
import 'package:flox/changelog_data.dart';
import 'package:flox/flox_media_engine.dart';
import 'package:flox/flox_services_rail.dart';
import 'package:flox/flox_version_service.dart';
import 'package:flox/playback_provider_service.dart';
import 'package:flox/settings_screen.dart';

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

    test('builds desktop protocol URIs for VLC, PotPlayer, MPV, IINA, and DeoVR', () {
      const sample = 'https://example.com/live/channel.m3u8';
      expect(
        FloxMediaEngine.buildDesktopExternalProtocolUri('vlc', sample),
        'vlc://$sample',
      );
      expect(
        FloxMediaEngine.buildDesktopExternalProtocolUri('potplayer', sample),
        'potplayer://$sample',
      );
      expect(
        FloxMediaEngine.buildDesktopExternalProtocolUri('mpv', sample),
        'mpv://$sample',
      );
      expect(
        FloxMediaEngine.buildDesktopExternalProtocolUri('iina', sample),
        'iina://weblink?url=${Uri.encodeComponent(sample)}',
      );
      expect(
        FloxMediaEngine.buildDesktopExternalProtocolUri('deovr', sample),
        'deovr://$sample',
      );
    });

    test('all 4 version locations are synced to 1.1.7+18', () {
      expect(FloxVersionService.appVersion, '1.1.7');
      expect(FloxVersionService.appBuildNumber, '18');
      expect(FloxChangelogData.releases.first.version, 'v1.1.7');
      expect(
        FloxChangelogData.releases.map((r) => r.version).take(4).toList(),
        ['v1.1.7', 'v1.1.6', 'v1.1.5', 'v1.1.4'],
      );

      final pubspecText = File('pubspec.yaml').readAsStringSync();
      expect(pubspecText, contains('version: 1.1.7+18'));

      final rootVer = jsonDecode(File('version.json').readAsStringSync())
          as Map<String, dynamic>;
      expect(rootVer['version'], '1.1.7');
      expect(rootVer['build_number'], '18');
      expect(rootVer['buildNumber'], 18);

      final webVer = jsonDecode(File('web/version.json').readAsStringSync())
          as Map<String, dynamic>;
      expect(webVer['version'], '1.1.7');
      expect(webVer['build_number'], '18');
      expect(webVer['buildNumber'], 18);
    });
  });
}
