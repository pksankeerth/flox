import 'dart:convert';
import '../flox_services_rail.dart';
import '../iptv_ingestion.dart';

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
    String genreId = '',
    String originCountry = '',
    int page = 1,
  }) {
    final pid = providerId.trim().isEmpty ? 'generic' : providerId.trim();
    final reg = watchRegion.trim().toUpperCase();
    final type = mediaType.trim().toLowerCase();
    return '$pid|$reg|$type|g:$genreId|c:${originCountry.trim().toUpperCase()}|p:$page';
  }

  FloxOttCatalogPage? getCached({
    required String providerId,
    required String watchRegion,
    required String mediaType,
    String genreId = '',
    String originCountry = '',
    int page = 1,
  }) =>
      _cache[buildCacheKey(
        providerId: providerId,
        watchRegion: watchRegion,
        mediaType: mediaType,
        genreId: genreId,
        originCountry: originCountry,
        page: page,
      )];

  void putCached({
    required String providerId,
    required String watchRegion,
    required String mediaType,
    String genreId = '',
    String originCountry = '',
    int page = 1,
    required FloxOttCatalogPage pageData,
  }) {
    _cache[buildCacheKey(
      providerId: providerId,
      watchRegion: watchRegion,
      mediaType: mediaType,
      genreId: genreId,
      originCountry: originCountry,
      page: page,
    )] = pageData;
  }

  void clearCache() => _cache.clear();

  /// Builds TMDB `/3/discover/movie` or `/3/discover/tv` request strictly
  /// parameterized by [service.providerQueryForRegion(watchRegion)] and [watchRegion].
  static ({Uri uri, Map<String, String> headers}) buildDiscoverRequest({
    FloxStreamingServiceSpec? service,
    required String watchRegion,
    required bool isTv,
    required String apiKeyOrToken,
    int page = 1,
    bool includeAdult = false,
    String? genreId,
    String? originCountry,
    String? providerOverride,
  }) {
    final path = isTv ? '/3/discover/tv' : '/3/discover/movie';
    final normRegion = watchRegion.trim().toUpperCase();
    final qp = <String, String>{
      'language': 'en-US',
      'sort_by': 'popularity.desc',
      'include_adult': includeAdult ? 'true' : 'false',
      'page': '$page',
    };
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
    bool includeAdult = false,
    String? genreId,
  }) {
    final networks = service.networkQuery();
    if (networks.isEmpty) return null;
    final qp = <String, String>{
      'language': 'en-US',
      'sort_by': 'popularity.desc',
      'include_adult': includeAdult ? 'true' : 'false',
      'page': '$page',
      'with_networks': networks,
    };
    if (genreId != null && genreId.trim().isNotEmpty) {
      qp['with_genres'] = genreId.trim();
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
