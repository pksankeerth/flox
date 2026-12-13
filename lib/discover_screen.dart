import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'addons_screen.dart';
import 'details_screen.dart';
import 'flox_services_rail.dart';
import 'flox_typography.dart';
import 'iptv_ingestion.dart';
import 'playback_provider_service.dart';
import 'profile_storage.dart';
import 'services/watchlist_repository.dart';
import 'settings_screen.dart';
import 'tv_focus.dart';
import 'widgets/flox_poster_action_menu.dart';

class _DiscoverGenreOption {
  final String id;
  final String label;
  final int movieGenreId;
  final int tvGenreId;

  const _DiscoverGenreOption({
    required this.id,
    required this.label,
    required this.movieGenreId,
    required this.tvGenreId,
  });

  FloxGenrePreset toPreset() => FloxGenrePreset(
        id: id,
        name: label,
        tmdbMovieGenreId: movieGenreId,
        tmdbTvGenreId: tvGenreId,
        icon: Icons.local_movies_rounded,
        accentColor: const Color(0xFF00E5FF),
      );
}

class _DiscoverCountryOption {
  final String code; // 'All', 'IN', 'US', ...
  final String label;
  final List<String> languageHints;

  const _DiscoverCountryOption({
    required this.code,
    required this.label,
    this.languageHints = const [],
  });
}

class _DiscoverTitleCardItem {
  final String id;
  final String mediaType; // 'movie' or 'series'
  final String title;
  final String rating;
  final String meta;
  final String synopsis;
  final String posterUrl;
  final String backdropUrl;
  final String originCountry;
  final String language;
  final List<String> genres;

  const _DiscoverTitleCardItem({
    required this.id,
    required this.mediaType,
    required this.title,
    required this.rating,
    required this.meta,
    required this.synopsis,
    required this.posterUrl,
    required this.backdropUrl,
    this.originCountry = '',
    this.language = '',
    this.genres = const [],
  });
}

class _DiscoverServiceRowModel {
  final String key;
  final String title;
  final Color accentColor;
  final String? logoUrl;
  final FloxStreamingServiceSpec? tmdbService;
  final String? stremioAddonName;
  final String? stremioManifestUrl;
  final String? stremioCatalogType;
  final String? stremioCatalogId;
  final bool stremioSupportsGenre;
  final List<String> stremioDeclaredGenres;
  final bool isLoading;
  final List<_DiscoverTitleCardItem> items;

  const _DiscoverServiceRowModel({
    required this.key,
    required this.title,
    required this.accentColor,
    this.logoUrl,
    this.tmdbService,
    this.stremioAddonName,
    this.stremioManifestUrl,
    this.stremioCatalogType,
    this.stremioCatalogId,
    this.stremioSupportsGenre = false,
    this.stremioDeclaredGenres = const [],
    this.isLoading = false,
    this.items = const [],
  });

  _DiscoverServiceRowModel copyWith({
    String? logoUrl,
    bool? isLoading,
    List<_DiscoverTitleCardItem>? items,
  }) {
    return _DiscoverServiceRowModel(
      key: key,
      title: title,
      accentColor: accentColor,
      logoUrl: logoUrl ?? this.logoUrl,
      tmdbService: tmdbService,
      stremioAddonName: stremioAddonName,
      stremioManifestUrl: stremioManifestUrl,
      stremioCatalogType: stremioCatalogType,
      stremioCatalogId: stremioCatalogId,
      stremioSupportsGenre: stremioSupportsGenre,
      stremioDeclaredGenres: stremioDeclaredGenres,
      isLoading: isLoading ?? this.isLoading,
      items: items ?? this.items,
    );
  }
}

class _StremioCatalogDef {
  final String addonName;
  final String manifestUrl;
  final String type;
  final String id;
  final String name;
  final bool supportsGenre;
  final List<String> declaredGenres;

  const _StremioCatalogDef({
    required this.addonName,
    required this.manifestUrl,
    required this.type,
    required this.id,
    required this.name,
    required this.supportsGenre,
    required this.declaredGenres,
  });
}

class FloxDiscoverScreen extends StatefulWidget {
  const FloxDiscoverScreen({super.key});

  @override
  State<FloxDiscoverScreen> createState() => _FloxDiscoverScreenState();
}

class _FloxDiscoverScreenState extends State<FloxDiscoverScreen> {
  static const Color _bg = Color(0xFF090B10);
  static const Color _accentCyan = Color(0xFF00E5FF);

  static const List<_DiscoverGenreOption> _genreOptions = [
    _DiscoverGenreOption(id: 'all', label: 'All', movieGenreId: 0, tvGenreId: 0),
    _DiscoverGenreOption(
        id: 'action', label: 'Action', movieGenreId: 28, tvGenreId: 10759),
    _DiscoverGenreOption(
        id: 'scifi', label: 'Sci-Fi', movieGenreId: 878, tvGenreId: 10765),
    _DiscoverGenreOption(
        id: 'drama', label: 'Drama', movieGenreId: 18, tvGenreId: 18),
    _DiscoverGenreOption(
        id: 'comedy', label: 'Comedy', movieGenreId: 35, tvGenreId: 35),
    _DiscoverGenreOption(
        id: 'thriller', label: 'Thriller', movieGenreId: 53, tvGenreId: 9648),
    _DiscoverGenreOption(
        id: 'romance', label: 'Romance', movieGenreId: 10749, tvGenreId: 10749),
    _DiscoverGenreOption(
        id: 'horror', label: 'Horror', movieGenreId: 27, tvGenreId: 9648),
    _DiscoverGenreOption(
        id: 'war', label: 'War', movieGenreId: 10752, tvGenreId: 10768),
    _DiscoverGenreOption(
        id: 'adventure', label: 'Adventure', movieGenreId: 12, tvGenreId: 10759),
    _DiscoverGenreOption(
        id: 'animation', label: 'Animation', movieGenreId: 16, tvGenreId: 16),
    _DiscoverGenreOption(
        id: 'crime', label: 'Crime', movieGenreId: 80, tvGenreId: 80),
    _DiscoverGenreOption(
        id: 'documentary',
        label: 'Documentary',
        movieGenreId: 99,
        tvGenreId: 99),
  ];

