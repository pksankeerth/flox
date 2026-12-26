import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show ValueListenable, compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'details_screen.dart';
import 'flox_services_rail.dart';
import 'flox_typography.dart';
import 'iptv_ingestion.dart';
import 'iptv_service.dart';
import 'playback_provider_service.dart';
import 'player_screen.dart';
import 'profile_storage.dart';
import 'services/content_rating_service.dart';
import 'services/discover_stream_probe_service.dart';
import 'services/flox_nav_shell.dart';
import 'services/media_taxonomy.dart';
import 'services/ott_catalog_repository.dart';
import 'services/parental_control_service.dart';
import 'services/stremio_addons_catalog_service.dart';
import 'services/watchlist_repository.dart';
import 'settings_screen.dart';
import 'tv_focus.dart';
import 'vod_screen.dart';
import 'widgets/flox_filter_box_dialog.dart';
import 'widgets/flox_poster_action_menu.dart';
import 'widgets/flox_poster_artwork.dart';
import 'widgets/flox_quick_filter_chips.dart';

Map<String, dynamic> _decodeTmdbPayloadInIsolate(Uint8List bodyBytes) {
  try {
    final decoded = jsonDecode(utf8.decode(bodyBytes, allowMalformed: true));
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
  } catch (_) {}
  return const <String, dynamic>{};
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

  bool get includeAdult => false;

  const _DiscoverMaturityOption({
    required this.id,
    required this.label,
    required this.tier,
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
  final String imdbId;
  final String mediaType; // 'movie' or 'series'
  final String canonicalTitle;
  final String originalTitle;
  final String originalLanguage;
  final String releaseDate;
  final String releaseYear;
  final String rating;
  final double voteAverage;
  final String maturityRating;
  final bool adult;
  final String synopsis;
  final String posterUrl;
  final String backdropUrl;
  final FloxVodItem? iptvVodItem;

  const _DiscoverTitleItem({
    required this.tmdbId,
    this.imdbId = '',
    required this.mediaType,
    required this.canonicalTitle,
    required this.originalTitle,
    required this.originalLanguage,
    required this.releaseDate,
    required this.releaseYear,
    required this.rating,
    required this.voteAverage,
    this.maturityRating = '',
    required this.adult,
    required this.synopsis,
    required this.posterUrl,
    required this.backdropUrl,
    this.iptvVodItem,
  });

  _DiscoverTitleItem copyWithRating({
    String? rating,
    double? voteAverage,
  }) {
    return _DiscoverTitleItem(
      tmdbId: tmdbId,
      imdbId: imdbId,
      mediaType: mediaType,
      canonicalTitle: canonicalTitle,
      originalTitle: originalTitle,
      originalLanguage: originalLanguage,
      releaseDate: releaseDate,
      releaseYear: releaseYear,
      rating: rating ?? this.rating,
      voteAverage: voteAverage ?? this.voteAverage,
      maturityRating: maturityRating,
      adult: adult,
      synopsis: synopsis,
      posterUrl: posterUrl,
      backdropUrl: backdropUrl,
      iptvVodItem: iptvVodItem,
    );
  }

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
  final String? initialGenreId;
  final VoidCallback? onBackToHome;

  const FloxDiscoverScreen({
    super.key,
    this.initialGenreId,
    this.onBackToHome,
  });

  @override
  State<FloxDiscoverScreen> createState() => _FloxDiscoverScreenState();
}

class _FloxDiscoverScreenState extends State<FloxDiscoverScreen>
    with RouteAware {
  static const Color _bg = Color(0xFF090B10);
  static const Color _accentCyan = Color(0xFF00E5FF);

  static const List<FloxGenreOption> _genreOptions = FloxGenres.options;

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

  static const List<FloxRatingFilterOption> _scoreOptions =
      FloxDiscoverFilters.ratings;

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
  // Session cache for missing poster ratings (id -> rating/voteAverage)
  static final Map<String, ({String rating, double vote})> _ratingCache = {};

  static const String _tmdbDefaultSourceKey = '__tmdb_default__';
  static const String _iptvSourceKeyPrefix = '__iptv__:';
  static const String _allProvidersKey = '__all_providers__';
  static bool _useTmdbMirror = false;

  // Dynamic Source Selector (TMDB / Installed Stremio Addon / Configured IPTV)
  List<StremioAddonCatalogSource> _stremioSources = const [
    StremioAddonsCatalogService.cinemetaFallbackSource,
  ];
  StremioAddonCatalogSource? _selectedStremioSource;
  String _selectedStremioType = 'movie';
  StremioAddonCatalogSpec? _selectedStremioCatalog;
  String _selectedStremioGenre = 'All';
  String _selectedStremioSort = 'default';
  bool _stremioShuffleOnNextLoad = false;
  bool _stremioHasMore = false;

  IptvPlaylistSource? _selectedIptvSource;
  String _selectedIptvType = 'all';
  String _selectedIptvSort = 'recent';
  bool _iptvHasMore = false;

  // Cumulative Filter States
  FloxMediaCategory _selectedCategory = FloxMediaCategory.all; // Type
  FloxGenreOption _selectedGenre = FloxGenres.all; // Genre
  FloxStreamingServiceSpec? _selectedProvider; // OTT (null = All)
  FloxCountryOption _selectedCountry = FloxCountryCatalog.allCountries; // Country
  _DiscoverLanguageOption _selectedLanguage = _languageOptions.first; // Language
  _DiscoverYearOption _selectedYear = _yearOptions.first; // Year
  FloxRatingFilterOption _selectedScore = _scoreOptions.first; // Score
  _DiscoverMaturityOption? _selectedMaturity; // Maturity
  _DiscoverSortOption _selectedSort = _sortOptions.first; // Sort

  bool _playableNowOnly = false;
  bool _freshGlobalMode = false;
  bool _isLoading = false;
  bool _isLoadingMore = false;
  String? _errorMessage;
  int _currentPage = 1;
  int _totalPages = 1;
  int _totalResults = 0;
  int _playableAutoDeepenCount = 0;
  List<_DiscoverTitleItem> _results = const [];

  Timer? _debounceTimer;
  Timer? _playableRefreshTimer;
  int _activeQueryToken = 0;
  http.Client? _activeClient;
  ModalRoute<void>? _subscribedRoute;
  final ValueNotifier<int> _probeTick = ValueNotifier<int>(0);

  final FocusNode _backButtonNode =
      FocusNode(debugLabel: 'discover_back_button');
  final FocusNode _firstFilterNode =
      FocusNode(debugLabel: 'discover_first_filter');
  final FocusNode _firstPosterNode =
      FocusNode(debugLabel: 'discover_first_poster');
  bool _claimedInitialPosterFocus = false;
  final FocusNode _allPillFocus = FocusNode(debugLabel: 'discover_all_pill');
  final FocusNode _playablePillFocus =
      FocusNode(debugLabel: 'discover_playable_pill');
  final FocusNode _randomPillFocus =
      FocusNode(debugLabel: 'discover_random_pill');
  final FocusNode _refreshPillFocus =
      FocusNode(debugLabel: 'discover_refresh_pill');
  final FocusNode _resetPillFocus =
      FocusNode(debugLabel: 'discover_reset_pill');
  final FocusNode _freshGlobalPillFocus =
      FocusNode(debugLabel: 'discover_fresh_global_pill');
  final ScrollController _mainScrollCtrl = ScrollController();

  bool get _isStremioMode => _selectedStremioSource != null;
  bool get _isIptvMode => _selectedIptvSource != null;

  bool get _hasActiveFilters => _isStremioMode
      ? (_selectedStremioGenre != 'All' ||
          _selectedStremioSort != 'default' ||
          _selectedYear.id != 'all' ||
          _selectedScore.id != 'all' ||
          _selectedMaturity != null ||
          _playableNowOnly ||
          _freshGlobalMode)
      : _isIptvMode
          ? (_selectedIptvType != 'all' ||
              _selectedIptvSort != 'recent' ||
              _selectedGenre.id != 'all' ||
              _selectedLanguage.code != 'all' ||
              _selectedYear.id != 'all' ||
              _selectedScore.id != 'all' ||
              _selectedMaturity != null ||
              _playableNowOnly)
          : (_selectedCategory != FloxMediaCategory.all ||
          _selectedGenre.id != 'all' ||
          _selectedProvider != null ||
          _selectedCountry.code != 'ALL' ||
          _selectedLanguage.code != 'all' ||
          _selectedYear.id != 'all' ||
          _selectedScore.id != 'all' ||
          _selectedMaturity != null ||
          _selectedSort.id != 'popularity' ||
          _playableNowOnly ||
          _freshGlobalMode);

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
    if (mounted &&
        _firstPosterNode.context != null &&
        _firstPosterNode.canRequestFocus) {
      _firstPosterNode.requestFocus();
    } else if (mounted &&
        _firstFilterNode.context != null &&
        _firstFilterNode.canRequestFocus) {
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
    FloxProfileStorage.activeProfileNotifier
        .addListener(_onActiveProfileChanged);
    unawaited(FloxWatchProviderCatalog.ensureProviderLogosLoaded());
    _mainScrollCtrl.addListener(_onMainScroll);
    final rawInitialGenre = widget.initialGenreId?.trim();
    if (rawInitialGenre != null && rawInitialGenre.isNotEmpty) {
      final norm =
          rawInitialGenre.toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');
      for (final g in _genreOptions) {
        final gIdNorm = g.id.toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');
        final gLabelNorm =
            g.label.toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');
        if (gIdNorm == norm || gLabelNorm == norm) {
          if (!g.includeAdult ||
              ParentalControlService.instance.isAdultUnlocked) {
            _selectedGenre = g;
            _freshGlobalMode = false;
          }
          break;
        }
      }
    }
    _bootstrap();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _firstFilterNode.context != null &&
          _firstFilterNode.canRequestFocus) {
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
    if (_isStremioMode) {
      if (!_stremioHasMore) return;
    } else if (_isIptvMode) {
      if (!_iptvHasMore) return;
    } else if (_currentPage >= _totalPages) {
      return;
    }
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
    FloxProfileStorage.activeProfileNotifier
        .removeListener(_onActiveProfileChanged);
    _debounceTimer?.cancel();
    _playableRefreshTimer?.cancel();
    _activeClient?.close();
    _probeTick.dispose();
    _backButtonNode.dispose();
    _firstFilterNode.dispose();
    _firstPosterNode.dispose();
    _allPillFocus.dispose();
    _playablePillFocus.dispose();
    _randomPillFocus.dispose();
    _refreshPillFocus.dispose();
    _resetPillFocus.dispose();
    _freshGlobalPillFocus.dispose();
    _mainScrollCtrl.dispose();
    super.dispose();
  }

  void _onActiveProfileChanged() {
    if (!mounted) return;
    _onParentalChanged();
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
      if (_selectedStremioSource != null &&
          ParentalControlService.instance.isAdultLabel(
            '${_selectedStremioSource!.addonName} ${_selectedStremioSource!.addonId}',
          )) {
        _selectedStremioSource = null;
        _selectedStremioCatalog = null;
        _selectedStremioGenre = 'All';
        changed = true;
      }
      if (_selectedStremioGenre != 'All' &&
          ParentalControlService.instance.isAdultLabel(_selectedStremioGenre)) {
        _selectedStremioGenre = 'All';
        changed = true;
      }
      if (_selectedIptvSource != null &&
          ParentalControlService.instance
              .isAdultLabel(_selectedIptvSource!.name)) {
        _selectedIptvSource = null;
        _selectedIptvType = 'all';
        _selectedIptvSort = 'recent';
        changed = true;
      }
      if (_results.any((r) => r.adult)) {
        _results = _results.where((r) => !r.adult).toList();
      }
    }
    unawaited(_loadStremioSources(forceRefresh: true));
    setState(() {});
    if (changed) {
      _scheduleQuery(immediate: true);
    }
  }

  void _onProbeUpdated() {
    if (!mounted) return;
    _probeTick.value++;
    if (_playableNowOnly) {
      _playableRefreshTimer?.cancel();
      _playableRefreshTimer = Timer(const Duration(milliseconds: 350), () {
        if (mounted && _playableNowOnly) {
          setState(() {});
        }
      });
    }
  }

  Future<void> _loadStremioSources({bool forceRefresh = false}) async {
    try {
      final sources = await StremioAddonsCatalogService.fetchInstalledCatalogSources(
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _stremioSources = sources;
        if (_selectedStremioSource != null) {
          final match = sources
              .where((s) => s.manifestUrl == _selectedStremioSource!.manifestUrl)
              .firstOrNull;
          if (match == null) {
            _selectedStremioSource = null;
          } else {
            _selectedStremioSource = match;
          }
        }
      });
    } catch (_) {}
  }

  List<StremioAddonCatalogSource> get _visibleStremioSources {
    final allowAdult = ParentalControlService.instance.isAdultUnlocked;
    final filtered = allowAdult
        ? _stremioSources
        : _stremioSources
            .where((s) => !ParentalControlService.instance
                .isAdultLabel('${s.addonName} ${s.addonId}'))
            .toList();
    if (!filtered.any((s) =>
        s.manifestUrl.toLowerCase().contains('v3-cinemeta.strem.io'))) {
      return [StremioAddonsCatalogService.cinemetaFallbackSource, ...filtered];
    }
    return filtered;
  }

  List<IptvPlaylistSource> get _visibleIptvSources {
    final isKid = ParentalControlService.instance.isKidProfile;
    return FloxSettingsStore.iptvSources
        .where((s) =>
            s.isEnabled &&
            (!isKid || !ParentalControlService.instance.isAdultLabel(s.name)))
        .toList();
  }

  bool _isIptvSourceLocked(IptvPlaylistSource src) =>
      ParentalControlService.instance.isAdultLabel(src.name) &&
      FloxRatingsFilterChip.isMatureTierLocked();

  List<String> _stremioTypeOptions(StremioAddonCatalogSource source) {
    final allowAdult = ParentalControlService.instance.isAdultUnlocked;
    final types = source.supportedTypes
        .where((t) => allowAdult || !ParentalControlService.instance.isAdultLabel(t))
        .toList();
    if (types.isEmpty) return const ['movie'];
    if (types.length == 1) return types;
    return ['all', ...types];
  }

  List<StremioAddonCatalogSpec> _stremioCatalogOptions(
    StremioAddonCatalogSource source,
    String type,
  ) {
    final allowAdult = ParentalControlService.instance.isAdultUnlocked;
    final allowed = source.catalogs.where((c) {
      if (!allowAdult &&
          (ParentalControlService.instance.isAdultLabel(c.name) ||
              ParentalControlService.instance.isAdultLabel(c.id) ||
              ParentalControlService.instance.isAdultLabel(c.type))) {
        return false;
      }
      return type == 'all' || c.type == type;
    });
    if (type != 'all') {
      return allowed.toList();
    }
    final deduped = <StremioAddonCatalogSpec>[];
    final seenIds = <String>{};
    for (final c in allowed) {
      if (seenIds.add(c.id)) {
        deduped.add(c);
      }
    }
    return deduped;
  }

  List<String> _stremioGenreOptions(
    StremioAddonCatalogSource source,
    StremioAddonCatalogSpec? catalog,
    String type,
  ) {
    if (catalog == null) return const [];
    final allowAdult = ParentalControlService.instance.isAdultUnlocked;
    final isKid = ParentalControlService.instance.isKidProfile;
    final matching = source.catalogs.where((c) {
      if (c.id != catalog.id) return false;
      if (type != 'all' && c.type != type) return false;
      if (!allowAdult &&
          (ParentalControlService.instance.isAdultLabel(c.name) ||
              ParentalControlService.instance.isAdultLabel(c.id) ||
              ParentalControlService.instance.isAdultLabel(c.type))) {
        return false;
      }
      return true;
    });
    final genres = <String>[];
    for (final c in matching) {
      for (final g in c.genres) {
        if (isKid && ParentalControlService.instance.isAdultLabel(g)) {
          continue;
        }
        final canonical = FloxGenres.canonicalLabelFor(g) ?? g;
        if (!ParentalControlService.instance.isProfileBlockedGenre(canonical) &&
            !genres.contains(canonical)) {
          genres.add(canonical);
        }
      }
    }
    if (!isKid) {
      for (final extra in const ['Adult (18+)', 'Erotic']) {
        if (!ParentalControlService.instance.isProfileBlockedGenre(extra) &&
            !genres.contains(extra)) {
          genres.add(extra);
        }
      }
    }
    genres.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return genres;
  }

  Future<void> _selectSourceByKey(String key) async {
    if (key == _tmdbDefaultSourceKey) {
      _selectSource(null);
      return;
    }
    if (key.startsWith(_iptvSourceKeyPrefix)) {
      final id = key.substring(_iptvSourceKeyPrefix.length);
      final match =
          _visibleIptvSources.where((s) => s.id == id).firstOrNull;
      if (match == null) return;
      if (_isIptvSourceLocked(match)) {
        final ok = await FloxRatingsFilterChip.promptUnlockWithPin(
          context,
          reason: 'Enter profile PIN to unlock ${match.name}.',
        );
        if (!ok || !mounted) return;
      }
      _selectIptvSource(match);
      return;
    }
    final match = _visibleStremioSources
        .where((s) => s.manifestUrl == key)
        .firstOrNull;
    if (match != null) {
      _selectSource(match);
    }
  }

  void _selectSource(StremioAddonCatalogSource? source) {
    if (!_isIptvMode &&
        _selectedStremioSource?.manifestUrl == source?.manifestUrl) {
      return;
    }
    setState(() {
      _selectedIptvSource = null;
      _selectedIptvType = 'all';
      _selectedIptvSort = 'recent';
      _iptvHasMore = false;
      _selectedStremioSource = source;
      _playableAutoDeepenCount = 0;
      _stremioShuffleOnNextLoad = false;
      if (source != null) {
        final types = source.supportedTypes;
        _selectedStremioType = types.isNotEmpty ? types.first : 'movie';
        final matchingCatalogs =
            _stremioCatalogOptions(source, _selectedStremioType);
        _selectedStremioCatalog = matchingCatalogs.isNotEmpty
            ? matchingCatalogs.first
            : source.catalogs.firstOrNull;
        _selectedStremioGenre = 'All';
        _selectedStremioSort = 'default';
      } else {
        _selectedStremioCatalog = null;
        _selectedStremioGenre = 'All';
      }
    });
    _scheduleQuery(immediate: true);
  }

  void _selectIptvSource(IptvPlaylistSource source) {
    if (_selectedIptvSource?.id == source.id) return;
    setState(() {
      _selectedStremioSource = null;
      _selectedStremioCatalog = null;
      _selectedStremioGenre = 'All';
      _selectedStremioSort = 'default';
      _stremioHasMore = false;
      _selectedIptvSource = source;
      _selectedIptvType = 'all';
      _selectedIptvSort = 'recent';
      _iptvHasMore = false;
      _playableAutoDeepenCount = 0;
      _stremioShuffleOnNextLoad = false;
    });
    _scheduleQuery(immediate: true);
  }

  void _selectStremioType(String type) {
    final source = _selectedStremioSource;
    if (source == null || _selectedStremioType == type) return;
    final matching = _stremioCatalogOptions(source, type);
    final prevId = _selectedStremioCatalog?.id;
    final nextCatalog = (prevId != null
            ? matching.where((c) => c.id == prevId).firstOrNull
            : null) ??
        matching.firstOrNull;
    final nextGenres = _stremioGenreOptions(source, nextCatalog, type);
    setState(() {
      _selectedStremioType = type;
      _selectedStremioCatalog = nextCatalog;
      if (_selectedStremioGenre != 'All' &&
          !nextGenres.contains(_selectedStremioGenre)) {
        _selectedStremioGenre = 'All';
      }
    });
    _scheduleQuery(immediate: true);
  }

  void _selectStremioCatalog(StremioAddonCatalogSpec catalog) {
    final source = _selectedStremioSource;
    if (source == null) return;
    if (_selectedStremioCatalog?.id == catalog.id &&
        _selectedStremioCatalog?.type == catalog.type) {
      return;
    }
    final nextGenres =
        _stremioGenreOptions(source, catalog, _selectedStremioType);
    setState(() {
      _selectedStremioCatalog = catalog;
      if (_selectedStremioGenre != 'All' &&
          !nextGenres.contains(_selectedStremioGenre)) {
        _selectedStremioGenre = 'All';
      }
    });
    _scheduleQuery(immediate: true);
  }

  Future<void> _bootstrap() async {
    final profile = await FloxProfileStorage.getActiveProfile();
    if (!mounted) return;
    ParentalControlService.instance.syncFromProfile(profile);
    if (mounted) setState(() {});
    unawaited(_loadStremioSources());
    await _executeDiscoverQuery(page: 1, append: false);
  }

  void _scheduleQuery({bool immediate = false}) {
    _debounceTimer?.cancel();
    if (immediate) {
      unawaited(_executeDiscoverQuery(page: 1, append: false));
      return;
    }
    _debounceTimer = Timer(const Duration(milliseconds: 280), () {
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

  void _selectGenre(FloxGenreOption genre) {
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

  void _selectScore(FloxRatingFilterOption score) {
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
    _selectedStremioGenre = 'All';
    _selectedStremioSort = 'default';
    _selectedIptvType = 'all';
    _selectedIptvSort = 'recent';
    _iptvHasMore = false;
    _stremioShuffleOnNextLoad = false;
    _playableNowOnly = false;
    _freshGlobalMode = false;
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

  Future<http.Response> _fetchTmdbWithFallback(
    http.Client client,
    String path, {
    Map<String, String> queryParameters = const {},
    required String apiKey,
  }) async {
    final primaryReq = FloxIptvIngestionService.buildTmdbRequest(
      path,
      queryParameters: queryParameters,
      apiKeyOrToken: apiKey,
      hostOverride: _useTmdbMirror ? 'api.tmdb.org' : null,
    );
    try {
      final res =
          await _cancelableGet(client, primaryReq.uri, primaryReq.headers);
      if (res.statusCode < 500 || _useTmdbMirror) {
        return res;
      }
    } catch (_) {
      if (_useTmdbMirror) rethrow;
    }

    final fallbackReq = FloxIptvIngestionService.buildTmdbRequest(
      path,
      queryParameters: queryParameters,
      apiKeyOrToken: apiKey,
      hostOverride: 'api.tmdb.org',
    );
    final res =
        await _cancelableGet(client, fallbackReq.uri, fallbackReq.headers);
    if (res.statusCode < 500) {
      _useTmdbMirror = true;
    }
    return res;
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
    final canUseTrendingEndpoint = !_freshGlobalMode &&
        _selectedSort.isTrending &&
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

    if (_freshGlobalMode) {
      path = isTv ? '/3/discover/tv' : '/3/discover/movie';
      qp.addAll(
        FloxIptvIngestionService.buildFreshGlobalQueryParams(isTv: isTv),
      );
      qp['include_adult'] = _effectiveIncludeAdult ? 'true' : 'false';
      final genreQuery =
          isTv ? _selectedGenre.tvGenreQuery : _selectedGenre.movieGenreQuery;
      if (genreQuery.isNotEmpty) {
        qp['with_genres'] = genreQuery;
      }
      if (_selectedLanguage.code != 'all') {
        qp['with_original_language'] = _selectedLanguage.code;
      }
    } else if (canUseTrendingEndpoint) {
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
      if (_selectedScore.isUnrated) {
        qp.remove('vote_count.gte');
        qp.remove('vote_average.gte');
        qp['vote_count.lte'] = '0';
        qp['vote_average.lte'] = '0';
      } else if (_selectedScore.minVoteAverage != null) {
        qp['vote_average.gte'] = '${_selectedScore.minVoteAverage}';
        qp['vote_count.gte'] = qp['vote_count.gte'] ?? '15';
      }
    }

    final enforcedQp = ParentalControlService.instance.enforceTmdbDiscoverParams(
      qp,
      isDiscoverEndpoint: !canUseTrendingEndpoint,
      isTv: isTv,
    );
    qp
      ..clear()
      ..addAll(enforcedQp);

    List<_DiscoverTitleItem> parsed = [];
    int totalPages = 1;
    int totalResults = 0;

    if (!canUseTrendingEndpoint && _selectedMaturity != null && !isTv) {
      final regionQueries = _selectedMaturity!.movieRegionQueries;
      final futures = regionQueries.map((entry) async {
        final rQp = Map<String, String>.from(qp)
          ..['certification_country'] = entry.$1
          ..['certification'] = entry.$2;
        final res = await _fetchTmdbWithFallback(
          client,
          path,
          queryParameters: rQp,
          apiKey: apiKey,
        );
        if (res.statusCode != 200) return (const <dynamic>[], 1, 0);
        final decoded =
            await compute(_decodeTmdbPayloadInIsolate, res.bodyBytes);
        if (decoded.isEmpty) return (const <dynamic>[], 1, 0);
        return (
          (decoded['results'] as List?) ?? const [],
          (decoded['total_pages'] as num?)?.toInt() ?? 1,
          (decoded['total_results'] as num?)?.toInt() ?? 0,
        );
      });
      final responses = await Future.wait(futures);
      if (!mounted || seq != _activeQueryToken) {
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
      final res = await _fetchTmdbWithFallback(
        client,
        path,
        queryParameters: tQp,
        apiKey: apiKey,
      );
      if (!mounted || seq != _activeQueryToken) {
        return (items: const <_DiscoverTitleItem>[], totalPages: 1, totalResults: 0);
      }
      final candidates = <_DiscoverTitleItem>[];
      if (res.statusCode == 200) {
        final decoded =
            await compute(_decodeTmdbPayloadInIsolate, res.bodyBytes);
        if (decoded.isNotEmpty) {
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
        if (!mounted || seq != _activeQueryToken) {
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
      var res = await _fetchTmdbWithFallback(
        client,
        path,
        queryParameters: qp,
        apiKey: apiKey,
      );
      if (!mounted || seq != _activeQueryToken) {
        return (items: const <_DiscoverTitleItem>[], totalPages: 1, totalResults: 0);
      }

      List<dynamic> rawList = const [];
      if (res.statusCode == 200) {
        final decoded =
            await compute(_decodeTmdbPayloadInIsolate, res.bodyBytes);
        if (decoded.isNotEmpty) {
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
          res = await _fetchTmdbWithFallback(
            client,
            path,
            queryParameters: fallbackQp,
            apiKey: apiKey,
          );
          if (!mounted || seq != _activeQueryToken) {
            return (
              items: const <_DiscoverTitleItem>[],
              totalPages: 1,
              totalResults: 0
            );
          }
          if (res.statusCode == 200) {
            final decoded =
                await compute(_decodeTmdbPayloadInIsolate, res.bodyBytes);
            if (decoded.isNotEmpty) {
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

  Future<void> _enrichMissingRatings(
    List<_DiscoverTitleItem> items, {
    required int seq,
  }) async {
    final toFetch = <_DiscoverTitleItem>[];
    final cachedUpdates = <String, ({String rating, double vote})>{};

    for (final item in items.take(40)) {
      final hasRating = item.rating.trim().isNotEmpty &&
          item.rating.trim() != '0' &&
          item.rating.trim() != '0.0' &&
          item.rating.trim().toUpperCase() != 'N/A';
      if (hasRating || item.voteAverage > 0) continue;

      final imdb = item.imdbId.trim().startsWith('tt')
          ? item.imdbId.trim()
          : (item.tmdbId.trim().startsWith('tt') ? item.tmdbId.trim() : '');
      final isNumericTmdb = RegExp(r'^\d+$').hasMatch(item.tmdbId.trim());
      if (imdb.isEmpty && !isNumericTmdb) continue;

      final cacheKey = imdb.isNotEmpty
          ? '${item.mediaType}:$imdb'
          : '${item.mediaType}:tmdb:${item.tmdbId.trim()}';
      final cached = _ratingCache[cacheKey];
      if (cached != null) {
        if (cached.vote > 0) {
          cachedUpdates['${item.mediaType}:${item.tmdbId}'] = cached;
        }
      } else {
        toFetch.add(item);
      }
    }

    if (cachedUpdates.isNotEmpty && mounted && seq == _activeQueryToken) {
      setState(() {
        _results = _results.map((r) {
          final hit = cachedUpdates['${r.mediaType}:${r.tmdbId}'];
          if (hit == null) return r;
          return r.copyWithRating(rating: hit.rating, voteAverage: hit.vote);
        }).toList();
      });
    }

    if (toFetch.isEmpty) return;

    final tmdbKey = await FloxProfileStorage.hydrateTmdbApiKeyFromPrefs();
    final client = FloxIptvIngestionService.createClient(
      connectionTimeout: const Duration(seconds: 6),
    );
    try {
      for (var i = 0; i < toFetch.length; i += 6) {
        if (!mounted || seq != _activeQueryToken) return;
        final batch = toFetch.sublist(i, math.min(i + 6, toFetch.length));
        final batchUpdates = <String, ({String rating, double vote})>{};

        await Future.wait(batch.map((item) async {
          final imdb = item.imdbId.trim().startsWith('tt')
              ? item.imdbId.trim()
              : (item.tmdbId.trim().startsWith('tt') ? item.tmdbId.trim() : '');
          final isNumericTmdb = RegExp(r'^\d+$').hasMatch(item.tmdbId.trim());
          final cacheKey = imdb.isNotEmpty
              ? '${item.mediaType}:$imdb'
              : '${item.mediaType}:tmdb:${item.tmdbId.trim()}';

          if (imdb.isNotEmpty) {
            final metaType = item.mediaType == 'series' ? 'series' : 'movie';
            try {
              final uri = Uri.https(
                'v3-cinemeta.strem.io',
                '/meta/$metaType/${Uri.encodeComponent(imdb)}.json',
              );
              final res = await client
                  .get(uri)
                  .timeout(const Duration(seconds: 4));
              if (res.statusCode == 200) {
                final decoded = jsonDecode(utf8.decode(res.bodyBytes));
                if (decoded is Map) {
                  final meta = decoded['meta'];
                  if (meta is Map) {
                    final rawRating = (meta['imdbRating'] ??
                            meta['rating'] ??
                            meta['vote_average'] ??
                            '')
                        .toString()
                        .replaceAll('/10', '')
                        .trim();
                    final vote = double.tryParse(rawRating) ?? 0.0;
                    if (vote > 0) {
                      final formatted = vote.toStringAsFixed(1);
                      final entry = (rating: formatted, vote: vote);
                      _ratingCache[cacheKey] = entry;
                      batchUpdates['${item.mediaType}:${item.tmdbId}'] = entry;
                      return;
                    }
                  }
                }
              }
            } catch (_) {}
          } else if (isNumericTmdb && tmdbKey.isNotEmpty) {
            final tmdbType = item.mediaType == 'series' ? 'tv' : 'movie';
            try {
              final res = await _fetchTmdbWithFallback(
                client,
                '/3/$tmdbType/${item.tmdbId.trim()}',
                queryParameters: const {},
                apiKey: tmdbKey,
              ).timeout(const Duration(seconds: 4));
              if (res.statusCode == 200) {
                final decoded =
                    jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
                if (decoded is Map) {
                  final rawVote = decoded['vote_average'];
                  final vote = rawVote is num
                      ? rawVote.toDouble()
                      : (double.tryParse('$rawVote') ?? 0.0);
                  if (vote > 0) {
                    final formatted = vote.toStringAsFixed(1);
                    final entry = (rating: formatted, vote: vote);
                    _ratingCache[cacheKey] = entry;
                    batchUpdates['${item.mediaType}:${item.tmdbId}'] = entry;
                    return;
                  }
                }
              }
            } catch (_) {}
          }
          _ratingCache[cacheKey] = (rating: '', vote: 0.0);
        }));

        if (batchUpdates.isNotEmpty && mounted && seq == _activeQueryToken) {
          setState(() {
            _results = _results.map((r) {
              final hit = batchUpdates['${r.mediaType}:${r.tmdbId}'];
              if (hit == null) return r;
              return r.copyWithRating(rating: hit.rating, voteAverage: hit.vote);
            }).toList();
          });
        }
      }
    } finally {
      client.close();
    }
  }

  void _handleDiscoverBack() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      widget.onBackToHome?.call();
    }
  }

  Future<void> _executeDiscoverQuery({
    required int page,
    required bool append,
    bool forceRefresh = false,
  }) async {
    final seq = ++_activeQueryToken;
    if (!append) {
      DiscoverStreamProbeService.instance.clearPendingQueue();
    }
    _activeClient?.close();
    final client = FloxIptvIngestionService.createClient(
      connectionTimeout: const Duration(seconds: 12),
    );
    _activeClient = client;

    if (_selectedIptvSource != null) {
      final iptvSource = _selectedIptvSource!;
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
        const pageSize = 40;
        final yearParam = switch (_selectedYear.id) {
          'all' => 'All',
          'classic' => 'Classic',
          _ => _selectedYear.id,
        };
        final minRatingParam = _selectedScore.isUnrated
            ? -1.0
            : (_selectedScore.minVoteAverage ?? 0.0);
        final genreParam =
            _selectedGenre.isAll ? 'All' : _selectedGenre.label;
        final langParam =
            _selectedLanguage.code == 'all' ? 'All' : _selectedLanguage.label;
        final yearRx = RegExp(r'\b(19|20)\d{2}\b');

        final kinds = _selectedIptvType == 'all'
            ? const ['movie', 'series']
            : <String>[_selectedIptvType];
        final perKindLimit = kinds.length == 2 ? pageSize ~/ 2 : pageSize;

        final responses = await Future.wait(kinds.map((kind) {
          final offset = append
              ? _results.where((r) => r.mediaType == kind).length
              : 0;
          return FloxIptvDatabase.instance.queryVodItems(
            kind: kind,
            sourceName: iptvSource.name,
            genre: genreParam,
            year: yearParam,
            minRating: minRatingParam,
            language: langParam,
            sortBy: _selectedIptvSort,
            limit: perKindLimit,
            offset: offset,
          );
        }));
        if (!mounted || seq != _activeQueryToken) return;

        final rawVod = <FloxVodItem>[];
        var total = 0;
        for (final r in responses) {
          total += r.total;
          rawVod.addAll(r.items);
        }

        final parsed = rawVod
            .where((v) {
              final genres = v.genre
                  .split(RegExp(r'[,/|•]+'))
                  .map((g) => g.trim())
                  .where((g) => g.isNotEmpty);
              final isAdultVod = ParentalControlService.instance
                  .isAdultIptvText('${v.name} ${v.group} ${v.genre}');
              return !ParentalControlService.instance.shouldHideItem(
                isAdult: isAdultVod,
                title: v.name,
                genres: genres,
              );
            })
            .map((v) {
              final yrMatch = yearRx.firstMatch(v.releaseDate);
              final vote = double.tryParse(v.rating.trim()) ?? 0.0;
              return _DiscoverTitleItem(
                tmdbId: v.tmdbId.isNotEmpty ? v.tmdbId : v.id,
                mediaType: v.kind == 'series' ? 'series' : 'movie',
                canonicalTitle: v.name,
                originalTitle: v.name,
                originalLanguage: '',
                releaseDate: v.releaseDate,
                releaseYear: yrMatch?.group(0) ?? '',
                rating: vote > 0 ? vote.toStringAsFixed(1) : v.rating,
                voteAverage: vote,
                adult: ParentalControlService.instance
                    .isAdultIptvText('${v.name} ${v.group} ${v.genre}'),
                synopsis: v.plot,
                posterUrl: v.posterUrl,
                backdropUrl: v.backdropUrl,
                iptvVodItem: v,
              );
            })
            .toList();

        if (_stremioShuffleOnNextLoad && !append && parsed.length > 1) {
          parsed.shuffle();
          _stremioShuffleOnNextLoad = false;
        }

        final combined = append ? [..._results, ...parsed] : parsed;
        final seenIds = <String>{};
        final deduped = <_DiscoverTitleItem>[];
        for (final item in combined) {
          final key = item.iptvVodItem?.id ?? '${item.mediaType}:${item.tmdbId}';
          if (seenIds.add(key)) deduped.add(item);
        }
        final hasMore = deduped.length < total && parsed.isNotEmpty;
        setState(() {
          _results = deduped;
          _currentPage = page;
          _totalPages = hasMore ? page + 1 : page;
          _iptvHasMore = hasMore;
          _totalResults = total;
          _isLoading = false;
          _isLoadingMore = false;
          _errorMessage = null;
        });
        if (!append && !_claimedInitialPosterFocus && deduped.isNotEmpty) {
          _claimedInitialPosterFocus = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted &&
                _firstPosterNode.context != null &&
                _firstPosterNode.canRequestFocus) {
              _firstPosterNode.requestFocus();
            }
          });
        }
      } catch (e) {
        if (!mounted || seq != _activeQueryToken) return;
        setState(() {
          _isLoading = false;
          _isLoadingMore = false;
          _iptvHasMore = false;
          _errorMessage = 'Failed to load ${iptvSource.name}: $e';
        });
      } finally {
        if (identical(_activeClient, client)) {
          _activeClient = null;
        }
        client.close();
      }
      return;
    }

    if (_selectedStremioSource != null) {
      final source = _selectedStremioSource!;
      final allowAdult = ParentalControlService.instance.isAdultUnlocked;
      final catalogOptions = _stremioCatalogOptions(source, _selectedStremioType);
      final catalog = _selectedStremioCatalog ??
          catalogOptions.firstOrNull ??
          source.catalogs.first;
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
        final genreParam = _selectedStremioGenre == 'All'
            ? null
            : _selectedStremioGenre;
        final targetCatalogs = _selectedStremioType == 'all'
            ? source.catalogs.where((c) {
                if (c.id != catalog.id) return false;
                if (!allowAdult &&
                    (ParentalControlService.instance.isAdultLabel(c.name) ||
                        ParentalControlService.instance.isAdultLabel(c.id) ||
                        ParentalControlService.instance.isAdultLabel(c.type))) {
                  return false;
                }
                return true;
              }).toList()
            : <StremioAddonCatalogSpec>[catalog];
        final effectiveCatalogs = targetCatalogs.isNotEmpty
            ? targetCatalogs
            : <StremioAddonCatalogSpec>[catalog];
        final skip = append
            ? (_results.length ~/ math.max(1, effectiveCatalogs.length))
            : 0;
        final batches = await Future.wait(
          effectiveCatalogs.map(
            (cat) => StremioAddonsCatalogService.fetchCatalogItems(
              source: source,
              catalog: cat,
              genre: genreParam,
              skip: skip,
              client: client,
            ),
          ),
        );
        if (!mounted || seq != _activeQueryToken) return;

        // Interleave results cleanly across types when Type == 'all'
        final metas = <StremioCatalogMetaItem>[];
        var maxLen = 0;
        for (final b in batches) {
          if (b.length > maxLen) maxLen = b.length;
        }
        for (var i = 0; i < maxLen; i++) {
          for (final b in batches) {
            if (i < b.length) metas.add(b[i]);
          }
        }

        var parsed = metas
            .where((m) => !ParentalControlService.instance.shouldHideItem(
                  isAdult: m.adult,
                  title: m.name,
                  genres: m.genres,
                ))
            .where((m) {
              if (_selectedScore.isUnrated && m.voteAverage > 0) {
                return false;
              }
              if (_selectedScore.minVoteAverage != null &&
                  m.voteAverage < _selectedScore.minVoteAverage!) {
                return false;
              }
              if (_selectedYear.id != 'all') {
                final yr = int.tryParse(m.releaseYear);
                if (yr == null) return false;
                if (_selectedYear.exactYear != null &&
                    yr != _selectedYear.exactYear) {
                  return false;
                }
                if (_selectedYear.gteDate != null) {
                  final minYr =
                      int.tryParse(_selectedYear.gteDate!.substring(0, 4));
                  if (minYr != null && yr < minYr) return false;
                }
                if (_selectedYear.lteDate != null) {
                  final maxYr =
                      int.tryParse(_selectedYear.lteDate!.substring(0, 4));
                  if (maxYr != null && yr > maxYr) return false;
                }
              }
              if (_selectedMaturity != null) {
                if (_selectedMaturity!.includeAdult && !m.adult) return false;
                if (!_selectedMaturity!.includeAdult && m.adult) return false;
              }
              return true;
            })
            .map((m) {
          return _DiscoverTitleItem(
            tmdbId: m.tmdbId,
            imdbId: m.imdbId,
            mediaType: m.mediaType,
            canonicalTitle: m.name,
            originalTitle: m.name,
            originalLanguage: '',
            releaseDate: m.releaseYear.isNotEmpty ? '${m.releaseYear}-01-01' : '',
            releaseYear: m.releaseYear,
            rating: m.rating,
            voteAverage: m.voteAverage,
            adult: m.adult,
            synopsis: m.description,
            posterUrl: m.poster,
            backdropUrl: m.background,
          );
        }).toList();

        if (_stremioShuffleOnNextLoad && !append && parsed.length > 1) {
          parsed.shuffle();
          _stremioShuffleOnNextLoad = false;
        } else if (_selectedStremioSort == 'rating_desc') {
          parsed.sort((a, b) => b.voteAverage.compareTo(a.voteAverage));
        } else if (_selectedStremioSort == 'rating_asc') {
          parsed.sort((a, b) => a.voteAverage.compareTo(b.voteAverage));
        } else if (_freshGlobalMode || _selectedStremioSort == 'latest') {
          parsed.sort((a, b) => b.releaseDate.compareTo(a.releaseDate));
        } else if (_selectedStremioSort == 'classic') {
          parsed.sort((a, b) => a.releaseDate.compareTo(b.releaseDate));
        }

        final combined = append ? [..._results, ...parsed] : parsed;
        final deduped = <_DiscoverTitleItem>[];
        final seenKeys = <String>{};
        final imdbRx = RegExp(r'^tt\d+$', caseSensitive: false);
        for (final item in combined) {
          final imdbKey = imdbRx.hasMatch(item.imdbId.trim())
              ? 'imdb:${item.imdbId.trim().toLowerCase()}'
              : (imdbRx.hasMatch(item.tmdbId.trim())
                  ? 'imdb:${item.tmdbId.trim().toLowerCase()}'
                  : '');
          final titleYearKey =
              'ty:${item.canonicalTitle.toLowerCase().trim()}|${item.releaseYear}';
          final idKey = '${item.mediaType}:${item.tmdbId}';
          if (imdbKey.isNotEmpty) {
            if (!seenKeys.add(imdbKey)) continue;
            seenKeys.add(titleYearKey);
          } else {
            if (!seenKeys.add(titleYearKey) || !seenKeys.add(idKey)) continue;
          }
          deduped.add(item);
        }

        final canPaginate =
            effectiveCatalogs.any((c) => c.supportsSkip) && metas.isNotEmpty;
        setState(() {
          _results = deduped;
          _currentPage = page;
          _totalPages = canPaginate ? page + 1 : page;
          _stremioHasMore = canPaginate;
          _totalResults = deduped.length;
          _isLoading = false;
          _isLoadingMore = false;
          _errorMessage = null;
        });
        if (!append && !_claimedInitialPosterFocus && deduped.isNotEmpty) {
          _claimedInitialPosterFocus = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted &&
                _firstPosterNode.context != null &&
                _firstPosterNode.canRequestFocus) {
              _firstPosterNode.requestFocus();
            }
          });
        }
        _probeVisibleItems(parsed, forceRefresh: forceRefresh);
      } catch (e) {
        if (!mounted || seq != _activeQueryToken) return;
        setState(() {
          _isLoading = false;
          _isLoadingMore = false;
          _stremioHasMore = false;
          _errorMessage =
              'Failed to load ${source.addonName} (${catalog.name}): $e';
        });
      } finally {
        if (identical(_activeClient, client)) {
          _activeClient = null;
        }
        client.close();
      }
      return;
    }

    final apiKey = FloxSettingsStore.tmdbApiKey.trim();
    if (apiKey.isEmpty) {
      if (!mounted || seq != _activeQueryToken) return;
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
        _errorMessage =
            'TMDB API Key is not configured. Add it in Settings → Metadata, or switch SOURCE to an installed Stremio addon.';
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
        if (!mounted || seq != _activeQueryToken) return;
      }

      // Fetch Pages 1-2 on initial load for fast first paint,
      // and 1 page per batch on scroll / Playable Now auto-deepening.
      final pagesToFetch = !append && page == 1
          ? const [1, 2]
          : [page];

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
        if (!mounted || seq != _activeQueryToken) return;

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
        if (!mounted || seq != _activeQueryToken) return;

        for (final b in batches) {
          parsed.addAll(b.items);
          if (b.totalPages > maxTotalPages) maxTotalPages = b.totalPages;
          if (b.totalResults > computedTotalResults) {
            computedTotalResults = b.totalResults;
          }
        }
      }

      if (_selectedScore.isUnrated) {
        parsed = parsed.where((item) => item.voteAverage <= 0).toList();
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

      if (_stremioShuffleOnNextLoad && !append && parsed.length > 1) {
        parsed.shuffle();
        _stremioShuffleOnNextLoad = false;
      } else if (_selectedGenre.id == 'adult') {
        parsed.sort((a, b) {
          if (a.adult != b.adult) return a.adult ? -1 : 1;
          return b.voteAverage.compareTo(a.voteAverage);
        });
      } else if (_selectedSort.id == 'top_rated') {
        parsed.sort((a, b) => b.voteAverage.compareTo(a.voteAverage));
      } else if (_freshGlobalMode || _selectedSort.id == 'latest') {
        parsed.sort((a, b) => b.releaseDate.compareTo(a.releaseDate));
      } else if (_selectedSort.id == 'classic') {
        parsed.sort((a, b) => a.releaseDate.compareTo(b.releaseDate));
      }

      if (!mounted || seq != _activeQueryToken) return;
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
      if (!append && !_claimedInitialPosterFocus && deduped.isNotEmpty) {
        _claimedInitialPosterFocus = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              _firstPosterNode.context != null &&
              _firstPosterNode.canRequestFocus) {
            _firstPosterNode.requestFocus();
          }
        });
      }

      // Kick off background stream probing for visible cards.
      _probeVisibleItems(parsed, forceRefresh: forceRefresh);

      // When Playable Now is active, keep fetching deeper pages until we have
      // a solid grid of playable titles (bounded per batch).
      if (_playableNowOnly &&
          _currentPage < _totalPages &&
          _playableAutoDeepenCount < 3) {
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
      if (!mounted || seq != _activeQueryToken) return;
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
        final poster = FloxPosterArtwork.normalizeImageUrl(
          (raw['poster'] ?? '').toString(),
          preferW500: true,
        );
        if (id.isEmpty || name.isEmpty || poster.isEmpty) continue;
        final rawGenres = ((raw['genres'] as List?) ?? const [])
            .map((g) => g.toString())
            .toList();
        final cert = (raw['certification'] ?? raw['maturity'] ?? '').toString();
        if (ParentalControlService.instance.shouldHideItem(
          isAdult: raw['adult'] == true,
          title: name,
          rating: cert,
          genres: rawGenres,
        )) {
          continue;
        }
        if (genreLabel.isNotEmpty) {
          final genres = rawGenres.map((g) => g.toLowerCase()).toList();
          if (!genres.any((g) => g.contains(genreLabel))) continue;
        }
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
            maturityRating: cert,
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
      if (!mounted || seq != _activeQueryToken) return const [];
      final batch = toResolve.skip(i).take(6);
      await Future.wait(batch.map((item) async {
        try {
          final res = await _fetchTmdbWithFallback(
            client,
            '/3/tv/${item.tmdbId}/content_ratings',
            queryParameters: const {},
            apiKey: apiKey,
          );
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
      if (ParentalControlService.instance.isAdultTmdbItem(rawMap)) {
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
      final rawVote = raw['vote_average'];
      final voteAvg = rawVote is num
          ? rawVote.toDouble()
          : (double.tryParse('$rawVote') ?? 0.0);
      final rating = voteAvg > 0 ? voteAvg.toStringAsFixed(1) : '';
      final posterPath = (raw['poster_path'] ?? '').toString().trim();
      final normPoster = FloxPosterArtwork.normalizeImageUrl(
        posterPath,
        preferW500: true,
      );
      final hasValidPoster = normPoster.isNotEmpty;
      if (_freshGlobalMode && !hasValidPoster) {
        continue;
      }
      final backdropPath = (raw['backdrop_path'] ?? '').toString().trim();
      final normBackdrop = FloxPosterArtwork.normalizeImageUrl(
        backdropPath,
        isBackdrop: true,
      );
      final posterUrl = hasValidPoster ? normPoster : normBackdrop;
      final backdropUrl = normBackdrop.isNotEmpty ? normBackdrop : posterUrl;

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
    unawaited(_enrichMissingRatings(items, seq: _activeQueryToken));
    for (final item in items.take(24)) {
      unawaited(
        DiscoverStreamProbeService.instance.probeTitle(
          tmdbId: item.tmdbId,
          mediaType: item.mediaType,
          canonicalTitle: item.canonicalTitle,
          originalTitle: item.originalTitle,
          releaseYear: item.releaseYear,
          imdbId: item.imdbId.isNotEmpty ? item.imdbId : null,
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
    final now = DateTime.now();
    for (final item in _results) {
      final probe = probeSvc.getCached(item.mediaType, item.tmdbId);
      final timedOut = probe != null &&
          probe.isProbing &&
          now.difference(probe.updatedAt) >=
              DiscoverStreamProbeService.maxPendingAge;
      if (probe != null && probe.hasStreams) {
        withStreams.add(item);
      } else if (probe == null || (probe.isProbing && !timedOut)) {
        checking.add(item);
      }
    }
    return [...withStreams, ...checking];
  }

  Future<void> _openCountryPickerDialog() async {
    final options = <FloxFilterBoxOption<FloxCountryOption>>[
      FloxFilterBoxOption<FloxCountryOption>(
        value: FloxCountryCatalog.allCountries,
        label: FloxCountryCatalog.allCountries.name,
        subtitle: 'Global',
      ),
      for (final group in FloxCountryCatalog.continentGroups)
        for (final country in group.countries)
          FloxFilterBoxOption<FloxCountryOption>(
            value: country,
            label: '${country.name} (${country.code})',
            subtitle: group.continent,
          ),
    ];
    final picked = await showFloxFilterBoxDialog<FloxCountryOption>(
      context: context,
      title: 'Select Country',
      options: options,
      currentValue: _selectedCountry,
      columns: 2,
      equals: (a, b) => a.code == b.code,
    );
    if (picked != null && mounted) {
      _selectCountry(picked);
    }
  }

  void _restorePosterFocus(FocusNode? node) {
    if (!mounted || node == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && node.context != null && node.canRequestFocus) {
        node.requestFocus();
      }
    });
  }

  Future<void> _openUnifiedDetailModal(
    _DiscoverTitleItem item, {
    FocusNode? posterFocusNode,
  }) async {
    final vodItem = item.iptvVodItem;
    if (vodItem != null) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => FloxVodDetailsScreen(item: vodItem),
        ),
      );
      _restorePosterFocus(posterFocusNode);
      return;
    }

    final normalizedImdb =
        FloxPlaybackProviderService.normalizeValidImdbId(item.imdbId) ??
            FloxPlaybackProviderService.normalizeValidImdbId(item.tmdbId);
    final normalizedTmdb =
        FloxPlaybackProviderService.normalizeNumericTmdbId(item.tmdbId) ??
            item.tmdbId.trim();

    final cached = DiscoverStreamProbeService.instance
        .getCached(item.mediaType, item.tmdbId);

    if (cached != null && cached.isReady && cached.hasStreams) {
      await _openDiscoverStreamSelector(
        item,
        cached.streams,
        imdbId: cached.imdbId ?? normalizedImdb,
        posterFocusNode: posterFocusNode,
      );
      return;
    }

    if (cached != null && cached.isReady && !cached.hasStreams) {
      await _openDebridFallbackModal(
        item,
        normalizedImdb: cached.imdbId ?? normalizedImdb,
        normalizedTmdb: normalizedTmdb,
        posterFocusNode: posterFocusNode,
      );
      return;
    }

    // Initial fetch is incomplete/unfetched or errored: run unified stream
    // resolver with normalized identifier before deciding 0 streams.
    final probeFuture = DiscoverStreamProbeService.instance.probeTitle(
      tmdbId: normalizedTmdb,
      mediaType: item.mediaType,
      canonicalTitle: item.canonicalTitle,
      originalTitle: item.originalTitle,
      releaseYear: item.releaseYear,
      imdbId: normalizedImdb,
      prioritize: true,
      forceRefresh: cached != null && cached.status == DiscoverProbeStatus.error,
    );

    bool loadingDialogOpen = true;
    unawaited(
      showFloxDialogWithFocusRestore<void>(
        context: context,
        barrierDismissible: true,
        returnFocusNode: posterFocusNode,
        builder: (dialogCtx) => PopScope(
          canPop: true,
          child: Dialog(
            backgroundColor: const Color(0xFF0D111A),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(
                color: _accentCyan.withValues(alpha: 0.4),
                width: 1.3,
              ),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: _accentCyan,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            item.canonicalTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Searching RD, TorBox, FlixStreams, Easynews & HDHub…',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ).whenComplete(() {
        loadingDialogOpen = false;
      }),
    );

    final result = await probeFuture;
    if (!mounted) return;
    if (loadingDialogOpen) {
      Navigator.of(context, rootNavigator: false).pop();
      loadingDialogOpen = false;
    } else {
      // User already cancelled/dismissed loading dialog.
      _restorePosterFocus(posterFocusNode);
      return;
    }

    if (result.hasStreams) {
      await _openDiscoverStreamSelector(
        item,
        result.streams,
        imdbId: result.imdbId ?? normalizedImdb,
        posterFocusNode: posterFocusNode,
      );
    } else {
      await _openDebridFallbackModal(
        item,
        normalizedImdb: result.imdbId ?? normalizedImdb,
        normalizedTmdb: normalizedTmdb,
        posterFocusNode: posterFocusNode,
      );
    }
  }

  Future<void> _openDiscoverStreamSelector(
    _DiscoverTitleItem item,
    List<FloxUnifiedStreamCandidate> rawStreams, {
    String? imdbId,
    FocusNode? posterFocusNode,
  }) async {
    final sorted = List<FloxUnifiedStreamCandidate>.from(rawStreams);
    FloxPlaybackProviderService.sortUnifiedStreamCandidates(sorted);
    final mapped = sorted.map(ResolvedStreamOption.fromUnifiedCandidate).toList();
    final streamsNotifier = ValueNotifier<List<ResolvedStreamOption>>(mapped);
    final loadingNotifier = ValueNotifier<bool>(false);
    final statusNotifier = ValueNotifier<String>(
      'Loaded ${mapped.length} streams • Default preference: 4K | EN Audio | EN Subtitles',
    );
    ResolvedStreamOption? pinned;

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxChooseSourceScreen(
          title: item.canonicalTitle,
          releaseYear: item.releaseYear,
          metaLine: item.metaSummary,
          backdropUrl:
              item.backdropUrl.isNotEmpty ? item.backdropUrl : item.posterUrl,
          streams: mapped,
          streamsListenable: streamsNotifier,
          loadingListenable: loadingNotifier,
          statusListenable: statusNotifier,
          isLoading: false,
          pinnedStream: pinned,
          onSelectStream: (stream) => unawaited(
            _playDiscoverStreamOption(item, stream, imdbId: imdbId),
          ),
          onChoosePlayer: (stream) => unawaited(
            _playDiscoverStreamOption(item, stream, imdbId: imdbId),
          ),
          onPinStream: (stream) {
            pinned = stream;
          },
          onRefresh: () {
            if (loadingNotifier.value) return;
            loadingNotifier.value = true;
            statusNotifier.value = 'Refreshing unified stream sources…';
            unawaited(
              FloxPlaybackProviderService.discoverUnifiedMultiSourceStreams(
                title: item.canonicalTitle,
                mediaType: item.mediaType,
                mediaId: item.tmdbId,
                imdbId: imdbId,
                releaseYear: item.releaseYear,
                season: item.mediaType == 'series' ? 1 : null,
                episode: item.mediaType == 'series' ? 1 : null,
                onProgress: (partial) {
                  streamsNotifier.value = partial
                      .map(ResolvedStreamOption.fromUnifiedCandidate)
                      .toList();
                },
              ).then((finalList) {
                DiscoverStreamProbeService.instance.cacheResolvedStreams(
                  tmdbId: item.tmdbId,
                  mediaType: item.mediaType,
                  canonicalTitle: item.canonicalTitle,
                  releaseYear: item.releaseYear,
                  imdbId: imdbId,
                  streams: finalList,
                );
                streamsNotifier.value = finalList
                    .map(ResolvedStreamOption.fromUnifiedCandidate)
                    .toList();
                statusNotifier.value =
                    'Loaded ${finalList.length} streams • Default preference: 4K | EN Audio | EN Subtitles';
                loadingNotifier.value = false;
              }).catchError((_) {
                loadingNotifier.value = false;
              }),
            );
          },
        ),
      ),
    );
    streamsNotifier.dispose();
    loadingNotifier.dispose();
    statusNotifier.dispose();
    _restorePosterFocus(posterFocusNode);
  }

  Future<void> _playDiscoverStreamOption(
    _DiscoverTitleItem item,
    ResolvedStreamOption stream, {
    String? imdbId,
  }) async {
    var playUrl = stream.url.trim();
    var playHeaders = stream.httpHeaders;
    if (stream.needsDebridResolution ||
        playUrl.isEmpty ||
        playUrl.startsWith('magnet:')) {
      final resolved =
          await FloxPlaybackProviderService.discoverAndResolveDebridStream(
        context,
        title: item.canonicalTitle,
        mediaType: item.mediaType,
        mediaId: item.tmdbId,
        imdbId: imdbId,
        initialMagnetOrHash:
            playUrl.startsWith('magnet:') ? playUrl : stream.infoHash,
        initialFileIdx: stream.fileIdx,
      );
      if (!mounted) return;
      if (resolved == null || !resolved.url.startsWith('http')) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFF1E293B),
            content: Text('Could not resolve direct stream URL.'),
          ),
        );
        return;
      }
      playUrl = resolved.url;
      playHeaders = resolved.headers;
    }

    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxPlayerScreen(
          title: item.canonicalTitle,
          subtitle: item.releaseYear.isNotEmpty
              ? '${stream.providerName} • ${item.releaseYear}'
              : stream.providerName,
          streamUrl: playUrl,
          mediaId: item.tmdbId,
          imdbId: imdbId ?? '',
          mediaType: item.mediaType,
          httpHeaders: playHeaders,
          posterUrl: item.posterUrl,
        ),
      ),
    );
  }

  Future<void> _openDebridFallbackModal(
    _DiscoverTitleItem item, {
    String? normalizedImdb,
    required String normalizedTmdb,
    FocusNode? posterFocusNode,
  }) async {
    final found =
        await showFloxDialogWithFocusRestore<List<FloxUnifiedStreamCandidate>>(
      context: context,
      barrierDismissible: true,
      returnFocusNode: posterFocusNode,
      builder: (dialogCtx) => _DiscoverDebridFallbackDialog(
        item: item,
        normalizedImdb: normalizedImdb,
        normalizedTmdb: normalizedTmdb,
      ),
    );
    if (!mounted) return;
    if (found != null && found.isNotEmpty) {
      DiscoverStreamProbeService.instance.cacheResolvedStreams(
        tmdbId: normalizedTmdb,
        mediaType: item.mediaType,
        canonicalTitle: item.canonicalTitle,
        releaseYear: item.releaseYear,
        imdbId: normalizedImdb,
        streams: found,
      );
      await _openDiscoverStreamSelector(
        item,
        found,
        imdbId: normalizedImdb,
        posterFocusNode: posterFocusNode,
      );
    } else {
      _restorePosterFocus(posterFocusNode);
    }
  }

  int _gridColumnsForWidth(double width) {
    if (width >= 1360) return 6;
    if (width >= 1080) return 5;
    if (width >= 780) return 4;
    if (width >= 540) return 3;
    return 2;
  }

  void _scrollToTopIfNeeded() {
    if (_mainScrollCtrl.hasClients && _mainScrollCtrl.offset > 0) {
      _mainScrollCtrl.jumpTo(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final displayed = _displayedItems;
    final probeSvc = DiscoverStreamProbeService.instance;

    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final cols = _gridColumnsForWidth(constraints.maxWidth);
            final horizontalPad = constraints.maxWidth >= 900 ? 28.0 : 16.0;
            final gridInnerWidth = math.max(
              120.0,
              constraints.maxWidth - (horizontalPad * 2) - ((cols - 1) * 14.0),
            );
            final cardWidth = gridInnerWidth / cols;
            final dpr = MediaQuery.devicePixelRatioOf(context);
            final posterCacheWidth =
                (cardWidth * dpr).round().clamp(240, 520);

            return CustomScrollView(
              controller: _mainScrollCtrl,
              scrollCacheExtent: const ScrollCacheExtent.pixels(360.0),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                      horizontalPad, 10, horizontalPad, 8),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Row 1: Menu + Back + Welcome clearance header, followed by wrapping filter pills
                        RepaintBoundary(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ConstrainedBox(
                                constraints:
                                    const BoxConstraints(minHeight: 42),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    SizedBox(
                                      width: math.max(
                                        0.0,
                                        144.0 - horizontalPad,
                                      ),
                                    ),
                                    FloxCompactBackButton(
                                      focusNode: _backButtonNode,
                                      tooltip: 'Back to Home',
                                      onPressed: _handleDiscoverBack,
                                      onKeyEvent: (_, event) {
                                        if (event is! KeyDownEvent &&
                                            event is! KeyRepeatEvent) {
                                          return KeyEventResult.ignored;
                                        }
                                        if (event.logicalKey ==
                                            LogicalKeyboardKey.arrowLeft) {
                                          FloxNavShell.instance
                                              .openMenuDrawer(context);
                                          return KeyEventResult.handled;
                                        }
                                        if (event.logicalKey ==
                                            LogicalKeyboardKey.arrowDown) {
                                          _firstFilterNode.requestFocus();
                                          return KeyEventResult.handled;
                                        }
                                        return KeyEventResult.ignored;
                                      },
                                    ),
                                    const SizedBox(width: 12),
                                    const Text(
                                      'Discover',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: FloxTypography.screenTitleSize,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    if (_isLoading) ...[
                                      const SizedBox(width: 10),
                                      const SizedBox(
                                        width: 15,
                                        height: 15,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: _accentCyan,
                                        ),
                                      ),
                                    ],
                                    const Spacer(),
                                    // Reserve top-right clearance for HomeScreen's Welcome greeting overlay
                                    const SizedBox(width: 220),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),
                              FocusTraversalGroup(
                                policy: OrderedTraversalPolicy(),
                                child: Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    _DiscoverDropdownPill<String>(
                                      focusNode: _firstFilterNode,
                                      autofocus: true,
                                      onFocusGained: _scrollToTopIfNeeded,
                                      icon: _isIptvMode
                                          ? Icons.live_tv_rounded
                                          : (_isStremioMode
                                              ? Icons.extension_rounded
                                              : Icons.movie_filter_rounded),
                                      label: 'Source',
                                      modalTitle: 'Filter by Source',
                                      valueLabel: _isIptvMode
                                          ? _selectedIptvSource!.name
                                          : (_selectedStremioSource
                                                  ?.addonName ??
                                              'TMDB (Default)'),
                                      active: _isStremioMode || _isIptvMode,
                                      options: [
                                        const _DiscoverDropdownOption<String>(
                                          value: _tmdbDefaultSourceKey,
                                          label: 'TMDB (Default)',
                                          subtitle: 'Global metadata catalog',
                                        ),
                                        for (final src in _visibleStremioSources)
                                          _DiscoverDropdownOption<String>(
                                            value: src.manifestUrl,
                                            label: src.addonName,
                                            subtitle: src.manifestUrl
                                                    .toLowerCase()
                                                    .contains(
                                                        'v3-cinemeta.strem.io')
                                                ? 'Cinemeta catalog'
                                                : 'Configured addon catalog',
                                          ),
                                        for (final iptv in _visibleIptvSources)
                                          _DiscoverDropdownOption<String>(
                                            value:
                                                '$_iptvSourceKeyPrefix${iptv.id}',
                                            label: iptv.name.trim().isNotEmpty
                                                ? iptv.name.trim()
                                                : 'IPTV Playlist',
                                            subtitle: _isIptvSourceLocked(iptv)
                                                ? 'PIN required to unlock'
                                                : 'IPTV • Movies & Series',
                                            trailingIcon:
                                                _isIptvSourceLocked(iptv)
                                                    ? Icons.lock_outline_rounded
                                                    : Icons.live_tv_rounded,
                                            trailingColor:
                                                _isIptvSourceLocked(iptv)
                                                    ? const Color(0xFFFBBF24)
                                                    : const Color(0xFF38BDF8),
                                          ),
                                      ],
                                      currentValue: _isIptvMode
                                          ? '$_iptvSourceKeyPrefix${_selectedIptvSource!.id}'
                                          : (_selectedStremioSource
                                                  ?.manifestUrl ??
                                              _tmdbDefaultSourceKey),
                                      equals: (a, b) => a == b,
                                      onSelected: (k) =>
                                          unawaited(_selectSourceByKey(k)),
                                    ),
                                    if (_isIptvMode)
                                      _DiscoverDropdownPill<String>(
                                        onFocusGained: _scrollToTopIfNeeded,
                                        icon: switch (_selectedIptvType) {
                                          'movie' => Icons.movie_rounded,
                                          'series' => Icons.tv_rounded,
                                          _ => Icons.apps_rounded,
                                        },
                                        label: 'Type',
                                        valueLabel: switch (_selectedIptvType) {
                                          'movie' => 'Movies',
                                          'series' => 'Series',
                                          _ => 'All',
                                        },
                                        active: _selectedIptvType != 'all',
                                        options: const [
                                          _DiscoverDropdownOption(
                                            value: 'all',
                                            label: 'All',
                                          ),
                                          _DiscoverDropdownOption(
                                            value: 'movie',
                                            label: 'Movies',
                                          ),
                                          _DiscoverDropdownOption(
                                            value: 'series',
                                            label: 'Series',
                                          ),
                                        ],
                                        currentValue: _selectedIptvType,
                                        equals: (a, b) => a == b,
                                        onSelected: (t) {
                                          if (t == _selectedIptvType) return;
                                          setState(() => _selectedIptvType = t);
                                          _scheduleQuery(immediate: true);
                                        },
                                      )
                                    else if (_isStremioMode)
                                      _DiscoverDropdownPill<String>(
                                        onFocusGained: _scrollToTopIfNeeded,
                                        icon: Icons.category_rounded,
                                        label: 'Type',
                                        valueLabel: _selectedStremioType == 'all'
                                            ? 'All'
                                            : (_selectedStremioType.isNotEmpty
                                                ? '${_selectedStremioType[0].toUpperCase()}${_selectedStremioType.substring(1)}'
                                                : 'All'),
                                        active: _selectedStremioType != 'all',
                                        options: [
                                          for (final t in _stremioTypeOptions(
                                              _selectedStremioSource!))
                                            _DiscoverDropdownOption<String>(
                                              value: t,
                                              label: t == 'all'
                                                  ? 'All'
                                                  : '${t[0].toUpperCase()}${t.substring(1)}',
                                            ),
                                        ],
                                        currentValue: _selectedStremioType,
                                        equals: (a, b) => a == b,
                                        onSelected: _selectStremioType,
                                      )
                                    else
                                      _DiscoverDropdownPill<FloxMediaCategory>(
                                        onFocusGained: _scrollToTopIfNeeded,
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
                                        active: _selectedCategory !=
                                            FloxMediaCategory.all,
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
                                    if (_isStremioMode)
                                      Builder(
                                        builder: (context) {
                                          final catalogOpts =
                                              _stremioCatalogOptions(
                                            _selectedStremioSource!,
                                            _selectedStremioType,
                                          );
                                          final activeCatalog =
                                              (_selectedStremioCatalog != null &&
                                                      catalogOpts.any((c) =>
                                                          c.id ==
                                                          _selectedStremioCatalog!
                                                              .id))
                                                  ? _selectedStremioCatalog!
                                                  : (catalogOpts.isNotEmpty
                                                      ? catalogOpts.first
                                                      : const StremioAddonCatalogSpec(
                                                          id: 'default',
                                                          type: 'movie',
                                                          name: 'Default',
                                                        ));
                                          return _DiscoverDropdownPill<
                                              StremioAddonCatalogSpec>(
                                            onFocusGained: _scrollToTopIfNeeded,
                                            icon: Icons.view_list_rounded,
                                            label: 'Catalog',
                                            valueLabel: activeCatalog.name,
                                            active: catalogOpts.isNotEmpty,
                                            options: catalogOpts.isEmpty
                                                ? [
                                                    _DiscoverDropdownOption<
                                                        StremioAddonCatalogSpec>(
                                                      value: activeCatalog,
                                                      label: 'Default',
                                                    ),
                                                  ]
                                                : [
                                                    for (final c in catalogOpts)
                                                      _DiscoverDropdownOption<
                                                          StremioAddonCatalogSpec>(
                                                        value: c,
                                                        label: c.name,
                                                      ),
                                                  ],
                                            currentValue: activeCatalog,
                                            equals: (a, b) =>
                                                a.id == b.id && a.type == b.type,
                                            onSelected: (c) {
                                              if (catalogOpts.isNotEmpty) {
                                                _selectStremioCatalog(c);
                                              }
                                            },
                                          );
                                        },
                                      )
                                    else if (!_isIptvMode)
                                      _DiscoverDropdownPill<String>(
                                        onFocusGained: _scrollToTopIfNeeded,
                                        icon: Icons.view_list_rounded,
                                        label: 'Catalog',
                                        valueLabel: switch (_selectedSort.id) {
                                          'top_rated' => 'Top Rated',
                                          'latest' => 'Latest',
                                          'classic' => 'Classic',
                                          _ => 'Discover',
                                        },
                                        active:
                                            _selectedSort.id != 'popularity',
                                        options: const [
                                          _DiscoverDropdownOption(
                                              value: 'popularity',
                                              label: 'Discover'),
                                          _DiscoverDropdownOption(
                                              value: 'top_rated',
                                              label: 'Top Rated'),
                                          _DiscoverDropdownOption(
                                              value: 'latest',
                                              label: 'Latest'),
                                          _DiscoverDropdownOption(
                                              value: 'classic',
                                              label: 'Classic'),
                                        ],
                                        currentValue: _selectedSort.id,
                                        equals: (a, b) => a == b,
                                        onSelected: (id) {
                                          final match = _sortOptions
                                              .where((s) => s.id == id)
                                              .firstOrNull;
                                          if (match != null) {
                                            _selectSort(match);
                                          }
                                        },
                                      ),
                                    if (_isStremioMode)
                                      Builder(
                                        builder: (context) {
                                          final genreOpts =
                                              _stremioGenreOptions(
                                            _selectedStremioSource!,
                                            _selectedStremioCatalog,
                                            _selectedStremioType,
                                          );
                                          return _DiscoverDropdownPill<String>(
                                            onFocusGained: _scrollToTopIfNeeded,
                                            label: 'Genre',
                                            modalTitle: 'Filter by Genre',
                                            valueLabel: _selectedStremioGenre,
                                            active:
                                                _selectedStremioGenre != 'All',
                                            options: [
                                              const _DiscoverDropdownOption<
                                                  String>(
                                                value: 'All',
                                                label: 'All Genres',
                                              ),
                                              for (final g in genreOpts)
                                                _DiscoverDropdownOption<String>(
                                                  value: g,
                                                  label: g,
                                                  subtitle: FloxRatingsFilterChip
                                                          .isGenreNameLocked(g)
                                                      ? 'PIN required to unlock'
                                                      : null,
                                                  trailingIcon:
                                                      FloxRatingsFilterChip
                                                              .isGenreNameLocked(
                                                                  g)
                                                          ? Icons
                                                              .lock_outline_rounded
                                                          : null,
                                                  trailingColor:
                                                      FloxRatingsFilterChip
                                                              .isGenreNameLocked(
                                                                  g)
                                                          ? const Color(
                                                              0xFFFBBF24)
                                                          : null,
                                                ),
                                            ],
                                            currentValue: _selectedStremioGenre,
                                            equals: (a, b) => a == b,
                                            onSelected: (g) async {
                                              if (g != 'All' &&
                                                  FloxRatingsFilterChip
                                                      .isGenreNameLocked(g)) {
                                                final ok =
                                                    await FloxRatingsFilterChip
                                                        .ensureGenreUnlocked(
                                                            context, g);
                                                if (!ok || !mounted) return;
                                              }
                                              setState(() =>
                                                  _selectedStremioGenre = g);
                                              _scheduleQuery(immediate: true);
                                            },
                                          );
                                        },
                                      )
                                    else
                                      _DiscoverDropdownPill<FloxGenreOption>(
                                        onFocusGained: _scrollToTopIfNeeded,
                                        label: 'Genre',
                                        modalTitle: 'Filter by Genre',
                                        valueLabel: _selectedGenre.label,
                                        active: _selectedGenre.id != 'all',
                                        options: [
                                          for (final g
                                              in FloxGenres.visibleForProfile(
                                            isKid: ParentalControlService
                                                .instance.isKidProfile,
                                            explicitBlockedGenres:
                                                ParentalControlService
                                                    .instance.blockedGenres,
                                          ))
                                            _DiscoverDropdownOption(
                                              value: g,
                                              label: g.label,
                                              subtitle: FloxRatingsFilterChip
                                                      .isGenreLocked(g)
                                                  ? 'PIN required to unlock'
                                                  : null,
                                              trailingIcon:
                                                  FloxRatingsFilterChip
                                                          .isGenreLocked(g)
                                                      ? Icons
                                                          .lock_outline_rounded
                                                      : null,
                                              trailingColor:
                                                  FloxRatingsFilterChip
                                                          .isGenreLocked(g)
                                                      ? const Color(0xFFFBBF24)
                                                      : null,
                                            ),
                                        ],
                                        currentValue: _selectedGenre,
                                        equals: (a, b) => a.id == b.id,
                                        onSelected: (g) async {
                                          if (FloxRatingsFilterChip
                                              .isGenreLocked(g)) {
                                            final ok =
                                                await FloxRatingsFilterChip
                                                    .ensureGenreUnlocked(
                                              context,
                                              g.label,
                                            );
                                            if (!ok || !mounted) return;
                                          }
                                          _selectGenre(g);
                                        },
                                      ),
                                    if (!_isIptvMode)
                                      _DiscoverDropdownPill<String>(
                                        onFocusGained: _scrollToTopIfNeeded,
                                        label: 'OTT',
                                      valueLabel: _selectedProvider?.name ??
                                          'All Providers',
                                      active: _selectedProvider != null,
                                      options: [
                                        const _DiscoverDropdownOption<String>(
                                          value: _allProvidersKey,
                                          label: 'All Providers',
                                        ),
                                        for (final svc in _ottProviders)
                                          _DiscoverDropdownOption<String>(
                                            value: svc.id,
                                            label: svc.name,
                                          ),
                                      ],
                                      currentValue: _selectedProvider?.id ??
                                          _allProvidersKey,
                                      equals: (a, b) => a == b,
                                      onSelected: (id) {
                                        if (id == _allProvidersKey) {
                                          _selectProvider(null);
                                        } else {
                                          final svc = _ottProviders
                                              .where((s) => s.id == id)
                                              .firstOrNull;
                                          if (svc != null) {
                                            _selectProvider(svc);
                                          }
                                        }
                                      },
                                    ),
                                    _DiscoverDropdownPill<
                                        _DiscoverLanguageOption>(
                                      onFocusGained: _scrollToTopIfNeeded,
                                      label: 'Lang',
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
                                      onFocusGained: _scrollToTopIfNeeded,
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
                                    _DiscoverDropdownPill<FloxRatingFilterOption>(
                                      onFocusGained: _scrollToTopIfNeeded,
                                      label: 'Score',
                                      modalTitle: 'Filter by Score',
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
                                          setState(() => _selectedScore =
                                              _scoreOptions.first);
                                          _scheduleQuery();
                                        } else {
                                          _selectScore(s);
                                        }
                                      },
                                    ),
                                    _DiscoverFilterPill(
                                      onFocusGained: _scrollToTopIfNeeded,
                                      icon: FloxRatingsFilterChip.isMatureTierLocked()
                                          ? Icons.lock_outline_rounded
                                          : Icons.shield_outlined,
                                      label: FloxRatingsFilterChip.currentLabel(),
                                      selected: ParentalControlService
                                          .instance.effectiveMaxRating.isNotEmpty,
                                      compact: true,
                                      onTap: () => unawaited(
                                        FloxRatingsFilterChip.openPicker(
                                          context,
                                          onChanged: () {
                                            if (mounted) {
                                              _onParentalChanged();
                                              _scheduleQuery(immediate: true);
                                            }
                                          },
                                        ),
                                      ),
                                    ),
                                    _DiscoverFilterPill(
                                      onFocusGained: _scrollToTopIfNeeded,
                                      icon: Icons.public_rounded,
                                      label: _selectedCountry.code == 'ALL'
                                          ? 'Country: All'
                                          : 'Country: ${_selectedCountry.name}',
                                      selected: _selectedCountry.code != 'ALL',
                                      compact: true,
                                      onTap: _openCountryPickerDialog,
                                    ),
                                    if (_isIptvMode)
                                      _DiscoverDropdownPill<String>(
                                        onFocusGained: _scrollToTopIfNeeded,
                                        label: 'Sort',
                                        valueLabel: switch (_selectedIptvSort) {
                                          'rating_desc' => 'Rating High→Low',
                                          'year_desc' => 'Latest Year',
                                          'title_asc' => 'Title A → Z',
                                          'title_desc' => 'Title Z → A',
                                          _ => 'Latest Added',
                                        },
                                        active: _selectedIptvSort != 'recent',
                                        options: const [
                                          _DiscoverDropdownOption(
                                              value: 'recent',
                                              label: 'Latest Added'),
                                          _DiscoverDropdownOption(
                                              value: 'rating_desc',
                                              label: 'Rating High → Low'),
                                          _DiscoverDropdownOption(
                                              value: 'year_desc',
                                              label: 'Latest Year'),
                                          _DiscoverDropdownOption(
                                              value: 'title_asc',
                                              label: 'Title A → Z'),
                                          _DiscoverDropdownOption(
                                              value: 'title_desc',
                                              label: 'Title Z → A'),
                                        ],
                                        currentValue: _selectedIptvSort,
                                        equals: (a, b) => a == b,
                                        onSelected: (s) {
                                          setState(() => _selectedIptvSort = s);
                                          _scheduleQuery(immediate: true);
                                        },
                                      )
                                    else if (_isStremioMode)
                                      _DiscoverDropdownPill<String>(
                                        onFocusGained: _scrollToTopIfNeeded,
                                        label: 'Sort',
                                        valueLabel:
                                            switch (_selectedStremioSort) {
                                          'rating_desc' => 'Rating High→Low',
                                          'rating_asc' => 'Rating Low→High',
                                          'latest' => 'Latest',
                                          'classic' => 'Classic',
                                          _ => 'Default',
                                        },
                                        active:
                                            _selectedStremioSort != 'default',
                                        options: const [
                                          _DiscoverDropdownOption(
                                              value: 'default',
                                              label: 'Default'),
                                          _DiscoverDropdownOption(
                                              value: 'rating_desc',
                                              label: 'Rating High → Low'),
                                          _DiscoverDropdownOption(
                                              value: 'rating_asc',
                                              label: 'Rating Low → High'),
                                          _DiscoverDropdownOption(
                                              value: 'latest',
                                              label: 'Latest'),
                                          _DiscoverDropdownOption(
                                              value: 'classic',
                                              label: 'Classic'),
                                        ],
                                        currentValue: _selectedStremioSort,
                                        equals: (a, b) => a == b,
                                        onSelected: (s) {
                                          setState(
                                              () => _selectedStremioSort = s);
                                          _scheduleQuery(immediate: true);
                                        },
                                      )
                                    else
                                      _DiscoverDropdownPill<
                                          _DiscoverSortOption>(
                                        onFocusGained: _scrollToTopIfNeeded,
                                        label: 'Sort',
                                        valueLabel: _selectedSort.label,
                                        active:
                                            _selectedSort.id != 'popularity',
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
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        // Row 2: Compact action/status strip directly above the poster grid
                        RepaintBoundary(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xB8101624),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.10),
                              ),
                            ),
                            child: FocusTraversalGroup(
                              policy: OrderedTraversalPolicy(),
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                clipBehavior: Clip.none,
                                child: Row(
                                  children: [
                                    ValueListenableBuilder<int>(
                                      valueListenable: _probeTick,
                                      builder: (context, _, _) {
                                        final playableCount = _results
                                            .where((e) =>
                                                probeSvc
                                                    .getCached(
                                                        e.mediaType, e.tmdbId)
                                                    ?.hasStreams ??
                                                false)
                                            .length;
                                        return Text(
                                          _totalResults > displayed.length
                                              ? '${displayed.length} of $_totalResults titles • $playableCount playable'
                                              : '${displayed.length} titles • $playableCount playable',
                                          style: const TextStyle(
                                            color: _accentCyan,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        );
                                      },
                                    ),
                                    const SizedBox(width: 12),
                                    _DiscoverFilterPill(
                                      focusNode: _allPillFocus,
                                      onFocusGained: _scrollToTopIfNeeded,
                                      label: 'All',
                                      selected: !_playableNowOnly,
                                      compact: true,
                                      onTap: () {
                                        if (_playableNowOnly) {
                                          setState(() {
                                            _playableNowOnly = false;
                                            _playableAutoDeepenCount = 0;
                                          });
                                        }
                                      },
                                    ),
                                    const SizedBox(width: 8),
                                    _DiscoverFilterPill(
                                      focusNode: _playablePillFocus,
                                      onFocusGained: _scrollToTopIfNeeded,
                                      icon: _playableNowOnly
                                          ? Icons.play_circle_filled_rounded
                                          : Icons.play_circle_outline_rounded,
                                      label: 'Playable',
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
                                                      .getCached(i.mediaType,
                                                          i.tmdbId)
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
                                    const SizedBox(width: 8),
                                    _DiscoverFilterPill(
                                      focusNode: _freshGlobalPillFocus,
                                      onFocusGained: _scrollToTopIfNeeded,
                                      icon: Icons.public_rounded,
                                      label: 'Global',
                                      selected: _freshGlobalMode,
                                      compact: true,
                                      onTap: () {
                                        setState(() {
                                          _freshGlobalMode = !_freshGlobalMode;
                                        });
                                        unawaited(
                                          _executeDiscoverQuery(
                                            page: 1,
                                            append: false,
                                          ),
                                        );
                                      },
                                    ),
                                    const SizedBox(width: 8),
                                    _DiscoverFilterPill(
                                      focusNode: _randomPillFocus,
                                      onFocusGained: _scrollToTopIfNeeded,
                                      icon: Icons.shuffle_rounded,
                                      label: 'Random',
                                      selected: false,
                                      compact: true,
                                      onTap: () {
                                        setState(() {
                                          _stremioShuffleOnNextLoad = true;
                                        });
                                        final nextPage = (!_isStremioMode &&
                                                !_isIptvMode &&
                                                _totalPages > 1)
                                            ? (math.Random().nextInt(
                                                    math.min(_totalPages, 15)) +
                                                1)
                                            : 1;
                                        unawaited(
                                          _executeDiscoverQuery(
                                            page: nextPage,
                                            append: false,
                                            forceRefresh: true,
                                          ),
                                        );
                                      },
                                    ),
                                    const SizedBox(width: 8),
                                    _DiscoverFilterPill(
                                      focusNode: _refreshPillFocus,
                                      onFocusGained: _scrollToTopIfNeeded,
                                      icon: Icons.refresh_rounded,
                                      label: 'Refresh',
                                      selected: false,
                                      compact: true,
                                      onTap: () {
                                        DiscoverStreamProbeService.instance
                                            .clearSessionCache();
                                        FloxOttCatalogRepository.instance
                                            .clearCache();
                                        _tvCertCache.clear();
                                        unawaited(_loadStremioSources(
                                            forceRefresh: true));
                                        unawaited(
                                          _executeDiscoverQuery(
                                            page: 1,
                                            append: false,
                                            forceRefresh: true,
                                          ),
                                        );
                                      },
                                    ),
                                    const SizedBox(width: 8),
                                    _DiscoverFilterPill(
                                      focusNode: _resetPillFocus,
                                      onFocusGained: _scrollToTopIfNeeded,
                                      icon: Icons.restart_alt_rounded,
                                      label: 'Reset',
                                      selected: _hasActiveFilters,
                                      compact: true,
                                      onTap: _resetFilters,
                                    ),
                                    const SizedBox(width: 8),
                                    FloxFontSizeFilterChip(
                                      height: 34,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ],
                                ),
                              ),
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
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              alignment: WrapAlignment.center,
                              children: [
                                if (!_isStremioMode &&
                                    !_isIptvMode &&
                                    FloxSettingsStore.tmdbApiKey
                                        .trim()
                                        .isEmpty) ...[
                                  _DiscoverFilterPill(
                                    icon: Icons.settings_rounded,
                                    label: 'Open Settings → Metadata',
                                    selected: true,
                                    onTap: () {
                                      Navigator.of(context)
                                          .push(
                                            MaterialPageRoute(
                                              builder: (_) =>
                                                  const FloxSettingsScreen(
                                                initialCategoryIndex: 3,
                                              ),
                                            ),
                                          )
                                          .then((_) {
                                        if (mounted) {
                                          _scheduleQuery(immediate: true);
                                        }
                                      });
                                    },
                                  ),
                                  if (_stremioSources.isNotEmpty)
                                    _DiscoverFilterPill(
                                      icon: Icons.extension_rounded,
                                      label:
                                          'Browse ${_stremioSources.first.addonName}',
                                      selected: false,
                                      onTap: () =>
                                          _selectSource(_stremioSources.first),
                                    ),
                                ],
                                _DiscoverFilterPill(
                                  icon: Icons.refresh_rounded,
                                  label: 'Retry',
                                  selected: false,
                                  onTap: () => _scheduleQuery(immediate: true),
                                ),
                              ],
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
                          return _DiscoverPosterCard(
                            item: item,
                            focusNode: idx == 0 ? _firstPosterNode : null,
                            probeTick: _probeTick,
                            posterCacheWidth: posterCacheWidth,
                            onFocused: () {
                              if (item.iptvVodItem != null) return;
                              unawaited(
                                DiscoverStreamProbeService.instance.probeTitle(
                                  tmdbId: item.tmdbId,
                                  mediaType: item.mediaType,
                                  canonicalTitle: item.canonicalTitle,
                                  originalTitle: item.originalTitle,
                                  releaseYear: item.releaseYear,
                                  imdbId: item.imdbId.isNotEmpty
                                      ? item.imdbId
                                      : null,
                                  prioritize: true,
                                ),
                              );
                            },
                            onTap: (posterNode) => _openUnifiedDetailModal(
                              item,
                              posterFocusNode: posterNode,
                            ),
                          );
                        },
                        childCount: displayed.length,
                        addAutomaticKeepAlives: false,
                        addRepaintBoundaries: true,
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
  final FocusNode? focusNode;
  final ValueListenable<int> probeTick;
  final int posterCacheWidth;
  final VoidCallback onFocused;
  final ValueChanged<FocusNode> onTap;

  const _DiscoverPosterCard({
    required this.item,
    this.focusNode,
    required this.probeTick,
    required this.posterCacheWidth,
    required this.onFocused,
    required this.onTap,
  });

  @override
  State<_DiscoverPosterCard> createState() => _DiscoverPosterCardState();
}

class _DiscoverPosterCardState extends State<_DiscoverPosterCard> {
  // Bitmask: 1 = focused, 2 = hovered. Using a ValueNotifier isolates border
  // repaints so D-pad focus moves never rebuild the inner FloxPosterArtwork.
  final ValueNotifier<int> _visualState = ValueNotifier<int>(0);
  FocusNode? _ownedFocusNode;
  Timer? _longPressTimer;
  Timer? _focusProbeTimer;
  bool _longPressTriggered = false;

  FocusNode get _effectiveFocusNode =>
      widget.focusNode ??
      (_ownedFocusNode ??=
          FocusNode(debugLabel: 'discover_poster_${widget.item.tmdbId}'));

  @override
  void initState() {
    super.initState();
    _ensureProbedIfMissing();
  }

  @override
  void didUpdateWidget(covariant _DiscoverPosterCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.tmdbId != widget.item.tmdbId ||
        oldWidget.item.mediaType != widget.item.mediaType) {
      _ensureProbedIfMissing();
    }
  }

  void _ensureProbedIfMissing() {
    final probe = DiscoverStreamProbeService.instance
        .getCached(widget.item.mediaType, widget.item.tmdbId);
    if (probe == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          widget.onFocused();
        }
      });
    }
  }

  @override
  void dispose() {
    _longPressTimer?.cancel();
    _focusProbeTimer?.cancel();
    _ownedFocusNode?.dispose();
    _visualState.dispose();
    super.dispose();
  }

  void _setFlag(int bit, bool enabled) {
    final next = enabled ? (_visualState.value | bit) : (_visualState.value & ~bit);
    if (next != _visualState.value) {
      _visualState.value = next;
    }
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
        onOpenDetails: () => widget.onTap(_effectiveFocusNode),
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
      widget.onTap(_effectiveFocusNode);
    }
    _longPressTriggered = false;
  }

  Widget _buildAvailabilityBadge() {
    final probe = DiscoverStreamProbeService.instance
        .getCached(widget.item.mediaType, widget.item.tmdbId);
    final isTimedOut = probe != null &&
        probe.isProbing &&
        DateTime.now().difference(probe.updatedAt) >=
            DiscoverStreamProbeService.maxPendingAge;
    if (probe == null || (probe.isProbing && !isTimedOut)) {
      return _badgePill(
        text: 'Checking...',
        bgColor: const Color(0xCC1E293B),
        textColor: Colors.white70,
        borderColor: Colors.white24,
      );
    }
    if (!probe.hasStreams) {
      return const SizedBox.shrink();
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
        _setFlag(2, true);
        setWebPosterContextMenuSuppressed(true);
      },
      onExit: (_) {
        _setFlag(2, false);
        setWebPosterContextMenuSuppressed(false);
      },
      child: GestureDetector(
        onLongPress: _openPosterActions,
        onSecondaryTapDown: (_) => _openPosterActions(),
        child: FloxTvFocusable(
          focusNode: _effectiveFocusNode,
          onFocusChange: (f) {
            _focusProbeTimer?.cancel();
            if (f) {
              _focusProbeTimer = Timer(const Duration(milliseconds: 120), () {
                if (mounted) widget.onFocused();
              });
            } else {
              _longPressTimer?.cancel();
              _longPressTriggered = false;
            }
            _setFlag(1, f);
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
          onTap: () => widget.onTap(_effectiveFocusNode),
          child: RepaintBoundary(
            child: ValueListenableBuilder<int>(
              valueListenable: _visualState,
              builder: (context, flags, cardBody) {
                final focused = (flags & 1) != 0;
                final hovered = (flags & 2) != 0;
                return Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF121826),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: focused
                          ? const Color(0xFF00E5FF)
                          : (hovered ? Colors.white54 : Colors.white12),
                      width: focused ? 2.2 : 1.0,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: cardBody,
                );
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        FloxPosterArtwork(
                          primaryUrl: img,
                          fallbackBackdropUrl: item.backdropUrl,
                          imdbId: item.imdbId,
                          title: item.canonicalTitle,
                          cacheWidth: widget.posterCacheWidth,
                        ),
                        Positioned(
                          top: 6,
                          left: 6,
                          right: 6,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Wrap(
                                    spacing: 4,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      FloxScoreBadge(scoreText: item.rating),
                                      ValueListenableBuilder<int>(
                                        valueListenable: widget.probeTick,
                                        builder: (context, _, _) =>
                                            _buildAvailabilityBadge(),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              FloxPosterMaturityOverlay(
                                mediaId: item.tmdbId,
                                isTv: item.mediaType == 'series' ||
                                    item.mediaType == 'tv',
                                fallbackRating: item.maturityRating.isNotEmpty
                                    ? item.maturityRating
                                    : (item.adult ? '18+' : null),
                              ),
                              const SizedBox(width: 4),
                              FloxPosterOverflowButton(
                                onTap: _openPosterActions,
                              ),
                            ],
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
                        Builder(
                          builder: (context) {
                            final rawRating = item.rating
                                .replaceAll('/10', '')
                                .trim();
                            final parsedRaw = double.tryParse(rawRating);
                            final effectiveRating =
                                (parsedRaw != null && parsedRaw > 0)
                                    ? parsedRaw.toStringAsFixed(1)
                                    : (item.voteAverage > 0
                                        ? item.voteAverage.toStringAsFixed(1)
                                        : '');
                            final maturity = item.maturityRating.trim().isNotEmpty
                                ? item.maturityRating.trim()
                                : (item.adult ? '18+' : '');
                            return Row(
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
                                    effectiveRating.isNotEmpty)
                                  const SizedBox(width: 6),
                                if (effectiveRating.isNotEmpty)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 5, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: const Color(0x2EFBBF24),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: const Color(0x66FBBF24),
                                        width: 0.8,
                                      ),
                                    ),
                                    child: Text(
                                      '★ $effectiveRating',
                                      style: const TextStyle(
                                        color: Color(0xFFFBBF24),
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                if (maturity.isNotEmpty) ...[
                                  const SizedBox(width: 5),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 4, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: Colors.white10,
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: Colors.white24,
                                        width: 0.8,
                                      ),
                                    ),
                                    child: Text(
                                      maturity,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            );
                          },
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

class _DiscoverDebridFallbackDialog extends StatefulWidget {
  final _DiscoverTitleItem item;
  final String? normalizedImdb;
  final String normalizedTmdb;

  const _DiscoverDebridFallbackDialog({
    required this.item,
    required this.normalizedImdb,
    required this.normalizedTmdb,
  });

  @override
  State<_DiscoverDebridFallbackDialog> createState() =>
      _DiscoverDebridFallbackDialogState();
}

class _DiscoverDebridFallbackDialogState
    extends State<_DiscoverDebridFallbackDialog> {
  static const Color _bg = Color(0xFF0D111A);
  static const Color _accentCyan = Color(0xFF00E5FF);

  bool _isSearching = false;
  String _statusText = '';
  String? _emptyNote;

  Future<void> _runDebridSearch({
    required bool includeRd,
    required bool includeTor,
  }) async {
    if (_isSearching) return;
    final label = (includeRd && includeTor)
        ? 'Checking Real-Debrid & TorBox…'
        : (includeRd ? 'Checking Real-Debrid…' : 'Checking TorBox…');

    setState(() {
      _isSearching = true;
      _statusText = label;
      _emptyNote = null;
    });

    try {
      final found = await FloxPlaybackProviderService.searchDebridOnDemand(
        title: widget.item.canonicalTitle,
        mediaType: widget.item.mediaType,
        mediaId: widget.normalizedTmdb,
        imdbId: widget.normalizedImdb,
        releaseYear: widget.item.releaseYear,
        season: widget.item.mediaType == 'series' ? 1 : null,
        episode: widget.item.mediaType == 'series' ? 1 : null,
        includeRealDebrid: includeRd,
        includeTorBox: includeTor,
      );
      if (!mounted) return;
      if (found.isNotEmpty) {
        Navigator.of(context).pop(found);
        return;
      }
      setState(() {
        _isSearching = false;
        _statusText = '';
        _emptyNote = 'No cached streams returned for this title';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSearching = false;
        _statusText = '';
        _emptyNote = 'No cached streams returned for this title';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final titleLine = item.releaseYear.isNotEmpty
        ? '${item.canonicalTitle} (${item.releaseYear})'
        : item.canonicalTitle;

    return PopScope(
      canPop: true,
      child: Dialog(
        backgroundColor: _bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: _accentCyan.withValues(alpha: 0.45),
            width: 1.4,
          ),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 580),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: _accentCyan.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.manage_search_rounded,
                        color: _accentCyan,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'No Cached Streams Found — Search Debrid?',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 16.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            titleLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: _accentCyan,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Run an active on-demand Debrid search & cache check using IMDb/TMDB and title/year fallback.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
                if (_isSearching) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF131A29),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: _accentCyan.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: _accentCyan,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _statusText,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_emptyNote != null && !_isSearching) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1C1618),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.info_outline_rounded,
                          color: Color(0xFFFBBF24),
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _emptyNote!,
                            style: const TextStyle(
                              color: Color(0xFFFDE68A),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _DiscoverFilterPill(
                      icon: Icons.bolt_rounded,
                      label: 'Run with RD',
                      selected: false,
                      onTap: () => unawaited(
                        _runDebridSearch(includeRd: true, includeTor: false),
                      ),
                    ),
                    _DiscoverFilterPill(
                      icon: Icons.inventory_2_rounded,
                      label: 'Run with TOR',
                      selected: false,
                      onTap: () => unawaited(
                        _runDebridSearch(includeRd: false, includeTor: true),
                      ),
                    ),
                    _DiscoverFilterPill(
                      autofocus: true,
                      icon: Icons.all_inclusive_rounded,
                      label: 'Run with Both',
                      selected: true,
                      onTap: () => unawaited(
                        _runDebridSearch(includeRd: true, includeTor: true),
                      ),
                    ),
                    _DiscoverFilterPill(
                      icon: Icons.close_rounded,
                      label: 'Cancel / Back',
                      selected: false,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ],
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
  final VoidCallback? onFocusGained;
  final VoidCallback onTap;

  const _DiscoverFilterPill({
    this.focusNode,
    this.autofocus = false,
    this.icon,
    required this.label,
    required this.selected,
    this.compact = false,
    this.onFocusGained,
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
    return RepaintBoundary(
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: FloxTvFocusable(
          focusNode: widget.focusNode,
          autofocus: widget.autofocus,
          ensureVisible: false,
          onFocusChange: (f) {
            if (f) widget.onFocusGained?.call();
            setState(() => _focused = f);
          },
          onTap: widget.onTap,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: widget.compact ? 11 : 13,
              vertical: widget.compact ? 5 : 6,
            ),
            decoration: BoxDecoration(
              color: _focused
                  ? const Color(0xFF1A2E44)
                  : widget.selected
                      ? const Color(0xFF0E3A4A)
                      : (_hovered
                          ? const Color(0xFF172030)
                          : const Color(0xEB141923)),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _focused
                    ? const Color(0xFF00E5FF)
                    : widget.selected
                        ? const Color(0xFF00E5FF)
                        : (highlighted ? Colors.white54 : Colors.white24),
                width: _focused ? 2.6 : (widget.selected ? 1.8 : 1.4),
              ),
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
                  style: TextStyle(
                    color: widget.selected && !_focused
                        ? const Color(0xFFE0F7FA)
                        : Colors.white,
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
  final String? subtitle;
  final IconData? trailingIcon;
  final Color? trailingColor;

  const _DiscoverDropdownOption({
    required this.value,
    required this.label,
    this.subtitle,
    this.trailingIcon,
    this.trailingColor,
  });
}

class _DiscoverDropdownPill<T> extends StatelessWidget {
  final FocusNode? focusNode;
  final bool autofocus;
  final VoidCallback? onFocusGained;
  final IconData? icon;
  final String label;
  final String? modalTitle;
  final String valueLabel;
  final bool active;
  final List<_DiscoverDropdownOption<T>> options;
  final T currentValue;
  final bool Function(T a, T b)? equals;
  final ValueChanged<T> onSelected;

  const _DiscoverDropdownPill({
    this.focusNode,
    this.autofocus = false,
    this.onFocusGained,
    this.icon,
    required this.label,
    this.modalTitle,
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
    return RepaintBoundary(
      child: FloxTvFocusable(
        focusNode: focusNode,
        autofocus: autofocus,
        ensureVisible: false,
        onFocusChange: (f) {
          if (f) onFocusGained?.call();
        },
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final boxOptions = [
            for (final opt in options)
              FloxFilterBoxOption<T>(
                value: opt.value,
                label: opt.label,
                subtitle: opt.subtitle,
                trailingIcon: opt.trailingIcon,
                trailingColor: opt.trailingColor,
              ),
          ];
          final effectiveTitle = modalTitle ?? 'Select $label';
          final chosen = boxOptions.length > 6
              ? await _showSearchableFilterBoxDialog<T>(
                  context: context,
                  title: effectiveTitle,
                  returnFocusNode: focusNode,
                  options: boxOptions,
                  currentValue: currentValue,
                  equals: equals,
                )
              : await showFloxFilterBoxDialog<T>(
                  context: context,
                  title: effectiveTitle,
                  returnFocusNode: focusNode,
                  options: boxOptions,
                  currentValue: currentValue,
                  equals: equals,
                );
          if (chosen != null) {
            onSelected(chosen);
          }
        },
        builder: (context, focused) {
          return Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: focused
                  ? const Color(0xFF162032)
                  : (active
                      ? cyan.withValues(alpha: 0.14)
                      : const Color(0xB8101624)),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: focused
                    ? cyan
                    : (active
                        ? cyan.withValues(alpha: 0.55)
                        : Colors.white.withValues(alpha: 0.14)),
                width: focused ? 2.2 : 1.0,
              ),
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
      ),
    );
  }
}

Future<T?> _showSearchableFilterBoxDialog<T>({
  required BuildContext context,
  required String title,
  required List<FloxFilterBoxOption<T>> options,
  required T currentValue,
  bool Function(T a, T b)? equals,
  FocusNode? returnFocusNode,
}) {
  return showFloxDialogWithFocusRestore<T>(
    context: context,
    returnFocusNode: returnFocusNode,
    builder: (ctx) => _SearchableFilterBoxDialog<T>(
      title: title,
      options: options,
      currentValue: currentValue,
      equals: equals,
      onSelected: (val) => Navigator.of(ctx).pop(val),
    ),
  );
}

class _SearchableFilterBoxDialog<T> extends StatefulWidget {
  final String title;
  final List<FloxFilterBoxOption<T>> options;
  final T currentValue;
  final bool Function(T a, T b)? equals;
  final ValueChanged<T> onSelected;

  const _SearchableFilterBoxDialog({
    required this.title,
    required this.options,
    required this.currentValue,
    this.equals,
    required this.onSelected,
  });

  @override
  State<_SearchableFilterBoxDialog<T>> createState() =>
      _SearchableFilterBoxDialogState<T>();
}

class _SearchableFilterBoxDialogState<T>
    extends State<_SearchableFilterBoxDialog<T>> {
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode(debugLabel: 'discover_filter_search');
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  bool _isSame(T a, T b) {
    if (widget.equals != null) return widget.equals!(a, b);
    return a == b;
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.options
        : widget.options
            .where((o) =>
                o.label.toLowerCase().contains(q) ||
                (o.subtitle ?? '').toLowerCase().contains(q))
            .toList();

    final screenSize = MediaQuery.sizeOf(context);
    final modalMaxWidth = math.min(740.0, screenSize.width * 0.82);
    final modalMaxHeight = screenSize.height * 0.78;

    return PopScope(
      canPop: true,
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
            if (FloxTvBackCoordinator.tryDismissActiveTextInput(context)) {
              return KeyEventResult.handled;
            }
            Navigator.of(context).pop();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Dialog(
          backgroundColor: const Color(0xFF0E131F),
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: kFloxTvAccent.withValues(alpha: 0.58),
              width: 1.4,
            ),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: modalMaxWidth,
              maxHeight: modalMaxHeight,
            ),
            child: FocusTraversalGroup(
              policy: OrderedTraversalPolicy(),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'UP/DOWN • SELECT',
                            style: TextStyle(
                              color: Colors.white60,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _searchCtrl,
                      focusNode: _searchFocus,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Filter...',
                        hintStyle: const TextStyle(color: Colors.white38),
                        prefixIcon: const Icon(
                          Icons.search_rounded,
                          color: Colors.white54,
                          size: 18,
                        ),
                        suffixIcon: _query.isNotEmpty
                            ? IconButton(
                                icon: const Icon(
                                  Icons.clear_rounded,
                                  color: Colors.white54,
                                  size: 18,
                                ),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() => _query = '');
                                },
                              )
                            : null,
                        isDense: true,
                        filled: true,
                        fillColor: const Color(0xFF161E2E),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: Colors.white12),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: Colors.white12),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: kFloxTvAccent),
                        ),
                      ),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                    const SizedBox(height: 10),
                    Flexible(
                      child: filtered.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.symmetric(vertical: 28),
                              child: Center(
                                child: Text(
                                  'No matching options.',
                                  style: TextStyle(
                                    color: Colors.white54,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            )
                          : GridView.builder(
                              shrinkWrap: true,
                              itemCount: filtered.length,
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                mainAxisSpacing: 6,
                                crossAxisSpacing: 8,
                                childAspectRatio: 4.3,
                              ),
                              itemBuilder: (ctx, idx) {
                                final opt = filtered[idx];
                                final selected =
                                    _isSame(opt.value, widget.currentValue);
                                final autoFocusItem =
                                    q.isEmpty && (selected || idx == 0);
                                return FloxTvFocusable(
                                  autofocus: autoFocusItem,
                                  onTap: () => widget.onSelected(opt.value),
                                  borderRadius: BorderRadius.circular(10),
                                  builder: (_, focused) => Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: focused
                                          ? const Color(0xFF17243A)
                                          : (selected
                                              ? kFloxTvAccent.withValues(
                                                  alpha: 0.14)
                                              : const Color(0xFF131A29)),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: focused
                                            ? kFloxTvAccent
                                            : (selected
                                                ? kFloxTvAccent.withValues(
                                                    alpha: 0.55)
                                                : Colors.white10),
                                        width: focused ? 2.0 : 1.0,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            opt.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: opt.labelColor ??
                                                  (focused || selected
                                                      ? kFloxTvAccent
                                                      : Colors.white),
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        if (opt.trailingIcon != null) ...[
                                          const SizedBox(width: 6),
                                          Icon(
                                            opt.trailingIcon,
                                            color: opt.trailingColor ??
                                                Colors.white54,
                                            size: 15,
                                          ),
                                        ],
                                        if (selected)
                                          const Icon(
                                            Icons.check_rounded,
                                            color: kFloxTvAccent,
                                            size: 16,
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
          ),
        ),
      ),
    );
  }
}
