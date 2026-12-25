/// Pure-Dart, isolate-safe SportsHub-to-IPTV channel normalization,
/// broadcaster alias dictionary, dual-layer verification (EPG + Title/Group),
/// deduplication, and ranking engine.
///
/// Kept free of `flutter/material.dart` so it can execute off the UI thread
/// via `compute()` on Android / Fire TV Stick 4K Max / 4K Plus without jank.
class SportsChannelMatcher {
  SportsChannelMatcher._();

  static final RegExp _leadingRegionPrefixRe = RegExp(
    r'^(?:\s*(?:\[[a-z]{2,4}\]|\([a-z]{2,4}\)|[a-z]{2,3}\s*[\|:\-–—]+))+\s*',
  );
  static final RegExp _bracketedTagRe = RegExp(
    r'[\[\(]\s*(?:us|usa|uk|gbr|in|ind|ca|can|au|aus|nz|za|ie|en|hd|fhd|uhd|4k|8k|sd|hevc|h\.?265|h\.?264|50fps|60fps|30fps|raw|vip|backup|bk|lq|hq|multi|1080[pi]?|720p?|2160p?)\s*[\]\)]',
  );
  static final RegExp _qualityCodecTagRe = RegExp(
    r'\b(?:4k|8k|uhd|fhd|hd|sd|hevc|h\s*\.?\s*265|h\s*\.?\s*264|60fps|50fps|30fps|2160p?|1080[pi]?|720p?|480p?|576p?|raw|vip|backup)\b',
  );
  static final RegExp _nonAlnumRe = RegExp(r'[^a-z0-9\s]');
  static final RegExp _multiSpaceRe = RegExp(r'\s+');

  static final RegExp _q4kRe = RegExp(r'\b(?:4k|uhd|2160p?|8k)\b');
  static final RegExp _qFhdRe = RegExp(r'\b(?:fhd|1080[pi]?)\b');
  static final RegExp _qHdRe = RegExp(r'\b(?:hd|720p?)\b');
  static final RegExp _qSdRe = RegExp(r'\b(?:sd|480p?|576p?)\b');

