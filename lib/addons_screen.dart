import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'flox_qr_import.dart';
import 'flox_typography.dart';
import 'iptv_ingestion.dart';
import 'profile_storage.dart';
import 'services/stremio_addons_catalog_service.dart';
import 'settings_screen.dart';
import 'tv_focus.dart';

enum AddonCategory { stremio, torrentEngines, cloudStreamRepos, externalAddons }

enum AddonSourceFilter { installed, official, community, external }

enum AddonTypeFilter { all, catalog, streams, subtitles, metadata }

class FloxExtensionItem {
  final String id;
  final String name;
  String version;
  final String categoryLabel;
  List<String> badges;
  String description;
  final String url;
  final AddonSourceFilter sourceType;
  final bool needsDebrid;
  bool isInstalled;
  bool isEnabled;
  List<String> pluginNames;
  List<String> resources;
  List<String> types;
  List<String> idPrefixes;

  FloxExtensionItem({
    required this.id,
    required this.name,
    required this.version,
    required this.categoryLabel,
    required this.badges,
    required this.description,
    required this.url,
    this.sourceType = AddonSourceFilter.official,
    this.needsDebrid = false,
    this.isInstalled = false,
    this.isEnabled = true,
    this.pluginNames = const [],
    this.resources = const [],
    this.types = const [],
    this.idPrefixes = const [],
  });

  /// Parses standard Stremio `manifest.json` fields (`id`, `name`, `version`,
  /// `description`, `resources`, `types`, `idPrefixes`).
  static ({
    String id,
    String name,
    String version,
    String description,
    List<String> badges,
    List<String> resources,
    List<String> types,
    List<String> idPrefixes,
  }) parseStremioManifestMetadata(
    Map<String, dynamic> data, {
    String fallbackId = '',
    String fallbackName = 'Custom External Addon',
    String fallbackVersion = 'v1.0.0',
    String fallbackDescription = '',
  }) {
    final id = (data['id'] ?? '').toString().trim();
    final name = (data['name'] ?? '').toString().trim();
    final rawVer = (data['version'] ?? '').toString().trim();
    final desc = (data['description'] ?? '').toString().trim();

    final parsedTypes = <String>{};
    final typesList = data['types'];
    if (typesList is List) {
      for (final t in typesList) {
        final s = t.toString().trim().toLowerCase();
        if (s.isNotEmpty) parsedTypes.add(s);
      }
    }

    final parsedPrefixes = <String>{};
    final prefixesList = data['idPrefixes'];
    if (prefixesList is List) {
      for (final p in prefixesList) {
        final s = p.toString().trim();
        if (s.isNotEmpty) parsedPrefixes.add(s);
      }
    }

    final parsedResources = <String>[];
    final badges = <String>[];
    final resList = data['resources'];
    if (resList is List) {
      for (final r in resList) {
        final rName = (r is Map ? r['name'] : r)?.toString().trim() ?? '';
        if (rName.isNotEmpty) {
          final normRes = rName.toLowerCase();
          parsedResources.add(normRes);
          badges.add(rName.toUpperCase());
          if (r is Map && normRes.contains('stream')) {
            final resTypes = r['types'];
            if (resTypes is List) {
              for (final t in resTypes) {
                final s = t.toString().trim().toLowerCase();
                if (s.isNotEmpty) parsedTypes.add(s);
              }
            }
            final resPrefixes = r['idPrefixes'];
            if (resPrefixes is List) {
              for (final p in resPrefixes) {
                final s = p.toString().trim();
                if (s.isNotEmpty) parsedPrefixes.add(s);
              }
            }
          }
        }
      }
    }
    if (!badges.any((b) => b.contains('STREAM'))) {
      badges.add('STREAMS');
    }

    return (
      id: id.isNotEmpty ? id : fallbackId,
      name: name.isNotEmpty ? name : fallbackName,
      version: rawVer.isNotEmpty
          ? (rawVer.startsWith('v') ? rawVer : 'v$rawVer')
          : fallbackVersion,
      description: desc.isNotEmpty ? desc : fallbackDescription,
      badges: badges.take(4).toList(),
      resources: parsedResources.toSet().toList(),
      types: parsedTypes.toList(),
      idPrefixes: parsedPrefixes.toList(),
    );
  }

  /// Normalizes `stremio://` addon URLs into fetchable `https://` endpoints.
  static String normalizeAddonUrl(String rawUrl) {
    var trimmed = rawUrl.trim().replaceAll('"', '').replaceAll("'", '');
    if (trimmed.toLowerCase().startsWith('stremio://')) {
      trimmed = 'https://${trimmed.substring('stremio://'.length)}';
    }
    return trimmed;
  }

  bool supportsStreamQuery(String mediaType, String? itemId) {
    final normType = mediaType.trim().toLowerCase();
    final isSeriesLike = normType == 'series' || normType == 'tv';
    if (resources.isNotEmpty &&
        !resources.any((r) => r.toLowerCase().contains('stream'))) {
      return false;
    }
    final isImdbTarget =
        itemId != null && RegExp(r'^tt\d+').hasMatch(itemId.trim());
    // When a valid IMDb ID (tt...) is resolved, never block a stream addon due
    // to omitted/non-standard top-level idPrefixes or types metadata.
    if (isImdbTarget) {
      return providesStreams;
    }
    if (types.isNotEmpty) {
      final matchesType = types.any((t) {
        final lt = t.toLowerCase();
        if (isSeriesLike) return lt == 'series' || lt == 'tv' || lt == 'anime';
        return lt == normType;
      });
      if (!matchesType) return false;
    }
    if (idPrefixes.isNotEmpty && itemId != null && itemId.isNotEmpty) {
      final matchesPrefix = idPrefixes.any(
        (prefix) => itemId.toLowerCase().startsWith(prefix.toLowerCase()),
      );
      if (!matchesPrefix) return false;
    }
    return true;
  }

  /// Resolves the best stream target ID (`tt...` or `tmdb:...`) supported by
  /// this addon's declared `idPrefixes` and `types`.
  String? resolveStreamTargetId({
    required String mediaType,
    String? imdbId,
    String? tmdbId,
    int? season,
    int? episode,
  }) {
    final normType = mediaType.trim().toLowerCase() == 'tv' ||
            mediaType.trim().toLowerCase().contains('series')
        ? 'series'
        : 'movie';
    final epSuffix =
        normType == 'series' ? ':${season ?? 1}:${episode ?? 1}' : '';
    final cleanImdb = (imdbId ?? '').trim().split(':').first.trim();
    final imdbTarget =
        RegExp(r'^tt\d+$').hasMatch(cleanImdb) ? '$cleanImdb$epSuffix' : null;
    final cleanTmdb = (tmdbId ?? '')
        .trim()
        .replaceFirst(RegExp(r'^(tmdb|movie|tv):?', caseSensitive: false), '');
    final explicitTmdbOnly =
        idPrefixes.any((p) => p.trim().toLowerCase().contains('tmdb')) &&
            !idPrefixes.any((p) => p.trim().toLowerCase().startsWith('tt'));
    final explicitTmdbPrefix =
        idPrefixes.any((p) => p.trim().toLowerCase().contains('tmdb'));
    final tmdbTarget = explicitTmdbPrefix && RegExp(r'^\d+$').hasMatch(cleanTmdb)
        ? 'tmdb:$cleanTmdb$epSuffix'
        : null;

    if (explicitTmdbOnly &&
        tmdbTarget != null &&
        supportsStreamQuery(normType, tmdbTarget)) {
      return tmdbTarget;
    }
    if (imdbTarget != null && supportsStreamQuery(normType, imdbTarget)) {
      return imdbTarget;
    }
    if (tmdbTarget != null && supportsStreamQuery(normType, tmdbTarget)) {
      return tmdbTarget;
    }
    return null;
  }

  bool get providesStreams {
    final upperBadges = badges.map((b) => b.toUpperCase()).toList();
    return resources.any((r) => r.contains('stream')) ||
        upperBadges.any(
          (b) =>
              b.contains('STREAM') ||
              b.contains('DEBRID') ||
              b.contains('USENET') ||
              b.contains('4K') ||
              b.contains('FAST') ||
              b.contains('EXTERNAL'),
        ) ||
        sourceType == AddonSourceFilter.external;
  }

  bool get providesSubtitles {
    final upperBadges = badges.map((b) => b.toUpperCase()).toList();
    return resources.any((r) => r.contains('subtitle')) ||
        upperBadges.any((b) => b.contains('SUBTITLE')) ||
        categoryLabel.toLowerCase().contains('subtitle') ||
        name.toLowerCase().contains('subtitle');
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'version': version,
        'categoryLabel': categoryLabel,
        'badges': badges,
        'description': description,
        'url': url,
        'sourceType': sourceType.name,
        'needsDebrid': needsDebrid,
        'isInstalled': isInstalled,
        'isEnabled': isEnabled,
        'pluginNames': pluginNames,
        'resources': resources,
        'types': types,
        'idPrefixes': idPrefixes,
      };

