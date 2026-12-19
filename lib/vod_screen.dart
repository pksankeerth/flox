import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'flox_media_engine.dart';
import 'flox_typography.dart';
import 'iptv_service.dart';
import 'player_screen.dart';
import 'tv_focus.dart';
import 'widgets/flox_poster_artwork.dart';

enum _BrowserZone { tabs, sidebar, grid }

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

  static const int _gridColumns = 5;
  static const double _sidebarRowHeight = 42.0;
  static const double _categoriesHeaderHeight = 26.0;

  late String _kind; // 'movie' | 'series'
  String _filterMode = 'all'; // 'all' | 'recent' | 'favorites' | 'hidden'
  String _selectedGroup = 'All';
  String _selectedLetter = '';
  String _searchQuery = '';
  bool _showSearchBar = false;

  // Deterministic Zone + Index focus state machine (Wave 27.3)
  _BrowserZone _zone = _BrowserZone.tabs;
  int _activeTabIndex = 1; // 0 = Live TV, 1 = Movies, 2 = Series
  int _focusedTabIndex = 1;
  int _selectedSidebarIndex = 1; // 0 = Search, 1 = All, 2 = Recent, 3 = Fav, 4 = Hidden, 5+ = Categories
  int _focusedSidebarIndex = 1;
  int _focusedGridIndex = 0;
  bool _isEditingSearch = false;
  String _lastKeyLabel = 'init';
  double _gridViewportWidth = 0.0;
  int _loadSeq = 0;
  Timer? _tabSwitchDebounce;

  List<FloxGroupCount> _groups = const [];
  List<FloxVodItem> _items = const [];
  int _totalCount = 0;
  bool _loading = true;
  bool _loadingMore = false;
  FloxVodItem? _focusedItem;
  Set<String> _favoriteIds = const {};

  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _sidebarScroll = ScrollController();
  final ScrollController _gridScroll = ScrollController();
  final FocusNode _rootFocus = FocusNode(debugLabel: 'flox_vod_root');
  final FocusNode _searchFocusNode = FocusNode(
    debugLabel: 'flox_vod_search_input',
    canRequestFocus: false,
  );

  int get _sidebarCount => 5 + _groups.length;

  @override
  void initState() {
    super.initState();
    _kind = widget.initialKind == 'series' ? 'series' : 'movie';
    _activeTabIndex = _kind == 'series' ? 2 : 1;
    _focusedTabIndex = _activeTabIndex;
    _rootFocus.addListener(_onRootFocusChanged);
    _searchFocusNode.addListener(_onSearchFocusChanged);
    _gridScroll.addListener(_onGridScroll);
    FloxIptvDatabase.instance.revision.addListener(_onDbChanged);
    _loadInitial();
    _requestRootFocus();
  }

  @override
  void dispose() {
    _tabSwitchDebounce?.cancel();
    FloxIptvDatabase.instance.revision.removeListener(_onDbChanged);
    _rootFocus.removeListener(_onRootFocusChanged);
    _searchFocusNode.removeListener(_onSearchFocusChanged);
    _sidebarScroll.dispose();
    _gridScroll.dispose();
    _searchCtrl.dispose();
    _rootFocus.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _onRootFocusChanged() {
    if (mounted) setState(() {});
  }

  void _onSearchFocusChanged() {
    if (!_searchFocusNode.hasFocus && _isEditingSearch && mounted) {
      _exitSearchEditing();
    }
  }

  void _requestRootFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_rootFocus.context != null && _rootFocus.canRequestFocus) {
        _rootFocus.requestFocus();
      }
    });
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
    final seq = ++_loadSeq;
    setState(() => _loading = true);
    await _loadGroupsAndFavorites(seq: seq);
    if (!mounted || seq != _loadSeq) return;
    await _reloadItems(resetOffset: true, seq: seq);
  }

  Future<void> _loadGroupsAndFavorites({int? seq}) async {
    final targetSeq = seq ?? _loadSeq;
    final db = FloxIptvDatabase.instance;
    final results = await Future.wait([
      db.queryVodGroups(_kind),
      db.getFavoriteIds(_kind),
    ]);
    if (!mounted || targetSeq != _loadSeq) return;
    setState(() {
      _groups = results[0] as List<FloxGroupCount>;
      _favoriteIds = results[1] as Set<String>;
      final maxSide = math.max(0, _sidebarCount - 1);
      if (_selectedSidebarIndex > maxSide) _selectedSidebarIndex = 1;
      if (_focusedSidebarIndex > maxSide) _focusedSidebarIndex = _selectedSidebarIndex;
    });
  }

  Future<void> _reloadItems({bool resetOffset = true, int? seq}) async {
    final targetSeq = seq ?? ++_loadSeq;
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
    if (!mounted || targetSeq != _loadSeq) return;
    setState(() {
      _items = res.items;
      _totalCount = res.total;
      _loading = false;
      _loadingMore = false;
      if (resetOffset) {
        _focusedGridIndex = 0;
      } else if (_items.isNotEmpty) {
        _focusedGridIndex = _focusedGridIndex.clamp(0, _items.length - 1);
      } else {
        _focusedGridIndex = 0;
      }
      _focusedItem = _items.isNotEmpty
          ? _items[_focusedGridIndex.clamp(0, _items.length - 1)]
          : null;
    });
    if (resetOffset && _gridScroll.hasClients) {
      _gridScroll.jumpTo(0);
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _items.length >= _totalCount) return;
    final seq = _loadSeq;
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
    if (!mounted || seq != _loadSeq) return;
    setState(() {
      _items = [..._items, ...res.items];
      _totalCount = res.total;
      _loadingMore = false;
    });
  }

  void _returnToLiveTv() {
    _tabSwitchDebounce?.cancel();
    if (widget.onBack != null) {
      widget.onBack!();
    } else {
      Navigator.of(context).pop();
    }
  }

  void _switchKind(String nextKind, {bool keepZoneOnTabs = false}) {
    final nextTab = nextKind == 'series' ? 2 : 1;
    if (_kind == nextKind && _activeTabIndex == nextTab) return;
    setState(() {
      _kind = nextKind;
      _activeTabIndex = nextTab;
      if (!keepZoneOnTabs) {
        _focusedTabIndex = nextTab;
      }
      _selectedGroup = 'All';
      _filterMode = 'all';
      _selectedSidebarIndex = 1;
      _focusedSidebarIndex = 1;
      _focusedGridIndex = 0;
      _selectedLetter = '';
      _searchQuery = '';
      _searchCtrl.clear();
    });
    if (_sidebarScroll.hasClients) {
      _sidebarScroll.jumpTo(0);
    }
    _loadInitial();
  }

  void _scheduleTabPreview(int tabIndex) {
    _tabSwitchDebounce?.cancel();
    if (tabIndex == 0) return;
    final nextKind = tabIndex == 2 ? 'series' : 'movie';
    if (_kind == nextKind) return;
    _tabSwitchDebounce = Timer(const Duration(milliseconds: 200), () {
      if (!mounted) return;
      _switchKind(nextKind, keepZoneOnTabs: true);
    });
  }

  void _activateTab(int tabIndex, {required bool moveToSidebar}) {
    _tabSwitchDebounce?.cancel();
    if (tabIndex == 0) {
      _returnToLiveTv();
      return;
    }
    final nextKind = tabIndex == 2 ? 'series' : 'movie';
    if (_kind != nextKind) {
      _switchKind(nextKind, keepZoneOnTabs: !moveToSidebar);
    }
    if (moveToSidebar) {
      setState(() {
        _activeTabIndex = tabIndex;
        _focusedTabIndex = tabIndex;
        _zone = _BrowserZone.sidebar;
        _focusedSidebarIndex = _selectedSidebarIndex.clamp(0, math.max(0, _sidebarCount - 1));
      });
      _scrollSidebarTo(_focusedSidebarIndex);
    }
  }

  void _activateSidebarIndex(int index) {
    if (index < 0 || index >= _sidebarCount) return;
    if (index == 0) {
      _enterSearchEditing();
      return;
    }
    setState(() {
      _selectedSidebarIndex = index;
      _focusedSidebarIndex = index;
      _focusedGridIndex = 0;
      if (index == 1) {
        _filterMode = 'all';
        _selectedGroup = 'All';
      } else if (index == 2) {
        _filterMode = 'recent';
        _selectedGroup = 'All';
      } else if (index == 3) {
        _filterMode = 'favorites';
        _selectedGroup = 'All';
      } else if (index == 4) {
        _filterMode = 'hidden';
        _selectedGroup = 'All';
      } else {
        final groupIdx = index - 5;
        if (groupIdx >= 0 && groupIdx < _groups.length) {
          _selectedGroup = _groups[groupIdx].name;
          _filterMode = 'all';
        }
      }
    });
    _reloadItems(resetOffset: true);
  }

  void _enterSearchEditing() {
    setState(() {
      _showSearchBar = true;
      _isEditingSearch = true;
      _zone = _BrowserZone.sidebar;
      _focusedSidebarIndex = 0;
      _searchFocusNode.canRequestFocus = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_searchFocusNode.context != null && _searchFocusNode.canRequestFocus) {
        _searchFocusNode.requestFocus();
        SystemChannels.textInput.invokeMethod<void>('TextInput.show');
      }
    });
  }

  void _exitSearchEditing() {
    if (!_isEditingSearch && !_searchFocusNode.canRequestFocus) return;
    setState(() {
      _isEditingSearch = false;
      _searchFocusNode.canRequestFocus = false;
      _zone = _BrowserZone.sidebar;
      _focusedSidebarIndex = 0;
    });
    _searchFocusNode.unfocus();
    SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
    _requestRootFocus();
  }

  void _scrollSidebarTo(int index) {
    if (!_sidebarScroll.hasClients) return;
    final pos = _sidebarScroll.position;
    final itemTop = index * _sidebarRowHeight +
        (index > 5 ? _categoriesHeaderHeight : 0.0);
    final itemHeight =
        _sidebarRowHeight + (index == 5 ? _categoriesHeaderHeight : 0.0);
    final itemBottom = itemTop + itemHeight;
    final current = pos.pixels;
    final viewport = pos.viewportDimension;
    double? target;
    if (itemTop < current) {
      target = itemTop;
    } else if (itemBottom > current + viewport) {
      target = itemBottom - viewport;
    }
    if (target != null) {
      _sidebarScroll.jumpTo(target.clamp(0.0, pos.maxScrollExtent));
    }
  }

  void _scrollGridTo(int index) {
    if (!_gridScroll.hasClients || _gridViewportWidth <= 0) return;
    final pos = _gridScroll.position;
    final gridWidth = math.max(100.0, _gridViewportWidth - 30.0);
    final cardWidth = (gridWidth - (14.0 * (_gridColumns - 1))) / _gridColumns;
    final cardHeight = cardWidth / 0.67;
    final rowExtent = cardHeight + 14.0;
    final row = index ~/ _gridColumns;
    final rowTop = 10.0 + row * rowExtent;
    final rowBottom = rowTop + cardHeight;
    final current = pos.pixels;
    final viewport = pos.viewportDimension;
    double? target;
    if (rowTop < current) {
      target = rowTop;
    } else if (rowBottom > current + viewport) {
      target = rowBottom - viewport;
    }
    if (target != null) {
      _gridScroll.jumpTo(target.clamp(0.0, pos.maxScrollExtent));
    }
    if (index >= _items.length - 10 && _items.length < _totalCount) {
      _loadMore();
    }
  }

  Future<void> _showCategoryContextMenu(int sidebarIndex) async {
    final groupIdx = sidebarIndex - 5;
    if (groupIdx < 0 || groupIdx >= _groups.length) return;
    final group = _groups[groupIdx];
    await showFloxDialogWithFocusRestore<void>(
      context: context,
      returnFocusNode: _rootFocus,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF121A2B),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: _accentCyan.withValues(alpha: 0.45)),
        ),
        title: Text(
          group.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${group.count} titles in this category',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.72)),
            ),
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.folder_open, color: _accentCyan),
              title: const Text('Open Category', style: TextStyle(color: Colors.white)),
              onTap: () {
                Navigator.pop(ctx);
                _activateSidebarIndex(sidebarIndex);
              },
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    setState(() {
      _zone = _BrowserZone.sidebar;
      _focusedSidebarIndex = sidebarIndex;
    });
    _requestRootFocus();
  }

  Future<void> _showItemActionMenu(FloxVodItem item) async {
    final isFav = _favoriteIds.contains(item.id);
    await showFloxDialogWithFocusRestore<void>(
      context: context,
      returnFocusNode: _rootFocus,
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
    if (mounted) _requestRootFocus();
  }

  void _openItemDetails(FloxVodItem item, {int? gridIndex}) {
    if (gridIndex != null) {
      setState(() {
        _zone = _BrowserZone.grid;
        _focusedGridIndex = gridIndex;
        _focusedItem = item;
      });
    }
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => FloxVodDetailsScreen(item: item),
          ),
        )
        .then((_) {
          if (!mounted) return;
          setState(() {
            _zone = _BrowserZone.grid;
            if (_items.isNotEmpty) {
              _focusedGridIndex = _focusedGridIndex.clamp(0, _items.length - 1);
              _focusedItem = _items[_focusedGridIndex];
            }
          });
          _requestRootFocus();
        });
  }

  void _handleBackAction() {
    if (_isEditingSearch) {
      _exitSearchEditing();
      return;
    }
    if (_zone == _BrowserZone.grid) {
      setState(() {
        _zone = _BrowserZone.sidebar;
        _focusedSidebarIndex =
            _selectedSidebarIndex.clamp(0, math.max(0, _sidebarCount - 1));
      });
      _scrollSidebarTo(_focusedSidebarIndex);
      return;
    }
    if (_zone == _BrowserZone.sidebar) {
      setState(() {
        _zone = _BrowserZone.tabs;
        _focusedTabIndex = _activeTabIndex;
      });
      return;
    }
    _returnToLiveTv();
  }

  String _shortKeyLabel(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.arrowLeft) return 'Left';
    if (key == LogicalKeyboardKey.arrowRight) return 'Right';
    if (key == LogicalKeyboardKey.arrowUp) return 'Up';
    if (key == LogicalKeyboardKey.arrowDown) return 'Down';
    if (isTvSelectKey(key) || key == LogicalKeyboardKey.space) return 'OK';
    if (isTvBackKey(key)) return 'Back';
    if (isTvMenuKey(key)) return 'Menu';
    return key.keyLabel.isNotEmpty ? key.keyLabel : 'Key';
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;

    // While editing search text, only intercept Back/Escape or ArrowDown to exit.
    if (_isEditingSearch) {
      if (isTvBackKey(key) || key == LogicalKeyboardKey.arrowDown) {
        if (event is KeyDownEvent) {
          _lastKeyLabel = _shortKeyLabel(key);
          _exitSearchEditing();
        }
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (isTvBackKey(key)) {
      if (event is KeyDownEvent) {
        setState(() => _lastKeyLabel = 'Back');
        _handleBackAction();
      }
      return KeyEventResult.handled;
    }

    final isSelect = isTvSelectKey(key) || key == LogicalKeyboardKey.space;
    final isMenu = isTvMenuKey(key);
    final isArrowLeft = key == LogicalKeyboardKey.arrowLeft;
    final isArrowRight = key == LogicalKeyboardKey.arrowRight;
    final isArrowUp = key == LogicalKeyboardKey.arrowUp;
    final isArrowDown = key == LogicalKeyboardKey.arrowDown;

    if (!isSelect &&
        !isMenu &&
        !isArrowLeft &&
        !isArrowRight &&
        !isArrowUp &&
        !isArrowDown) {
      return KeyEventResult.ignored;
    }

    _lastKeyLabel = _shortKeyLabel(key);

    switch (_zone) {
      case _BrowserZone.tabs:
        if (isArrowLeft) {
          final next = math.max(0, _focusedTabIndex - 1);
          setState(() => _focusedTabIndex = next);
          _scheduleTabPreview(next);
          return KeyEventResult.handled;
        }
        if (isArrowRight) {
          final next = math.min(2, _focusedTabIndex + 1);
          setState(() => _focusedTabIndex = next);
          _scheduleTabPreview(next);
          return KeyEventResult.handled;
        }
        if (isArrowDown) {
          final int targetSide =
              _selectedSidebarIndex.clamp(0, math.max<int>(0, _sidebarCount - 1)).toInt();
          setState(() {
            _zone = _BrowserZone.sidebar;
            _focusedSidebarIndex = targetSide;
          });
          _scrollSidebarTo(targetSide);
          return KeyEventResult.handled;
        }
        if (isArrowUp) {
          setState(() {});
          return KeyEventResult.handled;
        }
        if (isSelect && event is KeyDownEvent) {
          _activateTab(_focusedTabIndex, moveToSidebar: true);
          return KeyEventResult.handled;
        }
        return KeyEventResult.handled;

      case _BrowserZone.sidebar:
        if (isArrowUp) {
          if (_focusedSidebarIndex <= 0) {
            setState(() {
              _zone = _BrowserZone.tabs;
              _focusedTabIndex = _activeTabIndex;
            });
          } else {
            final next = _focusedSidebarIndex - 1;
            setState(() => _focusedSidebarIndex = next);
            _scrollSidebarTo(next);
          }
          return KeyEventResult.handled;
        }
        if (isArrowDown) {
          final maxIdx = math.max(0, _sidebarCount - 1);
          final next = math.min(maxIdx, _focusedSidebarIndex + 1);
          setState(() => _focusedSidebarIndex = next);
          _scrollSidebarTo(next);
          return KeyEventResult.handled;
        }
        if (isArrowRight) {
          if (_items.isNotEmpty) {
            final targetGrid = _focusedGridIndex.clamp(0, _items.length - 1);
            setState(() {
              _zone = _BrowserZone.grid;
              _focusedGridIndex = targetGrid;
              _focusedItem = _items[targetGrid];
            });
            _scrollGridTo(targetGrid);
          } else {
            setState(() {});
          }
          return KeyEventResult.handled;
        }
        if (isArrowLeft) {
          setState(() {});
          return KeyEventResult.handled;
        }
        if (isMenu && event is KeyDownEvent && _focusedSidebarIndex >= 5) {
          _showCategoryContextMenu(_focusedSidebarIndex);
          return KeyEventResult.handled;
        }
        if (isSelect && event is KeyDownEvent) {
          _activateSidebarIndex(_focusedSidebarIndex);
          return KeyEventResult.handled;
        }
        return KeyEventResult.handled;

      case _BrowserZone.grid:
        final gridCount = _items.length;
        if (gridCount == 0) {
          setState(() {
            _zone = _BrowserZone.sidebar;
            _focusedSidebarIndex =
                _selectedSidebarIndex.clamp(0, math.max(0, _sidebarCount - 1));
          });
          return KeyEventResult.handled;
        }
        final idx = _focusedGridIndex.clamp(0, gridCount - 1);
        final col = idx % _gridColumns;
        if (isArrowLeft) {
          if (col == 0) {
            final int targetSide =
                _selectedSidebarIndex.clamp(0, math.max<int>(0, _sidebarCount - 1)).toInt();
            setState(() {
              _zone = _BrowserZone.sidebar;
              _focusedSidebarIndex = targetSide;
            });
            _scrollSidebarTo(targetSide);
          } else {
            final next = idx - 1;
            setState(() {
              _focusedGridIndex = next;
              _focusedItem = _items[next];
            });
            _scrollGridTo(next);
          }
          return KeyEventResult.handled;
        }
        if (isArrowRight) {
          if (col < _gridColumns - 1 && idx + 1 < gridCount) {
            final next = idx + 1;
            setState(() {
              _focusedGridIndex = next;
              _focusedItem = _items[next];
            });
            _scrollGridTo(next);
          } else {
            setState(() {});
          }
          return KeyEventResult.handled;
        }
        if (isArrowUp) {
          if (idx - _gridColumns >= 0) {
            final next = idx - _gridColumns;
            setState(() {
              _focusedGridIndex = next;
              _focusedItem = _items[next];
            });
            _scrollGridTo(next);
          } else {
            setState(() {
              _zone = _BrowserZone.tabs;
              _focusedTabIndex = _activeTabIndex;
            });
          }
          return KeyEventResult.handled;
        }
        if (isArrowDown) {
          if (idx + _gridColumns < gridCount) {
            final next = idx + _gridColumns;
            setState(() {
              _focusedGridIndex = next;
              _focusedItem = _items[next];
            });
            _scrollGridTo(next);
          } else {
            final currentRow = idx ~/ _gridColumns;
            final lastRow = (gridCount - 1) ~/ _gridColumns;
            if (currentRow < lastRow) {
              final next = gridCount - 1;
              setState(() {
                _focusedGridIndex = next;
                _focusedItem = _items[next];
              });
              _scrollGridTo(next);
            } else {
              setState(() {});
            }
          }
          return KeyEventResult.handled;
        }
        if (isMenu && event is KeyDownEvent) {
          _showItemActionMenu(_items[idx]);
          return KeyEventResult.handled;
        }
        if (isSelect && event is KeyDownEvent) {
          _openItemDetails(_items[idx], gridIndex: idx);
          return KeyEventResult.handled;
        }
        return KeyEventResult.handled;
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBackAction();
      },
      child: Focus(
        focusNode: _rootFocus,
        autofocus: true,
        canRequestFocus: true,
        onKeyEvent: _handleKeyEvent,
        child: Scaffold(
          backgroundColor: _bgDark,
          body: SafeArea(
            child: Row(
              children: [
                _buildLeftRail(),
                Expanded(child: _buildMainContent()),
                _buildAzRail(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLeftRail() {
    final kindLabel = _kind == 'series' ? 'All series' : 'All movies';
    final zoneShort = switch (_zone) {
      _BrowserZone.tabs => 'tabs',
      _BrowserZone.sidebar => 'side',
      _BrowserZone.grid => 'grid',
    };
    final rootHasFocus = _rootFocus.hasFocus ? 'Y' : 'N';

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
          ExcludeFocus(
            excluding: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  Expanded(
                    child: _BrowserTabPill(
                      label: 'Live TV',
                      selected: _activeTabIndex == 0,
                      focused: !_isEditingSearch &&
                          _zone == _BrowserZone.tabs &&
                          _focusedTabIndex == 0,
                      onTap: () {
                        setState(() {
                          _zone = _BrowserZone.tabs;
                          _focusedTabIndex = 0;
                        });
                        _activateTab(0, moveToSidebar: true);
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _BrowserTabPill(
                      label: 'Movies',
                      selected: _activeTabIndex == 1,
                      focused: !_isEditingSearch &&
                          _zone == _BrowserZone.tabs &&
                          _focusedTabIndex == 1,
                      onTap: () {
                        setState(() {
                          _zone = _BrowserZone.tabs;
                          _focusedTabIndex = 1;
                        });
                        _activateTab(1, moveToSidebar: true);
                        _requestRootFocus();
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _BrowserTabPill(
                      label: 'Series',
                      selected: _activeTabIndex == 2,
                      focused: !_isEditingSearch &&
                          _zone == _BrowserZone.tabs &&
                          _focusedTabIndex == 2,
                      onTap: () {
                        setState(() {
                          _zone = _BrowserZone.tabs;
                          _focusedTabIndex = 2;
                        });
                        _activateTab(2, moveToSidebar: true);
                        _requestRootFocus();
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ExcludeFocus(
              excluding: true,
              child: ListView.builder(
                controller: _sidebarScroll,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                itemCount: _sidebarCount,
                itemBuilder: (context, idx) {
                  final isFocused = !_isEditingSearch &&
                      _zone == _BrowserZone.sidebar &&
                      _focusedSidebarIndex == idx;
                  final isSelected = _selectedSidebarIndex == idx ||
                      (idx == 0 &&
                          (_showSearchBar || _searchQuery.isNotEmpty));

                  IconData icon;
                  String label;
                  String? countText;
                  if (idx == 0) {
                    icon = Icons.search;
                    label = 'Search';
                  } else if (idx == 1) {
                    icon = _kind == 'series' ? Icons.tv : Icons.movie_outlined;
                    label = kindLabel;
                  } else if (idx == 2) {
                    icon = Icons.schedule;
                    label = 'Recently added';
                  } else if (idx == 3) {
                    icon = Icons.star_outline;
                    label = 'Favorites';
                    countText = _favoriteIds.isNotEmpty
                        ? '${_favoriteIds.length}'
                        : null;
                  } else if (idx == 4) {
                    icon = Icons.visibility_off_outlined;
                    label = 'Hidden';
                  } else {
                    final g = _groups[idx - 5];
                    icon = Icons.folder_outlined;
                    label = g.name;
                    countText = '${g.count}';
                  }

                  final row = _BrowserSidebarRow(
                    icon: icon,
                    label: label,
                    countText: countText,
                    selected: isSelected,
                    focused: isFocused,
                    onTap: () {
                      setState(() {
                        _zone = _BrowserZone.sidebar;
                        _focusedSidebarIndex = idx;
                      });
                      _activateSidebarIndex(idx);
                      if (idx != 0) _requestRootFocus();
                    },
                    onLongPress: idx >= 5
                        ? () => _showCategoryContextMenu(idx)
                        : null,
                  );

                  if (idx == 5) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(
                          height: _categoriesHeaderHeight,
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(8, 6, 8, 4),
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
                        ),
                        SizedBox(height: _sidebarRowHeight, child: row),
                      ],
                    );
                  }
                  return SizedBox(height: _sidebarRowHeight, child: row);
                },
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.35),
              border: Border(
                top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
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
                const SizedBox(height: 5),
                // Temporary Focus Debug Readout (remove in Wave 27.9)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                      color: _rootFocus.hasFocus
                          ? _accentCyan.withValues(alpha: 0.45)
                          : Colors.amber.withValues(alpha: 0.6),
                      width: 0.8,
                    ),
                  ),
                  child: Text(
                    '$zoneShort | T$_focusedTabIndex | S$_focusedSidebarIndex | G$_focusedGridIndex | R:$rootHasFocus | $_lastKeyLabel',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.78),
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      fontFamily: 'monospace',
                    ),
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
          ExcludeFocus(
            excluding: !_isEditingSearch,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 12, 0),
              child: Container(
                height: 42,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFF141D2F),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _isEditingSearch
                        ? _accentCyan
                        : Colors.white.withValues(alpha: 0.16),
                    width: _isEditingSearch ? 2.0 : 1.0,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.search,
                      size: 18,
                      color: _isEditingSearch ? _accentCyan : Colors.white60,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _searchCtrl,
                        focusNode: _searchFocusNode,
                        style: const TextStyle(color: Colors.white, fontSize: 14),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText:
                              'Search ${_kind == 'series' ? 'series' : 'movies'}...',
                          hintStyle: const TextStyle(color: Colors.white38),
                        ),
                        textInputAction: TextInputAction.search,
                        onChanged: (val) {
                          setState(() => _searchQuery = val.trim());
                          _reloadItems(resetOffset: true);
                        },
                        onSubmitted: (val) {
                          setState(() => _searchQuery = val.trim());
                          _reloadItems(resetOffset: true);
                          _exitSearchEditing();
                        },
                      ),
                    ),
                    if (_searchCtrl.text.isNotEmpty)
                      GestureDetector(
                        onTap: () {
                          _searchCtrl.clear();
                          setState(() {
                            _searchQuery = '';
                            _showSearchBar = false;
                          });
                          _reloadItems(resetOffset: true);
                          _exitSearchEditing();
                        },
                        child: const Icon(
                          Icons.close,
                          size: 18,
                          color: Colors.white60,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ExcludeFocus(
          excluding: true,
          child: _buildTopSynopsisBanner(),
        ),
        Expanded(
          child: ExcludeFocus(
            excluding: true,
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(color: _accentCyan),
                  )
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
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          _gridViewportWidth = constraints.maxWidth;
                          return GridView.builder(
                            controller: _gridScroll,
                            padding: const EdgeInsets.fromLTRB(18, 10, 12, 24),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: _gridColumns,
                              childAspectRatio: 0.67,
                              crossAxisSpacing: 14,
                              mainAxisSpacing: 14,
                            ),
                            itemCount: _items.length,
                            itemBuilder: (context, idx) {
                              final item = _items[idx];
                              final isFocused = !_isEditingSearch &&
                                  _zone == _BrowserZone.grid &&
                                  _focusedGridIndex == idx;
                              return _BrowserPosterCard(
                                item: item,
                                isFavorite: _favoriteIds.contains(item.id),
                                focused: isFocused,
                                onTap: () {
                                  _openItemDetails(item, gridIndex: idx);
                                },
                                onLongPress: () {
                                  setState(() {
                                    _zone = _BrowserZone.grid;
                                    _focusedGridIndex = idx;
                                    _focusedItem = item;
                                  });
                                  _showItemActionMenu(item);
                                },
                              );
                            },
                          );
                        },
                      ),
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
    return ExcludeFocus(
      excluding: true,
      child: Container(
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
            return _BrowserAzButton(
              label: label,
              active: active,
              onTap: () {
                setState(() {
                  _selectedLetter = label == 'All' ? '' : label;
                });
                _reloadItems(resetOffset: true);
                _requestRootFocus();
              },
            );
          },
        ),
      ),
    );
  }
}

class _BrowserTabPill extends StatelessWidget {
  final String label;
  final bool selected;
  final bool focused;
  final VoidCallback onTap;

  const _BrowserTabPill({
    required this.label,
    required this.selected,
    required this.focused,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const cyan = Color(0xFF00E5FF);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedScale(
        scale: focused ? 1.03 : 1.0,
        duration: const Duration(milliseconds: 90),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: focused
                ? cyan.withValues(alpha: 0.28)
                : selected
                    ? const Color(0xFF0E2A38)
                    : Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: focused
                  ? const Color(0xFF67F3FF)
                  : selected
                      ? cyan.withValues(alpha: 0.4)
                      : Colors.white12,
              width: focused ? 3.0 : 1.0,
            ),
            boxShadow: focused
                ? [
                    BoxShadow(
                      color: cyan.withValues(alpha: 0.45),
                      blurRadius: 12,
                      spreadRadius: 1,
                    ),
                  ]
                : const [],
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: focused || selected ? Colors.white : Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

class _BrowserSidebarRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? countText;
  final bool selected;
  final bool focused;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _BrowserSidebarRow({
    required this.icon,
    required this.label,
    this.countText,
    required this.selected,
    required this.focused,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    const cyan = Color(0xFF00E5FF);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        child: AnimatedScale(
          scale: focused ? 1.02 : 1.0,
          duration: const Duration(milliseconds: 80),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: focused
                  ? cyan.withValues(alpha: 0.24)
                  : selected
                      ? const Color(0xFF0E2A38)
                      : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: focused
                    ? const Color(0xFF67F3FF)
                    : selected
                        ? cyan.withValues(alpha: 0.35)
                        : Colors.transparent,
                width: focused ? 3.0 : 1.0,
              ),
              boxShadow: focused
                  ? [
                      BoxShadow(
                        color: cyan.withValues(alpha: 0.35),
                        blurRadius: 10,
                        spreadRadius: 1,
                      ),
                    ]
                  : const [],
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: focused || selected ? cyan : Colors.white60,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: focused || selected ? Colors.white : Colors.white70,
                      fontSize: 13,
                      fontWeight:
                          focused || selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
                if (selected && !focused) ...[
                  Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.only(right: 6),
                    decoration: const BoxDecoration(
                      color: cyan,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
                if (countText != null)
                  Text(
                    countText!,
                    style: TextStyle(
                      color: focused ? Colors.white : Colors.white54,
                      fontSize: 12,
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

class _BrowserPosterCard extends StatelessWidget {
  final FloxVodItem item;
  final bool isFavorite;
  final bool focused;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _BrowserPosterCard({
    required this.item,
    required this.isFavorite,
    required this.focused,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    const cyan = Color(0xFF00E5FF);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: AnimatedScale(
        scale: focused ? 1.03 : 1.0,
        duration: const Duration(milliseconds: 90),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF131B2E),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: focused
                  ? const Color(0xFF67F3FF)
                  : Colors.white.withValues(alpha: 0.1),
              width: focused ? 3.0 : 1.0,
            ),
            boxShadow: focused
                ? [
                    BoxShadow(
                      color: cyan.withValues(alpha: 0.45),
                      blurRadius: 14,
                      spreadRadius: 1,
                    ),
                  ]
                : const [],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: Stack(
              fit: StackFit.expand,
              children: [
                FloxPosterArtwork(
                  primaryUrl: item.posterUrl,
                  title: item.name,
                  cacheWidth: 320,
                  showTitleInFallback: false,
                ),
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
                      item.name,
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
                if (isFavorite)
                  const Positioned(
                    top: 6,
                    right: 6,
                    child: Icon(
                      Icons.star,
                      size: 16,
                      color: cyan,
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

class _BrowserAzButton extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _BrowserAzButton({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 22,
        margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFF00E5FF).withValues(alpha: 0.28)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? Colors.white : Colors.white60,
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _VodTogglePill extends StatefulWidget {
  final String label;
  final bool selected;
  final VoidCallback onPressed;

  const _VodTogglePill({
    required this.label,
    required this.selected,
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
      onFocusChange: (f) => setState(() => _focused = f),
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
                          child: FloxPosterArtwork(
                            primaryUrl: item.posterUrl,
                            title: item.name,
                            cacheWidth: 360,
                            showTitleInFallback: false,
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
