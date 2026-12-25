/// Canonical 4-category media classification shared across Home, Discover,
/// Search, and Watchlist.
enum FloxMediaCategory {
  all,
  movies,
  series,
  soap,
  shows,
}

extension FloxMediaCategoryExt on FloxMediaCategory {
  String get label => switch (this) {
        FloxMediaCategory.all => 'All',
        FloxMediaCategory.movies => 'Movies',
        FloxMediaCategory.series => 'Series',
        FloxMediaCategory.soap => 'Soap',
        FloxMediaCategory.shows => 'Shows',
      };

  String get cardBadge => switch (this) {
        FloxMediaCategory.all => 'All',
        FloxMediaCategory.movies => 'Movie',
        FloxMediaCategory.series => 'Series',
        FloxMediaCategory.soap => 'Soap',
        FloxMediaCategory.shows => 'Show',
      };

  String get storageKey => switch (this) {
        FloxMediaCategory.all => 'all',
        FloxMediaCategory.movies => 'movie',
        FloxMediaCategory.series => 'series',
        FloxMediaCategory.soap => 'soap',
        FloxMediaCategory.shows => 'shows',
      };

  bool get isTv =>
      this == FloxMediaCategory.series ||
      this == FloxMediaCategory.soap ||
      this == FloxMediaCategory.shows;

  /// Canonical mediaType string passed to `FloxDetailsScreen` ('movie' or 'series').
  String get detailsMediaType => isTv ? 'series' : 'movie';
}

class FloxMediaTaxonomy {
  FloxMediaTaxonomy._();

  static const String soapGenreId = '10766';
  static const String realityGenreId = '10764';
  static const String talkGenreId = '10767';
  static const String showsGenreQuery = '10764|10767';
  static const String unscriptedExcludedGenres = '10764,10766,10767';
  static const String soapWithRegionalDramaQuery = '10766|18';

  static const Set<String> regionalSoapLanguages = {
    'hi',
    'ta',
    'te',
    'kn',
    'ml',
    'bn',
    'mr',
    'gu',
    'pa',
  };

  static const Set<String> regionalSoapCountries = {
    'IN',
    'PK',
    'BD',
    'TR',
    'KR',
    'PH',
    'MX',
    'BR',
    'CO',
  };

  static FloxMediaCategory fromStorageKey(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'movie':
      case 'movies':
        return FloxMediaCategory.movies;
      case 'series':
      case 'tv':
      case 'tv_series':
        return FloxMediaCategory.series;
      case 'soap':
      case 'soaps':
      case 'telenovela':
        return FloxMediaCategory.soap;
      case 'show':
      case 'shows':
      case 'reality':
        return FloxMediaCategory.shows;
      default:
        return FloxMediaCategory.all;
    }
  }

  /// Classifies a title into `movies`, `series`, `soap`, or `shows` based on
  /// its raw media type, TMDB genre IDs / genre names, and title heuristics.
  static FloxMediaCategory classify({
    required String mediaType,
    List<dynamic> genreIds = const [],
    List<String> genreNames = const [],
    String title = '',
  }) {
    final normType = mediaType.trim().toLowerCase();
    if (normType == 'movie' || normType == 'movies') {
      return FloxMediaCategory.movies;
    }
    if (normType == 'soap') return FloxMediaCategory.soap;
    if (normType == 'shows' || normType == 'show') {
      return FloxMediaCategory.shows;
    }

    final idSet = <int>{};
    for (final g in genreIds) {
      if (g is int) {
        idSet.add(g);
      } else {
        final parsed = int.tryParse(g.toString().trim());
        if (parsed != null) idSet.add(parsed);
      }
    }

    final lowerGenres =
        genreNames.map((g) => g.trim().toLowerCase()).toList(growable: false);

    if (idSet.contains(10766) ||
        lowerGenres.any((g) => g.contains('soap') || g.contains('telenovela'))) {
      return FloxMediaCategory.soap;
    }

    if (idSet.contains(10764) ||
        idSet.contains(10767) ||
        lowerGenres.any((g) =>
            g.contains('reality') ||
            g.contains('talk') ||
            g.contains('game show') ||
            g.contains('variety'))) {
      return FloxMediaCategory.shows;
    }

    final lowerTitle = title.trim().toLowerCase();
    if (_looksLikeRealityOrTalkShow(lowerTitle)) {
      return FloxMediaCategory.shows;
    }

    return FloxMediaCategory.series;
  }

  static bool _looksLikeRealityOrTalkShow(String lowerTitle) {
    if (lowerTitle.isEmpty) return false;
    const markers = <String>[
      'bigg boss',
      'big boss',
      'big brother',
      'koffee with karan',
      'indian idol',
      'kaun banega crorepati',
      'masterchef',
      'roadies',
      'splitsvilla',
      'shark tank',
      'the kapil sharma show',
      'kapil sharma',
      'khatron ke khiladi',
      'jhalak dikhhla jaa',
      'dance india dance',
      'sa re ga ma pa',
      'american idol',
      'the voice',
      'survivor',
      'got talent',
      'love island',
      'bachelor',
      'bachelorette',
      'the tonight show',
      'late show',
      'jimmy kimmel',
    ];
    for (final m in markers) {
      if (lowerTitle.contains(m)) return true;
    }
    return false;
  }

  /// Normalizes compound queries (e.g. `bigboss` -> `Bigg Boss`) so TMDB and
  /// addon searches return all reality show editions cleanly.
  static List<String> expandSearchQueryVariants(String rawQuery) {
    final trimmed = rawQuery.trim();
    if (trimmed.isEmpty) return const [];
    final variants = <String>[trimmed];
    final compact = trimmed.toLowerCase().replaceAll(RegExp(r'[\s_\-]+'), '');

    const knownAliases = <String, List<String>>{
      'bigboss': ['Bigg Boss', 'Big Boss'],
      'biggboss': ['Bigg Boss'],
      'bigbrother': ['Big Brother'],
      'koffeewithkaran': ['Koffee with Karan'],
      'kapilsharma': ['The Kapil Sharma Show', 'Kapil Sharma'],
      'khatronkekhiladi': ['Khatron Ke Khiladi'],
      'kaunbanegacrorepati': ['Kaun Banega Crorepati'],
      'indianidol': ['Indian Idol'],
      'masterchef': ['MasterChef'],
      'sharktank': ['Shark Tank'],
      'saregamapa': ['Sa Re Ga Ma Pa'],
      'splitsvilla': ['Splitsvilla'],
      'roadies': ['MTV Roadies', 'Roadies'],
      'loveisland': ['Love Island'],
      'gotttalent': ["Got Talent"],
      'gottalent': ["Got Talent"],
    };

    final mapped = knownAliases[compact];
    if (mapped != null) {
      for (final m in mapped) {
        if (!variants.any((v) => v.toLowerCase() == m.toLowerCase())) {
          variants.add(m);
        }
      }
    } else if (trimmed.contains(' ') == false && trimmed.length >= 6) {
      // Split camelCase / compound words if user typed e.g. "BigBoss"
      final spaced = trimmed
          .replaceAllMapped(
              RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
          .trim();
      if (spaced.toLowerCase() != trimmed.toLowerCase() &&
          !variants.any((v) => v.toLowerCase() == spaced.toLowerCase())) {
        variants.add(spaced);
      }
    }
    return variants;
  }
}

