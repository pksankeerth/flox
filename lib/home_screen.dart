import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'addons_manager_pane.dart';
import 'details_screen.dart';
import 'profile_screen.dart';
import 'profile_storage.dart';
import 'flox_typography.dart';
import 'settings_screen.dart';
import 'settings_theme_store.dart';
import 'search_screen.dart';
import 'iptv_screen.dart';
import 'iptv_service.dart';
import 'discover_screen.dart';
import 'flox_logo.dart';
import 'flox_media_engine.dart';
import 'flox_multiview_screen.dart';
import 'flox_version_service.dart';
import 'player_screen.dart';
import 'services/content_rating_service.dart';
import 'services/flox_nav_shell.dart';
import 'services/home_layout_store.dart';
import 'services/media_taxonomy.dart';
import 'services/parental_control_service.dart';
import 'services/trailer_service.dart';
import 'services/update_service.dart';
import 'services/watchlist_repository.dart';
import 'sports_hub_screen.dart';
import 'trailer_player_screen.dart';
import 'tv_focus.dart';
import 'vod_screen.dart';
import 'watchlist_screen.dart';
import 'widgets/flox_catchup_screen.dart';
import 'widgets/flox_filter_box_dialog.dart';
import 'widgets/flox_ott_hub_screen.dart';
import 'widgets/flox_quick_filter_chips.dart';
import 'widgets/flox_poster_action_menu.dart';
import 'widgets/flox_poster_artwork.dart';

class _CinemetaItem {
  final String id;
  final String title;
  final String rating;
  final String maturity;
  final String year;
  final String meta;
  final String synopsis;
  final String posterUrl;
  final String backdropUrl;
  final String mediaType;
  final String? trailerYoutubeId;
  final bool isRestricted;
  final String heroBadge;
  final List<String> genres;
  final String releaseDate;
  final bool isComingSoon;

  const _CinemetaItem({
    required this.id,
    required this.title,
    required this.rating,
    this.maturity = 'NR',
    this.year = '',
    required this.meta,
    required this.synopsis,
    this.posterUrl = '',
    required this.backdropUrl,
    this.mediaType = 'movie',
    this.trailerYoutubeId,
    this.isRestricted = false,
    this.heroBadge = '',
    this.genres = const [],
    this.releaseDate = '',
    this.isComingSoon = false,
  });

