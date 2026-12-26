import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'addons_screen.dart';
import 'details_screen.dart';
import 'flox_typography.dart';
import 'iptv_ingestion.dart';
import 'iptv_service.dart';
import 'media_server_service.dart';
import 'playback_provider_service.dart';
import 'player_screen.dart';
import 'services/content_rating_service.dart';
import 'services/flox_nav_shell.dart';
import 'services/media_taxonomy.dart';
import 'services/parental_control_service.dart';
import 'services/watchlist_repository.dart';
import 'settings_screen.dart';
import 'tv_focus.dart';
import 'vod_screen.dart';
import 'widgets/flox_filter_box_dialog.dart';
import 'widgets/flox_poster_action_menu.dart';
import 'widgets/flox_quick_filter_chips.dart';
import 'widgets/flox_search_bar.dart';

enum FloxSearchBucket {
  all,
  movies,
  series,
  soap,
  shows,
  liveTv,
  iptvVod,
  addons,
}

class FloxFederatedSearchItem {
  final String id;
  final String imdbId;
  final String title;
  final String year;
  final String rating;
  final String meta;
  final String synopsis;
  final String posterUrl;
  final String backdropUrl;
  final String sourceBadge;
  final FloxSearchBucket bucket;
  final String mediaType; // 'movie' or 'series'
  final FloxVodItem? vodItem;
  final IptvChannelEntry? liveChannel;
  final FloxMediaServerItemRecord? mediaServerRecord;

  const FloxFederatedSearchItem({
    required this.id,
    this.imdbId = '',
    required this.title,
    this.year = '',
    this.rating = '',
    required this.meta,
    required this.synopsis,
    required this.posterUrl,
    required this.backdropUrl,
    required this.sourceBadge,
    required this.bucket,
    required this.mediaType,
    this.vodItem,
    this.liveChannel,
    this.mediaServerRecord,
  });

  String get dedupeKey {
    final cleanImdb = imdbId.trim().toLowerCase();
    if (cleanImdb.startsWith('tt')) return 'imdb:$cleanImdb';
    final normTitle =
        title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');
    final normYear = year.trim();
    return 'ty:$normTitle:$normYear';
  }
}

class _StremioSearchCatalog {
  final String addonName;
  final String manifestUrl;
  final String type; // 'movie' or 'series'
  final String id;

  const _StremioSearchCatalog({
    required this.addonName,
    required this.manifestUrl,
    required this.type,
    required this.id,
  });
}

class FloxSearchScreen extends StatefulWidget {
  final String? initialProviderName;
  final List<int>? initialProviderIds;
  final String? initialProviderRegion;

  const FloxSearchScreen({
    super.key,
    this.initialProviderName,
    this.initialProviderIds,
    this.initialProviderRegion,
  });

  @override
  State<FloxSearchScreen> createState() => _FloxSearchScreenState();
}

