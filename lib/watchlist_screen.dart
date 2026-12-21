import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'details_screen.dart';
import 'flox_typography.dart';
import 'services/content_rating_service.dart';
import 'services/flox_nav_shell.dart';
import 'services/media_taxonomy.dart';
import 'services/parental_control_service.dart';
import 'services/watchlist_repository.dart';
import 'tv_focus.dart';
import 'widgets/flox_filter_box_dialog.dart';
import 'widgets/flox_poster_action_menu.dart';
import 'widgets/flox_poster_artwork.dart';

class FloxWatchlistScreen extends StatefulWidget {
  final VoidCallback? onBackToHome;
  final VoidCallback? onMoveUpToNav;

  const FloxWatchlistScreen({
    super.key,
    this.onBackToHome,
    this.onMoveUpToNav,
  });

  @override
  State<FloxWatchlistScreen> createState() => _FloxWatchlistScreenState();
}

class _FloxWatchlistScreenState extends State<FloxWatchlistScreen> {
  static const Color _bg = Color(0xFF090B10);
  static const Color _accent = Color(0xFF38BDF8);
  static const Color _mint = Color(0xFF34D399);

  int _crossAxisCountForWidth(double width) {
    if (width < 480) return 2;
    if (width < 720) return 3;
    if (width < 1050) return 4;
    if (width < 1400) return 5;
    return 6;
  }

  final ScrollController _scrollController = ScrollController();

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
  final FocusNode _backToHomeNode =
      FocusNode(debugLabel: 'watchlist_back_to_home');
  final FocusNode _undoButtonNode = FocusNode(debugLabel: 'watchlist_undo');

  final Map<String, FocusNode> _cardNodes = <String, FocusNode>{};

  WatchlistMediaFilter _activeFilter = WatchlistMediaFilter.all;
  WatchlistSortMode _sortMode = WatchlistSortMode.recentlyAdded;
  FloxGenreOption _selectedGenre = FloxGenres.all;

  FloxWatchlistItem? _lastRemovedItem;
  Timer? _undoTimer;

  @override
  void initState() {
    super.initState();
    if (!FloxWatchlistRepository.instance.isLoaded) {
      unawaited(FloxWatchlistRepository.instance.load());
    } else {
      unawaited(FloxWatchlistRepository.instance.backfillMissingMetadata());
    }
  }

