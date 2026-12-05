import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'details_screen.dart';
import 'flox_services_rail.dart';
import 'flox_typography.dart';
import 'profile_storage.dart';
import 'tv_focus.dart';

class _DiscoverCollection {
  final String label;
  final String mediaType; // 'movie' or 'series'
  final String? genre;
  final bool isRestricted;

  const _DiscoverCollection({
    required this.label,
    required this.mediaType,
    this.genre,
    this.isRestricted = false,
  });
}

class _DiscoverEntry {
  final String id;
  final String mediaType;
  final String title;
  final String rating;
  final String maturity;
  final String meta;
  final String synopsis;
  final String backdropUrl;
  final bool isRestricted;

  const _DiscoverEntry({
    required this.id,
    required this.mediaType,
    required this.title,
    required this.rating,
    this.maturity = 'NR',
    required this.meta,
    required this.synopsis,
    required this.backdropUrl,
    this.isRestricted = false,
  });
}

class FloxDiscoverScreen extends StatefulWidget {
  const FloxDiscoverScreen({super.key});

  @override
  State<FloxDiscoverScreen> createState() => _FloxDiscoverScreenState();
}

class _FloxDiscoverScreenState extends State<FloxDiscoverScreen> {
  static const List<_DiscoverCollection> _baseCollections = [
    _DiscoverCollection(label: 'Trending Movies', mediaType: 'movie'),
    _DiscoverCollection(label: 'Trending Series', mediaType: 'series'),
    _DiscoverCollection(
      label: 'Sci-Fi & Action',
      mediaType: 'movie',
      genre: 'Sci-Fi',
    ),
    _DiscoverCollection(
      label: 'Drama Series',
      mediaType: 'series',
      genre: 'Drama',
    ),
    _DiscoverCollection(
      label: 'Animation',
      mediaType: 'movie',
      genre: 'Animation',
    ),
    _DiscoverCollection(
      label: 'Crime & Mystery',
      mediaType: 'series',
      genre: 'Crime',
    ),
  ];

  static const List<_DiscoverCollection> _restrictedCollections = [
    _DiscoverCollection(
      label: 'Romance',
      mediaType: 'movie',
      genre: 'Romance',
      isRestricted: true,
    ),
    _DiscoverCollection(
      label: 'Adult',
      mediaType: 'movie',
      genre: 'Adult',
      isRestricted: true,
    ),
    _DiscoverCollection(
      label: 'Erotic',
      mediaType: 'movie',
      genre: 'Erotic',
      isRestricted: true,
    ),
  ];

  FloxProfile? _activeProfile;
  int _selectedIndex = 0;
  bool _isLoading = true;
  List<_DiscoverEntry> _items = [];
  final Map<String, List<_DiscoverEntry>> _cache = {};
  final FocusNode _firstCollectionNode =
      FocusNode(debugLabel: 'discover_first_collection');
  final ScrollController _gridScrollCtrl = ScrollController();

