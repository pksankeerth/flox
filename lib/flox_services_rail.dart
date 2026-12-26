import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'details_screen.dart';
import 'flox_typography.dart';
import 'iptv_ingestion.dart';
import 'iptv_service.dart';
import 'player_screen.dart';
import 'profile_storage.dart';
import 'search_screen.dart';
import 'services/content_rating_service.dart';
import 'services/home_layout_store.dart';
import 'services/media_taxonomy.dart';
import 'services/ott_catalog_repository.dart';
import 'services/parental_control_service.dart';
import 'services/sports_service.dart';
import 'settings_screen.dart';
import 'sports_match_detail_screen.dart';
import 'tv_focus.dart';
import 'widgets/flox_filter_box_dialog.dart';
import 'widgets/flox_poster_artwork.dart';
import 'widgets/flox_quick_filter_chips.dart';

/// Definition of a streaming service / channel shown in the FLOX Services rail
/// and backed by TMDB Watch Provider discovery.
class FloxStreamingServiceSpec {
  final String id;
  final String name;
  final String shortCode;
  final Color accentColor;
  final String defaultRegion;
  final List<String> supportedRegions;
  final List<int> defaultProviderIds;
  final Map<String, List<int>> regionalProviderIds;
  final String languageTag;
  final String? originalLanguageCode;
  final bool useDarkLogoSurface;
  final bool useTypographicCard;
  final String? localLogoAsset;
  final List<int> networkIds;
  final bool isSportsOnly;
  final List<String> sportsLeagueKeys;
  final List<String> sportsKeywords;

  const FloxStreamingServiceSpec({
    required this.id,
    required this.name,
    required this.shortCode,
    required this.accentColor,
    required this.defaultRegion,
    this.supportedRegions = const ['US'],
    required this.defaultProviderIds,
    this.regionalProviderIds = const {},
    this.languageTag = '',
    this.originalLanguageCode,
    this.useDarkLogoSurface = false,
    this.useTypographicCard = false,
    this.localLogoAsset,
    this.networkIds = const [],
    this.isSportsOnly = false,
    this.sportsLeagueKeys = const [],
    this.sportsKeywords = const [],
  });

  List<int> providerIdsForRegion(String region) {
    final norm = region.trim().toUpperCase();
    return regionalProviderIds[norm] ?? defaultProviderIds;
  }

  String providerQueryForRegion(String region) =>
      providerIdsForRegion(region).join('|');

  String networkQuery() => networkIds.join('|');

  int get primaryLogoProviderId =>
      defaultProviderIds.isNotEmpty ? defaultProviderIds.first : 0;
}

/// Genre preset item for the Genres rail directly beneath the Services rail.
class FloxGenrePreset {
  final String id;
  final String name;
  final int tmdbMovieGenreId;
  final int tmdbTvGenreId;
  final IconData icon;
  final Color accentColor;
  final String backdropUrl;

  const FloxGenrePreset({
    required this.id,
    required this.name,
    required this.tmdbMovieGenreId,
    required this.tmdbTvGenreId,
    required this.icon,
    required this.accentColor,
    this.backdropUrl = '',
  });
}

/// Registry + persistent TMDB provider logo cache for the 23 global, FAST,
/// and Indian streaming services (excluding Crunchyroll / anime services).
class FloxWatchProviderCatalog {
  FloxWatchProviderCatalog._();

  static const String _logoCacheKey = 'flox_tmdb_watch_provider_logos_v2';
  static const String _logoCacheTsKey = 'flox_tmdb_watch_provider_logos_ts_v2';
  static const Duration _cacheTtl = Duration(hours: 24);

  static const List<FloxStreamingServiceSpec> services = [
    FloxStreamingServiceSpec(
      id: 'netflix',
      name: 'Netflix',
      shortCode: 'NFX',
      accentColor: Color(0xFFE50914),
      defaultRegion: 'US',
      supportedRegions: ['US', 'IN'],
      defaultProviderIds: [8],
    ),
    FloxStreamingServiceSpec(
      id: 'prime_video',
      name: 'Prime Video',
      shortCode: 'PRIME',
      accentColor: Color(0xFF00A8E1),
      defaultRegion: 'IN',
      supportedRegions: ['IN', 'US'],
      defaultProviderIds: [119, 9],
      regionalProviderIds: {
        'IN': [119],
        'US': [9],
      },
    ),
    FloxStreamingServiceSpec(
      id: 'jiohotstar',
      name: 'JioHotstar',
      shortCode: 'JHS',
      accentColor: Color(0xFF1476FF),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [122, 220, 2336],
      languageTag: 'Pan-India',
      useDarkLogoSurface: true,
      networkIds: [3919, 6703],
    ),
    FloxStreamingServiceSpec(
      id: 'disney_plus',
      name: 'Disney+',
      shortCode: 'D+',
      accentColor: Color(0xFF113CCF),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [337],
    ),
    FloxStreamingServiceSpec(
      id: 'apple_tv_plus',
      name: 'Apple TV+',
      shortCode: 'ATV+',
      accentColor: Color(0xFFE2E8F0),
      defaultRegion: 'US',
      supportedRegions: ['US', 'IN'],
      defaultProviderIds: [350],
    ),
    FloxStreamingServiceSpec(
      id: 'max',
      name: 'HBO Max / Max',
      shortCode: 'MAX',
      accentColor: Color(0xFF3B82F6),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [1899, 384],
    ),
    FloxStreamingServiceSpec(
      id: 'hulu',
      name: 'Hulu',
      shortCode: 'HULU',
      accentColor: Color(0xFF1CE783),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [15],
    ),
    FloxStreamingServiceSpec(
      id: 'paramount_plus',
      name: 'Paramount+',
      shortCode: 'P+',
      accentColor: Color(0xFF0064FF),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [531],
    ),
    FloxStreamingServiceSpec(
      id: 'mgm_plus',
      name: 'MGM+',
      shortCode: 'MGM+',
      accentColor: Color(0xFFF59E0B),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [34, 636, 583],
      networkIds: [679, 636],
    ),
    FloxStreamingServiceSpec(
      id: 'tubi',
      name: 'Tubi',
      shortCode: 'TUBI',
      accentColor: Color(0xFFFA382F),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [73],
    ),
    FloxStreamingServiceSpec(
      id: 'mubi',
      name: 'MUBI',
      shortCode: 'MUBI',
      accentColor: Color(0xFF00D4FF),
      defaultRegion: 'IN',
      supportedRegions: ['IN', 'US'],
      defaultProviderIds: [11],
    ),
    FloxStreamingServiceSpec(
      id: 'sonyliv',
      name: 'SonyLIV',
      shortCode: 'LIV',
      accentColor: Color(0xFFF97316),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [237],
    ),
    FloxStreamingServiceSpec(
      id: 'zee5',
      name: 'ZEE5',
      shortCode: 'ZEE5',
      accentColor: Color(0xFFA855F7),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [232],
    ),
    FloxStreamingServiceSpec(
      id: 'peacock',
      name: 'Peacock',
      shortCode: 'PCK',
      accentColor: Color(0xFFFBBF24),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [386],
    ),
    FloxStreamingServiceSpec(
      id: 'pluto_tv',
      name: 'Pluto TV',
      shortCode: 'PLUTO',
      accentColor: Color(0xFFFDE047),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [300],
    ),
    FloxStreamingServiceSpec(
      id: 'roku_channel',
      name: 'The Roku Channel',
      shortCode: 'ROKU',
      accentColor: Color(0xFF9333EA),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [207],
    ),
    FloxStreamingServiceSpec(
      id: 'plex',
      name: 'Plex',
      shortCode: 'PLEX',
      accentColor: Color(0xFFE5A00D),
      defaultRegion: 'US',
      supportedRegions: ['US', 'IN'],
      defaultProviderIds: [538],
    ),
    FloxStreamingServiceSpec(
      id: 'lionsgate_play',
      name: 'Lionsgate Play',
      shortCode: 'LGP',
      accentColor: Color(0xFF22D3EE),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [561],
    ),
    FloxStreamingServiceSpec(
      id: 'amazon_mx_player',
      name: 'Amazon MX Player',
      shortCode: 'MX',
      accentColor: Color(0xFF38BDF8),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [1898, 515],
    ),
    FloxStreamingServiceSpec(
      id: 'starz',
      name: 'Starz',
      shortCode: 'STARZ',
      accentColor: Color(0xFFCBD5E1),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [43],
      networkIds: [318],
    ),
    FloxStreamingServiceSpec(
      id: 'crunchyroll',
      name: 'Crunchyroll',
      shortCode: 'CR',
      accentColor: Color(0xFFF97316),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [283],
      networkIds: [1112],
    ),
    FloxStreamingServiceSpec(
      id: 'criterion_channel',
      name: 'Criterion Channel',
      shortCode: 'CRIT',
      accentColor: Color(0xFFE2E8F0),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [258],
      languageTag: 'Cinema',
    ),
    FloxStreamingServiceSpec(
      id: 'shudder',
      name: 'Shudder',
      shortCode: 'SHUD',
      accentColor: Color(0xFFDC2626),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [99],
      languageTag: 'Horror',
    ),
    FloxStreamingServiceSpec(
      id: 'britbox',
      name: 'BritBox',
      shortCode: 'BRIT',
      accentColor: Color(0xFF2563EB),
      defaultRegion: 'US',
      supportedRegions: ['US', 'GB'],
      defaultProviderIds: [151],
      languageTag: 'UK · US',
    ),
    FloxStreamingServiceSpec(
      id: 'acorn_tv',
      name: 'Acorn TV',
      shortCode: 'ACORN',
      accentColor: Color(0xFF10B981),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [87],
      languageTag: 'Mystery',
    ),
    FloxStreamingServiceSpec(
      id: 'bbc_iplayer',
      name: 'BBC iPlayer',
      shortCode: 'BBC',
      accentColor: Color(0xFFEC4899),
      defaultRegion: 'GB',
      supportedRegions: ['GB'],
      defaultProviderIds: [38],
      networkIds: [4],
      languageTag: 'UK',
    ),
    FloxStreamingServiceSpec(
      id: 'rakuten_viki',
      name: 'Rakuten Viki',
      shortCode: 'VIKI',
      accentColor: Color(0xFF0EA5E9),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [344],
      languageTag: 'Asia · Drama',
    ),
    FloxStreamingServiceSpec(
      id: 'sun_nxt',
      name: 'Sun NXT',
      shortCode: 'SUN',
      accentColor: Color(0xFFEF4444),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [309],
    ),
    FloxStreamingServiceSpec(
      id: 'aha',
      name: 'Aha',
      shortCode: 'AHA',
      accentColor: Color(0xFFFF5722),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [532],
    ),
    FloxStreamingServiceSpec(
      id: 'hoichoi',
      name: 'Hoichoi',
      shortCode: 'HOI',
      accentColor: Color(0xFFEC4899),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [315],
    ),
  ];

  static const List<FloxGenrePreset> genres = [
    FloxGenrePreset(
      id: 'action',
      name: 'Action',
      tmdbMovieGenreId: 28,
      tmdbTvGenreId: 10759,
      icon: Icons.local_fire_department_rounded,
      accentColor: Color(0xFFF43F5E),
    ),
    FloxGenrePreset(
      id: 'adult',
      name: 'Adult (18+)',
      tmdbMovieGenreId: 0,
      tmdbTvGenreId: 0,
      icon: Icons.explicit_rounded,
      accentColor: Color(0xFFEF4444),
    ),
    FloxGenrePreset(
      id: 'adventure',
      name: 'Adventure',
      tmdbMovieGenreId: 12,
      tmdbTvGenreId: 10759,
      icon: Icons.explore_rounded,
      accentColor: Color(0xFF06B6D4),
    ),
    FloxGenrePreset(
      id: 'animation',
      name: 'Animation',
      tmdbMovieGenreId: 16,
      tmdbTvGenreId: 16,
      icon: Icons.auto_awesome_rounded,
      accentColor: Color(0xFF34D399),
    ),
    FloxGenrePreset(
      id: 'comedy',
      name: 'Comedy',
      tmdbMovieGenreId: 35,
      tmdbTvGenreId: 35,
      icon: Icons.sentiment_very_satisfied_rounded,
      accentColor: Color(0xFFFBBF24),
    ),
    FloxGenrePreset(
      id: 'crime',
      name: 'Crime',
      tmdbMovieGenreId: 80,
      tmdbTvGenreId: 80,
      icon: Icons.policy_rounded,
      accentColor: Color(0xFFF97316),
    ),
    FloxGenrePreset(
      id: 'documentary',
      name: 'Documentary',
      tmdbMovieGenreId: 99,
      tmdbTvGenreId: 99,
      icon: Icons.public_rounded,
      accentColor: Color(0xFF60A5FA),
    ),
    FloxGenrePreset(
      id: 'drama',
      name: 'Drama',
      tmdbMovieGenreId: 18,
      tmdbTvGenreId: 18,
      icon: Icons.theater_comedy_rounded,
      accentColor: Color(0xFFA855F7),
    ),
    FloxGenrePreset(
      id: 'erotic',
      name: 'Erotic',
      tmdbMovieGenreId: 10749,
      tmdbTvGenreId: 10749,
      icon: Icons.whatshot_rounded,
      accentColor: Color(0xFFE11D48),
    ),
    FloxGenrePreset(
      id: 'family',
      name: 'Family',
      tmdbMovieGenreId: 10751,
      tmdbTvGenreId: 10751,
      icon: Icons.family_restroom_rounded,
      accentColor: Color(0xFF22D3EE),
    ),
    FloxGenrePreset(
      id: 'fantasy',
      name: 'Fantasy',
      tmdbMovieGenreId: 14,
      tmdbTvGenreId: 10765,
      icon: Icons.auto_fix_high_rounded,
      accentColor: Color(0xFFC084FC),
    ),
    FloxGenrePreset(
      id: 'history',
      name: 'History',
      tmdbMovieGenreId: 36,
      tmdbTvGenreId: 36,
      icon: Icons.account_balance_rounded,
      accentColor: Color(0xFFD97706),
    ),
    FloxGenrePreset(
      id: 'horror',
      name: 'Horror',
      tmdbMovieGenreId: 27,
      tmdbTvGenreId: 9648,
      icon: Icons.dark_mode_rounded,
      accentColor: Color(0xFFDC2626),
    ),
    FloxGenrePreset(
      id: 'kids',
      name: 'Kids',
      tmdbMovieGenreId: 10751,
      tmdbTvGenreId: 10762,
      icon: Icons.child_care_rounded,
      accentColor: Color(0xFF4ADE80),
    ),
    FloxGenrePreset(
      id: 'music',
      name: 'Music',
      tmdbMovieGenreId: 10402,
      tmdbTvGenreId: 10764,
      icon: Icons.music_note_rounded,
      accentColor: Color(0xFFEC4899),
    ),
    FloxGenrePreset(
      id: 'mystery',
      name: 'Mystery',
      tmdbMovieGenreId: 9648,
      tmdbTvGenreId: 9648,
      icon: Icons.search_rounded,
      accentColor: Color(0xFF818CF8),
    ),
    FloxGenrePreset(
      id: 'reality',
      name: 'Reality',
      tmdbMovieGenreId: 10764,
      tmdbTvGenreId: 10764,
      icon: Icons.live_tv_rounded,
      accentColor: Color(0xFFF472B6),
    ),
    FloxGenrePreset(
      id: 'romance',
      name: 'Romance',
      tmdbMovieGenreId: 10749,
      tmdbTvGenreId: 10749,
      icon: Icons.favorite_rounded,
      accentColor: Color(0xFFFB7185),
    ),
    FloxGenrePreset(
      id: 'scifi',
      name: 'Sci-Fi',
      tmdbMovieGenreId: 878,
      tmdbTvGenreId: 10765,
      icon: Icons.rocket_launch_rounded,
      accentColor: Color(0xFF38BDF8),
    ),
    FloxGenrePreset(
      id: 'thriller',
      name: 'Thriller',
      tmdbMovieGenreId: 53,
      tmdbTvGenreId: 9648,
      icon: Icons.bolt_rounded,
      accentColor: Color(0xFFEF4444),
    ),
    FloxGenrePreset(
      id: 'war',
      name: 'War',
      tmdbMovieGenreId: 10752,
      tmdbTvGenreId: 10768,
      icon: Icons.shield_rounded,
      accentColor: Color(0xFF94A3B8),
    ),
    FloxGenrePreset(
      id: 'western',
      name: 'Western',
      tmdbMovieGenreId: 37,
      tmdbTvGenreId: 37,
      icon: Icons.landscape_rounded,
      accentColor: Color(0xFFB45309),
    ),
  ];

  static const Map<String, String> genreBackdrops = {
    'action': 'https://image.tmdb.org/t/p/w780/8ZTVqvKDQ8emSGUEMjsS4yHAwrp.jpg',
    'adventure': 'https://image.tmdb.org/t/p/w780/xOMo8BRK7PfcJv9JCnx7s5hj0PX.jpg',
    'comedy': 'https://image.tmdb.org/t/p/w780/nHf61UzkfFno5X1ofIhugCPus2R.jpg',
    'drama': 'https://image.tmdb.org/t/p/w780/rSPw7tgCH9c6NqICZef4kZjFOQ5.jpg',
    'sci_fi': 'https://image.tmdb.org/t/p/w780/rAiYTfKGqDCRIIqo664sY9XZIvQ.jpg',
    'thriller': 'https://image.tmdb.org/t/p/w780/dqK9Hag1054tghRQSqLSfrkvQnA.jpg',
    'crime': 'https://image.tmdb.org/t/p/w780/tmU7GeKVybMWFButWEGl2M4GeiP.jpg',
    'horror': 'https://image.tmdb.org/t/p/w780/h3X1YabnxCfZBbytes1j9W5z7u9.jpg',
    'animation': 'https://image.tmdb.org/t/p/w780/4HodYYKEIsGOdinkGi2Ucz6X9i0.jpg',
    'family': 'https://image.tmdb.org/t/p/w780/askg3SMvhqEl4OL52YuvdtY40Yb.jpg',
    'documentary': 'https://image.tmdb.org/t/p/w780/7WsyChQLEftFiDOVTGkv3hFpyyt.jpg',
    'fantasy': 'https://image.tmdb.org/t/p/w780/2u7zbn8EudG6kLlBzUYqP8RyFU4.jpg',
    'war': 'https://image.tmdb.org/t/p/w780/2lBOQK06tltt8SQaswgb8d657Mv.jpg',
    'reality': 'https://image.tmdb.org/t/p/w780/56v2KjBlU4XaOv9rVYEQypROD7P.jpg',
    'romance': 'https://image.tmdb.org/t/p/w780/yDHYTfA3R0jFYba16jBB1ef8oIt.jpg',
    'history': 'https://image.tmdb.org/t/p/w780/fm6KqXpk3M2HVveHwCrBSSBaO0V.jpg',
  };

  /// Combined "All OTT" spec for Indian OTT row (OR-joined TMDB provider IDs).
  static const FloxStreamingServiceSpec allIndianOttSpec =
      FloxStreamingServiceSpec(
    id: 'all_indian_ott',
    name: 'All Indian OTT',
    shortCode: 'ALL IN',
    accentColor: Color(0xFF38BDF8),
    defaultRegion: 'IN',
    supportedRegions: ['IN'],
    defaultProviderIds: [
      122,
      220,
      2336,
      119,
      8,
      232,
      237,
      219,
      515,
      1898,
      561,
      510,
      474,
      532,
      309,
      482,
      315,
    ],
    languageTag: 'All Indian OTT',
    useTypographicCard: true,
  );

