import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../details_screen.dart';
import '../flox_typography.dart';
import '../iptv_ingestion.dart';
import '../profile_storage.dart';
import '../services/parental_control_service.dart';
import '../tv_focus.dart';
import 'flox_poster_artwork.dart';

/// Filtered catalog screen launched when a user clicks a Studio or Network
/// card inside the Details screen. Uses TMDB `with_companies` / `with_networks`
/// (with `/3/search/multi` fallback when an ID is unavailable) and renders
/// standardized `FloxPosterCard` artwork + certification badges.
class FloxStudioCatalogScreen extends StatefulWidget {
  final String studioName;
  final int? studioId;
  final bool isNetwork;
  final String? logoUrl;

  const FloxStudioCatalogScreen({
    super.key,
    required this.studioName,
    this.studioId,
    this.isNetwork = false,
    this.logoUrl,
  });

  @override
  State<FloxStudioCatalogScreen> createState() =>
      _FloxStudioCatalogScreenState();
}

class _FloxStudioCatalogScreenState extends State<FloxStudioCatalogScreen> {
  static const Color _bg = Color(0xFF090B10);
  static const Color _accent = Color(0xFF38BDF8);

  bool _isLoading = true;
  String? _errorText;
  String _filterType = 'all'; // 'all', 'movie', 'series'
  List<_StudioCatalogItem> _items = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_loadCatalog());
  }

  Future<void> _loadCatalog() async {
    setState(() {
      _isLoading = true;
      _errorText = null;
    });
    final apiKey = await FloxProfileStorage.hydrateTmdbApiKeyFromPrefs();
    if (!mounted) return;
    if (apiKey.isEmpty) {
      setState(() {
        _isLoading = false;
        _errorText =
            'Link a TMDB API key in Settings to browse titles from ${widget.studioName}.';
      });
      return;
    }

    try {
      final collected = <_StudioCatalogItem>[];
      final seen = <String>{};

      void addRaw(Map<String, dynamic> raw, {required bool isTv}) {
        if (ParentalControlService.instance.isAdultTmdbItem(raw)) return;
        final id = (raw['id'] ?? '').toString().trim();
        if (id.isEmpty) return;
        final key = '${isTv ? 'tv' : 'movie'}_$id';
        if (!seen.add(key)) return;
        final title = (isTv
                ? (raw['name'] ?? raw['original_name'] ?? '')
                : (raw['title'] ?? raw['original_title'] ?? ''))
            .toString()
            .trim();
        if (title.isEmpty) return;
        final rawDate = (isTv
                ? (raw['first_air_date'] ?? '')
                : (raw['release_date'] ?? ''))
            .toString()
            .trim();
        final year = rawDate.length >= 4 ? rawDate.substring(0, 4) : '';
        final vote = raw['vote_average'] is num
            ? (raw['vote_average'] as num).toStringAsFixed(1)
            : '';
        final posterPath = (raw['poster_path'] ?? '').toString().trim();
        final backdropPath = (raw['backdrop_path'] ?? '').toString().trim();
        final normPoster = FloxPosterArtwork.normalizeImageUrl(
          posterPath,
          preferW500: true,
        );
        final normBackdrop = FloxPosterArtwork.normalizeImageUrl(
          backdropPath,
          isBackdrop: true,
        );
        collected.add(
          _StudioCatalogItem(
            id: 'tmdb:$id',
            mediaType: isTv ? 'series' : 'movie',
            title: title,
            year: year,
            rating: vote == '0.0' ? '' : vote,
            overview: (raw['overview'] ?? '').toString().trim(),
            posterUrl: normPoster.isNotEmpty ? normPoster : normBackdrop,
            backdropUrl: normBackdrop.isNotEmpty ? normBackdrop : normPoster,
          ),
        );
      }

      final studioId = widget.studioId;
      if (studioId != null && studioId > 0) {
        final futures = <Future<void>>[];
        if (!widget.isNetwork && (_filterType == 'all' || _filterType == 'movie')) {
          futures.add(() async {
            final req = FloxIptvIngestionService.buildTmdbRequest(
              '/3/discover/movie',
              queryParameters: {
                'language': 'en-US',
                'with_companies': '$studioId',
                'sort_by': 'popularity.desc',
                'page': '1',
              },
              apiKeyOrToken: apiKey,
            );
            final res = await FloxIptvIngestionService.resilientGet(
              req.uri.toString(),
              extraHeaders: req.headers,
              timeout: const Duration(seconds: 8),
            );
            if (res.statusCode == 200) {
              final dec =
                  jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
              final list = (dec is Map ? dec['results'] as List? : null) ??
                  const [];
              for (final r in list) {
                if (r is Map) addRaw(Map<String, dynamic>.from(r), isTv: false);
              }
            }
          }());
        }
        if (_filterType == 'all' || _filterType == 'series') {
          futures.add(() async {
            final req = FloxIptvIngestionService.buildTmdbRequest(
              '/3/discover/tv',
              queryParameters: {
                'language': 'en-US',
                widget.isNetwork ? 'with_networks' : 'with_companies':
                    '$studioId',
                'sort_by': 'popularity.desc',
                'page': '1',
              },
              apiKeyOrToken: apiKey,
            );
            final res = await FloxIptvIngestionService.resilientGet(
              req.uri.toString(),
              extraHeaders: req.headers,
              timeout: const Duration(seconds: 8),
            );
            if (res.statusCode == 200) {
              final dec =
                  jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
              final list = (dec is Map ? dec['results'] as List? : null) ??
                  const [];
              for (final r in list) {
                if (r is Map) addRaw(Map<String, dynamic>.from(r), isTv: true);
              }
            }
          }());
        }
        await Future.wait(futures);
      }

      if (collected.isEmpty) {
        final req = FloxIptvIngestionService.buildTmdbRequest(
          '/3/search/multi',
          queryParameters: {
            'language': 'en-US',
            'query': widget.studioName,
            'page': '1',
          },
          apiKeyOrToken: apiKey,
        );
        final res = await FloxIptvIngestionService.resilientGet(
          req.uri.toString(),
          extraHeaders: req.headers,
          timeout: const Duration(seconds: 8),
        );
        if (res.statusCode == 200) {
          final dec =
              jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
          final list =
              (dec is Map ? dec['results'] as List? : null) ?? const [];
          for (final r in list) {
            if (r is! Map) continue;
            final mt = (r['media_type'] ?? '').toString().toLowerCase();
            if (mt != 'movie' && mt != 'tv') continue;
            if (_filterType == 'movie' && mt != 'movie') continue;
            if (_filterType == 'series' && mt != 'tv') continue;
            addRaw(Map<String, dynamic>.from(r), isTv: mt == 'tv');
          }
        }
      }

      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _items = collected;
        if (collected.isEmpty) {
          _errorText = 'No titles found for ${widget.studioName}.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorText = 'Could not load ${widget.studioName}: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
            Navigator.of(context).maybePop();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 18, 28, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    FloxTvFocusable(
                      autofocus: true,
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => Navigator.of(context).maybePop(),
                      builder: (_, focused) => Container(
                        width: 38,
                        height: 38,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: focused
                              ? _accent.withValues(alpha: 0.2)
                              : const Color(0xFF141824),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: focused ? _accent : Colors.white24,
                            width: focused ? 2.0 : 1.0,
                          ),
                        ),
                        child: const Icon(
                          Icons.arrow_back_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.studioName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.screenTitleSize,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            '${widget.isNetwork ? 'Network' : 'Studio'} • ${_items.length} titles',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.62),
                              fontSize: FloxTypography.subtitleSize,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    for (final tab in [
                      (id: 'all', label: 'All'),
                      if (!widget.isNetwork) (id: 'movie', label: 'Movies'),
                      (id: 'series', label: 'Series'),
                    ]) ...[
                      const SizedBox(width: 8),
                      FloxTvFocusable(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          if (_filterType == tab.id) return;
                          setState(() => _filterType = tab.id);
                          unawaited(_loadCatalog());
                        },
                        builder: (_, focused) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: _filterType == tab.id
                                ? _accent.withValues(alpha: 0.22)
                                : const Color(0xFF141824),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: focused
                                  ? _accent
                                  : (_filterType == tab.id
                                      ? _accent.withValues(alpha: 0.6)
                                      : Colors.white12),
                              width: focused ? 2.0 : 1.0,
                            ),
                          ),
                          child: Text(
                            tab.label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.bodyTitleSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: _isLoading
                      ? const Center(
                          child: CircularProgressIndicator(color: _accent),
                        )
                      : (_errorText != null && _items.isEmpty)
                          ? Center(
                              child: Text(
                                _errorText!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: FloxTypography.bodyTitleSize,
                                ),
                              ),
                            )
                          : GridView.builder(
                              gridDelegate:
                                  const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 200,
                                mainAxisSpacing: 16,
                                crossAxisSpacing: 16,
                                childAspectRatio: 0.66,
                              ),
                              itemCount: _items.length,
                              itemBuilder: (context, index) {
                                final item = _items[index];
                                return FloxTvFocusable(
                                  borderRadius: BorderRadius.circular(14),
                                  scaleOnFocus: 1.04,
                                  onTap: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => FloxDetailsScreen(
                                          mediaId: item.id,
                                          mediaType: item.mediaType,
                                          initialTitle: item.title,
                                          initialMeta: item.year,
                                          initialSynopsis: item.overview,
                                          initialBackdropUrl: item.backdropUrl,
                                          initialRating: item.rating,
                                        ),
                                      ),
                                    );
                                  },
                                  builder: (_, focused) => Container(
                                    clipBehavior: Clip.antiAlias,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF141824),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: focused
                                            ? _accent
                                            : Colors.white12,
                                        width: focused ? 2.4 : 1.0,
                                      ),
                                    ),
                                    child: FloxPosterCard(
                                      mediaId: item.id,
                                      isTv: item.mediaType == 'series',
                                      primaryUrl: item.posterUrl,
                                      fallbackBackdropUrl: item.backdropUrl,
                                      title: item.title,
                                      badge: item.mediaType == 'series'
                                          ? 'Series'
                                          : 'Movie',
                                      year: item.year,
                                      bottomOverlay: Container(
                                        padding: const EdgeInsets.fromLTRB(
                                          10,
                                          20,
                                          10,
                                          10,
                                        ),
                                        decoration: const BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topCenter,
                                            end: Alignment.bottomCenter,
                                            colors: [
                                              Colors.transparent,
                                              Color(0xF0090C14),
                                            ],
                                          ),
                                        ),
                                        child: Text(
                                          item.title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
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
        ),
      ),
    );
  }
}

class _StudioCatalogItem {
  final String id;
  final String mediaType;
  final String title;
  final String year;
  final String rating;
  final String overview;
  final String posterUrl;
  final String backdropUrl;

  const _StudioCatalogItem({
    required this.id,
    required this.mediaType,
    required this.title,
    required this.year,
    required this.rating,
    required this.overview,
    required this.posterUrl,
    required this.backdropUrl,
  });
}
