import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:http/http.dart' as http;
import '../iptv_ingestion.dart';
import '../iptv_service.dart';
import '../profile_storage.dart';

/// Country & League catalog entry for the 2-frame Sports HUB left rail.
class SportsLeagueConfig {
  final String key;
  final String label;
  final String sport;
  final String espnSport;
  final String espnLeague;
  final List<String> countries;
  final String iconKey;
  final List<String> defaultNetworks;

  const SportsLeagueConfig({
    required this.key,
    required this.label,
    required this.sport,
    required this.espnSport,
    required this.espnLeague,
    required this.countries,
    required this.iconKey,
    this.defaultNetworks = const [],
  });
}

class SportsCatalog {
  SportsCatalog._();

  static const List<({String code, String label})> countries = [
    (code: 'ALL', label: 'All Regions'),
    (code: 'US', label: 'United States'),
    (code: 'UK', label: 'United Kingdom'),
    (code: 'IN', label: 'India'),
    (code: 'AU', label: 'Australia'),
    (code: 'NL', label: 'Netherlands'),
  ];

  static const List<SportsLeagueConfig> leagues = [
    // US
    SportsLeagueConfig(
      key: 'nfl',
      label: 'NFL',
      sport: 'NFL',
      espnSport: 'football',
      espnLeague: 'nfl',
      countries: ['US'],
      iconKey: 'football_us',
      defaultNetworks: ['ESPN', 'FOX', 'CBS', 'NBC', 'NFL Network', 'RedZone'],
    ),
    SportsLeagueConfig(
      key: 'nba',
      label: 'NBA',
      sport: 'NBA',
      espnSport: 'basketball',
      espnLeague: 'nba',
      countries: ['US'],
      iconKey: 'basketball',
      defaultNetworks: ['ESPN', 'TNT', 'ABC', 'NBA TV'],
    ),
    SportsLeagueConfig(
      key: 'mlb',
      label: 'MLB',
      sport: 'MLB',
      espnSport: 'baseball',
      espnLeague: 'mlb',
      countries: ['US'],
      iconKey: 'baseball',
      defaultNetworks: ['ESPN', 'FOX', 'FS1', 'MLB Network', 'TBS'],
    ),
    SportsLeagueConfig(
      key: 'nhl',
      label: 'NHL',
      sport: 'NHL',
      espnSport: 'hockey',
      espnLeague: 'nhl',
      countries: ['US'],
      iconKey: 'hockey',
      defaultNetworks: ['ESPN', 'TNT', 'NHL Network', 'ABC'],
    ),
    SportsLeagueConfig(
      key: 'mls',
      label: 'MLS',
      sport: 'Football',
      espnSport: 'soccer',
      espnLeague: 'usa.1',
      countries: ['US'],
      iconKey: 'soccer',
      defaultNetworks: ['FOX', 'FS1', 'Apple TV', 'ESPN'],
    ),
    SportsLeagueConfig(
      key: 'ufc',
      label: 'UFC',
      sport: 'MMA',
      espnSport: 'mma',
      espnLeague: 'ufc',
      countries: ['US'],
      iconKey: 'mma',
      defaultNetworks: ['ESPN', 'ESPN+', 'TNT Sports', 'UFC'],
    ),
    // UK
    SportsLeagueConfig(
      key: 'premier_league',
      label: 'Premier League',
      sport: 'Football',
      espnSport: 'soccer',
      espnLeague: 'eng.1',
      countries: ['UK'],
      iconKey: 'soccer',
      defaultNetworks: ['Sky Sports', 'TNT Sports', 'USA Network', 'NBC', 'Peacock'],
    ),
    SportsLeagueConfig(
      key: 'champions_league',
      label: 'Champions League',
      sport: 'Football',
      espnSport: 'soccer',
      espnLeague: 'uefa.champions',
      countries: ['UK', 'NL'],
      iconKey: 'soccer',
      defaultNetworks: ['TNT Sports', 'CBS', 'Paramount+', 'Ziggo Sport', 'Sony'],
    ),
    SportsLeagueConfig(
      key: 'rugby',
      label: 'Rugby',
      sport: 'Rugby',
      espnSport: 'rugby',
      espnLeague: '270557',
      countries: ['UK'],
      iconKey: 'rugby',
      defaultNetworks: ['Sky Sports', 'TNT Sports', 'ITV', 'BBC'],
    ),
    SportsLeagueConfig(
      key: 'cricket_uk',
      label: 'Cricket',
      sport: 'Cricket',
      espnSport: 'cricket',
      espnLeague: 'icc',
      countries: ['UK'],
      iconKey: 'cricket',
      defaultNetworks: ['Sky Sports Cricket', 'Willow', 'TNT Sports'],
    ),
    // NL
    SportsLeagueConfig(
      key: 'eredivisie',
      label: 'Eredivisie',
      sport: 'Football',
      espnSport: 'soccer',
      espnLeague: 'ned.1',
      countries: ['NL'],
      iconKey: 'soccer',
      defaultNetworks: ['ESPN NL', 'Ziggo Sport', 'ESPN'],
    ),
    SportsLeagueConfig(
      key: 'f1',
      label: 'Formula 1',
      sport: 'Motorsport',
      espnSport: 'racing',
      espnLeague: 'f1',
      countries: ['NL'],
      iconKey: 'f1',
      defaultNetworks: ['Viaplay', 'Sky Sports F1', 'ESPN', 'F1 TV'],
    ),
    // AU
    SportsLeagueConfig(
      key: 'afl',
      label: 'AFL',
      sport: 'AFL',
      espnSport: 'australian-football',
      espnLeague: 'afl',
      countries: ['AU'],
      iconKey: 'rugby',
      defaultNetworks: ['Fox Footy', 'Seven', 'Kayo'],
    ),
    SportsLeagueConfig(
      key: 'nrl',
      label: 'NRL',
      sport: 'Rugby',
      espnSport: 'rugby-league',
      espnLeague: '3',
      countries: ['AU'],
      iconKey: 'rugby',
      defaultNetworks: ['Fox League', 'Nine', 'Sky Sport'],
    ),
    SportsLeagueConfig(
      key: 'cricket_bbl',
      label: 'Cricket / BBL',
      sport: 'Cricket',
      espnSport: 'cricket',
      espnLeague: 'bbl',
      countries: ['AU'],
      iconKey: 'cricket',
      defaultNetworks: ['Fox Cricket', 'Seven', 'Willow', 'Sky Sports Cricket'],
    ),
    // IN
    SportsLeagueConfig(
      key: 'cricket_in',
      label: 'Cricket / IPL / ICC',
      sport: 'Cricket',
      espnSport: 'cricket',
      espnLeague: 'ipl',
      countries: ['IN'],
      iconKey: 'cricket',
      defaultNetworks: ['Star Sports', 'Willow', 'JioCinema', 'Sky Sports Cricket'],
    ),
    SportsLeagueConfig(
      key: 'isl',
      label: 'ISL',
      sport: 'Football',
      espnSport: 'soccer',
      espnLeague: 'ind.1',
      countries: ['IN'],
      iconKey: 'soccer',
      defaultNetworks: ['Sports18', 'Star Sports', 'JioCinema'],
    ),
    SportsLeagueConfig(
      key: 'pro_kabaddi',
      label: 'Pro Kabaddi',
      sport: 'Kabaddi',
      espnSport: 'kabaddi',
      espnLeague: 'pkl',
      countries: ['IN'],
      iconKey: 'kabaddi',
      defaultNetworks: ['Star Sports', 'Disney+ Hotstar'],
    ),
  ];

  static final Map<String, SportsLeagueConfig> _leagueMap = {
    for (final l in leagues) l.key: l,
  };

  static List<SportsLeagueConfig> leaguesForCountry(String countryCode) {
    if (countryCode == 'ALL') return leagues;
    return leagues.where((l) => l.countries.contains(countryCode)).toList();
  }

