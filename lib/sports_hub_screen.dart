import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'flox_typography.dart';
import 'iptv_screen.dart';
import 'services/sports_service.dart';
import 'tv_focus.dart';

export 'services/sports_service.dart' show SportsFixture, FloxSportsService;

class FloxSportsHubScreen extends StatefulWidget {
  final VoidCallback? onBackToChannels;

  const FloxSportsHubScreen({super.key, this.onBackToChannels});

  @override
  State<FloxSportsHubScreen> createState() => _FloxSportsHubScreenState();
}

class _FloxSportsHubScreenState extends State<FloxSportsHubScreen> {
  static const Color _bg = Color(0xFF070A12);
  static const Color _accentCyan = Color(0xFF00E5FF);
  static const Color _accentPink = Color(0xFFFF4D8D);

  static const List<({String id, String label})> _dateTabs = [
    (id: 'live', label: 'Live Now'),
    (id: 'today', label: 'Today'),
    (id: 'tomorrow', label: 'Tomorrow'),
    (id: 'upcoming', label: 'Upcoming'),
  ];

  static const List<String> _sportFilters = [
    'All Sports',
    'Cricket',
    'Football',
    'NFL',
    'NBA',
    'Tennis',
    'Motorsport',
  ];

  String _selectedBucket = 'live';
  String _selectedSport = 'All Sports';
  bool _isRefreshing = false;
  bool _resolvingChannel = false;
  int _resolveToken = 0;
  String _resolvingLabel = 'Finding live broadcast channel...';
  String _lastUpdatedLabel = '';
  String _statusBanner = '';
  List<SportsFixture> _fixtures = const [];
  Timer? _refreshTimer;

  final FocusNode _firstTabFocus = FocusNode(debugLabel: 'sports_first_tab');
  final FocusNode _overlayBackFocus =
      FocusNode(debugLabel: 'sports_overlay_back');

