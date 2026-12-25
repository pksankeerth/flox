import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../flox_services_rail.dart';
import '../flox_typography.dart';
import '../profile_storage.dart';
import '../services/flox_nav_shell.dart';
import '../services/parental_control_service.dart';
import '../tv_focus.dart';
import 'flox_filter_box_dialog.dart';
import 'flox_quick_filter_chips.dart';

/// Dedicated OTT Hub screen sitting directly below Home in the navigation rail.
/// Houses Indian OTT, Rest of the World OTT, Sports Streaming, and Genre browse
/// grids while enforcing compact 2-column filter pickers and active profile
/// PIN-based content/genre restrictions.
class FloxOttHubScreen extends StatefulWidget {
  final String initialSection;
  final VoidCallback? onMoveUpToNav;
  final VoidCallback? onMoveLeftToMenu;
  final VoidCallback? onBackToMenu;
  final ValueChanged<String>? onOpenDiscoverGenre;

  const FloxOttHubScreen({
    super.key,
    this.initialSection = 'all',
    this.onMoveUpToNav,
    this.onMoveLeftToMenu,
    this.onBackToMenu,
    this.onOpenDiscoverGenre,
  });

  @override
  State<FloxOttHubScreen> createState() => _FloxOttHubScreenState();
}

class _FloxOttHubScreenState extends State<FloxOttHubScreen> {
  static const Color _accent = Color(0xFF38BDF8);

  String _sectionFilter = 'all'; // 'all', 'sports', 'indian', 'world', 'genres'
  final ScrollController _scrollController = ScrollController();

  final FocusNode _backButtonNode = FocusNode(debugLabel: 'ott_hub_back_btn');
  final FocusNode _ratingsButtonNode =
      FocusNode(debugLabel: 'ott_hub_ratings_btn');
  final FocusNode _fontSizeButtonNode =
      FocusNode(debugLabel: 'ott_hub_font_btn');
  final FocusNode _filterButtonNode =
      FocusNode(debugLabel: 'ott_hub_filter_btn');
  final List<FocusNode> _sectionChipNodes = List<FocusNode>.generate(
    _sections.length,
    (i) => FocusNode(debugLabel: 'ott_hub_tab_$i'),
  );
  final Map<String, FocusNode> _sportsNodes = {};
  final FocusNode _indianFirstNode =
      FocusNode(debugLabel: 'ott_hub_indian_first');
  final FocusNode _worldFirstNode =
      FocusNode(debugLabel: 'ott_hub_world_first');
  final Map<String, FocusNode> _genreNodes = {};
  final Map<String, GlobalKey> _genreKeys = {};

  static const List<({String id, String label, IconData icon})> _sections = [
    (id: 'all', label: 'All', icon: Icons.apps_rounded),
    (id: 'sports', label: 'Sports', icon: Icons.sports_rounded),
    (id: 'indian', label: 'Indian OTT', icon: Icons.tv_rounded),
    (id: 'world', label: 'Global OTT', icon: Icons.public_rounded),
    (id: 'genres', label: 'Genres', icon: Icons.category_rounded),
  ];

