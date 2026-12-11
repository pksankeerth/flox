import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import '../iptv_ingestion.dart';
import '../iptv_service.dart';
import '../profile_storage.dart';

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
  final String channelId; // Exact matched IPTV channel ID from EPG if available
  final String broadcastHint; // Broadcast network hint (e.g. Star Sports, Willow, ESPN)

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
    this.channelId = '',
    this.broadcastHint = '',
  });

  bool get isLive => status == 'live';
  bool get isFinal => status == 'final';

  factory SportsFixture.fromSqlRow(Map<String, Object?> r) {
    String channelId = '';
    String broadcastHint = '';
    final rawMeta = (r['raw_json'] ?? '').toString().trim();
    if (rawMeta.startsWith('{')) {
      try {
        final decoded = jsonDecode(rawMeta);
        if (decoded is Map) {
          channelId = (decoded['channelId'] ?? '').toString();
          broadcastHint = (decoded['broadcastHint'] ?? '').toString();
        }
      } catch (_) {}
    }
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
      channelId: channelId,
      broadcastHint: broadcastHint,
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
        'raw_json': jsonEncode({
          if (channelId.isNotEmpty) 'channelId': channelId,
          if (broadcastHint.isNotEmpty) 'broadcastHint': broadcastHint,
        }),
      };
}

class FloxNetworkTime {
  FloxNetworkTime._();

  static Duration _utcOffset = Duration.zero;
  static bool _syncedOnce = false;

  static DateTime get nowUtc => DateTime.now().toUtc().add(_utcOffset);
  static DateTime get nowLocal => nowUtc.toLocal();

  /// Updates the UTC clock offset from an HTTP `Date` response header
  /// (RFC 1123, e.g. `Thu, 11 Dec 2026 09:45:00 GMT`) without requiring `dart:io`.
  static void syncFromHttpDateHeader(String? rawHeader) {
    if (rawHeader == null || rawHeader.trim().isEmpty) return;
    final parsedUtc = _parseRfc1123Utc(rawHeader.trim());
    if (parsedUtc == null) return;
    _utcOffset = parsedUtc.difference(DateTime.now().toUtc());
    _syncedOnce = true;
  }

  static bool get isSynced => _syncedOnce;

  static DateTime? _parseRfc1123Utc(String s) {
    final m = RegExp(
      r'^[A-Za-z]{3},\s+(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+(\d{2}):(\d{2}):(\d{2})\s+GMT$',
    ).firstMatch(s);
    if (m == null) return null;
    const months = {
      'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
      'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
    };
    final day = int.tryParse(m.group(1) ?? '');
    final month = months[(m.group(2) ?? '').toLowerCase()];
    final year = int.tryParse(m.group(3) ?? '');
    final hour = int.tryParse(m.group(4) ?? '');
    final min = int.tryParse(m.group(5) ?? '');
    final sec = int.tryParse(m.group(6) ?? '');
    if (day == null ||
        month == null ||
        year == null ||
        hour == null ||
        min == null ||
        sec == null) {
      return null;
    }
    return DateTime.utc(year, month, day, hour, min, sec);
  }
}

class FloxSportsService {
  FloxSportsService._();

  static final FloxSportsService instance = FloxSportsService._();

  String _fmtDateParam(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y$m$day';
  }

  /// Queries cached fixtures from SQLite. When [dateBucket] == `'today'`, also
  /// includes live (`isLive == true`) fixtures such as multi-day Test matches.
  Future<List<SportsFixture>> queryCachedFixtures({
    required String dateBucket,
    required String sport,
  }) async {
    final primaryRows = await FloxIptvDatabase.instance.querySportsFixtures(
      dateBucket: dateBucket,
      sport: sport,
    );
    final merged = <String, SportsFixture>{
      for (final r in primaryRows)
        (r['id'] ?? '').toString(): SportsFixture.fromSqlRow(r),
    };

    if (dateBucket == 'today') {
      final liveRows = await FloxIptvDatabase.instance.querySportsFixtures(
        dateBucket: 'live',
        sport: sport,
      );
      for (final r in liveRows) {
        final f = SportsFixture.fromSqlRow(r);
        merged.putIfAbsent(f.id, () => f);
      }
    }

    final list = merged.values.toList();
    list.sort((a, b) {
      if (a.isLive != b.isLive) return a.isLive ? -1 : 1;
      return a.kickoffMs.compareTo(b.kickoffMs);
    });
    return list;
  }

