import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'details_screen.dart';
import 'flox_typography.dart';
import 'profile_storage.dart';
import 'services/parental_control_service.dart';
import 'tv_focus.dart';
import 'widgets/flox_poster_artwork.dart';
import 'widgets/flox_quick_filter_chips.dart';

class MovieCatalogEntry {
  final String id;
  final String title;
  final String rating;
  final String maturity;
  final String meta;
  final String synopsis;
  final String backdropUrl;
  final String? trailerYoutubeId;
  final bool isRestrictedGenre;

  const MovieCatalogEntry({
    required this.id,
    required this.title,
    required this.rating,
    this.maturity = 'NR',
    required this.meta,
    required this.synopsis,
    required this.backdropUrl,
    this.trailerYoutubeId,
    this.isRestrictedGenre = false,
  });
}

class FloxMoviesScreen extends StatefulWidget {
  const FloxMoviesScreen({super.key});

  @override
  State<FloxMoviesScreen> createState() => _FloxMoviesScreenState();
}

class _FloxMoviesScreenState extends State<FloxMoviesScreen> {
  static const List<String> _baseFilters = [
    'Popular',
    'New Releases',
    'Top Rated',
    'Action',
    'Sci-Fi',
    'Thriller',
    'Comedy',
    'Drama',
    'Animation',
    'Horror',
  ];

  static const List<String> _restrictedFilters = [
    'Romance',
    'Adult',
    'Erotic',
  ];

  FloxProfile? _activeProfile;
  String selectedFilter = 'Popular';
  bool isLoading = true;
  List<MovieCatalogEntry> movies = [];
  final Map<String, List<MovieCatalogEntry>> _cache = {};

  bool get _canAccessRestricted => ParentalControlService.instance.isAdultUnlocked;

  bool get _needsPinToUnlockRestricted {
    final p = _activeProfile;
    if (p == null || p.role == ProfileRole.kid) return false;
    return p.hasPin && !ParentalControlService.instance.isAdultUnlocked;
  }

  List<String> get visibleFilters {
    if (!ParentalControlService.instance.isAdultUnlocked) {
      if (_activeProfile?.role == ProfileRole.kid) {
        return _baseFilters;
      }
      return [..._baseFilters, 'Romance'];
    }
    return [..._baseFilters, ..._restrictedFilters];
  }

  bool _containsRestrictedKeyword(String text) {
    final lower = text.toLowerCase();
    return lower.contains('romance') ||
        lower.contains('adult') ||
        lower.contains('erotic') ||
        lower.contains('xxx') ||
        lower.contains('nsfw');
  }