class FloxCountryOption {
  final String code; // 'ALL' or ISO 3166-1 alpha-2
  final String name;
  final String continent;

  const FloxCountryOption({
    required this.code,
    required this.name,
    required this.continent,
  });
}

class FloxContinentGroup {
  final String continent;
  final List<FloxCountryOption> countries;

  const FloxContinentGroup({
    required this.continent,
    required this.countries,
  });
}

/// Continent-grouped country catalog mapped to ISO 3166-1 alpha-2 codes
/// for TMDB `with_origin_country` filtering.
class FloxCountryCatalog {
  FloxCountryCatalog._();

  static const FloxCountryOption allCountries = FloxCountryOption(
    code: 'ALL',
    name: 'All Countries',
    continent: 'All',
  );

  static const List<FloxContinentGroup> continentGroups = [
    FloxContinentGroup(
      continent: 'Asia',
      countries: [
        FloxCountryOption(code: 'IN', name: 'India', continent: 'Asia'),
        FloxCountryOption(code: 'JP', name: 'Japan', continent: 'Asia'),
        FloxCountryOption(code: 'KR', name: 'South Korea', continent: 'Asia'),
        FloxCountryOption(code: 'CN', name: 'China', continent: 'Asia'),
        FloxCountryOption(code: 'HK', name: 'Hong Kong', continent: 'Asia'),
        FloxCountryOption(code: 'TW', name: 'Taiwan', continent: 'Asia'),
        FloxCountryOption(code: 'TH', name: 'Thailand', continent: 'Asia'),
        FloxCountryOption(code: 'ID', name: 'Indonesia', continent: 'Asia'),
        FloxCountryOption(code: 'PH', name: 'Philippines', continent: 'Asia'),
        FloxCountryOption(code: 'MY', name: 'Malaysia', continent: 'Asia'),
        FloxCountryOption(code: 'SG', name: 'Singapore', continent: 'Asia'),
        FloxCountryOption(code: 'VN', name: 'Vietnam', continent: 'Asia'),
        FloxCountryOption(code: 'PK', name: 'Pakistan', continent: 'Asia'),
        FloxCountryOption(code: 'BD', name: 'Bangladesh', continent: 'Asia'),
        FloxCountryOption(code: 'LK', name: 'Sri Lanka', continent: 'Asia'),
        FloxCountryOption(code: 'NP', name: 'Nepal', continent: 'Asia'),
        FloxCountryOption(code: 'TR', name: 'Turkey', continent: 'Asia'),
        FloxCountryOption(code: 'IR', name: 'Iran', continent: 'Asia'),
        FloxCountryOption(code: 'IL', name: 'Israel', continent: 'Asia'),
        FloxCountryOption(code: 'AE', name: 'United Arab Emirates', continent: 'Asia'),
        FloxCountryOption(code: 'SA', name: 'Saudi Arabia', continent: 'Asia'),
        FloxCountryOption(code: 'KZ', name: 'Kazakhstan', continent: 'Asia'),
        FloxCountryOption(code: 'MN', name: 'Mongolia', continent: 'Asia'),
        FloxCountryOption(code: 'KH', name: 'Cambodia', continent: 'Asia'),
        FloxCountryOption(code: 'MM', name: 'Myanmar', continent: 'Asia'),
        FloxCountryOption(code: 'JO', name: 'Jordan', continent: 'Asia'),
        FloxCountryOption(code: 'LB', name: 'Lebanon', continent: 'Asia'),
        FloxCountryOption(code: 'QA', name: 'Qatar', continent: 'Asia'),
      ],
    ),
    FloxContinentGroup(
      continent: 'Europe',
      countries: [
        FloxCountryOption(code: 'GB', name: 'United Kingdom', continent: 'Europe'),
        FloxCountryOption(code: 'FR', name: 'France', continent: 'Europe'),
        FloxCountryOption(code: 'DE', name: 'Germany', continent: 'Europe'),
        FloxCountryOption(code: 'ES', name: 'Spain', continent: 'Europe'),
        FloxCountryOption(code: 'IT', name: 'Italy', continent: 'Europe'),
        FloxCountryOption(code: 'PT', name: 'Portugal', continent: 'Europe'),
        FloxCountryOption(code: 'NL', name: 'Netherlands', continent: 'Europe'),
        FloxCountryOption(code: 'BE', name: 'Belgium', continent: 'Europe'),
        FloxCountryOption(code: 'SE', name: 'Sweden', continent: 'Europe'),
        FloxCountryOption(code: 'NO', name: 'Norway', continent: 'Europe'),
        FloxCountryOption(code: 'DK', name: 'Denmark', continent: 'Europe'),
        FloxCountryOption(code: 'FI', name: 'Finland', continent: 'Europe'),
        FloxCountryOption(code: 'IS', name: 'Iceland', continent: 'Europe'),
        FloxCountryOption(code: 'IE', name: 'Ireland', continent: 'Europe'),
        FloxCountryOption(code: 'CH', name: 'Switzerland', continent: 'Europe'),
        FloxCountryOption(code: 'AT', name: 'Austria', continent: 'Europe'),
        FloxCountryOption(code: 'PL', name: 'Poland', continent: 'Europe'),
        FloxCountryOption(code: 'CZ', name: 'Czech Republic', continent: 'Europe'),
        FloxCountryOption(code: 'HU', name: 'Hungary', continent: 'Europe'),
        FloxCountryOption(code: 'RO', name: 'Romania', continent: 'Europe'),
        FloxCountryOption(code: 'GR', name: 'Greece', continent: 'Europe'),
        FloxCountryOption(code: 'RU', name: 'Russia', continent: 'Europe'),
        FloxCountryOption(code: 'UA', name: 'Ukraine', continent: 'Europe'),
        FloxCountryOption(code: 'RS', name: 'Serbia', continent: 'Europe'),
        FloxCountryOption(code: 'HR', name: 'Croatia', continent: 'Europe'),
        FloxCountryOption(code: 'BG', name: 'Bulgaria', continent: 'Europe'),
        FloxCountryOption(code: 'SK', name: 'Slovakia', continent: 'Europe'),
        FloxCountryOption(code: 'LT', name: 'Lithuania', continent: 'Europe'),
        FloxCountryOption(code: 'LV', name: 'Latvia', continent: 'Europe'),
        FloxCountryOption(code: 'EE', name: 'Estonia', continent: 'Europe'),
      ],
    ),
    FloxContinentGroup(
      continent: 'North America',
      countries: [
        FloxCountryOption(code: 'US', name: 'United States', continent: 'North America'),
        FloxCountryOption(code: 'CA', name: 'Canada', continent: 'North America'),
        FloxCountryOption(code: 'MX', name: 'Mexico', continent: 'North America'),
        FloxCountryOption(code: 'CU', name: 'Cuba', continent: 'North America'),
        FloxCountryOption(code: 'DO', name: 'Dominican Republic', continent: 'North America'),
        FloxCountryOption(code: 'PR', name: 'Puerto Rico', continent: 'North America'),
        FloxCountryOption(code: 'JM', name: 'Jamaica', continent: 'North America'),
        FloxCountryOption(code: 'CR', name: 'Costa Rica', continent: 'North America'),
        FloxCountryOption(code: 'PA', name: 'Panama', continent: 'North America'),
        FloxCountryOption(code: 'GT', name: 'Guatemala', continent: 'North America'),
      ],
    ),
    FloxContinentGroup(
      continent: 'South America',
      countries: [
        FloxCountryOption(code: 'BR', name: 'Brazil', continent: 'South America'),
        FloxCountryOption(code: 'AR', name: 'Argentina', continent: 'South America'),
        FloxCountryOption(code: 'CO', name: 'Colombia', continent: 'South America'),
        FloxCountryOption(code: 'CL', name: 'Chile', continent: 'South America'),
        FloxCountryOption(code: 'PE', name: 'Peru', continent: 'South America'),
        FloxCountryOption(code: 'VE', name: 'Venezuela', continent: 'South America'),
        FloxCountryOption(code: 'EC', name: 'Ecuador', continent: 'South America'),
        FloxCountryOption(code: 'UY', name: 'Uruguay', continent: 'South America'),
        FloxCountryOption(code: 'BO', name: 'Bolivia', continent: 'South America'),
        FloxCountryOption(code: 'PY', name: 'Paraguay', continent: 'South America'),
      ],
    ),
    FloxContinentGroup(
      continent: 'Africa',
      countries: [
        FloxCountryOption(code: 'ZA', name: 'South Africa', continent: 'Africa'),
        FloxCountryOption(code: 'NG', name: 'Nigeria', continent: 'Africa'),
        FloxCountryOption(code: 'EG', name: 'Egypt', continent: 'Africa'),
        FloxCountryOption(code: 'KE', name: 'Kenya', continent: 'Africa'),
        FloxCountryOption(code: 'MA', name: 'Morocco', continent: 'Africa'),
        FloxCountryOption(code: 'GH', name: 'Ghana', continent: 'Africa'),
        FloxCountryOption(code: 'TN', name: 'Tunisia', continent: 'Africa'),
        FloxCountryOption(code: 'DZ', name: 'Algeria', continent: 'Africa'),
        FloxCountryOption(code: 'ET', name: 'Ethiopia', continent: 'Africa'),
        FloxCountryOption(code: 'SN', name: 'Senegal', continent: 'Africa'),
        FloxCountryOption(code: 'TZ', name: 'Tanzania', continent: 'Africa'),
        FloxCountryOption(code: 'UG', name: 'Uganda', continent: 'Africa'),
      ],
    ),
    FloxContinentGroup(
      continent: 'Oceania',
      countries: [
        FloxCountryOption(code: 'AU', name: 'Australia', continent: 'Oceania'),
        FloxCountryOption(code: 'NZ', name: 'New Zealand', continent: 'Oceania'),
        FloxCountryOption(code: 'FJ', name: 'Fiji', continent: 'Oceania'),
        FloxCountryOption(code: 'PG', name: 'Papua New Guinea', continent: 'Oceania'),
      ],
    ),
  ];
}