  /// Refreshes all global sports scoreboards + ESPN Cricket Header +
  /// ESPNcricinfo Current Matches + local IPTV EPG sports programs into SQLite.
  Future<int> refreshAllFixtures() async {
    final now = FloxNetworkTime.nowLocal;
    final todayStr = _fmtDateParam(now);
    final tomorrowStr = _fmtDateParam(now.add(const Duration(days: 1)));
    final day2Str = _fmtDateParam(now.add(const Duration(days: 2)));
    final day3Str = _fmtDateParam(now.add(const Duration(days: 3)));
    final upcomingRange = '$tomorrowStr-$day3Str';

    final espnFeeds = <({String url, String sport, String fallbackLeague})>[
      (
        url: 'https://site.api.espn.com/apis/site/v2/sports/football/nfl/scoreboard',
        sport: 'NFL',
        fallbackLeague: 'NFL',
      ),
      (
        url:
            'https://site.api.espn.com/apis/site/v2/sports/football/nfl/scoreboard?dates=$upcomingRange',
        sport: 'NFL',
        fallbackLeague: 'NFL',
      ),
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
      (
        url: 'https://site.api.espn.com/apis/site/v2/sports/tennis/atp/scoreboard',
        sport: 'Tennis',
        fallbackLeague: 'ATP Tour',
      ),
      (
        url: 'https://site.api.espn.com/apis/site/v2/sports/tennis/wta/scoreboard',
        sport: 'Tennis',
        fallbackLeague: 'WTA Tour',
      ),
      (
        url: 'https://site.api.espn.com/apis/site/v2/sports/racing/f1/scoreboard',
        sport: 'Motorsport',
        fallbackLeague: 'Formula 1',
      ),
    ];

    final allParsed = <String, SportsFixture>{};
    final client = FloxIptvIngestionService.createClient(
      connectionTimeout: const Duration(seconds: 7),
    );

    Future<String?> fetchJsonText(String url) async {
      try {
        final res = kIsWeb
            ? await FloxIptvIngestionService.resilientGet(
                url,
                extraHeaders: const {'Accept': 'application/json'},
                timeout: const Duration(seconds: 8),
              )
            : await client.get(
                Uri.parse(url),
                headers: const {
                  'Accept': 'application/json',
                  'User-Agent': 'Mozilla/5.0 FLOX-TV/1.0',
                },
              ).timeout(const Duration(seconds: 8));
        if (res.statusCode != 200 || res.bodyBytes.isEmpty) return null;
        FloxNetworkTime.syncFromHttpDateHeader(res.headers['date']);
        return utf8.decode(res.bodyBytes, allowMalformed: true);
      } catch (_) {
        return null;
      }
    }

    try {
      await Future.wait([
        // 1. Standard ESPN scoreboards
        ...espnFeeds.map((feed) async {
          final text = await fetchJsonText(feed.url);
          if (text == null) return;
          for (final f in _parseEspnScoreboardJson(
            text,
            sport: feed.sport,
            fallbackLeague: feed.fallbackLeague,
            localNow: now,
          )) {
            allParsed[f.id] = f;
          }
        }),

        // 2. ESPN Cricket Personalized Header Feed
        () async {
          const url =
              'https://site.api.espn.com/apis/personalized/v2/scoreboard/header?sport=cricket&region=in&tz=Asia/Calcutta';
          final text = await fetchJsonText(url);
          if (text == null) return;
          for (final f in _parseEspnCricketHeaderJson(text, localNow: now)) {
            allParsed[f.id] = f;
          }
        }(),

        // 3. ESPNcricinfo Current Matches Feed (routed via Web CORS proxy on Web)
        () async {
          const url =
              'https://hs-consumer-api.espncricinfo.com/v1/pages/matches/current?lang=en&latest=true';
          final text = await fetchJsonText(url);
          if (text == null) return;
          for (final f in _parseCricinfoCurrentMatchesJson(text, localNow: now)) {
            allParsed[f.id] = f;
          }
        }(),

        // 4. Local IPTV EPG Sports Bridge (`epg_programs` with exact `channelId`)
        () async {
          final epgEvents =
              await FloxIptvDatabase.instance.querySportsEpgEvents(limit: 50);
          final accurateNow = FloxNetworkTime.nowLocal;
          final nowMs = FloxNetworkTime.nowUtc.millisecondsSinceEpoch;
          final todayStart =
              DateTime(accurateNow.year, accurateNow.month, accurateNow.day);
          final tomorrowStart = todayStart.add(const Duration(days: 1));
          final dayAfterTomorrow = todayStart.add(const Duration(days: 2));

          for (final ev in epgEvents) {
            final isLiveNow = ev.startMs <= nowMs && ev.stopMs >= nowMs;
            final dt = DateTime.fromMillisecondsSinceEpoch(ev.startMs).toLocal();
            String bucket = 'upcoming';
            if (isLiveNow) {
              bucket = 'live';
            } else if (!dt.isBefore(todayStart) && dt.isBefore(tomorrowStart)) {
              bucket = 'today';
            } else if (!dt.isBefore(tomorrowStart) &&
                dt.isBefore(dayAfterTomorrow)) {
              bucket = 'tomorrow';
            }

            final parts = ev.title
                .split(RegExp(r'\s+vs\.?\s+|\s+v\s+|\s+@\s+', caseSensitive: false));
            final away = parts.length >= 2 ? parts[0].trim() : ev.title;
            final home = parts.length >= 2 ? parts[1].trim() : ev.channelName;

            final f = SportsFixture(
              id: ev.id,
              sport: ev.sport,
              league: '${ev.league} • Live TV',
              homeTeam: home.isNotEmpty ? home : ev.channelName,
              awayTeam: away,
              homeBadge: '',
              awayBadge: '',
              homeScore: '',
              awayScore: '',
              status: isLiveNow ? 'live' : 'scheduled',
              periodClock: isLiveNow ? 'ON AIR' : _formatLocalKickoff(dt),
              kickoffMs: ev.startMs,
              dateBucket: bucket,
              channelId: ev.channelId,
              broadcastHint: ev.channelName,
            );
            allParsed[f.id] = f;
          }
        }(),
      ]);
    } finally {
      client.close();
    }

    if (allParsed.isNotEmpty) {
      await FloxIptvDatabase.instance.replaceSportsFixtures(
        allParsed.values.map((e) => e.toSqlRow()).toList(),
      );
    }
    return allParsed.length;
  }