  @override
  void initState() {
    super.initState();
    _loadFromCacheThenRefresh();
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) => _refreshScoreboards(silent: true),
    );
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _firstTabFocus.dispose();
    _overlayBackFocus.dispose();
    super.dispose();
  }

  Future<void> _loadFromCacheThenRefresh() async {
    await _queryCachedFixtures();
    await _refreshScoreboards();
  }

  Future<void> _queryCachedFixtures() async {
    final list = await FloxSportsService.instance.queryCachedFixtures(
      dateBucket: _selectedBucket,
      sport: _selectedSport,
    );
    if (!mounted) return;
    setState(() => _fixtures = list);
  }

  Future<void> _refreshScoreboards({bool silent = false}) async {
    if (_isRefreshing) return;
    if (!silent && mounted) {
      setState(() => _isRefreshing = true);
    }

    try {
      final total = await FloxSportsService.instance.refreshAllFixtures();
      await _queryCachedFixtures();
      if (mounted) {
        final now = DateTime.now();
        final hh = now.hour.toString().padLeft(2, '0');
        final mm = now.minute.toString().padLeft(2, '0');
        setState(() {
          _lastUpdatedLabel = 'Updated $hh:$mm';
          _statusBanner = total == 0 && _fixtures.isEmpty
              ? 'No scheduled matches returned right now. Pull Refresh or check connection.'
              : '';
        });
      }
    } catch (e) {
      if (mounted && !silent) {
        setState(() => _statusBanner = 'Scoreboard update note: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isRefreshing = false);
      }
    }
  }

  void _cancelChannelResolve() {
    _resolveToken++;
    if (mounted) {
      setState(() => _resolvingChannel = false);
    }
  }

  Future<void> _watchLiveMatch(SportsFixture match) async {
    final token = ++_resolveToken;
    setState(() {
      _resolvingChannel = true;
      _resolvingLabel =
          'Finding live broadcast channel for ${match.awayTeam} vs ${match.homeTeam}...';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _resolvingChannel && _overlayBackFocus.canRequestFocus) {
        _overlayBackFocus.requestFocus();
      }
    });

    IptvChannelEntry? matched;
    bool timedOut = false;
    try {
      matched = await FloxSportsService.instance
          .resolveBestLiveChannelForFixture(match)
          .timeout(
        const Duration(seconds: 6),
        onTimeout: () {
          timedOut = true;
          return null;
        },
      );
    } catch (_) {
      matched = null;
    }

    if (!mounted || token != _resolveToken) return;
    setState(() => _resolvingChannel = false);

    if (matched == null) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF101726),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: _accentCyan.withValues(alpha: 0.5)),
          ),
          title: Text(
            timedOut
                ? 'Channel Lookup Timed Out'
                : 'No Matching Sports Channel Found',
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.w800),
          ),
          content: Text(
            timedOut
                ? 'Could not locate a live channel within 6 seconds. You can browse Sports channels directly in Live TV.'
                : 'No synced IPTV sports channel matched "${match.awayTeam} vs ${match.homeTeam}" (${match.league}). Open Live TV to browse or sync your playlist.',
            style: const TextStyle(color: Colors.white70, fontSize: 13.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text(
                'Close',
                style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700),
              ),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                Navigator.of(context, rootNavigator: true).push(
                  MaterialPageRoute(
                    builder: (navCtx) => FloxIptvScreen(
                      initialTabIndex: 1,
                      onBackToChannels: () {
                        if (Navigator.of(navCtx).canPop()) {
                          Navigator.of(navCtx).pop();
                        }
                      },
                    ),
                  ),
                );
              },
              child: const Text(
                'Open Live TV',
                style: TextStyle(color: _accentCyan, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      );
      return;
    }

    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(
        builder: (navCtx) => FloxIptvScreen(
          initialTabIndex: 1,
          initialChannel: matched,
          onBackToChannels: () {
            if (Navigator.of(navCtx).canPop()) {
              Navigator.of(navCtx).pop();
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          if (_resolvingChannel) {
            _cancelChannelResolve();
          } else {
            widget.onBackToChannels?.call();
          }
        }
      },
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
            if (_resolvingChannel) {
              _cancelChannelResolve();
            } else {
              widget.onBackToChannels?.call();
            }
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Scaffold(
          backgroundColor: _bg,
          body: Stack(
            children: [
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(32, 24, 32, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header
                      Row(
                        children: [
                          if (widget.onBackToChannels != null)
                            const SizedBox(width: 58),
                          _SportsHubPill(
                            icon: Icons.arrow_back_rounded,
                            label: 'Back',
                            onTap: () => widget.onBackToChannels?.call(),
                          ),
                          const SizedBox(width: 16),
                          const Icon(Icons.sports_rounded,
                              color: _accentCyan, size: 24),
                          const SizedBox(width: 10),
                          const Text(
                            'FLOX Sports Hub',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.screenTitleSize,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: const Color(0xEB141923),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                  color: _accentCyan.withValues(alpha: 0.45)),
                            ),
                            child: const Text(
                              'Live & Upcoming Match Center',
                              style: TextStyle(
                                color: _accentCyan,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const Spacer(),
                          if (_lastUpdatedLabel.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(right: 12),
                              child: Text(
                                _lastUpdatedLabel,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          _SportsHubPill(
                            icon: Icons.refresh_rounded,
                            label: _isRefreshing ? 'Syncing...' : 'Refresh',
                            onTap: () => _refreshScoreboards(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Date Tabs: Live Now | Today | Tomorrow | Upcoming
                      FocusTraversalGroup(
                        policy: OrderedTraversalPolicy(),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (int i = 0; i < _dateTabs.length; i++) ...[
                                if (i > 0) const SizedBox(width: 10),
                                _SportsHubPill(
                                  focusNode: i == 0 ? _firstTabFocus : null,
                                  autofocus: i == 0,
                                  icon: _dateTabs[i].id == 'live'
                                      ? Icons.sensors_rounded
                                      : Icons.calendar_today_rounded,
                                  label: _dateTabs[i].label,
                                  selected: _selectedBucket == _dateTabs[i].id,
                                  accentColor: _dateTabs[i].id == 'live'
                                      ? _accentPink
                                      : _accentCyan,
                                  onTap: () {
                                    setState(
                                        () => _selectedBucket = _dateTabs[i].id);
                                    _queryCachedFixtures();
                                  },
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Sport Pills: All Sports | Cricket | Football | NFL | NBA | Tennis | Motorsport
                      FocusTraversalGroup(
                        policy: OrderedTraversalPolicy(),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (int i = 0; i < _sportFilters.length; i++) ...[
                                if (i > 0) const SizedBox(width: 8),
                                _SportsHubPill(
                                  compact: true,
                                  label: _sportFilters[i],
                                  selected: _selectedSport == _sportFilters[i],
                                  onTap: () {
                                    setState(() =>
                                        _selectedSport = _sportFilters[i]);
                                    _queryCachedFixtures();
                                  },
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),

                      if (_isRefreshing)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 10),
                          child: LinearProgressIndicator(
                            color: _accentCyan,
                            backgroundColor: Colors.white12,
                          ),
                        ),

                      // Match Cards Grid
                      Expanded(
                        child: _fixtures.isEmpty
                            ? Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.scoreboard_outlined,
                                      size: 46,
                                      color: _accentCyan.withValues(alpha: 0.7),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      _isRefreshing
                                          ? 'Fetching live scoreboards & schedules...'
                                          : (_statusBanner.isNotEmpty
                                              ? _statusBanner
                                              : 'No ${_selectedSport == 'All Sports' ? '' : '$_selectedSport '}matches in "${_dateTabs.firstWhere((t) => t.id == _selectedBucket).label}".'),
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : GridView.builder(
                                clipBehavior: Clip.none,
                                padding:
                                    const EdgeInsets.only(top: 4, bottom: 20),
                                gridDelegate:
                                    const SliverGridDelegateWithMaxCrossAxisExtent(
                                  maxCrossAxisExtent: 430,
                                  mainAxisExtent: 208,
                                  mainAxisSpacing: 14,
                                  crossAxisSpacing: 14,
                                ),
                                itemCount: _fixtures.length,
                                itemBuilder: (context, idx) {
                                  final match = _fixtures[idx];
                                  return _SportsMatchCard(
                                    match: match,
                                    onWatchLive: () => _watchLiveMatch(match),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              ),

              // Non-trapping Channel Lookup Transition Overlay (6s max timeout + visible Back)
              if (_resolvingChannel)
                Positioned.fill(
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.86),
                    child: SafeArea(
                      child: Stack(
                        children: [
                          Positioned(
                            top: 24,
                            left: 32,
                            child: _SportsHubPill(
                              focusNode: _overlayBackFocus,
                              autofocus: true,
                              icon: Icons.arrow_back_rounded,
                              label: 'Back',
                              onTap: _cancelChannelResolve,
                            ),
                          ),
                          Center(
                            child: Container(
                              constraints: const BoxConstraints(maxWidth: 460),
                              padding: const EdgeInsets.all(24),
                              decoration: BoxDecoration(
                                color: const Color(0xFF101726),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: _accentCyan.withValues(alpha: 0.6),
                                  width: 1.5,
                                ),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const SizedBox(
                                    width: 34,
                                    height: 34,
                                    child: CircularProgressIndicator(
                                      color: _accentCyan,
                                      strokeWidth: 3,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    _resolvingLabel,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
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
            ],
          ),
        ),
      ),
    );
  }
}

class _SportsMatchCard extends StatefulWidget {
  final SportsFixture match;
  final VoidCallback onWatchLive;

  const _SportsMatchCard({
    required this.match,
    required this.onWatchLive,
  });

  @override
  State<_SportsMatchCard> createState() => _SportsMatchCardState();
}

class _SportsMatchCardState extends State<_SportsMatchCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final m = widget.match;
    final kickoffLocal = m.kickoffMs > 0
        ? DateTime.fromMillisecondsSinceEpoch(m.kickoffMs).toLocal()
        : null;
    final localTimeText = kickoffLocal != null
        ? '${kickoffLocal.hour.toString().padLeft(2, '0')}:${kickoffLocal.minute.toString().padLeft(2, '0')}'
        : '';

    return FloxTvFocusable(
      onFocusChange: (f) => setState(() => _focused = f),
      onTap: widget.onWatchLive,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 110),
        scale: _focused ? 1.03 : 1.0,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _focused ? const Color(0xFF1A2639) : const Color(0xEB141923),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _focused
                  ? const Color(0xFF00E5FF)
                  : m.isLive
                      ? const Color(0xFFFF4D8D).withValues(alpha: 0.65)
                      : Colors.white24,
              width: _focused ? 2.5 : 1.5,
            ),
            boxShadow: _focused
                ? [
                    BoxShadow(
                      color: const Color(0xFF00E5FF).withValues(alpha: 0.38),
                      blurRadius: 16,
                    ),
                  ]
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // League + Status Row
              Row(
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D1420),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Text(
                        '${m.sport} • ${m.league}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF00E5FF),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: m.isLive
                          ? const Color(0xFF4C0D24)
                          : const Color(0xFF0E1624),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: m.isLive
                            ? const Color(0xFFFF4D8D)
                            : Colors.white24,
                      ),
                    ),
                    child: Text(
                      m.isLive
                          ? '● LIVE • ${m.periodClock}'
                          : (m.periodClock.isNotEmpty
                              ? m.periodClock
                              : localTimeText),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: m.isLive ? const Color(0xFFFF7AA8) : Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Away Team Row
              _TeamScoreRow(
                teamName: m.awayTeam,
                badgeUrl: m.awayBadge,
                score: m.awayScore,
                isLive: m.isLive,
              ),
              const SizedBox(height: 8),

              // Home Team Row
              _TeamScoreRow(
                teamName: m.homeTeam,
                badgeUrl: m.homeBadge,
                score: m.homeScore,
                isLive: m.isLive,
              ),
              const Spacer(),

              // Watch Live / View Channels Footer Pill
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: _focused
                      ? const Color(0xFF00E5FF)
                      : const Color(0xFF192434),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: _focused
                        ? Colors.white
                        : const Color(0xFF00E5FF).withValues(alpha: 0.6),
                    width: 1.5,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      m.isFinal
                          ? Icons.live_tv_rounded
                          : Icons.play_arrow_rounded,
                      size: 18,
                      color: _focused ? Colors.black : const Color(0xFF00E5FF),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      m.isFinal ? 'View Channels' : 'Watch Live',
                      style: TextStyle(
                        color: _focused ? Colors.black : Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                      ),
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

class _TeamScoreRow extends StatelessWidget {
  final String teamName;
  final String badgeUrl;
  final String score;
  final bool isLive;

  const _TeamScoreRow({
    required this.teamName,
    required this.badgeUrl,
    required this.score,
    required this.isLive,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: const Color(0xFF0D1420),
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: Colors.white12),
          ),
          clipBehavior: Clip.antiAlias,
          child: badgeUrl.isNotEmpty
              ? Image.network(
                  badgeUrl,
                  width: 28,
                  height: 28,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.shield_outlined,
                    size: 16,
                    color: Colors.white70,
                  ),
                )
              : const Icon(
                  Icons.shield_outlined,
                  size: 16,
                  color: Colors.white70,
                ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            teamName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        if (score.isNotEmpty)
          Text(
            score,
            style: TextStyle(
              color: isLive ? const Color(0xFF00E5FF) : Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
      ],
    );
  }
}

class _SportsHubPill extends StatefulWidget {
  final FocusNode? focusNode;
  final bool autofocus;
  final IconData? icon;
  final String label;
  final bool selected;
  final bool compact;
  final Color accentColor;
  final VoidCallback onTap;

  const _SportsHubPill({
    this.focusNode,
    this.autofocus = false,
    this.icon,
    required this.label,
    this.selected = false,
    this.compact = false,
    this.accentColor = const Color(0xFF00E5FF),
    required this.onTap,
  });

  @override
  State<_SportsHubPill> createState() => _SportsHubPillState();
}

class _SportsHubPillState extends State<_SportsHubPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onFocusChange: (f) => setState(() => _focused = f),
      onTap: widget.onTap,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 110),
        scale: _focused ? 1.05 : 1.0,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: EdgeInsets.symmetric(
            horizontal: widget.compact ? 12 : 14,
            vertical: widget.compact ? 6 : 8,
          ),
          decoration: BoxDecoration(
            color: _focused
                ? const Color(0xFF1A2639)
                : widget.selected
                    ? const Color(0xFF192434)
                    : const Color(0xEB141923),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _focused
                  ? const Color(0xFF00E5FF)
                  : widget.selected
                      ? widget.accentColor
                      : Colors.white24,
              width: _focused ? 2.5 : 1.5,
            ),
            boxShadow: _focused
                ? [
                    BoxShadow(
                      color: const Color(0xFF00E5FF).withValues(alpha: 0.45),
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(
                  widget.icon,
                  size: widget.compact ? 14 : 16,
                  color: _focused ? const Color(0xFF00E5FF) : Colors.white,
                ),
                const SizedBox(width: 6),
              ],
              Text(
                widget.label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
