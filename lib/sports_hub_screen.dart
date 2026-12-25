import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'flox_media_engine.dart';
import 'flox_multiview_screen.dart';
import 'iptv_ingestion.dart';
import 'services/sports_service.dart';
import 'sports_match_detail_screen.dart';
import 'tv_focus.dart';
import 'widgets/flox_filter_box_dialog.dart';
import 'widgets/live_clock_widget.dart';
import 'widgets/team_logo_widget.dart';

export 'services/sports_service.dart' show SportsFixture, FloxSportsService;

typedef SportsHubScreen = FloxSportsHubScreen;

class FloxSportsHubScreen extends StatefulWidget {
  final VoidCallback? onBackToChannels;

  const FloxSportsHubScreen({super.key, this.onBackToChannels});

  @override
  State<FloxSportsHubScreen> createState() => _FloxSportsHubScreenState();
}

class _FloxSportsHubScreenState extends State<FloxSportsHubScreen>
    with SingleTickerProviderStateMixin {
  static const Color _bg = Color(0xFF070A12);
  static const Color _panelBg = Color(0xFF0B101D);
  static const Color _accentCyan = Color(0xFF00E5FF);
  static const Color _liveRed = Color(0xFFFF3B5C);

  static const List<({String id, String label})> _timeWindows = [
    (id: 'today', label: 'Today'),
    (id: 'tomorrow', label: 'Tomorrow'),
    (id: 'week', label: 'This Week'),
    (id: 'live', label: 'Live Now'),
  ];

  String _selectedCountry = 'US';
  String _selectedLeagueKey = 'all'; // 'all' or SportsLeagueConfig.key
  String _selectedTimeWindow = 'today'; // 'today', 'tomorrow', 'week', 'live'
  bool _mobileRailExpanded = false;
  bool _isRefreshing = false;
  bool _refreshInFlight = false;
  bool _lastRefreshFailed = false;
  String _lastUpdatedLabel = '';
  int _loadToken = 0;

  List<SportsFixture> _allFixtures = const [];
  List<SportsFixture> _cachedVisibleFixtures = const [];
  Map<String, int> _cachedLeagueCounts = const {};
  int _cachedAllCount = 0;

  Timer? _refreshTimer;
  Timer? _secondTickTimer;
  late final ValueNotifier<DateTime> _clockTick;
  late final AnimationController _pulseController;

  final FocusNode _firstCountryFocus =
      FocusNode(debugLabel: 'sports_first_country');
  final List<FocusNode> _timeTabFocusNodes = List.generate(
    _timeWindows.length,
    (i) => FocusNode(debugLabel: 'sports_time_tab_$i'),
  );
  final FocusNode _regionPickerFocus =
      FocusNode(debugLabel: 'sports_region_picker');
  final FocusNode _leaguePickerFocus =
      FocusNode(debugLabel: 'sports_league_picker');
  final FocusNode _multiviewFocus =
      FocusNode(debugLabel: 'sports_multiview');
  final FocusNode _refreshFocus =
      FocusNode(debugLabel: 'sports_refresh');
  final FocusNode _emptyRetryFocus =
      FocusNode(debugLabel: 'sports_empty_retry');
  final FocusNode _emptyBackFocus =
      FocusNode(debugLabel: 'sports_empty_back');
  final ScrollController _railScrollController = ScrollController();
  final ScrollController _gridScrollController = ScrollController();
  final ScrollController _timeTabsScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _clockTick = ValueNotifier<DateTime>(DateTime.now());
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);

    _secondTickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        _clockTick.value = DateTime.now();
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _assignInitialFocus();
    });

    _loadFromCacheThenRefresh();
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) => _refreshScoreboards(silent: true),
    );
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _secondTickTimer?.cancel();
    _clockTick.dispose();
    _pulseController.dispose();
    _firstCountryFocus.dispose();
    for (final n in _timeTabFocusNodes) {
      n.dispose();
    }
    _regionPickerFocus.dispose();
    _leaguePickerFocus.dispose();
    _multiviewFocus.dispose();
    _refreshFocus.dispose();
    _emptyRetryFocus.dispose();
    _emptyBackFocus.dispose();
    _railScrollController.dispose();
    _gridScrollController.dispose();
    _timeTabsScrollController.dispose();
    super.dispose();
  }

  void _assignInitialFocus() {
    if (!mounted) return;
    if (_focusSafe(_firstCountryFocus)) return;
    if (_timeTabFocusNodes.isNotEmpty && _focusSafe(_timeTabFocusNodes.first)) {
      return;
    }
    _focusSafe(_refreshFocus);
  }

  void _handleBackExit() {
    if (widget.onBackToChannels != null) {
      widget.onBackToChannels!();
      return;
    }
    if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  bool _focusSafe(FocusNode node) {
    if (mounted && node.context != null && node.canRequestFocus) {
      node.requestFocus();
      return true;
    }
    return false;
  }

  void _safeJumpToTop(ScrollController controller) {
    if (!mounted || !controller.hasClients) return;
    if (!controller.position.hasContentDimensions) return;
    controller.jumpTo(0);
  }

  Future<void> _loadFromCacheThenRefresh() async {
    final token = ++_loadToken;
    try {
      final cached = await FloxSportsService.instance
          .queryAllCachedFixtures()
          .timeout(const Duration(seconds: 3));
      if (!mounted || token != _loadToken) return;
      if (cached.isNotEmpty) {
        setState(() {
          _allFixtures = cached;
          _recomputeFilterCache();
        });
      }
    } catch (_) {
      // Cache read is best-effort; continue to live refresh.
    }
    if (!mounted || token != _loadToken) return;
    await _refreshScoreboards();
  }

  Future<void> _refreshScoreboards({bool silent = false}) async {
    if (silent && _refreshInFlight) return;
    final token = ++_loadToken;
    _refreshInFlight = true;
    if (!silent && mounted) {
      setState(() => _isRefreshing = true);
    }
    try {
      await FloxSportsService.instance
          .refreshAllFixtures()
          .timeout(const Duration(seconds: 6));
      if (!mounted || token != _loadToken) return;
      final fresh = await FloxSportsService.instance
          .queryAllCachedFixtures()
          .timeout(const Duration(seconds: 3));
      if (!mounted || token != _loadToken) return;
      final now = DateTime.now();
      final hh = now.hour.toString().padLeft(2, '0');
      final mm = now.minute.toString().padLeft(2, '0');
      setState(() {
        _allFixtures = fresh;
        _recomputeFilterCache();
        _lastRefreshFailed = FloxSportsService.instance.lastRefreshFailed;
        _lastUpdatedLabel = 'Updated $hh:$mm';
      });
    } catch (_) {
      if (mounted && token == _loadToken) {
        setState(() {
          _lastRefreshFailed =
              _allFixtures.isEmpty || FloxSportsService.instance.lastRefreshFailed;
        });
      }
    } finally {
      _refreshInFlight = false;
      if (mounted && _isRefreshing) {
        setState(() => _isRefreshing = false);
      }
    }
  }

  void _recomputeFilterCache() {
    final now = FloxNetworkTime.nowLocal;
    final counts = <String, int>{};
    final visible = <SportsFixture>[];
    var allCount = 0;

    for (final f in _allFixtures) {
      if (!_matchesTimeWindow(f, now: now)) continue;
      if (!_matchesCountry(f, _selectedCountry)) continue;
      allCount++;
      if (f.leagueKey.isNotEmpty) {
        counts[f.leagueKey] = (counts[f.leagueKey] ?? 0) + 1;
      }
      if (_selectedLeagueKey == 'all' || f.leagueKey == _selectedLeagueKey) {
        visible.add(f);
      }
    }

    visible.sort((a, b) {
      if (a.isLive != b.isLive) return a.isLive ? -1 : 1;
      return a.kickoffMs.compareTo(b.kickoffMs);
    });

    _cachedAllCount = allCount;
    _cachedLeagueCounts = counts;
    _cachedVisibleFixtures = visible;
  }

  bool _matchesTimeWindow(SportsFixture f, {DateTime? now}) {
    switch (_selectedTimeWindow) {
      case 'live':
        return f.isLive;
      case 'today':
        if (f.isLive || f.dateBucket == 'today') return true;
        if (f.dateBucket == 'tomorrow' &&
            f.kickoffMs > 0 &&
            f.countryCodes.contains('US')) {
          final current = now ?? FloxNetworkTime.nowLocal;
          final kickoff =
              DateTime.fromMillisecondsSinceEpoch(f.kickoffMs).toLocal();
          final diff = kickoff.difference(current);
          if (!diff.isNegative && diff.inHours <= 18 && kickoff.hour < 12) {
            return true;
          }
        }
        return false;
      case 'tomorrow':
        return f.dateBucket == 'tomorrow';
      case 'week':
      default:
        return true;
    }
  }

  bool _matchesCountry(SportsFixture f, String countryCode) {
    if (countryCode == 'ALL') return true;
    if (f.countryCodes.contains(countryCode)) return true;
    final cfg = SportsCatalog.byKey(f.leagueKey);
    if (cfg != null && cfg.countries.contains(countryCode)) return true;
    return false;
  }

  int _countForLeague(String leagueKey) {
    if (leagueKey == 'all') return _cachedAllCount;
    return _cachedLeagueCounts[leagueKey] ?? 0;
  }

  List<SportsFixture> get _visibleFixtures => _cachedVisibleFixtures;

  IconData _iconForLeague(String iconKey) {
    switch (iconKey) {
      case 'football_us':
        return Icons.sports_football_rounded;
      case 'basketball':
        return Icons.sports_basketball_rounded;
      case 'baseball':
        return Icons.sports_baseball_rounded;
      case 'hockey':
        return Icons.sports_hockey_rounded;
      case 'mma':
        return Icons.sports_mma_rounded;
      case 'rugby':
        return Icons.sports_rugby_rounded;
      case 'cricket':
        return Icons.sports_cricket_rounded;
      case 'f1':
        return Icons.sports_motorsports_rounded;
      case 'kabaddi':
        return Icons.sports_kabaddi_rounded;
      case 'soccer':
      default:
        return Icons.sports_soccer_rounded;
    }
  }

  Future<void> _openCountryModalPicker() async {
    if (!mounted) return;
    final chosen = await showFloxFilterBoxDialog<String>(
      context: context,
      title: 'Select Region',
      currentValue: _selectedCountry,
      options: [
        for (final c in SportsCatalog.countries)
          FloxFilterBoxOption<String>(
            value: c.code,
            label: c.code == 'ALL' ? c.label : '${c.label} (${c.code})',
          ),
      ],
    );
    if (chosen != null && chosen != _selectedCountry && mounted) {
      setState(() {
        _selectedCountry = chosen;
        _selectedLeagueKey = 'all';
        _recomputeFilterCache();
      });
      _safeJumpToTop(_gridScrollController);
      _safeJumpToTop(_railScrollController);
    }
  }

  Future<void> _openLeagueModalPicker() async {
    if (!mounted) return;
    final chosen = await showFloxFilterBoxDialog<String>(
      context: context,
      title: 'Select Sport / League',
      currentValue: _selectedLeagueKey,
      options: [
        FloxFilterBoxOption<String>(
          value: 'all',
          label: 'All Sports & Leagues (${_countForLeague('all')})',
        ),
        for (final lg in SportsCatalog.leagues)
          FloxFilterBoxOption<String>(
            value: lg.key,
            label: '${lg.label} • ${lg.sport} (${_countForLeague(lg.key)})',
            subtitle: lg.countries.join(', '),
          ),
      ],
    );
    if (chosen != null && chosen != _selectedLeagueKey && mounted) {
      final match = SportsCatalog.byKey(chosen);
      setState(() {
        _selectedLeagueKey = chosen;
        if (match != null &&
            _selectedCountry != 'ALL' &&
            !match.countries.contains(_selectedCountry)) {
          _selectedCountry = 'ALL';
        }
        _recomputeFilterCache();
      });
      _safeJumpToTop(_gridScrollController);
    }
  }

  void _openMatchDetail(SportsFixture fixture) {
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SportsMatchDetailScreen(fixture: fixture),
      ),
    );
  }

  Future<void> _openSportsMultiview() async {
    if (!mounted) return;
    final liveList = <SportsFixture>[
      ..._visibleFixtures.where((f) => f.isLive),
      ..._allFixtures.where(
        (f) => f.isLive && !_visibleFixtures.any((v) => v.id == f.id),
      ),
    ];

    IptvChannelEntry? primary;
    IptvChannelEntry? secondary;
    final seenIds = <String>{};

    try {
      final batches = await Future.wait(
        liveList.take(4).map((fixture) async {
          try {
            return await FloxSportsService.instance
                .verifyLiveChannelsForFixture(fixture)
                .timeout(const Duration(seconds: 4));
          } catch (_) {
            return const <VerifiedIptvChannel>[];
          }
        }),
      ).timeout(const Duration(seconds: 4), onTimeout: () => const []);

      for (final verified in batches) {
        final candidates = verified
            .map((v) => v.channel)
            .where((c) => !seenIds.contains(c.id))
            .toList(growable: false);
        final picked = FloxMultiviewScreen.pickPreferredHdChannel(candidates);
        if (picked != null) {
          seenIds.add(picked.id);
          if (primary == null) {
            primary = picked;
          } else {
            secondary = picked;
            break;
          }
        }
      }
    } catch (_) {}

    await FloxPlayerService.instance.safeStopAndRelease();
    if (!mounted) return;

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxMultiviewScreen(
          initialPrimary: primary,
          initialSecondary: secondary,
          sourceLabel: 'SportsHub',
        ),
      ),
    );
    _focusSafe(_multiviewFocus);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isNarrow = width < 760;

    return PopScope(
      canPop: widget.onBackToChannels == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && widget.onBackToChannels != null) {
          widget.onBackToChannels!();
        }
      },
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
            _handleBackExit();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Scaffold(
          backgroundColor: _bg,
          body: SafeArea(
            child: isNarrow ? _buildMobileLayout() : _buildTwoFrameLayout(),
          ),
        ),
      ),
    );
  }

  Widget _buildTwoFrameLayout() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildTopHeaderBar(isNarrow: false),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Left Frame (17% width)
              Expanded(
                flex: 17,
                child: Container(
                  decoration: BoxDecoration(
                    color: _panelBg,
                    border: Border(
                      top: BorderSide(
                          color: Colors.white.withValues(alpha: 0.08)),
                      right: BorderSide(
                          color: Colors.white.withValues(alpha: 0.08)),
                    ),
                  ),
                  child: _buildLeftRailContent(),
                ),
              ),
              // Right Frame (83% width)
              Expanded(
                flex: 83,
                child: _buildRightFrameContent(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMobileLayout() {
    return Column(
      children: [
        _buildTopHeaderBar(isNarrow: true),
        if (_mobileRailExpanded)
          Container(
            constraints: const BoxConstraints(maxHeight: 280),
            decoration: BoxDecoration(
              color: _panelBg,
              border: Border(
                bottom:
                    BorderSide(color: Colors.white.withValues(alpha: 0.1)),
              ),
            ),
            child: _buildLeftRailContent(),
          ),
        Expanded(
          child: _buildRightFrameContent(),
        ),
      ],
    );
  }

  Widget _buildLeftRailContent() {
    final countryLeagues = SportsCatalog.leaguesForCountry(_selectedCountry);
    final allCount = _countForLeague('all');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 2x3 Country selector grid: Row 1 (ALL, US, UK), Row 2 (IN, AU, NL)
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 12, 10, 6),
          child: Column(
            children: [
              Row(
                children: [
                  _buildCountryPill('ALL', index: 0),
                  const SizedBox(width: 5),
                  _buildCountryPill('US', index: 1),
                  const SizedBox(width: 5),
                  _buildCountryPill('UK', index: 2),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  _buildCountryPill('IN', index: 3),
                  const SizedBox(width: 5),
                  _buildCountryPill('AU', index: 4),
                  const SizedBox(width: 5),
                  _buildCountryPill('NL', index: 5),
                ],
              ),
            ],
          ),
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Text(
            'LEAGUES',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.48),
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.9,
            ),
          ),
        ),

        Expanded(
          child: ListView(
            controller: _railScrollController,
            cacheExtent: 240,
            padding: const EdgeInsets.fromLTRB(10, 2, 10, 16),
            children: [
              _leagueTile(
                keyId: 'all',
                label: 'All $_selectedCountry Leagues',
                icon: Icons.public_rounded,
                count: allCount,
              ),
              const SizedBox(height: 6),
              ...countryLeagues.map((lg) {
                final count = _countForLeague(lg.key);
                final logoUrl = FloxSportsService.instance.leagueLogoUrl(lg.key);
                return Padding(
                  key: ValueKey('league_pad_${lg.key}'),
                  padding: const EdgeInsets.only(bottom: 6),
                  child: _leagueTile(
                    keyId: lg.key,
                    label: lg.label,
                    icon: _iconForLeague(lg.iconKey),
                    logoUrl: logoUrl,
                    count: count,
                  ),
                );
              }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCountryPill(String code, {required int index}) {
    final selected = _selectedCountry == code;
    return Expanded(
      child: FloxTvFocusable(
        focusNode: index == 0 ? _firstCountryFocus : null,
        onTap: () {
          setState(() {
            _selectedCountry = code;
            _selectedLeagueKey = 'all';
            _recomputeFilterCache();
          });
          _safeJumpToTop(_gridScrollController);
          _safeJumpToTop(_railScrollController);
        },
        borderRadius: BorderRadius.circular(8),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
        idleFillColor: selected
            ? _accentCyan.withValues(alpha: 0.2)
            : Colors.white.withValues(alpha: 0.05),
        idleBorderColor: selected
            ? _accentCyan
            : Colors.white.withValues(alpha: 0.1),
        focusBorderColor: _accentCyan,
        child: Center(
          child: Text(
            code,
            maxLines: 1,
            style: TextStyle(
              color: selected ? _accentCyan : Colors.white70,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }

  Widget _leagueTile({
    required String keyId,
    required String label,
    required IconData icon,
    String logoUrl = '',
    required int count,
  }) {
    final selected = _selectedLeagueKey == keyId;
    return FloxTvFocusable(
      key: ValueKey('league_tile_$keyId'),
      onTap: () {
        setState(() {
          _selectedLeagueKey = keyId;
          _mobileRailExpanded = false;
          _recomputeFilterCache();
        });
        _safeJumpToTop(_gridScrollController);
      },
      borderRadius: BorderRadius.circular(11),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      idleFillColor: selected
          ? _accentCyan.withValues(alpha: 0.15)
          : Colors.white.withValues(alpha: 0.03),
      idleBorderColor: selected
          ? _accentCyan.withValues(alpha: 0.75)
          : Colors.white.withValues(alpha: 0.07),
      focusFillColor: const Color(0xFF17233B),
      focusBorderColor: _accentCyan,
      child: Row(
        children: [
          if (keyId == 'all')
            Icon(
              icon,
              size: 20,
              color: selected ? _accentCyan : Colors.white60,
            )
          else
            LeagueLogoWidget(
              leagueId: keyId,
              leagueLabel: label,
              logoUrl: logoUrl,
              selected: selected,
              size: 26,
            ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: selected ? Colors.white : Colors.white.withValues(alpha: 0.8),
                fontSize: 13.5,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: selected
                  ? _accentCyan.withValues(alpha: 0.25)
                  : Colors.white.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '$count',
              style: TextStyle(
                color: selected ? _accentCyan : Colors.white60,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopHeaderBar({required bool isNarrow}) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        isNarrow ? 14 : 18,
        12,
        isNarrow ? 14 : 18,
        10,
      ),
      child: Row(
        children: [
          // Reserve space for the host shell's floating Menu pill (left: 32, ~90px wide + focus scale)
          const SizedBox(width: 112),
          const SizedBox(width: 12),
          if (widget.onBackToChannels != null) ...[
            FloxTvFocusable(
              onTap: widget.onBackToChannels,
              borderRadius: BorderRadius.circular(9),
              padding: const EdgeInsets.all(7),
              idleFillColor: Colors.white.withValues(alpha: 0.06),
              idleBorderColor: Colors.white.withValues(alpha: 0.14),
              focusBorderColor: _accentCyan,
              child: const Icon(
                Icons.arrow_back_rounded,
                color: Colors.white,
                size: 17,
              ),
            ),
            const SizedBox(width: 12),
          ],
          if (!isNarrow) ...[
            Flexible(
              flex: 0,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.bolt_rounded, color: _accentCyan, size: 19),
                  const SizedBox(width: 5),
                  const Flexible(
                    child: Text(
                      'SPORTS HUB',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
          ],
          if (isNarrow) ...[
            FloxTvFocusable(
              onTap: () =>
                  setState(() => _mobileRailExpanded = !_mobileRailExpanded),
              borderRadius: BorderRadius.circular(9),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              idleFillColor: Colors.white.withValues(alpha: 0.07),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.tune_rounded,
                      color: _accentCyan, size: 17),
                  const SizedBox(width: 6),
                  Text(
                    _selectedCountry,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
          ],

          // Unified scrollable filter bar: Today | Tomorrow | This Week | Live Now | Region | League
          Expanded(
            child: ClipRect(
              child: SingleChildScrollView(
                controller: _timeTabsScrollController,
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.hardEdge,
                padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  for (int i = 0; i < _timeWindows.length; i++) ...[
                    Builder(
                      builder: (_) {
                        final tw = _timeWindows[i];
                        final selected = _selectedTimeWindow == tw.id;
                        final isLiveTab = tw.id == 'live';
                        final activeColor =
                            isLiveTab ? _liveRed : _accentCyan;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: FloxTvFocusable(
                            focusNode: _timeTabFocusNodes[i],
                            onKeyEvent: (_, event) {
                              if (event is! KeyDownEvent) {
                                return KeyEventResult.ignored;
                              }
                              if (event.logicalKey ==
                                  LogicalKeyboardKey.arrowLeft) {
                                if (i > 0) {
                                  _focusSafe(_timeTabFocusNodes[i - 1]);
                                  return KeyEventResult.handled;
                                }
                              }
                              if (event.logicalKey ==
                                  LogicalKeyboardKey.arrowRight) {
                                if (i + 1 < _timeTabFocusNodes.length) {
                                  _focusSafe(_timeTabFocusNodes[i + 1]);
                                } else {
                                  _focusSafe(_regionPickerFocus);
                                }
                                return KeyEventResult.handled;
                              }
                              return KeyEventResult.ignored;
                            },
                            onTap: () {
                              setState(() {
                                _selectedTimeWindow = tw.id;
                                _recomputeFilterCache();
                              });
                              _safeJumpToTop(_gridScrollController);
                            },
                            borderRadius: BorderRadius.circular(10),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 13, vertical: 8),
                            idleFillColor: selected
                                ? activeColor.withValues(alpha: 0.2)
                                : Colors.white.withValues(alpha: 0.05),
                            idleBorderColor: selected
                                ? activeColor
                                : Colors.white.withValues(alpha: 0.1),
                            focusBorderColor: activeColor,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isLiveTab) ...[
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: const BoxDecoration(
                                      color: _liveRed,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Text(
                                  tw.label,
                                  style: TextStyle(
                                    color: selected
                                        ? activeColor
                                        : Colors.white70,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                  const SizedBox(width: 4),
                  Container(
                    width: 1,
                    height: 22,
                    color: Colors.white.withValues(alpha: 0.14),
                  ),
                  const SizedBox(width: 12),
                  FloxTvFocusable(
                    focusNode: _regionPickerFocus,
                    onKeyEvent: (_, event) {
                      if (event is! KeyDownEvent) {
                        return KeyEventResult.ignored;
                      }
                      if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                        _focusSafe(_timeTabFocusNodes.last);
                        return KeyEventResult.handled;
                      }
                      if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                        _focusSafe(_leaguePickerFocus);
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    onTap: _openCountryModalPicker,
                    borderRadius: BorderRadius.circular(10),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 11, vertical: 8),
                    idleFillColor: Colors.white.withValues(alpha: 0.06),
                    idleBorderColor: Colors.white.withValues(alpha: 0.12),
                    focusBorderColor: _accentCyan,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 160),
                          child: Text(
                            'Region: $_selectedCountry',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: Colors.white70,
                          size: 16,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FloxTvFocusable(
                    focusNode: _leaguePickerFocus,
                    onKeyEvent: (_, event) {
                      if (event is! KeyDownEvent) {
                        return KeyEventResult.ignored;
                      }
                      if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                        _focusSafe(_regionPickerFocus);
                        return KeyEventResult.handled;
                      }
                      if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                        _focusSafe(_multiviewFocus);
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    onTap: _openLeagueModalPicker,
                    borderRadius: BorderRadius.circular(10),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 11, vertical: 8),
                    idleFillColor: _selectedLeagueKey != 'all'
                        ? _accentCyan.withValues(alpha: 0.16)
                        : Colors.white.withValues(alpha: 0.06),
                    idleBorderColor: _selectedLeagueKey != 'all'
                        ? _accentCyan.withValues(alpha: 0.55)
                        : Colors.white.withValues(alpha: 0.12),
                    focusBorderColor: _accentCyan,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 200),
                          child: Text(
                            _selectedLeagueKey == 'all'
                                ? 'League: All'
                                : 'League: ${SportsCatalog.byKey(_selectedLeagueKey)?.label ?? _selectedLeagueKey}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _selectedLeagueKey != 'all'
                                  ? _accentCyan
                                  : Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: _selectedLeagueKey != 'all'
                              ? _accentCyan
                              : Colors.white70,
                          size: 16,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            ),
          ),
          const SizedBox(width: 10),
          FloxTvFocusable(
            focusNode: _multiviewFocus,
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent) return KeyEventResult.ignored;
              if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                _focusSafe(_leaguePickerFocus);
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                _focusSafe(_refreshFocus);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            onTap: () => unawaited(_openSportsMultiview()),
            borderRadius: BorderRadius.circular(10),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            idleFillColor: _accentCyan.withValues(alpha: 0.14),
            idleBorderColor: _accentCyan.withValues(alpha: 0.45),
            focusBorderColor: _accentCyan,
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.view_column_rounded, color: _accentCyan, size: 17),
                SizedBox(width: 6),
                Text(
                  'Multiview',
                  style: TextStyle(
                    color: _accentCyan,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FloxTvFocusable(
            focusNode: _refreshFocus,
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent) return KeyEventResult.ignored;
              if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                _focusSafe(_multiviewFocus);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            onTap: _isRefreshing ? null : () => _refreshScoreboards(),
            borderRadius: BorderRadius.circular(10),
            padding: const EdgeInsets.all(9),
            idleFillColor: Colors.white.withValues(alpha: 0.06),
            focusBorderColor: _accentCyan,
            child: _isRefreshing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: _accentCyan,
                    ),
                  )
                : const Icon(
                    Icons.refresh_rounded,
                    color: _accentCyan,
                    size: 19,
                  ),
          ),
          const SizedBox(width: 10),
          const LiveClockWidget(),
        ],
      ),
    );
  }

  Widget _buildRightFrameContent() {
    final fixtures = _visibleFixtures;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 2),
          child: Row(
            children: [
              Text(
                '${fixtures.length} ${fixtures.length == 1 ? 'Match' : 'Matches'}',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.65),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (_lastUpdatedLabel.isNotEmpty) ...[
                const SizedBox(width: 10),
                Text(
                  '• $_lastUpdatedLabel',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.45),
                    fontSize: 11.5,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: fixtures.isEmpty
              ? _buildEmptyState()
              : GridView.builder(
                  controller: _gridScrollController,
                  cacheExtent: 320,
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 24),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 380,
                    mainAxisExtent: 238,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 14,
                  ),
                  itemCount: fixtures.length,
                  itemBuilder: (context, index) {
                    if (index < 0 || index >= fixtures.length) {
                      return const SizedBox.shrink();
                    }
                    final fixture = fixtures[index];
                    return _SportsMatchPosterCard(
                      key: ValueKey(fixture.id),
                      fixture: fixture,
                      clockTick: _clockTick,
                      pulseAnimation: _pulseController,
                      onTap: () => _openMatchDetail(fixture),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    final String message;
    if (_isRefreshing) {
      message = 'Fetching live schedules...';
    } else if (_lastRefreshFailed) {
      message = 'Unable to load schedules — press OK to retry';
    } else if (_selectedTimeWindow == 'today') {
      message = 'No matches scheduled today — try Tomorrow or This Week';
    } else {
      message = 'No fixtures found for this filter.';
    }

    final canGoBack =
        widget.onBackToChannels != null || Navigator.of(context).canPop();

    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 520),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
        decoration: BoxDecoration(
          color: _panelBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _lastRefreshFailed && !_isRefreshing
                  ? Icons.cloud_off_rounded
                  : Icons.sports_score_rounded,
              size: 46,
              color: Colors.white.withValues(alpha: 0.34),
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.8),
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                if (!_isRefreshing)
                  FloxTvFocusable(
                    focusNode: _emptyRetryFocus,
                    onTap: () => _refreshScoreboards(),
                    borderRadius: BorderRadius.circular(10),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 9),
                    idleFillColor: _accentCyan.withValues(alpha: 0.16),
                    idleBorderColor: _accentCyan.withValues(alpha: 0.6),
                    focusBorderColor: _accentCyan,
                    child: const Text(
                      'Retry',
                      style: TextStyle(
                        color: _accentCyan,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                if (!_lastRefreshFailed && _selectedTimeWindow == 'today')
                  FloxTvFocusable(
                    onTap: () => setState(() {
                      _selectedTimeWindow = 'tomorrow';
                      _recomputeFilterCache();
                    }),
                    borderRadius: BorderRadius.circular(10),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 9),
                    idleFillColor: Colors.white.withValues(alpha: 0.08),
                    idleBorderColor: Colors.white.withValues(alpha: 0.22),
                    focusBorderColor: _accentCyan,
                    child: const Text(
                      'Show Tomorrow',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                if (_selectedLeagueKey != 'all' ||
                    _selectedTimeWindow != 'week')
                  FloxTvFocusable(
                    onTap: () => setState(() {
                      _selectedLeagueKey = 'all';
                      _selectedTimeWindow = 'week';
                      _recomputeFilterCache();
                    }),
                    borderRadius: BorderRadius.circular(10),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 9),
                    idleFillColor: _accentCyan.withValues(alpha: 0.16),
                    idleBorderColor: _accentCyan.withValues(alpha: 0.6),
                    focusBorderColor: _accentCyan,
                    child: const Text(
                      'Show This Week',
                      style: TextStyle(
                        color: _accentCyan,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                if (canGoBack)
                  FloxTvFocusable(
                    focusNode: _emptyBackFocus,
                    onTap: _handleBackExit,
                    borderRadius: BorderRadius.circular(10),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 9),
                    idleFillColor: Colors.white.withValues(alpha: 0.08),
                    idleBorderColor: Colors.white.withValues(alpha: 0.24),
                    focusBorderColor: _accentCyan,
                    child: const Text(
                      '← Back',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SportsMatchPosterCard extends StatelessWidget {
  final SportsFixture fixture;
  final ValueNotifier<DateTime> clockTick;
  final Animation<double> pulseAnimation;
  final VoidCallback onTap;

  const _SportsMatchPosterCard({
    super.key,
    required this.fixture,
    required this.clockTick,
    required this.pulseAnimation,
    required this.onTap,
  });

  Color _parseColor(String hex, Color fallback) {
    final clean = hex.replaceAll('#', '').trim();
    if (clean.length == 6) {
      final val = int.tryParse('FF$clean', radix: 16);
      if (val != null) return Color(val);
    }
    return fallback;
  }

  String _formatCountdown(DateTime now) {
    if (fixture.isLive) return 'LIVE';
    if (fixture.isFinal) return 'FINAL';
    if (fixture.kickoffMs <= 0) return fixture.periodClock;
    final kickoff =
        DateTime.fromMillisecondsSinceEpoch(fixture.kickoffMs).toLocal();
    final diff = kickoff.difference(now);
    if (diff.isNegative || diff.inSeconds <= 0) return 'LIVE';
    if (diff.inSeconds <= 10) return '${diff.inSeconds}s';
    if (diff.inHours >= 24) {
      return '${diff.inDays}d ${diff.inHours % 24}h';
    }
    final hh = diff.inHours.toString().padLeft(2, '0');
    final mm = (diff.inMinutes % 60).toString().padLeft(2, '0');
    final ss = (diff.inSeconds % 60).toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final awayAccent = _parseColor(fixture.awayColor, const Color(0xFF00E5FF));
    final homeAccent = _parseColor(fixture.homeColor, const Color(0xFFFF4D8D));
    final awayAlt = _parseColor(fixture.awayAlternateColor, awayAccent);
    final homeAlt = _parseColor(fixture.homeAlternateColor, homeAccent);

    return AnimatedBuilder(
      animation: fixture.isLive
          ? pulseAnimation
          : const AlwaysStoppedAnimation<double>(0.0),
      builder: (context, child) {
        final liveGlowAlpha =
            fixture.isLive ? (0.45 + 0.45 * pulseAnimation.value) : 0.24;
        final borderColor = fixture.isLive
            ? const Color(0xFFFF3B5C).withValues(alpha: liveGlowAlpha)
            : awayAccent.withValues(alpha: 0.35);

        return FloxTvFocusable(
          onTap: onTap,
          scaleOnFocus: 1.03,
          borderRadius: BorderRadius.circular(16),
          idleBorderColor: borderColor,
          focusBorderColor: const Color(0xFF00E5FF),
          idleFillColor: Colors.transparent,
          focusFillColor: Colors.transparent,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Container(
              decoration: BoxDecoration(
                color: FloxSportsHubScreenStateColors.cardBg,
                boxShadow: [
                  BoxShadow(
                    color: (fixture.isLive
                            ? const Color(0xFFFF3B5C)
                            : awayAccent)
                        .withValues(alpha: fixture.isLive ? 0.22 : 0.1),
                    blurRadius: fixture.isLive ? 18 : 12,
                  ),
                ],
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            awayAccent.withValues(alpha: 0.24),
                            FloxSportsHubScreenStateColors.cardBg,
                            homeAccent.withValues(alpha: 0.24),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: -28,
                    top: 10,
                    width: 140,
                    height: 140,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            awayAlt.withValues(alpha: 0.24),
                            awayAccent.withValues(alpha: 0.08),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: -28,
                    bottom: 8,
                    width: 140,
                    height: 140,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            homeAlt.withValues(alpha: 0.24),
                            homeAccent.withValues(alpha: 0.08),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(13),
                    child: child,
                  ),
                ],
              ),
            ),
          ),
        );
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top row: League pill + Live / Countdown badge
          Row(
            children: [
              Expanded(
                child: Text(
                  fixture.league.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF00E5FF),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              ValueListenableBuilder<DateTime>(
                valueListenable: clockTick,
                builder: (_, now, __) {
                  final text = _formatCountdown(now);
                  final isLiveNow = text == 'LIVE' || fixture.isLive;
                  return Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: isLiveNow
                          ? const Color(0xFFFF3B5C).withValues(alpha: 0.22)
                          : Colors.black.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(
                        color: isLiveNow
                            ? const Color(0xFFFF3B5C)
                            : Colors.white.withValues(alpha: 0.16),
                      ),
                    ),
                    child: Text(
                      text,
                      style: TextStyle(
                        color: isLiveNow
                            ? const Color(0xFFFF6B81)
                            : Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),

          const Spacer(),

          // Teams & Scores Row
          Row(
            children: [
              Expanded(
                child: _TeamPosterColumn(
                  name: fixture.awayTeam,
                  badge: fixture.awayBadge,
                  record: fixture.awayRecord,
                  accent: awayAccent,
                  alternate: awayAlt,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Column(
                  children: [
                    if (fixture.awayScore.isNotEmpty ||
                        fixture.homeScore.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: fixture.isLive
                                ? const Color(0xFFFF3B5C).withValues(alpha: 0.8)
                                : Colors.white.withValues(alpha: 0.22),
                          ),
                        ),
                        child: Text(
                          '${fixture.awayScore} - ${fixture.homeScore}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.22),
                          ),
                        ),
                        child: const Text(
                          'VS',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.0,
                          ),
                        ),
                      ),
                    const SizedBox(height: 5),
                    Text(
                      fixture.periodClock,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _TeamPosterColumn(
                  name: fixture.homeTeam,
                  badge: fixture.homeBadge,
                  record: fixture.homeRecord,
                  accent: homeAccent,
                  alternate: homeAlt,
                ),
              ),
            ],
          ),

          const Spacer(),

          // Venue / session hint when available
          if (fixture.venue.isNotEmpty) ...[
            Row(
              children: [
                Icon(
                  Icons.location_on_outlined,
                  size: 12,
                  color: Colors.white.withValues(alpha: 0.48),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    fixture.venue,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.56),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
          ],

          // Bottom row: Crisp Broadcaster Logo Badges + Chevron
          Row(
            children: [
              Expanded(
                child: fixture.broadcastNetworks.isNotEmpty
                    ? Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        children: [
                          for (final net in fixture.broadcastNetworks.take(3))
                            BroadcasterLogoBadge(network: net, compact: true),
                        ],
                      )
                    : Row(
                        children: [
                          Icon(
                            Icons.live_tv_rounded,
                            size: 13,
                            color: Colors.white.withValues(alpha: 0.55),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              fixture.broadcastHint.isNotEmpty
                                  ? fixture.broadcastHint
                                  : 'Stats, Standings & Live Channels',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.6),
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
              const SizedBox(width: 6),
              const Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: Color(0xFF00E5FF),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class FloxSportsHubScreenStateColors {
  static const Color cardBg = Color(0xFF101829);
}

class _TeamPosterColumn extends StatelessWidget {
  final String name;
  final String badge;
  final String record;
  final Color accent;
  final Color alternate;

  const _TeamPosterColumn({
    required this.name,
    required this.badge,
    required this.record,
    required this.accent,
    required this.alternate,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TeamLogoWidget(
          logoUrl: badge,
          teamName: name,
          accentColor: accent,
          alternateColor: alternate,
          size: 64,
          padding: 7,
        ),
        const SizedBox(height: 6),
        Text(
          name,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
          ),
        ),
        if (record.isNotEmpty) ...[
          const SizedBox(height: 3),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.42),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: accent.withValues(alpha: 0.35)),
            ),
            child: Text(
              record,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.8),
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
