import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'details_screen.dart';
import 'flox_services_rail.dart';
import 'flox_typography.dart';
import 'iptv_ingestion.dart';
import 'playback_provider_service.dart';
import 'player_screen.dart';
import 'profile_storage.dart';
import 'services/discover_stream_probe_service.dart';
import 'services/parental_control_service.dart';
import 'services/watchlist_repository.dart';
import 'settings_screen.dart';
import 'tv_focus.dart';
import 'widgets/flox_poster_action_menu.dart';

class _DiscoverGenreOption {
  final String id;
  final String label;
  final String movieGenreQuery;
  final String tvGenreQuery;
  final bool forceTv;
  final bool includeAdult;
  final String? tvFallbackKeyword;

  const _DiscoverGenreOption({
    required this.id,
    required this.label,
    required this.movieGenreQuery,
    required this.tvGenreQuery,
    this.forceTv = false,
    this.includeAdult = false,
    this.tvFallbackKeyword,
  });
}

class _DiscoverLanguageOption {
  final String code;
  final String label;

  const _DiscoverLanguageOption({
    required this.code,
    required this.label,
  });
}

class _DiscoverYearOption {
  final String id;
  final String label;
  final int? exactYear;
  final String? gteDate;
  final String? lteDate;

  const _DiscoverYearOption({
    required this.id,
    required this.label,
    this.exactYear,
    this.gteDate,
    this.lteDate,
  });
}

class _DiscoverScoreOption {
  final String id;
  final String label;
  final double? minVoteAverage;

  const _DiscoverScoreOption({
    required this.id,
    required this.label,
    this.minVoteAverage,
  });
}

class _DiscoverMaturityOption {
  final String id;
  final String label;
  final String certificationCountry;
  final String certificationQuery;
  final bool includeAdult;

  const _DiscoverMaturityOption({
    required this.id,
    required this.label,
    required this.certificationCountry,
    required this.certificationQuery,
    this.includeAdult = false,
  });
}

class _DiscoverSortOption {
  final String id;
  final String label;
  final String movieSortBy;
  final String tvSortBy;
  final bool isTrending;
  final int minVoteCount;

  const _DiscoverSortOption({
    required this.id,
    required this.label,
    required this.movieSortBy,
    required this.tvSortBy,
    this.isTrending = false,
    this.minVoteCount = 0,
  });
}

class _DiscoverTitleItem {
  final String tmdbId;
  final String mediaType; // 'movie' or 'series'
  final String canonicalTitle;
  final String originalTitle;
  final String originalLanguage;
  final String releaseDate;
  final String releaseYear;
  final String rating;
  final double voteAverage;
  final bool adult;
  final String synopsis;
  final String posterUrl;
  final String backdropUrl;

  const _DiscoverTitleItem({
    required this.tmdbId,
    required this.mediaType,
    required this.canonicalTitle,
    required this.originalTitle,
    required this.originalLanguage,
    required this.releaseDate,
    required this.releaseYear,
    required this.rating,
    required this.voteAverage,
    required this.adult,
    required this.synopsis,
    required this.posterUrl,
    required this.backdropUrl,
  });

  bool get hasDistinctOriginalTitle {
    final normOrig = originalTitle.trim().toLowerCase();
    final normCanon = canonicalTitle.trim().toLowerCase();
    return normOrig.isNotEmpty && normOrig != normCanon;
  }

