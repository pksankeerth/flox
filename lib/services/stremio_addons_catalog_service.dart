import 'dart:convert';
import '../addons_screen.dart';
import '../iptv_ingestion.dart';
import 'parental_control_service.dart';

class StremioCatalogCategory {
  final String id;
  final String label;
  final int? count;

  const StremioCatalogCategory({
    required this.id,
    required this.label,
    this.count,
  });
}

class StremioCatalogPageResult {
  final List<FloxExtensionItem> items;
  final String? nextCursor;
  final bool hasMore;
  final bool fromFallback;

  const StremioCatalogPageResult({
    required this.items,
    this.nextCursor,
    this.hasMore = false,
    this.fromFallback = false,
  });
}

/// Live community addon catalog loader for `https://stremio-addons.net/api/v0/*`
/// with cursor pagination, category & search filtering, strict Parental Control
/// (`isAdultUnlocked`) enforcement, and a 28-addon offline fallback catalog.
class StremioAddonsCatalogService {
  StremioAddonsCatalogService._();

  static const String _baseUrl = 'https://stremio-addons.net/api/v0';

  static const List<StremioCatalogCategory> defaultQuickCategories = [
    StremioCatalogCategory(id: 'all', label: 'All'),
    StremioCatalogCategory(id: 'popular', label: 'Popular'),
    StremioCatalogCategory(id: 'debrid_torrents', label: 'Debrid & Torrents'),
    StremioCatalogCategory(id: 'movies_series', label: 'Movies & Series'),
    StremioCatalogCategory(id: 'subtitles', label: 'Subtitles'),
    StremioCatalogCategory(id: 'anime', label: 'Anime'),
    StremioCatalogCategory(id: 'catalogs', label: 'Catalogs'),
  ];

  static bool isAddonAllowed(
    FloxExtensionItem item, {
    bool explicitNsfw = false,
    String rawCategory = '',
  }) {
    if (ParentalControlService.instance.isAdultUnlocked) return true;
    if (explicitNsfw) return false;
    final catLower = rawCategory.trim().toLowerCase();
    if (catLower == 'nsfw' || catLower.contains('adult')) return false;
    final combined =
        '${item.name} ${item.description} ${item.categoryLabel} ${item.badges.join(' ')}';
    return !ParentalControlService.instance.isAdultLabel(combined);
  }

  static Future<List<StremioCatalogCategory>> fetchCategories() async {
    final allowAdult = ParentalControlService.instance.isAdultUnlocked;
    final merged = <String, StremioCatalogCategory>{
      for (final cat in defaultQuickCategories) cat.id: cat,
    };

    try {
      final res = await FloxIptvIngestionService.resilientGet(
        '$_baseUrl/categories',
        timeout: const Duration(seconds: 7),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(
          utf8.decode(res.bodyBytes, allowMalformed: true),
        );
        final rawList = decoded is List
            ? decoded
            : (decoded is Map
                ? ((decoded['categories'] ??
                            decoded['data'] ??
                            decoded['items']) as List? ??
                        const [])
                : const []);
        for (final entry in rawList) {
          String rawId = '';
          String rawLabel = '';
          int? count;
          if (entry is String) {
            rawId = entry.trim();
            rawLabel = _formatCategoryLabel(rawId);
          } else if (entry is Map) {
            rawId = (entry['id'] ??
                    entry['slug'] ??
                    entry['key'] ??
                    entry['name'] ??
                    '')
                .toString()
                .trim();
            rawLabel = (entry['name'] ?? entry['label'] ?? rawId)
                .toString()
                .trim();
            if (rawLabel.isNotEmpty && rawLabel == rawLabel.toLowerCase()) {
              rawLabel = _formatCategoryLabel(rawLabel);
            }
            final rawCount = entry['count'] ?? entry['addonCount'];
            if (rawCount is int) {
              count = rawCount;
            } else if (rawCount != null) {
              count = int.tryParse(rawCount.toString());
            }
          }
          if (rawId.isEmpty) continue;
          final normId = rawId.toLowerCase();
          if (!allowAdult &&
              (normId == 'nsfw' ||
                  ParentalControlService.instance.isAdultLabel(normId) ||
                  ParentalControlService.instance.isAdultLabel(rawLabel))) {
            continue;
          }
          if (normId == 'all' || normId == 'popular') continue;
          merged.putIfAbsent(
            normId,
            () => StremioCatalogCategory(
              id: rawId,
              label: rawLabel.isNotEmpty ? rawLabel : _formatCategoryLabel(rawId),
              count: count,
            ),
          );
        }
      }
    } catch (_) {
      // Return quick categories on network failure.
    }

    return merged.values.toList();
  }