  factory FloxExtensionItem.fromJson(Map<String, dynamic> m) {
    final sourceName = (m['sourceType'] ?? 'community').toString();
    final restoredSource = AddonSourceFilter.values.firstWhere(
      (e) => e.name == sourceName,
      orElse: () => AddonSourceFilter.community,
    );
    return FloxExtensionItem(
      id: (m['id'] ?? '').toString(),
      name: (m['name'] ?? 'Addon').toString(),
      version: (m['version'] ?? 'v1.0.0').toString(),
      categoryLabel: (m['categoryLabel'] ?? 'Movie & Series').toString(),
      badges: (m['badges'] as List?)?.map((e) => e.toString()).toList() ??
          const ['STREAMS'],
      description: (m['description'] ?? '').toString(),
      url: normalizeAddonUrl((m['url'] ?? '').toString()),
      sourceType: restoredSource,
      needsDebrid: m['needsDebrid'] == true,
      isInstalled: m['isInstalled'] == true,
      isEnabled: m['isEnabled'] != false,
      pluginNames:
          (m['pluginNames'] as List?)?.map((e) => e.toString()).toList() ??
              const [],
      resources:
          (m['resources'] as List?)?.map((e) => e.toString()).toList() ??
              const [],
      types:
          (m['types'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      idPrefixes:
          (m['idPrefixes'] as List?)?.map((e) => e.toString()).toList() ??
              const [],
    );
  }
}

class AddonsRegistry {
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);
  static bool _isRefreshingManifests = false;

  static void notifyChanged() {
    revision.value++;
  }

  static String _buildUrl(String sub, String domain, String path) =>
      'https://$sub.$domain$path';

  static List<FloxExtensionItem> defaultStremioAddons() => [
    FloxExtensionItem(
      id: 'cinemeta',
      name: 'Cinemeta',
      version: 'v3.0.14',
      categoryLabel: 'Movie & Series',
      badges: ['CATALOG', 'METADATA'],
      description:
          'Official Stremio addon for movie and series catalogs & metadata',
      url: _buildUrl('v3-cinemeta', 'strem.io', '/manifest.json'),
      sourceType: AddonSourceFilter.official,
      isInstalled: true,
      isEnabled: true,
    ),
    FloxExtensionItem(
      id: 'opensubtitles-pro',
      name: 'OpenSubtitles PRO',
      version: 'v0.1.0',
      categoryLabel: 'Subtitles',
      badges: ['SUBTITLES'],
      description: 'Ad-free and spam-free multi-language subtitles addon',
      url: _buildUrl('opensubtitlesv3-pro', 'dexter21767.com', '/manifest.json'),
      sourceType: AddonSourceFilter.official,
      isInstalled: true,
      isEnabled: true,
    ),
    FloxExtensionItem(
      id: 'opensubtitles-v3',
      name: 'OpenSubtitles v3',
      version: 'v1.0.0',
      categoryLabel: 'Subtitles',
      badges: ['SUBTITLES'],
      description: 'Official OpenSubtitles v3 addon for Stremio',
      url: _buildUrl('opensubtitles-v3', 'strem.io', '/manifest.json'),
      sourceType: AddonSourceFilter.official,
      isInstalled: true,
      isEnabled: true,
    ),
    FloxExtensionItem(
      id: 'aiostreams',
      name: 'AIOStreams | ElfHosted',
      version: 'v2.14.0',
      categoryLabel: 'All-in-One Aggregator',
      badges: ['STREAMS', '4K HDR'],
      description:
          'Aggregates & deduplicates multiple Debrid/Usenet scrapers with quality & codec filtering.',
      url: _buildUrl('aiostreams', 'elfhosted.com', '/manifest.json'),
      sourceType: AddonSourceFilter.community,
      needsDebrid: true,
      isInstalled: false,
      isEnabled: false,
    ),
    FloxExtensionItem(
      id: 'torrentio',
      name: 'Torrentio',
      version: 'v0.0.15',
      categoryLabel: 'Movie, Series & Anime',
      badges: ['STREAMS', '4K HDR'],
      description:
          'Cached Debrid & torrent streams (auto-injects your connected RD / TorBox / AD key).',
      url: _buildUrl('torrentio', 'strem.fun', '/manifest.json'),
      sourceType: AddonSourceFilter.community,
      needsDebrid: true,
      isInstalled: false,
      isEnabled: false,
    ),
    FloxExtensionItem(
      id: 'comet-elfhosted',
      name: 'Comet | ElfHosted',
      version: 'v2.0.0',
      categoryLabel: 'Movie & Series',
      badges: ['STREAMS', 'FAST'],
      description:
          'Fast Stremio torrent & Debrid search addon with cached instant playback.',
      url: _buildUrl('comet', 'elfhosted.com', '/manifest.json'),
      sourceType: AddonSourceFilter.community,
      needsDebrid: true,
      isInstalled: false,
      isEnabled: false,
    ),
    FloxExtensionItem(
      id: 'mediafusion-elfhosted',
      name: 'MediaFusion | ElfHosted',
      version: 'v4.3.0',
      categoryLabel: 'Movie, Series, Regional & Live TV',
      badges: ['CATALOG', 'STREAMS'],
      description:
          'Universal Stremio addon for movies, series, Indian/regional content, sports & Debrid.',
      url: _buildUrl('mediafusion', 'elfhosted.com', '/manifest.json'),
      sourceType: AddonSourceFilter.community,
      needsDebrid: true,
      isInstalled: false,
      isEnabled: false,
    ),
    FloxExtensionItem(
      id: 'knightcrawler',
      name: 'KnightCrawler | ElfHosted',
      version: 'v2.0.4',
      categoryLabel: 'Movie & Series',
      badges: ['STREAMS'],
      description: 'High-speed cached torrent & Debrid metadata crawler.',
      url: _buildUrl('knightcrawler', 'elfhosted.com', '/manifest.json'),
      sourceType: AddonSourceFilter.community,
      needsDebrid: true,
      isInstalled: false,
      isEnabled: false,
    ),
    FloxExtensionItem(
      id: 'jackettio',
      name: 'Jackettio | ElfHosted',
      version: 'v1.4.2',
      categoryLabel: 'Indexer Bridge',
      badges: ['STREAMS'],
      description: 'Connects Jackett/Prowlarr indexers to your Debrid cloud.',
      url: _buildUrl('jackettio', 'elfhosted.com', '/manifest.json'),
      sourceType: AddonSourceFilter.community,
      needsDebrid: true,
      isInstalled: false,
      isEnabled: false,
    ),
    FloxExtensionItem(
      id: 'anime-kitsu',
      name: 'Anime Kitsu',
      version: 'v0.0.10',
      categoryLabel: 'Anime Catalog & Metadata',
      badges: ['CATALOG', 'METADATA'],
      description: 'Complete anime catalogs, seasons, and Kitsu metadata.',
      url: _buildUrl('anime-kitsu', 'strem.fun', '/manifest.json'),
      sourceType: AddonSourceFilter.community,
      isInstalled: false,
      isEnabled: false,
    ),
    FloxExtensionItem(
      id: 'tmdb-addon',
      name: 'The Movie Database (TMDB)',
      version: 'v2.3.0',
      categoryLabel: 'Catalog & Metadata',
      badges: ['CATALOG', 'METADATA'],
      description: 'Trending, popular, and genre catalogs powered by TMDB.',
      url: _buildUrl(
        '94c8cb9f702d-tmdb-addon',
        'baby-beamup.club',
        '/manifest.json',
      ),
      sourceType: AddonSourceFilter.community,
      isInstalled: false,
      isEnabled: false,
    ),
    FloxExtensionItem(
      id: 'streaming-catalogs',
      name: 'Streaming Catalogs',
      version: 'v1.1.0',
      categoryLabel: 'Netflix, Prime, Disney+, Apple TV+',
      badges: ['CATALOG'],
      description: 'Top 10 and trending rows from major streaming platforms.',
      url: _buildUrl(
        '7a82163c306e-stremio-netflix-catalog-addon',
        'baby-beamup.club',
        '/manifest.json',
      ),
      sourceType: AddonSourceFilter.community,
      isInstalled: false,
      isEnabled: false,
    ),
  ];

  static final List<FloxExtensionItem> sharedStremioAddons =
      defaultStremioAddons();

  static List<FloxExtensionItem> defaultTorrentEngines() => [
    FloxExtensionItem(
      id: 'engine-torrentio',
      name: 'Torrentio Scraper Engine',
      version: 'v0.0.15',
      categoryLabel: 'YTS • EZTV • RARBG • 1337x • TorrentGalaxy',
      badges: ['STREAMS', 'DEBRID'],
      description: 'Multi-tracker torrent & cached Debrid resolver engine.',
      url: _buildUrl('torrentio', 'strem.fun', '/manifest.json'),
      sourceType: AddonSourceFilter.community,
      needsDebrid: true,
      isInstalled: true,
      isEnabled: true,
    ),
    FloxExtensionItem(
      id: 'engine-comet',
      name: 'Comet BitTorrent & Zilean Engine',
      version: 'v2.0.0',
      categoryLabel: 'DMM Hashlists • Torrentio • MediaFusion',
      badges: ['STREAMS', 'FAST'],
      description: 'High-concurrency torrent & Debrid cache search engine.',
      url: _buildUrl('comet', 'elfhosted.com', '/manifest.json'),
      sourceType: AddonSourceFilter.community,
      needsDebrid: true,
      isInstalled: false,
      isEnabled: false,
    ),
    FloxExtensionItem(
      id: 'engine-mediafusion',
      name: 'MediaFusion P2P & Debrid Engine',
      version: 'v4.3.0',
      categoryLabel: 'TamilMV • TamilBlasters • YTS • 1337x • Live',
      badges: ['STREAMS', 'REGIONAL'],
      description:
          'Multi-region torrent & Debrid indexer with Indian & global trackers.',
      url: _buildUrl('mediafusion', 'elfhosted.com', '/manifest.json'),
      sourceType: AddonSourceFilter.community,
      needsDebrid: true,
      isInstalled: false,
      isEnabled: false,
    ),
    FloxExtensionItem(
      id: 'engine-knightcrawler',
      name: 'KnightCrawler DHT Engine',
      version: 'v2.0.4',
      categoryLabel: 'DHT • BitSearch • RuTracker',
      badges: ['STREAMS'],
      description: 'Distributed DHT torrent crawler with Debrid instant check.',
      url: _buildUrl('knightcrawler', 'elfhosted.com', '/manifest.json'),
      sourceType: AddonSourceFilter.community,
      needsDebrid: true,
      isInstalled: false,
      isEnabled: false,
    ),
    FloxExtensionItem(
      id: 'engine-usenet',
      name: 'UsenetStreamer (NZB / Easynews)',
      version: 'v1.2.0',
      categoryLabel: 'Usenet • TorBox Usenet • Easynews',
      badges: ['STREAMS', 'USENET'],
      description: 'Direct NZB & Usenet streaming bridge for TorBox & Easynews.',
      url: _buildUrl('usenetstreamer', 'elfhosted.com', '/manifest.json'),
      sourceType: AddonSourceFilter.community,
      needsDebrid: true,
      isInstalled: false,
      isEnabled: false,
    ),
    FloxExtensionItem(
      id: 'engine-knaben',
      name: 'Knaben Torrent Search',
      version: 'v1.0.0',
      categoryLabel: 'Knaben API • Movies, Series & Anime',
      badges: ['STREAMS', 'DEBRID'],
      description: 'Public torrent indexer resolved via active Real-Debrid / TorBox.',
      url: 'https://api.knaben.org/v1',
      sourceType: AddonSourceFilter.community,
      needsDebrid: true,
      isInstalled: true,
      isEnabled: true,
    ),
    FloxExtensionItem(
      id: 'engine-tpb',
      name: 'ThePirateBay (APIBay)',
      version: 'v1.0.0',
      categoryLabel: 'TPB API • Verified Magnet Indexer',
      badges: ['STREAMS', 'DEBRID'],
      description: 'Fast TPB torrent search resolved via active Real-Debrid / TorBox.',
      url: 'https://apibay.org/q.php',
      sourceType: AddonSourceFilter.community,
      needsDebrid: true,
      isInstalled: true,
      isEnabled: true,
    ),
    FloxExtensionItem(
      id: 'engine-nyaa',
      name: 'Nyaa.si Anime Engine',
      version: 'v1.0.0',
      categoryLabel: 'Nyaa RSS • Anime & Asian Cinema',
      badges: ['STREAMS', 'DEBRID'],
      description: 'Anime & batch torrent search resolved via Real-Debrid / TorBox.',
      url: 'https://nyaa.si/?page=rss',
      sourceType: AddonSourceFilter.community,
      needsDebrid: true,
      isInstalled: true,
      isEnabled: true,
    ),
    FloxExtensionItem(
      id: 'engine-solidtorrents',
      name: 'SolidTorrents Engine',
      version: 'v1.0.0',
      categoryLabel: 'SolidTorrents API • Multi-Tracker DHT',
      badges: ['STREAMS', 'DEBRID'],
      description: 'DHT torrent search resolved via active Real-Debrid / TorBox.',
      url: 'https://solidtorrents.to/api/v1/search',
      sourceType: AddonSourceFilter.community,
      needsDebrid: true,
      isInstalled: true,
      isEnabled: true,
    ),
    FloxExtensionItem(
      id: 'engine-therarbg',
      name: 'TheRARBG Engine',
      version: 'v1.0.0',
      categoryLabel: 'TheRARBG • 4K, BluRay & WEB-DL',
      badges: ['STREAMS', 'DEBRID'],
      description: 'High-bitrate release indexer resolved via Real-Debrid / TorBox.',
      url: 'https://therarbg.to/get-posts/',
      sourceType: AddonSourceFilter.community,
      needsDebrid: true,
      isInstalled: true,
      isEnabled: true,
    ),
  ];

  static final List<FloxExtensionItem> sharedTorrentEngines =
      defaultTorrentEngines();

  static List<FloxExtensionItem> defaultCloudStreamRepos() => [
    FloxExtensionItem(
      id: 'cs-official',
      name: 'CloudStream Official Extensions',
      version: 'master',
      categoryLabel: 'Official Repo • Global Movies, Series & Anime',
      badges: ['CATALOG', 'STREAMS'],
      description:
          'Official CloudStream plugin repository (recloudstream/extensions).',
      url:
          'https://raw.githubusercontent.com/recloudstream/extensions/master/repo.json',
      sourceType: AddonSourceFilter.official,
      isInstalled: false,
      isEnabled: false,
    ),
    FloxExtensionItem(
      id: 'cs-megarepo',
      name: 'MegaRepo (Multi-Provider)',
      version: 'builds',
      categoryLabel: 'Community Repo • 4KHDHub, MoviesDrive, CineZone',
      badges: ['STREAMS'],
      description: 'Aggregated CloudStream multi-language streaming providers.',
      url:
          'https://raw.githubusercontent.com/self-similarity/MegaRepo/builds/repo.json',
      sourceType: AddonSourceFilter.community,
      isInstalled: false,
      isEnabled: false,
    ),
    FloxExtensionItem(
      id: 'cs-csx',
      name: 'CSX Repository (SaurabhKaperwan)',
      version: 'builds',
      categoryLabel: 'Community Repo • Hindi, English, Anime & Live',
      badges: ['STREAMS', 'REGIONAL'],
      description:
          'Popular Indian & international CloudStream extension repository.',
      url:
          'https://raw.githubusercontent.com/SaurabhKaperwan/CSX/builds/CS.json',
      sourceType: AddonSourceFilter.community,
      isInstalled: false,
      isEnabled: false,
    ),
    FloxExtensionItem(
      id: 'cs-eclipsia',
      name: 'Eclipsia Repository',
      version: 'latest',
      categoryLabel: 'Community Repo • HD & 4K Direct Streams',
      badges: ['STREAMS'],
      description: 'Curated CloudStream providers for movies, shows & anime.',
      url: 'https://cs.eclipsia.dpdns.org/repo.json',
      sourceType: AddonSourceFilter.community,
      isInstalled: false,
      isEnabled: false,
    ),
    FloxExtensionItem(
      id: 'cs-indflix',
      name: 'Indflix Repository',
      version: 'main',
      categoryLabel: 'Community Repo • Bollywood & Regional OTT',
      badges: ['STREAMS', 'REGIONAL'],
      description: 'Indian movies, web series & regional streaming extensions.',
      url: 'https://raw.githubusercontent.com/dipender98/Indflix/main/repo.json',
      sourceType: AddonSourceFilter.community,
      isInstalled: false,
      isEnabled: false,
    ),
  ];

  static final List<FloxExtensionItem> sharedCloudStreamRepos =
      defaultCloudStreamRepos();

  static void resetToDefaults() {
    sharedStremioAddons
      ..clear()
      ..addAll(defaultStremioAddons());
    sharedTorrentEngines
      ..clear()
      ..addAll(defaultTorrentEngines());
    sharedCloudStreamRepos
      ..clear()
      ..addAll(defaultCloudStreamRepos());
    notifyChanged();
  }

  static void mergeRestoredList(
    List<FloxExtensionItem> target,
    List<FloxExtensionItem> defaults,
    List<FloxExtensionItem> restored,
  ) {
    final merged = <FloxExtensionItem>[...restored];
    final existingIds = restored.map((e) => e.id).toSet();
    final existingUrls = restored.map((e) => e.url.trim()).toSet();
    for (final def in defaults) {
      if (!existingIds.contains(def.id) && !existingUrls.contains(def.url.trim())) {
        merged.add(def);
      }
    }
    target
      ..clear()
      ..addAll(merged);
  }

  static Future<void> refreshInstalledAndExternalAddons() async {
    if (_isRefreshingManifests) return;
    _isRefreshingManifests = true;
    bool changed = false;
    try {
      final targets = <FloxExtensionItem>[
        ...sharedStremioAddons,
        ...sharedTorrentEngines,
      ].where((item) {
        final u = item.url.trim();
        return (item.isInstalled || item.sourceType == AddonSourceFilter.external) &&
            u.startsWith('http') &&
            u.contains('manifest.json');
      }).toList();

      await Future.wait(
        targets.map((item) async {
          try {
            final res = await FloxIptvIngestionService.resilientGet(
              item.url.trim(),
              timeout: const Duration(seconds: 7),
            );
            if (res.statusCode == 200) {
              final data =
                  jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
              if (data is Map<String, dynamic>) {
                final ver = (data['version'] ?? '').toString().trim();
                final desc = (data['description'] ?? '').toString().trim();
                if (ver.isNotEmpty) {
                  item.version = ver.startsWith('v') ? ver : 'v$ver';
                  changed = true;
                }
                if (desc.isNotEmpty) {
                  item.description = desc;
                  changed = true;
                }
              }
            }
          } catch (_) {}
        }),
      );

      for (final repo in sharedCloudStreamRepos) {
        if ((repo.isInstalled || repo.sourceType == AddonSourceFilter.external) &&
            repo.url.startsWith('http')) {
          try {
            final plugins =
                await FloxQrImportService.fetchCloudStreamPluginsFromRepo(
              repo.url,
            );
            if (plugins.isNotEmpty) {
              repo.pluginNames = plugins;
              changed = true;
            }
          } catch (_) {}
        }
      }

      if (changed) {
        await FloxProfileStorage.saveAddons();
        notifyChanged();
      }
    } finally {
      _isRefreshingManifests = false;
    }
  }

  static List<FloxExtensionItem> get installedStreamAddons {
    final combined = [
      ...sharedStremioAddons,
      ...sharedTorrentEngines,
      ...sharedCloudStreamRepos,
    ];
    final seen = <String>{};
    return combined.where((a) {
      if (!a.isInstalled || !a.isEnabled || !a.url.startsWith('http')) {
        return false;
      }
      if (!a.providesStreams) {
        return false;
      }
      return seen.add(a.url);
    }).toList();
  }

  static List<FloxExtensionItem> get installedSubtitleAddons {
    final combined = [
      ...sharedStremioAddons,
      ...sharedTorrentEngines,
      ...sharedCloudStreamRepos,
    ];
    final seen = <String>{};
    return combined.where((a) {
      if (!a.isInstalled || !a.isEnabled || !a.url.startsWith('http')) {
        return false;
      }
      return a.providesSubtitles && seen.add(a.url);
    }).toList();
  }
}

class AddonsManagerScreen extends StatefulWidget {
  const AddonsManagerScreen({super.key});

