import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'details_screen.dart';
import 'flox_typography.dart';
import 'player_screen.dart';
import 'profile_storage.dart';
import 'tv_focus.dart';

enum SearchResultKind { movie, series, iptv }

class SearchMediaEntry {
  final String id;
  final String title;
  final String rating;
  final String maturity;
  final String meta;
  final String synopsis;
  final String backdropUrl;
  final SearchResultKind kind;
  final String? streamUrl;
  final bool isRestricted;

  const SearchMediaEntry({
    required this.id,
    required this.title,
    required this.rating,
    this.maturity = 'NR',
    required this.meta,
    required this.synopsis,
    required this.backdropUrl,
    required this.kind,
    this.streamUrl,
    this.isRestricted = false,
  });

  String get mediaTypeArg => kind == SearchResultKind.series ? 'series' : 'movie';
}

class FloxSearchScreen extends StatefulWidget {
  const FloxSearchScreen({super.key});

  @override
  State<FloxSearchScreen> createState() => _FloxSearchScreenState();
}

class _FloxSearchScreenState extends State<FloxSearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchInputFocusNode =
      FocusNode(debugLabel: 'search_input');
  final FocusNode _firstTabFocusNode =
      FocusNode(debugLabel: 'search_first_tab');
  Timer? _debounce;

  FloxProfile? _activeProfile;
  String _query = '';
  String _selectedTab = 'All'; // All, Movies, Series, IPTV
  bool _isSearching = false;
  List<SearchMediaEntry> _results = [];

  static const List<String> _tabs = ['All', 'Movies', 'Series', 'IPTV'];

  // Lightweight live/IPTV sample entries searchable immediately alongside Cinemeta
  static const List<SearchMediaEntry> _iptvCatalog = [
    SearchMediaEntry(
      id: 'iptv-nasa',
      title: 'NASA TV Public Live',
      rating: '',
      maturity: 'G',
      meta: 'IPTV • Live • Space & Science',
      synopsis: 'Live spaceflight coverage, ISS views, and science programming.',
      backdropUrl: '',
      kind: SearchResultKind.iptv,
      streamUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4',
    ),
    SearchMediaEntry(
      id: 'iptv-sports-hd',
      title: 'FLOX Sports & Highlights Live',
      rating: '',
      maturity: 'PG',
      meta: 'IPTV • Live • Sports',
      synopsis: 'Live sports highlights, match recaps, and studio feeds.',
      backdropUrl: '',
      kind: SearchResultKind.iptv,
      streamUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerEscapes.mp4',
    ),
    SearchMediaEntry(
      id: 'iptv-cinema-247',
      title: 'FLOX Cinema 24/7',
      rating: '',
      maturity: 'PG-13',
      meta: 'IPTV • Live • Movies',
      synopsis: 'Continuous widescreen movie stream channel.',
      backdropUrl: '',
      kind: SearchResultKind.iptv,
      streamUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerFun.mp4',
    ),
  ];

  bool get _canAccessRestricted => _activeProfile?.canAccessAdultGenres ?? false;

  @override
  void initState() {
    super.initState();
    FloxTvBackCoordinator.register(_handleSearchInnerBack);
    _loadProfile();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_searchInputFocusNode.canRequestFocus) {
        _searchInputFocusNode.requestFocus();
      } else if (_firstTabFocusNode.canRequestFocus) {
        _firstTabFocusNode.requestFocus();
      }
    });
  }

  bool _handleSearchInnerBack() {
    if (!mounted) return false;
    final kbOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (kbOpen || _searchInputFocusNode.hasFocus) {
      SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
      _searchInputFocusNode.unfocus();
      if (_firstTabFocusNode.canRequestFocus) {
        _firstTabFocusNode.requestFocus();
      }
      return true;
    }
    if (_query.isNotEmpty || _selectedTab != 'All') {
      _debounce?.cancel();
      _searchController.clear();
      setState(() {
        _query = '';
        _selectedTab = 'All';
        _results = [];
        _isSearching = false;
      });
      if (_searchInputFocusNode.canRequestFocus) {
        _searchInputFocusNode.requestFocus();
      }
      return true;
    }
    return false;
  }

  Future<void> _loadProfile() async {
    final profile = await FloxProfileStorage.getActiveProfile();
    if (mounted) {
      setState(() => _activeProfile = profile);
    }
  }

  @override
  void dispose() {
    FloxTvBackCoordinator.unregister(_handleSearchInnerBack);
    _debounce?.cancel();
    _searchController.dispose();
    _searchInputFocusNode.dispose();
    _firstTabFocusNode.dispose();
    super.dispose();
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

    final combined = '${genres.join(' ')} $name $synopsis'.toLowerCase();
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

  void _onQueryChanged(String value) {
    final trimmed = value.trim();
    _debounce?.cancel();

    setState(() {
      _query = trimmed;
      if (trimmed.isEmpty) {
        _results = [];
        _isSearching = false;
      } else {
        _isSearching = true;
      }
    });

    if (trimmed.isEmpty) return;

    _debounce = Timer(const Duration(milliseconds: 260), () {
      _runDynamicSearch(trimmed);
    });
  }

  Future<void> _runDynamicSearch(String query) async {
    final encoded = Uri.encodeComponent(query);
    final movieUri =
        Uri.parse('https://v3-cinemeta.strem.io/catalog/movie/search=$encoded.json');
    final seriesUri =
        Uri.parse('https://v3-cinemeta.strem.io/catalog/series/search=$encoded.json');

    final lowerQ = query.toLowerCase();
    final iptvMatches = _iptvCatalog.where((ch) {
      final matchesText = ch.title.toLowerCase().contains(lowerQ) ||
          ch.meta.toLowerCase().contains(lowerQ) ||
          ch.synopsis.toLowerCase().contains(lowerQ);
      if (!matchesText) return false;
      if (!_canAccessRestricted && ch.isRestricted) return false;
      return true;
    }).toList();

    List<SearchMediaEntry> parseCinemeta(
      String body,
      SearchResultKind kind,
    ) {
      final isSeries = kind == SearchResultKind.series;
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      final metas = (decoded['metas'] as List?) ?? [];

      final out = <SearchMediaEntry>[];
      for (final raw in metas.take(24)) {
        if (raw is! Map) continue;
        final m = Map<String, dynamic>.from(raw);
        final id = (m['id'] ?? '').toString();
        final name = (m['name'] ?? 'Untitled').toString();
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
          name: name,
          synopsis: synopsis,
          isSeries: isSeries,
        );
        final restricted = _containsRestrictedKeyword(name) ||
            _containsRestrictedKeyword(synopsis) ||
            genresList.any((g) => _containsRestrictedKeyword(g));

        if (!_canAccessRestricted && restricted) continue;

        final metaLine = [
          isSeries ? 'Series' : 'Film',
          maturity,
          if (genres.isNotEmpty) genres,
          if (year.isNotEmpty) year,
        ].join(' • ');

        final backdrop = (m['background'] ??
                Uri.https(
                  'images.metahub.space',
                  '/background/medium/$id/img',
                ).toString())
            .toString();

        out.add(
          SearchMediaEntry(
            id: id,
            title: name,
            rating: rating,
            maturity: maturity,
            meta: metaLine,
            synopsis: synopsis,
            backdropUrl: backdrop,
            kind: kind,
            isRestricted: restricted,
          ),
        );
      }
      return out;
    }

    final collected = <SearchMediaEntry>[];

    try {
      final responses = await Future.wait([
        http.get(movieUri).timeout(const Duration(seconds: 6)),
        http.get(seriesUri).timeout(const Duration(seconds: 6)),
      ]);

      if (responses[0].statusCode == 200) {
        collected.addAll(parseCinemeta(responses[0].body, SearchResultKind.movie));
      }
      if (responses[1].statusCode == 200) {
        collected.addAll(parseCinemeta(responses[1].body, SearchResultKind.series));
      }
    } catch (_) {}

    collected.addAll(iptvMatches);

    if (!mounted || _query != query) return;
    setState(() {
      _results = collected;
      _isSearching = false;
    });
  }

  void _openEntry(SearchMediaEntry item) {
    if (item.kind == SearchResultKind.iptv && item.streamUrl != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => FloxPlayerScreen(
            title: item.title,
            subtitle: item.meta,
            streamUrl: item.streamUrl!,
            mediaId: item.id,
            mediaType: 'iptv',
          ),
        ),
      );
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxDetailsScreen(
          mediaId: item.id,
          mediaType: item.mediaTypeArg,
          initialTitle: item.title,
          initialMeta: item.meta,
          initialSynopsis: item.synopsis,
          initialBackdropUrl: item.backdropUrl,
          initialRating: item.rating,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visibleResults = _results.where((item) {
      if (_selectedTab == 'Movies') return item.kind == SearchResultKind.movie;
      if (_selectedTab == 'Series') return item.kind == SearchResultKind.series;
      if (_selectedTab == 'IPTV') return item.kind == SearchResultKind.iptv;
      return true;
    }).toList();

    return Scaffold(
      backgroundColor: const Color(0xFF090B10),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(36, 76, 36, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text(
                    'Search',
                    style: TextStyle(
                      fontSize: FloxTypography.screenTitleSize,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF131824),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Text(
                      _query.isEmpty
                          ? 'Type a word to search'
                          : '${visibleResults.length} results for "$_query"',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.65),
                        fontSize: FloxTypography.subtitleSize,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Keyboard Search Input
              Focus(
                canRequestFocus: false,
                onKeyEvent: (node, event) {
                  if (event is! KeyDownEvent) return KeyEventResult.ignored;
                  if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                    SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
                    if (_firstTabFocusNode.canRequestFocus) {
                      _firstTabFocusNode.requestFocus();
                    } else {
                      FocusScope.of(context)
                          .focusInDirection(TraversalDirection.down);
                    }
                    return KeyEventResult.handled;
                  }
                  if (isTvBackKey(event.logicalKey)) {
                    SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
                    FocusScope.of(context).unfocus();
                    if (_firstTabFocusNode.canRequestFocus) {
                      _firstTabFocusNode.requestFocus();
                    }
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: TextField(
                  controller: _searchController,
                  focusNode: _searchInputFocusNode,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) {
                    SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
                    if (_firstTabFocusNode.canRequestFocus) {
                      _firstTabFocusNode.requestFocus();
                    }
                  },
                  onChanged: _onQueryChanged,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: FloxTypography.sectionHeaderSize,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Search movies, series, or IPTV channels...',
                    hintStyle: TextStyle(
                      color: Colors.white.withValues(alpha: 0.38),
                      fontSize: FloxTypography.sectionHeaderSize,
                    ),
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      color: Color(0xFFF43F5E),
                      size: 22,
                    ),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            icon: const Icon(
                              Icons.clear_rounded,
                              color: Colors.white70,
                            ),
                            onPressed: () {
                              _searchController.clear();
                              _onQueryChanged('');
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: const Color(0xFF131824),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 16,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Colors.white12),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(
                        color: Color(0xFFF43F5E),
                        width: 1.8,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Type Filter Chips
              SizedBox(
                height: 36,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _tabs.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final tab = _tabs[index];
                    final active = _selectedTab == tab;
                    return FloxTvFocusable(
                      focusNode: index == 0 ? _firstTabFocusNode : null,
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => setState(() => _selectedTab = tab),
                      builder: (context, focused) => AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: active
                              ? const Color(0xFFF43F5E)
                              : (focused
                                  ? kFloxTvFocusFill
                                  : const Color(0xFF131824)),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: focused
                                ? kFloxTvAccent
                                : (active
                                    ? const Color(0xFFF43F5E)
                                    : Colors.white12),
                            width: focused ? 2.0 : 1.0,
                          ),
                        ),
                        child: Text(
                          tab,
                          style: TextStyle(
                            color: active || focused
                                ? Colors.white
                                : Colors.white70,
                            fontSize: FloxTypography.bodyTitleSize,
                            fontWeight: active || focused
                                ? FontWeight.w800
                                : FontWeight.w600,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 18),

              if (_isSearching)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: LinearProgressIndicator(
                    color: Color(0xFFF43F5E),
                    backgroundColor: Colors.white10,
                  ),
                ),

              Expanded(
                child: _query.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.keyboard_rounded,
                              size: 46,
                              color: Colors.white.withValues(alpha: 0.25),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Start typing at least one word using your keyboard',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.6),
                                fontSize: FloxTypography.sectionHeaderSize,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      )
                    : visibleResults.isEmpty && !_isSearching
                        ? Center(
                            child: Text(
                              'No matching titles or channels for "$_query".',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.55),
                                fontSize: FloxTypography.sectionHeaderSize,
                              ),
                            ),
                          )
                        : GridView.builder(
                            clipBehavior: Clip.none,
                            padding: const EdgeInsets.all(6),
                            gridDelegate:
                                const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 310,
                              mainAxisSpacing: 16,
                              crossAxisSpacing: 16,
                              childAspectRatio: 16 / 10,
                            ),
                            itemCount: visibleResults.length,
                            itemBuilder: (context, index) {
                              final item = visibleResults[index];
                              return _SearchResultCard(
                                item: item,
                                onTap: () => _openEntry(item),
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

class _SearchResultCard extends StatefulWidget {
  final SearchMediaEntry item;
  final VoidCallback onTap;

  const _SearchResultCard({
    required this.item,
    required this.onTap,
  });

  @override
  State<_SearchResultCard> createState() => _SearchResultCardState();
}

class _SearchResultCardState extends State<_SearchResultCard> {
  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      borderRadius: BorderRadius.circular(14),
      scaleOnFocus: 1.07,
      onTap: widget.onTap,
      builder: (context, isFocused) => AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: const Color(0xFF141824),
          border: Border.all(
            color: isFocused ? kFloxTvAccent : Colors.white12,
            width: isFocused ? 2.2 : 1.0,
          ),
        ),
        child: Stack(
              fit: StackFit.expand,
              children: [
                if (widget.item.backdropUrl.isNotEmpty)
                  Image.network(
                    widget.item.backdropUrl,
                    fit: BoxFit.cover,
                    webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
                    errorBuilder: (_, __, ___) => Container(
                      color: const Color(0xFF1A2030),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.search_rounded,
                        color: Colors.white24,
                        size: 34,
                      ),
                    ),
                  )
                else
                  Container(
                    color: const Color(0xFF1A2030),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.live_tv_rounded,
                      color: Color(0xFF38BDF8),
                      size: 36,
                    ),
                  ),
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0.35, 1.0],
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.92),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: FloxTypography.sectionHeaderSize,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              widget.item.maturity,
                              style: const TextStyle(
                                color: Color(0xFFFDE68A),
                                fontSize: FloxTypography.badgeSize,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 7),
                          if (widget.item.rating.isNotEmpty) ...[
                            const Icon(
                              Icons.star_rounded,
                              color: Color(0xFFFBBF24),
                              size: 13,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              widget.item.rating,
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
                              widget.item.meta,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.65),
                                fontSize: FloxTypography.subtitleSize,
                              ),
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
    );
  }
}