  /// Combined "All OTT" spec for Rest of the World OTT row.
  static const FloxStreamingServiceSpec allWorldOttSpec =
      FloxStreamingServiceSpec(
    id: 'all_world_ott',
    name: 'All World OTT',
    shortCode: 'ALL',
    accentColor: Color(0xFF38BDF8),
    defaultRegion: 'US',
    supportedRegions: ['US', 'GB'],
    defaultProviderIds: [
      8,
      350,
      1899,
      384,
      15,
      386,
      531,
      337,
      38,
      344,
      283,
      73,
      300,
      9,
      34,
      636,
      43,
      11,
      258,
      99,
      151,
      87,
      538,
      207,
    ],
    languageTag: 'All Global OTT',
    useTypographicCard: true,
  );

  /// Dedicated Indian OTT row (Pan-India, Hindi & Regional platforms).
  static const List<FloxStreamingServiceSpec> indianOttServices = [
    // Pan-India & Hindi
    FloxStreamingServiceSpec(
      id: 'jiohotstar',
      name: 'JioHotstar',
      shortCode: 'JHS',
      accentColor: Color(0xFF1476FF),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [122, 220, 2336],
      languageTag: 'Pan-India',
      useDarkLogoSurface: true,
      networkIds: [3919, 6703],
    ),
    FloxStreamingServiceSpec(
      id: 'prime_video_in',
      name: 'Prime Video India',
      shortCode: 'PRIME',
      accentColor: Color(0xFF00A8E1),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [119],
      languageTag: 'Pan-India',
      networkIds: [1024],
    ),
    FloxStreamingServiceSpec(
      id: 'netflix_in',
      name: 'Netflix India',
      shortCode: 'NFX',
      accentColor: Color(0xFFE50914),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [8],
      languageTag: 'Pan-India',
      networkIds: [213],
    ),
    FloxStreamingServiceSpec(
      id: 'zee5',
      name: 'ZEE5',
      shortCode: 'ZEE5',
      accentColor: Color(0xFFA855F7),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [232],
      languageTag: 'Hindi · Regional',
      networkIds: [3231],
    ),
    FloxStreamingServiceSpec(
      id: 'sonyliv',
      name: 'SonyLIV',
      shortCode: 'SLIV',
      accentColor: Color(0xFF2563EB),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [237],
      languageTag: 'Hindi · Sports',
      networkIds: [3738],
    ),
    FloxStreamingServiceSpec(
      id: 'amazon_mx_player',
      name: 'Amazon MX Player',
      shortCode: 'MX',
      accentColor: Color(0xFF38BDF8),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [219, 515, 1898],
      languageTag: 'Hindi · Free',
    ),
    FloxStreamingServiceSpec(
      id: 'lionsgate_play',
      name: 'Lionsgate Play',
      shortCode: 'LGP',
      accentColor: Color(0xFF22D3EE),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [561],
      languageTag: 'English · Hindi',
    ),
    FloxStreamingServiceSpec(
      id: 'discovery_plus_in',
      name: 'Discovery+ India',
      shortCode: 'DISC+',
      accentColor: Color(0xFF0284C7),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [510],
      languageTag: 'Docs · Hindi',
      originalLanguageCode: 'hi',
    ),
    FloxStreamingServiceSpec(
      id: 'shemaroome',
      name: 'ShemarooMe',
      shortCode: 'SHM',
      accentColor: Color(0xFFF59E0B),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [474],
      languageTag: 'Hindi · Gujarati',
      originalLanguageCode: 'hi',
    ),
    FloxStreamingServiceSpec(
      id: 'fancode',
      name: 'FanCode',
      shortCode: 'FC',
      accentColor: Color(0xFFEF4444),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [2337],
      languageTag: 'Live Sports',
      useTypographicCard: false,
      isSportsOnly: true,
      sportsLeagueKeys: ['cricket_in', 'cricket_bbl', 'cricket_uk', 'isl', 'pro_kabaddi'],
      sportsKeywords: ['fancode', 'cricket', 'kabaddi', 'isl'],
    ),
    // Telugu & Tamil
    FloxStreamingServiceSpec(
      id: 'aha',
      name: 'Aha',
      shortCode: 'AHA',
      accentColor: Color(0xFFF97316),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [532],
      languageTag: 'Telugu · Tamil',
      originalLanguageCode: 'te',
    ),
    FloxStreamingServiceSpec(
      id: 'sun_nxt',
      name: 'Sun NXT',
      shortCode: 'SUN',
      accentColor: Color(0xFFEF4444),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [309],
      languageTag: 'Tamil · Telugu · ML · KN',
      originalLanguageCode: 'ta',
    ),
    FloxStreamingServiceSpec(
      id: 'etv_win',
      name: 'ETV Win',
      shortCode: 'ETV',
      accentColor: Color(0xFFFB923C),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [2338],
      languageTag: 'Telugu',
      originalLanguageCode: 'te',
      useTypographicCard: true,
    ),
    FloxStreamingServiceSpec(
      id: 'tentkotta',
      name: 'Tentkotta',
      shortCode: 'TK',
      accentColor: Color(0xFF10B981),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [2339],
      languageTag: 'Tamil',
      originalLanguageCode: 'ta',
      useTypographicCard: true,
    ),
    // Malayalam
    FloxStreamingServiceSpec(
      id: 'manoramamax',
      name: 'ManoramaMAX',
      shortCode: 'MMAX',
      accentColor: Color(0xFFEAB308),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [482],
      languageTag: 'Malayalam',
      originalLanguageCode: 'ml',
    ),
    FloxStreamingServiceSpec(
      id: 'saina_play',
      name: 'Saina Play',
      shortCode: 'SAINA',
      accentColor: Color(0xFFEC4899),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [2340],
      languageTag: 'Malayalam',
      originalLanguageCode: 'ml',
      useTypographicCard: true,
    ),
    // Bengali
    FloxStreamingServiceSpec(
      id: 'hoichoi',
      name: 'Hoichoi',
      shortCode: 'HOI',
      accentColor: Color(0xFFDC2626),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [315],
      languageTag: 'Bengali',
      originalLanguageCode: 'bn',
    ),
    FloxStreamingServiceSpec(
      id: 'addatimes',
      name: 'Addatimes',
      shortCode: 'ADDA',
      accentColor: Color(0xFFF43F5E),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [2341],
      languageTag: 'Bengali',
      originalLanguageCode: 'bn',
      useTypographicCard: true,
    ),
    // Kannada, Marathi & Punjabi
    FloxStreamingServiceSpec(
      id: 'nammaflix',
      name: 'NammaFlix',
      shortCode: 'NFLX',
      accentColor: Color(0xFFE11D48),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [2342],
      languageTag: 'Kannada',
      originalLanguageCode: 'kn',
      useTypographicCard: true,
    ),
    FloxStreamingServiceSpec(
      id: 'planet_marathi',
      name: 'Planet Marathi',
      shortCode: 'PM',
      accentColor: Color(0xFFF97316),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [2343],
      languageTag: 'Marathi',
      originalLanguageCode: 'mr',
      useTypographicCard: true,
    ),
    FloxStreamingServiceSpec(
      id: 'chaupal',
      name: 'Chaupal',
      shortCode: 'CHPL',
      accentColor: Color(0xFF8B5CF6),
      defaultRegion: 'IN',
      supportedRegions: ['IN'],
      defaultProviderIds: [2344],
      languageTag: 'Punjabi · Bhojpuri',
      originalLanguageCode: 'pa',
      useTypographicCard: true,
    ),
  ];

  /// Dedicated Rest of the World OTT row (US/Global Majors, FAST, UK & Europe,
  /// Asia-Pacific excl. Middle East, North & Latin America, Niche & Sports).
  /// Explicitly excludes Middle East and Africa platforms.
  static const List<FloxStreamingServiceSpec> restOfWorldOttServices = [
    // US / Global Majors
    FloxStreamingServiceSpec(
      id: 'netflix',
      name: 'Netflix',
      shortCode: 'NFX',
      accentColor: Color(0xFFE50914),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [8],
      networkIds: [213],
    ),
    FloxStreamingServiceSpec(
      id: 'prime_video',
      name: 'Prime Video',
      shortCode: 'PRIME',
      accentColor: Color(0xFF00A8E1),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [9],
      networkIds: [1024],
    ),
    FloxStreamingServiceSpec(
      id: 'disney_plus',
      name: 'Disney+',
      shortCode: 'D+',
      accentColor: Color(0xFF113CCF),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [337],
      networkIds: [2739],
    ),
    FloxStreamingServiceSpec(
      id: 'apple_tv_plus',
      name: 'Apple TV+',
      shortCode: 'ATV+',
      accentColor: Color(0xFFE2E8F0),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [350],
      networkIds: [2552],
    ),
    FloxStreamingServiceSpec(
      id: 'max',
      name: 'Max / HBO Max',
      shortCode: 'MAX',
      accentColor: Color(0xFF3B82F6),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [1899, 384],
      networkIds: [49, 3186],
    ),
    FloxStreamingServiceSpec(
      id: 'hulu',
      name: 'Hulu',
      shortCode: 'HULU',
      accentColor: Color(0xFF1CE783),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [15],
      networkIds: [453],
    ),
    FloxStreamingServiceSpec(
      id: 'paramount_plus',
      name: 'Paramount+',
      shortCode: 'P+',
      accentColor: Color(0xFF0064FF),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [531],
      networkIds: [4330],
    ),
    FloxStreamingServiceSpec(
      id: 'peacock',
      name: 'Peacock',
      shortCode: 'PCK',
      accentColor: Color(0xFFFACC15),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [386],
      networkIds: [3353],
    ),
    FloxStreamingServiceSpec(
      id: 'mgm_plus',
      name: 'MGM+',
      shortCode: 'MGM+',
      accentColor: Color(0xFFF59E0B),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [34, 636, 583],
      networkIds: [679, 636],
      languageTag: 'US · Originals',
    ),
    FloxStreamingServiceSpec(
      id: 'starz',
      name: 'Starz',
      shortCode: 'STARZ',
      accentColor: Color(0xFFCBD5E1),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [43],
      networkIds: [318],
      languageTag: 'US · Originals',
    ),
    FloxStreamingServiceSpec(
      id: 'crunchyroll',
      name: 'Crunchyroll',
      shortCode: 'CR',
      accentColor: Color(0xFFF97316),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [283],
      networkIds: [1112],
    ),
    FloxStreamingServiceSpec(
      id: 'mubi',
      name: 'MUBI',
      shortCode: 'MUBI',
      accentColor: Color(0xFF00D4FF),
      defaultRegion: 'US',
      supportedRegions: ['US', 'IN', 'GB'],
      defaultProviderIds: [11],
      languageTag: 'Arthouse',
    ),
    FloxStreamingServiceSpec(
      id: 'criterion_channel',
      name: 'Criterion Channel',
      shortCode: 'CRIT',
      accentColor: Color(0xFFE2E8F0),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [258],
      languageTag: 'Cinema',
    ),
    FloxStreamingServiceSpec(
      id: 'shudder',
      name: 'Shudder',
      shortCode: 'SHUD',
      accentColor: Color(0xFFDC2626),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [99],
      languageTag: 'Horror',
    ),
    FloxStreamingServiceSpec(
      id: 'britbox',
      name: 'BritBox',
      shortCode: 'BRIT',
      accentColor: Color(0xFF2563EB),
      defaultRegion: 'US',
      supportedRegions: ['US', 'GB'],
      defaultProviderIds: [151],
      languageTag: 'UK · US',
    ),
    FloxStreamingServiceSpec(
      id: 'acorn_tv',
      name: 'Acorn TV',
      shortCode: 'ACORN',
      accentColor: Color(0xFF10B981),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [87],
      languageTag: 'Mystery',
    ),
    // FAST / Free Ad-Supported
    FloxStreamingServiceSpec(
      id: 'tubi',
      name: 'Tubi',
      shortCode: 'TUBI',
      accentColor: Color(0xFFFA382F),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [73],
      languageTag: 'FAST · Free',
    ),
    FloxStreamingServiceSpec(
      id: 'pluto_tv',
      name: 'Pluto TV',
      shortCode: 'PLUTO',
      accentColor: Color(0xFFFFD600),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [300],
      languageTag: 'FAST · Free',
    ),
    FloxStreamingServiceSpec(
      id: 'plex',
      name: 'Plex Free',
      shortCode: 'PLEX',
      accentColor: Color(0xFFE5A00D),
      defaultRegion: 'US',
      supportedRegions: ['US', 'IN'],
      defaultProviderIds: [538],
      languageTag: 'FAST · Free',
    ),
    FloxStreamingServiceSpec(
      id: 'roku_channel',
      name: 'The Roku Channel',
      shortCode: 'ROKU',
      accentColor: Color(0xFF9333EA),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [207],
      languageTag: 'FAST · Free',
    ),
    FloxStreamingServiceSpec(
      id: 'samsung_tv_plus',
      name: 'Samsung TV Plus',
      shortCode: 'STVP',
      accentColor: Color(0xFF38BDF8),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: const [],
      languageTag: 'FAST · Free',
      useTypographicCard: true,
    ),
    // UK & Europe
    FloxStreamingServiceSpec(
      id: 'bbc_iplayer',
      name: 'BBC iPlayer',
      shortCode: 'BBC',
      accentColor: Color(0xFFEC4899),
      defaultRegion: 'GB',
      supportedRegions: ['GB'],
      defaultProviderIds: [38],
      networkIds: [4],
      languageTag: 'UK',
    ),
    FloxStreamingServiceSpec(
      id: 'itvx',
      name: 'ITVX',
      shortCode: 'ITVX',
      accentColor: Color(0xFF84CC16),
      defaultRegion: 'GB',
      supportedRegions: ['GB'],
      defaultProviderIds: [41],
      networkIds: [9],
      languageTag: 'UK',
    ),
    FloxStreamingServiceSpec(
      id: 'channel_4',
      name: 'Channel 4',
      shortCode: 'CH4',
      accentColor: Color(0xFF22D3EE),
      defaultRegion: 'GB',
      supportedRegions: ['GB'],
      defaultProviderIds: [103],
      networkIds: [26],
      languageTag: 'UK',
    ),
    FloxStreamingServiceSpec(
      id: 'now_sky',
      name: 'NOW / Sky',
      shortCode: 'NOW',
      accentColor: Color(0xFF10B981),
      defaultRegion: 'GB',
      supportedRegions: ['GB'],
      defaultProviderIds: [39],
      networkIds: [214],
      languageTag: 'UK',
    ),
    FloxStreamingServiceSpec(
      id: 'canal_plus',
      name: 'Canal+',
      shortCode: 'CANAL+',
      accentColor: Color(0xFFF43F5E),
      defaultRegion: 'FR',
      supportedRegions: ['FR'],
      defaultProviderIds: [381],
      networkIds: [285],
      languageTag: 'France',
    ),
    FloxStreamingServiceSpec(
      id: 'arte',
      name: 'Arte',
      shortCode: 'ARTE',
      accentColor: Color(0xFFFB923C),
      defaultRegion: 'FR',
      supportedRegions: ['FR', 'DE'],
      defaultProviderIds: [234],
      networkIds: [662],
      languageTag: 'FR · DE',
    ),
    FloxStreamingServiceSpec(
      id: 'viaplay',
      name: 'Viaplay',
      shortCode: 'VIA',
      accentColor: Color(0xFFEF4444),
      defaultRegion: 'SE',
      supportedRegions: ['SE'],
      defaultProviderIds: [76],
      networkIds: [3157],
      languageTag: 'Nordics',
    ),
    FloxStreamingServiceSpec(
      id: 'movistar_plus',
      name: 'Movistar+',
      shortCode: 'MOV+',
      accentColor: Color(0xFF0EA5E9),
      defaultRegion: 'ES',
      supportedRegions: ['ES'],
      defaultProviderIds: [149],
      networkIds: [1303],
      languageTag: 'Spain',
    ),
    FloxStreamingServiceSpec(
      id: 'rtl_plus',
      name: 'RTL+',
      shortCode: 'RTL+',
      accentColor: Color(0xFFF97316),
      defaultRegion: 'DE',
      supportedRegions: ['DE'],
      defaultProviderIds: [298],
      networkIds: [1016],
      languageTag: 'Germany',
    ),
    // Asia-Pacific (Excl. Middle East)
    FloxStreamingServiceSpec(
      id: 'rakuten_viki',
      name: 'Rakuten Viki',
      shortCode: 'VIKI',
      accentColor: Color(0xFF0EA5E9),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [344],
      languageTag: 'Asia · Drama',
    ),
    FloxStreamingServiceSpec(
      id: 'iqiyi',
      name: 'iQIYI',
      shortCode: 'iQIYI',
      accentColor: Color(0xFF22C55E),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [581],
      networkIds: [1330],
      languageTag: 'Asia · C-Drama',
    ),
    FloxStreamingServiceSpec(
      id: 'wetv',
      name: 'WeTV',
      shortCode: 'WETV',
      accentColor: Color(0xFFFB923C),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: const [],
      networkIds: [2007],
      languageTag: 'Asia · C-Drama',
      useTypographicCard: true,
    ),
    FloxStreamingServiceSpec(
      id: 'viu',
      name: 'Viu',
      shortCode: 'VIU',
      accentColor: Color(0xFFFACC15),
      defaultRegion: 'HK',
      supportedRegions: ['HK', 'SG', 'TH'],
      defaultProviderIds: [158],
      networkIds: [2146],
      languageTag: 'Asia',
    ),
    FloxStreamingServiceSpec(
      id: 'bilibili',
      name: 'Bilibili',
      shortCode: 'BILI',
      accentColor: Color(0xFF38BDF8),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: const [],
      networkIds: [1605],
      languageTag: 'Anime · Asia',
      useTypographicCard: true,
    ),
    FloxStreamingServiceSpec(
      id: 'tving',
      name: 'TVING',
      shortCode: 'TVING',
      accentColor: Color(0xFFEF4444),
      defaultRegion: 'KR',
      supportedRegions: ['KR'],
      defaultProviderIds: [1883],
      networkIds: [3897],
      languageTag: 'Korea',
    ),
    FloxStreamingServiceSpec(
      id: 'wavve',
      name: 'Wavve',
      shortCode: 'WAVVE',
      accentColor: Color(0xFF3B82F6),
      defaultRegion: 'KR',
      supportedRegions: ['KR'],
      defaultProviderIds: [356],
      networkIds: [3357],
      languageTag: 'Korea',
    ),
    FloxStreamingServiceSpec(
      id: 'coupang_play',
      name: 'Coupang Play',
      shortCode: 'CPNG',
      accentColor: Color(0xFF0EA5E9),
      defaultRegion: 'KR',
      supportedRegions: ['KR'],
      defaultProviderIds: const [],
      networkIds: [4929],
      languageTag: 'Korea',
      useTypographicCard: true,
    ),
    FloxStreamingServiceSpec(
      id: 'u_next',
      name: 'U-NEXT',
      shortCode: 'UNEXT',
      accentColor: Color(0xFF38BDF8),
      defaultRegion: 'JP',
      supportedRegions: ['JP'],
      defaultProviderIds: [84],
      languageTag: 'Japan',
    ),
    FloxStreamingServiceSpec(
      id: 'stan',
      name: 'Stan',
      shortCode: 'STAN',
      accentColor: Color(0xFF2563EB),
      defaultRegion: 'AU',
      supportedRegions: ['AU'],
      defaultProviderIds: [21],
      networkIds: [2277],
      languageTag: 'Australia',
    ),
    FloxStreamingServiceSpec(
      id: 'binge',
      name: 'Binge',
      shortCode: 'BINGE',
      accentColor: Color(0xFFF97316),
      defaultRegion: 'AU',
      supportedRegions: ['AU'],
      defaultProviderIds: [385],
      languageTag: 'Australia',
    ),
    FloxStreamingServiceSpec(
      id: 'tvnz_plus',
      name: 'TVNZ+',
      shortCode: 'TVNZ+',
      accentColor: Color(0xFF14B8A6),
      defaultRegion: 'NZ',
      supportedRegions: ['NZ'],
      defaultProviderIds: [395],
      languageTag: 'New Zealand',
    ),
    // North & Latin America
    FloxStreamingServiceSpec(
      id: 'crave',
      name: 'Crave',
      shortCode: 'CRAVE',
      accentColor: Color(0xFF3B82F6),
      defaultRegion: 'CA',
      supportedRegions: ['CA'],
      defaultProviderIds: [230],
      networkIds: [1691],
      languageTag: 'Canada',
    ),
    FloxStreamingServiceSpec(
      id: 'cbc_gem',
      name: 'CBC Gem',
      shortCode: 'CBC',
      accentColor: Color(0xFFEF4444),
      defaultRegion: 'CA',
      supportedRegions: ['CA'],
      defaultProviderIds: [314],
      networkIds: [23],
      languageTag: 'Canada',
    ),
    FloxStreamingServiceSpec(
      id: 'globoplay',
      name: 'Globoplay',
      shortCode: 'GLOBO',
      accentColor: Color(0xFFF43F5E),
      defaultRegion: 'BR',
      supportedRegions: ['BR'],
      defaultProviderIds: [307],
      networkIds: [3290],
      languageTag: 'Brazil',
    ),
    FloxStreamingServiceSpec(
      id: 'vix',
      name: 'ViX',
      shortCode: 'ViX',
      accentColor: Color(0xFFF97316),
      defaultRegion: 'MX',
      supportedRegions: ['MX', 'US'],
      defaultProviderIds: [457],
      languageTag: 'LATAM',
    ),
    FloxStreamingServiceSpec(
      id: 'claro_video',
      name: 'Claro Video',
      shortCode: 'CLARO',
      accentColor: Color(0xFFDC2626),
      defaultRegion: 'MX',
      supportedRegions: ['MX'],
      defaultProviderIds: [167],
      languageTag: 'LATAM',
    ),
    FloxStreamingServiceSpec(
      id: 'mercado_play',
      name: 'Mercado Play',
      shortCode: 'MPLAY',
      accentColor: Color(0xFFFACC15),
      defaultRegion: 'MX',
      supportedRegions: ['MX', 'AR'],
      defaultProviderIds: const [],
      languageTag: 'LATAM · Free',
      useTypographicCard: true,
    ),
    // Niche & Sports
    FloxStreamingServiceSpec(
      id: 'dazn',
      name: 'DAZN',
      shortCode: 'DAZN',
      accentColor: Color(0xFFFACC15),
      defaultRegion: 'US',
      supportedRegions: ['US', 'GB'],
      defaultProviderIds: const [],
      languageTag: 'Live Sports',
      useTypographicCard: true,
      isSportsOnly: true,
      sportsLeagueKeys: ['ufc', 'champions_league', 'premier_league', 'nfl'],
      sportsKeywords: ['dazn', 'boxing', 'mma', 'ufc', 'fight', 'soccer', 'football'],
    ),
    FloxStreamingServiceSpec(
      id: 'espn_plus',
      name: 'ESPN+',
      shortCode: 'ESPN+',
      accentColor: Color(0xFFEF4444),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: const [],
      networkIds: [29],
      languageTag: 'Sports',
      useTypographicCard: true,
      isSportsOnly: true,
      sportsLeagueKeys: ['nfl', 'nba', 'mlb', 'nhl', 'mls', 'ufc', 'f1'],
      sportsKeywords: ['espn', 'sports', 'ufc', 'nhl', 'mlb', 'nfl', 'nba', 'mls'],
    ),
    FloxStreamingServiceSpec(
      id: 'f1_tv',
      name: 'F1 TV',
      shortCode: 'F1 TV',
      accentColor: Color(0xFFE10600),
      defaultRegion: 'US',
      supportedRegions: ['US', 'GB', 'IN'],
      defaultProviderIds: const [],
      languageTag: 'Motorsport',
      useTypographicCard: true,
      isSportsOnly: true,
      sportsLeagueKeys: ['f1'],
      sportsKeywords: ['f1', 'formula 1', 'formula one', 'motorsport', 'grand prix', 'sky sports f1'],
    ),
    FloxStreamingServiceSpec(
      id: 'nba_league_pass',
      name: 'NBA League Pass',
      shortCode: 'NBA',
      accentColor: Color(0xFF2563EB),
      defaultRegion: 'US',
      supportedRegions: ['US', 'IN'],
      defaultProviderIds: const [],
      languageTag: 'Basketball',
      useTypographicCard: true,
      isSportsOnly: true,
      sportsLeagueKeys: ['nba'],
      sportsKeywords: ['nba', 'basketball', 'league pass'],
    ),
    FloxStreamingServiceSpec(
      id: 'curiosity_stream',
      name: 'CuriosityStream',
      shortCode: 'CURIO',
      accentColor: Color(0xFFF59E0B),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: [190],
      languageTag: 'Docs · Science',
    ),
    FloxStreamingServiceSpec(
      id: 'nebula',
      name: 'Nebula',
      shortCode: 'NEBULA',
      accentColor: Color(0xFF38BDF8),
      defaultRegion: 'US',
      supportedRegions: ['US'],
      defaultProviderIds: const [],
      languageTag: 'Creators · Docs',
      useTypographicCard: true,
    ),
  ];

