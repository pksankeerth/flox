import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'flox_media_engine.dart';
import 'flox_typography.dart';
import 'iptv_service.dart';
import 'player_screen.dart';
import 'tv_focus.dart';

/// FLOX Provider VOD Browser (`Movies | Series`), powered by indexed SQLite
/// queries, a top synopsis banner, a 5-column poster grid, and a vertical
/// `# A–Z` quick-jump rail.
class FloxVodScreen extends StatefulWidget {
  final String initialKind; // 'movie' | 'series'
  final VoidCallback? onBack;

  const FloxVodScreen({
    super.key,
    this.initialKind = 'movie',
    this.onBack,
  });

  @override
  State<FloxVodScreen> createState() => _FloxVodScreenState();
}

class _FloxVodScreenState extends State<FloxVodScreen> {
  static const Color _accentCyan = Color(0xFF00E5FF);
  static const Color _accentPink = Color(0xFFFF4D8D);
  static const Color _bgDark = Color(0xFF090D16);
  static const Color _railDark = Color(0xFF0E1422);

  static const List<String> _azRailLetters = [
    'All',
    '#',
    'A',
    'B',
    'C',
    'D',
    'E',
    'F',
    'G',
    'H',
    'I',
    'J',
    'K',
    'L',
    'M',
    'N',
    'O',
    'P',
    'Q',
    'R',
    'S',
    'T',
    'U',
    'V',
    'W',
    'X',
    'Y',
    'Z',
  ];

  late String _kind; // 'movie' | 'series'
  String _filterMode = 'all'; // 'all' | 'recent' | 'favorites' | 'hidden'
  String _selectedGroup = 'All';
  String _selectedLetter = '';
  String _searchQuery = '';
  bool _showSearchBar = false;

  List<FloxGroupCount> _groups = const [];
  List<FloxVodItem> _items = const [];
  int _totalCount = 0;
  bool _loading = true;
  bool _loadingMore = false;
  FloxVodItem? _focusedItem;
  Set<String> _favoriteIds = const {};

  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _gridScroll = ScrollController();
  final FocusNode _modeLiveFocus = FocusNode(debugLabel: 'flox_vod_mode_live');
  final FocusNode _modeMoviesFocus =
      FocusNode(debugLabel: 'flox_vod_mode_movies');
  final FocusNode _modeSeriesFocus =
      FocusNode(debugLabel: 'flox_vod_mode_series');
  final FocusNode _firstRailItemFocus =
      FocusNode(debugLabel: 'flox_vod_rail_first');

  @override
  void initState() {
    super.initState();
    _kind = widget.initialKind == 'series' ? 'series' : 'movie';
    _gridScroll.addListener(_onGridScroll);
    FloxIptvDatabase.instance.revision.addListener(_onDbChanged);
    _loadInitial();
  }

  @override
  void dispose() {
    FloxIptvDatabase.instance.revision.removeListener(_onDbChanged);
    _gridScroll.dispose();
    _searchCtrl.dispose();
    _modeLiveFocus.dispose();
    _modeMoviesFocus.dispose();
    _modeSeriesFocus.dispose();
    _firstRailItemFocus.dispose();
    super.dispose();
  }

  void _onDbChanged() {
    if (!mounted) return;
    _reloadItems(resetOffset: true);
  }

  void _onGridScroll() {
    if (_loadingMore || _items.length >= _totalCount) return;
    if (_gridScroll.position.pixels >=
        _gridScroll.position.maxScrollExtent - 320) {
      _loadMore();
    }
  }

  Future<void> _loadInitial() async {
    if (!mounted) return;
    setState(() => _loading = true);
    await _loadGroupsAndFavorites();
    await _reloadItems(resetOffset: true);
  }

  Future<void> _loadGroupsAndFavorites() async {
    final db = FloxIptvDatabase.instance;
    final results = await Future.wait([
      db.queryVodGroups(_kind),
      db.getFavoriteIds(_kind),
    ]);
    if (!mounted) return;
    setState(() {
      _groups = results[0] as List<FloxGroupCount>;
      _favoriteIds = results[1] as Set<String>;
    });
  }

