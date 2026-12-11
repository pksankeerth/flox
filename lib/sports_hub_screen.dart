import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'flox_typography.dart';
import 'iptv_ingestion.dart';
import 'iptv_service.dart';
import 'player_screen.dart';
import 'tv_focus.dart';

class SportsFixture {
  final String id;
  final String sport;
  final String league;
  final String homeTeam;
  final String awayTeam;
  final String homeBadge;
  final String awayBadge;
  final String homeScore;
  final String awayScore;
  final String status; // 'live', 'scheduled', 'final'
  final String periodClock;
  final int kickoffMs;
  final String dateBucket; // 'live', 'today', 'tomorrow', 'upcoming'

  const SportsFixture({
    required this.id,
    required this.sport,
    required this.league,
    required this.homeTeam,
    required this.awayTeam,
    required this.homeBadge,
    required this.awayBadge,
    required this.homeScore,
    required this.awayScore,
    required this.status,
    required this.periodClock,
    required this.kickoffMs,
    required this.dateBucket,
  });

  bool get isLive => status == 'live';

  factory SportsFixture.fromSqlRow(Map<String, Object?> r) {
    return SportsFixture(
      id: (r['id'] ?? '').toString(),
      sport: (r['sport'] ?? 'Sports').toString(),
      league: (r['league'] ?? '').toString(),
      homeTeam: (r['home_team'] ?? 'Home').toString(),
      awayTeam: (r['away_team'] ?? 'Away').toString(),
      homeBadge: (r['home_badge'] ?? '').toString(),
      awayBadge: (r['away_badge'] ?? '').toString(),
      homeScore: (r['home_score'] ?? '').toString(),
      awayScore: (r['away_score'] ?? '').toString(),
      status: (r['status'] ?? 'scheduled').toString(),
      periodClock: (r['period_clock'] ?? '').toString(),
      kickoffMs: (r['kickoff_ms'] as int?) ?? 0,
      dateBucket: (r['date_bucket'] ?? 'today').toString(),
    );
  }

