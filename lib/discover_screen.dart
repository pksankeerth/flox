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
import 'services/flox_nav_shell.dart';
import 'services/media_taxonomy.dart';
import 'services/ott_catalog_repository.dart';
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

enum _MaturityTier {
  kidsAll,
  pgFamily,
  teen1316,
  mature17Plus,
  unrated,
}

_MaturityTier _normalizeCertificationToTier(String rawCert) {
  final c = rawCert.trim().toUpperCase();
  if (c.isEmpty || c == 'NR' || c == 'UNRATED' || c == 'NOT RATED') {
    return _MaturityTier.unrated;
  }
  const kidsTokens = <String>{
    'G',
    'TV-Y',
    'TV-G',
    'U',
    'AL',
    '0',
    'ALL',
    'KIDS',
    'TP',
  };
  if (kidsTokens.contains(c)) return _MaturityTier.kidsAll;

  const pgTokens = <String>{
    'PG',
    'TV-Y7',
    'TV-Y7-FV',
    'TV-PG',
    'U/A 7+',
    'UA 7+',
    '7',
    '7+',
    '6',
  };
  if (pgTokens.contains(c)) return _MaturityTier.pgFamily;

  const teenTokens = <String>{
    'PG-13',
    'TV-14',
    'U/A 13+',
    'UA 13+',
    'U/A 16+',
    'UA 16+',
    'UA',
    'U/A',
    '12',
    '12A',
    '13',
    '13+',
    '14',
    '15',
    '16',
    '16+',
  };
  if (teenTokens.contains(c)) return _MaturityTier.teen1316;

  const matureTokens = <String>{
    'R',
    'TV-MA',
    'NC-17',
    'A',
    '18',
    '18+',
    '21',
    '21+',
    'X',
    'XXX',
    'MA15+',
    'R18+',
    'ADULT',
  };
  if (matureTokens.contains(c)) return _MaturityTier.mature17Plus;

  if (c.contains('18') || c.contains('21') || c.contains('MA') || c.contains('NC-17')) {
    return _MaturityTier.mature17Plus;
  }
  if (c.contains('16') || c.contains('14') || c.contains('13') || c.contains('12') || c.contains('15')) {
    return _MaturityTier.teen1316;
  }
  if (c.contains('7') || c.contains('PG')) {
    return _MaturityTier.pgFamily;
  }
  return _MaturityTier.unrated;
}

class _DiscoverMaturityOption {
  final String id;
  final String label;
  final _MaturityTier tier;
  final bool includeAdult;

  const _DiscoverMaturityOption({
    required this.id,
    required this.label,
    required this.tier,
    this.includeAdult = false,
  });