/// Canonical genre option shared across Discover, OTT / Provider Catalogs,
/// Watchlist, and any screen offering a Genre filter.
class FloxGenreOption {
  final String id;
  final String label;
  final String movieGenreQuery;
  final String tvGenreQuery;
  final bool forceTv;
  final bool includeAdult;
  final String? tvFallbackKeyword;

  const FloxGenreOption({
    required this.id,
    required this.label,
    required this.movieGenreQuery,
    required this.tvGenreQuery,
    this.forceTv = false,
    this.includeAdult = false,
    this.tvFallbackKeyword,
  });

  bool get isAll => id == 'all';
}

/// Canonical Genre catalog matching Discover's exact Genre options.
class FloxGenres {
  FloxGenres._();

  static const FloxGenreOption all = FloxGenreOption(
    id: 'all',
    label: 'All Genres',
    movieGenreQuery: '',
    tvGenreQuery: '',
  );

  /// Canonical alphabetical genre list shared across Home, Discover, OTT Hub,
  /// Provider Catalogs, IPTV Movies, IPTV Series, Watchlist, and Search.
  static const List<FloxGenreOption> options = [
    all,
    FloxGenreOption(
      id: 'action',
      label: 'Action',
      movieGenreQuery: '28',
      tvGenreQuery: '10759',
    ),
    FloxGenreOption(
      id: 'adult',
      label: 'Adult (18+)',
      movieGenreQuery: '',
      tvGenreQuery: '',
      includeAdult: true,
    ),
    FloxGenreOption(
      id: 'adventure',
      label: 'Adventure',
      movieGenreQuery: '12',
      tvGenreQuery: '10759',
    ),
    FloxGenreOption(
      id: 'animation',
      label: 'Animation',
      movieGenreQuery: '16',
      tvGenreQuery: '16',
    ),
    FloxGenreOption(
      id: 'comedy',
      label: 'Comedy',
      movieGenreQuery: '35',
      tvGenreQuery: '35',
    ),
    FloxGenreOption(
      id: 'crime',
      label: 'Crime',
      movieGenreQuery: '80',
      tvGenreQuery: '80',
    ),
    FloxGenreOption(
      id: 'documentary',
      label: 'Documentary',
      movieGenreQuery: '99',
      tvGenreQuery: '99',
    ),
    FloxGenreOption(
      id: 'drama',
      label: 'Drama',
      movieGenreQuery: '18',
      tvGenreQuery: '18',
    ),
    FloxGenreOption(
      id: 'erotic',
      label: 'Erotic',
      movieGenreQuery: '10749',
      tvGenreQuery: '10749',
      includeAdult: true,
    ),
    FloxGenreOption(
      id: 'family',
      label: 'Family',
      movieGenreQuery: '10751',
      tvGenreQuery: '10751',
    ),
    FloxGenreOption(
      id: 'fantasy',
      label: 'Fantasy',
      movieGenreQuery: '14',
      tvGenreQuery: '10765',
    ),
    FloxGenreOption(
      id: 'history',
      label: 'History',
      movieGenreQuery: '36',
      tvGenreQuery: '99',
    ),
    FloxGenreOption(
      id: 'horror',
      label: 'Horror',
      movieGenreQuery: '27',
      tvGenreQuery: '10765|9648',
      tvFallbackKeyword: '10224',
    ),
    FloxGenreOption(
      id: 'kids',
      label: 'Kids',
      movieGenreQuery: '10751|16',
      tvGenreQuery: '10762',
    ),
    FloxGenreOption(
      id: 'music',
      label: 'Music',
      movieGenreQuery: '10402',
      tvGenreQuery: '10764',
    ),
    FloxGenreOption(
      id: 'mystery',
      label: 'Mystery',
      movieGenreQuery: '9648',
      tvGenreQuery: '9648',
    ),
    FloxGenreOption(
      id: 'reality',
      label: 'Reality',
      movieGenreQuery: '10764',
      tvGenreQuery: '10764',
      forceTv: true,
    ),
    FloxGenreOption(
      id: 'romance',
      label: 'Romance',
      movieGenreQuery: '10749',
      tvGenreQuery: '10749',
    ),
    FloxGenreOption(
      id: 'scifi',
      label: 'Sci-Fi',
      movieGenreQuery: '878',
      tvGenreQuery: '10765',
    ),
    FloxGenreOption(
      id: 'thriller',
      label: 'Thriller',
      movieGenreQuery: '53',
      tvGenreQuery: '9648|80',
    ),
    FloxGenreOption(
      id: 'war',
      label: 'War',
      movieGenreQuery: '10752',
      tvGenreQuery: '10768',
    ),
    FloxGenreOption(
      id: 'western',
      label: 'Western',
      movieGenreQuery: '37',
      tvGenreQuery: '37',
    ),
  ];

