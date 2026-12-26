import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'details_screen.dart';
import 'flox_typography.dart';
import 'iptv_ingestion.dart';
import 'iptv_service.dart';
import 'profile_storage.dart';
import 'services/content_rating_service.dart';
import 'services/flox_nav_shell.dart';
import 'services/media_taxonomy.dart';
import 'services/parental_control_service.dart';
import 'services/playback_context_store.dart';
import 'services/watchlist_repository.dart';
import 'tv_focus.dart';
import 'widgets/flox_filter_box_dialog.dart';
import 'widgets/flox_poster_action_menu.dart';
import 'widgets/flox_poster_artwork.dart';
import 'widgets/flox_quick_filter_chips.dart';

enum _WatchlistSection { watchlist, continueWatching }

class _ContinueWatchingEntry {
  final FloxWatchlistItem item;
  final FloxWatchHistoryItem history;

  const _ContinueWatchingEntry({
    required this.item,
    required this.history,
  });

  double get progress => history.watched ? 1.0 : history.progress;

  String get statusLabel {
    if (history.watched) return 'WATCHED';
    if (history.seasonNum > 0 && history.episodeNum > 0) {
      return 'S${history.seasonNum.toString().padLeft(2, '0')} E${history.episodeNum.toString().padLeft(2, '0')}';
    }
    if (history.durationMs > 0 && history.positionMs > 0) {
      final remMin = ((history.durationMs - history.positionMs) ~/ 60000)
          .clamp(1, 999);
      return '${remMin}m left';
    }
    return '';
  }
}

class FloxWatchlistScreen extends StatefulWidget {
  final bool initialContinueWatching;
  final VoidCallback? onBackToHome;
  final VoidCallback? onMoveUpToNav;
  final VoidCallback? onMoveLeftToMenu;
  final VoidCallback? onBackToMenu;

  const FloxWatchlistScreen({
    super.key,
    this.initialContinueWatching = false,
    this.onBackToHome,
    this.onMoveUpToNav,
    this.onMoveLeftToMenu,
    this.onBackToMenu,
  });

  @override
  State<FloxWatchlistScreen> createState() => _FloxWatchlistScreenState();
}

class _FloxWatchlistScreenState extends State<FloxWatchlistScreen> {
  static const Color _bg = Color(0xFF090B10);
  static const Color _accent = Color(0xFF00D4FF);
  static const Color _mint = Color(0xFF34D399);

  int _crossAxisCountForWidth(double width) {
    if (width < 480) return 2;
    if (width < 720) return 3;
    if (width < 1050) return 4;
    if (width < 1400) return 5;
    return 6;
  }

  final ScrollController _scrollController = ScrollController();

  final FocusNode _backButtonNode =
      FocusNode(debugLabel: 'watchlist_back_btn');
  final FocusNode _watchlistTabNode =
      FocusNode(debugLabel: 'watchlist_tab_saved');
  final FocusNode _continueTabNode =
      FocusNode(debugLabel: 'watchlist_tab_continue');
  final FocusNode _clearButtonNode =
      FocusNode(debugLabel: 'watchlist_clear_btn');
  final FocusNode _allFilterNode = FocusNode(debugLabel: 'watchlist_filter_all');
  final FocusNode _moviesFilterNode =
      FocusNode(debugLabel: 'watchlist_filter_movies');
  final FocusNode _seriesFilterNode =
      FocusNode(debugLabel: 'watchlist_filter_series');
  final FocusNode _soapFilterNode =
      FocusNode(debugLabel: 'watchlist_filter_soap');
  final FocusNode _showsFilterNode =
      FocusNode(debugLabel: 'watchlist_filter_shows');
  final FocusNode _genreFilterNode =
      FocusNode(debugLabel: 'watchlist_filter_genre');
  final FocusNode _sortToggleNode = FocusNode(debugLabel: 'watchlist_sort');
  final FocusNode _ratingsFilterNode =
      FocusNode(debugLabel: 'watchlist_ratings');
  final FocusNode _fontSizeFilterNode =
      FocusNode(debugLabel: 'watchlist_font_size');
  final FocusNode _backToHomeNode =
      FocusNode(debugLabel: 'watchlist_back_to_home');
  final FocusNode _undoButtonNode = FocusNode(debugLabel: 'watchlist_undo');

  final Map<String, FocusNode> _cardNodes = <String, FocusNode>{};

  _WatchlistSection _activeSection = _WatchlistSection.watchlist;
  WatchlistMediaFilter _activeFilter = WatchlistMediaFilter.all;
  WatchlistSortMode _sortMode = WatchlistSortMode.recentlyAdded;
  FloxGenreOption _selectedGenre = FloxGenres.all;

  List<_ContinueWatchingEntry> _continueEntries = const [];
  FloxWatchlistItem? _lastRemovedItem;
  Timer? _undoTimer;