  /// Maintainable broadcaster alias & local call-sign dictionary.
  /// Keys and values are normalized at lookup time via [normalize].
  static const Map<String, List<String>> broadcasterAliases = {
    // US Broadcast & Local Call Signs
    'nbc': [
      'nbc',
      'wmaq',
      'kxas',
      'wnbc',
      'knbc',
      'wbts',
      'wrc',
      'peacock',
      'nbcsn',
      'nbc sports',
    ],
    'cbs': [
      'cbs',
      'wcbs',
      'kcbs',
      'wbbm',
      'ktvt',
      'wbz',
      'wusa',
      'paramount',
      'paramount+',
      'cbs sports',
    ],
    'abc': [
      'abc',
      'wabc',
      'kabc',
      'wls',
      'wfaa',
      'wcvb',
      'wjla',
      'espn',
      'espn+',
    ],
    'fox': [
      'fox',
      'wnyw',
      'kttv',
      'wfld',
      'kdfw',
      'wfxp',
      'wttg',
      'fs1',
      'fs2',
      'fox sports',
      'fox soccer',
    ],
    'espn / tnt / prime': [
      'espn',
      'espn2',
      'tnt',
      'tbs',
      'trutv',
      'nfl network',
      'nba tv',
      'prime video',
      'tnf',
    ],
    'espn': [
      'espn',
      'espn2',
      'espnu',
      'espn news',
      'espnews',
      'espn+',
    ],
    'espn+': ['espn+', 'espn plus'],
    'peacock': ['peacock', 'peacock sports'],
    'usa network': ['usa network', 'usa net', 'usa'],
    'tnt': ['tnt', 'tnt sports'],
    'tbs': ['tbs'],
    'trutv': ['trutv', 'tru tv'],
    'nfl network': ['nfl network', 'nfl net', 'nfl'],
    'redzone': ['redzone', 'red zone', 'nfl redzone'],
    'nba tv': ['nba tv', 'nbatv'],
    'mlb network': ['mlb network', 'mlbn'],
    'nhl network': ['nhl network', 'nhln'],
    'msg': ['msg', 'msg sportsnet', 'msg2'],
    'yes': ['yes network'],
    'nesn': ['nesn'],
    'prime video': ['prime video', 'amazon prime', 'tnf'],
    'apple tv': ['apple tv', 'mls season pass'],
    'fubo': ['fubo', 'fubo sports'],

    // UK & Global Sports
    'uk / global sports': [
      'sky sports',
      'sky sp',
      'sspl',
      'tnt sports',
      'bt sport',
      'supersport',
      'willow',
      'star sports',
      'dazn',
      'bein',
      'tnt',
    ],
    'sky sports': ['sky sports', 'sky sp', 'sspl', 'sky sport'],
    'sky sport nz': ['sky sport nz', 'sky sport'],
    'tnt sports': ['tnt sports', 'bt sport', 'tnt sp'],
    'eurosport': ['eurosport', 'euro sport'],

    // India & South Asia
    'star sports': ['star sports', 'star sp', 'star sport'],
    'sony ten': [
      'sony ten',
      'ten sports',
      'ten 1',
      'ten 2',
      'ten 3',
      'ten 5',
      'sony sports ten',
    ],
    'sony sports': [
      'sony sports',
      'sony sp',
      'sony ten',
      'sony six',
      'sony liv',
      'sonyliv',
    ],
    'jio cinema': [
      'jio cinema',
      'jiocinema',
      'jio sports',
      'sports18',
      'sports 18',
    ],
    'fancode': ['fancode', 'fan code'],
    'willow': ['willow', 'willow tv', 'willow xtra'],
    'ptv sports': ['ptv sports', 'ptv sp'],
    'astro cricket': ['astro cricket', 'astro supersport'],

    // Australia / Global / Canada
    'fox cricket': ['fox cricket', 'fox sports'],
    'seven': ['seven', 'channel 7', '7mate', '7two', '7plus'],
    'kayo': ['kayo', 'kayo sports'],
    'bein sports': ['bein sports', 'bein sport', 'bein', 'be in sports'],
    'dazn': ['dazn'],
    'super sport': ['super sport', 'supersport', 'sspl', 'dstv'],
    'tsn': ['tsn', 'tsn1', 'tsn2', 'tsn3', 'tsn4', 'tsn5'],
    'sportsnet': [
      'sportsnet',
      'sn one',
      'sn world',
      'sn 360',
      'sn east',
      'sn west',
      'sn ontario',
      'sn pacific',
    ],
  };

  /// Stale/placeholder EPG titles that should trigger Layer 2 fallback.
  static const Set<String> _placeholderEpgValues = {
    '',
    'live broadcast',
    'no information',
    'no info',
    'no epg',
    'no program',
    'no programme',
    'no data',
    'scheduled guide',
    'information unavailable',
    'not available',
    'n a',
    'na',
    'tbd',
    'tba',
    'unknown',
    'offline',
    'coming soon',
  };

  static const Set<String> _teamStopWords = {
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
    'los',
    'new',
    'san',
    'las',
    'bay',
    'north',
    'south',
    'east',
    'west',
  };

  /// Extracts stream quality tier & display badge before stripping tags.
  /// Order: `4K / UHD` (4) -> `FHD` (3) -> `HD` (2) -> `SD` (1) -> none (0).
  static ({int rank, String tag}) extractQuality(String raw) {
    final lower = raw.toLowerCase();
    if (_q4kRe.hasMatch(lower)) {
      return (rank: 4, tag: '4K');
    }
    if (_qFhdRe.hasMatch(lower)) {
      return (rank: 3, tag: 'FHD');
    }
    if (_qHdRe.hasMatch(lower)) {
      return (rank: 2, tag: 'HD');
    }
    if (_qSdRe.hasMatch(lower)) {
      return (rank: 1, tag: 'SD');
    }
    return (rank: 0, tag: '');
  }