  static final RegExp _eroticTagRegex = RegExp(
    r'\b(?:erotic|erotica|softcore|hardcore)\b',
    caseSensitive: false,
  );

  static final RegExp _adultTagRegex = RegExp(
    r'(?:\b18\+(?=$|[^a-zA-Z0-9])|\b(?:adult|xxx|nc-17|nc17|x-rated|nsfw|porn)\b)',
    caseSensitive: false,
  );

  /// Maps provider-specific genre strings (e.g. "Science Fiction",
  /// "Sci-Fi & Fantasy", "Action & Adventure", "Musical", "18+", "XXX",
  /// "NC-17", "Erotic") onto canonical labels.
  static String? canonicalLabelFor(String raw) {
    final norm = raw.trim().toLowerCase();
    if (norm.isEmpty || norm == 'all' || norm == 'all genres') return null;
    if (_eroticTagRegex.hasMatch(norm)) return 'Erotic';
    if (_adultTagRegex.hasMatch(norm)) return 'Adult (18+)';
    if (norm.contains('action')) return 'Action';
    if (norm.contains('adventure')) return 'Adventure';
    if (norm.contains('anime') || norm.contains('animation')) return 'Animation';
    if (norm.contains('comedy') || norm.contains('sitcom')) return 'Comedy';
    if (norm.contains('crime') || norm.contains('gangster') || norm.contains('noir')) return 'Crime';
    if (norm.contains('docu') || norm.contains('biography')) return 'Documentary';
    if (norm.contains('drama') || norm.contains('soap') || norm.contains('telenovela')) return 'Drama';
    if (norm.contains('family')) return 'Family';
    if (norm.contains('fantasy')) return 'Fantasy';
    if (norm.contains('history') || norm.contains('historical') || norm.contains('period')) return 'History';
    if (norm.contains('horror') || norm.contains('slasher')) return 'Horror';
    if (norm.contains('kids') || norm.contains('children') || norm.contains('cartoon')) return 'Kids';
    if (norm.contains('music') || norm.contains('concert')) return 'Music';
    if (norm.contains('mystery') || norm.contains('detective')) return 'Mystery';
    if (norm.contains('reality') || norm.contains('game show') || norm.contains('talk show') || norm.contains('variety')) return 'Reality';
    if (norm.contains('romance') || norm.contains('romantic')) return 'Romance';
    if (norm.contains('sci-fi') || norm.contains('scifi') || norm.contains('science fiction') || norm.contains('sci fi')) return 'Sci-Fi';
    if (norm.contains('thriller') || norm.contains('suspense')) return 'Thriller';
    if (norm.contains('war') || norm.contains('military') || norm.contains('politics')) return 'War';
    if (norm.contains('western')) return 'Western';
    return null;
  }

