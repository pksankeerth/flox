import 'dart:async';
import 'dart:convert';
import '../flox_services_rail.dart';
import '../iptv_ingestion.dart';
import '../widgets/flox_poster_artwork.dart';
import 'parental_control_service.dart';

class FloxOttCatalogPage {
  final int statusCode;
  final List<Map<String, dynamic>> results;
  final int totalPages;
  final String effectiveRegion;

  const FloxOttCatalogPage({
    required this.statusCode,
    required this.results,
    required this.totalPages,
    required this.effectiveRegion,
  });
}

/// Isolated per-(providerId, watchRegion, mediaType) TMDB catalog query builder
/// and in-memory cache so distinct OTT tiles never share or overwrite each
/// other's feed.
class FloxOttCatalogRepository {
  FloxOttCatalogRepository._();
  static final FloxOttCatalogRepository instance = FloxOttCatalogRepository._();

  final Map<String, FloxOttCatalogPage> _cache = {};
  final Map<String, String> _posterFallbackCache = {};
  final Map<String, Future<String>> _posterInFlight = {};
  static const int _maxPosterCacheEntries = 400;

  static String buildCacheKey({
    required String providerId,
    required String watchRegion,
    required String mediaType,
    String sortMode = 'newest',
    String genreId = '',
    String originCountry = '',
    String extraFilterKey = '',
    int page = 1,
  }) {
    final pid = providerId.trim().isEmpty ? 'generic' : providerId.trim();
    final reg = watchRegion.trim().isEmpty
        ? 'US'
        : watchRegion.trim().toUpperCase();
    final type = mediaType.trim().toLowerCase();
    return '$pid|$reg|$type|s:$sortMode|g:$genreId|c:${originCountry.trim().toUpperCase()}|x:$extraFilterKey|p:$page';
  }

  FloxOttCatalogPage? getCached({
    required String providerId,
    required String watchRegion,
    required String mediaType,
    String sortMode = 'newest',
    String genreId = '',
    String originCountry = '',
    String extraFilterKey = '',
    int page = 1,
  }) =>
      _cache[buildCacheKey(
        providerId: providerId,
        watchRegion: watchRegion,
        mediaType: mediaType,
        sortMode: sortMode,
        genreId: genreId,
        originCountry: originCountry,
        extraFilterKey: extraFilterKey,
        page: page,
      )];

  void putCached({
    required String providerId,
    required String watchRegion,
    required String mediaType,
    String sortMode = 'newest',
    String genreId = '',
    String originCountry = '',
    String extraFilterKey = '',
    int page = 1,
    required FloxOttCatalogPage pageData,
  }) {
    _cache[buildCacheKey(
      providerId: providerId,
      watchRegion: watchRegion,
      mediaType: mediaType,
      sortMode: sortMode,
      genreId: genreId,
      originCountry: originCountry,
      extraFilterKey: extraFilterKey,
      page: page,
    )] = pageData;
  }

  void clearCache() => _cache.clear();