class _FloxSearchScreenState extends State<FloxSearchScreen>
    with RouteAware {
  static const Color _bg = Color(0xFF090B10);
  static const Color _accentCyan = Color(0xFF00E5FF);
  static const String _recentPrefsKey = 'flox_recent_searches_v1';

  static const List<String> _abcKeys = [
    'A', 'B', 'C', 'D', 'E', 'F',
    'G', 'H', 'I', 'J', 'K', 'L',
    'M', 'N', 'O', 'P', 'Q', 'R',
    'S', 'T', 'U', 'V', 'W', 'X',
    'Y', 'Z', '0', '1', '2', '3',
    '4', '5', '6', '7', '8', '9',
  ];

  static const List<String> _numSymKeys = [
    '1', '2', '3', '4', '5', '6',
    '7', '8', '9', '0', '-', ':',
    '&', '\'', '.', '!', '?', '/',
    'A', 'B', 'C', 'D', 'E', 'F',
    'G', 'H', 'I', 'J', 'K', 'L',
    'M', 'N', 'O', 'P', 'Q', 'R',
  ];

  static const List<String> _trendingSearches = [
    'Dune',
    'Spider-Man',
    'Avengers',
    'Stranger Things',
    'Interstellar',
    'Breaking Bad',
    'Oppenheimer',
    'Inception',
    'RRR',
    'Squid Game',
  ];

  static const List<({FloxSearchBucket bucket, String label})> _sourceTabs = [
    (bucket: FloxSearchBucket.all, label: 'All'),
    (bucket: FloxSearchBucket.movies, label: 'Movies'),
    (bucket: FloxSearchBucket.series, label: 'Series'),
    (bucket: FloxSearchBucket.soap, label: 'Soap'),
    (bucket: FloxSearchBucket.shows, label: 'Shows'),
    (bucket: FloxSearchBucket.liveTv, label: 'Live TV'),
    (bucket: FloxSearchBucket.iptvVod, label: 'IPTV VOD'),
    (bucket: FloxSearchBucket.addons, label: 'Add-ons'),
  ];

  String _query = '';
  bool _isNumericKeyboard = false;
  FloxSearchBucket _selectedBucket = FloxSearchBucket.all;
  FloxGenreOption _selectedGenre = FloxGenres.all;
  bool _isSearchingNetwork = false;
  int _searchSeq = 0;
  Timer? _debounceTimer;
  ModalRoute<void>? _subscribedRoute;
  String? _scopedProviderName;
  List<int> _scopedProviderIds = const [];
  String _scopedProviderRegion = 'US';

  List<String> _recentSearches = const [];
  List<_StremioSearchCatalog> _stremioSearchCatalogs = const [];

  final Map<FloxSearchBucket, List<FloxFederatedSearchItem>> _resultsByBucket = {
    FloxSearchBucket.movies: [],
    FloxSearchBucket.series: [],
    FloxSearchBucket.soap: [],
    FloxSearchBucket.shows: [],
    FloxSearchBucket.liveTv: [],
    FloxSearchBucket.iptvVod: [],
    FloxSearchBucket.addons: [],
  };

  int _movieTmdbPageLoaded = 3;
  int _movieTmdbTotalPages = 3;
  int _seriesTmdbPageLoaded = 3;
  int _seriesTmdbTotalPages = 3;
  bool _loadingMoreMovies = false;
  bool _loadingMoreSeries = false;

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchBarFocus = FocusNode(debugLabel: 'search_bar_pill');
  final FocusNode _keyboardAnchorFocus =
      FocusNode(debugLabel: 'search_kb_first_key');
  final FocusNode _resultsAnchorFocus =
      FocusNode(debugLabel: 'search_results_first_tab');
  final FocusNode _trendingFirstFocus =
      FocusNode(debugLabel: 'search_trending_first');

  @override
  void initState() {
    super.initState();
    _scopedProviderName = widget.initialProviderName;
    _scopedProviderIds = widget.initialProviderIds ?? const [];
    final rawRegion = (widget.initialProviderRegion ?? '').trim().toUpperCase();
    _scopedProviderRegion = rawRegion.isEmpty ? 'US' : rawRegion;
    FloxTvBackCoordinator.register(_handleSearchBack);
    FloxNavShell.instance.registerTopLevelFocusAnchor(
      isAtFirstItem: () => _searchBarFocus.hasFocus || _keyboardAnchorFocus.hasFocus,
      focusFirstItem: () {
        if (_searchBarFocus.canRequestFocus) {
          _searchBarFocus.requestFocus();
        } else if (_keyboardAnchorFocus.canRequestFocus) {
          _keyboardAnchorFocus.requestFocus();
        }
      },
    );
    _loadRecentSearches();
    unawaited(_discoverSearchableStremioCatalogs());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _searchBarFocus.canRequestFocus) {
        _searchBarFocus.requestFocus();
      } else if (mounted && _keyboardAnchorFocus.canRequestFocus) {
        _keyboardAnchorFocus.requestFocus();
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
    // Returning from Details or Player: preserve active search results & tab.
  }

  @override
  void didPop() {
    // Exiting Search: reset query and active filter tab back to All.
    _selectedBucket = FloxSearchBucket.all;
    _query = '';
    _searchController.clear();
  }

  @override
  void dispose() {
    if (_subscribedRoute != null) {
      floxRouteObserver.unsubscribe(this);
      _subscribedRoute = null;
    }
    FloxTvBackCoordinator.unregister(_handleSearchBack);
    FloxNavShell.instance.clearTopLevelFocusAnchor(_focusFirstFallback);
    _debounceTimer?.cancel();
    _searchController.dispose();
    _searchBarFocus.dispose();
    _keyboardAnchorFocus.dispose();
    _resultsAnchorFocus.dispose();
    _trendingFirstFocus.dispose();
    super.dispose();
  }

  void _focusFirstFallback() {}

  bool _handleSearchBack() {
    if (!mounted) return false;
    if (_selectedBucket != FloxSearchBucket.all) {
      setState(() => _selectedBucket = FloxSearchBucket.all);
      return true;
    }
    if (_query.isNotEmpty) {
      _clearQuery();
      return true;
    }
    return false;
  }

  Future<void> _loadRecentSearches() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_recentPrefsKey) ?? const [];
      if (mounted) {
        setState(() => _recentSearches = saved.take(10).toList());
      }
    } catch (_) {}
  }

  Future<void> _recordRecentSearch(String raw) async {
    final clean = raw.trim();
    if (clean.length < 2) return;
    final next = <String>[
      clean,
      ..._recentSearches
          .where((e) => e.toLowerCase() != clean.toLowerCase()),
    ].take(10).toList();
    if (mounted) {
      setState(() => _recentSearches = next);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_recentPrefsKey, next);
    } catch (_) {}
  }

  Future<void> _clearRecentSearches() async {
    if (mounted) {
      setState(() => _recentSearches = const []);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_recentPrefsKey);
    } catch (_) {}
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_trendingFirstFocus.context != null &&
          _trendingFirstFocus.canRequestFocus) {
        _trendingFirstFocus.requestFocus();
      } else if (_resultsAnchorFocus.context != null &&
          _resultsAnchorFocus.canRequestFocus) {
        _resultsAnchorFocus.requestFocus();
      } else if (_keyboardAnchorFocus.context != null &&
          _keyboardAnchorFocus.canRequestFocus) {
        _keyboardAnchorFocus.requestFocus();
      }
    });
  }

  Future<void> _discoverSearchableStremioCatalogs() async {
    final installed = AddonsRegistry.sharedStremioAddons
        .where((a) => a.isInstalled && a.isEnabled && a.url.trim().isNotEmpty);

    final seenManifests = <String>{};
    final found = <_StremioSearchCatalog>[];

    await Future.wait(installed.map((addon) async {
      final manifestUrl = FloxExtensionItem.normalizeAddonUrl(addon.url);
      if (manifestUrl.isEmpty || !seenManifests.add(manifestUrl)) return;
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

        for (final c in catalogs) {
          if (c is! Map) continue;
          final type = (c['type'] ?? '').toString().trim().toLowerCase();
          final id = (c['id'] ?? '').toString().trim();
          if (id.isEmpty || (type != 'movie' && type != 'series')) continue;

          bool supportsSearch = false;
          final extra = c['extra'];
          if (extra is List) {
            for (final ex in extra) {
              if (ex is Map &&
                  (ex['name'] ?? '').toString().toLowerCase() == 'search') {
                supportsSearch = true;
                break;
              }
            }
          }
          if (!supportsSearch && c['extraSupported'] is List) {
            for (final ex in (c['extraSupported'] as List)) {
              if (ex.toString().toLowerCase() == 'search') {
                supportsSearch = true;
                break;
              }
            }
          }

          if (supportsSearch) {
            found.add(_StremioSearchCatalog(
              addonName: addonName,
              manifestUrl: manifestUrl,
              type: type,
              id: id,
            ));
          }
        }
      } catch (_) {}
    }));

    // Always keep Cinemeta searchable fallback even if manifest fetch timed out
    if (!found.any((c) => c.manifestUrl.contains('v3-cinemeta.strem.io'))) {
      found.addAll(const [
        _StremioSearchCatalog(
          addonName: 'Cinemeta',
          manifestUrl: 'https://v3-cinemeta.strem.io/manifest.json',
          type: 'movie',
          id: 'top',
        ),
        _StremioSearchCatalog(
          addonName: 'Cinemeta',
          manifestUrl: 'https://v3-cinemeta.strem.io/manifest.json',
          type: 'series',
          id: 'top',
        ),
      ]);
    }

    if (mounted) {
      _stremioSearchCatalogs = found;
    }
  }

  void _setQuery(String next) {
    if (next == _query) return;
    if (_searchController.text != next) {
      _searchController.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    }
    setState(() {
      _query = next;
    });
    _triggerFederatedSearch(next);
  }

  void _appendChar(String ch) => _setQuery('$_query$ch');

  void _backspace() {
    if (_query.isEmpty) return;
    _setQuery(_query.substring(0, _query.length - 1));
  }

  void _clearQuery() {
    _debounceTimer?.cancel();
    _searchSeq++;
    if (_searchController.text.isNotEmpty) {
      _searchController.clear();
    }
    setState(() {
      _query = '';
      _isSearchingNetwork = false;
      for (final list in _resultsByBucket.values) {
        list.clear();
      }
    });
  }

  KeyEventResult _handlePhysicalKeyboardEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.backspace) {
      if (_query.isNotEmpty) {
        _backspace();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.space && _query.isNotEmpty) {
      if (HardwareKeyboard.instance.isControlPressed ||
          HardwareKeyboard.instance.isMetaPressed) {
        return KeyEventResult.ignored;
      }
      // Allow physical spacebar typing when user isn't pressing Enter/Select
      _appendChar(' ');
      return KeyEventResult.handled;
    }
    final ch = event.character;
    if (ch != null && ch.length == 1) {
      final code = ch.codeUnitAt(0);
      if (code >= 33 && code <= 126) {
        _appendChar(ch);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  void _triggerFederatedSearch(String rawQuery) {
    final clean = rawQuery.trim();
    _debounceTimer?.cancel();
    final seq = ++_searchSeq;

    if (clean.isEmpty) {
      setState(() {
        _isSearchingNetwork = false;
        for (final list in _resultsByBucket.values) {
          list.clear();
        }
      });
      return;
    }

    // 1. Instant 0ms Local SQLite search (IPTV VOD + Emby/Jellyfin/Silo/WebDAV)
    unawaited(_runInstantLocalSqliteSearch(clean, seq));

    // 2. Debounced 350ms Wide Federated Network Search (TMDB Pages 1-3 + Stremio + Live Emby/Jellyfin)
    setState(() => _isSearchingNetwork = true);
    _debounceTimer = Timer(const Duration(milliseconds: 350), () {
      if (mounted && seq == _searchSeq) {
        unawaited(_runFederatedNetworkSearch(clean, seq));
      }
    });
  }

  Future<void> _runInstantLocalSqliteSearch(String query, int seq) async {
    final db = FloxIptvDatabase.instance;
    final variants = FloxMediaTaxonomy.expandSearchQueryVariants(query);

    final vodFutures = variants.map(
      (v) => db.searchVodPrefixRanked(query: v, limit: 60),
    );
    final liveFutures = variants.map(
      (v) => db.queryLiveChannels(search: v, limit: 40),
    );

    final vodBatches = await Future.wait(vodFutures);
    final liveBatches = await Future.wait(liveFutures);

    if (!mounted || seq != _searchSeq) return;

    final seenVodIds = <String>{};
    final vodItems = <FloxFederatedSearchItem>[];
    for (final batch in vodBatches) {
      for (final v in batch) {
        if (!seenVodIds.add(v.id)) continue;
        if (!ParentalControlService.instance.isAdultUnlocked &&
            (ParentalControlService.instance.isAdultIptvText(v.name) ||
                ParentalControlService.instance.isAdultIptvText(v.group))) {
          continue;
        }
        final cat = FloxMediaTaxonomy.classify(
          mediaType: v.isSeries ? 'series' : 'movie',
          genreNames: [v.group],
          title: v.name,
        );
        vodItems.add(
          FloxFederatedSearchItem(
            id: v.id,
            title: v.name,
            year: v.releaseDate,
            rating: v.rating,
            meta: '${cat.cardBadge} • ${v.group}',
            synopsis: v.plot.isNotEmpty ? v.plot : v.group,
            posterUrl: v.posterUrl,
            backdropUrl: v.backdropUrl.isNotEmpty ? v.backdropUrl : v.posterUrl,
            sourceBadge: 'IPTV VOD',
            bucket: FloxSearchBucket.iptvVod,
            mediaType: v.isSeries ? 'series' : 'movie',
            vodItem: v,
          ),
        );
      }
    }

    final seenLiveIds = <String>{};
    final liveItems = <FloxFederatedSearchItem>[];
    for (final batch in liveBatches) {
      for (final ch in batch.channels) {
        if (!seenLiveIds.add(ch.id)) continue;
        if (!ParentalControlService.instance.isAdultUnlocked &&
            (ParentalControlService.instance.isAdultIptvText(ch.name) ||
                ParentalControlService.instance.isAdultIptvText(ch.group))) {
          continue;
        }
        liveItems.add(
          FloxFederatedSearchItem(
            id: ch.id,
            title: ch.name,
            meta: ch.group.isNotEmpty ? 'Live TV • ${ch.group}' : 'Live TV',
            synopsis: ch.sourceName.isNotEmpty
                ? 'Live channel on ${ch.sourceName}'
                : 'Live IPTV channel',
            posterUrl: ch.backdropUrl,
            backdropUrl: ch.backdropUrl,
            sourceBadge: 'Live TV',
            bucket: FloxSearchBucket.liveTv,
            mediaType: 'live',
            liveChannel: ch,
          ),
        );
      }
    }

    setState(() {
      _resultsByBucket[FloxSearchBucket.iptvVod] = vodItems;
      _resultsByBucket[FloxSearchBucket.liveTv] = liveItems;
    });
  }

  Future<void> _runFederatedNetworkSearch(String query, int seq) async {
    final apiKey = FloxSettingsStore.tmdbApiKey.trim();
    final variants = FloxMediaTaxonomy.expandSearchQueryVariants(query);

    final movieMap = <String, FloxFederatedSearchItem>{};
    final seriesMap = <String, FloxFederatedSearchItem>{};
    final soapMap = <String, FloxFederatedSearchItem>{};
    final showsMap = <String, FloxFederatedSearchItem>{};
    final addonsMap = <String, FloxFederatedSearchItem>{};

    void addDeduped(
      Map<String, FloxFederatedSearchItem> target,
      FloxFederatedSearchItem item,
    ) {
      final k = item.dedupeKey;
      final existing = target[k];
      if (existing == null) {
        target[k] = item;
      } else if (existing.posterUrl.isEmpty && item.posterUrl.isNotEmpty) {
        target[k] = item;
      }
    }

    void routeTvItem(FloxFederatedSearchItem item) {
      switch (item.bucket) {
        case FloxSearchBucket.soap:
          addDeduped(soapMap, item);
          break;
        case FloxSearchBucket.shows:
          addDeduped(showsMap, item);
          break;
        default:
          addDeduped(seriesMap, item);
          break;
      }
    }

    final tasks = <Future<void>>[];

    // 1. Deep Multi-Page TMDB Search (Movies, TV, and Multi across query variants)
    if (apiKey.isNotEmpty) {
      final isScoped =
          _scopedProviderName != null && _scopedProviderIds.isNotEmpty;
      final maxVariants = isScoped ? 1 : variants.length;
      for (int vIdx = 0; vIdx < maxVariants; vIdx++) {
        final qVariant = variants[vIdx];
        final maxPages = isScoped ? 2 : (vIdx == 0 ? 3 : 1);
        for (int page = 1; page <= maxPages; page++) {
          tasks.add(_fetchTmdbSearchPage(
            apiKey: apiKey,
            query: qVariant,
            isTv: false,
            page: page,
          ).then((res) {
            if (vIdx == 0 && page == 1) _movieTmdbTotalPages = res.totalPages;
            for (final item in res.items) {
              addDeduped(movieMap, item);
            }
          }));
          tasks.add(_fetchTmdbSearchPage(
            apiKey: apiKey,
            query: qVariant,
            isTv: true,
            page: page,
          ).then((res) {
            if (vIdx == 0 && page == 1) _seriesTmdbTotalPages = res.totalPages;
            for (final item in res.items) {
              routeTvItem(item);
            }
          }));
        }
        // Also query /3/search/multi on page 1 so compound reality/talk hits surface cleanly
        if (!isScoped) {
          tasks.add(_fetchTmdbMultiSearchPage(
            apiKey: apiKey,
            query: qVariant,
            page: 1,
          ).then((items) {
            for (final item in items) {
              if (item.mediaType == 'movie') {
                addDeduped(movieMap, item);
              } else {
                routeTvItem(item);
              }
            }
          }));
        }
      }
      _movieTmdbPageLoaded = isScoped ? 2 : 3;
      _seriesTmdbPageLoaded = isScoped ? 2 : 3;
    }

    // 2. All Installed Stremio Catalog Addons declaring "search"
    if (_scopedProviderName == null || _scopedProviderIds.isEmpty) {
      for (final cat in _stremioSearchCatalogs) {
        for (final qVariant in variants.take(2)) {
          tasks.add(_fetchStremioSearchCatalog(cat, qVariant).then((items) {
            for (final item in items) {
              addDeduped(
                addonsMap,
                FloxFederatedSearchItem(
                  id: item.id,
                  imdbId: item.imdbId,
                title: item.title,
                year: item.year,
                rating: item.rating,
                meta: item.meta,
                synopsis: item.synopsis,
                posterUrl: item.posterUrl,
                backdropUrl: item.backdropUrl,
                sourceBadge: item.sourceBadge,
                bucket: FloxSearchBucket.addons,
                mediaType: item.mediaType,
              ),
            );
            if (cat.type == 'series') {
              routeTvItem(item);
            } else {
              addDeduped(movieMap, item);
            }
          }
        }));
      }
    }
    }

    await Future.wait(tasks);
    if (!mounted || seq != _searchSeq) return;

    // If scoped to a specific OTT platform, filter TMDB items by watch/providers
    if (_scopedProviderName != null &&
        _scopedProviderIds.isNotEmpty &&
        apiKey.isNotEmpty) {
      final providerSet = _scopedProviderIds.toSet();
      Future<bool> isAvailableOnPlatform(FloxFederatedSearchItem item) async {
        final rawId = item.id.replaceFirst('tmdb:', '').trim();
        if (rawId.isEmpty) return false;
        final kind = item.mediaType == 'series' ? 'tv' : 'movie';
        try {
          final res = await FloxIptvIngestionService.getTmdb(
            '/3/$kind/$rawId/watch/providers',
            apiKeyOrToken: apiKey,
            timeout: const Duration(seconds: 4),
          );
          if (res.statusCode != 200) return false;
          final dec = jsonDecode(res.body);
          final results = dec is Map ? dec['results'] : null;
          if (results is! Map) return false;
          final regionsToCheck = <String>{_scopedProviderRegion, 'US', 'IN'};
          for (final reg in regionsToCheck) {
            final regData = results[reg];
            if (regData is! Map) continue;
            for (final bucket in const ['flatrate', 'free', 'ads', 'rent', 'buy']) {
              final list = regData[bucket];
              if (list is List) {
                for (final p in list) {
                  if (p is Map && providerSet.contains(p['provider_id'])) {
                    return true;
                  }
                }
              }
            }
          }
          return false;
        } catch (_) {
          return false;
        }
      }

      Future<void> filterMap(Map<String, FloxFederatedSearchItem> map) async {
        final entries = map.entries.take(16).toList();
        final checks = await Future.wait(
          entries.map((e) => isAvailableOnPlatform(e.value)),
        );
        map.clear();
        for (int i = 0; i < entries.length; i++) {
          if (checks[i]) {
            map[entries[i].key] = entries[i].value;
          }
        }
      }

      await Future.wait([
        filterMap(movieMap),
        filterMap(seriesMap),
        filterMap(soapMap),
        filterMap(showsMap),
      ]);
      if (!mounted || seq != _searchSeq) return;
    }

    var movieList = movieMap.values.toList();
    var seriesList = seriesMap.values.toList();
    var soapList = soapMap.values.toList();
    var showsList = showsMap.values.toList();
    var addonsList = addonsMap.values.toList();

    // Proactively resolve missing/metahub posters across all platforms so zero cards render blank
    movieList = await _resolveWebPostersForTopItems(movieList, limit: 12);
    if (!mounted || seq != _searchSeq) return;
    seriesList = await _resolveWebPostersForTopItems(seriesList, limit: 12);
    if (!mounted || seq != _searchSeq) return;
    soapList = await _resolveWebPostersForTopItems(soapList, limit: 12);
    if (!mounted || seq != _searchSeq) return;
    showsList = await _resolveWebPostersForTopItems(showsList, limit: 12);
    if (!mounted || seq != _searchSeq) return;
    addonsList = await _resolveWebPostersForTopItems(addonsList, limit: 12);
    if (!mounted || seq != _searchSeq) return;

    setState(() {
      _resultsByBucket[FloxSearchBucket.movies] = movieList;
      _resultsByBucket[FloxSearchBucket.series] = seriesList;
      _resultsByBucket[FloxSearchBucket.soap] = soapList;
      _resultsByBucket[FloxSearchBucket.shows] = showsList;
      _resultsByBucket[FloxSearchBucket.addons] = addonsList;
      _isSearchingNetwork = false;
    });

    _precacheTopPosters([
      ...movieList.take(8),
      ...seriesList.take(8),
      ...soapList.take(6),
      ...showsList.take(8),
    ]);
  }

  Future<List<FloxFederatedSearchItem>> _resolveWebPostersForTopItems(
    List<FloxFederatedSearchItem> items, {
    int limit = 8,
  }) async {
    final head = items.take(limit).toList();
    final updatedHead = await Future.wait(head.map((item) async {
      final isMetahub = item.posterUrl.contains('images.metahub.space');
      if (item.posterUrl.isNotEmpty && !isMetahub) return item;
      final resolved = await _TmdbPosterResolver.resolvePoster(
        imdbId: item.imdbId,
        title: item.title,
        year: item.year,
        mediaType: item.mediaType,
      );
      if (resolved == null || resolved.isEmpty) return item;
      return FloxFederatedSearchItem(
        id: item.id,
        imdbId: item.imdbId,
        title: item.title,
        year: item.year,
        rating: item.rating,
        meta: item.meta,
        synopsis: item.synopsis,
        posterUrl: resolved,
        backdropUrl:
            item.backdropUrl.isEmpty || item.backdropUrl.contains('metahub')
                ? resolved
                : item.backdropUrl,
        sourceBadge: item.sourceBadge,
        bucket: item.bucket,
        mediaType: item.mediaType,
        vodItem: item.vodItem,
        mediaServerRecord: item.mediaServerRecord,
      );
    }));
    return [...updatedHead, ...items.skip(limit)];
  }

  void _precacheTopPosters(List<FloxFederatedSearchItem> items) {
    if (!mounted) return;
    for (final item in items) {
      final url = item.posterUrl.trim();
      if (url.isEmpty) continue;
      if (kIsWeb && url.contains('images.metahub.space')) continue;
      unawaited(
        precacheImage(NetworkImage(url), context).catchError((_) {}),
      );
    }
  }

  Future<({List<FloxFederatedSearchItem> items, int totalPages})>
      _fetchTmdbSearchPage({
    required String apiKey,
    required String query,
    required bool isTv,
    required int page,
  }) async {
    try {
      final req = FloxIptvIngestionService.buildTmdbRequest(
        isTv ? '/3/search/tv' : '/3/search/movie',
        queryParameters: {
          'query': query,
          'include_adult': 'false',
          'language': 'en-US',
          'page': '$page',
        },
        apiKeyOrToken: apiKey,
      );
      final res = await FloxIptvIngestionService.resilientGet(
        req.uri.toString(),
        extraHeaders: req.headers,
        timeout: const Duration(seconds: 8),
      );
      if (res.statusCode != 200) return (items: const <FloxFederatedSearchItem>[], totalPages: 1);
      final decoded =
          jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      final list =
          (decoded is Map ? decoded['results'] as List? : null) ?? const [];
      final totalPages = decoded is Map && decoded['total_pages'] is int
          ? (decoded['total_pages'] as int).clamp(1, 20)
          : 1;

      final out = <FloxFederatedSearchItem>[];
      for (final raw in list) {
        if (raw is! Map) continue;
        final rawMap = Map<String, dynamic>.from(raw);
        if (!ParentalControlService.instance.isAdultUnlocked &&
            ParentalControlService.instance.isAdultTmdbItem(rawMap)) {
          continue;
        }
        final id = (raw['id'] ?? '').toString().trim();
        final title = (isTv
                ? (raw['name'] ?? raw['original_name'] ?? '')
                : (raw['title'] ?? raw['original_title'] ?? ''))
            .toString()
            .trim();
        if (id.isEmpty || title.isEmpty) continue;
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
            ? 'https://image.tmdb.org/t/p/w500$posterPath'
            : (backdropPath.isNotEmpty
                ? 'https://image.tmdb.org/t/p/w500$backdropPath'
                : '');
        final backdropUrl = backdropPath.isNotEmpty
            ? 'https://image.tmdb.org/t/p/w780$backdropPath'
            : posterUrl;

        final rawGenreIds =
            (raw['genre_ids'] as List?) ?? const [];
        final cat = isTv
            ? FloxMediaTaxonomy.classify(
                mediaType: 'series',
                genreIds: rawGenreIds,
                title: title,
              )
            : FloxMediaCategory.movies;
        final bucket = switch (cat) {
          FloxMediaCategory.soap => FloxSearchBucket.soap,
          FloxMediaCategory.shows => FloxSearchBucket.shows,
          FloxMediaCategory.series => FloxSearchBucket.series,
          _ => FloxSearchBucket.movies,
        };

        out.add(FloxFederatedSearchItem(
          id: id,
          title: title,
          year: year,
          rating: vote == '0.0' ? '' : vote,
          meta: [
            cat.cardBadge,
            if (year.isNotEmpty) year,
            'TMDB',
          ].join(' • '),
          synopsis: (raw['overview'] ?? '').toString().trim(),
          posterUrl: posterUrl,
          backdropUrl: backdropUrl,
          sourceBadge: cat.label,
          bucket: bucket,
          mediaType: isTv ? 'series' : 'movie',
        ));
      }
      return (items: out, totalPages: totalPages);
    } catch (_) {
      return (items: const <FloxFederatedSearchItem>[], totalPages: 1);
    }
  }

  Future<List<FloxFederatedSearchItem>> _fetchTmdbMultiSearchPage({
    required String apiKey,
    required String query,
    int page = 1,
  }) async {
    try {
      final req = FloxIptvIngestionService.buildTmdbRequest(
        '/3/search/multi',
        queryParameters: {
          'query': query,
          'include_adult': 'false',
          'language': 'en-US',
          'page': '$page',
        },
        apiKeyOrToken: apiKey,
      );
      final res = await FloxIptvIngestionService.resilientGet(
        req.uri.toString(),
        extraHeaders: req.headers,
        timeout: const Duration(seconds: 8),
      );
      if (res.statusCode != 200) return const [];
      final decoded =
          jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      final list =
          (decoded is Map ? decoded['results'] as List? : null) ?? const [];
      final out = <FloxFederatedSearchItem>[];
      for (final raw in list) {
        if (raw is! Map) continue;
        final mType = (raw['media_type'] ?? '').toString().trim().toLowerCase();
        if (mType != 'movie' && mType != 'tv') continue;
        final isTv = mType == 'tv';
        final rawMap = Map<String, dynamic>.from(raw);
        if (!ParentalControlService.instance.isAdultUnlocked &&
            ParentalControlService.instance.isAdultTmdbItem(rawMap)) {
          continue;
        }
        final id = (raw['id'] ?? '').toString().trim();
        final title = (isTv
                ? (raw['name'] ?? raw['original_name'] ?? '')
                : (raw['title'] ?? raw['original_title'] ?? ''))
            .toString()
            .trim();
        if (id.isEmpty || title.isEmpty) continue;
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
            ? 'https://image.tmdb.org/t/p/w500$posterPath'
            : (backdropPath.isNotEmpty
                ? 'https://image.tmdb.org/t/p/w500$backdropPath'
                : '');
        final backdropUrl = backdropPath.isNotEmpty
            ? 'https://image.tmdb.org/t/p/w780$backdropPath'
            : posterUrl;
        final rawGenreIds = (raw['genre_ids'] as List?) ?? const [];
        final cat = isTv
            ? FloxMediaTaxonomy.classify(
                mediaType: 'series',
                genreIds: rawGenreIds,
                title: title,
              )
            : FloxMediaCategory.movies;
        final bucket = switch (cat) {
          FloxMediaCategory.soap => FloxSearchBucket.soap,
          FloxMediaCategory.shows => FloxSearchBucket.shows,
          FloxMediaCategory.series => FloxSearchBucket.series,
          _ => FloxSearchBucket.movies,
        };
        out.add(FloxFederatedSearchItem(
          id: id,
          title: title,
          year: year,
          rating: vote == '0.0' ? '' : vote,
          meta: [
            cat.cardBadge,
            if (year.isNotEmpty) year,
            'TMDB',
          ].join(' • '),
          synopsis: (raw['overview'] ?? '').toString().trim(),
          posterUrl: posterUrl,
          backdropUrl: backdropUrl,
          sourceBadge: cat.label,
          bucket: bucket,
          mediaType: isTv ? 'series' : 'movie',
        ));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<List<FloxFederatedSearchItem>> _fetchStremioSearchCatalog(
    _StremioSearchCatalog cat,
    String query,
  ) async {
    try {
      final targetId = '${cat.id}/search=${Uri.encodeComponent(query)}';
      final url = FloxPlaybackProviderService.buildStremioResourceUrl(
        cat.manifestUrl,
        resource: 'catalog',
        mediaType: cat.type,
        targetId: targetId,
      );
      if (url.isEmpty) return const [];
      final res = await FloxIptvIngestionService.resilientGet(
        url,
        timeout: const Duration(seconds: 7),
      );
      if (res.statusCode != 200) return const [];
      final decoded =
          jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      final metas =
          (decoded is Map ? decoded['metas'] as List? : null) ?? const [];
      final out = <FloxFederatedSearchItem>[];
      for (final raw in metas) {
        if (raw is! Map) continue;
        final rawId = (raw['imdb_id'] ?? raw['id'] ?? '').toString().trim();
        final title = (raw['name'] ?? raw['title'] ?? '').toString().trim();
        if (rawId.isEmpty || title.isEmpty) continue;
        final year = (raw['releaseInfo'] ?? raw['year'] ?? '').toString().trim();
        final year4 = year.length >= 4 ? year.substring(0, 4) : year;
        final poster = (raw['poster'] ?? '').toString().trim();
        final backdrop = (raw['background'] ?? poster).toString().trim();
        final rating = (raw['imdbRating'] ?? '').toString().trim();
        final isSeries = cat.type == 'series';

        out.add(FloxFederatedSearchItem(
          id: rawId,
          imdbId: rawId.startsWith('tt') ? rawId : '',
          title: title,
          year: year4,
          rating: rating,
          meta: [
            isSeries ? 'Series' : 'Movie',
            if (year4.isNotEmpty) year4,
            cat.addonName,
          ].join(' • '),
          synopsis: (raw['description'] ?? '').toString().trim(),
          posterUrl: poster,
          backdropUrl: backdrop,
          sourceBadge: cat.addonName,
          bucket: isSeries ? FloxSearchBucket.series : FloxSearchBucket.movies,
          mediaType: cat.type,
        ));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<void> _loadMoreTmdb(FloxSearchBucket bucket) async {
    final apiKey = FloxSettingsStore.tmdbApiKey.trim();
    final cleanQ = _query.trim();
    if (apiKey.isEmpty || cleanQ.isEmpty) return;

    final isTv = bucket == FloxSearchBucket.series;
    if (isTv) {
      if (_loadingMoreSeries || _seriesTmdbPageLoaded >= _seriesTmdbTotalPages) {
        return;
      }
      setState(() => _loadingMoreSeries = true);
    } else {
      if (_loadingMoreMovies || _movieTmdbPageLoaded >= _movieTmdbTotalPages) {
        return;
      }
      setState(() => _loadingMoreMovies = true);
    }

    final seq = _searchSeq;
    final nextPage =
        (isTv ? _seriesTmdbPageLoaded : _movieTmdbPageLoaded) + 1;
    final res = await _fetchTmdbSearchPage(
      apiKey: apiKey,
      query: cleanQ,
      isTv: isTv,
      page: nextPage,
    );
    if (!mounted || seq != _searchSeq) return;

    setState(() {
      final list = List<FloxFederatedSearchItem>.from(
          _resultsByBucket[bucket] ?? const []);
      final seenKeys = list.map((e) => e.dedupeKey).toSet();
      for (final item in res.items) {
        if (seenKeys.add(item.dedupeKey)) {
          list.add(item);
        }
      }
      _resultsByBucket[bucket] = list;
      if (isTv) {
        _seriesTmdbPageLoaded = nextPage;
        _loadingMoreSeries = false;
      } else {
        _movieTmdbPageLoaded = nextPage;
        _loadingMoreMovies = false;
      }
    });
  }

  void _openItem(FloxFederatedSearchItem item) {
    unawaited(_recordRecentSearch(_query));

    final ch = item.liveChannel;
    if (item.bucket == FloxSearchBucket.liveTv && ch != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => FloxPlayerScreen(
            title: ch.name,
            subtitle: ch.group.isNotEmpty ? ch.group : 'Live TV',
            streamUrl: ch.streamUrl,
            posterUrl: ch.backdropUrl,
            mediaId: ch.id,
            mediaType: 'live',
            isLive: true,
          ),
        ),
      );
      return;
    }

    final vod = item.vodItem;
    if (item.bucket == FloxSearchBucket.iptvVod && vod != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => FloxVodDetailsScreen(item: vod),
        ),
      );
      return;
    }

    final rec = item.mediaServerRecord;
    if (rec != null) {
      if (rec.streamUrl.isNotEmpty && !rec.isFolder) {
        final headers = <String, String>{
          if (rec.accessToken.isNotEmpty) 'X-Emby-Token': rec.accessToken,
        };
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => FloxPlayerScreen(
              title: rec.name,
              subtitle: rec.subtitle,
              streamUrl: rec.streamUrl,
              posterUrl: rec.posterUrl,
              mediaId: rec.id,
              mediaType: rec.mediaKind == 'series' ? 'series' : 'movie',
              httpHeaders: headers,
            ),
          ),
        );
        return;
      }
      // Folder / Series record -> open Details screen if IMDb or title available
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => FloxDetailsScreen(
            mediaId: rec.imdbId.isNotEmpty ? rec.imdbId : rec.id,
            mediaType: rec.mediaKind == 'series' ? 'series' : 'movie',
            initialTitle: rec.name,
            initialMeta: rec.subtitle,
            initialSynopsis: rec.overview,
            initialBackdropUrl: rec.posterUrl,
          ),
        ),
      );
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxDetailsScreen(
          mediaId: item.imdbId.isNotEmpty ? item.imdbId : item.id,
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

  List<FloxFederatedSearchItem> _itemsForBucket(FloxSearchBucket bucket) {
    final raw = _resultsByBucket[bucket] ?? const [];
    if (_selectedGenre.isAll) return raw;
    final aliases = FloxGenres.matchAliasesFor(_selectedGenre.label);
    return raw.where((item) {
      final hay = '${item.meta} ${item.synopsis} ${item.title}'.toLowerCase();
      return aliases.any(hay.contains);
    }).toList(growable: false);
  }

  int _countForBucket(FloxSearchBucket bucket) {
    if (bucket == FloxSearchBucket.all) {
      int total = 0;
      for (final b in _resultsByBucket.keys) {
        total += _itemsForBucket(b).length;
      }
      return total;
    }
    return _itemsForBucket(bucket).length;
  }

  Future<void> _openGenrePicker() async {
    final visible = FloxGenres.visibleForProfile(
      isKid: ParentalControlService.instance.isKidProfile,
      explicitBlockedGenres: ParentalControlService.instance.blockedGenres,
    );
    final chosen = await showFloxFilterBoxDialog<FloxGenreOption>(
      context: context,
      title: 'Filter by Genre',
      currentValue: _selectedGenre,
      equals: (a, b) => a.id == b.id,
      columns: 2,
      options: [
        for (final g in visible)
          FloxFilterBoxOption<FloxGenreOption>(
            value: g,
            label: g.label,
            subtitle: FloxRatingsFilterChip.isGenreLocked(g)
                ? 'PIN required to unlock'
                : null,
            trailingIcon: FloxRatingsFilterChip.isGenreLocked(g)
                ? Icons.lock_outline_rounded
                : null,
            trailingColor: FloxRatingsFilterChip.isGenreLocked(g)
                ? const Color(0xFFFBBF24)
                : null,
          ),
      ],
    );
    if (chosen != null && chosen.id != _selectedGenre.id && mounted) {
      if (FloxRatingsFilterChip.isGenreLocked(chosen)) {
        final ok = await FloxRatingsFilterChip.ensureGenreUnlocked(
          context,
          chosen.label,
        );
        if (!ok || !mounted) return;
      }
      setState(() => _selectedGenre = chosen);
    }
  }

  bool _canLoadMore(FloxSearchBucket bucket) {
    if (FloxSettingsStore.tmdbApiKey.trim().isEmpty) return false;
    if (bucket == FloxSearchBucket.movies) {
      return _movieTmdbPageLoaded < _movieTmdbTotalPages;
    }
    if (bucket == FloxSearchBucket.series) {
      return _seriesTmdbPageLoaded < _seriesTmdbTotalPages;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final keys = _isNumericKeyboard ? _numSymKeys : _abcKeys;

    return Focus(
      canRequestFocus: false,
      onKeyEvent: _handlePhysicalKeyboardEvent,
      child: Scaffold(
        backgroundColor: _bg,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 66, 28, 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // =============================================================
                // LEFT PANE (~33% width, pinned): Input + Action Row + 6x6 Grid
                // =============================================================
                Expanded(
                  flex: 33,
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0E1422),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: FocusTraversalGroup(
                      policy: OrderedTraversalPolicy(),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Standardized On-Demand Search Bar
                          FloxSearchBar(
                            controller: _searchController,
                            focusNode: _searchBarFocus,
                            hintText: 'Search movies, series, IPTV...',
                            showLoading: _isSearchingNetwork,
                            accentColor: _accentCyan,
                            fillColor: const Color(0xFF141B2B),
                            onChanged: _setQuery,
                            onSubmitted: _setQuery,
                            onClear: _clearQuery,
                            onMoveDown: () {
                              if (_keyboardAnchorFocus.canRequestFocus) {
                                _keyboardAnchorFocus.requestFocus();
                              }
                            },
                            onMoveRight: () {
                              if (_resultsAnchorFocus.canRequestFocus) {
                                _resultsAnchorFocus.requestFocus();
                              }
                            },
                          ),
                          const SizedBox(height: 10),

                          // Action Row: Space | Backspace | Clear | ABC/123
                          Row(
                            children: [
                              Expanded(
                                child: _SearchKeyTile(
                                  label: 'Space',
                                  compact: true,
                                  onTap: () => _appendChar(' '),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: _SearchKeyTile(
                                  label: '⌫',
                                  compact: true,
                                  onTap: _backspace,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: _SearchKeyTile(
                                  label: 'Clear',
                                  compact: true,
                                  onTap: _clearQuery,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: _SearchKeyTile(
                                  label: _isNumericKeyboard ? 'ABC' : '123',
                                  compact: true,
                                  onArrowRight: () {
                                    if (_resultsAnchorFocus.canRequestFocus) {
                                      _resultsAnchorFocus.requestFocus();
                                    }
                                  },
                                  onTap: () => setState(
                                    () => _isNumericKeyboard =
                                        !_isNumericKeyboard,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),

                          // 6x6 Focusable TV Keyboard Grid
                          Expanded(
                            child: GridView.builder(
                              physics: const NeverScrollableScrollPhysics(),
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 6,
                                mainAxisSpacing: 6,
                                crossAxisSpacing: 6,
                                childAspectRatio: 1.15,
                              ),
                              itemCount: keys.length,
                              itemBuilder: (context, idx) {
                                final ch = keys[idx];
                                final isRightEdge = (idx % 6) == 5;
                                return _SearchKeyTile(
                                  focusNode:
                                      idx == 0 ? _keyboardAnchorFocus : null,
                                  autofocus: idx == 0,
                                  label: ch,
                                  onArrowRight: isRightEdge
                                      ? () {
                                          if (_resultsAnchorFocus
                                              .canRequestFocus) {
                                            _resultsAnchorFocus.requestFocus();
                                          }
                                        }
                                      : null,
                                  onTap: () => _appendChar(ch.toLowerCase()),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                const SizedBox(width: 18),

                // =============================================================
                // RIGHT PANE (~67% width, scrollable): Source Pills + Results
                // =============================================================
                Expanded(
                  flex: 67,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Source Filter Pills with Live Counts
                      if (_scopedProviderName != null &&
                          _scopedProviderIds.isNotEmpty) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: _accentCyan.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: _accentCyan.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.filter_alt_rounded,
                                color: _accentCyan,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Searching in: $_scopedProviderName',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: FloxTypography.bodyTitleSize,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              FloxTvFocusable(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () {
                                  setState(() {
                                    _scopedProviderName = null;
                                    _scopedProviderIds = const [];
                                  });
                                  if (_query.trim().isNotEmpty) {
                                    _triggerFederatedSearch(_query);
                                  }
                                },
                                builder: (_, focused) => Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: focused
                                        ? _accentCyan
                                        : Colors.white.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    'Widen to All Platforms',
                                    style: TextStyle(
                                      color:
                                          focused ? Colors.black : Colors.white,
                                      fontSize: FloxTypography.badgeSize,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      FocusTraversalGroup(
                        policy: OrderedTraversalPolicy(),
                        child: SizedBox(
                          height: 40,
                          child: Row(
                            children: [
                              Expanded(
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: _sourceTabs.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(width: 8),
                                  itemBuilder: (context, idx) {
                                    final tab = _sourceTabs[idx];
                                    final count = _countForBucket(tab.bucket);
                                    final label = _query.trim().isEmpty
                                        ? tab.label
                                        : '${tab.label} ($count)';
                                    return _SearchPillButton(
                                      focusNode: idx == 0
                                          ? _resultsAnchorFocus
                                          : null,
                                      label: label,
                                      selected: _selectedBucket == tab.bucket,
                                      onArrowLeft: idx == 0
                                          ? () {
                                              if (_keyboardAnchorFocus
                                                  .canRequestFocus) {
                                                _keyboardAnchorFocus
                                                    .requestFocus();
                                              }
                                            }
                                          : null,
                                      onTap: () => setState(
                                          () => _selectedBucket = tab.bucket),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              _SearchPillButton(
                                label: _selectedGenre.isAll
                                    ? 'All Genres'
                                    : _selectedGenre.label,
                                compact: true,
                                selected: !_selectedGenre.isAll,
                                onTap: _openGenrePicker,
                              ),
                              const SizedBox(width: 8),
                              FloxRatingsFilterChip(
                                height: 36,
                                onChanged: () {
                                  if (mounted && _query.trim().isNotEmpty) {
                                    _triggerFederatedSearch(_query);
                                  }
                                },
                              ),
                              const SizedBox(width: 8),
                              const FloxFontSizeFilterChip(height: 36),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Body: Empty State (Recent + Trending) vs Federated Results
                      Expanded(
                        child: _query.trim().isEmpty
                            ? _buildInitialEmptyState()
                            : _selectedBucket == FloxSearchBucket.all
                                ? _buildAllSourceShelves()
                                : _buildSingleSourceGrid(_selectedBucket),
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
  }

  Widget _buildInitialEmptyState() {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(top: 6, bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_recentSearches.isNotEmpty) ...[
            Row(
              children: [
                const Text(
                  'Recent Searches',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: FloxTypography.sectionHeaderSize,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 12),
                _SearchPillButton(
                  icon: Icons.delete_sweep_rounded,
                  label: 'Clear',
                  compact: true,
                  selected: false,
                  onTap: _clearRecentSearches,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (int i = 0; i < _recentSearches.length; i++)
                  _SearchPillButton(
                    icon: Icons.history_rounded,
                    label: _recentSearches[i],
                    selected: false,
                    onArrowLeft: i == 0
                        ? () => _keyboardAnchorFocus.requestFocus()
                        : null,
                    onTap: () => _setQuery(_recentSearches[i]),
                  ),
              ],
            ),
            const SizedBox(height: 24),
          ],
          const Text(
            'Trending Searches',
            style: TextStyle(
              color: Colors.white,
              fontSize: FloxTypography.sectionHeaderSize,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (int i = 0; i < _trendingSearches.length; i++)
                _SearchPillButton(
                  focusNode: i == 0 ? _trendingFirstFocus : null,
                  icon: Icons.trending_up_rounded,
                  label: _trendingSearches[i],
                  selected: false,
                  onArrowLeft: i == 0
                      ? () => _keyboardAnchorFocus.requestFocus()
                      : null,
                  onTap: () => _setQuery(_trendingSearches[i]),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAllSourceShelves() {
    final shelves = _sourceTabs
        .where((t) =>
            t.bucket != FloxSearchBucket.all &&
            _itemsForBucket(t.bucket).isNotEmpty)
        .toList();

    if (shelves.isEmpty) {
      return Center(
        child: Text(
          _isSearchingNetwork
              ? 'Searching TMDB, Stremio addons, IPTV VOD & My Media for "$_query"...'
              : 'No matches found for "$_query".',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: shelves.length,
      itemBuilder: (context, idx) {
        final tab = shelves[idx];
        final items = _itemsForBucket(tab.bucket);
        final canMore = _canLoadMore(tab.bucket);
        final loadingMore = (tab.bucket == FloxSearchBucket.movies &&
                _loadingMoreMovies) ||
            (tab.bucket == FloxSearchBucket.series && _loadingMoreSeries);

        return Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '${tab.label} (${items.length})',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: FloxTypography.sectionHeaderSize,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  _SearchPillButton(
                    label: 'View Grid',
                    compact: true,
                    selected: false,
                    onTap: () => setState(() => _selectedBucket = tab.bucket),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 215,
                child: FocusTraversalGroup(
                  policy: OrderedTraversalPolicy(),
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: items.length + (canMore ? 1 : 0),
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (context, cardIdx) {
                      if (cardIdx == items.length) {
                        return _LoadMoreCard(
                          isLoading: loadingMore,
                          onTap: () => _loadMoreTmdb(tab.bucket),
                        );
                      }
                      final item = items[cardIdx];
                      return _SearchResultPosterCard(
                        item: item,
                        onArrowLeft: cardIdx == 0
                            ? () => _keyboardAnchorFocus.requestFocus()
                            : null,
                        onTap: () => _openItem(item),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSingleSourceGrid(FloxSearchBucket bucket) {
    final items = _itemsForBucket(bucket);
    final canMore = _canLoadMore(bucket);
    final loadingMore = (bucket == FloxSearchBucket.movies &&
            _loadingMoreMovies) ||
        (bucket == FloxSearchBucket.series && _loadingMoreSeries);

    if (items.isEmpty) {
      return Center(
        child: Text(
          _isSearchingNetwork
              ? 'Searching...'
              : 'No matches in ${_sourceTabs.firstWhere((t) => t.bucket == bucket).label} for "$_query".',
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 156,
        mainAxisExtent: 222,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
      ),
      itemCount: items.length + (canMore ? 1 : 0),
      itemBuilder: (context, idx) {
        if (idx == items.length) {
          return _LoadMoreCard(
            isLoading: loadingMore,
            onTap: () => _loadMoreTmdb(bucket),
          );
        }
        return _SearchResultPosterCard(
          item: items[idx],
          onArrowLeft: idx == 0
              ? () => _keyboardAnchorFocus.requestFocus()
              : null,
          onTap: () => _openItem(items[idx]),
        );
      },
    );
  }
}

class _SearchKeyTile extends StatefulWidget {
  final FocusNode? focusNode;
  final bool autofocus;
  final String label;
  final bool compact;
  final VoidCallback? onArrowRight;
  final VoidCallback onTap;

  const _SearchKeyTile({
    this.focusNode,
    this.autofocus = false,
    required this.label,
    this.compact = false,
    this.onArrowRight,
    required this.onTap,
  });

  @override
  State<_SearchKeyTile> createState() => _SearchKeyTileState();
}

class _SearchKeyTileState extends State<_SearchKeyTile> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (_, event) {
        final onArrowRight = widget.onArrowRight;
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.arrowRight &&
            onArrowRight != null) {
          onArrowRight();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      onTap: widget.onTap,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 90),
        scale: _focused ? 1.06 : 1.0,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          alignment: Alignment.center,
          padding: EdgeInsets.symmetric(
            horizontal: widget.compact ? 6 : 4,
            vertical: widget.compact ? 9 : 4,
          ),
          decoration: BoxDecoration(
            color: _focused ? const Color(0xFF1A2639) : const Color(0xEB141923),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: _focused ? const Color(0xFF00E5FF) : Colors.white24,
              width: _focused ? 2.5 : 1.4,
            ),
            boxShadow: _focused
                ? [
                    BoxShadow(
                      color: const Color(0xFF00E5FF).withValues(alpha: 0.45),
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: _focused ? const Color(0xFF00E5FF) : Colors.white,
              fontSize: widget.compact ? 12 : 14.5,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ),
    );
  }
}

class _SearchPillButton extends StatefulWidget {
  final FocusNode? focusNode;
  final IconData? icon;
  final String label;
  final bool selected;
  final bool compact;
  final VoidCallback? onArrowLeft;
  final VoidCallback onTap;

  const _SearchPillButton({
    this.focusNode,
    this.icon,
    required this.label,
    required this.selected,
    this.compact = false,
    this.onArrowLeft,
    required this.onTap,
  });

  @override
  State<_SearchPillButton> createState() => _SearchPillButtonState();
}

class _SearchPillButtonState extends State<_SearchPillButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: widget.focusNode,
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (_, event) {
        final onArrowLeft = widget.onArrowLeft;
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.arrowLeft &&
            onArrowLeft != null) {
          onArrowLeft();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      onTap: widget.onTap,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 95),
        scale: _focused ? 1.05 : 1.0,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 95),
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
                      ? const Color(0xFF00E5FF).withValues(alpha: 0.75)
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
                  size: 14,
                  color: _focused || widget.selected
                      ? const Color(0xFF00E5FF)
                      : Colors.white,
                ),
                const SizedBox(width: 6),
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
    );
  }
}

class _SearchResultPosterCard extends StatefulWidget {
  final FloxFederatedSearchItem item;
  final VoidCallback? onArrowLeft;
  final VoidCallback onTap;

  const _SearchResultPosterCard({
    required this.item,
    this.onArrowLeft,
    required this.onTap,
  });

  @override
  State<_SearchResultPosterCard> createState() =>
      _SearchResultPosterCardState();
}

class _SearchResultPosterCardState extends State<_SearchResultPosterCard> {
  bool _focused = false;
  Timer? _longPressTimer;
  bool _longPressTriggered = false;
  String? _resolvedTmdbPoster;
  bool _resolvingPoster = false;
  bool _primaryFailed = false;
  bool _fallbackFailed = false;

  @override
  void initState() {
    super.initState();
    _maybeResolvePoster();
  }

  @override
  void didUpdateWidget(covariant _SearchResultPosterCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id ||
        oldWidget.item.posterUrl != widget.item.posterUrl) {
      _resolvedTmdbPoster = null;
      _resolvingPoster = false;
      _primaryFailed = false;
      _fallbackFailed = false;
      _maybeResolvePoster();
    }
  }

  void _maybeResolvePoster() {
    final item = widget.item;
    final rawImg = item.posterUrl.isNotEmpty ? item.posterUrl : item.backdropUrl;
    final isMetahub = rawImg.contains('images.metahub.space');
    final needsWebUpgrade = kIsWeb && (rawImg.isEmpty || isMetahub);
    if (needsWebUpgrade || rawImg.isEmpty) {
      _triggerTmdbResolution();
    }
  }

  void _triggerTmdbResolution() {
    if (_resolvingPoster || _resolvedTmdbPoster != null) return;
    _resolvingPoster = true;
    final item = widget.item;
    unawaited(
      _TmdbPosterResolver.resolvePoster(
        imdbId: item.imdbId,
        title: item.title,
        year: item.year,
        mediaType: item.mediaType,
      ).then((url) {
        if (!mounted) return;
        setState(() {
          _resolvingPoster = false;
          _resolvedTmdbPoster = url ?? '';
        });
      }),
    );
  }

  @override
  void dispose() {
    _longPressTimer?.cancel();
    super.dispose();
  }

  void _openPosterActions() {
    final item = widget.item;
    final rec = item.mediaServerRecord;
    final id = rec != null
        ? (rec.imdbId.isNotEmpty ? rec.imdbId : rec.id)
        : (item.imdbId.isNotEmpty ? item.imdbId : item.id);
    final mediaType = rec != null
        ? (rec.mediaKind == 'series' ? 'series' : 'movie')
        : item.mediaType;
    final img = item.posterUrl.isNotEmpty ? item.posterUrl : item.backdropUrl;
    unawaited(
      showFloxPosterActionModal(
        context: context,
        item: FloxWatchlistItem(
          tmdbId: id,
          mediaType: mediaType,
          title: item.title,
          posterPath: img,
          releaseYear: item.year,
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
    final rawImg = item.posterUrl.isNotEmpty ? item.posterUrl : item.backdropUrl;
    final isMetahub = rawImg.contains('images.metahub.space');

    // On Web, prefer resolved TMDB w500 URL immediately instead of metahub.
    final String activeUrl;
    final resolvedPoster = _resolvedTmdbPoster;
    if (resolvedPoster != null && resolvedPoster.isNotEmpty) {
      activeUrl = resolvedPoster;
    } else if (kIsWeb && isMetahub) {
      activeUrl = '';
    } else if (_primaryFailed) {
      activeUrl = '';
    } else {
      activeUrl = rawImg;
    }

    final bool showFallbackCard = activeUrl.isEmpty;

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
              final onArrowLeft = widget.onArrowLeft;
              if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
                  onArrowLeft != null) {
                onArrowLeft();
                return KeyEventResult.handled;
              }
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
                          color: const Color(0xFF00E5FF).withValues(alpha: 0.42),
                          blurRadius: 14,
                        ),
                      ]
                    : null,
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (activeUrl.isNotEmpty && !showFallbackCard)
                    Image.network(
                      activeUrl,
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.medium,
                      webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
                      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                        if (wasSynchronouslyLoaded || frame != null) {
                          return child;
                        }
                        return const _PosterShimmerBox();
                      },
                      errorBuilder: (_, _, _) {
                        if (!_primaryFailed &&
                            activeUrl == rawImg &&
                            _resolvedTmdbPoster == null) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (!mounted) return;
                            setState(() => _primaryFailed = true);
                            _triggerTmdbResolution();
                          });
                          return const _PosterShimmerBox();
                        }
                        if (!_fallbackFailed) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) {
                              setState(() => _fallbackFailed = true);
                            }
                          });
                        }
                        return _StyledPosterFallback(item: item);
                      },
                    )
                  else if (_resolvingPoster)
                    const _PosterShimmerBox()
                  else
                    _StyledPosterFallback(item: item),

                  // Score + Source Badge Top-Left
                  Positioned(
                    top: 6,
                    left: 6,
                    right: 40,
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FloxScoreBadge(scoreText: item.rating),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xDE090B10),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: const Color(0xFF00E5FF)
                                  .withValues(alpha: 0.65),
                            ),
                          ),
                          child: Text(
                            item.sourceBadge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFF00E5FF),
                              fontSize: 9.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  Positioned(
                    top: 6,
                    right: 6,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FloxPosterMaturityOverlay(
                          mediaId: item.id,
                          isTv: item.mediaType == 'series',
                          fallbackRating:
                              ParentalControlService.instance.isAdultLabel(
                            item.meta,
                          )
                                  ? '18+'
                                  : null,
                        ),
                        const SizedBox(width: 4),
                        FloxPosterOverflowButton(
                          onTap: _openPosterActions,
                        ),
                      ],
                    ),
                  ),

              // Title & Meta Footer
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
                      colors: [Colors.transparent, Color(0xF0090B10)],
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
                      if (item.year.isNotEmpty || item.rating.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          [
                            if (item.year.isNotEmpty) item.year,
                            if (item.rating.isNotEmpty) '★ ${item.rating}',
                          ].join(' • '),
                          style: const TextStyle(
                            color: Color(0xFFFBBF24),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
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

class _LoadMoreCard extends StatefulWidget {
  final bool isLoading;
  final VoidCallback onTap;

  const _LoadMoreCard({
    required this.isLoading,
    required this.onTap,
  });

  @override
  State<_LoadMoreCard> createState() => _LoadMoreCardState();
}

class _LoadMoreCardState extends State<_LoadMoreCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      onFocusChange: (f) => setState(() => _focused = f),
      onTap: widget.onTap,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 100),
        scale: _focused ? 1.05 : 1.0,
        child: Container(
          width: 138,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _focused ? const Color(0xFF1A2639) : const Color(0xEB141923),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _focused ? const Color(0xFF00E5FF) : Colors.white24,
              width: _focused ? 2.5 : 1.5,
            ),
          ),
          child: widget.isLoading
              ? const CircularProgressIndicator(color: Color(0xFF00E5FF))
              : const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_circle_outline_rounded,
                        color: Color(0xFF00E5FF), size: 30),
                    SizedBox(height: 8),
                    Text(
                      'Load More',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}


class _TmdbPosterResolver {
  static final Map<String, String> _cache = {};
  static final Map<String, Future<String?>> _inFlight = {};

  static Future<String?> resolvePoster({
    required String imdbId,
    required String title,
    required String year,
    required String mediaType,
  }) async {
    final cleanImdb = imdbId.trim().toLowerCase();
    final normTitle = title.trim().toLowerCase();
    final cleanYear = year.trim();
    final key = cleanImdb.startsWith('tt')
        ? '$mediaType:$cleanImdb'
        : '$mediaType:ty:$normTitle:$cleanYear';

    final cached = _cache[key];
    if (cached != null) {
      return cached.isEmpty ? null : cached;
    }
    final pending = _inFlight[key];
    if (pending != null) return pending;

    final future = _fetchFromTmdb(
      imdbId: cleanImdb,
      title: title.trim(),
      year: cleanYear,
      mediaType: mediaType,
    ).then((url) {
      _cache[key] = url ?? '';
      _inFlight.remove(key);
      return url;
    }).catchError((_) {
      _cache[key] = '';
      _inFlight.remove(key);
      return null;
    });

    _inFlight[key] = future;
    return future;
  }

  static Future<String?> _fetchFromTmdb({
    required String imdbId,
    required String title,
    required String year,
    required String mediaType,
  }) async {
    final apiKey = FloxSettingsStore.tmdbApiKey.trim();
    if (apiKey.isEmpty) return null;

    // 1. Exact IMDb ID lookup via /3/find/{imdb_id}
    if (imdbId.startsWith('tt')) {
      try {
        final req = FloxIptvIngestionService.buildTmdbRequest(
          '/3/find/$imdbId',
          queryParameters: const {'external_source': 'imdb_id'},
          apiKeyOrToken: apiKey,
        );
        final res = await FloxIptvIngestionService.resilientGet(
          req.uri.toString(),
          extraHeaders: req.headers,
          timeout: const Duration(seconds: 6),
        );
        if (res.statusCode == 200) {
          final decoded =
              jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
          if (decoded is Map) {
            final primaryKey =
                mediaType == 'series' ? 'tv_results' : 'movie_results';
            final secondaryKey =
                mediaType == 'series' ? 'movie_results' : 'tv_results';
            for (final k in [primaryKey, secondaryKey]) {
              final list = (decoded[k] as List?) ?? const [];
              for (final r in list) {
                if (r is Map) {
                  final p = (r['poster_path'] ?? '').toString().trim();
                  if (p.isNotEmpty) {
                    return 'https://image.tmdb.org/t/p/w500$p';
                  }
                }
              }
            }
          }
        }
      } catch (_) {}
    }

    // 2. Title + release year fallback via /3/search/movie or /3/search/tv
    if (title.isEmpty) return null;
    try {
      final isTv = mediaType == 'series';
      final qp = <String, String>{
        'query': title,
        'include_adult':
            ParentalControlService.instance.isAdultUnlocked ? 'true' : 'false',
        'language': 'en-US',
      };
      if (year.length == 4 && int.tryParse(year) != null) {
        qp[isTv ? 'first_air_date_year' : 'primary_release_year'] = year;
      }
      final req = FloxIptvIngestionService.buildTmdbRequest(
        isTv ? '/3/search/tv' : '/3/search/movie',
        queryParameters: qp,
        apiKeyOrToken: apiKey,
      );
      final res = await FloxIptvIngestionService.resilientGet(
        req.uri.toString(),
        extraHeaders: req.headers,
        timeout: const Duration(seconds: 6),
      );
      if (res.statusCode == 200) {
        final decoded =
            jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
        final list =
            (decoded is Map ? decoded['results'] as List? : null) ?? const [];
        for (final r in list) {
          if (r is Map) {
            final p = (r['poster_path'] ?? '').toString().trim();
            if (p.isNotEmpty) {
              return 'https://image.tmdb.org/t/p/w500$p';
            }
          }
        }
      }
    } catch (_) {}

    return null;
  }
}

class _PosterShimmerBox extends StatefulWidget {
  const _PosterShimmerBox();

  @override
  State<_PosterShimmerBox> createState() => _PosterShimmerBoxState();
}

class _PosterShimmerBoxState extends State<_PosterShimmerBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final t = _ctrl.value;
        return Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.lerp(const Color(0xFF101624), const Color(0xFF1B2438), t) ??
                    const Color(0xFF101624),
                Color.lerp(const Color(0xFF172033), const Color(0xFF0E1420), t) ??
                    const Color(0xFF172033),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StyledPosterFallback extends StatelessWidget {
  final FloxFederatedSearchItem item;

  const _StyledPosterFallback({required this.item});

  @override
  Widget build(BuildContext context) {
    final badge = item.mediaType == 'series' ? 'SERIES' : 'MOVIE';
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF161F33), Color(0xFF0B0F19)],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(10, 36, 10, 56),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFF00E5FF).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: const Color(0xFF00E5FF).withValues(alpha: 0.4),
              ),
            ),
            child: Text(
              badge,
              style: const TextStyle(
                color: Color(0xFF00E5FF),
                fontSize: 9.5,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.6,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            item.title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w800,
              height: 1.2,
            ),
          ),
          if (item.year.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              item.year,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.58),
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