  /// Lowercase search tokens for matching a canonical genre label against raw
  /// provider genre/group strings (used by IPTV VOD SQL/in-memory filters).
  static List<String> matchAliasesFor(String canonicalOrRaw) {
    final norm = canonicalOrRaw.trim().toLowerCase();
    if (norm.isEmpty || norm == 'all' || norm == 'all genres') return const [];
    return switch (norm) {
      'action' => const ['action'],
      'adult' || 'adult (18+)' || '18+' || 'xxx' || 'nc-17' || 'nc17' => const [
          'adult',
          '18+',
          'xxx',
          'nc-17',
          'nc17',
          'x-rated',
          'nsfw',
          'porn',
        ],
      'adventure' => const ['adventure'],
      'animation' => const ['animation', 'anime', 'animated'],
      'comedy' => const ['comedy', 'sitcom'],
      'crime' => const ['crime', 'noir', 'gangster'],
      'documentary' => const ['documentary', 'docu', 'biography'],
      'drama' => const ['drama', 'soap', 'telenovela'],
      'erotic' => const ['erotic', 'erotica', 'softcore', 'hardcore'],
      'family' => const ['family'],
      'fantasy' => const ['fantasy'],
      'history' => const ['history', 'historical', 'period'],
      'horror' => const ['horror', 'slasher'],
      'kids' => const ['kids', 'children', 'cartoon'],
      'music' => const ['music', 'musical', 'concert'],
      'mystery' => const ['mystery', 'detective'],
      'reality' => const ['reality', 'game show', 'talk show', 'variety'],
      'romance' => const ['romance', 'romantic'],
      'sci-fi' || 'scifi' => const ['sci-fi', 'scifi', 'science fiction', 'sci fi'],
      'thriller' => const ['thriller', 'suspense'],
      'war' => const ['war', 'military', 'politics'],
      'western' => const ['western'],
      _ => [norm],
    };
  }

