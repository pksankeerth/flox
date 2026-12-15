import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'flox_media_engine.dart';
import 'iptv_ingestion.dart';
import 'player_screen.dart';
import 'services/flox_nav_shell.dart';
import 'services/sports_service.dart';
import 'tv_focus.dart';
import 'widgets/live_clock_widget.dart';
import 'widgets/team_logo_widget.dart';

class SportsMatchDetailScreen extends StatefulWidget {
  final SportsFixture fixture;

  const SportsMatchDetailScreen({
    super.key,
    required this.fixture,
  });

  @override
  State<SportsMatchDetailScreen> createState() =>
      _SportsMatchDetailScreenState();
}

class _SportsMatchDetailScreenState extends State<SportsMatchDetailScreen> {
  static const Color _bg = Color(0xFF070A12);
  static const Color _cardBg = Color(0xFF0E1526);
  static const Color _accentCyan = Color(0xFF00E5FF);
  static const Color _accentPink = Color(0xFFFF4D8D);
  static const Color _accentGreen = Color(0xFF22C55E);

  SportsMatchDetailData? _detail;
  bool _loadingDetails = true;

  bool _verifyingChannels = true;
  List<VerifiedIptvChannel> _verifiedChannels = const [];
  int _rosterTab = 0; // 0 = away, 1 = home

  Timer? _countdownTimer;
  DateTime _now = DateTime.now();

  final FocusNode _backFocus = FocusNode(debugLabel: 'match_detail_back');
  final FocusNode _recheckFocus = FocusNode(debugLabel: 'match_detail_recheck');
  final FocusNode _firstChannelFocus =
      FocusNode(debugLabel: 'match_detail_first_channel');