  bool _handleDiscoverInnerBack() {
    if (!mounted) return false;
    final scrolled = _gridScrollCtrl.hasClients && _gridScrollCtrl.offset > 24;
    if (scrolled) {
      _gridScrollCtrl.animateTo(
        0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _firstCollectionNode.canRequestFocus) {
          _firstCollectionNode.requestFocus();
        }
      });
      return true;
    }
    if (_selectedIndex != 0) {
      _loadCollection(0);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _firstCollectionNode.canRequestFocus) {
          _firstCollectionNode.requestFocus();
        }
      });
      return true;
    }
    return false;
  }

  bool get _canAccessRestricted => _activeProfile?.canAccessAdultGenres ?? false;

  bool get _needsPinToUnlockRestricted {
    final p = _activeProfile;
    if (p == null || p.role == ProfileRole.kid) return false;
    return p.hasPin && !p.isAdultUnlocked;
  }

  List<_DiscoverCollection> get _visibleCollections {
    if (_activeProfile?.role == ProfileRole.kid) {
      return _baseCollections;
    }
    return [..._baseCollections, ..._restrictedCollections];
  }

  @override
  void initState() {
    super.initState();
    FloxTvBackCoordinator.register(_handleDiscoverInnerBack);
    _initAndLoad();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _firstCollectionNode.canRequestFocus) {
        _firstCollectionNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    FloxTvBackCoordinator.unregister(_handleDiscoverInnerBack);
    _gridScrollCtrl.dispose();
    _firstCollectionNode.dispose();
    super.dispose();
  }

  Future<void> _initAndLoad() async {
    final profile = await FloxProfileStorage.getActiveProfile();
    if (!mounted) return;
    setState(() => _activeProfile = profile);
    await _loadCollection(0);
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
    required String collectionLabel,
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

    final combined =
        '$collectionLabel ${genres.join(' ')} $name $synopsis'.toLowerCase();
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

  Future<bool> _promptUnlockWithPin() async {
    final profile = _activeProfile;
    if (profile == null || !profile.hasPin) return true;

    final controller = TextEditingController();
    String? errorText;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            backgroundColor: const Color(0xFF131824),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: Colors.white12),
            ),
            title: Text(
              'PIN Required — ${profile.name}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: FloxTypography.sectionHeaderSize,
                fontWeight: FontWeight.w800,
              ),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Enter PIN to unlock Romance, Adult & Erotic collections.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: FloxTypography.bodyTitleSize,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  autofocus: true,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white, fontSize: FloxTypography.sectionHeaderSize),
                  decoration: InputDecoration(
                    hintText: 'Enter profile PIN',
                    hintStyle: TextStyle(
                      color: Colors.white.withValues(alpha: 0.35),
                    ),
                    errorText: errorText,
                    filled: true,
                    fillColor: const Color(0xFF090B10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Colors.white12),
                    ),
                  ),
                  onSubmitted: (_) {
                    if (controller.text.trim() == profile.pin!.trim()) {
                      Navigator.pop(ctx, true);
                    } else {
                      setDialogState(() => errorText = 'Incorrect PIN');
                    }
                  },
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text(
                  'Cancel',
                  style: TextStyle(color: Colors.white70),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFF43F5E),
                  foregroundColor: Colors.white,
                ),
                onPressed: () {
                  if (controller.text.trim() == profile.pin!.trim()) {
                    Navigator.pop(ctx, true);
                  } else {
                    setDialogState(() => errorText = 'Incorrect PIN');
                  }
                },
                child: const Text(
                  'Unlock',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          );
        },
      ),
    );

    if (ok == true) {
      await FloxProfileStorage.setAdultUnlocked(profile.id, true);
      final refreshed = await FloxProfileStorage.getActiveProfile();
      if (mounted) {
        setState(() => _activeProfile = refreshed);
      }
      return true;
    }
    return false;
  }

  List<_DiscoverEntry> _applyProfileFilter(List<_DiscoverEntry> raw) {
    if (_canAccessRestricted) return raw;
    return raw.where((e) => !e.isRestricted).toList();
  }

  Future<void> _loadCollection(int index) async {
    final cols = _visibleCollections;
    if (index < 0 || index >= cols.length) return;
    final col = cols[index];

    if (col.isRestricted) {
      if (_activeProfile?.role == ProfileRole.kid) return;
      if (!_canAccessRestricted) {
        final unlocked = await _promptUnlockWithPin();
        if (!unlocked) return;
      }
    }

    final cacheKey = '${col.mediaType}:${col.genre ?? col.label}';
    if (_cache.containsKey(cacheKey)) {
      setState(() {
        _selectedIndex = index;
        _items = _applyProfileFilter(_cache[cacheKey]!);
        _isLoading = false;
      });
      return;
    }

    setState(() {
      _selectedIndex = index;
      _isLoading = true;
    });

    try {
      final uri = col.genre != null
          ? Uri.https(
              'v3-cinemeta.strem.io',
              '/catalog/${col.mediaType}/top/genre=${col.genre}.json',
            )
          : Uri.https(
              'v3-cinemeta.strem.io',
              '/catalog/${col.mediaType}/top.json',
            );

      final res = await http.get(uri).timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        final metas = (decoded['metas'] as List?) ?? [];
        final isSeries = col.mediaType == 'series';

        final parsed = metas.take(30).map((raw) {
          final m = raw as Map<String, dynamic>;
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
            collectionLabel: col.label,
            name: name,
            synopsis: synopsis,
            isSeries: isSeries,
          );
          final restricted = col.isRestricted ||
              genresList.any((g) => _containsRestrictedKeyword(g)) ||
              _containsRestrictedKeyword(name) ||
              _containsRestrictedKeyword(synopsis);

          final metaLine = [
            isSeries ? 'Series' : 'Film',
            maturity,
            if (genres.isNotEmpty) genres,
            if (year.isNotEmpty) year,
          ].join(' • ');

          return _DiscoverEntry(
            id: id,
            mediaType: col.mediaType,
            title: name,
            rating: rating,
            maturity: maturity,
            meta: metaLine,
            synopsis: synopsis,
            backdropUrl: (m['background'] ??
                    Uri.https(
                      'images.metahub.space',
                      '/background/medium/$id/img',
                    ).toString())
                .toString(),
            isRestricted: restricted,
          );
        }).toList();

        _cache[cacheKey] = parsed;
        if (mounted) {
          setState(() {
            _items = _applyProfileFilter(parsed);
            _isLoading = false;
          });
        }
        return;
      }
    } catch (_) {}

    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  void _openDetails(_DiscoverEntry item) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxDetailsScreen(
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

  @override
  Widget build(BuildContext context) {
    final cols = _visibleCollections;
    final activeCol = cols[_selectedIndex.clamp(0, cols.length - 1)];

    return Scaffold(
      backgroundColor: const Color(0xFF090B10),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(36, 68, 36, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
                      '${_items.length} titles • ${activeCol.label}',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.65),
                        fontSize: FloxTypography.subtitleSize,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const FloxServicesRailSection(
                headerPadding: EdgeInsets.zero,
                listPadding: EdgeInsets.symmetric(vertical: 8),
              ),
              const SizedBox(height: 12),
              const Text(
                'Genres',
                style: TextStyle(
                  fontSize: FloxTypography.sectionHeaderSize,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 8),

              SizedBox(
                height: 38,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: cols.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final col = cols[index];
                    final active = _selectedIndex == index;
                    final showLock =
                        col.isRestricted && _needsPinToUnlockRestricted;

                    return FloxTvFocusable(
                      focusNode: index == 0 ? _firstCollectionNode : null,
                      autofocus: index == 0,
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => _loadCollection(index),
                      builder: (context, focused) => AnimatedContainer(
                        duration: const Duration(milliseconds: 70),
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
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (showLock) ...[
                              const Icon(
                                Icons.lock_outline_rounded,
                                size: 13,
                                color: Color(0xFFFBBF24),
                              ),
                              const SizedBox(width: 5),
                            ],
                            Text(
                              col.label,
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
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 18),

              Expanded(
                child: _isLoading
                    ? const Center(
                        child: CircularProgressIndicator(
                          color: Color(0xFFF43F5E),
                        ),
                      )
                    : GridView.builder(
                        controller: _gridScrollCtrl,
                        clipBehavior: Clip.none,
                        padding: const EdgeInsets.all(6),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 310,
                          mainAxisSpacing: 16,
                          crossAxisSpacing: 16,
                          childAspectRatio: 16 / 10,
                        ),
                        itemCount: _items.length,
                        itemBuilder: (context, index) {
                          final item = _items[index];
                          return _DiscoverCard(
                            item: item,
                            onTap: () => _openDetails(item),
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

class _DiscoverCard extends StatefulWidget {
  final _DiscoverEntry item;
  final VoidCallback onTap;

  const _DiscoverCard({
    required this.item,
    required this.onTap,
  });

  @override
  State<_DiscoverCard> createState() => _DiscoverCardState();
}

class _DiscoverCardState extends State<_DiscoverCard> {
  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      borderRadius: BorderRadius.circular(14),
      scaleOnFocus: 1.07,
      onTap: widget.onTap,
      builder: (context, isFocused) => AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        curve: Curves.easeOut,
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
                        Icons.explore_outlined,
                        color: Colors.white24,
                        size: 34,
                      ),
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