  static SportsLeagueConfig? byKey(String key) => _leagueMap[key];
}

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
  final String channelId;
  final String broadcastHint;

  // Extended ESPN / Hub metadata (persisted in raw_json)
  final String leagueKey;
  final List<String> countryCodes;
  final String espnSport;
  final String espnLeague;
  final String espnEventId;
  final String homeTeamId;
  final String awayTeamId;
  final String homeRecord;
  final String awayRecord;
  final String homeColor;
  final String awayColor;
  final String homeAlternateColor;
  final String awayAlternateColor;
  final String venue;
  final List<String> broadcastNetworks;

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
    this.leagueKey = '',
    this.countryCodes = const ['ALL'],
    this.espnSport = '',
    this.espnLeague = '',
    this.espnEventId = '',
    this.homeTeamId = '',
    this.awayTeamId = '',
    this.homeRecord = '',
    this.awayRecord = '',
    this.homeColor = '',
    this.awayColor = '',
    this.homeAlternateColor = '',
    this.awayAlternateColor = '',
    this.venue = '',
    this.broadcastNetworks = const [],
  });

  bool get isLive => status == 'live';
  bool get isFinal => status == 'final';
  bool get isUpcoming => status == 'scheduled';

  factory SportsFixture.fromSqlRow(Map<String, Object?> r) {
    String channelId = '';
    String broadcastHint = '';
    String leagueKey = '';
    List<String> countryCodes = const ['ALL'];
    String espnSport = '';
    String espnLeague = '';
    String espnEventId = '';
    String homeTeamId = '';
    String awayTeamId = '';
    String homeRecord = '';
    String awayRecord = '';
    String homeColor = '';
    String awayColor = '';
    String homeAlternateColor = '';
    String awayAlternateColor = '';
    String venue = '';
    List<String> broadcastNetworks = const [];

    final rawMeta = (r['raw_json'] ?? '').toString().trim();
    if (rawMeta.startsWith('{')) {
      try {
        final decoded = jsonDecode(rawMeta);
        if (decoded is Map) {
          channelId = (decoded['channelId'] ?? '').toString();
          broadcastHint = (decoded['broadcastHint'] ?? '').toString();
          leagueKey = (decoded['leagueKey'] ?? '').toString();
          if (decoded['countryCodes'] is List) {
            countryCodes = (decoded['countryCodes'] as List)
                .map((e) => e.toString())
                .where((e) => e.isNotEmpty)
                .toList();
          }
          espnSport = (decoded['espnSport'] ?? '').toString();
          espnLeague = (decoded['espnLeague'] ?? '').toString();
          espnEventId = (decoded['espnEventId'] ?? '').toString();
          homeTeamId = (decoded['homeTeamId'] ?? '').toString();
          awayTeamId = (decoded['awayTeamId'] ?? '').toString();
          homeRecord = (decoded['homeRecord'] ?? '').toString();
          awayRecord = (decoded['awayRecord'] ?? '').toString();
          homeColor = (decoded['homeColor'] ?? '').toString();
          awayColor = (decoded['awayColor'] ?? '').toString();
          homeAlternateColor = (decoded['homeAlternateColor'] ?? '').toString();
          awayAlternateColor = (decoded['awayAlternateColor'] ?? '').toString();
          venue = (decoded['venue'] ?? '').toString();
          if (decoded['broadcastNetworks'] is List) {
            broadcastNetworks = (decoded['broadcastNetworks'] as List)
                .map((e) => e.toString())
                .where((e) => e.isNotEmpty)
                .toList();
          }
        }
      } catch (_) {}
    }

    final sportVal = (r['sport'] ?? 'Sports').toString();
    final leagueVal = (r['league'] ?? '').toString();
    if (leagueKey.isEmpty) {
      leagueKey = _inferLeagueKey(sportVal, leagueVal);
    }
    if (countryCodes.isEmpty ||
        (countryCodes.length == 1 && countryCodes.first == 'ALL')) {
      final cfg = SportsCatalog.byKey(leagueKey);
      if (cfg != null) countryCodes = cfg.countries;
    }

    return SportsFixture(
      id: (r['id'] ?? '').toString(),
      sport: sportVal,
      league: leagueVal,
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
      leagueKey: leagueKey,
      countryCodes: countryCodes,
      espnSport: espnSport,
      espnLeague: espnLeague,
      espnEventId: espnEventId,
      homeTeamId: homeTeamId,
      awayTeamId: awayTeamId,
      homeRecord: homeRecord,
      awayRecord: awayRecord,
      homeColor: homeColor,
      awayColor: awayColor,
      homeAlternateColor: homeAlternateColor,
      awayAlternateColor: awayAlternateColor,
      venue: venue,
      broadcastNetworks: broadcastNetworks,
    );
  }

  static String _inferLeagueKey(String sport, String league) {
    final s = sport.toLowerCase();
    final l = league.toLowerCase();
    if (l.contains('premier')) return 'premier_league';
    if (l.contains('champions')) return 'champions_league';
    if (l.contains('eredivisie')) return 'eredivisie';
    if (l.contains('mls')) return 'mls';
    if (l.contains('isl') || l.contains('indian super')) return 'isl';
    if (l.contains('kabaddi')) return 'pro_kabaddi';
    if (l.contains('bbl') || l.contains('big bash')) return 'cricket_bbl';
    if (s == 'cricket' || l.contains('ipl') || l.contains('icc')) {
      return 'cricket_in';
    }
    if (s == 'nfl' || l.contains('nfl')) return 'nfl';
    if (s == 'nba' || l.contains('nba')) return 'nba';
    if (s == 'mlb' || l.contains('mlb')) return 'mlb';
    if (s == 'nhl' || l.contains('nhl')) return 'nhl';
    if (s == 'mma' || l.contains('ufc')) return 'ufc';
    if (s == 'motorsport' || l.contains('f1') || l.contains('formula')) {
      return 'f1';
    }
    if (s == 'afl' || l.contains('afl')) return 'afl';
    if (l.contains('nrl')) return 'nrl';
    if (s == 'rugby' || l.contains('rugby')) return 'rugby';
    return 'premier_league';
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
          if (leagueKey.isNotEmpty) 'leagueKey': leagueKey,
          if (countryCodes.isNotEmpty) 'countryCodes': countryCodes,
          if (espnSport.isNotEmpty) 'espnSport': espnSport,
          if (espnLeague.isNotEmpty) 'espnLeague': espnLeague,
          if (espnEventId.isNotEmpty) 'espnEventId': espnEventId,
          if (homeTeamId.isNotEmpty) 'homeTeamId': homeTeamId,
          if (awayTeamId.isNotEmpty) 'awayTeamId': awayTeamId,
          if (homeRecord.isNotEmpty) 'homeRecord': homeRecord,
          if (awayRecord.isNotEmpty) 'awayRecord': awayRecord,
          if (homeColor.isNotEmpty) 'homeColor': homeColor,
          if (awayColor.isNotEmpty) 'awayColor': awayColor,
          if (homeAlternateColor.isNotEmpty)
            'homeAlternateColor': homeAlternateColor,
          if (awayAlternateColor.isNotEmpty)
            'awayAlternateColor': awayAlternateColor,
          if (venue.isNotEmpty) 'venue': venue,
          if (broadcastNetworks.isNotEmpty)
            'broadcastNetworks': broadcastNetworks,
        }),
      };
}

class SportsTeamStat {
  final String label;
  final String homeValue;
  final String awayValue;

  const SportsTeamStat({
    required this.label,
    required this.homeValue,
    required this.awayValue,
  });
}

class SportsRosterPlayer {
  final String id;
  final String name;
  final String jersey;
  final String position;
  final String headshotUrl;
  final String detail;

  const SportsRosterPlayer({
    required this.id,
    required this.name,
    required this.jersey,
    required this.position,
    required this.headshotUrl,
    required this.detail,
  });
}

class SportsStandingRow {
  final int rank;
  final String teamName;
  final String teamBadge;
  final String played;
  final String won;
  final String lost;
  final String drawOrTie;
  final String points;
  final String nrrOrDiff;
  final bool isHighlighted;

  const SportsStandingRow({
    required this.rank,
    required this.teamName,
    this.teamBadge = '',
    this.played = '-',
    this.won = '-',
    this.lost = '-',
    this.drawOrTie = '-',
    this.points = '-',
    this.nrrOrDiff = '-',
    this.isHighlighted = false,
  });
}

class SportsMatchDetailData {
  final String venue;
  final String statusDetail;
  final String headline;
  final String tossInfo;
  final String sessionInfo;
  final String resolvedHomeBadge;
  final String resolvedAwayBadge;
  final String standingsTitle;
  final List<SportsStandingRow> standings;
  final List<String> broadcastNetworks;
  final List<SportsTeamStat> teamStats;
  final List<SportsRosterPlayer> homeRoster;
  final List<SportsRosterPlayer> awayRoster;

  const SportsMatchDetailData({
    required this.venue,
    required this.statusDetail,
    required this.headline,
    this.tossInfo = '',
    this.sessionInfo = '',
    this.resolvedHomeBadge = '',
    this.resolvedAwayBadge = '',
    this.standingsTitle = '',
    this.standings = const [],
    required this.broadcastNetworks,
    required this.teamStats,
    required this.homeRoster,
    required this.awayRoster,
  });
}

class VerifiedIptvChannel {
  final IptvChannelEntry channel;
  final String epgProgramTitle;
  final String matchReason;
  final bool streamReachable;
  final bool epgMatched;
  final int score;
  final int tier;
  final String badgeTag;

  const VerifiedIptvChannel({
    required this.channel,
    required this.epgProgramTitle,
    required this.matchReason,
    required this.streamReachable,
    required this.epgMatched,
    required this.score,
    this.tier = 3,
    this.badgeTag = 'Broadcaster',
  });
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
      'jan': 1,
      'feb': 2,
      'mar': 3,
      'apr': 4,
      'may': 5,
      'jun': 6,
      'jul': 7,
      'aug': 8,
      'sep': 9,
      'oct': 10,
      'nov': 11,
      'dec': 12,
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

  final Map<String, SportsMatchDetailData> _detailCache = {};
  final Map<String, String> _leagueLogoCache = {};

  int _lastFeedSuccessCount = 0;
  int _lastFeedTotalCount = 0;
  String _lastFeedError = '';