  /// Resolves the best live IPTV broadcast channel for a [SportsFixture],
  /// hydrating from SQLite/memory if needed, preferring exact `channelId` from
  /// EPG, and preferring `FHD` / `HD` over `RAW` on Flutter Web.
  Future<IptvChannelEntry?> resolveBestLiveChannelForFixture(
    SportsFixture match,
  ) async {
    final db = FloxIptvDatabase.instance;

    // 1. Exact channel ID from IPTV EPG bridge
    if (match.channelId.trim().isNotEmpty) {
      final exact = await db.getLiveChannelById(match.channelId);
      if (exact != null) return exact;
    }

    // 2. Hydrate from cached ingestion store if SQLite live_channels is empty
    final counts = await db.getCounts();
    if (counts.live == 0) {
      if (FloxIptvIngestionStore.entries.isEmpty) {
        await FloxIptvIngestionStore.loadCachedIntoStoreIfNeeded(
          FloxProfileStorage.activeProfileId,
        );
      }
      if (FloxIptvIngestionStore.entries.isNotEmpty) {
        final liveEntries = FloxIptvIngestionStore.entries
            .where((e) => e.mediaKind == 'live')
            .toList();
        if (liveEntries.isNotEmpty) {
          return _matchInMemoryChannel(liveEntries, match);
        }
      }
      return null;
    }

    // 3. Query indexed SQLite live_channels with broadcast hint + team names + sport
    final leagueWithHint = [
      match.league,
      if (match.broadcastHint.isNotEmpty) match.broadcastHint,
    ].join(' ');

    final channels = await db.findSportsBroadcastChannels(
      sport: match.sport,
      league: leagueWithHint,
      homeTeam: match.homeTeam,
      awayTeam: match.awayTeam,
      limit: 15,
    );
    return channels.isNotEmpty ? channels.first : null;
  }