  /// Normalizes a channel title, broadcaster name, event title, or group label:
  /// - Lowercases everything.
  /// - Converts `+` to ` plus ` so `ESPN+` / `Paramount+` remain distinct.
  /// - Strips leading region/country prefixes (`us:`, `uk |`, `[us]`, `(uk)`).
  /// - Strips quality/codec/frame-rate tags (`4k`, `uhd`, `fhd`, `hd`, `sd`,
  ///   `hevc`, `h265`, `h.264`, `60fps`, `50fps`, `raw`, `vip`, `backup`).
  /// - Strips punctuation and collapses whitespace.
  static String normalize(String raw) {
    if (raw.isEmpty) return '';
    var s = raw.toLowerCase().trim();
    if (s.isEmpty) return '';
    s = s.replaceAll('+', ' plus ');
    // Repeatedly strip leading region/country prefixes
    var prev = '';
    while (prev != s) {
      prev = s;
      s = s.replaceFirst(_leadingRegionPrefixRe, '');
    }
    // Strip bracketed quality/region tags anywhere in the label
    s = s.replaceAll(_bracketedTagRe, ' ');
    // Strip standalone quality/codec/fps/feed tags
    s = s.replaceAll(_qualityCodecTagRe, ' ');
    // Strip punctuation and collapse whitespace
    s = s.replaceAll(_nonAlnumRe, ' ').replaceAll(_multiSpaceRe, ' ').trim();
    return s;
  }

  /// Exact word-boundary phrase check on already-[normalize]d strings.
  /// Avoids per-channel regex compilation/backtracking across 10k+ channels.
  static bool containsTokenPhrase(String normHaystack, String normNeedle) {
    if (normHaystack.isEmpty || normNeedle.isEmpty) return false;
    return ' $normHaystack '.contains(' $normNeedle ');
  }

  /// Returns true when the channel's EPG title is empty or a stale placeholder.
  static bool isStaleOrEmptyEpg(String rawEpgTitle) {
    final norm = normalize(rawEpgTitle);
    return _placeholderEpgValues.contains(norm);
  }

  /// Returns true when a `group-title` looks like a VOD movie/series bucket
  /// rather than a live TV broadcast group.
  static bool isVodLikeGroup(String rawGroup) {
    final norm = normalize(rawGroup);
    if (norm.isEmpty) return false;
    if (containsTokenPhrase(norm, 'live') ||
        containsTokenPhrase(norm, 'ppv') ||
        containsTokenPhrase(norm, 'sports') ||
        containsTokenPhrase(norm, 'sport')) {
      return false;
    }
    const vodTokens = [
      'vod',
      'movies',
      'movie',
      'series',
      'tv shows',
      'cinema',
      'film',
      'boxset',
      'box sets',
      'netflix',
      'hulu',
      'prime movies',
      'kids movies',
      'anime series',
    ];
    for (final tok in vodTokens) {
      if (containsTokenPhrase(norm, tok)) return true;
    }
    return false;
  }

  /// Returns true when the channel belongs to a broad priority live group:
  /// `US Local`, `USA`, `Entertainment`, `Sports`, `PPV`, or `Live Events`.
  static bool isPrioritySportsGroup(String normGroup) {
    if (normGroup.isEmpty) return false;
    const priorityPhrases = [
      'ppv',
      'pay per view',
      'live event',
      'live events',
      'matchday',
      'special event',
      'special events',
      'events',
      'event',
      'sports',
      'sport',
      'us local',
      'usa local',
      'us locals',
      'usa locals',
      'local channels',
      'locals',
      'local',
      'usa',
      'us entertainment',
      'entertainment',
      'cricket',
      'football',
      'soccer',
      'nba',
      'nfl',
      'mlb',
      'nhl',
      'ufc',
      'mma',
      'f1',
      'tennis',
      'boxing',
      'motorsport',
    ];
    for (final p in priorityPhrases) {
      if (containsTokenPhrase(normGroup, p)) return true;
    }
    return false;
  }

  /// Resolves a broadcaster name or call sign (e.g., `"NBC 5 (WMAQ)"`,
  /// `"CBS Sports"`, `"FS1"`, `"BT Sport"`) into a stable lowercase
  /// `broadcasterKey` (e.g., `"nbc"`, `"cbs"`, `"fox"`, `"tnt sports"`)
  /// for Verified Match memory lookup and pinning.
  static String canonicalBroadcasterKey(String rawNetwork) {
    final norm = normalize(rawNetwork);
    if (norm.isEmpty) return '';
    // Direct key hit first (skip broad bundle keys)
    for (final entry in broadcasterAliases.entries) {
      if (entry.key.contains('/')) continue;
      final normKey = normalize(entry.key);
      if (norm == normKey) return normKey;
    }
    // Root key hit (e.g. "sky sports premier league" -> "sky sports")
    for (final entry in broadcasterAliases.entries) {
      if (entry.key.contains('/')) continue;
      final normKey = normalize(entry.key);
      if (normKey.length >= 3 && containsTokenPhrase(norm, normKey)) {
        return normKey;
      }
    }
    // Call-sign / alias hit (e.g. "wmaq" -> "nbc", "bt sport" -> "tnt sports")
    for (final entry in broadcasterAliases.entries) {
      if (entry.key.contains('/')) continue;
      final normKey = normalize(entry.key);
      for (final val in entry.value) {
        final nv = normalize(val);
        if (nv.length >= 3 && containsTokenPhrase(norm, nv)) {
          return normKey;
        }
      }
    }
    return norm;
  }

