import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flox/addons_screen.dart';
import 'package:flox/changelog_data.dart';
import 'package:flox/flox_version_service.dart';
import 'package:flox/playback_provider_service.dart';
import 'package:flox/settings_screen.dart';

void main() {
  group('Unified Stream Aggregator & Provider Registry (Bug 1)', () {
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

    test('all 4 version locations are synced to 1.1.3+14', () {
      expect(FloxVersionService.appVersion, '1.1.3');
      expect(FloxVersionService.appBuildNumber, '14');
      expect(FloxChangelogData.releases.first.version, 'v1.1.3');

      final pubspecText = File('pubspec.yaml').readAsStringSync();
      expect(pubspecText, contains('version: 1.1.3+14'));

      final rootVer = jsonDecode(File('version.json').readAsStringSync())
          as Map<String, dynamic>;
      expect(rootVer['version'], '1.1.3');
      expect(rootVer['build_number'], '14');

      final webVer = jsonDecode(File('web/version.json').readAsStringSync())
          as Map<String, dynamic>;
      expect(webVer['version'], '1.1.3');
      expect(webVer['build_number'], '14');
    });
  });
}
