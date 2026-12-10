import 'flox_platform_io.dart' as flox_io;
import 'dart:async';
import 'package:flutter/foundation.dart'
    show ValueListenable, compute, debugPrint, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'flox_media_engine.dart';
import 'flox_typography.dart';
import 'iptv_ingestion.dart';
import 'player_screen.dart';
import 'profile_storage.dart';
import 'settings_screen.dart';
import 'settings_theme_store.dart';
import 'tv_focus.dart';

export 'iptv_ingestion.dart';

/// Multi-level Sports filter helpers (`Category: Sports` -> `Region` -> `Sport/League`).
class FloxIptvSportsFilter {
  static const List<String> regionOptions = [
    'All Regions',
    'US',
    'UK',
    'India',
    'CA',
    'AU',
    'Global',
  ];

  static const List<String> sportOptions = [
    'All Sports',
    'NFL',
    'NBA',
    'Cricket',
    'Tennis',
    'Football / Soccer',
    'Motorsport',
  ];

  static final RegExp _usPrefixRe = RegExp(
    r'(^|[\s\|\[:\-/])(US|USA|U\.S\.)($|[\s\|\]:\-/])',
  );
  static final RegExp _ukPrefixRe = RegExp(
    r'(^|[\s\|\[:\-/])(UK|GB|GBR|ENG)($|[\s\|\]:\-/])',
  );
  static final RegExp _inPrefixRe = RegExp(
    r'(^|[\s\|\[:\-/])(IN|IND)($|[\s\|\]:\-/])',
  );
  static final RegExp _caPrefixRe = RegExp(
    r'(^|[\s\|\[:\-/])(CA|CAN)($|[\s\|\]:\-/])',
  );
  static final RegExp _auPrefixRe = RegExp(
    r'(^|[\s\|\[:\-/])(AU|AUS)($|[\s\|\]:\-/])',
  );

  static String _haystack(IptvChannelEntry ch) =>
      '${ch.group.trim()} ${ch.name.trim()}'.toLowerCase();

  static bool matchesSportsChannel(IptvChannelEntry ch) {
    final g = ch.group.toLowerCase();
    final hay = _haystack(ch);
    if (g.contains('sport') || hay.contains('sports')) return true;
    const hints = [
      'nfl',
      'redzone',
      'sunday ticket',
      'nba',
      'cricket',
      'willow',
      'star sports',
      'ptv sports',
      'ten sports',
      'sony ten',
      'tennis',
      'atp',
      'wta',
      'espn',
      'fox sports',
      'fs1',
      'fs2',
      'sky sports',
      'tnt sports',
      'bt sport',
      'bein',
      'dazn',
      'f1',
      'formula 1',
      'motogp',
      'nascar',
      'indycar',
      'motorsport',
      'premier league',
      'champions league',
      'laliga',
      'bundesliga',
      'serie a',
      'soccer',
      'football',
      'tsn',
      'sportsnet',
      'ufc',
      'boxing',
      'ppv',
      'nhl',
      'mlb',
      'golf',
    ];
    for (final h in hints) {
      if (hay.contains(h)) return true;
    }
    return false;
  }

  static bool matchesRegion(IptvChannelEntry ch, String region) {
    if (region == 'All Regions' || region == 'All' || region.isEmpty) {
      return true;
    }
    final upper = '${ch.group.trim()} ${ch.name.trim()}'.toUpperCase();
    final isUs = _usPrefixRe.hasMatch(upper) ||
        upper.contains('UNITED STATES') ||
        upper.contains('AMERICAN') ||
        upper.contains('NFL') ||
        upper.contains('NBA TV') ||
        upper.contains('REDZONE') ||
        upper.contains('SUNDAY TICKET') ||
        upper.contains('FOX SPORTS') ||
        upper.contains('FS1') ||
        upper.contains('FS2') ||
        upper.contains('ESPN') ||
        upper.contains('CBS SPORTS') ||
        upper.contains('NBC SPORTS') ||
        upper.contains('USA NETWORK');
    final isUk = _ukPrefixRe.hasMatch(upper) ||
        upper.contains('UNITED KINGDOM') ||
        upper.contains('BRITISH') ||
        upper.contains('SKY SPORTS') ||
        upper.contains('TNT SPORTS') ||
        upper.contains('BT SPORT') ||
        upper.contains('PREMIER SPORTS') ||
        upper.contains('MUTV') ||
        upper.contains('LFCTV');
    final isIn = _inPrefixRe.hasMatch(upper) ||
        upper.contains('INDIA') ||
        upper.contains('STAR SPORTS') ||
        upper.contains('SONY TEN') ||
        upper.contains('SONY SIX') ||
        upper.contains('SONYLIV') ||
        upper.contains('JIO') ||
        upper.contains('DD SPORTS') ||
        upper.contains('FANCODE');
    final isCa = _caPrefixRe.hasMatch(upper) ||
        upper.contains('CANADA') ||
        upper.contains('SPORTSNET') ||
        RegExp(r'(^|[\s\|\[:\-/])TSN(\d|\s|$)').hasMatch(upper) ||
        upper.contains('RDS ');
    final isAu = _auPrefixRe.hasMatch(upper) ||
        upper.contains('AUSTRALIA') ||
        upper.contains('FOX CRICKET') ||
        upper.contains('FOX FOOTY') ||
        upper.contains('FOX LEAGUE') ||
        upper.contains('KAYO') ||
        upper.contains('FOXTEL') ||
        upper.contains('OPTUS') ||
        upper.contains('STAN SPORT');

    switch (region) {
      case 'US':
        return isUs;
      case 'UK':
        return isUk;
      case 'India':
      case 'IN':
        return isIn;
      case 'CA':
        return isCa;
      case 'AU':
        return isAu;
      case 'Global':
        return upper.contains('GLOBAL') ||
            upper.contains('INTL') ||
            upper.contains('INTERNATIONAL') ||
            upper.contains('WORLD') ||
            upper.contains('BEIN') ||
            upper.contains('EUROSPORT') ||
            upper.contains('DAZN') ||
            upper.contains('SUPERSPORT') ||
            (!isUs && !isUk && !isIn && !isCa && !isAu);
      default:
        return true;
    }
  }

  static bool matchesSportLeague(IptvChannelEntry ch, String sport) {
    if (sport == 'All Sports' || sport == 'All' || sport.isEmpty) {
      return true;
    }
    final hay = _haystack(ch);
    switch (sport) {
      case 'NFL':
        return hay.contains('nfl') ||
            hay.contains('redzone') ||
            hay.contains('sunday ticket') ||
            hay.contains('fox sports') ||
            hay.contains('fs1') ||
            hay.contains('fs2') ||
            hay.contains('espn') ||
            hay.contains('nbc') ||
            hay.contains('cbs') ||
            hay.contains('american football');
      case 'NBA':
        return hay.contains('nba') ||
            hay.contains('nbatv') ||
            hay.contains('tnt') ||
            hay.contains('espn') ||
            hay.contains('basketball') ||
            hay.contains('wnba');
      case 'Cricket':
        return hay.contains('cricket') ||
            hay.contains('willow') ||
            hay.contains('star sports') ||
            hay.contains('sky sports cricket') ||
            hay.contains('sky cricket') ||
            hay.contains('ptv sports') ||
            hay.contains('ten sports') ||
            hay.contains('sony ten') ||
            hay.contains('fox cricket') ||
            hay.contains('astro cricket') ||
            hay.contains('t sports') ||
            hay.contains('a sports') ||
            hay.contains('ipl') ||
            hay.contains('icc') ||
            hay.contains('bbl') ||
            hay.contains('psl');
      case 'Tennis':
        return hay.contains('tennis') ||
            hay.contains('atp') ||
            hay.contains('wta') ||
            hay.contains('bein') ||
            hay.contains('wimbledon') ||
            hay.contains('roland garros') ||
            hay.contains('us open') ||
            hay.contains('australian open');
      case 'Football / Soccer':
        return hay.contains('football') ||
            hay.contains('soccer') ||
            hay.contains('premier league') ||
            hay.contains('epl') ||
            hay.contains('laliga') ||
            hay.contains('la liga') ||
            hay.contains('champions league') ||
            hay.contains('europa league') ||
            hay.contains('bundesliga') ||
            hay.contains('serie a') ||
            hay.contains('ligue 1') ||
            hay.contains('mls') ||
            hay.contains('sky sports') ||
            hay.contains('tnt sports') ||
            hay.contains('bt sport') ||
            hay.contains('bein') ||
            hay.contains('optus') ||
            hay.contains('mutv') ||
            hay.contains('lfctv') ||
            hay.contains('golazo') ||
            hay.contains('usa network') ||
            hay.contains('peacock') ||
            hay.contains('espn');
      case 'Motorsport':
        return hay.contains('motorsport') ||
            hay.contains('formula 1') ||
            hay.contains('formula one') ||
            RegExp(r'(^|[^a-z0-9])f1([^a-z0-9]|$)').hasMatch(hay) ||
            hay.contains('motogp') ||
            hay.contains('nascar') ||
            hay.contains('indycar') ||
            hay.contains('sky sports f1') ||
            hay.contains('sky f1') ||
            hay.contains('racing') ||
            hay.contains('fox sports') ||
            hay.contains('espn');
      default:
        return hay.contains(sport.toLowerCase());
    }
  }

  static List<IptvChannelEntry> filterSportsChannels(
    List<IptvChannelEntry> channels, {
    String region = 'All Regions',
    String sport = 'All Sports',
  }) {
    return [
      for (final ch in channels)
        if ((matchesSportsChannel(ch) ||
                (sport != 'All Sports' && matchesSportLeague(ch, sport))) &&
            matchesRegion(ch, region) &&
            matchesSportLeague(ch, sport))
          ch,
    ];
  }
}

class _AiChannelVerification {
  final bool isChecking;
  final bool isVerifiedLive;
  final bool isUnreachable;
  final int confidencePct;
  final int latencyMs;
  final String reason;

  const _AiChannelVerification({
    this.isChecking = false,
    this.isVerifiedLive = false,
    this.isUnreachable = false,
    this.confidencePct = 0,
    this.latencyMs = 0,
    this.reason = '',
  });
}

class LeagueOptionEntry {
  final String id;
  final String sport;
  final String name;
  final String regionOrNote;
  bool enabled;

  LeagueOptionEntry({
    required this.id,
    required this.sport,
    required this.name,
    required this.regionOrNote,
    this.enabled = true,
  });
}

class SportsPerformerRow {
  final String statLabel;
  final String leftPlayer;
  final String leftInitials;
  final String leftStat;
  final String rightPlayer;
  final String rightInitials;
  final String rightStat;

  const SportsPerformerRow({
    required this.statLabel,
    required this.leftPlayer,
    required this.leftInitials,
    required this.leftStat,
    required this.rightPlayer,
    required this.rightInitials,
    required this.rightStat,
  });
}

class SportsFixtureEntry {
  final String id;
  final String sport;
  final String league;
  final String timeLabel;
  final String homeTeam;
  final String awayTeam;
  final String homeShort;
  final String awayShort;
  final int homeColorValue;
  final int awayColorValue;
  final String homeLogoUrl;
  final String awayLogoUrl;
  final String heroBackdropUrl;
  final String venue;
  final String competitionSubtitle;
  final String homeRecord;
  final String awayRecord;
  final List<String> periodHeaders;
  final List<String> homePeriods;
  final List<String> awayPeriods;
  final List<SportsPerformerRow> topPerformers;
  final List<String> officialBroadcasters;
  final String? homeScore;
  final String? awayScore;
  final String statusNote;
  final String windowBucket; // 'live', 'today', 'this_week'
  final bool isLive;
  final String matchedChannelHint;

  const SportsFixtureEntry({
    required this.id,
    required this.sport,
    required this.league,
    required this.timeLabel,
    required this.homeTeam,
    required this.awayTeam,
    this.homeShort = '',
    this.awayShort = '',
    this.homeColorValue = 0xFF38BDF8,
    this.awayColorValue = 0xFFF43F5E,
    this.homeLogoUrl = '',
    this.awayLogoUrl = '',
    this.heroBackdropUrl = '',
    this.venue = 'Main Arena',
    this.competitionSubtitle = '2026–2027 Season',
    this.homeRecord = '14-8',
    this.awayRecord = '12-10',
    this.periodHeaders = const ['1', '2', '3', '4', 'OT', 'Total'],
    this.homePeriods = const ['24', '28', '21', '15', '-', '88'],
    this.awayPeriods = const ['22', '26', '20', '16', '-', '84'],
    this.topPerformers = const [],
    this.officialBroadcasters = const ['ESPN', 'TNT Sports', 'Sky Sports Main Event'],
    this.homeScore,
    this.awayScore,
    this.statusNote = '',
    required this.windowBucket,
    this.isLive = false,
    this.matchedChannelHint = '',
  });

  bool get hasScores =>
      homeScore != null &&
      homeScore!.trim().isNotEmpty &&
      awayScore != null &&
      awayScore!.trim().isNotEmpty;
}

enum _IptvScreenTab { liveTv, sportsHub }

enum _ChannelFilterMode { all, live, movies, series, favourites, category }

class FloxIptvScreen extends StatefulWidget {
  final VoidCallback? onBackToChannels;
  final int initialTabIndex;

  const FloxIptvScreen({
    super.key,
    this.onBackToChannels,
    this.initialTabIndex = 0,
  });

  @override
  State<FloxIptvScreen> createState() => _FloxIptvScreenState();
}

class _FloxIptvScreenState extends State<FloxIptvScreen> {
  FloxProfile? _activeProfile;
  _IptvScreenTab _activeTab = _IptvScreenTab.liveTv;
  final FocusNode _liveTvTabNode = FocusNode(debugLabel: 'iptv_live_tv_tab');
  final FocusNode _firstChannelNode = FocusNode(debugLabel: 'iptv_first_channel');
  final FocusNode _exoPillFocus = FocusNode(debugLabel: 'iptv_pill_exo');
  final FocusNode _vlcPillFocus = FocusNode(debugLabel: 'iptv_pill_vlc');
  final FocusNode _mpvPillFocus = FocusNode(debugLabel: 'iptv_pill_mpv');
  final FocusNode _deovrPillFocus = FocusNode(debugLabel: 'iptv_pill_deovr');
  final FocusNode _previewWindowFocus =
      FocusNode(debugLabel: 'iptv_preview_window');
  final FocusNode _filtersCategoryFirstFocus =
      FocusNode(debugLabel: 'iptv_filter_cat_first');
  final FocusNode _filtersSportsChipFocus =
      FocusNode(debugLabel: 'iptv_filter_sports');
  final FocusNode _filtersCountryFirstFocus =
      FocusNode(debugLabel: 'iptv_filter_country_first');
  final FocusNode _filtersSportFirstFocus =
      FocusNode(debugLabel: 'iptv_filter_sport_first');
  FocusNode? _lastFocusedChannelNode;
  FocusNode? _focusBeforeCategoryDrawer;
  bool _isFullscreenPushed = false;
  bool _isDisposed = false;
  int _lastStoreRevision = -1;
  final FocusNode _categoryDrawerFirstNode =
      FocusNode(debugLabel: 'iptv_category_drawer_first');
  final FocusNode _searchToggleFocus = FocusNode(debugLabel: 'iptv_search_toggle');
  final FocusNode _searchFieldFocus = FocusNode(debugLabel: 'iptv_search_field');
  final TextEditingController _searchCtrl = TextEditingController();
  bool _isSearchOpen = false;
  String _searchQuery = '';
  int _selectedChannelIndex = 0;
  bool _isLoadingPlaylist = false;
  bool _isCategoryDrawerOpen = false;
  String _syncSummaryText = 'Live Channels: 4 | Movies: 1 | Series: 1';
  final Map<String, _AiChannelVerification> _aiVerifications = {};
  final Set<http.Client> _activeHttpClients = {};
  final Set<String> _shortEpgFetchedIds = {};
  final Map<String, String> _lazyXtreamCategoryIds = {};
  bool _isRunningAiVerify = false;

  // Sports Hub filter, hero & 2-column Match Center state
  String _selectedSport = 'All';
  final bool _followingOnly = false;
  final bool _showScores = true;
  final Set<String> _followedFixtureIds = {'fx-1', 'fx-epl-1', 'fx-3'};
  SportsFixtureEntry? _heroFocusedFixture;
  SportsFixtureEntry? _activeMatchCenterFixture;
  int _selectedMatchFeedIndex = 0;

  Timer? _previewDebounceTimer;
  Timer? _focusDebounceTimer;
  int _previewToken = 0;
  String _activePreviewChannelId = '';
  bool _previewVideoReady = false;
  flox_io.FloxWebStreamHandle? _previewWebHlsHandle;
  VideoPlayerController? _previewMedia3Controller;
  String _previewEngineMode = 'EXO';
  String _previewErrorText = '';
  bool _isStartingPlayback = false;
  final ScrollController _channelScrollCtrl = ScrollController();
  final ValueNotifier<int> _selectedIndexNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> _playerBarRevealNotifier = ValueNotifier<int>(0);
  final ValueNotifier<IptvChannelEntry?> _focusedChannelNotifier =
      ValueNotifier<IptvChannelEntry?>(null);

  Map<String, List<IptvChannelEntry>> _fixtureMatchCache = {};
  int _indexRevision = 0;

  _ChannelFilterMode _filterMode = _ChannelFilterMode.all;
  String _selectedCategory = 'All';
  String _selectedCountry = 'All';
  String _selectedSportsRegion = 'All Regions';
  String _selectedSportLeague = 'All Sports';
  final Set<String> _favouriteIds = {'ch-101', 'ch-103'};

  bool get _isSportsFilterActive =>
      _filterMode == _ChannelFilterMode.category &&
      _selectedCategory.trim().toLowerCase() == 'sports';

  List<IptvChannelEntry> _indexedChannels = const [];
  IptvChannelFilterIndex _filterIndex = IptvChannelFilterIndex.empty;
  int _filterIndexRev = 0;
  List<IptvChannelEntry>? _memoVisibleChannels;
  String _memoVisibleKey = '';

  static const List<String> _sportCategories = [
    'All',
    'Football',
    'Cricket',
    'American football',
    'Basketball',
    'Boxing',
    'Motor racing',
    'Tennis',
    'Fights',
    'Ice hockey',
    'Baseball',
    'Golf',
    'Rugby',
  ];

  final List<LeagueOptionEntry> _leagues = [
    LeagueOptionEntry(
      id: 'fb-ucl',
      sport: 'Football',
      name: 'Champions League',
      regionOrNote: 'UEFA',
    ),
    LeagueOptionEntry(
      id: 'fb-epl',
      sport: 'Football',
      name: 'Premier League',
      regionOrNote: 'England',
    ),
    LeagueOptionEntry(
      id: 'fb-laliga',
      sport: 'Football',
      name: 'LaLiga',
      regionOrNote: 'Spain',
    ),
    LeagueOptionEntry(
      id: 'fb-uel',
      sport: 'Football',
      name: 'Europa League',
      regionOrNote: 'UEFA',
    ),
    LeagueOptionEntry(
      id: 'fb-uecl',
      sport: 'Football',
      name: 'Conference League',
      regionOrNote: 'UEFA',
    ),
    LeagueOptionEntry(
      id: 'fb-seriea',
      sport: 'Football',
      name: 'Serie A',
      regionOrNote: 'Italy',
    ),
    LeagueOptionEntry(
      id: 'fb-bundesliga',
      sport: 'Football',
      name: 'Bundesliga',
      regionOrNote: 'Germany',
    ),
    LeagueOptionEntry(
      id: 'cr-ipl',
      sport: 'Cricket',
      name: 'Indian Premier League',
      regionOrNote: 'India • T20',
    ),
    LeagueOptionEntry(
      id: 'cr-wbbl',
      sport: 'Cricket',
      name: "Women's Big Bash League",
      regionOrNote: 'Australia • T20',
    ),
    LeagueOptionEntry(
      id: 'cr-shield',
      sport: 'Cricket',
      name: 'Sheffield Shield',
      regionOrNote: 'First-Class',
    ),
    LeagueOptionEntry(
      id: 'bk-nba',
      sport: 'Basketball',
      name: 'NBA Regular Season',
      regionOrNote: 'United States',
    ),
    LeagueOptionEntry(
      id: 'bk-show',
      sport: 'Basketball',
      name: 'NBA Showcase',
      regionOrNote: 'International',
    ),
    LeagueOptionEntry(
      id: 'mr-f1',
      sport: 'Motor racing',
      name: 'Formula 1 Grand Prix',
      regionOrNote: 'FIA World Championship',
    ),
    LeagueOptionEntry(
      id: 'tn-atp',
      sport: 'Tennis',
      name: 'ATP Tour Event',
      regionOrNote: 'Men • Singles & Doubles',
    ),
    LeagueOptionEntry(
      id: 'af-nfl',
      sport: 'American football',
      name: 'NFL Sunday Slate',
      regionOrNote: 'United States',
    ),
    LeagueOptionEntry(
      id: 'ih-nhl',
      sport: 'Ice hockey',
      name: 'NHL Night Slate',
      regionOrNote: 'North America',
    ),
    LeagueOptionEntry(
      id: 'fg-ufc',
      sport: 'Fights',
      name: 'UFC Fight Night',
      regionOrNote: 'MMA',
    ),
    LeagueOptionEntry(
      id: 'bx-champ',
      sport: 'Boxing',
      name: 'Championship Boxing',
      regionOrNote: 'PPV & World Title',
    ),
    LeagueOptionEntry(
      id: 'bb-mlb',
      sport: 'Baseball',
      name: 'MLB Spring & Series',
      regionOrNote: 'North America',
    ),
    LeagueOptionEntry(
      id: 'gf-pga',
      sport: 'Golf',
      name: 'PGA Tour Championship',
      regionOrNote: 'Global',
    ),
    LeagueOptionEntry(
      id: 'rg-6n',
      sport: 'Rugby',
      name: 'Six Nations & Test',
      regionOrNote: 'International',
    ),
  ];