  @override
  State<AddonsManagerScreen> createState() => _AddonsManagerScreenState();
}

class _AddonsManagerScreenState extends State<AddonsManagerScreen> {
  static const Color _tvAccent = Color(0xFF38BDF8);
  static const Color _tvFocusFill = Color(0xFF162032);
  static const Color _tvBg = Color(0xFF090B10);

  AddonCategory selectedCategory = AddonCategory.stremio;
  AddonSourceFilter selectedSource = AddonSourceFilter.community;
  AddonTypeFilter selectedType = AddonTypeFilter.all;
  String metadataProvider = 'Cinemeta • Recommended';
  String searchQuery = '';
  bool showSearchBar = false;
  bool isLoading = false;
  bool autoUpdateEnabled = true;

  final FocusNode _manageFocusNode = FocusNode();
  final FocusNode _sourceFocusNode = FocusNode();
  final FocusNode _typeFocusNode = FocusNode();
  final FocusNode _searchToggleFocusNode = FocusNode();
  final FocusNode _searchInputFocusNode = FocusNode();
  final FocusNode _metadataFocusNode = FocusNode();

  List<FloxExtensionItem> get stremioAddons =>
      AddonsRegistry.sharedStremioAddons;
  List<FloxExtensionItem> get torrentEngines =>
      AddonsRegistry.sharedTorrentEngines;
  List<FloxExtensionItem> get cloudStreamRepos =>
      AddonsRegistry.sharedCloudStreamRepos;