  static const List<_DiscoverCountryOption> _countryOptions = [
    _DiscoverCountryOption(code: 'All', label: 'All'),
    _DiscoverCountryOption(
      code: 'IN',
      label: 'IN (India)',
      languageHints: ['hi', 'ta', 'te', 'ml', 'kn', 'bn', 'mr', 'pa', 'india'],
    ),
    _DiscoverCountryOption(
      code: 'US',
      label: 'US (USA)',
      languageHints: ['en', 'usa', 'united states'],
    ),
    _DiscoverCountryOption(
      code: 'KR',
      label: 'KR (Korea)',
      languageHints: ['ko', 'korea', 'korean'],
    ),
    _DiscoverCountryOption(
      code: 'JP',
      label: 'JP (Japan)',
      languageHints: ['ja', 'japan', 'japanese'],
    ),
    _DiscoverCountryOption(
      code: 'GB',
      label: 'GB (UK)',
      languageHints: ['uk', 'britain', 'united kingdom'],
    ),
    _DiscoverCountryOption(
      code: 'FR',
      label: 'FR (France)',
      languageHints: ['fr', 'france', 'french'],
    ),
    _DiscoverCountryOption(
      code: 'DE',
      label: 'DE (Germany)',
      languageHints: ['de', 'germany', 'german'],
    ),
    _DiscoverCountryOption(
      code: 'ES',
      label: 'ES (Spain)',
      languageHints: ['es', 'spain', 'spanish'],
    ),
    _DiscoverCountryOption(
      code: 'TR',
      label: 'TR (Turkey)',
      languageHints: ['tr', 'turkey', 'turkish'],
    ),
    _DiscoverCountryOption(
      code: 'TH',
      label: 'TH (Thailand)',
      languageHints: ['th', 'thailand', 'thai'],
    ),
  ];

  static const List<String> _coreGlobalServiceIds = [
    'netflix',
    'prime_video',
    'apple_tv_plus',
    'disney_plus',
    'max',
    'hulu',
    'paramount_plus',
  ];

  static const List<String> _indianServiceIds = [
    'jiohotstar',
    'zee5',
    'sonyliv',
    'aha',
    'sun_nxt',
    'amazon_mx_player',
  ];

  // Dynamic cache of Indian OTT provider IDs & logos resolved from TMDB /3/watch/providers/movie?watch_region=IN
  static final Map<String, ({List<int> ids, String logoUrl})>
      _dynamicIndianProviders = {};
  static bool _indianProvidersResolved = false;

  FloxProfile? _activeProfile;
  _DiscoverGenreOption _selectedGenre = _genreOptions.first;
  _DiscoverCountryOption _selectedCountry = _countryOptions.first;
  bool _isTvMode = false;

  Timer? _debounceTimer;
  int _requestSeq = 0;
  bool _isRefreshingAll = false;
  List<_DiscoverServiceRowModel> _rows = const [];
  List<_StremioCatalogDef> _stremioCatalogs = const [];

  final FocusNode _firstGenreNode =
      FocusNode(debugLabel: 'discover_first_genre');
  final ScrollController _mainScrollCtrl = ScrollController();

  bool get _hasActiveFilters =>
      _selectedGenre.id != 'all' || _selectedCountry.code != 'All';

  bool get _includeIndianOtt =>
      _selectedCountry.code == 'IN' ||
      FloxSettingsStore.watchRegion.trim().toUpperCase() == 'IN';

  @override
  void initState() {
    super.initState();
    FloxTvBackCoordinator.register(_handleDiscoverBack);
    unawaited(FloxWatchProviderCatalog.ensureProviderLogosLoaded());
    _bootstrap();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _firstGenreNode.canRequestFocus) {
        _firstGenreNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    FloxTvBackCoordinator.unregister(_handleDiscoverBack);
    _debounceTimer?.cancel();
    _firstGenreNode.dispose();
    _mainScrollCtrl.dispose();
    super.dispose();
  }

  bool _handleDiscoverBack() {
    if (!mounted) return false;
    if (_mainScrollCtrl.hasClients && _mainScrollCtrl.offset > 24) {
      _mainScrollCtrl.animateTo(
        0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
      );
      if (_firstGenreNode.canRequestFocus) {
        _firstGenreNode.requestFocus();
      }
      return true;
    }
    if (_hasActiveFilters) {
      _resetFilters();
      return true;
    }
    return false;
  }