  @override
  void initState() {
    super.initState();
    _activeSection = widget.initialContinueWatching
        ? _WatchlistSection.continueWatching
        : _WatchlistSection.watchlist;
    FloxNavShell.instance.registerTopLevelFocusAnchor(
      isAtFirstItem: _isAtFirstItem,
      focusFirstItem: _focusFirstItem,
    );
    FloxIptvDatabase.instance.revision.addListener(_onHistoryRevision);
    FloxWatchlistRepository.instance.addListener(_onWatchlistHydrated);
    unawaited(_loadContinueWatching());
    if (!FloxWatchlistRepository.instance.isLoaded) {
      unawaited(FloxWatchlistRepository.instance.load());
    } else {
      unawaited(FloxWatchlistRepository.instance.backfillMissingMetadata());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _requestInitialFocus();
    });
  }

  @override
  void didUpdateWidget(covariant FloxWatchlistScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialContinueWatching != widget.initialContinueWatching) {
      setState(() {
        _activeSection = widget.initialContinueWatching
            ? _WatchlistSection.continueWatching
            : _WatchlistSection.watchlist;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _requestInitialFocus();
      });
    }
  }

  bool _disposed = false;
  bool _hydratingContinuePosters = false;

  void _onHistoryRevision() {
    if (_disposed || !mounted) return;
    unawaited(_loadContinueWatching());
  }

  void _onWatchlistHydrated() {
    if (_disposed || !mounted || _continueEntries.isEmpty) return;
    if (_continueEntries.any((e) => e.item.resolvedPosterUrl.isEmpty)) {
      unawaited(_loadContinueWatching());
    }
  }

  String _cleanPosterCandidate(String? raw) {
    if (raw == null) return '';
    return FloxPosterArtwork.normalizeImageUrl(raw, preferW500: true);
  }

  Future<void> _loadContinueWatching() async {
    try {
      final raw = await FloxIptvDatabase.instance.getContinueWatchingItems(
        limit: 120,
      );
      if (_disposed || !mounted) return;
      final watchlistByKey = <String, FloxWatchlistItem>{
        for (final w in FloxWatchlistRepository.instance.items) w.uniqueKey: w,
      };
      final watchlistById = <String, FloxWatchlistItem>{
        for (final w in FloxWatchlistRepository.instance.items) w.tmdbId.trim(): w,
      };
      final seenKeys = <String>{};
      final entries = <_ContinueWatchingEntry>[];
      for (final h in raw) {
        final isSeries = h.kind.contains('series') ||
            h.parentId.trim().isNotEmpty ||
            (h.seasonNum > 0 && h.episodeNum > 0);
        final rawId = h.parentId.trim().isNotEmpty
            ? h.parentId.trim()
            : h.itemId.split(':').first.trim();
        if (rawId.isEmpty) continue;
        final mediaType = isSeries ? 'series' : 'movie';
        final dedupKey = '${mediaType}_$rawId';
        if (!seenKeys.add(dedupKey)) continue;

        final cleanTitle = h.title
            .replaceFirst(
              RegExp(r'\s*[-•]\s*S\d+E\d+.*$', caseSensitive: false),
              '',
            )
            .trim();
        final matched = watchlistByKey[dedupKey] ?? watchlistById[rawId];
        final normalizedPoster = _cleanPosterCandidate(h.poster).isNotEmpty
            ? _cleanPosterCandidate(h.poster)
            : _cleanPosterCandidate(matched?.posterPath);

        entries.add(
          _ContinueWatchingEntry(
            history: h,
            item: FloxWatchlistItem(
              tmdbId: rawId,
              mediaType: mediaType,
              title: cleanTitle.isNotEmpty
                  ? cleanTitle
                  : (matched?.title.isNotEmpty == true
                      ? matched!.title
                      : h.title),
              posterPath: normalizedPoster,
              releaseYear: matched?.releaseYear ?? '',
              voteAverage: matched?.voteAverage ?? '',
              genres: matched?.genres ?? const [],
              certification: matched?.certification ?? '',
              addedAt: DateTime.fromMillisecondsSinceEpoch(
                h.updatedAt,
                isUtc: true,
              ),
            ),
          ),
        );
      }
      if (_disposed || !mounted) return;
      setState(() => _continueEntries = entries);
      if (entries.any((e) => e.item.resolvedPosterUrl.isEmpty)) {
        unawaited(_hydrateMissingContinuePosters(entries));
      }
    } catch (_) {}
  }

  Future<void> _hydrateMissingContinuePosters(
    List<_ContinueWatchingEntry> snapshot,
  ) async {
    if (_hydratingContinuePosters || _disposed || !mounted) return;
    _hydratingContinuePosters = true;
    try {
      final apiKey = await FloxProfileStorage.hydrateTmdbApiKeyFromPrefs();
      final updates = <String, ({String poster, String vote, String year})>{};

      for (final entry in snapshot) {
        if (_disposed || !mounted) return;
        if (entry.item.resolvedPosterUrl.isNotEmpty) continue;
        final rawId = entry.item.tmdbId.trim();
        var numericId = FloxContentRatingService.extractNumericTmdbId(rawId);
        var poster = '';
        var vote = '';
        var year = '';

        if (apiKey.isNotEmpty) {
          if (numericId == null && RegExp(r'^tt\d+$').hasMatch(rawId)) {
            try {
              final findReq = FloxIptvIngestionService.buildTmdbRequest(
                '/3/find/$rawId',
                queryParameters: const {'external_source': 'imdb_id'},
                apiKeyOrToken: apiKey,
              );
              final findRes = await FloxIptvIngestionService.resilientGet(
                findReq.uri.toString(),
                extraHeaders: findReq.headers,
                timeout: const Duration(seconds: 6),
              );
              if (findRes.statusCode == 200) {
                final dec = jsonDecode(findRes.body);
                if (dec is Map) {
                  final bucket = entry.item.isSeries
                      ? dec['tv_results']
                      : dec['movie_results'];
                  if (bucket is List &&
                      bucket.isNotEmpty &&
                      bucket.first is Map) {
                    numericId = (bucket.first as Map)['id']?.toString();
                  }
                }
              }
            } catch (_) {}
          }
          if (numericId != null && numericId.isNotEmpty) {
            try {
              final endpoint = entry.item.isSeries
                  ? '/3/tv/$numericId'
                  : '/3/movie/$numericId';
              final req = FloxIptvIngestionService.buildTmdbRequest(
                endpoint,
                apiKeyOrToken: apiKey,
              );
              final res = await FloxIptvIngestionService.resilientGet(
                req.uri.toString(),
                extraHeaders: req.headers,
                timeout: const Duration(seconds: 6),
              );
              if (res.statusCode == 200) {
                final dec = jsonDecode(res.body);
                if (dec is Map) {
                  poster = _cleanPosterCandidate(
                    (dec['poster_path'] ?? dec['backdrop_path'])?.toString(),
                  );
                  final v = dec['vote_average'];
                  if (v is num && v > 0) vote = v.toStringAsFixed(1);
                  final d = (dec['release_date'] ??
                          dec['first_air_date'] ??
                          '')
                      .toString()
                      .trim();
                  if (d.length >= 4) year = d.substring(0, 4);
                }
              }
            } catch (_) {}
          }
        }

        if (poster.isEmpty && RegExp(r'^tt\d+$').hasMatch(rawId)) {
          try {
            final uri = Uri.https(
              'v3-cinemeta.strem.io',
              '/meta/${entry.item.isSeries ? 'series' : 'movie'}/$rawId.json',
            );
            final res = await http.get(uri).timeout(const Duration(seconds: 5));
            if (res.statusCode == 200) {
              final dec = jsonDecode(res.body);
              final meta = dec is Map ? dec['meta'] : null;
              if (meta is Map) {
                poster = _cleanPosterCandidate(meta['poster']?.toString());
                if (vote.isEmpty) {
                  vote = (meta['imdbRating'] ?? '').toString().trim();
                }
              }
            }
          } catch (_) {}
        }

        if (poster.isNotEmpty) {
          updates[entry.item.uniqueKey] = (
            poster: poster,
            vote: vote,
            year: year,
          );
        }
      }

      if (updates.isEmpty || _disposed || !mounted) return;
      setState(() {
        _continueEntries = _continueEntries.map((entry) {
          final hit = updates[entry.item.uniqueKey];
          if (hit == null) return entry;
          return _ContinueWatchingEntry(
            history: entry.history,
            item: entry.item.copyWith(
              posterPath: hit.poster,
              voteAverage: hit.vote.isNotEmpty
                  ? hit.vote
                  : entry.item.voteAverage,
              releaseYear: hit.year.isNotEmpty
                  ? hit.year
                  : entry.item.releaseYear,
            ),
          );
        }).toList(growable: false);
      });
    } catch (_) {
    } finally {
      _hydratingContinuePosters = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    FloxIptvDatabase.instance.revision.removeListener(_onHistoryRevision);
    FloxWatchlistRepository.instance.removeListener(_onWatchlistHydrated);
    FloxNavShell.instance.clearTopLevelFocusAnchor(_focusFirstItem);
    _undoTimer?.cancel();
    _scrollController.dispose();
    _backButtonNode.dispose();
    _watchlistTabNode.dispose();
    _continueTabNode.dispose();
    _clearButtonNode.dispose();
    _allFilterNode.dispose();
    _moviesFilterNode.dispose();
    _seriesFilterNode.dispose();
    _soapFilterNode.dispose();
    _showsFilterNode.dispose();
    _genreFilterNode.dispose();
    _sortToggleNode.dispose();
    _ratingsFilterNode.dispose();
    _fontSizeFilterNode.dispose();
    _backToHomeNode.dispose();
    _undoButtonNode.dispose();
    for (final node in _cardNodes.values) {
      node.dispose();
    }
    _cardNodes.clear();
    super.dispose();
  }

  FocusNode _nodeForItem(FloxWatchlistItem item) {
    return _cardNodes.putIfAbsent(
      item.uniqueKey,
      () => FocusNode(debugLabel: 'watchlist_card_${item.uniqueKey}'),
    );
  }

  FocusNode get _activeFilterNode {
    switch (_activeFilter) {
      case WatchlistMediaFilter.all:
        return _allFilterNode;
      case WatchlistMediaFilter.movies:
        return _moviesFilterNode;
      case WatchlistMediaFilter.series:
        return _seriesFilterNode;
      case WatchlistMediaFilter.soap:
        return _soapFilterNode;
      case WatchlistMediaFilter.shows:
        return _showsFilterNode;
    }
  }

  bool _isHeaderNodeFocused() {
    return _backButtonNode.hasFocus ||
        _watchlistTabNode.hasFocus ||
        _continueTabNode.hasFocus ||
        _clearButtonNode.hasFocus ||
        _allFilterNode.hasFocus ||
        _moviesFilterNode.hasFocus ||
        _seriesFilterNode.hasFocus ||
        _soapFilterNode.hasFocus ||
        _showsFilterNode.hasFocus ||
        _genreFilterNode.hasFocus ||
        _sortToggleNode.hasFocus ||
        _ratingsFilterNode.hasFocus ||
        _fontSizeFilterNode.hasFocus ||
        _backToHomeNode.hasFocus;
  }

  bool _isAtFirstItem() {
    final nearTop =
        !_scrollController.hasClients || _scrollController.offset < 120;
    if (!nearTop) return false;
    return _isHeaderNodeFocused();
  }

  void _focusFirstItem() {
    _scrollToTop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || FloxNavShell.instance.isMenuOpen) return;
      _requestInitialFocus();
    });
  }

  void _requestInitialFocus() {
    if (!mounted || FloxNavShell.instance.isMenuOpen) return;
    if (_tryFocus(_activeFilterNode)) return;
    if (_tryFocus(_allFilterNode)) return;
    _tryFocus(_backButtonNode);
  }

  void _exitWatchlist() {
    final backCb = widget.onBackToMenu ?? widget.onMoveLeftToMenu;
    if (backCb != null) {
      backCb();
      return;
    }
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
      return;
    }
    if (widget.onBackToHome != null) {
      widget.onBackToHome!();
      return;
    }
    FloxNavShell.instance.openMenuDrawer(
      context,
      returnFocusNode: _backButtonNode,
    );
  }

  bool _tryFocus(FocusNode? node) {
    if (_disposed || !mounted || node == null) {
      return false;
    }
    try {
      final ctx = node.context;
      if (ctx == null || !ctx.mounted || !node.canRequestFocus) {
        return false;
      }
      node.requestFocus();
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.35,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  void _focusNode(FocusNode node) {
    _tryFocus(node);
  }

  void _scrollToTop() {
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      unawaited(
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  void _scrollToTopAndFocusFilterBar() {
    _scrollToTop();
    _focusNode(_activeFilterNode);
  }

  void _focusGridItem(
    int targetIndex,
    List<FloxWatchlistItem> visibleItems, {
    required int crossAxisCount,
    required double gridWidth,
    required double childAspectRatio,
    required double crossAxisSpacing,
    required double mainAxisSpacing,
  }) {
    if (targetIndex < 0 || targetIndex >= visibleItems.length) return;
    final item = visibleItems[targetIndex];
    final node = _nodeForItem(item);
    if (_tryFocus(node)) return;

    if (!_scrollController.hasClients) return;
    final cellWidth =
        (gridWidth - crossAxisSpacing * (crossAxisCount - 1)) / crossAxisCount;
    final cellHeight = cellWidth / childAspectRatio;
    final rowExtent = cellHeight + mainAxisSpacing;
    final targetRow = targetIndex ~/ crossAxisCount;
    final rowTop = 10.0 + targetRow * rowExtent;
    final rowBottom = rowTop + cellHeight;
    final currentOffset = _scrollController.offset;
    final viewport = _scrollController.position.viewportDimension;
    final maxExtent = _scrollController.position.maxScrollExtent;

    double desired = currentOffset;
    if (rowTop < currentOffset + 12) {
      desired = (rowTop - 16).clamp(0.0, maxExtent);
    } else if (rowBottom > currentOffset + viewport - 24) {
      desired = (rowBottom - viewport + 36).clamp(0.0, maxExtent);
    } else {
      desired = rowTop.clamp(0.0, maxExtent);
    }
    _scrollController.jumpTo(desired);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || FloxNavShell.instance.isMenuOpen) return;
      _tryFocus(_nodeForItem(item));
    });
  }

  void _moveDownFromFilterBar(
    List<FloxWatchlistItem> visibleItems, {
    required int crossAxisCount,
    required double gridWidth,
    required double childAspectRatio,
    required double crossAxisSpacing,
    required double mainAxisSpacing,
  }) {
    if (visibleItems.isEmpty) {
      _focusNode(_backToHomeNode);
    } else {
      _focusGridItem(
        0,
        visibleItems,
        crossAxisCount: crossAxisCount,
        gridWidth: gridWidth,
        childAspectRatio: childAspectRatio,
        crossAxisSpacing: crossAxisSpacing,
        mainAxisSpacing: mainAxisSpacing,
      );
    }
  }

  Future<void> _openDetails(
    FloxWatchlistItem item, {
    bool openStreamsOnLoad = false,
  }) async {
    final mediaLabel = item.mediaCategory.cardBadge;
    final meta = item.releaseYear.isNotEmpty
        ? '$mediaLabel • ${item.releaseYear}'
        : mediaLabel;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxDetailsScreen(
          mediaId: item.tmdbId,
          mediaType: item.normalizedMediaType,
          initialTitle: item.title,
          initialMeta: meta,
          initialSynopsis: '',
          initialBackdropUrl: item.resolvedPosterUrl,
          openStreamsOnLoad: openStreamsOnLoad,
        ),
      ),
    );
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || FloxNavShell.instance.isMenuOpen) return;
      final savedNode = _cardNodes[item.uniqueKey];
      if (_tryFocus(savedNode)) return;
      _requestInitialFocus();
    });
  }

  Future<void> _openPosterActions(
    FloxWatchlistItem item,
    int indexInVisibleList,
    List<FloxWatchlistItem> currentVisibleItems,
  ) async {
    final isContinueTab = _activeSection == _WatchlistSection.continueWatching;
    final continueEntry = isContinueTab
        ? _continueEntries
            .where((e) => e.item.uniqueKey == item.uniqueKey)
            .firstOrNull
        : null;
    await showFloxPosterActionModal(
      context: context,
      item: item,
      onOpenDetails: () => _openDetails(item),
      onPlay: () => _openDetails(item, openStreamsOnLoad: true),
      onRemoveFromWatchlist: isContinueTab
          ? null
          : () => _removeWithUndo(item, indexInVisibleList, currentVisibleItems),
      onRemoveFromContinueWatching: continueEntry == null
          ? null
          : () => _removeContinueItem(
                continueEntry,
                indexInVisibleList,
                currentVisibleItems,
              ),
    );
  }

  Future<void> _removeContinueItem(
    _ContinueWatchingEntry entry,
    int indexInVisibleList,
    List<FloxWatchlistItem> currentVisibleItems,
  ) async {
    final wasFocused = _cardNodes[entry.item.uniqueKey]?.hasFocus ?? false;
    final remaining = currentVisibleItems
        .where((e) => e.uniqueKey != entry.item.uniqueKey)
        .toList(growable: false);

    final pid = entry.history.parentId.trim().isNotEmpty
        ? entry.history.parentId.trim()
        : entry.item.tmdbId.trim();
    await FloxIptvDatabase.instance.removeWatchHistoryItem(
      entry.history.itemId,
      parentId: pid,
    );
    await FloxPlaybackContextStore.instance.removeRecord(
      entry.history.itemId,
      parentId: pid,
    );
    await _loadContinueWatching();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: const Color(0xFF1E293B),
        content: Text(
          'Removed "${entry.item.title}" from Continue Watching',
        ),
      ),
    );

    if (wasFocused) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_disposed || !mounted) return;
        if (remaining.isEmpty) {
          if (!_tryFocus(_backToHomeNode)) {
            _tryFocus(_activeFilterNode);
          }
          return;
        }
        final nextIndex = indexInVisibleList < remaining.length
            ? indexInVisibleList
            : remaining.length - 1;
        _tryFocus(_nodeForItem(remaining[nextIndex]));
      });
    }
  }

  Future<void> _confirmAndClearSection() async {
    final isContinue = _activeSection == _WatchlistSection.continueWatching;
    final count = isContinue
        ? _continueEntries.length
        : FloxWatchlistRepository.instance.totalCount;
    if (count == 0) return;

    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E1A26),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: _accent.withValues(alpha: 0.45)),
        ),
        title: Text(
          isContinue ? 'Clear Continue Watching?' : 'Clear Watchlist?',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          isContinue
              ? 'Remove all $count items from Continue Watching? You can watch them again anytime.'
              : 'Remove all $count saved titles from your Watchlist?',
          style: const TextStyle(color: Colors.white70, fontSize: 13.5),
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Colors.white70),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Clear All'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    if (isContinue) {
      await FloxIptvDatabase.instance.clearContinueWatching();
      await FloxPlaybackContextStore.instance.clearAllRecords();
      await _loadContinueWatching();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF1E293B),
          content: Text('Cleared Continue Watching'),
        ),
      );
    } else {
      await FloxWatchlistRepository.instance.clearAll();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF1E293B),
          content: Text('Cleared Watchlist'),
        ),
      );
    }
    _focusNode(_activeFilterNode);
  }

  Future<void> _removeWithUndo(
    FloxWatchlistItem item,
    int indexInVisibleList,
    List<FloxWatchlistItem> currentVisibleItems,
  ) async {
    final wasFocused = _cardNodes[item.uniqueKey]?.hasFocus ?? false;
    final remaining = currentVisibleItems
        .where((e) => e.uniqueKey != item.uniqueKey)
        .toList(growable: false);

    final removed = await FloxWatchlistRepository.instance
        .removeItem(item.tmdbId, item.mediaType);
    if (removed == null || !mounted) return;

    _undoTimer?.cancel();
    setState(() {
      _lastRemovedItem = removed;
    });
    _undoTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      setState(() {
        _lastRemovedItem = null;
      });
    });

    if (wasFocused) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_disposed || !mounted) return;
        if (remaining.isEmpty) {
          if (!_tryFocus(_backToHomeNode)) {
            _tryFocus(_activeFilterNode);
          }
          return;
        }
        final nextIndex = indexInVisibleList < remaining.length
            ? indexInVisibleList
            : remaining.length - 1;
        _tryFocus(_nodeForItem(remaining[nextIndex]));
      });
    }
  }

  Future<void> _undoLastRemoval() async {
    final item = _lastRemovedItem;
    if (item == null) return;
    _undoTimer?.cancel();
    setState(() {
      _lastRemovedItem = null;
    });
    await FloxWatchlistRepository.instance.restoreItem(item);
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focusNode(_nodeForItem(item));
    });
  }

  void _setFilter(WatchlistMediaFilter filter) {
    if (_activeFilter == filter) return;
    setState(() {
      _activeFilter = filter;
    });
  }

  void _setSection(_WatchlistSection section) {
    if (_activeSection == section) return;
    setState(() {
      _activeSection = section;
    });
  }

  List<_ContinueWatchingEntry> _filteredContinueEntries() {
    return _continueEntries.where((entry) {
      final item = entry.item;
      if (!ParentalControlService.instance.isAdultUnlocked &&
          ParentalControlService.instance.isAdultLabel(item.title)) {
        return false;
      }
      switch (_activeFilter) {
        case WatchlistMediaFilter.all:
          break;
        case WatchlistMediaFilter.movies:
          if (item.mediaCategory != FloxMediaCategory.movies) return false;
        case WatchlistMediaFilter.series:
          if (item.mediaCategory != FloxMediaCategory.series) return false;
        case WatchlistMediaFilter.soap:
          if (item.mediaCategory != FloxMediaCategory.soap) return false;
        case WatchlistMediaFilter.shows:
          if (item.mediaCategory != FloxMediaCategory.shows) return false;
      }
      if (!_selectedGenre.isAll) {
        final target = _selectedGenre.label.toLowerCase();
        return item.genres.any((g) => g.toLowerCase().contains(target));
      }
      return true;
    }).toList(growable: false);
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
      returnFocusNode: _genreFilterNode,
      equals: (a, b) => a.id == b.id,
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

  Future<void> _openSortPicker() async {
    final chosen = await showFloxFilterBoxDialog<WatchlistSortMode>(
      context: context,
      title: 'Sort Watchlist',
      currentValue: _sortMode,
      returnFocusNode: _sortToggleNode,
      options: [
        for (final mode in WatchlistSortMode.values)
          FloxFilterBoxOption<WatchlistSortMode>(
            value: mode,
            label: mode.label,
          ),
      ],
    );
    if (chosen != null && chosen != _sortMode && mounted) {
      setState(() => _sortMode = chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: FocusScope(
        autofocus: true,
        child: FocusTraversalGroup(
          policy: ReadingOrderTraversalPolicy(),
          child: SafeArea(
            child: ListenableBuilder(
              listenable: FloxWatchlistRepository.instance,
              builder: (context, _) {
                final repo = FloxWatchlistRepository.instance;
                final isContinueTab =
                    _activeSection == _WatchlistSection.continueWatching;
                final continueFiltered = isContinueTab
                    ? _filteredContinueEntries()
                    : const <_ContinueWatchingEntry>[];
                final continueByKey = <String, _ContinueWatchingEntry>{
                  for (final e in continueFiltered) e.item.uniqueKey: e,
                };
                final rawItems = isContinueTab
                    ? continueFiltered.map((e) => e.item).toList(growable: false)
                    : repo.queryItems(
                        filter: _activeFilter,
                        sort: _sortMode,
                      );
                final visibleItems = (isContinueTab || _selectedGenre.isAll)
                    ? rawItems
                    : rawItems.where((item) {
                        final target = _selectedGenre.label.toLowerCase();
                        return item.genres.any((g) {
                          final lower = g.toLowerCase();
                          if (target == 'sci-fi') {
                            return lower.contains('sci-fi') ||
                                lower.contains('science fiction');
                          }
                          if (target == 'action') {
                            return lower.contains('action') ||
                                lower.contains('adventure');
                          }
                          return lower.contains(target);
                        });
                      }).toList(growable: false);

                return LayoutBuilder(
                  builder: (context, constraints) {
                    final isCompact = constraints.maxWidth < 600;
                    final crossAxisCount =
                        _crossAxisCountForWidth(constraints.maxWidth);
                    final horizontalPad = isCompact ? 16.0 : 32.0;
                    final topPad = isCompact ? 12.0 : 16.0;
                    final childAspectRatio = crossAxisCount <= 2 ? 0.52 : 0.48;
                    final crossAxisSpacing = crossAxisCount <= 2 ? 12.0 : 16.0;
                    const mainAxisSpacing = 18.0;
                    final gridWidth =
                        (constraints.maxWidth - horizontalPad * 2 - 12.0)
                            .clamp(120.0, 4000.0);

                    return Stack(
                      children: [
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            horizontalPad,
                            topPad,
                            horizontalPad,
                            16,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildHeaderRow(
                                repo,
                                visibleItems,
                                crossAxisCount: crossAxisCount,
                                gridWidth: gridWidth,
                                childAspectRatio: childAspectRatio,
                                crossAxisSpacing: crossAxisSpacing,
                                mainAxisSpacing: mainAxisSpacing,
                              ),
                              const SizedBox(height: 14),
                              Expanded(
                                child: visibleItems.isEmpty
                                    ? _buildEmptyState()
                                    : _buildPosterGrid(
                                        visibleItems,
                                        continueByKey: continueByKey,
                                        crossAxisCount: crossAxisCount,
                                        gridWidth: gridWidth,
                                        childAspectRatio: childAspectRatio,
                                        crossAxisSpacing: crossAxisSpacing,
                                        mainAxisSpacing: mainAxisSpacing,
                                      ),
                              ),
                            ],
                          ),
                        ),
                        if (_lastRemovedItem != null)
                          Positioned(
                            left: horizontalPad,
                            right: horizontalPad,
                            bottom: 24,
                            child: Center(
                              child: _buildUndoToast(_lastRemovedItem!),
                            ),
                          ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderRow(
    FloxWatchlistRepository repo,
    List<FloxWatchlistItem> visibleItems, {
    required int crossAxisCount,
    required double gridWidth,
    required double childAspectRatio,
    required double crossAxisSpacing,
    required double mainAxisSpacing,
  }) {
    void moveDown() => _moveDownFromFilterBar(
          visibleItems,
          crossAxisCount: crossAxisCount,
          gridWidth: gridWidth,
          childAspectRatio: childAspectRatio,
          crossAxisSpacing: crossAxisSpacing,
          mainAxisSpacing: mainAxisSpacing,
        );

    void focusBackButton() => _focusNode(_backButtonNode);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            FloxCompactBackButton(
              focusNode: _backButtonNode,
              tooltip: 'Open navigation rail',
              onPressed: _exitWatchlist,
              onKeyEvent: (_, event) {
                if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                  return KeyEventResult.ignored;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                  _exitWatchlist();
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                  _focusNode(_watchlistTabNode);
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                  _focusNode(_activeFilterNode);
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _activeSection == _WatchlistSection.continueWatching
                        ? 'Continue Watching'
                        : 'Watchlist',
                    style: const TextStyle(
                      fontSize: FloxTypography.screenTitleSize,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${visibleItems.length} ${visibleItems.length == 1 ? 'title' : 'titles'} shown • Press OK to open, Hold OK for options, Del to remove',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white60,
                      fontSize: FloxTypography.subtitleSize,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            _WatchlistHeaderPill(
              focusNode: _watchlistTabNode,
              label: 'Watchlist (${repo.totalCount})',
              icon: Icons.bookmarks_rounded,
              selected: _activeSection == _WatchlistSection.watchlist,
              onTap: () => _setSection(_WatchlistSection.watchlist),
              onMoveUp: () {},
              onMoveDown: () => _focusNode(_activeFilterNode),
              onMoveLeft: focusBackButton,
              onMoveRight: () => _focusNode(_continueTabNode),
            ),
            const SizedBox(width: 8),
            _WatchlistHeaderPill(
              focusNode: _continueTabNode,
              label: 'Continue Watching (${_continueEntries.length})',
              icon: Icons.play_circle_outline_rounded,
              selected: _activeSection == _WatchlistSection.continueWatching,
              onTap: () => _setSection(_WatchlistSection.continueWatching),
              onMoveUp: () {},
              onMoveDown: () => _focusNode(_activeFilterNode),
              onMoveLeft: () => _focusNode(_watchlistTabNode),
              onMoveRight: () {
                if (_clearButtonNode.canRequestFocus) {
                  _focusNode(_clearButtonNode);
                }
              },
            ),
            if ((_activeSection == _WatchlistSection.continueWatching &&
                    _continueEntries.isNotEmpty) ||
                (_activeSection == _WatchlistSection.watchlist &&
                    repo.totalCount > 0)) ...[
              const SizedBox(width: 8),
              _WatchlistHeaderPill(
                focusNode: _clearButtonNode,
                label: 'Clear',
                icon: Icons.delete_sweep_rounded,
                selected: false,
                accentColor: const Color(0xFFF87171),
                onTap: _confirmAndClearSection,
                onMoveUp: () {},
                onMoveDown: () => _focusNode(_activeFilterNode),
                onMoveLeft: () => _focusNode(_continueTabNode),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            children: [
              _WatchlistHeaderPill(
                focusNode: _allFilterNode,
                autofocus: true,
                label: 'All (${repo.totalCount})',
                icon: Icons.bookmarks_rounded,
                selected: _activeFilter == WatchlistMediaFilter.all,
                onTap: () => _setFilter(WatchlistMediaFilter.all),
                onMoveUp: focusBackButton,
                onMoveDown: moveDown,
                onMoveLeft: focusBackButton,
                onMoveRight: () => _focusNode(_moviesFilterNode),
              ),
              const SizedBox(width: 10),
              _WatchlistHeaderPill(
                focusNode: _moviesFilterNode,
                label: 'Movies (${repo.moviesCount})',
                icon: Icons.movie_outlined,
                selected: _activeFilter == WatchlistMediaFilter.movies,
                onTap: () => _setFilter(WatchlistMediaFilter.movies),
                onMoveUp: focusBackButton,
                onMoveDown: moveDown,
                onMoveLeft: () => _focusNode(_allFilterNode),
                onMoveRight: () => _focusNode(_seriesFilterNode),
              ),
              const SizedBox(width: 10),
              _WatchlistHeaderPill(
                focusNode: _seriesFilterNode,
                label: 'Series (${repo.seriesCount})',
                icon: Icons.tv_rounded,
                selected: _activeFilter == WatchlistMediaFilter.series,
                onTap: () => _setFilter(WatchlistMediaFilter.series),
                onMoveUp: focusBackButton,
                onMoveDown: moveDown,
                onMoveLeft: () => _focusNode(_moviesFilterNode),
                onMoveRight: () => _focusNode(_soapFilterNode),
              ),
              const SizedBox(width: 10),
              _WatchlistHeaderPill(
                focusNode: _soapFilterNode,
                label: 'Soap (${repo.soapCount})',
                icon: Icons.auto_stories_rounded,
                selected: _activeFilter == WatchlistMediaFilter.soap,
                onTap: () => _setFilter(WatchlistMediaFilter.soap),
                onMoveUp: focusBackButton,
                onMoveDown: moveDown,
                onMoveLeft: () => _focusNode(_seriesFilterNode),
                onMoveRight: () => _focusNode(_showsFilterNode),
              ),
              const SizedBox(width: 10),
              _WatchlistHeaderPill(
                focusNode: _showsFilterNode,
                label: 'Shows (${repo.showsCount})',
                icon: Icons.live_tv_rounded,
                selected: _activeFilter == WatchlistMediaFilter.shows,
                onTap: () => _setFilter(WatchlistMediaFilter.shows),
                onMoveUp: focusBackButton,
                onMoveDown: moveDown,
                onMoveLeft: () => _focusNode(_soapFilterNode),
                onMoveRight: () => _focusNode(_genreFilterNode),
              ),
              const SizedBox(width: 10),
              _WatchlistHeaderPill(
                focusNode: _genreFilterNode,
                label: 'Genre: ${_selectedGenre.label}',
                icon: Icons.category_rounded,
                selected: !_selectedGenre.isAll,
                onTap: _openGenrePicker,
                onMoveUp: focusBackButton,
                onMoveDown: moveDown,
                onMoveLeft: () => _focusNode(_showsFilterNode),
                onMoveRight: () => _focusNode(_sortToggleNode),
              ),
              const SizedBox(width: 10),
              _WatchlistHeaderPill(
                focusNode: _sortToggleNode,
                label: 'Sort: ${_sortMode.label}',
                icon: Icons.swap_vert_rounded,
                selected: false,
                accentColor: _mint,
                onTap: _openSortPicker,
                onMoveUp: focusBackButton,
                onMoveDown: moveDown,
                onMoveLeft: () => _focusNode(_genreFilterNode),
                onMoveRight: () => _focusNode(_ratingsFilterNode),
              ),
              const SizedBox(width: 10),
              FloxRatingsFilterChip(
                focusNode: _ratingsFilterNode,
                height: 36,
                borderRadius: BorderRadius.circular(14),
                onMoveUp: focusBackButton,
                onMoveDown: moveDown,
                onMoveLeft: () => _focusNode(_sortToggleNode),
                onMoveRight: () => _focusNode(_fontSizeFilterNode),
                onChanged: () {
                  if (mounted) setState(() {});
                },
              ),
              const SizedBox(width: 10),
              FloxFontSizeFilterChip(
                focusNode: _fontSizeFilterNode,
                height: 36,
                borderRadius: BorderRadius.circular(14),
                onMoveUp: focusBackButton,
                onMoveDown: moveDown,
                onMoveLeft: () => _focusNode(_ratingsFilterNode),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    final isContinue = _activeSection == _WatchlistSection.continueWatching;
    final String heading;
    final String subtitle;
    if (isContinue) {
      heading = 'No Continue Watching items';
      subtitle =
          'Start watching any movie, series, soap, or show and your progress will appear here.';
    } else {
      switch (_activeFilter) {
        case WatchlistMediaFilter.all:
          heading = 'Your Watchlist is empty';
          subtitle =
              'Save movies, series, soaps, and shows from Details to build your personal Fire TV queue.';
        case WatchlistMediaFilter.movies:
          heading = 'No saved movies yet';
          subtitle =
              'Add movies to your Watchlist or switch filters to view saved series, soaps, and shows.';
        case WatchlistMediaFilter.series:
          heading = 'No saved series yet';
          subtitle =
              'Add scripted series to your Watchlist or switch filters to view other categories.';
        case WatchlistMediaFilter.soap:
          heading = 'No saved soap serials yet';
          subtitle =
              'Add daily serials or telenovelas to your Watchlist or switch filters.';
        case WatchlistMediaFilter.shows:
          heading = 'No saved reality or talk shows yet';
          subtitle =
              'Add reality competitions or talk shows to your Watchlist or switch filters.';
      }
    }

    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 460),
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 26),
        decoration: BoxDecoration(
          color: const Color(0xFF111622),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: _accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _accent.withValues(alpha: 0.35)),
              ),
              child: const Icon(
                Icons.bookmark_border_rounded,
                color: _accent,
                size: 28,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              heading,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white60,
                fontSize: 13,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 20),
            Focus(
              focusNode: _backToHomeNode,
              onKeyEvent: (_, event) {
                if (event is KeyDownEvent || event is KeyRepeatEvent) {
                  if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                    _scrollToTopAndFocusFilterBar();
                    return KeyEventResult.handled;
                  }
                  if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                    _focusNode(_backButtonNode);
                    return KeyEventResult.handled;
                  }
                  if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
                      event.logicalKey == LogicalKeyboardKey.arrowRight) {
                    return KeyEventResult.handled;
                  }
                  if (isTvSelectKey(event.logicalKey)) {
                    if (event is KeyDownEvent) {
                      widget.onBackToHome?.call();
                    }
                    return KeyEventResult.handled;
                  }
                }
                return KeyEventResult.ignored;
              },
              child: Builder(
                builder: (ctx) {
                  final focused = Focus.of(ctx).hasFocus;
                  return GestureDetector(
                    onTap: widget.onBackToHome,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: focused ? _accent : const Color(0xFF1A2233),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: focused ? Colors.white : Colors.white24,
                          width: focused ? 2 : 1,
                        ),
                        boxShadow: focused
                            ? [
                                BoxShadow(
                                  color: _accent.withValues(alpha: 0.45),
                                  blurRadius: 16,
                                ),
                              ]
                            : null,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.home_rounded,
                            size: 18,
                            color: focused ? Colors.black : Colors.white,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Back to Home',
                            style: TextStyle(
                              color: focused ? Colors.black : Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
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
    );
  }

  Widget _buildPosterGrid(
    List<FloxWatchlistItem> visibleItems, {
    required Map<String, _ContinueWatchingEntry> continueByKey,
    required int crossAxisCount,
    required double gridWidth,
    required double childAspectRatio,
    required double crossAxisSpacing,
    required double mainAxisSpacing,
  }) {
    void focusAt(int idx) => _focusGridItem(
          idx,
          visibleItems,
          crossAxisCount: crossAxisCount,
          gridWidth: gridWidth,
          childAspectRatio: childAspectRatio,
          crossAxisSpacing: crossAxisSpacing,
          mainAxisSpacing: mainAxisSpacing,
        );

    return GridView.builder(
      controller: _scrollController,
      cacheExtent: 600,
      padding: const EdgeInsets.only(top: 10, bottom: 72, left: 6, right: 6),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        childAspectRatio: childAspectRatio,
        crossAxisSpacing: crossAxisSpacing,
        mainAxisSpacing: mainAxisSpacing,
      ),
      itemCount: visibleItems.length,
      itemBuilder: (context, index) {
        final item = visibleItems[index];
        final continueEntry = continueByKey[item.uniqueKey];
        final row = index ~/ crossAxisCount;
        final col = index % crossAxisCount;
        return _WatchlistPosterCard(
          key: ValueKey<String>(
            '${_activeSection.name}_${item.uniqueKey}',
          ),
          item: item,
          autofocus: index == 0,
          progress: continueEntry?.progress,
          statusLabel: continueEntry?.statusLabel ?? '',
          focusNode: _nodeForItem(item),
          onOpenDetails: () => unawaited(_openDetails(item)),
          onOpenActions: () => _openPosterActions(item, index, visibleItems),
          onRemove: () {
            if (continueEntry != null) {
              unawaited(
                _removeContinueItem(continueEntry, index, visibleItems),
              );
            } else {
              unawaited(_removeWithUndo(item, index, visibleItems));
            }
          },
          onMoveUp: row == 0
              ? _scrollToTopAndFocusFilterBar
              : () => focusAt(index - crossAxisCount),
          onMoveDown: index + crossAxisCount < visibleItems.length
              ? () => focusAt(index + crossAxisCount)
              : () {},
          onMoveLeft: col > 0
              ? () => focusAt(index - 1)
              : () => _focusNode(_backButtonNode),
          onMoveRight: col < crossAxisCount - 1 && index + 1 < visibleItems.length
              ? () => focusAt(index + 1)
              : () {},
        );
      },
    );
  }

  Widget _buildUndoToast(FloxWatchlistItem removed) {
    return Material(
      color: Colors.transparent,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 520),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xEE141B29),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _accent.withValues(alpha: 0.6)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.55),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.bookmark_remove_rounded, color: _accent, size: 18),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                'Removed "${removed.title}" from Watchlist',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 12),
            FloxTvFocusable(
              focusNode: _undoButtonNode,
              borderRadius: BorderRadius.circular(8),
              onTap: _undoLastRemoval,
              builder: (_, focused) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: focused ? _accent : _accent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: focused ? Colors.white : _accent,
                  ),
                ),
                child: Text(
                  'Undo',
                  style: TextStyle(
                    color: focused ? Colors.black : _accent,
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WatchlistHeaderPill extends StatefulWidget {
  final FocusNode focusNode;
  final bool autofocus;
  final String label;
  final IconData icon;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback? onMoveLeft;
  final VoidCallback? onMoveRight;

  const _WatchlistHeaderPill({
    required this.focusNode,
    this.autofocus = false,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.accentColor = const Color(0xFF38BDF8),
    this.onMoveUp,
    this.onMoveDown,
    this.onMoveLeft,
    this.onMoveRight,
  });

  @override
  State<_WatchlistHeaderPill> createState() => _WatchlistHeaderPillState();
}

class _WatchlistHeaderPillState extends State<_WatchlistHeaderPill> {
  bool _focused = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final active = _focused || _hovered;
    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onFocusChange: (hasFocus) {
        if (!mounted) return;
        setState(() => _focused = hasFocus);
        if (hasFocus) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.35,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOutCubic,
          );
        }
      },
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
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
        if (isTvSelectKey(event.logicalKey)) {
          if (event is KeyDownEvent) {
            widget.onTap();
          }
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 130),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: active
                  ? const Color(0xFF162032)
                  : widget.selected
                      ? widget.accentColor.withValues(alpha: 0.18)
                      : const Color(0xFF111622),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: active
                    ? widget.accentColor
                    : widget.selected
                        ? widget.accentColor.withValues(alpha: 0.7)
                        : Colors.white12,
                width: active ? 2 : 1,
              ),
              boxShadow: active
                  ? [
                      BoxShadow(
                        color: widget.accentColor.withValues(alpha: 0.35),
                        blurRadius: 12,
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  widget.icon,
                  size: 15,
                  color: active || widget.selected
                      ? widget.accentColor
                      : Colors.white70,
                ),
                const SizedBox(width: 7),
                Text(
                  widget.label,
                  style: TextStyle(
                    color: active || widget.selected
                        ? Colors.white
                        : Colors.white70,
                    fontSize: FloxTypography.subtitleSize,
                    fontWeight: FontWeight.w700,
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

class _WatchlistPosterCard extends StatefulWidget {
  final FloxWatchlistItem item;
  final double? progress;
  final String statusLabel;
  final FocusNode focusNode;
  final VoidCallback onOpenDetails;
  final VoidCallback onOpenActions;
  final VoidCallback onRemove;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback? onMoveLeft;
  final VoidCallback? onMoveRight;
  final bool autofocus;

  const _WatchlistPosterCard({
    super.key,
    required this.item,
    this.progress,
    this.statusLabel = '',
    required this.focusNode,
    required this.onOpenDetails,
    required this.onOpenActions,
    required this.onRemove,
    this.onMoveUp,
    this.onMoveDown,
    this.onMoveLeft,
    this.onMoveRight,
    this.autofocus = false,
  });

  @override
  State<_WatchlistPosterCard> createState() => _WatchlistPosterCardState();
}

class _WatchlistPosterCardState extends State<_WatchlistPosterCard> {
  static const Color _accent = Color(0xFF00D4FF);
  static const Color _mint = Color(0xFF34D399);

  bool _focused = false;
  bool _hovered = false;
  Timer? _longPressTimer;
  bool _longPressTriggered = false;

  @override
  void dispose() {
    _longPressTimer?.cancel();
    super.dispose();
  }

  void _startLongPressTimer() {
    _longPressTimer?.cancel();
    _longPressTriggered = false;
    _longPressTimer = Timer(const Duration(milliseconds: 520), () {
      if (!mounted) return;
      _longPressTriggered = true;
      widget.onOpenActions();
    });
  }

  void _cancelLongPressTimer({required bool triggerTapIfShort}) {
    _longPressTimer?.cancel();
    _longPressTimer = null;
    if (triggerTapIfShort && !_longPressTriggered) {
      widget.onOpenDetails();
    }
    _longPressTriggered = false;
  }

  @override
  Widget build(BuildContext context) {
    final active = _focused || _hovered;
    final posterUrl = widget.item.resolvedPosterUrl;
    final rawId = widget.item.tmdbId.trim();
    final imdbId =
        RegExp(r'^tt\d+$', caseSensitive: false).hasMatch(rawId) ? rawId : '';
    final typeBadge = widget.item.isSeries ? 'SERIES' : 'MOVIE';

    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      descendantsAreFocusable: false,
      onFocusChange: (hasFocus) {
        if (!mounted) return;
        setState(() => _focused = hasFocus);
        if (hasFocus) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !_focused) return;
            try {
              Scrollable.ensureVisible(
                context,
                alignment: 0.35,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
              );
            } catch (_) {}
          });
        } else {
          _longPressTimer?.cancel();
          _longPressTriggered = false;
        }
      },
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent || event is KeyRepeatEvent) {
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
          if (isTvSelectKey(event.logicalKey)) {
            if (event is KeyDownEvent) {
              _startLongPressTimer();
            }
            return KeyEventResult.handled;
          }
        }
        if (event is KeyDownEvent) {
          if (isPosterContextMenuKey(event)) {
            widget.onOpenActions();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.delete ||
              event.logicalKey == LogicalKeyboardKey.backspace) {
            widget.onRemove();
            return KeyEventResult.handled;
          }
        } else if (event is KeyUpEvent && isTvSelectKey(event.logicalKey)) {
          _cancelLongPressTimer(triggerTapIfShort: true);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: MouseRegion(
        onEnter: (_) {
          setWebPosterContextMenuSuppressed(true);
          setState(() => _hovered = true);
        },
        onExit: (_) {
          setWebPosterContextMenuSuppressed(false);
          setState(() => _hovered = false);
        },
        child: GestureDetector(
          onTap: widget.onOpenDetails,
          onLongPress: widget.onOpenActions,
          onSecondaryTapDown: (_) => widget.onOpenActions(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 2 / 3,
                child: AnimatedScale(
                  scale: active ? 1.08 : 1.0,
                  duration: const Duration(milliseconds: 140),
                  curve: Curves.easeOutCubic,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 130),
                    curve: Curves.easeOut,
                    padding: EdgeInsets.all(active ? 2.4 : 1.0),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      gradient: active
                          ? const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [_accent, _mint, Color(0xFF818CF8)],
                            )
                          : null,
                      color: active ? null : Colors.white12,
                      boxShadow: active
                          ? [
                              BoxShadow(
                                color: _accent.withValues(alpha: 0.50),
                                blurRadius: 20,
                                spreadRadius: 1.5,
                              ),
                              BoxShadow(
                                color: _mint.withValues(alpha: 0.25),
                                blurRadius: 12,
                                offset: const Offset(0, 6),
                              ),
                            ]
                          : null,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(11),
                      child: Container(
                        color: const Color(0xFF141824),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            FloxPosterArtwork(
                              primaryUrl: posterUrl,
                              secondaryUrl: posterUrl.replaceFirst(
                                RegExp(r'/t/p/w\d+/'),
                                '/t/p/w500/',
                              ),
                              imdbId: imdbId,
                              title: widget.item.title,
                              badge: widget.item.mediaCategory.cardBadge,
                              year: widget.item.releaseYear,
                              alignment: Alignment.topCenter,
                              cacheWidth: 360,
                              preferW500: true,
                              showTitleInFallback: true,
                            ),
                            Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  stops: const [0.0, 0.65, 1.0],
                                  colors: [
                                    Colors.transparent,
                                    Colors.transparent,
                                    Colors.black.withValues(
                                      alpha: active ? 0.90 : 0.70,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Positioned(
                              top: 7,
                              left: 7,
                              child: FloxPosterOverflowButton(
                                onTap: widget.onOpenActions,
                              ),
                            ),
                            Positioned(
                              top: 7,
                              right: 7,
                              child: FloxPosterMaturityOverlay(
                                mediaId: widget.item.tmdbId,
                                isTv: widget.item.isSeries,
                                fallbackRating:
                                    widget.item.certification.isNotEmpty
                                        ? widget.item.certification
                                        : null,
                              ),
                            ),
                            if (widget.item.voteAverage.isNotEmpty)
                              Positioned(
                                right: 7,
                                bottom: widget.progress != null ? 11 : 7,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.78),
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
                                        size: 11,
                                      ),
                                      const SizedBox(width: 2.5),
                                      Text(
                                        widget.item.voteAverage,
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
                            if (widget.statusLabel.isNotEmpty)
                              Positioned(
                                left: 7,
                                bottom: widget.progress != null ? 11 : 7,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.80),
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: _mint.withValues(alpha: 0.65),
                                    ),
                                  ),
                                  child: Text(
                                    widget.statusLabel,
                                    style: const TextStyle(
                                      color: _mint,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            if (widget.progress != null && widget.progress! > 0)
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                child: LinearProgressIndicator(
                                  value: widget.progress!.clamp(0.0, 1.0),
                                  minHeight: 4,
                                  backgroundColor:
                                      Colors.white.withValues(alpha: 0.18),
                                  valueColor: const AlwaysStoppedAnimation<Color>(
                                    _accent,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                widget.item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: active ? Colors.white : Colors.white.withValues(alpha: 0.88),
                  fontSize: 12.5,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5.5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: (widget.item.isSeries ? _mint : _accent)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: (widget.item.isSeries ? _mint : _accent)
                            .withValues(alpha: 0.50),
                      ),
                    ),
                    child: Text(
                      typeBadge,
                      style: TextStyle(
                        color: widget.item.isSeries ? _mint : _accent,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  if (widget.item.releaseYear.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Text(
                      widget.item.releaseYear,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  if (widget.item.genres.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        widget.item.genres.take(2).join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _accent.withValues(alpha: 0.88),
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