  static const List<SportsFixtureEntry> _sportsFixtures = [
    SportsFixtureEntry(
      id: 'fx-epl-1',
      sport: 'Football',
      league: 'Premier League',
      timeLabel: "LIVE • 68'",
      homeTeam: 'Arsenal',
      awayTeam: 'Liverpool',
      homeShort: 'ARS',
      awayShort: 'LIV',
      homeColorValue: 0xFFEF4444,
      awayColorValue: 0xFFDC2626,
      homeLogoUrl: 'https://a.espncdn.com/i/teamlogos/soccer/500/359.png',
      awayLogoUrl: 'https://a.espncdn.com/i/teamlogos/soccer/500/364.png',
      venue: 'Emirates Stadium • London',
      competitionSubtitle: 'England • 2026–2027',
      homeRecord: '19-4-3',
      awayRecord: '18-5-3',
      periodHeaders: ['1st', '2nd', 'ET', 'Total'],
      homePeriods: ['1', '1', '-', '2'],
      awayPeriods: ['0', '1', '-', '1'],
      topPerformers: [
        SportsPerformerRow(
          statLabel: 'Goals & Assists',
          leftPlayer: 'B. Saka',
          leftInitials: 'BS',
          leftStat: '1G • 1A',
          rightPlayer: 'M. Salah',
          rightInitials: 'MS',
          rightStat: '1G • 0A',
        ),
        SportsPerformerRow(
          statLabel: 'Shots on Target',
          leftPlayer: 'M. Ødegaard',
          leftInitials: 'MO',
          leftStat: '4',
          rightPlayer: 'L. Díaz',
          rightInitials: 'LD',
          rightStat: '3',
        ),
        SportsPerformerRow(
          statLabel: 'Pass Accuracy',
          leftPlayer: 'D. Rice',
          leftInitials: 'DR',
          leftStat: '94%',
          rightPlayer: 'A. Mac Allister',
          rightInitials: 'AM',
          rightStat: '91%',
        ),
      ],
      officialBroadcasters: ['Sky Sports Premier League', 'USA Network', 'Peacock', 'Optus Sport'],
      homeScore: '2',
      awayScore: '1',
      statusNote: "68' • Emirates Stadium",
      windowBucket: 'live',
      isLive: true,
      matchedChannelHint: 'Sky Sports',
    ),
    SportsFixtureEntry(
      id: 'fx-1',
      sport: 'Basketball',
      league: 'NBA Regular Season',
      timeLabel: 'Q4 04:45',
      homeTeam: 'Utah Jazz',
      awayTeam: 'Portland Trail Blazers',
      homeShort: 'UTA',
      awayShort: 'POR',
      homeColorValue: 0xFF38BDF8,
      awayColorValue: 0xFFF43F5E,
      homeLogoUrl: 'https://a.espncdn.com/i/teamlogos/nba/500/uta.png',
      awayLogoUrl: 'https://a.espncdn.com/i/teamlogos/nba/500/por.png',
      venue: 'Delta Center • Salt Lake City',
      competitionSubtitle: 'United States • 2026–2027',
      homeRecord: '31-24',
      awayRecord: '28-27',
      periodHeaders: ['1', '2', '3', '4', 'OT', 'Total'],
      homePeriods: ['29', '27', '32', '18', '-', '106'],
      awayPeriods: ['26', '30', '28', '17', '-', '101'],
      topPerformers: [
        SportsPerformerRow(
          statLabel: 'Points Scored',
          leftPlayer: 'L. Markkanen',
          leftInitials: 'LM',
          leftStat: '31 PTS',
          rightPlayer: 'A. Simons',
          rightInitials: 'AS',
          rightStat: '28 PTS',
        ),
        SportsPerformerRow(
          statLabel: 'Rebounds',
          leftPlayer: 'W. Kessler',
          leftInitials: 'WK',
          leftStat: '13 REB',
          rightPlayer: 'D. Ayton',
          rightInitials: 'DA',
          rightStat: '11 REB',
        ),
        SportsPerformerRow(
          statLabel: 'Assists',
          leftPlayer: 'K. George',
          leftInitials: 'KG',
          leftStat: '9 AST',
          rightPlayer: 'S. Henderson',
          rightInitials: 'SH',
          rightStat: '8 AST',
        ),
      ],
      officialBroadcasters: ['NBA TV', 'ESPN', 'TNT Sports', 'Root Sports'],
      homeScore: '106',
      awayScore: '101',
      statusNote: 'Q4 04:45 • Live scoreboard',
      windowBucket: 'live',
      isLive: true,
      matchedChannelHint: 'NBA',
    ),
    SportsFixtureEntry(
      id: 'fx-wbbl',
      sport: 'Cricket',
      league: "Women's Big Bash League",
      timeLabel: 'LIVE • T20',
      homeTeam: 'Sydney Thunder Women',
      awayTeam: 'Adelaide Strikers Women',
      homeShort: 'SYT',
      awayShort: 'ADS',
      homeColorValue: 0xFF10B981,
      awayColorValue: 0xFF3B82F6,
      venue: 'Sydney Showground Stadium',
      competitionSubtitle: 'Australia • T20',
      homeRecord: '8-3',
      awayRecord: '7-4',
      periodHeaders: ['PP', 'Mid', 'Death', 'Total'],
      homePeriods: ['58/1', '94/2', '88/1', '240/4'],
      awayPeriods: ['52/1', '89/1', '63/1', '204/3'],
      topPerformers: [
        SportsPerformerRow(
          statLabel: 'Runs & Strike Rate',
          leftPlayer: 'P. Litchfield',
          leftInitials: 'PL',
          leftStat: '89 (48)',
          rightPlayer: 'L. Wolvaardt',
          rightInitials: 'LW',
          rightStat: '78* (44)',
        ),
        SportsPerformerRow(
          statLabel: 'Wickets & Econ',
          leftPlayer: 'S. Bates',
          leftInitials: 'SB',
          leftStat: '2/28',
          rightPlayer: 'D. Gibson',
          rightInitials: 'DG',
          rightStat: '2/34',
        ),
      ],
      officialBroadcasters: ['Fox Cricket', 'Star Sports', 'Willow TV', 'Sky Sports Cricket'],
      homeScore: '240/4',
      awayScore: '204/3',
      statusNote: '17.3/20 ov • Strikers need 37 off 15',
      windowBucket: 'live',
      isLive: true,
      matchedChannelHint: 'Cricket',
    ),
    SportsFixtureEntry(
      id: 'fx-mma-1',
      sport: 'Fights',
      league: 'UFC Fight Night',
      timeLabel: 'LIVE • R3',
      homeTeam: 'Main Event Contender',
      awayTeam: 'Co-Main Welterweight',
      homeShort: 'RED',
      awayShort: 'BLU',
      homeColorValue: 0xFFF43F5E,
      awayColorValue: 0xFF38BDF8,
      venue: 'T-Mobile Arena • Las Vegas',
      competitionSubtitle: 'United States • MMA / UFC',
      homeRecord: '22-2',
      awayRecord: '19-3',
      periodHeaders: ['R1', 'R2', 'R3', 'Total'],
      homePeriods: ['10', '10', 'Live', '20'],
      awayPeriods: ['9', '9', 'Live', '18'],
      topPerformers: [
        SportsPerformerRow(
          statLabel: 'Sig. Strikes',
          leftPlayer: 'Red Corner',
          leftInitials: 'RC',
          leftStat: '64',
          rightPlayer: 'Blue Corner',
          rightInitials: 'BC',
          rightStat: '49',
        ),
        SportsPerformerRow(
          statLabel: 'Takedowns',
          leftPlayer: 'Red Corner',
          leftInitials: 'RC',
          leftStat: '3 / 5',
          rightPlayer: 'Blue Corner',
          rightInitials: 'BC',
          rightStat: '1 / 3',
        ),
      ],
      officialBroadcasters: ['TNT Sports Box Office', 'ESPN+ PPV', 'Sony Ten 2'],
      homeScore: 'R3',
      awayScore: '5 Rds',
      statusNote: 'R3 02:14 • Main Card',
      windowBucket: 'live',
      isLive: true,
      matchedChannelHint: 'UFC',
    ),
    SportsFixtureEntry(
      id: 'fx-boxing',
      sport: 'Boxing',
      league: 'Championship Boxing',
      timeLabel: 'LIVE • R8',
      homeTeam: 'World Light Heavyweight Title',
      awayTeam: 'Main Event Card',
      homeShort: 'CHM',
      awayShort: 'CHG',
      venue: 'Kingdom Arena • Riyadh',
      competitionSubtitle: 'World Title • 12 Rounds',
      periodHeaders: ['R1-4', 'R5-8', 'R9-12', 'Status'],
      homePeriods: ['39-37', '38-38', 'Live', 'R8'],
      awayPeriods: ['37-39', '38-38', 'Live', 'R8'],
      officialBroadcasters: ['DAZN PPV', 'Sky Sports Box Office', 'ESPN+'],
      homeScore: 'R8',
      awayScore: '12 Rds',
      statusNote: 'PPV / Sports ring feed',
      windowBucket: 'live',
      isLive: true,
      matchedChannelHint: 'Boxing',
    ),
    SportsFixtureEntry(
      id: 'fx-2',
      sport: 'Football',
      league: 'Europa League',
      timeLabel: '21:00 IST',
      homeTeam: 'Kairat Almaty',
      awayTeam: 'Mjällby AIF',
      homeShort: 'KAI',
      awayShort: 'MJA',
      venue: 'Central Stadium • Almaty',
      competitionSubtitle: 'UEFA • 2026–2027',
      officialBroadcasters: ['TNT Sports 3', 'CBS Sports Golazo', 'Sony Ten 1'],
      windowBucket: 'today',
      matchedChannelHint: 'Sports',
    ),
    SportsFixtureEntry(
      id: 'fx-3',
      sport: 'Football',
      league: 'Europa League',
      timeLabel: '23:15 IST',
      homeTeam: 'Marseille',
      awayTeam: 'Levski Sofia',
      homeShort: 'OM',
      awayShort: 'LEV',
      venue: 'Stade Vélodrome • Marseille',
      competitionSubtitle: 'UEFA • 2026–2027',
      officialBroadcasters: ['TNT Sports 2', 'Paramount+', 'beIN Sports 1'],
      windowBucket: 'today',
      matchedChannelHint: 'Sports',
    ),
    SportsFixtureEntry(
      id: 'fx-5',
      sport: 'Motor racing',
      league: 'Formula 1 Grand Prix',
      timeLabel: 'Sun • 19:30 IST',
      homeTeam: 'F1 Grand Prix Qualifying & Race',
      awayTeam: 'FIA Grid • 58 Laps',
      homeShort: 'F1',
      awayShort: 'FIA',
      venue: 'Silverstone Circuit • UK',
      competitionSubtitle: 'FIA World Championship • 2026',
      officialBroadcasters: ['Sky Sports F1', 'ESPN', 'F1 TV Pro'],
      windowBucket: 'this_week',
      matchedChannelHint: 'F1',
    ),
    SportsFixtureEntry(
      id: 'fx-7',
      sport: 'Tennis',
      league: 'ATP Tour Event',
      timeLabel: '23:30 IST',
      homeTeam: 'Center Court Quarterfinal',
      awayTeam: 'ATP Masters 1000',
      homeShort: 'ATP',
      awayShort: 'SGL',
      venue: 'Center Court • Indian Wells',
      competitionSubtitle: 'ATP Tour • 2026',
      officialBroadcasters: ['Sky Sports Tennis', 'Tennis Channel', 'Sony Ten 5'],
      windowBucket: 'today',
      matchedChannelHint: 'Tennis',
    ),
    SportsFixtureEntry(
      id: 'fx-9',
      sport: 'Ice hockey',
      league: 'NHL Night Slate',
      timeLabel: 'Sat • 05:30 IST',
      homeTeam: 'Toronto Maple Leafs',
      awayTeam: 'Boston Bruins',
      homeShort: 'TOR',
      awayShort: 'BOS',
      venue: 'Scotiabank Arena • Toronto',
      competitionSubtitle: 'NHL • 2026–2027',
      officialBroadcasters: ['Sportsnet', 'ESPN+', 'TNT', 'NHL Network'],
      windowBucket: 'this_week',
      matchedChannelHint: 'NHL',
    ),
  ];

  static const List<IptvChannelEntry> _defaultChannels = [
    IptvChannelEntry(
      id: 'ch-101',
      number: '101',
      name: 'FLOX News 24/7 World Broadcast & Live Briefing',
      group: 'News',
      sourceName: 'FLOX',
      mediaKind: 'live',
      maturity: 'PG',
      streamUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4',
      backdropUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/ForBiggerBlazes.jpg',
      currentProgram: 'Global Headlines & Live Desk',
      currentTimeRange: '03:30 – 04:30',
      nextProgram: 'Morning Market & Tech Wire',
      epgSynopsis:
          'Live international coverage, breaking dispatches, and regional desk updates.',
      progress: 0.55,
      isLive: true,
    ),
    IptvChannelEntry(
      id: 'ch-102',
      number: '102',
      name: 'FLOX Cinema HD — Widescreen Feature Channel',
      group: 'Movies',
      sourceName: 'FLOX',
      mediaKind: 'movie',
      maturity: 'PG-13',
      streamUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerEscapes.mp4',
      backdropUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/ForBiggerEscapes.jpg',
      currentProgram: 'High Altitude Escape (2024)',
      currentTimeRange: '03:00 – 05:00',
      nextProgram: 'Midnight Signal',
      epgSynopsis:
          'Uninterrupted widescreen cinema broadcast with high-bitrate stereo/surround audio.',
      progress: 0.35,
      isLive: true,
    ),
    IptvChannelEntry(
      id: 'ch-103',
      number: '103',
      name: 'FLOX Sports Arena Live & Match Replay',
      group: 'Sports',
      sourceName: 'FLOX',
      mediaKind: 'live',
      maturity: 'PG',
      streamUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerFun.mp4',
      backdropUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/ForBiggerFun.jpg',
      currentProgram: 'Championship Highlights & Studio Analysis',
      currentTimeRange: '03:45 – 04:45',
      nextProgram: 'Live Court & Pitch Roundup',
      epgSynopsis:
          'Full-match recaps, tactical breakdowns, and live scoreboard coverage.',
      progress: 0.25,
      isLive: true,
    ),
    IptvChannelEntry(
      id: 'ch-106',
      number: '106',
      name: 'FLOX Special Events & Live Stage Feed 1',
      group: 'Events',
      sourceName: 'FLOX',
      mediaKind: 'live',
      maturity: 'PG-13',
      streamUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4',
      backdropUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/ForBiggerBlazes.jpg',
      currentProgram: 'Live Special Event Coverage',
      currentTimeRange: 'LIVE NOW',
      nextProgram: 'Post-Event Recap & Highlights',
      epgSynopsis:
          'Dedicated provider feed for live tournaments, keynotes, concerts, and special events.',
      progress: 0.6,
      isLive: true,
    ),
    IptvChannelEntry(
      id: 'ch-104',
      number: '104',
      name: 'FLOX Kids & Animation Playhouse',
      group: 'Series',
      sourceName: 'FLOX',
      mediaKind: 'series',
      maturity: 'TV-Y7',
      streamUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerJoy.mp4',
      backdropUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/ForBiggerJoy.jpg',
      currentProgram: 'Wonder Crew Adventures • S01E04',
      currentTimeRange: '03:40 – 04:10',
      nextProgram: 'Little Inventors Lab',
      epgSynopsis:
          'Family-friendly animated stories and playful learning adventures.',
      progress: 0.65,
      isLive: false,
    ),
    IptvChannelEntry(
      id: 'ch-105',
      number: '105',
      name: 'FLOX Late Night Drama & Thriller',
      group: 'Drama',
      sourceName: 'FLOX',
      mediaKind: 'live',
      maturity: 'TV-MA',
      streamUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerMeltdowns.mp4',
      backdropUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/ForBiggerMeltdowns.jpg',
      currentProgram: 'After Hours Investigation',
      currentTimeRange: '03:15 – 04:15',
      nextProgram: 'Under The Radar',
      epgSynopsis:
          'Serialized suspense drama and late-night investigative features.',
      progress: 0.75,
      isLive: true,
      isRestricted: true,
    ),
  ];

  List<IptvChannelEntry> _channels = [];

  bool get _canAccessRestricted =>
      (_activeProfile?.canAccessAdultGenres ?? false) ||
      FloxExtendedSettingsStore.iptvParentalUnlocked;

  List<IptvChannelEntry> get _profileAllowedChannels {
    if (_indexedChannels.isNotEmpty || _channels.isEmpty) {
      return _indexedChannels;
    }
    return _computeAllowedSync();
  }

  List<IptvChannelEntry> _computeAllowedSync() {
    final hiddenGroups = FloxExtendedSettingsStore.iptvHiddenGroups;
    final hiddenChannels = FloxExtendedSettingsStore.iptvHiddenChannelIds;
    return _channels.where((c) {
      if (!_canAccessRestricted && c.isRestricted) return false;
      if (hiddenGroups.contains(c.group.trim())) return false;
      if (hiddenChannels.contains(c.id)) return false;
      return true;
    }).toList();
  }

  // Live channels count helper
  int get _liveChannelsCount =>
      _filterIndex.channels.isNotEmpty
          ? _filterIndex.liveIndices.length
          : _profileAllowedChannels.where((c) => c.mediaKind == 'live').length;

  List<String> get _availableCategories {
    if (_filterIndex.categories.length > 2) return _filterIndex.categories;
    final set = <String>{'All', 'Events'};
    final list = <String>[];
    for (final ch in _profileAllowedChannels) {
      final g = ch.group.trim();
      if (g.isNotEmpty && set.add(g)) {
        list.add(g);
      }
    }
    if (FloxExtendedSettingsStore.iptvGroupSortMode == 'Sort A-Z') {
      list.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    }
    return ['All', 'Events', ...list];
  }

  bool _isLeagueEnabled(SportsFixtureEntry fx) {
    final matches = _leagues.where(
      (l) =>
          l.sport.toLowerCase() == fx.sport.toLowerCase() &&
          l.name.toLowerCase() == fx.league.toLowerCase(),
    );
    if (matches.isEmpty) return true;
    return matches.first.enabled;
  }

  bool _matchesCategory(IptvChannelEntry ch, String category) {
    if (category == 'All') return true;
    final target = category.toLowerCase();
    final groupLower = ch.group.trim().toLowerCase();
    if (groupLower == target) return true;
    if (target == 'events') {
      return groupLower.contains('event') ||
          ch.name.toLowerCase().contains('event');
    }
    return groupLower.contains(target);
  }

  Future<void> _rebuildChannelFilterIndex() async {
    final rev = ++_filterIndexRev;
    final allowed = _computeAllowedSync();
    _memoVisibleChannels = null;
    if (mounted) {
      setState(() {
        _indexedChannels = allowed;
      });
    } else {
      _indexedChannels = allowed;
    }

    if (allowed.isEmpty) {
      if (mounted) {
        setState(() {
          _filterIndex = IptvChannelFilterIndex.empty;
          _memoVisibleChannels = null;
        });
      }
      return;
    }

    final sortAz = FloxExtendedSettingsStore.iptvGroupSortMode == 'Sort A-Z';
    try {
      final built = await FloxIptvIngestionService.buildChannelFilterIndex(
        allowed,
        favouriteIds: _favouriteIds,
        sortCategoriesAz: sortAz,
        revision: rev,
      );
      if (!mounted || rev != _filterIndexRev) return;
      setState(() {
        _filterIndex = built;
        _memoVisibleChannels = null;
      });
    } catch (_) {}
  }

  List<IptvChannelEntry> get _visibleChannels {
    final trimmedQuery = _searchQuery.trim().toLowerCase();
    final key =
        '${_filterIndexRev}_${_filterIndex.revision}_${_indexedChannels.length}_${_filterMode.name}_${_selectedCategory}_${_selectedCountry}_${_selectedSportsRegion}_${_selectedSportLeague}_$trimmedQuery';
    if (_memoVisibleChannels != null && _memoVisibleKey == key) {
      return _memoVisibleChannels!;
    }

    final base = _profileAllowedChannels;
    List<IptvChannelEntry> out;

    if (_isSportsFilterActive) {
      out = FloxIptvSportsFilter.filterSportsChannels(
        base,
        region: _selectedSportsRegion,
        sport: _selectedSportLeague,
      );
    } else if (_filterIndex.channels.length == base.length && base.isNotEmpty) {
      out = _filterIndex.filter(
        mediaFilter: _filterMode.name,
        category: _selectedCategory,
        country: _selectedCountry,
        liveFavouriteIds: _favouriteIds,
      );
    } else {
      Iterable<IptvChannelEntry> iter = base;
      switch (_filterMode) {
        case _ChannelFilterMode.all:
          break;
        case _ChannelFilterMode.live:
          iter = iter.where((c) => c.mediaKind == 'live');
          break;
        case _ChannelFilterMode.movies:
          iter = iter.where((c) => c.mediaKind == 'movie');
          break;
        case _ChannelFilterMode.series:
          iter = iter.where((c) => c.mediaKind == 'series');
          break;
        case _ChannelFilterMode.favourites:
          iter = iter.where((c) => _favouriteIds.contains(c.id));
          break;
        case _ChannelFilterMode.category:
          iter = iter.where((c) => _matchesCategory(c, _selectedCategory));
          break;
      }
      if (_selectedCountry != 'All') {
        iter = iter.where(
          (c) =>
              FloxIptvIngestionService.detectCountryCode(c.name, c.group) ==
              _selectedCountry,
        );
      }
      out = iter.toList();
    }

    out = _applySearchQuery(out, trimmedQuery);
    _memoVisibleKey = key;
    _memoVisibleChannels = out;
    return out;
  }

  List<IptvChannelEntry> _applySearchQuery(
    List<IptvChannelEntry> input,
    String trimmedQuery,
  ) {
    if (trimmedQuery.isEmpty) return input;
    return input.where((c) {
      return c.name.toLowerCase().contains(trimmedQuery) ||
          c.group.toLowerCase().contains(trimmedQuery) ||
          c.currentProgram.toLowerCase().contains(trimmedQuery) ||
          c.number.toLowerCase().contains(trimmedQuery);
    }).toList();
  }

  Uri _proxiedUri(String rawUrl) => FloxIptvIngestionService.proxiedUri(rawUrl);