  /// Maps TMDB Movie genre IDs to their official TMDB TV Show equivalents
  /// (e.g., Action `28` -> `10759`, Sci-Fi `878` -> `10765`, War `10752` -> `10768`).
  static int tvGenreIdForMovieGenre(int movieGenreId) {
    return switch (movieGenreId) {
      28 || 12 => 10759, // Action / Adventure -> Action & Adventure
      878 || 14 => 10765, // Sci-Fi / Fantasy -> Sci-Fi & Fantasy
      10752 => 10768, // War -> War & Politics
      53 || 27 => 9648, // Thriller / Horror -> Mystery
      _ => movieGenreId,
    };
  }

  /// Verified official brand logos (TMDB `image.tmdb.org` paths + official
  /// high-res fallbacks) so every service renders its real logo immediately,
  /// automatically refreshed from live TMDB `/3/watch/providers` when configured.
  static const Map<int, String> verifiedFallbackLogos = {
    8: 'https://image.tmdb.org/t/p/w185/pbpMk2JmcoNnQwx5JGpXngfoWtp.jpg', // Netflix
    9: 'https://image.tmdb.org/t/p/w185/pvske1MyAoymrs5bguRfVqYiM9a.jpg', // Prime Video US
    119: 'https://image.tmdb.org/t/p/w185/pvske1MyAoymrs5bguRfVqYiM9a.jpg', // Prime Video IN
    2336: 'https://image.tmdb.org/t/p/w185/7Fl8ylPDclt3ZYgNbW2t7rbZE9I.jpg', // JioHotstar
    122: 'https://image.tmdb.org/t/p/w185/7Fl8ylPDclt3ZYgNbW2t7rbZE9I.jpg', // Hotstar
    337: 'https://image.tmdb.org/t/p/w185/97yvRBw1GzX7fXprcF80er19ot.jpg', // Disney+
    350: 'https://image.tmdb.org/t/p/w185/2E03IAZsX4ZaUqM7tXlctEPMGWS.jpg', // Apple TV+
    1899: 'https://image.tmdb.org/t/p/w185/jbe4gVSfRlbPTdESXhEKpornsfu.jpg', // Max / HBO Max
    384: 'https://image.tmdb.org/t/p/w185/jbe4gVSfRlbPTdESXhEKpornsfu.jpg', // HBO Max legacy
    15: 'https://image.tmdb.org/t/p/w185/bxBlRPEPpMVDc4jMhSrTf2339DW.jpg', // Hulu
    531: 'https://image.tmdb.org/t/p/w185/h5DcR0J2EESLitnhR8xLG1QymTE.jpg', // Paramount+
    34: 'https://image.tmdb.org/t/p/w185/efu1Cqc63XrPBoreYnf2mn0Nizj.jpg', // MGM+
    636: 'https://image.tmdb.org/t/p/w185/efu1Cqc63XrPBoreYnf2mn0Nizj.jpg', // MGM+
    583: 'https://image.tmdb.org/t/p/w185/efu1Cqc63XrPBoreYnf2mn0Nizj.jpg', // MGM+ alt
    258: 'https://www.google.com/s2/favicons?domain=criterionchannel.com&sz=256', // Criterion Channel
    99: 'https://www.google.com/s2/favicons?domain=shudder.com&sz=256', // Shudder
    151: 'https://www.google.com/s2/favicons?domain=britbox.com&sz=256', // BritBox
    87: 'https://www.google.com/s2/favicons?domain=acorn.tv&sz=256', // Acorn TV
    190: 'https://www.google.com/s2/favicons?domain=curiositystream.com&sz=256', // CuriosityStream
    73: 'https://image.tmdb.org/t/p/w185/zLYr7OPvpskMA4S79E3vlCi71iC.jpg', // Tubi
    11: 'https://image.tmdb.org/t/p/w185/fj9Y8iIMFUC6952HwxbGixTQPb7.jpg', // MUBI
    237: 'https://www.google.com/s2/favicons?domain=sonyliv.com&sz=256', // SonyLIV
    232: 'https://www.google.com/s2/favicons?domain=zee5.com&sz=256', // ZEE5 (exact provider_id 232; refreshed from TMDB IN)
    386: 'https://image.tmdb.org/t/p/w185/2aGrp1xw3qhwCYvNGAJZPdjfeeX.jpg', // Peacock
    300: 'https://image.tmdb.org/t/p/w185/dB8G41Q6tSL5NBisrIeqByfepBc.jpg', // Pluto TV
    207: 'https://www.google.com/s2/favicons?domain=therokuchannel.roku.com&sz=256', // The Roku Channel
    538: 'https://image.tmdb.org/t/p/w185/vLZKlXUNDcZR7ilvfY9Wr9k80FZ.jpg', // Plex
    561: 'https://www.google.com/s2/favicons?domain=lionsgateplay.com&sz=256', // Lionsgate Play
    219: 'https://image.tmdb.org/t/p/w185/9A1JSVmSxsyaBK4SUFsYVqbAYfW.jpg', // Amazon MX Player
    1898: 'https://image.tmdb.org/t/p/w185/68MNrwlkpF7WnmNPXLah69CR5cb.jpg', // Amazon MX Player
    515: 'https://image.tmdb.org/t/p/w185/9A1JSVmSxsyaBK4SUFsYVqbAYfW.jpg', // MX Player
    43: 'https://image.tmdb.org/t/p/w185/eWp5LdR4p4uKL0wACBBXapDV2lB.jpg', // Starz
    309: 'https://image.tmdb.org/t/p/w185/uW4dPCcbXaaFTyfL5HwhuDt5akK.jpg', // Sun NXT
    532: 'https://www.google.com/s2/favicons?domain=aha.video&sz=256', // Aha
    315: 'https://www.google.com/s2/favicons?domain=hoichoi.tv&sz=256', // Hoichoi
    482: 'https://www.google.com/s2/favicons?domain=manoramamax.com&sz=256', // ManoramaMAX
    510: 'https://www.google.com/s2/favicons?domain=discoveryplus.in&sz=256', // Discovery+ India
    474: 'https://www.google.com/s2/favicons?domain=shemaroome.com&sz=256', // ShemarooMe
    220: 'https://image.tmdb.org/t/p/w185/7Fl8ylPDclt3ZYgNbW2t7rbZE9I.jpg', // JioHotstar
    38: 'https://www.google.com/s2/favicons?domain=bbc.co.uk&sz=256', // BBC iPlayer
    344: 'https://www.google.com/s2/favicons?domain=viki.com&sz=256', // Rakuten Viki
    283: 'https://image.tmdb.org/t/p/w185/mXeC4TrcgdU6ltE9bCBCEORwSQR.jpg', // Crunchyroll
  };

  static final ValueNotifier<Map<int, String>> logoUrlsNotifier =
      ValueNotifier<Map<int, String>>(verifiedFallbackLogos);

  static bool _initialized = false;
  static Future<void>? _inFlightFetch;

  static String? logoUrlForService(
    FloxStreamingServiceSpec service,
    Map<int, String> logoMap,
  ) {
    if (service.useTypographicCard) return null;
    for (final id in service.defaultProviderIds) {
      final url = logoMap[id];
      if (url != null && url.isNotEmpty) return url;
    }
    for (final id in service.defaultProviderIds) {
      final fallback = verifiedFallbackLogos[id];
      if (fallback != null && fallback.isNotEmpty) return fallback;
    }
    return null;
  }

  static Future<void> ensureProviderLogosLoaded() {
    if (_inFlightFetch != null) return _inFlightFetch!;
    final future = _loadLogosInternal().whenComplete(() => _inFlightFetch = null);
    _inFlightFetch = future;
    return future;
  }

  static Future<void> _loadLogosInternal() async {
    final merged = <int, String>{
      ...verifiedFallbackLogos,
      ...logoUrlsNotifier.value,
    };
    bool cacheFresh = false;

    if (!_initialized) {
      _initialized = true;
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_logoCacheKey);
        final tsMs = prefs.getInt(_logoCacheTsKey) ?? 0;
        if (raw != null && raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            decoded.forEach((k, v) {
              final pid = int.tryParse(k.toString());
              final url = v?.toString().trim() ?? '';
              if (pid != null && url.isNotEmpty) {
                merged[pid] = url;
              }
            });
          }
        }
        if (tsMs > 0) {
          final age = DateTime.now().millisecondsSinceEpoch - tsMs;
          cacheFresh = age < _cacheTtl.inMilliseconds;
        }
        logoUrlsNotifier.value = Map<int, String>.unmodifiable(merged);
      } catch (_) {}
    } else if (logoUrlsNotifier.value.length > verifiedFallbackLogos.length) {
      cacheFresh = true;
    }

    final apiKey = await FloxProfileStorage.hydrateTmdbApiKeyFromPrefs();
    if (cacheFresh || apiKey.isEmpty) return;

    final wantedIds = <int>{
      for (final s in services) ...s.defaultProviderIds,
      for (final s in indianOttServices)
        if (!s.useTypographicCard) ...s.defaultProviderIds,
      for (final s in restOfWorldOttServices) ...s.defaultProviderIds,
    };

    try {
      const regions = [
        'US',
        'IN',
        'GB',
        'FR',
        'DE',
        'KR',
        'JP',
        'AU',
        'CA',
        'BR',
        'MX',
        'ES',
        'SE',
        'NZ',
        'HK',
      ];
      for (final path in const [
        '/3/watch/providers/movie',
        '/3/watch/providers/tv',
      ]) {
        await Future.wait([
          for (final region in regions)
            () async {
              try {
                final req = FloxIptvIngestionService.buildTmdbRequest(
                  path,
                  queryParameters: {
                    'language': 'en-US',
                    'watch_region': region,
                  },
                  apiKeyOrToken: apiKey,
                );
                final res = await FloxIptvIngestionService.resilientGet(
                  req.uri.toString(),
                  extraHeaders: req.headers,
                  timeout: const Duration(seconds: 6),
                );
                if (res.statusCode != 200) return;
                final decoded =
                    jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
                final list =
                    (decoded is Map ? decoded['results'] as List? : null) ??
                        const [];
                for (final raw in list) {
                  if (raw is! Map) continue;
                  final pid = raw['provider_id'] is int
                      ? raw['provider_id'] as int
                      : int.tryParse((raw['provider_id'] ?? '').toString());
                  if (pid == null || !wantedIds.contains(pid)) continue;
                  final logoPath = (raw['logo_path'] ?? '').toString().trim();
                  if (logoPath.isEmpty) continue;
                  final normLogo = logoPath.startsWith('/') ? logoPath : '/$logoPath';
                  merged[pid] = logoPath.startsWith('http')
                      ? FloxPosterArtwork.normalizeImageUrl(logoPath, isAvatar: true)
                      : 'https://image.tmdb.org/t/p/w185$normLogo';
                }
              } catch (_) {}
            }(),
        ]);
      }

      if (merged.isNotEmpty) {
        logoUrlsNotifier.value = Map<int, String>.unmodifiable(merged);
        try {
          final prefs = await SharedPreferences.getInstance();
          final serializable = <String, String>{
            for (final e in merged.entries) e.key.toString(): e.value,
          };
          await prefs.setString(_logoCacheKey, jsonEncode(serializable));
          await prefs.setInt(
            _logoCacheTsKey,
            DateTime.now().millisecondsSinceEpoch,
          );
        } catch (_) {}
      }
    } catch (_) {}
  }
}

/// Horizontal dark rounded brand rail displaying the 23 streaming services
/// right above the Genres rail on Home and Discover.
class FloxServicesRailSection extends StatefulWidget {
  final String title;
  final List<FloxStreamingServiceSpec>? customServices;
  final FloxStreamingServiceSpec? allOttService;
  final String? orderStorageKey; // 'indian_ott' or 'world_ott'
  final EdgeInsetsGeometry headerPadding;
  final EdgeInsetsGeometry listPadding;
  final VoidCallback? onMoveLeftFromFirst;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final ValueChanged<int>? onItemFocused;
  final VoidCallback? onHeaderReorderRequested;
  final FocusNode? firstCardFocusNode;

  const FloxServicesRailSection({
    super.key,
    this.title = 'Services',
    this.customServices,
    this.allOttService,
    this.orderStorageKey,
    this.headerPadding = const EdgeInsets.symmetric(horizontal: 44),
    this.listPadding = const EdgeInsets.symmetric(horizontal: 44, vertical: 10),
    this.onMoveLeftFromFirst,
    this.onMoveUp,
    this.onMoveDown,
    this.onItemFocused,
    this.onHeaderReorderRequested,
    this.firstCardFocusNode,
  });

  @override
  State<FloxServicesRailSection> createState() =>
      _FloxServicesRailSectionState();
}

class _FloxServicesRailSectionState extends State<FloxServicesRailSection> {
  String? _movingServiceId;
  final Map<String, FocusNode> _tileNodes = {};

  @override
  void initState() {
    super.initState();
    unawaited(FloxWatchProviderCatalog.ensureProviderLogosLoaded());
  }

  @override
  void dispose() {
    for (final n in _tileNodes.values) {
      if (n != widget.firstCardFocusNode) n.dispose();
    }
    _tileNodes.clear();
    super.dispose();
  }

  List<FloxStreamingServiceSpec> _orderedServices() {
    final base = widget.customServices ?? FloxWatchProviderCatalog.services;
    final store = FloxHomeLayoutStore.instance;
    final savedIds = widget.orderStorageKey == 'indian_ott'
        ? store.indianOttOrder
        : (widget.orderStorageKey == 'world_ott'
            ? store.worldOttOrder
            : const <String>[]);
    final List<FloxStreamingServiceSpec> ordered;
    if (savedIds.isEmpty) {
      ordered = base;
    } else {
      final byId = {for (final s in base) s.id: s};
      final out = <FloxStreamingServiceSpec>[];
      for (final id in savedIds) {
        final s = byId.remove(id);
        if (s != null) out.add(s);
      }
      out.addAll(byId.values);
      ordered = out;
    }
    return ordered;
  }