  @override
  void dispose() {
    _undoTimer?.cancel();
    _scrollController.dispose();
    _allFilterNode.dispose();
    _moviesFilterNode.dispose();
    _seriesFilterNode.dispose();
    _soapFilterNode.dispose();
    _showsFilterNode.dispose();
    _genreFilterNode.dispose();
    _sortToggleNode.dispose();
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

  void _focusNode(FocusNode node) {
    if (mounted && node.context != null && node.canRequestFocus) {
      node.requestFocus();
    }
  }

  void _scrollToTopAndFocusFilterBar() {
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      unawaited(
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        ),
      );
    }
    _focusNode(_activeFilterNode);
  }

  void _moveDownFromFilterBar(List<FloxWatchlistItem> visibleItems) {
    if (visibleItems.isEmpty) {
      _focusNode(_backToHomeNode);
    } else {
      _focusNode(_nodeForItem(visibleItems.first));
    }
  }

  void _openDetails(FloxWatchlistItem item, {bool openStreamsOnLoad = false}) {
    final mediaLabel = item.mediaCategory.cardBadge;
    final meta = item.releaseYear.isNotEmpty
        ? '$mediaLabel • ${item.releaseYear}'
        : mediaLabel;
    Navigator.of(context).push(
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
  }

  Future<void> _openPosterActions(
    FloxWatchlistItem item,
    int indexInVisibleList,
    List<FloxWatchlistItem> currentVisibleItems,
  ) async {
    await showFloxPosterActionModal(
      context: context,
      item: item,
      onOpenDetails: () => _openDetails(item),
      onPlay: () => _openDetails(item, openStreamsOnLoad: true),
      onRemoveFromWatchlist: () =>
          _removeWithUndo(item, indexInVisibleList, currentVisibleItems),
    );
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
        if (!mounted) return;
        if (remaining.isEmpty) {
          if (_backToHomeNode.context != null &&
              _backToHomeNode.canRequestFocus) {
            _focusNode(_backToHomeNode);
          } else {
            _focusNode(_activeFilterNode);
          }
          return;
        }
        final nextIndex = indexInVisibleList < remaining.length
            ? indexInVisibleList
            : remaining.length - 1;
        _focusNode(_nodeForItem(remaining[nextIndex]));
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

  Future<void> _openGenrePicker() async {
    final allowed = FloxGenres.allowed(
      adultUnlocked: ParentalControlService.instance.isAdultUnlocked,
    );
    final chosen = await showFloxFilterBoxDialog<FloxGenreOption>(
      context: context,
      title: 'Select Genre',
      currentValue: _selectedGenre,
      returnFocusNode: _genreFilterNode,
      equals: (a, b) => a.id == b.id,
      options: [
        for (final g in allowed)
          FloxFilterBoxOption<FloxGenreOption>(
            value: g,
            label: g.label,
          ),
      ],
    );
    if (chosen != null && chosen.id != _selectedGenre.id && mounted) {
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

  void _returnToRail() {
    FloxNavShell.instance.openMenuDrawer(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
            if (widget.onBackToHome != null) {
              widget.onBackToHome!();
            } else {
              _returnToRail();
            }
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: SafeArea(
        child: ListenableBuilder(
          listenable: FloxWatchlistRepository.instance,
          builder: (context, _) {
            final repo = FloxWatchlistRepository.instance;
            final rawItems = repo.queryItems(
              filter: _activeFilter,
              sort: _sortMode,
            );
            final visibleItems = _selectedGenre.isAll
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
                final horizontalPad = isCompact ? 16.0 : 36.0;
                final topPad = isCompact ? 56.0 : 68.0;

                return Stack(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                          horizontalPad, topPad, horizontalPad, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildHeaderRow(repo, visibleItems),
                          const SizedBox(height: 18),
                          Expanded(
                            child: visibleItems.isEmpty
                                ? _buildEmptyState()
                                : _buildPosterGrid(
                                    visibleItems,
                                    crossAxisCount: crossAxisCount,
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
    );
  }

  Widget _buildHeaderRow(
    FloxWatchlistRepository repo,
    List<FloxWatchlistItem> visibleItems,
  ) {
    return Wrap(
      spacing: 12,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text(
          'Watchlist',
          style: TextStyle(
            fontSize: FloxTypography.screenTitleSize,
            fontWeight: FontWeight.w900,
            color: Colors.white,
          ),
        ),
        const SizedBox(width: 6),
        _WatchlistHeaderPill(
          focusNode: _allFilterNode,
          label: 'All (${repo.totalCount})',
          icon: Icons.bookmarks_rounded,
          selected: _activeFilter == WatchlistMediaFilter.all,
          onTap: () => _setFilter(WatchlistMediaFilter.all),
          onMoveUp: widget.onMoveUpToNav,
          onMoveLeft: _returnToRail,
          onMoveDown: () => _moveDownFromFilterBar(visibleItems),
          onMoveRight: () => _focusNode(_moviesFilterNode),
        ),
        _WatchlistHeaderPill(
          focusNode: _moviesFilterNode,
          label: 'Movies (${repo.moviesCount})',
          icon: Icons.movie_outlined,
          selected: _activeFilter == WatchlistMediaFilter.movies,
          onTap: () => _setFilter(WatchlistMediaFilter.movies),
          onMoveUp: widget.onMoveUpToNav,
          onMoveDown: () => _moveDownFromFilterBar(visibleItems),
          onMoveLeft: () => _focusNode(_allFilterNode),
          onMoveRight: () => _focusNode(_seriesFilterNode),
        ),
        _WatchlistHeaderPill(
          focusNode: _seriesFilterNode,
          label: 'Series (${repo.seriesCount})',
          icon: Icons.tv_rounded,
          selected: _activeFilter == WatchlistMediaFilter.series,
          onTap: () => _setFilter(WatchlistMediaFilter.series),
          onMoveUp: widget.onMoveUpToNav,
          onMoveDown: () => _moveDownFromFilterBar(visibleItems),
          onMoveLeft: () => _focusNode(_moviesFilterNode),
          onMoveRight: () => _focusNode(_soapFilterNode),
        ),
        _WatchlistHeaderPill(
          focusNode: _soapFilterNode,
          label: 'Soap (${repo.soapCount})',
          icon: Icons.auto_stories_rounded,
          selected: _activeFilter == WatchlistMediaFilter.soap,
          onTap: () => _setFilter(WatchlistMediaFilter.soap),
          onMoveUp: widget.onMoveUpToNav,
          onMoveDown: () => _moveDownFromFilterBar(visibleItems),
          onMoveLeft: () => _focusNode(_seriesFilterNode),
          onMoveRight: () => _focusNode(_showsFilterNode),
        ),
        _WatchlistHeaderPill(
          focusNode: _showsFilterNode,
          label: 'Shows (${repo.showsCount})',
          icon: Icons.live_tv_rounded,
          selected: _activeFilter == WatchlistMediaFilter.shows,
          onTap: () => _setFilter(WatchlistMediaFilter.shows),
          onMoveUp: widget.onMoveUpToNav,
          onMoveDown: () => _moveDownFromFilterBar(visibleItems),
          onMoveLeft: () => _focusNode(_soapFilterNode),
          onMoveRight: () => _focusNode(_genreFilterNode),
        ),
        _WatchlistHeaderPill(
          focusNode: _genreFilterNode,
          label: 'Genre: ${_selectedGenre.label}',
          icon: Icons.category_rounded,
          selected: !_selectedGenre.isAll,
          onTap: _openGenrePicker,
          onMoveUp: widget.onMoveUpToNav,
          onMoveDown: () => _moveDownFromFilterBar(visibleItems),
          onMoveLeft: () => _focusNode(_showsFilterNode),
          onMoveRight: () => _focusNode(_sortToggleNode),
        ),
        _WatchlistHeaderPill(
          focusNode: _sortToggleNode,
          label: 'Sort: ${_sortMode.label}',
          icon: Icons.swap_vert_rounded,
          selected: false,
          accentColor: _mint,
          onTap: _openSortPicker,
          onMoveUp: widget.onMoveUpToNav,
          onMoveDown: () => _moveDownFromFilterBar(visibleItems),
          onMoveLeft: () => _focusNode(_genreFilterNode),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    final String heading;
    final String subtitle;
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
              autofocus: true,
              onKeyEvent: (_, event) {
                if (event is KeyDownEvent) {
                  if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                    _scrollToTopAndFocusFilterBar();
                    return KeyEventResult.handled;
                  }
                  if (isTvSelectKey(event.logicalKey)) {
                    widget.onBackToHome?.call();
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
    required int crossAxisCount,
  }) {
    return GridView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.only(top: 10, bottom: 72, left: 6, right: 6),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        childAspectRatio: crossAxisCount <= 2 ? 0.52 : 0.48,
        crossAxisSpacing: crossAxisCount <= 2 ? 12 : 16,
        mainAxisSpacing: 18,
      ),
      itemCount: visibleItems.length,
      itemBuilder: (context, index) {
        final item = visibleItems[index];
        final row = index ~/ crossAxisCount;
        final col = index % crossAxisCount;
        return _WatchlistPosterCard(
          key: ValueKey<String>(item.uniqueKey),
          item: item,
          focusNode: _nodeForItem(item),
          onOpenDetails: () => _openDetails(item),
          onOpenActions: () => _openPosterActions(item, index, visibleItems),
          onRemove: () => _removeWithUndo(item, index, visibleItems),
          onMoveUp: row == 0
              ? _scrollToTopAndFocusFilterBar
              : () => _focusNode(_nodeForItem(visibleItems[index - crossAxisCount])),
          onMoveDown: index + crossAxisCount < visibleItems.length
              ? () =>
                  _focusNode(_nodeForItem(visibleItems[index + crossAxisCount]))
              : null,
          onMoveLeft: col > 0
              ? () => _focusNode(_nodeForItem(visibleItems[index - 1]))
              : _returnToRail,
          onMoveRight: col < crossAxisCount - 1 && index + 1 < visibleItems.length
              ? () => _focusNode(_nodeForItem(visibleItems[index + 1]))
              : null,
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
      onFocusChange: (hasFocus) {
        if (mounted) setState(() => _focused = hasFocus);
      },
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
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
          widget.onTap();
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
  final FocusNode focusNode;
  final VoidCallback onOpenDetails;
  final VoidCallback onOpenActions;
  final VoidCallback onRemove;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback? onMoveLeft;
  final VoidCallback? onMoveRight;

  const _WatchlistPosterCard({
    super.key,
    required this.item,
    required this.focusNode,
    required this.onOpenDetails,
    required this.onOpenActions,
    required this.onRemove,
    this.onMoveUp,
    this.onMoveDown,
    this.onMoveLeft,
    this.onMoveRight,
  });

  @override
  State<_WatchlistPosterCard> createState() => _WatchlistPosterCardState();
}

class _WatchlistPosterCardState extends State<_WatchlistPosterCard> {
  static const Color _accent = Color(0xFF38BDF8);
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
      descendantsAreFocusable: false,
      onFocusChange: (hasFocus) {
        if (!mounted) return;
        setState(() => _focused = hasFocus);
        if (hasFocus) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.35,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
          );
        } else {
          _longPressTimer?.cancel();
          _longPressTriggered = false;
        }
      },
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent) {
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
          if (isPosterContextMenuKey(event)) {
            widget.onOpenActions();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.delete ||
              event.logicalKey == LogicalKeyboardKey.backspace) {
            widget.onRemove();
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
                                bottom: 7,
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
