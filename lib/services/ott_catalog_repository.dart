import 'dart:convert';
import '../flox_services_rail.dart';
import '../iptv_ingestion.dart';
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

  static String buildCacheKey({
    required String providerId,
    required String watchRegion,
    required String mediaType,
    String sortMode = 'newest',
    String genreId = '',
    String originCountry = '',
    int page = 1,
  }) {
    final pid = providerId.trim().isEmpty ? 'generic' : providerId.trim();
    final reg = watchRegion.trim().toUpperCase();
    final type = mediaType.trim().toLowerCase();
    return '$pid|$reg|$type|s:$sortMode|g:$genreId|c:${originCountry.trim().toUpperCase()}|p:$page';
  }

  FloxOttCatalogPage? getCached({
    required String providerId,
    required String watchRegion,
    required String mediaType,
    String sortMode = 'newest',
    String genreId = '',
    String originCountry = '',
    int page = 1,
  }) =>
      _cache[buildCacheKey(
        providerId: providerId,
        watchRegion: watchRegion,
        mediaType: mediaType,
        sortMode: sortMode,
        genreId: genreId,
        originCountry: originCountry,
        page: page,
      )];

  void putCached({
    required String providerId,
    required String watchRegion,
    required String mediaType,
    String sortMode = 'newest',
    String genreId = '',
    String originCountry = '',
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
  }) {
    final path = isTv ? '/3/discover/tv' : '/3/discover/movie';
    final normRegion = watchRegion.trim().toUpperCase();
    final effectiveAdult =
        includeAdult && ParentalControlService.instance.isAdultUnlocked;
    final qp = <String, String>{
      'language': 'en-US',
      'include_adult': effectiveAdult ? 'true' : 'false',
      'page': '$page',
    };
    applySortParams(qp, isTv: isTv, sortMode: sortMode);
    if (!ParentalControlService.instance.isAdultUnlocked) {
      qp['certification_country'] = 'US';
      qp['certification.lte'] = 'PG-13';
    }
    if (service != null) {
      final providers = (providerOverride != null && providerOverride.isNotEmpty)
          ? providerOverride
          : service.providerQueryForRegion(normRegion);
      if (providers.isNotEmpty) {
        qp['with_watch_providers'] = providers;
        qp['watch_region'] = normRegion;
      }
    }
    if (genreId != null && genreId.trim().isNotEmpty) {
      qp['with_genres'] = genreId.trim();
    }
    if (withoutGenres != null && withoutGenres.trim().isNotEmpty) {
      qp['without_genres'] = withoutGenres.trim();
    }
    final normOrigin = (originCountry ?? '').trim().toUpperCase();
    if (normOrigin.isNotEmpty && normOrigin != 'ALL') {
      qp['with_origin_country'] = normOrigin;
    }
    return FloxIptvIngestionService.buildTmdbRequest(
      path,
      queryParameters: qp,
      apiKeyOrToken: apiKeyOrToken,
    );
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
  }) {
    final networks = service.networkQuery();
    if (networks.isEmpty) return null;
    final effectiveAdult =
        includeAdult && ParentalControlService.instance.isAdultUnlocked;
    final qp = <String, String>{
      'language': 'en-US',
      'include_adult': effectiveAdult ? 'true' : 'false',
      'page': '$page',
      'with_networks': networks,
    };
    applySortParams(qp, isTv: true, sortMode: sortMode);
    if (!ParentalControlService.instance.isAdultUnlocked) {
      qp['certification_country'] = 'US';
      qp['certification.lte'] = 'PG-13';
    }
    if (genreId != null && genreId.trim().isNotEmpty) {
      qp['with_genres'] = genreId.trim();
    }
    if (withoutGenres != null && withoutGenres.trim().isNotEmpty) {
      qp['without_genres'] = withoutGenres.trim();
    }
    return FloxIptvIngestionService.buildTmdbRequest(
      '/3/discover/tv',
      queryParameters: qp,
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
}