  bool _handleIptvInnerBack() {
    if (!mounted) return false;
    if (FloxTvBackCoordinator.tryDismissActiveTextInput(context)) {
      if (_searchFieldFocus.hasFocus) {
        _searchFieldFocus.unfocus();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_firstChannelNode.canRequestFocus) {
          _firstChannelNode.requestFocus();
        } else if (_searchToggleFocus.canRequestFocus) {
          _searchToggleFocus.requestFocus();
        }
      });
      return true;
    }
    if (_isCategoryDrawerOpen) {
      _closeCategoryDrawer();
      return true;
    }
    if (_activeTab == _IptvScreenTab.liveTv &&
        (_isSearchOpen || _searchQuery.trim().isNotEmpty)) {
      setState(() {
        _isSearchOpen = false;
        _searchQuery = '';
        _searchCtrl.clear();
        _selectedChannelIndex = 0;
      });
      final vis = _visibleChannels;
      _syncSelectedChannelFocus(0, vis.isNotEmpty ? vis.first : null);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_firstChannelNode.canRequestFocus) {
          _firstChannelNode.requestFocus();
        } else if (_liveTvTabNode.canRequestFocus) {
          _liveTvTabNode.requestFocus();
        }
      });
      return true;
    }
    if (_activeTab != _IptvScreenTab.liveTv) {
      if (_activeMatchCenterFixture != null) {
        _closeMatchCenter();
        return true;
      }
      if (widget.initialTabIndex == 1 && widget.onBackToChannels != null) {
        widget.onBackToChannels!.call();
        return true;
      }
      setState(() => _activeTab = _IptvScreenTab.liveTv);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _firstChannelNode.canRequestFocus) {
          _firstChannelNode.requestFocus();
        } else if (mounted && _liveTvTabNode.canRequestFocus) {
          _liveTvTabNode.requestFocus();
        }
      });
      return true;
    }
    if (widget.onBackToChannels != null) {
      widget.onBackToChannels!.call();
      return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTabIndex == 1
        ? _IptvScreenTab.sportsHub
        : _IptvScreenTab.liveTv;
    FloxTvBackCoordinator.register(_handleIptvInnerBack);
    FloxSettingsStore.syncRevision.addListener(_onSettingsRevisionChanged);
    FloxExtendedSettingsStore.playbackFormatNotifier
        .addListener(_onPlaybackFormatChanged);
    FloxIptvIngestionStore.progressNotifier.addListener(_onIngestionChanged);
    FloxIptvIngestionStore.countsNotifier.addListener(_onIngestionChanged);
    _searchCtrl.addListener(_onSearchTextChanged);
    if (FloxIptvIngestionStore.entries.isNotEmpty) {
      _channels = List.of(FloxIptvIngestionStore.entries);
      _lastStoreRevision = FloxIptvIngestionStore.snapshotRevision;
      _syncSummaryText = FloxIptvIngestionStore.effectiveSummaryText;
      _indexedChannels = _computeAllowedSync();
      if (FloxIptvIngestionStore.filterIndex != null &&
          FloxIptvIngestionStore.filterIndex!.channels.length ==
              _indexedChannels.length) {
        _filterIndex = FloxIptvIngestionStore.filterIndex!;
      }
      final vis = _visibleChannels;
      if (vis.isNotEmpty) {
        _syncSelectedChannelFocus(0, vis.first);
      }
    }
    _loadProfileAndProviderCatalogs();
    if (_activeTab == _IptvScreenTab.sportsHub) {
      Future.microtask(_runAiVerifyForVisibleFixtures);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _activeTab != _IptvScreenTab.liveTv) return;
        if (_firstChannelNode.canRequestFocus) {
          _firstChannelNode.requestFocus();
        } else if (_liveTvTabNode.canRequestFocus) {
          _liveTvTabNode.requestFocus();
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant FloxIptvScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTabIndex != widget.initialTabIndex) {
      final nextTab = widget.initialTabIndex == 1
          ? _IptvScreenTab.sportsHub
          : _IptvScreenTab.liveTv;
      setState(() {
        _activeTab = nextTab;
      });
      if (nextTab == _IptvScreenTab.sportsHub) {
        _previewDebounceTimer?.cancel();
        _previewToken++;
        FloxMediaEngine.instance.cancelPendingOpens();
        unawaited(
          FloxMediaEngine.instance.pauseActive(ifOwnerId: 'iptv_live_preview'),
        );
        Future.microtask(_runAiVerifyForVisibleFixtures);
      } else {
        final vis = _visibleChannels;
        if (vis.isNotEmpty) {
          final safeIdx = _selectedChannelIndex.clamp(0, vis.length - 1);
          _syncSelectedChannelFocus(safeIdx, vis[safeIdx]);
        }
      }
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    FloxTvBackCoordinator.unregister(_handleIptvInnerBack);
    _previewToken++;
    _previewDebounceTimer?.cancel();
    _previewDebounceTimer = null;
    _focusDebounceTimer?.cancel();
    _focusDebounceTimer = null;
    _detachPreviewMedia3Listener();
    for (final client in _activeHttpClients) {
      try {
        client.close();
      } catch (_) {}
    }
    _activeHttpClients.clear();
    FloxMediaEngine.instance.cancelPendingOpens();
    unawaited(
      FloxMediaEngine.instance.stopAndDispose(ifOwnerId: 'iptv_live_preview'),
    );
    unawaited(
      FloxMediaEngine.instance.stopAndDispose(ifOwnerId: 'sports_match_preview'),
    );
    _channelScrollCtrl.dispose();
    _selectedIndexNotifier.dispose();
    _playerBarRevealNotifier.dispose();
    _focusedChannelNotifier.dispose();
    _searchCtrl.removeListener(_onSearchTextChanged);
    _searchCtrl.dispose();
    _searchToggleFocus.dispose();
    _searchFieldFocus.dispose();
    _liveTvTabNode.dispose();
    _firstChannelNode.dispose();
    _exoPillFocus.dispose();
    _vlcPillFocus.dispose();
    _mpvPillFocus.dispose();
    _deovrPillFocus.dispose();
    _previewWindowFocus.dispose();
    _filtersCategoryFirstFocus.dispose();
    _filtersSportsChipFocus.dispose();
    _filtersCountryFirstFocus.dispose();
    _filtersSportFirstFocus.dispose();
    _categoryDrawerFirstNode.dispose();
    FloxSettingsStore.syncRevision.removeListener(_onSettingsRevisionChanged);
    FloxExtendedSettingsStore.playbackFormatNotifier
        .removeListener(_onPlaybackFormatChanged);
    FloxIptvIngestionStore.progressNotifier
        .removeListener(_onIngestionChanged);
    FloxIptvIngestionStore.countsNotifier.removeListener(_onIngestionChanged);
    super.dispose();
  }

  void _onPlaybackFormatChanged() {
    if (!mounted) return;
    if (_activeTab == _IptvScreenTab.liveTv) {
      final vis = _visibleChannels;
      if (vis.isNotEmpty) {
        final safeIdx = _selectedChannelIndex.clamp(0, vis.length - 1);
        final ch = vis[safeIdx];
        final prepared =
            FloxIptvIngestionService.preparePlayableStreamUrl(ch.streamUrl);
        if (prepared.isNotEmpty &&
            prepared != FloxMediaEngine.instance.activeRawUrl) {
          unawaited(_startPreviewForChannel(ch));
        }
      }
    } else if (_activeMatchCenterFixture != null) {
      final fx = _activeMatchCenterFixture!;
      final liveMatches = _findAllMatchingChannelsForFixture(fx, liveOnly: true);
      final candidates = liveMatches.isNotEmpty
          ? liveMatches
          : _findAllMatchingChannelsForFixture(fx, liveOnly: false);
      if (candidates.isNotEmpty) {
        final safeIdx = _selectedMatchFeedIndex.clamp(0, candidates.length - 1);
        unawaited(_startMatchCenterFeedPreview(candidates[safeIdx]));
      }
    }
  }

  void _onIngestionChanged() {
    if (!mounted) return;
    if (FloxIptvIngestionStore.entries.isNotEmpty &&
        (_channels.isEmpty ||
            _lastStoreRevision != FloxIptvIngestionStore.snapshotRevision)) {
      _lastStoreRevision = FloxIptvIngestionStore.snapshotRevision;
      setState(() {
        _channels = List.of(FloxIptvIngestionStore.entries);
        if (_selectedChannelIndex >= _channels.length) {
          _selectedChannelIndex = 0;
        }
        _syncSummaryText = FloxIptvIngestionStore.effectiveSummaryText;
      });
      _rebuildChannelFilterIndex();
      _rebuildFixtureMatchIndex();
      final vis = _visibleChannels;
      final safeIdx = vis.isEmpty
          ? 0
          : _selectedChannelIndex.clamp(0, vis.length - 1);
      _syncSelectedChannelFocus(safeIdx, vis.isNotEmpty ? vis[safeIdx] : null);
      return;
    }
    setState(() {});
  }

  void _onSearchTextChanged() {
    if (!mounted) return;
    final next = _searchCtrl.text;
    if (next == _searchQuery) return;
    setState(() {
      _searchQuery = next;
      _selectedChannelIndex = 0;
    });
    final vis = _visibleChannels;
    _syncSelectedChannelFocus(0, vis.isNotEmpty ? vis.first : null);
  }

  void _toggleSearchBar() {
    if (_isSearchOpen) {
      setState(() {
        _isSearchOpen = false;
        _searchQuery = '';
        _searchCtrl.clear();
        _selectedChannelIndex = 0;
      });
      final vis = _visibleChannels;
      _syncSelectedChannelFocus(0, vis.isNotEmpty ? vis.first : null);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _firstChannelNode.canRequestFocus) {
          _firstChannelNode.requestFocus();
        }
      });
    } else {
      setState(() => _isSearchOpen = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _searchFieldFocus.canRequestFocus) {
          _searchFieldFocus.requestFocus();
        }
      });
    }
  }

  Future<void> _toggleAiLiveCaptions() async {
    final next = !FloxExtendedSettingsStore.aiLiveCaptionsBeta;
    setState(() {
      FloxExtendedSettingsStore.aiLiveCaptionsBeta = next;
    });
    FloxExtendedSettingsStore.notifyChanged();
    await FloxProfileStorage.saveExtendedSettings();
  }

  void _toggleChannelFavorite(IptvChannelEntry ch) {
    setState(() {
      if (_favouriteIds.contains(ch.id)) {
        _favouriteIds.remove(ch.id);
      } else {
        _favouriteIds.add(ch.id);
      }
      _memoVisibleChannels = null;
    });
    unawaited(_rebuildChannelFilterIndex());
    unawaited(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setStringList(
          'flox_iptv_favourites',
          _favouriteIds.toList(),
        );
      } catch (_) {}
    }());
  }

  void _openCategoryDrawer() {
    if (_isCategoryDrawerOpen) return;
    _focusBeforeCategoryDrawer = FocusManager.instance.primaryFocus;
    setState(() => _isCategoryDrawerOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _isCategoryDrawerOpen &&
          _categoryDrawerFirstNode.canRequestFocus) {
        _categoryDrawerFirstNode.requestFocus();
      }
    });
  }

  void _closeCategoryDrawer({bool returnToChannelList = false}) {
    if (!_isCategoryDrawerOpen) return;
    final previous = _focusBeforeCategoryDrawer;
    _focusBeforeCategoryDrawer = null;
    setState(() => _isCategoryDrawerOpen = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isCategoryDrawerOpen) return;
      if (returnToChannelList) {
        if (_lastFocusedChannelNode != null &&
            _lastFocusedChannelNode!.canRequestFocus) {
          _lastFocusedChannelNode!.requestFocus();
        } else if (_firstChannelNode.canRequestFocus) {
          _firstChannelNode.requestFocus();
        } else if (_liveTvTabNode.canRequestFocus) {
          _liveTvTabNode.requestFocus();
        }
        return;
      }
      if (previous != null && previous.canRequestFocus) {
        previous.requestFocus();
      } else if (_lastFocusedChannelNode != null &&
          _lastFocusedChannelNode!.canRequestFocus) {
        _lastFocusedChannelNode!.requestFocus();
      } else if (_firstChannelNode.canRequestFocus) {
        _firstChannelNode.requestFocus();
      } else if (_liveTvTabNode.canRequestFocus) {
        _liveTvTabNode.requestFocus();
      }
    });
  }

  void _syncSelectedChannelFocus(int index, IptvChannelEntry? ch) {
    _selectedChannelIndex = index;
    if (_selectedIndexNotifier.value != index) {
      _selectedIndexNotifier.value = index;
    }
    if (_focusedChannelNotifier.value?.id != ch?.id ||
        _focusedChannelNotifier.value?.currentProgram != ch?.currentProgram ||
        _focusedChannelNotifier.value?.nextProgram != ch?.nextProgram) {
      _focusedChannelNotifier.value = ch;
    }
  }

  void _onChannelRowFocusOrHover(int index, IptvChannelEntry ch) {
    _selectedChannelIndex = index;
    if (_selectedIndexNotifier.value != index) {
      _selectedIndexNotifier.value = index;
    }
    _focusDebounceTimer?.cancel();
    _focusDebounceTimer = Timer(const Duration(milliseconds: 50), () {
      if (!mounted) return;
      _syncSelectedChannelFocus(index, ch);
    });
  }

  void _focusPlayChannelFor(int index, IptvChannelEntry ch) {
    _focusDebounceTimer?.cancel();
    _syncSelectedChannelFocus(index, ch);
    _playerBarRevealNotifier.value++;
    unawaited(_startPreviewForChannel(ch));
  }

  Future<void> playChannel(IptvChannelEntry channel) async {
    if (_isStartingPlayback || !mounted) return;
    _isStartingPlayback = true;
    try {
      await _openFullscreenPlayer(channel);
    } finally {
      _isStartingPlayback = false;
    }
  }

  void _scheduleChannelPreview(IptvChannelEntry ch) {
    // Decoupled: focusing/hovering a channel never triggers a network stream open.
    _previewDebounceTimer?.cancel();
  }

  Future<void> _autoAttachPreviewSubtitles(int token) async {
    if (!FloxExtendedSettingsStore.autoAttachIptvSubtitles) return;
    await FloxMediaEngine.instance.runExclusive((player) async {
      if (!mounted || token != _previewToken || player == null) return;
      final realTracks = player.state.tracks.subtitle
          .where((t) => t.id != 'auto' && t.id != 'no')
          .toList();
      if (realTracks.isEmpty) return;
      final activeId = player.state.track.subtitle.id;
      if (activeId != 'auto' && activeId != 'no' && activeId.isNotEmpty) {
        return;
      }
      final pref = FloxExtendedSettingsStore.preferredSubLang.trim().toLowerCase();
      SubtitleTrack best = realTracks.first;
      for (final st in realTracks) {
        final lang = (st.language ?? '').toLowerCase();
        final title = (st.title ?? '').toLowerCase();
        if ((pref.isNotEmpty &&
                pref != 'off' &&
                (lang.contains(pref.substring(0, pref.length.clamp(0, 2))) ||
                    title.contains(pref))) ||
            lang == 'en' ||
            lang == 'eng' ||
            title.contains('english')) {
          best = st;
          break;
        }
      }
      try {
        await player.setSubtitleTrack(best);
      } catch (_) {}
    });
  }

  void _detachPreviewMedia3Listener() {
    final m3 = _previewMedia3Controller;
    if (m3 != null) {
      try {
        m3.removeListener(_onPreviewMedia3Update);
      } catch (_) {}
      _previewMedia3Controller = null;
    }
  }

  void _onPreviewMedia3Update() {
    final c = _previewMedia3Controller;
    if (!mounted || _isDisposed || c == null || _isFullscreenPushed) return;
    final v = c.value;
    if (v.hasError) {
      final errDesc = v.errorDescription ?? 'EXO Live preview error';
      debugPrint(
        '[FloxMediaEngine] Live preview EXO error ($errDesc) -> silent MPV fallback',
      );
      final vis = _visibleChannels;
      final ch = vis.where((e) => e.id == _activePreviewChannelId).firstOrNull ??
          _focusedChannelNotifier.value;
      _detachPreviewMedia3Listener();
      if (mounted && !_isDisposed) {
        setState(() {
          _previewVideoReady = false;
        });
      }
      if (ch != null && ch.streamUrl.trim().isNotEmpty) {
        unawaited(_startPreviewForChannel(ch, forceMpv: true));
      }
      return;
    }
    if (v.isInitialized && !_previewVideoReady) {
      if (mounted && !_isDisposed) {
        setState(() {
          _previewVideoReady = true;
          _previewErrorText = '';
        });
      }
    }
  }

  Future<void> _openPreviewViaEngine({
    required String ownerId,
    required IptvChannelEntry ch,
    required bool Function() isStillActive,
    bool fetchShortEpg = false,
    bool forceMpv = false,
  }) async {
    if (!mounted || _isDisposed || !isStillActive()) return;
    final token = ++_previewToken;
    final url = ch.streamUrl.trim();
    if (url.isEmpty || !url.startsWith('http')) {
      FloxMediaEngine.instance.cancelPendingOpens();
      _detachPreviewMedia3Listener();
      if (mounted && !_isDisposed) {
        setState(() {
          _activePreviewChannelId = ch.id;
          _previewVideoReady = false;
          _previewWebHlsHandle = null;
          _previewErrorText = '';
        });
      }
      unawaited(FloxMediaEngine.instance.pauseActive(ifOwnerId: ownerId));
      return;
    }

    if (kIsWeb &&
        FloxMediaEngine.shouldUseWebHls(streamUrl: url, mediaType: 'iptv')) {
      final handle =
          await FloxMediaEngine.instance.acquireWebPreviewHandle(ownerId: ownerId);
      if (!mounted || _isDisposed || token != _previewToken || !isStillActive()) {
        return;
      }
      if (handle == null) {
        setState(() {
          _activePreviewChannelId = ch.id;
          _previewVideoReady = false;
          _previewWebHlsHandle = null;
          _previewErrorText = 'Web preview controller unavailable';
        });
        return;
      }

      handle.setBoxFit(BoxFit.cover);
      handle.onBufferingChanged = null;
      handle.onPlayingChanged = (playing) {
        if (!mounted || _isDisposed || token != _previewToken || !isStillActive()) {
          return;
        }
        if (playing) {
          setState(() {
            _previewVideoReady = true;
            _previewWebHlsHandle = handle;
            _previewErrorText = '';
          });
        }
      };
      handle.onError = (errMsg) {
        if (!mounted || _isDisposed || token != _previewToken || !isStillActive()) {
          return;
        }
        setState(() {
          _previewVideoReady = false;
          _previewWebHlsHandle = null;
          _previewErrorText = errMsg;
        });
      };

      setState(() {
        _activePreviewChannelId = ch.id;
        _previewVideoReady = true;
        _previewWebHlsHandle = handle;
        _previewErrorText = '';
      });

      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || _isDisposed || token != _previewToken || !isStillActive()) {
        return;
      }

      if (fetchShortEpg &&
          ch.xtreamBaseUrl.isNotEmpty &&
          ch.xtreamStreamId.isNotEmpty &&
          !_shortEpgFetchedIds.contains(ch.id)) {
        unawaited(_loadFocusedChannelShortEpg(ch, token));
      }

      try {
        await FloxMediaEngine.instance.openWebHlsStream(
          ownerId: ownerId,
          rawUrl: url,
          channelId: ch.id,
          profile: FloxPlaybackProfile.liveIptv,
          play: true,
        );
        if (!mounted || _isDisposed || token != _previewToken || !isStillActive()) {
          return;
        }
        handle.setVolume(100.0);
        setState(() {
          _previewVideoReady = true;
          _previewWebHlsHandle = handle;
        });
      } catch (e) {
        if (!mounted || _isDisposed || token != _previewToken || !isStillActive()) {
          return;
        }
        setState(() {
          _previewVideoReady = false;
          _previewWebHlsHandle = null;
          _previewErrorText = e.toString();
        });
      }
      return;
    }

    // Tear down any previous preview Media3 surface cleanly before switching decoders.
    if (_previewMedia3Controller != null) {
      _detachPreviewMedia3Listener();
      if (mounted && !_isDisposed) {
        setState(() {
          _previewVideoReady = false;
        });
        await WidgetsBinding.instance.endOfFrame;
      }
      if (!mounted || _isDisposed || token != _previewToken || !isStillActive()) {
        return;
      }
    }

    if (fetchShortEpg &&
        ch.xtreamBaseUrl.isNotEmpty &&
        ch.xtreamStreamId.isNotEmpty &&
        !_shortEpgFetchedIds.contains(ch.id)) {
      unawaited(_loadFocusedChannelShortEpg(ch, token));
    }

    final preferMedia3 = !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android &&
        !forceMpv &&
        _previewEngineMode != 'MPV' &&
        FloxMediaEngine.shouldUseMedia3(
          streamUrl: url,
          mediaType: 'iptv',
          videoDecoder: FloxExtendedSettingsStore.videoDecoder,
          forceLibMpv: forceMpv,
        );

    if (preferMedia3) {
      setState(() {
        _activePreviewChannelId = ch.id;
        _previewWebHlsHandle = null;
        _previewVideoReady = false;
        _previewErrorText = '';
      });
      try {
        final m3Res = await FloxMediaEngine.instance.openMedia3Stream(
          ownerId: ownerId,
          rawUrl: url,
          channelId: ch.id,
          customHeader: ch.customHeader,
          timeout: const Duration(seconds: 10),
          profile: FloxPlaybackProfile.liveIptv,
          play: true,
          isFullscreen: false,
          onControllerCreated: (createdCtrl) async {
            if (!mounted ||
                _isDisposed ||
                token != _previewToken ||
                !isStillActive()) {
              return;
            }
            _detachPreviewMedia3Listener();
            _previewMedia3Controller = createdCtrl;
            createdCtrl.addListener(_onPreviewMedia3Update);
            setState(() {
              _activePreviewChannelId = ch.id;
              _previewVideoReady = true;
              _previewErrorText = '';
            });
            await WidgetsBinding.instance.endOfFrame;
          },
          onControllerDisposing: (disposingCtrl) async {
            if (identical(_previewMedia3Controller, disposingCtrl)) {
              _detachPreviewMedia3Listener();
              if (mounted && !_isDisposed) {
                setState(() {
                  _previewVideoReady = false;
                });
                await WidgetsBinding.instance.endOfFrame;
              }
            }
          },
        );
        if (!mounted ||
            _isDisposed ||
            token != _previewToken ||
            !isStillActive()) {
          return;
        }
        try {
          await m3Res.controller.setVolume(1.0);
        } catch (_) {}
        if (!identical(_previewMedia3Controller, m3Res.controller)) {
          _detachPreviewMedia3Listener();
          _previewMedia3Controller = m3Res.controller;
          m3Res.controller.addListener(_onPreviewMedia3Update);
        }
        setState(() {
          _previewVideoReady = true;
          _previewErrorText = '';
        });
        return;
      } catch (e) {
        if (!mounted ||
            _isDisposed ||
            token != _previewToken ||
            !isStillActive()) {
          return;
        }
        if (e.toString().contains('Cancelled')) return;
        debugPrint(
          '[FloxMediaEngine] Preview EXO open error ($e) -> silent MPV fallback',
        );
        _detachPreviewMedia3Listener();
        if (mounted && !_isDisposed) {
          setState(() {
            _previewVideoReady = false;
          });
          await WidgetsBinding.instance.endOfFrame;
        }
        if (!mounted ||
            _isDisposed ||
            token != _previewToken ||
            !isStillActive()) {
          return;
        }
      }
    }

    // Ensure the single shared MPV VideoController exists and mount its Video
    // surface BEFORE player.open() so Android / Fire TV attaches the surface cleanly.
    await FloxMediaEngine.instance.acquirePreviewSession(ownerId: ownerId);
    if (!mounted || _isDisposed || token != _previewToken || !isStillActive()) {
      return;
    }

    setState(() {
      _activePreviewChannelId = ch.id;
      _previewWebHlsHandle = null;
      _previewMedia3Controller = null;
      _previewVideoReady = FloxMediaEngine.instance.videoController != null;
      _previewErrorText = '';
    });

    // Wait for first frame / post-frame Video widget surface attachment.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || _isDisposed || token != _previewToken || !isStillActive()) {
      return;
    }

    final res = await FloxMediaEngine.instance.openStream(
      ownerId: ownerId,
      rawUrl: url,
      channelId: ch.id,
      customHeader: ch.customHeader,
      timeout: const Duration(seconds: 10),
      play: true,
      onControllerReady: (player, controller) async {
        if (!mounted ||
            _isDisposed ||
            token != _previewToken ||
            !isStillActive()) {
          return;
        }
        setState(() {
          _activePreviewChannelId = ch.id;
          _previewVideoReady = true;
          _previewErrorText = '';
        });
        await WidgetsBinding.instance.endOfFrame;
      },
    );

    if (!mounted || _isDisposed || token != _previewToken || !isStillActive()) {
      return;
    }

    if (res.opened && FloxMediaEngine.instance.videoController != null) {
      await FloxMediaEngine.instance.runExclusive((player) async {
        if (player == null) return;
        try {
          await player.setVolume(100.0);
        } catch (_) {}
      });
      if (!mounted ||
          _isDisposed ||
          token != _previewToken ||
          !isStillActive()) {
        return;
      }
      setState(() {
        _previewVideoReady = true;
        _previewErrorText = '';
      });
      unawaited(_autoAttachPreviewSubtitles(token));
    } else if (!res.cancelled) {
      setState(() {
        _previewVideoReady = false;
        _previewErrorText = res.errorMessage ?? 'Preview unavailable';
      });
    }
  }

  Future<void> _startPreviewForChannel(
    IptvChannelEntry ch, {
    bool forceMpv = false,
  }) {
    return _openPreviewViaEngine(
      ownerId: 'iptv_live_preview',
      ch: ch,
      isStillActive: () => !_isDisposed && _activeTab == _IptvScreenTab.liveTv,
      fetchShortEpg: true,
      forceMpv: forceMpv,
    );
  }

  void _switchPreviewEngineMode(String mode, IptvChannelEntry ch) {
    if (!mounted || _isDisposed) return;
    setState(() {
      _previewEngineMode = mode;
      _previewErrorText = '';
    });
    unawaited(_startPreviewForChannel(ch, forceMpv: mode == 'MPV'));
  }

  Future<void> _loadFocusedChannelShortEpg(
    IptvChannelEntry ch,
    int previewToken,
  ) async {
    _shortEpgFetchedIds.add(ch.id);
    final client = flox_io.createFloxHttpClient(
      connectionTimeout: const Duration(seconds: 6),
    );
    _activeHttpClients.add(client);
    try {
      final epg = await FloxIptvIngestionService.fetchXtreamShortEpg(
        serverUrl: ch.xtreamBaseUrl,
        username: ch.xtreamUsername,
        password: ch.xtreamPassword,
        streamId: ch.xtreamStreamId,
        customHeader: ch.customHeader,
        client: client,
      );
      if (!mounted || epg == null || previewToken != _previewToken) return;
      final idx = _channels.indexWhere((e) => e.id == ch.id);
      if (idx >= 0) {
        final updated = _channels[idx].copyWithEpg(
          currentProgram: epg.currentProgram,
          currentTimeRange: epg.currentTimeRange,
          nextProgram: epg.nextProgram,
          epgSynopsis: epg.synopsis,
          progress: epg.progress,
        );
        _channels[idx] = updated;
        if (_focusedChannelNotifier.value?.id == updated.id) {
          _focusedChannelNotifier.value = updated;
        }
        _rebuildChannelFilterIndex();
      }
    } catch (_) {
    } finally {
      _activeHttpClients.remove(client);
      client.close();
    }
  }

  Future<void> _ensureXtreamCategoryLoaded(String categoryName) async {
    final sources = FloxSettingsStore.iptvSources
        .where((s) =>
            s.isEnabled &&
            (s.loginType == IptvSourceLoginType.xtreamLogin ||
                FloxIptvIngestionService.extractXtreamCredentials(
                        s.serverOrUrl) !=
                    null))
        .toList();
    if (sources.isEmpty) return;

    final catLower = categoryName.trim().toLowerCase();
    final alreadyLoaded = _channels.any(
      (c) => c.mediaKind == 'live' && c.group.trim().toLowerCase() == catLower,
    );
    if (alreadyLoaded) return;

    for (final src in sources) {
      final ext =
          FloxIptvIngestionService.extractXtreamCredentials(src.serverOrUrl);
      final base = ext?.baseUrl ?? src.serverOrUrl.trim();
      final user = ext?.username ?? src.username.trim();
      final pass = ext?.password ?? src.password.trim();
      if (base.isEmpty || user.isEmpty || pass.isEmpty) continue;

      if (_lazyXtreamCategoryIds.isEmpty) {
        final catsRes = await FloxIptvIngestionService.fetchXtreamLiveCategories(
          serverUrl: base,
          username: user,
          password: pass,
          customHeader: src.customHeader,
        );
        if (!mounted) return;
        for (final c in catsRes.categories) {
          _lazyXtreamCategoryIds['${src.id}|${c.name.toLowerCase()}'] = c.id;
        }
      }

      final cid = _lazyXtreamCategoryIds['${src.id}|$catLower'];
      if (cid == null || cid.isEmpty) continue;
      final fetched =
          await FloxIptvIngestionService.fetchXtreamLiveStreamsByCategory(
        sourceLabel: src.name,
        serverUrl: base,
        username: user,
        password: pass,
        categoryId: cid,
        categoryName: categoryName,
        customHeader: src.customHeader,
      );
      if (!mounted || fetched.isEmpty) return;
      final existingIds = _channels.map((e) => e.id).toSet();
      final added = fetched.where((e) => !existingIds.contains(e.id)).toList();
      if (added.isNotEmpty) {
        setState(() => _channels.addAll(added));
        _rebuildChannelFilterIndex();
      }
    }
  }

  Future<void> _rebuildFixtureMatchIndex() async {
    final rev = ++_indexRevision;
    final allowed = _profileAllowedChannels;
    if (allowed.isEmpty) {
      if (mounted) setState(() => _fixtureMatchCache = {});
      return;
    }

    final channelMaps = [
      for (int i = 0; i < allowed.length; i++)
        <String, String>{
          'idx': '$i',
          'hay':
              '${allowed[i].name} ${allowed[i].group} ${allowed[i].currentProgram} ${allowed[i].epgSynopsis}'
                  .toLowerCase(),
          'live': allowed[i].currentlyOnLive ? '1' : '0',
          'num': allowed[i].number,
        },
    ];
    final fixtureMaps = [
      for (final fx in _sportsFixtures)
        <String, String>{
          'id': fx.id,
          'sport': fx.sport.toLowerCase(),
          'league': fx.league.toLowerCase(),
          'home': fx.homeTeam.toLowerCase(),
          'away': fx.awayTeam.toLowerCase(),
          'hint': fx.matchedChannelHint.trim().toLowerCase(),
        },
    ];

    try {
      final indexMap = await compute(
        _scoreAllFixturesCompute,
        <String, Object>{
          'fixtures': fixtureMaps,
          'channels': channelMaps,
          'broadcasterHints': _sportBroadcasterHints,
        },
      ).timeout(const Duration(seconds: 4));

      if (!mounted || rev != _indexRevision) return;
      final hydrated = <String, List<IptvChannelEntry>>{};
      indexMap.forEach((fxId, idxs) {
        hydrated[fxId] = [
          for (final idx in idxs)
            if (idx >= 0 && idx < allowed.length) allowed[idx],
        ];
      });
      setState(() => _fixtureMatchCache = hydrated);
    } catch (_) {}
  }

  static Map<String, List<int>> _scoreAllFixturesCompute(
    Map<String, Object> payload,
  ) {
    final fixtures = (payload['fixtures'] as List).cast<Map<String, String>>();
    final channels = (payload['channels'] as List).cast<Map<String, String>>();
    final broadcasterHints =
        (payload['broadcasterHints'] as Map).cast<String, List<String>>();
    return _scoreAllFixturesInIsolate(
      fixtures: fixtures,
      channels: channels,
      broadcasterHints: broadcasterHints,
    );
  }

  static Map<String, List<int>> _scoreAllFixturesInIsolate({
    required List<Map<String, String>> fixtures,
    required List<Map<String, String>> channels,
    required Map<String, List<String>> broadcasterHints,
  }) {
    final out = <String, List<int>>{};
    for (final fx in fixtures) {
      final fxId = fx['id'] ?? '';
      final sport = fx['sport'] ?? '';
      final league = fx['league'] ?? '';
      final home = fx['home'] ?? '';
      final away = fx['away'] ?? '';
      final hint = fx['hint'] ?? '';
      final broadcasters = broadcasterHints[sport] ?? const [];
      final toks = <String>[
        for (final t in [...home.split(' '), ...away.split(' '), ...league.split(' ')])
          if (t.length >= 3) t,
      ];

      final scored = <(int score, bool isLive, int idx)>[];
      for (final ch in channels) {
        final hay = ch['hay'] ?? '';
        int pts = 0;
        if (hint.isNotEmpty && hay.contains(hint)) pts += 32;
        if (home.length >= 4 && hay.contains(home)) pts += 28;
        if (away.length >= 4 && hay.contains(away)) pts += 26;
        for (final tok in toks) {
          if (hay.contains(tok)) pts += 8;
        }
        for (final br in broadcasters) {
          if (hay.contains(br)) {
            pts += 18;
            break;
          }
        }
        if (hay.contains('sport') || hay.contains('arena') || hay.contains('event')) {
          pts += 12;
        }
        final isLive = ch['live'] == '1';
        if (isLive) pts += 10;
        if (pts >= 42) {
          final idx = int.tryParse(ch['idx'] ?? '') ?? -1;
          if (idx >= 0) scored.add((pts.clamp(35, 99), isLive, idx));
        }
      }
      scored.sort((a, b) {
        final s = b.$1.compareTo(a.$1);
        if (s != 0) return s;
        if (a.$2 != b.$2) return a.$2 ? -1 : 1;
        return a.$3.compareTo(b.$3);
      });
      out[fxId] = scored.take(12).map((e) => e.$3).toList();
    }
    return out;
  }

  void _onSettingsRevisionChanged() {
    if (!mounted) return;
    if (FloxIptvIngestionService.hasConfiguredPlaylist()) {
      if (FloxIptvIngestionStore.entries.isNotEmpty) {
        setState(() {
          _channels = List.of(FloxIptvIngestionStore.entries);
          _selectedChannelIndex = 0;
          _syncSummaryText = FloxIptvIngestionStore.summaryText;
        });
        _rebuildChannelFilterIndex();
        _rebuildFixtureMatchIndex();
      } else if (!_isLoadingPlaylist) {
        _syncConfiguredProviders();
      }
    } else {
      setState(() {
        _channels = List.of(_defaultChannels);
        _selectedChannelIndex = 0;
        _syncSummaryText = 'Live Channels: 4';
      });
      _rebuildChannelFilterIndex();
      _rebuildFixtureMatchIndex();
    }
  }

  Future<void> _loadProfileAndProviderCatalogs() async {
    FloxIptvIngestionStore.hydrateFromSources(FloxSettingsStore.iptvSources);
    final profile = await FloxProfileStorage.getActiveProfile();
    if (profile != null &&
        FloxIptvIngestionStore.entries.isEmpty &&
        FloxIptvIngestionService.hasConfiguredPlaylist()) {
      await FloxIptvIngestionStore.loadCachedIntoStoreIfNeeded(profile.id);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedFavs = prefs.getStringList('flox_iptv_favourites');
      if (savedFavs != null && savedFavs.isNotEmpty) {
        _favouriteIds
          ..clear()
          ..addAll(savedFavs);
      }
    } catch (_) {}
    if (!mounted) return;
    final hasConfigured = FloxIptvIngestionService.hasConfiguredPlaylist();
    setState(() {
      _activeProfile = profile;
      _selectedChannelIndex = 0;
      if (FloxIptvIngestionStore.entries.isNotEmpty) {
        _channels = List.of(FloxIptvIngestionStore.entries);
        _lastStoreRevision = FloxIptvIngestionStore.snapshotRevision;
        _syncSummaryText = FloxIptvIngestionStore.effectiveSummaryText;
      } else if (hasConfigured) {
        _channels = [];
        _syncSummaryText = FloxIptvIngestionStore.hasHydratedContent
            ? FloxIptvIngestionStore.effectiveSummaryText
            : 'Syncing IPTV sources...';
      } else {
        _channels = List.of(_defaultChannels);
        _syncSummaryText = 'Live Channels: 4 | Movies: 1 | Series: 1';
      }
    });
    _rebuildChannelFilterIndex();
    _rebuildFixtureMatchIndex();
    final initialVisible = _visibleChannels;
    _syncSelectedChannelFocus(
      0,
      initialVisible.isNotEmpty ? initialVisible.first : null,
    );
    if (initialVisible.isNotEmpty && _activeTab == _IptvScreenTab.liveTv) {
      _scheduleChannelPreview(initialVisible.first);
    }
    if (hasConfigured && FloxIptvIngestionStore.entries.isEmpty) {
      await _syncConfiguredProviders(force: false);
    }
  }

  Future<void> _syncConfiguredProviders({bool force = false}) async {
    if (!FloxIptvIngestionService.hasConfiguredPlaylist()) {
      if (mounted) {
        setState(() {
          _isLoadingPlaylist = false;
          _channels = List.of(_defaultChannels);
          _selectedChannelIndex = 0;
          _syncSummaryText = 'Live Channels: 4 | Movies: 1 | Series: 1';
        });
      }
      return;
    }

    FloxIptvIngestionStore.hydrateFromSources(FloxSettingsStore.iptvSources);
    setState(() {
      _isLoadingPlaylist = true;
      _syncSummaryText = FloxIptvIngestionStore.hasHydratedContent
          ? FloxIptvIngestionStore.effectiveSummaryText
          : 'Syncing ${FloxSettingsStore.iptvSources.where((s) => s.isEnabled).length.clamp(1, 99)} IPTV source(s)...';
    });

    try {
      final result =
          await FloxIptvIngestionService.syncAllConfiguredProviders(force: force);
      if (!mounted) return;
      setState(() {
        _isLoadingPlaylist = false;
        if (result.entries.isNotEmpty) {
          _channels = List.of(result.entries);
          _selectedChannelIndex = 0;
          _syncSummaryText = FloxIptvIngestionStore.effectiveSummaryText;
        } else if (_channels.isEmpty) {
          _selectedChannelIndex = 0;
          _syncSummaryText = FloxIptvIngestionStore.hasHydratedContent
              ? FloxIptvIngestionStore.effectiveSummaryText
              : (result.error ??
                  (kIsWeb
                      ? 'Browser blocked cross-origin IPTV API (CORS) — test on Android/Fire TV/Windows or set proxy'
                      : 'Could not reach IPTV provider(s) — check URL/credentials/network'));
        }
      });
      _rebuildChannelFilterIndex();
      _rebuildFixtureMatchIndex();
      final initialVisible = _visibleChannels;
      _syncSelectedChannelFocus(
        0,
        initialVisible.isNotEmpty ? initialVisible.first : null,
      );
      if (initialVisible.isNotEmpty && _activeTab == _IptvScreenTab.liveTv) {
        _scheduleChannelPreview(initialVisible.first);
      }
    } finally {
      if (mounted && _isLoadingPlaylist) {
        setState(() => _isLoadingPlaylist = false);
      }
    }
  }

  static const Map<String, List<String>> _sportBroadcasterHints = {
    'football': ['tnt', 'sky sports', 'peacock', 'optus', 'bein', 'sony ten', 'star sports', 'usa', 'nbc'],
    'cricket': ['star sports', 'willow', 'sky cricket', 'fox cricket', 'jiocinema', 'ptv sports', 'tnt'],
    'basketball': ['espn', 'tnt', 'nba tv', 'abc', 'sky sports'],
    'motor racing': ['sky sports f1', 'f1 tv', 'espn', 'fox sports'],
    'tennis': ['tennis channel', 'sky sports tennis', 'espn', 'sony ten', 'eurosport'],
    'fights': ['tnt', 'espn+', 'ufc', 'dazn', 'ppv', 'main event'],
    'american football': ['cbs', 'fox', 'nbc', 'espn', 'nfl', 'redzone'],
    'ice hockey': ['nhl', 'espn', 'tnt', 'sportsnet'],
    'baseball': ['mlb', 'espn', 'fox', 'yes'],
    'golf': ['golf channel', 'sky sports golf', 'cbs', 'nbc'],
    'rugby': ['sky sports', 'tnt', 'stan', 'super sport'],
  };

  (int score, String reason) _aiScoreChannel(
    SportsFixtureEntry fx,
    IptvChannelEntry ch,
  ) {
    final hay =
        '${ch.name} ${ch.group} ${ch.currentProgram} ${ch.epgSynopsis}'.toLowerCase();
    int pts = 0;
    final reasons = <String>[];

    final hint = fx.matchedChannelHint.trim().toLowerCase();
    if (hint.isNotEmpty && hay.contains(hint)) {
      pts += 32;
      reasons.add('Matched hint "$hint"');
    }

    final home = fx.homeTeam.toLowerCase();
    final away = fx.awayTeam.toLowerCase();
    if (home.length >= 4 && hay.contains(home)) {
      pts += 28;
      reasons.add('Direct home team match');
    }
    if (away.length >= 4 && hay.contains(away)) {
      pts += 26;
      reasons.add('Direct away team match');
    }

    for (final tok in [
      ...home.split(RegExp(r'\s+')),
      ...away.split(RegExp(r'\s+')),
      ...fx.league.toLowerCase().split(RegExp(r'\s+')),
    ]) {
      if (tok.length >= 3 && hay.contains(tok)) {
        pts += 8;
      }
    }

    final broadcasters =
        _sportBroadcasterHints[fx.sport.toLowerCase()] ?? const [];
    for (final br in broadcasters) {
      if (hay.contains(br)) {
        pts += 18;
        reasons.add('Broadcaster ($br)');
        break;
      }
    }

    if (hay.contains('sport') || hay.contains('arena') || hay.contains('event')) {
      pts += 12;
      if (reasons.isEmpty) reasons.add('Live Sports/Event feed');
    }
    if (ch.currentlyOnLive) pts += 10;

    final pct = pts.clamp(35, 99);
    return (
      pct,
      reasons.isEmpty ? 'General IPTV sports catalog fallback' : reasons.join(' • '),
    );
  }

  List<IptvChannelEntry> _findAllMatchingChannelsForFixture(
    SportsFixtureEntry fx, {
    bool liveOnly = false,
  }) {
    final cached = _fixtureMatchCache[fx.id];
    if (cached != null && cached.isNotEmpty) {
      if (!liveOnly) return cached;
      final liveHits = cached.where((c) => c.currentlyOnLive).toList();
      return liveHits.isNotEmpty ? liveHits : cached;
    }
    return const [];
  }

  Future<void> _verifySingleChannelStream(
    SportsFixtureEntry fx,
    IptvChannelEntry ch,
  ) async {
    final (confidence, reason) = _aiScoreChannel(fx, ch);
    if (mounted) {
      setState(() {
        _aiVerifications[ch.id] = _AiChannelVerification(
          isChecking: true,
          confidencePct: confidence,
          reason: reason,
        );
      });
    }

    final sw = Stopwatch()..start();
    bool reachable = false;
    final client = flox_io.createFloxHttpClient(
      connectionTimeout: const Duration(seconds: 6),
    );
    _activeHttpClients.add(client);
    try {
      final preparedUrl =
          FloxIptvIngestionService.preparePlayableStreamUrl(ch.streamUrl);
      final authPrep = FloxIptvIngestionService.extractUrlAuthAndHeaders(
        preparedUrl,
        customHeader: ch.customHeader,
        useStreamHeaders: true,
      );
      final req = http.Request('GET', _proxiedUri(authPrep.url));
      req.headers.addAll(authPrep.headers);
      req.headers['Range'] = 'bytes=0-1024';
      final res = await client.send(req).timeout(const Duration(seconds: 6));
      reachable = res.statusCode >= 200 && res.statusCode < 400;
      unawaited(res.stream.drain<void>().catchError((_) {}));
    } catch (_) {
      reachable = false;
    } finally {
      _activeHttpClients.remove(client);
      client.close();
    }
    sw.stop();

    if (!mounted) return;
    setState(() {
      _aiVerifications[ch.id] = _AiChannelVerification(
        isChecking: false,
        isVerifiedLive: reachable,
        isUnreachable: !reachable,
        confidencePct: reachable
            ? (confidence + 6).clamp(60, 99)
            : (confidence - 15).clamp(20, 85),
        latencyMs: sw.elapsedMilliseconds,
        reason: reachable
            ? '$reason • HTTP stream alive (${sw.elapsedMilliseconds}ms)'
            : '$reason • Stream unreachable / timeout',
      );
    });
  }

  Future<void> _runAiVerifyForVisibleFixtures() async {
    if (_isRunningAiVerify) return;
    setState(() => _isRunningAiVerify = true);
    try {
      final toCheck = <Future<void>>[];
      final seenChannelIds = <String>{};
      for (final fx in _sportsFixtures.take(8)) {
        final candidates = _findAllMatchingChannelsForFixture(fx);
        for (final ch in candidates.take(2)) {
          if (seenChannelIds.add(ch.id)) {
            toCheck.add(_verifySingleChannelStream(fx, ch));
          }
        }
      }
      await Future.wait(toCheck);
    } finally {
      if (mounted) setState(() => _isRunningAiVerify = false);
    }
  }

  Future<void> _openMatchCenter(SportsFixtureEntry fx) async {
    final liveMatches = _findAllMatchingChannelsForFixture(fx, liveOnly: true);
    final candidates = liveMatches.isNotEmpty
        ? liveMatches
        : _findAllMatchingChannelsForFixture(fx, liveOnly: false);

    setState(() {
      _activeMatchCenterFixture = fx;
      _heroFocusedFixture = fx;
      _selectedMatchFeedIndex = 0;
    });

    for (final ch in candidates.take(4)) {
      if (!_aiVerifications.containsKey(ch.id)) {
        unawaited(_verifySingleChannelStream(fx, ch));
      }
    }

    if (candidates.isNotEmpty) {
      await _startMatchCenterFeedPreview(candidates.first);
    }
  }

  void _closeMatchCenter() {
    _previewDebounceTimer?.cancel();
    _previewToken++;
    FloxMediaEngine.instance.cancelPendingOpens();
    unawaited(
      FloxMediaEngine.instance.pauseActive(ifOwnerId: 'sports_match_preview'),
    );
    setState(() {
      _activeMatchCenterFixture = null;
      _previewVideoReady = false;
      _previewWebHlsHandle = null;
    });
  }

  Future<void> _startMatchCenterFeedPreview(IptvChannelEntry ch) {
    return _openPreviewViaEngine(
      ownerId: 'sports_match_preview',
      ch: ch,
      isStillActive: () => _activeMatchCenterFixture != null,
      forceMpv: true,
    );
  }

  Future<void> _openFullscreenForFixtureFeed(
    SportsFixtureEntry fx,
    IptvChannelEntry channel,
    List<IptvChannelEntry> queueFeeds,
  ) async {
    _previewDebounceTimer?.cancel();
    _previewToken++;
    for (final c in _activeHttpClients.toList()) {
      try {
        c.close();
      } catch (_) {}
    }
    _activeHttpClients.clear();
    final canPromote = FloxMediaEngine.instance.canPromoteStream(
      rawUrl: channel.streamUrl,
      channelId: channel.id,
    );
    await FloxMediaEngine.instance.prepareForFullscreenPlayer(
      canPromote: canPromote,
      previewOwnerId: 'sports_match_preview',
    );
    if (!mounted) return;
    setState(() => _isFullscreenPushed = true);
    final playableFeeds = [
      for (final c in queueFeeds)
        if (c.streamUrl.trim().isNotEmpty) c,
    ];
    final queueUrls = [for (final c in playableFeeds) c.streamUrl.trim()];
    final queueIds = [for (final c in playableFeeds) c.id];
    final queueTitles = [
      for (final c in playableFeeds) '${fx.homeTeam} vs ${fx.awayTeam} • ${c.name}',
    ];
    final queueSubtitles = [
      for (final c in playableFeeds)
        '${fx.league} • ${c.sourceName} • CH ${c.number}',
    ];

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxPlayerScreen(
          title: '${fx.homeTeam} vs ${fx.awayTeam}',
          subtitle: '${fx.league} • ${channel.sourceName} • ${channel.name}',
          streamUrl: channel.streamUrl,
          mediaId: fx.id,
          mediaType: 'iptv',
          channelQueue: queueUrls,
          channelIds: queueIds,
          channelTitles: queueTitles,
          channelSubtitles: queueSubtitles,
          customHeader: channel.customHeader,
          guideSummary:
              '${fx.sport} • ${fx.league} (${fx.timeLabel}) via ${channel.sourceName} CH ${channel.number} ${channel.name}',
          promoteActivePreview: true,
          forceInternalPlayer: true,
          returnToPreviewOwnerId: 'sports_match_preview',
          onChannelIndexChanged: (idx) {
            if (!mounted || idx < 0 || idx >= playableFeeds.length) return;
            final zapped = playableFeeds[idx];
            final feedIdx = queueFeeds.indexWhere((c) => c.id == zapped.id);
            setState(() {
              if (feedIdx >= 0) _selectedMatchFeedIndex = feedIdx;
              _activePreviewChannelId = zapped.id;
              _previewVideoReady = FloxMediaEngine.instance.videoController != null;
            });
          },
          sharedPlayer: FloxMediaEngine.instance.player,
          sharedVideoController: FloxMediaEngine.instance.videoController,
          initialBufferedUrl:
              canPromote ? FloxMediaEngine.instance.activeResolvedUrl : null,
          sharedOpRunner: (op) => FloxMediaEngine.instance.runExclusive((_) => op()),
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _isFullscreenPushed = false);
    if (_activeMatchCenterFixture == null) return;
    final activeId = FloxMediaEngine.instance.activeChannelId;
    final restored =
        queueFeeds.where((c) => c.id == activeId).firstOrNull ?? channel;
    setState(() {
      _activePreviewChannelId = restored.id;
      _previewWebHlsHandle =
          kIsWeb ? FloxMediaEngine.instance.webHlsHandle : null;
      _previewVideoReady = (kIsWeb
              ? FloxMediaEngine.instance.webHlsHandle != null
              : FloxMediaEngine.instance.videoController != null) &&
          FloxMediaEngine.instance.hasBufferedMedia;
    });
    if (!FloxMediaEngine.instance.canPromoteStream(
      rawUrl: restored.streamUrl,
      channelId: restored.id,
    )) {
      unawaited(_startMatchCenterFeedPreview(restored));
    }
  }

  void _launchFixtureStream(SportsFixtureEntry fx) {
    unawaited(_openMatchCenter(fx));
  }

  Future<void> _openSportsAndLeaguesModal() async {
    final selectableSports =
        _sportCategories.where((s) => s != 'All').toList();
    String activeSportInModal =
        _selectedSport == 'All' ? selectableSports.first : _selectedSport;
    final sportFocusNodes = List.generate(
      selectableSports.length,
      (i) => FocusNode(debugLabel: 'sports_modal_left_$i'),
    );
    final rightFirstToggleFocus =
        FocusNode(debugLabel: 'sports_modal_right_first');
    final closeFocus = FocusNode(debugLabel: 'sports_modal_close');
    final resetFocus = FocusNode(debugLabel: 'sports_modal_reset');
    final doneFocus = FocusNode(debugLabel: 'sports_modal_done');

    FocusNode activeSportNode() {
      final idx = selectableSports.indexWhere(
        (s) => s.toLowerCase() == activeSportInModal.toLowerCase(),
      );
      return sportFocusNodes[idx >= 0 ? idx : 0];
    }

    await showFloxDialogWithFocusRestore<void>(
      context: context,
      builder: (ctx) => PopScope(
        canPop: true,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
              Navigator.pop(ctx);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: StatefulBuilder(
            builder: (context, setModalState) {
              final sportLeagues = _leagues
                  .where((l) =>
                      l.sport.toLowerCase() ==
                      activeSportInModal.toLowerCase())
                  .toList();
              final allSportEnabled = sportLeagues.isNotEmpty &&
                  sportLeagues.every((l) => l.enabled);
              final enabledTotal = _leagues.where((l) => l.enabled).length;

              return Dialog(
                backgroundColor: const Color(0xFF0E131D),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: const BorderSide(color: Colors.white12),
                ),
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(maxWidth: 820, maxHeight: 620),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(22, 18, 22, 16),
                    child: FocusTraversalGroup(
                      policy: ReadingOrderTraversalPolicy(),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Sports & leagues',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize:
                                            FloxTypography.sectionHeaderSize,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Choose what shows on the Sports board. Also in Settings > IPTV.',
                                      style: TextStyle(
                                        color:
                                            Colors.white.withValues(alpha: 0.55),
                                        fontSize: FloxTypography.bodyTitleSize,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              FloxTvFocusable(
                                focusNode: closeFocus,
                                borderRadius: BorderRadius.circular(10),
                                onKeyEvent: (_, event) {
                                  if (event is KeyDownEvent &&
                                      event.logicalKey ==
                                          LogicalKeyboardKey.arrowDown) {
                                    final target = activeSportNode();
                                    if (target.canRequestFocus) {
                                      target.requestFocus();
                                      return KeyEventResult.handled;
                                    }
                                  }
                                  return KeyEventResult.ignored;
                                },
                                onTap: () => Navigator.pop(ctx),
                                builder: (_, focused) => Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: focused
                                        ? kFloxTvFocusFill
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: focused
                                          ? kFloxTvAccent
                                          : Colors.white12,
                                    ),
                                  ),
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                    color: focused
                                        ? kFloxTvAccent
                                        : Colors.white70,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Expanded(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: 230,
                                  child: SingleChildScrollView(
                                    child: Column(
                                      children: [
                                        for (int idx = 0;
                                            idx < selectableSports.length;
                                            idx++) ...[
                                          if (idx > 0) const SizedBox(height: 4),
                                          Builder(
                                            builder: (context) {
                                              final sp = selectableSports[idx];
                                              final spList = _leagues
                                                  .where((l) =>
                                                      l.sport.toLowerCase() ==
                                                      sp.toLowerCase())
                                                  .toList();
                                              final spOn = spList
                                                  .where((l) => l.enabled)
                                                  .length;
                                              final isSelected =
                                                  sp.toLowerCase() ==
                                                      activeSportInModal
                                                          .toLowerCase();

                                              return FloxTvFocusable(
                                                focusNode: sportFocusNodes[idx],
                                                autofocus: isSelected,
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                                onKeyEvent: (_, event) {
                                                  if (event is! KeyDownEvent) {
                                                    return KeyEventResult
                                                        .ignored;
                                                  }
                                                  if (event.logicalKey ==
                                                          LogicalKeyboardKey
                                                              .arrowRight &&
                                                      rightFirstToggleFocus
                                                          .canRequestFocus) {
                                                    rightFirstToggleFocus
                                                        .requestFocus();
                                                    return KeyEventResult
                                                        .handled;
                                                  }
                                                  if (idx == 0 &&
                                                      event.logicalKey ==
                                                          LogicalKeyboardKey
                                                              .arrowUp &&
                                                      closeFocus
                                                          .canRequestFocus) {
                                                    closeFocus.requestFocus();
                                                    return KeyEventResult
                                                        .handled;
                                                  }
                                                  if (idx ==
                                                          selectableSports
                                                                  .length -
                                                              1 &&
                                                      event.logicalKey ==
                                                          LogicalKeyboardKey
                                                              .arrowDown &&
                                                      resetFocus
                                                          .canRequestFocus) {
                                                    resetFocus.requestFocus();
                                                    return KeyEventResult
                                                        .handled;
                                                  }
                                                  return KeyEventResult.ignored;
                                                },
                                                onFocusChange: (focused) {
                                                  if (focused &&
                                                      activeSportInModal
                                                              .toLowerCase() !=
                                                          sp.toLowerCase()) {
                                                    setModalState(() =>
                                                        activeSportInModal =
                                                            sp);
                                                  }
                                                },
                                                onTap: () => setModalState(
                                                  () => activeSportInModal = sp,
                                                ),
                                                builder: (context, focused) =>
                                                    Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 12,
                                                    vertical: 10,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: focused
                                                        ? kFloxTvFocusFill
                                                        : (isSelected
                                                            ? Colors.white
                                                                .withValues(
                                                                    alpha: 0.12)
                                                            : Colors
                                                                .transparent),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            10),
                                                    border: Border.all(
                                                      color: focused
                                                          ? kFloxTvAccent
                                                          : Colors.transparent,
                                                      width:
                                                          focused ? 1.8 : 1.0,
                                                    ),
                                                  ),
                                                  child: Row(
                                                    children: [
                                                      Expanded(
                                                        child: Text(
                                                          sp,
                                                          style: TextStyle(
                                                            color: isSelected ||
                                                                    focused
                                                                ? Colors.white
                                                                : Colors
                                                                    .white70,
                                                            fontSize:
                                                                FloxTypography
                                                                    .bodyTitleSize,
                                                            fontWeight:
                                                                isSelected ||
                                                                        focused
                                                                    ? FontWeight
                                                                        .w800
                                                                    : FontWeight
                                                                        .w600,
                                                          ),
                                                        ),
                                                      ),
                                                      Text(
                                                        spList.isEmpty
                                                            ? '0/0'
                                                            : '$spOn/${spList.length}',
                                                        style: TextStyle(
                                                          color: Colors.white
                                                              .withValues(
                                                                  alpha: 0.45),
                                                          fontSize:
                                                              FloxTypography
                                                                  .subtitleSize,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 18),
                                Expanded(
                                  child: SingleChildScrollView(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        FloxTvFocusable(
                                          focusNode: rightFirstToggleFocus,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          onKeyEvent: (_, event) {
                                            if (event is! KeyDownEvent) {
                                              return KeyEventResult.ignored;
                                            }
                                            if (event.logicalKey ==
                                                LogicalKeyboardKey.arrowLeft) {
                                              final target = activeSportNode();
                                              if (target.canRequestFocus) {
                                                target.requestFocus();
                                                return KeyEventResult.handled;
                                              }
                                            }
                                            if (event.logicalKey ==
                                                    LogicalKeyboardKey
                                                        .arrowUp &&
                                                closeFocus.canRequestFocus) {
                                              closeFocus.requestFocus();
                                              return KeyEventResult.handled;
                                            }
                                            if (sportLeagues.isEmpty &&
                                                event.logicalKey ==
                                                    LogicalKeyboardKey
                                                        .arrowDown &&
                                                doneFocus.canRequestFocus) {
                                              doneFocus.requestFocus();
                                              return KeyEventResult.handled;
                                            }
                                            return KeyEventResult.ignored;
                                          },
                                          onTap: () {
                                            final nextVal = !allSportEnabled;
                                            setModalState(() {
                                              for (final l in sportLeagues) {
                                                l.enabled = nextVal;
                                              }
                                            });
                                          },
                                          builder: (_, focused) => Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 12,
                                            ),
                                            decoration: BoxDecoration(
                                              color: focused
                                                  ? kFloxTvFocusFill
                                                  : const Color(0xFF131824),
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              border: Border.all(
                                                color: focused
                                                    ? kFloxTvAccent
                                                    : Colors.white10,
                                                width: focused ? 2.0 : 1.0,
                                              ),
                                            ),
                                            child: Row(
                                              children: [
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        'All ${activeSportInModal.toLowerCase()}',
                                                        style: const TextStyle(
                                                          color: Colors.white,
                                                          fontSize: FloxTypography
                                                              .sectionHeaderSize,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                      ),
                                                      Text(
                                                        '${sportLeagues.length} leagues',
                                                        style: TextStyle(
                                                          color: Colors.white
                                                              .withValues(
                                                                  alpha: 0.5),
                                                          fontSize:
                                                              FloxTypography
                                                                  .subtitleSize,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                ExcludeFocus(
                                                  child: Switch(
                                                    value: allSportEnabled,
                                                    activeThumbColor:
                                                        const Color(0xFF38BDF8),
                                                    onChanged: (val) {
                                                      setModalState(() {
                                                        for (final l
                                                            in sportLeagues) {
                                                          l.enabled = val;
                                                        }
                                                      });
                                                    },
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 14),
                                        Text(
                                          'LEAGUES',
                                          style: TextStyle(
                                            color: Colors.white
                                                .withValues(alpha: 0.45),
                                            fontSize:
                                                FloxTypography.subtitleSize,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 1.2,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        for (int li = 0;
                                            li < sportLeagues.length;
                                            li++)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                                bottom: 8),
                                            child: FloxTvFocusable(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              onKeyEvent: (_, event) {
                                                if (event is! KeyDownEvent) {
                                                  return KeyEventResult.ignored;
                                                }
                                                if (event.logicalKey ==
                                                    LogicalKeyboardKey
                                                        .arrowLeft) {
                                                  final target =
                                                      activeSportNode();
                                                  if (target.canRequestFocus) {
                                                    target.requestFocus();
                                                    return KeyEventResult
                                                        .handled;
                                                  }
                                                }
                                                if (li ==
                                                        sportLeagues.length -
                                                            1 &&
                                                    event.logicalKey ==
                                                        LogicalKeyboardKey
                                                            .arrowDown &&
                                                    doneFocus.canRequestFocus) {
                                                  doneFocus.requestFocus();
                                                  return KeyEventResult.handled;
                                                }
                                                return KeyEventResult.ignored;
                                              },
                                              onTap: () => setModalState(
                                                () => sportLeagues[li].enabled =
                                                    !sportLeagues[li].enabled,
                                              ),
                                              builder: (_, focused) =>
                                                  Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 14,
                                                  vertical: 10,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: focused
                                                      ? kFloxTvFocusFill
                                                      : const Color(0xFF131824),
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                  border: Border.all(
                                                    color: focused
                                                        ? kFloxTvAccent
                                                        : Colors.white10,
                                                    width: focused ? 2.0 : 1.0,
                                                  ),
                                                ),
                                                child: Row(
                                                  children: [
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                          Text(
                                                            sportLeagues[li]
                                                                .name,
                                                            style:
                                                                const TextStyle(
                                                              color:
                                                                  Colors.white,
                                                              fontSize:
                                                                  FloxTypography
                                                                      .bodyTitleSize,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                            ),
                                                          ),
                                                          Text(
                                                            sportLeagues[li]
                                                                .regionOrNote,
                                                            style: TextStyle(
                                                              color: Colors.white
                                                                  .withValues(
                                                                      alpha:
                                                                          0.5),
                                                              fontSize:
                                                                  FloxTypography
                                                                      .subtitleSize,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    ExcludeFocus(
                                                      child: Switch(
                                                        value: sportLeagues[li]
                                                            .enabled,
                                                        activeThumbColor:
                                                            const Color(
                                                                0xFF38BDF8),
                                                        onChanged: (val) {
                                                          setModalState(() =>
                                                              sportLeagues[li]
                                                                  .enabled = val);
                                                        },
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
                              ],
                            ),
                          ),
                          const Divider(color: Colors.white12, height: 18),
                          Row(
                            children: [
                              Text(
                                '$enabledTotal of ${_leagues.length} leagues on',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.55),
                                  fontSize: FloxTypography.bodyTitleSize,
                                ),
                              ),
                              const Spacer(),
                              FloxTvFocusable(
                                focusNode: resetFocus,
                                borderRadius: BorderRadius.circular(10),
                                onKeyEvent: (_, event) {
                                  if (event is KeyDownEvent &&
                                      event.logicalKey ==
                                          LogicalKeyboardKey.arrowUp) {
                                    final target = activeSportNode();
                                    if (target.canRequestFocus) {
                                      target.requestFocus();
                                      return KeyEventResult.handled;
                                    }
                                  }
                                  return KeyEventResult.ignored;
                                },
                                onTap: () {
                                  setModalState(() {
                                    for (final l in _leagues) {
                                      l.enabled = true;
                                    }
                                  });
                                },
                                builder: (_, focused) => Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: focused
                                        ? kFloxTvFocusFill
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: focused
                                          ? kFloxTvAccent
                                          : Colors.white24,
                                    ),
                                  ),
                                  child: const Text(
                                    'Reset to defaults',
                                    style: TextStyle(
                                      color: Colors.white70,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              FloxTvFocusable(
                                focusNode: doneFocus,
                                borderRadius: BorderRadius.circular(10),
                                onKeyEvent: (_, event) {
                                  if (event is KeyDownEvent &&
                                      event.logicalKey ==
                                          LogicalKeyboardKey.arrowUp &&
                                      rightFirstToggleFocus.canRequestFocus) {
                                    rightFirstToggleFocus.requestFocus();
                                    return KeyEventResult.handled;
                                  }
                                  return KeyEventResult.ignored;
                                },
                                onTap: () => Navigator.pop(ctx),
                                builder: (_, focused) => Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF38BDF8),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: focused
                                          ? Colors.white
                                          : Colors.transparent,
                                      width: 2.0,
                                    ),
                                  ),
                                  child: const Text(
                                    'Done',
                                    style: TextStyle(
                                      color: Colors.black,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    for (final n in sportFocusNodes) {
      n.dispose();
    }
    rightFirstToggleFocus.dispose();
    closeFocus.dispose();
    resetFocus.dispose();
    doneFocus.dispose();

    if (mounted) setState(() {});
  }

  void _selectCategory(String category, {bool focusChannelList = true}) {
    setState(() {
      _activeTab = _IptvScreenTab.liveTv;
      if (category == 'All Channels' || category == 'All') {
        _filterMode = _ChannelFilterMode.all;
        _selectedCategory = 'All';
      } else if (category == 'Favorites' || category == 'Favourites') {
        _filterMode = _ChannelFilterMode.favourites;
        _selectedCategory = 'Favorites';
      } else {
        _filterMode = _ChannelFilterMode.category;
        _selectedCategory = category;
      }
      _selectedChannelIndex = 0;
      _isCategoryDrawerOpen = false;
      _memoVisibleChannels = null;
    });
    final list = _visibleChannels;
    _syncSelectedChannelFocus(0, list.isNotEmpty ? list.first : null);
    if (list.isNotEmpty) {
      _scheduleChannelPreview(list.first);
    } else if (_filterMode == _ChannelFilterMode.category &&
        _selectedCategory != 'All' &&
        !_isSportsFilterActive) {
      unawaited(_ensureXtreamCategoryLoaded(_selectedCategory));
    }
    if (focusChannelList) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _isDisposed) return;
        if (_firstChannelNode.canRequestFocus) {
          _firstChannelNode.requestFocus();
        } else if (_liveTvTabNode.canRequestFocus) {
          _liveTvTabNode.requestFocus();
        }
      });
    } else if (_isSportsFilterActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _isDisposed) return;
        if (_filtersSportsChipFocus.canRequestFocus) {
          _filtersSportsChipFocus.requestFocus();
        }
      });
    }
  }

  Future<void> _openFullscreenPlayer(IptvChannelEntry channel) async {
    _previewDebounceTimer?.cancel();
    _previewToken++;
    for (final c in _activeHttpClients.toList()) {
      try {
        c.close();
      } catch (_) {}
    }
    _activeHttpClients.clear();

    // Strict single-instance handoff: unmount and dispose outgoing preview decoder
    // completely before launching fullscreen playback.
    _detachPreviewMedia3Listener();
    final focusBeforeFullscreen = FocusManager.instance.primaryFocus;
    setState(() {
      _isFullscreenPushed = true;
      _previewVideoReady = false;
      _previewWebHlsHandle = null;
    });
    await WidgetsBinding.instance.endOfFrame;
    await FloxMediaEngine.instance.stopAndDispose();
    if (!mounted || _isDisposed) return;

    final visible = _visibleChannels;
    final playableChannels = [
      for (final c in visible)
        if (c.streamUrl.trim().isNotEmpty) c,
    ];
    final queueUrls = [for (final c in playableChannels) c.streamUrl.trim()];
    final queueIds = [for (final c in playableChannels) c.id];
    final queueTitles = [for (final c in playableChannels) c.name];
    final queueSubtitles = [
      for (final c in playableChannels)
        '${c.sourceName} • CH ${c.number} • ${c.group} • ${c.maturity}',
    ];

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxPlayerScreen(
          title: channel.name,
          subtitle:
              '${channel.sourceName} • CH ${channel.number} • ${channel.group} • ${channel.maturity}',
          streamUrl: channel.streamUrl,
          mediaId: channel.id,
          mediaType: 'iptv',
          channelQueue: queueUrls,
          channelIds: queueIds,
          channelTitles: queueTitles,
          channelSubtitles: queueSubtitles,
          customHeader: channel.customHeader,
          guideSummary:
              'Now: ${channel.currentProgram} (${channel.currentTimeRange}) • Next: ${channel.nextProgram} — ${channel.epgSynopsis}',
          promoteActivePreview: false,
          forceInternalPlayer: true,
          returnToPreviewOwnerId: null,
          onChannelIndexChanged: (newIdx) {
            if (!mounted ||
                _isDisposed ||
                newIdx < 0 ||
                newIdx >= playableChannels.length) {
              return;
            }
            final zapped = playableChannels[newIdx];
            final visIdx = visible.indexWhere((c) => c.id == zapped.id);
            if (visIdx >= 0) {
              _syncSelectedChannelFocus(visIdx, zapped);
            }
            setState(() {
              _activePreviewChannelId = zapped.id;
            });
          },
          sharedOpRunner: (op) =>
              FloxMediaEngine.instance.runExclusive((_) => op()),
        ),
      ),
    );
    if (!mounted || _isDisposed) return;
    setState(() {
      _isFullscreenPushed = false;
      _previewVideoReady = false;
      _previewWebHlsHandle = null;
    });
    if (_activeTab != _IptvScreenTab.liveTv) return;
    final activeId = FloxMediaEngine.instance.activeChannelId;
    final restored =
        visible.where((c) => c.id == activeId).firstOrNull ?? channel;
    final visIdx = visible.indexWhere((c) => c.id == restored.id);
    if (visIdx >= 0) {
      _syncSelectedChannelFocus(visIdx, restored);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isDisposed || _activeTab != _IptvScreenTab.liveTv) return;
      final target = (focusBeforeFullscreen != null &&
              focusBeforeFullscreen.canRequestFocus)
          ? focusBeforeFullscreen
          : ((_lastFocusedChannelNode != null &&
                  _lastFocusedChannelNode!.canRequestFocus)
              ? _lastFocusedChannelNode!
              : _firstChannelNode);
      if (target.canRequestFocus) {
        target.requestFocus();
      }
    });
  }

  Widget _buildFixtureCard(SportsFixtureEntry fx) {
    final liveMatches =
        _findAllMatchingChannelsForFixture(fx, liveOnly: true);
    final fallbackMatches = liveMatches.isNotEmpty
        ? liveMatches
        : _findAllMatchingChannelsForFixture(fx, liveOnly: false);
    final firstMatch =
        fallbackMatches.isNotEmpty ? fallbackMatches.first : null;
    final isFollowed = _followedFixtureIds.contains(fx.id);
    final displayHomeScore = (_showScores && fx.hasScores) ? fx.homeScore : null;
    final displayAwayScore = (_showScores && fx.hasScores) ? fx.awayScore : null;

    return FloxTvFocusable(
      borderRadius: BorderRadius.circular(14),
      scaleOnFocus: 1.02,
      onTap: () => _launchFixtureStream(fx),
      builder: (context, focused) => Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: focused ? kFloxTvFocusFill : const Color(0xFF111622),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: focused
                ? kFloxTvAccent
                : (fx.isLive
                    ? const Color(0xFFF43F5E).withValues(alpha: 0.55)
                    : Colors.white12),
            width: focused ? 2.0 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    fx.league,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF38BDF8),
                      fontSize: FloxTypography.bodyTitleSize,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  fx.timeLabel,
                  style: TextStyle(
                    color: fx.isLive
                        ? const Color(0xFFFB7185)
                        : Colors.white70,
                    fontSize: FloxTypography.bodyTitleSize,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 6),
                ExcludeFocus(
                  child: Icon(
                    isFollowed
                        ? Icons.star_rounded
                        : Icons.star_border_rounded,
                    size: 16,
                    color: isFollowed
                        ? const Color(0xFFFBBF24)
                        : Colors.white38,
                  ),
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        fx.homeTeam,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: FloxTypography.sectionHeaderSize,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (displayHomeScore != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        displayHomeScore,
                        style: const TextStyle(
                          color: Color(0xFF34D399),
                          fontSize: FloxTypography.sectionHeaderSize,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        fx.awayTeam,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.78),
                          fontSize: FloxTypography.bodyTitleSize,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (displayAwayScore != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        displayAwayScore,
                        style: const TextStyle(
                          color: Color(0xFF34D399),
                          fontSize: FloxTypography.bodyTitleSize,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Builder(
                    builder: (_) {
                      if (firstMatch == null) {
                        return Text(
                          'Tap to match IPTV streams',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.5),
                            fontSize: FloxTypography.subtitleSize,
                          ),
                        );
                      }
                      final ver = _aiVerifications[firstMatch.id];
                      final (pct, _) = _aiScoreChannel(fx, firstMatch);
                      final badgeColor = ver == null
                          ? const Color(0xFFFBBF24)
                          : ver.isChecking
                              ? kFloxTvAccent
                              : ver.isVerifiedLive
                                  ? const Color(0xFF34D399)
                                  : const Color(0xFFF87171);
                      final badgeLabel = ver == null
                          ? 'AI $pct% • CH ${firstMatch.number} ${firstMatch.name}'
                          : ver.isChecking
                              ? 'AI verifying CH ${firstMatch.number}...'
                              : ver.isVerifiedLive
                                  ? 'AI Verified ✓ CH ${firstMatch.number} (${ver.confidencePct}% • ${ver.latencyMs}ms)'
                                  : 'AI Offline • ${fallbackMatches.length} alt ch';
                      return Text(
                        badgeLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: badgeColor,
                          fontSize: FloxTypography.badgeSize,
                          fontWeight: FontWeight.w700,
                        ),
                      );
                    },
                  ),
                ),
                const Icon(
                  Icons.play_circle_fill_rounded,
                  size: 18,
                  color: Color(0xFFF43F5E),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  IconData _sportIcon(String sport) {
    final s = sport.toLowerCase();
    if (s.contains('basketball')) return Icons.sports_basketball_rounded;
    if (s.contains('cricket')) return Icons.sports_cricket_rounded;
    if (s.contains('motor') || s.contains('f1')) return Icons.sports_motorsports_rounded;
    if (s.contains('tennis')) return Icons.sports_tennis_rounded;
    if (s.contains('mma') || s.contains('ufc') || s.contains('fight') || s.contains('box')) {
      return Icons.sports_mma_rounded;
    }
    if (s.contains('hockey')) return Icons.sports_hockey_rounded;
    return Icons.sports_soccer_rounded;
  }

  Widget _buildTeamCrest({
    required String teamName,
    required String shortCode,
    required String logoUrl,
    required int colorValue,
    double size = 40,
  }) {
    final initials = shortCode.isNotEmpty
        ? shortCode
        : teamName
            .trim()
            .split(RegExp(r'\s+'))
            .where((w) => w.isNotEmpty)
            .take(2)
            .map((w) => w[0].toUpperCase())
            .join();
    final bgColor = Color(colorValue);
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.28),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              bgColor.withValues(alpha: 0.34),
              const Color(0xFF141A29),
            ],
          ),
          border: Border.all(color: bgColor.withValues(alpha: 0.6)),
          borderRadius: BorderRadius.circular(size * 0.28),
        ),
        alignment: Alignment.center,
        child: logoUrl.isNotEmpty
            ? Image(
                image: ResizeImage(
                  NetworkImage(logoUrl),
                  width: 96,
                  height: 96,
                ),
                fit: BoxFit.contain,
                filterQuality: FilterQuality.low,
                errorBuilder: (_, _, _) => Text(
                  initials,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: (size * 0.31).clamp(10, 15),
                    fontWeight: FontWeight.w900,
                  ),
                ),
              )
            : Text(
                initials,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: (size * 0.31).clamp(10, 15),
                  fontWeight: FontWeight.w900,
                ),
              ),
      ),
    );
  }

  Widget _buildSportsHubView() {
    if (_activeMatchCenterFixture != null) {
      return _buildMatchCenterView(_activeMatchCenterFixture!);
    }

    final leagueEnabledFixtures =
        _sportsFixtures.where(_isLeagueEnabled).toList();
    final liveFixtures =
        leagueEnabledFixtures.where((f) => f.windowBucket == 'live').toList();
    final upcomingFixtures =
        leagueEnabledFixtures.where((f) => f.windowBucket != 'live').toList();
    final heroFix = _heroFocusedFixture ??
        (liveFixtures.isNotEmpty ? liveFixtures.first : leagueEnabledFixtures.first);

    const floxLeagueCards = [
      (
        sport: 'Football',
        league: 'Premier League',
        region: 'England • 2026–2027',
        color: 0xFFEF4444,
      ),
      (
        sport: 'Basketball',
        league: 'NBA Regular Season',
        region: 'United States • 2026–2027',
        color: 0xFF38BDF8,
      ),
      (
        sport: 'Cricket',
        league: "Women's Big Bash League",
        region: 'Australia • T20 League',
        color: 0xFF10B981,
      ),
      (
        sport: 'Motor racing',
        league: 'Formula 1 Grand Prix',
        region: 'FIA World Championship',
        color: 0xFFF43F5E,
      ),
      (
        sport: 'Tennis',
        league: 'ATP Tour Event',
        region: 'Global • ATP Masters',
        color: 0xFFFBBF24,
      ),
      (
        sport: 'Fights',
        league: 'UFC Fight Night',
        region: 'MMA / UFC • PPV & Fight Night',
        color: 0xFFEC4899,
      ),
      (
        sport: 'Ice hockey',
        league: 'NHL Night Slate',
        region: 'Hockey • North America',
        color: 0xFF60A5FA,
      ),
    ];

    final filteredUpcoming = upcomingFixtures.where((f) {
      if (_followingOnly && !_followedFixtureIds.contains(f.id)) return false;
      if (_selectedSport != 'All' &&
          f.sport.toLowerCase() != _selectedSport.toLowerCase()) {
        return false;
      }
      return true;
    }).toList();

    final filteredLive = liveFixtures.where((f) {
      if (_followingOnly && !_followedFixtureIds.contains(f.id)) return false;
      if (_selectedSport != 'All' &&
          f.sport.toLowerCase() != _selectedSport.toLowerCase()) {
        return false;
      }
      return true;
    }).toList();

    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          // 1. Dynamic Hero Banner
          Container(
            height: 204,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white12),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(heroFix.homeColorValue).withValues(alpha: 0.24),
                  const Color(0xFF0E1422),
                  const Color(0xFF090B10),
                ],
              ),
            ),
            child: Stack(
              children: [
                Positioned(
                  right: 26,
                  top: -10,
                  child: Icon(
                    _sportIcon(heroFix.sport),
                    size: 190,
                    color: Colors.white.withValues(alpha: 0.045),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: heroFix.isLive
                                  ? const Color(0xFFF43F5E)
                                  : kFloxTvAccent.withValues(alpha: 0.25),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Text(
                              heroFix.isLive
                                  ? 'LIVE SPOTLIGHT • ${heroFix.timeLabel}'
                                  : heroFix.timeLabel,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: FloxTypography.badgeSize,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.7,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            '${heroFix.league} • ${heroFix.competitionSubtitle}',
                            style: const TextStyle(
                              color: Color(0xFF38BDF8),
                              fontSize: FloxTypography.bodyTitleSize,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Spacer(),
                          FloxTvFocusable(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => _syncConfiguredProviders(force: true),
                            builder: (_, focused) => Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: focused
                                    ? kFloxTvFocusFill
                                    : const Color(0xFF131824),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: focused ? kFloxTvAccent : Colors.white12,
                                ),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.refresh_rounded,
                                    size: 15,
                                    color: kFloxTvAccent,
                                  ),
                                  SizedBox(width: 6),
                                  Text(
                                    'Refresh',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: FloxTypography.subtitleSize,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FloxTvFocusable(
                            borderRadius: BorderRadius.circular(10),
                            onTap: _openSportsAndLeaguesModal,
                            builder: (_, focused) => Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: focused
                                    ? kFloxTvFocusFill
                                    : const Color(0xFF131824),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: focused ? kFloxTvAccent : Colors.white12,
                                ),
                              ),
                              child: const Icon(
                                Icons.tune_rounded,
                                size: 16,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          _buildTeamCrest(
                            teamName: heroFix.homeTeam,
                            shortCode: heroFix.homeShort,
                            logoUrl: heroFix.homeLogoUrl,
                            colorValue: heroFix.homeColorValue,
                            size: 46,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _showScores && heroFix.hasScores
                                      ? '${heroFix.homeTeam}  ${heroFix.homeScore} — ${heroFix.awayScore}  ${heroFix.awayTeam}'
                                      : '${heroFix.homeTeam} vs ${heroFix.awayTeam}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: FloxTypography.heroTitleSize,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${heroFix.venue} • ${heroFix.statusNote.isNotEmpty ? heroFix.statusNote : heroFix.competitionSubtitle}',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.72),
                                    fontSize: FloxTypography.bodyTitleSize,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          _buildTeamCrest(
                            teamName: heroFix.awayTeam,
                            shortCode: heroFix.awayShort,
                            logoUrl: heroFix.awayLogoUrl,
                            colorValue: heroFix.awayColorValue,
                            size: 46,
                          ),
                          const SizedBox(width: 14),
                          FloxTvFocusable(
                            borderRadius: BorderRadius.circular(11),
                            onTap: () => unawaited(_openMatchCenter(heroFix)),
                            builder: (_, focused) => Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 11,
                              ),
                              decoration: BoxDecoration(
                                color: focused
                                    ? kFloxTvAccent
                                    : const Color(0xFFF43F5E),
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(
                                  color: focused
                                      ? Colors.white
                                      : Colors.transparent,
                                  width: 1.8,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.play_arrow_rounded,
                                    size: 18,
                                    color: focused ? Colors.black : Colors.white,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Open Match Center',
                                    style: TextStyle(
                                      color:
                                          focused ? Colors.black : Colors.white,
                                      fontSize: FloxTypography.bodyTitleSize,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 2. Live now Horizontal Carousel
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFFF43F5E),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Live now (${filteredLive.length})',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.sectionHeaderSize,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const Spacer(),
              if (_selectedSport != 'All')
                FloxTvFocusable(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _selectedSport = 'All'),
                  builder: (_, focused) => Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: focused ? kFloxTvFocusFill : const Color(0xFF131824),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: focused ? kFloxTvAccent : Colors.white24,
                      ),
                    ),
                    child: Text(
                      'Filter: $_selectedSport ✕',
                      style: const TextStyle(
                        color: kFloxTvAccent,
                        fontSize: FloxTypography.subtitleSize,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 204,
            child: ListView.separated(
              clipBehavior: Clip.none,
              padding: const EdgeInsets.symmetric(vertical: 4),
              scrollDirection: Axis.horizontal,
              itemCount: filteredLive.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (_, idx) {
                final fx = filteredLive[idx];
                final matches = _findAllMatchingChannelsForFixture(fx);
                return SizedBox(
                  width: 316,
                  child: FloxTvFocusable(
                    autofocus: idx == 0,
                    scaleOnFocus: 1.03,
                    borderRadius: BorderRadius.circular(14),
                    onFocusChange: (focused) {
                      if (focused && _heroFocusedFixture?.id != fx.id) {
                        setState(() => _heroFocusedFixture = fx);
                      }
                    },
                    onTap: () => unawaited(_openMatchCenter(fx)),
                    builder: (_, focused) => Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: focused
                            ? kFloxTvFocusFill
                            : const Color(0xFF111622),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: focused
                              ? kFloxTvAccent
                              : const Color(0xFFF43F5E).withValues(alpha: 0.4),
                          width: focused ? 2.0 : 1.0,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF43F5E)
                                      .withValues(alpha: 0.22),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  fx.timeLabel,
                                  style: const TextStyle(
                                    color: Color(0xFFFB7185),
                                    fontSize: FloxTypography.badgeSize,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  fx.league,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: kFloxTvAccent,
                                    fontSize: FloxTypography.subtitleSize,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              _buildTeamCrest(
                                teamName: fx.homeTeam,
                                shortCode: fx.homeShort,
                                logoUrl: fx.homeLogoUrl,
                                colorValue: fx.homeColorValue,
                                size: 36,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      fx.homeTeam,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: FloxTypography.bodyTitleSize,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      fx.awayTeam,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Colors.white
                                            .withValues(alpha: 0.72),
                                        fontSize: FloxTypography.subtitleSize,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (_showScores && fx.hasScores)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.35),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${fx.homeScore} : ${fx.awayScore}',
                                    style: const TextStyle(
                                      color: Color(0xFF34D399),
                                      fontSize: FloxTypography.bodyTitleSize,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              const SizedBox(width: 8),
                              _buildTeamCrest(
                                teamName: fx.awayTeam,
                                shortCode: fx.awayShort,
                                logoUrl: fx.awayLogoUrl,
                                colorValue: fx.awayColorValue,
                                size: 36,
                              ),
                            ],
                          ),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            decoration: BoxDecoration(
                              color: focused
                                  ? kFloxTvAccent
                                  : const Color(0xFF1A2234),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.live_tv_rounded,
                                  size: 14,
                                  color:
                                      focused ? Colors.black : kFloxTvAccent,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  matches.isNotEmpty
                                      ? 'Watch live (${matches.length} feeds)'
                                      : 'Watch live • AI Broadcast Advisor',
                                  style: TextStyle(
                                    color: focused
                                        ? Colors.black
                                        : Colors.white,
                                    fontSize: FloxTypography.subtitleSize,
                                    fontWeight: FontWeight.w800,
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
              },
            ),
          ),
          const SizedBox(height: 18),

          // 3. Categorized League Rows
          const Text(
            'Leagues & Competitions',
            style: TextStyle(
              color: Colors.white,
              fontSize: FloxTypography.sectionHeaderSize,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 118,
            child: ListView.separated(
              clipBehavior: Clip.none,
              scrollDirection: Axis.horizontal,
              itemCount: floxLeagueCards.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, idx) {
                final card = floxLeagueCards[idx];
                final active = _selectedSport.toLowerCase() ==
                    card.sport.toLowerCase();
                final accent = Color(card.color);
                return SizedBox(
                  width: 240,
                  child: FloxTvFocusable(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      setState(() {
                        _selectedSport = active ? 'All' : card.sport;
                      });
                    },
                    builder: (_, focused) => Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: focused
                            ? kFloxTvFocusFill
                            : const Color(0xFF111622),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: focused
                              ? kFloxTvAccent
                              : (active ? accent : Colors.white12),
                          width: focused || active ? 2.0 : 1.0,
                        ),
                      ),
                      child: Stack(
                        children: [
                          Positioned(
                            right: -12,
                            bottom: -14,
                            child: Icon(
                              _sportIcon(card.sport),
                              size: 92,
                              color: accent.withValues(alpha: 0.08),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(6),
                                      decoration: BoxDecoration(
                                        color: accent.withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Icon(
                                        _sportIcon(card.sport),
                                        size: 16,
                                        color: accent,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        card.sport,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: accent,
                                          fontSize: FloxTypography.badgeSize,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 0.7,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      card.league,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: FloxTypography.bodyTitleSize,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      card.region,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Colors.white
                                            .withValues(alpha: 0.58),
                                        fontSize: FloxTypography.badgeSize,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (filteredUpcoming.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(
              'Upcoming Fixtures (${filteredUpcoming.length})',
              style: const TextStyle(
                color: Colors.white,
                fontSize: FloxTypography.sectionHeaderSize,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 10),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 340,
                mainAxisExtent: 136,
                crossAxisSpacing: 14,
                mainAxisSpacing: 14,
              ),
              itemCount: filteredUpcoming.length,
              itemBuilder: (_, idx) => _buildFixtureCard(filteredUpcoming[idx]),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMatchCenterView(SportsFixtureEntry fx) {
    final liveMatches = _findAllMatchingChannelsForFixture(fx, liveOnly: true);
    final candidates = liveMatches.isNotEmpty
        ? liveMatches
        : _findAllMatchingChannelsForFixture(fx, liveOnly: false);
    final safeFeedIdx = candidates.isEmpty
        ? 0
        : _selectedMatchFeedIndex.clamp(0, candidates.length - 1);
    final activeChannel = candidates.isNotEmpty ? candidates[safeFeedIdx] : null;
    final performers = fx.topPerformers.isNotEmpty
        ? fx.topPerformers
        : [
            SportsPerformerRow(
              statLabel: 'Match Impact',
              leftPlayer: fx.homeTeam.split(' ').first,
              leftInitials: fx.homeShort.isNotEmpty ? fx.homeShort : 'H',
              leftStat: fx.homeScore ?? 'Live',
              rightPlayer: fx.awayTeam.split(' ').first,
              rightInitials: fx.awayShort.isNotEmpty ? fx.awayShort : 'A',
              rightStat: fx.awayScore ?? 'Live',
            ),
          ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Top Match Center Toolbar
        Row(
          children: [
            FloxTvFocusable(
              borderRadius: BorderRadius.circular(10),
              onTap: _closeMatchCenter,
              builder: (_, focused) => Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: focused ? kFloxTvFocusFill : const Color(0xFF131824),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: focused ? kFloxTvAccent : Colors.white12,
                  ),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.arrow_back_rounded,
                      size: 16,
                      color: kFloxTvAccent,
                    ),
                    SizedBox(width: 6),
                    Text(
                      'Sports Hub',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: FloxTypography.subtitleSize,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '${fx.league} • ${fx.homeTeam} vs ${fx.awayTeam}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.sectionHeaderSize,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            FloxTvFocusable(
              borderRadius: BorderRadius.circular(10),
              onTap: () async {
                for (final ch in candidates.take(6)) {
                  await _verifySingleChannelStream(fx, ch);
                }
              },
              builder: (_, focused) => Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: focused ? kFloxTvFocusFill : const Color(0xFF131824),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: focused
                        ? kFloxTvAccent
                        : const Color(0xFF34D399).withValues(alpha: 0.45),
                  ),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.verified_rounded,
                      size: 15,
                      color: Color(0xFF34D399),
                    ),
                    SizedBox(width: 6),
                    Text(
                      'AI Verify Feeds',
                      style: TextStyle(
                        color: Color(0xFF34D399),
                        fontSize: FloxTypography.subtitleSize,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // 2-Column Split Match Center
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Left Column (Live Preview + Matched IPTV Feeds or AI Broadcast Advisor)
              Expanded(
                flex: 42,
                child: Column(
                  children: [
                    FloxTvFocusable(
                      autofocus: true,
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        if (activeChannel != null) {
                          _openFullscreenForFixtureFeed(
                            fx,
                            activeChannel,
                            candidates,
                          );
                        }
                      },
                      builder: (_, focused) => Container(
                        height: 214,
                        width: double.infinity,
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: const Color(0xFF0A0D14),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: focused ? kFloxTvAccent : Colors.white12,
                            width: focused ? 2.0 : 1.0,
                          ),
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (_previewVideoReady &&
                                activeChannel != null &&
                                _activePreviewChannelId == activeChannel.id &&
                                _previewWebHlsHandle != null)
                              flox_io.buildWebHlsVideoWidget(
                                _previewWebHlsHandle!,
                                fit: BoxFit.cover,
                              )
                            else if (_previewVideoReady &&
                                FloxMediaEngine.instance.videoController != null &&
                                activeChannel != null &&
                                _activePreviewChannelId == activeChannel.id)
                              Video(
                                controller:
                                    FloxMediaEngine.instance.videoController!,
                                fit: BoxFit.cover,
                                controls: NoVideoControls,
                                fill: const Color(0xFF0A0D14),
                              )
                            else
                              Container(
                                color: const Color(0xFF0D1320),
                                alignment: Alignment.center,
                                padding: const EdgeInsets.all(18),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      activeChannel != null
                                          ? Icons.live_tv_rounded
                                          : Icons.auto_awesome_rounded,
                                      size: 32,
                                      color: kFloxTvAccent,
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      activeChannel != null
                                          ? 'Opening ${activeChannel.name}...'
                                          : 'No local playlist stream matched',
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: FloxTypography.bodyTitleSize,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            Positioned(
                              left: 12,
                              top: 10,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xCCF43F5E),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  activeChannel != null
                                      ? 'LIVE PREVIEW • ${activeChannel.sourceName}'
                                      : 'BROADCAST ADVISOR',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: FloxTypography.badgeSize,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF111622),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.white12),
                        ),
                        child: candidates.isEmpty
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Row(
                                    children: [
                                      Icon(
                                        Icons.auto_awesome_rounded,
                                        size: 18,
                                        color: kFloxTvAccent,
                                      ),
                                      SizedBox(width: 8),
                                      Text(
                                        'AI Broadcast Advisor',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize:
                                              FloxTypography.bodyTitleSize,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '0 matching live channels found in your current IPTV playlists for ${fx.homeTeam} vs ${fx.awayTeam}.',
                                    style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.75),
                                      fontSize: FloxTypography.subtitleSize,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    'Official broadcasters airing this event:',
                                    style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.55),
                                      fontSize: FloxTypography.badgeSize,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      for (final b in fx.officialBroadcasters)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 9,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: kFloxTvFocusFill,
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: Border.all(
                                              color: kFloxTvAccent
                                                  .withValues(alpha: 0.45),
                                            ),
                                          ),
                                          child: Text(
                                            b,
                                            style: const TextStyle(
                                              color: kFloxTvAccent,
                                              fontSize:
                                                  FloxTypography.badgeSize,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  FloxTvFocusable(
                                    borderRadius: BorderRadius.circular(9),
                                    onTap: () {
                                      final query =
                                          fx.officialBroadcasters.isNotEmpty
                                              ? fx.officialBroadcasters.first
                                              : fx.league;
                                      _closeMatchCenter();
                                      setState(() {
                                        _activeTab = _IptvScreenTab.liveTv;
                                        _filterMode = _ChannelFilterMode.all;
                                        _selectedCategory = 'All';
                                        _selectedCountry = 'All';
                                        _isSearchOpen = true;
                                        _searchQuery = query;
                                        _searchCtrl.text = query;
                                        _selectedChannelIndex = 0;
                                      });
                                      final vis = _visibleChannels;
                                      _syncSelectedChannelFocus(
                                        0,
                                        vis.isNotEmpty ? vis.first : null,
                                      );
                                      if (vis.isNotEmpty) {
                                        _scheduleChannelPreview(vis.first);
                                      }
                                    },
                                    builder: (_, focused) => Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: focused
                                            ? kFloxTvAccent
                                            : const Color(0xFF1A2234),
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                      child: Text(
                                        'Search "${fx.officialBroadcasters.first}" in Guide',
                                        style: TextStyle(
                                          color: focused
                                              ? Colors.black
                                              : Colors.white,
                                          fontSize: FloxTypography.subtitleSize,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      4,
                                      2,
                                      4,
                                      8,
                                    ),
                                    child: Text(
                                      'Matched IPTV Channels (${candidates.length})',
                                      style: const TextStyle(
                                        color: kFloxTvAccent,
                                        fontSize: FloxTypography.subtitleSize,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: ListView.separated(
                                      itemCount: candidates.length,
                                      separatorBuilder: (_, _) =>
                                          const SizedBox(height: 6),
                                      itemBuilder: (_, idx) {
                                        final ch = candidates[idx];
                                        final selected = idx == safeFeedIdx;
                                        final ver = _aiVerifications[ch.id];
                                        final (pct, _) =
                                            _aiScoreChannel(fx, ch);
                                        return FloxTvFocusable(
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          onFocusChange: (f) {
                                            if (f &&
                                                _selectedMatchFeedIndex != idx) {
                                              setState(() =>
                                                  _selectedMatchFeedIndex =
                                                      idx);
                                              unawaited(
                                                  _startMatchCenterFeedPreview(
                                                      ch));
                                            }
                                          },
                                          onTap: () {
                                            if (selected) {
                                              _openFullscreenForFixtureFeed(
                                                fx,
                                                ch,
                                                candidates,
                                              );
                                            } else {
                                              setState(() =>
                                                  _selectedMatchFeedIndex =
                                                      idx);
                                              unawaited(
                                                  _startMatchCenterFeedPreview(
                                                      ch));
                                            }
                                          },
                                          builder: (_, focused) => Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 8,
                                            ),
                                            decoration: BoxDecoration(
                                              color: focused
                                                  ? kFloxTvFocusFill
                                                  : (selected
                                                      ? kFloxTvAccent
                                                          .withValues(alpha: 0.14)
                                                      : const Color(
                                                          0xFF0E131D)),
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              border: Border.all(
                                                color: focused
                                                    ? kFloxTvAccent
                                                    : (selected
                                                        ? const Color(
                                                            0xFFF43F5E)
                                                        : Colors.white12),
                                                width: focused ? 1.8 : 1.0,
                                              ),
                                            ),
                                            child: Row(
                                              children: [
                                                ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(7),
                                                  child: Container(
                                                    width: 32,
                                                    height: 32,
                                                    color: Colors.black45,
                                                    child: ch.backdropUrl
                                                            .isNotEmpty
                                                        ? Image(
                                                            image: ResizeImage(
                                                              NetworkImage(
                                                                ch.backdropUrl,
                                                              ),
                                                              width: 96,
                                                              height: 96,
                                                            ),
                                                            fit: BoxFit.contain,
                                                            filterQuality:
                                                                FilterQuality.low,
                                                            errorBuilder:
                                                                (_, _, _) =>
                                                                    const Icon(
                                                              Icons
                                                                  .live_tv_rounded,
                                                              size: 16,
                                                              color:
                                                                  Colors.white54,
                                                            ),
                                                          )
                                                        : const Icon(
                                                            Icons
                                                                .live_tv_rounded,
                                                            size: 16,
                                                            color:
                                                                Colors.white54,
                                                          ),
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        ch.name,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: const TextStyle(
                                                          color: Colors.white,
                                                          fontSize: FloxTypography
                                                              .subtitleSize,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                        ),
                                                      ),
                                                      Text(
                                                        '${ch.sourceName} • ${ch.currentProgram}',
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          color: Colors.white
                                                              .withValues(
                                                                  alpha: 0.55),
                                                          fontSize:
                                                              FloxTypography
                                                                  .badgeSize,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 6,
                                                    vertical: 3,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: (ver?.isVerifiedLive ==
                                                                true
                                                            ? const Color(
                                                                0xFF34D399)
                                                            : kFloxTvAccent)
                                                        .withValues(alpha: 0.16),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            6),
                                                  ),
                                                  child: Text(
                                                    ver?.isVerifiedLive == true
                                                        ? 'LIVE ${ver!.latencyMs}ms'
                                                        : 'AI $pct%',
                                                    style: TextStyle(
                                                      color: ver
                                                                  ?.isVerifiedLive ==
                                                              true
                                                          ? const Color(
                                                              0xFF34D399)
                                                          : kFloxTvAccent,
                                                      fontSize: FloxTypography
                                                          .badgeSize,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),

              // Right Column (Match Header + Period Breakdown + Top Performers)
              Expanded(
                flex: 58,
                child: ListView(
                  children: [
                    // 1. Match Header Card
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111622),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: fx.isLive
                                      ? const Color(0xFFF43F5E)
                                      : Colors.white12,
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: Text(
                                  fx.timeLabel,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: FloxTypography.badgeSize,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                              Text(
                                fx.venue,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.65),
                                  fontSize: FloxTypography.subtitleSize,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  children: [
                                    _buildTeamCrest(
                                      teamName: fx.homeTeam,
                                      shortCode: fx.homeShort,
                                      logoUrl: fx.homeLogoUrl,
                                      colorValue: fx.homeColorValue,
                                      size: 52,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      fx.homeTeam,
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: FloxTypography.bodyTitleSize,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      fx.homeRecord,
                                      style: TextStyle(
                                        color: Colors.white
                                            .withValues(alpha: 0.52),
                                        fontSize: FloxTypography.badgeSize,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 14),
                                child: Text(
                                  _showScores && fx.hasScores
                                      ? '${fx.homeScore} — ${fx.awayScore}'
                                      : 'VS',
                                  style: const TextStyle(
                                    color: Color(0xFF34D399),
                                    fontSize: FloxTypography.heroTitleSize,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  children: [
                                    _buildTeamCrest(
                                      teamName: fx.awayTeam,
                                      shortCode: fx.awayShort,
                                      logoUrl: fx.awayLogoUrl,
                                      colorValue: fx.awayColorValue,
                                      size: 52,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      fx.awayTeam,
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: FloxTypography.bodyTitleSize,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      fx.awayRecord,
                                      style: TextStyle(
                                        color: Colors.white
                                            .withValues(alpha: 0.52),
                                        fontSize: FloxTypography.badgeSize,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 2. Period / Quarter / Innings Breakdown Table
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111622),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Period / Quarter Breakdown',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.bodyTitleSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              const Expanded(
                                flex: 3,
                                child: Text(
                                  'TEAM',
                                  style: TextStyle(
                                    color: Colors.white54,
                                    fontSize: FloxTypography.badgeSize,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              for (final h in fx.periodHeaders)
                                Expanded(
                                  child: Text(
                                    h,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: kFloxTvAccent,
                                      fontSize: FloxTypography.badgeSize,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const Divider(color: Colors.white12, height: 14),
                          _periodTableRow(
                            team: fx.homeTeam,
                            shortCode: fx.homeShort,
                            colorValue: fx.homeColorValue,
                            record: fx.homeRecord,
                            cells: fx.homePeriods,
                            expectedCols: fx.periodHeaders.length,
                          ),
                          const SizedBox(height: 8),
                          _periodTableRow(
                            team: fx.awayTeam,
                            shortCode: fx.awayShort,
                            colorValue: fx.awayColorValue,
                            record: fx.awayRecord,
                            cells: fx.awayPeriods,
                            expectedCols: fx.periodHeaders.length,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 3. Top Performers Comparison Card
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111622),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Top Performers',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.bodyTitleSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 10),
                          for (final perf in performers) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0A0D14),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.white10),
                              ),
                              child: Row(
                                children: [
                                  _buildTeamCrest(
                                    teamName: perf.leftPlayer,
                                    shortCode: perf.leftInitials,
                                    logoUrl: '',
                                    colorValue: fx.homeColorValue,
                                    size: 30,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          perf.leftPlayer,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize:
                                                FloxTypography.subtitleSize,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        Text(
                                          perf.leftStat,
                                          style: const TextStyle(
                                            color: Color(0xFF34D399),
                                            fontSize: FloxTypography.badgeSize,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8),
                                    child: Text(
                                      perf.statLabel,
                                      style: TextStyle(
                                        color: Colors.white
                                            .withValues(alpha: 0.55),
                                        fontSize: FloxTypography.badgeSize,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          perf.rightPlayer,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize:
                                                FloxTypography.subtitleSize,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        Text(
                                          perf.rightStat,
                                          style: const TextStyle(
                                            color: Color(0xFF34D399),
                                            fontSize: FloxTypography.badgeSize,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  _buildTeamCrest(
                                    teamName: perf.rightPlayer,
                                    shortCode: perf.rightInitials,
                                    logoUrl: '',
                                    colorValue: fx.awayColorValue,
                                    size: 30,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _periodTableRow({
    required String team,
    required String shortCode,
    required int colorValue,
    required String record,
    required List<String> cells,
    required int expectedCols,
  }) {
    return Row(
      children: [
        Expanded(
          flex: 3,
          child: Row(
            children: [
              _buildTeamCrest(
                teamName: team,
                shortCode: shortCode,
                logoUrl: '',
                colorValue: colorValue,
                size: 26,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      team,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: FloxTypography.subtitleSize,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      record,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.45),
                        fontSize: FloxTypography.badgeSize,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        for (int i = 0; i < expectedCols; i++)
          Expanded(
            child: Text(
              i < cells.length ? cells[i] : '-',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: i == expectedCols - 1
                    ? const Color(0xFF34D399)
                    : Colors.white.withValues(alpha: 0.85),
                fontSize: FloxTypography.subtitleSize,
                fontWeight:
                    i == expectedCols - 1 ? FontWeight.w900 : FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildCategoryPanel() {
    final allowed = _profileAllowedChannels;
    final dynamicGroups = <String>[
      'Sports',
      for (final g in _availableCategories)
        if (g != 'All' && g.trim().toLowerCase() != 'sports') g,
    ];
    final categories = <String>['All Channels', 'Favorites', ...dynamicGroups];

    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: Container(
        width: 288,
        decoration: BoxDecoration(
          color: const Color(0xF50E131F),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: kFloxTvAccent.withValues(alpha: 0.55),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.7),
              blurRadius: 28,
              offset: const Offset(8, 0),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
              child: Row(
                children: [
                  const Icon(
                    Icons.category_rounded,
                    color: kFloxTvAccent,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'All Categories / Groups',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: FloxTypography.bodyTitleSize,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close Categories',
                    onPressed: () => _closeCategoryDrawer(),
                    icon: const Icon(
                      Icons.chevron_left_rounded,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(color: Colors.white12, height: 1),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.all(10),
                itemCount: categories.length,
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (context, idx) {
                  final cat = categories[idx];
                  final int count;
                  final bool isSelected;
                  if (cat == 'All Channels') {
                    count = allowed.length;
                    isSelected = _filterMode == _ChannelFilterMode.all;
                  } else if (cat == 'Favorites') {
                    count = allowed
                        .where((c) => _favouriteIds.contains(c.id))
                        .length;
                    isSelected = _filterMode == _ChannelFilterMode.favourites;
                  } else {
                    count = cat.toLowerCase() == 'sports'
                        ? allowed
                            .where(FloxIptvSportsFilter.matchesSportsChannel)
                            .length
                        : allowed.where((c) => _matchesCategory(c, cat)).length;
                    isSelected = _filterMode == _ChannelFilterMode.category &&
                        _selectedCategory.toLowerCase() == cat.toLowerCase();
                  }

                  return FloxTvFocusable(
                    focusNode: idx == 0 ? _categoryDrawerFirstNode : null,
                    autofocus: idx == 0,
                    scaleOnFocus: 1.02,
                    borderRadius: BorderRadius.circular(10),
                    onKeyEvent: (node, event) {
                      if (event is! KeyDownEvent) return KeyEventResult.ignored;
                      if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                        _closeCategoryDrawer(returnToChannelList: true);
                        return KeyEventResult.handled;
                      }
                      if (event.logicalKey == LogicalKeyboardKey.arrowLeft ||
                          isTvBackKey(event.logicalKey) ||
                          isTvMenuKey(event.logicalKey)) {
                        _closeCategoryDrawer();
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    onTap: () => _selectCategory(cat),
                    builder: (_, focused) => AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: focused
                            ? kFloxTvAccent.withValues(alpha: 0.28)
                            : (isSelected
                                ? kFloxTvAccent.withValues(alpha: 0.16)
                                : const Color(0xFF161C2B)),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: focused
                              ? Colors.white
                              : (isSelected
                                  ? const Color(0xFFF43F5E)
                                  : Colors.white10),
                          width: focused ? 2.5 : 1.0,
                        ),
                        boxShadow: focused
                            ? [
                                BoxShadow(
                                  color: kFloxTvAccent.withValues(alpha: 0.65),
                                  blurRadius: 14,
                                  spreadRadius: 1,
                                ),
                              ]
                            : null,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              cat,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: focused
                                    ? Colors.white
                                    : (isSelected
                                        ? kFloxTvAccent
                                        : Colors.white),
                                fontSize: FloxTypography.bodyTitleSize,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '$count',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.72),
                                fontSize: FloxTypography.subtitleSize,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = _visibleChannels;
    final safeIndex =
        list.isEmpty ? 0 : _selectedChannelIndex.clamp(0, list.length - 1);
    final activeChannel = list.isNotEmpty ? list[safeIndex] : null;
    final liveCount = _liveChannelsCount;
    final progress = FloxIptvIngestionStore.progressNotifier.value;
    final counts = FloxIptvIngestionStore.countsNotifier.value;
    final hasPlaylist = FloxIptvIngestionService.hasConfiguredPlaylist();
    final hydratedLive = counts.liveCount > 0
        ? counts.liveCount
        : (FloxIptvIngestionStore.effectiveLiveCount > 0
            ? FloxIptvIngestionStore.effectiveLiveCount
            : liveCount);
    final hydratedVod = counts.vodCount > 0
        ? counts.vodCount
        : (FloxIptvIngestionStore.effectiveVodCount > 0
            ? FloxIptvIngestionStore.effectiveVodCount
            : (hasPlaylist ? 0 : 1));
    final hydratedSeries = counts.seriesCount > 0
        ? counts.seriesCount
        : (FloxIptvIngestionStore.effectiveSeriesCount > 0
            ? FloxIptvIngestionStore.effectiveSeriesCount
            : (hasPlaylist ? 0 : 1));
    final hydratedPrograms = counts.programCount > 0
        ? counts.programCount
        : (FloxIptvIngestionStore.effectiveProgramCount > 0
            ? FloxIptvIngestionStore.effectiveProgramCount
            : hydratedLive * 2);
    final isSyncActive = progress.isUpdating || _isLoadingPlaylist;

    const baseQuickGroups = ['Sports', 'Events', 'News', 'Kids', 'Drama'];
    final seenQuick = <String>{
      'all',
      'favorites',
      'favourites',
      'live tv',
      for (final q in baseQuickGroups) q.toLowerCase(),
    };
    final dynamicExtraGroups = <String>[
      for (final g in _availableCategories)
        if (g != 'All' && seenQuick.add(g.trim().toLowerCase())) g,
    ].take(8).toList();
    final level1Groups = <String>[...baseQuickGroups, ...dynamicExtraGroups];

    return Focus(
      canRequestFocus: false,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            _activeTab == _IptvScreenTab.liveTv &&
            isTvMenuKey(event.logicalKey)) {
          if (_isCategoryDrawerOpen) {
            _closeCategoryDrawer();
          } else {
            _openCategoryDrawer();
          }
          return KeyEventResult.handled;
        }
        if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
          if (_handleIptvInnerBack()) {
            return KeyEventResult.handled;
          }
          if (widget.onBackToChannels == null &&
              Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF090B10),
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              28,
              _activeTab == _IptvScreenTab.sportsHub ? 62 : 58,
              28,
              16,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_activeTab == _IptvScreenTab.liveTv)
                  FocusTraversalGroup(
                    policy: OrderedTraversalPolicy(),
                    child: Row(
                      children: [
                        const Text(
                          'IPTV Guide',
                          style: TextStyle(
                            fontSize: FloxTypography.screenTitleSize,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF131824),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: Text(
                            'Live TV $hydratedLive • Movies $hydratedVod • Series $hydratedSeries • Programs $hydratedPrograms',
                            style: const TextStyle(
                              color: Color(0xFF38BDF8),
                              fontSize: FloxTypography.subtitleSize,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (isSyncActive) ...[
                          const SizedBox(width: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF131824),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: kFloxTvAccent.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.0,
                                    color: kFloxTvAccent,
                                  ),
                                ),
                                const SizedBox(width: 7),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 190),
                                  child: Text(
                                    progress.isUpdating
                                        ? '${progress.phaseLabel}${progress.etaLabel.isNotEmpty ? ' • ${progress.etaLabel}' : ''}'
                                        : (_syncSummaryText.isNotEmpty
                                            ? _syncSummaryText
                                            : 'Syncing...'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: kFloxTvAccent,
                                      fontSize: FloxTypography.badgeSize,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const Spacer(),
                        FloxTvFocusable(
                          scaleOnFocus: 1.02,
                          borderRadius: BorderRadius.circular(12),
                          onTap: _toggleAiLiveCaptions,
                          builder: (context, focused) {
                            final on =
                                FloxExtendedSettingsStore.aiLiveCaptionsBeta;
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 6.5,
                              ),
                              decoration: BoxDecoration(
                                color: focused
                                    ? kFloxTvAccent.withValues(alpha: 0.3)
                                    : (on
                                        ? kFloxTvAccent.withValues(alpha: 0.2)
                                        : const Color(0xFF131824)),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: focused
                                      ? Colors.white
                                      : (on ? kFloxTvAccent : Colors.white12),
                                  width: focused ? 2.5 : 1.0,
                                ),
                                boxShadow: focused
                                    ? [
                                        BoxShadow(
                                          color: kFloxTvAccent.withValues(
                                              alpha: 0.6),
                                          blurRadius: 12,
                                        ),
                                      ]
                                    : null,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.closed_caption_rounded,
                                    size: 14,
                                    color: focused || on
                                        ? kFloxTvAccent
                                        : Colors.white70,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    on
                                        ? 'AI Captions: ON'
                                        : 'AI Captions (Beta)',
                                    style: TextStyle(
                                      color: on ? kFloxTvAccent : Colors.white,
                                      fontSize: FloxTypography.subtitleSize,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                        const SizedBox(width: 8),
                        FloxTvFocusable(
                          focusNode: _searchToggleFocus,
                          scaleOnFocus: 1.02,
                          borderRadius: BorderRadius.circular(12),
                          onTap: _toggleSearchBar,
                          builder: (context, focused) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 6.5,
                            ),
                            decoration: BoxDecoration(
                              color: focused
                                  ? kFloxTvAccent.withValues(alpha: 0.3)
                                  : (_isSearchOpen
                                      ? kFloxTvAccent.withValues(alpha: 0.2)
                                      : const Color(0xFF131824)),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: focused
                                    ? Colors.white
                                    : (_isSearchOpen
                                        ? kFloxTvAccent
                                        : Colors.white12),
                                width: focused ? 2.5 : 1.0,
                              ),
                              boxShadow: focused
                                  ? [
                                      BoxShadow(
                                        color: kFloxTvAccent.withValues(
                                            alpha: 0.6),
                                        blurRadius: 12,
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _isSearchOpen
                                      ? Icons.close_rounded
                                      : Icons.search_rounded,
                                  size: 14,
                                  color: focused || _isSearchOpen
                                      ? kFloxTvAccent
                                      : Colors.white70,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  _searchQuery.trim().isNotEmpty
                                      ? 'Filter: ${_searchQuery.trim()}'
                                      : 'Search',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: FloxTypography.subtitleSize,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FloxTvFocusable(
                          focusNode: _liveTvTabNode,
                          scaleOnFocus: 1.02,
                          borderRadius: BorderRadius.circular(12),
                          onKeyEvent: (_, event) {
                            if (event is KeyDownEvent &&
                                event.logicalKey ==
                                    LogicalKeyboardKey.arrowDown &&
                                _filtersCategoryFirstFocus.canRequestFocus) {
                              _filtersCategoryFirstFocus.requestFocus();
                              return KeyEventResult.handled;
                            }
                            return KeyEventResult.ignored;
                          },
                          onTap: () => _isCategoryDrawerOpen
                              ? _closeCategoryDrawer()
                              : _openCategoryDrawer(),
                          builder: (context, focused) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 6.5,
                            ),
                            decoration: BoxDecoration(
                              color: focused
                                  ? kFloxTvAccent.withValues(alpha: 0.3)
                                  : (_isCategoryDrawerOpen
                                      ? kFloxTvAccent.withValues(alpha: 0.2)
                                      : const Color(0xFF131824)),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: focused
                                    ? Colors.white
                                    : (_isCategoryDrawerOpen
                                        ? kFloxTvAccent
                                        : Colors.white12),
                                width: focused ? 2.5 : 1.0,
                              ),
                              boxShadow: focused
                                  ? [
                                      BoxShadow(
                                        color: kFloxTvAccent.withValues(
                                            alpha: 0.6),
                                        blurRadius: 12,
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.folder_open_rounded,
                                  size: 15,
                                  color: focused || _isCategoryDrawerOpen
                                      ? kFloxTvAccent
                                      : Colors.white70,
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  'Category: ${_filterMode == _ChannelFilterMode.favourites ? 'Favorites' : (_filterMode == _ChannelFilterMode.category && _selectedCategory != 'All' ? _selectedCategory : 'All')} ▾',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: FloxTypography.subtitleSize,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                SizedBox(height: _activeTab == _IptvScreenTab.liveTv ? 12 : 4),
                Expanded(
                  child: _activeTab == _IptvScreenTab.sportsHub
                      ? _buildSportsHubView()
                      : Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(
                                  width: 365,
                                  child: Column(
                                    children: [
                                      FocusTraversalGroup(
                                        policy: OrderedTraversalPolicy(),
                                        child: Container(
                                          padding: const EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF111622),
                                            borderRadius:
                                                BorderRadius.circular(14),
                                            border:
                                                Border.all(color: Colors.white12),
                                          ),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (_isSearchOpen) ...[
                                                FloxTvDialogTextField(
                                                  controller: _searchCtrl,
                                                  focusNode: _searchFieldFocus,
                                                  prevFocusNode:
                                                      _searchToggleFocus,
                                                  nextFocusNode:
                                                      _firstChannelNode,
                                                  labelText:
                                                      'Search channels or EPG',
                                                  hintText:
                                                      'Type channel, sport, or number...',
                                                  prefixIcon:
                                                      Icons.search_rounded,
                                                ),
                                                const SizedBox(height: 6),
                                              ],
                                              FocusTraversalGroup(
                                                policy: OrderedTraversalPolicy(),
                                                child: SizedBox(
                                                  height: 36,
                                                  child: ListView(
                                                  scrollDirection: Axis.horizontal,
                                                  children: [
                                                    _FilterChipPill(
                                                      focusNode:
                                                          _filtersCategoryFirstFocus,
                                                      blockLeft: true,
                                                      label:
                                                          'All (${_profileAllowedChannels.length})',
                                                      active: _filterMode ==
                                                          _ChannelFilterMode.all,
                                                      onTap: () => _selectCategory(
                                                        'All Channels',
                                                        focusChannelList: false,
                                                      ),
                                                      onPressUp: () {
                                                        if (_liveTvTabNode
                                                            .canRequestFocus) {
                                                          _liveTvTabNode
                                                              .requestFocus();
                                                        }
                                                      },
                                                      onPressDown: () {
                                                        if (_filtersCountryFirstFocus
                                                            .canRequestFocus) {
                                                          _filtersCountryFirstFocus
                                                              .requestFocus();
                                                        }
                                                      },
                                                    ),
                                                    const SizedBox(width: 6),
                                                    _FilterChipPill(
                                                      label: 'Live TV ($liveCount)',
                                                      active: _filterMode ==
                                                          _ChannelFilterMode.live,
                                                      onTap: () {
                                                        setState(() {
                                                          _filterMode =
                                                              _ChannelFilterMode
                                                                  .live;
                                                          _selectedChannelIndex =
                                                              0;
                                                          _memoVisibleChannels =
                                                              null;
                                                        });
                                                        final vis =
                                                            _visibleChannels;
                                                        _syncSelectedChannelFocus(
                                                          0,
                                                          vis.isNotEmpty
                                                              ? vis.first
                                                              : null,
                                                        );
                                                        if (vis.isNotEmpty) {
                                                          _scheduleChannelPreview(
                                                              vis.first);
                                                        }
                                                      },
                                                      onPressUp: () {
                                                        if (_liveTvTabNode
                                                            .canRequestFocus) {
                                                          _liveTvTabNode
                                                              .requestFocus();
                                                        }
                                                      },
                                                      onPressDown: () {
                                                        if (_filtersCountryFirstFocus
                                                            .canRequestFocus) {
                                                          _filtersCountryFirstFocus
                                                              .requestFocus();
                                                        }
                                                      },
                                                    ),
                                                    const SizedBox(width: 6),
                                                    _FilterChipPill(
                                                      label: 'Favorites',
                                                      active: _filterMode ==
                                                          _ChannelFilterMode
                                                              .favourites,
                                                      onTap: () =>
                                                          _selectCategory(
                                                        'Favorites',
                                                        focusChannelList: false,
                                                      ),
                                                      onPressUp: () {
                                                        if (_liveTvTabNode
                                                            .canRequestFocus) {
                                                          _liveTvTabNode
                                                              .requestFocus();
                                                        }
                                                      },
                                                      onPressDown: () {
                                                        if (_filtersCountryFirstFocus
                                                            .canRequestFocus) {
                                                          _filtersCountryFirstFocus
                                                              .requestFocus();
                                                        }
                                                      },
                                                    ),
                                                    for (int gi = 0;
                                                        gi < level1Groups.length;
                                                        gi++) ...[
                                                      const SizedBox(width: 6),
                                                      _FilterChipPill(
                                                        focusNode: gi == 0
                                                            ? _filtersSportsChipFocus
                                                            : null,
                                                        label: level1Groups[gi],
                                                        active: _filterMode ==
                                                                _ChannelFilterMode
                                                                    .category &&
                                                            _selectedCategory
                                                                    .toLowerCase() ==
                                                                level1Groups[gi]
                                                                    .toLowerCase(),
                                                        onTap: () =>
                                                            _selectCategory(
                                                          level1Groups[gi],
                                                          focusChannelList: false,
                                                        ),
                                                        onPressUp: () {
                                                          if (_liveTvTabNode
                                                              .canRequestFocus) {
                                                            _liveTvTabNode
                                                                .requestFocus();
                                                          }
                                                        },
                                                        onPressDown: () {
                                                          if (_filtersCountryFirstFocus
                                                              .canRequestFocus) {
                                                            _filtersCountryFirstFocus
                                                                .requestFocus();
                                                          }
                                                        },
                                                        onPressRightAtEdge:
                                                            gi == level1Groups.length - 1
                                                                ? () {
                                                                    if (_previewWindowFocus
                                                                        .canRequestFocus) {
                                                                      _previewWindowFocus
                                                                          .requestFocus();
                                                                    }
                                                                  }
                                                                : null,
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              ),
                                              ),
                                              const SizedBox(height: 6),
                                              if (_isSportsFilterActive) ...[
                                                FocusTraversalGroup(
                                                  key: const ValueKey(
                                                      'sports_regions'),
                                                  policy:
                                                      OrderedTraversalPolicy(),
                                                  child: SizedBox(
                                                    height: 32,
                                                    child: ListView(
                                                    scrollDirection:
                                                        Axis.horizontal,
                                                    children: [
                                                      for (int ci = 0;
                                                          ci <
                                                              FloxIptvSportsFilter
                                                                  .regionOptions
                                                                  .length;
                                                          ci++) ...[
                                                        if (ci > 0)
                                                          const SizedBox(
                                                              width: 6),
                                                        _FilterChipPill(
                                                          focusNode: ci == 0
                                                              ? _filtersCountryFirstFocus
                                                              : null,
                                                          blockLeft: ci == 0,
                                                          label: FloxIptvSportsFilter
                                                                  .regionOptions[
                                                              ci],
                                                          active:
                                                              _selectedSportsRegion ==
                                                                  FloxIptvSportsFilter
                                                                          .regionOptions[
                                                                      ci],
                                                          onTap: () {
                                                            setState(() {
                                                              _selectedSportsRegion =
                                                                  FloxIptvSportsFilter
                                                                          .regionOptions[
                                                                      ci];
                                                              _selectedChannelIndex =
                                                                  0;
                                                              _memoVisibleChannels =
                                                                  null;
                                                            });
                                                            final vis =
                                                                _visibleChannels;
                                                            _syncSelectedChannelFocus(
                                                              0,
                                                              vis.isNotEmpty
                                                                  ? vis.first
                                                                  : null,
                                                            );
                                                          },
                                                          onPressUp: () {
                                                            if (_filtersSportsChipFocus
                                                                .canRequestFocus) {
                                                              _filtersSportsChipFocus
                                                                  .requestFocus();
                                                            } else if (_filtersCategoryFirstFocus
                                                                .canRequestFocus) {
                                                              _filtersCategoryFirstFocus
                                                                  .requestFocus();
                                                            }
                                                          },
                                                          onPressDown: () {
                                                            if (_filtersSportFirstFocus
                                                                .canRequestFocus) {
                                                              _filtersSportFirstFocus
                                                                  .requestFocus();
                                                            }
                                                          },
                                                          onPressRightAtEdge: ci ==
                                                                  FloxIptvSportsFilter
                                                                          .regionOptions
                                                                          .length -
                                                                      1
                                                              ? () {
                                                                  if (_previewWindowFocus
                                                                      .canRequestFocus) {
                                                                    _previewWindowFocus
                                                                        .requestFocus();
                                                                  }
                                                                }
                                                              : null,
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                ),
                                                ),
                                                const SizedBox(height: 6),
                                                FocusTraversalGroup(
                                                  key: const ValueKey(
                                                      'sports_leagues'),
                                                  policy:
                                                      OrderedTraversalPolicy(),
                                                  child: SizedBox(
                                                    height: 32,
                                                    child: ListView(
                                                    scrollDirection:
                                                        Axis.horizontal,
                                                    children: [
                                                      for (int si = 0;
                                                          si <
                                                              FloxIptvSportsFilter
                                                                  .sportOptions
                                                                  .length;
                                                          si++) ...[
                                                        if (si > 0)
                                                          const SizedBox(
                                                              width: 6),
                                                        _FilterChipPill(
                                                          focusNode: si == 0
                                                              ? _filtersSportFirstFocus
                                                              : null,
                                                          blockLeft: si == 0,
                                                          label:
                                                              FloxIptvSportsFilter
                                                                      .sportOptions[
                                                                  si],
                                                          active:
                                                              _selectedSportLeague ==
                                                                  FloxIptvSportsFilter
                                                                          .sportOptions[
                                                                      si],
                                                          onTap: () {
                                                            setState(() {
                                                              _selectedSportLeague =
                                                                  FloxIptvSportsFilter
                                                                          .sportOptions[
                                                                      si];
                                                              _selectedChannelIndex =
                                                                  0;
                                                              _memoVisibleChannels =
                                                                  null;
                                                            });
                                                            final vis =
                                                                _visibleChannels;
                                                            _syncSelectedChannelFocus(
                                                              0,
                                                              vis.isNotEmpty
                                                                  ? vis.first
                                                                  : null,
                                                            );
                                                          },
                                                          onPressUp: () {
                                                            if (_filtersCountryFirstFocus
                                                                .canRequestFocus) {
                                                              _filtersCountryFirstFocus
                                                                  .requestFocus();
                                                            }
                                                          },
                                                          onPressDown: () {
                                                            final target = (_lastFocusedChannelNode !=
                                                                        null &&
                                                                    _lastFocusedChannelNode!
                                                                        .canRequestFocus)
                                                                ? _lastFocusedChannelNode!
                                                                : _firstChannelNode;
                                                            if (target
                                                                .canRequestFocus) {
                                                              target
                                                                  .requestFocus();
                                                            }
                                                          },
                                                          onPressRightAtEdge: si ==
                                                                  FloxIptvSportsFilter
                                                                          .sportOptions
                                                                          .length -
                                                                      1
                                                              ? () {
                                                                  if (_previewWindowFocus
                                                                      .canRequestFocus) {
                                                                    _previewWindowFocus
                                                                        .requestFocus();
                                                                  }
                                                                }
                                                              : null,
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                ),
                                                ),
                                                const SizedBox(height: 6),
                                                Row(
                                                  children: [
                                                    Container(
                                                      padding:
                                                          const EdgeInsets
                                                              .symmetric(
                                                        horizontal: 8,
                                                        vertical: 3,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color: kFloxTvAccent
                                                            .withValues(
                                                                alpha: 0.16),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(8),
                                                        border: Border.all(
                                                          color: kFloxTvAccent
                                                              .withValues(
                                                                  alpha: 0.45),
                                                        ),
                                                      ),
                                                      child: Text(
                                                        'Sports • $_selectedSportsRegion • $_selectedSportLeague',
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: const TextStyle(
                                                          color: kFloxTvAccent,
                                                          fontSize: 10.5,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                        ),
                                                      ),
                                                    ),
                                                    const Spacer(),
                                                    Container(
                                                      padding:
                                                          const EdgeInsets
                                                              .symmetric(
                                                        horizontal: 8,
                                                        vertical: 3,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color: const Color(
                                                                0xFF10B981)
                                                            .withValues(
                                                                alpha: 0.18),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(8),
                                                        border: Border.all(
                                                          color: const Color(
                                                                  0xFF34D399)
                                                              .withValues(
                                                                  alpha: 0.5),
                                                        ),
                                                      ),
                                                      child: Text(
                                                        '${list.length} channels',
                                                        style: const TextStyle(
                                                          color:
                                                              Color(0xFF34D399),
                                                          fontSize: 10.5,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ] else
                                                FocusTraversalGroup(
                                                  key: const ValueKey(
                                                      'country_filters'),
                                                  policy:
                                                      OrderedTraversalPolicy(),
                                                  child: SizedBox(
                                                    height: 32,
                                                    child: ListView(
                                                    scrollDirection:
                                                        Axis.horizontal,
                                                    children: [
                                                      for (int ci = 0;
                                                          ci <
                                                              IptvChannelFilterIndex
                                                                  .countryFilterCodes
                                                                  .length;
                                                          ci++) ...[
                                                        if (ci > 0)
                                                          const SizedBox(
                                                              width: 6),
                                                        _FilterChipPill(
                                                          focusNode: ci == 0
                                                              ? _filtersCountryFirstFocus
                                                              : null,
                                                          blockLeft: ci == 0,
                                                          label: IptvChannelFilterIndex
                                                                  .countryFilterCodes[
                                                              ci],
                                                          active:
                                                              _selectedCountry ==
                                                                  IptvChannelFilterIndex
                                                                          .countryFilterCodes[
                                                                      ci],
                                                          onTap: () {
                                                            setState(() {
                                                              _selectedCountry =
                                                                  IptvChannelFilterIndex
                                                                          .countryFilterCodes[
                                                                      ci];
                                                              _selectedChannelIndex =
                                                                  0;
                                                            });
                                                            final vis =
                                                                _visibleChannels;
                                                            _syncSelectedChannelFocus(
                                                              0,
                                                              vis.isNotEmpty
                                                                  ? vis.first
                                                                  : null,
                                                            );
                                                            if (vis
                                                                .isNotEmpty) {
                                                              _scheduleChannelPreview(
                                                                  vis.first);
                                                            }
                                                          },
                                                          onPressUp: () {
                                                            if (_filtersCategoryFirstFocus
                                                                .canRequestFocus) {
                                                              _filtersCategoryFirstFocus
                                                                  .requestFocus();
                                                            }
                                                          },
                                                          onPressDown: () {
                                                            final target = (_lastFocusedChannelNode !=
                                                                        null &&
                                                                    _lastFocusedChannelNode!
                                                                        .canRequestFocus)
                                                                ? _lastFocusedChannelNode!
                                                                : _firstChannelNode;
                                                            if (target
                                                                .canRequestFocus) {
                                                              target
                                                                  .requestFocus();
                                                            }
                                                          },
                                                          onPressRightAtEdge: ci ==
                                                                  IptvChannelFilterIndex
                                                                          .countryFilterCodes
                                                                          .length -
                                                                      1
                                                              ? () {
                                                                  if (_previewWindowFocus
                                                                      .canRequestFocus) {
                                                                    _previewWindowFocus
                                                                        .requestFocus();
                                                                  }
                                                                }
                                                              : null,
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
                                      const SizedBox(height: 10),
                                      Expanded(
                                        child: FocusTraversalGroup(
                                          policy: ReadingOrderTraversalPolicy(),
                                          child: Container(
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF111622),
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                              border: Border.all(
                                                  color: Colors.white12),
                                            ),
                                            child: list.isEmpty
                                                ? Center(
                                                    child: Text(
                                                      _filterMode ==
                                                              _ChannelFilterMode
                                                                  .favourites
                                                          ? 'No favourite channels yet'
                                                          : 'No channels in this category',
                                                      style: TextStyle(
                                                        color: Colors.white
                                                            .withValues(
                                                                alpha: 0.55),
                                                        fontSize: FloxTypography
                                                            .bodyTitleSize,
                                                      ),
                                                    ),
                                                  )
                                                : ListView.builder(
                                                    controller:
                                                        _channelScrollCtrl,
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 10,
                                                      vertical: 8,
                                                    ),
                                                    itemExtent: 64.0,
                                                    cacheExtent: 400.0,
                                                    itemCount: list.length,
                                                    itemBuilder:
                                                        (context, index) {
                                                      final ch = list[index];
                                                      return RepaintBoundary(
                                                        child: Padding(
                                                          padding:
                                                              const EdgeInsets
                                                                  .only(
                                                                  bottom: 6),
                                                          child:
                                                              _ChannelMarqueeRow(
                                                            focusNode: index == 0
                                                                ? _firstChannelNode
                                                                : null,
                                                            channel: ch,
                                                            isFavorite:
                                                                _favouriteIds
                                                                    .contains(
                                                                        ch.id),
                                                            selectedIndexListenable:
                                                                _selectedIndexNotifier,
                                                            rowIndex: index,
                                                            autofocus:
                                                                index == 0,
                                                            onFocusedNode:
                                                                (node) {
                                                              _lastFocusedChannelNode =
                                                                  node;
                                                            },
                                                            onFocusOrHover: () =>
                                                                _onChannelRowFocusOrHover(
                                                                    index, ch),
                                                            onToggleFavorite: () =>
                                                                _toggleChannelFavorite(
                                                                    ch),
                                                            onPlayPreview: () =>
                                                                _focusPlayChannelFor(
                                                                    index, ch),
                                                            onMaximize: () =>
                                                                playChannel(ch),
                                                            onOpenCategories:
                                                                _openCategoryDrawer,
                                                            onPressUpAtTop:
                                                                index == 0
                                                                    ? () {
                                                                        final target = _isSportsFilterActive
                                                                            ? _filtersSportFirstFocus
                                                                            : _filtersCountryFirstFocus;
                                                                        if (target
                                                                            .canRequestFocus) {
                                                                          target
                                                                              .requestFocus();
                                                                        } else if (_filtersCategoryFirstFocus
                                                                            .canRequestFocus) {
                                                                          _filtersCategoryFirstFocus
                                                                              .requestFocus();
                                                                        }
                                                                      }
                                                                    : null,
                                                            onPressRight: () {
                                                              if (_previewWindowFocus
                                                                  .canRequestFocus) {
                                                                _previewWindowFocus
                                                                    .requestFocus();
                                                              } else if (_mpvPillFocus
                                                                  .canRequestFocus) {
                                                                _mpvPillFocus
                                                                    .requestFocus();
                                                              } else if (_exoPillFocus
                                                                  .canRequestFocus) {
                                                                _exoPillFocus
                                                                    .requestFocus();
                                                              }
                                                            },
                                                            onOkOrSelect: () =>
                                                                _focusPlayChannelFor(
                                                                    index, ch),
                                                          ),
                                                        ),
                                                      );
                                                    },
                                                  ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 18),
                                Expanded(
                                  child: FocusTraversalGroup(
                                    policy: ReadingOrderTraversalPolicy(),
                                    child: ValueListenableBuilder<IptvChannelEntry?>(
                                      valueListenable: _focusedChannelNotifier,
                                      builder: (context, focusedCh, _) {
                                        final displayChannel =
                                            (focusedCh != null &&
                                                    (activeChannel == null ||
                                                        list.isNotEmpty))
                                                ? focusedCh
                                                : activeChannel;
                                        if (displayChannel == null) {
                                          return Container(
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF111622),
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                              border: Border.all(
                                                  color: Colors.white12),
                                            ),
                                            alignment: Alignment.center,
                                            child: const Text(
                                              'No IPTV channel selected',
                                              style: TextStyle(
                                                  color: Colors.white54),
                                            ),
                                          );
                                        }
                                        return Column(
                                          children: [
                                            Expanded(
                                              flex: 3,
                                              child: ValueListenableBuilder<bool>(
                                                valueListenable: FloxMediaEngine
                                                    .instance
                                                    .isOpeningStreamNotifier,
                                                builder: (_, isOpening, __) =>
                                                    _PreviewFrame(
                                                  channel: displayChannel,
                                                  previewWebHlsHandle: (!_isFullscreenPushed &&
                                                          _previewVideoReady &&
                                                          _activePreviewChannelId ==
                                                              displayChannel.id)
                                                      ? _previewWebHlsHandle
                                                      : null,
                                                  previewController:
                                                      (!_isFullscreenPushed &&
                                                              _previewVideoReady &&
                                                              _activePreviewChannelId ==
                                                                  displayChannel
                                                                      .id)
                                                          ? FloxMediaEngine
                                                              .instance
                                                              .videoController
                                                          : null,
                                                  previewMedia3Controller:
                                                      (!_isFullscreenPushed &&
                                                              _previewVideoReady &&
                                                              _activePreviewChannelId ==
                                                                  displayChannel
                                                                      .id)
                                                          ? _previewMedia3Controller
                                                          : null,
                                                  selectedEngineMode:
                                                      _previewEngineMode,
                                                  onSwitchPreviewEngine: (mode) =>
                                                      _switchPreviewEngineMode(
                                                          mode, displayChannel),
                                                  isConnecting: isOpening &&
                                                      _activePreviewChannelId ==
                                                          displayChannel.id,
                                                  aiCaptionsEnabled:
                                                      FloxExtendedSettingsStore
                                                          .aiLiveCaptionsBeta,
                                                  errorText:
                                                      _activePreviewChannelId ==
                                                              displayChannel.id
                                                          ? _previewErrorText
                                                          : '',
                                                  onRetryPreview: () =>
                                                      _startPreviewForChannel(
                                                          displayChannel),
                                                  onOpenFullscreen: () =>
                                                      playChannel(
                                                          displayChannel),
                                                  previewFocusNode:
                                                      _previewWindowFocus,
                                                  exoFocusNode: _exoPillFocus,
                                                  vlcFocusNode: _vlcPillFocus,
                                                  mpvFocusNode: _mpvPillFocus,
                                                  deovrFocusNode:
                                                      _deovrPillFocus,
                                                  revealBarNotifier:
                                                      _playerBarRevealNotifier,
                                                  onRevealBar: () =>
                                                      _playerBarRevealNotifier
                                                          .value++,
                                                  onReturnToChannelList: () {
                                                    final target =
                                                        (_lastFocusedChannelNode !=
                                                                    null &&
                                                                _lastFocusedChannelNode!
                                                                    .canRequestFocus)
                                                            ? _lastFocusedChannelNode!
                                                            : _firstChannelNode;
                                                    if (target.canRequestFocus) {
                                                      target.requestFocus();
                                                    }
                                                  },
                                                ),
                                              ),
                                            ),
                                            const SizedBox(height: 12),
                                            Expanded(
                                              flex: 1,
                                              child: _EpgInfoFrame(
                                                channel: displayChannel,
                                              ),
                                            ),
                                          ],
                                        );
                                      },
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (_isCategoryDrawerOpen)
                              Positioned.fill(
                                child: GestureDetector(
                                  onTap: () => _closeCategoryDrawer(),
                                  child: Container(
                                    color: Colors.black.withValues(alpha: 0.45),
                                  ),
                                ),
                              ),
                            AnimatedPositioned(
                              duration: const Duration(milliseconds: 160),
                              curve: Curves.easeOutCubic,
                              top: 0,
                              bottom: 0,
                              left: _isCategoryDrawerOpen ? 0 : -320,
                              child: ExcludeFocus(
                                excluding: !_isCategoryDrawerOpen,
                                child: IgnorePointer(
                                  ignoring: !_isCategoryDrawerOpen,
                                  child: _buildCategoryPanel(),
                                ),
                              ),
                            ),
                          ],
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

class _FilterChipPill extends StatelessWidget {
  final FocusNode? focusNode;
  final String label;
  final bool active;
  final bool blockLeft;
  final VoidCallback onTap;
  final VoidCallback? onPressUp;
  final VoidCallback? onPressDown;
  final VoidCallback? onPressRightAtEdge;

  const _FilterChipPill({
    this.focusNode,
    required this.label,
    required this.active,
    this.blockLeft = false,
    required this.onTap,
    this.onPressUp,
    this.onPressDown,
    this.onPressRightAtEdge,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: focusNode,
      scaleOnFocus: 1.02,
      borderRadius: BorderRadius.circular(18),
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (blockLeft && event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
            onPressUp != null) {
          onPressUp!();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
            onPressDown != null) {
          onPressDown!();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight &&
            onPressRightAtEdge != null) {
          onPressRightAtEdge!();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      onTap: onTap,
      builder: (context, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: focused
              ? kFloxTvAccent.withValues(alpha: 0.34)
              : (active
                  ? const Color(0xFFF43F5E)
                  : const Color(0xFF181E2E)),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: focused
                ? Colors.white
                : (active ? const Color(0xFFF43F5E) : Colors.white12),
            width: focused ? 2.5 : 1.0,
          ),
          boxShadow: focused
              ? [
                  BoxShadow(
                    color: kFloxTvAccent.withValues(alpha: 0.72),
                    blurRadius: 12,
                    spreadRadius: 1,
                  ),
                ]
              : null,
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: active || focused ? Colors.white : Colors.white70,
            fontSize: FloxTypography.subtitleSize,
            fontWeight: active || focused ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _ChannelMarqueeRow extends StatefulWidget {
  final FocusNode? focusNode;
  final IptvChannelEntry channel;
  final bool isFavorite;
  final ValueListenable<int> selectedIndexListenable;
  final int rowIndex;
  final bool autofocus;
  final ValueChanged<FocusNode>? onFocusedNode;
  final VoidCallback onFocusOrHover;
  final VoidCallback onPlayPreview;
  final VoidCallback onToggleFavorite;
  final VoidCallback onMaximize;
  final VoidCallback? onOpenCategories;
  final VoidCallback? onPressUpAtTop;
  final VoidCallback? onPressRight;
  final VoidCallback onOkOrSelect;

  const _ChannelMarqueeRow({
    this.focusNode,
    required this.channel,
    this.isFavorite = false,
    required this.selectedIndexListenable,
    required this.rowIndex,
    this.autofocus = false,
    this.onFocusedNode,
    required this.onFocusOrHover,
    required this.onPlayPreview,
    required this.onToggleFavorite,
    required this.onMaximize,
    this.onOpenCategories,
    this.onPressUpAtTop,
    this.onPressRight,
    required this.onOkOrSelect,
  });

  @override
  State<_ChannelMarqueeRow> createState() => _ChannelMarqueeRowState();
}

class _ChannelMarqueeRowState extends State<_ChannelMarqueeRow> {
  FocusNode? _internalFocusNode;
  final FocusNode _playFocusNode = FocusNode(debugLabel: 'iptv_row_play');
  final FocusNode _favFocusNode = FocusNode(debugLabel: 'iptv_row_fav');
  final FocusNode _maxFocusNode = FocusNode(debugLabel: 'iptv_row_max');
  final ValueNotifier<bool> _tileFocusedNotifier = ValueNotifier<bool>(false);
  Timer? _rowFocusDebounce;

  FocusNode get _effectiveFocusNode =>
      widget.focusNode ?? (_internalFocusNode ??= FocusNode());

  @override
  void dispose() {
    _rowFocusDebounce?.cancel();
    _tileFocusedNotifier.dispose();
    _internalFocusNode?.dispose();
    _playFocusNode.dispose();
    _favFocusNode.dispose();
    _maxFocusNode.dispose();
    super.dispose();
  }

  void _ensureRowVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        alignment: 0.45,
        duration: const Duration(milliseconds: 80),
        curve: Curves.easeOut,
      );
    });
  }

  void _triggerThrottledFocusCallback({bool scrollIntoView = false}) {
    _rowFocusDebounce?.cancel();
    _rowFocusDebounce = Timer(const Duration(milliseconds: 50), () {
      if (!mounted) return;
      widget.onFocusOrHover();
      if (scrollIntoView) _ensureRowVisible();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: MouseRegion(
              onEnter: (_) {
                if (!_tileFocusedNotifier.value) {
                  _tileFocusedNotifier.value = true;
                }
                _triggerThrottledFocusCallback();
              },
              onExit: (_) {
                if (_tileFocusedNotifier.value) {
                  _tileFocusedNotifier.value = false;
                }
              },
              child: Focus(
                focusNode: _effectiveFocusNode,
                autofocus: widget.autofocus,
                onFocusChange: (f) {
                  if (_tileFocusedNotifier.value != f) {
                    _tileFocusedNotifier.value = f;
                  }
                  if (f) {
                    widget.onFocusedNode?.call(_effectiveFocusNode);
                    _triggerThrottledFocusCallback(scrollIntoView: true);
                  }
                },
                onKeyEvent: (node, event) {
                  if (event is KeyDownEvent || event is KeyRepeatEvent) {
                    if (event is KeyDownEvent &&
                        event.logicalKey == LogicalKeyboardKey.arrowUp &&
                        widget.onPressUpAtTop != null) {
                      widget.onPressUpAtTop!();
                      return KeyEventResult.handled;
                    }
                    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                      if (widget.onOpenCategories != null) {
                        widget.onOpenCategories!();
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    }
                    if (event is KeyDownEvent &&
                        event.logicalKey == LogicalKeyboardKey.arrowRight) {
                      if (_playFocusNode.canRequestFocus) {
                        _playFocusNode.requestFocus();
                      } else if (_favFocusNode.canRequestFocus) {
                        _favFocusNode.requestFocus();
                      }
                      return KeyEventResult.handled;
                    }
                    if (event is KeyDownEvent &&
                        isTvSelectKey(event.logicalKey)) {
                      widget.onOkOrSelect();
                      return KeyEventResult.handled;
                    }
                  }
                  return KeyEventResult.ignored;
                },
                child: ValueListenableBuilder<int>(
                  valueListenable: widget.selectedIndexListenable,
                  builder: (context, selectedIdx, _) {
                    final isSelected = selectedIdx == widget.rowIndex;
                    return ValueListenableBuilder<bool>(
                      valueListenable: _tileFocusedNotifier,
                      builder: (context, isTileFocused, __) {
                        final active = isSelected || isTileFocused;
                        return GestureDetector(
                          onTap: widget.onOkOrSelect,
                          child: AnimatedScale(
                            scale: isTileFocused ? 1.02 : 1.0,
                            duration: const Duration(milliseconds: 90),
                            curve: Curves.easeOut,
                            child: AnimatedContainer(
                            duration: const Duration(milliseconds: 90),
                            curve: Curves.easeOut,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: isTileFocused
                                  ? kFloxTvAccent.withValues(alpha: 0.28)
                                  : (isSelected
                                      ? kFloxTvAccent.withValues(alpha: 0.16)
                                      : const Color(0xFF151B29)),
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: isTileFocused
                                    ? Colors.white
                                    : isSelected
                                        ? const Color(0xFFF43F5E)
                                        : Colors.white10,
                                width: isTileFocused ? 2.5 : 1.0,
                              ),
                              boxShadow: isTileFocused
                                  ? [
                                      BoxShadow(
                                        color: kFloxTvAccent.withValues(
                                            alpha: 0.65),
                                        blurRadius: 14,
                                        spreadRadius: 1,
                                      ),
                                    ]
                                  : null,
                            ),
                        child: Row(
                          children: [
                            Container(
                              constraints: const BoxConstraints(minWidth: 34),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: active
                                    ? kFloxTvAccent.withValues(alpha: 0.22)
                                    : Colors.white.withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                widget.channel.number,
                                style: TextStyle(
                                  color: active ? kFloxTvAccent : Colors.white60,
                                  fontSize: FloxTypography.subtitleSize,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  SizedBox(
                                    height: 20,
                                    child: _MarqueeText(
                                      text: widget.channel.name,
                                      animate: active,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: FloxTypography.bodyTitleSize,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    widget.channel.currentProgram,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: widget.channel.currentlyOnLive
                                          ? const Color(0xFF34D399)
                                          : Colors.white.withValues(alpha: 0.55),
                                      fontSize: FloxTypography.subtitleSize,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                widget.channel.maturity,
                                style: const TextStyle(
                                  color: Color(0xFFFDE68A),
                                  fontSize: FloxTypography.badgeSize,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                          ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ),
          const SizedBox(width: 5),
          FloxTvFocusable(
            focusNode: _playFocusNode,
            ensureVisible: false,
            scaleOnFocus: 1.02,
            borderRadius: BorderRadius.circular(10),
            onFocusChange: (f) {
              if (f) _ensureRowVisible();
            },
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent) return KeyEventResult.ignored;
              if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
                  widget.onPressUpAtTop != null) {
                widget.onPressUpAtTop!();
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                if (_effectiveFocusNode.canRequestFocus) {
                  _effectiveFocusNode.requestFocus();
                }
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                if (_favFocusNode.canRequestFocus) {
                  _favFocusNode.requestFocus();
                }
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            onTap: widget.onPlayPreview,
            builder: (_, focused) => AnimatedContainer(
              duration: const Duration(milliseconds: 90),
              width: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: focused
                    ? kFloxTvAccent
                    : const Color(0xFF151B29),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: focused
                      ? Colors.white
                      : const Color(0xFF38BDF8).withValues(alpha: 0.35),
                  width: focused ? 2.5 : 1.0,
                ),
                boxShadow: focused
                    ? [
                        BoxShadow(
                          color: kFloxTvAccent.withValues(alpha: 0.72),
                          blurRadius: 12,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              child: Icon(
                Icons.play_arrow_rounded,
                size: 19,
                color: focused
                    ? const Color(0xFF090B10)
                    : const Color(0xFF38BDF8),
              ),
            ),
          ),
          const SizedBox(width: 5),
          FloxTvFocusable(
            focusNode: _favFocusNode,
            ensureVisible: false,
            scaleOnFocus: 1.02,
            borderRadius: BorderRadius.circular(10),
            onFocusChange: (f) {
              if (f) _ensureRowVisible();
            },
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent) return KeyEventResult.ignored;
              if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
                  widget.onPressUpAtTop != null) {
                widget.onPressUpAtTop!();
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                if (_playFocusNode.canRequestFocus) {
                  _playFocusNode.requestFocus();
                } else if (_effectiveFocusNode.canRequestFocus) {
                  _effectiveFocusNode.requestFocus();
                }
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                if (_maxFocusNode.canRequestFocus) {
                  _maxFocusNode.requestFocus();
                }
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            onTap: widget.onToggleFavorite,
            builder: (_, focused) => AnimatedContainer(
              duration: const Duration(milliseconds: 90),
              width: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: focused
                    ? kFloxTvAccent.withValues(alpha: 0.32)
                    : (widget.isFavorite
                        ? const Color(0xFFFBBF24).withValues(alpha: 0.15)
                        : const Color(0xFF151B29)),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: focused
                      ? Colors.white
                      : (widget.isFavorite
                          ? const Color(0xFFFBBF24).withValues(alpha: 0.55)
                          : Colors.white10),
                  width: focused ? 2.5 : 1.0,
                ),
                boxShadow: focused
                    ? [
                        BoxShadow(
                          color: kFloxTvAccent.withValues(alpha: 0.65),
                          blurRadius: 12,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              child: Icon(
                widget.isFavorite
                    ? Icons.star_rounded
                    : Icons.star_border_rounded,
                size: 18,
                color: widget.isFavorite
                    ? const Color(0xFFFBBF24)
                    : (focused ? Colors.white : Colors.white60),
              ),
            ),
          ),
          const SizedBox(width: 5),
          FloxTvFocusable(
            focusNode: _maxFocusNode,
            ensureVisible: false,
            scaleOnFocus: 1.02,
            borderRadius: BorderRadius.circular(10),
            onFocusChange: (f) {
              if (f) _ensureRowVisible();
            },
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent) return KeyEventResult.ignored;
              if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
                  widget.onPressUpAtTop != null) {
                widget.onPressUpAtTop!();
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                if (_favFocusNode.canRequestFocus) {
                  _favFocusNode.requestFocus();
                }
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowRight &&
                  widget.onPressRight != null) {
                widget.onPressRight!();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            onTap: widget.onMaximize,
            builder: (_, focused) => AnimatedContainer(
              duration: const Duration(milliseconds: 90),
              width: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: focused
                    ? kFloxTvAccent.withValues(alpha: 0.32)
                    : const Color(0xFF151B29),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: focused ? Colors.white : Colors.white10,
                  width: focused ? 2.5 : 1.0,
                ),
                boxShadow: focused
                    ? [
                        BoxShadow(
                          color: kFloxTvAccent.withValues(alpha: 0.65),
                          blurRadius: 12,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              child: Icon(
                Icons.fullscreen_rounded,
                size: 19,
                color: focused ? Colors.white : Colors.white70,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MarqueeText extends StatefulWidget {
  final String text;
  final TextStyle style;
  final bool animate;

  const _MarqueeText({
    required this.text,
    required this.style,
    required this.animate,
  });

  @override
  State<_MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<_MarqueeText> {
  final ScrollController _controller = ScrollController();
  Timer? _timer;
  bool _forward = true;
  int _pauseTicks = 0;
  int _animToken = 0;

  @override
  void initState() {
    super.initState();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant _MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate || oldWidget.text != widget.text) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    final token = ++_animToken;
    _timer?.cancel();
    _forward = true;
    _pauseTicks = 0;
    if (_controller.hasClients) _controller.jumpTo(0);
    if (!widget.animate) return;
    Future<void>.delayed(const Duration(milliseconds: 550), () {
      if (!mounted || !widget.animate || token != _animToken) return;
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(milliseconds: 32), (_) {
        if (!_controller.hasClients || token != _animToken) return;
        final maxScroll = _controller.position.maxScrollExtent;
        if (maxScroll <= 0) return;
        if (_pauseTicks > 0) {
          _pauseTicks--;
          return;
        }
        final next = _controller.offset + (_forward ? 1.35 : -1.35);
        if (next >= maxScroll) {
          _forward = false;
          _pauseTicks = 24;
        } else if (next <= 0) {
          _forward = true;
          _pauseTicks = 24;
        }
        _controller.jumpTo(next.clamp(0.0, maxScroll));
      });
    });
  }

  @override
  void dispose() {
    _animToken++;
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      controller: _controller,
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      child: Text(
        widget.text,
        maxLines: 1,
        softWrap: false,
        style: widget.style,
      ),
    );
  }
}

class _PreviewFrame extends StatelessWidget {
  final IptvChannelEntry channel;
  final flox_io.FloxWebStreamHandle? previewWebHlsHandle;
  final VideoController? previewController;
  final VideoPlayerController? previewMedia3Controller;
  final String selectedEngineMode;
  final ValueChanged<String>? onSwitchPreviewEngine;
  final bool isConnecting;
  final bool aiCaptionsEnabled;
  final String errorText;
  final VoidCallback? onRetryPreview;
  final VoidCallback onOpenFullscreen;
  final FocusNode? previewFocusNode;
  final FocusNode? exoFocusNode;
  final FocusNode? vlcFocusNode;
  final FocusNode? mpvFocusNode;
  final FocusNode? deovrFocusNode;
  final ValueListenable<int>? revealBarNotifier;
  final VoidCallback? onRevealBar;
  final VoidCallback? onReturnToChannelList;

  const _PreviewFrame({
    required this.channel,
    this.previewWebHlsHandle,
    this.previewController,
    this.previewMedia3Controller,
    this.selectedEngineMode = 'EXO',
    this.onSwitchPreviewEngine,
    this.isConnecting = false,
    this.aiCaptionsEnabled = false,
    this.errorText = '',
    this.onRetryPreview,
    required this.onOpenFullscreen,
    this.previewFocusNode,
    this.exoFocusNode,
    this.vlcFocusNode,
    this.mpvFocusNode,
    this.deovrFocusNode,
    this.revealBarNotifier,
    this.onRevealBar,
    this.onReturnToChannelList,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: previewFocusNode,
      ensureVisible: false,
      borderRadius: BorderRadius.circular(14),
      onFocusChange: (focused) {
        if (focused) onRevealBar?.call();
      },
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (isTvSelectKey(event.logicalKey)) {
          onOpenFullscreen();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          onReturnToChannelList?.call();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          onRevealBar?.call();
          final target = [exoFocusNode, mpvFocusNode, vlcFocusNode, deovrFocusNode]
              .whereType<FocusNode>()
              .firstWhere(
                (n) => n.canRequestFocus,
                orElse: () => FocusNode(),
              );
          if (target.canRequestFocus) {
            target.requestFocus();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      builder: (context, focused) => AnimatedScale(
        scale: focused ? 1.02 : 1.0,
        duration: const Duration(milliseconds: 100),
        curve: Curves.easeOut,
        child: Container(
        width: double.infinity,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Colors.black,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: focused ? Colors.white : Colors.white12,
            width: focused ? 2.5 : 1.0,
          ),
          boxShadow: focused
              ? [
                  BoxShadow(
                    color: kFloxTvAccent.withValues(alpha: 0.6),
                    blurRadius: 16,
                    spreadRadius: 1,
                  ),
                ]
              : null,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: MouseRegion(
                onEnter: (_) => onRevealBar?.call(),
                onHover: (_) => onRevealBar?.call(),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onOpenFullscreen,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (previewWebHlsHandle != null)
                        flox_io.buildWebHlsVideoWidget(
                          previewWebHlsHandle!,
                          fit: BoxFit.cover,
                        )
                      else if (previewMedia3Controller != null)
                        ValueListenableBuilder<VideoPlayerValue>(
                          valueListenable: previewMedia3Controller!,
                          builder: (_, val, __) {
                            final w = val.size.width > 0 ? val.size.width : 1280.0;
                            final h = val.size.height > 0 ? val.size.height : 720.0;
                            return Container(
                              color: Colors.black,
                              child: FittedBox(
                                fit: BoxFit.cover,
                                clipBehavior: Clip.hardEdge,
                                child: SizedBox(
                                  width: w,
                                  height: h,
                                  child: VideoPlayer(previewMedia3Controller!),
                                ),
                              ),
                            );
                          },
                        )
                      else if (previewController != null)
                        Video(
                          controller: previewController!,
                          fit: BoxFit.cover,
                          controls: NoVideoControls,
                          fill: Colors.black,
                        )
                    else if (channel.backdropUrl.isNotEmpty)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(28),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                maxWidth: 200,
                                maxHeight: 140,
                              ),
                              child: Image(
                                image: ResizeImage(
                                  NetworkImage(channel.backdropUrl),
                                  width: 96,
                                  height: 96,
                                ),
                                fit: BoxFit.contain,
                                filterQuality: FilterQuality.low,
                                errorBuilder: (_, __, ___) =>
                                    const SizedBox.shrink(),
                              ),
                            ),
                          ),
                        ),
                      ),
                    IgnorePointer(
                      child: Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: [0.0, 0.45, 0.78, 1.0],
                            colors: [
                              Color(0x40000000),
                              Colors.transparent,
                              Colors.transparent,
                              Color(0xD8090B10),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: channel.currentlyOnLive
                                      ? const Color(0xFFF43F5E)
                                      : Colors.white24,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  channel.currentlyOnLive
                                      ? 'LIVE PREVIEW'
                                      : 'PREVIEW • ${channel.maturity}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: FloxTypography.badgeSize,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3.5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF141824)
                                      .withValues(alpha: 0.9),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: Colors.white24),
                                ),
                                child: Text(
                                  channel.maturity,
                                  style: const TextStyle(
                                    color: Color(0xFFFDE68A),
                                    fontSize: FloxTypography.subtitleSize,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              if (isConnecting) ...[
                                const SizedBox(width: 10),
                                const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Color(0xFF38BDF8),
                                  ),
                                ),
                                ] else if (previewWebHlsHandle == null &&
                                    previewMedia3Controller == null &&
                                    previewController == null &&
                                    errorText.isNotEmpty) ...[
                                  const SizedBox(width: 10),
                                  Flexible(
                                    child: Padding(
                                      padding: const EdgeInsets.only(right: 265),
                                      child: Text(
                                      errorText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Color(0xFFFCA5A5),
                                        fontSize: FloxTypography.subtitleSize,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (aiCaptionsEnabled)
                                Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.72),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color:
                                          kFloxTvAccent.withValues(alpha: 0.45),
                                    ),
                                  ),
                                  child: Text(
                                    'AI Live Captions (Beta): ${channel.currentProgram}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: FloxTypography.subtitleSize,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  if (channel.backdropUrl.isNotEmpty) ...[
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: Container(
                                        width: 52,
                                        height: 52,
                                        color: Colors.black54,
                                        padding: const EdgeInsets.all(4),
                                        child: Image(
                                          image: ResizeImage(
                                            NetworkImage(channel.backdropUrl),
                                            width: 96,
                                            height: 96,
                                          ),
                                          fit: BoxFit.contain,
                                          filterQuality: FilterQuality.low,
                                          errorBuilder: (_, __, ___) =>
                                              const Icon(
                                            Icons.live_tv_rounded,
                                            color: Colors.white54,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                  ],
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          'CH ${channel.number} • ${channel.group}',
                                          style: const TextStyle(
                                            color: Color(0xFF38BDF8),
                                            fontSize:
                                                FloxTypography.bodyTitleSize,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          channel.name,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: FloxTypography
                                                .screenTitleSize,
                                            fontWeight: FontWeight.w900,
                                            height: 1.15,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (previewWebHlsHandle == null &&
                                      previewMedia3Controller == null &&
                                      previewController == null &&
                                      errorText.isNotEmpty &&
                                      onRetryPreview != null) ...[
                                    const SizedBox(width: 10),
                                    FloxTvFocusable(
                                      ensureVisible: false,
                                      scaleOnFocus: 1.02,
                                      borderRadius: BorderRadius.circular(10),
                                      onTap: onRetryPreview,
                                      builder: (_, btnFocused) => Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: btnFocused
                                              ? kFloxTvAccent
                                              : const Color(0xFFF43F5E),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                            color: btnFocused
                                                ? Colors.white
                                                : Colors.white24,
                                            width: btnFocused ? 2.5 : 1.0,
                                          ),
                                          boxShadow: btnFocused
                                              ? [
                                                  BoxShadow(
                                                    color: kFloxTvAccent
                                                        .withValues(alpha: 0.7),
                                                    blurRadius: 12,
                                                  ),
                                                ]
                                              : null,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.refresh_rounded,
                                              size: 16,
                                              color: btnFocused
                                                  ? const Color(0xFF090B10)
                                                  : Colors.white,
                                            ),
                                            const SizedBox(width: 5),
                                            Text(
                                              'Retry',
                                              style: TextStyle(
                                                color: btnFocused
                                                    ? const Color(0xFF090B10)
                                                    : Colors.white,
                                                fontSize:
                                                    FloxTypography.subtitleSize,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ] else ...[
                                    const SizedBox(width: 10),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: focused
                                            ? kFloxTvAccent
                                            : Colors.black.withValues(
                                                alpha: 0.55),
                                        borderRadius: BorderRadius.circular(9),
                                        border: Border.all(
                                          color: focused
                                              ? Colors.white
                                              : Colors.white24,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.fullscreen_rounded,
                                            size: 16,
                                            color: focused
                                                ? const Color(0xFF090B10)
                                                : Colors.white,
                                          ),
                                          const SizedBox(width: 5),
                                          Text(
                                            'OK • Fullscreen',
                                            style: TextStyle(
                                              color: focused
                                                  ? const Color(0xFF090B10)
                                                  : Colors.white,
                                              fontSize:
                                                  FloxTypography.badgeSize,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                ),
              ),
            ),
            _FloxPreviewPlayerBar(
              channel: channel,
              selectedMode: selectedEngineMode,
              onSwitchPreviewEngine: onSwitchPreviewEngine,
              onSelectInternal: onOpenFullscreen,
              previewFocusNode: previewFocusNode,
              exoFocusNode: exoFocusNode,
              vlcFocusNode: vlcFocusNode,
              mpvFocusNode: mpvFocusNode,
              deovrFocusNode: deovrFocusNode,
              revealNotifier: revealBarNotifier,
              onReturnToChannelList: onReturnToChannelList,
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _EpgInfoFrame extends StatelessWidget {
  final IptvChannelEntry channel;

  const _EpgInfoFrame({required this.channel});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
      decoration: BoxDecoration(
        color: const Color(0xFF111622),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF43F5E).withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'CH ${channel.number}',
                        style: const TextStyle(
                          color: Color(0xFFFB7185),
                          fontSize: FloxTypography.badgeSize,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${channel.currentProgram} (${channel.currentTimeRange})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: FloxTypography.bodyTitleSize,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: channel.progress.clamp(0.0, 1.0),
                    minHeight: 4,
                    backgroundColor: Colors.white12,
                    color: const Color(0xFFF43F5E),
                  ),
                ),
                Text(
                  channel.epgSynopsis,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.7),
                    fontSize: FloxTypography.subtitleSize,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Container(
            width: 210,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF0A0D14),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text(
                  'UP NEXT',
                  style: TextStyle(
                    color: Color(0xFF38BDF8),
                    fontSize: FloxTypography.badgeSize,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.9,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  channel.nextProgram,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: FloxTypography.bodyTitleSize,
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
}

class _FloxPreviewPlayerBar extends StatefulWidget {
  final IptvChannelEntry channel;
  final String selectedMode;
  final ValueChanged<String>? onSwitchPreviewEngine;
  final VoidCallback? onSelectInternal;
  final FocusNode? previewFocusNode;
  final FocusNode? exoFocusNode;
  final FocusNode? vlcFocusNode;
  final FocusNode? mpvFocusNode;
  final FocusNode? deovrFocusNode;
  final ValueListenable<int>? revealNotifier;
  final VoidCallback? onReturnToChannelList;

  const _FloxPreviewPlayerBar({
    required this.channel,
    this.selectedMode = 'EXO',
    this.onSwitchPreviewEngine,
    this.onSelectInternal,
    this.previewFocusNode,
    this.exoFocusNode,
    this.vlcFocusNode,
    this.mpvFocusNode,
    this.deovrFocusNode,
    this.revealNotifier,
    this.onReturnToChannelList,
  });

  @override
  State<_FloxPreviewPlayerBar> createState() => _FloxPreviewPlayerBarState();
}

class _FloxPreviewPlayerBarState extends State<_FloxPreviewPlayerBar> {
  static const MethodChannel _externalChannel =
      MethodChannel('com.flox.app.flox/external_player');

  late String _selected;
  bool _barVisible = true;
  bool _isHovered = false;
  bool _barHasFocus = false;
  Timer? _autoHideTimer;

  bool get _isInternalModeActive => _selected == 'EXO' || _selected == 'MPV';

  @override
  void initState() {
    super.initState();
    _selected = widget.selectedMode;
    widget.revealNotifier?.addListener(_onRevealSignal);
    _scheduleAutoHide();
  }

  @override
  void didUpdateWidget(covariant _FloxPreviewPlayerBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revealNotifier != widget.revealNotifier) {
      oldWidget.revealNotifier?.removeListener(_onRevealSignal);
      widget.revealNotifier?.addListener(_onRevealSignal);
    }
    if (oldWidget.selectedMode != widget.selectedMode) {
      _selected = widget.selectedMode;
      _barVisible = true;
    }
    if (oldWidget.channel.id != widget.channel.id) {
      _onRevealSignal();
    }
  }

  @override
  void dispose() {
    widget.revealNotifier?.removeListener(_onRevealSignal);
    _autoHideTimer?.cancel();
    super.dispose();
  }

  void _onRevealSignal() {
    if (!mounted) return;
    if (!_barVisible) {
      setState(() => _barVisible = true);
    }
    _scheduleAutoHide();
  }

  void _scheduleAutoHide() {
    _autoHideTimer?.cancel();
    if (_isHovered || _barHasFocus || _isInternalModeActive) return;
    _autoHideTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted || _isHovered || _barHasFocus || _isInternalModeActive) {
        return;
      }
      if (_barVisible) {
        setState(() => _barVisible = false);
      }
    });
  }

  Future<void> _handlePick(String mode) async {
    _onRevealSignal();
    setState(() => _selected = mode);
    if (mode == 'MPV' || mode == 'EXO') {
      if (widget.onSwitchPreviewEngine != null) {
        widget.onSwitchPreviewEngine!(mode);
      } else {
        widget.onSelectInternal?.call();
      }
      return;
    }

    final url = widget.channel.streamUrl.trim();
    final title = widget.channel.name.trim().isNotEmpty
        ? widget.channel.name.trim()
        : 'FLOX IPTV';
    if (url.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('No stream URL available for this channel'),
            ),
          );
      }
      return;
    }

    if (kIsWeb) {
      await Clipboard.setData(ClipboardData(text: url));
      final appKey = switch (mode) {
        'DEOVR' => 'deovr',
        'MPV' => 'mpv',
        _ => 'vlc',
      };
      final launched = await FloxMediaEngine.launchDesktopExternalPlayer(
        playerApp: appKey,
        streamUrl: url,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 6),
              backgroundColor: const Color(0xFF162032),
              content: Text(
                launched
                    ? '$mode ($appKey://) launched • Stream URL copied'
                    : 'Stream URL copied — install/register $appKey:// handler or paste URL into $mode',
                style: const TextStyle(color: Colors.white),
              ),
              action: SnackBarAction(
                label: 'Copy Stream URL',
                textColor: const Color(0xFF38BDF8),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: url));
                },
              ),
            ),
          );
      }
      return;
    }

    // Android / Fire TV: pause internal preview decoder and launch external intent
    try {
      await FloxMediaEngine.instance.pauseActive(ifOwnerId: 'iptv_live_preview');
    } catch (_) {}

    final pkg = switch (mode) {
      'DEOVR' => 'com.deovr.player',
      'VLC' => 'org.videolan.vlc',
      _ => 'is.xyz.mpv',
    };
    final preparedUrl = FloxIptvIngestionService.preparePlayableStreamUrl(url);
    final authPrep = FloxIptvIngestionService.extractUrlAuthAndHeaders(
      preparedUrl,
      customHeader: widget.channel.customHeader,
      useStreamHeaders: true,
    );
    try {
      await _externalChannel.invokeMethod('launchExternalPlayer', {
        'url': authPrep.url,
        'title': title,
        'packageName': pkg,
        'headers': authPrep.headers,
      });
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFF162032),
              content: Text(
                'Launching $title in $mode...',
                style: const TextStyle(color: Colors.white),
              ),
            ),
          );
      }
    } catch (e) {
      await Clipboard.setData(ClipboardData(text: url));
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFF7F1D1D),
              content: Text(
                'Could not open $mode ($e) — stream URL copied',
                style: const TextStyle(color: Colors.white),
              ),
            ),
          );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const modes = ['EXO', 'VLC', 'MPV', 'DEOVR'];
    final nodes = <FocusNode?>[
      widget.exoFocusNode,
      widget.vlcFocusNode,
      widget.mpvFocusNode,
      widget.deovrFocusNode,
    ];
    final showBar =
        _barVisible || _isHovered || _barHasFocus || _isInternalModeActive;

    return Positioned(
      top: 10,
      right: 10,
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (hasFocus) {
          if (_barHasFocus != hasFocus) {
            setState(() {
              _barHasFocus = hasFocus;
              if (hasFocus) _barVisible = true;
            });
          }
          if (hasFocus) {
            _autoHideTimer?.cancel();
          } else {
            _scheduleAutoHide();
          }
        },
        child: MouseRegion(
          onEnter: (_) {
            setState(() {
              _isHovered = true;
              _barVisible = true;
            });
            _autoHideTimer?.cancel();
          },
          onHover: (_) {
            if (!_isHovered || !_barVisible) {
              setState(() {
                _isHovered = true;
                _barVisible = true;
              });
            }
            _autoHideTimer?.cancel();
          },
          onExit: (_) {
            setState(() => _isHovered = false);
            _scheduleAutoHide();
          },
          child: AnimatedOpacity(
            opacity: showBar ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            child: IgnorePointer(
              ignoring: !showBar,
              child: flox_io.FloxPointerInterceptor(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xE60A0D14),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: Colors.white24),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black54,
                        blurRadius: 10,
                        offset: Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (int i = 0; i < modes.length; i++) ...[
                        if (i > 0)
                          Container(
                            width: 1,
                            height: 14,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            color: Colors.white12,
                          ),
                        FloxTvFocusable(
                          focusNode: nodes[i],
                          ensureVisible: false,
                          scaleOnFocus: 1.02,
                          borderRadius: BorderRadius.circular(7),
                          onKeyEvent: (_, event) {
                            if (event is! KeyDownEvent) {
                              return KeyEventResult.ignored;
                            }
                            if (event.logicalKey ==
                                LogicalKeyboardKey.arrowLeft) {
                              if (i == 0) {
                                widget.onReturnToChannelList?.call();
                              } else if (nodes[i - 1]?.canRequestFocus ??
                                  false) {
                                nodes[i - 1]!.requestFocus();
                              }
                              return KeyEventResult.handled;
                            }
                            if (event.logicalKey ==
                                LogicalKeyboardKey.arrowRight) {
                              if (i < modes.length - 1 &&
                                  (nodes[i + 1]?.canRequestFocus ?? false)) {
                                nodes[i + 1]!.requestFocus();
                              }
                              return KeyEventResult.handled;
                            }
                            if (event.logicalKey ==
                                    LogicalKeyboardKey.arrowDown &&
                                (widget.previewFocusNode?.canRequestFocus ??
                                    false)) {
                              widget.previewFocusNode!.requestFocus();
                              return KeyEventResult.handled;
                            }
                            return KeyEventResult.ignored;
                          },
                          onTap: () => _handlePick(modes[i]),
                          builder: (_, focused) {
                            final mode = modes[i];
                            final active = _selected == mode;
                            return AnimatedContainer(
                              duration: const Duration(milliseconds: 100),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: focused
                                    ? kFloxTvAccent
                                    : (active
                                        ? kFloxTvAccent.withValues(alpha: 0.32)
                                        : Colors.transparent),
                                borderRadius: BorderRadius.circular(7),
                                border: Border.all(
                                  color: focused
                                      ? Colors.white
                                      : (active
                                          ? kFloxTvAccent
                                          : Colors.transparent),
                                  width: focused ? 2.5 : 1.0,
                                ),
                                boxShadow: focused
                                    ? [
                                        BoxShadow(
                                          color: kFloxTvAccent.withValues(
                                              alpha: 0.72),
                                          blurRadius: 10,
                                          spreadRadius: 1,
                                        ),
                                      ]
                                    : null,
                              ),
                              child: Text(
                                mode,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.5,
                                  color: focused
                                      ? const Color(0xFF010102)
                                      : (active
                                          ? Colors.white
                                          : Colors.white70),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