  @override
  void initState() {
    super.initState();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _now = DateTime.now());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _backFocus.canRequestFocus) {
        _backFocus.requestFocus();
      }
    });
    _loadDetailsAndVerifyChannels();
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _backFocus.dispose();
    _recheckFocus.dispose();
    _firstChannelFocus.dispose();
    super.dispose();
  }

  Future<void> _loadDetailsAndVerifyChannels() async {
    setState(() {
      _loadingDetails = true;
      _verifyingChannels = true;
    });

    final detail =
        await FloxSportsService.instance.fetchMatchDetails(widget.fixture);
    if (!mounted) return;
    setState(() {
      _detail = detail;
      _loadingDetails = false;
    });

    await _runChannelVerification(
      extraNetworks: detail.broadcastNetworks,
    );
  }

  Future<void> _runChannelVerification({
    List<String> extraNetworks = const [],
  }) async {
    if (mounted) {
      setState(() => _verifyingChannels = true);
    }
    final verified =
        await FloxSportsService.instance.verifyLiveChannelsForFixture(
      widget.fixture,
      extraBroadcastNetworks: extraNetworks.isNotEmpty
          ? extraNetworks
          : (_detail?.broadcastNetworks ?? const []),
    );
    if (!mounted) return;
    setState(() {
      _verifiedChannels = verified;
      _verifyingChannels = false;
    });
  }

  Color _parseTeamColor(String hex, Color fallback) {
    final clean = hex.replaceAll('#', '').trim();
    if (clean.length == 6) {
      final val = int.tryParse('FF$clean', radix: 16);
      if (val != null) return Color(val);
    }
    return fallback;
  }

  String _formatCountdownOrStatus() {
    final f = widget.fixture;
    if (f.isLive) return 'LIVE NOW';
    if (f.isFinal) return 'FINAL';
    if (f.kickoffMs <= 0) return f.periodClock;
    final kickoff = DateTime.fromMillisecondsSinceEpoch(f.kickoffMs).toLocal();
    final diff = kickoff.difference(_now);
    if (diff.isNegative || diff.inSeconds <= 0) {
      return 'LIVE';
    }
    if (diff.inSeconds <= 10) {
      return 'STARTS IN ${diff.inSeconds}s';
    }
    if (diff.inHours >= 24) {
      final days = diff.inDays;
      final remHours = diff.inHours % 24;
      return '${days}d ${remHours}h';
    }
    final hh = diff.inHours.toString().padLeft(2, '0');
    final mm = (diff.inMinutes % 60).toString().padLeft(2, '0');
    final ss = (diff.inSeconds % 60).toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  void _launchChannel(VerifiedIptvChannel item) {
    final ch = item.channel;
    final entries = _verifiedChannels.map((e) => e.channel).toList();
    final queue = entries.map((e) => e.streamUrl).toList();
    final ids = entries.map((e) => e.id).toList();
    final titles = entries.map((e) => e.name).toList();
    final subs = _verifiedChannels
        .map((e) => e.epgProgramTitle.isNotEmpty
            ? e.epgProgramTitle
            : '${widget.fixture.awayTeam} vs ${widget.fixture.homeTeam}')
        .toList();
    final backupCandidate = _verifiedChannels
        .map((e) => e.channel)
        .cast<IptvChannelEntry?>()
        .firstWhere(
          (c) => c != null && c.id != ch.id && c.streamUrl.trim() != ch.streamUrl.trim(),
          orElse: () => null,
        );
    final auth = FloxIptvIngestionService.extractUrlAuthAndHeaders(
      ch.streamUrl,
      customHeader: ch.customHeader,
      useStreamHeaders: true,
    );
    final playbackHeaders = FloxPlayerService.buildPlaybackHeaders(
      headers: auth.headers,
      customHeader: ch.customHeader,
    );
    final backupHeaders = backupCandidate != null
        ? FloxPlayerService.buildPlaybackHeaders(
            customHeader: backupCandidate.customHeader,
          )
        : const <String, String>{};

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxPlayerScreen(
          title: ch.name,
          subtitle: item.epgProgramTitle.isNotEmpty
              ? item.epgProgramTitle
              : '${widget.fixture.awayTeam} vs ${widget.fixture.homeTeam}',
          streamUrl: ch.streamUrl,
          isLive: true,
          mediaId: ch.id,
          mediaType: 'iptv',
          sources: queue,
          channelQueue: queue,
          channelIds: ids,
          channelTitles: titles,
          channelSubtitles: subs,
          customHeader: ch.customHeader,
          httpHeaders: playbackHeaders,
          fallbackStreamUrl: backupCandidate?.streamUrl,
          fallbackHttpHeaders: backupHeaders,
          iptvChannel: ch,
          channelEntries: entries,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.fixture;
    final awayColor = _parseTeamColor(f.awayColor, _accentCyan);
    final homeColor = _parseTeamColor(f.homeColor, _accentPink);
    final awayAltColor = _parseTeamColor(f.awayAlternateColor, awayColor);
    final homeAltColor = _parseTeamColor(f.homeAlternateColor, homeColor);
    final networks = <String>{
      ...f.broadcastNetworks,
      ...?_detail?.broadcastNetworks,
    }.toList();

    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
          Navigator.of(context).maybePop();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Scaffold(
        backgroundColor: _bg,
        body: SafeArea(
          child: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: Column(
            children: [
              // Top Navigation Bar
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                child: Row(
                  children: [
                    FloxTvFocusable(
                      focusNode: _backFocus,
                      autofocus: true,
                      onTap: () => Navigator.of(context).maybePop(),
                      onKeyEvent: (_, event) {
                        if (event is KeyDownEvent &&
                            event.logicalKey == LogicalKeyboardKey.arrowDown) {
                          if (_verifiedChannels.isNotEmpty &&
                              _firstChannelFocus.canRequestFocus) {
                            _firstChannelFocus.requestFocus();
                            return KeyEventResult.handled;
                          }
                          if (_recheckFocus.canRequestFocus) {
                            _recheckFocus.requestFocus();
                            return KeyEventResult.handled;
                          }
                        }
                        return KeyEventResult.ignored;
                      },
                      borderRadius: BorderRadius.circular(10),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 9),
                      idleFillColor: Colors.white.withValues(alpha: 0.06),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.arrow_back_rounded,
                              color: Colors.white, size: 18),
                          SizedBox(width: 8),
                          Text(
                            'Sports HUB',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    FloxMenuHeaderButton(
                      onMoveDown: () {
                        if (_verifiedChannels.isNotEmpty &&
                            _firstChannelFocus.canRequestFocus) {
                          _firstChannelFocus.requestFocus();
                        }
                      },
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        '${f.league} • ${f.awayTeam} vs ${f.homeTeam}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.85),
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    const LiveClockWidget(compact: true),
                  ],
                ),
              ),

              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Hero Matchup Banner
                      _buildHeroBanner(
                        f,
                        awayColor,
                        homeColor,
                        awayAltColor,
                        homeAltColor,
                        networks,
                      ),
                      const SizedBox(height: 20),

                      // Pre-Verified Live IPTV Channels Gate
                      _buildLiveChannelVerificationSection(),
                      const SizedBox(height: 22),

                      // Team Comparison Stats & Points-Table Standings
                      if (_loadingDetails)
                        _buildLoadingCard('Loading match stats, standings & rosters...')
                      else ...[
                        if (_detail != null && _detail!.teamStats.isNotEmpty) ...[
                          _buildTeamStatsSection(_detail!.teamStats),
                          const SizedBox(height: 22),
                        ],
                        if (_detail != null && _detail!.standings.isNotEmpty) ...[
                          _buildStandingsSection(_detail!),
                          const SizedBox(height: 22),
                        ],
                        _buildRosterSection(),
                      ],
                    ],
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

  Widget _buildHeroBanner(
    SportsFixture f,
    Color awayColor,
    Color homeColor,
    Color awayAltColor,
    Color homeAltColor,
    List<String> networks,
  ) {
    final countdown = _formatCountdownOrStatus();
    final venue =
        (_detail?.venue.isNotEmpty ?? false) ? _detail!.venue : f.venue;
    final statusText = (_detail?.statusDetail.isNotEmpty ?? false)
        ? _detail!.statusDetail
        : f.periodClock;
    final hasScore = f.awayScore.isNotEmpty || f.homeScore.isNotEmpty;

    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        decoration: BoxDecoration(
          color: _cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: f.isLive
                ? const Color(0xFFFF3B5C).withValues(alpha: 0.75)
                : _accentCyan.withValues(alpha: 0.35),
            width: 1.4,
          ),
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
                      awayColor.withValues(alpha: 0.25),
                      _cardBg,
                      homeColor.withValues(alpha: 0.25),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: -50,
              top: -20,
              width: 260,
              height: 260,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      awayAltColor.withValues(alpha: 0.26),
                      awayColor.withValues(alpha: 0.1),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              right: -50,
              bottom: -20,
              width: 260,
              height: 260,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      homeAltColor.withValues(alpha: 0.26),
                      homeColor.withValues(alpha: 0.1),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          f.league.toUpperCase(),
                          style: const TextStyle(
                            color: _accentCyan,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 5),
                        decoration: BoxDecoration(
                          color: f.isLive
                              ? const Color(0xFFFF3B5C).withValues(alpha: 0.22)
                              : Colors.black.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(
                            color: f.isLive
                                ? const Color(0xFFFF3B5C)
                                : _accentCyan.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          countdown,
                          style: TextStyle(
                            color: f.isLive
                                ? const Color(0xFFFF6B81)
                                : Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: _buildTeamHeroColumn(
                          name: f.awayTeam,
                          badge: (_detail?.resolvedAwayBadge.isNotEmpty ?? false)
                              ? _detail!.resolvedAwayBadge
                              : f.awayBadge,
                          record: f.awayRecord,
                          score: f.awayScore,
                          accent: awayColor,
                          alternate: awayAltColor,
                          label: 'AWAY',
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 7),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: f.isLive
                                      ? const Color(0xFFFF3B5C)
                                          .withValues(alpha: 0.85)
                                      : Colors.white.withValues(alpha: 0.24),
                                  width: 1.3,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: (f.isLive
                                            ? const Color(0xFFFF3B5C)
                                            : _accentCyan)
                                        .withValues(alpha: 0.2),
                                    blurRadius: 12,
                                  ),
                                ],
                              ),
                              child: Text(
                                hasScore
                                    ? '${f.awayScore} - ${f.homeScore}'
                                    : (f.isLive || f.isFinal ? 'VS' : 'VS'),
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: hasScore ? 20 : 15,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: hasScore ? 0.5 : 1.4,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              statusText,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.78),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: _buildTeamHeroColumn(
                          name: f.homeTeam,
                          badge: (_detail?.resolvedHomeBadge.isNotEmpty ?? false)
                              ? _detail!.resolvedHomeBadge
                              : f.homeBadge,
                          record: f.homeRecord,
                          score: f.homeScore,
                          accent: homeColor,
                          alternate: homeAltColor,
                          label: 'HOME',
                        ),
                      ),
                    ],
                  ),
                  if (venue.isNotEmpty ||
                      networks.isNotEmpty ||
                      (_detail?.tossInfo.isNotEmpty ?? false) ||
                      (_detail?.sessionInfo.isNotEmpty ?? false)) ...[
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (venue.isNotEmpty)
                          _infoChip(Icons.location_on_outlined, venue),
                        if (_detail?.tossInfo.isNotEmpty ?? false)
                          _infoChip(Icons.toll_rounded, _detail!.tossInfo),
                        if (_detail?.sessionInfo.isNotEmpty ?? false)
                          _infoChip(Icons.schedule_rounded, _detail!.sessionInfo),
                        for (final net in networks.take(5))
                          BroadcasterLogoBadge(network: net, compact: false),
                      ],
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

  Widget _infoChip(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: _accentCyan),
          const SizedBox(width: 6),
          Text(
            text,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTeamHeroColumn({
    required String name,
    required String badge,
    required String record,
    required String score,
    required Color accent,
    required Color alternate,
    required String label,
  }) {
    return Column(
      children: [
        TeamLogoWidget(
          logoUrl: badge,
          teamName: name,
          accentColor: accent,
          alternateColor: alternate,
          size: 92,
          padding: 10,
        ),
        const SizedBox(height: 10),
        Text(
          name,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 5),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: accent.withValues(alpha: 0.4)),
          ),
          child: Text(
            record.isNotEmpty ? '$label • $record' : label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.82),
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (score.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            score,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.w900,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildLiveChannelVerificationSection() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.verified_user_rounded,
                  color: _accentGreen, size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Verified Live IPTV Channels',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              FloxTvFocusable(
                focusNode: _recheckFocus,
                onTap: _verifyingChannels ? null : () => _runChannelVerification(),
                onKeyEvent: (_, event) {
                  if (event is KeyDownEvent &&
                      event.logicalKey == LogicalKeyboardKey.arrowDown &&
                      _verifiedChannels.isNotEmpty &&
                      _firstChannelFocus.canRequestFocus) {
                    _firstChannelFocus.requestFocus();
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                borderRadius: BorderRadius.circular(8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                idleFillColor: Colors.white.withValues(alpha: 0.06),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.refresh_rounded,
                      size: 15,
                      color: _verifyingChannels
                          ? Colors.white38
                          : _accentCyan,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Re-check',
                      style: TextStyle(
                        color: _verifyingChannels
                            ? Colors.white38
                            : Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (_verifyingChannels)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _accentCyan.withValues(alpha: 0.25)),
              ),
              child: const Row(
                children: [
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: _accentCyan,
                    ),
                  ),
                  SizedBox(width: 12),
                  Text(
                    'Checking live IPTV channels...',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            )
          else if (_verifiedChannels.isEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.28),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              ),
              child: Row(
                children: [
                  Icon(Icons.tv_off_rounded,
                      color: Colors.white.withValues(alpha: 0.5), size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'No verified live IPTV stream found for this fixture right now.',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.78),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            FocusTraversalGroup(
              policy: OrderedTraversalPolicy(),
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                children: List.generate(_verifiedChannels.length, (idx) {
                  final item = _verifiedChannels[idx];
                  final ch = item.channel;
                  return FocusTraversalOrder(
                    order: NumericFocusOrder(idx.toDouble()),
                    child: SizedBox(
                      width: 310,
                      child: FloxTvFocusable(
                        focusNode: idx == 0 ? _firstChannelFocus : null,
                        onTap: () => _launchChannel(item),
                        borderRadius: BorderRadius.circular(12),
                        padding: const EdgeInsets.all(12),
                        idleFillColor: const Color(0xFF131D33),
                        focusFillColor: const Color(0xFF1A2947),
                        focusBorderColor: _accentGreen,
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.4),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: ch.backdropUrl.isNotEmpty
                                  ? Image.network(
                                      ch.backdropUrl,
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, __, ___) => const Icon(
                                        Icons.live_tv_rounded,
                                        color: _accentCyan,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.live_tv_rounded,
                                      color: _accentCyan,
                                    ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    ch.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    item.epgProgramTitle.isNotEmpty
                                    ? item.epgProgramTitle
                                    : item.matchReason,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.72),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: _accentGreen.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: _accentGreen.withValues(alpha: 0.6),
                                  ),
                                ),
                                child: Text(
                                  item.epgMatched
                                      ? 'VERIFIED LIVE • EPG MATCH'
                                      : 'VERIFIED LIVE STREAM',
                                  style: const TextStyle(
                                    color: _accentGreen,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.play_circle_fill_rounded,
                          color: _accentCyan,
                          size: 28,
                        ),
                      ],
                    ),
                  ),
                ),
                  );
                }),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildLoadingCard(String msg) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              color: _accentCyan,
            ),
          ),
          const SizedBox(width: 12),
          Text(
            msg,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.8),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTeamStatsSection(List<SportsTeamStat> stats) {
    final f = widget.fixture;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.bar_chart_rounded, color: _accentCyan, size: 20),
              const SizedBox(width: 8),
              const Text(
                'Team Comparison Stats',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              Text(
                '${f.awayTeam}  vs  ${f.homeTeam}',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.65),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ...stats.map((st) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 80,
                    child: Text(
                      st.awayValue,
                      style: const TextStyle(
                        color: _accentCyan,
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      st.label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.78),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 80,
                    child: Text(
                      st.homeValue,
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        color: _accentPink,
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildStandingsSection(SportsMatchDetailData detail) {
    final rows = detail.standings;
    if (rows.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.leaderboard_rounded, color: _accentCyan, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  detail.standingsTitle.isNotEmpty
                      ? detail.standingsTitle
                      : 'Points Table / Standings',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                const SizedBox(
                  width: 28,
                  child: Text('#', style: TextStyle(color: Colors.white54, fontSize: 11.5, fontWeight: FontWeight.w800)),
                ),
                const Expanded(
                  child: Text('TEAM', style: TextStyle(color: Colors.white54, fontSize: 11.5, fontWeight: FontWeight.w800)),
                ),
                for (final col in const ['P', 'W', 'L', 'PTS', 'DIFF'])
                  SizedBox(
                    width: col == 'DIFF' ? 54 : 40,
                    child: Text(
                      col,
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          ...rows.take(14).map((r) {
            return Container(
              margin: const EdgeInsets.only(top: 3),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: r.isHighlighted
                    ? _accentCyan.withValues(alpha: 0.14)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                border: r.isHighlighted
                    ? Border.all(color: _accentCyan.withValues(alpha: 0.5))
                    : null,
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 28,
                    child: Text(
                      '${r.rank}',
                      style: TextStyle(
                        color: r.isHighlighted ? _accentCyan : Colors.white70,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Row(
                      children: [
                        if (r.teamBadge.isNotEmpty) ...[
                          TeamLogoWidget(
                            logoUrl: r.teamBadge,
                            teamName: r.teamName,
                            accentColor: r.isHighlighted ? _accentCyan : Colors.white38,
                            size: 20,
                            padding: 2,
                            showGlow: false,
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: Text(
                            r.teamName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: r.isHighlighted ? FontWeight.w900 : FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final val in [
                    (text: r.played, w: 40.0, bold: false),
                    (text: r.won, w: 40.0, bold: false),
                    (text: r.lost, w: 40.0, bold: false),
                    (text: r.points, w: 40.0, bold: true),
                    (text: r.nrrOrDiff, w: 54.0, bold: false),
                  ])
                    SizedBox(
                      width: val.w,
                      child: Text(
                        val.text,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          color: val.bold
                              ? (r.isHighlighted ? _accentCyan : Colors.white)
                              : Colors.white70,
                          fontSize: 12,
                          fontWeight: val.bold ? FontWeight.w900 : FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildRosterSection() {
    final awayRoster = _detail?.awayRoster ?? const [];
    final homeRoster = _detail?.homeRoster ?? const [];
    final activeRoster = _rosterTab == 0 ? awayRoster : homeRoster;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.groups_rounded, color: _accentCyan, size: 20),
                  SizedBox(width: 8),
                  Text(
                    'Team Rosters & Players',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 12),
              _rosterTabButton(
                label: '${widget.fixture.awayTeam} (${awayRoster.length})',
                selected: _rosterTab == 0,
                onTap: () => setState(() => _rosterTab = 0),
              ),
              _rosterTabButton(
                label: '${widget.fixture.homeTeam} (${homeRoster.length})',
                selected: _rosterTab == 1,
                onTap: () => setState(() => _rosterTab = 1),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (activeRoster.isEmpty)
            Text(
              'Roster data is not published by ESPN for this fixture yet.',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.65),
                fontSize: 13,
              ),
            )
          else
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: activeRoster.map((p) {
                return Container(
                  width: 250,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(10),
                    border:
                        Border.all(color: Colors.white.withValues(alpha: 0.08)),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: Colors.white.withValues(alpha: 0.08),
                        backgroundImage: p.headshotUrl.isNotEmpty
                            ? NetworkImage(p.headshotUrl)
                            : null,
                        child: p.headshotUrl.isEmpty
                            ? Text(
                                p.jersey.isNotEmpty ? '#${p.jersey}' : 'P',
                                style: const TextStyle(
                                  color: _accentCyan,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              )
                            : null,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.jersey.isNotEmpty
                                  ? '#${p.jersey} ${p.name}'
                                  : p.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              [
                                if (p.position.isNotEmpty) p.position,
                                if (p.detail.isNotEmpty) p.detail,
                              ].join(' • '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.65),
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  Widget _rosterTabButton({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return FloxTvFocusable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      idleFillColor: selected
          ? _accentCyan.withValues(alpha: 0.18)
          : Colors.white.withValues(alpha: 0.05),
      idleBorderColor: selected
          ? _accentCyan.withValues(alpha: 0.7)
          : Colors.white.withValues(alpha: 0.12),
      child: Text(
        label,
        style: TextStyle(
          color: selected ? _accentCyan : Colors.white.withValues(alpha: 0.8),
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