  @override
  void initState() {
    super.initState();
    _sectionFilter = widget.initialSection;
    unawaited(FloxWatchProviderCatalog.ensureProviderLogosLoaded());
    ParentalControlService.instance.isAdultUnlockedNotifier
        .addListener(_onParentalChanged);
    FloxProfileStorage.activeProfileNotifier.addListener(_onParentalChanged);
    FloxNavShell.instance.registerTopLevelFocusAnchor(
      isAtFirstItem: _isAtFirstItem,
      focusFirstItem: _focusFirstItem,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _requestInitialFocus();
    });
  }

  @override
  void didUpdateWidget(covariant FloxOttHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialSection != widget.initialSection) {
      setState(() {
        _sectionFilter = widget.initialSection;
      });
      _scrollToTop();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _requestInitialFocus();
      });
    }
  }

  @override
  void dispose() {
    FloxNavShell.instance.clearTopLevelFocusAnchor(_focusFirstItem);
    ParentalControlService.instance.isAdultUnlockedNotifier
        .removeListener(_onParentalChanged);
    FloxProfileStorage.activeProfileNotifier.removeListener(_onParentalChanged);
    _scrollController.dispose();
    _backButtonNode.dispose();
    _ratingsButtonNode.dispose();
    _fontSizeButtonNode.dispose();
    _filterButtonNode.dispose();
    for (final node in _sectionChipNodes) {
      node.dispose();
    }
    for (final node in _sportsNodes.values) {
      node.dispose();
    }
    _sportsNodes.clear();
    _indianFirstNode.dispose();
    _worldFirstNode.dispose();
    for (final node in _genreNodes.values) {
      node.dispose();
    }
    _genreNodes.clear();
    _genreKeys.clear();
    super.dispose();
  }

  void _onParentalChanged() {
    if (mounted) setState(() {});
  }

  bool _isAtFirstItem() {
    final nearTop =
        !_scrollController.hasClients || _scrollController.offset < 120;
    if (!nearTop) return false;
    return _backButtonNode.hasFocus ||
        _filterButtonNode.hasFocus ||
        _sectionChipNodes.first.hasFocus;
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
    final idx = _sections.indexWhere((s) => s.id == _sectionFilter);
    if (idx >= 0 && idx < _sectionChipNodes.length) {
      if (_tryFocus(_sectionChipNodes[idx])) return;
    }
    if (_tryFocus(_sectionChipNodes.first)) return;
    _tryFocus(_backButtonNode);
  }

  void _scrollToTop() {
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
      );
    }
  }

  bool _tryFocus(FocusNode? node) {
    if (node == null || node.context == null || !node.canRequestFocus) {
      return false;
    }
    node.requestFocus();
    final ctx = node.context;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.35,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOut,
      );
    }
    return true;
  }

  void _exitOttHub() {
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
    FloxNavShell.instance.openMenuDrawer(
      context,
      returnFocusNode: _backButtonNode,
    );
  }

  FocusNode _sportsNodeFor(String id) => _sportsNodes.putIfAbsent(
        id,
        () => FocusNode(debugLabel: 'ott_hub_sports_$id'),
      );

  FocusNode _genreNodeFor(String id) => _genreNodes.putIfAbsent(
        id,
        () => FocusNode(debugLabel: 'ott_hub_genre_$id'),
      );

  GlobalKey _genreKeyFor(String id) =>
      _genreKeys.putIfAbsent(id, GlobalKey.new);

  int get _activeSectionIndex {
    final idx = _sections.indexWhere((s) => s.id == _sectionFilter);
    return idx >= 0 ? idx : 0;
  }

  FocusNode get _activeSectionChipNode =>
      _sectionChipNodes[_activeSectionIndex];

  List<FloxStreamingServiceSpec> get _sportsServices {
    const sportsIds = <String>[
      'fancode',
      'dazn',
      'espn_plus',
      'f1_tv',
      'nba_league_pass',
    ];
    final byId = <String, FloxStreamingServiceSpec>{
      for (final s in FloxWatchProviderCatalog.indianOttServices) s.id: s,
      for (final s in FloxWatchProviderCatalog.restOfWorldOttServices) s.id: s,
      for (final s in FloxWatchProviderCatalog.services) s.id: s,
    };
    return [
      for (final id in sportsIds)
        if (byId.containsKey(id)) byId[id]!,
    ];
  }

  List<FloxStreamingServiceSpec> get _indianServices =>
      FloxWatchProviderCatalog.indianOttServices;

  List<FloxStreamingServiceSpec> get _worldServices =>
      FloxWatchProviderCatalog.restOfWorldOttServices;

  List<FloxGenrePreset> get _visibleGenres {
    final isKid = ParentalControlService.instance.isKidProfile;
    return FloxWatchProviderCatalog.genres.where((g) {
      if (isKid && ParentalControlService.instance.isAdultLabel(g.name)) {
        return false;
      }
      return !ParentalControlService.instance.isProfileBlockedGenre(g.name);
    }).toList(growable: false);
  }

  void _focusFirstBelowChips({
    required bool showSports,
    required bool showIndian,
    required bool showWorld,
    required bool showGenres,
    required List<FloxStreamingServiceSpec> sportsList,
    required List<FloxStreamingServiceSpec> indianList,
    required List<FloxStreamingServiceSpec> worldList,
    required List<FloxGenrePreset> genresList,
  }) {
    if (showSports && sportsList.isNotEmpty) {
      if (_tryFocus(_sportsNodeFor(sportsList.first.id))) return;
    }
    if (showIndian && indianList.isNotEmpty) {
      if (_tryFocus(_indianFirstNode)) return;
    }
    if (showWorld && worldList.isNotEmpty) {
      if (_tryFocus(_worldFirstNode)) return;
    }
    if (showGenres && genresList.isNotEmpty) {
      _tryFocus(_genreNodeFor(genresList.first.id));
    }
  }

  void _focusNextAfterSports({
    required bool showIndian,
    required bool showWorld,
    required bool showGenres,
    required List<FloxStreamingServiceSpec> indianList,
    required List<FloxStreamingServiceSpec> worldList,
    required List<FloxGenrePreset> genresList,
  }) {
    if (showIndian && indianList.isNotEmpty) {
      if (_tryFocus(_indianFirstNode)) return;
    }
    if (showWorld && worldList.isNotEmpty) {
      if (_tryFocus(_worldFirstNode)) return;
    }
    if (showGenres && genresList.isNotEmpty) {
      _tryFocus(_genreNodeFor(genresList.first.id));
    }
  }

  void _focusAboveWorld({
    required bool showIndian,
    required bool showSports,
    required List<FloxStreamingServiceSpec> indianList,
    required List<FloxStreamingServiceSpec> sportsList,
  }) {
    if (showIndian && indianList.isNotEmpty) {
      if (_tryFocus(_indianFirstNode)) return;
    }
    if (showSports && sportsList.isNotEmpty) {
      if (_tryFocus(_sportsNodeFor(sportsList.first.id))) return;
    }
    _tryFocus(_activeSectionChipNode);
  }

  void _focusAboveGenres({
    required bool showWorld,
    required bool showIndian,
    required bool showSports,
    required List<FloxStreamingServiceSpec> worldList,
    required List<FloxStreamingServiceSpec> indianList,
    required List<FloxStreamingServiceSpec> sportsList,
  }) {
    if (showWorld && worldList.isNotEmpty) {
      if (_tryFocus(_worldFirstNode)) return;
    }
    if (showIndian && indianList.isNotEmpty) {
      if (_tryFocus(_indianFirstNode)) return;
    }
    if (showSports && sportsList.isNotEmpty) {
      if (_tryFocus(_sportsNodeFor(sportsList.first.id))) return;
    }
    _tryFocus(_activeSectionChipNode);
  }

  bool _isGenreAtRowStart(List<FloxGenrePreset> genresList, int index) {
    if (index == 0) return true;
    final prevCtx = _genreKeys[genresList[index - 1].id]?.currentContext;
    final itemCtx = _genreKeys[genresList[index].id]?.currentContext;
    final prevBox = prevCtx?.findRenderObject();
    final itemBox = itemCtx?.findRenderObject();
    if (prevBox is RenderBox &&
        itemBox is RenderBox &&
        prevBox.hasSize &&
        itemBox.hasSize) {
      final prevTop = prevBox.localToGlobal(Offset.zero).dy;
      final itemTop = itemBox.localToGlobal(Offset.zero).dy;
      return (itemTop - prevTop).abs() >= 12;
    }
    return false;
  }

  bool _isGenreOnFirstRow(List<FloxGenrePreset> genresList, int index) {
    if (index == 0) return true;
    final firstCtx = _genreKeys[genresList.first.id]?.currentContext;
    final itemCtx = _genreKeys[genresList[index].id]?.currentContext;
    final firstBox = firstCtx?.findRenderObject();
    final itemBox = itemCtx?.findRenderObject();
    if (firstBox is RenderBox &&
        itemBox is RenderBox &&
        firstBox.hasSize &&
        itemBox.hasSize) {
      final firstTop = firstBox.localToGlobal(Offset.zero).dy;
      final itemTop = itemBox.localToGlobal(Offset.zero).dy;
      return (itemTop - firstTop).abs() < 12;
    }
    return false;
  }

  Future<void> _openSectionPicker() async {
    final picked = await showFloxFilterBoxDialog<String>(
      context: context,
      title: 'Filter OTT Section',
      currentValue: _sectionFilter,
      columns: 2,
      returnFocusNode: _filterButtonNode,
      options: [
        for (final s in _sections)
          FloxFilterBoxOption<String>(value: s.id, label: s.label),
      ],
    );
    if (!mounted || picked == null || picked == _sectionFilter) return;
    setState(() => _sectionFilter = picked);
    _scrollToTop();
  }

  Future<void> _openService(
    FloxStreamingServiceSpec service, {
    FocusNode? returnFocusNode,
  }) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => FloxServiceCatalogScreen.forService(service),
      ),
    );
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || FloxNavShell.instance.isMenuOpen) return;
      if (!_tryFocus(returnFocusNode)) {
        _requestInitialFocus();
      }
    });
  }

  Future<void> _openGenre(
    FloxGenrePreset genre, {
    FocusNode? returnFocusNode,
  }) async {
    if (FloxRatingsFilterChip.isGenreNameLocked(genre.name)) {
      final ok = await FloxRatingsFilterChip.ensureGenreUnlocked(
        context,
        genre.name,
      );
      if (!ok || !mounted) return;
    }
    final cb = widget.onOpenDiscoverGenre;
    if (cb != null) {
      cb(genre.id);
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => FloxServiceCatalogScreen.forGenre(genre),
      ),
    );
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || FloxNavShell.instance.isMenuOpen) return;
      if (!_tryFocus(returnFocusNode)) {
        _requestInitialFocus();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.viewPaddingOf(context).top + 16;
    final showSports = _sectionFilter == 'all' || _sectionFilter == 'sports';
    final showIndian = _sectionFilter == 'all' || _sectionFilter == 'indian';
    final showWorld = _sectionFilter == 'all' || _sectionFilter == 'world';
    final showGenres = _sectionFilter == 'all' || _sectionFilter == 'genres';
    final sportsList = _sportsServices;
    final indianList = _indianServices;
    final worldList = _worldServices;
    final genresList = _visibleGenres;

    return FocusScope(
      autofocus: true,
      child: FocusTraversalGroup(
        policy: ReadingOrderTraversalPolicy(),
        child: Container(
          color: const Color(0xFF0A0D14),
          padding: EdgeInsets.only(top: topPad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    FloxCompactBackButton(
                      focusNode: _backButtonNode,
                      tooltip: 'Open navigation rail',
                      onPressed: _exitOttHub,
                      onKeyEvent: (_, event) {
                        if (event is! KeyDownEvent &&
                            event is! KeyRepeatEvent) {
                          return KeyEventResult.ignored;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                          _exitOttHub();
                          return KeyEventResult.handled;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                          _tryFocus(_ratingsButtonNode);
                          return KeyEventResult.handled;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                          _tryFocus(_activeSectionChipNode);
                          return KeyEventResult.handled;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'OTT Hub',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.screenTitleSize,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Browse Indian, Global & Sports streaming platforms',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white60,
                              fontSize: FloxTypography.subtitleSize,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    FloxRatingsFilterChip(
                      focusNode: _ratingsButtonNode,
                      height: 34,
                      borderRadius: BorderRadius.circular(12),
                      onMoveLeft: () => _tryFocus(_backButtonNode),
                      onMoveRight: () => _tryFocus(_fontSizeButtonNode),
                      onMoveDown: () => _tryFocus(_activeSectionChipNode),
                      onChanged: _onParentalChanged,
                    ),
                    const SizedBox(width: 8),
                    FloxFontSizeFilterChip(
                      focusNode: _fontSizeButtonNode,
                      height: 34,
                      borderRadius: BorderRadius.circular(12),
                      onMoveLeft: () => _tryFocus(_ratingsButtonNode),
                      onMoveRight: () => _tryFocus(_filterButtonNode),
                      onMoveDown: () => _tryFocus(_activeSectionChipNode),
                    ),
                    const SizedBox(width: 8),
                    FloxTvFocusable(
                      focusNode: _filterButtonNode,
                      borderRadius: BorderRadius.circular(12),
                      onTap: _openSectionPicker,
                      onKeyEvent: (_, event) {
                        if (event is! KeyDownEvent &&
                            event is! KeyRepeatEvent) {
                          return KeyEventResult.ignored;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                          _tryFocus(_fontSizeButtonNode);
                          return KeyEventResult.handled;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                          _tryFocus(_activeSectionChipNode);
                          return KeyEventResult.handled;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.arrowUp ||
                            event.logicalKey == LogicalKeyboardKey.arrowRight) {
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      builder: (_, focused) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: focused
                              ? _accent.withValues(alpha: 0.22)
                              : const Color(0xFF141926),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: focused ? _accent : Colors.white24,
                            width: focused ? 2.0 : 1.0,
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.filter_list_rounded,
                              color: Colors.white,
                              size: 16,
                            ),
                            SizedBox(width: 6),
                            Text(
                              'Filter',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: FloxTypography.badge,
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
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  child: Row(
                    children: [
                      for (int i = 0; i < _sections.length; i++) ...[
                        _OttSectionChip(
                          focusNode: _sectionChipNodes[i],
                          autofocus: i == 0,
                          icon: _sections[i].icon,
                          label: _sections[i].label,
                          selected: _sectionFilter == _sections[i].id,
                          onTap: () {
                            setState(() => _sectionFilter = _sections[i].id);
                            _scrollToTop();
                          },
                          onMoveUp: () => _tryFocus(
                            i >= 2 ? _filterButtonNode : _backButtonNode,
                          ),
                          onMoveLeft: i == 0
                              ? _exitOttHub
                              : () => _tryFocus(_sectionChipNodes[i - 1]),
                          onMoveRight: i + 1 < _sections.length
                              ? () => _tryFocus(_sectionChipNodes[i + 1])
                              : () {},
                          onMoveDown: () => _focusFirstBelowChips(
                            showSports: showSports,
                            showIndian: showIndian,
                            showWorld: showWorld,
                            showGenres: showGenres,
                            sportsList: sportsList,
                            indianList: indianList,
                            worldList: worldList,
                            genresList: genresList,
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: SingleChildScrollView(
                  controller: _scrollController,
                  padding: const EdgeInsets.only(bottom: 36),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (showSports && sportsList.isNotEmpty) ...[
                        const _OttSectionHeader(
                          title: 'SPORTS STREAMING',
                          subtitle: 'Sports-only live matches, leagues & channels',
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              const cardW = 196.0;
                              const gap = 12.0;
                              final cols = ((constraints.maxWidth + gap) /
                                      (cardW + gap))
                                  .floor()
                                  .clamp(1, sportsList.length);
                              final lastRow = (sportsList.length - 1) ~/ cols;
                              return Wrap(
                                spacing: gap,
                                runSpacing: gap,
                                children: [
                                  for (int i = 0; i < sportsList.length; i++)
                                    _OttSportsBadgeCard(
                                      focusNode:
                                          _sportsNodeFor(sportsList[i].id),
                                      service: sportsList[i],
                                      onTap: () => unawaited(
                                        _openService(
                                          sportsList[i],
                                          returnFocusNode:
                                              _sportsNodeFor(sportsList[i].id),
                                        ),
                                      ),
                                      onMoveLeft: (i % cols) == 0
                                          ? _exitOttHub
                                          : () => _tryFocus(
                                                _sportsNodeFor(
                                                  sportsList[i - 1].id,
                                                ),
                                              ),
                                      onMoveRight: ((i % cols) + 1 < cols &&
                                              i + 1 < sportsList.length)
                                          ? () => _tryFocus(
                                                _sportsNodeFor(
                                                  sportsList[i + 1].id,
                                                ),
                                              )
                                          : () {},
                                      onMoveUp: (i ~/ cols) == 0
                                          ? () =>
                                              _tryFocus(_activeSectionChipNode)
                                          : () => _tryFocus(
                                                _sportsNodeFor(
                                                  sportsList[i - cols].id,
                                                ),
                                              ),
                                      onMoveDown: (i ~/ cols) == lastRow
                                          ? () => _focusNextAfterSports(
                                                showIndian: showIndian,
                                                showWorld: showWorld,
                                                showGenres: showGenres,
                                                indianList: indianList,
                                                worldList: worldList,
                                                genresList: genresList,
                                              )
                                          : () => _tryFocus(
                                                _sportsNodeFor(
                                                  sportsList[(i + cols).clamp(
                                                    0,
                                                    sportsList.length - 1,
                                                  )]
                                                      .id,
                                                ),
                                              ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 22),
                      ],
                      if (showIndian && indianList.isNotEmpty) ...[
                        FloxServicesRailSection(
                          title: 'Indian OTT',
                          customServices: indianList,
                          allOttService:
                              FloxWatchProviderCatalog.allIndianOttSpec,
                          orderStorageKey: 'indian_ott',
                          headerPadding:
                              const EdgeInsets.symmetric(horizontal: 32),
                          listPadding: const EdgeInsets.symmetric(
                            horizontal: 32,
                            vertical: 10,
                          ),
                          firstCardFocusNode: _indianFirstNode,
                          onMoveLeftFromFirst: _exitOttHub,
                          onMoveUp: () {
                            if (showSports && sportsList.isNotEmpty) {
                              if (_tryFocus(
                                _sportsNodeFor(sportsList.first.id),
                              )) {
                                return;
                              }
                            }
                            _tryFocus(_activeSectionChipNode);
                          },
                          onMoveDown: () {
                            if (showWorld && worldList.isNotEmpty) {
                              if (_tryFocus(_worldFirstNode)) return;
                            }
                            if (showGenres && genresList.isNotEmpty) {
                              _tryFocus(_genreNodeFor(genresList.first.id));
                            }
                          },
                        ),
                        const SizedBox(height: 14),
                      ],
                      if (showWorld && worldList.isNotEmpty) ...[
                        FloxServicesRailSection(
                          title: 'Rest of the World OTT',
                          customServices: worldList,
                          allOttService:
                              FloxWatchProviderCatalog.allWorldOttSpec,
                          orderStorageKey: 'world_ott',
                          headerPadding:
                              const EdgeInsets.symmetric(horizontal: 32),
                          listPadding: const EdgeInsets.symmetric(
                            horizontal: 32,
                            vertical: 10,
                          ),
                          firstCardFocusNode: _worldFirstNode,
                          onMoveLeftFromFirst: _exitOttHub,
                          onMoveUp: () => _focusAboveWorld(
                            showIndian: showIndian,
                            showSports: showSports,
                            indianList: indianList,
                            sportsList: sportsList,
                          ),
                          onMoveDown: () {
                            if (showGenres && genresList.isNotEmpty) {
                              _tryFocus(_genreNodeFor(genresList.first.id));
                            }
                          },
                        ),
                        const SizedBox(height: 18),
                      ],
                      if (showGenres && genresList.isNotEmpty) ...[
                        const _OttSectionHeader(
                          title: 'BROWSE BY GENRE',
                          subtitle: 'Filtered by your active profile restrictions',
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              for (int i = 0; i < genresList.length; i++)
                                _OttGenreCard(
                                  key: _genreKeyFor(genresList[i].id),
                                  focusNode: _genreNodeFor(genresList[i].id),
                                  genre: genresList[i],
                                  onTap: () => unawaited(
                                    _openGenre(
                                      genresList[i],
                                      returnFocusNode:
                                          _genreNodeFor(genresList[i].id),
                                    ),
                                  ),
                                  onMoveLeft: (node) {
                                    if (_isGenreAtRowStart(genresList, i)) {
                                      _exitOttHub();
                                      return;
                                    }
                                    if (!node.focusInDirection(
                                      TraversalDirection.left,
                                    )) {
                                      _exitOttHub();
                                    }
                                  },
                                  onMoveUp: (node) {
                                    if (_isGenreOnFirstRow(genresList, i)) {
                                      _focusAboveGenres(
                                        showWorld: showWorld,
                                        showIndian: showIndian,
                                        showSports: showSports,
                                        worldList: worldList,
                                        indianList: indianList,
                                        sportsList: sportsList,
                                      );
                                      return;
                                    }
                                    if (!node.focusInDirection(
                                      TraversalDirection.up,
                                    )) {
                                      _focusAboveGenres(
                                        showWorld: showWorld,
                                        showIndian: showIndian,
                                        showSports: showSports,
                                        worldList: worldList,
                                        indianList: indianList,
                                        sportsList: sportsList,
                                      );
                                    }
                                  },
                                ),
                            ],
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
    );
  }
}

class _OttSectionHeader extends StatelessWidget {
  final String title;
  final String subtitle;

  const _OttSectionHeader({
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 0, 32, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: FloxTypography.sectionHeaderSize,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.52),
                fontSize: FloxTypography.badge,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OttSectionChip extends StatelessWidget {
  final FocusNode? focusNode;
  final bool autofocus;
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback? onMoveLeft;
  final VoidCallback? onMoveRight;

  const _OttSectionChip({
    this.focusNode,
    this.autofocus = false,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.onMoveUp,
    this.onMoveDown,
    this.onMoveLeft,
    this.onMoveRight,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: focusNode,
      autofocus: autofocus,
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
            onMoveUp != null) {
          onMoveUp!();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
            onMoveDown != null) {
          onMoveDown!();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
            onMoveLeft != null) {
          onMoveLeft!();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight &&
            onMoveRight != null) {
          onMoveRight!();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      builder: (_, focused) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF38BDF8).withValues(alpha: focused ? 0.34 : 0.22)
              : (focused
                  ? const Color(0xFF1F2A3F)
                  : const Color(0xFF121723)),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: focused
                ? const Color(0xFF38BDF8)
                : (selected
                    ? const Color(0xFF38BDF8).withValues(alpha: 0.7)
                    : Colors.white12),
            width: focused ? 2.2 : 1.1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected || focused
                  ? const Color(0xFF38BDF8)
                  : Colors.white70,
            ),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                color: selected || focused ? Colors.white : Colors.white70,
                fontSize: FloxTypography.bodyTitleSize,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OttSportsBadgeCard extends StatelessWidget {
  final FocusNode? focusNode;
  final FloxStreamingServiceSpec service;
  final VoidCallback onTap;
  final VoidCallback? onMoveLeft;
  final VoidCallback? onMoveRight;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  const _OttSportsBadgeCard({
    this.focusNode,
    required this.service,
    required this.onTap,
    this.onMoveLeft,
    this.onMoveRight,
    this.onMoveUp,
    this.onMoveDown,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: focusNode,
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
            onMoveLeft != null) {
          onMoveLeft!();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight &&
            onMoveRight != null) {
          onMoveRight!();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
            onMoveUp != null) {
          onMoveUp!();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
            onMoveDown != null) {
          onMoveDown!();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      builder: (_, focused) => Container(
        width: 196,
        height: 82,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: focused ? const Color(0xFF1B2436) : const Color(0xFF121723),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: focused
                ? const Color(0xFF38BDF8)
                : service.accentColor.withValues(alpha: 0.55),
            width: focused ? 2.4 : 1.4,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: service.accentColor.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: service.accentColor.withValues(alpha: 0.55),
                ),
              ),
              alignment: Alignment.center,
              child: const Icon(
                Icons.sports_rounded,
                color: Colors.white,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    service.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: FloxTypography.bodyTitleSize,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    service.languageTag.isNotEmpty
                        ? '${service.languageTag} • Sports'
                        : 'Live Sports',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: service.accentColor.withValues(alpha: 0.9),
                      fontSize: FloxTypography.badge,
                      fontWeight: FontWeight.w700,
                    ),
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

class _OttGenreCard extends StatelessWidget {
  final FocusNode? focusNode;
  final FloxGenrePreset genre;
  final VoidCallback onTap;
  final void Function(FocusNode node)? onMoveLeft;
  final void Function(FocusNode node)? onMoveUp;

  const _OttGenreCard({
    super.key,
    this.focusNode,
    required this.genre,
    required this.onTap,
    this.onMoveLeft,
    this.onMoveUp,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: focusNode,
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
            onMoveLeft != null) {
          onMoveLeft!(node);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
            onMoveUp != null) {
          onMoveUp!(node);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      builder: (_, focused) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: focused ? const Color(0xFF1B2436) : const Color(0xFF121723),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: focused
                ? const Color(0xFF38BDF8)
                : genre.accentColor.withValues(alpha: 0.45),
            width: focused ? 2.2 : 1.2,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(genre.icon, color: genre.accentColor, size: 18),
            const SizedBox(width: 8),
            Text(
              genre.name,
              style: const TextStyle(
                color: Colors.white,
                fontSize: FloxTypography.bodyTitleSize,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (FloxRatingsFilterChip.isGenreNameLocked(genre.name)) ...[
              const SizedBox(width: 6),
              const Icon(
                Icons.lock_outline_rounded,
                color: Color(0xFFFBBF24),
                size: 14,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
