import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'flox_media_engine.dart';
import 'flox_typography.dart';
import 'iptv_service.dart';
import 'player_screen.dart';
import 'profile_storage.dart';
import 'services/content_rating_service.dart';
import 'services/flox_nav_shell.dart';
import 'services/media_taxonomy.dart';
import 'services/parental_control_service.dart';
import 'services/watchlist_repository.dart';
import 'settings_theme_store.dart';
import 'tv_focus.dart';
import 'widgets/flox_poster_artwork.dart';
import 'widgets/flox_quick_filter_chips.dart';

enum _BrowserZone { filters, sidebar, grid }

/// OmiaTV Provider VOD Browser (`Movies` / `Series`), powered by indexed SQLite
/// queries, a Discovery-style top filter bar (defaulting to `Recently added`),
/// a focused-title synopsis strip, and a 5-column poster grid.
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

  static const int _gridColumns = 5;
  static const double _sidebarRowHeight = 42.0;
  static const double _categoriesHeaderHeight = 26.0;
  static const int _filterChipCount = 9; // Sort, Genre, Year, Rating, Language, Reset, Search, Ratings, Text

  static const List<({String id, String label})> _sortOptions = [
    (id: 'recent', label: 'Recently added'),
    (id: 'title_asc', label: 'Title A–Z'),
    (id: 'title_desc', label: 'Title Z–A'),
    (id: 'rating_desc', label: 'Rating High → Low'),
    (id: 'year_desc', label: 'Year Newest → Oldest'),
  ];

  static const List<String> _yearOptions = [
    'All',
    '2026',
    '2025',
    '2024',
    '2023',
    '2022',
    '2021',
    '2020',
    '2010s',
    '2000s',
    'Classic',
  ];

  static const List<String> _languageOptions = [
    'All',
    'English',
    'Spanish',
    'Hindi',
    'Telugu',
    'Tamil',
    'Korean',
    'Japanese',
    'French',
    'Arabic',
  ];

  late String _kind; // 'movie' | 'series'
  String _filterMode = 'all'; // 'all' | 'recent' | 'favorites' | 'hidden'
  String _selectedGroup = 'All';
  String _sortBy = 'recent'; // Default: Recently added / New
  String _selectedGenre = 'All';
  String _selectedYear = 'All';
  double _minRating = 0.0;
  String _selectedLanguage = 'All';
  String _searchQuery = '';
  bool _showSearchBar = false;

  // Deterministic Zone + Index focus state machine — land on top-most category row ("All")
  _BrowserZone _zone = _BrowserZone.sidebar;
  int _focusedFilterIndex = 0;
  int _selectedSidebarIndex = 1; // 0 = Search, 1 = All, 2 = Recent, 3 = Fav, 4 = Hidden, 5+ = Categories
  int _focusedSidebarIndex = 1;
  int _focusedGridIndex = 0;
  int _focusedCarouselRow = 0;
  int _focusedCarouselCol = 0;
  bool _isEditingSearch = false;
  double _gridViewportWidth = 0.0;
  int _loadSeq = 0;

  List<FloxGroupCount> _groups = const [];
  List<_VodSidebarEntry> _sidebarEntries = const [];
  final Set<String> _expandedPrefixes = <String>{};
  final Map<String, List<FloxVodItem>> _carouselItemsCache = {};
  final Set<String> _carouselLoading = <String>{};
  final Map<int, ScrollController> _carouselRowScrolls = {};
  List<FloxVodItem> _items = const [];
  int _totalCount = 0;
  bool _loading = true;
  bool _loadingMore = false;
  FloxVodItem? _focusedItem;
  String _focusedItemKey = '';
  Set<String> _favoriteIds = const {};

  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _sidebarScroll = ScrollController();
  final ScrollController _gridScroll = ScrollController();
  final ScrollController _carouselVerticalScroll = ScrollController();
  final FocusNode _rootFocus = FocusNode(debugLabel: 'flox_vod_root');
  final FocusNode _backButtonFocusNode =
      FocusNode(debugLabel: 'flox_vod_back_btn');
  final FocusNode _searchFocusNode = FocusNode(
    debugLabel: 'flox_vod_search_input',
    canRequestFocus: false,
  );

  int get _sidebarCount => 5 + _sidebarEntries.length;

  static ({String prefix, String subLabel, bool hasDelimiter}) _parseCategoryName(
    String raw,
  ) {
    var clean = raw.trim();
    // Strip redundant leading "VOD | ", "VOD - ", "VOD: ", "VOD / " prefix
    // so top-level groups become real regions/languages instead of one giant VOD folder.
    final vodPrefixRx = RegExp(
      r'^VOD\s*(?:\||:|—|–|-|/)\s*',
      caseSensitive: false,
    );
    clean = clean.replaceFirst(vodPrefixRx, '').trim();
    if (clean.isEmpty) {
      clean = raw.trim();
    }
    // Split on mixed delimiters ("|", " - ", ":") while preserving hyphenated
    // tokens like "MULTI-LANG" or "SCI-FI".
    final delimMatch =
        RegExp(r'\s*\|\s*|\s+[-–—]\s+|\s*:\s*').firstMatch(clean);
    if (delimMatch != null &&
        delimMatch.start > 0 &&
        delimMatch.end < clean.length) {
      final pref = clean.substring(0, delimMatch.start).trim();
      final sub = clean.substring(delimMatch.end).trim();
      if (pref.isNotEmpty && sub.isNotEmpty) {
        return (prefix: pref, subLabel: sub, hasDelimiter: true);
      }
    }
    return (prefix: clean, subLabel: clean, hasDelimiter: false);
  }

  static bool _isAdultCategory(String name) {
    final upper = name.toUpperCase();
    return upper.contains('(18+)') ||
        upper.contains('18+') ||
        upper.contains('ADULT') ||
        upper.contains('XXX') ||
        ParentalControlService.instance.isAdultIptvText(name);
  }

  void _rebuildSidebarEntries() {
    final order = <String>[];
    final grouped = <String,
        List<({FloxGroupCount group, String subLabel, bool hasDelimiter})>>{};
    final displayPrefix = <String, String>{};

    for (final g in _groups) {
      final parsed = _parseCategoryName(g.name);
      final key = parsed.prefix.toLowerCase();
      if (!grouped.containsKey(key)) {
        order.add(key);
        grouped[key] = [];
        displayPrefix[key] = parsed.prefix;
      }
      grouped[key]!.add((
        group: g,
        subLabel: parsed.subLabel,
        hasDelimiter: parsed.hasDelimiter,
      ));
    }

    final out = <_VodSidebarEntry>[];
    for (final key in order) {
      final children = grouped[key]!;
      final prefLabel = displayPrefix[key]!;
      final isAdult = children.any((c) => _isAdultCategory(c.group.name)) ||
          _isAdultCategory(prefLabel);
      final isGroup = children.length > 1 || children.first.hasDelimiter;

      if (!isGroup) {
        final single = children.first.group;
        out.add(
          _VodSidebarEntry(
            label: prefLabel,
            groupQuery: single.name,
            count: single.count,
            isAdult: isAdult,
            isPrefixGroup: false,
            isChild: false,
            prefixKey: key,
          ),
        );
      } else {
        final expanded = _expandedPrefixes.contains(key);
        final subCats = [for (final c in children) c.group];
        out.add(
          _VodSidebarEntry(
            label: prefLabel,
            groupQuery: '__PREFIX__:$prefLabel',
            count: children.length,
            isAdult: isAdult,
            isPrefixGroup: true,
            isExpanded: expanded,
            isChild: false,
            prefixKey: key,
            subCategories: subCats,
          ),
        );
        if (expanded) {
          for (final child in children) {
            out.add(
              _VodSidebarEntry(
                label: child.group.name,
                groupQuery: child.group.name,
                count: child.group.count,
                isAdult: _isAdultCategory(child.group.name),
                isPrefixGroup: false,
                isChild: true,
                prefixKey: key,
              ),
            );
          }
        }
      }
    }
    _sidebarEntries = out;
  }

  @override
  void initState() {
    super.initState();
    _kind = widget.initialKind == 'series' ? 'series' : 'movie';
    _rootFocus.addListener(_onRootFocusChanged);
    _backButtonFocusNode.addListener(_onRootFocusChanged);
    _searchFocusNode.addListener(_onSearchFocusChanged);
    _gridScroll.addListener(_onGridScroll);
    FloxIptvDatabase.instance.revision.addListener(_onDbChanged);
    ParentalControlService.instance.isAdultUnlockedNotifier
        .addListener(_onParentalChanged);
    _loadInitial();
    _requestRootFocus();
  }

  @override
  void dispose() {
    ParentalControlService.instance.isAdultUnlockedNotifier
        .removeListener(_onParentalChanged);
    FloxIptvDatabase.instance.revision.removeListener(_onDbChanged);
    _rootFocus.removeListener(_onRootFocusChanged);
    _backButtonFocusNode.removeListener(_onRootFocusChanged);
    _searchFocusNode.removeListener(_onSearchFocusChanged);
    _sidebarScroll.dispose();
    _gridScroll.dispose();
    _carouselVerticalScroll.dispose();
    for (final c in _carouselRowScrolls.values) {
      c.dispose();
    }
    _carouselRowScrolls.clear();
    _searchCtrl.dispose();
    _rootFocus.dispose();
    _backButtonFocusNode.dispose();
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

  void _onParentalChanged() {
    if (!mounted) return;
    _loadInitial();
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
      _rebuildSidebarEntries();
      final maxSide = math.max(0, _sidebarCount - 1);
      if (_selectedSidebarIndex > maxSide) _selectedSidebarIndex = 1;
      if (_focusedSidebarIndex > maxSide) _focusedSidebarIndex = _selectedSidebarIndex;
    });
  }

  void _setFocusedItem(FloxVodItem? item) {
    _focusedItem = item;
    _focusedItemKey = item?.id ?? '';
  }

  List<FloxGroupCount> get _carouselCategories {
    if (_selectedGroup == 'All') return _groups;
    if (_selectedGroup.startsWith('__PREFIX__:')) {
      final pref = _selectedGroup.substring('__PREFIX__:'.length).toLowerCase();
      final match = _sidebarEntries.where(
        (e) => e.isPrefixGroup && e.prefixKey == pref,
      );
      if (match.isNotEmpty && match.first.subCategories.isNotEmpty) {
        return match.first.subCategories;
      }
      return _groups
          .where((g) => _parseCategoryName(g.name).prefix.toLowerCase() == pref)
          .toList();
    }
    return const [];
  }

  bool get _isCarouselMode =>
      _filterMode == 'all' &&
      _searchQuery.isEmpty &&
      _selectedGenre == 'All' &&
      _selectedYear == 'All' &&
      _minRating == 0 &&
      _selectedLanguage == 'All' &&
      (_selectedGroup == 'All' || _selectedGroup.startsWith('__PREFIX__:')) &&
      _carouselCategories.isNotEmpty;

  ScrollController _carouselRowScroll(int rowIdx) {
    return _carouselRowScrolls.putIfAbsent(rowIdx, ScrollController.new);
  }

  Future<void> _ensureCarouselLoaded(FloxGroupCount cat) async {
    final key = '${_kind}::${_sortBy}::${cat.name}';
    if (_carouselItemsCache.containsKey(key) || _carouselLoading.contains(key)) {
      return;
    }
    _carouselLoading.add(key);
    final res = await FloxIptvDatabase.instance.queryVodItems(
      kind: _kind,
      group: cat.name,
      filterMode: 'all',
      sortBy: _sortBy,
      limit: 25,
      offset: 0,
    );
    _carouselLoading.remove(key);
    if (!mounted) return;
    setState(() {
      _carouselItemsCache[key] = res.items;
    });
  }

  void _scrollCarouselTo(int rowIdx, int colIdx) {
    if (_carouselVerticalScroll.hasClients) {
      const rowHeight = 266.0;
      final pos = _carouselVerticalScroll.position;
      final rowTop = 10.0 + rowIdx * rowHeight;
      final rowBottom = rowTop + rowHeight;
      if (rowTop < pos.pixels) {
        _carouselVerticalScroll.jumpTo(rowTop.clamp(0.0, pos.maxScrollExtent));
      } else if (rowBottom > pos.pixels + pos.viewportDimension) {
        _carouselVerticalScroll.jumpTo(
          (rowBottom - pos.viewportDimension).clamp(0.0, pos.maxScrollExtent),
        );
      }
    }
    final hCtrl = _carouselRowScrolls[rowIdx];
    if (hCtrl != null && hCtrl.hasClients) {
      const cardExtent = 148.0;
      final pos = hCtrl.position;
      final left = colIdx * cardExtent;
      final right = left + cardExtent;
      if (left < pos.pixels) {
        hCtrl.jumpTo(left.clamp(0.0, pos.maxScrollExtent));
      } else if (right > pos.pixels + pos.viewportDimension) {
        hCtrl.jumpTo(
          (right - pos.viewportDimension).clamp(0.0, pos.maxScrollExtent),
        );
      }
    }
  }

  Future<void> _reloadItems({bool resetOffset = true, int? seq}) async {
    final targetSeq = seq ?? ++_loadSeq;
    if (_isCarouselMode) {
      final cats = _carouselCategories;
      setState(() {
        _loading = false;
        _loadingMore = false;
        if (resetOffset) {
          _focusedCarouselRow = 0;
          _focusedCarouselCol = 0;
        } else if (cats.isNotEmpty) {
          _focusedCarouselRow = _focusedCarouselRow.clamp(0, cats.length - 1);
        }
      });
      if (resetOffset && _carouselVerticalScroll.hasClients) {
        _carouselVerticalScroll.jumpTo(0);
      }
      for (int i = 0; i < math.min(4, cats.length); i++) {
        unawaited(_ensureCarouselLoaded(cats[i]));
      }
      return;
    }

    final db = FloxIptvDatabase.instance;
    final res = await db.queryVodItems(
      kind: _kind,
      group: _selectedGroup,
      filterMode: _filterMode,
      sortBy: _sortBy,
      genre: _selectedGenre,
      year: _selectedYear,
      minRating: _minRating,
      language: _selectedLanguage,
      search: _searchQuery,
      limit: 120,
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
      _setFocusedItem(
        _items.isNotEmpty
            ? _items[_focusedGridIndex.clamp(0, _items.length - 1)]
            : null,
      );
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
      sortBy: _sortBy,
      genre: _selectedGenre,
      year: _selectedYear,
      minRating: _minRating,
      language: _selectedLanguage,
      search: _searchQuery,
      limit: 120,
      offset: _items.length,
    );
    if (!mounted || seq != _loadSeq) return;
    setState(() {
      _items = [..._items, ...res.items];
      _totalCount = res.total;
      _loadingMore = false;
    });
  }

  void _returnToLiveTv([String? result]) {
    if (widget.onBack != null) {
      widget.onBack!();
    } else {
      Navigator.of(context).pop(result);
    }
  }

  void _focusBackButtonSafe() {
    if (!mounted) return;
    if (_backButtonFocusNode.context != null &&
        _backButtonFocusNode.canRequestFocus) {
      _backButtonFocusNode.requestFocus();
    }
  }

  void _resetAllFilters() {
    setState(() {
      _filterMode = 'all';
      _selectedGroup = 'All';
      _sortBy = 'recent';
      _selectedGenre = 'All';
      _selectedYear = 'All';
      _minRating = 0.0;
      _selectedLanguage = 'All';
      _searchQuery = '';
      _showSearchBar = false;
      _searchCtrl.clear();
      _selectedSidebarIndex = 1;
      _focusedSidebarIndex = 1;
      _focusedGridIndex = 0;
    });
    _reloadItems(resetOffset: true);
  }

  void _activateSidebarIndex(int index) {
    if (index < 0 || index >= _sidebarCount) return;
    if (index == 0) {
      _enterSearchEditing();
      return;
    }
    setState(() {
      if (index == 1) {
        _selectedSidebarIndex = index;
        _focusedSidebarIndex = index;
        _focusedGridIndex = 0;
        _filterMode = 'all';
        _selectedGroup = 'All';
      } else if (index == 2) {
        _selectedSidebarIndex = index;
        _focusedSidebarIndex = index;
        _focusedGridIndex = 0;
        _filterMode = 'recent';
        _selectedGroup = 'All';
      } else if (index == 3) {
        _selectedSidebarIndex = index;
        _focusedSidebarIndex = index;
        _focusedGridIndex = 0;
        _filterMode = 'favorites';
        _selectedGroup = 'All';
      } else if (index == 4) {
        _selectedSidebarIndex = index;
        _focusedSidebarIndex = index;
        _focusedGridIndex = 0;
        _filterMode = 'hidden';
        _selectedGroup = 'All';
      } else {
        final entryIdx = index - 5;
        if (entryIdx >= 0 && entryIdx < _sidebarEntries.length) {
          final entry = _sidebarEntries[entryIdx];
          if (entry.isPrefixGroup) {
            if (_expandedPrefixes.contains(entry.prefixKey)) {
              _expandedPrefixes.remove(entry.prefixKey);
            } else {
              _expandedPrefixes.add(entry.prefixKey);
            }
            _rebuildSidebarEntries();
            final newPos = _sidebarEntries.indexWhere(
              (e) => e.isPrefixGroup && e.prefixKey == entry.prefixKey,
            );
            final newSideIdx = newPos >= 0 ? (5 + newPos) : index;
            _selectedSidebarIndex = newSideIdx;
            _focusedSidebarIndex = newSideIdx;
            _selectedGroup = entry.groupQuery;
            _filterMode = 'all';
            _focusedGridIndex = 0;
          } else {
            _selectedSidebarIndex = index;
            _focusedSidebarIndex = index;
            _selectedGroup = entry.groupQuery;
            _filterMode = 'all';
            _focusedGridIndex = 0;
          }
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
    final entryIdx = sidebarIndex - 5;
    if (entryIdx < 0 || entryIdx >= _sidebarEntries.length) return;
    final entry = _sidebarEntries[entryIdx];
    final group = FloxGroupCount(name: entry.groupQuery, count: entry.count);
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
        _setFocusedItem(item);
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
              _setFocusedItem(_items[_focusedGridIndex]);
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
    _returnToLiveTv();
  }

  Future<void> _activateFilterChip(int index) async {
    switch (index) {
      case 0: // Sort
        final chosen = await showFloxTvPickerModal<String>(
          context: context,
          title: 'Sort ${_kind == 'series' ? 'Series' : 'Movies'}',
          currentValue: _sortBy,
          returnFocusNode: _rootFocus,
          options: [
            for (final s in _sortOptions)
              FloxTvOption<String>(value: s.id, label: s.label),
          ],
        );
        if (chosen != null && chosen != _sortBy && mounted) {
          setState(() => _sortBy = chosen);
          await _reloadItems(resetOffset: true);
        }
        break;
      case 1: // Genre — unified canonical alphabetical list (with PIN padlock)
        final visibleGenres = FloxGenres.visibleForProfile(
          isKid: ParentalControlService.instance.isKidProfile,
          explicitBlockedGenres: ParentalControlService.instance.blockedGenres,
        );
        final chosen = await showFloxTvPickerModal<String>(
          context: context,
          title: 'Filter by Genre',
          currentValue: _selectedGenre,
          returnFocusNode: _rootFocus,
          options: [
            for (final g in visibleGenres)
              FloxTvOption<String>(
                value: g.isAll ? 'All' : g.label,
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
        if (chosen != null && chosen != _selectedGenre && mounted) {
          if (chosen != 'All' &&
              FloxRatingsFilterChip.isGenreNameLocked(chosen)) {
            final ok = await FloxRatingsFilterChip.ensureGenreUnlocked(
              context,
              chosen,
            );
            if (!ok || !mounted) break;
          }
          setState(() => _selectedGenre = chosen);
          await _reloadItems(resetOffset: true);
        }
        break;
      case 2: // Year
        final chosen = await showFloxTvPickerModal<String>(
          context: context,
          title: 'Filter by Year',
          currentValue: _selectedYear,
          returnFocusNode: _rootFocus,
          options: [
            for (final y in _yearOptions)
              FloxTvOption<String>(
                value: y,
                label: y == 'All' ? 'All Years' : y,
              ),
          ],
        );
        if (chosen != null && chosen != _selectedYear && mounted) {
          setState(() => _selectedYear = chosen);
          await _reloadItems(resetOffset: true);
        }
        break;
      case 3: // Score — unified canonical score options
        final chosen = await showFloxTvPickerModal<double>(
          context: context,
          title: 'Filter by Score',
          currentValue: _minRating,
          returnFocusNode: _rootFocus,
          options: [
            for (final r in FloxDiscoverFilters.ratings)
              FloxTvOption<double>(
                value: r.isUnrated ? -1.0 : (r.minVoteAverage ?? 0.0),
                label: r.label,
              ),
          ],
        );
        if (chosen != null && chosen != _minRating && mounted) {
          setState(() => _minRating = chosen);
          await _reloadItems(resetOffset: true);
        }
        break;
      case 4: // Language
        final chosen = await showFloxTvPickerModal<String>(
          context: context,
          title: 'Filter by Language',
          currentValue: _selectedLanguage,
          returnFocusNode: _rootFocus,
          options: [
            for (final lang in _languageOptions)
              FloxTvOption<String>(
                value: lang,
                label: lang == 'All' ? 'All Languages' : lang,
              ),
          ],
        );
        if (chosen != null && chosen != _selectedLanguage && mounted) {
          setState(() => _selectedLanguage = chosen);
          await _reloadItems(resetOffset: true);
        }
        break;
      case 5: // Reset
        _resetAllFilters();
        break;
      case 6: // Search
        _enterSearchEditing();
        break;
      case 7: // Ratings (PIN-based)
        await FloxRatingsFilterChip.openPicker(
          context,
          returnFocusNode: _rootFocus,
          onChanged: () {
            if (!mounted) return;
            if (!ParentalControlService.instance.isAdultUnlocked &&
                _selectedGenre != 'All' &&
                ParentalControlService.instance.isAdultLabel(_selectedGenre)) {
              setState(() => _selectedGenre = 'All');
            }
            _loadInitial();
          },
        );
        break;
      case 8: // Font Size
        await FloxFontSizeFilterChip.openPicker(
          context,
          returnFocusNode: _rootFocus,
        );
        if (mounted) setState(() {});
        break;
    }
    if (mounted && !_isEditingSearch) {
      _requestRootFocus();
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;

    // While editing search text, intercept Back/Escape/ArrowDown/ArrowUp to exit.
    if (_isEditingSearch) {
      if (key == LogicalKeyboardKey.arrowUp) {
        if (event is KeyDownEvent) {
          _exitSearchEditing();
          _focusBackButtonSafe();
        }
        return KeyEventResult.handled;
      }
      if (isTvBackKey(key) || key == LogicalKeyboardKey.arrowDown) {
        if (event is KeyDownEvent) {
          _exitSearchEditing();
        }
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (isTvBackKey(key)) {
      if (event is KeyDownEvent) {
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

    switch (_zone) {
      case _BrowserZone.filters:
        if (isArrowLeft) {
          if (_focusedFilterIndex > 0) {
            setState(() => _focusedFilterIndex--);
          } else {
            final int targetSide = _selectedSidebarIndex
                .clamp(0, math.max<int>(0, _sidebarCount - 1))
                .toInt();
            setState(() {
              _zone = _BrowserZone.sidebar;
              _focusedSidebarIndex = targetSide;
            });
            _scrollSidebarTo(targetSide);
          }
          return KeyEventResult.handled;
        }
        if (isArrowRight) {
          if (_focusedFilterIndex < _filterChipCount - 1) {
            setState(() => _focusedFilterIndex++);
          }
          return KeyEventResult.handled;
        }
        if (isArrowDown) {
          if (_items.isNotEmpty) {
            final targetGrid = _focusedGridIndex.clamp(0, _items.length - 1);
            setState(() {
              _zone = _BrowserZone.grid;
              _focusedGridIndex = targetGrid;
              _setFocusedItem(_items[targetGrid]);
            });
            _scrollGridTo(targetGrid);
          }
          return KeyEventResult.handled;
        }
        if (isArrowUp) {
          return KeyEventResult.handled;
        }
        if (isSelect && event is KeyDownEvent) {
          unawaited(_activateFilterChip(_focusedFilterIndex));
          return KeyEventResult.handled;
        }
        return KeyEventResult.handled;

      case _BrowserZone.sidebar:
        if (isArrowUp) {
          if (_focusedSidebarIndex <= 0) {
            if (event is KeyDownEvent) {
              _focusBackButtonSafe();
            }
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
          if (_isCarouselMode) {
            final cats = _carouselCategories;
            final targetRow = _focusedCarouselRow.clamp(0, cats.length - 1);
            final key = '${_kind}::${_sortBy}::${cats[targetRow].name}';
            final rowItems = _carouselItemsCache[key] ?? const <FloxVodItem>[];
            final targetCol = rowItems.isNotEmpty
                ? _focusedCarouselCol.clamp(0, rowItems.length - 1)
                : 0;
            setState(() {
              _zone = _BrowserZone.grid;
              _focusedCarouselRow = targetRow;
              _focusedCarouselCol = targetCol;
              if (rowItems.isNotEmpty) {
                _setFocusedItem(rowItems[targetCol]);
              }
            });
            _scrollCarouselTo(targetRow, targetCol);
          } else if (_items.isNotEmpty) {
            final targetGrid = _focusedGridIndex.clamp(0, _items.length - 1);
            setState(() {
              _zone = _BrowserZone.grid;
              _focusedGridIndex = targetGrid;
              _setFocusedItem(_items[targetGrid]);
            });
            _scrollGridTo(targetGrid);
          } else {
            setState(() {
              _zone = _BrowserZone.filters;
              _focusedFilterIndex = 0;
            });
          }
          return KeyEventResult.handled;
        }
        if (isArrowLeft) {
          if (event is KeyDownEvent) {
            _returnToLiveTv();
          }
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
        if (_isCarouselMode) {
          final cats = _carouselCategories;
          if (cats.isEmpty) {
            setState(() => _zone = _BrowserZone.sidebar);
            return KeyEventResult.handled;
          }
          final row = _focusedCarouselRow.clamp(0, cats.length - 1);
          final cat = cats[row];
          final key = '${_kind}::${_sortBy}::${cat.name}';
          final rowItems = _carouselItemsCache[key] ?? const <FloxVodItem>[];
          final col = rowItems.isNotEmpty
              ? _focusedCarouselCol.clamp(0, rowItems.length - 1)
              : 0;

          if (isArrowLeft) {
            if (col == 0) {
              final int targetSide = _selectedSidebarIndex
                  .clamp(0, math.max<int>(0, _sidebarCount - 1))
                  .toInt();
              setState(() {
                _zone = _BrowserZone.sidebar;
                _focusedSidebarIndex = targetSide;
              });
              _scrollSidebarTo(targetSide);
            } else {
              final nextCol = col - 1;
              setState(() {
                _focusedCarouselCol = nextCol;
                _setFocusedItem(rowItems[nextCol]);
              });
              _scrollCarouselTo(row, nextCol);
            }
            return KeyEventResult.handled;
          }
          if (isArrowRight) {
            if (col + 1 < rowItems.length) {
              final nextCol = col + 1;
              setState(() {
                _focusedCarouselCol = nextCol;
                _setFocusedItem(rowItems[nextCol]);
              });
              _scrollCarouselTo(row, nextCol);
            }
            return KeyEventResult.handled;
          }
          if (isArrowUp) {
            if (row > 0) {
              final nextRow = row - 1;
              final nextKey = '${_kind}::${_sortBy}::${cats[nextRow].name}';
              final nextItems =
                  _carouselItemsCache[nextKey] ?? const <FloxVodItem>[];
              final nextCol = nextItems.isNotEmpty
                  ? col.clamp(0, nextItems.length - 1)
                  : 0;
              unawaited(_ensureCarouselLoaded(cats[nextRow]));
              setState(() {
                _focusedCarouselRow = nextRow;
                _focusedCarouselCol = nextCol;
                if (nextItems.isNotEmpty) {
                  _setFocusedItem(nextItems[nextCol]);
                }
              });
              _scrollCarouselTo(nextRow, nextCol);
            } else {
              setState(() {
                _zone = _BrowserZone.filters;
                _focusedFilterIndex = 0;
              });
            }
            return KeyEventResult.handled;
          }
          if (isArrowDown) {
            if (row + 1 < cats.length) {
              final nextRow = row + 1;
              final nextKey = '${_kind}::${_sortBy}::${cats[nextRow].name}';
              final nextItems =
                  _carouselItemsCache[nextKey] ?? const <FloxVodItem>[];
              final nextCol = nextItems.isNotEmpty
                  ? col.clamp(0, nextItems.length - 1)
                  : 0;
              unawaited(_ensureCarouselLoaded(cats[nextRow]));
              if (nextRow + 1 < cats.length) {
                unawaited(_ensureCarouselLoaded(cats[nextRow + 1]));
              }
              setState(() {
                _focusedCarouselRow = nextRow;
                _focusedCarouselCol = nextCol;
                if (nextItems.isNotEmpty) {
                  _setFocusedItem(nextItems[nextCol]);
                }
              });
              _scrollCarouselTo(nextRow, nextCol);
            }
            return KeyEventResult.handled;
          }
          if (isMenu && event is KeyDownEvent && rowItems.isNotEmpty) {
            _showItemActionMenu(rowItems[col]);
            return KeyEventResult.handled;
          }
          if (isSelect && event is KeyDownEvent && rowItems.isNotEmpty) {
            _openItemDetails(rowItems[col], gridIndex: col);
            return KeyEventResult.handled;
          }
          return KeyEventResult.handled;
        }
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
            final int targetSide = _selectedSidebarIndex
                .clamp(0, math.max<int>(0, _sidebarCount - 1))
                .toInt();
            setState(() {
              _zone = _BrowserZone.sidebar;
              _focusedSidebarIndex = targetSide;
            });
            _scrollSidebarTo(targetSide);
          } else {
            final next = idx - 1;
            setState(() {
              _focusedGridIndex = next;
              _setFocusedItem(_items[next]);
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
              _setFocusedItem(_items[next]);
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
              _setFocusedItem(_items[next]);
            });
            _scrollGridTo(next);
          } else {
            setState(() {
              _zone = _BrowserZone.filters;
              _focusedFilterIndex = 0;
            });
          }
          return KeyEventResult.handled;
        }
        if (isArrowDown) {
          if (idx + _gridColumns < gridCount) {
            final next = idx + _gridColumns;
            setState(() {
              _focusedGridIndex = next;
              _setFocusedItem(_items[next]);
            });
            _scrollGridTo(next);
          } else {
            final currentRow = idx ~/ _gridColumns;
            final lastRow = (gridCount - 1) ~/ _gridColumns;
            if (currentRow < lastRow) {
              final next = gridCount - 1;
              setState(() {
                _focusedGridIndex = next;
                _setFocusedItem(_items[next]);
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
        onKeyEvent: _handleKeyEvent,
        child: Scaffold(
          backgroundColor: _bgDark,
          body: SafeArea(
            child: Row(
              children: [
                _buildLeftRail(),
                Expanded(child: _buildMainContent()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLeftRail() {
    final kindLabel = _kind == 'series' ? 'All series' : 'All movies';
    final sectionTitle = _kind == 'series' ? 'OmiaTV SERIES' : 'OmiaTV MOVIES';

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
            padding: const EdgeInsets.fromLTRB(12, 14, 14, 12),
            child: Row(
              children: [
                FloxCompactBackButton(
                  focusNode: _backButtonFocusNode,
                  tooltip: 'Back',
                  onPressed: () => _returnToLiveTv(),
                  onKeyEvent: (_, event) {
                    if (event is! KeyDownEvent) return KeyEventResult.ignored;
                    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                      setState(() {
                        _zone = _BrowserZone.sidebar;
                        _focusedSidebarIndex = 0;
                      });
                      _scrollSidebarTo(0);
                      _requestRootFocus();
                      return KeyEventResult.handled;
                    }
                    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                      setState(() {
                        _zone = _BrowserZone.filters;
                        _focusedFilterIndex = 0;
                      });
                      _requestRootFocus();
                      return KeyEventResult.handled;
                    }
                    if (isTvBackKey(event.logicalKey) ||
                        event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                      _returnToLiveTv();
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    sectionTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _accentCyan,
                      fontSize: FloxTypography.sectionHeaderSize,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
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
          Expanded(
            child: ExcludeFocus(
              excluding: true,
              child: ListView.builder(
                controller: _sidebarScroll,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                itemCount: _sidebarCount,
                itemBuilder: (context, idx) {
                  final isFocused = !_isEditingSearch &&
                      !_backButtonFocusNode.hasFocus &&
                      _zone == _BrowserZone.sidebar &&
                      _focusedSidebarIndex == idx;
                  final isSelected = _selectedSidebarIndex == idx ||
                      (idx == 0 &&
                          (_showSearchBar || _searchQuery.isNotEmpty));

                  IconData icon;
                  String label;
                  String? countText;
                  bool indent = false;
                  bool isAdultLocked = false;
                  IconData? trailingIcon;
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
                    final entry = _sidebarEntries[idx - 5];
                    icon = entry.isPrefixGroup
                        ? (entry.isExpanded
                            ? Icons.folder_open_rounded
                            : Icons.folder_outlined)
                        : (entry.isChild
                            ? Icons.subdirectory_arrow_right_rounded
                            : Icons.folder_outlined);
                    label = entry.label;
                    countText = '${entry.count}';
                    indent = entry.isChild;
                    isAdultLocked = entry.isAdult;
                    trailingIcon = entry.isPrefixGroup
                        ? (entry.isExpanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded)
                        : null;
                  }

                  final row = _BrowserSidebarRow(
                    icon: icon,
                    label: label,
                    countText: countText,
                    indent: indent,
                    isAdultLocked: isAdultLocked,
                    trailingIcon: trailingIcon,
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
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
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

  Widget _buildFilterBar() {
    final sortLabel = _sortOptions
        .firstWhere((s) => s.id == _sortBy, orElse: () => _sortOptions.first)
        .label;
    final hasNonDefaultFilter = _sortBy != 'recent' ||
        _selectedGenre != 'All' ||
        _selectedYear != 'All' ||
        _minRating != 0 ||
        _selectedLanguage != 'All' ||
        _selectedGroup != 'All' ||
        _filterMode != 'all' ||
        _searchQuery.isNotEmpty;

    final chips = <({String label, bool active, IconData? icon})>[
      (label: 'Sort: $sortLabel', active: _sortBy != 'recent', icon: Icons.sort),
      (
        label: _selectedGenre == 'All' ? 'Genre: All Genres' : 'Genre: $_selectedGenre',
        active: _selectedGenre != 'All',
        icon: Icons.category_outlined,
      ),
      (
        label: _selectedYear == 'All' ? 'Year: All' : 'Year: $_selectedYear',
        active: _selectedYear != 'All',
        icon: Icons.calendar_today_outlined,
      ),
      (
        label: _minRating < 0
            ? 'Score: Unrated / No Score'
            : (_minRating > 0
                ? 'Score: ★ ${_minRating.toInt()}+'
                : 'Score: All Scores'),
        active: _minRating != 0,
        icon: Icons.star_outline,
      ),
      (
        label: _selectedLanguage == 'All'
            ? 'Language: All'
            : 'Lang: $_selectedLanguage',
        active: _selectedLanguage != 'All',
        icon: Icons.translate,
      ),
      (
        label: 'Reset',
        active: hasNonDefaultFilter,
        icon: Icons.restart_alt,
      ),
      (
        label: _searchQuery.isNotEmpty ? 'Search: $_searchQuery' : 'Search',
        active: _searchQuery.isNotEmpty || _showSearchBar,
        icon: Icons.search,
      ),
      (
        label: FloxRatingsFilterChip.currentLabel(),
        active: ParentalControlService.instance.effectiveMaxRating.isNotEmpty,
        icon: FloxRatingsFilterChip.isMatureTierLocked()
            ? Icons.lock_outline_rounded
            : ((FloxProfileStorage.activeProfileNotifier.value?.hasPin == true)
                ? Icons.lock_open_rounded
                : Icons.shield_outlined),
      ),
      (
        label: 'Text: ${FloxExtendedSettingsStore.appFontSize}',
        active: FloxExtendedSettingsStore.appFontSize != 10,
        icon: Icons.format_size_rounded,
      ),
    ];

    return ExcludeFocus(
      excluding: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
        decoration: BoxDecoration(
          color: const Color(0xFF0C1220),
          border: Border(
            bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
          ),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (int i = 0; i < chips.length; i++) ...[
                _VodFilterChip(
                  icon: chips[i].icon,
                  label: chips[i].label,
                  active: chips[i].active,
                  focused: !_isEditingSearch &&
                      _zone == _BrowserZone.filters &&
                      _focusedFilterIndex == i,
                  onTap: () {
                    setState(() {
                      _zone = _BrowserZone.filters;
                      _focusedFilterIndex = i;
                    });
                    unawaited(_activateFilterChip(i));
                  },
                ),
                if (i < chips.length - 1) const SizedBox(width: 8),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMainContent() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildFilterBar(),
        if (_showSearchBar)
          ExcludeFocus(
            excluding: !_isEditingSearch,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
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
                    child: CircularProgressIndicator(color: Color(0xFF00D4FF)),
                  )
                : _isCarouselMode
                    ? _buildCarouselPane()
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
                            padding: const EdgeInsets.fromLTRB(18, 10, 18, 24),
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
                                    _setFocusedItem(item);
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

  Widget _buildCarouselPane() {
    final cats = _carouselCategories;
    return ListView.builder(
      controller: _carouselVerticalScroll,
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
      itemCount: cats.length,
      itemBuilder: (context, rowIdx) {
        final cat = cats[rowIdx];
        final cacheKey = '${_kind}::${_sortBy}::${cat.name}';
        final rowItems = _carouselItemsCache[cacheKey];
        if (rowItems == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(_ensureCarouselLoaded(cat));
          });
        }
        final hCtrl = _carouselRowScroll(rowIdx);
        return SizedBox(
          height: 266,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        cat.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0x2400D4FF),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0x6600D4FF),
                        ),
                      ),
                      child: Text(
                        '${cat.count}',
                        style: const TextStyle(
                          color: Color(0xFF00D4FF),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    GestureDetector(
                      onTap: () {
                        setState(() {
                          _selectedGroup = cat.name;
                          _filterMode = 'all';
                          _focusedGridIndex = 0;
                        });
                        _reloadItems(resetOffset: true);
                      },
                      child: const Text(
                        'View All →',
                        style: TextStyle(
                          color: Color(0xFF00D4FF),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: rowItems == null
                    ? const Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: Color(0xFF00D4FF),
                          ),
                        ),
                      )
                    : rowItems.isEmpty
                        ? const Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'No titles in this category',
                              style: TextStyle(
                                color: Colors.white54,
                                fontSize: 12,
                              ),
                            ),
                          )
                        : ListView.builder(
                            controller: hCtrl,
                            scrollDirection: Axis.horizontal,
                            itemCount: rowItems.length,
                            itemBuilder: (context, colIdx) {
                              final item = rowItems[colIdx];
                              final isFocused = !_isEditingSearch &&
                                  _zone == _BrowserZone.grid &&
                                  _focusedCarouselRow == rowIdx &&
                                  _focusedCarouselCol == colIdx;
                              return Padding(
                                padding: const EdgeInsets.only(right: 12),
                                child: SizedBox(
                                  width: 136,
                                  child: _BrowserPosterCard(
                                    item: item,
                                    isFavorite: _favoriteIds.contains(item.id),
                                    focused: isFocused,
                                    onTap: () {
                                      setState(() {
                                        _zone = _BrowserZone.grid;
                                        _focusedCarouselRow = rowIdx;
                                        _focusedCarouselCol = colIdx;
                                        _setFocusedItem(item);
                                      });
                                      _openItemDetails(item, gridIndex: colIdx);
                                    },
                                    onLongPress: () {
                                      setState(() {
                                        _zone = _BrowserZone.grid;
                                        _focusedCarouselRow = rowIdx;
                                        _focusedCarouselCol = colIdx;
                                        _setFocusedItem(item);
                                      });
                                      _showItemActionMenu(item);
                                    },
                                  ),
                                ),
                              );
                            },
                          ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTopSynopsisBanner() {
    final item = _focusedItem;
    if (item == null || item.id != _focusedItemKey) {
      return const SizedBox(height: 12);
    }
    final isGridFocused = _zone == _BrowserZone.grid;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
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
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                margin: const EdgeInsets.only(right: 8),
                decoration: BoxDecoration(
                  color: isGridFocused
                      ? _accentCyan.withValues(alpha: 0.18)
                      : Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: isGridFocused
                        ? _accentCyan.withValues(alpha: 0.55)
                        : Colors.white24,
                  ),
                ),
                child: Text(
                  isGridFocused ? 'FOCUSED' : 'PREVIEW',
                  style: TextStyle(
                    color: isGridFocused ? _accentCyan : Colors.white70,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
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
}

class _VodFilterChip extends StatelessWidget {
  final IconData? icon;
  final String label;
  final bool active;
  final bool focused;
  final VoidCallback onTap;

  const _VodFilterChip({
    this.icon,
    required this.label,
    required this.active,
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
        scale: focused ? 1.04 : 1.0,
        duration: const Duration(milliseconds: 90),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            color: focused
                ? cyan.withValues(alpha: 0.24)
                : active
                    ? const Color(0xFF0E2A38)
                    : Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: focused
                  ? cyan
                  : active
                      ? cyan.withValues(alpha: 0.5)
                      : Colors.white12,
              width: focused ? 2.2 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 14,
                  color: focused || active ? cyan : Colors.white70,
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  color: focused || active ? Colors.white : Colors.white70,
                  fontSize: 12,
                  fontWeight:
                      focused || active ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VodSidebarEntry {
  final String label;
  final String groupQuery;
  final int count;
  final bool isAdult;
  final bool isPrefixGroup;
  final bool isExpanded;
  final bool isChild;
  final String prefixKey;
  final List<FloxGroupCount> subCategories;

  const _VodSidebarEntry({
    required this.label,
    required this.groupQuery,
    required this.count,
    this.isAdult = false,
    this.isPrefixGroup = false,
    this.isExpanded = false,
    this.isChild = false,
    this.prefixKey = '',
    this.subCategories = const [],
  });
}

class _BrowserSidebarRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? countText;
  final bool indent;
  final bool isAdultLocked;
  final IconData? trailingIcon;
  final bool selected;
  final bool focused;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _BrowserSidebarRow({
    required this.icon,
    required this.label,
    this.countText,
    this.indent = false,
    this.isAdultLocked = false,
    this.trailingIcon,
    required this.selected,
    required this.focused,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    const cyan = Color(0xFF00D4FF);
    return Padding(
      padding: EdgeInsets.only(bottom: 4, left: indent ? 14 : 0),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        child: AnimatedScale(
          scale: focused ? 1.03 : 1.0,
          duration: const Duration(milliseconds: 120),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: focused
                  ? const Color(0x2400D4FF)
                  : selected
                      ? const Color(0xFF0E2A38)
                      : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: focused
                    ? cyan
                    : selected
                        ? cyan.withValues(alpha: 0.35)
                        : Colors.transparent,
                width: focused ? 2.5 : 1.0,
              ),
              boxShadow: focused
                  ? const [
                      BoxShadow(
                        color: Color(0x6600D4FF),
                        blurRadius: 12,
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
                if (isAdultLocked) ...[
                  const Padding(
                    padding: EdgeInsets.only(right: 4),
                    child: Icon(
                      Icons.lock_outline_rounded,
                      size: 13,
                      color: Color(0xFFFBBF24),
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
                if (trailingIcon != null) ...[
                  const SizedBox(width: 4),
                  Icon(
                    trailingIcon,
                    size: 16,
                    color: focused || selected ? cyan : Colors.white54,
                  ),
                ],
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
    const cyan = Color(0xFF00D4FF);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: AnimatedScale(
        scale: focused ? 1.03 : 1.0,
        duration: const Duration(milliseconds: 120),
        child: Container(
          decoration: BoxDecoration(
            color: focused ? const Color(0x2400D4FF) : const Color(0xFF131B2E),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: focused ? cyan : Colors.white.withValues(alpha: 0.1),
              width: focused ? 2.5 : 1.0,
            ),
            boxShadow: focused
                ? const [
                    BoxShadow(
                      color: Color(0x6600D4FF),
                      blurRadius: 12,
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
                  top: 6,
                  left: 6,
                  child: FloxScoreBadge(scoreText: item.rating),
                ),
                Positioned(
                  top: 6,
                  right: 6,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FloxPosterMaturityOverlay(
                        mediaId: item.tmdbId,
                        isTv: item.kind == 'series',
                        fallbackRating: ParentalControlService.instance
                                .isAdultIptvText(item.group)
                            ? '18+'
                            : null,
                      ),
                      if (isFavorite) ...[
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.star,
                          size: 16,
                          color: cyan,
                        ),
                      ],
                    ],
                  ),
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
              ],
            ),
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
  bool _inWatchlist = false;

  String get _watchlistId {
    final tmdb = widget.item.tmdbId.trim();
    if (tmdb.isNotEmpty) return tmdb;
    return widget.item.id.trim();
  }

  String get _watchlistMediaType =>
      FloxWatchlistItem.normalizeMediaType(widget.item.kind);

  @override
  void initState() {
    super.initState();
    _inWatchlist = _watchlistId.isNotEmpty &&
        FloxWatchlistRepository.instance
            .contains(_watchlistId, _watchlistMediaType);
    FloxWatchlistRepository.instance.addListener(_syncWatchlistState);
    if (!FloxWatchlistRepository.instance.isLoaded) {
      unawaited(FloxWatchlistRepository.instance.load());
    }
    _loadDetails();
  }

  @override
  void dispose() {
    FloxWatchlistRepository.instance.removeListener(_syncWatchlistState);
    super.dispose();
  }

  void _syncWatchlistState() {
    if (!mounted) return;
    final id = _watchlistId;
    final next = id.isNotEmpty &&
        FloxWatchlistRepository.instance.contains(id, _watchlistMediaType);
    if (next != _inWatchlist) {
      setState(() => _inWatchlist = next);
    }
  }

  Future<void> _loadDetails() async {
    final db = FloxIptvDatabase.instance;
    final favs = await db.getFavoriteIds(widget.item.kind);
    final hist = await db.getWatchHistory(widget.item.id);
    if (!mounted) return;
    setState(() {
      _isFavorite = favs.contains(widget.item.id);
      _inWatchlist = _watchlistId.isNotEmpty &&
          FloxWatchlistRepository.instance
              .contains(_watchlistId, _watchlistMediaType);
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
                            icon: _inWatchlist
                                ? Icons.bookmark_added_rounded
                                : Icons.bookmark_add_outlined,
                            label: _inWatchlist
                                ? 'In Watchlist'
                                : 'Add to Watchlist',
                            highlight: _inWatchlist,
                            onPressed: () async {
                              final id = _watchlistId;
                              if (id.isEmpty) return;
                              final yearMatch = RegExp(r'\b(19|20)\d{2}\b')
                                  .firstMatch(item.releaseDate);
                              final genres = item.genre
                                  .split(RegExp(r'[,/|]'))
                                  .map((e) => e.trim())
                                  .where((e) => e.isNotEmpty)
                                  .take(3)
                                  .toList();
                              final added = await FloxWatchlistRepository
                                  .instance
                                  .toggleItem(
                                FloxWatchlistItem(
                                  tmdbId: id,
                                  mediaType: _watchlistMediaType,
                                  title: item.name,
                                  posterPath: item.posterUrl.isNotEmpty
                                      ? item.posterUrl
                                      : item.backdropUrl,
                                  releaseYear: yearMatch?.group(0) ?? '',
                                  addedAt: DateTime.now().toUtc(),
                                  voteAverage: item.rating,
                                  genres: genres,
                                ),
                              );
                              if (_isFavorite != added) {
                                await FloxIptvDatabase.instance.toggleFavorite(
                                  itemId: item.id,
                                  kind: item.kind,
                                  name: item.name,
                                  groupName: item.group,
                                  logo: item.posterUrl,
                                );
                              }
                              if (!context.mounted) return;
                              setState(() {
                                _inWatchlist = added;
                                _isFavorite = added;
                              });
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  backgroundColor: const Color(0xFF1E293B),
                                  content: Text(
                                    added
                                        ? 'Added "${item.name}" to Watchlist'
                                        : 'Removed "${item.name}" from Watchlist',
                                  ),
                                ),
                              );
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
                      plot.isNotEmpty ? plot : 'Available on OmiaTV.',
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
                                      seriesPosterUrl: item.posterUrl.isNotEmpty
                                          ? item.posterUrl
                                          : item.backdropUrl,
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

String _cleanEpisodeDisplayTitle({
  required int episodeNumber,
  required String rawTitle,
  required String seriesTitle,
}) {
  var cleaned = rawTitle.trim();
  // Strip common container extensions
  cleaned = cleaned.replaceAll(
    RegExp(r'\.(mkv|mp4|avi|mov|m4v|ts|wmv)$', caseSensitive: false),
    '',
  );
  // Strip duplicated leading series title
  final sTitle = seriesTitle.trim();
  if (sTitle.isNotEmpty &&
      cleaned.toLowerCase().startsWith(sTitle.toLowerCase())) {
    cleaned = cleaned.substring(sTitle.length).trim();
  }
  // Strip leading separators & S01E01 / E01 / 1x01 markers
  cleaned = cleaned.replaceFirst(
    RegExp(
      r'^(?:[\s\-–—:|•]+)?(?:S\d{1,2}\s*E\d{1,3}|\d{1,2}x\d{1,3}|Ep(?:isode)?\.?\s*\d{1,3}|E\d{1,3})(?:[\s\-–—:|•]+)?',
      caseSensitive: false,
    ),
    '',
  );
  cleaned = cleaned.replaceFirst(RegExp(r'^[\s\-–—:|•]+'), '').trim();
  if (cleaned.isEmpty) {
    cleaned = 'Episode $episodeNumber';
  }
  return 'E$episodeNumber • $cleaned';
}

class _EpisodeFocusRow extends StatefulWidget {
  final int index;
  final String seriesTitle;
  final String seriesPosterUrl;
  final FloxVodEpisode episode;
  final FloxWatchHistoryItem? history;
  final VoidCallback onPressed;

  const _EpisodeFocusRow({
    required this.index,
    required this.seriesTitle,
    this.seriesPosterUrl = '',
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
    final epNum = widget.episode.episodeNumber > 0
        ? widget.episode.episodeNumber
        : widget.index;
    final cleanTitle = _cleanEpisodeDisplayTitle(
      episodeNumber: epNum,
      rawTitle: widget.episode.title,
      seriesTitle: widget.seriesTitle,
    );
    final thumbUrl = widget.episode.stillUrl.trim().isNotEmpty
        ? widget.episode.stillUrl.trim()
        : widget.seriesPosterUrl.trim();

    Widget fallbackThumb() => Container(
          color: const Color(0xFF0A0F1A),
          child: const Center(
            child: Icon(
              Icons.play_circle_outline_rounded,
              color: Color(0xFF00E5FF),
              size: 26,
            ),
          ),
        );

    return FloxTvFocusable(
      onFocusChange: (f) => setState(() => _focused = f),
      onTap: widget.onPressed,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: _focused
              ? const Color(0xFF00E5FF).withValues(alpha: 0.16)
              : const Color(0xFF111827),
          borderRadius: BorderRadius.circular(12),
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
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 112,
                height: 64,
                child: thumbUrl.isNotEmpty
                    ? Image.network(
                        thumbUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => fallbackThumb(),
                      )
                    : fallbackThumb(),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    cleanTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _focused
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.92),
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      if (widget.episode.duration.isNotEmpty) ...[
                        Text(
                          widget.episode.duration,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.58),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      if (watched) ...[
                        const Icon(
                          Icons.check_circle,
                          size: 14,
                          color: Color(0xFF00E5FF),
                        ),
                        const SizedBox(width: 4),
                        const Text(
                          'Watched',
                          style: TextStyle(
                            color: Color(0xFF00E5FF),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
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
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          Color(0xFF00E5FF),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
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