  Map<String, Object?> toSqlRow() => {
        'id': id,
        'sport': sport,
        'league': league,
        'home_team': homeTeam,
        'away_team': awayTeam,
        'home_badge': homeBadge,
        'away_badge': awayBadge,
        'home_score': homeScore,
        'away_score': awayScore,
        'status': status,
        'period_clock': periodClock,
        'kickoff_ms': kickoffMs,
        'date_bucket': dateBucket,
        'raw_json': '{}',
      };
}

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
  String _lastUpdatedLabel = '';
  String _statusBanner = '';
  List<SportsFixture> _fixtures = const [];
  Timer? _refreshTimer;
  final FocusNode _firstTabFocus = FocusNode(debugLabel: 'sports_first_tab');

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
    super.dispose();
  }

  Future<void> _loadFromCacheThenRefresh() async {
    await _queryCachedFixtures(autoSwitchIfLiveEmpty: true);
    await _refreshScoreboards();
  }

  Future<void> _queryCachedFixtures({bool autoSwitchIfLiveEmpty = false}) async {
    final rows = await FloxIptvDatabase.instance.querySportsFixtures(
      dateBucket: _selectedBucket,
      sport: _selectedSport,
    );
    var parsed = rows.map(SportsFixture.fromSqlRow).toList();

    if (autoSwitchIfLiveEmpty && _selectedBucket == 'live' && parsed.isEmpty) {
      final todayRows = await FloxIptvDatabase.instance.querySportsFixtures(
        dateBucket: 'today',
        sport: _selectedSport,
      );
      if (todayRows.isNotEmpty) {
        _selectedBucket = 'today';
        parsed = todayRows.map(SportsFixture.fromSqlRow).toList();
      }
    }

    if (!mounted) return;
    setState(() {
      _fixtures = parsed;
    });
  }

  String _fmtDateParam(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y$m$day';
  }

  Future<void> _refreshScoreboards({bool silent = false}) async {
    if (_isRefreshing) return;
    if (!silent && mounted) {
      setState(() => _isRefreshing = true);
    }

    try {
      final now = DateTime.now();
      final todayStr = _fmtDateParam(now);
      final tomorrowStr = _fmtDateParam(now.add(const Duration(days: 1)));
      final day2Str = _fmtDateParam(now.add(const Duration(days: 2)));
      final day3Str = _fmtDateParam(now.add(const Duration(days: 3)));
      final upcomingRange = '$tomorrowStr-$day3Str';

      final feeds = <({String url, String sport, String fallbackLeague})>[
        // NFL
        (
          url:
              'https://site.api.espn.com/apis/site/v2/sports/football/nfl/scoreboard',
          sport: 'NFL',
          fallbackLeague: 'NFL',
        ),
        (
          url:
              'https://site.api.espn.com/apis/site/v2/sports/football/nfl/scoreboard?dates=$upcomingRange',
          sport: 'NFL',
          fallbackLeague: 'NFL',
        ),
        // NBA
        (
          url:
              'https://site.api.espn.com/apis/site/v2/sports/basketball/nba/scoreboard?dates=$todayStr',
          sport: 'NBA',
          fallbackLeague: 'NBA',
        ),
        (
          url:
              'https://site.api.espn.com/apis/site/v2/sports/basketball/nba/scoreboard?dates=$tomorrowStr',
          sport: 'NBA',
          fallbackLeague: 'NBA',
        ),
        (
          url:
              'https://site.api.espn.com/apis/site/v2/sports/basketball/nba/scoreboard?dates=$day2Str',
          sport: 'NBA',
          fallbackLeague: 'NBA',
        ),
        // Football / Soccer (EPL, UCL, La Liga)
        (
          url:
              'https://site.api.espn.com/apis/site/v2/sports/soccer/eng.1/scoreboard?dates=$todayStr-$day3Str',
          sport: 'Football',
          fallbackLeague: 'Premier League',
        ),
        (
          url:
              'https://site.api.espn.com/apis/site/v2/sports/soccer/uefa.champions/scoreboard?dates=$todayStr-$day3Str',
          sport: 'Football',
          fallbackLeague: 'UEFA Champions League',
        ),
        (
          url:
              'https://site.api.espn.com/apis/site/v2/sports/soccer/esp.1/scoreboard?dates=$todayStr-$day3Str',
          sport: 'Football',
          fallbackLeague: 'La Liga',
        ),
        // Tennis (ATP & WTA)
        (
          url:
              'https://site.api.espn.com/apis/site/v2/sports/tennis/atp/scoreboard',
          sport: 'Tennis',
          fallbackLeague: 'ATP Tour',
        ),
        (
          url:
              'https://site.api.espn.com/apis/site/v2/sports/tennis/wta/scoreboard',
          sport: 'Tennis',
          fallbackLeague: 'WTA Tour',
        ),
        // Motorsport (Formula 1)
        (
          url:
              'https://site.api.espn.com/apis/site/v2/sports/racing/f1/scoreboard',
          sport: 'Motorsport',
          fallbackLeague: 'Formula 1',
        ),
        // Cricket (International + T20 Leagues)
        (
          url:
              'https://site.api.espn.com/apis/site/v2/sports/cricket/8676/scoreboard?dates=$todayStr-$day3Str',
          sport: 'Cricket',
          fallbackLeague: 'International Cricket',
        ),
        (
          url:
              'https://site.api.espn.com/apis/site/v2/sports/cricket/8048/scoreboard?dates=$todayStr-$day3Str',
          sport: 'Cricket',
          fallbackLeague: 'Cricket Series',
        ),
      ];

      final client = FloxIptvIngestionService.createClient(
        connectionTimeout: const Duration(seconds: 7),
      );
      final allParsed = <String, SportsFixture>{};
      try {
        await Future.wait(feeds.map((feed) async {
          try {
            final res = kIsWeb
                ? await FloxIptvIngestionService.resilientGet(
                    feed.url,
                    extraHeaders: const {'Accept': 'application/json'},
                    timeout: const Duration(seconds: 8),
                  )
                : await client.get(
                    Uri.parse(feed.url),
                    headers: const {
                      'Accept': 'application/json',
                      'User-Agent': 'Mozilla/5.0 FLOX-TV/1.0',
                    },
                  ).timeout(const Duration(seconds: 8));
            if (res.statusCode != 200 || res.bodyBytes.isEmpty) return;
            final list = _parseEspnScoreboardJson(
              utf8.decode(res.bodyBytes, allowMalformed: true),
              sport: feed.sport,
              fallbackLeague: feed.fallbackLeague,
              localNow: now,
            );
            for (final f in list) {
              allParsed[f.id] = f;
            }
          } catch (_) {}
        }));
      } finally {
        client.close();
      }

      if (allParsed.isNotEmpty) {
        final sqlRows = allParsed.values.map((e) => e.toSqlRow()).toList();
        await FloxIptvDatabase.instance.replaceSportsFixtures(sqlRows);
        await _queryCachedFixtures(autoSwitchIfLiveEmpty: !silent);
      }

      if (mounted) {
        final hh = now.hour.toString().padLeft(2, '0');
        final mm = now.minute.toString().padLeft(2, '0');
        setState(() {
          _lastUpdatedLabel = 'Updated $hh:$mm';
          _statusBanner = allParsed.isEmpty && _fixtures.isEmpty
              ? 'No scheduled matches returned right now. Pull Refresh or check connection.'
              : '';
        });
      }
    } catch (e) {
      if (mounted && !silent) {
        setState(() {
          _statusBanner = 'Scoreboard update note: $e';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isRefreshing = false);
      }
    }
  }

  List<SportsFixture> _parseEspnScoreboardJson(
    String rawJson, {
    required String sport,
    required String fallbackLeague,
    required DateTime localNow,
  }) {
    final out = <SportsFixture>[];
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return out;

      final leagues = decoded['leagues'] as List?;
      String topLeague = fallbackLeague;
      if (leagues != null && leagues.isNotEmpty && leagues.first is Map) {
        final l0 = leagues.first as Map;
        final abbrev = (l0['abbreviation'] ?? l0['shortName'] ?? l0['name'] ?? '')
            .toString()
            .trim();
        if (abbrev.isNotEmpty) topLeague = abbrev;
      }

      final events = decoded['events'] as List?;
      if (events == null) return out;

      final todayStart = DateTime(localNow.year, localNow.month, localNow.day);
      final tomorrowStart = todayStart.add(const Duration(days: 1));
      final dayAfterTomorrowStart = todayStart.add(const Duration(days: 2));

      for (final ev in events) {
        if (ev is! Map) continue;
        final evId = (ev['id'] ?? '').toString().trim();
        final dateStr = (ev['date'] ?? '').toString().trim();
        final parsedDt = DateTime.tryParse(dateStr)?.toLocal();
        final kickoffMs = parsedDt?.millisecondsSinceEpoch ?? 0;

        final competitions = (ev['competitions'] as List?) ?? const [];
        final comp = competitions.isNotEmpty && competitions.first is Map
            ? competitions.first as Map
            : const {};

        final statusMap =
            (comp['status'] ?? ev['status']) as Map? ?? const {};
        final statusType = (statusMap['type'] as Map?) ?? const {};
        final state = (statusType['state'] ?? 'pre').toString().toLowerCase();
        final completed = statusType['completed'] == true;
        final shortDetail =
            (statusType['shortDetail'] ?? statusType['detail'] ?? '')
                .toString()
                .trim();

        final normalizedStatus = state == 'in'
            ? 'live'
            : (state == 'post' || completed ? 'final' : 'scheduled');

        String dateBucket = 'upcoming';
        if (normalizedStatus == 'live') {
          dateBucket = 'live';
        } else if (parsedDt != null) {
          if (!parsedDt.isBefore(todayStart) &&
              parsedDt.isBefore(tomorrowStart)) {
            dateBucket = 'today';
          } else if (!parsedDt.isBefore(tomorrowStart) &&
              parsedDt.isBefore(dayAfterTomorrowStart)) {
            dateBucket = 'tomorrow';
          } else {
            dateBucket = 'upcoming';
          }
        }

        final competitors = (comp['competitors'] as List?) ?? const [];
        String homeTeam = '';
        String awayTeam = '';
        String homeBadge = '';
        String awayBadge = '';
        String homeScore = '';
        String awayScore = '';

        for (final c in competitors) {
          if (c is! Map) continue;
          final side = (c['homeAway'] ?? '').toString().toLowerCase();
          final team = (c['team'] as Map?) ?? (c['athlete'] as Map?) ?? const {};
          final tName = (team['shortDisplayName'] ??
                  team['displayName'] ??
                  team['name'] ??
                  '')
              .toString()
              .trim();
          final badge =
              (team['logo'] ?? team['flag']?['href'] ?? '').toString().trim();
          final score = (c['score'] ?? '').toString().trim();
          if (side == 'home' || (homeTeam.isEmpty && side.isEmpty)) {
            homeTeam = tName;
            homeBadge = badge;
            homeScore = score;
          } else {
            awayTeam = tName;
            awayBadge = badge;
            awayScore = score;
          }
        }

        // Tennis / Motorsport fallback when competitors are named via groupings/event name
        if (homeTeam.isEmpty && awayTeam.isEmpty) {
          final evName =
              (ev['shortName'] ?? ev['name'] ?? fallbackLeague).toString();
          final parts = evName.split(RegExp(r'\s+vs\.?\s+|\s+@\s+', caseSensitive: false));
          if (parts.length >= 2) {
            awayTeam = parts[0].trim();
            homeTeam = parts[1].trim();
          } else {
            homeTeam = evName;
            awayTeam = topLeague;
          }
        } else if (awayTeam.isEmpty) {
          awayTeam = topLeague;
        }

        final clockText = shortDetail.isNotEmpty
            ? shortDetail
            : (normalizedStatus == 'live'
                ? 'LIVE'
                : _formatLocalKickoff(parsedDt));

        out.add(SportsFixture(
          id: '${sport.toLowerCase()}_${evId.isNotEmpty ? evId : '${homeTeam}_$awayTeam'.hashCode}',
          sport: sport,
          league: topLeague,
          homeTeam: homeTeam,
          awayTeam: awayTeam,
          homeBadge: homeBadge,
          awayBadge: awayBadge,
          homeScore: homeScore,
          awayScore: awayScore,
          status: normalizedStatus,
          periodClock: clockText,
          kickoffMs: kickoffMs,
          dateBucket: dateBucket,
        ));
      }
    } catch (e) {
      debugPrint('[SportsHub] ESPN parse warning ($sport): $e');
    }
    return out;
  }

  String _formatLocalKickoff(DateTime? dt) {
    if (dt == null) return 'Scheduled';
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec'
    ];
    return '${months[dt.month - 1]} ${dt.day} • $hh:$mm';
  }

  Future<void> _watchLiveMatch(SportsFixture match) async {
    final channels = await FloxIptvDatabase.instance.findSportsBroadcastChannels(
      sport: match.sport,
      league: match.league,
      homeTeam: match.homeTeam,
      awayTeam: match.awayTeam,
    );

    if (!mounted) return;

    if (channels.isEmpty) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF101726),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: _accentCyan.withValues(alpha: 0.5)),
          ),
          title: const Text(
            'No Matching Sports Stream Found',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
          ),
          content: Text(
            'FLOX checked your local IPTV live_channels for "${match.awayTeam} vs ${match.homeTeam}" (${match.league}), but no active sports channels are synced yet.\n\nSync your IPTV playlist in Settings or Live TV to launch live sports streams here.',
            style: const TextStyle(color: Colors.white70, fontSize: 13.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text(
                'OK',
                style: TextStyle(color: _accentCyan, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      );
      return;
    }

    final first = channels.first;
    final headers = FloxIptvIngestionService.buildRequestHeaders(
      customHeader: first.customHeader,
    );

    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(
        builder: (_) => FloxPlayerScreen(
          title: '${match.awayTeam} vs ${match.homeTeam} • ${first.name}',
          subtitle: '${match.league} • ${first.group}',
          streamUrl: first.streamUrl,
          posterUrl: first.backdropUrl,
          mediaId: first.id,
          mediaType: 'iptv',
          isLive: true,
          customHeader: first.customHeader,
          httpHeaders: headers,
          channelQueue: channels.map((c) => c.streamUrl).toList(),
          channelTitles: channels
              .map((c) => '${match.awayTeam} vs ${match.homeTeam} • ${c.name}')
              .toList(),
          channelSubtitles: channels.map((c) => '${match.league} • ${c.group}').toList(),
          channelIds: channels.map((c) => c.id).toList(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.onBackToChannels?.call();
      },
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
            widget.onBackToChannels?.call();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Scaffold(
          backgroundColor: _bg,
          body: SafeArea(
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
                      const Icon(Icons.sports_rounded, color: _accentCyan, size: 24),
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
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xEB141923),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: _accentCyan.withValues(alpha: 0.45)),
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
                                setState(() => _selectedBucket = _dateTabs[i].id);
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
                                setState(() => _selectedSport = _sportFilters[i]);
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
                            padding: const EdgeInsets.only(top: 4, bottom: 20),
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
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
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
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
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

              // Watch Live Footer Pill
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
                      Icons.play_arrow_rounded,
                      size: 18,
                      color: _focused ? Colors.black : const Color(0xFF00E5FF),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Watch Live',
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
              fontSize: 17,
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