  Future<void> _bootstrap() async {
    final profile = await FloxProfileStorage.getActiveProfile();
    if (!mounted) return;
    setState(() => _activeProfile = profile);
    await _discoverStremioCatalogAddons();
    await _refreshAllRowsImmediate();
  }

  void _scheduleRefresh() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 250), () {
      if (mounted) {
        unawaited(_refreshAllRowsImmediate());
      }
    });
  }

  void _selectGenre(_DiscoverGenreOption genre) {
    if (_selectedGenre.id == genre.id) return;
    setState(() => _selectedGenre = genre);
    _scheduleRefresh();
  }

  void _selectCountry(_DiscoverCountryOption country) {
    if (_selectedCountry.code == country.code) return;
    setState(() => _selectedCountry = country);
    _scheduleRefresh();
  }

  void _toggleMediaMode(bool isTv) {
    if (_isTvMode == isTv) return;
    setState(() => _isTvMode = isTv);
    _scheduleRefresh();
  }

  void _resetFilters() {
    setState(() {
      _selectedGenre = _genreOptions.first;
      _selectedCountry = _countryOptions.first;
    });
    _scheduleRefresh();
  }

  Future<void> _ensureIndianProvidersResolved(String apiKey) async {
    if (_indianProvidersResolved || apiKey.isEmpty) return;
    _indianProvidersResolved = true;
    try {
      final req = FloxIptvIngestionService.buildTmdbRequest(
        '/3/watch/providers/movie',
        queryParameters: const {'language': 'en-US', 'watch_region': 'IN'},
        apiKeyOrToken: apiKey,
      );
      final res = await FloxIptvIngestionService.resilientGet(
        req.uri.toString(),
        extraHeaders: req.headers,
        timeout: const Duration(seconds: 8),
      );
      if (res.statusCode != 200) return;
      final decoded =
          jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      final results =
          (decoded is Map ? decoded['results'] as List? : null) ?? const [];

      void register(String serviceId, int pid, String logoPath) {
        final existing = _dynamicIndianProviders[serviceId];
        final ids = existing != null ? List<int>.from(existing.ids) : <int>[];
        if (!ids.contains(pid)) ids.add(pid);
        final fullLogo = logoPath.isNotEmpty
            ? 'https://image.tmdb.org/t/p/w185$logoPath'
            : (existing?.logoUrl ?? '');
        _dynamicIndianProviders[serviceId] = (ids: ids, logoUrl: fullLogo);
      }

      for (final raw in results) {
        if (raw is! Map) continue;
        final pid = (raw['provider_id'] as num?)?.toInt();
        final name = (raw['provider_name'] ?? '').toString().trim().toLowerCase();
        final logoPath = (raw['logo_path'] ?? '').toString().trim();
        if (pid == null || name.isEmpty) continue;

        if (name.contains('hotstar') || name.contains('jiohotstar')) {
          register('jiohotstar', pid, logoPath);
        } else if (name.contains('zee5')) {
          register('zee5', pid, logoPath);
        } else if (name.contains('sonyliv') || name.contains('sony liv')) {
          register('sonyliv', pid, logoPath);
        } else if (name == 'aha' || name.startsWith('aha ')) {
          register('aha', pid, logoPath);
        } else if (name.contains('sun nxt') || name.contains('sunnxt')) {
          register('sun_nxt', pid, logoPath);
        } else if (name.contains('mx player')) {
          register('amazon_mx_player', pid, logoPath);
        }
      }
    } catch (_) {}
  }

  Future<void> _discoverStremioCatalogAddons() async {
    final installed = AddonsRegistry.sharedStremioAddons
        .where((a) => a.isInstalled && a.isEnabled && a.url.trim().isNotEmpty);

    final seenUrls = <String>{};
    final catalogDefs = <_StremioCatalogDef>[];

    await Future.wait(installed.map((addon) async {
      final manifestUrl = FloxExtensionItem.normalizeAddonUrl(addon.url);
      if (manifestUrl.isEmpty || !seenUrls.add(manifestUrl)) return;
      try {
        final res = await FloxIptvIngestionService.resilientGet(
          manifestUrl,
          timeout: const Duration(seconds: 7),
        );
        if (res.statusCode != 200) return;
        final decoded =
            jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
        if (decoded is! Map) return;
        final catalogs = decoded['catalogs'];
        if (catalogs is! List) return;
        final addonName = (decoded['name'] ?? addon.name).toString().trim();

        int addedForAddon = 0;
        for (final c in catalogs) {
          if (c is! Map || addedForAddon >= 2) break;
          final type = (c['type'] ?? '').toString().trim().toLowerCase();
          final id = (c['id'] ?? '').toString().trim();
          final name = (c['name'] ?? id).toString().trim();
          if (id.isEmpty || (type != 'movie' && type != 'series')) continue;

          bool supportsGenre = false;
          final declaredGenres = <String>[];
          final extra = c['extra'];
          if (extra is List) {
            for (final ex in extra) {
              if (ex is Map &&
                  (ex['name'] ?? '').toString().toLowerCase() == 'genre') {
                supportsGenre = true;
                final opts = ex['options'];
                if (opts is List) {
                  for (final o in opts) {
                    declaredGenres.add(o.toString().trim());
                  }
                }
              }
            }
          }
          if (c['genres'] is List) {
            supportsGenre = true;
            for (final g in (c['genres'] as List)) {
              declaredGenres.add(g.toString().trim());
            }
          }

          catalogDefs.add(_StremioCatalogDef(
            addonName: addonName,
            manifestUrl: manifestUrl,
            type: type,
            id: id,
            name: name,
            supportsGenre: supportsGenre,
            declaredGenres: declaredGenres,
          ));
          addedForAddon++;
        }
      } catch (_) {}
    }));

    if (mounted) {
      _stremioCatalogs = catalogDefs;
    }
  }

  List<FloxStreamingServiceSpec> _activeTmdbServices() {
    final byId = {for (final s in FloxWatchProviderCatalog.services) s.id: s};
    final out = <FloxStreamingServiceSpec>[];

    if (_includeIndianOtt) {
      for (final id in _indianServiceIds) {
        final base = byId[id];
        if (base == null) continue;
        final dyn = _dynamicIndianProviders[id];
        if (dyn != null && dyn.ids.isNotEmpty) {
          out.add(FloxStreamingServiceSpec(
            id: base.id,
            name: base.name,
            shortCode: base.shortCode,
            accentColor: base.accentColor,
            defaultRegion: 'IN',
            supportedRegions: const ['IN'],
            defaultProviderIds: dyn.ids,
          ));
        } else {
          out.add(base);
        }
      }
    }

    for (final id in _coreGlobalServiceIds) {
      final svc = byId[id];
      if (svc != null && !out.any((e) => e.id == svc.id)) {
        out.add(svc);
      }
    }
    return out;
  }

  Future<void> _refreshAllRowsImmediate() async {
    final seq = ++_requestSeq;
    final apiKey = FloxSettingsStore.tmdbApiKey.trim();

    if (_includeIndianOtt && apiKey.isNotEmpty) {
      await _ensureIndianProvidersResolved(apiKey);
      if (!mounted || seq != _requestSeq) return;
    }

    final logoMap = FloxWatchProviderCatalog.logoUrlsNotifier.value;
    final tmdbServices = _activeTmdbServices();
    final targetMediaType = _isTvMode ? 'series' : 'movie';

    final seedRows = <_DiscoverServiceRowModel>[
      for (final svc in tmdbServices)
        _DiscoverServiceRowModel(
          key: 'tmdb_${svc.id}',
          title: svc.name,
          accentColor: svc.accentColor,
          logoUrl: _dynamicIndianProviders[svc.id]?.logoUrl.isNotEmpty == true
              ? _dynamicIndianProviders[svc.id]!.logoUrl
              : FloxWatchProviderCatalog.logoUrlForService(svc, logoMap),
          tmdbService: svc,
          isLoading: true,
        ),
      for (final cat in _stremioCatalogs
          .where((c) => c.type == targetMediaType)
          .take(6))
        _DiscoverServiceRowModel(
          key: 'stremio_${cat.addonName}_${cat.type}_${cat.id}',
          title: '${cat.addonName} • ${cat.name}',
          accentColor: _accentCyan,
          stremioAddonName: cat.addonName,
          stremioManifestUrl: cat.manifestUrl,
          stremioCatalogType: cat.type,
          stremioCatalogId: cat.id,
          stremioSupportsGenre: cat.supportsGenre,
          stremioDeclaredGenres: cat.declaredGenres,
          isLoading: true,
        ),
    ];

    setState(() {
      _isRefreshingAll = true;
      _rows = seedRows;
    });

    final genre = _selectedGenre;
    final country = _selectedCountry;
    final allowAdult = _activeProfile?.canAccessAdultGenres ?? false;

    await Future.wait(seedRows.map((row) async {
      List<_DiscoverTitleCardItem> fetched = const [];
      if (row.tmdbService != null) {
        fetched = await _fetchTmdbServiceRow(
          service: row.tmdbService!,
          apiKey: apiKey,
          genre: genre,
          country: country,
          isTv: _isTvMode,
          allowAdult: allowAdult,
        );
      } else if (row.stremioManifestUrl != null) {
        fetched = await _fetchStremioCatalogRow(
          row: row,
          genre: genre,
          country: country,
        );
      }

      if (!mounted || seq != _requestSeq) return;
      setState(() {
        final idx = _rows.indexWhere((r) => r.key == row.key);
        if (idx >= 0) {
          _rows = List<_DiscoverServiceRowModel>.from(_rows)
            ..[idx] = _rows[idx].copyWith(isLoading: false, items: fetched);
        }
      });
    }));

    if (!mounted || seq != _requestSeq) return;
    setState(() => _isRefreshingAll = false);
  }

  Future<List<_DiscoverTitleCardItem>> _fetchTmdbServiceRow({
    required FloxStreamingServiceSpec service,
    required String apiKey,
    required _DiscoverGenreOption genre,
    required _DiscoverCountryOption country,
    required bool isTv,
    required bool allowAdult,
  }) async {
    if (apiKey.isEmpty) return const [];

    final path = isTv ? '/3/discover/tv' : '/3/discover/movie';
    final int genreId = genre.id == 'all'
        ? 0
        : (isTv ? genre.tvGenreId : genre.movieGenreId);

    Future<List<_DiscoverTitleCardItem>> runQuery({
      required String watchRegion,
      required String providerQuery,
    }) async {
      final qp = <String, String>{
        'language': 'en-US',
        'sort_by': 'popularity.desc',
        'include_adult': allowAdult ? 'true' : 'false',
        'page': '1',
        'with_watch_providers': providerQuery,
        'watch_region': watchRegion,
        if (genreId > 0) 'with_genres': '$genreId',
        if (country.code != 'All') 'with_origin_country': country.code,
      };
      final req = FloxIptvIngestionService.buildTmdbRequest(
        path,
        queryParameters: qp,
        apiKeyOrToken: apiKey,
      );
      final res = await FloxIptvIngestionService.resilientGet(
        req.uri.toString(),
        extraHeaders: req.headers,
        timeout: const Duration(seconds: 9),
      );
      if (res.statusCode != 200) return const [];
      final decoded =
          jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      final list =
          (decoded is Map ? decoded['results'] as List? : null) ?? const [];
      return _parseTmdbList(list, isTv: isTv, serviceName: service.name);
    }

    final primaryRegion = country.code != 'All'
        ? country.code
        : (FloxSettingsStore.watchRegion.trim().isNotEmpty
            ? FloxSettingsStore.watchRegion.trim().toUpperCase()
            : service.defaultRegion);

    var items = await runQuery(
      watchRegion: primaryRegion,
      providerQuery: service.providerQueryForRegion(primaryRegion),
    );

    // Fallback to watch_region=US if global provider returns 0 items under local watch region
    if (items.isEmpty && primaryRegion != 'US' && service.defaultRegion != 'IN') {
      items = await runQuery(
        watchRegion: 'US',
        providerQuery: service.providerQueryForRegion('US'),
      );
    }

    return items;
  }

  List<_DiscoverTitleCardItem> _parseTmdbList(
    List<dynamic> list, {
    required bool isTv,
    required String serviceName,
  }) {
    final out = <_DiscoverTitleCardItem>[];
    for (final raw in list) {
      if (raw is! Map) continue;
      final id = (raw['id'] ?? '').toString().trim();
      if (id.isEmpty) continue;
      final title = (isTv
              ? (raw['name'] ?? raw['original_name'] ?? 'Untitled')
              : (raw['title'] ?? raw['original_title'] ?? 'Untitled'))
          .toString()
          .trim();
      final release = (isTv
              ? (raw['first_air_date'] ?? '')
              : (raw['release_date'] ?? ''))
          .toString()
          .trim();
      final year = release.length >= 4 ? release.substring(0, 4) : '';
      final vote = raw['vote_average'] is num
          ? (raw['vote_average'] as num).toStringAsFixed(1)
          : '';
      final posterPath = (raw['poster_path'] ?? '').toString().trim();
      final backdropPath = (raw['backdrop_path'] ?? '').toString().trim();
      final posterUrl = posterPath.isNotEmpty
          ? 'https://image.tmdb.org/t/p/w342$posterPath'
          : (backdropPath.isNotEmpty
              ? 'https://image.tmdb.org/t/p/w500$backdropPath'
              : '');
      final backdropUrl = backdropPath.isNotEmpty
          ? 'https://image.tmdb.org/t/p/w780$backdropPath'
          : posterUrl;
      final synopsis = (raw['overview'] ?? '').toString().trim();
      final origLang = (raw['original_language'] ?? '').toString().trim();

      out.add(_DiscoverTitleCardItem(
        id: id,
        mediaType: isTv ? 'series' : 'movie',
        title: title,
        rating: vote == '0.0' ? '' : vote,
        meta: [
          isTv ? 'Series' : 'Movie',
          if (year.isNotEmpty) year,
          serviceName,
        ].join(' • '),
        synopsis: synopsis.isNotEmpty ? synopsis : 'Discover on $serviceName.',
        posterUrl: posterUrl,
        backdropUrl: backdropUrl,
        language: origLang,
      ));
    }
    return out;
  }

  Future<List<_DiscoverTitleCardItem>> _fetchStremioCatalogRow({
    required _DiscoverServiceRowModel row,
    required _DiscoverGenreOption genre,
    required _DiscoverCountryOption country,
  }) async {
    final manifestUrl = row.stremioManifestUrl ?? '';
    final type = row.stremioCatalogType ?? 'movie';
    final catId = row.stremioCatalogId ?? 'top';
    if (manifestUrl.isEmpty) return const [];

    String targetId = catId;
    bool passedGenreParam = false;
    if (genre.id != 'all' && row.stremioSupportsGenre) {
      String genreToken = genre.label;
      if (row.stremioDeclaredGenres.isNotEmpty) {
        final match = row.stremioDeclaredGenres.firstWhere(
          (g) => g.toLowerCase().contains(genre.label.toLowerCase()),
          orElse: () => '',
        );
        if (match.isNotEmpty) genreToken = match;
      }
      targetId = '$catId/genre=${Uri.encodeComponent(genreToken)}';
      passedGenreParam = true;
    }

    final url = FloxPlaybackProviderService.buildStremioResourceUrl(
      manifestUrl,
      resource: 'catalog',
      mediaType: type,
      targetId: targetId,
    );
    if (url.isEmpty) return const [];

    try {
      final res = await FloxIptvIngestionService.resilientGet(
        url,
        timeout: const Duration(seconds: 8),
      );
      if (res.statusCode != 200) return const [];
      final decoded =
          jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      final metas =
          (decoded is Map ? decoded['metas'] as List? : null) ?? const [];
      final out = <_DiscoverTitleCardItem>[];

      for (final raw in metas) {
        if (raw is! Map) continue;
        final id = (raw['imdb_id'] ?? raw['id'] ?? '').toString().trim();
        final title = (raw['name'] ?? raw['title'] ?? '').toString().trim();
        if (id.isEmpty || title.isEmpty) continue;

        final genres = (raw['genres'] is List)
            ? (raw['genres'] as List).map((e) => e.toString().trim()).toList()
            : <String>[];
        final itemCountry = (raw['country'] ?? '').toString().trim();
        final itemLang = (raw['language'] ?? '').toString().trim();
        final desc = (raw['description'] ?? '').toString().trim();

        // Client-side genre filter when addon catalog doesn't support genre query extra
        if (genre.id != 'all' && !passedGenreParam) {
          final gLow = genre.label.toLowerCase();
          final matchesGenre = genres.any((g) => g.toLowerCase().contains(gLow)) ||
              desc.toLowerCase().contains(gLow);
          if (!matchesGenre) continue;
        }

        // Client-side origin country/language filter for Stremio catalogs
        if (country.code != 'All') {
          final haystack =
              '$itemCountry $itemLang $title $desc'.toLowerCase();
          final matchesCountry =
              haystack.contains(country.code.toLowerCase()) ||
                  country.languageHints.any((h) => haystack.contains(h));
          if (!matchesCountry) continue;
        }

        final poster = (raw['poster'] ?? '').toString().trim();
        final backdrop = (raw['background'] ?? poster).toString().trim();
        final year = (raw['releaseInfo'] ?? raw['year'] ?? '').toString().trim();
        final rating = (raw['imdbRating'] ?? '').toString().trim();

        out.add(_DiscoverTitleCardItem(
          id: id,
          mediaType: type,
          title: title,
          rating: rating,
          meta: [
            type == 'series' ? 'Series' : 'Movie',
            if (year.isNotEmpty) year,
            row.stremioAddonName ?? 'Catalog',
          ].join(' • '),
          synopsis: desc.isNotEmpty ? desc : 'Catalog item from ${row.title}.',
          posterUrl: poster,
          backdropUrl: backdrop,
          originCountry: itemCountry,
          language: itemLang,
          genres: genres,
        ));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  void _openDetails(_DiscoverTitleCardItem item) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxDetailsScreen(
          mediaId: item.id,
          mediaType: item.mediaType,
          initialTitle: item.title,
          initialMeta: item.meta,
          initialSynopsis: item.synopsis,
          initialBackdropUrl:
              item.backdropUrl.isNotEmpty ? item.backdropUrl : item.posterUrl,
          initialRating: item.rating,
        ),
      ),
    );
  }

  void _openServiceDrillDown(_DiscoverServiceRowModel row) {
    if (row.tmdbService != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => FloxServiceCatalogScreen.forService(
            row.tmdbService!,
            filterGenre:
                _selectedGenre.id == 'all' ? null : _selectedGenre.toPreset(),
            originCountry:
                _selectedCountry.code == 'All' ? null : _selectedCountry.code,
            initialIsTv: _isTvMode,
          ),
        ),
      );
      return;
    }
    if (row.items.isNotEmpty) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => _DiscoverCollectionGridPage(
            title: row.title,
            filterSummary: _activeFilterSummaryText,
            items: row.items,
            onOpenItem: _openDetails,
          ),
        ),
      );
    }
  }

  String get _activeFilterSummaryText {
    final parts = <String>[
      if (_selectedGenre.id != 'all') _selectedGenre.label,
      if (_selectedCountry.code != 'All') _selectedCountry.code,
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final visibleRows = _rows.where((row) {
      if (row.isLoading) return true;
      if (_hasActiveFilters) return row.items.isNotEmpty;
      return row.items.isNotEmpty;
    }).toList();

    final allLoadedEmpty = !_isRefreshingAll &&
        _rows.isNotEmpty &&
        _rows.every((r) => !r.isLoading && r.items.isEmpty);

    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(36, 68, 36, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header + Movies / TV Shows toggle
              Row(
                children: [
                  const Text(
                    'Discover',
                    style: TextStyle(
                      fontSize: FloxTypography.screenTitleSize,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 14),
                  FocusTraversalGroup(
                    policy: OrderedTraversalPolicy(),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _DiscoverFilterPill(
                          label: 'Movies',
                          icon: Icons.movie_outlined,
                          selected: !_isTvMode,
                          onTap: () => _toggleMediaMode(false),
                        ),
                        const SizedBox(width: 8),
                        _DiscoverFilterPill(
                          label: 'TV Shows',
                          icon: Icons.live_tv_rounded,
                          selected: _isTvMode,
                          onTap: () => _toggleMediaMode(true),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  if (_isRefreshingAll)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: _accentCyan,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),

              // Genre Pill Bar
              Row(
                children: [
                  const SizedBox(
                    width: 68,
                    child: Text(
                      'GENRE',
                      style: TextStyle(
                        color: Colors.white54,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                  Expanded(
                    child: FocusTraversalGroup(
                      policy: OrderedTraversalPolicy(),
                      child: SizedBox(
                        height: 38,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _genreOptions.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (context, idx) {
                            final g = _genreOptions[idx];
                            return _DiscoverFilterPill(
                              focusNode: idx == 0 ? _firstGenreNode : null,
                              autofocus: idx == 0,
                              label: g.label,
                              selected: _selectedGenre.id == g.id,
                              onTap: () => _selectGenre(g),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Country Pill Bar
              Row(
                children: [
                  const SizedBox(
                    width: 68,
                    child: Text(
                      'COUNTRY',
                      style: TextStyle(
                        color: Colors.white54,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                  Expanded(
                    child: FocusTraversalGroup(
                      policy: OrderedTraversalPolicy(),
                      child: SizedBox(
                        height: 38,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _countryOptions.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (context, idx) {
                            final c = _countryOptions[idx];
                            return _DiscoverFilterPill(
                              label: c.label,
                              selected: _selectedCountry.code == c.code,
                              onTap: () => _selectCountry(c),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              // Active Filter Summary Bar
              if (_hasActiveFilters) ...[
                const SizedBox(height: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF131C2B),
                    borderRadius: BorderRadius.circular(10),
                    border:
                        Border.all(color: _accentCyan.withValues(alpha: 0.45)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.filter_alt_rounded,
                          size: 16, color: _accentCyan),
                      const SizedBox(width: 8),
                      Text(
                        'Active Filters: $_activeFilterSummaryText',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      _DiscoverFilterPill(
                        label: 'Reset Filters',
                        icon: Icons.refresh_rounded,
                        selected: false,
                        compact: true,
                        onTap: _resetFilters,
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),

              // Multi-Service Rows
              Expanded(
                child: allLoadedEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.filter_alt_off_rounded,
                              size: 46,
                              color: _accentCyan.withValues(alpha: 0.7),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              FloxSettingsStore.tmdbApiKey.trim().isEmpty
                                  ? 'Add a TMDB API key in Settings > Metadata to filter streaming services by Genre & Country.'
                                  : 'No titles matched "$_activeFilterSummaryText" across streaming services.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (_hasActiveFilters) ...[
                              const SizedBox(height: 14),
                              _DiscoverFilterPill(
                                label: 'Reset Filters',
                                icon: Icons.restart_alt_rounded,
                                selected: true,
                                onTap: _resetFilters,
                              ),
                            ],
                          ],
                        ),
                      )
                    : ListView.builder(
                        controller: _mainScrollCtrl,
                        padding: const EdgeInsets.only(bottom: 24),
                        itemCount: visibleRows.length,
                        itemBuilder: (context, rowIdx) {
                          final row = visibleRows[rowIdx];
                          return _DiscoverServiceShelf(
                            row: row,
                            onSeeAll: () => _openServiceDrillDown(row),
                            onOpenItem: _openDetails,
                          );
                        },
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

class _DiscoverServiceShelf extends StatelessWidget {
  final _DiscoverServiceRowModel row;
  final VoidCallback onSeeAll;
  final ValueChanged<_DiscoverTitleCardItem> onOpenItem;

  const _DiscoverServiceShelf({
    required this.row,
    required this.onSeeAll,
    required this.onOpenItem,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (row.logoUrl != null && row.logoUrl!.isNotEmpty) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.network(
                    row.logoUrl!,
                    width: 24,
                    height: 24,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Text(
                row.title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.sectionHeaderSize,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 10),
              if (!row.isLoading)
                Text(
                  '${row.items.length}',
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              const Spacer(),
              if (!row.isLoading && row.items.isNotEmpty)
                _DiscoverFilterPill(
                  label: 'See All',
                  icon: Icons.chevron_right_rounded,
                  selected: false,
                  compact: true,
                  onTap: onSeeAll,
                ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 215,
            child: row.isLoading
                ? ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: 6,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (_, _) => Container(
                      width: 138,
                      decoration: BoxDecoration(
                        color: const Color(0xFF131824),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white10),
                      ),
                    ),
                  )
                : FocusTraversalGroup(
                    policy: OrderedTraversalPolicy(),
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: row.items.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (context, idx) {
                        final item = row.items[idx];
                        return _DiscoverPosterCard(
                          item: item,
                          onTap: () => onOpenItem(item),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _DiscoverPosterCard extends StatefulWidget {
  final _DiscoverTitleCardItem item;
  final VoidCallback onTap;

  const _DiscoverPosterCard({
    required this.item,
    required this.onTap,
  });

  @override
  State<_DiscoverPosterCard> createState() => _DiscoverPosterCardState();
}

class _DiscoverPosterCardState extends State<_DiscoverPosterCard> {
  bool _focused = false;
  Timer? _longPressTimer;
  bool _longPressTriggered = false;

  @override
  void dispose() {
    _longPressTimer?.cancel();
    super.dispose();
  }

  void _openPosterActions() {
    final item = widget.item;
    final img = item.posterUrl.isNotEmpty ? item.posterUrl : item.backdropUrl;
    final yearMatch = RegExp(r'\b(19|20)\d{2}\b').firstMatch(item.meta);
    unawaited(
      showFloxPosterActionModal(
        context: context,
        item: FloxWatchlistItem(
          tmdbId: item.id,
          mediaType: item.mediaType,
          title: item.title,
          posterPath: img,
          releaseYear: yearMatch?.group(0) ?? '',
          addedAt: DateTime.now().toUtc(),
        ),
        onOpenDetails: widget.onTap,
      ),
    );
  }

  void _startLongPressTimer() {
    _longPressTimer?.cancel();
    _longPressTriggered = false;
    _longPressTimer = Timer(const Duration(milliseconds: 520), () {
      if (!mounted) return;
      _longPressTriggered = true;
      _openPosterActions();
    });
  }

  void _cancelLongPressTimer({required bool triggerTapIfShort}) {
    _longPressTimer?.cancel();
    _longPressTimer = null;
    if (triggerTapIfShort && !_longPressTriggered) {
      widget.onTap();
    }
    _longPressTriggered = false;
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final img = item.posterUrl.isNotEmpty ? item.posterUrl : item.backdropUrl;

    return MouseRegion(
      onEnter: (_) => setWebPosterContextMenuSuppressed(true),
      onExit: (_) => setWebPosterContextMenuSuppressed(false),
      child: GestureDetector(
        onLongPress: _openPosterActions,
        onSecondaryTapDown: (_) => _openPosterActions(),
        child: FloxTvFocusable(
          onFocusChange: (f) {
            if (!f) {
              _longPressTimer?.cancel();
              _longPressTriggered = false;
            }
            setState(() => _focused = f);
          },
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent) {
              if (isPosterContextMenuKey(event)) {
                _openPosterActions();
                return KeyEventResult.handled;
              }
              if (isTvSelectKey(event.logicalKey)) {
                _startLongPressTimer();
                return KeyEventResult.handled;
              }
            } else if (event is KeyUpEvent && isTvSelectKey(event.logicalKey)) {
              _cancelLongPressTimer(triggerTapIfShort: true);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          onTap: widget.onTap,
          child: AnimatedScale(
            duration: const Duration(milliseconds: 100),
            scale: _focused ? 1.05 : 1.0,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 100),
              width: 138,
              decoration: BoxDecoration(
                color: const Color(0xFF121826),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _focused ? const Color(0xFF00E5FF) : Colors.white12,
                  width: _focused ? 2.5 : 1.2,
                ),
                boxShadow: _focused
                    ? [
                        BoxShadow(
                          color: const Color(0xFF00E5FF).withValues(alpha: 0.4),
                          blurRadius: 14,
                        ),
                      ]
                    : null,
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (img.isNotEmpty)
                    Image.network(
                      img,
                      fit: BoxFit.cover,
                      cacheWidth: 280,
                      errorBuilder: (_, _, _) => const Center(
                        child: Icon(Icons.movie_outlined,
                            color: Colors.white38, size: 30),
                      ),
                    )
                  else
                    const Center(
                      child: Icon(Icons.movie_outlined,
                          color: Colors.white38, size: 30),
                    ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: FloxPosterOverflowButton(
                      onTap: _openPosterActions,
                    ),
                  ),
                  Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(8, 22, 8, 8),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Color(0xEB090B10)],
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          height: 1.15,
                        ),
                      ),
                      if (item.rating.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          '★ ${item.rating}',
                          style: const TextStyle(
                            color: Color(0xFFFBBF24),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ],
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

class _DiscoverFilterPill extends StatefulWidget {
  final FocusNode? focusNode;
  final bool autofocus;
  final IconData? icon;
  final String label;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;

  const _DiscoverFilterPill({
    this.focusNode,
    this.autofocus = false,
    this.icon,
    required this.label,
    required this.selected,
    this.compact = false,
    required this.onTap,
  });

  @override
  State<_DiscoverFilterPill> createState() => _DiscoverFilterPillState();
}

class _DiscoverFilterPillState extends State<_DiscoverFilterPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onFocusChange: (f) => setState(() => _focused = f),
      onTap: widget.onTap,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 100),
        scale: _focused ? 1.05 : 1.0,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          padding: EdgeInsets.symmetric(
            horizontal: widget.compact ? 11 : 14,
            vertical: widget.compact ? 5 : 7,
          ),
          decoration: BoxDecoration(
            color: _focused
                ? const Color(0xFF1A2639)
                : widget.selected
                    ? const Color(0xFF192739)
                    : const Color(0xEB141923),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _focused
                  ? const Color(0xFF00E5FF)
                  : widget.selected
                      ? const Color(0xFF00E5FF).withValues(alpha: 0.8)
                      : Colors.white24,
              width: _focused ? 2.5 : 1.5,
            ),
            boxShadow: _focused
                ? [
                    BoxShadow(
                      color: const Color(0xFF00E5FF).withValues(alpha: 0.42),
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(
                  widget.icon,
                  size: widget.compact ? 14 : 15,
                  color: _focused || widget.selected
                      ? const Color(0xFF00E5FF)
                      : Colors.white,
                ),
                const SizedBox(width: 5),
              ],
              Text(
                widget.label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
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

class _DiscoverCollectionGridPage extends StatelessWidget {
  final String title;
  final String filterSummary;
  final List<_DiscoverTitleCardItem> items;
  final ValueChanged<_DiscoverTitleCardItem> onOpenItem;

  const _DiscoverCollectionGridPage({
    required this.title,
    required this.filterSummary,
    required this.items,
    required this.onOpenItem,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090B10),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 24, 32, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _DiscoverFilterPill(
                    icon: Icons.arrow_back_rounded,
                    label: 'Back',
                    selected: false,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      filterSummary.isEmpty
                          ? title
                          : '$title • $filterSummary',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: FloxTypography.screenTitleSize,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Expanded(
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 160,
                    mainAxisExtent: 230,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 14,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, idx) => _DiscoverPosterCard(
                    item: items[idx],
                    onTap: () => onOpenItem(items[idx]),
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