  bool _handleAddonsInnerBack() {
    if (!mounted) return false;
    if (FloxTvBackCoordinator.tryDismissActiveTextInput(context)) {
      return true;
    }
    if (!showSearchBar) return false;
    setState(() {
      searchQuery = '';
      showSearchBar = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _searchToggleFocusNode.canRequestFocus) {
        _searchToggleFocusNode.requestFocus();
      }
    });
    return true;
  }

  @override
  void initState() {
    super.initState();
    FloxTvBackCoordinator.register(_handleAddonsInnerBack);
    AddonsRegistry.revision.addListener(_onRegistryRevisionChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _manageFocusNode.canRequestFocus) {
        _manageFocusNode.requestFocus();
      }
    });
    AddonsRegistry.refreshInstalledAndExternalAddons();
    if (autoUpdateEnabled) {
      syncAllCommunityCatalogs(silent: true);
    }
  }

  void _onRegistryRevisionChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    FloxTvBackCoordinator.unregister(_handleAddonsInnerBack);
    AddonsRegistry.revision.removeListener(_onRegistryRevisionChanged);
    _manageFocusNode.dispose();
    _sourceFocusNode.dispose();
    _typeFocusNode.dispose();
    _searchToggleFocusNode.dispose();
    _searchInputFocusNode.dispose();
    _metadataFocusNode.dispose();
    super.dispose();
  }

  String get typeDisplayLabel {
    switch (selectedType) {
      case AddonTypeFilter.all:
        return 'All';
      case AddonTypeFilter.catalog:
        return 'Catalog';
      case AddonTypeFilter.streams:
        return 'Streams';
      case AddonTypeFilter.subtitles:
        return 'Subtitles';
      case AddonTypeFilter.metadata:
        return 'Metadata';
    }
  }

  Future<void> _openManagePicker() async {
    final externalAllCount = [
      ...stremioAddons,
      ...torrentEngines,
      ...cloudStreamRepos,
    ].where((i) => i.sourceType == AddonSourceFilter.external).length;

    final chosen = await showFloxTvPickerModal<AddonCategory>(
      context: context,
      title: 'Manage Category',
      currentValue: selectedCategory,
      returnFocusNode: _manageFocusNode,
      options: [
        FloxTvOption(
          value: AddonCategory.stremio,
          label: 'Stremio Addons (${stremioAddons.length})',
          subtitle: 'Catalog, stream & subtitle manifests',
        ),
        FloxTvOption(
          value: AddonCategory.torrentEngines,
          label: 'Torrent Engines (${torrentEngines.length})',
          subtitle: 'Prowlarr, Jackett & custom search engines',
        ),
        FloxTvOption(
          value: AddonCategory.cloudStreamRepos,
          label: 'CloudStream Repos (${cloudStreamRepos.length})',
          subtitle: 'External CS3 plugin repositories',
        ),
        FloxTvOption(
          value: AddonCategory.externalAddons,
          label: 'External Addons ($externalAllCount)',
          labelColor: _tvAccent,
          subtitle: 'Custom URLs, JSON imports & phone-synced extensions',
        ),
      ],
    );
    if (chosen != null && mounted) {
      setState(() => selectedCategory = chosen);
    }
  }

  Future<void> _openSourcePicker(int externalCount) async {
    final chosen = await showFloxTvPickerModal<AddonSourceFilter>(
      context: context,
      title: 'Addon Source',
      currentValue: selectedSource,
      returnFocusNode: _sourceFocusNode,
      options: [
        const FloxTvOption(
          value: AddonSourceFilter.installed,
          label: 'Installed',
          subtitle: 'Active addons on this profile',
        ),
        const FloxTvOption(
          value: AddonSourceFilter.official,
          label: 'Official',
          subtitle: 'Built-in verified catalogs',
        ),
        const FloxTvOption(
          value: AddonSourceFilter.community,
          label: 'Community',
          subtitle: 'Popular community extensions',
        ),
        FloxTvOption(
          value: AddonSourceFilter.external,
          label: externalCount > 0
              ? 'External Addons ($externalCount)'
              : 'External Addons',
          labelColor: _tvAccent,
          subtitle: 'Custom URLs & phone-synced addons',
        ),
      ],
    );
    if (chosen != null && mounted) {
      setState(() => selectedSource = chosen);
    }
  }

  Future<void> _openTypePicker() async {
    final chosen = await showFloxTvPickerModal<AddonTypeFilter>(
      context: context,
      title: 'Addon Type',
      currentValue: selectedType,
      returnFocusNode: _typeFocusNode,
      options: const [
        FloxTvOption(value: AddonTypeFilter.all, label: 'All'),
        FloxTvOption(value: AddonTypeFilter.catalog, label: 'Catalog'),
        FloxTvOption(value: AddonTypeFilter.streams, label: 'Streams'),
        FloxTvOption(value: AddonTypeFilter.subtitles, label: 'Subtitles'),
      ],
    );
    if (chosen != null && mounted) {
      setState(() => selectedType = chosen);
    }
  }

  Future<void> _openMetadataProviderPicker() async {
    final chosen = await showFloxTvPickerModal<String>(
      context: context,
      title: 'Metadata Provider',
      currentValue: metadataProvider,
      returnFocusNode: _metadataFocusNode,
      options: const [
        FloxTvOption(
          value: 'Cinemeta • Recommended',
          label: 'Cinemeta • Recommended',
        ),
        FloxTvOption(
          value: 'TMDB Addon',
          label: 'TMDB Addon',
        ),
      ],
    );
    if (chosen != null && mounted) {
      setState(() => metadataProvider = chosen);
    }
  }

  List<FloxExtensionItem> get activeList {
    switch (selectedCategory) {
      case AddonCategory.stremio:
        return stremioAddons;
      case AddonCategory.torrentEngines:
        return torrentEngines;
      case AddonCategory.cloudStreamRepos:
        return cloudStreamRepos;
      case AddonCategory.externalAddons:
        return [
          ...stremioAddons,
          ...torrentEngines,
          ...cloudStreamRepos,
        ].where((i) => i.sourceType == AddonSourceFilter.external).toList();
    }
  }

  String get categoryTitle {
    switch (selectedCategory) {
      case AddonCategory.stremio:
        return 'Stremio Addons';
      case AddonCategory.torrentEngines:
        return 'Torrent Engines';
      case AddonCategory.cloudStreamRepos:
        return 'CloudStream Repos';
      case AddonCategory.externalAddons:
        return 'External Addons';
    }
  }

  String get sourceDisplayLabel {
    switch (selectedSource) {
      case AddonSourceFilter.installed:
        return 'Installed';
      case AddonSourceFilter.official:
        return 'Official';
      case AddonSourceFilter.community:
        return 'Community';
      case AddonSourceFilter.external:
        return 'External Addons';
    }
  }

  Future<void> _refreshCloudStreamRepoPlugins(FloxExtensionItem item) async {
    setState(() => isLoading = true);
    final plugins =
        await FloxQrImportService.fetchCloudStreamPluginsFromRepo(item.url);
    if (!mounted) return;
    setState(() {
      item.pluginNames = plugins;
      if (plugins.isNotEmpty) {
        item.description =
            '${plugins.length} CloudStream plugins: ${plugins.take(8).join(', ')}';
      }
      isLoading = false;
    });
    await FloxProfileStorage.saveAddons();
  }

  Future<void> installAllMatching(List<FloxExtensionItem> visibleItems) async {
    final targets = visibleItems.where((item) => !item.isInstalled).toList();
    if (targets.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: _tvFocusFill,
            content: Text(
              'All matching addons in $categoryTitle ($sourceDisplayLabel) are already installed.',
            ),
          ),
        );
      }
      return;
    }

    final previousStates = {
      for (final item in targets) item.id: (item.isInstalled, item.isEnabled),
    };

    setState(() {
      for (final item in targets) {
        item.isInstalled = true;
        item.isEnabled = true;
      }
    });
    await FloxProfileStorage.saveAddons();

    if (!mounted) return;
    final hasDebrid = FloxSettingsStore.activeDebrid != null;
    final needsDebridCount = targets.where((a) => a.needsDebrid).length;
    final extraNote = (!hasDebrid && needsDebridCount > 0)
        ? ' • Connect Debrid in Settings for $needsDebridCount stream addons'
        : '';

    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: _tvFocusFill,
        duration: const Duration(seconds: 5),
        content: Text(
          'Installed ${targets.length} addon${targets.length == 1 ? '' : 's'}$extraNote',
        ),
        action: SnackBarAction(
          label: 'Undo',
          textColor: _tvAccent,
          onPressed: () async {
            setState(() {
              for (final item in targets) {
                final prev = previousStates[item.id];
                if (prev != null) {
                  item.isInstalled = prev.$1;
                  item.isEnabled = prev.$2;
                }
              }
            });
            await FloxProfileStorage.saveAddons();
          },
        ),
      ),
    );
  }

  Future<void> syncAllCommunityCatalogs({bool silent = false}) async {
    if (isLoading) return;
    setState(() => isLoading = true);

    int addedCount = 0;

    try {
      final page = await StremioAddonsCatalogService.fetchAddonsPage(limit: 80);
      final existingUrls = stremioAddons.map((e) => e.url).toSet();
      for (final item in page.items) {
        if (existingUrls.add(item.url)) {
          stremioAddons.add(item);
          addedCount++;
        }
      }
    } catch (_) {}

    try {
      final csRes = await http
          .get(
            FloxIptvIngestionService.proxiedUri(
              'https://raw.githubusercontent.com/recloudstream/cs-repos/master/repos-db.json',
            ),
          )
          .timeout(const Duration(seconds: 6));

      if (csRes.statusCode == 200) {
        final decoded = jsonDecode(csRes.body);
        if (decoded is List) {
          final existingRepoUrls = cloudStreamRepos.map((e) => e.url).toSet();
          for (final entry in decoded) {
            final repoUrl = entry is String
                ? entry
                : (entry is Map ? (entry['url'] ?? '').toString() : '');
            if (repoUrl.isEmpty ||
                !repoUrl.startsWith('http') ||
                existingRepoUrls.contains(repoUrl)) {
              continue;
            }

            final segments = Uri.tryParse(repoUrl)?.pathSegments ?? [];
            final repoName = segments.length >= 2
                ? '${segments[0]} / ${segments[1]}'
                : 'CloudStream Repo';

            cloudStreamRepos.add(
              FloxExtensionItem(
                id: 'cs_${repoUrl.hashCode}',
                name: repoName,
                version: 'repo.json',
                categoryLabel: 'CloudStream Plugin Repository',
                badges: const ['STREAMS', 'CS3 REPO'],
                description:
                    'Community CloudStream repository ($repoUrl) • Plugin manifest & streams',
                url: repoUrl,
                sourceType: AddonSourceFilter.community,
                isInstalled: false,
                isEnabled: false,
              ),
            );
            existingRepoUrls.add(repoUrl);
            addedCount++;
          }
        }
      }
    } catch (_) {}

    if (mounted) {
      setState(() => isLoading = false);
      if (!silent) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: _tvFocusFill,
            content: Text(
              addedCount > 0
                  ? 'Updated catalogs & synced $addedCount new community addons!'
                  : 'All installed addons & catalogs are up to date!',
            ),
          ),
        );
      }
    }
  }

  Future<void> updateAllInstalledAddons() async {
    setState(() => isLoading = true);
    int updatedCount = 0;

    for (final item in activeList.where((a) => a.isInstalled)) {
      final normUrl = FloxExtensionItem.normalizeAddonUrl(item.url);
      if (!normUrl.startsWith('http')) continue;
      try {
        final res = await FloxIptvIngestionService.resilientGet(
          FloxIptvIngestionService.proxiedUri(normUrl).toString(),
          timeout: const Duration(seconds: 6),
        );
        if (res.statusCode == 200) {
          final data = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
          if (data is Map<String, dynamic>) {
            final meta = FloxExtensionItem.parseStremioManifestMetadata(
              data,
              fallbackId: item.id,
              fallbackName: item.name,
              fallbackVersion: item.version,
              fallbackDescription: item.description,
            );
            item.version = meta.version;
            item.description = meta.description;
            if (meta.badges.isNotEmpty) item.badges = meta.badges;
            if (meta.resources.isNotEmpty) item.resources = meta.resources;
            if (meta.types.isNotEmpty) item.types = meta.types;
            if (meta.idPrefixes.isNotEmpty) item.idPrefixes = meta.idPrefixes;
            updatedCount++;
          }
        }
        if (selectedCategory == AddonCategory.cloudStreamRepos) {
          item.pluginNames =
              await FloxQrImportService.fetchCloudStreamPluginsFromRepo(
            normUrl,
          );
        }
      } catch (_) {}
    }

    await FloxProfileStorage.saveAddons();
    if (mounted) {
      setState(() => isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: _tvFocusFill,
          content:
              Text('Updated $updatedCount installed addons in $categoryTitle!'),
        ),
      );
    }
  }

  Future<void> confirmDeleteAllAddons() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF131824),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text(
          'Delete all addons?',
          style: TextStyle(
            color: Colors.white,
            fontSize: FloxTypography.sectionHeaderSize,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          'This will remove all added external addons and uninstall optional addons in $categoryTitle for your active profile.',
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.7),
            fontSize: FloxTypography.bodyTitleSize,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: Colors.white70)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Delete all',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() {
      if (selectedCategory == AddonCategory.externalAddons) {
        stremioAddons
            .removeWhere((item) => item.sourceType == AddonSourceFilter.external);
        torrentEngines
            .removeWhere((item) => item.sourceType == AddonSourceFilter.external);
        cloudStreamRepos
            .removeWhere((item) => item.sourceType == AddonSourceFilter.external);
      } else {
        activeList.removeWhere(
          (item) => item.sourceType == AddonSourceFilter.external,
        );
        for (final item in activeList) {
          if (item.sourceType != AddonSourceFilter.official) {
            item.isInstalled = false;
            item.isEnabled = false;
          }
        }
      }
    });
    await FloxProfileStorage.saveAddons();
    AddonsRegistry.notifyChanged();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: _tvFocusFill,
          content:
              Text('Cleared all custom & community addons in $categoryTitle.'),
        ),
      );
    }
  }

  String injectActiveDebridIntoAddonUrl(String rawUrl) {
    final activeDebrid = FloxSettingsStore.activeDebrid;
    if (activeDebrid == null || activeDebrid.apiKey.isEmpty) return rawUrl;

    final key = activeDebrid.apiKey;
    if (rawUrl.contains('torrentio.strem.fun/manifest.json')) {
      final paramName = activeDebrid.id == 'real_debrid'
          ? 'realdebrid'
          : activeDebrid.id == 'torbox'
              ? 'torbox'
              : activeDebrid.id == 'alldebrid'
                  ? 'alldebrid'
                  : 'premiumize';
      return rawUrl.replaceFirst(
        '/manifest.json',
        '/$paramName=$key/manifest.json',
      );
    }
    return rawUrl;
  }

  Future<void> addByUrlDialog() async {
    final urlController = TextEditingController();
    final inputNode = FocusNode(debugLabel: 'addon_url_input');
    final cancelNode = FocusNode(debugLabel: 'addon_url_cancel');
    final addNode = FocusNode(debugLabel: 'addon_url_add');

    Future<void> submit(BuildContext ctx) async {
      final rawUrl = urlController.text.trim();
      if (rawUrl.isEmpty) return;
      Navigator.pop(ctx);
      await installFromUrl(rawUrl);
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => PopScope(
        canPop: true,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
              Navigator.pop(ctx);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: AlertDialog(
            backgroundColor: const Color(0xFF131824),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: _tvAccent),
            ),
            title: Text(
              selectedCategory == AddonCategory.stremio
                  ? 'Add External Addon'
                  : selectedCategory == AddonCategory.torrentEngines
                      ? 'Add Torrent Engine JSON / YAML'
                      : 'Add CloudStream Repo & Plugins',
              style: const TextStyle(
                color: Colors.white,
                fontSize: FloxTypography.sectionHeaderSize,
                fontWeight: FontWeight.w700,
              ),
            ),
            content: SizedBox(
              width: 440,
              child: FloxTvDialogTextField(
                controller: urlController,
                focusNode: inputNode,
                nextFocusNode: addNode,
                autofocus: true,
                hintText: selectedCategory == AddonCategory.stremio
                    ? 'https://.../manifest.json'
                    : 'https://.../repo.json',
                decoration: InputDecoration(
                  hintText: selectedCategory == AddonCategory.stremio
                      ? 'https://.../manifest.json'
                      : 'https://.../repo.json',
                  hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.4)),
                  filled: true,
                  fillColor: _tvBg,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: _tvAccent, width: 1.4),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: _tvAccent, width: 2),
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                focusNode: cancelNode,
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel',
                    style: TextStyle(color: Colors.white70)),
              ),
              ElevatedButton(
                focusNode: addNode,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _tvAccent,
                  foregroundColor: _tvBg,
                ),
                onPressed: () => submit(ctx),
                child: const Text('Add',
                    style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ),
      ),
    );
    urlController.dispose();
    inputNode.dispose();
    cancelNode.dispose();
    addNode.dispose();
  }

  Future<void> importExternalJsonDialog() async {
    final jsonController = TextEditingController();
    final inputNode = FocusNode(debugLabel: 'addon_json_input');
    final cancelNode = FocusNode(debugLabel: 'addon_json_cancel');
    final addNode = FocusNode(debugLabel: 'addon_json_add');

    await showDialog<void>(
      context: context,
      builder: (ctx) => PopScope(
        canPop: true,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
              Navigator.pop(ctx);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: AlertDialog(
            backgroundColor: const Color(0xFF131824),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: const Text(
              'Import from JSON',
              style: TextStyle(
                color: Colors.white,
                fontSize: FloxTypography.sectionHeaderSize,
                fontWeight: FontWeight.w700,
              ),
            ),
            content: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Paste a JSON manifest object, a JSON array of addon/repo URLs, or one .json link per line:',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.65),
                      fontSize: FloxTypography.bodyTitleSize,
                    ),
                  ),
                  const SizedBox(height: 10),
                  FloxTvDialogTextField(
                    controller: jsonController,
                    focusNode: inputNode,
                    nextFocusNode: addNode,
                    autofocus: true,
                    maxLines: 5,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: FloxTypography.bodyTitleSize,
                      fontFamily: 'monospace',
                    ),
                    decoration: InputDecoration(
                      hintText: '[\n  "https://example.com/manifest.json"\n]',
                      hintStyle:
                          TextStyle(color: Colors.white.withValues(alpha: 0.3)),
                      filled: true,
                      fillColor: _tvBg,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: Colors.white12),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                focusNode: cancelNode,
                onPressed: () => Navigator.pop(ctx),
                child:
                    const Text('Cancel', style: TextStyle(color: Colors.grey)),
              ),
              ElevatedButton(
                focusNode: addNode,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _tvAccent,
                  foregroundColor: _tvBg,
                ),
                onPressed: () async {
                  final raw = jsonController.text.trim();
                  if (raw.isEmpty) return;
                  Navigator.pop(ctx);
                  await processExternalJsonInput(raw);
                },
                child: const Text('Add',
                    style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ),
      ),
    );
    jsonController.dispose();
    inputNode.dispose();
    cancelNode.dispose();
    addNode.dispose();
  }

  Future<void> processExternalJsonInput(String raw) async {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        for (final entry in decoded) {
          if (entry is String && entry.startsWith('http')) {
            await installFromUrl(entry);
          } else if (entry is Map && entry['url'] != null) {
            await installFromUrl(entry['url'].toString());
          }
        }
        return;
      } else if (decoded is Map<String, dynamic>) {
        final name = (decoded['name'] ?? 'External JSON Addon').toString();
        final version = 'v${decoded['version'] ?? '1.0.0'}';
        final description =
            (decoded['description'] ?? 'Imported via External JSON').toString();
        final targetList = switch (selectedCategory) {
          AddonCategory.torrentEngines => torrentEngines,
          AddonCategory.cloudStreamRepos => cloudStreamRepos,
          _ => stremioAddons,
        };
        setState(() {
          targetList.insert(
            0,
            FloxExtensionItem(
              id: DateTime.now().millisecondsSinceEpoch.toString(),
              name: name,
              version: version,
              categoryLabel: categoryTitle,
              badges: const ['EXTERNAL JSON', 'STREAMS'],
              description: description,
              url: 'inline-json',
              sourceType: AddonSourceFilter.external,
              needsDebrid: true,
              isInstalled: true,
              isEnabled: true,
            ),
          );
          selectedSource = AddonSourceFilter.external;
        });
        await FloxProfileStorage.saveAddons();
        AddonsRegistry.notifyChanged();
        return;
      }
    } catch (_) {
      final lines = raw
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.startsWith('http') || e.startsWith('stremio://'));
      for (final link in lines) {
        await installFromUrl(link);
      }
    }
  }

  Future<void> installFromUrl(String rawUrl) async {
    setState(() => isLoading = true);
    try {
      final cleanUrl = FloxExtensionItem.normalizeAddonUrl(rawUrl);
      if (selectedCategory == AddonCategory.cloudStreamRepos ||
          cleanUrl.endsWith('repo.json') ||
          cleanUrl.endsWith('CS.json')) {
        final msg =
            await FloxQrImportService.installCloudStreamRepoUrl(cleanUrl);
        if (mounted) {
          setState(() {
            selectedCategory = AddonCategory.cloudStreamRepos;
            selectedSource = AddonSourceFilter.external;
            isLoading = false;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(backgroundColor: _tvFocusFill, content: Text(msg)),
          );
        }
        return;
      }

      final normalizedUrl = injectActiveDebridIntoAddonUrl(cleanUrl);
      final manifestFetchUrl = normalizedUrl.toLowerCase().endsWith('.json')
          ? normalizedUrl
          : '${normalizedUrl.replaceAll(RegExp(r'/+$'), '')}/manifest.json';
      final res = await FloxIptvIngestionService.resilientGet(
        manifestFetchUrl,
        timeout: const Duration(seconds: 7),
      );

      String id = DateTime.now().millisecondsSinceEpoch.toString();
      String name = Uri.tryParse(normalizedUrl)?.host ?? 'Custom External Addon';
      String version = 'v1.0.0';
      String description = 'External stream & catalog provider ($normalizedUrl)';
      List<String> badges = ['EXTERNAL', 'STREAMS'];
      List<String> parsedResources = const [];
      List<String> parsedTypes = const [];
      List<String> parsedIdPrefixes = const [];

      if (res.statusCode == 200) {
        final data = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
        if (data is Map<String, dynamic>) {
          final meta = FloxExtensionItem.parseStremioManifestMetadata(
            data,
            fallbackId: id,
            fallbackName: name,
            fallbackVersion: version,
            fallbackDescription: description,
          );
          id = meta.id;
          name = meta.name;
          version = meta.version;
          description = meta.description;
          badges = meta.badges;
          parsedResources = meta.resources;
          parsedTypes = meta.types;
          parsedIdPrefixes = meta.idPrefixes;
        }
      }

      final targetList = selectedCategory == AddonCategory.torrentEngines
          ? torrentEngines
          : stremioAddons;
      final newItem = FloxExtensionItem(
        id: id,
        name: name,
        version: version,
        categoryLabel: selectedCategory == AddonCategory.torrentEngines
            ? 'Torrent Engine'
            : 'Stremio Addon',
        badges: badges,
        description: description,
        url: normalizedUrl,
        sourceType: AddonSourceFilter.external,
        needsDebrid: badges.contains('STREAMS'),
        isInstalled: true,
        isEnabled: true,
        resources: parsedResources,
        types: parsedTypes,
        idPrefixes: parsedIdPrefixes,
      );

      setState(() {
        targetList.removeWhere((a) => a.url.trim() == normalizedUrl);
        targetList.insert(0, newItem);
        selectedSource = AddonSourceFilter.external;
      });
      await FloxProfileStorage.saveAddons();
      AddonsRegistry.notifyChanged();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: _tvFocusFill,
            content: Text('Saved "$name" to External Addons!'),
          ),
        );
      }
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF7F1D1D),
            content: Text('Failed to load JSON from URL: $err'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  void copyBackupToClipboard() {
    final jsonStr = jsonEncode(activeList.map((item) => item.toJson()).toList());
    Clipboard.setData(ClipboardData(text: jsonStr));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        backgroundColor: _tvFocusFill,
        content: Text('Exported addons JSON to clipboard!'),
      ),
    );
  }

  void openAddonDetailSheet(FloxExtensionItem item) {
    final hasDebrid = FloxSettingsStore.activeDebrid != null;
    final isCsRepo = selectedCategory == AddonCategory.cloudStreamRepos ||
        item.url.endsWith('repo.json') ||
        item.url.endsWith('CS.json');

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF131824),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      isCsRepo ? Icons.hub_rounded : Icons.extension_rounded,
                      color: _tvAccent,
                      size: 22,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${item.name}  ${item.version}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.sectionHeaderSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            item.url,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.45),
                              fontSize: FloxTypography.subtitleSize,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (isCsRepo) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        item.pluginNames.isNotEmpty
                            ? 'Discovered Plugins (${item.pluginNames.length})'
                            : 'CloudStream Plugins',
                        style: const TextStyle(
                          color: _tvAccent,
                          fontSize: FloxTypography.bodyTitleSize,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await _refreshCloudStreamRepoPlugins(item);
                          if (mounted) openAddonDetailSheet(item);
                        },
                        icon: const Icon(Icons.refresh_rounded, size: 15),
                        label: const Text('Fetch Plugins'),
                      ),
                    ],
                  ),
                  if (item.pluginNames.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: item.pluginNames
                            .take(14)
                            .map(
                              (p) => Chip(
                                backgroundColor: _tvFocusFill,
                                label: Text(
                                  p,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: FloxTypography.subtitleSize,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                ],
                if (item.needsDebrid)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: hasDebrid
                          ? const Color(0xFF10B981).withValues(alpha: 0.14)
                          : const Color(0xFFF59E0B).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: hasDebrid
                            ? const Color(0xFF10B981).withValues(alpha: 0.4)
                            : const Color(0xFFF59E0B).withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          hasDebrid
                              ? Icons.verified_rounded
                              : Icons.warning_amber_rounded,
                          color: hasDebrid
                              ? const Color(0xFF34D399)
                              : const Color(0xFFFBBF24),
                          size: 16,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            hasDebrid
                                ? 'Connected to ${FloxSettingsStore.activeDebrid!.name} — Debrid streams active'
                                : 'Connect Real Debrid, TorBox, or AllDebrid in Settings → Configuration for instant cached streams.',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.subtitleSize,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Enable Addon',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  value: item.isEnabled,
                  activeThumbColor: _tvAccent,
                  onChanged: (val) {
                    setState(() {
                      item.isInstalled = true;
                      item.isEnabled = val;
                    });
                    FloxProfileStorage.saveAddons();
                    Navigator.pop(ctx);
                  },
                ),
                const SizedBox(height: 8),
                if (item.isInstalled)
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFF87171),
                        side: const BorderSide(color: Color(0xFF7F1D1D)),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      onPressed: () {
                        setState(() {
                          if (item.sourceType == AddonSourceFilter.external) {
                            stremioAddons.remove(item);
                            torrentEngines.remove(item);
                            cloudStreamRepos.remove(item);
                          } else {
                            item.isInstalled = false;
                            item.isEnabled = false;
                          }
                        });
                        FloxProfileStorage.saveAddons();
                        AddonsRegistry.notifyChanged();
                        Navigator.pop(ctx);
                      },
                      icon: const Icon(Icons.delete_outline_rounded, size: 16),
                      label: Text(
                        item.sourceType == AddonSourceFilter.external
                            ? 'Remove External Addon'
                            : 'Uninstall Addon',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final totalExternalCount = [
      ...stremioAddons,
      ...torrentEngines,
      ...cloudStreamRepos,
    ].where((i) => i.sourceType == AddonSourceFilter.external).length;

    final externalCount = activeList
        .where((i) => i.sourceType == AddonSourceFilter.external)
        .length;

    final filteredItems = activeList.where((item) {
      if (!StremioAddonsCatalogService.isAddonAllowed(item)) return false;
      final matchesSource = selectedCategory == AddonCategory.externalAddons
          ? (selectedSource == AddonSourceFilter.installed
              ? item.isInstalled
              : selectedSource == AddonSourceFilter.external
                  ? true
                  : item.sourceType == selectedSource)
          : (selectedSource == AddonSourceFilter.installed
              ? item.isInstalled
              : item.sourceType == selectedSource);
      final matchesType = selectedType == AddonTypeFilter.all ||
          item.badges.contains(selectedType.name.toUpperCase());
      final matchesSearch = searchQuery.isEmpty ||
          item.name.toLowerCase().contains(searchQuery.toLowerCase()) ||
          item.description.toLowerCase().contains(searchQuery.toLowerCase());
      return matchesSource && matchesType && matchesSearch;
    }).toList();

    final uninstalledMatchingCount =
        filteredItems.where((item) => !item.isInstalled).length;

    return Focus(
      canRequestFocus: false,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            isTvBackKey(event.logicalKey) &&
            _handleAddonsInnerBack()) {
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Scaffold(
          backgroundColor: _tvBg,
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 16, 28, 16),
              child: FocusTraversalGroup(
                policy: OrderedTraversalPolicy(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'Addons',
                          style: TextStyle(
                            fontSize: FloxTypography.screenTitleSize,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: _tvFocusFill,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: _tvAccent.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Text(
                            '${stremioAddons.length} Stremio • ${torrentEngines.length} Engines • ${cloudStreamRepos.length} CS Repos • $totalExternalCount External',
                            style: const TextStyle(
                              color: _tvAccent,
                              fontSize: FloxTypography.subtitleSize,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          'Community catalog powered by stremio-addons.net',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.55),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: _tvAccent.withValues(alpha: 0.09),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _tvAccent.withValues(alpha: 0.30),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            color: _tvAccent,
                            size: 17,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              "Don't have external addon URLs? You can browse and install community Stremio addons and Torrent / Debrid addons right below to discover catalogs and stream immediately—or paste any custom manifest.json URL anytime.",
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.85),
                                fontSize: FloxTypography.subtitleSize,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    FocusTraversalGroup(
                      policy: OrderedTraversalPolicy(),
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _TvFilterPickerButton(
                            focusNode: _manageFocusNode,
                            autofocus: true,
                            prefix: 'MANAGE',
                            valueLabel: '$categoryTitle (${activeList.length})',
                            onTap: _openManagePicker,
                          ),
                          _TvFilterPickerButton(
                            focusNode: _sourceFocusNode,
                            prefix: 'SOURCE',
                            valueLabel: selectedSource == AddonSourceFilter.external &&
                                    externalCount > 0
                                ? 'External Addons ($externalCount)'
                                : sourceDisplayLabel,
                            valueColor: selectedSource == AddonSourceFilter.external
                                ? _tvAccent
                                : null,
                            onTap: () => _openSourcePicker(externalCount),
                          ),
                          _TvFilterPickerButton(
                            focusNode: _typeFocusNode,
                            prefix: 'TYPE',
                            valueLabel: typeDisplayLabel,
                            onTap: _openTypePicker,
                          ),
                          if (showSearchBar)
                            SizedBox(
                              width: 200,
                              height: 40,
                              child: Focus(
                                canRequestFocus: false,
                                onKeyEvent: (node, event) {
                                  if (event is! KeyDownEvent) {
                                    return KeyEventResult.ignored;
                                  }
                                  if (event.logicalKey ==
                                      LogicalKeyboardKey.arrowDown) {
                                    SystemChannels.textInput
                                        .invokeMethod<void>('TextInput.hide');
                                    FocusScope.of(context).focusInDirection(
                                      TraversalDirection.down,
                                    );
                                    return KeyEventResult.handled;
                                  }
                                  if (isTvBackKey(event.logicalKey)) {
                                    SystemChannels.textInput
                                        .invokeMethod<void>('TextInput.hide');
                                    setState(() {
                                      searchQuery = '';
                                      showSearchBar = false;
                                    });
                                    WidgetsBinding.instance
                                        .addPostFrameCallback((_) {
                                      if (mounted &&
                                          _searchToggleFocusNode
                                              .canRequestFocus) {
                                        _searchToggleFocusNode.requestFocus();
                                      }
                                    });
                                    return KeyEventResult.handled;
                                  }
                                  return KeyEventResult.ignored;
                                },
                                child: TextField(
                                  focusNode: _searchInputFocusNode,
                                  onChanged: (v) =>
                                      setState(() => searchQuery = v),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: FloxTypography.bodyTitleSize,
                                  ),
                                  decoration: InputDecoration(
                                    prefixIcon: const Icon(
                                      Icons.search_rounded,
                                      size: 16,
                                      color: Colors.white54,
                                    ),
                                    suffixIcon: IconButton(
                                      icon: const Icon(Icons.close_rounded,
                                          size: 15),
                                      color: Colors.white54,
                                      onPressed: () {
                                        setState(() {
                                          searchQuery = '';
                                          showSearchBar = false;
                                        });
                                        WidgetsBinding.instance
                                            .addPostFrameCallback(
                                          (_) => _searchToggleFocusNode
                                              .requestFocus(),
                                        );
                                      },
                                    ),
                                    hintText: 'Filter addons...',
                                    hintStyle: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.4),
                                      fontSize: FloxTypography.bodyTitleSize,
                                    ),
                                    filled: true,
                                    fillColor: const Color(0xFF141824),
                                    contentPadding: EdgeInsets.zero,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                              ),
                            )
                          else
                            FloxTvFocusable(
                              focusNode: _searchToggleFocusNode,
                              borderRadius: BorderRadius.circular(10),
                              onTap: () {
                                setState(() => showSearchBar = true);
                                WidgetsBinding.instance.addPostFrameCallback((_) {
                                  if (mounted) {
                                    _searchInputFocusNode.requestFocus();
                                  }
                                });
                              },
                              builder: (context, focused) => AnimatedContainer(
                                duration: const Duration(milliseconds: 140),
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: focused
                                      ? _tvFocusFill
                                      : const Color(0xFF141824),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: focused ? _tvAccent : Colors.white12,
                                    width: focused ? 2.0 : 1.0,
                                  ),
                                ),
                                child: Icon(
                                  Icons.search_rounded,
                                  color: focused ? _tvAccent : Colors.white,
                                  size: 17,
                                ),
                              ),
                            ),
                  if (uninstalledMatchingCount > 0)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _tvAccent,
                        side: BorderSide(
                          color: _tvAccent.withValues(alpha: 0.45),
                        ),
                        backgroundColor: const Color(0xFF141824),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () => installAllMatching(filteredItems),
                      icon: const Icon(Icons.download_done_rounded, size: 16),
                      label: Text(
                        'Install All ($uninstalledMatchingCount)',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: FloxTypography.bodyTitleSize,
                        ),
                      ),
                    ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _tvAccent,
                      side: const BorderSide(color: _tvAccent),
                      backgroundColor: const Color(0xFF141824),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 11,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () => FloxQrImportService.showImportDialog(
                      context,
                      initialTarget:
                          selectedCategory == AddonCategory.cloudStreamRepos
                              ? FloxQrTarget.cloudstream
                              : FloxQrTarget.addon,
                      onImported: () => setState(() {}),
                    ),
                    icon: const Icon(Icons.qr_code_scanner_rounded, size: 16),
                    label: const Text(
                      'QR Import',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: FloxTypography.bodyTitleSize,
                      ),
                    ),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF43F5E),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 11,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: addByUrlDialog,
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: Text(
                      selectedCategory == AddonCategory.cloudStreamRepos
                          ? 'Add CS Repo'
                          : 'Add addon',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: FloxTypography.bodyTitleSize,
                      ),
                    ),
                  ),
                  PopupMenuButton<String>(
                    color: const Color(0xFF181E2E),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: const BorderSide(color: Colors.white12),
                    ),
                    onSelected: (value) {
                      if (value == 'install_all') {
                        installAllMatching(filteredItems);
                      }
                      if (value == 'import_json') importExternalJsonDialog();
                      if (value == 'update_all') {
                        updateAllInstalledAddons();
                        syncAllCommunityCatalogs(silent: true);
                      }
                      if (value == 'auto_update') {
                        setState(() => autoUpdateEnabled = !autoUpdateEnabled);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: _tvFocusFill,
                            content: Text(
                              'Auto-update: ${autoUpdateEnabled ? 'on' : 'off'}',
                            ),
                          ),
                        );
                      }
                      if (value == 'export_json') copyBackupToClipboard();
                      if (value == 'delete_all') confirmDeleteAllAddons();
                    },
                    itemBuilder: (context) => [
                      if (uninstalledMatchingCount > 0)
                        PopupMenuItem(
                          value: 'install_all',
                          child: Row(
                            children: [
                              const Icon(
                                Icons.download_done_rounded,
                                color: _tvAccent,
                                size: 16,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                'Install all ($uninstalledMatchingCount)',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: FloxTypography.bodyTitleSize,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      const PopupMenuItem(
                        value: 'import_json',
                        child: Row(
                          children: [
                            Icon(
                              Icons.file_upload_outlined,
                              color: Colors.white,
                              size: 16,
                            ),
                            SizedBox(width: 10),
                            Text(
                              'Import from JSON',
                              style:
                                  TextStyle(color: Colors.white, fontSize: FloxTypography.bodyTitleSize),
                            ),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'update_all',
                        child: Row(
                          children: [
                            Icon(
                              Icons.sync_rounded,
                              color: Colors.white,
                              size: 16,
                            ),
                            SizedBox(width: 10),
                            Text(
                              'Update all',
                              style:
                                  TextStyle(color: Colors.white, fontSize: FloxTypography.bodyTitleSize),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'auto_update',
                        child: Row(
                          children: [
                            Icon(
                              autoUpdateEnabled
                                  ? Icons.toggle_on_rounded
                                  : Icons.toggle_off_outlined,
                              color: autoUpdateEnabled
                                  ? const Color(0xFF34D399)
                                  : Colors.white54,
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'Auto-update: ${autoUpdateEnabled ? 'on' : 'off'}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: FloxTypography.bodyTitleSize,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'export_json',
                        child: Row(
                          children: [
                            Icon(
                              Icons.copy_all_rounded,
                              color: Colors.white70,
                              size: 16,
                            ),
                            SizedBox(width: 10),
                            Text(
                              'Export Installed JSON',
                              style:
                                  TextStyle(color: Colors.white, fontSize: FloxTypography.bodyTitleSize),
                            ),
                          ],
                        ),
                      ),
                      const PopupMenuDivider(),
                      const PopupMenuItem(
                        value: 'delete_all',
                        child: Row(
                          children: [
                            Icon(
                              Icons.delete_outline_rounded,
                              color: Color(0xFFF87171),
                              size: 16,
                            ),
                            SizedBox(width: 10),
                            Text(
                              'Delete all',
                              style: TextStyle(
                                color: Color(0xFFF87171),
                                fontSize: FloxTypography.bodyTitleSize,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: const Color(0xFF141824),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: const Icon(
                        Icons.more_horiz_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                    ),
                  ),
                ],
                ),
              ),
              const SizedBox(height: 14),
              if (selectedCategory == AddonCategory.stremio)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF121622),
                    borderRadius: BorderRadius.circular(12),
                    border:
                        Border.all(color: Colors.white.withValues(alpha: 0.08)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.movie_filter_outlined,
                        color: _tvAccent,
                        size: 18,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Metadata provider',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: FloxTypography.bodyTitleSize,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Used to enrich details from Trakt, Simkl and MDBList.',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.5),
                                fontSize: FloxTypography.subtitleSize,
                              ),
                            ),
                          ],
                        ),
                      ),
                      FloxTvFocusable(
                        focusNode: _metadataFocusNode,
                        borderRadius: BorderRadius.circular(8),
                        onTap: _openMetadataProviderPicker,
                        builder: (context, focused) => AnimatedContainer(
                          duration: const Duration(milliseconds: 140),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: focused
                                ? _tvFocusFill
                                : const Color(0xFF181E2E),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: focused ? _tvAccent : Colors.white12,
                              width: focused ? 2.0 : 1.0,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                metadataProvider,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: FloxTypography.bodyTitleSize,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                Icons.keyboard_arrow_down_rounded,
                                color: focused ? _tvAccent : Colors.white70,
                                size: 16,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (isLoading)
                const LinearProgressIndicator(
                  color: _tvAccent,
                  backgroundColor: Colors.white10,
                ),
              Expanded(
                child: FocusTraversalGroup(
                  policy: OrderedTraversalPolicy(),
                  child: filteredItems.isEmpty
                      ? Center(
                          child: Text(
                            'No items in $categoryTitle ($sourceDisplayLabel). Click "+ Add" to paste a .json link.',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.55),
                            ),
                          ),
                        )
                      : ListView.separated(
                          itemCount: filteredItems.length,
                          separatorBuilder: (ctx, idx) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final item = filteredItems[index];
                            return _ExtensionCard(
                              item: item,
                              hasDebrid: FloxSettingsStore.activeDebrid != null,
                              onOpenDetails: () => openAddonDetailSheet(item),
                              onInstall: () async {
                                setState(() {
                                  item.isInstalled = true;
                                  item.isEnabled = true;
                                });
                                if (selectedCategory ==
                                    AddonCategory.cloudStreamRepos) {
                                  await _refreshCloudStreamRepoPlugins(item);
                                }
                                await FloxProfileStorage.saveAddons();
                                if (!mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    backgroundColor: _tvFocusFill,
                                    content: Text(
                                      'Installed "${item.name}" to your profile!',
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
      ),
    );
  }
}

class _TvFilterPickerButton extends StatelessWidget {
  final FocusNode focusNode;
  final bool autofocus;
  final String prefix;
  final String valueLabel;
  final Color? valueColor;
  final VoidCallback onTap;

  const _TvFilterPickerButton({
    required this.focusNode,
    this.autofocus = false,
    required this.prefix,
    required this.valueLabel,
    this.valueColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: focusNode,
      autofocus: autofocus,
      scaleOnFocus: 1.02,
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      builder: (context, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: focused ? kFloxTvFocusFill : const Color(0xFF141824),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: focused ? kFloxTvAccent : Colors.white12,
            width: focused ? 2.2 : 1.0,
          ),
          boxShadow: focused
              ? [
                  BoxShadow(
                    color: kFloxTvAccent.withValues(alpha: 0.28),
                    blurRadius: 12,
                  ),
                ]
              : const [],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              prefix,
              style: TextStyle(
                color: focused
                    ? kFloxTvAccent
                    : Colors.white.withValues(alpha: 0.45),
                fontSize: FloxTypography.badgeSize,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.0,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              valueLabel,
              style: TextStyle(
                color: valueColor ?? Colors.white,
                fontSize: FloxTypography.bodyTitleSize,
                fontWeight: focused ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              color: focused ? kFloxTvAccent : Colors.white70,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }
}

class _ExtensionCard extends StatefulWidget {
  final FloxExtensionItem item;
  final bool hasDebrid;
  final VoidCallback onOpenDetails;
  final VoidCallback onInstall;

  const _ExtensionCard({
    required this.item,
    required this.hasDebrid,
    required this.onOpenDetails,
    required this.onInstall,
  });

  @override
  State<_ExtensionCard> createState() => _ExtensionCardState();
}

class _ExtensionCardState extends State<_ExtensionCard> {
  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF38BDF8);
    const focusFill = Color(0xFF162032);
    final isExternal = widget.item.sourceType == AddonSourceFilter.external;

    return FloxTvFocusable(
      borderRadius: BorderRadius.circular(14),
      onTap: widget.item.isInstalled
          ? widget.onOpenDetails
          : widget.onInstall,
      builder: (context, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: focused ? focusFill : const Color(0xFF121622),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: focused
                ? accent
                : (isExternal
                    ? accent.withValues(alpha: 0.25)
                    : Colors.white.withValues(alpha: 0.08)),
            width: focused ? 2.0 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: isExternal || focused
                    ? accent.withValues(alpha: 0.14)
                    : Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                isExternal ? Icons.link_rounded : Icons.extension_rounded,
                color: isExternal || focused
                    ? accent
                    : const Color(0xFF818CF8),
                size: 20,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          widget.item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: FloxTypography.sectionHeaderSize,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        widget.item.version,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.45),
                          fontSize: FloxTypography.subtitleSize,
                        ),
                      ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      isExternal ? widget.item.url : widget.item.categoryLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isExternal
                            ? accent.withValues(alpha: 0.85)
                            : Colors.white.withValues(alpha: 0.55),
                        fontSize: FloxTypography.subtitleSize,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (isExternal)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: const Text(
                              'EXTERNAL',
                              style: TextStyle(
                                color: accent,
                                fontSize: FloxTypography.badgeSize,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                        ...widget.item.badges.map(
                          (b) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              b,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: FloxTypography.badgeSize,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                        ),
                        if (widget.item.needsDebrid)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: widget.hasDebrid
                                  ? const Color(0xFF10B981)
                                      .withValues(alpha: 0.16)
                                  : const Color(0xFFF59E0B)
                                      .withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: widget.hasDebrid
                                    ? const Color(0xFF10B981)
                                        .withValues(alpha: 0.45)
                                    : const Color(0xFFF59E0B)
                                        .withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  widget.hasDebrid
                                      ? Icons.check_circle_outline_rounded
                                      : Icons.info_outline_rounded,
                                  size: 11,
                                  color: widget.hasDebrid
                                      ? const Color(0xFF34D399)
                                      : const Color(0xFFFBBF24),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  widget.hasDebrid
                                      ? 'DEBRID ACTIVE'
                                      : 'NEEDS DEBRID',
                                  style: TextStyle(
                                    color: widget.hasDebrid
                                        ? const Color(0xFF34D399)
                                        : const Color(0xFFFBBF24),
                                    fontSize: FloxTypography.badgeSize,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      widget.item.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.65),
                        fontSize: FloxTypography.bodyTitleSize,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.item.isInstalled)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: widget.item.isEnabled
                            ? accent.withValues(alpha: 0.18)
                            : Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        widget.item.isEnabled ? 'ON' : 'OFF',
                        style: TextStyle(
                          color:
                              widget.item.isEnabled ? accent : Colors.white54,
                          fontSize: FloxTypography.badgeSize,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    )
                  else
                    ExcludeFocus(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFF43F5E),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 9,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9),
                          ),
                        ),
                        onPressed: widget.onInstall,
                        child: const Text(
                          'Install',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: FloxTypography.bodyTitleSize,
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(width: 8),
                  ExcludeFocus(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white12),
                        backgroundColor: const Color(0xFF181E2E),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                      onPressed: widget.onOpenDetails,
                      child: const Text(
                        'Configure',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: FloxTypography.bodyTitleSize,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
      ),
    );
  }
}