  List<(String country, String certQuery)> get movieRegionQueries {
    switch (tier) {
      case _MaturityTier.kidsAll:
        return const [('US', 'G'), ('IN', 'U'), ('GB', 'U')];
      case _MaturityTier.pgFamily:
        return const [('US', 'PG'), ('IN', 'U|UA'), ('GB', 'PG')];
      case _MaturityTier.teen1316:
        return const [('US', 'PG-13'), ('IN', 'UA'), ('GB', '12A|15')];
      case _MaturityTier.mature17Plus:
        return const [('US', 'R|NC-17'), ('IN', 'A'), ('GB', '18')];
      case _MaturityTier.unrated:
        return const [('US', 'NR')];
    }
  }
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
    final cat = FloxMediaTaxonomy.classify(
      mediaType: mediaType,
      title: canonicalTitle,
    );
    final parts = <String>[
      if (releaseYear.isNotEmpty) releaseYear,
      cat.cardBadge,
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

class _FloxDiscoverScreenState extends State<FloxDiscoverScreen>
    with RouteAware {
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
    _DiscoverScoreOption(id: 'all', label: 'All'),
    _DiscoverScoreOption(id: '5+', label: '★ 5+', minVoteAverage: 5.0),
    _DiscoverScoreOption(id: '6+', label: '★ 6+', minVoteAverage: 6.0),
    _DiscoverScoreOption(id: '7+', label: '★ 7+', minVoteAverage: 7.0),
    _DiscoverScoreOption(id: '7.5+', label: '★ 7.5+', minVoteAverage: 7.5),
    _DiscoverScoreOption(id: '8+', label: '★ 8+', minVoteAverage: 8.0),
    _DiscoverScoreOption(id: '8.5+', label: '★ 8.5+', minVoteAverage: 8.5),
    _DiscoverScoreOption(id: '9+', label: '★ 9+', minVoteAverage: 9.0),
  ];

  static const List<_DiscoverMaturityOption> _maturityOptions = [
    // Always Visible
    _DiscoverMaturityOption(
      id: 'kids_family',
      label: 'Kids & Family (G • TV-Y • TV-G • U)',
      tier: _MaturityTier.kidsAll,
    ),
    _DiscoverMaturityOption(id: 'g', label: 'G', tier: _MaturityTier.kidsAll),
    _DiscoverMaturityOption(id: 'tvy', label: 'TV-Y', tier: _MaturityTier.kidsAll),
    _DiscoverMaturityOption(id: 'tvy7', label: 'TV-Y7', tier: _MaturityTier.pgFamily),
    _DiscoverMaturityOption(id: 'tvg', label: 'TV-G', tier: _MaturityTier.kidsAll),
    _DiscoverMaturityOption(id: 'u', label: 'U', tier: _MaturityTier.kidsAll),
    _DiscoverMaturityOption(id: 'ua7', label: 'U/A 7+', tier: _MaturityTier.pgFamily),
    _DiscoverMaturityOption(id: 'pg', label: 'PG', tier: _MaturityTier.pgFamily),
    _DiscoverMaturityOption(id: 'tvpg', label: 'TV-PG', tier: _MaturityTier.pgFamily),
    _DiscoverMaturityOption(id: 'pg13', label: 'PG-13', tier: _MaturityTier.teen1316),
    _DiscoverMaturityOption(id: 'tv14', label: 'TV-14', tier: _MaturityTier.teen1316),
    _DiscoverMaturityOption(id: 'ua13', label: 'U/A 13+', tier: _MaturityTier.teen1316),
    _DiscoverMaturityOption(id: '12_12a', label: '12 / 12A', tier: _MaturityTier.teen1316),
    _DiscoverMaturityOption(id: '14_15', label: '14 / 15', tier: _MaturityTier.teen1316),
    _DiscoverMaturityOption(id: 'ua16', label: 'U/A 16+', tier: _MaturityTier.teen1316),
    // PIN-Locked Only (ParentalControlService.instance.isAdultUnlocked == true)
    _DiscoverMaturityOption(
      id: 'r',
      label: 'R',
      tier: _MaturityTier.mature17Plus,
      includeAdult: true,
    ),
    _DiscoverMaturityOption(
      id: 'tvma',
      label: 'TV-MA',
      tier: _MaturityTier.mature17Plus,
      includeAdult: true,
    ),
    _DiscoverMaturityOption(
      id: 'nc17',
      label: 'NC-17',
      tier: _MaturityTier.mature17Plus,
      includeAdult: true,
    ),
    _DiscoverMaturityOption(
      id: 'a',
      label: 'A',
      tier: _MaturityTier.mature17Plus,
      includeAdult: true,
    ),
    _DiscoverMaturityOption(
      id: '18_plus',
      label: '18 / 18+',
      tier: _MaturityTier.mature17Plus,
      includeAdult: true,
    ),
    _DiscoverMaturityOption(
      id: '21',
      label: '21',
      tier: _MaturityTier.mature17Plus,
      includeAdult: true,
    ),
    _DiscoverMaturityOption(
      id: 'xxx',
      label: 'X / XXX',
      tier: _MaturityTier.mature17Plus,
      includeAdult: true,
    ),
    _DiscoverMaturityOption(
      id: 'nr',
      label: 'NR / Unrated',
      tier: _MaturityTier.unrated,
      includeAdult: true,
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
    _DiscoverSortOption(
      id: 'classic',
      label: 'Classic / Older',
      movieSortBy: 'primary_release_date.asc',
      tvSortBy: 'first_air_date.asc',
    ),
  ];

  // Dynamic cache of Indian OTT provider IDs resolved from TMDB
  static final Map<String, List<int>> _dynamicIndianProviderIds = {};
  static bool _indianProvidersResolved = false;

  // Session cache for TV content ratings (tmdbId -> normalized tier)
  static final Map<String, _MaturityTier> _tvCertCache = {};

  // Cumulative Filter States
  FloxMediaCategory _selectedCategory = FloxMediaCategory.all; // Type
  _DiscoverGenreOption _selectedGenre = _genreOptions.first; // Genre
  FloxStreamingServiceSpec? _selectedProvider; // OTT (null = All)
  FloxCountryOption _selectedCountry = FloxCountryCatalog.allCountries; // Country
  _DiscoverLanguageOption _selectedLanguage = _languageOptions.first; // Language
  _DiscoverYearOption _selectedYear = _yearOptions.first; // Year
  _DiscoverScoreOption _selectedScore = _scoreOptions.first; // Score
  _DiscoverMaturityOption? _selectedMaturity; // Maturity
  _DiscoverSortOption _selectedSort = _sortOptions.first; // Sort

  bool _playableNowOnly = false;
  bool _isLoading = false;
  bool _isLoadingMore = false;
  String? _errorMessage;
  int _currentPage = 1;
  int _totalPages = 1;
  int _totalResults = 0;
  int _playableAutoDeepenCount = 0;
  List<_DiscoverTitleItem> _results = const [];

  Timer? _debounceTimer;
  int _requestSeq = 0;
  http.Client? _activeClient;
  ModalRoute<void>? _subscribedRoute;

  final FocusNode _firstFilterNode =
      FocusNode(debugLabel: 'discover_first_filter');
  final ScrollController _mainScrollCtrl = ScrollController();

  bool get _hasActiveFilters =>
      _selectedCategory != FloxMediaCategory.all ||
      _selectedGenre.id != 'all' ||
      _selectedProvider != null ||
      _selectedCountry.code != 'ALL' ||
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

  bool _isAtFirstDiscoverItem() {
    final nearTop = !_mainScrollCtrl.hasClients || _mainScrollCtrl.offset <= 24;
    return nearTop && _firstFilterNode.hasFocus;
  }

  void _focusFirstDiscoverItem() {
    if (_mainScrollCtrl.hasClients && _mainScrollCtrl.offset > 0) {
      _mainScrollCtrl.animateTo(
        0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
      );
    }
    if (_firstFilterNode.canRequestFocus) {
      _firstFilterNode.requestFocus();
    }
  }

  @override
  void initState() {
    super.initState();
    FloxNavShell.instance.registerTopLevelFocusAnchor(
      isAtFirstItem: _isAtFirstDiscoverItem,
      focusFirstItem: _focusFirstDiscoverItem,
    );
    DiscoverStreamProbeService.instance.addListener(_onProbeUpdated);
    ParentalControlService.instance.isAdultUnlockedNotifier
        .addListener(_onParentalChanged);
    unawaited(FloxWatchProviderCatalog.ensureProviderLogosLoaded());
    _mainScrollCtrl.addListener(_onMainScroll);
    _bootstrap();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _firstFilterNode.canRequestFocus) {
        _firstFilterNode.requestFocus();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null && route != _subscribedRoute) {
      if (_subscribedRoute != null) {
        floxRouteObserver.unsubscribe(this);
      }
      _subscribedRoute = route;
      floxRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didPopNext() {
    // Returning from Details or Player: preserve active Discover filters & results.
  }

  @override
  void didPop() {
    // Exiting Discover: reset filters back to All.
    _resetFiltersStateOnly();
  }

  void _onMainScroll() {
    if (!_mainScrollCtrl.hasClients || _isLoading || _isLoadingMore) return;
    if (_currentPage >= _totalPages) return;
    final pos = _mainScrollCtrl.position;
    if (pos.pixels >= pos.maxScrollExtent - 520) {
      unawaited(
        _executeDiscoverQuery(
          page: _currentPage + 1,
          append: true,
        ),
      );
    }
  }

  @override
  void dispose() {
    if (_subscribedRoute != null) {
      floxRouteObserver.unsubscribe(this);
      _subscribedRoute = null;
    }
    _mainScrollCtrl.removeListener(_onMainScroll);
    FloxNavShell.instance.clearTopLevelFocusAnchor(_focusFirstDiscoverItem);
    DiscoverStreamProbeService.instance.removeListener(_onProbeUpdated);
    ParentalControlService.instance.isAdultUnlockedNotifier
        .removeListener(_onParentalChanged);
    _debounceTimer?.cancel();
    _activeClient?.close();
    _firstFilterNode.dispose();
    _mainScrollCtrl.dispose();
    super.dispose();
  }

  void _onParentalChanged() {
    if (!mounted) return;
    final unlocked = ParentalControlService.instance.isAdultUnlocked;
    bool changed = false;
    if (!unlocked) {
      if (_selectedGenre.includeAdult ||
          ParentalControlService.instance.isAdultLabel(_selectedGenre.label)) {
        _selectedGenre = _genreOptions.first;
        changed = true;
      }
      if (_selectedMaturity != null &&
          (_selectedMaturity!.includeAdult ||
              _selectedMaturity!.tier == _MaturityTier.mature17Plus ||
              _selectedMaturity!.tier == _MaturityTier.unrated ||
              ParentalControlService.instance
                  .isAdultLabel(_selectedMaturity!.label))) {
        _selectedMaturity = null;
        changed = true;
      }
      if (_results.any((r) => r.adult)) {
        _results = _results.where((r) => !r.adult).toList();
      }
    }
    setState(() {});
    if (changed) {
      _scheduleQuery(immediate: true);
    }
  }

  void _onProbeUpdated() {
    if (mounted) {
      setState(() {});
    }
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

  void _selectCategory(FloxMediaCategory category) {
    if (_selectedCategory == category) return;
    setState(() {
      _selectedCategory = category;
      _playableAutoDeepenCount = 0;
      if (category == FloxMediaCategory.movies && _selectedGenre.forceTv) {
        _selectedGenre = _genreOptions.first;
      } else if (category == FloxMediaCategory.shows &&
          _selectedGenre.id == 'reality') {
        _selectedGenre = _genreOptions.first;
      }
    });
    _scheduleQuery();
  }

  void _selectGenre(_DiscoverGenreOption genre) {
    if (_selectedGenre.id == genre.id) return;
    setState(() {
      _selectedGenre = genre;
      _playableAutoDeepenCount = 0;
      if (genre.forceTv && _selectedCategory == FloxMediaCategory.movies) {
        _selectedCategory = FloxMediaCategory.shows;
      }
    });
    _scheduleQuery();
  }

  void _selectCountry(FloxCountryOption country) {
    if (_selectedCountry.code == country.code) return;
    setState(() {
      _selectedCountry = country;
      _playableAutoDeepenCount = 0;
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

  void _selectSort(_DiscoverSortOption sort) {
    if (_selectedSort.id == sort.id) return;
    setState(() => _selectedSort = sort);
    _scheduleQuery();
  }

  void _resetFiltersStateOnly() {
    _selectedCategory = FloxMediaCategory.all;
    _selectedGenre = _genreOptions.first;
    _selectedProvider = null;
    _selectedCountry = FloxCountryCatalog.allCountries;
    _selectedLanguage = _languageOptions.first;
    _selectedYear = _yearOptions.first;
    _selectedScore = _scoreOptions.first;
    _selectedMaturity = null;
    _selectedSort = _sortOptions.first;
    _playableNowOnly = false;
    _playableAutoDeepenCount = 0;
  }

  void _resetFilters() {
    setState(_resetFiltersStateOnly);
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

  Future<({List<_DiscoverTitleItem> items, int totalPages, int totalResults})>
      _fetchSingleTargetBatch({
    required http.Client client,
    required String apiKey,
    required bool isTv,
    required int targetPage,
    required FloxStreamingServiceSpec? provider,
    required int seq,
    required bool forceRefresh,
  }) async {
    final canUseTrendingEndpoint = _selectedSort.isTrending &&
        _selectedCategory == FloxMediaCategory.all &&
        _selectedGenre.id == 'all' &&
        provider == null &&
        _selectedCountry.code == 'ALL' &&
        _selectedLanguage.code == 'all' &&
        _selectedYear.id == 'all' &&
        _selectedScore.id == 'all' &&
        _selectedMaturity == null;

    late final String path;
    final qp = <String, String>{
      'language': 'en-US',
      'page': '$targetPage',
    };
    if (forceRefresh) {
      qp['_cb'] = '${DateTime.now().millisecondsSinceEpoch}';
    }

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

      // Taxonomy & Genre rules
      final genreQuery =
          isTv ? _selectedGenre.tvGenreQuery : _selectedGenre.movieGenreQuery;
      if (isTv && _selectedCategory == FloxMediaCategory.soap) {
        final isRegionalSoap =
            FloxMediaTaxonomy.regionalSoapCountries
                    .contains(_selectedCountry.code) ||
                FloxMediaTaxonomy.regionalSoapLanguages
                    .contains(_selectedLanguage.code);
        final baseSoap = isRegionalSoap
            ? FloxMediaTaxonomy.soapWithRegionalDramaQuery
            : FloxMediaTaxonomy.soapGenreId;
        qp['with_genres'] =
            genreQuery.isNotEmpty ? '$baseSoap,$genreQuery' : baseSoap;
      } else if (isTv && _selectedCategory == FloxMediaCategory.shows) {
        qp['with_genres'] = genreQuery.isNotEmpty
            ? '${FloxMediaTaxonomy.showsGenreQuery},$genreQuery'
            : FloxMediaTaxonomy.showsGenreQuery;
      } else {
        if (genreQuery.isNotEmpty) {
          qp['with_genres'] = genreQuery;
        }
        if (isTv &&
            _selectedCategory == FloxMediaCategory.series &&
            _selectedGenre.id != 'reality') {
          qp['without_genres'] = FloxMediaTaxonomy.unscriptedExcludedGenres;
        }
      }

      if (isTv && _selectedGenre.tvFallbackKeyword != null) {
        qp['with_keywords'] = _selectedGenre.tvFallbackKeyword!;
      }
      if (_selectedGenre.id == 'erotic' && _effectiveIncludeAdult) {
        qp['with_keywords'] = '155477|190370';
      }
      if (_selectedGenre.id == 'adult' &&
          _effectiveIncludeAdult &&
          _selectedMaturity == null) {
        qp['certification_country'] = 'US';
        qp['certification'] = isTv ? 'TV-MA' : 'NC-17|R';
      }

      // OTT Provider / Network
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

      // Country (Continent-grouped ISO 3166-1 alpha-2)
      if (_selectedCountry.code != 'ALL') {
        qp['with_origin_country'] = _selectedCountry.code;
      }

      // Language
      if (_selectedLanguage.code != 'all') {
        qp['with_original_language'] = _selectedLanguage.code;
      }

      // Release Year (Unbounded by default for Soap unless user picked a year)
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

      // Score
      if (_selectedScore.minVoteAverage != null) {
        qp['vote_average.gte'] = '${_selectedScore.minVoteAverage}';
        qp['vote_count.gte'] = qp['vote_count.gte'] ?? '15';
      }
    }

    List<_DiscoverTitleItem> parsed = [];
    int totalPages = 1;
    int totalResults = 0;

    if (!canUseTrendingEndpoint && _selectedMaturity != null && !isTv) {
      final regionQueries = _selectedMaturity!.movieRegionQueries;
      final futures = regionQueries.map((entry) async {
        final rQp = Map<String, String>.from(qp)
          ..['certification_country'] = entry.$1
          ..['certification'] = entry.$2;
        final req = FloxIptvIngestionService.buildTmdbRequest(
          path,
          queryParameters: rQp,
          apiKeyOrToken: apiKey,
        );
        final res = await _cancelableGet(client, req.uri, req.headers);
        if (res.statusCode != 200) return (const <dynamic>[], 1, 0);
        final decoded =
            jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
        if (decoded is! Map) return (const <dynamic>[], 1, 0);
        return (
          (decoded['results'] as List?) ?? const [],
          (decoded['total_pages'] as num?)?.toInt() ?? 1,
          (decoded['total_results'] as num?)?.toInt() ?? 0,
        );
      });
      final responses = await Future.wait(futures);
      if (!mounted || seq != _requestSeq) {
        return (items: const <_DiscoverTitleItem>[], totalPages: 1, totalResults: 0);
      }
      for (final r in responses) {
        parsed.addAll(_parseTmdbItems(r.$1, isTv: false));
        if (r.$2 > totalPages) totalPages = r.$2;
        if (r.$3 > totalResults) totalResults = r.$3;
      }
    } else if (!canUseTrendingEndpoint && _selectedMaturity != null && isTv) {
      final targetTier = _selectedMaturity!.tier;
      final tQp = Map<String, String>.from(qp)..['page'] = '$targetPage';
      final req = FloxIptvIngestionService.buildTmdbRequest(
        path,
        queryParameters: tQp,
        apiKeyOrToken: apiKey,
      );
      final res = await _cancelableGet(client, req.uri, req.headers);
      if (!mounted || seq != _requestSeq) {
        return (items: const <_DiscoverTitleItem>[], totalPages: 1, totalResults: 0);
      }
      final candidates = <_DiscoverTitleItem>[];
      if (res.statusCode == 200) {
        final decoded =
            jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
        if (decoded is Map) {
          candidates.addAll(_parseTmdbItems(
              (decoded['results'] as List?) ?? const [],
              isTv: true));
          totalPages = (decoded['total_pages'] as num?)?.toInt() ?? 1;
          totalResults = (decoded['total_results'] as num?)?.toInt() ?? 0;
        }
      }
      if (targetPage == 1 &&
          provider == null &&
          _selectedLanguage.code == 'all' &&
          _selectedCountry.code == 'ALL') {
        final cmItems = await _fetchCinemetaSeriesCandidates(
          client: client,
          targetTier: targetTier,
        );
        if (!mounted || seq != _requestSeq) {
          return (items: const <_DiscoverTitleItem>[], totalPages: 1, totalResults: 0);
        }
        candidates.addAll(cmItems);
      }
      parsed = await _filterTvSeriesByMaturity(
        client: client,
        apiKey: apiKey,
        candidates: candidates,
        targetTier: targetTier,
        seq: seq,
      );
    } else {
      final req = FloxIptvIngestionService.buildTmdbRequest(
        path,
        queryParameters: qp,
        apiKeyOrToken: apiKey,
      );
      var res = await _cancelableGet(client, req.uri, req.headers);
      if (!mounted || seq != _requestSeq) {
        return (items: const <_DiscoverTitleItem>[], totalPages: 1, totalResults: 0);
      }

      List<dynamic> rawList = const [];
      if (res.statusCode == 200) {
        final decoded =
            jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
        if (decoded is Map) {
          rawList = (decoded['results'] as List?) ?? const [];
          totalPages = (decoded['total_pages'] as num?)?.toInt() ?? 1;
          totalResults = (decoded['total_results'] as num?)?.toInt() ?? 0;
        }
      }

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
          if (!mounted || seq != _requestSeq) {
            return (
              items: const <_DiscoverTitleItem>[],
              totalPages: 1,
              totalResults: 0
            );
          }
          if (res.statusCode == 200) {
            final decoded =
                jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
            if (decoded is Map) {
              rawList = (decoded['results'] as List?) ?? const [];
              totalPages = (decoded['total_pages'] as num?)?.toInt() ?? 1;
              totalResults = (decoded['total_results'] as num?)?.toInt() ?? 0;
            }
          }
        }
      }

      parsed = _parseTmdbItems(rawList, isTv: isTv);
    }

    return (items: parsed, totalPages: totalPages, totalResults: totalResults);
  }

  Future<void> _executeDiscoverQuery({
    required int page,
    required bool append,
    bool forceRefresh = false,
  }) async {
    final seq = ++_requestSeq;
    _activeClient?.close();
    final client = FloxIptvIngestionService.createClient(
      connectionTimeout: const Duration(seconds: 12),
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

    if (!ParentalControlService.instance.isAdultUnlocked) {
      if (_selectedGenre.includeAdult ||
          ParentalControlService.instance.isAdultLabel(_selectedGenre.label)) {
        _selectedGenre = _genreOptions.first;
      }
      if (_selectedMaturity != null &&
          (_selectedMaturity!.includeAdult ||
              _selectedMaturity!.tier == _MaturityTier.mature17Plus ||
              _selectedMaturity!.tier == _MaturityTier.unrated ||
              ParentalControlService.instance
                  .isAdultLabel(_selectedMaturity!.label))) {
        _selectedMaturity = null;
      }
    }

    setState(() {
      if (append) {
        _isLoadingMore = true;
      } else {
        _isLoading = true;
        _errorMessage = null;
        _playableAutoDeepenCount = 0;
      }
    });

    try {
      final provider = _selectedProvider;
      if (provider != null && provider.defaultRegion == 'IN') {
        await _ensureIndianProvidersResolved(apiKey);
        if (!mounted || seq != _requestSeq) return;
      }

      // Fetch Pages 1-5 in parallel on initial load (up to 100 titles),
      // or 2 pages at a time on scroll / Playable Now auto-deepening.
      final pagesToFetch = !append && page == 1
          ? const [1, 2, 3, 4, 5]
          : [page, if (page + 1 <= _totalPages) page + 1];

      final queryAllTypes =
          _selectedCategory == FloxMediaCategory.all && !_selectedGenre.forceTv;

      List<_DiscoverTitleItem> parsed = [];
      int maxTotalPages = 1;
      int computedTotalResults = 0;

      if (queryAllTypes) {
        final movieFutures = pagesToFetch.map((p) => _fetchSingleTargetBatch(
              client: client,
              apiKey: apiKey,
              isTv: false,
              targetPage: p,
              provider: provider,
              seq: seq,
              forceRefresh: forceRefresh,
            ));
        final tvFutures = pagesToFetch.map((p) => _fetchSingleTargetBatch(
              client: client,
              apiKey: apiKey,
              isTv: true,
              targetPage: p,
              provider: provider,
              seq: seq,
              forceRefresh: forceRefresh,
            ));
        final allBatches = await Future.wait([...movieFutures, ...tvFutures]);
        if (!mounted || seq != _requestSeq) return;

        final half = pagesToFetch.length;
        final movieBatches = allBatches.sublist(0, half);
        final tvBatches = allBatches.sublist(half);

        int movieTotalRes = 0;
        int tvTotalRes = 0;
        for (int i = 0; i < half; i++) {
          final m = movieBatches[i];
          final t = tvBatches[i];
          if (m.totalPages > maxTotalPages) maxTotalPages = m.totalPages;
          if (t.totalPages > maxTotalPages) maxTotalPages = t.totalPages;
          if (m.totalResults > movieTotalRes) movieTotalRes = m.totalResults;
          if (t.totalResults > tvTotalRes) tvTotalRes = t.totalResults;

          final maxLen = m.items.length > t.items.length
              ? m.items.length
              : t.items.length;
          for (int k = 0; k < maxLen; k++) {
            if (k < m.items.length) parsed.add(m.items[k]);
            if (k < t.items.length) parsed.add(t.items[k]);
          }
        }
        computedTotalResults = movieTotalRes + tvTotalRes;
      } else {
        final isTv = _selectedCategory.isTv || _selectedGenre.forceTv;
        final batches = await Future.wait(
          pagesToFetch.map((p) => _fetchSingleTargetBatch(
                client: client,
                apiKey: apiKey,
                isTv: isTv,
                targetPage: p,
                provider: provider,
                seq: seq,
                forceRefresh: forceRefresh,
              )),
        );
        if (!mounted || seq != _requestSeq) return;

        for (final b in batches) {
          parsed.addAll(b.items);
          if (b.totalPages > maxTotalPages) maxTotalPages = b.totalPages;
          if (b.totalResults > computedTotalResults) {
            computedTotalResults = b.totalResults;
          }
        }
      }

      if (!ParentalControlService.instance.isAdultUnlocked) {
        parsed = parsed.where((item) {
          if (item.adult) return false;
          final cachedTier = _tvCertCache[item.tmdbId];
          if (cachedTier == _MaturityTier.mature17Plus) return false;
          if (ParentalControlService.instance.isAdultLabel(item.canonicalTitle)) {
            return false;
          }
          return true;
        }).toList();
      }

      if (_selectedGenre.id == 'adult') {
        parsed.sort((a, b) {
          if (a.adult != b.adult) return a.adult ? -1 : 1;
          return b.voteAverage.compareTo(a.voteAverage);
        });
      } else if (_selectedSort.id == 'top_rated') {
        parsed.sort((a, b) => b.voteAverage.compareTo(a.voteAverage));
      } else if (_selectedSort.id == 'latest') {
        parsed.sort((a, b) => b.releaseDate.compareTo(a.releaseDate));
      } else if (_selectedSort.id == 'classic') {
        parsed.sort((a, b) => a.releaseDate.compareTo(b.releaseDate));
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

      final clampedTotalPages = maxTotalPages.clamp(1, 500);
      final lastFetchedPage = pagesToFetch.last.clamp(1, clampedTotalPages);

      setState(() {
        _results = deduped;
        _currentPage = lastFetchedPage;
        _totalPages = clampedTotalPages;
        _totalResults = computedTotalResults > deduped.length
            ? computedTotalResults
            : deduped.length;
        _isLoading = false;
        _isLoadingMore = false;
        _errorMessage = null;
      });

      // Kick off background stream probing for visible cards.
      _probeVisibleItems(parsed, forceRefresh: forceRefresh);

      // When Playable Now is active, keep fetching deeper pages until we have
      // a solid grid of playable titles (or hit the auto-deepen cap).
      if (_playableNowOnly &&
          _currentPage < _totalPages &&
          _playableAutoDeepenCount < 4) {
        final probeSvc = DiscoverStreamProbeService.instance;
        final playableSoFar = deduped
            .where((i) =>
                probeSvc.getCached(i.mediaType, i.tmdbId)?.hasStreams == true)
            .length;
        if (playableSoFar < 18) {
          _playableAutoDeepenCount++;
          unawaited(
            _executeDiscoverQuery(
              page: _currentPage + 1,
              append: true,
              forceRefresh: forceRefresh,
            ),
          );
        }
      }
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

  Future<List<_DiscoverTitleItem>> _fetchCinemetaSeriesCandidates({
    required http.Client client,
    required _MaturityTier targetTier,
  }) async {
    try {
      final uri = Uri.parse('https://v3-cinemeta.strem.io/catalog/series/top.json');
      final res = await client.get(uri).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      final metas = (decoded is Map ? decoded['metas'] : null) as List? ?? const [];
      final out = <_DiscoverTitleItem>[];
      final genreLabel = _selectedGenre.id == 'all'
          ? ''
          : _selectedGenre.label.toLowerCase();
      for (final raw in metas) {
        if (raw is! Map) continue;
        final id = (raw['imdb_id'] ?? raw['id'] ?? '').toString().trim();
        final name = (raw['name'] ?? '').toString().trim();
        final poster = (raw['poster'] ?? '').toString().trim();
        if (id.isEmpty || name.isEmpty || poster.isEmpty) continue;
        if (genreLabel.isNotEmpty) {
          final genres = ((raw['genres'] as List?) ?? const [])
              .map((g) => g.toString().toLowerCase())
              .toList();
          if (!genres.any((g) => g.contains(genreLabel))) continue;
        }
        final cert = (raw['certification'] ?? raw['maturity'] ?? '').toString();
        if (cert.trim().isNotEmpty) {
          final tier = _normalizeCertificationToTier(cert);
          _tvCertCache[id] = tier;
          if (tier != targetTier) continue;
        } else {
          continue;
        }
        final year = (raw['releaseInfo'] ?? raw['year'] ?? '').toString();
        final yearMatch = RegExp(r'\b(19|20)\d{2}\b').firstMatch(year);
        final ry = yearMatch?.group(0) ?? '';
        final ratingStr = (raw['imdbRating'] ?? '').toString().trim();
        final voteAvg = double.tryParse(ratingStr) ?? 0.0;
        out.add(
          _DiscoverTitleItem(
            tmdbId: id,
            mediaType: 'series',
            canonicalTitle: name,
            originalTitle: name,
            originalLanguage: 'en',
            releaseDate: ry.isNotEmpty ? '$ry-01-01' : '',
            releaseYear: ry,
            rating: ratingStr,
            voteAverage: voteAvg,
            adult: false,
            synopsis: (raw['description'] ?? '').toString().trim(),
            posterUrl: poster,
            backdropUrl: (raw['background'] ?? poster).toString().trim(),
          ),
        );
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<List<_DiscoverTitleItem>> _filterTvSeriesByMaturity({
    required http.Client client,
    required String apiKey,
    required List<_DiscoverTitleItem> candidates,
    required _MaturityTier targetTier,
    required int seq,
  }) async {
    final deduped = <_DiscoverTitleItem>[];
    final seen = <String>{};
    for (final c in candidates) {
      if (seen.add(c.tmdbId)) deduped.add(c);
    }

    final toResolve = deduped
        .where((c) => !_tvCertCache.containsKey(c.tmdbId) && !c.tmdbId.startsWith('tt'))
        .take(48)
        .toList();

    for (var i = 0; i < toResolve.length; i += 6) {
      if (!mounted || seq != _requestSeq) return const [];
      final batch = toResolve.skip(i).take(6);
      await Future.wait(batch.map((item) async {
        try {
          final req = FloxIptvIngestionService.buildTmdbRequest(
            '/3/tv/${item.tmdbId}/content_ratings',
            queryParameters: const {},
            apiKeyOrToken: apiKey,
          );
          final res = await _cancelableGet(client, req.uri, req.headers);
          if (res.statusCode != 200) {
            _tvCertCache[item.tmdbId] = _MaturityTier.unrated;
            return;
          }
          final decoded =
              jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
          final results =
              (decoded is Map ? decoded['results'] : null) as List? ?? const [];
          String? pickedRating;
          for (final code in const ['US', 'IN', 'GB']) {
            for (final r in results) {
              if (r is Map &&
                  (r['iso_3166_1'] ?? '').toString().toUpperCase() == code) {
                final val = (r['rating'] ?? '').toString().trim();
                if (val.isNotEmpty) {
                  pickedRating = val;
                  break;
                }
              }
            }
            if (pickedRating != null) break;
          }
          if (pickedRating == null && results.isNotEmpty && results.first is Map) {
            final val = (results.first['rating'] ?? '').toString().trim();
            if (val.isNotEmpty) pickedRating = val;
          }
          _tvCertCache[item.tmdbId] =
              _normalizeCertificationToTier(pickedRating ?? '');
        } catch (_) {
          _tvCertCache[item.tmdbId] = _MaturityTier.unrated;
        }
      }));
    }

    return deduped.where((item) {
      final tier = _tvCertCache[item.tmdbId];
      return tier == targetTier;
    }).toList();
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
    for (final item in items.take(40)) {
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
      _selectedCategory.label,
      if (_selectedGenre.id != 'all') _selectedGenre.label,
      if (_selectedProvider != null) _selectedProvider!.name,
      if (_selectedCountry.code != 'ALL') _selectedCountry.name,
      if (_selectedLanguage.code != 'all') _selectedLanguage.label,
      if (_selectedYear.id != 'all') _selectedYear.label,
      if (_selectedScore.id != 'all') 'Rating ${_selectedScore.label}',
      if (_selectedMaturity != null) _selectedMaturity!.label,
      if (_selectedSort.id != 'popularity') 'Sort: ${_selectedSort.label}',
      if (_playableNowOnly) 'Playable Now',
    ];
    return parts.join(' • ');
  }

  Future<void> _openCountryPickerDialog() async {
    final picked = await showFloxDialogWithFocusRestore<FloxCountryOption>(
      context: context,
      builder: (dialogCtx) => _DiscoverCountryPickerDialog(
        current: _selectedCountry,
      ),
    );
    if (picked != null && mounted) {
      _selectCountry(picked);
    }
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
                      horizontalPad, 16, horizontalPad, 10),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(left: 56),
                          child: Row(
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
                        ),
                        const SizedBox(height: 12),
                        FocusTraversalGroup(
                          policy: OrderedTraversalPolicy(),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _DiscoverDropdownPill<FloxMediaCategory>(
                                focusNode: _firstFilterNode,
                                autofocus: true,
                                icon: switch (_selectedCategory) {
                                  FloxMediaCategory.all =>
                                    Icons.apps_rounded,
                                  FloxMediaCategory.movies =>
                                    Icons.movie_rounded,
                                  FloxMediaCategory.series =>
                                    Icons.tv_rounded,
                                  FloxMediaCategory.soap =>
                                    Icons.auto_stories_rounded,
                                  FloxMediaCategory.shows =>
                                    Icons.live_tv_rounded,
                                },
                                label: 'Type',
                                valueLabel: _selectedCategory.label,
                                active:
                                    _selectedCategory != FloxMediaCategory.all,
                                options: const [
                                  _DiscoverDropdownOption(
                                    value: FloxMediaCategory.all,
                                    label: 'All',
                                  ),
                                  _DiscoverDropdownOption(
                                    value: FloxMediaCategory.movies,
                                    label: 'Movies',
                                  ),
                                  _DiscoverDropdownOption(
                                    value: FloxMediaCategory.series,
                                    label: 'Series',
                                  ),
                                  _DiscoverDropdownOption(
                                    value: FloxMediaCategory.soap,
                                    label: 'Soap',
                                  ),
                                  _DiscoverDropdownOption(
                                    value: FloxMediaCategory.shows,
                                    label: 'Shows',
                                  ),
                                ],
                                currentValue: _selectedCategory,
                                equals: (a, b) => a == b,
                                onSelected: _selectCategory,
                              ),
                              _DiscoverDropdownPill<_DiscoverGenreOption>(
                                label: 'Genre',
                                valueLabel: _selectedGenre.label,
                                active: _selectedGenre.id != 'all',
                                options: [
                                  for (final g in _genreOptions.where((g) =>
                                      ParentalControlService
                                          .instance.isAdultUnlocked ||
                                      (!g.includeAdult &&
                                          !ParentalControlService.instance
                                              .isAdultLabel(g.label))))
                                    _DiscoverDropdownOption(
                                      value: g,
                                      label: g.label,
                                    ),
                                ],
                                currentValue: _selectedGenre,
                                equals: (a, b) => a.id == b.id,
                                onSelected: _selectGenre,
                              ),
                              _DiscoverDropdownPill<FloxStreamingServiceSpec?>(
                                label: 'OTT',
                                valueLabel:
                                    _selectedProvider?.name ?? 'All Providers',
                                active: _selectedProvider != null,
                                options: [
                                  const _DiscoverDropdownOption(
                                    value: null,
                                    label: 'All Providers',
                                  ),
                                  for (final svc in _ottProviders)
                                    _DiscoverDropdownOption(
                                      value: svc,
                                      label: svc.name,
                                    ),
                                ],
                                currentValue: _selectedProvider,
                                equals: (a, b) => a?.id == b?.id,
                                onSelected: _selectProvider,
                              ),
                              _DiscoverDropdownPill<_DiscoverLanguageOption>(
                                label: 'Language',
                                valueLabel: _selectedLanguage.label,
                                active: _selectedLanguage.code != 'all',
                                options: [
                                  for (final lang in _languageOptions)
                                    _DiscoverDropdownOption(
                                      value: lang,
                                      label: lang.label,
                                    ),
                                ],
                                currentValue: _selectedLanguage,
                                equals: (a, b) => a.code == b.code,
                                onSelected: _selectLanguage,
                              ),
                              _DiscoverDropdownPill<_DiscoverYearOption>(
                                label: 'Year',
                                valueLabel: _selectedYear.label,
                                active: _selectedYear.id != 'all',
                                options: [
                                  for (final yr in _yearOptions)
                                    _DiscoverDropdownOption(
                                      value: yr,
                                      label: yr.label,
                                    ),
                                ],
                                currentValue: _selectedYear,
                                equals: (a, b) => a.id == b.id,
                                onSelected: _selectYear,
                              ),
                              _DiscoverDropdownPill<_DiscoverScoreOption>(
                                label: 'Score',
                                valueLabel: _selectedScore.label,
                                active: _selectedScore.id != 'all',
                                options: [
                                  for (final s in _scoreOptions)
                                    _DiscoverDropdownOption(
                                      value: s,
                                      label: s.label,
                                    ),
                                ],
                                currentValue: _selectedScore,
                                equals: (a, b) => a.id == b.id,
                                onSelected: (s) {
                                  if (s.id == 'all') {
                                    setState(
                                        () => _selectedScore = _scoreOptions.first);
                                    _scheduleQuery();
                                  } else {
                                    _selectScore(s);
                                  }
                                },
                              ),
                              _DiscoverDropdownPill<_DiscoverMaturityOption?>(
                                label: 'Maturity',
                                valueLabel: _selectedMaturity?.label ?? 'All',
                                active: _selectedMaturity != null,
                                options: [
                                  const _DiscoverDropdownOption(
                                    value: null,
                                    label: 'All',
                                  ),
                                  for (final m in _maturityOptions.where((m) =>
                                      ParentalControlService
                                          .instance.isAdultUnlocked ||
                                      (!m.includeAdult &&
                                          !ParentalControlService.instance
                                              .isAdultLabel(m.label))))
                                    _DiscoverDropdownOption(
                                      value: m,
                                      label: m.label,
                                    ),
                                ],
                                currentValue: _selectedMaturity,
                                equals: (a, b) => a?.id == b?.id,
                                onSelected: (m) {
                                  setState(() => _selectedMaturity = m);
                                  _scheduleQuery();
                                },
                              ),
                              _DiscoverFilterPill(
                                icon: Icons.public_rounded,
                                label: _selectedCountry.code == 'ALL'
                                    ? 'Country: All'
                                    : 'Country: ${_selectedCountry.name}',
                                selected: _selectedCountry.code != 'ALL',
                                compact: true,
                                onTap: _openCountryPickerDialog,
                              ),
                              _DiscoverDropdownPill<_DiscoverSortOption>(
                                label: 'Sort',
                                valueLabel: _selectedSort.label,
                                active: _selectedSort.id != 'popularity',
                                options: [
                                  for (final sort in _sortOptions)
                                    _DiscoverDropdownOption(
                                      value: sort,
                                      label: sort.label,
                                    ),
                                ],
                                currentValue: _selectedSort,
                                equals: (a, b) => a.id == b.id,
                                onSelected: _selectSort,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        // Sleek Inline Utility Bar directly above the poster grid
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xB8101624),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.10),
                            ),
                          ),
                          child: FocusTraversalGroup(
                            policy: OrderedTraversalPolicy(),
                            child: Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  _totalResults > displayed.length
                                      ? '${displayed.length} of $_totalResults titles • $playableCount playable'
                                      : '${displayed.length} titles • $playableCount playable',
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
                                  onTap: () {
                                    setState(() {
                                      _playableNowOnly = !_playableNowOnly;
                                      _playableAutoDeepenCount = 0;
                                    });
                                    if (_playableNowOnly &&
                                        _currentPage < _totalPages) {
                                      final playableSoFar = _results
                                          .where((i) =>
                                              DiscoverStreamProbeService
                                                  .instance
                                                  .getCached(
                                                      i.mediaType, i.tmdbId)
                                                  ?.hasStreams ==
                                              true)
                                          .length;
                                      if (playableSoFar < 18) {
                                        unawaited(
                                          _executeDiscoverQuery(
                                            page: _currentPage + 1,
                                            append: true,
                                          ),
                                        );
                                      }
                                    }
                                  },
                                ),
                                _DiscoverFilterPill(
                                  icon: Icons.refresh_rounded,
                                  label: 'Refresh Streams',
                                  selected: false,
                                  compact: true,
                                  onTap: () {
                                    DiscoverStreamProbeService.instance
                                        .clearSessionCache();
                                    FloxOttCatalogRepository.instance
                                        .clearCache();
                                    _tvCertCache.clear();
                                    unawaited(
                                      _executeDiscoverQuery(
                                        page: 1,
                                        append: false,
                                        forceRefresh: true,
                                      ),
                                    );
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

  DateTime? _lastRepeatNavAt;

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
            if (event is KeyRepeatEvent) {
              final now = DateTime.now();
              if (_lastRepeatNavAt != null &&
                  now.difference(_lastRepeatNavAt!) <
                      const Duration(milliseconds: 55)) {
                return KeyEventResult.handled;
              }
              _lastRepeatNavAt = now;
              return KeyEventResult.ignored;
            }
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
          child: RepaintBoundary(
            child: AnimatedScale(
              duration: const Duration(milliseconds: 80),
              scale: _focused ? 1.04 : (_hovered ? 1.02 : 1.0),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 80),
                decoration: BoxDecoration(
                  color: const Color(0xFF121826),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _focused
                        ? const Color(0xFF00E5FF)
                        : (_hovered ? Colors.white54 : Colors.white12),
                    width: _focused ? 2.2 : 1.0,
                  ),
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
  final bool autofocus;
  final IconData? icon;
  final String label;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;

  const _DiscoverFilterPill({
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


class _DiscoverDropdownOption<T> {
  final T value;
  final String label;

  const _DiscoverDropdownOption({
    required this.value,
    required this.label,
  });
}

class _DiscoverDropdownPill<T> extends StatelessWidget {
  final FocusNode? focusNode;
  final bool autofocus;
  final IconData? icon;
  final String label;
  final String valueLabel;
  final bool active;
  final List<_DiscoverDropdownOption<T>> options;
  final T currentValue;
  final bool Function(T a, T b)? equals;
  final ValueChanged<T> onSelected;

  const _DiscoverDropdownPill({
    this.focusNode,
    this.autofocus = false,
    this.icon,
    required this.label,
    required this.valueLabel,
    required this.active,
    required this.options,
    required this.currentValue,
    this.equals,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    const cyan = Color(0xFF00E5FF);
    return FloxTvFocusable(
      focusNode: focusNode,
      autofocus: autofocus,
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        final chosen =
            await showFloxDialogWithFocusRestore<_DiscoverDropdownSelection<T>>(
          context: context,
          returnFocusNode: focusNode,
          builder: (ctx) => _DiscoverDropdownMenuDialog<T>(
            title: label,
            options: options,
            currentValue: currentValue,
            equals: equals,
          ),
        );
        if (chosen != null) {
          onSelected(chosen.value);
        }
      },
      builder: (context, focused) {
        return AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: focused
                ? const Color(0xFF162032)
                : (active ? cyan.withValues(alpha: 0.14) : const Color(0xB8101624)),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: focused
                  ? cyan
                  : (active
                      ? cyan.withValues(alpha: 0.55)
                      : Colors.white.withValues(alpha: 0.14)),
              width: focused ? 2.2 : 1.0,
            ),
            boxShadow: focused
                ? [
                    BoxShadow(
                      color: cyan.withValues(alpha: 0.35),
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 15,
                  color: focused || active ? cyan : Colors.white70,
                ),
                const SizedBox(width: 6),
              ],
              Text(
                '$label: ',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.58),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(
                  valueLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: focused || active ? cyan : Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 17,
                color: focused || active ? cyan : Colors.white60,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DiscoverDropdownSelection<T> {
  final T value;
  const _DiscoverDropdownSelection(this.value);
}

class _DiscoverDropdownMenuDialog<T> extends StatelessWidget {
  final String title;
  final List<_DiscoverDropdownOption<T>> options;
  final T currentValue;
  final bool Function(T a, T b)? equals;

  const _DiscoverDropdownMenuDialog({
    required this.title,
    required this.options,
    required this.currentValue,
    this.equals,
  });

  bool _isSame(T a, T b) {
    if (equals != null) return equals!(a, b);
    return a == b;
  }

  @override
  Widget build(BuildContext context) {
    const cyan = Color(0xFF00E5FF);
    final selectedIdx =
        options.indexWhere((o) => _isSame(o.value, currentValue));
    final focusIdx = selectedIdx >= 0 ? selectedIdx : 0;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 400, maxHeight: 520),
        decoration: BoxDecoration(
          color: const Color(0xEB0D1322),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.14),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.65),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 14, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Select $title',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  Text(
                    'BACK to close',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.45),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: Colors.white.withValues(alpha: 0.10)),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.all(10),
                itemCount: options.length,
                separatorBuilder: (_, _) => const SizedBox(height: 4),
                itemBuilder: (ctx, idx) {
                  final opt = options[idx];
                  final isSelected = _isSame(opt.value, currentValue);
                  return Builder(
                    builder: (itemCtx) => FloxTvFocusable(
                      autofocus: idx == focusIdx,
                      borderRadius: BorderRadius.circular(10),
                      onFocusChange: (f) {
                        if (f) {
                          Scrollable.ensureVisible(
                            itemCtx,
                            alignment: 0.4,
                            duration: const Duration(milliseconds: 120),
                          );
                        }
                      },
                      onTap: () => Navigator.of(context).pop(
                        _DiscoverDropdownSelection<T>(opt.value),
                      ),
                      builder: (context, focused) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: focused
                              ? const Color(0xFF162032)
                              : (isSelected
                                  ? cyan.withValues(alpha: 0.12)
                                  : Colors.transparent),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: focused
                                ? cyan
                                : (isSelected
                                    ? cyan.withValues(alpha: 0.4)
                                    : Colors.transparent),
                            width: focused ? 2.0 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                opt.label,
                                style: TextStyle(
                                  color: focused || isSelected
                                      ? cyan
                                      : Colors.white,
                                  fontSize: 13.5,
                                  fontWeight: isSelected || focused
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                ),
                              ),
                            ),
                            if (isSelected)
                              const Icon(
                                Icons.check_rounded,
                                color: cyan,
                                size: 18,
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DiscoverCountryPickerDialog extends StatelessWidget {
  final FloxCountryOption current;

  const _DiscoverCountryPickerDialog({required this.current});

  @override
  Widget build(BuildContext context) {
    const cyan = Color(0xFF00E5FF);
    return Dialog(
      backgroundColor: const Color(0xFF0D1320),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680, maxHeight: 560),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 16, 12),
              child: Row(
                children: [
                  const Icon(Icons.public_rounded, color: cyan, size: 20),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Select Country (Grouped by Continent)',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white70),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Colors.white12),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildCountryChip(
                      context,
                      FloxCountryCatalog.allCountries,
                      autofocus: current.code == 'ALL',
                    ),
                    const SizedBox(height: 14),
                    for (final group in FloxCountryCatalog.continentGroups) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 8),
                        child: Text(
                          group.continent.toUpperCase(),
                          style: const TextStyle(
                            color: cyan,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.0,
                          ),
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final country in group.countries)
                            _buildCountryChip(
                              context,
                              country,
                              autofocus: current.code == country.code,
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCountryChip(
    BuildContext context,
    FloxCountryOption country, {
    bool autofocus = false,
  }) {
    const cyan = Color(0xFF00E5FF);
    final selected = current.code == country.code;
    return FloxTvFocusable(
      autofocus: autofocus,
      onTap: () => Navigator.of(context).pop(country),
      builder: (ctx, focused) {
        return AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? cyan.withValues(alpha: 0.22)
                : focused
                    ? Colors.white.withValues(alpha: 0.14)
                    : const Color(0xFF141B2B),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: focused
                  ? Colors.white
                  : selected
                      ? cyan
                      : Colors.white.withValues(alpha: 0.14),
              width: focused ? 2 : 1,
            ),
          ),
          child: Text(
            country.code == 'ALL'
                ? country.name
                : '${country.name} (${country.code})',
            style: TextStyle(
              color: selected || focused ? Colors.white : Colors.white70,
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        );
      },
    );
  }
}