  static String todayIsoDate() {
    final now = DateTime.now();
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static void applySortParams(
    Map<String, String> qp, {
    required bool isTv,
    required String sortMode,
    bool allowZeroVotes = false,
  }) {
    switch (sortMode) {
      case 'popular':
        qp['sort_by'] = 'popularity.desc';
        break;
      case 'top_rated':
        qp['sort_by'] = 'vote_average.desc';
        qp['vote_count.gte'] = '50';
        break;
      case 'newest':
      default:
        final today = todayIsoDate();
        if (isTv) {
          qp['sort_by'] = 'first_air_date.desc';
          qp['first_air_date.lte'] = today;
        } else {
          qp['sort_by'] = 'primary_release_date.desc';
          qp['primary_release_date.lte'] = today;
        }
        if (!allowZeroVotes) {
          qp['vote_count.gte'] = '1';
        }
        break;
    }
  }

  /// Builds TMDB `/3/discover/movie` or `/3/discover/tv` request strictly
  /// parameterized by [service.providerQueryForRegion(watchRegion)] and [watchRegion].
  static ({Uri uri, Map<String, String> headers}) buildDiscoverRequest({
    FloxStreamingServiceSpec? service,
    required String watchRegion,
    required bool isTv,
    required String apiKeyOrToken,
    int page = 1,
    String sortMode = 'newest',
    bool includeAdult = false,
    String? genreId,
    String? withoutGenres,
    String? originCountry,
    String? providerOverride,
    String? withWatchMonetizationTypes,
    String? withCompanies,
    String? withNetworks,
    double? minVoteAverage,
    bool unratedOnly = false,
    int? exactYear,
    String? releaseGte,
    String? releaseLte,
    bool useAirDateForTv = false,
    String? maturityCode,
    String? originalLanguage,
    bool allowZeroVotes = false,
  }) {
    final path = isTv ? '/3/discover/tv' : '/3/discover/movie';
    final rawRegion = watchRegion.trim().toUpperCase();
    final normRegion = rawRegion.isEmpty ? 'US' : rawRegion;
    final effectiveAdult =
        includeAdult && ParentalControlService.instance.isAdultUnlocked;
    final qp = <String, String>{
      'language': 'en-US',
      'include_image_language': 'en,te,hi,ta,ml,kn,bn,mr,null',
      'include_adult': effectiveAdult ? 'true' : 'false',
      'page': '$page',
    };
    applySortParams(
      qp,
      isTv: isTv,
      sortMode: sortMode,
      allowZeroVotes: allowZeroVotes,
    );
    if (service != null) {
      final providers = (providerOverride != null && providerOverride.isNotEmpty)
          ? providerOverride
          : service.providerQueryForRegion(normRegion);
      if (providers.isNotEmpty) {
        qp['with_watch_providers'] = providers;
        qp['watch_region'] = normRegion;
        if (withWatchMonetizationTypes != null &&
            withWatchMonetizationTypes.isNotEmpty) {
          qp['with_watch_monetization_types'] = withWatchMonetizationTypes;
        }
      }
    }
    if (genreId != null && genreId.trim().isNotEmpty) {
      qp['with_genres'] = genreId.trim();
    }
    if (withoutGenres != null && withoutGenres.trim().isNotEmpty) {
      qp['without_genres'] = withoutGenres.trim();
    }
    if (withCompanies != null && withCompanies.trim().isNotEmpty) {
      qp['with_companies'] = withCompanies.trim();
    }
    if (withNetworks != null && withNetworks.trim().isNotEmpty) {
      qp['with_networks'] = withNetworks.trim();
    }
    final normOrigin = (originCountry ?? '').trim().toUpperCase();
    if (normOrigin.isNotEmpty && normOrigin != 'ALL') {
      qp['with_origin_country'] = normOrigin;
    }
    final normLang = (originalLanguage ?? '').trim().toLowerCase();
    if (normLang.isNotEmpty && normLang != 'all') {
      qp['with_original_language'] = normLang;
    }
    if (unratedOnly) {
      qp.remove('vote_count.gte');
      qp.remove('vote_average.gte');
      qp['vote_count.lte'] = '0';
      qp['vote_average.lte'] = '0';
    } else if (minVoteAverage != null && minVoteAverage > 0) {
      qp['vote_average.gte'] = minVoteAverage.toStringAsFixed(1);
      qp['vote_count.gte'] = '10';
    }
    if (exactYear != null) {
      if (isTv) {
        qp['first_air_date_year'] = '$exactYear';
      } else {
        qp['primary_release_year'] = '$exactYear';
      }
    } else {
      final gteKey = isTv
          ? (useAirDateForTv ? 'air_date.gte' : 'first_air_date.gte')
          : 'primary_release_date.gte';
      final lteKey = isTv
          ? (useAirDateForTv ? 'air_date.lte' : 'first_air_date.lte')
          : 'primary_release_date.lte';
      if (releaseGte != null && releaseGte.isNotEmpty) {
        qp[gteKey] = releaseGte;
      }
      if (releaseLte != null && releaseLte.isNotEmpty) {
        qp[lteKey] = releaseLte;
      }
    }
    _applyMaturityCertificationParams(
      qp,
      isTv: isTv,
      maturityCode: maturityCode,
    );
    final enforcedQp = ParentalControlService.instance.enforceTmdbDiscoverParams(
      qp,
      isDiscoverEndpoint: true,
      isTv: isTv,
    );
    return FloxIptvIngestionService.buildTmdbRequest(
      path,
      queryParameters: enforcedQp,
      apiKeyOrToken: apiKeyOrToken,
    );
  }

  static void _applyMaturityCertificationParams(
    Map<String, String> qp, {
    required bool isTv,
    String? maturityCode,
  }) {
    final norm = (maturityCode ?? '').trim().toUpperCase();
    if (norm.isEmpty || norm == 'UNRESTRICTED' || norm == 'NONE') return;
    if (norm == 'NR') {
      if (!isTv) {
        qp['certification_country'] = 'US';
        qp['certification'] = 'NR';
      }
      return;
    }
    final cert = switch (norm) {
      'G' => isTv ? 'TV-G' : 'G',
      'TV-Y7' => isTv ? 'TV-Y7' : 'G',
      'PG' => isTv ? 'TV-PG' : 'PG',
      'PG-13' => isTv ? 'TV-14' : 'PG-13',
      'UA16+' => isTv ? 'TV-14' : 'PG-13',
      'R' => isTv ? 'TV-MA' : 'R',
      'NC-17' => isTv ? 'TV-MA' : 'NC-17',
      _ => '',
    };
    if (cert.isNotEmpty) {
      qp['certification_country'] = 'US';
      qp['certification.lte'] = cert;
    }
  }

  /// Builds TMDB `/3/discover/tv` request filtered by `with_networks` for
  /// network-exclusive originals when `with_watch_providers` results are sparse.
  static ({Uri uri, Map<String, String> headers})? buildNetworkFallbackRequest({
    required FloxStreamingServiceSpec service,
    required String apiKeyOrToken,
    int page = 1,
    String sortMode = 'newest',
    bool includeAdult = false,
    String? genreId,
    String? withoutGenres,
    int? exactYear,
    String? releaseGte,
    String? releaseLte,
    bool useAirDateForTv = false,
    String? maturityCode,
  }) {
    final networks = service.networkQuery();
    if (networks.isEmpty) return null;
    final effectiveAdult =
        includeAdult && ParentalControlService.instance.isAdultUnlocked;
    final qp = <String, String>{
      'language': 'en-US',
      'include_image_language': 'en,te,hi,ta,ml,kn,bn,mr,null',
      'include_adult': effectiveAdult ? 'true' : 'false',
      'page': '$page',
      'with_networks': networks,
    };
    applySortParams(qp, isTv: true, sortMode: sortMode);
    if (genreId != null && genreId.trim().isNotEmpty) {
      qp['with_genres'] = genreId.trim();
    }
    if (withoutGenres != null && withoutGenres.trim().isNotEmpty) {
      qp['without_genres'] = withoutGenres.trim();
    }
    if (exactYear != null) {
      qp['first_air_date_year'] = '$exactYear';
    } else {
      final gteKey = useAirDateForTv ? 'air_date.gte' : 'first_air_date.gte';
      final lteKey = useAirDateForTv ? 'air_date.lte' : 'first_air_date.lte';
      if (releaseGte != null && releaseGte.isNotEmpty) {
        qp[gteKey] = releaseGte;
      }
      if (releaseLte != null && releaseLte.isNotEmpty) {
        qp[lteKey] = releaseLte;
      }
    }
    _applyMaturityCertificationParams(
      qp,
      isTv: true,
      maturityCode: maturityCode,
    );
    final enforcedQp = ParentalControlService.instance.enforceTmdbDiscoverParams(
      qp,
      isDiscoverEndpoint: true,
      isTv: true,
    );
    return FloxIptvIngestionService.buildTmdbRequest(
      '/3/discover/tv',
      queryParameters: enforcedQp,
      apiKeyOrToken: apiKeyOrToken,
    );
  }

  static List<Map<String, dynamic>> parseResultsList(List<int> bodyBytes) {
    final decoded = jsonDecode(utf8.decode(bodyBytes, allowMalformed: true));
    final list =
        (decoded is Map ? decoded['results'] as List? : null) ?? const [];
    return [
      for (final raw in list)
        if (raw is Map) Map<String, dynamic>.from(raw),
    ];
  }

  /// Resolves a missing/failed regional OTT poster URL using:
  /// 1. TMDB `/{movie|tv}/{id}/images?include_image_language=en,te,hi,ta,ml,kn,bn,mr,null`
  /// 2. TMDB `backdrop_path` (`w780`)
  /// 3. Normalized title+year `/3/search/{movie|tv}` re-match
  /// 4. Cinemeta metadata when an `imdbId` (`tt...`) is present
  /// Cached in memory (bounded to [_maxPosterCacheEntries]) including negative hits.
  Future<String> resolveFallbackPosterUrl({
    required String tmdbId,
    required String mediaType,
    required String title,
    String year = '',
    String imdbId = '',
    required String apiKeyOrToken,
  }) {
    final cleanId = tmdbId.trim();
    final isTv = mediaType.toLowerCase() == 'series' ||
        mediaType.toLowerCase() == 'tv';
    final cacheKey = '$cleanId|${isTv ? 'tv' : 'movie'}|${title.trim().toLowerCase()}|$year';
    final cached = _posterFallbackCache[cacheKey];
    if (cached != null) return Future<String>.value(cached);
    final pending = _posterInFlight[cacheKey];
    if (pending != null) return pending;

    final future = _resolveFallbackPosterImpl(
      cleanId: cleanId,
      isTv: isTv,
      title: title,
      year: year,
      imdbId: imdbId,
      apiKeyOrToken: apiKeyOrToken,
      cacheKey: cacheKey,
    );
    _posterInFlight[cacheKey] = future;
    future.whenComplete(() => _posterInFlight.remove(cacheKey));
    return future;
  }

  void _storePosterCache(String key, String value) {
    if (_posterFallbackCache.length >= _maxPosterCacheEntries) {
      _posterFallbackCache.remove(_posterFallbackCache.keys.first);
    }
    _posterFallbackCache[key] = value;
  }

  Future<String> _resolveFallbackPosterImpl({
    required String cleanId,
    required bool isTv,
    required String title,
    required String year,
    required String imdbId,
    required String apiKeyOrToken,
    required String cacheKey,
  }) async {
    final client = FloxIptvIngestionService.createClient(
      connectionTimeout: const Duration(seconds: 6),
    );
    try {
      final numericId = int.tryParse(cleanId);
      if (numericId != null &&
          numericId > 0 &&
          apiKeyOrToken.trim().isNotEmpty) {
        final kind = isTv ? 'tv' : 'movie';
        final req = FloxIptvIngestionService.buildTmdbRequest(
          '/3/$kind/$numericId/images',
          queryParameters: const {
            'include_image_language': 'en,te,hi,ta,ml,kn,bn,mr,null',
          },
          apiKeyOrToken: apiKeyOrToken,
        );
        final res = await client
            .get(req.uri, headers: req.headers)
            .timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
          if (decoded is Map) {
            final posters = decoded['posters'] as List? ?? const [];
            for (final p in posters) {
              if (p is Map) {
                final fp = (p['file_path'] ?? '').toString().trim();
                if (fp.isNotEmpty) {
                  final url = FloxPosterArtwork.normalizeImageUrl(fp);
                  _storePosterCache(cacheKey, url);
                  return url;
                }
              }
            }
            final backdrops = decoded['backdrops'] as List? ?? const [];
            for (final b in backdrops) {
              if (b is Map) {
                final fp = (b['file_path'] ?? '').toString().trim();
                if (fp.isNotEmpty) {
                  final url = FloxPosterArtwork.normalizeImageUrl(fp, isBackdrop: true);
                  _storePosterCache(cacheKey, url);
                  return url;
                }
              }
            }
          }
        }
      }

      // Search fallback by normalized title + year
      final cleanTitle = title.trim();
      if (cleanTitle.isNotEmpty && apiKeyOrToken.trim().isNotEmpty) {
        final kind = isTv ? 'tv' : 'movie';
        final qp = <String, String>{
          'query': cleanTitle,
          'include_adult': 'false',
          if (year.trim().length == 4)
            (isTv ? 'first_air_date_year' : 'year'): year.trim(),
        };
        final req = FloxIptvIngestionService.buildTmdbRequest(
          '/3/search/$kind',
          queryParameters: qp,
          apiKeyOrToken: apiKeyOrToken,
        );
        final res = await client
            .get(req.uri, headers: req.headers)
            .timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final results = parseResultsList(res.bodyBytes);
          for (final r in results) {
            final pp = (r['poster_path'] ?? '').toString().trim();
            if (pp.isNotEmpty) {
              final url = FloxPosterArtwork.normalizeImageUrl(pp);
              _storePosterCache(cacheKey, url);
              return url;
            }
            final bp = (r['backdrop_path'] ?? '').toString().trim();
            if (bp.isNotEmpty) {
              final url = FloxPosterArtwork.normalizeImageUrl(bp, isBackdrop: true);
              _storePosterCache(cacheKey, url);
              return url;
            }
          }
        }
      }

      // Cinemeta fallback when IMDb ID is present
      final cleanImdb = imdbId.trim();
      if (cleanImdb.startsWith('tt')) {
        final metaType = isTv ? 'series' : 'movie';
        final uri = Uri.parse(
          'https://v3-cinemeta.strem.io/meta/$metaType/${Uri.encodeComponent(cleanImdb)}.json',
        );
        final res = await client.get(uri).timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
          final meta = decoded is Map ? decoded['meta'] : null;
          if (meta is Map) {
            final poster = (meta['poster'] ?? meta['background'] ?? '').toString().trim();
            if (poster.isNotEmpty) {
              final url = FloxPosterArtwork.normalizeImageUrl(poster);
              _storePosterCache(cacheKey, url);
              return url;
            }
          }
        }
      }
    } catch (_) {
      // Negative cache below prevents repeated failing lookups on scroll.
    } finally {
      client.close();
    }
    _storePosterCache(cacheKey, '');
    return '';
  }
}