  void _focusIndex(int targetIndex) {
    final services = _orderedServices();
    if (targetIndex < 0 || targetIndex >= services.length) return;
    final svc = services[targetIndex];
    final node = targetIndex == 0 && widget.firstCardFocusNode != null
        ? widget.firstCardFocusNode!
        : _tileNodes[svc.id];
    if (node != null && node.canRequestFocus) {
      node.requestFocus();
    }
  }

  Future<void> _swapMoving(int delta) async {
    final movingId = _movingServiceId;
    if (movingId == null) return;
    final list = List<FloxStreamingServiceSpec>.from(_orderedServices());
    final idx = list.indexWhere((s) => s.id == movingId);
    if (idx < 0) return;
    final nextIdx = (idx + delta).clamp(0, list.length - 1);
    if (nextIdx == idx) return;
    final item = list.removeAt(idx);
    list.insert(nextIdx, item);
    final ids = list.map((s) => s.id).toList();
    if (widget.orderStorageKey == 'indian_ott') {
      await FloxHomeLayoutStore.instance.setIndianOttOrder(ids);
    } else if (widget.orderStorageKey == 'world_ott') {
      await FloxHomeLayoutStore.instance.setWorldOttOrder(ids);
    }
    if (mounted) {
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final node = _tileNodes[movingId];
        if (mounted && node != null && node.canRequestFocus) {
          node.requestFocus();
        }
      });
    }
  }

  void _openServiceCatalog(FloxStreamingServiceSpec service) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxServiceCatalogScreen.forService(service),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: FloxHomeLayoutStore.instance,
      builder: (context, _) {
        final services = _orderedServices();
        final isMovingAny = _movingServiceId != null;

        return Padding(
          padding: const EdgeInsets.only(top: 18),
          child: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: widget.headerPadding,
                  child: Row(
                    children: [
                      GestureDetector(
                        onLongPress: widget.onHeaderReorderRequested,
                        child: Text(
                          widget.title,
                          style: const TextStyle(
                            fontSize: FloxTypography.sectionHeaderSize,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF14161D),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF262A36)),
                        ),
                        child: Text(
                          '${services.length}',
                          style: const TextStyle(
                            color: Color(0xFF38BDF8),
                            fontSize: FloxTypography.badgeSize,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (isMovingAny) ...[
                        const SizedBox(width: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF59E0B)
                                .withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: const Color(0xFFF59E0B),
                            ),
                          ),
                          child: const Text(
                            '◄ MOVE MODE ► Press Left/Right to move • Select to place',
                            style: TextStyle(
                              color: Color(0xFFFDE68A),
                              fontSize: FloxTypography.badgeSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ] else if (widget.orderStorageKey != null) ...[
                        const SizedBox(width: 10),
                        Text(
                          'Hold Select to reorder',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.36),
                            fontSize: FloxTypography.badgeSize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Padding(
                  padding: widget.listPadding,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      const cardW = 132.0;
                      const gap = 14.0;
                      final cols = ((constraints.maxWidth + gap) / (cardW + gap))
                          .floor()
                          .clamp(1, services.isEmpty ? 1 : services.length);
                      final lastRow = services.isEmpty
                          ? 0
                          : (services.length - 1) ~/ cols;
                      return ValueListenableBuilder<Map<int, String>>(
                        valueListenable:
                            FloxWatchProviderCatalog.logoUrlsNotifier,
                        builder: (_, logoMap, _) => Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: List.generate(services.length, (index) {
                            final svc = services[index];
                            final logoUrl =
                                FloxWatchProviderCatalog.logoUrlForService(
                              svc,
                              logoMap,
                            );
                            final node = index == 0 &&
                                    widget.firstCardFocusNode != null
                                ? widget.firstCardFocusNode!
                                : _tileNodes.putIfAbsent(
                                    svc.id,
                                    () => FocusNode(
                                      debugLabel: 'ott_${svc.id}',
                                    ),
                                  );
                            final isMovingThis = _movingServiceId == svc.id;
                            final row = index ~/ cols;
                            final col = index % cols;
                            return _ServiceBrandCard(
                              focusNode: node,
                              service: svc,
                              logoUrl: logoUrl,
                              isMoving: isMovingThis,
                              onFocusChange: (f) {
                                if (f) widget.onItemFocused?.call(index);
                              },
                              onMoveLeft: isMovingThis
                                  ? () => unawaited(_swapMoving(-1))
                                  : (col == 0
                                      ? widget.onMoveLeftFromFirst
                                      : () => _focusIndex(index - 1)),
                              onMoveRight: isMovingThis
                                  ? () => unawaited(_swapMoving(1))
                                  : (col + 1 < cols &&
                                          index + 1 < services.length
                                      ? () => _focusIndex(index + 1)
                                      : null),
                              onMoveUp: isMovingThis
                                  ? () {}
                                  : (row == 0
                                      ? widget.onMoveUp
                                      : () => _focusIndex(index - cols)),
                              onMoveDown: isMovingThis
                                  ? () {}
                                  : (row == lastRow
                                      ? widget.onMoveDown
                                      : () => _focusIndex(
                                            (index + cols)
                                                .clamp(0, services.length - 1),
                                          )),
                              onBack: isMovingThis
                                  ? () =>
                                      setState(() => _movingServiceId = null)
                                  : null,
                              onLongPress: widget.orderStorageKey != null
                                  ? () => setState(() {
                                        _movingServiceId =
                                            isMovingThis ? null : svc.id;
                                      })
                                  : null,
                              onTap: () {
                                if (isMovingThis) {
                                  setState(() => _movingServiceId = null);
                                  return;
                                }
                                _openServiceCatalog(svc);
                              },
                            );
                          }),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ServiceBrandCard extends StatelessWidget {
  final FocusNode? focusNode;
  final FloxStreamingServiceSpec service;
  final String? logoUrl;
  final bool isMoving;
  final ValueChanged<bool>? onFocusChange;
  final VoidCallback? onMoveLeft;
  final VoidCallback? onMoveRight;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback? onBack;
  final VoidCallback? onLongPress;
  final VoidCallback onTap;

  const _ServiceBrandCard({
    this.focusNode,
    required this.service,
    this.logoUrl,
    this.isMoving = false,
    this.onFocusChange,
    this.onMoveLeft,
    this.onMoveRight,
    this.onMoveUp,
    this.onMoveDown,
    this.onBack,
    this.onLongPress,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: service.name,
      button: true,
      child: Tooltip(
        message: service.name,
        waitDuration: const Duration(milliseconds: 500),
        child: SizedBox(
          width: 132,
          height: 92,
          child: FloxTvFocusable(
            focusNode: focusNode,
            borderRadius: BorderRadius.circular(16),
            scaleOnFocus: isMoving ? 1.09 : 1.06,
            onFocusChange: onFocusChange,
            onLongPress: onLongPress,
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                return KeyEventResult.ignored;
              }
              if (isTvBackKey(event.logicalKey) && onBack != null) {
                onBack!();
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
            onTap: onTap,
            builder: (_, focused) {
              final borderCol = isMoving
                  ? const Color(0xFFF59E0B)
                  : (focused
                      ? const Color(0xFF38BDF8)
                      : const Color(0xFF262A36));
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 110),
                    curve: Curves.easeOut,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: service.useDarkLogoSurface
                          ? const Color(0xFF111827)
                          : (focused
                              ? const Color(0xFF1A202D)
                              : const Color(0xFF14161D)),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: borderCol,
                        width: (focused || isMoving) ? 2.5 : 1.4,
                      ),
                      boxShadow: (focused || isMoving)
                          ? [
                              BoxShadow(
                                color: borderCol.withValues(alpha: 0.45),
                                blurRadius: 16,
                                spreadRadius: 0.8,
                              ),
                            ]
                          : null,
                    ),
                    alignment: Alignment.center,
                    child: service.id == 'jiohotstar'
                        ? const _JioHotstarVibrantBadge()
                        : service.id == 'fancode'
                            ? const _FanCodeSportsEmblem()
                            : (!service.useTypographicCard &&
                                ((service.localLogoAsset != null &&
                                        service.localLogoAsset!.isNotEmpty) ||
                                    (logoUrl != null && logoUrl!.isNotEmpty)))
                        ? Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: (service.localLogoAsset != null &&
                                        service.localLogoAsset!.isNotEmpty)
                                    ? Image.asset(
                                        service.localLogoAsset!,
                                        width: service.languageTag.isNotEmpty
                                            ? 50
                                            : 60,
                                        height: service.languageTag.isNotEmpty
                                            ? 50
                                            : 60,
                                        fit: BoxFit.contain,
                                        filterQuality: FilterQuality.medium,
                                        errorBuilder: (_, _, _) =>
                                            _ServiceFallbackWordmark(
                                          service: service,
                                        ),
                                      )
                                    : Image.network(
                                        logoUrl!,
                                        width: service.languageTag.isNotEmpty
                                            ? 50
                                            : 60,
                                        height: service.languageTag.isNotEmpty
                                            ? 50
                                            : 60,
                                        fit: BoxFit.contain,
                                        filterQuality: FilterQuality.medium,
                                        headers: kIsWeb
                                            ? null
                                            : FloxPosterArtwork
                                                .defaultImageHeaders,
                                        webHtmlElementStrategy:
                                            WebHtmlElementStrategy.prefer,
                                        errorBuilder: (_, _, _) =>
                                            _ServiceFallbackWordmark(
                                          service: service,
                                        ),
                                      ),
                              ),
                              if (service.languageTag.isNotEmpty) ...[
                                const SizedBox(height: 5),
                                Text(
                                  service.languageTag,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: focused
                                        ? const Color(0xFF7DD3FC)
                                        : Colors.white60,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ],
                            ],
                          )
                        : _ServiceFallbackWordmark(service: service),
                  ),
                  if (isMoving)
                    Positioned(
                      top: -10,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF59E0B),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            '◄ MOVE ►',
                            style: TextStyle(
                              color: Color(0xFF0A111F),
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _FanCodeSportsEmblem extends StatelessWidget {
  final bool compact;
  const _FanCodeSportsEmblem({this.compact = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 4 : 6,
        vertical: compact ? 4 : 6,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(compact ? 10 : 11),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF1F0A14),
            Color(0xFF7F1D1D),
            Color(0xFFDC2626),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFEF4444).withValues(alpha: 0.34),
            blurRadius: 10,
            spreadRadius: 0.5,
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: compact ? 22 : 30,
            height: compact ? 22 : 30,
            child: CustomPaint(
              painter: _FanCodeCrestPainter(),
            ),
          ),
          if (!compact) ...[
            const SizedBox(height: 5),
            const Text(
              'FanCode',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white,
                fontSize: 12.5,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.3,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'LIVE SPORTS',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.85),
                fontSize: 8.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FanCodeCrestPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final shield = Path()
      ..moveTo(w * 0.5, h * 0.06)
      ..lineTo(w * 0.90, h * 0.22)
      ..lineTo(w * 0.84, h * 0.64)
      ..quadraticBezierTo(w * 0.74, h * 0.88, w * 0.50, h * 0.96)
      ..quadraticBezierTo(w * 0.26, h * 0.88, w * 0.16, h * 0.64)
      ..lineTo(w * 0.10, h * 0.22)
      ..close();

    final shieldPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFFFFFF), Color(0xFFFCA5A5)],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(shield, shieldPaint);

    // Crisp red sports bolt / play-wing inside crest
    final bolt = Path()
      ..moveTo(w * 0.56, h * 0.22)
      ..lineTo(w * 0.34, h * 0.54)
      ..lineTo(w * 0.50, h * 0.54)
      ..lineTo(w * 0.42, h * 0.80)
      ..lineTo(w * 0.68, h * 0.45)
      ..lineTo(w * 0.52, h * 0.45)
      ..close();
    canvas.drawPath(
      bolt,
      Paint()..color = const Color(0xFFB91C1C),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _JioHotstarVibrantBadge extends StatelessWidget {
  const _JioHotstarVibrantBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(11),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF0F2C8C),
            Color(0xFF6B21A8),
            Color(0xFFE11D74),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFE11D74).withValues(alpha: 0.35),
            blurRadius: 10,
            spreadRadius: 0.5,
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 30,
            height: 30,
            child: CustomPaint(
              painter: _JioHotstarStarPainter(),
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'JioHotstar',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white,
              fontSize: 12.5,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.3,
              shadows: [
                Shadow(
                  color: Color(0x88000000),
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _JioHotstarStarPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final outer = size.width * 0.48;
    final inner = size.width * 0.14;
    final diagOuter = size.width * 0.28;

    final path = Path()
      ..moveTo(cx, cy - outer)
      ..lineTo(cx + inner * 0.72, cy - inner * 0.72)
      ..lineTo(cx + diagOuter, cy - diagOuter)
      ..lineTo(cx + inner, cy - inner * 0.45)
      ..lineTo(cx + outer, cy)
      ..lineTo(cx + inner, cy + inner * 0.45)
      ..lineTo(cx + diagOuter, cy + diagOuter)
      ..lineTo(cx + inner * 0.72, cy + inner * 0.72)
      ..lineTo(cx, cy + outer)
      ..lineTo(cx - inner * 0.72, cy + inner * 0.72)
      ..lineTo(cx - diagOuter, cy + diagOuter)
      ..lineTo(cx - inner, cy + inner * 0.45)
      ..lineTo(cx - outer, cy)
      ..lineTo(cx - inner, cy - inner * 0.45)
      ..lineTo(cx - diagOuter, cy - diagOuter)
      ..lineTo(cx - inner * 0.72, cy - inner * 0.72)
      ..close();

    final glowPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.48)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.0);
    canvas.drawPath(path, glowPaint);

    final starPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.white, Color(0xFFFDE68A)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(path, starPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ServiceFallbackWordmark extends StatelessWidget {
  final FloxStreamingServiceSpec service;

  const _ServiceFallbackWordmark({required this.service});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            service.accentColor.withValues(alpha: 0.24),
            const Color(0xFF0E131F),
          ],
        ),
        border: Border.all(
          color: service.accentColor.withValues(alpha: 0.42),
          width: 1.0,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            service.name,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: FloxTypography.subtitleSize,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.2,
              height: 1.12,
            ),
          ),
          if (service.languageTag.isNotEmpty) ...[
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              decoration: BoxDecoration(
                color: service.accentColor.withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                service.languageTag,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.9),
                  fontSize: 9.0,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.2,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Horizontal Genres rail with curated TMDB backdrop poster cards and
/// Launcher-style Hold, Select & Move reordering.
class FloxGenresRailSection extends StatefulWidget {
  final EdgeInsetsGeometry headerPadding;
  final EdgeInsetsGeometry listPadding;
  final VoidCallback? onMoveLeftFromFirst;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final ValueChanged<int>? onItemFocused;
  final VoidCallback? onHeaderReorderRequested;
  final FocusNode? firstCardFocusNode;

  const FloxGenresRailSection({
    super.key,
    this.headerPadding = const EdgeInsets.symmetric(horizontal: 44),
    this.listPadding = const EdgeInsets.symmetric(horizontal: 44, vertical: 12),
    this.onMoveLeftFromFirst,
    this.onMoveUp,
    this.onMoveDown,
    this.onItemFocused,
    this.onHeaderReorderRequested,
    this.firstCardFocusNode,
  });

  @override
  State<FloxGenresRailSection> createState() => _FloxGenresRailSectionState();
}

class _FloxGenresRailSectionState extends State<FloxGenresRailSection> {
  String? _movingGenreId;
  final Map<String, FocusNode> _tileNodes = {};

  @override
  void dispose() {
    for (final n in _tileNodes.values) {
      if (n != widget.firstCardFocusNode) n.dispose();
    }
    _tileNodes.clear();
    super.dispose();
  }

  List<FloxGenrePreset> _orderedGenres() {
    final isKid = ParentalControlService.instance.isKidProfile;
    final base = FloxWatchProviderCatalog.genres.where((g) {
      if (isKid && ParentalControlService.instance.isAdultLabel(g.name)) {
        return false;
      }
      return !ParentalControlService.instance.isProfileBlockedGenre(g.name);
    }).toList(growable: false);
    final savedIds = FloxHomeLayoutStore.instance.genreOrder;
    if (savedIds.isEmpty) return base;
    final byId = {for (final g in base) g.id: g};
    final out = <FloxGenrePreset>[];
    for (final id in savedIds) {
      final g = byId.remove(id);
      if (g != null) out.add(g);
    }
    out.addAll(byId.values);
    return out;
  }

  Future<void> _swapMoving(int delta) async {
    final movingId = _movingGenreId;
    if (movingId == null) return;
    final list = List<FloxGenrePreset>.from(_orderedGenres());
    final idx = list.indexWhere((g) => g.id == movingId);
    if (idx < 0) return;
    final nextIdx = (idx + delta).clamp(0, list.length - 1);
    if (nextIdx == idx) return;
    final item = list.removeAt(idx);
    list.insert(nextIdx, item);
    await FloxHomeLayoutStore.instance.setGenreOrder(
      list.map((g) => g.id).toList(),
    );
    if (mounted) {
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final node = _tileNodes[movingId];
        if (mounted && node != null && node.canRequestFocus) {
          node.requestFocus();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        FloxHomeLayoutStore.instance,
        ParentalControlService.instance.isAdultUnlockedNotifier,
        FloxProfileStorage.activeProfileNotifier,
      ]),
      builder: (context, _) {
        final genres = _orderedGenres();
        final isMovingAny = _movingGenreId != null;

        return Padding(
          padding: const EdgeInsets.only(top: 18),
          child: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: widget.headerPadding,
                  child: Row(
                    children: [
                      GestureDetector(
                        onLongPress: widget.onHeaderReorderRequested,
                        child: const Text(
                          'Genres',
                          style: TextStyle(
                            fontSize: FloxTypography.sectionHeaderSize,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      if (isMovingAny) ...[
                        const SizedBox(width: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF59E0B)
                                .withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: const Color(0xFFF59E0B),
                            ),
                          ),
                          child: const Text(
                            '◄ MOVE MODE ► Press Left/Right to move • Select to place',
                            style: TextStyle(
                              color: Color(0xFFFDE68A),
                              fontSize: FloxTypography.badgeSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ] else ...[
                        const SizedBox(width: 10),
                        Text(
                          'Hold Select to reorder',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.36),
                            fontSize: FloxTypography.badgeSize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: 132,
                  child: ListView.separated(
                    clipBehavior: Clip.none,
                    padding: widget.listPadding,
                    scrollDirection: Axis.horizontal,
                    itemCount: genres.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 14),
                    itemBuilder: (context, index) {
                      final genre = genres[index];
                      final backdropUrl = genre.backdropUrl.isNotEmpty
                          ? genre.backdropUrl
                          : (FloxWatchProviderCatalog.genreBackdrops[genre.id] ??
                              '');
                      final isMovingThis = _movingGenreId == genre.id;
                      final node =
                          index == 0 && widget.firstCardFocusNode != null
                              ? widget.firstCardFocusNode!
                              : _tileNodes.putIfAbsent(
                                  genre.id,
                                  () => FocusNode(
                                    debugLabel: 'genre_${genre.id}',
                                  ),
                                );

                      return FloxTvFocusable(
                        focusNode: node,
                        borderRadius: BorderRadius.circular(14),
                        scaleOnFocus: isMovingThis ? 1.09 : 1.07,
                        onFocusChange: (f) {
                          if (f) widget.onItemFocused?.call(index);
                        },
                        onLongPress: () => setState(() {
                          _movingGenreId = isMovingThis ? null : genre.id;
                        }),
                        onKeyEvent: (_, event) {
                          if (event is! KeyDownEvent &&
                              event is! KeyRepeatEvent) {
                            return KeyEventResult.ignored;
                          }
                          if (isTvBackKey(event.logicalKey) && isMovingThis) {
                            setState(() => _movingGenreId = null);
                            return KeyEventResult.handled;
                          }
                          if (event.logicalKey ==
                              LogicalKeyboardKey.arrowLeft) {
                            if (isMovingThis) {
                              unawaited(_swapMoving(-1));
                              return KeyEventResult.handled;
                            }
                            if (index == 0 &&
                                widget.onMoveLeftFromFirst != null) {
                              widget.onMoveLeftFromFirst!();
                              return KeyEventResult.handled;
                            }
                          }
                          if (event.logicalKey ==
                                  LogicalKeyboardKey.arrowRight &&
                              isMovingThis) {
                            unawaited(_swapMoving(1));
                            return KeyEventResult.handled;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                            if (isMovingThis) return KeyEventResult.handled;
                            if (widget.onMoveUp != null) {
                              widget.onMoveUp!();
                              return KeyEventResult.handled;
                            }
                          }
                          if (event.logicalKey ==
                              LogicalKeyboardKey.arrowDown) {
                            if (isMovingThis) return KeyEventResult.handled;
                            if (widget.onMoveDown != null) {
                              widget.onMoveDown!();
                              return KeyEventResult.handled;
                            }
                          }
                          return KeyEventResult.ignored;
                        },
                        onTap: () async {
                          if (isMovingThis) {
                            setState(() => _movingGenreId = null);
                            return;
                          }
                          if (FloxRatingsFilterChip.isGenreNameLocked(
                            genre.name,
                          )) {
                            final ok =
                                await FloxRatingsFilterChip.ensureGenreUnlocked(
                              context,
                              genre.name,
                            );
                            if (!ok || !context.mounted) return;
                          }
                          if (!context.mounted) return;
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  FloxServiceCatalogScreen.forGenre(genre),
                            ),
                          );
                        },
                        builder: (_, focused) {
                          final glowColor = isMovingThis
                              ? const Color(0xFFF59E0B)
                              : (focused
                                  ? genre.accentColor
                                  : const Color(0xFF262A36));
                          return Stack(
                            clipBehavior: Clip.none,
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 120),
                                width: 186,
                                height: 106,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: glowColor,
                                    width: (focused || isMovingThis) ? 2.5 : 1.2,
                                  ),
                                  boxShadow: (focused || isMovingThis)
                                      ? [
                                          BoxShadow(
                                            color:
                                                glowColor.withValues(alpha: 0.5),
                                            blurRadius: 18,
                                            spreadRadius: 1.0,
                                          ),
                                        ]
                                      : null,
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      FloxPosterArtwork(
                                        primaryUrl: backdropUrl.replaceFirst(
                                          '/t/p/w780/',
                                          '/t/p/w500/',
                                        ),
                                        title: genre.name,
                                        accentColor: genre.accentColor,
                                        isBackdrop: true,
                                        cacheWidth: 500,
                                        fit: BoxFit.cover,
                                      ),
                                      Container(
                                        decoration: const BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topCenter,
                                            end: Alignment.bottomCenter,
                                            stops: [0.50, 0.78, 1.0],
                                            colors: [
                                              Colors.transparent,
                                              Color(0x73090B10),
                                              Color(0xE0090B10),
                                            ],
                                          ),
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Container(
                                                  padding:
                                                      const EdgeInsets.all(6),
                                                  decoration: BoxDecoration(
                                                    color:
                                                        const Color(0xCC090B10),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            8),
                                                    border: Border.all(
                                                      color: genre.accentColor
                                                          .withValues(
                                                              alpha: 0.65),
                                                    ),
                                                  ),
                                                  child: Icon(
                                                    genre.icon,
                                                    size: 16,
                                                    color: genre.accentColor,
                                                  ),
                                                ),
                                                if (FloxRatingsFilterChip
                                                    .isGenreNameLocked(
                                                        genre.name)) ...[
                                                  const SizedBox(width: 6),
                                                  Container(
                                                    padding:
                                                        const EdgeInsets.all(4),
                                                    decoration: BoxDecoration(
                                                      color: const Color(
                                                          0xCC090B10),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              6),
                                                      border: Border.all(
                                                        color: const Color(
                                                                0xFFFBBF24)
                                                            .withValues(
                                                                alpha: 0.7),
                                                      ),
                                                    ),
                                                    child: const Icon(
                                                      Icons
                                                          .lock_outline_rounded,
                                                      size: 12,
                                                      color: Color(0xFFFBBF24),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                            Text(
                                              genre.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize:
                                                    FloxTypography.bodyTitleSize,
                                                fontWeight: FontWeight.w900,
                                                letterSpacing: 0.2,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (isMovingThis)
                                Positioned(
                                  top: -10,
                                  left: 0,
                                  right: 0,
                                  child: Center(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF59E0B),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text(
                                        '◄ MOVE ►',
                                        style: TextStyle(
                                          color: Color(0xFF0A111F),
                                          fontSize: 9,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _TmdbDiscoverTitle {
  final String tmdbId;
  final String mediaType; // 'movie' or 'series'
  final String title;
  final String rating;
  final String meta;
  final String synopsis;
  final String posterUrl;
  final String backdropUrl;
  final String categoryBadge;
  final String year;

  const _TmdbDiscoverTitle({
    required this.tmdbId,
    required this.mediaType,
    required this.title,
    required this.rating,
    required this.meta,
    required this.synopsis,
    required this.posterUrl,
    required this.backdropUrl,
    this.categoryBadge = '',
    this.year = '',
  });
}

/// Dedicated catalog browser for any TMDB Watch Provider Service (or Genre),
/// offering D-pad focusable Movies & TV Shows tabs and paginated `/discover` results.
class FloxServiceCatalogScreen extends StatefulWidget {
  final FloxStreamingServiceSpec? service;
  final FloxGenrePreset? genre;
  final FloxGenrePreset? filterGenre;
  final int? studioId;
  final String? studioName;
  final bool studioIsNetwork;
  final String? originCountry;
  final bool initialIsTv;

  const FloxServiceCatalogScreen._({
    this.service,
    this.genre,
    this.filterGenre,
    this.studioId,
    this.studioName,
    this.studioIsNetwork = false,
    this.originCountry,
    this.initialIsTv = false,
  });

  factory FloxServiceCatalogScreen.forService(
    FloxStreamingServiceSpec service, {
    FloxGenrePreset? filterGenre,
    String? originCountry,
    bool initialIsTv = false,
  }) =>
      FloxServiceCatalogScreen._(
        service: service,
        filterGenre: filterGenre,
        originCountry: originCountry,
        initialIsTv: initialIsTv,
      );

  factory FloxServiceCatalogScreen.forGenre(
    FloxGenrePreset genre, {
    String? originCountry,
    bool initialIsTv = false,
  }) =>
      FloxServiceCatalogScreen._(
        genre: genre,
        originCountry: originCountry,
        initialIsTv: initialIsTv,
      );

  factory FloxServiceCatalogScreen.forStudio({
    int? studioId,
    required String studioName,
    bool isNetwork = false,
    String? originCountry,
    bool initialIsTv = false,
  }) =>
      FloxServiceCatalogScreen._(
        studioId: studioId,
        studioName: studioName,
        studioIsNetwork: isNetwork,
        originCountry: originCountry,
        initialIsTv: initialIsTv,
      );

  @override
  State<FloxServiceCatalogScreen> createState() =>
      _FloxServiceCatalogScreenState();
}

class _FloxServiceCatalogScreenState extends State<FloxServiceCatalogScreen> {
  final ScrollController _scrollController = ScrollController();
  final Map<FloxMediaCategory, FocusNode> _categoryTabNodes = {
    for (final c in FloxMediaCategory.values)
      c: FocusNode(debugLabel: 'svc_cat_${c.name}'),
  };

  FloxMediaCategory _selectedCategory = FloxMediaCategory.all;
  late String _activeRegion;
  String _sortMode = 'newest';
  String _selectedCountry = '';
  FloxGenreOption _selectedGenreOption = FloxGenres.all;
  FloxRatingFilterOption _selectedRating = FloxDiscoverFilters.allRatings;
  FloxYearFilterOption _selectedYear = FloxDiscoverFilters.allYears;
  FloxLanguageFilterOption _selectedLanguage =
      FloxDiscoverFilters.allLanguages;
  bool _isLoading = true;
  bool _isLoadingMore = false;
  String? _errorText;
  int _page = 1;
  int _totalPages = 1;
  bool _allowRestricted = false;
  final List<_TmdbDiscoverTitle> _items = [];
  final Map<String, ({List<_TmdbDiscoverTitle> items, int page, int totalPages})>
      _tabCache = {};

  // FanCode Sports-Only state
  String _fanCodeTab = 'all'; // 'all', 'live', 'upcoming', 'replays'
  String _fanCodeSportFilter = 'All Sports';
  List<SportsFixture> _fanCodeFixtures = const [];
  List<IptvChannelEntry> _fanCodeIptvChannels = const [];

  bool get _isFanCode =>
      widget.service?.isSportsOnly == true || widget.service?.id == 'fancode';

  static const List<({String code, String label})> _countryOptions = [
    (code: '', label: 'All Countries'),
    (code: 'IN', label: 'India (IN)'),
    (code: 'US', label: 'United States (US)'),
    (code: 'GB', label: 'United Kingdom (UK)'),
    (code: 'NL', label: 'Netherlands (NL)'),
    (code: 'AU', label: 'Australia (AU)'),
    (code: 'CA', label: 'Canada (CA)'),
    (code: 'JP', label: 'Japan (JP)'),
    (code: 'KR', label: 'South Korea (KR)'),
    (code: 'FR', label: 'France (FR)'),
    (code: 'DE', label: 'Germany (DE)'),
    (code: 'ES', label: 'Spain (ES)'),
  ];

  static const List<({String id, String label})> _sortOptions = [
    (id: 'newest', label: 'New & Recent'),
    (id: 'popular', label: 'Popular / Trending'),
    (id: 'top_rated', label: 'Top Rated'),
  ];

  FloxGenreOption get _effectiveGenreOption {
    if (widget.genre != null) {
      return FloxGenres.byId(widget.genre!.id);
    }
    return _selectedGenreOption;
  }

  bool get _hasActiveDropdownFilters =>
      _sortMode != 'newest' ||
      _selectedCountry.isNotEmpty ||
      (widget.genre == null && !_selectedGenreOption.isAll) ||
      !_selectedRating.isAll ||
      !_selectedYear.isAll ||
      !_selectedLanguage.isAll;

  String get _sortLabel => _sortOptions
      .firstWhere((o) => o.id == _sortMode, orElse: () => _sortOptions.first)
      .label;

  String get _countryLabel => _countryOptions
      .firstWhere(
        (o) => o.code == _selectedCountry,
        orElse: () => _countryOptions.first,
      )
      .label;

  String get _genreLabel => _effectiveGenreOption.label;

  String get _effectiveMaturityCode {
    final unlocked = ParentalControlService.instance.isAdultUnlocked;
    final maxR = ParentalControlService.instance.effectiveMaxRating;
    if (unlocked && maxR.isEmpty) return 'UNRESTRICTED';
    final fallback =
        ParentalControlService.instance.isKidProfile ? 'PG' : 'PG-13';
    return FloxMaturityRatings.normalizeCode(maxR.isEmpty ? fallback : maxR);
  }

  String get _headerTitle {
    final base = widget.studioName ??
        widget.service?.name ??
        widget.genre?.name ??
        'Catalog';
    final tags = <String>[
      if (widget.studioName != null)
        widget.studioIsNetwork ? 'Network' : 'Studio',
      if (widget.genre == null && !_selectedGenreOption.isAll)
        _selectedGenreOption.label,
      if (_selectedCountry.isNotEmpty) _selectedCountry,
    ];
    return tags.isEmpty ? base : '$base • ${tags.join(' · ')}';
  }

  Color get _accentColor =>
      widget.service?.accentColor ??
      widget.genre?.accentColor ??
      const Color(0xFF38BDF8);

  String get _cacheKey {
    final providerId = widget.studioName != null
        ? 'studio_${widget.studioIsNetwork ? 'net' : 'co'}_${widget.studioId ?? widget.studioName!.toLowerCase()}'
        : (widget.service?.id ?? widget.genre?.id ?? 'generic');
    final providerIds = widget.service?.providerQueryForRegion(_activeRegion) ?? '';
    return FloxOttCatalogRepository.buildCacheKey(
      providerId: '${providerId}_$providerIds',
      watchRegion: _activeRegion,
      mediaType: _selectedCategory.storageKey,
      sortMode: _sortMode,
      genreId: _effectiveGenreOption.id,
      originCountry: _selectedCountry,
      extraFilterKey:
          'r:${_selectedRating.id}|m:$_effectiveMaturityCode|y:${_selectedYear.id}|l:${_selectedLanguage.code}',
    );
  }

  @override
  void didUpdateWidget(covariant FloxServiceCatalogScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service?.id != widget.service?.id ||
        oldWidget.genre?.id != widget.genre?.id ||
        oldWidget.studioId != widget.studioId ||
        oldWidget.studioName != widget.studioName ||
        oldWidget.studioIsNetwork != widget.studioIsNetwork ||
        oldWidget.filterGenre?.id != widget.filterGenre?.id ||
        oldWidget.originCountry != widget.originCountry) {
      _tabCache.clear();
      final svc = widget.service;
      if (svc != null) {
        final configuredRegion =
            FloxSettingsStore.watchRegion.trim().toUpperCase();
        _activeRegion = svc.supportedRegions.contains(configuredRegion)
            ? configuredRegion
            : svc.defaultRegion;
      }
      unawaited(_loadPage(reset: true));
    }
  }

  @override
  void initState() {
    super.initState();
    _selectedCategory =
        widget.initialIsTv ? FloxMediaCategory.series : FloxMediaCategory.all;
    _selectedGenreOption = widget.filterGenre != null
        ? FloxGenres.byId(widget.filterGenre!.id)
        : FloxGenres.all;
    final svc = widget.service;
    final normOrigin = (widget.originCountry ?? '').trim().toUpperCase();
    _selectedCountry =
        (normOrigin.isNotEmpty && normOrigin != 'ALL') ? normOrigin : '';
    final configuredRegion = FloxSettingsStore.watchRegion.trim().toUpperCase();
    if (_selectedCountry.isNotEmpty) {
      _activeRegion = _selectedCountry;
    } else if (svc != null) {
      _activeRegion = svc.supportedRegions.contains(configuredRegion)
          ? configuredRegion
          : svc.defaultRegion;
    } else {
      _activeRegion = configuredRegion.isNotEmpty ? configuredRegion : 'US';
    }
    _scrollController.addListener(_onScrollNearEnd);
    ParentalControlService.instance.isAdultUnlockedNotifier
        .addListener(_onParentalOrProfileChanged);
    FloxProfileStorage.activeProfileNotifier
        .addListener(_onParentalOrProfileChanged);
    _initAndFetchFirstPage();
  }

  void _onParentalOrProfileChanged() {
    if (!mounted || _isFanCode) return;
    _allowRestricted = ParentalControlService.instance.isAdultUnlocked;
    _tabCache.clear();
    unawaited(_loadPage(reset: true));
  }

  @override
  void dispose() {
    ParentalControlService.instance.isAdultUnlockedNotifier
        .removeListener(_onParentalOrProfileChanged);
    FloxProfileStorage.activeProfileNotifier
        .removeListener(_onParentalOrProfileChanged);
    _scrollController.removeListener(_onScrollNearEnd);
    _scrollController.dispose();
    for (final node in _categoryTabNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  Future<void> _initAndFetchFirstPage() async {
    _allowRestricted = ParentalControlService.instance.isAdultUnlocked;
    if (_isFanCode) {
      await _loadFanCodeSportsFeed();
      return;
    }
    await _loadPage(reset: true);
  }

  Future<void> _loadFanCodeSportsFeed({bool forceRefresh = false}) async {
    setState(() {
      _isLoading = true;
      _errorText = null;
    });
    try {
      if (forceRefresh) {
        await FloxSportsService.instance.refreshAllFixtures();
      }
      var allFixtures = await FloxSportsService.instance.queryAllCachedFixtures();
      if (allFixtures.isEmpty) {
        await FloxSportsService.instance.refreshAllFixtures();
        allFixtures = await FloxSportsService.instance.queryAllCachedFixtures();
      }
      final svc = widget.service;
      final leagueKeys = svc?.sportsLeagueKeys ?? const <String>[];
      final keywords = svc?.sportsKeywords ?? const <String>[];
      List<SportsFixture> fixtures = allFixtures;
      if (leagueKeys.isNotEmpty || keywords.isNotEmpty) {
        final matched = allFixtures.where((f) {
          if (leagueKeys.contains(f.leagueKey)) return true;
          final hay =
              '${f.league} ${f.sport} ${f.homeTeam} ${f.awayTeam}'.toLowerCase();
          return keywords.any((k) => hay.contains(k.toLowerCase()));
        }).toList();
        if (matched.isNotEmpty) {
          fixtures = matched;
        }
      }
      final primarySport = switch (svc?.id) {
        'f1_tv' => 'motorsport',
        'nba_league_pass' => 'basketball',
        'dazn' => 'boxing',
        'espn_plus' => 'sports',
        _ => 'cricket',
      };
      final primaryLeague = switch (svc?.id) {
        'f1_tv' => 'formula 1',
        'nba_league_pass' => 'nba',
        'dazn' => 'dazn',
        'espn_plus' => 'espn',
        _ => 'fancode sports',
      };
      final matchingChannels =
          await FloxIptvDatabase.instance.findSportsBroadcastChannels(
        sport: primarySport,
        league: primaryLeague,
        homeTeam: '',
        awayTeam: '',
        limit: 40,
      );

      if (!mounted) return;
      setState(() {
        _fanCodeFixtures = fixtures;
        _fanCodeIptvChannels = matchingChannels;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorText =
            'Could not load ${widget.service?.name ?? 'sports'} feed: $e';
      });
    }
  }

  void _onScrollNearEnd() {
    if (_isFanCode) return;
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.extentAfter < 360 &&
        !_isLoading &&
        !_isLoadingMore &&
        _page < _totalPages) {
      unawaited(_loadPage(reset: false));
    }
  }

  void _switchCategory(FloxMediaCategory cat) {
    if (_selectedCategory == cat) return;
    setState(() => _selectedCategory = cat);
    final cached = _tabCache[_cacheKey];
    if (cached != null) {
      setState(() {
        _items
          ..clear()
          ..addAll(cached.items);
        _page = cached.page;
        _totalPages = cached.totalPages;
        _isLoading = false;
        _errorText = null;
      });
      return;
    }
    unawaited(_loadPage(reset: true));
  }

  void _switchRegion(String region) {
    if (_activeRegion == region) return;
    setState(() => _activeRegion = region);
    unawaited(_loadPage(reset: true));
  }

  void _refreshCatalog() {
    if (_isFanCode) {
      unawaited(_loadFanCodeSportsFeed(forceRefresh: true));
      return;
    }
    _tabCache.clear();
    FloxOttCatalogRepository.instance.clearCache();
    unawaited(_loadPage(reset: true));
  }

  Future<void> _pickSortMode() async {
    final chosen = await showFloxFilterBoxDialog<String>(
      context: context,
      title: 'Sort Catalog',
      currentValue: _sortMode,
      columns: 2,
      options: [
        for (final o in _sortOptions)
          FloxFilterBoxOption(value: o.id, label: o.label),
      ],
    );
    if (!mounted || chosen == null || chosen == _sortMode) return;
    setState(() => _sortMode = chosen);
    unawaited(_loadPage(reset: true));
  }

  Future<void> _pickCountryFilter() async {
    final chosen = await showFloxFilterBoxDialog<String>(
      context: context,
      title: 'Filter by Country',
      currentValue: _selectedCountry,
      columns: 2,
      options: [
        for (final c in _countryOptions)
          FloxFilterBoxOption(value: c.code, label: c.label),
      ],
    );
    if (!mounted || chosen == null || chosen == _selectedCountry) return;
    setState(() => _selectedCountry = chosen);
    unawaited(_loadPage(reset: true));
  }

  Future<void> _pickGenreFilter() async {
    final visibleGenres = FloxGenres.visibleForProfile(
      isKid: ParentalControlService.instance.isKidProfile,
      explicitBlockedGenres: ParentalControlService.instance.blockedGenres,
    );
    final chosen = await showFloxFilterBoxDialog<FloxGenreOption>(
      context: context,
      title: 'Filter by Genre',
      currentValue: _selectedGenreOption,
      equals: (a, b) => a.id == b.id,
      columns: 2,
      options: [
        for (final g in visibleGenres)
          FloxFilterBoxOption(
            value: g,
            label: g.label,
            subtitle: FloxRatingsFilterChip.isGenreLocked(g)
                ? 'PIN required to unlock'
                : null,
            trailingIcon: FloxRatingsFilterChip.isGenreLocked(g)
                ? Icons.lock_outline_rounded
                : null,
            trailingColor: FloxRatingsFilterChip.isGenreLocked(g)
                ? const Color(0xFFFBBF24)
                : null,
          ),
      ],
    );
    if (!mounted || chosen == null || chosen.id == _selectedGenreOption.id) {
      return;
    }
    if (FloxRatingsFilterChip.isGenreLocked(chosen)) {
      final ok = await FloxRatingsFilterChip.ensureGenreUnlocked(
        context,
        chosen.label,
      );
      if (!ok || !mounted) return;
      _allowRestricted = ParentalControlService.instance.isAdultUnlocked;
    }
    setState(() {
      _selectedGenreOption = chosen;
      if (chosen.forceTv && _selectedCategory == FloxMediaCategory.movies) {
        _selectedCategory = FloxMediaCategory.shows;
      }
    });
    unawaited(_loadPage(reset: true));
  }

  Future<void> _pickRatingFilter() async {
    final chosen = await showFloxFilterBoxDialog<FloxRatingFilterOption>(
      context: context,
      title: 'Filter by Score',
      currentValue: _selectedRating,
      equals: (a, b) => a.id == b.id,
      columns: 2,
      options: [
        for (final r in FloxDiscoverFilters.ratings)
          FloxFilterBoxOption(value: r, label: r.label),
      ],
    );
    if (!mounted || chosen == null || chosen.id == _selectedRating.id) return;
    setState(() => _selectedRating = chosen);
    unawaited(_loadPage(reset: true));
  }

  Future<void> _pickMaturityFilter() async {
    await FloxRatingsFilterChip.openPicker(
      context,
      onChanged: () {
        if (!mounted) return;
        _tabCache.clear();
        unawaited(_loadPage(reset: true));
      },
    );
  }

  Future<void> _pickYearFilter() async {
    final chosen = await showFloxFilterBoxDialog<FloxYearFilterOption>(
      context: context,
      title: 'Filter by Year',
      currentValue: _selectedYear,
      equals: (a, b) => a.id == b.id,
      columns: 2,
      options: [
        for (final y in FloxDiscoverFilters.years)
          FloxFilterBoxOption(value: y, label: y.label),
      ],
    );
    if (!mounted || chosen == null || chosen.id == _selectedYear.id) return;
    setState(() => _selectedYear = chosen);
    unawaited(_loadPage(reset: true));
  }

  Future<void> _pickLanguageFilter() async {
    final chosen = await showFloxFilterBoxDialog<FloxLanguageFilterOption>(
      context: context,
      title: 'Filter by Language',
      currentValue: _selectedLanguage,
      equals: (a, b) => a.code == b.code,
      columns: 2,
      options: [
        for (final l in FloxDiscoverFilters.languages)
          FloxFilterBoxOption(value: l, label: l.label),
      ],
    );
    if (!mounted || chosen == null || chosen.code == _selectedLanguage.code) {
      return;
    }
    setState(() => _selectedLanguage = chosen);
    unawaited(_loadPage(reset: true));
  }

  void _openPlatformSearch() {
    final svc = widget.service;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxSearchScreen(
          initialProviderName: svc?.name ?? _headerTitle,
          initialProviderIds: svc?.providerIdsForRegion(_activeRegion) ??
              svc?.defaultProviderIds,
          initialProviderRegion: _activeRegion,
        ),
      ),
    );
  }

  Future<void> _pickFanCodeSportFilter() async {
    final sportNames = <String>{'All Sports'};
    for (final lg in SportsCatalog.leagues) {
      if (lg.label.isNotEmpty) sportNames.add(lg.label);
    }
    for (final f in _fanCodeFixtures) {
      final cfg = SportsCatalog.byKey(f.leagueKey);
      if (cfg != null && cfg.label.isNotEmpty) {
        sportNames.add(cfg.label);
      } else if (f.league.isNotEmpty) {
        sportNames.add(f.league);
      }
    }
    final chosen = await showFloxFilterBoxDialog<String>(
      context: context,
      title: 'Filter Sport / League',
      currentValue: _fanCodeSportFilter,
      columns: 2,
      options: [
        for (final s in sportNames)
          FloxFilterBoxOption<String>(value: s, label: s),
      ],
    );
    if (chosen != null && chosen != _fanCodeSportFilter && mounted) {
      setState(() => _fanCodeSportFilter = chosen);
    }
  }

  void _resetDropdownFilters() {
    setState(() {
      _sortMode = 'newest';
      _selectedCountry = '';
      _selectedRating = FloxDiscoverFilters.allRatings;
      _selectedYear = FloxDiscoverFilters.allYears;
      _selectedLanguage = FloxDiscoverFilters.allLanguages;
      if (widget.genre == null) {
        _selectedGenreOption = FloxGenres.all;
      }
    });
    unawaited(_loadPage(reset: true));
  }

  Future<void> _loadPage({required bool reset}) async {
    if (_isFanCode) {
      await _loadFanCodeSportsFeed(forceRefresh: reset);
      return;
    }
    final targetKey = _cacheKey;
    final nextPage = reset ? 1 : (_page + 1);
    if (!reset && (_isLoadingMore || nextPage > _totalPages)) return;

    // Stale-while-revalidate: render cached OTT results immediately so
    // revisiting a platform never flashes a blank screen.
    if (reset) {
      final cachedPage = FloxOttCatalogRepository.instance.getCached(
        providerId: widget.studioName != null
            ? 'studio_${widget.studioIsNetwork ? 'net' : 'co'}_${widget.studioId ?? widget.studioName!.toLowerCase()}'
            : (widget.service?.id ?? widget.genre?.id ?? 'generic'),
        watchRegion: _activeRegion,
        mediaType: _selectedCategory.storageKey,
        sortMode: _sortMode,
        genreId: _effectiveGenreOption.id,
        originCountry: _selectedCountry,
        extraFilterKey:
            'r:${_selectedRating.id}|m:$_effectiveMaturityCode|y:${_selectedYear.id}|l:${_selectedLanguage.code}',
        page: 1,
      );
      if (cachedPage != null && cachedPage.results.isNotEmpty) {
        final hydrated = await _verifyMaturityRatings(
          _parseRawTmdbResults(cachedPage.results),
          _effectiveMaturityCode,
        );
        if (!mounted || targetKey != _cacheKey) return;
        if (hydrated.isNotEmpty) {
          setState(() {
            _isLoading = false;
            _errorText = null;
            _items
              ..clear()
              ..addAll(hydrated);
            _page = 1;
            _totalPages = cachedPage.totalPages;
          });
          return;
        }
      }
    }

    if (reset) {
      setState(() {
        _isLoading = true;
        _errorText = null;
        _items.clear();
        _page = 1;
        _totalPages = 1;
      });
    } else {
      setState(() => _isLoadingMore = true);
    }

    final apiKey = await FloxProfileStorage.hydrateTmdbApiKeyFromPrefs();
    if (!mounted || targetKey != _cacheKey) return;
    if (apiKey.isEmpty) {
      if (widget.genre != null) {
        await _loadCinemetaGenreFallback(widget.genre!, targetKey: targetKey);
        return;
      }
      await _loadCinemetaServiceFallback(targetKey: targetKey);
      return;
    }

    try {
      int? resolvedStudioId = widget.studioId;
      if (widget.studioName != null && resolvedStudioId == null) {
        final searchUri = Uri.https(
          'api.themoviedb.org',
          '/3/search/company',
          {
            'query': widget.studioName!.trim(),
            'page': '1',
            if (!apiKey.startsWith('eyJ')) 'api_key': apiKey,
          },
        );
        final searchHeaders = apiKey.startsWith('eyJ')
            ? <String, String>{'Authorization': 'Bearer $apiKey'}
            : const <String, String>{};
        final searchRes = await FloxIptvIngestionService.resilientGet(
          searchUri.toString(),
          extraHeaders: searchHeaders,
          timeout: const Duration(seconds: 6),
        );
        if (searchRes.statusCode == 200) {
          final dec =
              jsonDecode(utf8.decode(searchRes.bodyBytes, allowMalformed: true));
          final results = (dec is Map ? dec['results'] as List? : null) ?? const [];
          if (results.isNotEmpty && results.first is Map) {
            resolvedStudioId = (results.first['id'] as num?)?.toInt();
          }
        }
      }
      if (!mounted || targetKey != _cacheKey) return;
      if (widget.studioName != null && resolvedStudioId == null) {
        setState(() {
          _isLoading = false;
          _isLoadingMore = false;
          _errorText = 'No TMDB studio catalog found for "${widget.studioName}".';
        });
        return;
      }

      final activeGenre = _effectiveGenreOption;
      _allowRestricted = ParentalControlService.instance.isAdultUnlocked;
      final includeAdult =
          _allowRestricted && activeGenre.includeAdult;
      final activeMaturityCode = _effectiveMaturityCode;
      final dateRange = _selectedYear.resolveDateRange();
      final useAirDateForTv = _selectedYear.isDateWindow;

      Future<({int statusCode, List<Map<String, dynamic>> results, int totalPages})>
          fetchDiscoverForType({
        required bool isTv,
        required String region,
        required String providerQuery,
        bool allowZeroVotes = false,
        String? monetizationTypes,
      }) async {
        final rawGenreQuery =
            isTv ? activeGenre.tvGenreQuery : activeGenre.movieGenreQuery;
        String? genreStr;
        String? withoutGenres;

        if (isTv && _selectedCategory == FloxMediaCategory.soap) {
          final isRegionalSoap =
              FloxMediaTaxonomy.regionalSoapCountries.contains(_selectedCountry) ||
              FloxMediaTaxonomy.regionalSoapCountries.contains(region) ||
              FloxMediaTaxonomy.regionalSoapLanguages
                  .contains(widget.service?.originalLanguageCode);
          final baseSoap = isRegionalSoap
              ? FloxMediaTaxonomy.soapWithRegionalDramaQuery
              : FloxMediaTaxonomy.soapGenreId;
          genreStr = rawGenreQuery.isNotEmpty
              ? '$baseSoap,$rawGenreQuery'
              : baseSoap;
        } else if (isTv && _selectedCategory == FloxMediaCategory.shows) {
          genreStr = rawGenreQuery.isNotEmpty
              ? '${FloxMediaTaxonomy.showsGenreQuery},$rawGenreQuery'
              : FloxMediaTaxonomy.showsGenreQuery;
        } else {
          if (rawGenreQuery.isNotEmpty) {
            genreStr = rawGenreQuery;
          }
          if (isTv &&
              _selectedCategory == FloxMediaCategory.series &&
              activeGenre.id != 'reality') {
            withoutGenres = FloxMediaTaxonomy.unscriptedExcludedGenres;
          }
        }

        final req = FloxOttCatalogRepository.buildDiscoverRequest(
          service: widget.service,
          watchRegion: region,
          isTv: isTv,
          apiKeyOrToken: apiKey,
          page: nextPage,
          sortMode: _sortMode,
          includeAdult: includeAdult,
          genreId: genreStr,
          withoutGenres: withoutGenres,
          originCountry: _selectedCountry,
          providerOverride: providerQuery,
          withWatchMonetizationTypes: monetizationTypes,
          withCompanies: (widget.studioName != null &&
                  resolvedStudioId != null &&
                  (!widget.studioIsNetwork || !isTv))
              ? '$resolvedStudioId'
              : null,
          withNetworks: (widget.studioName != null &&
                  resolvedStudioId != null &&
                  widget.studioIsNetwork &&
                  isTv)
              ? '$resolvedStudioId'
              : null,
          minVoteAverage: _selectedRating.minVoteAverage,
          unratedOnly: _selectedRating.isUnrated,
          exactYear: _selectedYear.exactYear,
          releaseGte: dateRange.gte,
          releaseLte: dateRange.lte,
          useAirDateForTv: useAirDateForTv,
          maturityCode: activeMaturityCode,
          originalLanguage:
              _selectedLanguage.isAll ? null : _selectedLanguage.code,
          allowZeroVotes: allowZeroVotes,
        );
        final res = await FloxIptvIngestionService.resilientGet(
          req.uri.toString(),
          extraHeaders: req.headers,
          timeout: const Duration(seconds: 8),
        );
        if (res.statusCode != 200) {
          debugPrint(
            '[OTT:${widget.service?.id ?? widget.genre?.id}] HTTP ${res.statusCode} on ${req.uri.path} (region=$region, tv=$isTv)',
          );
          return (
            statusCode: res.statusCode,
            results: const <Map<String, dynamic>>[],
            totalPages: 1,
          );
        }
        final decoded =
            jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
        final list =
            (decoded is Map ? decoded['results'] as List? : null) ?? const [];
        final pages = decoded is Map && decoded['total_pages'] is int
            ? (decoded['total_pages'] as int).clamp(1, 50)
            : 1;
        return (
          statusCode: 200,
          results: [
            for (final r in list)
              if (r is Map)
                {
                  ...Map<String, dynamic>.from(r),
                  '_flox_is_tv': isTv,
                },
          ],
          totalPages: pages,
        );
      }

      var effectiveRegion = _activeRegion;
      final defaultProviderQuery =
          widget.service?.providerQueryForRegion(effectiveRegion) ?? '';

      late ({int statusCode, List<Map<String, dynamic>> results, int totalPages})
          fetchResult;

      Future<({int statusCode, List<Map<String, dynamic>> results, int totalPages})>
          runPairOrSingle({
        required String region,
        required String providerQuery,
        bool allowZeroVotes = false,
        String? monetizationTypes,
      }) async {
        if (_selectedCategory == FloxMediaCategory.all &&
            !activeGenre.forceTv &&
            !(widget.studioName != null && widget.studioIsNetwork)) {
          final pair = await Future.wait([
            fetchDiscoverForType(
              isTv: false,
              region: region,
              providerQuery: providerQuery,
              allowZeroVotes: allowZeroVotes,
              monetizationTypes: monetizationTypes,
            ),
            fetchDiscoverForType(
              isTv: true,
              region: region,
              providerQuery: providerQuery,
              allowZeroVotes: allowZeroVotes,
              monetizationTypes: monetizationTypes,
            ),
          ]);
          final moviesRes = pair[0];
          final tvRes = pair[1];
          if (moviesRes.statusCode != 200 && tvRes.statusCode != 200) {
            return moviesRes;
          }
          final merged = <Map<String, dynamic>>[];
          final maxLen = moviesRes.results.length > tvRes.results.length
              ? moviesRes.results.length
              : tvRes.results.length;
          for (int i = 0; i < maxLen; i++) {
            if (i < moviesRes.results.length) merged.add(moviesRes.results[i]);
            if (i < tvRes.results.length) merged.add(tvRes.results[i]);
          }
          return (
            statusCode: 200,
            results: merged,
            totalPages: moviesRes.totalPages > tvRes.totalPages
                ? moviesRes.totalPages
                : tvRes.totalPages,
          );
        } else {
          final isTv = _selectedCategory.isTv ||
              activeGenre.forceTv ||
              (widget.studioName != null &&
                  widget.studioIsNetwork &&
                  _selectedCategory == FloxMediaCategory.all);
          return fetchDiscoverForType(
            isTv: isTv,
            region: region,
            providerQuery: providerQuery,
            allowZeroVotes: allowZeroVotes,
            monetizationTypes: monetizationTypes,
          );
        }
      }

      fetchResult = await runPairOrSingle(
        region: effectiveRegion,
        providerQuery: defaultProviderQuery,
      );
      if (!mounted || targetKey != _cacheKey) return;

      // Safe fallback chain: if strict regional query returns empty, try US
      // region, then broad provider IDs, then relaxed vote/monetization filters.
      if (fetchResult.statusCode == 200 &&
          fetchResult.results.isEmpty &&
          reset &&
          widget.service != null) {
        if (effectiveRegion != 'US') {
          final usQuery = widget.service!.providerQueryForRegion('US');
          final usRes = await runPairOrSingle(
            region: 'US',
            providerQuery: usQuery,
          );
          if (!mounted || targetKey != _cacheKey) return;
          if (usRes.statusCode == 200 && usRes.results.isNotEmpty) {
            fetchResult = usRes;
            effectiveRegion = 'US';
          }
        }
        if (fetchResult.results.isEmpty &&
            widget.service!.defaultProviderIds.length > 1) {
          final allIdsQuery = widget.service!.defaultProviderIds.join('|');
          final broadRes = await runPairOrSingle(
            region: 'US',
            providerQuery: allIdsQuery,
            allowZeroVotes: true,
          );
          if (!mounted || targetKey != _cacheKey) return;
          if (broadRes.statusCode == 200 && broadRes.results.isNotEmpty) {
            fetchResult = broadRes;
            effectiveRegion = 'US';
          }
        }
        if (fetchResult.results.isEmpty) {
          final relaxedRes = await runPairOrSingle(
            region: effectiveRegion,
            providerQuery: defaultProviderQuery,
            allowZeroVotes: true,
            monetizationTypes: 'flatrate|free|ads|rent|buy',
          );
          if (!mounted || targetKey != _cacheKey) return;
          if (relaxedRes.statusCode == 200 && relaxedRes.results.isNotEmpty) {
            fetchResult = relaxedRes;
          }
        }
      }

      if (fetchResult.statusCode != 200) {
        setState(() {
          _isLoading = false;
          _isLoadingMore = false;
          _errorText = fetchResult.statusCode == 401
              ? 'TMDB API key rejected (401) — check key in Settings'
              : 'TMDB returned HTTP ${fetchResult.statusCode} for $_headerTitle.';
        });
        return;
      }

      final combinedRaw = <Map<String, dynamic>>[...fetchResult.results];
      final seenRawIds = <String>{
        for (final r in combinedRaw)
          if (r['id'] != null) '${r['_flox_is_tv']}_${r['id']}',
      };

      // Network-exclusive originals fallback (`with_networks`) for TV when
      // watch-provider results are sparse.
      final useTvFallback = _selectedCategory.isTv || activeGenre.forceTv;
      if (useTvFallback &&
          widget.service != null &&
          widget.service!.networkIds.isNotEmpty &&
          combinedRaw.length < 10) {
        final netReq = FloxOttCatalogRepository.buildNetworkFallbackRequest(
          service: widget.service!,
          apiKeyOrToken: apiKey,
          page: nextPage,
          sortMode: _sortMode,
          includeAdult: includeAdult,
          genreId: activeGenre.tvGenreQuery.isNotEmpty
              ? activeGenre.tvGenreQuery
              : null,
          withoutGenres: _selectedCategory == FloxMediaCategory.series &&
                  activeGenre.id != 'reality'
              ? FloxMediaTaxonomy.unscriptedExcludedGenres
              : null,
          exactYear: _selectedYear.exactYear,
          releaseGte: dateRange.gte,
          releaseLte: dateRange.lte,
          useAirDateForTv: useAirDateForTv,
          maturityCode: activeMaturityCode,
        );
        if (netReq != null) {
          try {
            final netRes = await FloxIptvIngestionService.resilientGet(
              netReq.uri.toString(),
              extraHeaders: netReq.headers,
              timeout: const Duration(seconds: 8),
            );
            if (netRes.statusCode == 200) {
              final extra = FloxOttCatalogRepository.parseResultsList(
                netRes.bodyBytes,
              );
              for (final r in extra) {
                if (r['id'] != null && seenRawIds.add('true_${r['id']}')) {
                  combinedRaw.add({...r, '_flox_is_tv': true});
                }
              }
            }
          } catch (_) {}
        }
      }

      // Regional Language Hybrid Discovery: if a regional Indian OTT returns
      // fewer than 10 titles via `with_watch_providers`, supplement with TMDB
      // discover filtered by `region=IN` + `with_original_language`.
      final regionalLang = widget.service?.originalLanguageCode;
      if (regionalLang != null &&
          regionalLang.isNotEmpty &&
          combinedRaw.length < 10) {
        final langIsTv = _selectedCategory.isTv || activeGenre.forceTv;
        try {
          final langQp = <String, String>{
            'language': 'en-US',
            'region': 'IN',
            'with_original_language': regionalLang,
            'include_adult': includeAdult ? 'true' : 'false',
            'page': '$nextPage',
          };
          FloxOttCatalogRepository.applySortParams(
            langQp,
            isTv: langIsTv,
            sortMode: _sortMode,
          );
          if (_selectedCountry.isNotEmpty) {
            langQp['with_origin_country'] = _selectedCountry;
          }
          final gQuery =
              langIsTv ? activeGenre.tvGenreQuery : activeGenre.movieGenreQuery;
          if (gQuery.isNotEmpty) {
            langQp['with_genres'] = gQuery;
          }
          if (_selectedYear.exactYear != null) {
            langQp[langIsTv ? 'first_air_date_year' : 'primary_release_year'] =
                '${_selectedYear.exactYear}';
          } else {
            final gteKey = langIsTv
                ? (useAirDateForTv ? 'air_date.gte' : 'first_air_date.gte')
                : 'primary_release_date.gte';
            final lteKey = langIsTv
                ? (useAirDateForTv ? 'air_date.lte' : 'first_air_date.lte')
                : 'primary_release_date.lte';
            if (dateRange.gte != null && dateRange.gte!.isNotEmpty) {
              langQp[gteKey] = dateRange.gte!;
            }
            if (dateRange.lte != null && dateRange.lte!.isNotEmpty) {
              langQp[lteKey] = dateRange.lte!;
            }
          }
          final enforcedLangQp =
              ParentalControlService.instance.enforceTmdbDiscoverParams(
            langQp,
            isDiscoverEndpoint: true,
            isTv: langIsTv,
          );
          final langReq = FloxIptvIngestionService.buildTmdbRequest(
            langIsTv ? '/3/discover/tv' : '/3/discover/movie',
            queryParameters: enforcedLangQp,
            apiKeyOrToken: apiKey,
          );
          final langRes = await FloxIptvIngestionService.resilientGet(
            langReq.uri.toString(),
            extraHeaders: langReq.headers,
            timeout: const Duration(seconds: 8),
          );
          if (langRes.statusCode == 200) {
            final dec = jsonDecode(
              utf8.decode(langRes.bodyBytes, allowMalformed: true),
            );
            final extra = (dec is Map ? dec['results'] as List? : null) ??
                const [];
            for (final r in extra) {
              if (r is Map && r['id'] != null) {
                final rid = r['id'].toString();
                if (seenRawIds.add('${langIsTv}_$rid')) {
                  combinedRaw.add({
                    ...Map<String, dynamic>.from(r),
                    '_flox_is_tv': langIsTv,
                  });
                }
              }
            }
          }
        } catch (_) {}
      }

      if (!mounted || targetKey != _cacheKey) return;

      final results = combinedRaw;
      final totalPages = fetchResult.totalPages;
      final parsed = await _verifyMaturityRatings(
        _parseRawTmdbResults(results),
        activeMaturityCode,
      );
      if (!mounted || targetKey != _cacheKey) return;

      if (parsed.isEmpty && reset) {
        setState(() {
          _isLoading = false;
          _isLoadingMore = false;
          _errorText = _selectedYear.id == 'today'
              ? 'No new titles found for Today on $_headerTitle.'
              : 'No titles matched the current filters on $_headerTitle.';
        });
        return;
      }

      if (reset && results.isNotEmpty) {
        FloxOttCatalogRepository.instance.putCached(
          providerId: widget.service?.id ?? widget.genre?.id ?? 'generic',
          watchRegion: _activeRegion,
          mediaType: _selectedCategory.storageKey,
          sortMode: _sortMode,
          genreId: _effectiveGenreOption.id,
          originCountry: _selectedCountry,
          extraFilterKey:
              'r:${_selectedRating.id}|m:$activeMaturityCode|y:${_selectedYear.id}|l:${_selectedLanguage.code}',
          page: 1,
          pageData: FloxOttCatalogPage(
            statusCode: 200,
            results: results,
            totalPages: totalPages,
            effectiveRegion: effectiveRegion,
          ),
        );
      }

      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
        _page = nextPage;
        _totalPages = totalPages;
        final existingIds = _items.map((e) => e.tmdbId).toSet();
        for (final item in parsed) {
          if (existingIds.add(item.tmdbId)) {
            _items.add(item);
          }
        }
        _tabCache[targetKey] = (
          items: List<_TmdbDiscoverTitle>.from(_items),
          page: _page,
          totalPages: _totalPages,
        );
      });
    } catch (e) {
      debugPrint('[OTT:${widget.service?.id ?? widget.genre?.id}] load error: $e');
      if (!mounted || targetKey != _cacheKey) return;
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
        _errorText = 'Could not load $_headerTitle catalog: $e';
      });
    }
  }

  Future<List<_TmdbDiscoverTitle>> _verifyMaturityRatings(
    List<_TmdbDiscoverTitle> candidates,
    String targetMaturityCode,
  ) async {
    if (targetMaturityCode == 'UNRESTRICTED' || candidates.isEmpty) {
      return candidates;
    }
    final checkLimit = candidates.length > 40 ? 40 : candidates.length;
    final head = candidates.sublist(0, checkLimit);
    final resolvedRatings = await Future.wait(
      head.map(
        (item) => FloxContentRatingService.instance.resolveRating(
          item.tmdbId,
          isTv: item.mediaType == 'series',
        ),
      ),
    );
    final verified = <_TmdbDiscoverTitle>[];
    for (int i = 0; i < head.length; i++) {
      if (FloxMaturityRatings.isAllowedByTier(
        resolvedRating: resolvedRatings[i],
        targetTierCode: targetMaturityCode,
      )) {
        verified.add(head[i]);
      }
    }
    return verified;
  }

  List<_TmdbDiscoverTitle> _parseRawTmdbResults(List<Map<String, dynamic>> results) {
    final parsed = <_TmdbDiscoverTitle>[];
    for (final rawMap in results) {
      if (ParentalControlService.instance.isAdultTmdbItem(rawMap)) {
        continue;
      }
      final id = (rawMap['id'] ?? '').toString().trim();
      if (id.isEmpty) continue;
      final itemIsTv = rawMap['_flox_is_tv'] == true;
      final title = (itemIsTv
              ? (rawMap['name'] ?? rawMap['original_name'] ?? 'Untitled')
              : (rawMap['title'] ?? rawMap['original_title'] ?? 'Untitled'))
          .toString()
          .trim();
      final release = (itemIsTv
              ? (rawMap['first_air_date'] ?? '')
              : (rawMap['release_date'] ?? ''))
          .toString()
          .trim();
      final year = release.length >= 4 ? release.substring(0, 4) : '';
      final voteVal = rawMap['vote_average'] is num
          ? (rawMap['vote_average'] as num).toDouble()
          : (double.tryParse('${rawMap['vote_average']}') ?? 0.0);
      if (_selectedRating.isUnrated && voteVal > 0) {
        continue;
      }
      final vote = rawMap['vote_average'] is num
          ? (rawMap['vote_average'] as num).toStringAsFixed(1)
          : '';
      final posterPath = (rawMap['poster_path'] ?? '').toString().trim();
      final backdropPath = (rawMap['backdrop_path'] ?? '').toString().trim();
      final normPoster = FloxPosterArtwork.normalizeImageUrl(
        posterPath,
        preferW500: true,
      );
      final normBackdrop = FloxPosterArtwork.normalizeImageUrl(
        backdropPath,
        isBackdrop: true,
      );
      final posterUrl = normPoster.isNotEmpty ? normPoster : normBackdrop;
      final backdropUrl = normBackdrop.isNotEmpty ? normBackdrop : posterUrl;
      final synopsis = (rawMap['overview'] ?? '').toString().trim();
      final classified = FloxMediaTaxonomy.classify(
        mediaType: itemIsTv ? 'series' : 'movie',
        genreIds: (rawMap['genre_ids'] as List?) ?? const [],
        title: title,
      );
      final badge = (_selectedCategory == FloxMediaCategory.soap && itemIsTv)
          ? 'Soap'
          : (_selectedCategory == FloxMediaCategory.shows && itemIsTv)
              ? 'Show'
              : classified.cardBadge;

      parsed.add(
        _TmdbDiscoverTitle(
          tmdbId: id,
          mediaType: itemIsTv ? 'series' : 'movie',
          title: title,
          rating: vote == '0.0' ? '' : vote,
          meta: [
            badge,
            if (year.isNotEmpty) year,
            if (widget.service != null) widget.service!.name,
          ].join(' • '),
          synopsis: synopsis.isNotEmpty
              ? synopsis
              : 'Stream on $_headerTitle via OmiaTV.',
          posterUrl: posterUrl,
          backdropUrl: backdropUrl,
          categoryBadge: badge,
          year: year,
        ),
      );
    }
    return parsed;
  }

  Future<void> _loadCinemetaServiceFallback({
    required String targetKey,
  }) async {
    try {
      final type = _selectedCategory.isTv ? 'series' : 'movie';
      final uri = Uri.https(
        'v3-cinemeta.strem.io',
        '/catalog/$type/top.json',
      );
      final res = await FloxIptvIngestionService.resilientGet(
        uri.toString(),
        timeout: const Duration(seconds: 7),
      );
      if (!mounted || targetKey != _cacheKey) return;
      if (res.statusCode != 200) {
        setState(() {
          _isLoading = false;
          _isLoadingMore = false;
          _errorText =
              'Unable to load $_headerTitle catalog (HTTP ${res.statusCode}). Add a TMDB API key in Settings for full provider filtering.';
        });
        return;
      }
      final dec = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      final metas = (dec is Map ? dec['metas'] as List? : null) ?? const [];
      final parsed = <_TmdbDiscoverTitle>[];
      for (final raw in metas.take(36)) {
        if (raw is! Map) continue;
        final id = (raw['id'] ?? '').toString().trim();
        final name = (raw['name'] ?? '').toString().trim();
        if (id.isEmpty || name.isEmpty) continue;
        final genres = ((raw['genres'] as List?) ?? const [])
            .map((e) => e.toString());
        if (ParentalControlService.instance.shouldHideItem(
          isAdult: raw['adult'] == true,
          title: name,
          rating: (raw['certification'] ?? raw['maturity'] ?? '').toString(),
          genres: genres,
        )) {
          continue;
        }
        final poster = FloxPosterArtwork.normalizeImageUrl(
          (raw['poster'] ?? '').toString(),
          preferW500: true,
        );
        final bg = FloxPosterArtwork.normalizeImageUrl(
          (raw['background'] ?? poster).toString(),
          isBackdrop: true,
        );
        parsed.add(
          _TmdbDiscoverTitle(
            tmdbId: id,
            mediaType: type,
            title: name,
            rating: (raw['imdbRating'] ?? '').toString().trim(),
            meta: [
              _selectedCategory.isTv ? 'Series' : 'Movie',
              if (widget.service != null) widget.service!.name,
              (raw['releaseInfo'] ?? '').toString().trim(),
            ].where((s) => s.isNotEmpty).join(' • '),
            synopsis: (raw['description'] ?? '').toString().trim(),
            posterUrl: poster.isNotEmpty ? poster : bg,
            backdropUrl: bg.isNotEmpty ? bg : poster,
            categoryBadge: _selectedCategory.isTv ? 'Series' : 'Movie',
          ),
        );
      }
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
        _items
          ..clear()
          ..addAll(parsed);
        _page = 1;
        _totalPages = 1;
        _tabCache[targetKey] = (
          items: List<_TmdbDiscoverTitle>.from(_items),
          page: 1,
          totalPages: 1,
        );
      });
    } catch (e) {
      if (!mounted || targetKey != _cacheKey) return;
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
        _errorText = 'Could not load $_headerTitle catalog: $e';
      });
    }
  }

  Future<void> _loadCinemetaGenreFallback(
    FloxGenrePreset genre, {
    required String targetKey,
  }) async {
    try {
      final type = _selectedCategory.isTv ? 'series' : 'movie';
      final uri = Uri.https(
        'v3-cinemeta.strem.io',
        '/catalog/$type/top/genre=${Uri.encodeComponent(genre.name)}.json',
      );
      final res = await FloxIptvIngestionService.resilientGet(
        uri.toString(),
        timeout: const Duration(seconds: 7),
      );
      if (!mounted || targetKey != _cacheKey) return;
      if (res.statusCode != 200) {
        setState(() {
          _isLoading = false;
          _errorText = 'Genre catalog unavailable (HTTP ${res.statusCode}).';
        });
        return;
      }
      final dec = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      final metas = (dec is Map ? dec['metas'] as List? : null) ?? const [];
      final parsed = <_TmdbDiscoverTitle>[];
      for (final raw in metas.take(36)) {
        if (raw is! Map) continue;
        final id = (raw['id'] ?? '').toString().trim();
        final name = (raw['name'] ?? '').toString().trim();
        if (id.isEmpty || name.isEmpty) continue;
        final genres = ((raw['genres'] as List?) ?? const [])
            .map((e) => e.toString());
        if (ParentalControlService.instance.shouldHideItem(
          isAdult: raw['adult'] == true,
          title: name,
          rating: (raw['certification'] ?? raw['maturity'] ?? '').toString(),
          genres: genres,
        )) {
          continue;
        }
        final poster = FloxPosterArtwork.normalizeImageUrl(
          (raw['poster'] ?? '').toString(),
          preferW500: true,
        );
        final bg = FloxPosterArtwork.normalizeImageUrl(
          (raw['background'] ?? poster).toString(),
          isBackdrop: true,
        );
        parsed.add(
          _TmdbDiscoverTitle(
            tmdbId: id,
            mediaType: type,
            title: name,
            rating: (raw['imdbRating'] ?? '').toString().trim(),
            meta: [
              _selectedCategory.isTv ? 'Series' : 'Movie',
              genre.name,
              (raw['releaseInfo'] ?? '').toString().trim(),
            ].where((s) => s.isNotEmpty).join(' • '),
            synopsis: (raw['description'] ?? '').toString().trim(),
            posterUrl: poster.isNotEmpty ? poster : bg,
            backdropUrl: bg.isNotEmpty ? bg : poster,
          ),
        );
      }
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
        _items
          ..clear()
          ..addAll(parsed);
        _page = 1;
        _totalPages = 1;
      });
    } catch (e) {
      if (!mounted || targetKey != _cacheKey) return;
      setState(() {
        _isLoading = false;
        _errorText = 'Could not load ${genre.name} catalog: $e';
      });
    }
  }

  void _openTitleDetails(_TmdbDiscoverTitle item) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxDetailsScreen(
          mediaId: item.tmdbId,
          mediaType: item.mediaType,
          initialTitle: item.title,
          initialMeta: item.meta,
          initialSynopsis: item.synopsis,
          initialBackdropUrl:
              item.backdropUrl.isNotEmpty ? item.backdropUrl : item.posterUrl,
          initialRating: item.rating,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final svc = widget.service;
    return Scaffold(
      backgroundColor: const Color(0xFF090B10),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(36, 28, 36, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FocusTraversalGroup(
                policy: OrderedTraversalPolicy(),
                child: Row(
                  children: [
                    FloxTvFocusable(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => Navigator.of(context).pop(),
                      builder: (_, focused) => Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: focused
                              ? kFloxTvFocusFill
                              : const Color(0xFF14161D),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: focused
                                ? const Color(0xFF38BDF8)
                                : const Color(0xFF262A36),
                            width: focused ? 2.2 : 1.5,
                          ),
                          boxShadow:
                              focused ? kFloxTvDoubleRingShadows : null,
                        ),
                        child: Icon(
                          Icons.arrow_back_rounded,
                          color: focused ? kFloxTvInvertedText : Colors.white,
                          size: 20,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    if (svc != null) ...[
                      ValueListenableBuilder<Map<int, String>>(
                        valueListenable:
                            FloxWatchProviderCatalog.logoUrlsNotifier,
                        builder: (_, logoMap, _) {
                          final url = FloxWatchProviderCatalog.logoUrlForService(
                            svc,
                            logoMap,
                          );
                          return ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              width: 44,
                              height: 44,
                              color: const Color(0xFF14161D),
                              padding: const EdgeInsets.all(4),
                              alignment: Alignment.center,
                              child: svc.id == 'fancode'
                                  ? const _FanCodeSportsEmblem(compact: true)
                                  : (svc.localLogoAsset != null &&
                                          svc.localLogoAsset!.isNotEmpty)
                                      ? Image.asset(
                                          svc.localLogoAsset!,
                                          width: 36,
                                          height: 36,
                                          fit: BoxFit.contain,
                                          errorBuilder: (_, _, _) =>
                                              _ServiceFallbackWordmark(
                                            service: svc,
                                          ),
                                        )
                                      : (url != null && url.isNotEmpty)
                                          ? Image.network(
                                              url,
                                              width: 36,
                                              height: 36,
                                              fit: BoxFit.contain,
                                              webHtmlElementStrategy:
                                                  WebHtmlElementStrategy.prefer,
                                              errorBuilder: (_, _, _) =>
                                                  _ServiceFallbackWordmark(
                                                service: svc,
                                              ),
                                            )
                                          : _ServiceFallbackWordmark(
                                              service: svc,
                                            ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _headerTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.screenTitleSize,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            _isFanCode
                                ? '${_filteredFanCodeFixtures.length} matches • ${_fanCodeIptvChannels.length} sports channels • Live Sports'
                                : '${_items.length} titles • ${_selectedCategory.label} • Region $_activeRegion',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.62),
                              fontSize: FloxTypography.subtitleSize,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (_isFanCode) ...[
                      for (final tab in const [
                        (id: 'all', label: 'All Sports'),
                        (id: 'live', label: 'Live Now'),
                        (id: 'upcoming', label: 'Upcoming'),
                        (id: 'replays', label: 'Replays & Channels'),
                      ]) ...[
                        _ServiceHeaderTabPill(
                          autofocus: tab.id == 'all',
                          label: tab.label,
                          active: _fanCodeTab == tab.id,
                          accentColor: _accentColor,
                          onTap: () => setState(() => _fanCodeTab = tab.id),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ] else ...[
                      for (final cat in FloxMediaCategory.values) ...[
                        _ServiceHeaderTabPill(
                          focusNode: _categoryTabNodes[cat],
                          label: cat.label,
                          active: _selectedCategory == cat,
                          accentColor: _accentColor,
                          onTap: () => _switchCategory(cat),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                    if (!_isFanCode &&
                        svc != null &&
                        svc.supportedRegions.length > 1) ...[
                      const SizedBox(width: 6),
                      for (final r in svc.supportedRegions) ...[
                        const SizedBox(width: 6),
                        _ServiceHeaderTabPill(
                          label: r,
                          active: _activeRegion == r,
                          accentColor: const Color(0xFF38BDF8),
                          onTap: () => _switchRegion(r),
                        ),
                      ],
                    ],
                    const SizedBox(width: 10),
                    _ServiceHeaderTabPill(
                      label: 'Search',
                      active: false,
                      accentColor: const Color(0xFF00E5FF),
                      onTap: _openPlatformSearch,
                    ),
                    const SizedBox(width: 6),
                    _ServiceHeaderTabPill(
                      label: 'Refresh',
                      active: false,
                      accentColor: _accentColor,
                      onTap: _refreshCatalog,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              FocusTraversalGroup(
                policy: OrderedTraversalPolicy(),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: _isFanCode
                      ? [
                          _ServiceDropdownPill(
                            label: 'Sport: $_fanCodeSportFilter',
                            active: _fanCodeSportFilter != 'All Sports',
                            accentColor: _accentColor,
                            onTap: _pickFanCodeSportFilter,
                          ),
                          if (_fanCodeSportFilter != 'All Sports')
                            _ServiceHeaderTabPill(
                              label: 'Reset',
                              active: true,
                              accentColor: const Color(0xFFF59E0B),
                              onTap: () => setState(
                                () => _fanCodeSportFilter = 'All Sports',
                              ),
                            ),
                        ]
                      : [
                          _ServiceDropdownPill(
                            label: 'Sort: $_sortLabel',
                            active: _sortMode != 'newest',
                            accentColor: _accentColor,
                            onTap: _pickSortMode,
                          ),
                          _ServiceDropdownPill(
                            label: 'Country: $_countryLabel',
                            active: _selectedCountry.isNotEmpty,
                            accentColor: _accentColor,
                            onTap: _pickCountryFilter,
                          ),
                          if (widget.genre == null)
                            _ServiceDropdownPill(
                              label: 'Genre: $_genreLabel',
                              active: !_selectedGenreOption.isAll,
                              accentColor: _accentColor,
                              onTap: _pickGenreFilter,
                            ),
                          _ServiceDropdownPill(
                            label: 'Score: ${_selectedRating.label}',
                            active: !_selectedRating.isAll,
                            accentColor: _accentColor,
                            onTap: _pickRatingFilter,
                          ),
                          _ServiceDropdownPill(
                            label:
                                'Rating: ${FloxMaturityRatings.displayLabelFor(_effectiveMaturityCode)}',
                            active: _effectiveMaturityCode != 'UNRESTRICTED',
                            accentColor: _accentColor,
                            leadingIcon: FloxRatingsFilterChip.isMatureTierLocked()
                                ? Icons.lock_outline_rounded
                                : null,
                            leadingIconColor: const Color(0xFFFBBF24),
                            onTap: _pickMaturityFilter,
                          ),
                          _ServiceDropdownPill(
                            label: 'Year: ${_selectedYear.label}',
                            active: !_selectedYear.isAll,
                            accentColor: _accentColor,
                            onTap: _pickYearFilter,
                          ),
                          _ServiceDropdownPill(
                            label: 'Language: ${_selectedLanguage.label}',
                            active: !_selectedLanguage.isAll,
                            accentColor: _accentColor,
                            onTap: _pickLanguageFilter,
                          ),
                          if (_hasActiveDropdownFilters)
                            _ServiceHeaderTabPill(
                              label: 'Reset',
                              active: true,
                              accentColor: const Color(0xFFF59E0B),
                              onTap: _resetDropdownFilters,
                            ),
                        ],
                ),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: _isFanCode
                    ? _buildFanCodeSportsBody()
                    : _isLoading
                    ? Center(
                        child: CircularProgressIndicator(color: _accentColor),
                      )
                    : (_errorText != null && _items.isEmpty)
                        ? Center(
                            child: Container(
                              constraints: const BoxConstraints(maxWidth: 520),
                              padding: const EdgeInsets.all(24),
                              decoration: BoxDecoration(
                                color: const Color(0xFF14161D),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: const Color(0xFF262A36),
                                  width: 1.5,
                                ),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.live_tv_rounded,
                                    color: _accentColor,
                                    size: 36,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    _errorText!,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: FloxTypography.bodyTitleSize,
                                      height: 1.4,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 10,
                                    alignment: WrapAlignment.center,
                                    children: [
                                      if (_selectedYear.id == 'today')
                                        FloxTvFocusable(
                                          autofocus: true,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          onTap: () {
                                            setState(() {
                                              _selectedYear =
                                                  FloxDiscoverFilters
                                                      .thisWeekWindow;
                                            });
                                            unawaited(_loadPage(reset: true));
                                          },
                                          builder: (_, focused) => Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 18,
                                              vertical: 10,
                                            ),
                                            decoration: BoxDecoration(
                                              color: focused
                                                  ? const Color(0xFF38BDF8)
                                                  : const Color(0xFF1F2430),
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              border: Border.all(
                                                color: focused
                                                    ? Colors.white
                                                    : const Color(0xFF38BDF8)
                                                        .withValues(
                                                            alpha: 0.55),
                                              ),
                                            ),
                                            child: Text(
                                              'Try This Week',
                                              style: TextStyle(
                                                color: focused
                                                    ? Colors.black
                                                    : const Color(0xFF7DD3FC),
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                        ),
                                      FloxTvFocusable(
                                        autofocus: _selectedYear.id != 'today',
                                        borderRadius: BorderRadius.circular(12),
                                        onTap: () => _loadPage(reset: true),
                                        builder: (_, focused) => Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 18,
                                            vertical: 10,
                                          ),
                                          decoration: BoxDecoration(
                                            color: focused
                                                ? const Color(0xFF38BDF8)
                                                : const Color(0xFF1F2430),
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            border: Border.all(
                                              color: focused
                                                  ? Colors.white
                                                  : Colors.white24,
                                            ),
                                          ),
                                          child: Text(
                                            'Retry',
                                            style: TextStyle(
                                              color: focused
                                                  ? Colors.black
                                                  : Colors.white,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ),
                                      FloxTvFocusable(
                                        borderRadius: BorderRadius.circular(12),
                                        onTap: () async {
                                          await Navigator.of(context).push(
                                            MaterialPageRoute(
                                              builder: (_) =>
                                                  const FloxSettingsScreen(),
                                            ),
                                          );
                                          if (mounted) {
                                            unawaited(_loadPage(reset: true));
                                          }
                                        },
                                        builder: (_, focused) => Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 18,
                                            vertical: 10,
                                          ),
                                          decoration: BoxDecoration(
                                            color: focused
                                                ? const Color(0xFF34D399)
                                                : const Color(0xFF141923),
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            border: Border.all(
                                              color: focused
                                                  ? Colors.white
                                                  : const Color(0xFF38BDF8)
                                                      .withValues(alpha: 0.55),
                                            ),
                                          ),
                                          child: Text(
                                            'Open Settings',
                                            style: TextStyle(
                                              color: focused
                                                  ? Colors.black
                                                  : const Color(0xFF7DD3FC),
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
                          )
                        : Column(
                            children: [
                              Expanded(
                                child: GridView.builder(
                                  controller: _scrollController,
                                  clipBehavior: Clip.none,
                                  padding: const EdgeInsets.all(6),
                                  gridDelegate:
                                      const SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 205,
                                    mainAxisSpacing: 16,
                                    crossAxisSpacing: 16,
                                    childAspectRatio: 0.68,
                                  ),
                                  itemCount: _items.length +
                                      (_page < _totalPages ? 1 : 0),
                                  itemBuilder: (context, index) {
                                    if (index >= _items.length) {
                                      return FloxTvFocusable(
                                        borderRadius: BorderRadius.circular(14),
                                        onTap: _isLoadingMore
                                            ? null
                                            : () => _loadPage(reset: false),
                                        builder: (_, focused) => Container(
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF14161D),
                                            borderRadius:
                                                BorderRadius.circular(14),
                                            border: Border.all(
                                              color: focused
                                                  ? const Color(0xFF38BDF8)
                                                  : const Color(0xFF262A36),
                                              width: focused ? 2.5 : 1.5,
                                            ),
                                          ),
                                          alignment: Alignment.center,
                                          child: _isLoadingMore
                                              ? CircularProgressIndicator(
                                                  color: _accentColor,
                                                )
                                              : Column(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    const Icon(
                                                      Icons.add_circle_outline_rounded,
                                                      color: Color(0xFF38BDF8),
                                                      size: 28,
                                                    ),
                                                    const SizedBox(height: 8),
                                                    Text(
                                                      'Load More\n(${_page + 1}/$_totalPages)',
                                                      textAlign:
                                                          TextAlign.center,
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                        ),
                                      );
                                    }
                                    final item = _items[index];
                                    return _ServicePosterCard(
                                      item: item,
                                      autofocus: index == 0,
                                      onTap: () => _openTitleDetails(item),
                                    );
                                  },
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

  List<SportsFixture> get _filteredFanCodeFixtures {
    return _fanCodeFixtures.where((f) {
      if (_fanCodeSportFilter != 'All Sports') {
        final cfg = SportsCatalog.byKey(f.leagueKey);
        final label = cfg?.label ?? f.league;
        if (label != _fanCodeSportFilter) return false;
      }
      switch (_fanCodeTab) {
        case 'live':
          return f.isLive;
        case 'upcoming':
          return f.isUpcoming;
        case 'replays':
          return f.isFinal;
        case 'all':
        default:
          return true;
      }
    }).toList(growable: false);
  }

  Widget _buildFanCodeSportsBody() {
    if (_isLoading) {
      return Center(
        child: CircularProgressIndicator(color: _accentColor),
      );
    }
    final fixtures = _filteredFanCodeFixtures;
    final showChannels = _fanCodeTab == 'all' || _fanCodeTab == 'replays';
    final channels =
        showChannels ? _fanCodeIptvChannels : const <IptvChannelEntry>[];

    if (fixtures.isEmpty && channels.isEmpty) {
      return Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 480),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFF14161D),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.sports_cricket_rounded,
                color: Color(0xFFEF4444),
                size: 38,
              ),
              const SizedBox(height: 12),
              Text(
                _errorText ??
                    'No live or upcoming sports matches found for this filter.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: FloxTypography.bodyTitleSize,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (fixtures.isNotEmpty) ...[
          Text(
            _fanCodeTab == 'live'
                ? 'LIVE MATCHES'
                : _fanCodeTab == 'upcoming'
                    ? 'UPCOMING FIXTURES'
                    : _fanCodeTab == 'replays'
                        ? 'RECENT RESULTS & REPLAYS'
                        : 'LIVE & UPCOMING SPORTS',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.65),
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 10),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 340,
              mainAxisSpacing: 14,
              crossAxisSpacing: 14,
              childAspectRatio: 1.85,
            ),
            itemCount: fixtures.length,
            itemBuilder: (context, index) {
              final f = fixtures[index];
              final isLive = f.isLive;
              return FloxTvFocusable(
                borderRadius: BorderRadius.circular(14),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => SportsMatchDetailScreen(fixture: f),
                  ),
                ),
                builder: (_, focused) => AnimatedContainer(
                  duration: const Duration(milliseconds: 90),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: focused
                        ? const Color(0xFF1A2234)
                        : const Color(0xFF121723),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: focused
                          ? const Color(0xFF38BDF8)
                          : (isLive
                              ? const Color(0xFFEF4444).withValues(alpha: 0.55)
                              : Colors.white12),
                      width: focused ? 2.2 : 1.2,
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
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: isLive
                                  ? const Color(0xFFEF4444)
                                      .withValues(alpha: 0.22)
                                  : Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              isLive
                                  ? '● LIVE'
                                  : (f.isFinal ? 'FINAL' : 'UPCOMING'),
                              style: TextStyle(
                                color: isLive
                                    ? const Color(0xFFFCA5A5)
                                    : Colors.white70,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              f.league,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.65),
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        '${f.awayTeam} vs ${f.homeTeam}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Row(
                        children: [
                          if (f.awayScore.isNotEmpty || f.homeScore.isNotEmpty)
                            Text(
                              '${f.awayScore} - ${f.homeScore}',
                              style: const TextStyle(
                                color: Color(0xFF38BDF8),
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                              ),
                            )
                          else
                            Text(
                              f.periodClock.isNotEmpty
                                  ? f.periodClock
                                  : 'Scheduled',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.6),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          const Spacer(),
                          const Text(
                            'Details & Streams →',
                            style: TextStyle(
                              color: Color(0xFF7DD3FC),
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
        if (channels.isNotEmpty) ...[
          SizedBox(height: fixtures.isNotEmpty ? 24 : 0),
          Text(
            'FANCODE & SPORTS IPTV CHANNELS',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.65),
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 10),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 260,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 2.3,
            ),
            itemCount: channels.length,
            itemBuilder: (context, index) {
              final ch = channels[index];
              return FloxTvFocusable(
                borderRadius: BorderRadius.circular(12),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => FloxPlayerScreen(
                      title: ch.name,
                      streamUrl: ch.streamUrl,
                      isLive: true,
                    ),
                  ),
                ),
                builder: (_, focused) => AnimatedContainer(
                  duration: const Duration(milliseconds: 90),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: focused
                        ? const Color(0xFF1A2234)
                        : const Color(0xFF121723),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: focused
                          ? const Color(0xFF38BDF8)
                          : Colors.white12,
                      width: focused ? 2.0 : 1.0,
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.live_tv_rounded,
                        color: Color(0xFFEF4444),
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ch.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (ch.group.isNotEmpty)
                              Text(
                                ch.group,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.55),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                          ],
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
    );
  }
}

class _ServiceDropdownPill extends StatelessWidget {
  final String label;
  final bool active;
  final Color accentColor;
  final IconData? leadingIcon;
  final Color? leadingIconColor;
  final VoidCallback onTap;

  const _ServiceDropdownPill({
    required this.label,
    required this.active,
    required this.accentColor,
    this.leadingIcon,
    this.leadingIconColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      builder: (_, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: focused
              ? kFloxTvFocusFill
              : (active
                  ? accentColor.withValues(alpha: 0.16)
                  : const Color(0xFF14161D)),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: focused
                ? const Color(0xFF38BDF8)
                : (active ? accentColor : const Color(0xFF262A36)),
            width: focused ? 2.0 : 1.2,
          ),
          boxShadow: focused ? kFloxTvDoubleRingShadows : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (leadingIcon != null) ...[
              Icon(
                leadingIcon,
                size: 14,
                color: focused
                    ? kFloxTvInvertedText
                    : (leadingIconColor ?? Colors.white70),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                color: focused
                    ? kFloxTvInvertedText
                    : Colors.white.withValues(alpha: 0.9),
                fontSize: FloxTypography.subtitleSize,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: focused ? const Color(0xFF38BDF8) : Colors.white60,
            ),
          ],
        ),
      ),
    );
  }
}

class _ServiceHeaderTabPill extends StatelessWidget {
  final FocusNode? focusNode;
  final bool autofocus;
  final String label;
  final bool active;
  final Color accentColor;
  final VoidCallback onTap;

  const _ServiceHeaderTabPill({
    this.focusNode,
    this.autofocus = false,
    required this.label,
    required this.active,
    required this.accentColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: focusNode,
      autofocus: autofocus,
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      builder: (_, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
        decoration: BoxDecoration(
          color: active
              ? accentColor
              : (focused ? kFloxTvFocusFill : const Color(0xFF14161D)),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: focused
                ? const Color(0xFF38BDF8)
                : (active ? accentColor : const Color(0xFF262A36)),
            width: focused ? 2.2 : 1.5,
          ),
          boxShadow: focused ? kFloxTvDoubleRingShadows : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active
                ? (accentColor.computeLuminance() > 0.55
                    ? Colors.black
                    : Colors.white)
                : (focused ? kFloxTvInvertedText : Colors.white),
            fontSize: FloxTypography.bodyTitleSize,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _ServicePosterCard extends StatelessWidget {
  final _TmdbDiscoverTitle item;
  final bool autofocus;
  final VoidCallback onTap;

  const _ServicePosterCard({
    required this.item,
    this.autofocus = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      autofocus: autofocus,
      borderRadius: BorderRadius.circular(14),
      scaleOnFocus: 1.04,
      onTap: onTap,
      builder: (_, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: const Color(0xFF14161D),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: focused
                ? const Color(0xFF38BDF8)
                : const Color(0xFF262A36),
            width: focused ? 2.5 : 1.5,
          ),
          boxShadow: focused
              ? [
                  BoxShadow(
                    color: const Color(0xFF38BDF8).withValues(alpha: 0.4),
                    blurRadius: 14,
                  ),
                ]
              : null,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (item.posterUrl.isNotEmpty || item.backdropUrl.isNotEmpty)
              FloxPosterArtwork(
                primaryUrl: item.posterUrl,
                fallbackBackdropUrl: item.backdropUrl,
                title: item.title,
                badge: item.categoryBadge.isNotEmpty
                    ? item.categoryBadge
                    : (item.mediaType == 'series' ? 'Series' : 'Movie'),
                year: item.year,
                cacheWidth: 342,
                showTitleInFallback: true,
              )
            else
              FutureBuilder<String>(
                future: FloxProfileStorage.hydrateTmdbApiKeyFromPrefs().then(
                  (key) => FloxOttCatalogRepository.instance
                      .resolveFallbackPosterUrl(
                    tmdbId: item.tmdbId,
                    mediaType: item.mediaType,
                    title: item.title,
                    year: item.year,
                    apiKeyOrToken: key,
                  ),
                ),
                builder: (_, snap) {
                  return FloxPosterArtwork(
                    primaryUrl: snap.data ?? '',
                    fallbackBackdropUrl: '',
                    title: item.title,
                    badge: item.categoryBadge.isNotEmpty
                        ? item.categoryBadge
                        : (item.mediaType == 'series' ? 'Series' : 'Movie'),
                    year: item.year,
                    showTitleInFallback: true,
                  );
                },
              ),
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.45, 1.0],
                  colors: [
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.92),
                  ],
                ),
              ),
            ),
            Positioned(
              top: 8,
              left: 8,
              right: 8,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (item.rating.isNotEmpty)
                    Flexible(
                      child: ExcludeFocus(
                        child: IgnorePointer(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.78),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: Colors.white12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.star_rounded,
                                  color: Color(0xFFFBBF24),
                                  size: 12,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  item.rating,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFFFDE68A),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    const SizedBox.shrink(),
                  const SizedBox(width: 6),
                  Flexible(
                    child: FloxPosterMaturityOverlay(
                      mediaId: item.tmdbId,
                      isTv: item.mediaType == 'series',
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: FloxTypography.subtitleSize,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    item.meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.64),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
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