  IptvChannelEntry? _matchInMemoryChannel(
    List<IptvChannelEntry> channels,
    SportsFixture match,
  ) {
    final tokens = <String>[
      match.broadcastHint.toLowerCase(),
      match.homeTeam.toLowerCase(),
      match.awayTeam.toLowerCase(),
      match.league.toLowerCase(),
      match.sport.toLowerCase(),
    ].where((t) => t.trim().length >= 3).toList();

    IptvChannelEntry? best;
    int bestScore = -999;
    for (final ch in channels) {
      final n = ch.name.toLowerCase();
      final g = ch.group.toLowerCase();
      int score = 0;
      for (final t in tokens) {
        if (n.contains(t)) score += 15;
        if (g.contains(t)) score += 6;
      }
      if (score <= 0) continue;
      if (kIsWeb) {
        final isRaw = n.contains('raw') || n.contains('50fps') || n.contains('hevc');
        final isHd = n.contains('fhd') || RegExp(r'\bhd\b').hasMatch(n);
        if (isHd && !isRaw) score += 18;
        if (isRaw) score -= 24;
      }
      if (score > bestScore) {
        bestScore = score;
        best = ch;
      }
    }
    return best;
  }

  List<SportsFixture> _parseEspnCricketHeaderJson(
    String rawJson, {
    required DateTime localNow,
  }) {
    final out = <SportsFixture>[];
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return out;
      final sports = (decoded['sports'] as List?) ?? const [];
      for (final sp in sports) {
        if (sp is! Map) continue;
        final leagues = (sp['leagues'] as List?) ?? const [];
        for (final lg in leagues) {
          if (lg is! Map) continue;
          final leagueName =
              (lg['shortName'] ?? lg['name'] ?? 'Cricket').toString().trim();
          final events = (lg['events'] as List?) ?? const [];
          for (final ev in events) {
            if (ev is! Map) continue;
            final evId = (ev['id'] ?? '').toString().trim();
            final dateStr = (ev['date'] ?? '').toString().trim();
            final parsedDt = DateTime.tryParse(dateStr)?.toLocal();
            final kickoffMs = parsedDt?.millisecondsSinceEpoch ?? 0;

            final status = (ev['status'] ?? '').toString().toLowerCase();
            final fullStatus = ev['fullStatus'] is Map ? ev['fullStatus'] as Map : const {};
            final statusType =
                fullStatus['type'] is Map ? fullStatus['type'] as Map : const {};
            final state =
                (statusType['state'] ?? status).toString().toLowerCase();
            final completed = statusType['completed'] == true || state == 'post';
            final isLive = state == 'in' || status == 'in';
            final summary = (ev['summary'] ??
                    statusType['shortDetail'] ??
                    statusType['detail'] ??
                    '')
                .toString()
                .trim();

            final normalizedStatus =
                isLive ? 'live' : (completed ? 'final' : 'scheduled');
            final bucket = _bucketForDate(parsedDt, localNow, isLive: isLive);

            final competitors = (ev['competitors'] as List?) ?? const [];
            String homeTeam = '';
            String awayTeam = '';
            String homeBadge = '';
            String awayBadge = '';
            String homeScore = '';
            String awayScore = '';

            for (int i = 0; i < competitors.length; i++) {
              final c = competitors[i];
              if (c is! Map) continue;
              final name = (c['displayName'] ?? c['name'] ?? '').toString().trim();
              final badge = (c['logo'] ?? '').toString().trim();
              final score = (c['score'] ?? '').toString().trim();
              if (i == 0) {
                awayTeam = name;
                awayBadge = badge;
                awayScore = score;
              } else {
                homeTeam = name;
                homeBadge = badge;
                homeScore = score;
              }
            }
            if (homeTeam.isEmpty && awayTeam.isEmpty) continue;

            out.add(SportsFixture(
              id: 'cricket_hdr_${evId.isNotEmpty ? evId : '${awayTeam}_$homeTeam'.hashCode}',
              sport: 'Cricket',
              league: leagueName,
              homeTeam: homeTeam.isNotEmpty ? homeTeam : leagueName,
              awayTeam: awayTeam.isNotEmpty ? awayTeam : leagueName,
              homeBadge: homeBadge,
              awayBadge: awayBadge,
              homeScore: homeScore,
              awayScore: awayScore,
              status: normalizedStatus,
              periodClock: summary.isNotEmpty
                  ? summary
                  : (isLive ? 'LIVE' : _formatLocalKickoff(parsedDt)),
              kickoffMs: kickoffMs,
              dateBucket: bucket,
              broadcastHint: 'Willow Star Sports Sky Sports Cricket',
            ));
          }
        }
      }
    } catch (e) {
      debugPrint('[FloxSportsService] ESPN cricket header parse warning: $e');
    }
    return out;
  }

  List<SportsFixture> _parseCricinfoCurrentMatchesJson(
    String rawJson, {
    required DateTime localNow,
  }) {
    final out = <SportsFixture>[];
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return out;
      final matches = (decoded['matches'] as List?) ?? const [];
      for (final m in matches) {
        if (m is! Map) continue;
        final objId = (m['objectId'] ?? m['id'] ?? '').toString().trim();
        final seriesMap = m['series'] is Map ? m['series'] as Map : const {};
        final leagueName =
            (seriesMap['name'] ?? m['format'] ?? 'Cricket').toString().trim();

        final state = (m['state'] ?? '').toString().toUpperCase();
        final stage = (m['stage'] ?? '').toString().toUpperCase();
        final statusText = (m['statusText'] ?? m['status'] ?? '').toString().trim();
        final isLive = state == 'LIVE' || stage == 'RUNNING';
        final isFinal = state == 'POST' || stage == 'FINISHED';

        final startStr = (m['startTime'] ?? m['startDate'] ?? '').toString().trim();
        final parsedDt = DateTime.tryParse(startStr)?.toLocal();
        final kickoffMs = parsedDt?.millisecondsSinceEpoch ?? 0;

        final normalizedStatus =
            isLive ? 'live' : (isFinal ? 'final' : 'scheduled');
        final bucket = _bucketForDate(parsedDt, localNow, isLive: isLive);

        final teams = (m['teams'] as List?) ?? const [];
        String awayTeam = '';
        String homeTeam = '';
        String awayBadge = '';
        String homeBadge = '';
        String awayScore = '';
        String homeScore = '';

        for (int i = 0; i < teams.length; i++) {
          final tWrap = teams[i];
          if (tWrap is! Map) continue;
          final tInfo = tWrap['team'] is Map ? tWrap['team'] as Map : const {};
          final name =
              (tInfo['name'] ?? tInfo['longName'] ?? tInfo['abbreviation'] ?? '')
                  .toString()
                  .trim();
          final imgMap = tInfo['image'] is Map ? tInfo['image'] as Map : const {};
          final imgUrl = (imgMap['url'] ?? '').toString().trim();
          final badge = imgUrl.startsWith('http')
              ? imgUrl
              : (imgUrl.isNotEmpty
                  ? 'https://img1.hscicdn.com/image/upload/f_auto,t_ds_square_w_160/$imgUrl'
                  : '');
          final score = (tWrap['score'] ?? '').toString().trim();
          if (i == 0) {
            awayTeam = name;
            awayBadge = badge;
            awayScore = score;
          } else {
            homeTeam = name;
            homeBadge = badge;
            homeScore = score;
          }
        }
        if (awayTeam.isEmpty && homeTeam.isEmpty) continue;

        out.add(SportsFixture(
          id: 'cricinfo_${objId.isNotEmpty ? objId : '${awayTeam}_$homeTeam'.hashCode}',
          sport: 'Cricket',
          league: leagueName,
          homeTeam: homeTeam.isNotEmpty ? homeTeam : leagueName,
          awayTeam: awayTeam.isNotEmpty ? awayTeam : leagueName,
          homeBadge: homeBadge,
          awayBadge: awayBadge,
          homeScore: homeScore,
          awayScore: awayScore,
          status: normalizedStatus,
          periodClock: statusText.isNotEmpty
              ? statusText
              : (isLive ? 'LIVE' : _formatLocalKickoff(parsedDt)),
          kickoffMs: kickoffMs,
          dateBucket: bucket,
          broadcastHint: 'Willow Star Sports Sky Sports Cricket',
        ));
      }
    } catch (e) {
      debugPrint('[FloxSportsService] Cricinfo parse warning: $e');
    }
    return out;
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

        final isLive = state == 'in';
        final normalizedStatus =
            isLive ? 'live' : (state == 'post' || completed ? 'final' : 'scheduled');
        final dateBucket = _bucketForDate(parsedDt, localNow, isLive: isLive);

        final broadcasts = (comp['broadcasts'] as List?) ?? const [];
        final broadcastNames = <String>[];
        for (final b in broadcasts) {
          if (b is Map && b['names'] is List) {
            for (final n in (b['names'] as List)) {
              broadcastNames.add(n.toString());
            }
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

        if (homeTeam.isEmpty && awayTeam.isEmpty) {
          final evName =
              (ev['shortName'] ?? ev['name'] ?? fallbackLeague).toString();
          final parts =
              evName.split(RegExp(r'\s+vs\.?\s+|\s+@\s+', caseSensitive: false));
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
            : (isLive ? 'LIVE' : _formatLocalKickoff(parsedDt));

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
          broadcastHint: broadcastNames.join(' '),
        ));
      }
    } catch (e) {
      debugPrint('[FloxSportsService] ESPN parse warning ($sport): $e');
    }
    return out;
  }

  String _bucketForDate(
    DateTime? parsedDt,
    DateTime localNow, {
    required bool isLive,
  }) {
    if (isLive) return 'live';
    if (parsedDt == null) return 'upcoming';
    final todayStart = DateTime(localNow.year, localNow.month, localNow.day);
    final tomorrowStart = todayStart.add(const Duration(days: 1));
    final dayAfterTomorrow = todayStart.add(const Duration(days: 2));
    if (!parsedDt.isBefore(todayStart) && parsedDt.isBefore(tomorrowStart)) {
      return 'today';
    }
    if (!parsedDt.isBefore(tomorrowStart) &&
        parsedDt.isBefore(dayAfterTomorrow)) {
      return 'tomorrow';
    }
    return 'upcoming';
  }

  String _formatLocalKickoff(DateTime? dt) {
    if (dt == null) return 'Scheduled';
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${months[dt.month - 1]} ${dt.day} • $hh:$mm';
  }
}