  static List<FloxGenreOption> allowed({required bool adultUnlocked}) {
    if (adultUnlocked) return options;
    return options.where((g) => !g.includeAdult).toList(growable: false);
  }

  /// Canonical genres visible in pickers/bars for the active profile.
  /// - Kid profiles hide `Adult (18+)` and `Erotic` completely.
  /// - Non-Kid profiles (including PIN-locked sessions) keep `Adult (18+)` and
  ///   `Erotic` visible so callers can display a padlock icon and prompt PIN.
  /// - Explicitly configured `blockedGenres` are still hidden.
  static List<FloxGenreOption> visibleForProfile({
    required bool isKid,
    Set<String> explicitBlockedGenres = const {},
  }) {
    return options.where((g) {
      if (g.isAll) return true;
      if (isKid && g.includeAdult) return false;
      if (explicitBlockedGenres.isNotEmpty) {
        final lower = g.label.toLowerCase();
        for (final b in explicitBlockedGenres) {
          if (lower == b || lower.contains(b)) return false;
        }
      }
      return true;
    }).toList(growable: false);
  }

  static FloxGenreOption byId(String? id) {
    final norm = (id ?? '').trim().toLowerCase();
    for (final g in options) {
      if (g.id == norm || g.label.toLowerCase() == norm) return g;
    }
    return all;
  }
}

/// Shared TMDB Language filter option used across Discover and OTT Catalogs.
class FloxLanguageFilterOption {
  final String code;
  final String label;

  const FloxLanguageFilterOption({
    required this.code,
    required this.label,
  });

  bool get isAll => code == 'all';
}

/// Shared TMDB Year/Decade/Date-Window filter option used across Discover and OTT Catalogs.
class FloxYearFilterOption {
  final String id;
  final String label;
  final int? exactYear;
  final String? gteDate;
  final String? lteDate;
  final int? relativeDays;
  final bool isCurrentYear;

  const FloxYearFilterOption({
    required this.id,
    required this.label,
    this.exactYear,
    this.gteDate,
    this.lteDate,
    this.relativeDays,
    this.isCurrentYear = false,
  });

  bool get isAll => id == 'all';
  bool get isDateWindow => relativeDays != null || isCurrentYear;

  static String _fmtDate(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  /// Resolves concrete `YYYY-MM-DD` bounds for relative windows (`Today`,
  /// `This Week`, `This Month`, `This Quarter`, `This Year`) or static ranges.
  ({String? gte, String? lte}) resolveDateRange({DateTime? now}) {
    final ref = now ?? DateTime.now();
    if (isCurrentYear) {
      return (gte: '${ref.year}-01-01', lte: _fmtDate(ref));
    }
    if (relativeDays != null) {
      final start = relativeDays! <= 0
          ? ref
          : ref.subtract(Duration(days: relativeDays!));
      return (gte: _fmtDate(start), lte: _fmtDate(ref));
    }
    return (gte: gteDate, lte: lteDate);
  }
}

/// Shared TMDB Score filter option used across Discover, OTT, and VOD Catalogs.
class FloxRatingFilterOption {
  final String id;
  final String label;
  final double? minVoteAverage;
  final bool isUnrated;