  /// Guards short broadcaster aliases from matching news/business channels
  /// (e.g., `FOX News` or `Sky News` for an NBA/EPL game).
  static bool _isNewsFalsePositive(String normName) {
    const newsPhrases = [
      'fox news',
      'fox business',
      'sky news',
      'nbc news',
      'cbs news',
      'abc news',
      'msnbc',
      'cnbc',
    ];
    for (final p in newsPhrases) {
      if (containsTokenPhrase(normName, p)) return true;
    }
    return false;
  }

  /// Expands a broadcaster name into normalized word-boundary aliases using
  /// [broadcasterAliases], including US/UK/IN local call signs.
  static List<String> expandBroadcasterAliases(String rawNetwork) {
    final norm = normalize(rawNetwork);
    if (norm.isEmpty || norm.length < 2) return const [];
    final out = <String>{norm};

    // Direct dictionary hit
    for (final entry in broadcasterAliases.entries) {
      final normKey = normalize(entry.key);
      if (norm == normKey) {
        for (final v in entry.value) {
          final nv = normalize(v);
          if (nv.length >= 2) out.add(nv);
        }
        return out.toList();
      }
    }

    // Root network match (e.g., "CBS Sports Network" -> "cbs" aliases,
    // "Sky Sports Premier League" -> "sky sports" aliases)
    for (final entry in broadcasterAliases.entries) {
      final normKey = normalize(entry.key);
      if (normKey.length >= 3 && containsTokenPhrase(norm, normKey)) {
        for (final v in entry.value) {
          final nv = normalize(v);
          if (nv.length >= 2) out.add(nv);
        }
      }
    }
    return out.toList();
  }