  String get displayGenres => genres.take(2).join(' • ');

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'rating': rating,
        'maturity': maturity,
        'year': year,
        'meta': meta,
        'synopsis': synopsis,
        'posterUrl': posterUrl,
        'backdropUrl': backdropUrl,
        'mediaType': mediaType,
        'trailerYoutubeId': trailerYoutubeId,
        'isRestricted': isRestricted,
        'heroBadge': heroBadge,
        'genres': genres,
        'releaseDate': releaseDate,
        'isComingSoon': isComingSoon,
      };

  factory _CinemetaItem.fromJson(Map<String, dynamic> json) => _CinemetaItem(
        id: (json['id'] ?? '').toString(),
        title: (json['title'] ?? '').toString(),
        rating: (json['rating'] ?? '').toString(),
        maturity: (json['maturity'] ?? 'NR').toString(),
        year: (json['year'] ?? '').toString(),
        meta: (json['meta'] ?? '').toString(),
        synopsis: (json['synopsis'] ?? '').toString(),
        posterUrl: (json['posterUrl'] ?? '').toString(),
        backdropUrl: (json['backdropUrl'] ?? '').toString(),
        mediaType: (json['mediaType'] ?? 'movie').toString(),
        trailerYoutubeId: json['trailerYoutubeId']?.toString(),
        isRestricted: json['isRestricted'] == true,
        heroBadge: (json['heroBadge'] ?? '').toString(),
        genres: (json['genres'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
        releaseDate: (json['releaseDate'] ?? '').toString(),
        isComingSoon: json['isComingSoon'] == true,
      );
}

const Map<int, String> _kHomeTmdbGenreNames = {
  28: 'Action',
  12: 'Adventure',
  16: 'Animation',
  35: 'Comedy',
  80: 'Crime',
  99: 'Documentary',
  18: 'Drama',
  10751: 'Family',
  14: 'Fantasy',
  36: 'History',
  27: 'Horror',
  10402: 'Music',
  9648: 'Mystery',
  10749: 'Romance',
  878: 'Sci-Fi',
  10770: 'TV Movie',
  53: 'Thriller',
  10752: 'War',
  37: 'Western',
  10759: 'Action & Adventure',
  10762: 'Kids',
  10763: 'News',
  10764: 'Reality',
  10765: 'Sci-Fi & Fantasy',
  10766: 'Soap',
  10767: 'Talk',
  10768: 'War & Politics',
};

class _HomeLiveChannelItem {
  final String id;
  final String name;
  final String logoUrl;
  final String streamUrl;
  final String epgTitle;
  final String groupName;

  const _HomeLiveChannelItem({
    required this.id,
    required this.name,
    required this.logoUrl,
    required this.streamUrl,
    this.epgTitle = '',
    this.groupName = '',
  });
}

class _MenuEntry {
  final String label;
  final IconData icon;

  const _MenuEntry({required this.label, required this.icon});
}

class FloxHomeScreen extends StatefulWidget {
  const FloxHomeScreen({super.key});

  @override
  State<FloxHomeScreen> createState() => _FloxHomeScreenState();
}

class _FloxHomeScreenState extends State<FloxHomeScreen>
    with WidgetsBindingObserver {
  static const Color _tvAccent = Color(0xFF38BDF8);
  static const Color _tvFocusFill = Color(0xFF162032);

  final List<_MenuEntry> menuEntries = const [
    _MenuEntry(label: 'Search', icon: Icons.search_rounded),
    _MenuEntry(label: 'Home', icon: Icons.home_rounded),
    _MenuEntry(label: 'OTT Hub', icon: Icons.apps_rounded),
    _MenuEntry(label: 'Discover', icon: Icons.explore_outlined),
    _MenuEntry(label: 'IPTV', icon: Icons.live_tv_rounded),
    _MenuEntry(label: 'SportsHub', icon: Icons.sports_soccer_rounded),
    _MenuEntry(label: 'Addons', icon: Icons.extension_rounded),
    _MenuEntry(label: 'Watchlist', icon: Icons.bookmark_rounded),
    _MenuEntry(label: 'Settings', icon: Icons.settings_rounded),
  ];

  late final List<FocusNode> _drawerItemNodes;
  final FocusNode _drawerProfileNode = FocusNode(debugLabel: 'drawer_profile');
  final FocusNode _homeMenuPillNode = FocusNode(debugLabel: 'home_menu_pill');
  final FocusNode _homeSettingsPillNode =
      FocusNode(debugLabel: 'home_settings_pill');
  final FocusNode _homeReorderPillNode =
      FocusNode(debugLabel: 'home_reorder_pill');
  final FocusNode _homeCategoryPillNode =
      FocusNode(debugLabel: 'home_category_pill');
  final FocusNode _homeRatingsPillNode =
      FocusNode(debugLabel: 'home_ratings_pill');
  final FocusNode _homeFontSizePillNode =
      FocusNode(debugLabel: 'home_font_size_pill');
  final FocusNode _homeChangelogPillNode =
      FocusNode(debugLabel: 'home_changelog_pill');
  final FocusNode _updateBannerPrimaryNode =
      FocusNode(debugLabel: 'home_update_banner_primary');
  final FocusNode _heroPlayNode = FocusNode(debugLabel: 'hero_play');
  final FocusNode _heroStreamsNode = FocusNode(debugLabel: 'hero_streams');
  final FocusNode _heroTrailerNode = FocusNode(debugLabel: 'hero_trailer');
  final FocusNode _firstCatalogCardNode =
      FocusNode(debugLabel: 'home_first_catalog_card');
  final FocusNode _genresFirstNode =
      FocusNode(debugLabel: 'home_genres_first');
  final Map<String, Map<int, FocusNode>> _rowCardNodes = {};
  final Map<String, GlobalKey> _rowContainerKeys = {};
  final Map<String, int> _lastColByRow = {};
  bool _homeDisposed = false;
  int _activeHomeRowIndex = 0;
  int _activeHomeItemIndex = 0;
  static const String _heroCachePrefsKey = 'flox_cached_hero_slides_v1';
  bool _appInBackground = false;
  DateTime? _heroUserPausedUntil;
  Timer? _heroAutoAdvanceTimer;
  List<_HomeLiveChannelItem> _homeLiveChannels = [];
  List<_CinemetaItem> _dynamicHeroSlides = [];
  final ScrollController _homeScrollController = ScrollController();
  Timer? _clockTimer;
  int _focusedDrawerIndex = 1;
  bool _isProfileRowFocused = false;
  DateTime? _lastBackHandledAt;

  int selectedMenuIndex = 1;
  bool get isMenuOpen => FloxNavShell.instance.isMenuOpen;
  bool _openedSportsHubFromSettings = false;
  int _settingsInitialCategory = 0;
  String _ottHubSection = 'all';
  bool _watchlistContinueMode = false;
  String? _discoverInitialGenreId;
  Map<String, String> _genreBackdrops = const {};
  int heroIndex = 0;

  FloxProfile? _activeProfile;
  bool isLoadingCatalog = true;
  String? catalogError;

  List<_CinemetaItem> _rawPopularMovies = [];
  List<_CinemetaItem> _rawNewMovies = [];
  List<_CinemetaItem> _rawPopularSeries = [];
  List<_CinemetaItem> _rawNewSeries = [];
  List<_CinemetaItem> _rawPopularSoap = [];
  List<_CinemetaItem> _rawPopularShows = [];
  List<_CinemetaItem> _rawFreshGlobalMovies = [];
  List<_CinemetaItem> _rawFreshGlobalSeries = [];
  List<_CinemetaItem> _rawComingSoonMovies = [];
  List<_CinemetaItem> _rawComingSoonSeries = [];

  List<_CinemetaItem> heroItems = [];
  List<_CinemetaItem> popularMovies = [];
  List<_CinemetaItem> newMovies = [];
  List<_CinemetaItem> popularSeries = [];
  List<_CinemetaItem> newSeries = [];
  List<_CinemetaItem> popularSoap = [];
  List<_CinemetaItem> popularShows = [];
  List<_CinemetaItem> freshGlobalMovies = [];
  List<_CinemetaItem> freshGlobalSeries = [];
  List<_CinemetaItem> comingSoonMovies = [];
  List<_CinemetaItem> comingSoonSeries = [];

  FloxMediaCategory _homeCategory = FloxMediaCategory.all;

  bool get _canAccessRestricted => ParentalControlService.instance.isAdultUnlocked;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FloxNavShell.instance.attachHomeShell(
      navKey: FloxNavShell.instance.navigatorKey ?? GlobalKey<NavigatorState>(),
      onSelectMenu: _selectMenuIndex,
      onSelectSubmenu: _selectSubmenuTarget,
    );
    _registerHomeFocusAnchor();
    _drawerItemNodes = List.generate(
      menuEntries.length,
      (i) => FocusNode(debugLabel: 'drawer_${menuEntries[i].label}'),
    );
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && isMenuOpen) setState(() {});
    });
    _heroAutoAdvanceTimer =
        Timer.periodic(const Duration(seconds: 8), (_) {
      final pausedByUser = _heroUserPausedUntil != null &&
          DateTime.now().isBefore(_heroUserPausedUntil!);
      if (!mounted ||
          selectedMenuIndex != 1 ||
          isMenuOpen ||
          _appInBackground ||
          pausedByUser ||
          heroItems.length <= 1) {
        return;
      }
      setState(() {
        heroIndex = (heroIndex + 1) % heroItems.length;
      });
      _precacheAdjacentHeroSlides();
    });
    unawaited(FloxHomeLayoutStore.instance.load());
    unawaited(_loadHomeLiveChannels());
    unawaited(_loadHomeGenreBackdrops());
    unawaited(FloxVersionService.instance.load(forceRefresh: kIsWeb));
    FloxProfileStorage.activeProfileNotifier.addListener(
      _onActiveProfileChanged,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(UpdateService.instance.checkForUpdate());
    });
    _initProfileAndCatalogs();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appInBackground = state != AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed && mounted) {
      unawaited(UpdateService.instance.checkForUpdate());
    }
  }

  void _pauseHeroAutoRotateBriefly() {
    _heroUserPausedUntil = DateTime.now().add(const Duration(seconds: 10));
  }

  void _onActiveProfileChanged() {
    final updated = FloxProfileStorage.activeProfileNotifier.value;
    if (mounted && updated != null) {
      setState(() => _activeProfile = updated);
    }
  }

  @override
  void dispose() {
    _homeDisposed = true;
    FloxProfileStorage.activeProfileNotifier.removeListener(
      _onActiveProfileChanged,
    );
    WidgetsBinding.instance.removeObserver(this);
    _clockTimer?.cancel();
    _heroAutoAdvanceTimer?.cancel();
    _homeScrollController.dispose();
    _drawerProfileNode.dispose();
    _homeMenuPillNode.dispose();
    _homeSettingsPillNode.dispose();
    _homeReorderPillNode.dispose();
    _homeCategoryPillNode.dispose();
    _homeRatingsPillNode.dispose();
    _homeFontSizePillNode.dispose();
    _homeChangelogPillNode.dispose();
    _updateBannerPrimaryNode.dispose();
    _heroPlayNode.dispose();
    _heroStreamsNode.dispose();
    _heroTrailerNode.dispose();
    _firstCatalogCardNode.dispose();
    _genresFirstNode.dispose();
    for (final rowMap in _rowCardNodes.values) {
      for (final node in rowMap.values) {
        if (node != _firstCatalogCardNode) node.dispose();
      }
    }
    _rowCardNodes.clear();
    for (final node in _drawerItemNodes) {
      node.dispose();
    }
    super.dispose();
  }

  void _scrollHomeToTop() {
    if (_homeScrollController.hasClients && _homeScrollController.offset > 0) {
      _homeScrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
      );
    }
  }

  void _focusTopBarNode(FocusNode node) {
    if (_homeDisposed || !mounted || isMenuOpen) return;
    _safeRequestFocus(node);
  }

  bool _safeRequestFocus(FocusNode? node) {
    if (_homeDisposed || !mounted || node == null) return false;
    try {
      final ctx = node.context;
      if (ctx == null || !ctx.mounted || !node.canRequestFocus) return false;
      node.requestFocus();
      return true;
    } catch (_) {
      return false;
    }
  }

  void _moveUpToTopNav() {
    _scrollHomeToTop();
    _focusTopBarNode(_homeMenuPillNode);
  }

  void _moveDownFromTopNav() {
    if (selectedMenuIndex != 1) {
      if (!FocusScope.of(context).focusInDirection(TraversalDirection.down)) {
        FocusScope.of(context).nextFocus();
      }
      return;
    }
    _scrollHomeToTop();
    if (!mounted || isMenuOpen) return;
    if (UpdateService.instance.shouldShowBanner &&
        _updateBannerPrimaryNode.context != null &&
        _updateBannerPrimaryNode.canRequestFocus) {
      _updateBannerPrimaryNode.requestFocus();
    } else if (heroItems.isNotEmpty &&
        _heroPlayNode.context != null &&
        _heroPlayNode.canRequestFocus) {
      _heroPlayNode.requestFocus();
    } else if (_firstCatalogCardNode.context != null &&
        _firstCatalogCardNode.canRequestFocus) {
      _firstCatalogCardNode.requestFocus();
    } else {
      FocusScope.of(context).focusInDirection(TraversalDirection.down);
    }
  }

  void _handleUpFromFirstRow() {
    if (heroItems.isEmpty) {
      _moveUpToTopNav();
      return;
    }
    _scrollHomeToTop();
    if (_heroPlayNode.context != null && _heroPlayNode.canRequestFocus) {
      _heroPlayNode.requestFocus();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || isMenuOpen || selectedMenuIndex != 1) return;
        if (_heroPlayNode.canRequestFocus) {
          _heroPlayNode.requestFocus();
        } else {
          _moveUpToTopNav();
        }
      });
    }
  }

  void _moveDownFromHeroActions() {
    final visible = _visibleHomeRowIds();
    if (visible.isNotEmpty && _focusHomeRowById(visible.first)) {
      return;
    }
    if (_firstCatalogCardNode.canRequestFocus) {
      _firstCatalogCardNode.requestFocus();
    } else {
      FocusScope.of(context).focusInDirection(TraversalDirection.down);
    }
  }

  void _registerHomeFocusAnchor() {
    if (selectedMenuIndex != 1) return;
    FloxNavShell.instance.registerTopLevelFocusAnchor(
      isAtFirstItem: _isAtFirstHomeItem,
      focusFirstItem: _focusFirstHomeItem,
    );
  }

  bool _isAtFirstHomeItem() {
    final nearTop =
        !_homeScrollController.hasClients || _homeScrollController.offset < 120;
    if (!nearTop) return false;
    if (heroItems.isNotEmpty) {
      return _heroPlayNode.hasFocus;
    }
    return _activeHomeRowIndex == 0 &&
        _activeHomeItemIndex == 0 &&
        _firstCatalogCardNode.hasFocus;
  }

  void _focusFirstHomeItem() {
    _scrollHomeToTop();
    _activeHomeRowIndex = 0;
    _activeHomeItemIndex = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || isMenuOpen || selectedMenuIndex != 1) return;
      if (heroItems.isNotEmpty && _heroPlayNode.canRequestFocus) {
        _heroPlayNode.requestFocus();
      } else if (_firstCatalogCardNode.canRequestFocus) {
        _firstCatalogCardNode.requestFocus();
      } else if (_homeMenuPillNode.canRequestFocus) {
        _homeMenuPillNode.requestFocus();
      }
    });
  }

  void _openMenuDrawer() {
    FloxNavShell.instance.openMenuDrawer(context);
  }

  void _closeMenuDrawer() {
    FloxNavShell.instance.closeMenuDrawer(restoreFocus: true);
  }

  void _selectMenuIndex(int index) {
    if (!FloxNavShell.instance.isMenuOpen) {
      FloxNavShell.instance.clearPushedRoutesToRoot();
    }
    if (selectedMenuIndex == 4 && index != 4) {
      FloxPlayerService.instance.cancelPendingOpens();
      unawaited(FloxPlayerService.instance.stop());
    }
    FloxNavShell.instance.setSelectedMenuIndex(index);
    setState(() {
      selectedMenuIndex = index;
      _focusedDrawerIndex = index;
      if (index != 2) _ottHubSection = 'all';
      if (index != 3) _discoverInitialGenreId = null;
      if (index != 5) _openedSportsHubFromSettings = false;
      if (index != 7) _watchlistContinueMode = false;
      if (index != 8) _settingsInitialCategory = 0;
    });
    if (index == 1) {
      _registerHomeFocusAnchor();
      _focusFirstHomeItem();
    }
  }

  void _selectSubmenuTarget(FloxSubmenuTarget target) {
    if (!FloxNavShell.instance.isMenuOpen) {
      FloxNavShell.instance.clearPushedRoutesToRoot();
    }
    if (selectedMenuIndex == 4 && target != FloxSubmenuTarget.iptvLive) {
      FloxPlayerService.instance.cancelPendingOpens();
      unawaited(FloxPlayerService.instance.stop());
    }
    switch (target) {
      case FloxSubmenuTarget.ottSports:
      case FloxSubmenuTarget.ottIndian:
      case FloxSubmenuTarget.ottGlobal:
        final section = switch (target) {
          FloxSubmenuTarget.ottSports => 'sports',
          FloxSubmenuTarget.ottIndian => 'indian',
          _ => 'world',
        };
        FloxNavShell.instance.setSelectedMenuIndex(2);
        setState(() {
          _ottHubSection = section;
          selectedMenuIndex = 2;
          _focusedDrawerIndex = 2;
          _discoverInitialGenreId = null;
          _openedSportsHubFromSettings = false;
          _settingsInitialCategory = 0;
        });
      case FloxSubmenuTarget.iptvLive:
        _selectMenuIndex(4);
      case FloxSubmenuTarget.iptvMovies:
      case FloxSubmenuTarget.iptvSeries:
      case FloxSubmenuTarget.iptvCatchup:
      case FloxSubmenuTarget.iptvMultiView:
        final Widget routeScreen = switch (target) {
          FloxSubmenuTarget.iptvMovies =>
            const FloxVodScreen(initialKind: 'movie'),
          FloxSubmenuTarget.iptvSeries =>
            const FloxVodScreen(initialKind: 'series'),
          FloxSubmenuTarget.iptvCatchup => const FloxCatchUpScreen(),
          _ => const FloxMultiviewScreen(sourceLabel: 'OmiaTV LIVE'),
        };
        if (selectedMenuIndex == 4) {
          setState(() {
            selectedMenuIndex = 1;
            _focusedDrawerIndex = 1;
          });
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => routeScreen),
          );
        });
      case FloxSubmenuTarget.watchlistSaved:
      case FloxSubmenuTarget.watchlistContinue:
        final continueMode = target == FloxSubmenuTarget.watchlistContinue;
        FloxNavShell.instance.setSelectedMenuIndex(7);
        setState(() {
          _watchlistContinueMode = continueMode;
          selectedMenuIndex = 7;
          _focusedDrawerIndex = 7;
          _discoverInitialGenreId = null;
          _openedSportsHubFromSettings = false;
          _settingsInitialCategory = 0;
        });
    }
  }

  void _openDiscoverWithGenre(String genreId) {
    if (selectedMenuIndex == 4) {
      FloxPlayerService.instance.cancelPendingOpens();
      unawaited(FloxPlayerService.instance.stop());
    }
    FloxNavShell.instance.setSelectedMenuIndex(3);
    setState(() {
      _discoverInitialGenreId = genreId;
      selectedMenuIndex = 3;
      _focusedDrawerIndex = 3;
      _openedSportsHubFromSettings = false;
      _settingsInitialCategory = 0;
    });
  }

  Future<void> _loadCachedHeroSlides() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_heroCachePrefsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final cached = <_CinemetaItem>[];
      for (final entry in decoded) {
        if (entry is Map) {
          final item = _CinemetaItem.fromJson(Map<String, dynamic>.from(entry));
          if (item.title.isNotEmpty &&
              (item.backdropUrl.isNotEmpty || item.posterUrl.isNotEmpty)) {
            cached.add(item);
          }
        }
      }
      final filtered = _filterForProfile(cached);
      if (mounted && filtered.isNotEmpty && heroItems.isEmpty) {
        setState(() {
          _dynamicHeroSlides = filtered;
          heroItems = filtered;
          if (heroIndex >= heroItems.length) heroIndex = 0;
        });
        _precacheAdjacentHeroSlides();
      }
    } catch (e) {
      debugPrint('[HomeHero] cache read warning: $e');
    }
  }

  Future<void> _saveCachedHeroSlides(List<_CinemetaItem> slides) async {
    if (slides.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(slides.take(10).map((e) => e.toJson()).toList());
      await prefs.setString(_heroCachePrefsKey, encoded);
    } catch (_) {}
  }

  Future<void> _initProfileAndCatalogs() async {
    unawaited(_loadCachedHeroSlides());
    final profile = await FloxProfileStorage.getActiveProfile();
    if (mounted) {
      setState(() => _activeProfile = profile);
    }
    if (profile != null) {
      unawaited(_hydrateCachedIptvForProfile(profile.id));
    }
    // Kick off hero slides in parallel with Cinemeta catalogs so a slow
    // Cinemeta response never delays the Hero banner.
    unawaited(_loadDynamicHeroSlides());
    await loadCinemetaCatalogs();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || isMenuOpen || selectedMenuIndex != 1) return;
      if (heroItems.isNotEmpty && _heroPlayNode.canRequestFocus) {
        _heroPlayNode.requestFocus();
      } else if (_homeMenuPillNode.canRequestFocus) {
        _homeMenuPillNode.requestFocus();
      }
    });
  }

  Future<void> _hydrateCachedIptvForProfile(String profileId) async {
    try {
      FloxIptvIngestionStore.hydrateFromSources(FloxSettingsStore.iptvSources);
      await FloxIptvIngestionStore.loadCachedIntoStoreIfNeeded(profileId);
    } catch (_) {}
  }

  bool _containsRestrictedKeyword(String text) {
    final lower = text.toLowerCase();
    return lower.contains('romance') ||
        lower.contains('adult') ||
        lower.contains('erotic') ||
        lower.contains('xxx') ||
        lower.contains('nsfw');
  }

  String _inferMaturity({
    required Map<String, dynamic> rawMeta,
    required List<String> genres,
    required String tag,
    required String name,
    required String synopsis,
    required bool isSeries,
  }) {
    String? normalizeRating(String raw) {
      final clean = raw.trim().toUpperCase();
      if (clean.isEmpty) return null;

      if (clean.contains('TV-MA') || clean.contains('TVMA')) return 'TV-MA';
      if (clean.contains('TV-14') || clean.contains('TV14')) return 'TV-14';
      if (clean.contains('TV-PG') || clean.contains('TVPG')) return 'TV-PG';
      if (clean.contains('TV-Y7')) return 'TV-Y7';
      if (clean.contains('TV-Y') || clean.contains('TVY')) return 'TV-Y';
      if (clean.contains('TV-G') || clean.contains('TVG')) return 'TV-G';

      if (clean.contains('NC-17') || clean.contains('NC17')) return 'NC-17';
      if (clean.contains('PG-13') || clean.contains('PG13')) return 'PG-13';
      if (clean == 'R' ||
          clean.startsWith('R ') ||
          clean.contains('(R)') ||
          clean == 'RATED R') {
        return 'R';
      }
      if (clean == 'PG' ||
          clean.startsWith('PG ') ||
          clean.contains('(PG)') ||
          clean == 'RATED PG') {
        return 'PG';
      }
      if (clean == 'G' ||
          clean.startsWith('G ') ||
          clean.contains('(G)') ||
          clean == 'RATED G') {
        return 'G';
      }

      if (clean == 'A' || clean.contains('18+') || clean.contains('R18')) {
        return isSeries ? 'TV-MA' : 'R';
      }
      if (clean.contains('U/A 16+') ||
          clean.contains('UA 16+') ||
          clean.contains('16+') ||
          clean.contains('15+') ||
          clean.contains('U/A 13+') ||
          clean.contains('UA 13+') ||
          clean.contains('13+') ||
          clean.contains('12+')) {
        return isSeries ? 'TV-14' : 'PG-13';
      }
      if (clean.contains('U/A 7+') ||
          clean.contains('UA 7+') ||
          clean.contains('U/A') ||
          clean.contains('UA')) {
        return isSeries ? 'TV-PG' : 'PG';
      }
      if (clean == 'U' || clean.contains('ALL AGES')) {
        return isSeries ? 'TV-G' : 'G';
      }
      if (clean.contains('UNRATED') ||
          clean == 'NR' ||
          clean == 'NOT RATED') {
        return 'NR';
      }
      return null;
    }

    for (final key in const [
      'certification',
      'rated',
      'mpaa',
      'contentRating',
      'ageRating',
      'maturityRating',
    ]) {
      final val = rawMeta[key];
      if (val != null) {
        final parsed = normalizeRating(val.toString());
        if (parsed != null) return parsed;
      }
    }

    final links = rawMeta['links'];
    if (links is List) {
      for (final entry in links) {
        if (entry is Map) {
          final category = (entry['category'] ?? '').toString().toLowerCase();
          final linkName = (entry['name'] ?? '').toString();
          if (category.contains('cert') ||
              category.contains('rating') ||
              category.contains('maturity') ||
              category.contains('age')) {
            final parsed = normalizeRating(linkName);
            if (parsed != null) return parsed;
          }
        }
      }
    }

    final combined = '$tag ${genres.join(' ')} $name $synopsis'.toLowerCase();
    if (combined.contains('erotic') ||
        combined.contains('adult') ||
        combined.contains('xxx') ||
        combined.contains('nsfw') ||
        combined.contains('horror') ||
        combined.contains('slasher') ||
        combined.contains('gore')) {
      return isSeries ? 'TV-MA' : 'R';
    }
    if (combined.contains('thriller') ||
        combined.contains('crime') ||
        combined.contains('mystery') ||
        combined.contains('action') ||
        combined.contains('sci-fi') ||
        combined.contains('adventure')) {
      return isSeries ? 'TV-14' : 'PG-13';
    }
    if (combined.contains('animation') || combined.contains('family')) {
      return isSeries ? 'TV-PG' : 'PG';
    }
    return 'NR';
  }

  List<_CinemetaItem> _filterForProfile(List<_CinemetaItem> source) {
    return source.where((item) {
      if (!_canAccessRestricted && item.isRestricted) return false;
      return !ParentalControlService.instance.shouldHideItem(
        isAdult: item.isRestricted,
        title: item.title,
        rating: item.maturity,
        genres: item.genres,
      );
    }).toList();
  }

  static const List<String> _monthShort = [
    'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN',
    'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC',
  ];

  String _formatDateBadge(String rawIsoDate) {
    final dt = DateTime.tryParse(rawIsoDate.trim());
    if (dt == null) return '';
    return '${_monthShort[(dt.month - 1).clamp(0, 11)]} ${dt.day}';
  }

  Future<void> _loadHomeLiveChannels() async {
    try {
      final dbRes = await FloxIptvDatabase.instance.queryLiveChannels(
        limit: 20,
      );
      final sourceList = dbRes.channels.isNotEmpty
          ? dbRes.channels
          : FloxIptvIngestionStore.entries
              .where((x) => x.mediaKind == 'live')
              .take(20)
              .toList();
      final list = <_HomeLiveChannelItem>[];
      for (final e in sourceList) {
        if (e.name.trim().isEmpty || e.streamUrl.trim().isEmpty) continue;
        list.add(
          _HomeLiveChannelItem(
            id: e.id,
            name: e.name,
            logoUrl: e.backdropUrl,
            streamUrl: e.streamUrl,
            epgTitle: e.currentProgram,
            groupName: e.group,
          ),
        );
      }
      if (mounted) {
        setState(() => _homeLiveChannels = list);
      }
    } catch (_) {}
  }

  Future<void> _loadDynamicHeroSlides() async {
    final slides = <_CinemetaItem>[];
    final seenIds = <String>{};
    final tmdbKey = FloxSettingsStore.tmdbApiKey.trim();

    void publishReadySlides() {
      if (!mounted || slides.isEmpty) return;
      final copy = List<_CinemetaItem>.from(slides);
      setState(() {
        _dynamicHeroSlides = copy;
        _applyFilteredCatalogsToState();
      });
      unawaited(_saveCachedHeroSlides(copy));
    }

    if (tmdbKey.isNotEmpty) {
      Future<void> fetchTmdbHero(
        String path,
        String mediaType,
        String prefix,
      ) async {
        try {
          final res = await FloxIptvIngestionService.getTmdb(
            path,
            queryParameters: const {
              'language': 'en-US',
              'page': '1',
            },
            apiKeyOrToken: tmdbKey,
            timeout: const Duration(seconds: 6),
          );
          if (res.statusCode != 200) {
            debugPrint(
              '[HomeHero] TMDB $path returned HTTP ${res.statusCode}',
            );
            return;
          }
          final dec = jsonDecode(res.body);
          final results = (dec is Map && dec['results'] is List)
              ? (dec['results'] as List)
              : const [];
          var added = 0;
          for (final raw in results.take(6)) {
            if (raw is! Map) continue;
            final rawMap = Map<String, dynamic>.from(raw);
            if (!ParentalControlService.instance.isAdultUnlocked &&
                ParentalControlService.instance.isAdultTmdbItem(rawMap)) {
              continue;
            }
            if (added >= 2) break;
            final id = 'tmdb:${raw['id']}';
            if (!seenIds.add(id)) continue;
            final title = (raw['title'] ?? raw['name'] ?? '').toString().trim();
            final backdropPath = (raw['backdrop_path'] ?? '').toString().trim();
            final posterPath = (raw['poster_path'] ?? '').toString().trim();
            if (title.isEmpty || (backdropPath.isEmpty && posterPath.isEmpty)) {
              continue;
            }
            final dateStr = (raw['release_date'] ?? raw['first_air_date'] ?? '')
                .toString()
                .trim();
            final fmtDate = _formatDateBadge(dateStr);
            final vote = raw['vote_average'];
            final rating = vote is num && vote > 0 ? vote.toStringAsFixed(1) : '';
            final rawGenreIds = raw['genre_ids'];
            final mappedGenres = <String>[];
            if (rawGenreIds is List) {
              for (final gid in rawGenreIds) {
                final idInt = gid is int ? gid : int.tryParse(gid.toString());
                if (idInt != null && _kHomeTmdbGenreNames.containsKey(idInt)) {
                  mappedGenres.add(_kHomeTmdbGenreNames[idInt]!);
                }
              }
            }
            slides.add(
              _CinemetaItem(
                id: id,
                title: title,
                rating: rating,
                maturity: mediaType == 'series' ? 'TV-14' : 'PG-13',
                year: dateStr.length >= 4 ? dateStr.substring(0, 4) : '',
                meta:
                    '${mediaType == 'series' ? 'Series' : 'Movie'}${dateStr.isNotEmpty ? ' • $dateStr' : ''}',
                synopsis:
                    (raw['overview'] ?? 'Featured upcoming release.').toString(),
                posterUrl: FloxPosterArtwork.normalizeImageUrl(posterPath),
                backdropUrl: FloxPosterArtwork.normalizeImageUrl(
                  backdropPath,
                  isBackdrop: true,
                ).isNotEmpty
                    ? FloxPosterArtwork.normalizeImageUrl(
                        backdropPath,
                        isBackdrop: true,
                      )
                    : FloxPosterArtwork.normalizeImageUrl(
                        posterPath,
                        preferW500: true,
                      ),
                mediaType: mediaType,
                heroBadge: fmtDate.isNotEmpty ? '$prefix $fmtDate' : prefix,
                genres: mappedGenres.take(2).toList(),
              ),
            );
            added++;
          }
          if (added > 0) publishReadySlides();
        } on TimeoutException {
          debugPrint('[HomeHero] TMDB $path timed out after 6s');
        } catch (e) {
          debugPrint('[HomeHero] TMDB $path error: $e');
        }
      }

      Future<void> fetchSportsHero() async {
        try {
          var fixtures = await FloxSportsService.instance
              .queryCachedFixtures(dateBucket: 'live', sport: 'All Sports')
              .timeout(const Duration(seconds: 4));
          if (fixtures.isEmpty) {
            fixtures = await FloxSportsService.instance
                .queryCachedFixtures(dateBucket: 'today', sport: 'All Sports')
                .timeout(const Duration(seconds: 4));
          }
          var added = 0;
          for (final f in fixtures.take(2)) {
            final id = 'sports_${f.id}';
            if (!seenIds.add(id)) continue;
            final kickoffDt = f.kickoffMs > 0
                ? DateTime.fromMillisecondsSinceEpoch(f.kickoffMs, isUtc: true)
                    .toLocal()
                : DateTime.now();
            final badge = f.isLive
                ? 'SPORTS • LIVE NOW'
                : 'SPORTS • ${_formatDateBadge(kickoffDt.toIso8601String())}';
            final scoreText =
                (f.homeScore.isNotEmpty || f.awayScore.isNotEmpty)
                    ? '${f.homeScore} - ${f.awayScore}'
                    : f.periodClock;
            slides.add(
              _CinemetaItem(
                id: id,
                title: '${f.homeTeam} vs ${f.awayTeam}',
                rating: f.isLive ? 'LIVE' : '',
                maturity: f.sport.toUpperCase(),
                year: f.league,
                meta:
                    '${f.league}${f.periodClock.isNotEmpty ? ' • ${f.periodClock}' : ''}',
                synopsis: f.broadcastHint.isNotEmpty
                    ? 'Broadcast: ${f.broadcastHint}${scoreText.isNotEmpty ? ' • $scoreText' : ''}'
                    : '${f.league}${scoreText.isNotEmpty ? ' • $scoreText' : ''}',
                backdropUrl:
                    'https://image.tmdb.org/t/p/w1280/2u7zbn8EudG6kLlBzUYqP8RyFU4.jpg',
                mediaType: 'sports',
                heroBadge: badge,
              ),
            );
            added++;
          }
          if (added > 0) publishReadySlides();
        } catch (e) {
          debugPrint('[HomeHero] Sports hero warning: $e');
        }
      }

      await Future.wait([
        fetchTmdbHero('/3/movie/upcoming', 'movie', 'MOVIE • RELEASING'),
        fetchTmdbHero('/3/tv/on_the_air', 'series', 'SERIES • NEW EPISODE'),
        fetchSportsHero(),
      ]);
    } else {
      debugPrint('[HomeHero] TMDB key empty; using Cinemeta/Sports hero only');
    }
  }

  List<String> _visibleHomeRowIds() {
    final baseOrder = FloxHomeLayoutStore.instance.homeRowOrder;
    const wave25Ids = [
      'fresh_global_movies',
      'fresh_global_series',
      'coming_soon_movies',
      'coming_soon_series',
    ];
    final order = <String>[
      ...baseOrder,
      for (final wId in wave25Ids)
        if (!baseOrder.contains(wId)) wId,
    ];
    return order.where((id) {
      if (_homeCategory != FloxMediaCategory.all) {
        final allowed = switch (_homeCategory) {
          FloxMediaCategory.movies =>
            id == 'popular_movies' ||
                id == 'new_movies' ||
                id == 'fresh_global_movies' ||
                id == 'coming_soon_movies',
          FloxMediaCategory.series =>
            id == 'popular_series' ||
                id == 'new_series' ||
                id == 'fresh_global_series' ||
                id == 'coming_soon_series',
          FloxMediaCategory.soap => id == 'popular_soap',
          FloxMediaCategory.shows => id == 'popular_shows',
          FloxMediaCategory.all => true,
        };
        if (!allowed) return false;
      }
      return switch (id) {
        'popular_movies' => popularMovies.isNotEmpty,
        'popular_series' => popularSeries.isNotEmpty,
        'popular_soap' => popularSoap.isNotEmpty,
        'popular_shows' => popularShows.isNotEmpty,
        'live_tv' => _homeLiveChannels.isNotEmpty,
        'genres' => true,
        'new_movies' => newMovies.isNotEmpty,
        'new_series' => newSeries.isNotEmpty,
        'fresh_global_movies' => freshGlobalMovies.isNotEmpty,
        'fresh_global_series' => freshGlobalSeries.isNotEmpty,
        'coming_soon_movies' => comingSoonMovies.isNotEmpty,
        'coming_soon_series' => comingSoonSeries.isNotEmpty,
        _ => false,
      };
    }).toList();
  }

  FocusNode _getRowCardNode(String rowId, int itemIndex, {required bool isVeryFirstRow}) {
    if (isVeryFirstRow && itemIndex == 0) {
      return _firstCatalogCardNode;
    }
    final rowMap = _rowCardNodes.putIfAbsent(rowId, () => {});
    return rowMap.putIfAbsent(
      itemIndex,
      () => FocusNode(debugLabel: 'home_${rowId}_c$itemIndex'),
    );
  }

  int _itemCountForRow(String rowId) => switch (rowId) {
        'popular_movies' => popularMovies.length,
        'popular_series' => popularSeries.length,
        'popular_soap' => popularSoap.length,
        'popular_shows' => popularShows.length,
        'live_tv' => _homeLiveChannels.length,
        'new_movies' => newMovies.length,
        'new_series' => newSeries.length,
        'fresh_global_movies' => freshGlobalMovies.length,
        'fresh_global_series' => freshGlobalSeries.length,
        'coming_soon_movies' => comingSoonMovies.length,
        'coming_soon_series' => comingSoonSeries.length,
        _ => 1,
      };

  GlobalKey _rowKeyFor(String rowId) =>
      _rowContainerKeys.putIfAbsent(rowId, () => GlobalKey(debugLabel: 'row_$rowId'));

  bool _isNodeAttached(FocusNode node) {
    if (_homeDisposed || !mounted) return false;
    try {
      final ctx = node.context;
      return ctx != null && ctx.mounted && node.canRequestFocus;
    } catch (_) {
      return false;
    }
  }

  FocusNode? _pickBestAttachedNodeForRow(
    String rowId, {
    required bool isFirst,
    required int preferredCol,
    required int itemCount,
  }) {
    final targetCol = preferredCol.clamp(0, itemCount - 1);
    final exact = _getRowCardNode(rowId, targetCol, isVeryFirstRow: isFirst);
    if (_isNodeAttached(exact)) return exact;

    // Pick the nearest mounted column in this row's horizontal ListView
    final rowMap = _rowCardNodes[rowId];
    if (rowMap != null && rowMap.isNotEmpty) {
      FocusNode? best;
      int bestDist = 1 << 30;
      for (final entry in rowMap.entries) {
        if (!_isNodeAttached(entry.value)) continue;
        final dist = (entry.key - targetCol).abs();
        if (dist < bestDist) {
          bestDist = dist;
          best = entry.value;
        }
      }
      if (best != null) return best;
    }

    final fallbackZero = _getRowCardNode(rowId, 0, isVeryFirstRow: isFirst);
    return fallbackZero.canRequestFocus ? fallbackZero : null;
  }

  bool _focusHomeRowById(String rowId, {int? preferredCol}) {
    if (!mounted || isMenuOpen) return false;
    final visible = _visibleHomeRowIds();
    final visualRowIdx = visible.indexOf(rowId);
    if (visualRowIdx < 0) return false;
    final isFirst = visualRowIdx == 0;

    // Ensure the target row is scrolled into view before requesting focus
    final rowCtx = _rowContainerKeys[rowId]?.currentContext;
    if (rowCtx != null) {
      Scrollable.ensureVisible(
        rowCtx,
        alignment: 0.32,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
      );
    }

    void requestNodeSafely(FocusNode node, int col) {
      _activeHomeRowIndex = visualRowIdx;
      _activeHomeItemIndex = col;
      _lastColByRow[rowId] = col;
      if (!_safeRequestFocus(node)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_homeDisposed || !mounted || isMenuOpen || selectedMenuIndex != 1) {
            return;
          }
          _safeRequestFocus(node);
        });
      }
    }

    if (rowId == 'genres') {
      final node = isFirst ? _firstCatalogCardNode : _genresFirstNode;
      if (node.canRequestFocus) {
        requestNodeSafely(node, 0);
        return true;
      }
      return false;
    }

    final count = _itemCountForRow(rowId);
    if (count <= 0) return false;
    final desiredCol =
        (_lastColByRow[rowId] ?? preferredCol ?? 0).clamp(0, count - 1);
    final node = _pickBestAttachedNodeForRow(
      rowId,
      isFirst: isFirst,
      preferredCol: desiredCol,
      itemCount: count,
    );
    if (node != null) {
      requestNodeSafely(node, desiredCol);
      return true;
    }
    return false;
  }

  void _applyFilteredCatalogsToState() {
    popularMovies = _filterForProfile(_rawPopularMovies);
    newMovies = _filterForProfile(_rawNewMovies);
    popularSeries = _filterForProfile(_rawPopularSeries);
    newSeries = _filterForProfile(_rawNewSeries);
    popularSoap = _filterForProfile(_rawPopularSoap);
    popularShows = _filterForProfile(_rawPopularShows);
    freshGlobalMovies = _filterForProfile(_rawFreshGlobalMovies);
    freshGlobalSeries = _filterForProfile(_rawFreshGlobalSeries);
    comingSoonMovies = _filterForProfile(_rawComingSoonMovies);
    comingSoonSeries = _filterForProfile(_rawComingSoonSeries);

    final combinedHeroes = <_CinemetaItem>[];
    combinedHeroes.addAll(_dynamicHeroSlides);
    if (popularMovies.isNotEmpty) {
      final m = popularMovies.first;
      combinedHeroes.add(
        _CinemetaItem(
          id: m.id,
          title: m.title,
          rating: m.rating,
          maturity: m.maturity,
          year: m.year,
          meta: m.meta,
          synopsis: m.synopsis,
          posterUrl: m.posterUrl,
          backdropUrl: m.backdropUrl,
          mediaType: m.mediaType,
          trailerYoutubeId: m.trailerYoutubeId,
          isRestricted: m.isRestricted,
          heroBadge: m.year.isNotEmpty
              ? 'MOVIE • TRENDING ${m.year}'
              : 'MOVIE • TRENDING NOW',
        ),
      );
    }
    if (popularSeries.isNotEmpty) {
      final s = popularSeries.first;
      combinedHeroes.add(
        _CinemetaItem(
          id: s.id,
          title: s.title,
          rating: s.rating,
          maturity: s.maturity,
          year: s.year,
          meta: s.meta,
          synopsis: s.synopsis,
          posterUrl: s.posterUrl,
          backdropUrl: s.backdropUrl,
          mediaType: s.mediaType,
          trailerYoutubeId: s.trailerYoutubeId,
          isRestricted: s.isRestricted,
          heroBadge: s.year.isNotEmpty
              ? 'SERIES • NEW EPISODES ${s.year}'
              : 'SERIES • TRENDING NOW',
        ),
      );
    }
    if (newMovies.isNotEmpty) {
      final m = newMovies.first;
      combinedHeroes.add(
        _CinemetaItem(
          id: m.id,
          title: m.title,
          rating: m.rating,
          maturity: m.maturity,
          year: m.year,
          meta: m.meta,
          synopsis: m.synopsis,
          posterUrl: m.posterUrl,
          backdropUrl: m.backdropUrl,
          mediaType: m.mediaType,
          trailerYoutubeId: m.trailerYoutubeId,
          isRestricted: m.isRestricted,
          heroBadge: m.year.isNotEmpty
              ? 'MOVIE • NEW RELEASE ${m.year}'
              : 'MOVIE • NEW RELEASE',
        ),
      );
    }

    if (combinedHeroes.isNotEmpty) {
      heroItems = combinedHeroes;
      if (heroIndex >= heroItems.length) heroIndex = 0;
    } else {
      heroItems = [];
      heroIndex = 0;
    }
  }

  Future<void> loadCinemetaCatalogs() async {
    setState(() {
      isLoadingCatalog = true;
      catalogError = null;
    });

    try {
      final results = await Future.wait([
        fetchCinemetaList(
          Uri.https('v3-cinemeta.strem.io', '/catalog/movie/top.json'),
          mediaType: 'movie',
          tag: 'Trending',
        ),
        fetchCinemetaList(
          Uri.https('v3-cinemeta.strem.io', '/catalog/movie/year.json'),
          mediaType: 'movie',
          tag: 'New Release',
        ),
        fetchCinemetaList(
          Uri.https('v3-cinemeta.strem.io', '/catalog/series/top.json'),
          mediaType: 'series',
          tag: 'Series',
        ),
        fetchCinemetaList(
          Uri.https('v3-cinemeta.strem.io', '/catalog/series/year.json'),
          mediaType: 'series',
          tag: 'New Series',
        ),
      ]).timeout(const Duration(seconds: 7));

      if (mounted) {
        setState(() {
          _rawPopularMovies = results[0];
          _rawNewMovies = results[1];
          _rawPopularSeries = results[2];
          _rawNewSeries = results[3];
          _applyFilteredCatalogsToState();
          isLoadingCatalog = false;
        });
        unawaited(_loadTmdbSoapAndShowsRails());
        unawaited(_loadTmdbFreshAndComingSoonRails());
        unawaited(_loadHomeGenreBackdrops());
      }
    } catch (err) {
      debugPrint('[HomeCatalog] Cinemeta load error: $err');
      if (mounted) {
        setState(() {
          isLoadingCatalog = false;
          catalogError = err.toString();
        });
      }
    }
  }

  Future<void> _loadHomeGenreBackdrops() async {
    final tmdbKey = FloxSettingsStore.tmdbApiKey.trim();
    try {
      final map = await FloxIptvIngestionService.fetchUniqueGenreBackdrops(
        genreIdToTmdbMovieGenreId: {
          for (final g in _kHomeBrowseGenres)
            if (g.tmdbMovieGenreId > 0) g.id: g.tmdbMovieGenreId,
        },
        apiKeyOrToken: tmdbKey,
      );
      if (!mounted || map.isEmpty) return;
      setState(() {
        _genreBackdrops = map;
      });
    } catch (_) {}
  }

  Future<void> _loadTmdbFreshAndComingSoonRails() async {
    final tmdbKey = FloxSettingsStore.tmdbApiKey.trim();
    if (tmdbKey.isEmpty) return;
    try {
      final results = await Future.wait([
        FloxIptvIngestionService.fetchTmdbDiscoverReleases(
          isTv: false,
          comingSoon: false,
          apiKeyOrToken: tmdbKey,
        ),
        FloxIptvIngestionService.fetchTmdbDiscoverReleases(
          isTv: true,
          comingSoon: false,
          apiKeyOrToken: tmdbKey,
        ),
        FloxIptvIngestionService.fetchTmdbDiscoverReleases(
          isTv: false,
          comingSoon: true,
          apiKeyOrToken: tmdbKey,
        ),
        FloxIptvIngestionService.fetchTmdbDiscoverReleases(
          isTv: true,
          comingSoon: true,
          apiKeyOrToken: tmdbKey,
        ),
      ]);
      if (!mounted) return;
      List<_CinemetaItem> toItems(
        List<FloxTmdbReleaseEntry> list, {
        required bool comingSoon,
      }) {
        return list.map((e) {
          final genres = [
            for (final gid in e.genreIds)
              if (_kHomeTmdbGenreNames.containsKey(gid))
                _kHomeTmdbGenreNames[gid]!,
          ];
          return _CinemetaItem(
            id: e.tmdbId,
            title: e.title,
            rating: e.rating,
            year: e.year,
            meta: e.releaseDate.isNotEmpty
                ? e.releaseDate
                : (e.mediaType == 'series' ? 'Series' : 'Movie'),
            synopsis: e.overview,
            posterUrl: e.posterUrl,
            backdropUrl: e.backdropUrl,
            mediaType: e.mediaType,
            isRestricted: e.isAdult,
            genres: genres,
            releaseDate: e.releaseDate,
            isComingSoon: comingSoon,
          );
        }).toList();
      }

      setState(() {
        _rawFreshGlobalMovies = toItems(results[0], comingSoon: false);
        _rawFreshGlobalSeries = toItems(results[1], comingSoon: false);
        _rawComingSoonMovies = toItems(results[2], comingSoon: true);
        _rawComingSoonSeries = toItems(results[3], comingSoon: true);
        _applyFilteredCatalogsToState();
      });
    } catch (_) {}
  }

  Future<void> _loadTmdbSoapAndShowsRails() async {
    final tmdbKey = FloxSettingsStore.tmdbApiKey.trim();
    if (tmdbKey.isEmpty) return;

    Future<List<_CinemetaItem>> fetchTmdbTvRail(
      String genresQuery, {
      required String label,
    }) async {
      try {
        final res = await FloxIptvIngestionService.getTmdb(
          '/3/discover/tv',
          queryParameters: {
            'language': 'en-US',
            'page': '1',
            'sort_by': 'popularity.desc',
            'with_genres': genresQuery,
            'include_adult':
                ParentalControlService.instance.isAdultUnlocked ? 'true' : 'false',
          },
          apiKeyOrToken: tmdbKey,
          timeout: const Duration(seconds: 7),
        );
        if (res.statusCode != 200) return const [];
        final dec = jsonDecode(res.body);
        final results =
            (dec is Map && dec['results'] is List) ? (dec['results'] as List) : const [];
        final out = <_CinemetaItem>[];
        for (final raw in results.take(18)) {
          if (raw is! Map) continue;
          final rawMap = Map<String, dynamic>.from(raw);
          if (!ParentalControlService.instance.isAdultUnlocked &&
              ParentalControlService.instance.isAdultTmdbItem(rawMap)) {
            continue;
          }
          final title = (raw['name'] ?? raw['original_name'] ?? '').toString().trim();
          final posterPath = (raw['poster_path'] ?? '').toString().trim();
          final backdropPath = (raw['backdrop_path'] ?? '').toString().trim();
          if (title.isEmpty || (posterPath.isEmpty && backdropPath.isEmpty)) continue;
          final dateStr = (raw['first_air_date'] ?? '').toString().trim();
          final year = dateStr.length >= 4 ? dateStr.substring(0, 4) : '';
          final vote = raw['vote_average'];
          final rating = vote is num && vote > 0 ? vote.toStringAsFixed(1) : '';
          final rawGenreIds = raw['genre_ids'];
          final mappedGenres = <String>[];
          if (rawGenreIds is List) {
            for (final gid in rawGenreIds) {
              final idInt = gid is int ? gid : int.tryParse(gid.toString());
              if (idInt != null && _kHomeTmdbGenreNames.containsKey(idInt)) {
                mappedGenres.add(_kHomeTmdbGenreNames[idInt]!);
              }
            }
          }
          final normPoster = FloxPosterArtwork.normalizeImageUrl(
            posterPath,
            preferW500: true,
          );
          final normBackdrop = FloxPosterArtwork.normalizeImageUrl(
            backdropPath,
            isBackdrop: true,
          );
          final posterUrl = normPoster.isNotEmpty ? normPoster : normBackdrop;
          final backdropUrl = normBackdrop.isNotEmpty ? normBackdrop : posterUrl;
          out.add(
            _CinemetaItem(
              id: 'tmdb:${raw['id']}',
              title: title,
              rating: rating,
              maturity: 'TV-14',
              year: year,
              meta: '$label${year.isNotEmpty ? ' • $year' : ''}',
              synopsis: (raw['overview'] ?? '').toString().trim(),
              posterUrl: posterUrl,
              backdropUrl: backdropUrl,
              mediaType: 'series',
              genres: mappedGenres,
            ),
          );
        }
        return out;
      } catch (_) {
        return const [];
      }
    }

    final results = await Future.wait([
      fetchTmdbTvRail(FloxMediaTaxonomy.soapGenreId, label: 'Soap'),
      fetchTmdbTvRail(FloxMediaTaxonomy.showsGenreQuery, label: 'Show'),
    ]);

    if (!mounted) return;
    setState(() {
      _rawPopularSoap = results[0];
      _rawPopularShows = results[1];
      _applyFilteredCatalogsToState();
    });
  }

  Future<void> _openHomeCategoryDialog() async {
    final chosen = await showFloxFilterBoxDialog<FloxMediaCategory>(
      context: context,
      title: 'Category',
      currentValue: _homeCategory,
      returnFocusNode: _homeCategoryPillNode,
      options: [
        for (final cat in FloxMediaCategory.values)
          FloxFilterBoxOption<FloxMediaCategory>(
            value: cat,
            label: cat.label,
          ),
      ],
    );
    if (!mounted) return;
    if (chosen != null && chosen != _homeCategory) {
      setState(() => _homeCategory = chosen);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || isMenuOpen || selectedMenuIndex != 1) return;
      _focusTopBarNode(_homeCategoryPillNode);
    });
  }

  Future<List<_CinemetaItem>> fetchCinemetaList(
    Uri uri, {
    required String mediaType,
    required String tag,
  }) async {
    final res = await http.get(uri).timeout(const Duration(seconds: 6));
    if (res.statusCode != 200) {
      throw Exception('Cinemeta HTTP ${res.statusCode}');
    }
    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    final metas = (decoded['metas'] as List?) ?? [];
    final isSeries = mediaType == 'series';

    return metas.take(16).map((raw) {
      final m = raw as Map<String, dynamic>;
      final id = (m['id'] ?? '').toString();
      final title = (m['name'] ?? 'Untitled').toString();
      final rating = (m['imdbRating'] ?? '').toString();
      final genresList =
          (m['genres'] as List?)?.map((e) => e.toString()).toList() ?? [];
      final genres = genresList.take(2).join(' • ');
      final year = (m['releaseInfo'] ?? '').toString();
      final synopsis =
          (m['description'] ?? 'No synopsis available.').toString();
      final maturity = _inferMaturity(
        rawMeta: m,
        genres: genresList,
        tag: tag,
        name: title,
        synopsis: synopsis,
        isSeries: isSeries,
      );
      final metaLine = [
        isSeries ? 'Series' : 'Film',
        maturity,
        if (genres.isNotEmpty) genres,
        if (year.isNotEmpty) year,
      ].join(' • ');

      final restricted = _containsRestrictedKeyword(tag) ||
          _containsRestrictedKeyword(title) ||
          _containsRestrictedKeyword(synopsis) ||
          genresList.any((g) => _containsRestrictedKeyword(g));

      String? trailerId;
      if (m['trailers'] is List && (m['trailers'] as List).isNotEmpty) {
        final first = (m['trailers'] as List).first;
        if (first is Map && first['source'] != null) {
          trailerId = first['source'].toString();
        }
      }

      final poster = (m['poster'] ??
              Uri.https(
                'images.metahub.space',
                '/poster/medium/$id/img',
              ).toString())
          .toString();
      final backdrop = (m['background'] ??
              Uri.https(
                'images.metahub.space',
                '/background/medium/$id/img',
              ).toString())
          .toString();

      return _CinemetaItem(
        id: id,
        title: title,
        rating: rating,
        maturity: maturity,
        year: year,
        meta: metaLine.isEmpty ? '$tag • $maturity' : metaLine,
        synopsis: synopsis,
        posterUrl: poster,
        backdropUrl: backdrop,
        mediaType: mediaType,
        trailerYoutubeId: trailerId,
        isRestricted: restricted,
        genres: genresList.take(2).toList(),
      );
    }).toList();
  }

  Future<String?> _resolveTrailerYoutubeId(_CinemetaItem item) async {
    if (item.trailerYoutubeId != null && item.trailerYoutubeId!.isNotEmpty) {
      return item.trailerYoutubeId;
    }
    if (!item.id.startsWith('tt')) return null;

    try {
      final uri = Uri.https(
        'v3-cinemeta.strem.io',
        '/meta/${item.mediaType}/${item.id}.json',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        final meta = decoded['meta'] as Map<String, dynamic>?;
        if (meta != null &&
            meta['trailers'] is List &&
            (meta['trailers'] as List).isNotEmpty) {
          final first = (meta['trailers'] as List).first;
          if (first is Map && first['source'] != null) {
            return first['source'].toString();
          }
        }
      }
    } catch (_) {}
    return FloxTrailerService.instance.resolveTrailerKey(
      mediaId: item.id,
      isTv: item.mediaType == 'series',
      knownYoutubeId: item.trailerYoutubeId,
    );
  }

  void openDetails(_CinemetaItem item) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => FloxDetailsScreen(
          mediaId: item.id,
          mediaType: item.mediaType,
          initialTitle: item.title,
          initialMeta: item.meta,
          initialSynopsis: item.synopsis,
          initialBackdropUrl: item.backdropUrl,
          initialRating: item.rating,
        ),
      ),
    );
  }

  void openStreamsSelector(_CinemetaItem item) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => FloxDetailsScreen(
          mediaId: item.id,
          mediaType: item.mediaType,
          initialTitle: item.title,
          initialMeta: item.meta,
          initialSynopsis: item.synopsis,
          initialBackdropUrl: item.backdropUrl,
          initialRating: item.rating,
          openStreamsOnLoad: true,
        ),
      ),
    );
  }

  Future<void> launchHeroTrailer(_CinemetaItem item) async {
    final ytId = await _resolveTrailerYoutubeId(item);
    if (!mounted) return;
    await FloxTrailerLauncher.play(
      context,
      mediaId: item.id,
      isTv: item.mediaType == 'series',
      title: item.title,
      knownYoutubeId: ytId,
    );
  }

  void _handleRootBackRequest() {
    if (FloxNavShell.instance.isExitingApp ||
        FloxNavShell.instance.isExitDialogOpen ||
        FloxNavShell.instance.isExitDialogWithinDebounce) {
      return;
    }
    final now = DateTime.now();
    if (_lastBackHandledAt != null &&
        now.difference(_lastBackHandledAt!) <
            const Duration(milliseconds: 180)) {
      return;
    }
    _lastBackHandledAt = now;

    if (FloxTvBackCoordinator.dispatchTopHandler()) {
      FloxNavShell.instance.resetBackStreak();
      return;
    }

    if (FloxTvBackCoordinator.tryDismissActiveTextInput(context)) {
      FloxNavShell.instance.resetBackStreak();
      return;
    }

    FloxNavShell.instance.handleTopLevelBack(context);
  }

  bool _handleRemoteBackKey(KeyEvent event) {
    if (FloxNavShell.instance.isExitDialogOpen ||
        FloxNavShell.instance.isExitDialogWithinDebounce) {
      return isTvBackKey(event.logicalKey);
    }
    if (event is! KeyDownEvent) return false;
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    final isBackKey = event.logicalKey == LogicalKeyboardKey.goBack ||
        event.logicalKey == LogicalKeyboardKey.escape ||
        event.logicalKey == LogicalKeyboardKey.browserBack;
    if (!isBackKey) return false;

    _handleRootBackRequest();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final activeMenu = menuEntries[selectedMenuIndex];
    final profileDisplayName =
        _activeProfile?.name ?? FloxProfileStorage.activeProfileId;

    return PopScope(
      canPop: FloxNavShell.instance.isExitingApp,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleRootBackRequest();
        }
      },
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (node, event) => _handleRemoteBackKey(event)
            ? KeyEventResult.handled
            : KeyEventResult.ignored,
        child: Scaffold(
        backgroundColor: FloxExtendedSettingsStore.effectiveBackground,
        body: FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: Stack(
          children: [
            FocusTraversalOrder(
              order: const NumericFocusOrder(1),
              child: FocusTraversalGroup(
                policy: ReadingOrderTraversalPolicy(),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Offstage(
                      offstage: selectedMenuIndex != 1,
                      child: TickerMode(
                        enabled: selectedMenuIndex == 1,
                        child: buildHomeCanvas(),
                      ),
                    ),
                    if (selectedMenuIndex != 1)
                      selectedMenuIndex == 0
                          ? const FloxSearchScreen()
                          : selectedMenuIndex == 2
                              ? FloxOttHubScreen(
                                  initialSection: _ottHubSection,
                                  onMoveUpToNav: _moveUpToTopNav,
                                  onMoveLeftToMenu: _openMenuDrawer,
                                  onBackToMenu: _openMenuDrawer,
                                  onOpenDiscoverGenre: _openDiscoverWithGenre,
                                )
                              : selectedMenuIndex == 3
                                  ? FloxDiscoverScreen(
                                      key: ValueKey(
                                        'discover_${_discoverInitialGenreId ?? 'default'}',
                                      ),
                                      initialGenreId: _discoverInitialGenreId,
                                      onBackToHome: () => _selectMenuIndex(1),
                                    )
                                  : selectedMenuIndex == 4
                                      ? FloxIptvScreen(
                                          onBackToChannels: () {
                                            _selectMenuIndex(1);
                                            WidgetsBinding.instance
                                                .addPostFrameCallback((_) {
                                              if (!mounted ||
                                                  isMenuOpen ||
                                                  selectedMenuIndex != 1) {
                                                return;
                                              }
                                              if (heroItems.isNotEmpty &&
                                                  _heroPlayNode
                                                      .canRequestFocus) {
                                                _heroPlayNode.requestFocus();
                                              } else if (_homeMenuPillNode
                                                  .canRequestFocus) {
                                                _homeMenuPillNode
                                                    .requestFocus();
                                              }
                                            });
                                          },
                                        )
                                      : selectedMenuIndex == 5
                                          ? FloxSportsHubScreen(
                                              onBackToChannels:
                                                  _openedSportsHubFromSettings
                                                      ? () => setState(() {
                                                            _openedSportsHubFromSettings =
                                                                false;
                                                            _settingsInitialCategory =
                                                                9;
                                                            selectedMenuIndex =
                                                                8;
                                                          })
                                                      : _openMenuDrawer,
                                            )
                                          : selectedMenuIndex == 6
                                              ? _buildAddonsHubView()
                                              : selectedMenuIndex == 7
                                                  ? FloxWatchlistScreen(
                                                      initialContinueWatching:
                                                          _watchlistContinueMode,
                                                      onBackToHome: () =>
                                                          _selectMenuIndex(1),
                                                      onMoveUpToNav:
                                                          _moveUpToTopNav,
                                                      onMoveLeftToMenu:
                                                          _openMenuDrawer,
                                                      onBackToMenu:
                                                          _openMenuDrawer,
                                                    )
                                                  : FloxSettingsScreen(
                                                      initialCategoryIndex:
                                                          _settingsInitialCategory,
                                                      onOpenSportsHub: () =>
                                                          setState(() {
                                                        _openedSportsHubFromSettings =
                                                            true;
                                                        _settingsInitialCategory =
                                                            9;
                                                        selectedMenuIndex = 5;
                                                      }),
                                                    ),
                  ],
                ),
              ),
            ),
            if (!isMenuOpen &&
                selectedMenuIndex != 2 &&
                selectedMenuIndex != 4 &&
                selectedMenuIndex != 7)
              Positioned(
                top: MediaQuery.viewPaddingOf(context).top + 10,
                left: 32,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: (MediaQuery.sizeOf(context).width -
                            (selectedMenuIndex == 1 ? 220 : 64))
                        .clamp(240.0, 960.0),
                  ),
                  child: FocusTraversalOrder(
                    order: const NumericFocusOrder(0),
                    child: FocusTraversalGroup(
                      policy: OrderedTraversalPolicy(),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        clipBehavior: Clip.none,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FocusTraversalOrder(
                              order: const NumericFocusOrder(0),
                              child: _FloatingPillButton(
                                focusNode: _homeMenuPillNode,
                                icon: Icons.menu_rounded,
                                tooltip: 'Menu',
                                alwaysShowLabel: true,
                                onTap: _openMenuDrawer,
                                onMoveLeft: _openMenuDrawer,
                                onMoveRight: selectedMenuIndex == 1
                                    ? () => _focusTopBarNode(
                                        _homeSettingsPillNode)
                                    : () => FocusScope.of(context)
                                        .focusInDirection(
                                            TraversalDirection.right),
                                onMoveDown: _moveDownFromTopNav,
                              ),
                            ),
                            if (selectedMenuIndex == 1) ...[
                              const SizedBox(width: 12),
                              FocusTraversalOrder(
                                order: const NumericFocusOrder(1),
                                child: ListenableBuilder(
                                  listenable: UpdateService.instance,
                                  builder: (_, _) => _FloatingPillButton(
                                    focusNode: _homeSettingsPillNode,
                                    icon: Icons.settings_rounded,
                                    tooltip: 'Settings',
                                    alwaysShowLabel: true,
                                    showUpdateBadge:
                                        UpdateService.instance.hasUpdate,
                                    onTap: () => _selectMenuIndex(8),
                                    onMoveLeft: () =>
                                        _focusTopBarNode(_homeMenuPillNode),
                                    onMoveRight: () =>
                                        _focusTopBarNode(_homeReorderPillNode),
                                    onMoveDown: _moveDownFromTopNav,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              FocusTraversalOrder(
                                order: const NumericFocusOrder(2),
                                child: _FloatingPillButton(
                                  focusNode: _homeReorderPillNode,
                                  icon: Icons.swap_vert_rounded,
                                  tooltip: 'Reorder Rows',
                                  alwaysShowLabel: true,
                                  onTap: _openReorderHomeRowsDialog,
                                  onMoveLeft: () =>
                                      _focusTopBarNode(_homeSettingsPillNode),
                                  onMoveRight: () =>
                                      _focusTopBarNode(_homeCategoryPillNode),
                                  onMoveDown: _moveDownFromTopNav,
                                ),
                              ),
                              const SizedBox(width: 12),
                              FocusTraversalOrder(
                                order: const NumericFocusOrder(3),
                                child: _FloatingPillButton(
                                  focusNode: _homeCategoryPillNode,
                                  icon: Icons.filter_list_rounded,
                                  tooltip: _homeCategory.label,
                                  trailingIcon:
                                      Icons.keyboard_arrow_down_rounded,
                                  alwaysShowLabel: true,
                                  isHighlighted:
                                      _homeCategory != FloxMediaCategory.all,
                                  onTap: _openHomeCategoryDialog,
                                  onMoveLeft: () =>
                                      _focusTopBarNode(_homeReorderPillNode),
                                  onMoveRight: () =>
                                      _focusTopBarNode(_homeRatingsPillNode),
                                  onMoveDown: _moveDownFromTopNav,
                                ),
                              ),
                              const SizedBox(width: 12),
                              FocusTraversalOrder(
                                order: const NumericFocusOrder(4),
                                child: FloxRatingsFilterChip(
                                  focusNode: _homeRatingsPillNode,
                                  height: 36,
                                  onMoveLeft: () =>
                                      _focusTopBarNode(_homeCategoryPillNode),
                                  onMoveRight: () =>
                                      _focusTopBarNode(_homeFontSizePillNode),
                                  onMoveDown: _moveDownFromTopNav,
                                  onChanged: () {
                                    if (mounted) {
                                      setState(_applyFilteredCatalogsToState);
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 12),
                              FocusTraversalOrder(
                                order: const NumericFocusOrder(5),
                                child: FloxFontSizeFilterChip(
                                  focusNode: _homeFontSizePillNode,
                                  height: 36,
                                  onMoveLeft: () =>
                                      _focusTopBarNode(_homeRatingsPillNode),
                                  onMoveRight: kIsWeb
                                      ? () => _focusTopBarNode(
                                          _homeChangelogPillNode)
                                      : null,
                                  onMoveDown: _moveDownFromTopNav,
                                ),
                              ),
                              if (kIsWeb) ...[
                                const SizedBox(width: 12),
                                FocusTraversalOrder(
                                  order: const NumericFocusOrder(6),
                                  child: ValueListenableBuilder<
                                      FloxAppVersionInfo>(
                                    valueListenable: FloxVersionService
                                        .instance.versionNotifier,
                                    builder: (_, verInfo, _) => FloxTvFocusable(
                                      focusNode: _homeChangelogPillNode,
                                      borderRadius: BorderRadius.circular(20),
                                      onTap: () =>
                                          FloxVersionService.showChangelogModal(
                                        context,
                                      ),
                                      onKeyEvent: (_, event) {
                                        if (event is KeyDownEvent &&
                                            event.logicalKey ==
                                                LogicalKeyboardKey.arrowLeft) {
                                          _focusTopBarNode(
                                              _homeFontSizePillNode);
                                          return KeyEventResult.handled;
                                        }
                                        if (event is KeyDownEvent &&
                                            event.logicalKey ==
                                                LogicalKeyboardKey.arrowDown) {
                                          _moveDownFromTopNav();
                                          return KeyEventResult.handled;
                                        }
                                        return KeyEventResult.ignored;
                                      },
                                      builder: (_, focused) => Container(
                                        height: 36,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                        ),
                                        decoration: BoxDecoration(
                                          color: focused
                                              ? kFloxTvFocusFill
                                              : const Color(0xFF131824),
                                          borderRadius:
                                              BorderRadius.circular(20),
                                          border: Border.all(
                                            color: focused
                                                ? kFloxTvAccent
                                                : Colors.white24,
                                            width: focused ? 2.0 : 1.0,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.new_releases_outlined,
                                              size: 15,
                                              color: focused
                                                  ? kFloxTvAccent
                                                  : Colors.white70,
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              '${verInfo.versionTag} • Changelog',
                                              style: TextStyle(
                                                color: focused
                                                    ? Colors.white
                                                    : Colors.white70,
                                                fontSize:
                                                    FloxTypography.badge,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (!isMenuOpen &&
                selectedMenuIndex != 1 &&
                selectedMenuIndex != 2 &&
                selectedMenuIndex != 4 &&
                selectedMenuIndex != 5 &&
                selectedMenuIndex != 7)
              Positioned(
                top: MediaQuery.viewPaddingOf(context).top + 12,
                right: 32,
                child: _WelcomeGreeting(name: profileDisplayName),
              ),
            Positioned(
              right: 28,
              bottom: 22,
              child: SafeArea(
                child: ValueListenableBuilder<IptvIngestionProgress>(
                  valueListenable: FloxIptvIngestionStore.progressNotifier,
                  builder: (_, progress, _) {
                    final showSilentPill = progress.isUpdating &&
                        progress.isSilentBackground &&
                        !FloxIptvIngestionStore.stopRequested &&
                        activeMenu.label != 'IPTV';
                    if (showSilentPill) {
                      final phase = progress.phaseLabel.isNotEmpty &&
                              progress.phaseLabel != 'Idle'
                          ? progress.phaseLabel
                          : 'Indexing VOD & Series…';
                      return ExcludeFocus(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xCC0D1528),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: const Color(0xFF00D4FF)
                                  .withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                  color: Color(0xFF00D4FF),
                                ),
                              ),
                              const SizedBox(width: 8),
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 220),
                                child: Text(
                                  phase,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    final showToast = progress.isUpdating &&
                        !progress.isSilentBackground &&
                        !FloxIptvIngestionStore.stopRequested &&
                        activeMenu.label != 'IPTV';
                    if (!showToast) {
                      return const SizedBox.shrink();
                    }
                    final etaText = progress.etaLabel;
                    final titleText = progress.currentSourceName.isNotEmpty
                        ? 'Syncing ${progress.currentSourceName}'
                        : (progress.phaseLabel.isNotEmpty &&
                                progress.phaseLabel != 'Idle'
                            ? progress.phaseLabel
                            : 'Syncing playlist…');
                    return Material(
                      color: Colors.transparent,
                      child: Container(
                        constraints: const BoxConstraints(
                          minWidth: 280,
                          maxWidth: 370,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          // Solid opaque surface so Settings rows never bleed through.
                          color: const Color(0xFF0E1420),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: _tvAccent.withValues(alpha: 0.6),
                            width: 1.2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.72),
                              blurRadius: 22,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.0,
                                    color: _tvAccent,
                                  ),
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Text(
                                    titleText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: FloxTypography.subtitleSize,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                FloxTvFocusable(
                                  borderRadius: BorderRadius.circular(8),
                                  idleFillColor: const Color(0xFF7F1D1D),
                                  focusFillColor: const Color(0xFFEF4444),
                                  idleBorderColor: const Color(0xFFF87171)
                                      .withValues(alpha: 0.65),
                                  focusBorderColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  onTap: () {
                                    FloxIptvIngestionStore.requestStopUpdate();
                                    FloxIptvDatabase.instance
                                        .cancelActiveSync();
                                  },
                                  child: const Text(
                                    'Stop',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: FloxTypography.badgeSize,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: progress.fraction,
                                minHeight: 4,
                                backgroundColor: Colors.white12,
                                color: _tvAccent,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              etaText.isNotEmpty
                                  ? '${progress.phaseLabel} • $etaText'
                                  : progress.phaseLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFFCBD5E1),
                                fontSize: FloxTypography.badgeSize,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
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
    );
  }

  void _precacheAdjacentHeroSlides() {
    if (!mounted || heroItems.length <= 1) return;
    final len = heroItems.length;
    final indices = <int>{
      (heroIndex + 1) % len,
      (heroIndex - 1 + len) % len,
    };
    for (final idx in indices) {
      final slide = heroItems[idx];
      final raw = slide.backdropUrl.trim().isNotEmpty
          ? slide.backdropUrl
          : slide.posterUrl;
      final url = FloxPosterArtwork.normalizeImageUrl(
        raw,
        isBackdrop: slide.backdropUrl.trim().isNotEmpty,
      );
      if (url.isEmpty) continue;
      final provider = NetworkImage(
        url,
        headers: kIsWeb ? null : FloxPosterArtwork.defaultImageHeaders,
      );
      unawaited(
        precacheImage(provider, context).catchError((_) {}),
      );
    }
  }

  Widget buildHomeCanvas() {
    final hasHeroes = heroItems.isNotEmpty;
    final currentHero =
        hasHeroes ? heroItems[heroIndex % heroItems.length] : null;
    final screenHeight = MediaQuery.of(context).size.height;
    final topSafeInset = MediaQuery.viewPaddingOf(context).top;
    final profileDisplayName =
        _activeProfile?.name ?? FloxProfileStorage.activeProfileId;

    return CustomScrollView(
      controller: _homeScrollController,
      cacheExtent: 600,
      slivers: [
        SliverToBoxAdapter(
          child: SizedBox(
            height: screenHeight,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                      colors: [Color(0xFF0E1420), Color(0xFF070A10)],
                    ),
                  ),
                ),
                // Curved rounded-corner Hero Banner card with subtle border & scrim
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    24,
                    topSafeInset + 56,
                    24,
                    16,
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                        width: 1.2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.55),
                          blurRadius: 28,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(21),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topRight,
                                end: Alignment.bottomLeft,
                                colors: [Color(0xFF162032), Color(0xFF090B10)],
                              ),
                            ),
                          ),
                          if (currentHero != null)
                            RepaintBoundary(
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 300),
                                switchInCurve: Curves.easeOut,
                                switchOutCurve: Curves.easeIn,
                                child: FloxPosterArtwork(
                                  key: ValueKey<String>(
                                    '${currentHero.id}_${currentHero.backdropUrl}',
                                  ),
                                  primaryUrl: currentHero.backdropUrl,
                                  fallbackBackdropUrl: currentHero.posterUrl,
                                  imdbId: RegExp(r'^tt\d+$', caseSensitive: false)
                                          .hasMatch(currentHero.id.trim())
                                      ? currentHero.id.trim()
                                      : '',
                                  title: currentHero.title,
                                  badge: currentHero.heroBadge,
                                  year: currentHero.year,
                                  isBackdrop: true,
                                  cacheWidth: 1280,
                                  fit: BoxFit.cover,
                                  alignment: Alignment.center,
                                ),
                              ),
                            ),
                          const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                                stops: [0.0, 0.28, 0.52, 0.78, 1.0],
                                colors: [
                                  Color(0xF2080A0F),
                                  Color(0xCC080A0F),
                                  Color(0x66080A0F),
                                  Colors.transparent,
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: topSafeInset + 12,
                  right: 32,
                  child: _WelcomeGreeting(name: profileDisplayName),
                ),
                Positioned(
                  top: topSafeInset + 60,
                  left: 32,
                  right: 32,
                  child: _HomeUpdateBanner(
                    primaryFocusNode: _updateBannerPrimaryNode,
                    onMoveUp: _moveUpToTopNav,
                    onMoveDown: () {
                      if (heroItems.isNotEmpty &&
                          _heroPlayNode.canRequestFocus) {
                        _heroPlayNode.requestFocus();
                      } else if (_firstCatalogCardNode.canRequestFocus) {
                        _firstCatalogCardNode.requestFocus();
                      }
                    },
                  ),
                ),
                Focus(
                  canRequestFocus: false,
                  onKeyEvent: (_, event) {
                    if (event is KeyDownEvent || event is KeyRepeatEvent) {
                      _pauseHeroAutoRotateBriefly();
                    }
                    return KeyEventResult.ignored;
                  },
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      44,
                      topSafeInset + 56,
                      44,
                      20,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (currentHero != null)
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 560),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 9,
                                        vertical: 3.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: currentHero.mediaType == 'sports'
                                            ? const Color(0xFFDC2626)
                                                .withValues(alpha: 0.25)
                                            : _tvFocusFill,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color:
                                              currentHero.mediaType == 'sports'
                                                  ? const Color(0xFFF87171)
                                                  : _tvAccent
                                                      .withValues(alpha: 0.6),
                                        ),
                                      ),
                                      child: Text(
                                        currentHero.heroBadge.isNotEmpty
                                            ? currentHero.heroBadge
                                            : (currentHero.mediaType == 'series'
                                                ? 'SERIES • FEATURED'
                                                : 'MOVIE • FEATURED'),
                                        style: TextStyle(
                                          color:
                                              currentHero.mediaType == 'sports'
                                                  ? const Color(0xFFFCA5A5)
                                                  : _tvAccent,
                                          fontSize: FloxTypography.badgeSize,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 0.8,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF141824)
                                            .withValues(alpha: 0.9),
                                        borderRadius: BorderRadius.circular(5),
                                        border:
                                            Border.all(color: Colors.white12),
                                      ),
                                      child: Text(
                                        currentHero.maturity,
                                        style: const TextStyle(
                                          color: Color(0xFFFDE68A),
                                          fontSize: FloxTypography.badgeSize,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              const SizedBox(height: 9),
                              Text(
                                currentHero.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: FloxTypography.heroTitleSize,
                                  fontWeight: FontWeight.w800,
                                  height: 1.08,
                                  letterSpacing: -0.4,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  if (currentHero.rating.isNotEmpty) ...[
                                    const Icon(
                                      Icons.star_rounded,
                                      color: Color(0xFFFBBF24),
                                      size: 14,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      currentHero.rating,
                                      style: const TextStyle(
                                        color: Color(0xFFFDE68A),
                                        fontSize: FloxTypography.subtitleSize,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  Expanded(
                                    child: Text(
                                      currentHero.meta,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: FloxTypography.bodyTitleSize,
                                        fontWeight: FontWeight.w500,
                                        color:
                                            Colors.white.withValues(alpha: 0.78),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 9),
                                Text(
                                currentHero.synopsis,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: FloxTypography.body,
                                  height: 1.42,
                                  color: Colors.white.withValues(alpha: 0.74),
                                ),
                              ),
                              const SizedBox(height: 12),
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                clipBehavior: Clip.none,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _HeroActionPill(
                                      focusNode: _heroPlayNode,
                                      autofocus: true,
                                      icon: currentHero.mediaType == 'sports'
                                          ? Icons.sports_rounded
                                          : Icons.play_arrow_rounded,
                                      label: currentHero.mediaType == 'sports'
                                          ? 'Open Sports Hub'
                                          : 'Details & Play',
                                      isPrimary: true,
                                      onMoveUp: _moveUpToTopNav,
                                      onMoveDown: _moveDownFromHeroActions,
                                      onMoveLeft: _openMenuDrawer,
                                      onFocused: _scrollHomeToTop,
                                      onTap: () {
                                        if (currentHero.mediaType == 'sports') {
                                          _selectMenuIndex(5);
                                        } else {
                                          openDetails(currentHero);
                                        }
                                      },
                                    ),
                                    if (currentHero.mediaType != 'sports') ...[
                                      const SizedBox(width: 10),
                                      _HeroActionPill(
                                        focusNode: _heroStreamsNode,
                                        icon: Icons.layers_rounded,
                                        label: 'Streams',
                                        onMoveUp: _moveUpToTopNav,
                                        onMoveDown: _moveDownFromHeroActions,
                                        onFocused: _scrollHomeToTop,
                                        onTap: () =>
                                            openStreamsSelector(currentHero),
                                      ),
                                      const SizedBox(width: 10),
                                      _HeroActionPill(
                                        focusNode: _heroTrailerNode,
                                        icon: Icons.smart_display_rounded,
                                        label: 'Trailer',
                                        onMoveUp: _moveUpToTopNav,
                                        onMoveDown: _moveDownFromHeroActions,
                                        onMoveRight: () {
                                          if (_homeSettingsPillNode
                                              .canRequestFocus) {
                                            _scrollHomeToTop();
                                            _homeSettingsPillNode.requestFocus();
                                          }
                                        },
                                        onFocused: _scrollHomeToTop,
                                        onTap: () =>
                                            launchHeroTrailer(currentHero),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        )
                      else if (isLoadingCatalog)
                        const Row(
                          children: [
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: _tvAccent,
                              ),
                            ),
                            SizedBox(width: 12),
                            Text(
                              'Loading Cinemeta catalog...',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: FloxTypography.bodyTitleSize,
                              ),
                            ),
                          ],
                        )
                      else
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Unable to load Cinemeta catalog',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: FloxTypography.sectionHeaderSize,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (catalogError != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                catalogError!,
                                style: const TextStyle(
                                  color: Colors.white54,
                                  fontSize: FloxTypography.subtitleSize,
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            ElevatedButton.icon(
                              onPressed: loadCinemetaCatalogs,
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: const Text('Retry'),
                            ),
                          ],
                        ),
                      if (heroItems.length > 1) ...[
                        const SizedBox(height: 16),
                        ExcludeFocus(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: List.generate(heroItems.length, (i) {
                              final active =
                                  (heroIndex % heroItems.length) == i;
                              return GestureDetector(
                                onTap: () => setState(() => heroIndex = i),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 140),
                                  curve: Curves.easeOut,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  width: active ? 18 : 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(3),
                                    color: active ? _tvAccent : Colors.white24,
                                  ),
                                ),
                              );
                            }),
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
        ListenableBuilder(
          listenable: FloxHomeLayoutStore.instance,
          builder: (context, _) {
            final visibleRows = _visibleHomeRowIds();
            return SliverPadding(
              padding: const EdgeInsets.only(bottom: 48),
              sliver: SliverList.builder(
                itemCount: visibleRows.length,
                itemBuilder: (context, i) {
                  final rowId = visibleRows[i];
                  return KeyedSubtree(
                    key: _rowKeyFor(rowId),
                    child: _buildOrderedHomeRow(
                      rowId: rowId,
                      visualIndex: i,
                      prevRowId: i > 0 ? visibleRows[i - 1] : null,
                      nextRowId: i + 1 < visibleRows.length
                          ? visibleRows[i + 1]
                          : null,
                    ),
                  );
                },
              ),
            );
          },
        ),
      ],
    );
  }

  Future<void> _openReorderHomeRowsDialog() async {
    await showFloxDialogWithFocusRestore<void>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: FloxHomeLayoutStore.instance,
        builder: (context, _) {
          final rows = FloxHomeLayoutStore.instance.homeRowOrder;
          return Dialog(
            backgroundColor: const Color(0xFF0E131F),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: _tvAccent.withValues(alpha: 0.6)),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520, maxHeight: 540),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(
                          Icons.swap_vert_rounded,
                          color: _tvAccent,
                          size: 20,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Reorder Home Screen Rows',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.sectionHeaderSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Move Indian OTT, Rest of the World OTT, Live TV, or Movies/Series into your preferred order. Syncs automatically to Cloud Vault.',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.65),
                        fontSize: FloxTypography.subtitleSize,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: ListView.separated(
                        itemCount: rows.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final rowId = rows[idx];
                          final label = FloxHomeLayoutStore.labelForRow(rowId);
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF141824),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.white12),
                            ),
                            child: Row(
                              children: [
                                Text(
                                  '${idx + 1}.',
                                  style: const TextStyle(
                                    color: _tvAccent,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    label,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: FloxTypography.bodyTitleSize,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                FloxTvFocusable(
                                  autofocus: idx == 0,
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: idx > 0
                                      ? () => FloxHomeLayoutStore.instance
                                          .moveHomeRow(rowId, -1)
                                      : null,
                                  builder: (_, focused) => Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: focused
                                          ? _tvAccent
                                          : const Color(0xFF1E293B),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Icon(
                                      Icons.arrow_upward_rounded,
                                      size: 16,
                                      color: focused
                                          ? const Color(0xFF0A111F)
                                          : (idx > 0
                                              ? Colors.white
                                              : Colors.white24),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                FloxTvFocusable(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: idx < rows.length - 1
                                      ? () => FloxHomeLayoutStore.instance
                                          .moveHomeRow(rowId, 1)
                                      : null,
                                  builder: (_, focused) => Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: focused
                                          ? _tvAccent
                                          : const Color(0xFF1E293B),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Icon(
                                      Icons.arrow_downward_rounded,
                                      size: 16,
                                      color: focused
                                          ? const Color(0xFF0A111F)
                                          : (idx < rows.length - 1
                                              ? Colors.white
                                              : Colors.white24),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        FloxTvFocusable(
                          borderRadius: BorderRadius.circular(9),
                          onTap: () =>
                              FloxHomeLayoutStore.instance.resetToDefaults(),
                          builder: (_, focused) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: focused
                                  ? const Color(0xFF1E293B)
                                  : Colors.white.withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(
                                color: focused ? _tvAccent : Colors.white24,
                              ),
                            ),
                            child: const Text(
                              'Reset Order',
                              style: TextStyle(
                                color: Colors.white70,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        FloxTvFocusable(
                          borderRadius: BorderRadius.circular(9),
                          onTap: () => Navigator.pop(ctx),
                          builder: (_, focused) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: focused
                                  ? const Color(0xFF34D399)
                                  : _tvAccent,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: const Text(
                              'Done',
                              style: TextStyle(
                                color: Color(0xFF0A111F),
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildOrderedHomeRow({
    required String rowId,
    required int visualIndex,
    String? prevRowId,
    String? nextRowId,
  }) {
    final isFirst = visualIndex == 0;
    final upCb = prevRowId != null
        ? () => _focusHomeRowById(prevRowId)
        : (isFirst ? _handleUpFromFirstRow : null);
    final downCb = nextRowId != null ? () => _focusHomeRowById(nextRowId) : null;

    switch (rowId) {
      case 'popular_movies':
        return buildMediaRow(
          'Popular Movies',
          popularMovies,
          rowId: rowId,
          visualIndex: visualIndex,
          isFirstRow: isFirst,
          prevRowId: prevRowId,
          nextRowId: nextRowId,
        );
      case 'popular_series':
        return buildMediaRow(
          'Popular Series',
          popularSeries,
          rowId: rowId,
          visualIndex: visualIndex,
          isFirstRow: isFirst,
          prevRowId: prevRowId,
          nextRowId: nextRowId,
        );
      case 'popular_soap':
        return buildMediaRow(
          'Popular Soap',
          popularSoap,
          rowId: rowId,
          visualIndex: visualIndex,
          isFirstRow: isFirst,
          prevRowId: prevRowId,
          nextRowId: nextRowId,
        );
      case 'popular_shows':
        return buildMediaRow(
          'Popular Shows',
          popularShows,
          rowId: rowId,
          visualIndex: visualIndex,
          isFirstRow: isFirst,
          prevRowId: prevRowId,
          nextRowId: nextRowId,
        );
      case 'new_movies':
        return buildMediaRow(
          'New Releases • Movies',
          newMovies,
          rowId: rowId,
          visualIndex: visualIndex,
          isFirstRow: isFirst,
          prevRowId: prevRowId,
          nextRowId: nextRowId,
        );
      case 'new_series':
        return buildMediaRow(
          'New Releases • Series',
          newSeries,
          rowId: rowId,
          visualIndex: visualIndex,
          isFirstRow: isFirst,
          prevRowId: prevRowId,
          nextRowId: nextRowId,
        );
      case 'fresh_global_movies':
        return buildMediaRow(
          'Fresh Global Movies',
          freshGlobalMovies,
          rowId: rowId,
          visualIndex: visualIndex,
          isFirstRow: isFirst,
          prevRowId: prevRowId,
          nextRowId: nextRowId,
        );
      case 'fresh_global_series':
        return buildMediaRow(
          'Fresh Global Series',
          freshGlobalSeries,
          rowId: rowId,
          visualIndex: visualIndex,
          isFirstRow: isFirst,
          prevRowId: prevRowId,
          nextRowId: nextRowId,
        );
      case 'coming_soon_movies':
        return buildMediaRow(
          'Coming Soon Movies',
          comingSoonMovies,
          rowId: rowId,
          visualIndex: visualIndex,
          isFirstRow: isFirst,
          prevRowId: prevRowId,
          nextRowId: nextRowId,
        );
      case 'coming_soon_series':
        return buildMediaRow(
          'Coming Soon Series',
          comingSoonSeries,
          rowId: rowId,
          visualIndex: visualIndex,
          isFirstRow: isFirst,
          prevRowId: prevRowId,
          nextRowId: nextRowId,
        );
      case 'live_tv':
        return _buildLiveTvHomeRow(
          rowId: rowId,
          visualIndex: visualIndex,
          isFirstRow: isFirst,
          prevRowId: prevRowId,
          nextRowId: nextRowId,
        );
      case 'genres':
        return _HomeBrowseByGenreRail(
          backdropsByGenre: _genreBackdrops,
          firstCardFocusNode: isFirst ? _firstCatalogCardNode : _genresFirstNode,
          onMoveLeftFromFirst: _openMenuDrawer,
          onMoveUp: upCb,
          onMoveDown: downCb,
          onItemFocused: (idx) {
            _activeHomeRowIndex = visualIndex;
            _activeHomeItemIndex = idx;
          },
          onHeaderReorderRequested: _openReorderHomeRowsDialog,
          onSelectGenre: _openDiscoverWithGenre,
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _buildLiveTvHomeRow({
    required String rowId,
    required int visualIndex,
    required bool isFirstRow,
    String? prevRowId,
    String? nextRowId,
  }) {
    if (_homeLiveChannels.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 44),
              child: GestureDetector(
                onLongPress: _openReorderHomeRowsDialog,
                child: Row(
                  children: [
                    const Icon(
                      Icons.live_tv_rounded,
                      color: Color(0xFFEF4444),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'Live TV Channels',
                      style: TextStyle(
                        fontSize: FloxTypography.sectionHeaderSize,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444).withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFFEF4444).withValues(alpha: 0.55),
                        ),
                      ),
                      child: const Text(
                        'LIVE',
                        style: TextStyle(
                          color: Color(0xFFFCA5A5),
                          fontSize: FloxTypography.badgeSize,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 152,
              child: ListView.separated(
                clipBehavior: Clip.none,
                padding:
                    const EdgeInsets.symmetric(horizontal: 44, vertical: 14),
                scrollDirection: Axis.horizontal,
                itemCount: _homeLiveChannels.length,
                separatorBuilder: (_, _) => const SizedBox(width: 16),
                itemBuilder: (context, index) {
                  final ch = _homeLiveChannels[index];
                  return _HomeLiveTvCard(
                    focusNode: _getRowCardNode(
                      rowId,
                      index,
                      isVeryFirstRow: isFirstRow,
                    ),
                    channel: ch,
                    onFocused: () {
                      _activeHomeRowIndex = visualIndex;
                      _activeHomeItemIndex = index;
                      _lastColByRow[rowId] = index;
                    },
                    onMoveLeftFromEdge: index == 0 ? _openMenuDrawer : null,
                    onMoveUp: prevRowId != null
                        ? () =>
                            _focusHomeRowById(prevRowId, preferredCol: index)
                        : (isFirstRow ? _handleUpFromFirstRow : null),
                    onMoveDown: nextRowId != null
                        ? () =>
                            _focusHomeRowById(nextRowId, preferredCol: index)
                        : null,
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => FloxPlayerScreen(
                            title: ch.name,
                            subtitle: ch.epgTitle.isNotEmpty
                                ? ch.epgTitle
                                : (ch.groupName.isNotEmpty
                                    ? 'Live TV • ${ch.groupName}'
                                    : 'Live TV'),
                            streamUrl: ch.streamUrl,
                            mediaId: ch.id,
                            mediaType: 'live',
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildMediaRow(
    String sectionTitle,
    List<_CinemetaItem> items, {
    required String rowId,
    required int visualIndex,
    bool isFirstRow = false,
    String? prevRowId,
    String? nextRowId,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 44),
              child: GestureDetector(
                onLongPress: _openReorderHomeRowsDialog,
                child: Text(
                  sectionTitle,
                  style: const TextStyle(
                    fontSize: FloxTypography.sectionHeaderSize,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 256,
              child: ListView.separated(
                clipBehavior: Clip.none,
                padding:
                    const EdgeInsets.symmetric(horizontal: 44, vertical: 16),
                scrollDirection: Axis.horizontal,
                itemCount: items.length,
                separatorBuilder: (ctx, idx) => const SizedBox(width: 16),
                itemBuilder: (context, index) {
                  final item = items[index];
                  return _HomePosterCard(
                    focusNode: _getRowCardNode(
                      rowId,
                      index,
                      isVeryFirstRow: isFirstRow,
                    ),
                    item: item,
                    resolveTrailerId: () => _resolveTrailerYoutubeId(item),
                    onFocused: () {
                      _activeHomeRowIndex = visualIndex;
                      _activeHomeItemIndex = index;
                      _lastColByRow[rowId] = index;
                    },
                    onMoveLeftFromEdge: index == 0 ? _openMenuDrawer : null,
                    onMoveUp: prevRowId != null
                        ? () =>
                            _focusHomeRowById(prevRowId, preferredCol: index)
                        : (isFirstRow ? _handleUpFromFirstRow : null),
                    onMoveDown: nextRowId != null
                        ? () =>
                            _focusHomeRowById(nextRowId, preferredCol: index)
                        : null,
                    onTap: () => openDetails(item),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildModulePlaceholder(_MenuEntry active) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(active.icon, size: 32, color: _tvAccent),
          const SizedBox(height: 12),
          Text(
            '${active.label} Hub',
            style: const TextStyle(
              fontSize: FloxTypography.screenTitleSize,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'D-pad ready',
            style: TextStyle(color: Colors.white54, fontSize: FloxTypography.bodyTitleSize),
          ),
        ],
      ),
    );
  }

  String _formattedClock() {
    final now = DateTime.now();
    final hour12 = now.hour % 12 == 0 ? 12 : now.hour % 12;
    final min = now.minute.toString().padLeft(2, '0');
    final period = now.hour >= 12 ? 'PM' : 'AM';
    return '$hour12:$min $period';
  }

  Widget _buildAddonsHubView() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(40, 18, 40, 16),
        child: FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: const FloxAddonsManagerPane(),
        ),
      ),
    );
  }

  Widget buildSidebarDrawer() {
    final profileName = _activeProfile?.name ?? 'Admin';
    final profileRole = switch (_activeProfile?.role ?? ProfileRole.admin) {
      ProfileRole.admin => 'Admin',
      ProfileRole.member => 'Member',
      ProfileRole.kid => 'Kid',
    };

    return Container(
      margin: const EdgeInsets.fromLTRB(18, 18, 0, 18),
      width: 268,
      decoration: BoxDecoration(
        color: const Color(0xF20D121D),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.14),
          width: 1.0,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Container(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header: Circular FLOX icon + FLOX title on left, live time on right
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    children: [
                      const FloxBrandLogo(
                        iconSize: 22,
                        fontSize: FloxTypography.sectionHeaderSize,
                        letterSpacing: 1.4,
                      ),
                      const SizedBox(width: 8),
                      ValueListenableBuilder<FloxAppVersionInfo>(
                        valueListenable:
                            FloxVersionService.instance.versionNotifier,
                        builder: (_, verInfo, _) => GestureDetector(
                          onTap: () =>
                              FloxVersionService.showChangelogModal(context),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF34D399)
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              verInfo.versionTag,
                              style: const TextStyle(
                                color: Color(0xFF34D399),
                                fontSize: FloxTypography.badgeSize,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        _formattedClock(),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.72),
                          fontSize: FloxTypography.subtitleSize,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: ListView.builder(
                    itemCount: menuEntries.length,
                    itemBuilder: (context, index) {
                      final entry = menuEntries[index];
                      final isSelected = selectedMenuIndex == index;
                      final isFocused =
                          !_isProfileRowFocused && _focusedDrawerIndex == index;
                      final node = _drawerItemNodes[index];

                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Focus(
                          focusNode: node,
                          onFocusChange: (hasFocus) {
                            if (hasFocus && mounted) {
                              setState(() {
                                _isProfileRowFocused = false;
                                _focusedDrawerIndex = index;
                              });
                            }
                          },
                          onKeyEvent: (fNode, event) {
                            if (event is! KeyDownEvent) {
                              return KeyEventResult.ignored;
                            }
                            if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                              if (index + 1 < menuEntries.length) {
                                final next = index + 1;
                                setState(() {
                                  _isProfileRowFocused = false;
                                  _focusedDrawerIndex = next;
                                });
                                _drawerItemNodes[next].requestFocus();
                              } else {
                                setState(() => _isProfileRowFocused = true);
                                _drawerProfileNode.requestFocus();
                              }
                              return KeyEventResult.handled;
                            }
                            if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                              final prev = (index - 1 + menuEntries.length) %
                                  menuEntries.length;
                              setState(() {
                                _isProfileRowFocused = false;
                                _focusedDrawerIndex = prev;
                              });
                              _drawerItemNodes[prev].requestFocus();
                              return KeyEventResult.handled;
                            }
                            if (isTvSelectKey(event.logicalKey)) {
                              _selectMenuIndex(index);
                              return KeyEventResult.handled;
                            }
                            if (event.logicalKey ==
                                LogicalKeyboardKey.arrowRight) {
                              _closeMenuDrawer();
                              return KeyEventResult.handled;
                            }
                            return KeyEventResult.ignored;
                          },
                          child: GestureDetector(
                            onTap: () => _selectMenuIndex(index),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 110),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: isFocused
                                    ? Colors.white
                                    : (isSelected
                                        ? Colors.white.withValues(alpha: 0.1)
                                        : Colors.transparent),
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    entry.icon,
                                    size: 18,
                                    color: isFocused
                                        ? const Color(0xFF090B10)
                                        : (isSelected
                                            ? Colors.white
                                            : Colors.white70),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      entry.label,
                                      style: TextStyle(
                                        color: isFocused
                                            ? const Color(0xFF090B10)
                                            : (isSelected
                                                ? Colors.white
                                                : Colors.white70),
                                        fontWeight: isFocused || isSelected
                                            ? FontWeight.w800
                                            : FontWeight.w600,
                                        fontSize: FloxTypography.bodyTitleSize,
                                      ),
                                    ),
                                  ),
                                  if (index == 3)
                                    ValueListenableBuilder<IptvHydratedCounts>(
                                      valueListenable:
                                          FloxIptvIngestionStore.countsNotifier,
                                      builder: (_, counts, _) {
                                        final count = counts.liveCount > 0
                                            ? counts.liveCount
                                            : FloxIptvIngestionStore
                                                .effectiveLiveCount;
                                        if (count <= 0) {
                                          return const SizedBox.shrink();
                                        }
                                        return Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isFocused
                                                ? const Color(0xFF090B10)
                                                    .withValues(alpha: 0.14)
                                                : _tvAccent.withValues(
                                                    alpha: 0.18,
                                                  ),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            '$count',
                                            style: TextStyle(
                                              color: isFocused
                                                  ? const Color(0xFF090B10)
                                                  : _tvAccent,
                                              fontSize: FloxTypography.badge,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  if (index == 8)
                                    ListenableBuilder(
                                      listenable: UpdateService.instance,
                                      builder: (_, _) {
                                        if (!UpdateService.instance.hasUpdate) {
                                          return const SizedBox.shrink();
                                        }
                                        return Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isFocused
                                                ? const Color(0xFF090B10)
                                                    .withValues(alpha: 0.14)
                                                : const Color(0xFF34D399)
                                                    .withValues(alpha: 0.22),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: Border.all(
                                              color: isFocused
                                                  ? const Color(0xFF090B10)
                                                      .withValues(alpha: 0.3)
                                                  : const Color(0xFF34D399),
                                            ),
                                          ),
                                          child: Text(
                                            'UPDATE',
                                            style: TextStyle(
                                              color: isFocused
                                                  ? const Color(0xFF090B10)
                                                  : const Color(0xFF34D399),
                                              fontSize: FloxTypography.badge,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Focus(
                  focusNode: _drawerProfileNode,
                  onFocusChange: (hasFocus) {
                    if (hasFocus && mounted) {
                      setState(() => _isProfileRowFocused = true);
                    }
                  },
                  onKeyEvent: (_, event) {
                    if (event is! KeyDownEvent) return KeyEventResult.ignored;
                    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                      final last = menuEntries.length - 1;
                      setState(() {
                        _isProfileRowFocused = false;
                        _focusedDrawerIndex = last;
                      });
                      _drawerItemNodes[last].requestFocus();
                      return KeyEventResult.handled;
                    }
                    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                      _closeMenuDrawer();
                      return KeyEventResult.handled;
                    }
                    if (isTvSelectKey(event.logicalKey)) {
                      _closeMenuDrawer();
                      Navigator.of(context).pushReplacement(
                        MaterialPageRoute(
                          builder: (_) => const ProfileSelectionScreen(),
                        ),
                      );
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: GestureDetector(
                    onTap: () {
                      _closeMenuDrawer();
                      Navigator.of(context).pushReplacement(
                        MaterialPageRoute(
                          builder: (_) => const ProfileSelectionScreen(),
                        ),
                      );
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 110),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: _isProfileRowFocused
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          color: _isProfileRowFocused
                              ? Colors.white
                              : Colors.white12,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: [
                                  Color(_activeProfile?.color1Value ?? 0xFFF43F5E),
                                  Color(_activeProfile?.color2Value ?? 0xFFFB7185),
                                ],
                              ),
                            ),
                            child: Icon(
                              kFloxAvatarPresets
                                  .firstWhere(
                                    (a) =>
                                        a.id == _activeProfile?.avatarId ||
                                        a.icon.codePoint ==
                                            _activeProfile?.iconCodePoint,
                                    orElse: () => kFloxAvatarPresets.first,
                                  )
                                  .icon,
                              size: 18,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  profileName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: _isProfileRowFocused
                                        ? const Color(0xFF090B10)
                                        : Colors.white,
                                    fontSize: FloxTypography.bodyTitleSize,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  profileRole,
                                  style: TextStyle(
                                    color: _isProfileRowFocused
                                        ? const Color(0xFF475569)
                                        : Colors.white54,
                                    fontSize: FloxTypography.subtitleSize,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: _isProfileRowFocused
                                ? const Color(0xFF090B10)
                                : Colors.white54,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
    );
  }
}

class _HeroActionPill extends StatefulWidget {
  final FocusNode focusNode;
  final bool autofocus;
  final IconData icon;
  final String label;
  final bool isPrimary;
  final VoidCallback onTap;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback? onMoveLeft;
  final VoidCallback? onMoveRight;
  final VoidCallback? onFocused;

  const _HeroActionPill({
    required this.focusNode,
    this.autofocus = false,
    required this.icon,
    required this.label,
    this.isPrimary = false,
    required this.onTap,
    this.onMoveUp,
    this.onMoveDown,
    this.onMoveLeft,
    this.onMoveRight,
    this.onFocused,
  });

  @override
  State<_HeroActionPill> createState() => _HeroActionPillState();
}

class _HeroActionPillState extends State<_HeroActionPill> {
  bool _focused = false;

  void _setFocused(bool value) {
    if (_focused == value) return;
    setState(() => _focused = value);
    if (value) widget.onFocused?.call();
  }

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF38BDF8);
    const bgDark = Color(0xFF090B10);
    final bgColor = widget.isPrimary
        ? (_focused ? accent : const Color(0xFFF43F5E))
        : (_focused
            ? const Color(0xFF162032)
            : const Color(0xFF141824).withValues(alpha: 0.85));
    final fgColor = widget.isPrimary
        ? (_focused ? bgDark : Colors.white)
        : (_focused ? accent : Colors.white);

    return MouseRegion(
      onEnter: (_) => _setFocused(true),
      onExit: (_) => _setFocused(false),
      child: Focus(
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        onFocusChange: _setFocused,
        onKeyEvent: (node, event) {
          if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
            return KeyEventResult.ignored;
          }
          final key = event.logicalKey;
          if (key == LogicalKeyboardKey.arrowUp && widget.onMoveUp != null) {
            widget.onMoveUp!();
            return KeyEventResult.handled;
          }
          if (key == LogicalKeyboardKey.arrowDown &&
              widget.onMoveDown != null) {
            widget.onMoveDown!();
            return KeyEventResult.handled;
          }
          if (key == LogicalKeyboardKey.arrowLeft && widget.onMoveLeft != null) {
            widget.onMoveLeft!();
            return KeyEventResult.handled;
          }
          if (key == LogicalKeyboardKey.arrowRight &&
              widget.onMoveRight != null) {
            widget.onMoveRight!();
            return KeyEventResult.handled;
          }
          if (event is KeyDownEvent && isTvSelectKey(key)) {
            widget.onTap();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _focused ? 1.07 : 1.0,
            duration: const Duration(milliseconds: 115),
            curve: Curves.easeOutCubic,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 100),
              curve: Curves.easeOut,
              padding: EdgeInsets.symmetric(
                horizontal: widget.isPrimary ? 15 : 13,
                vertical: 9.5,
              ),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: widget.isPrimary
                      ? (_focused ? Colors.white : Colors.transparent)
                      : (_focused ? accent : Colors.white24),
                  width: _focused ? 1.8 : 1.0,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    widget.icon,
                    color: !widget.isPrimary && !_focused && widget.label == 'Streams'
                        ? accent
                        : (!widget.isPrimary && !_focused && widget.label == 'Trailer'
                            ? Colors.white70
                            : fgColor),
                    size: widget.isPrimary ? 16 : 15,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    widget.label,
                    style: TextStyle(
                      color: fgColor,
                      fontWeight: FontWeight.w700,
                      fontSize: FloxTypography.bodyTitleSize,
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

class _HomePosterCard extends StatefulWidget {
  final FocusNode? focusNode;
  final _CinemetaItem item;
  final Future<String?> Function() resolveTrailerId;
  final VoidCallback? onFocused;
  final VoidCallback? onMoveLeftFromEdge;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback onTap;

  const _HomePosterCard({
    this.focusNode,
    required this.item,
    required this.resolveTrailerId,
    this.onFocused,
    this.onMoveLeftFromEdge,
    this.onMoveUp,
    this.onMoveDown,
    required this.onTap,
  });

  @override
  State<_HomePosterCard> createState() => _HomePosterCardState();
}

class _HomePosterCardState extends State<_HomePosterCard> {
  static const List<String> _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  String _comingSoonBadgeLabel(String ymd) {
    final dt = DateTime.tryParse(ymd);
    if (dt == null) return ymd;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(dt.year, dt.month, dt.day);
    final days = target.difference(today).inDays;
    if (days <= 1) return 'Tomorrow';
    if (days <= 14) return 'In ${days}d';
    return '${_months[(dt.month - 1).clamp(0, 11)]} ${dt.day}';
  }

  String _formatComingSoonDate(String ymd) {
    final dt = DateTime.tryParse(ymd);
    if (dt == null) return ymd;
    return '${_months[(dt.month - 1).clamp(0, 11)]} ${dt.day}, ${dt.year}';
  }

  bool isFocused = false;
  bool _trailerExpanded = false;
  bool _muted = true;
  VideoPlayerController? _videoController;
  Timer? _hoverTimer;
  Timer? _longPressTimer;
  bool _longPressTriggered = false;

  void _disposeTrailerController() {
    final c = _videoController;
    _videoController = null;
    if (c != null) {
      unawaited(c.dispose());
    }
  }

  void _openPosterActions() {
    unawaited(
      showFloxPosterActionModal(
        context: context,
        item: FloxWatchlistItem(
          tmdbId: widget.item.id,
          mediaType: widget.item.mediaType,
          title: widget.item.title,
          posterPath: widget.item.posterUrl.isNotEmpty
              ? widget.item.posterUrl
              : widget.item.backdropUrl,
          releaseYear: widget.item.year,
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

  void _setActiveState(bool active) {
    if (isFocused == active) return;
    _hoverTimer?.cancel();
    if (!active) {
      _disposeTrailerController();
    }
    setState(() {
      isFocused = active;
      if (!active) {
        _trailerExpanded = false;
      }
    });

    if (active) {
      widget.onFocused?.call();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !isFocused) return;
        Scrollable.ensureVisible(
          context,
          alignment: 0.45,
          duration: const Duration(milliseconds: 60),
          curve: Curves.easeOut,
        );
      });
      _hoverTimer = Timer(const Duration(milliseconds: 1400), () async {
        if (!mounted || !isFocused) return;
        setState(() {
          _trailerExpanded = true;
        });

        if (kIsWeb) return;
        final ytId = await widget.resolveTrailerId().timeout(
              const Duration(milliseconds: 700),
              onTimeout: () => null,
            );
        if (!mounted || !isFocused || ytId == null || ytId.isEmpty) return;

        final streamUrl = await FloxTrailerService.instance
            .resolveDirectStreamUrl(
              ytId,
              timeout: const Duration(milliseconds: 1400),
            );
        if (!mounted || !isFocused || streamUrl == null || streamUrl.isEmpty) {
          return;
        }
        try {
          final vc = VideoPlayerController.networkUrl(
            Uri.parse(streamUrl),
            httpHeaders: const {
              'User-Agent':
                  'Mozilla/5.0 (Linux; Android 11; AFTMM) AppleWebKit/537.36 Chrome/120 Mobile Safari/537.36',
            },
          );
          await vc.initialize().timeout(const Duration(milliseconds: 1200));
          if (!mounted || !isFocused) {
            unawaited(vc.dispose());
            return;
          }
          await vc.setLooping(true);
          await vc.setVolume(_muted ? 0.0 : 1.0);
          await vc.play();
          if (!mounted || !isFocused) {
            unawaited(vc.dispose());
            return;
          }
          setState(() {
            _videoController = vc;
          });
        } catch (_) {}
      });
    }
  }

  @override
  void dispose() {
    _hoverTimer?.cancel();
    _longPressTimer?.cancel();
    _disposeTrailerController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF38BDF8);
    const mint = Color(0xFF34D399);
    final active = isFocused;
    final cardWidth = _trailerExpanded ? 396.0 : 148.0;
    final normPoster = FloxPosterArtwork.normalizeImageUrl(
      widget.item.posterUrl,
    );
    final normBackdrop = FloxPosterArtwork.normalizeImageUrl(
      widget.item.backdropUrl,
      isBackdrop: true,
    );
    final primaryImageUrl = _trailerExpanded && normBackdrop.isNotEmpty
        ? normBackdrop
        : (normPoster.isNotEmpty ? normPoster : normBackdrop);
    final genreLine = widget.item.displayGenres;

    return MouseRegion(
      onEnter: (_) {
        setWebPosterContextMenuSuppressed(true);
        _setActiveState(true);
      },
      onExit: (_) {
        setWebPosterContextMenuSuppressed(false);
        _setActiveState(false);
      },
      child: Focus(
        focusNode: widget.focusNode,
        descendantsAreFocusable: false,
        onFocusChange: (hasFocus) {
          if (!hasFocus) {
            _longPressTimer?.cancel();
            _longPressTriggered = false;
          }
          _setActiveState(hasFocus);
        },
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent || event is KeyRepeatEvent) {
            if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
                widget.onMoveLeftFromEdge != null) {
              widget.onMoveLeftFromEdge!();
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
                widget.onMoveUp != null) {
              widget.onMoveUp!();
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
                widget.onMoveDown != null) {
              widget.onMoveDown!();
              return KeyEventResult.handled;
            }
            if (event is KeyDownEvent && isPosterContextMenuKey(event)) {
              _openPosterActions();
              return KeyEventResult.handled;
            }
            if (event is KeyDownEvent && isTvSelectKey(event.logicalKey)) {
              _startLongPressTimer();
              return KeyEventResult.handled;
            }
          } else if (event is KeyUpEvent && isTvSelectKey(event.logicalKey)) {
            _cancelLongPressTimer(triggerTapIfShort: true);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          onTap: widget.onTap,
          onLongPress: _openPosterActions,
          onSecondaryTapDown: (_) => _openPosterActions(),
          child: RepaintBoundary(
            child: AnimatedScale(
              scale: active ? (_trailerExpanded ? 1.03 : 1.06) : 1.0,
              duration: const Duration(milliseconds: 80),
              curve: Curves.easeOut,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                width: cardWidth,
                padding: EdgeInsets.all(active ? 2.2 : 1.0),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  gradient: active
                      ? const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [accent, mint, Color(0xFF818CF8)],
                        )
                      : null,
                  color: active ? null : Colors.white12,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(11),
                  child: Container(
                    color: const Color(0xFF141824),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        FloxPosterArtwork(
                          primaryUrl: primaryImageUrl,
                          fallbackBackdropUrl: normBackdrop,
                          imdbId: RegExp(r'^tt\d+$', caseSensitive: false)
                                  .hasMatch(widget.item.id.trim())
                              ? widget.item.id.trim()
                              : '',
                          title: widget.item.title,
                          badge: widget.item.mediaType == 'series'
                              ? 'Series'
                              : 'Movie',
                          year: widget.item.year,
                          cacheWidth: _trailerExpanded ? 500 : 342,
                          alignment: Alignment.topCenter,
                        ),
                      if (_trailerExpanded && _videoController != null)
                        Positioned.fill(
                          child: ValueListenableBuilder<VideoPlayerValue>(
                            valueListenable: _videoController!,
                            builder: (_, value, _) {
                              final ready = value.isInitialized &&
                                  !value.hasError &&
                                  value.size.width > 0 &&
                                  value.size.height > 0 &&
                                  (value.isPlaying ||
                                      value.position > Duration.zero);
                              if (value.hasError) {
                                return const SizedBox.shrink();
                              }
                              return AnimatedOpacity(
                                opacity: ready ? 1.0 : 0.0,
                                duration: const Duration(milliseconds: 220),
                                child: ready
                                    ? FittedBox(
                                        fit: BoxFit.cover,
                                        clipBehavior: Clip.hardEdge,
                                        child: SizedBox(
                                          width: value.size.width,
                                          height: value.size.height,
                                          child: VideoPlayer(_videoController!),
                                        ),
                                      )
                                    : const SizedBox.shrink(),
                              );
                            },
                          ),
                        ),
                      Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: active
                                ? const [0.0, 0.48, 1.0]
                                : const [0.0, 0.72, 1.0],
                            colors: [
                              active
                                  ? Colors.black.withValues(alpha: 0.30)
                                  : Colors.transparent,
                              Colors.transparent,
                              Colors.black.withValues(
                                alpha: active ? 0.94 : 0.72,
                              ),
                            ],
                          ),
                        ),
                      ),
                      Positioned(
                        top: 7,
                        right: 7,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_trailerExpanded && _videoController != null) ...[
                              GestureDetector(
                                onTap: () {
                                  setState(() => _muted = !_muted);
                                  unawaited(
                                    _videoController?.setVolume(
                                      _muted ? 0.0 : 1.0,
                                    ),
                                  );
                                },
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: const Color(0xCC090B10),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.white24,
                                    ),
                                  ),
                                  child: Icon(
                                    _muted
                                        ? Icons.volume_off_rounded
                                        : Icons.volume_up_rounded,
                                    color: Colors.white,
                                    size: 13,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                            ],
                            FloxPosterMaturityOverlay(
                              mediaId: widget.item.id,
                              isTv: widget.item.mediaType == 'series',
                              fallbackRating: widget.item.maturity,
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        top: 32,
                        right: 7,
                        child: FloxPosterOverflowButton(
                          onTap: _openPosterActions,
                        ),
                      ),
                      if (widget.item.isComingSoon &&
                          widget.item.releaseDate.isNotEmpty)
                        Positioned(
                          top: 7,
                          left: 7,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xE60F172A),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: accent.withValues(alpha: 0.7),
                              ),
                            ),
                            child: Text(
                              _comingSoonBadgeLabel(widget.item.releaseDate),
                              style: TextStyle(
                                color: accent,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        )
                      else if (active &&
                          widget.item.rating.isNotEmpty &&
                          widget.item.rating != '0.0')
                        Positioned(
                          top: 7,
                          left: 7,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xE6090B10),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: const Color(0xFFFBBF24)
                                    .withValues(alpha: 0.6),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.star_rounded,
                                  color: Color(0xFFFBBF24),
                                  size: 10,
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  widget.item.rating,
                                  style: const TextStyle(
                                    color: Color(0xFFFDE68A),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      Positioned(
                        left: 8,
                        right: 8,
                        bottom: 8,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.item.title,
                              maxLines: active ? 2 : 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: FloxTypography.subtitleSize,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                height: 1.2,
                              ),
                            ),
                            if (widget.item.isComingSoon &&
                                widget.item.releaseDate.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                'Releases ${_formatComingSoonDate(widget.item.releaseDate)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: accent.withValues(alpha: 0.92),
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ] else if (genreLine.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                genreLine,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: accent.withValues(alpha: 0.92),
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                            if (active) ...[
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  if (widget.item.year.isNotEmpty) ...[
                                    Text(
                                      widget.item.year,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(
                                        alpha: 0.14,
                                      ),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      widget.item.maturity,
                                      style: const TextStyle(
                                        color: Color(0xFFFDE68A),
                                        fontSize: 9,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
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
        ),
      ),
    );
  }
}

class _FloatingPillButton extends StatefulWidget {
  final FocusNode? focusNode;
  final IconData icon;
  final IconData? trailingIcon;
  final String tooltip;
  final bool alwaysShowLabel;
  final bool showUpdateBadge;
  final bool isHighlighted;
  final VoidCallback onTap;
  final VoidCallback? onMoveLeft;
  final VoidCallback? onMoveRight;
  final VoidCallback? onMoveDown;

  const _FloatingPillButton({
    this.focusNode,
    required this.icon,
    this.trailingIcon,
    required this.tooltip,
    this.alwaysShowLabel = false,
    this.showUpdateBadge = false,
    this.isHighlighted = false,
    required this.onTap,
    this.onMoveLeft,
    this.onMoveRight,
    this.onMoveDown,
  });

  @override
  State<_FloatingPillButton> createState() => _FloatingPillButtonState();
}

class _FloatingPillButtonState extends State<_FloatingPillButton> {
  bool isFocused = false;

  @override
  Widget build(BuildContext context) {
    final showLabel = isFocused || widget.alwaysShowLabel;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) {
          if (!isFocused) setState(() => isFocused = true);
        },
        onExit: (_) {
          final hasFocus = widget.focusNode?.hasFocus ?? false;
          if (isFocused != hasFocus) setState(() => isFocused = hasFocus);
        },
        child: Focus(
          focusNode: widget.focusNode,
          onFocusChange: (f) {
            if (isFocused != f) setState(() => isFocused = f);
          },
          onKeyEvent: (node, event) {
            if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
              return KeyEventResult.ignored;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
                widget.onMoveLeft != null) {
              widget.onMoveLeft!();
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowRight &&
                widget.onMoveRight != null) {
              widget.onMoveRight!();
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
                widget.onMoveDown != null) {
              widget.onMoveDown!();
              return KeyEventResult.handled;
            }
            if (event is KeyDownEvent && isTvSelectKey(event.logicalKey)) {
              widget.onTap();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: GestureDetector(
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 100),
              curve: Curves.easeOut,
              height: 36,
              clipBehavior: Clip.antiAlias,
              padding: EdgeInsets.symmetric(
                horizontal: showLabel ? 12 : 8,
              ),
              decoration: BoxDecoration(
                color: isFocused
                    ? kFloxTvFocusFill
                    : const Color(0xFF131824),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isFocused
                      ? kFloxTvAccent
                      : (widget.isHighlighted
                          ? kFloxTvAccent.withValues(alpha: 0.55)
                          : Colors.white24),
                  width: isFocused ? 2.0 : 1.0,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    widget.icon,
                    size: 15,
                    color: isFocused ? kFloxTvAccent : Colors.white70,
                  ),
                  if (showLabel) ...[
                    const SizedBox(width: 6),
                    Text(
                      widget.tooltip,
                      style: TextStyle(
                        color: isFocused ? Colors.white : Colors.white70,
                        fontSize: FloxTypography.badge,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                  if (widget.trailingIcon != null) ...[
                    const SizedBox(width: 3),
                    Icon(
                      widget.trailingIcon,
                      size: 15,
                      color: isFocused ? kFloxTvAccent : Colors.white54,
                    ),
                  ],
                  if (widget.showUpdateBadge) ...[
                    const SizedBox(width: 6),
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: Color(0xFF34D399),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WelcomeGreeting extends StatelessWidget {
  final String name;

  const _WelcomeGreeting({required this.name});

  @override
  Widget build(BuildContext context) {
    return ExcludeFocus(
      child: IgnorePointer(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFF38BDF8),
              ),
            ),
            const SizedBox(width: 7),
            Text(
              'Welcome, $name',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.88),
                fontSize: FloxTypography.bodyTitleSize,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeUpdateBanner extends StatelessWidget {
  final FocusNode primaryFocusNode;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;

  const _HomeUpdateBanner({
    required this.primaryFocusNode,
    required this.onMoveUp,
    required this.onMoveDown,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: UpdateService.instance,
      builder: (context, _) {
        final updater = UpdateService.instance;
        if (!updater.shouldShowBanner) {
          return const SizedBox.shrink();
        }
        final currentTag = updater.currentVersion.versionTag;
        final targetTag = updater.latestVersionTag;
        final isDownloading = updater.isDownloading;
        final progress = updater.downloadProgress;
        final statusText = updater.statusMessage;

        return FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
            decoration: BoxDecoration(
              color: const Color(0xF5101929),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: const Color(0xFF34D399).withValues(alpha: 0.78),
                width: 1.6,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF38BDF8).withValues(alpha: 0.18),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF34D399).withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color:
                              const Color(0xFF34D399).withValues(alpha: 0.55),
                        ),
                      ),
                      child: const Icon(
                        Icons.system_update_rounded,
                        color: Color(0xFF34D399),
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Text(
                                'Update Available',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: FloxTypography.bodyTitleSize,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF38BDF8)
                                      .withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: const Color(0xFF38BDF8)
                                        .withValues(alpha: 0.6),
                                  ),
                                ),
                                child: Text(
                                  '$currentTag → $targetTag',
                                  style: const TextStyle(
                                    color: Color(0xFF34D399),
                                    fontSize: FloxTypography.badgeSize,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            isDownloading && statusText.isNotEmpty
                                ? statusText
                                : updater.changelogSummary,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.82),
                              fontSize: FloxTypography.subtitleSize,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FocusTraversalOrder(
                          order: const NumericFocusOrder(1),
                          child: _BannerActionPill(
                            focusNode: primaryFocusNode,
                            icon: kIsWeb
                                ? Icons.refresh_rounded
                                : Icons.download_for_offline_rounded,
                            label: isDownloading
                                ? (kIsWeb
                                    ? 'Reloading...'
                                    : (progress != null
                                        ? 'Downloading ${(progress * 100).round()}%'
                                        : 'Downloading...'))
                                : (kIsWeb
                                    ? 'Reload New Version'
                                    : 'Download & Install'),
                            isPrimary: true,
                            enabled: !isDownloading,
                            onTap: () async {
                              if (kIsWeb) {
                                await updater.reloadWebNewVersion();
                              } else {
                                final res =
                                    await updater.installAvailableUpdate();
                                if (!res.launched && context.mounted) {
                                  ScaffoldMessenger.of(context)
                                    ..hideCurrentSnackBar()
                                    ..showSnackBar(
                                      SnackBar(
                                        behavior: SnackBarBehavior.floating,
                                        backgroundColor:
                                            const Color(0xFF1E293B),
                                        duration: const Duration(seconds: 5),
                                        content: Text(
                                          res.message,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    );
                                }
                              }
                            },
                            onMoveUp: onMoveUp,
                            onMoveDown: onMoveDown,
                            onBack: () {
                              updater.dismissBanner();
                              onMoveDown();
                            },
                          ),
                        ),
                        if (kIsWeb && updater.latestApkUrl.isNotEmpty)
                          FocusTraversalOrder(
                            order: const NumericFocusOrder(2),
                            child: _BannerActionPill(
                              icon: Icons.android_rounded,
                              label: 'Download Android / Fire TV APK',
                              isPrimary: false,
                              enabled: true,
                              onTap: () =>
                                  unawaited(updater.openAndroidApkDownload()),
                              onMoveUp: onMoveUp,
                              onMoveDown: onMoveDown,
                              onBack: () {
                                updater.dismissBanner();
                                onMoveDown();
                              },
                            ),
                          ),
                        FocusTraversalOrder(
                          order: const NumericFocusOrder(3),
                          child: _BannerActionPill(
                            icon: Icons.close_rounded,
                            label: 'Later',
                            isPrimary: false,
                            enabled: true,
                            onTap: () {
                              updater.dismissBanner();
                              onMoveDown();
                            },
                            onMoveUp: onMoveUp,
                            onMoveDown: onMoveDown,
                            onBack: () {
                              updater.dismissBanner();
                              onMoveDown();
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                if (isDownloading) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 6,
                      backgroundColor: Colors.white12,
                      color: const Color(0xFF34D399),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _BannerActionPill extends StatelessWidget {
  final FocusNode? focusNode;
  final IconData icon;
  final String label;
  final bool isPrimary;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final VoidCallback? onBack;

  const _BannerActionPill({
    this.focusNode,
    required this.icon,
    required this.label,
    required this.isPrimary,
    required this.enabled,
    required this.onTap,
    required this.onMoveUp,
    required this.onMoveDown,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: focusNode,
      borderRadius: BorderRadius.circular(10),
      onTap: enabled ? onTap : null,
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (isTvBackKey(event.logicalKey) && onBack != null) {
          onBack!();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          onMoveUp();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          onMoveDown();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      builder: (_, focused) {
        final bg = isPrimary
            ? (focused
                ? const Color(0xFF34D399)
                : const Color(0xFF34D399).withValues(alpha: 0.88))
            : (focused ? const Color(0xFF1E293B) : const Color(0xEB141923));
        final fg = isPrimary
            ? const Color(0xFF09101A)
            : (focused ? const Color(0xFF38BDF8) : Colors.white);
        return AnimatedScale(
          scale: focused ? 1.04 : 1.0,
          duration: const Duration(milliseconds: 110),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: focused
                    ? Colors.white
                    : (isPrimary ? const Color(0xFF34D399) : Colors.white24),
                width: focused ? 2.2 : 1.2,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: fg),
                const SizedBox(width: 7),
                Text(
                  label,
                  style: TextStyle(
                    color: fg,
                    fontSize: FloxTypography.subtitleSize,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _HomeLiveTvCard extends StatefulWidget {
  final _HomeLiveChannelItem channel;
  final FocusNode? focusNode;
  final VoidCallback onTap;
  final VoidCallback? onFocused;
  final VoidCallback? onMoveLeftFromEdge;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  const _HomeLiveTvCard({
    required this.channel,
    required this.onTap,
    this.focusNode,
    this.onFocused,
    this.onMoveLeftFromEdge,
    this.onMoveUp,
    this.onMoveDown,
  });

  @override
  State<_HomeLiveTvCard> createState() => _HomeLiveTvCardState();
}

class _HomeLiveTvCardState extends State<_HomeLiveTvCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: FloxTvFocusable(
        focusNode: widget.focusNode,
        borderRadius: BorderRadius.circular(14),
        onTap: widget.onTap,
        onFocusChange: (focused) {
          if (focused) {
            widget.onFocused?.call();
          }
        },
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
              widget.onMoveLeftFromEdge != null) {
            widget.onMoveLeftFromEdge!();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
              widget.onMoveUp != null) {
            widget.onMoveUp!();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
              widget.onMoveDown != null) {
            widget.onMoveDown!();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        builder: (_, focused) {
          final active = focused || _hovered;
          return AnimatedScale(
            scale: active ? 1.08 : 1.0,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 216,
              height: 122,
              padding: EdgeInsets.all(active ? 2.5 : 1.0),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                gradient: active
                    ? const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color(0xFF00E5FF),
                          Color(0xFF38BDF8),
                          Color(0xFFEF4444),
                        ],
                      )
                    : null,
                border: active
                    ? null
                    : Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                boxShadow: active
                    ? [
                        BoxShadow(
                          color:
                              const Color(0xFF00E5FF).withValues(alpha: 0.42),
                          blurRadius: 20,
                          spreadRadius: 1,
                        ),
                      ]
                    : const [
                        BoxShadow(
                          color: Color(0x55000000),
                          blurRadius: 8,
                          offset: Offset(0, 4),
                        ),
                      ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF151E30), Color(0xFF0B0F1A)],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 96,
                                height: 48,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.06),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: Colors.white12),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: widget.channel.logoUrl.isNotEmpty
                                    ? _HomeChannelLogoImage(
                                        url: widget.channel.logoUrl,
                                      )
                                    : const Icon(
                                        Icons.live_tv_rounded,
                                        size: 22,
                                        color: Color(0xFF38BDF8),
                                      ),
                              ),
                              const Spacer(),
                              AnimatedOpacity(
                                opacity: active ? 1.0 : 0.72,
                                duration: const Duration(milliseconds: 140),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFDC2626),
                                    borderRadius: BorderRadius.circular(6),
                                    boxShadow: active
                                        ? [
                                            BoxShadow(
                                              color: const Color(0xFFEF4444)
                                                  .withValues(alpha: 0.65),
                                              blurRadius: 10,
                                            ),
                                          ]
                                        : null,
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.circle,
                                        size: 6,
                                        color: Colors.white,
                                      ),
                                      SizedBox(width: 4),
                                      Text(
                                        'LIVE',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 0.6,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const Spacer(),
                          Text(
                            widget.channel.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.bodyTitleSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.channel.epgTitle.isNotEmpty
                                ? widget.channel.epgTitle
                                : (widget.channel.groupName.isNotEmpty
                                    ? widget.channel.groupName
                                    : 'Live Channel'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: active
                                  ? const Color(0xFF7DD3FC)
                                  : Colors.white60,
                              fontSize: FloxTypography.badgeSize,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _HomeChannelLogoImage extends StatefulWidget {
  final String url;
  const _HomeChannelLogoImage({required this.url});

  @override
  State<_HomeChannelLogoImage> createState() => _HomeChannelLogoImageState();
}

class _HomeChannelLogoImageState extends State<_HomeChannelLogoImage> {
  bool _useCorsProxy = false;
  bool _failed = false;

  @override
  void didUpdateWidget(covariant _HomeChannelLogoImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _useCorsProxy = false;
      _failed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final trimmed = widget.url.trim();
    if (_failed || trimmed.isEmpty) {
      return const Icon(
        Icons.live_tv_rounded,
        size: 22,
        color: Color(0xFF38BDF8),
      );
    }
    final resolvedUrl = (_useCorsProxy && kIsWeb)
        ? 'https://wsrv.nl/?url=${Uri.encodeComponent(trimmed)}'
        : trimmed;
    return Image.network(
      resolvedUrl,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
      errorBuilder: (_, _, _) {
        if (kIsWeb && !_useCorsProxy) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _useCorsProxy = true);
          });
          return const SizedBox.shrink();
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _failed = true);
        });
        return const Icon(
          Icons.live_tv_rounded,
          size: 22,
          color: Color(0xFF38BDF8),
        );
      },
    );
  }
}

class _HomeGenreCardSpec {
  final String id;
  final String label;
  final int tmdbMovieGenreId;
  final IconData icon;
  final Color accentColor;

  const _HomeGenreCardSpec({
    required this.id,
    required this.label,
    required this.tmdbMovieGenreId,
    required this.icon,
    required this.accentColor,
  });
}

const List<_HomeGenreCardSpec> _kHomeBrowseGenres = [
  _HomeGenreCardSpec(
    id: 'action',
    label: 'Action',
    tmdbMovieGenreId: 28,
    icon: Icons.local_fire_department_rounded,
    accentColor: Color(0xFFF43F5E),
  ),
  _HomeGenreCardSpec(
    id: 'adult',
    label: 'Adult (18+)',
    tmdbMovieGenreId: 0,
    icon: Icons.explicit_rounded,
    accentColor: Color(0xFFEF4444),
  ),
  _HomeGenreCardSpec(
    id: 'adventure',
    label: 'Adventure',
    tmdbMovieGenreId: 12,
    icon: Icons.explore_rounded,
    accentColor: Color(0xFF06B6D4),
  ),
  _HomeGenreCardSpec(
    id: 'animation',
    label: 'Animation',
    tmdbMovieGenreId: 16,
    icon: Icons.auto_awesome_rounded,
    accentColor: Color(0xFF34D399),
  ),
  _HomeGenreCardSpec(
    id: 'comedy',
    label: 'Comedy',
    tmdbMovieGenreId: 35,
    icon: Icons.sentiment_very_satisfied_rounded,
    accentColor: Color(0xFFFBBF24),
  ),
  _HomeGenreCardSpec(
    id: 'crime',
    label: 'Crime',
    tmdbMovieGenreId: 80,
    icon: Icons.policy_rounded,
    accentColor: Color(0xFFF97316),
  ),
  _HomeGenreCardSpec(
    id: 'documentary',
    label: 'Documentary',
    tmdbMovieGenreId: 99,
    icon: Icons.public_rounded,
    accentColor: Color(0xFF60A5FA),
  ),
  _HomeGenreCardSpec(
    id: 'drama',
    label: 'Drama',
    tmdbMovieGenreId: 18,
    icon: Icons.theater_comedy_rounded,
    accentColor: Color(0xFFA855F7),
  ),
  _HomeGenreCardSpec(
    id: 'erotic',
    label: 'Erotic',
    tmdbMovieGenreId: 10749,
    icon: Icons.whatshot_rounded,
    accentColor: Color(0xFFE11D48),
  ),
  _HomeGenreCardSpec(
    id: 'family',
    label: 'Family',
    tmdbMovieGenreId: 10751,
    icon: Icons.family_restroom_rounded,
    accentColor: Color(0xFF22D3EE),
  ),
  _HomeGenreCardSpec(
    id: 'fantasy',
    label: 'Fantasy',
    tmdbMovieGenreId: 14,
    icon: Icons.auto_fix_high_rounded,
    accentColor: Color(0xFFC084FC),
  ),
  _HomeGenreCardSpec(
    id: 'history',
    label: 'History',
    tmdbMovieGenreId: 36,
    icon: Icons.history_edu_rounded,
    accentColor: Color(0xFFD4A373),
  ),
  _HomeGenreCardSpec(
    id: 'horror',
    label: 'Horror',
    tmdbMovieGenreId: 27,
    icon: Icons.dark_mode_rounded,
    accentColor: Color(0xFFDC2626),
  ),
  _HomeGenreCardSpec(
    id: 'kids',
    label: 'Kids',
    tmdbMovieGenreId: 10751,
    icon: Icons.child_care_rounded,
    accentColor: Color(0xFF4ADE80),
  ),
  _HomeGenreCardSpec(
    id: 'music',
    label: 'Music',
    tmdbMovieGenreId: 10402,
    icon: Icons.music_note_rounded,
    accentColor: Color(0xFFEC4899),
  ),
  _HomeGenreCardSpec(
    id: 'mystery',
    label: 'Mystery',
    tmdbMovieGenreId: 9648,
    icon: Icons.search_rounded,
    accentColor: Color(0xFF818CF8),
  ),
  _HomeGenreCardSpec(
    id: 'reality',
    label: 'Reality',
    tmdbMovieGenreId: 10764,
    icon: Icons.live_tv_rounded,
    accentColor: Color(0xFFFB923C),
  ),
  _HomeGenreCardSpec(
    id: 'romance',
    label: 'Romance',
    tmdbMovieGenreId: 10749,
    icon: Icons.favorite_rounded,
    accentColor: Color(0xFFFB7185),
  ),
  _HomeGenreCardSpec(
    id: 'scifi',
    label: 'Sci-Fi',
    tmdbMovieGenreId: 878,
    icon: Icons.rocket_launch_rounded,
    accentColor: Color(0xFF38BDF8),
  ),
  _HomeGenreCardSpec(
    id: 'thriller',
    label: 'Thriller',
    tmdbMovieGenreId: 53,
    icon: Icons.bolt_rounded,
    accentColor: Color(0xFFEF4444),
  ),
  _HomeGenreCardSpec(
    id: 'war',
    label: 'War',
    tmdbMovieGenreId: 10752,
    icon: Icons.shield_rounded,
    accentColor: Color(0xFF94A3B8),
  ),
  _HomeGenreCardSpec(
    id: 'western',
    label: 'Western',
    tmdbMovieGenreId: 37,
    icon: Icons.landscape_rounded,
    accentColor: Color(0xFFD97706),
  ),
];

class _HomeBrowseByGenreRail extends StatefulWidget {
  final Map<String, String> backdropsByGenre;
  final FocusNode? firstCardFocusNode;
  final VoidCallback? onMoveLeftFromFirst;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final ValueChanged<int>? onItemFocused;
  final VoidCallback? onHeaderReorderRequested;
  final ValueChanged<String> onSelectGenre;

  const _HomeBrowseByGenreRail({
    required this.backdropsByGenre,
    this.firstCardFocusNode,
    this.onMoveLeftFromFirst,
    this.onMoveUp,
    this.onMoveDown,
    this.onItemFocused,
    this.onHeaderReorderRequested,
    required this.onSelectGenre,
  });

  @override
  State<_HomeBrowseByGenreRail> createState() => _HomeBrowseByGenreRailState();
}

class _HomeBrowseByGenreRailState extends State<_HomeBrowseByGenreRail> {
  static const Color _cyanFocus = Color(0xFF00E5FF);
  String? _movingGenreId;
  final Map<String, FocusNode> _tileNodes = {};

  @override
  void dispose() {
    for (final n in _tileNodes.values) {
      if (n != widget.firstCardFocusNode) n.dispose();
    }
    _tileNodes.clear();
    super.dispose();
  }

  List<_HomeGenreCardSpec> _orderedGenres() {
    final isKid = ParentalControlService.instance.isKidProfile;
    final base = _kHomeBrowseGenres.where((g) {
      if (isKid && ParentalControlService.instance.isAdultLabel(g.label)) {
        return false;
      }
      return !ParentalControlService.instance.isProfileBlockedGenre(g.label);
    }).toList(growable: false);
    final savedIds = FloxHomeLayoutStore.instance.genreOrder;
    if (savedIds.isEmpty) return base;
    final byId = {for (final g in base) g.id: g};
    final out = <_HomeGenreCardSpec>[];
    for (final id in savedIds) {
      final g = byId.remove(id);
      if (g != null) out.add(g);
    }
    out.addAll(byId.values);
    return out;
  }

  Future<void> _swapMoving(int delta) async {
    final movingId = _movingGenreId;
    if (movingId == null) return;
    final list = List<_HomeGenreCardSpec>.from(_orderedGenres());
    final idx = list.indexWhere((g) => g.id == movingId);
    if (idx < 0) return;
    final nextIdx = (idx + delta).clamp(0, list.length - 1);
    if (nextIdx == idx) return;
    final item = list.removeAt(idx);
    list.insert(nextIdx, item);
    await FloxHomeLayoutStore.instance.setGenreOrder(
      list.map((g) => g.id).toList(),
    );
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final node = _tileNodes[movingId];
      if (mounted &&
          node != null &&
          node.context != null &&
          node.canRequestFocus) {
        node.requestFocus();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        FloxHomeLayoutStore.instance,
        ParentalControlService.instance.isAdultUnlockedNotifier,
        FloxProfileStorage.activeProfileNotifier,
      ]),
      builder: (context, _) {
        final genres = _orderedGenres();
        final isMovingAny = _movingGenreId != null;

        return Padding(
          padding: const EdgeInsets.only(top: 18),
          child: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 44),
                  child: Row(
                    children: [
                      GestureDetector(
                        onLongPress: widget.onHeaderReorderRequested,
                        child: const Text(
                          'Browse By Genre',
                          style: TextStyle(
                            fontSize: FloxTypography.sectionHeaderSize,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      if (isMovingAny) ...[
                        const SizedBox(width: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF59E0B)
                                .withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: const Color(0xFFF59E0B),
                            ),
                          ),
                          child: const Text(
                            '◄ MOVE MODE ► Press Left/Right to move • Select to place',
                            style: TextStyle(
                              color: Color(0xFFFDE68A),
                              fontSize: FloxTypography.badgeSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ] else ...[
                        const SizedBox(width: 10),
                        Text(
                          'Hold Select to reorder',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.36),
                            fontSize: FloxTypography.badgeSize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: 154,
                  child: ListView.separated(
                    clipBehavior: Clip.none,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 44,
                      vertical: 14,
                    ),
                    scrollDirection: Axis.horizontal,
                    itemCount: genres.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 14),
                    itemBuilder: (context, index) {
                      final genre = genres[index];
                      final backdropUrl =
                          widget.backdropsByGenre[genre.id] ?? '';
                      final isMovingThis = _movingGenreId == genre.id;
                      final node =
                          index == 0 && widget.firstCardFocusNode != null
                              ? widget.firstCardFocusNode!
                              : _tileNodes.putIfAbsent(
                                  genre.id,
                                  () => FocusNode(
                                    debugLabel: 'home_genre_${genre.id}',
                                  ),
                                );

                      return FloxTvFocusable(
                        focusNode: node,
                        borderRadius: BorderRadius.circular(14),
                        scaleOnFocus: isMovingThis ? 1.07 : 1.05,
                        onFocusChange: (f) {
                          if (f) widget.onItemFocused?.call(index);
                        },
                        onLongPress: () => setState(() {
                          _movingGenreId = isMovingThis ? null : genre.id;
                        }),
                        onKeyEvent: (_, event) {
                          if (event is! KeyDownEvent &&
                              event is! KeyRepeatEvent) {
                            return KeyEventResult.ignored;
                          }
                          if (isTvBackKey(event.logicalKey) && isMovingThis) {
                            setState(() => _movingGenreId = null);
                            return KeyEventResult.handled;
                          }
                          if (event.logicalKey ==
                              LogicalKeyboardKey.arrowLeft) {
                            if (isMovingThis) {
                              unawaited(_swapMoving(-1));
                              return KeyEventResult.handled;
                            }
                            if (index == 0 &&
                                widget.onMoveLeftFromFirst != null) {
                              widget.onMoveLeftFromFirst!();
                              return KeyEventResult.handled;
                            }
                          }
                          if (event.logicalKey ==
                                  LogicalKeyboardKey.arrowRight &&
                              isMovingThis) {
                            unawaited(_swapMoving(1));
                            return KeyEventResult.handled;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                            if (isMovingThis) return KeyEventResult.handled;
                            if (widget.onMoveUp != null) {
                              widget.onMoveUp!();
                              return KeyEventResult.handled;
                            }
                          }
                          if (event.logicalKey ==
                              LogicalKeyboardKey.arrowDown) {
                            if (isMovingThis) return KeyEventResult.handled;
                            if (widget.onMoveDown != null) {
                              widget.onMoveDown!();
                              return KeyEventResult.handled;
                            }
                          }
                          return KeyEventResult.ignored;
                        },
                        onTap: () async {
                          if (isMovingThis) {
                            setState(() => _movingGenreId = null);
                            return;
                          }
                          if (FloxRatingsFilterChip.isGenreNameLocked(
                            genre.label,
                          )) {
                            final ok =
                                await FloxRatingsFilterChip.ensureGenreUnlocked(
                              context,
                              genre.label,
                            );
                            if (!ok || !mounted) return;
                          }
                          widget.onSelectGenre(genre.id);
                        },
                        builder: (_, focused) {
                          final borderColor = isMovingThis
                              ? const Color(0xFFF59E0B)
                              : (focused
                                  ? _cyanFocus
                                  : const Color(0xFF262A36));
                          final fallbackTile = Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  genre.accentColor.withValues(alpha: 0.45),
                                  const Color(0xFF141824),
                                  const Color(0xFF090B10),
                                ],
                              ),
                            ),
                          );

                          return SizedBox(
                            width: 224,
                            child: AspectRatio(
                              aspectRatio: 16 / 9,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 120),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: borderColor,
                                    width: (focused || isMovingThis) ? 2.5 : 1.2,
                                  ),
                                  boxShadow: (focused || isMovingThis)
                                      ? [
                                          BoxShadow(
                                            color: (isMovingThis
                                                    ? const Color(0xFFF59E0B)
                                                    : _cyanFocus)
                                                .withValues(alpha: 0.48),
                                            blurRadius: 18,
                                            spreadRadius: 1.5,
                                          ),
                                        ]
                                      : null,
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      if (backdropUrl.isNotEmpty)
                                        FloxBannerArtwork(
                                          primaryUrl: backdropUrl.replaceFirst(
                                            '/t/p/w780/',
                                            '/t/p/w500/',
                                          ),
                                          fit: BoxFit.cover,
                                          cacheWidth: 500,
                                          emptyFallback: fallbackTile,
                                        )
                                      else
                                        fallbackTile,
                                      Container(
                                        decoration: const BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topCenter,
                                            end: Alignment.bottomCenter,
                                            stops: [0.50, 0.78, 1.0],
                                            colors: [
                                              Colors.transparent,
                                              Color(0x73090B10),
                                              Color(0xE0090B10),
                                            ],
                                          ),
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 12,
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Container(
                                                  padding:
                                                      const EdgeInsets.all(6),
                                                  decoration: BoxDecoration(
                                                    color:
                                                        const Color(0xB8090B10),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            8),
                                                    border: Border.all(
                                                      color: focused
                                                          ? _cyanFocus
                                                              .withValues(
                                                              alpha: 0.7,
                                                            )
                                                          : Colors.white
                                                              .withValues(
                                                              alpha: 0.16,
                                                            ),
                                                    ),
                                                  ),
                                                  child: Icon(
                                                    genre.icon,
                                                    size: 16,
                                                    color: focused
                                                        ? _cyanFocus
                                                        : Colors.white,
                                                  ),
                                                ),
                                                if (FloxRatingsFilterChip
                                                    .isGenreNameLocked(
                                                        genre.label)) ...[
                                                  const SizedBox(width: 6),
                                                  Container(
                                                    padding:
                                                        const EdgeInsets.all(4),
                                                    decoration: BoxDecoration(
                                                      color: const Color(
                                                          0xB8090B10),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              6),
                                                      border: Border.all(
                                                        color: const Color(
                                                                0xFFFBBF24)
                                                            .withValues(
                                                                alpha: 0.7),
                                                      ),
                                                    ),
                                                    child: const Icon(
                                                      Icons
                                                          .lock_outline_rounded,
                                                      size: 12,
                                                      color: Color(0xFFFBBF24),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                            Text(
                                              genre.label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 16,
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: 0.2,
                                                shadows: [
                                                  Shadow(
                                                    color: Color(0xDD000000),
                                                    blurRadius: 8,
                                                    offset: Offset(0, 1),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}