  String _inferMovieMaturity({
    required Map<String, dynamic> rawMeta,
    required List<String> genres,
    required String filter,
    required String name,
    required String synopsis,
    bool isSeries = false,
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
        '$filter ${genres.join(' ')} $name $synopsis'.toLowerCase();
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

  @override
  void initState() {
    super.initState();
    _initProfileAndLoad();
  }

  Future<void> _initProfileAndLoad() async {
    final profile = await FloxProfileStorage.getActiveProfile();
    if (!mounted) return;

    String initialFilter = selectedFilter;
    if (profile != null &&
        !profile.canAccessAdultGenres &&
        _restrictedFilters.contains(initialFilter)) {
      initialFilter = 'Popular';
    }

    setState(() {
      _activeProfile = profile;
      selectedFilter = initialFilter;
    });

    await _loadMoviesForFilter(initialFilter);
  }

  Future<bool> _promptUnlockRestrictedWithPin() async {
    final profile = _activeProfile;
    if (profile == null || !profile.hasPin) return true;

    final controller = TextEditingController();
    String? errorText;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => PopScope(
        canPop: true,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
              if (FloxTvBackCoordinator.tryDismissActiveTextInput(ctx)) {
                return KeyEventResult.handled;
              }
              Navigator.pop(ctx, false);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: StatefulBuilder(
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
                      'Enter PIN to unlock Romance, Adult & Erotic filters.',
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
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: FloxTypography.sectionHeaderSize,
                      ),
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
        ),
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

  Future<void> _onFilterSelected(String filter) async {
    final isRestricted = _restrictedFilters.contains(filter);
    if (isRestricted) {
      if (_activeProfile?.role == ProfileRole.kid) return;
      if (!_canAccessRestricted) {
        final unlocked = await _promptUnlockRestrictedWithPin();
        if (!unlocked) return;
      }
    }
    await _loadMoviesForFilter(filter);
  }

  List<MovieCatalogEntry> _applyProfileFilter(List<MovieCatalogEntry> rawList) {
    if (_canAccessRestricted) return rawList;
    return rawList.where((m) => !m.isRestrictedGenre).toList();
  }

  Future<void> _loadMoviesForFilter(String filter) async {
    if (_cache.containsKey(filter)) {
      final filtered = _applyProfileFilter(_cache[filter]!);
      setState(() {
        selectedFilter = filter;
        movies = filtered;
        isLoading = false;
      });
      return;
    }

    setState(() {
      selectedFilter = filter;
      isLoading = true;
    });

    try {
      final Uri uri;
      if (filter == 'Popular') {
        uri = Uri.https('v3-cinemeta.strem.io', '/catalog/movie/top.json');
      } else if (filter == 'New Releases') {
        uri = Uri.https('v3-cinemeta.strem.io', '/catalog/movie/year.json');
      } else if (filter == 'Top Rated') {
        uri = Uri.https(
          'v3-cinemeta.strem.io',
          '/catalog/movie/imdbRating.json',
        );
      } else {
        uri = Uri.https(
          'v3-cinemeta.strem.io',
          '/catalog/movie/top/genre=$filter.json',
        );
      }

      final res = await http.get(uri).timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        final metas = (decoded['metas'] as List?) ?? [];

        final parsed = metas.take(36).map((raw) {
          final m = raw as Map<String, dynamic>;
          final id = (m['id'] ?? '').toString();
          final name = (m['name'] ?? 'Untitled').toString();
          final rating = (m['imdbRating'] ?? '').toString();
          final genresList =
              (m['genres'] as List?)?.map((e) => e.toString()).toList() ?? [];
          final genres = genresList.take(3).join(' • ');
          final year = (m['releaseInfo'] ?? '').toString();
          final synopsis =
              (m['description'] ?? 'No synopsis available.').toString();
          final maturity = _inferMovieMaturity(
            rawMeta: m,
            genres: genresList,
            filter: filter,
            name: name,
            synopsis: synopsis,
            isSeries: false,
          );
          final metaLine = [
            'Movie',
            maturity,
            if (genres.isNotEmpty) genres,
            if (year.isNotEmpty) year,
          ].join(' • ');

          final isRestricted = _restrictedFilters.contains(filter) ||
              genresList.any((g) => _containsRestrictedKeyword(g)) ||
              _containsRestrictedKeyword(name) ||
              _containsRestrictedKeyword(synopsis);

          String? trailerId;
          if (m['trailers'] is List && (m['trailers'] as List).isNotEmpty) {
            final first = (m['trailers'] as List).first;
            if (first is Map && first['source'] != null) {
              trailerId = first['source'].toString();
            }
          }

          return MovieCatalogEntry(
            id: id,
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
            trailerYoutubeId: trailerId,
            isRestrictedGenre: isRestricted,
          );
        }).toList();

        _cache[filter] = parsed;
        if (mounted) {
          setState(() {
            movies = _applyProfileFilter(parsed);
            isLoading = false;
          });
        }
        return;
      }
    } catch (_) {}

    if (mounted) {
      setState(() => isLoading = false);
    }
  }

  void _openMovieDetails(MovieCatalogEntry item) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => FloxDetailsScreen(
          mediaId: item.id,
          mediaType: 'movie',
          initialTitle: item.title,
          initialMeta: item.meta,
          initialSynopsis: item.synopsis,
          initialBackdropUrl: item.backdropUrl,
          initialRating: item.rating,
        ),
      ),
    );
  }

  Future<void> _launchMovieTrailer(MovieCatalogEntry item) async {
    String? ytId = item.trailerYoutubeId;

    if ((ytId == null || ytId.isEmpty) && item.id.startsWith('tt')) {
      try {
        final uri = Uri.https(
          'v3-cinemeta.strem.io',
          '/meta/movie/${item.id}.json',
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
              ytId = first['source'].toString();
            }
          }
        }
      } catch (_) {}
    }

    final Uri targetUri = (ytId != null && ytId.isNotEmpty)
        ? Uri.https('www.youtube.com', '/watch', {'v': ytId})
        : Uri.https(
            'www.youtube.com',
            '/results',
            {'search_query': '${item.title} Official Trailer'},
          );

    await launchUrl(targetUri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final spotlight = movies.isNotEmpty ? movies.first : null;
    final currentFilters = visibleFilters;

    return Scaffold(
      backgroundColor: const Color(0xFF090B10),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(36, 76, 36, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text(
                        'Movies',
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
                          '${movies.length} titles • CINEMETA',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontSize: FloxTypography.bodyTitleSize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const Spacer(),
                      FloxRatingsFilterChip(
                        height: 36,
                        onChanged: () {
                          if (mounted) {
                            _loadMoviesForFilter(selectedFilter);
                          }
                        },
                      ),
                      const SizedBox(width: 8),
                      const FloxFontSizeFilterChip(height: 36),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Genre & Catalog Filter Bar
                  SizedBox(
                    height: 38,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: currentFilters.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final label = currentFilters[index];
                        final active = selectedFilter == label;
                        final needsLockIcon =
                            _restrictedFilters.contains(label) &&
                                _needsPinToUnlockRestricted;

                        return FloxTvFocusable(
                          autofocus: index == 0,
                          borderRadius: BorderRadius.circular(20),
                          onTap: () => _onFilterSelected(label),
                          builder: (context, focused) => AnimatedContainer(
                            duration: const Duration(milliseconds: 100),
                            curve: Curves.easeOut,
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
                                if (needsLockIcon) ...[
                                  const Icon(
                                    Icons.lock_outline_rounded,
                                    size: 13,
                                    color: Color(0xFFFBBF24),
                                  ),
                                  const SizedBox(width: 5),
                                ],
                                Text(
                                  label,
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

                  // Featured Spotlight Banner for Active Genre
                  if (!isLoading && spotlight != null) ...[
                    const SizedBox(height: 20),
                    Container(
                      height: 230,
                      width: double.infinity,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        color: const Color(0xFF131824),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          FloxBannerArtwork(
                            primaryUrl: spotlight.backdropUrl,
                            fit: BoxFit.cover,
                          ),
                          Container(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                                stops: [0.0, 0.55, 1.0],
                                colors: [
                                  Color(0xF0090B10),
                                  Color(0xB3090B10),
                                  Color(0x33090B10),
                                ],
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(24),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 520),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF43F5E),
                                          borderRadius:
                                              BorderRadius.circular(5),
                                        ),
                                        child: Text(
                                          '#1 IN ${selectedFilter.toUpperCase()}',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: FloxTypography.badgeSize,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: 0.8,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF141824)
                                              .withValues(alpha: 0.9),
                                          borderRadius:
                                              BorderRadius.circular(5),
                                          border:
                                              Border.all(color: Colors.white24),
                                        ),
                                        child: Text(
                                          spotlight.maturity,
                                          style: const TextStyle(
                                            color: Color(0xFFFDE68A),
                                            fontSize: FloxTypography.subtitleSize,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      if (spotlight.rating.isNotEmpty) ...[
                                        const SizedBox(width: 10),
                                        const Icon(
                                          Icons.star_rounded,
                                          color: Color(0xFFFBBF24),
                                          size: 15,
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          spotlight.rating,
                                          style: const TextStyle(
                                            color: Color(0xFFFDE68A),
                                            fontSize: FloxTypography.bodyTitleSize,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    spotlight.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: FloxTypography.heroTitleSize,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    spotlight.synopsis,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.75),
                                      fontSize: FloxTypography.bodyTitleSize,
                                      height: 1.35,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  Row(
                                    children: [
                                      ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.white,
                                          foregroundColor: Colors.black,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 18,
                                            vertical: 10,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(10),
                                          ),
                                        ),
                                        onPressed: () =>
                                            _openMovieDetails(spotlight),
                                        icon: const Icon(
                                          Icons.play_arrow_rounded,
                                          size: 20,
                                        ),
                                        label: const Text(
                                          'Watch Now',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: FloxTypography.bodyTitleSize,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: Colors.white,
                                          side: const BorderSide(
                                            color: Colors.white24,
                                          ),
                                          backgroundColor:
                                              const Color(0xFF141824)
                                                  .withValues(alpha: 0.8),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 10,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(10),
                                          ),
                                        ),
                                        onPressed: () =>
                                            _launchMovieTrailer(spotlight),
                                        icon: const Icon(
                                          Icons.movie_creation_outlined,
                                          size: 17,
                                        ),
                                        label: const Text(
                                          'Trailer',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: FloxTypography.bodyTitleSize,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (isLoading)
            const SliverFillRemaining(
              child: Center(
                child: CircularProgressIndicator(color: Color(0xFFF43F5E)),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(36, 8, 36, 48),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 310,
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 16,
                  childAspectRatio: 16 / 10,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final item = movies[index];
                    return _MovieGridCard(
                      item: item,
                      onTap: () => _openMovieDetails(item),
                    );
                  },
                  childCount: movies.length,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MovieGridCard extends StatefulWidget {
  final MovieCatalogEntry item;
  final VoidCallback onTap;

  const _MovieGridCard({
    required this.item,
    required this.onTap,
  });

  @override
  State<_MovieGridCard> createState() => _MovieGridCardState();
}

class _MovieGridCardState extends State<_MovieGridCard> {
  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      borderRadius: BorderRadius.circular(14),
      scaleOnFocus: 1.08,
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
                FloxBannerArtwork(
                  primaryUrl: widget.item.backdropUrl,
                  fit: BoxFit.cover,
                  cacheWidth: 480,
                  emptyFallback: Container(
                    color: const Color(0xFF1A2030),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.movie_creation_outlined,
                      color: Colors.white24,
                      size: 36,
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
                                fontSize: FloxTypography.bodyTitleSize,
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