  /// Builds normalized search/match aliases for a team name.
  static List<String> buildTeamAliases(String teamName) {
    final norm = normalize(teamName);
    if (norm.isEmpty) return const [];
    final aliases = <String>{norm};
    for (final part in norm.split(' ')) {
      if (part.length >= 3 && !_teamStopWords.contains(part)) {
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
    } else if (norm.contains('new york knicks')) {
      aliases.add('knicks');
    } else if (norm.contains('san antonio spurs')) {
      aliases.add('spurs');
    }
    return aliases.toList();
  }

  /// Returns a sanitized display label for a provider name (never legacy `FLOX`).
  static String sanitizeProviderLabel(String rawProvider) {
    final trimmed = rawProvider.trim();
    if (trimmed.isEmpty) return 'IPTV';
    final upper = trimmed.toUpperCase();
    if (upper == 'FLOX' || upper == 'FLOX IPTV' || upper == 'FLOXTV') {
      return 'OmiaTV IPTV';
    }
    return trimmed;
  }

  /// Extracts distinctive SQLite LIKE keywords for fast pre-filtering across
  /// all active IPTV providers.
  static List<String> buildSearchKeywords({
    required String homeTeam,
    required String awayTeam,
    required List<String> networks,
    required List<String> leagueAliases,
    int maxKeywords = 24,
  }) {
    final out = <String>{};
    void add(String raw) {
      final n = normalize(raw);
      if (n.length >= 3 && !_teamStopWords.contains(n)) {
        out.add(n);
      }
    }

    // Prioritize team names & distinctive words first
    add(homeTeam);
    add(awayTeam);
    for (final a in buildTeamAliases(homeTeam)) {
      add(a);
    }
    for (final a in buildTeamAliases(awayTeam)) {
      add(a);
    }
    // Then expanded broadcaster aliases & local call signs
    for (final net in networks) {
      for (final alias in expandBroadcasterAliases(net)) {
        if (alias.length >= 3) {
          out.add(alias);
        }
      }
    }
    // Finally league aliases
    for (final la in leagueAliases) {
      add(la);
    }
    return out.take(maxKeywords).toList();
  }
}

/// Pure-Dart isolate payload for `compute(matchAndRankSportsChannels, payload)`.
/// Uses only primitive maps/lists/strings/ints/bools for safe isolate transfer.
List<Map<String, Object?>> matchAndRankSportsChannels(
  Map<String, Object?> payload,
) {
  final homeTeam = (payload['homeTeam'] ?? '').toString();
  final awayTeam = (payload['awayTeam'] ?? '').toString();
  final league = (payload['league'] ?? '').toString();
  final directChannelId = (payload['directChannelId'] ?? '').toString().trim();
  final primaryNetworks = (payload['primaryNetworks'] as List? ?? const [])
      .map((e) => e.toString())
      .toList();
  final fallbackNetworks = (payload['fallbackNetworks'] as List? ?? const [])
      .map((e) => e.toString())
      .toList();
  final leagueAliases = (payload['leagueAliases'] as List? ?? const [])
      .map((e) => SportsChannelMatcher.normalize(e.toString()))
      .where((e) => e.length >= 2)
      .toSet();
  final countryCodes = (payload['countryCodes'] as List? ?? const [])
      .map((e) => e.toString().trim().toLowerCase())
      .where((e) => e.isNotEmpty && e != 'all')
      .toSet();
  final maxResults = (payload['maxResults'] as int?) ?? 40;
  final rawVerifiedMatches = payload['verifiedMatches'];
  final verifiedMatches = <String, Map<String, Object?>>{};
  if (rawVerifiedMatches is Map) {
    rawVerifiedMatches.forEach((k, v) {
      final key = SportsChannelMatcher.canonicalBroadcasterKey(k.toString());
      if (key.isNotEmpty && v is Map) {
        verifiedMatches[key] = {
          'channelId': (v['channelId'] ?? '').toString().trim(),
          'providerName': SportsChannelMatcher.sanitizeProviderLabel(
            (v['providerName'] ?? '').toString(),
          ).toLowerCase(),
          'channelTitle': SportsChannelMatcher.normalize(
            (v['channelTitle'] ?? '').toString(),
          ),
        };
      }
    });
  }
  final defaultBroadcasterKey = primaryNetworks.isNotEmpty
      ? SportsChannelMatcher.canonicalBroadcasterKey(primaryNetworks.first)
      : '';
  final candidates =
      (payload['candidates'] as List? ?? const []).cast<Map<String, Object?>>();

  final normHomeFull = SportsChannelMatcher.normalize(homeTeam);
  final normAwayFull = SportsChannelMatcher.normalize(awayTeam);
  final homeAliases = SportsChannelMatcher.buildTeamAliases(homeTeam)
      .where((a) => a.length >= 3)
      .toList();
  final awayAliases = SportsChannelMatcher.buildTeamAliases(awayTeam)
      .where((a) => a.length >= 3)
      .toList();

  // Build normalized alias sets for primary and fallback broadcasters
  final primaryAliasMap = <String, String>{};
  for (final net in primaryNetworks) {
    for (final alias in SportsChannelMatcher.expandBroadcasterAliases(net)) {
      primaryAliasMap.putIfAbsent(alias, () => net);
    }
  }
  final fallbackAliasMap = <String, String>{};
  for (final net in fallbackNetworks) {
    for (final alias in SportsChannelMatcher.expandBroadcasterAliases(net)) {
      if (!primaryAliasMap.containsKey(alias)) {
        fallbackAliasMap.putIfAbsent(alias, () => net);
      }
    }
  }

  final rawMatches = <Map<String, Object?>>[];

  for (final c in candidates) {
    final id = (c['id'] ?? '').toString();
    final name = (c['name'] ?? '').toString();
    final group = (c['group'] ?? '').toString();
    final sourceName = (c['sourceName'] ?? '').toString();
    final streamUrl = (c['streamUrl'] ?? '').toString().trim();
    final rawEpgTitle = (c['epgTitle'] ?? '').toString().trim();
    final rawEpgDesc = (c['epgDesc'] ?? '').toString().trim();

    if (SportsChannelMatcher.isVodLikeGroup(group)) continue;

    final quality = SportsChannelMatcher.extractQuality(name);
    final normName = SportsChannelMatcher.normalize(name);
    final normGroup = SportsChannelMatcher.normalize(group);
    final isPriorityGroup =
        SportsChannelMatcher.isPrioritySportsGroup(normGroup);

    final epgIsStale = SportsChannelMatcher.isStaleOrEmptyEpg(rawEpgTitle);
    final normEpg = epgIsStale
        ? ''
        : SportsChannelMatcher.normalize('$rawEpgTitle $rawEpgDesc');

    final reachable = streamUrl.isNotEmpty &&
        (streamUrl.startsWith('http://') || streamUrl.startsWith('https://'));

    final isDirectId =
        directChannelId.isNotEmpty && id == directChannelId;
    final normProvider =
        SportsChannelMatcher.sanitizeProviderLabel(sourceName).toLowerCase();

    // Check saved Verified Match memory first (pins matching channel at #1)
    String verifiedBroadcasterKey = '';
    if (verifiedMatches.isNotEmpty) {
      for (final vm in verifiedMatches.entries) {
        final savedId = (vm.value['channelId'] ?? '').toString();
        final savedProv = (vm.value['providerName'] ?? '').toString();
        final savedTitle = (vm.value['channelTitle'] ?? '').toString();
        final idMatch = savedId.isNotEmpty && id == savedId;
        final titleProvMatch = savedTitle.isNotEmpty &&
            savedProv == normProvider &&
            normName == savedTitle;
        if (idMatch || titleProvMatch) {
          verifiedBroadcasterKey = vm.key;
          break;
        }
      }
    }
    final isVerifiedMatch = verifiedBroadcasterKey.isNotEmpty;

    // --- Layer 1: Exact Event / Team Match in Active EPG or Channel Title ---
    bool homeInEpg = false;
    bool awayInEpg = false;
    bool homeInTitle = false;
    bool awayInTitle = false;
    bool fullEventInEpg = false;
    bool fullEventInTitle = false;

    if (normHomeFull.length >= 3) {
      homeInEpg = SportsChannelMatcher.containsTokenPhrase(normEpg, normHomeFull);
      homeInTitle =
          SportsChannelMatcher.containsTokenPhrase(normName, normHomeFull);
    }
    if (normAwayFull.length >= 3) {
      awayInEpg = SportsChannelMatcher.containsTokenPhrase(normEpg, normAwayFull);
      awayInTitle =
          SportsChannelMatcher.containsTokenPhrase(normName, normAwayFull);
    }
    if (!homeInEpg && normEpg.isNotEmpty) {
      homeInEpg = homeAliases.any(
        (a) => a.length >= 4 && SportsChannelMatcher.containsTokenPhrase(normEpg, a),
      );
    }
    if (!awayInEpg && normEpg.isNotEmpty) {
      awayInEpg = awayAliases.any(
        (a) => a.length >= 4 && SportsChannelMatcher.containsTokenPhrase(normEpg, a),
      );
    }
    if (!homeInTitle) {
      homeInTitle = homeAliases.any(
        (a) => a.length >= 4 && SportsChannelMatcher.containsTokenPhrase(normName, a),
      );
    }
    if (!awayInTitle) {
      awayInTitle = awayAliases.any(
        (a) => a.length >= 4 && SportsChannelMatcher.containsTokenPhrase(normName, a),
      );
    }

    if (homeInEpg && awayInEpg) fullEventInEpg = true;
    if (homeInTitle && awayInTitle) fullEventInTitle = true;

    final anyTeamInEpg = homeInEpg || awayInEpg;
    final anyTeamInTitle = homeInTitle || awayInTitle;

    // Check league alias in active EPG (Layer 1 secondary signal)
    bool leagueInEpg = false;
    if (normEpg.isNotEmpty) {
      for (final la in leagueAliases) {
        if (la.length >= 3 && SportsChannelMatcher.containsTokenPhrase(normEpg, la)) {
          leagueInEpg = true;
          break;
        }
      }
    }

    // --- Layer 2: Broadcaster Alias & League Fallback against Title & Group ---
    final skipBroadcasterForNews =
        SportsChannelMatcher._isNewsFalsePositive(normName);

    String matchedPrimaryNet = '';
    String matchedFallbackNet = '';
    if (!skipBroadcasterForNews) {
      for (final entry in primaryAliasMap.entries) {
        if (SportsChannelMatcher.containsTokenPhrase(normName, entry.key)) {
          matchedPrimaryNet = entry.value;
          break;
        }
      }
      if (matchedPrimaryNet.isEmpty) {
        for (final entry in fallbackAliasMap.entries) {
          if (SportsChannelMatcher.containsTokenPhrase(normName, entry.key)) {
            matchedFallbackNet = entry.value;
            break;
          }
        }
      }
      // Also check group title for broadcaster alias when channel name is generic (e.g. "Feed 1")
      if (matchedPrimaryNet.isEmpty && matchedFallbackNet.isEmpty) {
        for (final entry in primaryAliasMap.entries) {
          if (entry.key.length >= 3 &&
              SportsChannelMatcher.containsTokenPhrase(normGroup, entry.key)) {
            matchedPrimaryNet = entry.value;
            break;
          }
        }
      }
    }

    bool leagueInTitleOrGroup = false;
    if (!skipBroadcasterForNews) {
      for (final la in leagueAliases) {
        if (la.length >= 3 &&
            (SportsChannelMatcher.containsTokenPhrase(normName, la) ||
                SportsChannelMatcher.containsTokenPhrase(normGroup, la))) {
          leagueInTitleOrGroup = true;
          break;
        }
      }
    }

    // Require a meaningful match
    final hasAnySignal = isVerifiedMatch ||
        isDirectId ||
        fullEventInEpg ||
        fullEventInTitle ||
        anyTeamInEpg ||
        anyTeamInTitle ||
        matchedPrimaryNet.isNotEmpty ||
        matchedFallbackNet.isNotEmpty ||
        (leagueInEpg && isPriorityGroup) ||
        (leagueInTitleOrGroup && isPriorityGroup);

    if (!hasAnySignal) continue;

    // --- Exact Ranking Tier (per spec) ---
    // Tier 0: Saved Verified Match for the fixture's broadcasterKey (pinned #1)
    // Tier 1: Exact event / team name matched in channel title or active EPG
    // Tier 2: Matched broadcaster alias inside US Local, USA, Entertainment, Sports, PPV, or Live Events
    // Tier 3: Other matched broadcaster alias / league feed
    // Tier 4: Unreachable stream URL
    final int tier;
    final String badgeTag;
    final String reason;
    final bool epgMatched =
        fullEventInEpg || anyTeamInEpg || (leagueInEpg && isPriorityGroup);

    int subScore = 0;
    if (!reachable) {
      tier = 4;
      badgeTag = 'Unverified';
      reason = 'Stream URL unavailable';
    } else if (isVerifiedMatch) {
      tier = 0;
      badgeTag = 'Verified';
      reason = 'Verified match for ${verifiedBroadcasterKey.toUpperCase()}';
      subScore = 120;
    } else if (isDirectId ||
        fullEventInEpg ||
        fullEventInTitle ||
        anyTeamInEpg ||
        anyTeamInTitle) {
      tier = 1;
      if (fullEventInEpg || isDirectId) {
        badgeTag = 'EPG Match';
        reason = isDirectId ? 'Direct EPG channel match' : 'Active EPG event match';
        subScore = 100;
      } else if (fullEventInTitle) {
        badgeTag = 'Event Match';
        reason = 'Exact event in channel title';
        subScore = 90;
      } else if (anyTeamInEpg) {
        badgeTag = 'EPG Match';
        reason = 'Team matched in active EPG';
        subScore = 75;
      } else {
        badgeTag = 'Event Match';
        reason = 'Team matched in channel title';
        subScore = 65;
      }
      if (isPriorityGroup) subScore += 8;
      if (matchedPrimaryNet.isNotEmpty) subScore += 6;
    } else if ((matchedPrimaryNet.isNotEmpty || matchedFallbackNet.isNotEmpty) &&
        isPriorityGroup) {
      tier = 2;
      badgeTag = 'Broadcaster';
      if (matchedPrimaryNet.isNotEmpty) {
        reason = 'Broadcaster ($matchedPrimaryNet) in priority group';
        subScore = 60;
      } else {
        reason = 'Broadcaster ($matchedFallbackNet) in priority group';
        subScore = 40;
      }
    } else if (leagueInEpg && isPriorityGroup) {
      tier = 2;
      badgeTag = 'EPG Match';
      reason = '$league matched in active EPG';
      subScore = 38;
    } else {
      tier = 3;
      badgeTag = 'Broadcaster';
      if (matchedPrimaryNet.isNotEmpty) {
        reason = 'Broadcaster ($matchedPrimaryNet)';
        subScore = 30;
      } else if (matchedFallbackNet.isNotEmpty) {
        reason = 'Broadcaster ($matchedFallbackNet)';
        subScore = 20;
      } else {
        reason = '$league sports feed';
        subScore = 15;
      }
    }

    // Small country prefix alignment tie-breaker (does not override tier/quality)
    int countryBonus = 0;
    if (countryCodes.isNotEmpty) {
      final rawCombined = '$name $group'.toLowerCase();
      for (final code in countryCodes) {
        final countryRe = RegExp(
          '(?:^|\\s|\\[|\\()${RegExp.escape(code)}(?:\\s*[\\|:\\-]|\\]|\\)|\\b)',
        );
        if (countryRe.hasMatch(rawCombined)) {
          countryBonus = 5;
          break;
        }
      }
    }

    final resolvedBroadcasterKey = isVerifiedMatch
        ? verifiedBroadcasterKey
        : (matchedPrimaryNet.isNotEmpty
            ? SportsChannelMatcher.canonicalBroadcasterKey(matchedPrimaryNet)
            : (matchedFallbackNet.isNotEmpty
                ? SportsChannelMatcher.canonicalBroadcasterKey(matchedFallbackNet)
                : defaultBroadcasterKey));

    rawMatches.add({
      'id': id,
      'sourceName': sourceName,
      'normProvider': normProvider,
      'normName': normName,
      'streamUrl': streamUrl.toLowerCase(),
      'epgTitle': epgIsStale ? '' : rawEpgTitle,
      'epgMatched': epgMatched,
      'reachable': reachable,
      'tier': tier,
      'subScore': subScore,
      'countryBonus': countryBonus,
      'qualityRank': quality.rank,
      'qualityTag': quality.tag,
      'isPriorityGroup': isPriorityGroup,
      'isVerifiedMatch': isVerifiedMatch,
      'matchedBroadcasterKey': resolvedBroadcasterKey,
      'badgeTag': badgeTag,
      'reason': reason,
      'score': (4 - tier) * 100 + subScore + quality.rank * 5 + countryBonus,
    });
  }

  // Sort strictly:
  // 1. Tier (Exact event/team -> Broadcaster in priority group -> Other)
  // 2. Sub-priority within tier (e.g. both teams > single team, primary > fallback)
  // 3. Stream quality tag (4K/UHD -> FHD -> HD -> SD -> unknown)
  // 4. Country bonus tie-breaker & stable name order
  rawMatches.sort((a, b) {
    final tierCmp = (a['tier'] as int).compareTo(b['tier'] as int);
    if (tierCmp != 0) return tierCmp;
    final subCmp = (b['subScore'] as int).compareTo(a['subScore'] as int);
    if (subCmp != 0) return subCmp;
    final qCmp = (b['qualityRank'] as int).compareTo(a['qualityRank'] as int);
    if (qCmp != 0) return qCmp;
    final cCmp = (b['countryBonus'] as int).compareTo(a['countryBonus'] as int);
    if (cCmp != 0) return cCmp;
    final pCmp = (a['normProvider'] as String).compareTo(b['normProvider'] as String);
    if (pCmp != 0) return pCmp;
    return (a['normName'] as String).compareTo(b['normName'] as String);
  });

  // Deduplicate identical entries from the same provider while keeping
  // separate provider feeds visible.
  final seenProviderNameQuality = <String>{};
  final seenProviderUrl = <String>{};
  final deduped = <Map<String, Object?>>[];
  for (final m in rawMatches) {
    final prov = m['normProvider'] as String;
    final nName = m['normName'] as String;
    final qTag = m['qualityTag'] as String;
    final url = m['streamUrl'] as String;

    final nameKey = '$prov|$nName|$qTag';
    final urlKey = url.isNotEmpty ? '$prov|$url' : '';
    if (!seenProviderNameQuality.add(nameKey)) continue;
    if (urlKey.isNotEmpty && !seenProviderUrl.add(urlKey)) continue;

    deduped.add(m);
    if (deduped.length >= maxResults) break;
  }

  return deduped;
}