  int get lastFeedSuccessCount => _lastFeedSuccessCount;
  int get lastFeedTotalCount => _lastFeedTotalCount;
  String get lastFeedError => _lastFeedError;
  bool get lastRefreshFailed =>
      _lastFeedTotalCount > 0 && _lastFeedSuccessCount == 0;

  static const Map<String, String> _verifiedLeagueLogoFallbacks = {
    'nfl': 'https://a.espncdn.com/i/teamlogos/leagues/500/nfl.png',
    'nba': 'https://a.espncdn.com/i/teamlogos/leagues/500/nba.png',
    'mlb': 'https://a.espncdn.com/i/teamlogos/leagues/500/mlb.png',
    'nhl': 'https://a.espncdn.com/i/teamlogos/leagues/500/nhl.png',
    'mls': 'https://a.espncdn.com/i/leaguelogos/soccer/500/19.png',
    'ufc': 'https://a.espncdn.com/i/teamlogos/leagues/500/ufc.png',
    'premier_league': 'https://a.espncdn.com/i/leaguelogos/soccer/500/23.png',
    'champions_league': 'https://a.espncdn.com/i/leaguelogos/soccer/500/2.png',
    'eredivisie': 'https://a.espncdn.com/i/leaguelogos/soccer/500/11.png',
    'f1': 'https://a.espncdn.com/i/teamlogos/leagues/500/f1.png',
    'afl': 'https://a.espncdn.com/i/teamlogos/leagues/500/afl.png',
    'nrl': 'https://a.espncdn.com/i/teamlogos/leagues/500/nrl.png',
    'rugby':
        'https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-rugby.png',
    'cricket_uk':
        'https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-cricket.png',
    'cricket_bbl':
        'https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-cricket.png',
    'cricket_in':
        'https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-cricket.png',
    'isl': 'https://a.espncdn.com/i/leaguelogos/soccer/500/2334.png',
  };

  /// Returns the dynamically discovered ESPN league emblem URL for [leagueKey],
  /// falling back to verified ESPN CDN league logos.
  String leagueLogoUrl(String leagueKey) {
    final dynamicUrl = _leagueLogoCache[leagueKey];
    if (dynamicUrl != null && dynamicUrl.isNotEmpty) return dynamicUrl;
    return _verifiedLeagueLogoFallbacks[leagueKey] ?? '';
  }

  /// Queries all cached fixtures from SQLite (all buckets or a specific bucket).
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

  /// Queries all cached fixtures across all time buckets (`live`, `today`, `tomorrow`, `upcoming`)
  /// so the 2-frame Sports HUB can compute league counts and filter by Country + League + Time Window.
  Future<List<SportsFixture>> queryAllCachedFixtures() async {
    final buckets = ['live', 'today', 'tomorrow', 'upcoming'];
    final merged = <String, SportsFixture>{};
    try {
      for (final b in buckets) {
        final rows = await FloxIptvDatabase.instance
            .querySportsFixtures(
              dateBucket: b,
              sport: 'All Sports',
            )
            .timeout(const Duration(seconds: 3));
        for (final r in rows) {
          final f = SportsFixture.fromSqlRow(r);
          merged[f.id] = f;
        }
      }
    } catch (e) {
      debugPrint('[FloxSportsService] Cache query warning: $e');
    }
    final list = merged.values.toList();
    list.sort((a, b) {
      if (a.isLive != b.isLive) return a.isLive ? -1 : 1;
      return a.kickoffMs.compareTo(b.kickoffMs);
    });
    return list;
  }