  const FloxRatingFilterOption({
    required this.id,
    required this.label,
    this.minVoteAverage,
    this.isUnrated = false,
  });

  bool get isAll => id == 'all';
}

/// Shared canonical Content / Maturity Rating option used uniformly across
/// every screen (`Filter by Rating` modal and active profile controls).
class FloxMaturityRatingOption {
  final String code;
  final String label;
  final String subtitle;
  final bool pinLocked;
  final bool kidSafe;

  const FloxMaturityRatingOption({
    required this.code,
    required this.label,
    required this.subtitle,
    this.pinLocked = false,
    this.kidSafe = false,
  });
}

/// Canonical real-world Content / Maturity Rating tiers shared across the app.
class FloxMaturityRatings {
  FloxMaturityRatings._();

  static const FloxMaturityRatingOption unrestricted =
      FloxMaturityRatingOption(
    code: 'UNRESTRICTED',
    label: 'All / Unrestricted (18+)',
    subtitle: 'Show all titles including 18+',
    pinLocked: true,
  );

  static const List<FloxMaturityRatingOption> options = [
    unrestricted,
    FloxMaturityRatingOption(
      code: 'G',
      label: 'U / G / TV-G',
      subtitle: 'All Ages',
      kidSafe: true,
    ),
    FloxMaturityRatingOption(
      code: 'TV-Y7',
      label: 'TV-Y / TV-Y7',
      subtitle: 'Kids',
      kidSafe: true,
    ),
    FloxMaturityRatingOption(
      code: 'PG',
      label: 'U/A 7+ / PG / TV-PG',
      subtitle: 'Parental guidance suggested',
      kidSafe: true,
    ),
    FloxMaturityRatingOption(
      code: 'PG-13',
      label: 'U/A 13+ / PG-13 / TV-14',
      subtitle: 'Teen 13+ & family content',
    ),
    FloxMaturityRatingOption(
      code: 'UA16+',
      label: 'U/A 16+',
      subtitle: 'Older teen 16+ content',
    ),
    FloxMaturityRatingOption(
      code: 'R',
      label: 'R / TV-MA (17+)',
      subtitle: 'Mature 17+ / R-rated content',
      pinLocked: true,
    ),
    FloxMaturityRatingOption(
      code: 'NC-17',
      label: 'A / NC-17 (18+)',
      subtitle: 'Adults only 18+ content',
      pinLocked: true,
    ),
    FloxMaturityRatingOption(
      code: 'NR',
      label: 'Unrated / NR',
      subtitle: 'Include unrated / not-rated titles',
    ),
  ];

  static String normalizeCode(String? raw) {
    final norm = (raw ?? '').trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
    if (norm.isEmpty || norm == 'UNRESTRICTED' || norm == 'NONE' || norm == 'ALL') {
      return 'UNRESTRICTED';
    }
    return switch (norm) {
      'U' || 'G' || 'TV-G' || 'TVG' => 'G',
      'TV-Y' || 'TVY' || 'TV-Y7' || 'TVY7' || 'TV-Y7-FV' || 'TVY7FV' => 'TV-Y7',
      'PG' || 'TV-PG' || 'TVPG' || 'UA7+' || 'U/A7+' || '7+' => 'PG',
      'PG-13' ||
      'PG13' ||
      'TV-14' ||
      'TV14' ||
      'UA' ||
      'U/A' ||
      'UA13+' ||
      'U/A13+' ||
      '13+' ||
      '12A' ||
      '12' =>
        'PG-13',
      'UA16+' || 'U/A16+' || '15' || '16+' => 'UA16+',
      'R' || 'TV-MA' || 'TVMA' || 'MA' => 'R',
      'A' || 'NC-17' || 'NC17' || '18+' || 'X' || 'XXX' || 'ADULT' => 'NC-17',
      'NR' || 'UNRATED' || 'NOTRATED' => 'NR',
      _ => norm,
    };
  }

  static FloxMaturityRatingOption byCode(String? raw) {
    final code = normalizeCode(raw);
    for (final opt in options) {
      if (opt.code == code) return opt;
    }
    return unrestricted;
  }

  static String displayLabelFor(String? raw) => byCode(raw).label;

  static int rankForCode(String? raw) {
    final code = normalizeCode(raw);
    return switch (code) {
      'G' => 1,
      'TV-Y7' => 2,
      'PG' => 3,
      'PG-13' => 4,
      'UA16+' => 5,
      'R' => 6,
      'NC-17' => 7,
      'NR' => 0,
      'UNRESTRICTED' => 99,
      _ => 0,
    };
  }