  String get metaSummary {
    final parts = <String>[
      if (releaseYear.isNotEmpty) releaseYear,
      if (mediaType == 'series') 'TV Series' else 'Movie',
      if (originalLanguage.isNotEmpty) originalLanguage.toUpperCase(),
      if (hasDistinctOriginalTitle) originalTitle,
    ];
    return parts.join(' • ');
  }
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
    _DiscoverGenreOption(
      id: 'all',
      label: 'All',
      movieGenreQuery: '',
      tvGenreQuery: '',
    ),
    _DiscoverGenreOption(
      id: 'action',
      label: 'Action',
      movieGenreQuery: '28',
      tvGenreQuery: '10759',
    ),
    _DiscoverGenreOption(
      id: 'thriller',
      label: 'Thriller',
      movieGenreQuery: '53',
      tvGenreQuery: '9648|80',
    ),
    _DiscoverGenreOption(
      id: 'drama',
      label: 'Drama',
      movieGenreQuery: '18',
      tvGenreQuery: '18',
    ),
    _DiscoverGenreOption(
      id: 'comedy',
      label: 'Comedy',
      movieGenreQuery: '35',
      tvGenreQuery: '35',
    ),
    _DiscoverGenreOption(
      id: 'scifi',
      label: 'Sci-Fi',
      movieGenreQuery: '878',
      tvGenreQuery: '10765',
    ),
    _DiscoverGenreOption(
      id: 'crime',
      label: 'Crime',
      movieGenreQuery: '80',
      tvGenreQuery: '80',
    ),
    _DiscoverGenreOption(
      id: 'romance',
      label: 'Romance',
      movieGenreQuery: '10749',
      tvGenreQuery: '10749',
    ),
    _DiscoverGenreOption(
      id: 'documentary',
      label: 'Documentary',
      movieGenreQuery: '99',
      tvGenreQuery: '99',
    ),
    _DiscoverGenreOption(
      id: 'animation',
      label: 'Animation',
      movieGenreQuery: '16',
      tvGenreQuery: '16',
    ),
    _DiscoverGenreOption(
      id: 'family',
      label: 'Family',
      movieGenreQuery: '10751',
      tvGenreQuery: '10751',
    ),
    _DiscoverGenreOption(
      id: 'war',
      label: 'War',
      movieGenreQuery: '10752',
      tvGenreQuery: '10768',
    ),
    _DiscoverGenreOption(
      id: 'western',
      label: 'Western',
      movieGenreQuery: '37',
      tvGenreQuery: '37',
    ),
    _DiscoverGenreOption(
      id: 'reality',
      label: 'Reality',
      movieGenreQuery: '10764',
      tvGenreQuery: '10764',
      forceTv: true,
    ),
    _DiscoverGenreOption(
      id: 'horror',
      label: 'Horror',
      movieGenreQuery: '27',
      tvGenreQuery: '10765|9648',
      tvFallbackKeyword: '10224',
    ),
    _DiscoverGenreOption(
      id: 'erotic',
      label: 'Erotic',
      movieGenreQuery: '10749',
      tvGenreQuery: '10749',
      includeAdult: true,
    ),
    _DiscoverGenreOption(
      id: 'adult',
      label: 'Adult',
      movieGenreQuery: '',
      tvGenreQuery: '',
      includeAdult: true,
    ),
  ];

  static const List<_DiscoverLanguageOption> _languageOptions = [
    _DiscoverLanguageOption(code: 'all', label: 'All'),
    _DiscoverLanguageOption(code: 'te', label: 'Telugu'),
    _DiscoverLanguageOption(code: 'hi', label: 'Hindi'),
    _DiscoverLanguageOption(code: 'ta', label: 'Tamil'),
    _DiscoverLanguageOption(code: 'kn', label: 'Kannada'),
    _DiscoverLanguageOption(code: 'ml', label: 'Malayalam'),
    _DiscoverLanguageOption(code: 'en', label: 'English'),
    _DiscoverLanguageOption(code: 'es', label: 'Spanish'),
    _DiscoverLanguageOption(code: 'ko', label: 'Korean'),
    _DiscoverLanguageOption(code: 'ja', label: 'Japanese'),
  ];

  static const List<_DiscoverYearOption> _yearOptions = [
    _DiscoverYearOption(id: 'all', label: 'All'),
    _DiscoverYearOption(id: '2026', label: '2026', exactYear: 2026),
    _DiscoverYearOption(id: '2025', label: '2025', exactYear: 2025),
    _DiscoverYearOption(id: '2024', label: '2024', exactYear: 2024),
    _DiscoverYearOption(id: '2023', label: '2023', exactYear: 2023),
    _DiscoverYearOption(id: '2022', label: '2022', exactYear: 2022),
    _DiscoverYearOption(id: '2021', label: '2021', exactYear: 2021),
    _DiscoverYearOption(id: '2020', label: '2020', exactYear: 2020),
    _DiscoverYearOption(
      id: '2010s',
      label: '2010s',
      gteDate: '2010-01-01',
      lteDate: '2019-12-31',
    ),
    _DiscoverYearOption(
      id: '2000s',
      label: '2000s',
      gteDate: '2000-01-01',
      lteDate: '2009-12-31',
    ),
    _DiscoverYearOption(
      id: '1990s',
      label: '1990s',
      gteDate: '1990-01-01',
      lteDate: '1999-12-31',
    ),
    _DiscoverYearOption(
      id: 'classic',
      label: 'Classic (<1990)',
      lteDate: '1989-12-31',
    ),
  ];

  static const List<_DiscoverScoreOption> _scoreOptions = [
    _DiscoverScoreOption(id: 'all', label: 'All Scores'),
    _DiscoverScoreOption(id: '6+', label: '6+', minVoteAverage: 6.0),
    _DiscoverScoreOption(id: '7+', label: '7+', minVoteAverage: 7.0),
    _DiscoverScoreOption(id: '8+', label: '8+', minVoteAverage: 8.0),
    _DiscoverScoreOption(id: '9+', label: '9+', minVoteAverage: 9.0),
  ];

  static const List<_DiscoverMaturityOption> _maturityOptions = [
    _DiscoverMaturityOption(
      id: 'pg',
      label: 'PG',
      certificationCountry: 'US',
      certificationQuery: 'PG',
    ),
    _DiscoverMaturityOption(
      id: 'pg13',
      label: 'PG-13',
      certificationCountry: 'US',
      certificationQuery: 'PG-13',
    ),
    _DiscoverMaturityOption(
      id: 'tv14',
      label: 'TV-14',
      certificationCountry: 'US',
      certificationQuery: 'TV-14',
    ),
    _DiscoverMaturityOption(
      id: '14',
      label: '14',
      certificationCountry: 'US',
      certificationQuery: 'PG-13|TV-14',
    ),
    _DiscoverMaturityOption(
      id: 'r',
      label: 'R',
      certificationCountry: 'US',
      certificationQuery: 'R',
    ),
    _DiscoverMaturityOption(
      id: 'tvma',
      label: 'TV-MA',
      certificationCountry: 'US',
      certificationQuery: 'TV-MA',
    ),
    _DiscoverMaturityOption(
      id: 'nc17',
      label: 'NC-17',
      certificationCountry: 'US',
      certificationQuery: 'NC-17',
      includeAdult: true,
    ),
    _DiscoverMaturityOption(
      id: '18',
      label: '18',
      certificationCountry: 'IN',
      certificationQuery: 'A',
    ),
    _DiscoverMaturityOption(
      id: '18+',
      label: '18+',
      certificationCountry: 'US',
      certificationQuery: 'NC-17|R',
      includeAdult: true,
    ),
    _DiscoverMaturityOption(
      id: '21',
      label: '21',
      certificationCountry: 'US',
      certificationQuery: 'NC-17',
      includeAdult: true,
    ),
    _DiscoverMaturityOption(
      id: 'nr',
      label: 'NR',
      certificationCountry: 'US',
      certificationQuery: 'NR',
    ),
  ];

  static const List<_DiscoverSortOption> _sortOptions = [
    _DiscoverSortOption(
      id: 'popularity',
      label: 'Popularity',
      movieSortBy: 'popularity.desc',
      tvSortBy: 'popularity.desc',
    ),
    _DiscoverSortOption(
      id: 'latest',
      label: 'Latest Release',
      movieSortBy: 'primary_release_date.desc',
      tvSortBy: 'first_air_date.desc',
    ),
    _DiscoverSortOption(
      id: 'top_rated',
      label: 'Top Rated',
      movieSortBy: 'vote_average.desc',
      tvSortBy: 'vote_average.desc',
      minVoteCount: 50,
    ),
    _DiscoverSortOption(
      id: 'trending',
      label: 'Trending',
      movieSortBy: 'popularity.desc',
      tvSortBy: 'popularity.desc',
      isTrending: true,
    ),
  ];

  // Dynamic cache of Indian OTT provider IDs resolved from TMDB
  static final Map<String, List<int>> _dynamicIndianProviderIds = {};
  static bool _indianProvidersResolved = false;

  // 7 Cumulative Filter States
  bool _isTvMode = false; // Row 1: Movies / TV Series
  _DiscoverGenreOption _selectedGenre = _genreOptions.first; // Row 2
  FloxStreamingServiceSpec? _selectedProvider; // Row 3 (null = All)
  _DiscoverLanguageOption _selectedLanguage = _languageOptions.first; // Row 4
  _DiscoverYearOption _selectedYear = _yearOptions.first; // Row 5
  _DiscoverScoreOption _selectedScore = _scoreOptions.first; // Row 6 (Score)
  _DiscoverMaturityOption? _selectedMaturity; // Row 6 (Maturity, combinable)
  _DiscoverSortOption _selectedSort = _sortOptions.first; // Row 7

  bool _playableNowOnly = false;
  bool _isLoading = false;
  bool _isLoadingMore = false;
  String? _errorMessage;
  int _currentPage = 1;
  int _totalPages = 1;
  List<_DiscoverTitleItem> _results = const [];

  Timer? _debounceTimer;
  int _requestSeq = 0;
  http.Client? _activeClient;

  final FocusNode _firstFilterNode =
      FocusNode(debugLabel: 'discover_first_filter');
  final ScrollController _mainScrollCtrl = ScrollController();

  bool get _hasActiveFilters =>
      _isTvMode ||
      _selectedGenre.id != 'all' ||
      _selectedProvider != null ||
      _selectedLanguage.code != 'all' ||
      _selectedYear.id != 'all' ||
      _selectedScore.id != 'all' ||
      _selectedMaturity != null ||
      _selectedSort.id != 'popularity' ||
      _playableNowOnly;

  bool get _effectiveIncludeAdult =>
      ParentalControlService.instance.isAdultUnlocked;

  List<FloxStreamingServiceSpec> get _ottProviders {
    // Existing Indian & Rest of World OTT directory (excludes Middle East & Africa).
    const excludedIds = <String>{
      'shahid',
      'osn',
      'starzplay',
      'showmax',
      'tod',
      'jawwy',
      'watch_it',
    };
    return FloxWatchProviderCatalog.services
        .where((s) => !excludedIds.contains(s.id.toLowerCase()))
        .toList();
  }

  @override
  void initState() {
    super.initState();
    FloxTvBackCoordinator.register(_handleDiscoverBack);
    DiscoverStreamProbeService.instance.addListener(_onProbeUpdated);
    unawaited(FloxWatchProviderCatalog.ensureProviderLogosLoaded());
    _bootstrap();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _firstFilterNode.canRequestFocus) {
        _firstFilterNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    FloxTvBackCoordinator.unregister(_handleDiscoverBack);
    DiscoverStreamProbeService.instance.removeListener(_onProbeUpdated);
    _debounceTimer?.cancel();
    _activeClient?.close();
    _firstFilterNode.dispose();
    _mainScrollCtrl.dispose();
    super.dispose();
  }

  void _onProbeUpdated() {
    if (mounted) {
      setState(() {});
    }
  }

  bool _handleDiscoverBack() {
    if (!mounted) return false;
    if (_mainScrollCtrl.hasClients && _mainScrollCtrl.offset > 24) {
      _mainScrollCtrl.animateTo(
        0,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
      );
      if (_firstFilterNode.canRequestFocus) {
        _firstFilterNode.requestFocus();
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
    ParentalControlService.instance.syncFromProfile(profile);
    await _executeDiscoverQuery(page: 1, append: false);
  }

  void _scheduleQuery({bool immediate = false}) {
    _debounceTimer?.cancel();
    if (immediate) {
      unawaited(_executeDiscoverQuery(page: 1, append: false));
      return;
    }
    _debounceTimer = Timer(const Duration(milliseconds: 220), () {
      if (mounted) {
        unawaited(_executeDiscoverQuery(page: 1, append: false));
      }
    });
  }

  void _selectMediaType(bool isTv) {
    if (_isTvMode == isTv) return;
    setState(() {
      _isTvMode = isTv;
      if (!isTv && _selectedGenre.forceTv) {
        _selectedGenre = _genreOptions.first;
      }
    });
    _scheduleQuery();
  }

  void _selectGenre(_DiscoverGenreOption genre) {
    if (_selectedGenre.id == genre.id) return;
    setState(() {
      _selectedGenre = genre;
      if (genre.forceTv && !_isTvMode) {
        _isTvMode = true;
      }
    });
    _scheduleQuery();
  }

  void _selectProvider(FloxStreamingServiceSpec? provider) {
    if (_selectedProvider?.id == provider?.id) return;
    setState(() => _selectedProvider = provider);
    _scheduleQuery();
  }

  void _selectLanguage(_DiscoverLanguageOption lang) {
    if (_selectedLanguage.code == lang.code) return;
    setState(() => _selectedLanguage = lang);
    _scheduleQuery();
  }

  void _selectYear(_DiscoverYearOption year) {
    if (_selectedYear.id == year.id) return;
    setState(() => _selectedYear = year);
    _scheduleQuery();
  }

  void _selectScore(_DiscoverScoreOption score) {
    setState(() {
      if (_selectedScore.id == score.id) {
        _selectedScore = _scoreOptions.first;
      } else {
        _selectedScore = score;
      }
    });
    _scheduleQuery();
  }

  void _selectMaturity(_DiscoverMaturityOption maturity) {
    setState(() {
      if (_selectedMaturity?.id == maturity.id) {
        _selectedMaturity = null;
      } else {
        _selectedMaturity = maturity;
      }
    });
    _scheduleQuery();
  }

  void _clearRatingAndMaturity() {
    setState(() {
      _selectedScore = _scoreOptions.first;
      _selectedMaturity = null;
    });
    _scheduleQuery();
  }

  void _selectSort(_DiscoverSortOption sort) {
    if (_selectedSort.id == sort.id) return;
    setState(() => _selectedSort = sort);
    _scheduleQuery();
  }

  void _resetFilters() {
    setState(() {
      _isTvMode = false;
      _selectedGenre = _genreOptions.first;
      _selectedProvider = null;
      _selectedLanguage = _languageOptions.first;
      _selectedYear = _yearOptions.first;
      _selectedScore = _scoreOptions.first;
      _selectedMaturity = null;
      _selectedSort = _sortOptions.first;
      _playableNowOnly = false;
    });
    _scheduleQuery(immediate: true);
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
        timeout: const Duration(seconds: 7),
      );
      if (res.statusCode != 200) return;
      final decoded =
          jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      final results =
          (decoded is Map ? decoded['results'] as List? : null) ?? const [];

      void register(String serviceId, int pid) {
        final list = _dynamicIndianProviderIds.putIfAbsent(serviceId, () => []);
        if (!list.contains(pid)) list.add(pid);
      }

      for (final raw in results) {
        if (raw is! Map) continue;
        final pid = (raw['provider_id'] as num?)?.toInt();
        final name = (raw['provider_name'] ?? '').toString().trim().toLowerCase();
        if (pid == null || name.isEmpty) continue;
        if (name.contains('hotstar') || name.contains('jiohotstar')) {
          register('jiohotstar', pid);
        } else if (name.contains('zee5')) {
          register('zee5', pid);
        } else if (name.contains('sonyliv') || name.contains('sony liv')) {
          register('sonyliv', pid);
        } else if (name == 'aha' || name.startsWith('aha ')) {
          register('aha', pid);
        } else if (name.contains('sun nxt') || name.contains('sunnxt')) {
          register('sun_nxt', pid);
        } else if (name.contains('mx player')) {
          register('amazon_mx_player', pid);
        }
      }
    } catch (_) {}
  }

  Future<http.Response> _cancelableGet(
    http.Client client,
    Uri uri,
    Map<String, String> headers,
  ) {
    return client
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));
  }

  Future<void> _executeDiscoverQuery({
    required int page,
    required bool append,
  }) async {
    final seq = ++_requestSeq;
    _activeClient?.close();
    final client = FloxIptvIngestionService.createClient(
      connectionTimeout: const Duration(seconds: 10),
    );
    _activeClient = client;

    final apiKey = FloxSettingsStore.tmdbApiKey.trim();
    if (apiKey.isEmpty) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
        _errorMessage =
            'TMDB API Key is not configured. Add it in Settings to use Discover.';
        if (!append) _results = const [];
      });
      return;
    }

    setState(() {
      if (append) {
        _isLoadingMore = true;
      } else {
        _isLoading = true;
        _errorMessage = null;
      }
    });

    try {
      final isTv = _isTvMode || _selectedGenre.forceTv;
      final provider = _selectedProvider;
      if (provider != null && provider.defaultRegion == 'IN') {
        await _ensureIndianProvidersResolved(apiKey);
        if (!mounted || seq != _requestSeq) return;
      }

      final canUseTrendingEndpoint = _selectedSort.isTrending &&
          _selectedGenre.id == 'all' &&
          provider == null &&
          _selectedLanguage.code == 'all' &&
          _selectedYear.id == 'all' &&
          _selectedScore.id == 'all' &&
          _selectedMaturity == null;

      late final String path;
      final qp = <String, String>{
        'language': 'en-US',
        'page': '$page',
      };

      if (canUseTrendingEndpoint) {
        path = isTv ? '/3/trending/tv/week' : '/3/trending/movie/week';
      } else {
        path = isTv ? '/3/discover/tv' : '/3/discover/movie';
        qp['include_adult'] = _effectiveIncludeAdult ? 'true' : 'false';
        qp['sort_by'] =
            isTv ? _selectedSort.tvSortBy : _selectedSort.movieSortBy;

        if (_selectedSort.id == 'latest') {
          final today = DateTime.now().toIso8601String().split('T').first;
          qp[isTv ? 'first_air_date.lte' : 'primary_release_date.lte'] = today;
        }
        if (_selectedSort.minVoteCount > 0) {
          qp['vote_count.gte'] = '${_selectedSort.minVoteCount}';
        } else if (_selectedSort.isTrending) {
          qp['vote_count.gte'] = '25';
        }

        // Row 2: Genre
        final genreQuery = isTv
            ? _selectedGenre.tvGenreQuery
            : _selectedGenre.movieGenreQuery;
        if (genreQuery.isNotEmpty) {
          qp['with_genres'] = genreQuery;
        }
        if (isTv && _selectedGenre.tvFallbackKeyword != null) {
          qp['with_keywords'] = _selectedGenre.tvFallbackKeyword!;
        }
        if (_selectedGenre.id == 'erotic') {
          qp['with_keywords'] = '155477|190370';
        }
        if (_selectedGenre.id == 'adult' && _selectedMaturity == null) {
          qp['certification_country'] = 'US';
          qp['certification'] = isTv ? 'TV-MA' : 'NC-17|R';
        }

        // Row 3: OTT Provider / Network
        if (provider != null) {
          final settingsRegion =
              FloxSettingsStore.watchRegion.trim().toUpperCase();
          final watchRegion = provider.supportedRegions.contains(settingsRegion)
              ? settingsRegion
              : provider.defaultRegion;
          final dynIds = _dynamicIndianProviderIds[provider.id];
          final provQuery = (dynIds != null && dynIds.isNotEmpty)
              ? dynIds.join('|')
              : provider.providerQueryForRegion(watchRegion);
          if (provQuery.isNotEmpty) {
            qp['with_watch_providers'] = provQuery;
            qp['watch_region'] = watchRegion;
          }
        }

        // Row 4: Language
        if (_selectedLanguage.code != 'all') {
          qp['with_original_language'] = _selectedLanguage.code;
        }

        // Row 5: Release Year
        if (_selectedYear.exactYear != null) {
          qp[isTv ? 'first_air_date_year' : 'primary_release_year'] =
              '${_selectedYear.exactYear}';
        } else {
          if (_selectedYear.gteDate != null) {
            qp[isTv ? 'first_air_date.gte' : 'primary_release_date.gte'] =
                _selectedYear.gteDate!;
          }
          if (_selectedYear.lteDate != null) {
            qp[isTv ? 'first_air_date.lte' : 'primary_release_date.lte'] =
                _selectedYear.lteDate!;
          }
        }

        // Row 6: Rating & Maturity
        if (_selectedScore.minVoteAverage != null) {
          qp['vote_average.gte'] = '${_selectedScore.minVoteAverage}';
          qp['vote_count.gte'] = qp['vote_count.gte'] ?? '15';
        }
        if (_selectedMaturity != null && !isTv) {
          qp['certification_country'] =
              _selectedMaturity!.certificationCountry;
          qp['certification'] = _selectedMaturity!.certificationQuery;
        }
      }

      final req = FloxIptvIngestionService.buildTmdbRequest(
        path,
        queryParameters: qp,
        apiKeyOrToken: apiKey,
      );
      var res = await _cancelableGet(client, req.uri, req.headers);
      if (!mounted || seq != _requestSeq) return;

      List<dynamic> rawList = const [];
      int totalPages = 1;
      if (res.statusCode == 200) {
        final decoded =
            jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
        if (decoded is Map) {
          rawList = (decoded['results'] as List?) ?? const [];
          totalPages = (decoded['total_pages'] as num?)?.toInt() ?? 1;
        }
      }

      // Fallbacks for sparse queries (TV horror keyword, Erotic keyword, or TV network)
      if (rawList.isEmpty && !canUseTrendingEndpoint) {
        final fallbackQp = Map<String, String>.from(qp);
        bool shouldRetry = false;
        if (isTv && _selectedGenre.tvFallbackKeyword != null) {
          fallbackQp.remove('with_keywords');
          shouldRetry = true;
        } else if (_selectedGenre.id == 'erotic') {
          fallbackQp.remove('with_keywords');
          shouldRetry = true;
        } else if (isTv &&
            provider != null &&
            provider.networkQuery().isNotEmpty) {
          fallbackQp.remove('with_watch_providers');
          fallbackQp.remove('watch_region');
          fallbackQp['with_networks'] = provider.networkQuery();
          shouldRetry = true;
        } else if (_selectedGenre.id == 'adult' &&
            fallbackQp.containsKey('certification')) {
          fallbackQp.remove('certification');
          fallbackQp.remove('certification_country');
          shouldRetry = true;
        }
        if (shouldRetry) {
          final fbReq = FloxIptvIngestionService.buildTmdbRequest(
            path,
            queryParameters: fallbackQp,
            apiKeyOrToken: apiKey,
          );
          res = await _cancelableGet(client, fbReq.uri, fbReq.headers);
          if (!mounted || seq != _requestSeq) return;
          if (res.statusCode == 200) {
            final decoded =
                jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
            if (decoded is Map) {
              rawList = (decoded['results'] as List?) ?? const [];
              totalPages = (decoded['total_pages'] as num?)?.toInt() ?? 1;
            }
          }
        }
      }

      var parsed = _parseTmdbItems(rawList, isTv: isTv);
      if (_selectedGenre.id == 'adult') {
        parsed.sort((a, b) {
          if (a.adult != b.adult) return a.adult ? -1 : 1;
          return b.voteAverage.compareTo(a.voteAverage);
        });
      }

      if (!mounted || seq != _requestSeq) return;
      final combined = append ? [..._results, ...parsed] : parsed;
      final deduped = <_DiscoverTitleItem>[];
      final seenIds = <String>{};
      for (final item in combined) {
        if (seenIds.add('${item.mediaType}:${item.tmdbId}')) {
          deduped.add(item);
        }
      }

      setState(() {
        _results = deduped;
        _currentPage = page;
        _totalPages = totalPages.clamp(1, 500);
        _isLoading = false;
        _isLoadingMore = false;
        _errorMessage = null;
      });

      // Kick off background stream probing for visible cards.
      _probeVisibleItems(parsed);
    } catch (e) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
        _errorMessage = 'Failed to load Discover catalog: $e';
      });
    } finally {
      if (identical(_activeClient, client)) {
        _activeClient = null;
      }
      client.close();
    }
  }

  List<_DiscoverTitleItem> _parseTmdbItems(
    List<dynamic> list, {
    required bool isTv,
  }) {
    final items = <_DiscoverTitleItem>[];
    for (final raw in list) {
      if (raw is! Map) continue;
      final rawMap = Map<String, dynamic>.from(raw);
      if (!ParentalControlService.instance.isAdultUnlocked &&
          ParentalControlService.instance.isAdultTmdbItem(rawMap)) {
        continue;
      }
      final id = (raw['id'] ?? '').toString().trim();
      if (id.isEmpty) continue;

      final mediaTypeRaw = (raw['media_type'] ?? '').toString().toLowerCase();
      final effectiveTv =
          mediaTypeRaw == 'tv' || (mediaTypeRaw.isEmpty && isTv);
      final canonicalTitle = (effectiveTv
              ? (raw['name'] ?? raw['original_name'] ?? '')
              : (raw['title'] ?? raw['original_title'] ?? ''))
          .toString()
          .trim();
      if (canonicalTitle.isEmpty) continue;

      final originalTitle = (effectiveTv
              ? (raw['original_name'] ?? '')
              : (raw['original_title'] ?? ''))
          .toString()
          .trim();
      final origLang = (raw['original_language'] ?? '').toString().trim();
      final releaseDate = (effectiveTv
              ? (raw['first_air_date'] ?? '')
              : (raw['release_date'] ?? ''))
          .toString()
          .trim();
      final yearMatch = RegExp(r'\b(19|20)\d{2}\b').firstMatch(releaseDate);
      final releaseYear = yearMatch?.group(0) ?? '';
      final voteAvg = (raw['vote_average'] as num?)?.toDouble() ?? 0.0;
      final rating = voteAvg > 0 ? voteAvg.toStringAsFixed(1) : '';
      final posterPath = (raw['poster_path'] ?? '').toString().trim();
      final backdropPath = (raw['backdrop_path'] ?? '').toString().trim();
      final posterUrl = posterPath.isNotEmpty
          ? 'https://image.tmdb.org/t/p/w342$posterPath'
          : '';
      final backdropUrl = backdropPath.isNotEmpty
          ? 'https://image.tmdb.org/t/p/w780$backdropPath'
          : posterUrl;

      items.add(
        _DiscoverTitleItem(
          tmdbId: id,
          mediaType: effectiveTv ? 'series' : 'movie',
          canonicalTitle: canonicalTitle,
          originalTitle: originalTitle,
          originalLanguage: origLang,
          releaseDate: releaseDate,
          releaseYear: releaseYear,
          rating: rating,
          voteAverage: voteAvg,
          adult: raw['adult'] == true,
          synopsis: (raw['overview'] ?? '').toString().trim(),
          posterUrl: posterUrl,
          backdropUrl: backdropUrl,
        ),
      );
    }
    return items;
  }

  void _probeVisibleItems(List<_DiscoverTitleItem> items,
      {bool forceRefresh = false}) {
    for (final item in items.take(24)) {
      unawaited(
        DiscoverStreamProbeService.instance.probeTitle(
          tmdbId: item.tmdbId,
          mediaType: item.mediaType,
          canonicalTitle: item.canonicalTitle,
          originalTitle: item.originalTitle,
          releaseYear: item.releaseYear,
          forceRefresh: forceRefresh,
        ),
      );
    }
  }

  List<_DiscoverTitleItem> get _displayedItems {
    if (!_playableNowOnly) return _results;
    final probeSvc = DiscoverStreamProbeService.instance;
    final withStreams = <_DiscoverTitleItem>[];
    final checking = <_DiscoverTitleItem>[];
    for (final item in _results) {
      final probe = probeSvc.getCached(item.mediaType, item.tmdbId);
      if (probe != null && probe.hasStreams) {
        withStreams.add(item);
      } else if (probe == null || probe.isProbing) {
        checking.add(item);
      }
    }
    return [...withStreams, ...checking];
  }

  String _activeFilterSummaryText() {
    final parts = <String>[
      _isTvMode ? 'TV Series' : 'Movies',
      if (_selectedGenre.id != 'all') _selectedGenre.label,
      if (_selectedProvider != null) _selectedProvider!.name,
      if (_selectedLanguage.code != 'all') _selectedLanguage.label,
      if (_selectedYear.id != 'all') _selectedYear.label,
      if (_selectedScore.id != 'all') 'Rating ${_selectedScore.label}',
      if (_selectedMaturity != null) _selectedMaturity!.label,
      if (_selectedSort.id != 'popularity') 'Sort: ${_selectedSort.label}',
      if (_playableNowOnly) 'Playable Now',
    ];
    return parts.join(' • ');
  }

  Future<void> _openUnifiedDetailModal(_DiscoverTitleItem item) async {
    unawaited(
      DiscoverStreamProbeService.instance.probeTitle(
        tmdbId: item.tmdbId,
        mediaType: item.mediaType,
        canonicalTitle: item.canonicalTitle,
        originalTitle: item.originalTitle,
        releaseYear: item.releaseYear,
        prioritize: true,
      ),
    );
    await showFloxDialogWithFocusRestore<void>(
      context: context,
      builder: (dialogCtx) => _DiscoverUnifiedDetailModal(
        item: item,
        onOpenFullDetails: () {
          Navigator.of(dialogCtx).pop();
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => FloxDetailsScreen(
                mediaId: item.tmdbId,
                mediaType: item.mediaType,
                initialTitle: item.canonicalTitle,
                initialMeta: item.metaSummary,
                initialSynopsis: item.synopsis,
                initialBackdropUrl:
                    item.backdropUrl.isNotEmpty ? item.backdropUrl : item.posterUrl,
                initialRating: item.rating,
              ),
            ),
          );
        },
      ),
    );
  }

  int _gridColumnsForWidth(double width) {
    if (width >= 1360) return 6;
    if (width >= 1080) return 5;
    if (width >= 780) return 4;
    if (width >= 540) return 3;
    return 2;
  }

  @override
  Widget build(BuildContext context) {
    final displayed = _displayedItems;
    final probeSvc = DiscoverStreamProbeService.instance;
    final playableCount = _results
        .where((e) =>
            probeSvc.getCached(e.mediaType, e.tmdbId)?.hasStreams ?? false)
        .length;

    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final cols = _gridColumnsForWidth(constraints.maxWidth);
            final horizontalPad = constraints.maxWidth >= 900 ? 28.0 : 16.0;

            return CustomScrollView(
              controller: _mainScrollCtrl,
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                      horizontalPad, 20, horizontalPad, 12),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'Discover',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: FloxTypography.screenTitleSize,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(width: 12),
                            if (_isLoading)
                              const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: _accentCyan,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        // Row 1: Media Type
                        _buildFilterRow(
                          label: 'Type',
                          children: [
                            _DiscoverFilterPill(
                              focusNode: _firstFilterNode,
                              autofocus: true,
                              icon: Icons.movie_rounded,
                              label: 'Movies',
                              selected: !_isTvMode,
                              onTap: () => _selectMediaType(false),
                            ),
                            _DiscoverFilterPill(
                              icon: Icons.tv_rounded,
                              label: 'TV Series',
                              selected: _isTvMode,
                              onTap: () => _selectMediaType(true),
                            ),
                          ],
                        ),
                        // Row 2: Genre
                        _buildFilterRow(
                          label: 'Genre',
                          children: [
                            for (final g in _genreOptions.where((g) =>
                                ParentalControlService.instance.isAdultUnlocked ||
                                (!g.includeAdult &&
                                    !ParentalControlService.instance
                                        .isAdultLabel(g.label))))
                              _DiscoverFilterPill(
                                label: g.label,
                                selected: _selectedGenre.id == g.id,
                                onTap: () => _selectGenre(g),
                              ),
                          ],
                        ),
                        // Row 3: OTT Provider / Network
                        _buildFilterRow(
                          label: 'OTT',
                          children: [
                            _DiscoverFilterPill(
                              label: 'All Providers',
                              selected: _selectedProvider == null,
                              onTap: () => _selectProvider(null),
                            ),
                            for (final svc in _ottProviders)
                              _DiscoverFilterPill(
                                label: svc.name,
                                selected: _selectedProvider?.id == svc.id,
                                onTap: () => _selectProvider(svc),
                              ),
                          ],
                        ),
                        // Row 4: Language
                        _buildFilterRow(
                          label: 'Language',
                          children: [
                            for (final lang in _languageOptions)
                              _DiscoverFilterPill(
                                label: lang.label,
                                selected: _selectedLanguage.code == lang.code,
                                onTap: () => _selectLanguage(lang),
                              ),
                          ],
                        ),
                        // Row 5: Release Year
                        _buildFilterRow(
                          label: 'Year',
                          children: [
                            for (final yr in _yearOptions)
                              _DiscoverFilterPill(
                                label: yr.label,
                                selected: _selectedYear.id == yr.id,
                                onTap: () => _selectYear(yr),
                              ),
                          ],
                        ),
                        // Row 6: Rating & Maturity (Score + Maturity combinable)
                        _buildFilterRow(
                          label: 'Rating',
                          children: [
                            _DiscoverFilterPill(
                              label: 'All',
                              selected: _selectedScore.id == 'all' &&
                                  _selectedMaturity == null,
                              onTap: _clearRatingAndMaturity,
                            ),
                            for (final s in _scoreOptions.skip(1))
                              _DiscoverFilterPill(
                                icon: Icons.star_rounded,
                                label: s.label,
                                selected: _selectedScore.id == s.id,
                                onTap: () => _selectScore(s),
                              ),
                            for (final m in _maturityOptions.where((m) =>
                                ParentalControlService.instance.isAdultUnlocked ||
                                (!m.includeAdult &&
                                    !ParentalControlService.instance
                                        .isAdultLabel(m.label))))
                              _DiscoverFilterPill(
                                label: m.label,
                                selected: _selectedMaturity?.id == m.id,
                                onTap: () => _selectMaturity(m),
                              ),
                          ],
                        ),
                        // Row 7: Sort
                        _buildFilterRow(
                          label: 'Sort',
                          children: [
                            for (final sort in _sortOptions)
                              _DiscoverFilterPill(
                                label: sort.label,
                                selected: _selectedSort.id == sort.id,
                                onTap: () => _selectSort(sort),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        // Compact Active-Filter Summary Bar
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xFF101622),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: FocusTraversalGroup(
                            policy: OrderedTraversalPolicy(),
                            child: Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '${displayed.length} titles • $playableCount playable',
                                  style: const TextStyle(
                                    color: _accentCyan,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  _activeFilterSummaryText(),
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                _DiscoverFilterPill(
                                  icon: _playableNowOnly
                                      ? Icons.play_circle_filled_rounded
                                      : Icons.play_circle_outline_rounded,
                                  label: 'Playable Now',
                                  selected: _playableNowOnly,
                                  compact: true,
                                  onTap: () => setState(
                                    () => _playableNowOnly = !_playableNowOnly,
                                  ),
                                ),
                                _DiscoverFilterPill(
                                  icon: Icons.refresh_rounded,
                                  label: 'Refresh Streams',
                                  selected: false,
                                  compact: true,
                                  onTap: () {
                                    DiscoverStreamProbeService.instance
                                        .clearSessionCache();
                                    _probeVisibleItems(_results,
                                        forceRefresh: true);
                                  },
                                ),
                                if (_hasActiveFilters)
                                  _DiscoverFilterPill(
                                    icon: Icons.restart_alt_rounded,
                                    label: 'Reset Filters',
                                    selected: false,
                                    compact: true,
                                    onTap: _resetFilters,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_errorMessage != null && displayed.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.error_outline_rounded,
                                color: Colors.white54, size: 42),
                            const SizedBox(height: 12),
                            Text(
                              _errorMessage!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  color: Colors.white70, fontSize: 14),
                            ),
                            const SizedBox(height: 14),
                            _DiscoverFilterPill(
                              icon: Icons.refresh_rounded,
                              label: 'Retry',
                              selected: false,
                              onTap: () => _scheduleQuery(immediate: true),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else if (!_isLoading && displayed.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.filter_list_off_rounded,
                                color: Colors.white38, size: 42),
                            const SizedBox(height: 12),
                            Text(
                              _playableNowOnly
                                  ? 'No titles with live streams matched yet. Try disabling Playable Now or adjusting filters.'
                                  : 'No titles matched this filter combination.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  color: Colors.white70, fontSize: 14),
                            ),
                            const SizedBox(height: 14),
                            _DiscoverFilterPill(
                              icon: Icons.restart_alt_rounded,
                              label: 'Reset Filters',
                              selected: false,
                              onTap: _resetFilters,
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                        horizontalPad, 6, horizontalPad, 24),
                    sliver: SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        mainAxisSpacing: 14,
                        crossAxisSpacing: 14,
                        childAspectRatio: 0.56,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, idx) {
                          final item = displayed[idx];
                          final probe =
                              probeSvc.getCached(item.mediaType, item.tmdbId);
                          return _DiscoverPosterCard(
                            item: item,
                            probeResult: probe,
                            onFocused: () {
                              unawaited(
                                DiscoverStreamProbeService.instance.probeTitle(
                                  tmdbId: item.tmdbId,
                                  mediaType: item.mediaType,
                                  canonicalTitle: item.canonicalTitle,
                                  originalTitle: item.originalTitle,
                                  releaseYear: item.releaseYear,
                                  prioritize: true,
                                ),
                              );
                            },
                            onTap: () => _openUnifiedDetailModal(item),
                          );
                        },
                        childCount: displayed.length,
                      ),
                    ),
                  ),
                if (!_isLoading && _currentPage < _totalPages)
                  SliverPadding(
                    padding: const EdgeInsets.only(bottom: 32),
                    sliver: SliverToBoxAdapter(
                      child: Center(
                        child: _isLoadingMore
                            ? const CircularProgressIndicator(
                                color: _accentCyan)
                            : _DiscoverFilterPill(
                                icon: Icons.expand_more_rounded,
                                label:
                                    'Load More (Page ${_currentPage + 1} of $_totalPages)',
                                selected: false,
                                onTap: () => unawaited(
                                  _executeDiscoverQuery(
                                    page: _currentPage + 1,
                                    append: true,
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildFilterRow({
    required String label,
    required List<Widget> children,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: const TextStyle(
                color: Colors.white60,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Expanded(
            child: SizedBox(
              height: 36,
              child: FocusTraversalGroup(
                policy: OrderedTraversalPolicy(),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: children.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, idx) => children[idx],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DiscoverPosterCard extends StatefulWidget {
  final _DiscoverTitleItem item;
  final DiscoverStreamProbeResult? probeResult;
  final VoidCallback onFocused;
  final VoidCallback onTap;

  const _DiscoverPosterCard({
    required this.item,
    required this.probeResult,
    required this.onFocused,
    required this.onTap,
  });

  @override
  State<_DiscoverPosterCard> createState() => _DiscoverPosterCardState();
}

class _DiscoverPosterCardState extends State<_DiscoverPosterCard> {
  bool _focused = false;
  bool _hovered = false;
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
    unawaited(
      showFloxPosterActionModal(
        context: context,
        item: FloxWatchlistItem(
          tmdbId: item.tmdbId,
          mediaType: item.mediaType,
          title: item.canonicalTitle,
          posterPath: img,
          releaseYear: item.releaseYear,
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

  Widget _buildAvailabilityBadge() {
    final probe = widget.probeResult;
    if (probe == null || probe.isProbing) {
      return _badgePill(
        text: 'Checking...',
        bgColor: const Color(0xCC1E293B),
        textColor: Colors.white70,
        borderColor: Colors.white24,
      );
    }
    if (!probe.hasStreams) {
      return _badgePill(
        text: 'No Streams',
        bgColor: const Color(0xCC18181B),
        textColor: Colors.white54,
        borderColor: Colors.white12,
      );
    }
    final topBadges = probe.sourceBadges.take(2).join(' · ');
    final label = topBadges.isNotEmpty
        ? '$topBadges (${probe.streamCount})'
        : '${probe.streamCount} Streams';
    return _badgePill(
      text: label,
      bgColor: const Color(0xD9064E3B),
      textColor: const Color(0xFF6EE7B7),
      borderColor: const Color(0xFF10B981),
    );
  }

  Widget _badgePill({
    required String text,
    required Color bgColor,
    required Color textColor,
    required Color borderColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: borderColor, width: 1),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: textColor,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final img = item.posterUrl.isNotEmpty ? item.posterUrl : item.backdropUrl;
    final highlighted = _focused || _hovered;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        setState(() => _hovered = true);
        setWebPosterContextMenuSuppressed(true);
      },
      onExit: (_) {
        setState(() => _hovered = false);
        setWebPosterContextMenuSuppressed(false);
      },
      child: GestureDetector(
        onLongPress: _openPosterActions,
        onSecondaryTapDown: (_) => _openPosterActions(),
        child: FloxTvFocusable(
          onFocusChange: (f) {
            if (f) {
              widget.onFocused();
            } else {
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
            scale: _focused ? 1.05 : (_hovered ? 1.02 : 1.0),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 100),
              decoration: BoxDecoration(
                color: const Color(0xFF121826),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _focused
                      ? const Color(0xFF00E5FF)
                      : (_hovered ? Colors.white54 : Colors.white12),
                  width: _focused ? 2.5 : 1.2,
                ),
                boxShadow: highlighted
                    ? [
                        BoxShadow(
                          color: const Color(0xFF00E5FF)
                              .withValues(alpha: _focused ? 0.42 : 0.18),
                          blurRadius: _focused ? 14 : 8,
                        ),
                      ]
                    : null,
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (img.isNotEmpty)
                          Image.network(
                            img,
                            fit: BoxFit.cover,
                            cacheWidth: 320,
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
                          left: 6,
                          right: 34,
                          child: Align(
                            alignment: Alignment.topLeft,
                            child: _buildAvailabilityBadge(),
                          ),
                        ),
                        Positioned(
                          top: 6,
                          right: 6,
                          child: FloxPosterOverflowButton(
                            onTap: _openPosterActions,
                          ),
                        ),
                        if (item.adult)
                          Positioned(
                            bottom: 6,
                            left: 6,
                            child: _badgePill(
                              text: '18+',
                              bgColor: const Color(0xDD991B1B),
                              textColor: Colors.white,
                              borderColor: const Color(0xFFEF4444),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Container(
                    color: const Color(0xFF0E131E),
                    padding: const EdgeInsets.fromLTRB(8, 7, 8, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          item.canonicalTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (item.hasDistinctOriginalTitle)
                          Text(
                            item.originalTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            if (item.releaseYear.isNotEmpty)
                              Text(
                                item.releaseYear,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            if (item.releaseYear.isNotEmpty &&
                                item.rating.isNotEmpty)
                              const Text(
                                ' • ',
                                style: TextStyle(
                                    color: Colors.white38, fontSize: 10.5),
                              ),
                            if (item.rating.isNotEmpty)
                              Text(
                                '★ ${item.rating}',
                                style: const TextStyle(
                                  color: Color(0xFFFBBF24),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                          ],
                        ),
                      ],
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

class _DiscoverUnifiedDetailModal extends StatefulWidget {
  final _DiscoverTitleItem item;
  final VoidCallback onOpenFullDetails;

  const _DiscoverUnifiedDetailModal({
    required this.item,
    required this.onOpenFullDetails,
  });

  @override
  State<_DiscoverUnifiedDetailModal> createState() =>
      _DiscoverUnifiedDetailModalState();
}

class _DiscoverUnifiedDetailModalState
    extends State<_DiscoverUnifiedDetailModal> {
  bool _inWatchlist = false;
  bool _resolvingStream = false;
  String? _playStatus;

  @override
  void initState() {
    super.initState();
    _syncWatchlist();
    FloxWatchlistRepository.instance.addListener(_syncWatchlist);
    DiscoverStreamProbeService.instance.addListener(_onProbeChanged);
    if (!FloxWatchlistRepository.instance.isLoaded) {
      unawaited(FloxWatchlistRepository.instance.load());
    }
  }

  @override
  void dispose() {
    FloxWatchlistRepository.instance.removeListener(_syncWatchlist);
    DiscoverStreamProbeService.instance.removeListener(_onProbeChanged);
    super.dispose();
  }

  void _syncWatchlist() {
    final normType =
        FloxWatchlistItem.normalizeMediaType(widget.item.mediaType);
    final next = FloxWatchlistRepository.instance
        .contains(widget.item.tmdbId, normType);
    if (mounted && next != _inWatchlist) {
      setState(() => _inWatchlist = next);
    }
  }

  void _onProbeChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _toggleWatchlist() async {
    final item = widget.item;
    final img = item.posterUrl.isNotEmpty ? item.posterUrl : item.backdropUrl;
    final added = await FloxWatchlistRepository.instance.toggleItem(
      FloxWatchlistItem(
        tmdbId: item.tmdbId,
        mediaType: item.mediaType,
        title: item.canonicalTitle,
        posterPath: img,
        releaseYear: item.releaseYear,
        addedAt: DateTime.now().toUtc(),
      ),
    );
    if (!mounted) return;
    setState(() => _inWatchlist = added);
  }

  Future<void> _playCandidate(
    FloxUnifiedStreamCandidate candidate,
    DiscoverStreamProbeResult? probe,
  ) async {
    if (_resolvingStream) return;
    setState(() {
      _resolvingStream = true;
      _playStatus = 'Preparing stream...';
    });
    try {
      String playUrl = candidate.url.trim();
      if (candidate.needsDebridResolution || playUrl.isEmpty) {
        final target =
            playUrl.startsWith('magnet:') ? playUrl : candidate.infoHash;
        final configured = FloxSettingsStore.configuredDebridConnections;
        for (final conn in configured) {
          final resolved =
              await FloxPlaybackProviderService.resolveMagnetViaProvider(
            providerId: conn.id,
            magnetOrHash: target,
            fileIdx: candidate.fileIdx,
          );
          if (resolved != null && resolved.isNotEmpty) {
            playUrl = resolved;
            break;
          }
        }
      }
      if (!mounted) return;
      if (playUrl.isEmpty || playUrl.startsWith('magnet:')) {
        setState(() {
          _resolvingStream = false;
          _playStatus = 'Could not resolve direct stream URL.';
        });
        return;
      }

      setState(() {
        _resolvingStream = false;
        _playStatus = null;
      });
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => FloxPlayerScreen(
            title: widget.item.canonicalTitle,
            subtitle: '${candidate.providerName} • ${widget.item.releaseYear}',
            streamUrl: playUrl,
            mediaId: widget.item.tmdbId,
            imdbId: probe?.imdbId ?? '',
            mediaType: widget.item.mediaType,
            httpHeaders: candidate.httpHeaders,
            posterUrl: widget.item.posterUrl,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _resolvingStream = false;
        _playStatus = 'Playback error: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final probe = DiscoverStreamProbeService.instance
        .getCached(item.mediaType, item.tmdbId);
    final streams = probe?.streams ?? const <FloxUnifiedStreamCandidate>[];

    return Dialog(
      backgroundColor: const Color(0xFF0D111A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Colors.white24),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 640),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (item.posterUrl.isNotEmpty)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.network(
                        item.posterUrl,
                        width: 90,
                        height: 135,
                        fit: BoxFit.cover,
                      ),
                    ),
                  if (item.posterUrl.isNotEmpty) const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.canonicalTitle,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        if (item.hasDistinctOriginalTitle) ...[
                          const SizedBox(height: 2),
                          Text(
                            'Original: ${item.originalTitle}',
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Text(
                          [
                            if (item.releaseYear.isNotEmpty) item.releaseYear,
                            item.mediaType == 'series' ? 'TV Series' : 'Movie',
                            if (item.rating.isNotEmpty) '★ ${item.rating}',
                            if (probe?.imdbId != null) probe!.imdbId!,
                            'TMDB ${item.tmdbId}',
                          ].join(' • '),
                          style: const TextStyle(
                            color: Color(0xFF00E5FF),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (item.synopsis.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            item.synopsis,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12.5,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  _DiscoverFilterPill(
                    autofocus: true,
                    icon: _inWatchlist
                        ? Icons.bookmark_added_rounded
                        : Icons.bookmark_add_outlined,
                    label: _inWatchlist ? 'In Watchlist' : 'Add to Watchlist',
                    selected: _inWatchlist,
                    onTap: () => unawaited(_toggleWatchlist()),
                  ),
                  _DiscoverFilterPill(
                    icon: Icons.open_in_new_rounded,
                    label: 'Full Details',
                    selected: false,
                    onTap: widget.onOpenFullDetails,
                  ),
                  _DiscoverFilterPill(
                    icon: Icons.refresh_rounded,
                    label: 'Refresh Streams',
                    selected: false,
                    onTap: () => unawaited(
                      DiscoverStreamProbeService.instance.probeTitle(
                        tmdbId: item.tmdbId,
                        mediaType: item.mediaType,
                        canonicalTitle: item.canonicalTitle,
                        originalTitle: item.originalTitle,
                        releaseYear: item.releaseYear,
                        imdbId: probe?.imdbId,
                        prioritize: true,
                        forceRefresh: true,
                      ),
                    ),
                  ),
                  _DiscoverFilterPill(
                    icon: Icons.close_rounded,
                    label: 'Close',
                    selected: false,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Text(
                    probe == null || probe.isProbing
                        ? 'Probing Live Streams...'
                        : 'Live Playable Streams (${streams.length})',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (probe == null || probe.isProbing || _resolvingStream) ...[
                    const SizedBox(width: 10),
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFF00E5FF),
                      ),
                    ),
                  ],
                  if (_playStatus != null) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _playStatus!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Color(0xFFFBBF24), fontSize: 12),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: streams.isEmpty
                    ? Center(
                        child: Text(
                          probe == null || probe.isProbing
                              ? 'Checking IPTV VOD, Jellyfin, Emby, Stremio, Real-Debrid, TorBox & Easynews...'
                              : 'No direct streams found for "${item.canonicalTitle}". Try Full Details or Refresh Streams.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: Colors.white54, fontSize: 13),
                        ),
                      )
                    : ListView.separated(
                        itemCount: streams.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (ctx, idx) {
                          final s = streams[idx];
                          return FloxTvFocusable(
                            onTap: () => unawaited(_playCandidate(s, probe)),
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: const Color(0xFF131A29),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.white12),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.play_arrow_rounded,
                                      color: Color(0xFF00E5FF), size: 22),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${s.providerName} • ${s.title}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        if (s.description.isNotEmpty)
                                          Text(
                                            s.description,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white60,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (s.qualityBadges.isNotEmpty)
                                    Text(
                                      s.qualityBadges.take(2).join(' '),
                                      style: const TextStyle(
                                        color: Color(0xFF6EE7B7),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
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
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final highlighted = _focused || _hovered;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: FloxTvFocusable(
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
              horizontal: widget.compact ? 11 : 13,
              vertical: widget.compact ? 5 : 6,
            ),
            decoration: BoxDecoration(
              color: _focused
                  ? const Color(0xFF1A2639)
                  : widget.selected
                      ? const Color(0xFF192739)
                      : (_hovered
                          ? const Color(0xFF172030)
                          : const Color(0xEB141923)),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _focused
                    ? const Color(0xFF00E5FF)
                    : widget.selected
                        ? const Color(0xFF00E5FF).withValues(alpha: 0.8)
                        : (highlighted ? Colors.white54 : Colors.white24),
                width: _focused ? 2.5 : 1.4,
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
    );
  }
}