  static String _formatCategoryLabel(String raw) {
    if (raw.isEmpty) return raw;
    return raw
        .replaceAll('_', ' ')
        .replaceAll('-', ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }

  static Future<StremioCatalogPageResult> fetchAddonsPage({
    String? cursor,
    String category = 'all',
    String search = '',
    String sortBy = 'stars',
    String order = 'desc',
    int limit = 40,
  }) async {
    final allowAdult = ParentalControlService.instance.isAdultUnlocked;
    final normCat = category.trim().toLowerCase();
    final trimmedSearch = search.trim();

    final queryParams = <String, String>{
      'sort_by': sortBy,
      'order': order,
      'limit': limit.toString(),
    };
    if (cursor != null && cursor.trim().isNotEmpty) {
      queryParams['cursor'] = cursor.trim();
    }
    if (!allowAdult) {
      queryParams['nsfw'] = 'false';
    }
    if (trimmedSearch.isNotEmpty) {
      queryParams['search'] = trimmedSearch;
    }

    // Map local quick-filter chips cleanly to API parameters or client filters.
    String? apiCategory;
    if (normCat.isNotEmpty &&
        normCat != 'all' &&
        normCat != 'popular' &&
        normCat != 'debrid_torrents' &&
        normCat != 'movies_series' &&
        normCat != 'catalogs') {
      apiCategory = category.trim();
    } else if (normCat == 'subtitles' || normCat == 'anime') {
      apiCategory = normCat;
    }
    if (apiCategory != null && apiCategory.isNotEmpty) {
      queryParams['category'] = apiCategory;
    }

    final uri = Uri.parse('$_baseUrl/addons').replace(queryParameters: queryParams);

    try {
      final res = await FloxIptvIngestionService.resilientGet(
        uri.toString(),
        timeout: const Duration(seconds: 9),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(
          utf8.decode(res.bodyBytes, allowMalformed: true),
        );
        final rawList = decoded is List
            ? decoded
            : (decoded is Map
                ? ((decoded['addons'] ??
                            decoded['data'] ??
                            decoded['items'] ??
                            decoded['results']) as List? ??
                        const [])
                : const []);

        String? nextCursor;
        bool hasMore = false;
        if (decoded is Map) {
          final pagination = decoded['pagination'];
          if (pagination is Map) {
            final rawNext =
                pagination['nextCursor'] ?? pagination['next_cursor'];
            if (rawNext != null && rawNext.toString().trim().isNotEmpty) {
              nextCursor = rawNext.toString().trim();
              hasMore = pagination['hasMore'] != false;
            }
          } else {
            final rawNext = decoded['nextCursor'] ?? decoded['next_cursor'];
            if (rawNext != null && rawNext.toString().trim().isNotEmpty) {
              nextCursor = rawNext.toString().trim();
              hasMore = true;
            }
          }
        }

        final parsed = <FloxExtensionItem>[];
        final seenUrls = <String>{};
        for (final raw in rawList) {
          if (raw is! Map) continue;
          final rawMap = Map<String, dynamic>.from(raw);
          final manifest = rawMap['manifest'] is Map
              ? Map<String, dynamic>.from(rawMap['manifest'] as Map)
              : rawMap;

          final manifestUrl = FloxExtensionItem.normalizeAddonUrl(
            (rawMap['manifestUrl'] ??
                    rawMap['transportUrl'] ??
                    rawMap['url'] ??
                    '')
                .toString(),
          );
          if (!manifestUrl.startsWith('http') || !seenUrls.add(manifestUrl)) {
            continue;
          }

          final explicitNsfw = rawMap['nsfw'] == true ||
              rawMap['isNsfw'] == true ||
              rawMap['adult'] == true ||
              manifest['adult'] == true;
          final rawCat = (rawMap['category'] ??
                  (rawMap['categories'] is List
                      ? (rawMap['categories'] as List).join(', ')
                      : '') ??
                  '')
              .toString();

          final meta = FloxExtensionItem.parseStremioManifestMetadata(
            manifest,
            fallbackId: 'stremio_${manifestUrl.hashCode.abs()}',
            fallbackName: 'Community Stremio Addon',
            fallbackDescription: 'Community Stremio addon ($manifestUrl)',
          );

          final lowerDesc = meta.description.toLowerCase();
          final lowerName = meta.name.toLowerCase();
          final needsDebrid = lowerDesc.contains('debrid') ||
              lowerDesc.contains('torrent') ||
              lowerName.contains('torrentio') ||
              lowerName.contains('comet') ||
              lowerName.contains('mediafusion') ||
              lowerName.contains('jackett') ||
              lowerName.contains('aiostreams') ||
              lowerName.contains('peerflix') ||
              lowerName.contains('meteor');

          final badges = List<String>.from(meta.badges);
          if (needsDebrid && !badges.contains('DEBRID')) {
            badges.add('DEBRID');
          }

          final item = FloxExtensionItem(
            id: meta.id,
            name: meta.name,
            version: meta.version,
            categoryLabel: rawCat.trim().isNotEmpty
                ? rawCat.trim()
                : (meta.types.isNotEmpty
                    ? meta.types.take(3).map((t) => t.toUpperCase()).join(' • ')
                    : 'Stremio Community'),
            badges: badges.take(4).toList(),
            description: meta.description,
            url: manifestUrl,
            sourceType: AddonSourceFilter.community,
            needsDebrid: needsDebrid,
            resources: meta.resources,
            types: meta.types,
            idPrefixes: meta.idPrefixes,
            isInstalled: false,
            isEnabled: false,
          );

          if (!isAddonAllowed(
            item,
            explicitNsfw: explicitNsfw,
            rawCategory: rawCat,
          )) {
            continue;
          }

          if (_matchesQuickCategory(item, normCat)) {
            parsed.add(item);
          }
        }

        if (parsed.isNotEmpty || (cursor != null && cursor.isNotEmpty)) {
          return StremioCatalogPageResult(
            items: parsed,
            nextCursor: nextCursor,
            hasMore: hasMore && nextCursor != null,
            fromFallback: false,
          );
        }
      }
    } catch (_) {
      // Fall through to curated offline catalog.
    }

    final fallback = curatedFallbackCatalog()
        .where((item) => isAddonAllowed(item))
        .where((item) => _matchesQuickCategory(item, normCat))
        .where((item) {
          if (trimmedSearch.isEmpty) return true;
          final q = trimmedSearch.toLowerCase();
          final hay =
              '${item.name} ${item.description} ${item.categoryLabel} ${item.badges.join(' ')} ${item.types.join(' ')}'
                  .toLowerCase();
          return hay.contains(q);
        })
        .toList();

    return StremioCatalogPageResult(
      items: fallback,
      nextCursor: null,
      hasMore: false,
      fromFallback: true,
    );
  }

  static bool _matchesQuickCategory(FloxExtensionItem item, String normCat) {
    if (normCat.isEmpty || normCat == 'all' || normCat == 'popular') {
      return true;
    }
    final hay =
        '${item.name} ${item.description} ${item.categoryLabel} ${item.badges.join(' ')} ${item.types.join(' ')} ${item.resources.join(' ')}'
            .toLowerCase();
    return switch (normCat) {
      'debrid_torrents' => item.needsDebrid ||
          hay.contains('torrent') ||
          hay.contains('debrid') ||
          hay.contains('usenet'),
      'movies_series' => item.types.contains('movie') ||
          item.types.contains('series') ||
          hay.contains('movie') ||
          hay.contains('series'),
      'subtitles' => item.providesSubtitles || hay.contains('subtitle'),
      'anime' => item.types.contains('anime') ||
          hay.contains('anime') ||
          hay.contains('kitsu') ||
          hay.contains('nyaa'),
      'catalogs' => item.resources.contains('catalog') ||
          hay.contains('catalog') ||
          hay.contains('trakt') ||
          hay.contains('tmdb') ||
          hay.contains('mdblist'),
      _ => hay.contains(normCat.replaceAll('_', ' ')),
    };
  }

  /// Curated offline/fallback catalog of 28 essential Stremio & Torrent/Debrid addons.
  static List<FloxExtensionItem> curatedFallbackCatalog() => [
        FloxExtensionItem(
          id: 'cinemeta',
          name: 'Cinemeta',
          version: 'v3.0.14',
          categoryLabel: 'Movie & Series',
          badges: ['CATALOG', 'METADATA'],
          description:
              'Official Stremio addon for movie and series catalogs & metadata.',
          url: 'https://v3-cinemeta.strem.io/manifest.json',
          sourceType: AddonSourceFilter.official,
          resources: const ['catalog', 'meta'],
          types: const ['movie', 'series'],
          isInstalled: true,
          isEnabled: true,
        ),
        FloxExtensionItem(
          id: 'opensubtitles-v3',
          name: 'OpenSubtitles v3',
          version: 'v1.0.0',
          categoryLabel: 'Subtitles',
          badges: ['SUBTITLES'],
          description: 'Official OpenSubtitles v3 multi-language subtitles addon.',
          url: 'https://opensubtitles-v3.strem.io/manifest.json',
          sourceType: AddonSourceFilter.official,
          resources: const ['subtitles'],
          types: const ['movie', 'series'],
          isInstalled: true,
          isEnabled: true,
        ),
        FloxExtensionItem(
          id: 'opensubtitles-pro',
          name: 'OpenSubtitles PRO',
          version: 'v0.1.0',
          categoryLabel: 'Subtitles',
          badges: ['SUBTITLES'],
          description: 'Ad-free and spam-free multi-language subtitles addon.',
          url: 'https://opensubtitlesv3-pro.dexter21767.com/manifest.json',
          sourceType: AddonSourceFilter.official,
          resources: const ['subtitles'],
          types: const ['movie', 'series'],
          isInstalled: true,
          isEnabled: true,
        ),
        FloxExtensionItem(
          id: 'torrentio',
          name: 'Torrentio',
          version: 'v0.0.15',
          categoryLabel: 'Debrid & Torrents',
          badges: ['STREAMS', 'DEBRID', '4K HDR'],
          description:
              'Cached Debrid & torrent streams from YTS, EZTV, 1337x, RARBG & Nyaa.',
          url: 'https://torrentio.strem.fun/manifest.json',
          sourceType: AddonSourceFilter.community,
          needsDebrid: true,
          resources: const ['stream'],
          types: const ['movie', 'series', 'anime'],
        ),
        FloxExtensionItem(
          id: 'comet-elfhosted',
          name: 'Comet | ElfHosted',
          version: 'v2.0.0',
          categoryLabel: 'Debrid & Torrents',
          badges: ['STREAMS', 'DEBRID', 'FAST'],
          description:
              'Fast Stremio torrent & Debrid search addon with Zilean & DMM hashlists.',
          url: 'https://comet.elfhosted.com/manifest.json',
          sourceType: AddonSourceFilter.community,
          needsDebrid: true,
          resources: const ['stream'],
          types: const ['movie', 'series', 'anime'],
        ),
        FloxExtensionItem(
          id: 'mediafusion-elfhosted',
          name: 'MediaFusion | ElfHosted',
          version: 'v4.3.0',
          categoryLabel: 'Movie, Series, Regional & Live TV',
          badges: ['CATALOG', 'STREAMS', 'DEBRID'],
          description:
              'Universal Stremio addon for movies, series, Indian/regional content, sports & Debrid.',
          url: 'https://mediafusion.elfhosted.com/manifest.json',
          sourceType: AddonSourceFilter.community,
          needsDebrid: true,
          resources: const ['catalog', 'stream', 'meta'],
          types: const ['movie', 'series', 'tv'],
        ),
        FloxExtensionItem(
          id: 'aiostreams',
          name: 'AIOStreams | ElfHosted',
          version: 'v2.14.0',
          categoryLabel: 'All-in-One Aggregator',
          badges: ['STREAMS', 'DEBRID', '4K HDR'],
          description:
              'Aggregates & deduplicates multiple Debrid/Usenet scrapers with quality & codec filtering.',
          url: 'https://aiostreams.elfhosted.com/manifest.json',
          sourceType: AddonSourceFilter.community,
          needsDebrid: true,
          resources: const ['stream'],
          types: const ['movie', 'series', 'anime'],
        ),
        FloxExtensionItem(
          id: 'streaming-catalogs',
          name: 'Streaming Catalogs',
          version: 'v1.1.0',
          categoryLabel: 'Netflix, Prime, Disney+, Apple TV+',
          badges: ['CATALOG'],
          description:
              'Top 10 and trending rows from major global streaming platforms.',
          url:
              'https://7a82163c306e-stremio-netflix-catalog-addon.baby-beamup.club/manifest.json',
          sourceType: AddonSourceFilter.community,
          resources: const ['catalog'],
          types: const ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'tmdb-addon',
          name: 'The Movie Database Addon',
          version: 'v2.3.0',
          categoryLabel: 'Catalog & Metadata',
          badges: ['CATALOG', 'METADATA'],
          description:
              'Trending, popular, and genre catalogs powered by TMDB.',
          url: 'https://94c8cb9f702d-tmdb-addon.baby-beamup.club/manifest.json',
          sourceType: AddonSourceFilter.community,
          resources: const ['catalog', 'meta'],
          types: const ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'jackettio',
          name: 'Jackettio | ElfHosted',
          version: 'v1.4.2',
          categoryLabel: 'Debrid & Torrents',
          badges: ['STREAMS', 'DEBRID'],
          description:
              'Connects Jackett & Prowlarr indexers directly to your Debrid cloud.',
          url: 'https://jackettio.elfhosted.com/manifest.json',
          sourceType: AddonSourceFilter.community,
          needsDebrid: true,
          resources: const ['stream'],
          types: const ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'peerflix',
          name: 'Peerflix',
          version: 'v1.2.0',
          categoryLabel: 'Debrid & Torrents',
          badges: ['STREAMS', 'DEBRID'],
          description:
              'Multi-language P2P & cached Debrid torrent streams for movies and series.',
          url: 'https://peerflix.mov/manifest.json',
          sourceType: AddonSourceFilter.community,
          needsDebrid: true,
          resources: const ['stream'],
          types: const ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'meteor',
          name: 'Meteor',
          version: 'v1.0.0',
          categoryLabel: 'Debrid & Torrents',
          badges: ['STREAMS', 'DEBRID'],
          description:
              'Fast torrent & Debrid stream provider with clean quality sorting.',
          url: 'https://meteorfortheweebs.midnightignite.me/manifest.json',
          sourceType: AddonSourceFilter.community,
          needsDebrid: true,
          resources: const ['stream'],
          types: const ['movie', 'series', 'anime'],
        ),
        FloxExtensionItem(
          id: 'cyberflix-catalog',
          name: 'Cyberflix Catalog',
          version: 'v1.5.2',
          categoryLabel: 'Catalogs',
          badges: ['CATALOG'],
          description:
              'Curated streaming platform catalogs, collections, and trending charts.',
          url: 'https://cyberflix.elfhosted.com/manifest.json',
          sourceType: AddonSourceFilter.community,
          resources: const ['catalog'],
          types: const ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'trakt-tv',
          name: 'Trakt TV',
          version: 'v0.2.7',
          categoryLabel: 'Catalogs',
          badges: ['CATALOG', 'METADATA'],
          description:
              'Trakt watchlist, recommendations, and trending movie & series lists.',
          url: 'https://trakt.dexter21767.com/manifest.json',
          sourceType: AddonSourceFilter.community,
          resources: const ['catalog'],
          types: const ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'knightcrawler',
          name: 'KnightCrawler | ElfHosted',
          version: 'v2.0.4',
          categoryLabel: 'Debrid & Torrents',
          badges: ['STREAMS', 'DEBRID'],
          description: 'High-speed cached torrent & Debrid metadata crawler.',
          url: 'https://knightcrawler.elfhosted.com/manifest.json',
          sourceType: AddonSourceFilter.community,
          needsDebrid: true,
          resources: const ['stream'],
          types: const ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'anime-kitsu',
          name: 'Anime Kitsu',
          version: 'v0.0.10',
          categoryLabel: 'Anime',
          badges: ['CATALOG', 'METADATA'],
          description: 'Complete anime catalogs, seasons, and Kitsu metadata.',
          url: 'https://anime-kitsu.strem.fun/manifest.json',
          sourceType: AddonSourceFilter.community,
          resources: const ['catalog', 'meta'],
          types: const ['anime', 'series', 'movie'],
        ),
        FloxExtensionItem(
          id: 'subdl-subtitles',
          name: 'SubDL Subtitles',
          version: 'v1.0.4',
          categoryLabel: 'Subtitles',
          badges: ['SUBTITLES'],
          description:
              'Fast community-curated subtitles powered by SubDL in 50+ languages.',
          url: 'https://subdl.strem.fun/manifest.json',
          sourceType: AddonSourceFilter.community,
          resources: const ['subtitles'],
          types: const ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'subsource-subtitles',
          name: 'SubSource Subtitles',
          version: 'v1.0.2',
          categoryLabel: 'Subtitles',
          badges: ['SUBTITLES'],
          description: 'High-accuracy movie and TV series subtitles from SubSource.',
          url: 'https://subsource.strem.fun/manifest.json',
          sourceType: AddonSourceFilter.community,
          resources: const ['subtitles'],
          types: const ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'simkl-catalogs',
          name: 'Simkl Catalogs',
          version: 'v1.1.0',
          categoryLabel: 'Catalogs',
          badges: ['CATALOG'],
          description:
              'Discover trending movies, TV shows, and anime lists from Simkl.',
          url: 'https://simkl.strem.fun/manifest.json',
          sourceType: AddonSourceFilter.community,
          resources: const ['catalog'],
          types: const ['movie', 'series', 'anime'],
        ),
        FloxExtensionItem(
          id: 'rpdb-catalogs',
          name: 'RPDB Catalogs',
          version: 'v1.0.0',
          categoryLabel: 'Catalogs',
          badges: ['CATALOG'],
          description:
              'IMDb, Rotten Tomatoes & Metacritic rated movie and series catalogs.',
          url: 'https://catalogs.ratingposterdb.com/manifest.json',
          sourceType: AddonSourceFilter.community,
          resources: const ['catalog'],
          types: const ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'mdblist-catalogs',
          name: 'MDBList Catalogs',
          version: 'v1.3.0',
          categoryLabel: 'Catalogs',
          badges: ['CATALOG'],
          description:
              'Import custom MDBList top charts and dynamically updated collections.',
          url: 'https://1fe84bc728af-stremio-mdblist.baby-beamup.club/manifest.json',
          sourceType: AddonSourceFilter.community,
          resources: const ['catalog'],
          types: const ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'youtube-addon',
          name: 'YouTube',
          version: 'v1.0.0',
          categoryLabel: 'Catalog & Streams',
          badges: ['CATALOG', 'STREAMS'],
          description: 'Official YouTube channels, trailers, and video streams.',
          url: 'https://v3-youtube.strem.io/manifest.json',
          sourceType: AddonSourceFilter.official,
          resources: const ['catalog', 'meta', 'stream'],
          types: const ['channel', 'movie'],
        ),
        FloxExtensionItem(
          id: 'public-domain-movies',
          name: 'Public Domain Movies',
          version: 'v1.0.0',
          categoryLabel: 'Movies & Series',
          badges: ['CATALOG', 'STREAMS'],
          description:
              'Classic cinema and archival films in the public domain, ready to stream.',
          url: 'https://publicdomainmovies.strem.io/manifest.json',
          sourceType: AddonSourceFilter.community,
          resources: const ['catalog', 'stream'],
          types: const ['movie'],
        ),
        FloxExtensionItem(
          id: 'watchhub',
          name: 'WatchHub',
          version: 'v1.0.0',
          categoryLabel: 'Movies & Series',
          badges: ['STREAMS'],
          description:
              'Official streaming availability links for Netflix, Prime, Apple TV+ & more.',
          url: 'https://watchhub.strem.io/manifest.json',
          sourceType: AddonSourceFilter.official,
          resources: const ['stream'],
          types: const ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'streamasia',
          name: 'StreamAsia',
          version: 'v1.2.0',
          categoryLabel: 'Anime & Asian Cinema',
          badges: ['CATALOG', 'STREAMS'],
          description:
              'Asian dramas, variety shows, and anime catalogs with Debrid support.',
          url: 'https://streamasia.elfhosted.com/manifest.json',
          sourceType: AddonSourceFilter.community,
          needsDebrid: true,
          resources: const ['catalog', 'stream'],
          types: const ['series', 'movie', 'anime'],
        ),
        FloxExtensionItem(
          id: 'debrid-search',
          name: 'Debrid Search',
          version: 'v0.1.9',
          categoryLabel: 'Debrid & Torrents',
          badges: ['CATALOG', 'STREAMS', 'DEBRID'],
          description:
              'Search and stream files stored in your Real-Debrid, AllDebrid, or TorBox cloud.',
          url: 'https://68d69db7dc40-debrid-search.baby-beamup.club/manifest.json',
          sourceType: AddonSourceFilter.community,
          needsDebrid: true,
          resources: const ['catalog', 'stream'],
          types: const ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'torbox-stremio',
          name: 'TorBox Stremio',
          version: 'v1.5.0',
          categoryLabel: 'Debrid & Torrents',
          badges: ['STREAMS', 'DEBRID'],
          description:
              'Official TorBox Stremio addon for cached torrents, Usenet, and web downloads.',
          url: 'https://stremio.torbox.app/manifest.json',
          sourceType: AddonSourceFilter.community,
          needsDebrid: true,
          resources: const ['catalog', 'stream'],
          types: const ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'usenet-streamer',
          name: 'UsenetStreamer | ElfHosted',
          version: 'v1.2.0',
          categoryLabel: 'Debrid & Torrents',
          badges: ['STREAMS', 'USENET'],
          description:
              'Direct NZB & Usenet streaming bridge for TorBox & Easynews.',
          url: 'https://usenetstreamer.elfhosted.com/manifest.json',
          sourceType: AddonSourceFilter.community,
          needsDebrid: true,
          resources: const ['stream'],
          types: const ['movie', 'series'],
        ),
      ];
}