  /// Client-side verification against a resolved regional certification
  /// (`IN -> US -> first non-empty` from [FloxContentRatingService]).
  static bool isAllowedByTier({
    required String? resolvedRating,
    required String targetTierCode,
  }) {
    final target = normalizeCode(targetTierCode);
    if (target == 'UNRESTRICTED') return true;
    final raw = (resolvedRating ?? '').trim();
    if (target == 'NR') {
      return raw.isEmpty || normalizeCode(raw) == 'NR';
    }
    if (raw.isEmpty) {
      // Allow unrated regional titles on Teen+ tiers; strict Kid tiers require
      // an explicit kid-safe or matching rating when known.
      return rankForCode(target) >= 4;
    }
    final resolvedCode = normalizeCode(raw);
    if (resolvedCode == 'NR') {
      return rankForCode(target) >= 4;
    }
    return rankForCode(resolvedCode) <= rankForCode(target);
  }
}

/// Shared TMDB Filter catalog so Discover and OTT Platform screens stay in sync.
class FloxDiscoverFilters {
  FloxDiscoverFilters._();

  static const FloxLanguageFilterOption allLanguages =
      FloxLanguageFilterOption(code: 'all', label: 'All');

  static const List<FloxLanguageFilterOption> languages = [
    allLanguages,
    FloxLanguageFilterOption(code: 'te', label: 'Telugu'),
    FloxLanguageFilterOption(code: 'hi', label: 'Hindi'),
    FloxLanguageFilterOption(code: 'ta', label: 'Tamil'),
    FloxLanguageFilterOption(code: 'kn', label: 'Kannada'),
    FloxLanguageFilterOption(code: 'ml', label: 'Malayalam'),
    FloxLanguageFilterOption(code: 'en', label: 'English'),
    FloxLanguageFilterOption(code: 'es', label: 'Spanish'),
    FloxLanguageFilterOption(code: 'ko', label: 'Korean'),
    FloxLanguageFilterOption(code: 'ja', label: 'Japanese'),
  ];

  static const FloxYearFilterOption allYears =
      FloxYearFilterOption(id: 'all', label: 'All Time');

  static const FloxYearFilterOption todayWindow =
      FloxYearFilterOption(id: 'today', label: 'Today', relativeDays: 0);

  static const FloxYearFilterOption thisWeekWindow =
      FloxYearFilterOption(id: 'this_week', label: 'This Week', relativeDays: 7);

  static const List<FloxYearFilterOption> years = [
    allYears,
    todayWindow,
    thisWeekWindow,
    FloxYearFilterOption(id: 'this_month', label: 'This Month', relativeDays: 30),
    FloxYearFilterOption(id: 'this_quarter', label: 'This Quarter', relativeDays: 90),
    FloxYearFilterOption(id: 'this_year', label: 'This Year', isCurrentYear: true),
    FloxYearFilterOption(id: '2026', label: '2026', exactYear: 2026),
    FloxYearFilterOption(id: '2025', label: '2025', exactYear: 2025),
    FloxYearFilterOption(id: '2024', label: '2024', exactYear: 2024),
    FloxYearFilterOption(id: '2023', label: '2023', exactYear: 2023),
    FloxYearFilterOption(id: '2022', label: '2022', exactYear: 2022),
    FloxYearFilterOption(id: '2021', label: '2021', exactYear: 2021),
    FloxYearFilterOption(id: '2020', label: '2020', exactYear: 2020),
    FloxYearFilterOption(
      id: '2010s',
      label: '2010s',
      gteDate: '2010-01-01',
      lteDate: '2019-12-31',
    ),
    FloxYearFilterOption(
      id: '2000s',
      label: '2000s',
      gteDate: '2000-01-01',
      lteDate: '2009-12-31',
    ),
    FloxYearFilterOption(
      id: '1990s',
      label: '1990s',
      gteDate: '1990-01-01',
      lteDate: '1999-12-31',
    ),
    FloxYearFilterOption(
      id: 'classic',
      label: 'Classic (<1990)',
      lteDate: '1989-12-31',
    ),
  ];

  static const FloxRatingFilterOption allRatings =
      FloxRatingFilterOption(id: 'all', label: 'All Scores');

  static const FloxRatingFilterOption allScores = allRatings;

  /// Canonical star score options shared across all catalog screens.
  static const List<FloxRatingFilterOption> ratings = [
    allRatings,
    FloxRatingFilterOption(id: '9+', label: '★ 9+', minVoteAverage: 9.0),
    FloxRatingFilterOption(id: '8+', label: '★ 8+', minVoteAverage: 8.0),
    FloxRatingFilterOption(id: '7+', label: '★ 7+', minVoteAverage: 7.0),
    FloxRatingFilterOption(id: '6+', label: '★ 6+', minVoteAverage: 6.0),
    FloxRatingFilterOption(id: '5+', label: '★ 5+', minVoteAverage: 5.0),
    FloxRatingFilterOption(id: '4+', label: '★ 4+', minVoteAverage: 4.0),
    FloxRatingFilterOption(id: '3+', label: '★ 3+', minVoteAverage: 3.0),
    FloxRatingFilterOption(id: '2+', label: '★ 2+', minVoteAverage: 2.0),
    FloxRatingFilterOption(id: '1+', label: '★ 1+', minVoteAverage: 1.0),
    FloxRatingFilterOption(
      id: 'unrated',
      label: 'Unrated / No Score',
      isUnrated: true,
    ),
  ];
}