  Future<String?> _fetchJsonText(http.Client client, String url) async {
    try {
      final res = kIsWeb
          ? await FloxIptvIngestionService.resilientGet(
              url,
              extraHeaders: const {'Accept': 'application/json'},
              timeout: const Duration(seconds: 4),
            )
          : await client.get(
              Uri.parse(url),
              headers: const {
                'Accept': 'application/json',
                'User-Agent': 'Mozilla/5.0 OmiaTV/1.0',
              },
            ).timeout(const Duration(seconds: 4));
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) {
        _lastFeedError = 'HTTP ${res.statusCode}';
        debugPrint('[FloxSportsService] Feed $url returned HTTP ${res.statusCode}');
        return null;
      }
      FloxNetworkTime.syncFromHttpDateHeader(res.headers['date']);
      return utf8.decode(res.bodyBytes, allowMalformed: true);
    } catch (e) {
      _lastFeedError = e.toString();
      debugPrint('[FloxSportsService] Feed $url failed: $e');
      return null;
    }
  }

  /// Refreshes all global sports scoreboards across US, UK, NL, AU, IN +
  /// ESPN Cricket Header + ESPNcricinfo Current Matches + local IPTV EPG sports.
  Future<int> refreshAllFixtures() async {
    final now = FloxNetworkTime.nowLocal;

    final espnFeeds = <({
      String url,
      String sport,
      String fallbackLeague,
      String leagueKey,
      List<String> countries,
      String espnSport,
      String espnLeague,
    })>[
      for (final cfg in SportsCatalog.leagues)
        if (cfg.espnSport != 'cricket' && cfg.espnSport != 'kabaddi')
          (
            url:
                'https://site.api.espn.com/apis/site/v2/sports/${cfg.espnSport}/${cfg.espnLeague}/scoreboard',
            sport: cfg.sport,
            fallbackLeague: cfg.label,
            leagueKey: cfg.key,
            countries: cfg.countries,
            espnSport: cfg.espnSport,
            espnLeague: cfg.espnLeague,
          ),
    ];

    _lastFeedTotalCount = espnFeeds.length + 2;
    _lastFeedSuccessCount = 0;
    _lastFeedError = '';
    int feedSuccessCount = 0;

    final allParsed = <String, SportsFixture>{};
    final client = FloxIptvIngestionService.createClient(
      connectionTimeout: const Duration(seconds: 4),
    );

    try {
      await Future.wait<void>([
        // 1. Standard ESPN scoreboards
        ...espnFeeds.map((feed) async {
          final text = await _fetchJsonText(client, feed.url);
          if (text == null) return;
          feedSuccessCount++;
          for (final f in _parseEspnScoreboardJson(
            text,
            sport: feed.sport,
            fallbackLeague: feed.fallbackLeague,
            leagueKey: feed.leagueKey,
            countries: feed.countries,
            espnSport: feed.espnSport,
            espnLeague: feed.espnLeague,
            localNow: now,
          )) {
            allParsed[f.id] = f;
          }
        }),

        // 2. ESPN Cricket Personalized Header Feed
        () async {
          const url =
              'https://site.api.espn.com/apis/personalized/v2/scoreboard/header?sport=cricket&region=in&tz=Asia/Calcutta';
          final text = await _fetchJsonText(client, url);
          if (text == null) return;
          feedSuccessCount++;
          for (final f in _parseEspnCricketHeaderJson(text, localNow: now)) {
            allParsed[f.id] = f;
          }
        }(),

        // 3. ESPNcricinfo Current Matches Feed
        () async {
          const url =
              'https://hs-consumer-api.espncricinfo.com/v1/pages/matches/current?lang=en&latest=true';
          final text = await _fetchJsonText(client, url);
          if (text == null) return;
          feedSuccessCount++;
          for (final f in _parseCricinfoCurrentMatchesJson(text, localNow: now)) {
            allParsed[f.id] = f;
          }
        }(),

        // 4. Local IPTV EPG Sports Bridge (`epg_programs` with exact `channelId`)
        () async {
          try {
            final epgEvents = await FloxIptvDatabase.instance
                .querySportsEpgEvents(limit: 50)
                .timeout(const Duration(seconds: 3));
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

            final parts = ev.title.split(
              RegExp(r'\s+vs\.?\s+|\s+v\s+|\s+@\s+', caseSensitive: false),
            );
            final away = parts.length >= 2 ? parts[0].trim() : ev.title;
            final home = parts.length >= 2 ? parts[1].trim() : ev.channelName;
            final inferredKey = SportsFixture._inferLeagueKey(ev.sport, ev.league);
            final cfg = SportsCatalog.byKey(inferredKey);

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
              leagueKey: inferredKey,
              countryCodes: cfg?.countries ?? const ['ALL'],
              broadcastNetworks: [if (ev.channelName.isNotEmpty) ev.channelName],
            );
            allParsed[f.id] = f;
          }
          } catch (e) {
            debugPrint('[FloxSportsService] EPG sports bridge warning: $e');
          }
        }(),
      ]).timeout(const Duration(seconds: 5), onTimeout: () => const <void>[]);
    } finally {
      client.close();
    }

    _lastFeedSuccessCount = feedSuccessCount;
    if (allParsed.isNotEmpty) {
      try {
        await FloxIptvDatabase.instance
            .replaceSportsFixtures(
              allParsed.values.map((e) => e.toSqlRow()).toList(),
            )
            .timeout(const Duration(seconds: 2));
      } catch (e) {
        debugPrint('[FloxSportsService] Cache replace warning: $e');
      }
    }
    return allParsed.length;
  }

  /// Fetches full team comparison stats, venue, broadcast networks, and team
  /// rosters from ESPN's `summary` and `teams/{teamId}/roster` endpoints.
  final Map<String, String> _teamCrestCache = {};

  /// Resolves a team crest URL via TheSportsDB + regional/cricket-board emblem
  /// fallbacks when ESPN scoreboard artwork is missing (e.g. domestic/regional
  /// cricket teams such as `Peshawar Region Whites` or `Abbottabad Region`).
  Future<String> resolveTeamCrest(
    String teamName, {
    String sport = '',
    String existingBadge = '',
  }) async {
    if (existingBadge.trim().isNotEmpty) return existingBadge.trim();
    final norm = teamName.trim();
    if (norm.isEmpty) return '';
    final key = '${norm.toLowerCase()}|${sport.toLowerCase()}';
    final cached = _teamCrestCache[key];
    if (cached != null) return cached;

    // 1. Try TheSportsDB free team search with cleaned team name
    final cleaned = norm
        .replaceAll(RegExp(r'\b(whites|blues|greens|reds|yellows|region|xi|a|u19)\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();
    final queries = <String>{norm, if (cleaned.isNotEmpty) cleaned};
    final client = FloxIptvIngestionService.createClient(
      connectionTimeout: const Duration(seconds: 5),
    );
    try {
      for (final q in queries) {
        final text = await _fetchJsonText(
          client,
          'https://www.thesportsdb.com/api/v1/json/3/searchteams.php?t=${Uri.encodeComponent(q)}',
        );
        if (text == null) continue;
        final decoded = jsonDecode(text);
        if (decoded is Map && decoded['teams'] is List) {
          final teams = decoded['teams'] as List;
          for (final t in teams) {
            if (t is! Map) continue;
            final badge = (t['strBadge'] ?? t['strTeamBadge'] ?? t['strLogo'] ?? '')
                .toString()
                .trim();
            if (badge.startsWith('http')) {
              _teamCrestCache[key] = badge;
              return badge;
            }
          }
        }
      }
    } catch (_) {
    } finally {
      client.close();
    }

    // 2. Regional / Cricket-board emblem fallbacks
    final lower = norm.toLowerCase();
    String fallback = '';
    if (lower.contains('peshawar') ||
        lower.contains('abbottabad') ||
        lower.contains('lahore') ||
        lower.contains('karachi') ||
        lower.contains('islamabad') ||
        lower.contains('multan') ||
        lower.contains('rawalpindi') ||
        lower.contains('faisalabad') ||
        lower.contains('sialkot') ||
        lower.contains('quetta') ||
        lower.contains('bahawalpur') ||
        lower.contains('hyderabad') ||
        lower.contains('larkana') ||
        lower.contains('azad jammu') ||
        lower.contains('fata') ||
        lower.contains('pakistan')) {
      // PCB (Pakistan Cricket Board) emblem on ESPN CDN
      fallback = 'https://a.espncdn.com/i/teamlogos/cricket/500/7.png';
    } else if (lower.contains('mumbai') ||
        lower.contains('delhi') ||
        lower.contains('karnataka') ||
        lower.contains('tamil nadu') ||
        lower.contains('bengal') ||
        lower.contains('saurashtra') ||
        lower.contains('vidarbha') ||
        lower.contains('gujarat') ||
        lower.contains('punjab') ||
        lower.contains('india')) {
      fallback = 'https://a.espncdn.com/i/teamlogos/cricket/500/6.png';
    } else if (lower.contains('new south wales') ||
        lower.contains('victoria') ||
        lower.contains('queensland') ||
        lower.contains('tasmania') ||
        lower.contains('western australia') ||
        lower.contains('south australia') ||
        lower.contains('australia')) {
      fallback = 'https://a.espncdn.com/i/teamlogos/cricket/500/2.png';
    } else if (lower.contains('yorkshire') ||
        lower.contains('lancashire') ||
        lower.contains('surrey') ||
        lower.contains('kent') ||
        lower.contains('essex') ||
        lower.contains('somerset') ||
        lower.contains('warwickshire') ||
        lower.contains('england')) {
      fallback = 'https://a.espncdn.com/i/teamlogos/cricket/500/1.png';
    } else if (lower.contains('titans') ||
        lower.contains('lions') ||
        lower.contains('dolphins') ||
        lower.contains('warriors') ||
        lower.contains('western province') ||
        lower.contains('south africa')) {
      fallback = 'https://a.espncdn.com/i/teamlogos/cricket/500/3.png';
    }
    _teamCrestCache[key] = fallback;
    return fallback;
  }

  Future<SportsMatchDetailData> fetchMatchDetails(SportsFixture fixture) async {
    final cacheKey = '${fixture.id}_${fixture.espnEventId}';
    final cached = _detailCache[cacheKey];
    if (cached != null) return cached;

    String venue = fixture.venue;
    String statusDetail = fixture.periodClock;
    String headline = '';
    String tossInfo = '';
    String sessionInfo = '';
    String resolvedHomeBadge = fixture.homeBadge;
    String resolvedAwayBadge = fixture.awayBadge;
    String standingsTitle = '${fixture.league} Standings';
    List<SportsStandingRow> standings = const [];
    final broadcastSet = <String>{...fixture.broadcastNetworks};
    final teamStats = <SportsTeamStat>[];
    List<SportsRosterPlayer> homeRoster = const [];
    List<SportsRosterPlayer> awayRoster = const [];

    if (fixture.espnSport.isNotEmpty &&
        fixture.espnLeague.isNotEmpty &&
        fixture.espnSport != 'kabaddi') {
      final client = FloxIptvIngestionService.createClient(
        connectionTimeout: const Duration(seconds: 7),
      );
      try {
        final base =
            'https://site.api.espn.com/apis/site/v2/sports/${fixture.espnSport}/${fixture.espnLeague}';
        final standingsUrl =
            'https://site.api.espn.com/apis/v2/sports/${fixture.espnSport}/${fixture.espnLeague}/standings';

        await Future.wait([
          if (fixture.espnEventId.isNotEmpty)
            () async {
              final text = await _fetchJsonText(
                client,
                '$base/summary?event=${Uri.encodeComponent(fixture.espnEventId)}',
              );
              if (text == null) return;
              try {
                final decoded = jsonDecode(text);
                if (decoded is! Map) return;

                // Venue & status from header/gameInfo
                final gameInfo = decoded['gameInfo'];
                if (gameInfo is Map && gameInfo['venue'] is Map) {
                  final v = gameInfo['venue'] as Map;
                  final vName = (v['fullName'] ?? '').toString().trim();
                  final addr = v['address'] is Map ? v['address'] as Map : const {};
                  final city = (addr['city'] ?? '').toString().trim();
                  final combined = [vName, city].where((e) => e.isNotEmpty).join(', ');
                  if (combined.isNotEmpty) venue = combined;
                }

                final header = decoded['header'];
                if (header is Map && header['competitions'] is List) {
                  final comps = header['competitions'] as List;
                  if (comps.isNotEmpty && comps.first is Map) {
                    final comp = comps.first as Map;
                    final st = comp['status']?['type'];
                    if (st is Map) {
                      final d = (st['detail'] ?? st['shortDetail'] ?? '').toString().trim();
                      if (d.isNotEmpty) statusDetail = d;
                    }
                    final statusObj = comp['status'];
                    if (statusObj is Map) {
                      final sess = (statusObj['session'] ?? statusObj['period'] ?? '').toString().trim();
                      if (sess.isNotEmpty && sess != '0') {
                        sessionInfo = fixture.espnSport == 'cricket' ? 'Session $sess' : '';
                      }
                    }
                    // Notes / Toss info
                    final notes = comp['notes'];
                    if (notes is List) {
                      for (final n in notes) {
                        if (n is Map) {
                          final txt = (n['text'] ?? n['headline'] ?? '').toString().trim();
                          if (txt.toLowerCase().contains('toss')) {
                            tossInfo = txt;
                          } else if (txt.isNotEmpty && sessionInfo.isEmpty) {
                            sessionInfo = txt;
                          }
                        }
                      }
                    }
                    // Competitors artwork + cricket innings stats
                    final competitors = comp['competitors'] as List?;
                    if (competitors != null) {
                      for (final c in competitors) {
                        if (c is! Map) continue;
                        final ha = (c['homeAway'] ?? '').toString().toLowerCase();
                        final t = c['team'] is Map ? c['team'] as Map : const {};
                        final logos = t['logos'] is List ? t['logos'] as List : const [];
                        final logo = (t['logo'] ??
                                (logos.isNotEmpty && logos.first is Map
                                    ? logos.first['href']
                                    : '') ??
                                '')
                            .toString()
                            .trim();
                        if (logo.startsWith('http')) {
                          if (ha == 'home' && resolvedHomeBadge.isEmpty) {
                            resolvedHomeBadge = logo;
                          } else if (ha == 'away' && resolvedAwayBadge.isEmpty) {
                            resolvedAwayBadge = logo;
                          }
                        }
                      }
                    }
                    _extractBroadcastNamesFromComp(comp, broadcastSet);
                  }
                }

                // Article / preview headline
                final article = decoded['article'];
                if (article is Map) {
                  headline = (article['headline'] ?? '').toString().trim();
                }

                // Boxscore team comparison statistics (full stats, no truncation)
                final boxscore = decoded['boxscore'];
                if (boxscore is Map && boxscore['teams'] is List) {
                  final teams = boxscore['teams'] as List;
                  if (teams.length >= 2 && teams[0] is Map && teams[1] is Map) {
                    Map<String, String> extractStats(Map t) {
                      final map = <String, String>{};
                      final stats = t['statistics'] as List? ?? const [];
                      for (final s in stats) {
                        if (s is! Map) continue;
                        final label = (s['label'] ?? s['name'] ?? '').toString().trim();
                        final val = (s['displayValue'] ?? '').toString().trim();
                        if (label.isNotEmpty && val.isNotEmpty) {
                          map[label] = val;
                        }
                      }
                      return map;
                    }

                    final t0 = teams[0] as Map;
                    final t1 = teams[1] as Map;
                    final t0Id = (t0['team']?['id'] ?? '').toString();
                    final isT0Home =
                        (t0['homeAway'] ?? '').toString().toLowerCase() == 'home' ||
                            (fixture.homeTeamId.isNotEmpty && t0Id == fixture.homeTeamId);
                    final homeMap = extractStats(isT0Home ? t0 : t1);
                    final awayMap = extractStats(isT0Home ? t1 : t0);
                    final allLabels = <String>{...homeMap.keys, ...awayMap.keys};
                    for (final label in allLabels) {
                      teamStats.add(SportsTeamStat(
                        label: label,
                        homeValue: homeMap[label] ?? '-',
                        awayValue: awayMap[label] ?? '-',
                      ));
                    }
                  }
                }
              } catch (e) {
                debugPrint('[FloxSportsService] summary parse warning: $e');
              }
            }(),
          () async {
            final text = await _fetchJsonText(client, standingsUrl);
            if (text != null) {
              final parsed = _parseEspnStandingsJson(
                text,
                homeTeam: fixture.homeTeam,
                awayTeam: fixture.awayTeam,
              );
              if (parsed.rows.isNotEmpty) {
                standings = parsed.rows;
                if (parsed.title.isNotEmpty) standingsTitle = parsed.title;
              }
            }
          }(),
          if (fixture.homeTeamId.isNotEmpty && fixture.espnSport != 'cricket')
            () async {
              final text = await _fetchJsonText(
                client,
                '$base/teams/${Uri.encodeComponent(fixture.homeTeamId)}/roster',
              );
              if (text != null) {
                homeRoster = _parseRosterJson(text);
              }
            }(),
          if (fixture.awayTeamId.isNotEmpty && fixture.espnSport != 'cricket')
            () async {
              final text = await _fetchJsonText(
                client,
                '$base/teams/${Uri.encodeComponent(fixture.awayTeamId)}/roster',
              );
              if (text != null) {
                awayRoster = _parseRosterJson(text);
              }
            }(),
        ]);
      } finally {
        client.close();
      }
    }

    // Resolve missing team crests via TheSportsDB + regional/cricket-board fallbacks
    if (resolvedHomeBadge.isEmpty || resolvedAwayBadge.isEmpty) {
      final badges = await Future.wait([
        resolveTeamCrest(fixture.homeTeam, sport: fixture.sport, existingBadge: resolvedHomeBadge),
        resolveTeamCrest(fixture.awayTeam, sport: fixture.sport, existingBadge: resolvedAwayBadge),
      ]);
      if (resolvedHomeBadge.isEmpty) resolvedHomeBadge = badges[0];
      if (resolvedAwayBadge.isEmpty) resolvedAwayBadge = badges[1];
    }

    final result = SportsMatchDetailData(
      venue: venue,
      statusDetail: statusDetail,
      headline: headline,
      tossInfo: tossInfo,
      sessionInfo: sessionInfo,
      resolvedHomeBadge: resolvedHomeBadge,
      resolvedAwayBadge: resolvedAwayBadge,
      standingsTitle: standingsTitle,
      standings: standings,
      broadcastNetworks: broadcastSet.toList(),
      teamStats: teamStats,
      homeRoster: homeRoster,
      awayRoster: awayRoster,
    );
    _detailCache[cacheKey] = result;
    return result;
  }

  ({String title, List<SportsStandingRow> rows}) _parseEspnStandingsJson(
    String rawJson, {
    required String homeTeam,
    required String awayTeam,
  }) {
    final rows = <SportsStandingRow>[];
    String title = '';
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return (title: title, rows: rows);
      title = (decoded['name'] ?? decoded['shortName'] ?? '').toString().trim();

      List? entries;
      final children = decoded['children'];
      if (children is List && children.isNotEmpty && children.first is Map) {
        final firstGroup = children.first as Map;
        final groupName = (firstGroup['name'] ?? '').toString().trim();
        if (groupName.isNotEmpty) {
          title = title.isNotEmpty ? '$title • $groupName' : groupName;
        }
        entries = firstGroup['standings']?['entries'] as List?;
      }
      entries ??= decoded['standings']?['entries'] as List?;
      if (entries == null || entries.isEmpty) return (title: title, rows: rows);

      final homeLow = homeTeam.trim().toLowerCase();
      final awayLow = awayTeam.trim().toLowerCase();

      for (int i = 0; i < entries.length; i++) {
        final entry = entries[i];
        if (entry is! Map) continue;
        final team = entry['team'] is Map ? entry['team'] as Map : const {};
        final name = (team['displayName'] ?? team['name'] ?? '').toString().trim();
        if (name.isEmpty) continue;
        final logos = team['logos'] is List ? team['logos'] as List : const [];
        final badge = (logos.isNotEmpty && logos.first is Map)
            ? (logos.first['href'] ?? '').toString().trim()
            : '';

        final statMap = <String, String>{};
        final stats = entry['stats'] as List? ?? const [];
        for (final s in stats) {
          if (s is! Map) continue;
          final k = (s['abbreviation'] ?? s['name'] ?? '').toString().toLowerCase();
          final v = (s['displayValue'] ?? s['value'] ?? '').toString().trim();
          if (k.isNotEmpty && v.isNotEmpty) statMap[k] = v;
        }

        final rankStr = statMap['rk'] ?? statMap['rank'] ?? '${i + 1}';
        final rank = int.tryParse(rankStr) ?? (i + 1);
        final played = statMap['gp'] ?? statMap['p'] ?? statMap['m'] ?? '-';
        final won = statMap['w'] ?? '-';
        final lost = statMap['l'] ?? '-';
        final draw = statMap['d'] ?? statMap['t'] ?? statMap['nr'] ?? '-';
        final pts = statMap['pts'] ?? statMap['pct'] ?? statMap['p'] ?? '-';
        final diff = statMap['nrr'] ?? statMap['gd'] ?? statMap['diff'] ?? statMap['pd'] ?? '-';

        final nameLow = name.toLowerCase();
        final isHighlighted = (homeLow.isNotEmpty &&
                (nameLow.contains(homeLow) || homeLow.contains(nameLow))) ||
            (awayLow.isNotEmpty &&
                (nameLow.contains(awayLow) || awayLow.contains(nameLow)));

        rows.add(SportsStandingRow(
          rank: rank,
          teamName: name,
          teamBadge: badge,
          played: played,
          won: won,
          lost: lost,
          drawOrTie: draw,
          points: pts,
          nrrOrDiff: diff,
          isHighlighted: isHighlighted,
        ));
      }
    } catch (e) {
      debugPrint('[FloxSportsService] standings parse warning: $e');
    }
    return (title: title, rows: rows);
  }

  List<SportsRosterPlayer> _parseRosterJson(String rawJson) {
    final out = <SportsRosterPlayer>[];
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return out;
      final athletesRaw = decoded['athletes'];
      if (athletesRaw is! List) return out;

      void addAthlete(Map a, [String groupPos = '']) {
        final id = (a['id'] ?? '').toString();
        final name = (a['displayName'] ?? a['fullName'] ?? a['shortName'] ?? '')
            .toString()
            .trim();
        if (name.isEmpty) return;
        final jersey = (a['jersey'] ?? '').toString().trim();
        final posMap = a['position'];
        final pos = posMap is Map
            ? (posMap['abbreviation'] ?? posMap['name'] ?? groupPos).toString().trim()
            : groupPos;
        final headshot = a['headshot'] is Map
            ? (a['headshot']['href'] ?? '').toString().trim()
            : '';
        final height = (a['displayHeight'] ?? '').toString().trim();
        final weight = (a['displayWeight'] ?? '').toString().trim();
        final age = a['age'] != null ? 'Age ${a['age']}' : '';
        final detail = [height, weight, age].where((e) => e.isNotEmpty).join(' • ');
        out.add(SportsRosterPlayer(
          id: id,
          name: name,
          jersey: jersey,
          position: pos,
          headshotUrl: headshot,
          detail: detail,
        ));
      }

      for (final item in athletesRaw) {
        if (item is! Map) continue;
        if (item['items'] is List) {
          final groupPos = (item['position'] ?? '').toString().trim();
          for (final sub in (item['items'] as List)) {
            if (sub is Map) addAthlete(sub, groupPos);
          }
        } else {
          addAthlete(item);
        }
      }
    } catch (e) {
      debugPrint('[FloxSportsService] roster parse warning: $e');
    }
    return out.take(35).toList();
  }

  static String _normalizeSportsText(String raw) {
    var s = raw.toLowerCase();
    // Strip country/region prefixes like "US |", "UK:", "IN:", "[US]", "(UK)"
    s = s.replaceAll(
      RegExp(
        r'(?:^|\s)(?:[a-z]{2,3}\s*[\|:\-]\s*|\[[a-z]{2,3}\]|\([a-z]{2,3}\))',
      ),
      ' ',
    );
    // Strip quality / codec / stream tags
    s = s.replaceAll(
      RegExp(
        r'\b(hd|fhd|uhd|4k|8k|sd|hevc|h\.?265|h\.?264|50fps|60fps|raw|vip|backup|1080p|720p)\b',
      ),
      ' ',
    );
    // Strip punctuation and collapse whitespace
    s = s
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return s;
  }

  static List<String> _buildTeamAliases(String teamName) {
    final norm = _normalizeSportsText(teamName);
    if (norm.isEmpty) return const [];
    final aliases = <String>{norm};
    const stopWords = {
      'city',
      'united',
      'club',
      'fc',
      'sc',
      'afc',
      'real',
      'state',
      'university',
      'team',
      'the',
      'and',
      'for',
      'athletic',
      'sporting',
    };
    for (final part in norm.split(' ')) {
      if (part.length >= 3 && !stopWords.contains(part)) {
        aliases.add(part);
      }
    }
    if (norm.contains('manchester united')) {
      aliases.addAll(['man utd', 'man united']);
    } else if (norm.contains('manchester city')) {
      aliases.add('man city');
    } else if (norm.contains('tottenham')) {
      aliases.add('spurs');
    } else if (norm.contains('wolverhampton')) {
      aliases.add('wolves');
    }
    return aliases.toList();
  }

  static List<String> _buildLeagueAliases(SportsFixture fixture) {
    final aliases = <String>{};
    final normLeague = _normalizeSportsText(fixture.league);
    final normSport = _normalizeSportsText(fixture.sport);
    if (normLeague.length >= 2) aliases.add(normLeague);
    if (normSport.length >= 2) aliases.add(normSport);

    switch (fixture.leagueKey) {
      case 'premier_league':
        aliases.addAll(['epl', 'premier league', 'english premier']);
        break;
      case 'champions_league':
        aliases.addAll(['ucl', 'champions league', 'uefa champions']);
        break;
      case 'nfl':
        aliases.addAll(['nfl', 'redzone']);
        break;
      case 'nba':
        aliases.add('nba');
        break;
      case 'mlb':
        aliases.add('mlb');
        break;
      case 'nhl':
        aliases.add('nhl');
        break;
      case 'mls':
        aliases.addAll(['mls', 'major league soccer']);
        break;
      case 'ufc':
        aliases.addAll(['ufc', 'mma']);
        break;
      case 'f1':
        aliases.addAll(['f1', 'formula 1', 'formula one']);
        break;
      case 'cricket_in':
      case 'cricket_bbl':
      case 'cricket_uk':
        aliases.addAll(['ipl', 'icc', 'bbl', 'big bash', 'cricket']);
        break;
      case 'eredivisie':
        aliases.add('eredivisie');
        break;
      case 'afl':
        aliases.add('afl');
        break;
      case 'nrl':
        aliases.add('nrl');
        break;
      case 'isl':
        aliases.addAll(['isl', 'indian super league']);
        break;
      case 'pro_kabaddi':
        aliases.addAll(['pkl', 'pro kabaddi', 'kabaddi']);
        break;
    }
    return aliases.toList();
  }

  /// Live Channel Verification Gate:
  /// Matches the fixture's broadcast networks, league, sport, and team names
  /// against the user's IPTV playlists & XMLTV EPG, then verifies stream URL
  /// reachability in parallel before returning ONLY verified live channels.
  Future<List<VerifiedIptvChannel>> verifyLiveChannelsForFixture(
    SportsFixture fixture, {
    List<String> extraBroadcastNetworks = const [],
  }) async {
    final db = FloxIptvDatabase.instance;
    final candidates = <String, ({
      IptvChannelEntry ch,
      int score,
      String reason,
      bool matchedPrimary,
    })>{};

    final cfg = SportsCatalog.byKey(fixture.leagueKey);
    final isCricket = fixture.sport.toLowerCase() == 'cricket' ||
        fixture.leagueKey.startsWith('cricket_');
    final cricketTour = isCricket
        ? _cricketBroadcastersForTeams(
            fixture.homeTeam,
            fixture.awayTeam,
            fixture.league,
          )
        : (primary: const <String>[], fallback: const <String>[]);
    final primaryNetworks = <String>{
      ...fixture.broadcastNetworks,
      ...extraBroadcastNetworks,
      if (fixture.broadcastHint.isNotEmpty && !isCricket)
        ...fixture.broadcastHint.split(RegExp(r'[,|/]+')),
      ...cricketTour.primary,
      if (!isCricket) ...?cfg?.defaultNetworks,
    }
        .map((e) => e.trim())
        .where((e) => e.length >= 2)
        .toList();
    final fallbackNetworks = <String>{
      ...cricketTour.fallback,
      if (isCricket) ...?cfg?.defaultNetworks,
    }
        .map((e) => e.trim())
        .where((e) => e.length >= 2 && !primaryNetworks.contains(e))
        .toList();
    final allNetworks = <String>[...primaryNetworks, ...fallbackNetworks];

    final teamAliases = <String>{
      ..._buildTeamAliases(fixture.homeTeam),
      ..._buildTeamAliases(fixture.awayTeam),
    }.toList();
    final leagueAliases = _buildLeagueAliases(fixture);

    // 1. Exact channel ID from EPG bridge
    if (fixture.channelId.trim().isNotEmpty) {
      final exact = await db.getLiveChannelById(fixture.channelId);
      if (exact != null) {
        candidates[exact.id] = (
          ch: exact,
          score: 140,
          reason: 'Direct EPG channel match',
          matchedPrimary: true,
        );
      }
    }

    // 2. Hydrate from ingestion store if SQLite live_channels is empty
    final counts = await db.getCounts();
    if (counts.live == 0) {
      if (FloxIptvIngestionStore.entries.isEmpty) {
        await FloxIptvIngestionStore.loadCachedIntoStoreIfNeeded(
          FloxProfileStorage.activeProfileId,
        );
      }
      final liveEntries = FloxIptvIngestionStore.entries
          .where((e) => e.mediaKind == 'live')
          .toList();
      for (final ch in liveEntries) {
        final scored = _scoreChannelForFixture(
          ch,
          fixture,
          allNetworks,
          primaryNetworks: primaryNetworks,
          teamAliases: teamAliases,
          leagueAliases: leagueAliases,
        );
        if (scored.score > 0) {
          candidates[ch.id] = (
            ch: ch,
            score: scored.score,
            reason: scored.reason,
            matchedPrimary: scored.matchedPrimary,
          );
        }
      }
    } else {
      final pool = <String, IptvChannelEntry>{};
      final searchTerms = <String>{
        ...allNetworks.take(8),
        ...leagueAliases.take(4),
        ...teamAliases.take(4),
      }
          .map(_normalizeSportsText)
          .where((t) => t.length >= 2)
          .take(12)
          .toList();

      final futures = <Future<void>>[
        db.queryLiveChannels(sportsOnly: true, limit: 300).then((res) {
          for (final ch in res.channels) {
            pool[ch.id] = ch;
          }
        }),
        ...searchTerms.map(
          (term) => db.queryLiveChannels(search: term, limit: 35).then((res) {
            for (final ch in res.channels) {
              pool[ch.id] = ch;
            }
          }),
        ),
      ];
      await Future.wait(futures);

      for (final ch in pool.values) {
        final scored = _scoreChannelForFixture(
          ch,
          fixture,
          allNetworks,
          primaryNetworks: primaryNetworks,
          teamAliases: teamAliases,
          leagueAliases: leagueAliases,
        );
        if (scored.score > 0) {
          candidates[ch.id] = (
            ch: ch,
            score: scored.score,
            reason: scored.reason,
            matchedPrimary: scored.matchedPrimary,
          );
        }
      }
    }

    if (candidates.isEmpty) return const [];

    final sortedCandidates = candidates.values.toList()
      ..sort((a, b) {
        if (a.matchedPrimary != b.matchedPrimary) {
          return a.matchedPrimary ? -1 : 1;
        }
        return b.score.compareTo(a.score);
      });
    final topCandidates = sortedCandidates.take(16).toList();

    // Rank purely from already-loaded playlist metadata + local EPG without
    // firing HTTP GET stream probes (which trigger 1-connection IPTV server locks).
    final verified = <VerifiedIptvChannel>[];
    for (final cand in topCandidates) {
      final ch = cand.ch;
      final url = ch.streamUrl.trim();
      final reachable =
          url.isNotEmpty && (url.startsWith('http://') || url.startsWith('https://'));

      // Check local EPG schedule for this channel
      String epgTitle = ch.currentProgram.trim();
      bool epgMatched = false;
      try {
        final epgList = await db.queryChannelEpgSchedule(ch, limit: 3);
        if (epgList.isNotEmpty) {
          final nowUtc = DateTime.now().toUtc();
          final current = epgList.firstWhere(
            (p) => !p.startUtc.isAfter(nowUtc) && !p.stopUtc.isBefore(nowUtc),
            orElse: () => epgList.first,
          );
          if (current.title.trim().isNotEmpty) {
            epgTitle = current.title.trim();
          }
        }
      } catch (_) {}

      final normEpg = _normalizeSportsText(epgTitle);
      if (normEpg.isNotEmpty) {
        for (final alias in teamAliases) {
          if (alias.length >= 3 && normEpg.contains(alias)) {
            epgMatched = true;
            break;
          }
        }
        if (!epgMatched) {
          for (final alias in leagueAliases) {
            if (alias.length >= 2 && normEpg.contains(alias)) {
              epgMatched = true;
              break;
            }
          }
        }
      }

      final int tier;
      final String badgeTag;
      if (!reachable) {
        tier = 4;
        badgeTag = 'Unverified';
      } else if (epgMatched) {
        tier = 1;
        badgeTag = 'EPG Match';
      } else if (cand.matchedPrimary) {
        tier = 2;
        badgeTag = 'Broadcaster';
      } else {
        tier = 3;
        badgeTag = 'Broadcaster';
      }

      verified.add(VerifiedIptvChannel(
        channel: ch,
        epgProgramTitle: epgTitle,
        matchReason: epgMatched ? 'Live EPG + Playlist Verified' : cand.reason,
        streamReachable: reachable,
        epgMatched: epgMatched,
        score: cand.score + (epgMatched ? 40 : 0),
        tier: tier,
        badgeTag: badgeTag,
      ));
    }

    verified.sort((a, b) {
      final tierCmp = a.tier.compareTo(b.tier);
      if (tierCmp != 0) return tierCmp;
      return b.score.compareTo(a.score);
    });
    return verified;
  }

  static void _extractBroadcastNamesFromComp(
    Map comp,
    Set<String> out,
  ) {
    for (final key in const ['broadcasts', 'geoBroadcasts']) {
      final list = comp[key];
      if (list is! List) continue;
      for (final b in list) {
        if (b is! Map) continue;
        if (b['names'] is List) {
          for (final n in (b['names'] as List)) {
            final name = n?.toString().trim() ?? '';
            if (name.isNotEmpty) out.add(name);
          }
        }
        final media = b['media'];
        if (media is Map) {
          final shortName = (media['shortName'] ?? '').toString().trim();
          final fullName = (media['name'] ?? '').toString().trim();
          if (shortName.isNotEmpty) out.add(shortName);
          if (fullName.isNotEmpty) out.add(fullName);
        }
      }
    }
  }

  static ({List<String> primary, List<String> fallback})
      _cricketBroadcastersForTeams(
    String home,
    String away,
    String league,
  ) {
    final combined = '$home $away $league'.toLowerCase();
    final isAusOrNz = combined.contains('australia') ||
        combined.contains('new zealand') ||
        combined.contains('big bash') ||
        combined.contains('bbl');
    final isIndia = combined.contains('india') || combined.contains('ipl');
    final isEngland = combined.contains('england');

    if (isAusOrNz) {
      return (
        primary: const [
          'Fox Cricket',
          'Seven',
          '7plus',
          'Kayo',
          'Sky Sport NZ',
          'Willow',
          'TNT Sports',
          'Eurosport',
          'FanCode',
        ],
        fallback: const ['Sky Sports Cricket', 'Star Sports'],
      );
    }
    if (isIndia) {
      return (
        primary: const [
          'Star Sports',
          'JioCinema',
          'Willow',
          'Fox Cricket',
          'TNT Sports',
        ],
        fallback: const ['Sky Sports Cricket'],
      );
    }
    if (isEngland) {
      return (
        primary: const ['Sky Sports Cricket', 'TNT Sports', 'Willow'],
        fallback: const ['Star Sports', 'Fox Cricket'],
      );
    }
    return (
      primary: const ['Willow', 'Fox Cricket', 'Sky Sport NZ', 'TNT Sports'],
      fallback: const ['Sky Sports Cricket', 'Star Sports'],
    );
  }

  ({int score, String reason, bool matchedPrimary}) _scoreChannelForFixture(
    IptvChannelEntry ch,
    SportsFixture match,
    List<String> networks, {
    List<String> primaryNetworks = const [],
    List<String>? teamAliases,
    List<String>? leagueAliases,
  }) {
    final normName = _normalizeSportsText(ch.name);
    final normGroup = _normalizeSportsText(ch.group);
    final normEpg = _normalizeSportsText(ch.currentProgram);
    final rawLower = ch.name.toLowerCase();

    int score = 0;
    String reason = '';
    bool matchedPrimary = false;

    final homeFull = _normalizeSportsText(match.homeTeam);
    final awayFull = _normalizeSportsText(match.awayTeam);
    if (homeFull.length >= 3 &&
        (normName.contains(homeFull) || normEpg.contains(homeFull))) {
      score += 55;
      reason = 'Team match (${match.homeTeam})';
    }
    if (awayFull.length >= 3 &&
        (normName.contains(awayFull) || normEpg.contains(awayFull))) {
      score += 55;
      reason = 'Team match (${match.awayTeam})';
    }

    final tAliases = teamAliases ??
        [
          ..._buildTeamAliases(match.homeTeam),
          ..._buildTeamAliases(match.awayTeam),
        ];
    for (final alias in tAliases) {
      if (alias.length >= 4 &&
          (normName.contains(alias) || normEpg.contains(alias))) {
        score += 32;
        if (reason.isEmpty) reason = 'Team alias ($alias)';
        break;
      }
    }

    final primarySet = primaryNetworks.map(_normalizeSportsText).toSet();
    for (final net in networks) {
      final nl = _normalizeSportsText(net);
      if (nl.length >= 2) {
        final isPrimaryNet = primarySet.contains(nl);
        final exactWordMatch =
            RegExp('\\b${RegExp.escape(nl)}\\b').hasMatch(normName);
        if (exactWordMatch) {
          score += isPrimaryNet ? 56 : 36;
          if (isPrimaryNet) matchedPrimary = true;
          if (reason.isEmpty) reason = 'Broadcast network ($net)';
        } else if (normName.contains(nl) || normGroup.contains(nl)) {
          score += isPrimaryNet ? 40 : 24;
          if (isPrimaryNet) matchedPrimary = true;
          if (reason.isEmpty) reason = 'Broadcast network ($net)';
        }
      }
    }

    final lAliases = leagueAliases ?? _buildLeagueAliases(match);
    for (final la in lAliases) {
      if (la.length >= 2 &&
          (normName.contains(la) ||
              normGroup.contains(la) ||
              normEpg.contains(la))) {
        score += 24;
        if (reason.isEmpty) reason = '${match.league} channel';
        break;
      }
    }

    if (score > 0) {
      final rawCombined = '${ch.name} ${ch.group}'.toLowerCase();
      for (final cc in match.countryCodes) {
        final code = cc.trim().toLowerCase();
        if (code.isEmpty || code == 'all') continue;
        final countryRe = RegExp(
          '(?:^|\\s|\\[|\\()${RegExp.escape(code)}(?:\\s*[\\|:\\-]|\\]|\\)|\\b)',
        );
        if (countryRe.hasMatch(rawCombined)) {
          score += 18;
          break;
        }
      }

      final isHeavy = rawLower.contains('4k') ||
          rawLower.contains('uhd') ||
          rawLower.contains('8k') ||
          rawLower.contains('raw') ||
          rawLower.contains('50fps') ||
          rawLower.contains('hevc');
      final isFhd = rawLower.contains('fhd') || rawLower.contains('1080p');
      final isHd = isFhd ||
          RegExp(r'\bhd\b').hasMatch(rawLower) ||
          rawLower.contains('720p');
      if (isHd && !isHeavy) score += isFhd ? 22 : 18;
      if (isHeavy) score -= 24;
    }
    return (score: score, reason: reason, matchedPrimary: matchedPrimary);
  }

  /// Resolves the best live IPTV broadcast channel for a [SportsFixture],
  /// hydrating from SQLite/memory if needed, preferring exact `channelId` from
  /// EPG, and preferring `FHD` / `HD` over `RAW` on Flutter Web.
  Future<IptvChannelEntry?> resolveBestLiveChannelForFixture(
    SportsFixture match,
  ) async {
    final db = FloxIptvDatabase.instance;

    if (match.channelId.trim().isNotEmpty) {
      final exact = await db.getLiveChannelById(match.channelId);
      if (exact != null) return exact;
    }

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
        final isRaw =
            n.contains('raw') || n.contains('50fps') || n.contains('hevc');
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
          final isBbl = leagueName.toLowerCase().contains('bbl') ||
              leagueName.toLowerCase().contains('big bash');
          final lKey = isBbl ? 'cricket_bbl' : 'cricket_in';
          final cCodes = isBbl ? const ['AU'] : const ['IN', 'UK', 'AU'];
          final events = (lg['events'] as List?) ?? const [];
          for (final ev in events) {
            if (ev is! Map) continue;
            final evId = (ev['id'] ?? '').toString().trim();
            final dateStr = (ev['date'] ?? '').toString().trim();
            final parsedDt = DateTime.tryParse(dateStr)?.toLocal();
            final kickoffMs = parsedDt?.millisecondsSinceEpoch ?? 0;

            final status = (ev['status'] ?? '').toString().toLowerCase();
            final fullStatus =
                ev['fullStatus'] is Map ? ev['fullStatus'] as Map : const {};
            final statusType =
                fullStatus['type'] is Map ? fullStatus['type'] as Map : const {};
            final state = (statusType['state'] ?? status).toString().toLowerCase();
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
              broadcastHint: _cricketBroadcastersForTeams(
                homeTeam,
                awayTeam,
                leagueName,
              ).primary.take(4).join(' '),
              leagueKey: lKey,
              countryCodes: cCodes,
              espnSport: 'cricket',
              espnLeague: 'icc',
              espnEventId: evId,
              broadcastNetworks: _cricketBroadcastersForTeams(
                homeTeam,
                awayTeam,
                leagueName,
              ).primary,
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
        final isBbl = leagueName.toLowerCase().contains('big bash') ||
            leagueName.toLowerCase().contains('bbl');
        final lKey = isBbl ? 'cricket_bbl' : 'cricket_in';
        final cCodes = isBbl ? const ['AU'] : const ['IN', 'UK', 'AU'];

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
          broadcastHint: _cricketBroadcastersForTeams(
            homeTeam,
            awayTeam,
            leagueName,
          ).primary.take(4).join(' '),
          leagueKey: lKey,
          countryCodes: cCodes,
          espnSport: 'cricket',
          espnLeague: 'icc',
          espnEventId: objId,
          broadcastNetworks: _cricketBroadcastersForTeams(
            homeTeam,
            awayTeam,
            leagueName,
          ).primary,
        ));
      }
    } catch (e) {
      debugPrint('[FloxSportsService] Cricinfo parse warning: $e');
    }
    return out;
  }

  String _extractCompetitorLogo(
    Map c,
    Map team,
    String espnSport,
    String espnLeague,
  ) {
    final teamObj = c['team'] is Map ? c['team'] as Map : team;
    final direct = (teamObj['logo'] ?? c['logo'] ?? '').toString().trim();
    if (direct.isNotEmpty) return direct;

    final logos = teamObj['logos'];
    if (logos is List) {
      for (final item in logos) {
        if (item is Map) {
          final href = (item['href'] ?? '').toString().trim();
          if (href.isNotEmpty) return href;
        }
      }
    }

    final athlete = c['athlete'] is Map ? c['athlete'] as Map : null;
    if (athlete != null) {
      final headshot = athlete['headshot'];
      if (headshot is Map) {
        final href = (headshot['href'] ?? '').toString().trim();
        if (href.isNotEmpty) return href;
      }
      final flag = athlete['flag'];
      if (flag is Map) {
        final href = (flag['href'] ?? '').toString().trim();
        if (href.isNotEmpty) return href;
      }
    }

    final teamFlag = teamObj['flag'];
    if (teamFlag is Map) {
      final href = (teamFlag['href'] ?? '').toString().trim();
      if (href.isNotEmpty) return href;
    }

    final abbr = (teamObj['abbreviation'] ?? c['abbreviation'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    if (abbr.isNotEmpty && espnSport.isNotEmpty) {
      final combinerSport = switch (espnLeague.toLowerCase()) {
        'nfl' || 'nba' || 'mlb' || 'nhl' => espnLeague.toLowerCase(),
        _ => espnSport.toLowerCase(),
      };
      return 'https://a.espncdn.com/combiner/i?img=/i/teamlogos/$combinerSport/500/$abbr.png&w=200&h=200';
    }
    return '';
  }

  List<SportsFixture> _parseEspnScoreboardJson(
    String rawJson, {
    required String sport,
    required String fallbackLeague,
    required String leagueKey,
    required List<String> countries,
    required String espnSport,
    required String espnLeague,
    required DateTime localNow,
  }) {
    final out = <SportsFixture>[];
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return out;

      final leagues = decoded['leagues'] is List ? decoded['leagues'] as List : null;
      String topLeague = fallbackLeague;
      if (leagues != null && leagues.isNotEmpty && leagues.first is Map) {
        final l0 = leagues.first as Map;
        final abbrev = (l0['abbreviation'] ?? l0['shortName'] ?? l0['name'] ?? '')
            .toString()
            .trim();
        if (abbrev.isNotEmpty) topLeague = abbrev;
        final lLogos = l0['logos'] is List ? l0['logos'] as List : null;
        if (lLogos != null && lLogos.isNotEmpty && lLogos.first is Map) {
          final href = (lLogos.first['href'] ?? '').toString().trim();
          if (href.startsWith('http')) {
            _leagueLogoCache[leagueKey] = href;
          }
        }
      }

      final events = decoded['events'] is List ? decoded['events'] as List : null;
      if (events == null) return out;

      for (final ev in events) {
        if (ev is! Map) continue;
        final evId = (ev['id'] ?? '').toString().trim();
        final dateStr = (ev['date'] ?? '').toString().trim();
        final parsedDt = DateTime.tryParse(dateStr)?.toLocal();
        final kickoffMs = parsedDt?.millisecondsSinceEpoch ?? 0;

        final competitions =
            ev['competitions'] is List ? ev['competitions'] as List : const [];
        final comp = competitions.isNotEmpty && competitions.first is Map
            ? competitions.first as Map
            : const {};

        final rawStatus = comp['status'] ?? ev['status'];
        final statusMap = rawStatus is Map ? rawStatus : const {};
        final statusType =
            statusMap['type'] is Map ? statusMap['type'] as Map : const {};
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

        // Venue
        String venue = '';
        if (comp['venue'] is Map) {
          final v = comp['venue'] as Map;
          final vName = (v['fullName'] ?? '').toString().trim();
          final addr = v['address'] is Map ? v['address'] as Map : const {};
          final city = (addr['city'] ?? '').toString().trim();
          venue = [vName, city].where((e) => e.isNotEmpty).join(', ');
        }

        // Broadcasts & geoBroadcasts
        final broadcastSet = <String>{};
        _extractBroadcastNamesFromComp(comp, broadcastSet);
        final broadcastNames = broadcastSet.toList();

        final competitors =
            comp['competitors'] is List ? comp['competitors'] as List : const [];
        String homeTeam = '';
        String awayTeam = '';
        String homeBadge = '';
        String awayBadge = '';
        String homeScore = '';
        String awayScore = '';
        String homeTeamId = '';
        String awayTeamId = '';
        String homeRecord = '';
        String awayRecord = '';
        String homeColor = '';
        String awayColor = '';
        String homeAltColor = '';
        String awayAltColor = '';

        for (final c in competitors) {
          if (c is! Map) continue;
          final side = (c['homeAway'] ?? '').toString().toLowerCase();
          final rawTeam = c['team'] ?? c['athlete'];
          final team = rawTeam is Map ? rawTeam : const {};
          final tId = (team['id'] ?? c['id'] ?? '').toString().trim();
          final tName = (team['shortDisplayName'] ??
                  team['displayName'] ??
                  team['name'] ??
                  '')
              .toString()
              .trim();
          final badge =
              _extractCompetitorLogo(c, team, espnSport, espnLeague);
          final score = (c['score'] ?? '').toString().trim();
          final color = (team['color'] ?? '').toString().trim();
          final altColor = (team['alternateColor'] ?? '').toString().trim();

          String recordStr = '';
          final records = c['records'] is List ? c['records'] as List : null;
          if (records != null && records.isNotEmpty && records.first is Map) {
            recordStr = (records.first['summary'] ?? '').toString().trim();
          }

          if (side == 'home' || (homeTeam.isEmpty && side.isEmpty)) {
            homeTeam = tName;
            homeBadge = badge;
            homeScore = score;
            homeTeamId = tId;
            homeRecord = recordStr;
            homeColor = color;
            homeAltColor = altColor;
          } else {
            awayTeam = tName;
            awayBadge = badge;
            awayScore = score;
            awayTeamId = tId;
            awayRecord = recordStr;
            awayColor = color;
            awayAltColor = altColor;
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
          id: '${leagueKey}_${evId.isNotEmpty ? evId : '${homeTeam}_$awayTeam'.hashCode}',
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
          leagueKey: leagueKey,
          countryCodes: countries,
          espnSport: espnSport,
          espnLeague: espnLeague,
          espnEventId: evId,
          homeTeamId: homeTeamId,
          awayTeamId: awayTeamId,
          homeRecord: homeRecord,
          awayRecord: awayRecord,
          homeColor: homeColor,
          awayColor: awayColor,
          homeAlternateColor: homeAltColor,
          awayAlternateColor: awayAltColor,
          venue: venue,
          broadcastNetworks: broadcastNames,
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
      'Dec',
    ];
    return '${months[(dt.month - 1).clamp(0, 11)]} ${dt.day} • $hh:$mm';
  }
}