  Future<void> _reloadItems({bool resetOffset = true}) async {
    final db = FloxIptvDatabase.instance;
    final res = await db.queryVodItems(
      kind: _kind,
      group: _selectedGroup,
      filterMode: _filterMode,
      search: _searchQuery,
      startsWithLetter: _selectedLetter,
      limit: 60,
      offset: 0,
    );
    if (!mounted) return;
    setState(() {
      _items = res.items;
      _totalCount = res.total;
      _loading = false;
      _loadingMore = false;
      _focusedItem = _items.isNotEmpty ? _items.first : null;
    });
    if (resetOffset && _gridScroll.hasClients) {
      _gridScroll.jumpTo(0);
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _items.length >= _totalCount) return;
    setState(() => _loadingMore = true);
    final res = await FloxIptvDatabase.instance.queryVodItems(
      kind: _kind,
      group: _selectedGroup,
      filterMode: _filterMode,
      search: _searchQuery,
      startsWithLetter: _selectedLetter,
      limit: 60,
      offset: _items.length,
    );
    if (!mounted) return;
    setState(() {
      _items = [..._items, ...res.items];
      _totalCount = res.total;
      _loadingMore = false;
    });
  }

  void _returnToLiveTv() {
    if (widget.onBack != null) {
      widget.onBack!();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  void _switchKind(String nextKind) {
    if (_kind == nextKind) return;
    setState(() {
      _kind = nextKind;
      _selectedGroup = 'All';
      _filterMode = 'all';
      _selectedLetter = '';
      _searchQuery = '';
      _searchCtrl.clear();
    });
    _loadInitial();
  }

  Future<void> _showItemActionMenu(FloxVodItem item) async {
    final isFav = _favoriteIds.contains(item.id);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF121A2B),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: _accentCyan.withValues(alpha: 0.45)),
        ),
        title: Text(
          item.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                isFav ? Icons.star_border : Icons.star,
                color: _accentCyan,
              ),
              title: Text(
                isFav ? 'Remove from Favorites' : 'Add to Favorites',
                style: const TextStyle(color: Colors.white),
              ),
              onTap: () async {
                Navigator.pop(ctx);
                await FloxIptvDatabase.instance.toggleFavorite(
                  itemId: item.id,
                  kind: item.kind,
                  name: item.name,
                  groupName: item.group,
                  logo: item.posterUrl,
                );
                await _loadGroupsAndFavorites();
              },
            ),
            ListTile(
              leading: Icon(
                item.isHidden ? Icons.visibility : Icons.visibility_off,
                color: _accentPink,
              ),
              title: Text(
                item.isHidden ? 'Unhide from Catalog' : 'Hide Item',
                style: const TextStyle(color: Colors.white),
              ),
              onTap: () async {
                Navigator.pop(ctx);
                await FloxIptvDatabase.instance.setVodHidden(
                  item.id,
                  item.kind,
                  !item.isHidden,
                );
                await _reloadItems(resetOffset: false);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _openItemDetails(FloxVodItem item) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxVodDetailsScreen(item: item),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgDark,
      body: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (widget.onBack != null) {
              widget.onBack!();
            } else {
              Navigator.of(context).maybePop();
            }
          },
          const SingleActivator(LogicalKeyboardKey.goBack): () {
            if (widget.onBack != null) {
              widget.onBack!();
            } else {
              Navigator.of(context).maybePop();
            }
          },
        },
        child: SafeArea(
          child: Row(
            children: [
              _buildLeftRail(),
              Expanded(child: _buildMainContent()),
              _buildAzRail(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLeftRail() {
    final kindLabel = _kind == 'series' ? 'All series' : 'All movies';
    return Container(
      width: 264,
      decoration: BoxDecoration(
        color: _railDark,
        border: Border(
          right: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Row(
              children: [
                Text(
                  'FLOX',
                  style: TextStyle(
                    color: _accentCyan,
                    fontSize: FloxTypography.sectionHeaderSize,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.4,
                  ),
                ),
                const Spacer(),
                Text(
                  '$_totalCount',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.6),
                    fontSize: FloxTypography.badgeSize,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: FocusTraversalGroup(
              policy: OrderedTraversalPolicy(),
              child: Row(
                children: [
                  Expanded(
                    child: FocusTraversalOrder(
                      order: const NumericFocusOrder(0),
                      child: _VodTogglePill(
                        focusNode: _modeLiveFocus,
                        label: 'Live TV',
                        selected: false,
                        onKeyEvent: (_, event) {
                          if (event is! KeyDownEvent &&
                              event is! KeyRepeatEvent) {
                            return KeyEventResult.ignored;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                            _modeMoviesFocus.requestFocus();
                            return KeyEventResult.handled;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                            return KeyEventResult.handled;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                            _firstRailItemFocus.requestFocus();
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        onPressed: _returnToLiveTv,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: FocusTraversalOrder(
                      order: const NumericFocusOrder(1),
                      child: _VodTogglePill(
                        focusNode: _modeMoviesFocus,
                        label: 'Movies',
                        selected: _kind == 'movie',
                        onKeyEvent: (_, event) {
                          if (event is! KeyDownEvent &&
                              event is! KeyRepeatEvent) {
                            return KeyEventResult.ignored;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                            _modeLiveFocus.requestFocus();
                            return KeyEventResult.handled;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                            _modeSeriesFocus.requestFocus();
                            return KeyEventResult.handled;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                            _firstRailItemFocus.requestFocus();
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        onPressed: () => _switchKind('movie'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: FocusTraversalOrder(
                      order: const NumericFocusOrder(2),
                      child: _VodTogglePill(
                        focusNode: _modeSeriesFocus,
                        label: 'Series',
                        selected: _kind == 'series',
                        onKeyEvent: (_, event) {
                          if (event is! KeyDownEvent &&
                              event is! KeyRepeatEvent) {
                            return KeyEventResult.ignored;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                            _modeMoviesFocus.requestFocus();
                            return KeyEventResult.handled;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                            return KeyEventResult.handled;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                            _firstRailItemFocus.requestFocus();
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        onPressed: () => _switchKind('series'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                _VodRailRow(
                  focusNode: _firstRailItemFocus,
                  icon: Icons.search,
                  label: 'Search',
                  selected: _showSearchBar || _searchQuery.isNotEmpty,
                  onArrowUp: () {
                    (_kind == 'series' ? _modeSeriesFocus : _modeMoviesFocus)
                        .requestFocus();
                  },
                  onPressed: () => setState(() => _showSearchBar = !_showSearchBar),
                ),
                _VodRailRow(
                  icon: _kind == 'series' ? Icons.tv : Icons.movie_outlined,
                  label: kindLabel,
                  selected: _filterMode == 'all' && _selectedGroup == 'All',
                  onPressed: () {
                    setState(() {
                      _filterMode = 'all';
                      _selectedGroup = 'All';
                    });
                    _reloadItems(resetOffset: true);
                  },
                ),
                _VodRailRow(
                  icon: Icons.schedule,
                  label: 'Recently added',
                  selected: _filterMode == 'recent' && _selectedGroup == 'All',
                  onPressed: () {
                    setState(() {
                      _filterMode = 'recent';
                      _selectedGroup = 'All';
                    });
                    _reloadItems(resetOffset: true);
                  },
                ),
                _VodRailRow(
                  icon: Icons.star_outline,
                  label: 'Favorites',
                  countText: _favoriteIds.isNotEmpty ? '${_favoriteIds.length}' : null,
                  selected: _filterMode == 'favorites' && _selectedGroup == 'All',
                  onPressed: () {
                    setState(() {
                      _filterMode = 'favorites';
                      _selectedGroup = 'All';
                    });
                    _reloadItems(resetOffset: true);
                  },
                ),
                _VodRailRow(
                  icon: Icons.visibility_off_outlined,
                  label: 'Hidden',
                  selected: _filterMode == 'hidden' && _selectedGroup == 'All',
                  onPressed: () {
                    setState(() {
                      _filterMode = 'hidden';
                      _selectedGroup = 'All';
                    });
                    _reloadItems(resetOffset: true);
                  },
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(8, 12, 8, 6),
                  child: Text(
                    'CATEGORIES',
                    style: TextStyle(
                      color: Colors.white38,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
                for (final g in _groups)
                  _VodRailRow(
                    icon: Icons.folder_outlined,
                    label: g.name,
                    countText: '${g.count}',
                    selected: _selectedGroup == g.name,
                    onPressed: () {
                      setState(() {
                        _selectedGroup = g.name;
                        _filterMode = 'all';
                      });
                      _reloadItems(resetOffset: true);
                    },
                  ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.35),
              border: Border(
                top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '< Back',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  'Hold OK: Menu',
                  style: TextStyle(
                    color: _accentCyan.withValues(alpha: 0.85),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMainContent() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_showSearchBar)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 12, 0),
            child: TextField(
              controller: _searchCtrl,
              autofocus: true,
              style: const TextStyle(color: Colors.white, fontSize: 14),
              decoration: InputDecoration(
                hintText: 'Search ${_kind == 'series' ? 'series' : 'movies'}...',
                hintStyle: const TextStyle(color: Colors.white38),
                filled: true,
                fillColor: const Color(0xFF141D2F),
                prefixIcon: const Icon(Icons.search, color: _accentCyan),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white54),
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() {
                      _searchQuery = '';
                      _showSearchBar = false;
                    });
                    _reloadItems(resetOffset: true);
                  },
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: _accentCyan.withValues(alpha: 0.4)),
                ),
              ),
              onSubmitted: (val) {
                setState(() => _searchQuery = val.trim());
                _reloadItems(resetOffset: true);
              },
              onChanged: (val) {
                setState(() => _searchQuery = val.trim());
                _reloadItems(resetOffset: true);
              },
            ),
          ),
        _buildTopSynopsisBanner(),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: _accentCyan))
              : _items.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.video_library_outlined,
                            size: 46,
                            color: Colors.white.withValues(alpha: 0.35),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'No ${_kind == 'series' ? 'series' : 'movies'} match this filter',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Update your IPTV playlist in Settings -> IPTV or pick another category.',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.45),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    )
                  : GridView.builder(
                      controller: _gridScroll,
                      padding: const EdgeInsets.fromLTRB(18, 10, 12, 24),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 5,
                        childAspectRatio: 0.67,
                        crossAxisSpacing: 14,
                        mainAxisSpacing: 14,
                      ),
                      itemCount: _items.length,
                      itemBuilder: (context, idx) {
                        final item = _items[idx];
                        return _VodPosterCard(
                          item: item,
                          isFavorite: _favoriteIds.contains(item.id),
                          onFocusGained: () {
                            if (_focusedItem?.id != item.id) {
                              setState(() => _focusedItem = item);
                            }
                          },
                          onPressed: () => _openItemDetails(item),
                          onLongPress: () => _showItemActionMenu(item),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  Widget _buildTopSynopsisBanner() {
    final item = _focusedItem;
    if (item == null) return const SizedBox(height: 12);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFF131B2E),
            _bgDark.withValues(alpha: 0.9),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (item.releaseDate.isNotEmpty) ...[
                const SizedBox(width: 10),
                _MetaBadge(item.releaseDate),
              ],
              if (item.rating.isNotEmpty) ...[
                const SizedBox(width: 8),
                _MetaBadge('★ ${item.rating}', highlight: true),
              ],
              if (item.genre.isNotEmpty) ...[
                const SizedBox(width: 8),
                _MetaBadge(item.genre),
              ],
            ],
          ),
          const SizedBox(height: 5),
          Text(
            item.plot.isNotEmpty
                ? item.plot
                : '${item.group} • Press OK for details & playback, or Hold OK for options.',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.72),
              fontSize: 12.5,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAzRail() {
    return Container(
      width: 34,
      margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(10),
      ),
      child: ListView.builder(
        itemCount: _azRailLetters.length,
        itemBuilder: (context, idx) {
          final label = _azRailLetters[idx];
          final active = (label == 'All' && _selectedLetter.isEmpty) ||
              _selectedLetter == label;
          return _AzRailButton(
            label: label,
            active: active,
            onPressed: () {
              setState(() {
                _selectedLetter = label == 'All' ? '' : label;
              });
              _reloadItems(resetOffset: true);
            },
          );
        },
      ),
    );
  }
}

class _VodTogglePill extends StatefulWidget {
  final FocusNode? focusNode;
  final String label;
  final bool selected;
  final KeyEventResult Function(FocusNode, KeyEvent)? onKeyEvent;
  final VoidCallback onPressed;

  const _VodTogglePill({
    this.focusNode,
    required this.label,
    required this.selected,
    this.onKeyEvent,
    required this.onPressed,
  });

  @override
  State<_VodTogglePill> createState() => _VodTogglePillState();
}

class _VodTogglePillState extends State<_VodTogglePill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: widget.focusNode,
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: widget.onKeyEvent,
      onTap: widget.onPressed,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: widget.selected
              ? const Color(0xFF00E5FF).withValues(alpha: 0.22)
              : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: _focused
                ? const Color(0xFF00E5FF)
                : widget.selected
                    ? const Color(0xFF00E5FF).withValues(alpha: 0.65)
                    : Colors.white12,
            width: _focused ? 2.5 : 1.2,
          ),
        ),
        child: Text(
          widget.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: widget.selected || _focused ? Colors.white : Colors.white70,
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _VodRailRow extends StatefulWidget {
  final FocusNode? focusNode;
  final IconData icon;
  final String label;
  final String? countText;
  final bool selected;
  final VoidCallback? onArrowUp;
  final VoidCallback onPressed;

  const _VodRailRow({
    this.focusNode,
    required this.icon,
    required this.label,
    this.countText,
    required this.selected,
    this.onArrowUp,
    required this.onPressed,
  });

  @override
  State<_VodRailRow> createState() => _VodRailRowState();
}

class _VodRailRowState extends State<_VodRailRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: FloxTvFocusable(
        focusNode: widget.focusNode,
        onFocusChange: (f) => setState(() => _focused = f),
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.arrowUp &&
              widget.onArrowUp != null) {
            widget.onArrowUp!();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: _focused
                ? const Color(0xFF00E5FF).withValues(alpha: 0.18)
                : widget.selected
                    ? Colors.white.withValues(alpha: 0.11)
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: _focused ? const Color(0xFF00E5FF) : Colors.transparent,
              width: 2.2,
            ),
          ),
          child: Row(
            children: [
              Icon(
                widget.icon,
                size: 16,
                color: _focused || widget.selected
                    ? const Color(0xFF00E5FF)
                    : Colors.white60,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _focused || widget.selected
                        ? Colors.white
                        : Colors.white70,
                    fontSize: 13,
                    fontWeight:
                        widget.selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
              if (widget.countText != null)
                Text(
                  widget.countText!,
                  style: TextStyle(
                    color: _focused ? Colors.white : Colors.white54,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VodPosterCard extends StatefulWidget {
  final FloxVodItem item;
  final bool isFavorite;
  final VoidCallback onFocusGained;
  final VoidCallback onPressed;
  final VoidCallback onLongPress;

  const _VodPosterCard({
    required this.item,
    required this.isFavorite,
    required this.onFocusGained,
    required this.onPressed,
    required this.onLongPress,
  });

  @override
  State<_VodPosterCard> createState() => _VodPosterCardState();
}

class _VodPosterCardState extends State<_VodPosterCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      onLongPress: widget.onLongPress,
      onFocusChange: (f) {
        setState(() => _focused = f);
        if (f) widget.onFocusGained();
      },
      onTap: widget.onPressed,
      child: AnimatedScale(
        scale: _focused ? 1.04 : 1.0,
        duration: const Duration(milliseconds: 120),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF131B2E),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _focused
                  ? const Color(0xFF00E5FF)
                  : Colors.white.withValues(alpha: 0.1),
              width: _focused ? 2.5 : 1.0,
            ),
            boxShadow: _focused
                ? [
                    BoxShadow(
                      color: const Color(0xFF00E5FF).withValues(alpha: 0.35),
                      blurRadius: 14,
                      spreadRadius: 1,
                    ),
                  ]
                : const [],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (widget.item.posterUrl.isNotEmpty)
                  Image.network(
                    widget.item.posterUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _posterFallback(),
                  )
                else
                  _posterFallback(),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(8, 18, 8, 7),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.9),
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                    child: Text(
                      widget.item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                if (widget.isFavorite)
                  const Positioned(
                    top: 6,
                    right: 6,
                    child: Icon(
                      Icons.star,
                      size: 16,
                      color: Color(0xFF00E5FF),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _posterFallback() {
    return Container(
      color: const Color(0xFF182238),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(10),
      child: Icon(
        widget.item.isSeries ? Icons.tv : Icons.movie_creation_outlined,
        size: 36,
        color: Colors.white24,
      ),
    );
  }
}

class _AzRailButton extends StatefulWidget {
  final String label;
  final bool active;
  final VoidCallback onPressed;

  const _AzRailButton({
    required this.label,
    required this.active,
    required this.onPressed,
  });

  @override
  State<_AzRailButton> createState() => _AzRailButtonState();
}

class _AzRailButtonState extends State<_AzRailButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      onFocusChange: (f) => setState(() => _focused = f),
      onTap: widget.onPressed,
      child: Container(
        height: 22,
        margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _focused
              ? const Color(0xFF00E5FF)
              : widget.active
                  ? const Color(0xFF00E5FF).withValues(alpha: 0.28)
                  : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          widget.label,
          style: TextStyle(
            color: _focused
                ? Colors.black
                : widget.active
                    ? Colors.white
                    : Colors.white60,
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _MetaBadge extends StatelessWidget {
  final String text;
  final bool highlight;

  const _MetaBadge(this.text, {this.highlight = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: highlight
            ? const Color(0xFF00E5FF).withValues(alpha: 0.2)
            : Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: highlight
              ? const Color(0xFF00E5FF).withValues(alpha: 0.6)
              : Colors.white12,
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: highlight ? const Color(0xFF00E5FF) : Colors.white70,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Two-column Series / Movie Details Screen with Poster Art on the left and
/// Title, Season/Episode Counts, Genre Tags, Synopsis, `Season X` pill selector,
/// glowing cyan episode rows (`1  Title - S01E01 - Episode 1`), and
/// `▶ Mark as watched` toggle at the bottom.
class FloxVodDetailsScreen extends StatefulWidget {
  final FloxVodItem item;

  const FloxVodDetailsScreen({super.key, required this.item});

  @override
  State<FloxVodDetailsScreen> createState() => _FloxVodDetailsScreenState();
}

class _FloxVodDetailsScreenState extends State<FloxVodDetailsScreen> {
  static const Color _accentCyan = Color(0xFF00E5FF);

  FloxVodSeriesDetails? _seriesDetails;
  int _selectedSeasonIdx = 0;
  bool _loadingSeries = false;
  FloxWatchHistoryItem? _itemHistory;
  Map<String, FloxWatchHistoryItem> _episodeHistory = const {};
  bool _isFavorite = false;

  @override
  void initState() {
    super.initState();
    _loadDetails();
  }

  Future<void> _loadDetails() async {
    final db = FloxIptvDatabase.instance;
    final favs = await db.getFavoriteIds(widget.item.kind);
    final hist = await db.getWatchHistory(widget.item.id);
    if (!mounted) return;
    setState(() {
      _isFavorite = favs.contains(widget.item.id);
      _itemHistory = hist;
    });

    if (widget.item.isSeries) {
      setState(() => _loadingSeries = true);
      final details = await db.fetchSeriesDetails(widget.item);
      final epHist = await db.getWatchHistoryForParent(widget.item.id);
      if (!mounted) return;
      setState(() {
        _seriesDetails = details;
        _episodeHistory = epHist;
        _loadingSeries = false;
      });
    }
  }

  Future<void> _playMovie({bool restart = false}) async {
    final resumePos = (!restart &&
            _itemHistory != null &&
            !_itemHistory!.watched &&
            _itemHistory!.positionMs > 10000)
        ? Duration(milliseconds: _itemHistory!.positionMs)
        : Duration.zero;

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxPlayerScreen(
          title: widget.item.name,
          subtitle: widget.item.group,
          streamUrl: widget.item.streamUrl,
          isLive: false,
          historyId: widget.item.id,
          historyKind: 'vod_movie',
          posterUrl: widget.item.posterUrl,
          initialPosition: resumePos,
          customHeaders: FloxPlayerService.buildPlaybackHeaders(
            customHeader: widget.item.customHeader,
          ),
        ),
      ),
    );
    await _loadDetails();
  }

  Future<void> _playEpisode(FloxVodSeason season, FloxVodEpisode ep) async {
    final epHistoryId = '${widget.item.id}::${ep.id}';
    final existing = _episodeHistory[epHistoryId];
    final resumePos = (existing != null &&
            !existing.watched &&
            existing.positionMs > 10000)
        ? Duration(milliseconds: existing.positionMs)
        : Duration.zero;

    final allSeasonEps = season.episodes;
    final currentIdx = allSeasonEps.indexWhere((e) => e.id == ep.id);
    final queue = [
      for (final e in allSeasonEps)
        FloxPlayerEpisodeItem(
          historyId: '${widget.item.id}::${e.id}',
          title: '${widget.item.name} - ${e.formattedCode} - ${e.title}',
          streamUrl: e.streamUrl,
          seasonNum: e.seasonNumber,
          episodeNum: e.episodeNumber,
        ),
    ];

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxPlayerScreen(
          title: '${widget.item.name} - ${ep.formattedCode} - ${ep.title}',
          subtitle: season.title,
          streamUrl: ep.streamUrl,
          isLive: false,
          historyId: epHistoryId,
          historyKind: 'vod_series',
          historyParentId: widget.item.id,
          seasonNumber: ep.seasonNumber,
          episodeNumber: ep.episodeNumber,
          posterUrl: widget.item.posterUrl,
          initialPosition: resumePos,
          episodeQueue: queue,
          initialQueueIndex: currentIdx < 0 ? 0 : currentIdx,
          customHeaders: FloxPlayerService.buildPlaybackHeaders(
            customHeader: widget.item.customHeader,
          ),
        ),
      ),
    );
    await _loadDetails();
  }

  Future<void> _toggleWatched() async {
    final nextWatched = !(_itemHistory?.watched ?? false);
    await FloxIptvDatabase.instance.upsertWatchHistory(
      itemId: widget.item.id,
      kind: widget.item.isSeries ? 'vod_series' : 'vod_movie',
      title: widget.item.name,
      subtitle: widget.item.group,
      poster: widget.item.posterUrl,
      streamUrl: widget.item.streamUrl,
      positionMs: nextWatched ? 1000 : 0,
      durationMs: 1000,
      watched: nextWatched,
    );
    await _loadDetails();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final details = _seriesDetails;
    final plot = details?.plot ?? item.plot;
    final genre = details?.genre ?? item.genre;
    final releaseDate = details?.releaseDate ?? item.releaseDate;
    final rating = details?.rating ?? item.rating;
    final isWatched = _itemHistory?.watched ?? false;

    final seasons = details?.seasons ?? const <FloxVodSeason>[];
    final activeSeason = (seasons.isNotEmpty && _selectedSeasonIdx < seasons.length)
        ? seasons[_selectedSeasonIdx]
        : null;

    return Scaffold(
      backgroundColor: const Color(0xFF080C14),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Left Poster Column
              SizedBox(
                width: 280,
                child: Column(
                  children: [
                    AspectRatio(
                      aspectRatio: 0.68,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: _accentCyan.withValues(alpha: 0.3),
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.65),
                              blurRadius: 24,
                              offset: const Offset(0, 12),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(13),
                          child: item.posterUrl.isNotEmpty
                              ? Image.network(
                                  item.posterUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Container(
                                    color: const Color(0xFF141C2E),
                                    child: const Icon(
                                      Icons.movie_outlined,
                                      size: 56,
                                      color: Colors.white24,
                                    ),
                                  ),
                                )
                              : Container(
                                  color: const Color(0xFF141C2E),
                                  child: const Icon(
                                    Icons.movie_outlined,
                                    size: 56,
                                    color: Colors.white24,
                                  ),
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: _DetailsActionButton(
                            icon: Icons.arrow_back,
                            label: 'Back',
                            onPressed: () => Navigator.of(context).maybePop(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _DetailsActionButton(
                            icon: _isFavorite ? Icons.star : Icons.star_border,
                            label: _isFavorite ? 'Saved' : 'Favorite',
                            highlight: _isFavorite,
                            onPressed: () async {
                              await FloxIptvDatabase.instance.toggleFavorite(
                                itemId: item.id,
                                kind: item.kind,
                                name: item.name,
                                groupName: item.group,
                                logo: item.posterUrl,
                              );
                              await _loadDetails();
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 28),
              // Right Metadata + Seasons/Episodes or Movie Play Column
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 6,
                      children: [
                        if (releaseDate.isNotEmpty) _MetaBadge(releaseDate),
                        if (rating.isNotEmpty)
                          _MetaBadge('★ $rating', highlight: true),
                        if (item.isSeries && details != null)
                          _MetaBadge(
                            '${seasons.length} Season${seasons.length == 1 ? '' : 's'} • ${details.totalEpisodes} Episodes',
                            highlight: true,
                          ),
                        if (!item.isSeries && item.duration.isNotEmpty)
                          _MetaBadge(item.duration),
                        for (final g in genre
                            .split(',')
                            .map((e) => e.trim())
                            .where((e) => e.isNotEmpty)
                            .take(4))
                          _MetaBadge(g),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      plot.isNotEmpty ? plot : 'Available on FLOX.',
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.78),
                        fontSize: 14,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (!item.isSeries) ...[
                      Row(
                        children: [
                          _DetailsActionButton(
                            icon: Icons.play_arrow_rounded,
                            label: (_itemHistory != null &&
                                    !isWatched &&
                                    _itemHistory!.positionMs > 10000)
                                ? 'Resume Movie'
                                : 'Play Movie',
                            highlight: true,
                            onPressed: () => _playMovie(restart: false),
                          ),
                          if (_itemHistory != null &&
                              !isWatched &&
                              _itemHistory!.positionMs > 10000) ...[
                            const SizedBox(width: 12),
                            _DetailsActionButton(
                              icon: Icons.replay,
                              label: 'Start from Beginning',
                              onPressed: () => _playMovie(restart: true),
                            ),
                          ],
                        ],
                      ),
                      const Spacer(),
                    ] else ...[
                      if (_loadingSeries)
                        const Expanded(
                          child: Center(
                            child: CircularProgressIndicator(color: _accentCyan),
                          ),
                        )
                      else ...[
                        if (seasons.isNotEmpty)
                          SizedBox(
                            height: 40,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: seasons.length,
                              separatorBuilder: (_, __) => const SizedBox(width: 8),
                              itemBuilder: (context, idx) {
                                final s = seasons[idx];
                                return _VodTogglePill(
                                  label: s.title,
                                  selected: _selectedSeasonIdx == idx,
                                  onPressed: () =>
                                      setState(() => _selectedSeasonIdx = idx),
                                );
                              },
                            ),
                          ),
                        const SizedBox(height: 12),
                        Expanded(
                          child: activeSeason == null || activeSeason.episodes.isEmpty
                              ? Center(
                                  child: Text(
                                    'No episodes returned by provider for this series.',
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.55),
                                    ),
                                  ),
                                )
                              : ListView.separated(
                                  itemCount: activeSeason.episodes.length,
                                  separatorBuilder: (_, __) =>
                                      const SizedBox(height: 8),
                                  itemBuilder: (context, idx) {
                                    final ep = activeSeason.episodes[idx];
                                    final epHist =
                                        _episodeHistory['${item.id}::${ep.id}'];
                                    return _EpisodeFocusRow(
                                      index: idx + 1,
                                      seriesTitle: item.name,
                                      episode: ep,
                                      history: epHist,
                                      onPressed: () => _playEpisode(activeSeason, ep),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ],
                    const SizedBox(height: 12),
                    _DetailsActionButton(
                      icon: isWatched
                          ? Icons.check_circle
                          : Icons.play_arrow_outlined,
                      label: isWatched ? 'Watched' : 'Mark as watched',
                      highlight: isWatched,
                      onPressed: _toggleWatched,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EpisodeFocusRow extends StatefulWidget {
  final int index;
  final String seriesTitle;
  final FloxVodEpisode episode;
  final FloxWatchHistoryItem? history;
  final VoidCallback onPressed;

  const _EpisodeFocusRow({
    required this.index,
    required this.seriesTitle,
    required this.episode,
    this.history,
    required this.onPressed,
  });

  @override
  State<_EpisodeFocusRow> createState() => _EpisodeFocusRowState();
}

class _EpisodeFocusRowState extends State<_EpisodeFocusRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final hist = widget.history;
    final progress = hist?.progress ?? 0.0;
    final watched = hist?.watched ?? false;
    final rowTitle =
        '${widget.index}  ${widget.seriesTitle} - ${widget.episode.formattedCode} - ${widget.episode.title}';

    return FloxTvFocusable(
      onFocusChange: (f) => setState(() => _focused = f),
      onTap: widget.onPressed,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: _focused
              ? const Color(0xFF00E5FF).withValues(alpha: 0.16)
              : const Color(0xFF111827),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: _focused ? const Color(0xFF00E5FF) : Colors.white12,
            width: _focused ? 2.4 : 1.0,
          ),
          boxShadow: _focused
              ? [
                  BoxShadow(
                    color: const Color(0xFF00E5FF).withValues(alpha: 0.25),
                    blurRadius: 12,
                  ),
                ]
              : const [],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    rowTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _focused ? Colors.white : Colors.white.withValues(alpha: 0.9),
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (widget.episode.duration.isNotEmpty) ...[
                  const SizedBox(width: 10),
                  Text(
                    widget.episode.duration,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.5),
                      fontSize: 12,
                    ),
                  ),
                ],
                if (watched) ...[
                  const SizedBox(width: 8),
                  const Icon(Icons.check_circle, size: 17, color: Color(0xFF00E5FF)),
                ],
              ],
            ),
            if (progress > 0.02 && !watched) ...[
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 3,
                  backgroundColor: Colors.white12,
                  valueColor:
                      const AlwaysStoppedAnimation<Color>(Color(0xFF00E5FF)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DetailsActionButton extends StatefulWidget {
  final IconData icon;
  final String label;
  final bool highlight;
  final VoidCallback onPressed;

  const _DetailsActionButton({
    required this.icon,
    required this.label,
    this.highlight = false,
    required this.onPressed,
  });

  @override
  State<_DetailsActionButton> createState() => _DetailsActionButtonState();
}

class _DetailsActionButtonState extends State<_DetailsActionButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      onFocusChange: (f) => setState(() => _focused = f),
      onTap: widget.onPressed,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: _focused
              ? const Color(0xFF00E5FF).withValues(alpha: 0.25)
              : widget.highlight
                  ? const Color(0xFF00E5FF).withValues(alpha: 0.16)
                  : Colors.white.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: _focused
                ? const Color(0xFF00E5FF)
                : widget.highlight
                    ? const Color(0xFF00E5FF).withValues(alpha: 0.6)
                    : Colors.white12,
            width: _focused ? 2.5 : 1.2,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              widget.icon,
              size: 18,
              color: _focused || widget.highlight
                  ? const Color(0xFF00E5FF)
                  : Colors.white70,
            ),
            const SizedBox(width: 8),
            Text(
              widget.label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
