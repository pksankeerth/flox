import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'details_screen.dart';
import 'flox_typography.dart';
import 'iptv_ingestion.dart';
import 'profile_storage.dart';
import 'settings_screen.dart';
import 'tv_focus.dart';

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

  const FloxStreamingServiceSpec({
    required this.id,
    required this.name,
    required this.shortCode,
    required this.accentColor,
    required this.defaultRegion,
    this.supportedRegions = const ['US'],
    required this.defaultProviderIds,
    this.regionalProviderIds = const {},
  });

  List<int> providerIdsForRegion(String region) {
    final norm = region.trim().toUpperCase();
    return regionalProviderIds[norm] ?? defaultProviderIds;
  }

  String providerQueryForRegion(String region) =>
      providerIdsForRegion(region).join('|');

  int get primaryLogoProviderId => defaultProviderIds.first;
}

/// Genre preset item for the Genres rail directly beneath the Services rail.
class FloxGenrePreset {
  final String id;
  final String name;
  final int tmdbMovieGenreId;
  final int tmdbTvGenreId;
  final IconData icon;
  final Color accentColor;

  const FloxGenrePreset({
    required this.id,
    required this.name,
    required this.tmdbMovieGenreId,
    required this.tmdbTvGenreId,
    required this.icon,
    required this.accentColor,
  });
}

/// Registry + persistent TMDB provider logo cache for the 23 global, FAST,
/// and Indian streaming services (excluding Crunchyroll / anime services).
class FloxWatchProviderCatalog {
  FloxWatchProviderCatalog._();

  static const String _logoCacheKey = 'flox_tmdb_watch_provider_logos_v1';
  static const String _logoCacheTsKey = 'flox_tmdb_watch_provider_logos_ts_v1';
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
      defaultProviderIds: [2336, 122],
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
      defaultProviderIds: [636, 583],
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
      id: 'scifi',
      name: 'Sci-Fi',
      tmdbMovieGenreId: 878,
      tmdbTvGenreId: 10765,
      icon: Icons.rocket_launch_rounded,
      accentColor: Color(0xFF38BDF8),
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
      id: 'comedy',
      name: 'Comedy',
      tmdbMovieGenreId: 35,
      tmdbTvGenreId: 35,
      icon: Icons.sentiment_very_satisfied_rounded,
      accentColor: Color(0xFFFBBF24),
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
      id: 'crime',
      name: 'Crime',
      tmdbMovieGenreId: 80,
      tmdbTvGenreId: 80,
      icon: Icons.policy_rounded,
      accentColor: Color(0xFFF97316),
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
      id: 'animation',
      name: 'Animation',
      tmdbMovieGenreId: 16,
      tmdbTvGenreId: 16,
      icon: Icons.auto_awesome_rounded,
      accentColor: Color(0xFF34D399),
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
      id: 'documentary',
      name: 'Documentary',
      tmdbMovieGenreId: 99,
      tmdbTvGenreId: 99,
      icon: Icons.public_rounded,
      accentColor: Color(0xFF60A5FA),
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
      id: 'war',
      name: 'War',
      tmdbMovieGenreId: 10752,
      tmdbTvGenreId: 10768,
      icon: Icons.shield_rounded,
      accentColor: Color(0xFF94A3B8),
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
    636: 'https://image.tmdb.org/t/p/w185/efu1Cqc63XrPBoreYnf2mn0Nizj.jpg', // MGM+
    583: 'https://image.tmdb.org/t/p/w185/efu1Cqc63XrPBoreYnf2mn0Nizj.jpg', // MGM+ alt
    73: 'https://image.tmdb.org/t/p/w185/zLYr7OPvpskMA4S79E3vlCi71iC.jpg', // Tubi
    11: 'https://image.tmdb.org/t/p/w185/fj9Y8iIMFUC6952HwxbGixTQPb7.jpg', // MUBI
    237: 'https://www.google.com/s2/favicons?domain=sonyliv.com&sz=256', // SonyLIV
    232: 'https://image.tmdb.org/t/p/w185/5vfrJQgNe9UnHVgVNAwZTy0Jo9o.jpg', // ZEE5
    386: 'https://image.tmdb.org/t/p/w185/2aGrp1xw3qhwCYvNGAJZPdjfeeX.jpg', // Peacock
    300: 'https://image.tmdb.org/t/p/w185/dB8G41Q6tSL5NBisrIeqByfepBc.jpg', // Pluto TV
    207: 'https://www.google.com/s2/favicons?domain=therokuchannel.roku.com&sz=256', // The Roku Channel
    538: 'https://image.tmdb.org/t/p/w185/vLZKlXUNDcZR7ilvfY9Wr9k80FZ.jpg', // Plex
    561: 'https://www.google.com/s2/favicons?domain=lionsgateplay.com&sz=256', // Lionsgate Play
    1898: 'https://image.tmdb.org/t/p/w185/68MNrwlkpF7WnmNPXLah69CR5cb.jpg', // Amazon MX Player
    515: 'https://image.tmdb.org/t/p/w185/9A1JSVmSxsyaBK4SUFsYVqbAYfW.jpg', // MX Player
    43: 'https://image.tmdb.org/t/p/w185/eWp5LdR4p4uKL0wACBBXapDV2lB.jpg', // Starz
    309: 'https://image.tmdb.org/t/p/w185/uW4dPCcbXaaFTyfL5HwhuDt5akK.jpg', // Sun NXT
    532: 'https://www.google.com/s2/favicons?domain=aha.video&sz=256', // Aha
    315: 'https://www.google.com/s2/favicons?domain=hoichoi.tv&sz=256', // Hoichoi
  };

  static final ValueNotifier<Map<int, String>> logoUrlsNotifier =
      ValueNotifier<Map<int, String>>(verifiedFallbackLogos);

  static bool _initialized = false;
  static Future<void>? _inFlightFetch;

  static String? logoUrlForService(
    FloxStreamingServiceSpec service,
    Map<int, String> logoMap,
  ) {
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

    final apiKey = FloxSettingsStore.tmdbApiKey.trim();
    if (cacheFresh || apiKey.isEmpty) return;

    final wantedIds = <int>{
      for (final s in services) ...s.defaultProviderIds,
    };

    try {
      for (final path in const [
        '/3/watch/providers/movie',
        '/3/watch/providers/tv',
      ]) {
        for (final region in const ['US', 'IN']) {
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
          if (res.statusCode != 200) continue;
          final decoded =
              jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
          final list = (decoded is Map ? decoded['results'] as List? : null) ??
              const [];
          for (final raw in list) {
            if (raw is! Map) continue;
            final pid = raw['provider_id'] is int
                ? raw['provider_id'] as int
                : int.tryParse((raw['provider_id'] ?? '').toString());
            if (pid == null || !wantedIds.contains(pid)) continue;
            final logoPath = (raw['logo_path'] ?? '').toString().trim();
            if (logoPath.isEmpty) continue;
            merged[pid] = 'https://image.tmdb.org/t/p/w185$logoPath';
          }
        }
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
  final EdgeInsetsGeometry headerPadding;
  final EdgeInsetsGeometry listPadding;
  final VoidCallback? onMoveLeftFromFirst;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final FocusNode? firstCardFocusNode;

  const FloxServicesRailSection({
    super.key,
    this.headerPadding = const EdgeInsets.symmetric(horizontal: 44),
    this.listPadding = const EdgeInsets.symmetric(horizontal: 44, vertical: 8),
    this.onMoveLeftFromFirst,
    this.onMoveUp,
    this.onMoveDown,
    this.firstCardFocusNode,
  });

  @override
  State<FloxServicesRailSection> createState() =>
      _FloxServicesRailSectionState();
}

class _FloxServicesRailSectionState extends State<FloxServicesRailSection> {
  @override
  void initState() {
    super.initState();
    unawaited(FloxWatchProviderCatalog.ensureProviderLogosLoaded());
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
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: widget.headerPadding,
            child: Row(
              children: [
                const Text(
                  'Services',
                  style: TextStyle(
                    fontSize: FloxTypography.sectionHeaderSize,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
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
                  child: const Text(
                    '23',
                    style: TextStyle(
                      color: Color(0xFF38BDF8),
                      fontSize: FloxTypography.badgeSize,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 98,
            child: ValueListenableBuilder<Map<int, String>>(
              valueListenable: FloxWatchProviderCatalog.logoUrlsNotifier,
              builder: (_, logoMap, _) => ListView.separated(
                clipBehavior: Clip.none,
                padding: widget.listPadding,
                scrollDirection: Axis.horizontal,
                itemCount: FloxWatchProviderCatalog.services.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (context, index) {
                  final svc = FloxWatchProviderCatalog.services[index];
                  final logoUrl =
                      FloxWatchProviderCatalog.logoUrlForService(svc, logoMap);
                  return _ServiceBrandCard(
                    focusNode: index == 0 ? widget.firstCardFocusNode : null,
                    service: svc,
                    logoUrl: logoUrl,
                    onMoveLeft: index == 0 ? widget.onMoveLeftFromFirst : null,
                    onMoveUp: widget.onMoveUp,
                    onMoveDown: widget.onMoveDown,
                    onTap: () => _openServiceCatalog(svc),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ServiceBrandCard extends StatelessWidget {
  final FocusNode? focusNode;
  final FloxStreamingServiceSpec service;
  final String? logoUrl;
  final VoidCallback? onMoveLeft;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback onTap;

  const _ServiceBrandCard({
    this.focusNode,
    required this.service,
    this.logoUrl,
    this.onMoveLeft,
    this.onMoveUp,
    this.onMoveDown,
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
          width: 120,
          height: 82,
          child: FloxTvFocusable(
            focusNode: focusNode,
            borderRadius: BorderRadius.circular(16),
            scaleOnFocus: 1.05,
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                return KeyEventResult.ignored;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
                  onMoveLeft != null) {
                onMoveLeft!();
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
            builder: (_, focused) => AnimatedContainer(
              duration: const Duration(milliseconds: 110),
              curve: Curves.easeOut,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: focused
                    ? const Color(0xFF1A202D)
                    : const Color(0xFF14161D),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: focused
                      ? const Color(0xFF38BDF8)
                      : const Color(0xFF262A36),
                  width: focused ? 2.5 : 1.5,
                ),
                boxShadow: focused
                    ? [
                        BoxShadow(
                          color: const Color(0xFF38BDF8).withValues(alpha: 0.42),
                          blurRadius: 14,
                          spreadRadius: 0.5,
                        ),
                        BoxShadow(
                          color: Colors.white.withValues(alpha: 0.18),
                          blurRadius: 4,
                        ),
                      ]
                    : null,
              ),
              alignment: Alignment.center,
              child: (logoUrl != null && logoUrl!.isNotEmpty)
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.network(
                        logoUrl!,
                        width: 60,
                        height: 60,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.medium,
                        webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
                        errorBuilder: (_, _, _) => _ServiceFallbackWordmark(
                          service: service,
                        ),
                      ),
                    )
                  : _ServiceFallbackWordmark(service: service),
            ),
          ),
        ),
      ),
    );
  }
}

class _ServiceFallbackWordmark extends StatelessWidget {
  final FloxStreamingServiceSpec service;

  const _ServiceFallbackWordmark({required this.service});

  @override
  Widget build(BuildContext context) {
    return Text(
      service.name,
      maxLines: 2,
      textAlign: TextAlign.center,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: Colors.white.withValues(alpha: 0.92),
        fontSize: FloxTypography.subtitleSize,
        fontWeight: FontWeight.w900,
        letterSpacing: 0.2,
        height: 1.15,
      ),
    );
  }
}

/// Horizontal Genres rail placed directly below the Services rail on Home.
class FloxGenresRailSection extends StatelessWidget {
  final EdgeInsetsGeometry headerPadding;
  final EdgeInsetsGeometry listPadding;
  final VoidCallback? onMoveLeftFromFirst;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  const FloxGenresRailSection({
    super.key,
    this.headerPadding = const EdgeInsets.symmetric(horizontal: 44),
    this.listPadding = const EdgeInsets.symmetric(horizontal: 44, vertical: 8),
    this.onMoveLeftFromFirst,
    this.onMoveUp,
    this.onMoveDown,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: headerPadding,
            child: const Text(
              'Genres',
              style: TextStyle(
                fontSize: FloxTypography.sectionHeaderSize,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 76,
            child: ListView.separated(
              clipBehavior: Clip.none,
              padding: listPadding,
              scrollDirection: Axis.horizontal,
              itemCount: FloxWatchProviderCatalog.genres.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final genre = FloxWatchProviderCatalog.genres[index];
                return FloxTvFocusable(
                  borderRadius: BorderRadius.circular(14),
                  scaleOnFocus: 1.04,
                  onKeyEvent: (_, event) {
                    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                      return KeyEventResult.ignored;
                    }
                    if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
                        index == 0 &&
                        onMoveLeftFromFirst != null) {
                      onMoveLeftFromFirst!();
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
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            FloxServiceCatalogScreen.forGenre(genre),
                      ),
                    );
                  },
                  builder: (_, focused) => AnimatedContainer(
                    duration: const Duration(milliseconds: 110),
                    width: 148,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: focused
                          ? const Color(0xFF1A202D)
                          : const Color(0xFF14161D),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: focused
                            ? const Color(0xFF38BDF8)
                            : const Color(0xFF262A36),
                        width: focused ? 2.2 : 1.5,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          genre.icon,
                          size: 20,
                          color: genre.accentColor,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            genre.name,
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
                  ),
                );
              },
            ),
          ),
        ],
      ),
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

  const _TmdbDiscoverTitle({
    required this.tmdbId,
    required this.mediaType,
    required this.title,
    required this.rating,
    required this.meta,
    required this.synopsis,
    required this.posterUrl,
    required this.backdropUrl,
  });
}

/// Dedicated catalog browser for any TMDB Watch Provider Service (or Genre),
/// offering D-pad focusable Movies & TV Shows tabs and paginated `/discover` results.
class FloxServiceCatalogScreen extends StatefulWidget {
  final FloxStreamingServiceSpec? service;
  final FloxGenrePreset? genre;
  final FloxGenrePreset? filterGenre;
  final String? originCountry;
  final bool initialIsTv;

  const FloxServiceCatalogScreen._({
    this.service,
    this.genre,
    this.filterGenre,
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

  @override
  State<FloxServiceCatalogScreen> createState() =>
      _FloxServiceCatalogScreenState();
}

class _FloxServiceCatalogScreenState extends State<FloxServiceCatalogScreen> {
  final ScrollController _scrollController = ScrollController();
  final FocusNode _moviesTabNode = FocusNode(debugLabel: 'svc_movies_tab');
  final FocusNode _tvTabNode = FocusNode(debugLabel: 'svc_tv_tab');

  bool _isTvTab = false;
  late String _activeRegion;
  bool _isLoading = true;
  bool _isLoadingMore = false;
  String? _errorText;
  int _page = 1;
  int _totalPages = 1;
  bool _allowRestricted = false;
  final List<_TmdbDiscoverTitle> _items = [];
  final Map<String, ({List<_TmdbDiscoverTitle> items, int page, int totalPages})>
      _tabCache = {};

  String get _headerTitle {
    final base = widget.service?.name ?? widget.genre?.name ?? 'Catalog';
    final tags = <String>[
      if (widget.filterGenre != null) widget.filterGenre!.name,
      if ((widget.originCountry ?? '').trim().isNotEmpty &&
          widget.originCountry != 'All')
        widget.originCountry!.trim().toUpperCase(),
    ];
    return tags.isEmpty ? base : '$base • ${tags.join(' · ')}';
  }

  Color get _accentColor =>
      widget.service?.accentColor ??
      widget.genre?.accentColor ??
      const Color(0xFF38BDF8);

  String get _cacheKey =>
      '${_isTvTab ? 'tv' : 'movie'}_${_activeRegion}_${widget.filterGenre?.id ?? ''}_${widget.originCountry ?? ''}';

  @override
  void initState() {
    super.initState();
    _isTvTab = widget.initialIsTv;
    final svc = widget.service;
    final normOrigin = (widget.originCountry ?? '').trim().toUpperCase();
    final configuredRegion = FloxSettingsStore.watchRegion.trim().toUpperCase();
    if (normOrigin.isNotEmpty && normOrigin != 'ALL') {
      _activeRegion = normOrigin;
    } else if (svc != null) {
      _activeRegion = svc.supportedRegions.contains(configuredRegion)
          ? configuredRegion
          : svc.defaultRegion;
    } else {
      _activeRegion = configuredRegion.isNotEmpty ? configuredRegion : 'US';
    }
    _scrollController.addListener(_onScrollNearEnd);
    _initAndFetchFirstPage();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScrollNearEnd);
    _scrollController.dispose();
    _moviesTabNode.dispose();
    _tvTabNode.dispose();
    super.dispose();
  }

  Future<void> _initAndFetchFirstPage() async {
    try {
      final profile = await FloxProfileStorage.getActiveProfile();
      _allowRestricted = profile?.canAccessAdultGenres ?? false;
    } catch (_) {}
    await _loadPage(reset: true);
  }

  void _onScrollNearEnd() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.extentAfter < 360 &&
        !_isLoading &&
        !_isLoadingMore &&
        _page < _totalPages) {
      unawaited(_loadPage(reset: false));
    }
  }

  void _switchTab(bool tvTab) {
    if (_isTvTab == tvTab) return;
    setState(() => _isTvTab = tvTab);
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

  Future<void> _loadPage({required bool reset}) async {
    final targetKey = _cacheKey;
    final nextPage = reset ? 1 : (_page + 1);
    if (!reset && (_isLoadingMore || nextPage > _totalPages)) return;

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

    final apiKey = FloxSettingsStore.tmdbApiKey.trim();
    if (apiKey.isEmpty) {
      if (widget.genre != null) {
        await _loadCinemetaGenreFallback(widget.genre!, targetKey: targetKey);
        return;
      }
      if (!mounted || targetKey != _cacheKey) return;
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
        _errorText =
            'Configure your TMDB API key in Settings > Metadata to browse live $_headerTitle catalogs.';
      });
      return;
    }

    try {
      final path = _isTvTab ? '/3/discover/tv' : '/3/discover/movie';
      Future<({int statusCode, List results, int totalPages})> fetchDiscover(
        String region,
        String providerQuery,
      ) async {
        final qp = <String, String>{
          'language': 'en-US',
          'sort_by': 'popularity.desc',
          'include_adult': _allowRestricted ? 'true' : 'false',
          'page': '$nextPage',
        };
        if (widget.service != null) {
          qp['with_watch_providers'] = providerQuery;
          qp['watch_region'] = region;
        }
        final activeGenre = widget.genre ?? widget.filterGenre;
        if (activeGenre != null) {
          final genreId = _isTvTab
              ? (activeGenre.tmdbTvGenreId > 0
                  ? activeGenre.tmdbTvGenreId
                  : FloxWatchProviderCatalog.tvGenreIdForMovieGenre(
                      activeGenre.tmdbMovieGenreId,
                    ))
              : activeGenre.tmdbMovieGenreId;
          qp['with_genres'] = genreId.toString();
        }
        final normOrigin = (widget.originCountry ?? '').trim().toUpperCase();
        if (normOrigin.isNotEmpty && normOrigin != 'ALL') {
          qp['with_origin_country'] = normOrigin;
        }

        final req = FloxIptvIngestionService.buildTmdbRequest(
          path,
          queryParameters: qp,
          apiKeyOrToken: apiKey,
        );
        final res = await FloxIptvIngestionService.resilientGet(
          req.uri.toString(),
          extraHeaders: req.headers,
          timeout: const Duration(seconds: 8),
        );
        if (res.statusCode != 200) {
          return (statusCode: res.statusCode, results: const [], totalPages: 1);
        }
        final decoded =
            jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
        final list =
            (decoded is Map ? decoded['results'] as List? : null) ?? const [];
        final pages = decoded is Map && decoded['total_pages'] is int
            ? (decoded['total_pages'] as int).clamp(1, 50)
            : 1;
        return (statusCode: 200, results: list, totalPages: pages);
      }

      var effectiveRegion = _activeRegion;
      var fetchResult = await fetchDiscover(
        effectiveRegion,
        widget.service?.providerQueryForRegion(effectiveRegion) ?? '',
      );
      if (!mounted || targetKey != _cacheKey) return;

      // Automatic watch_region fallback to US if regional query returns 0 results.
      if (fetchResult.statusCode == 200 &&
          fetchResult.results.isEmpty &&
          reset &&
          widget.service != null &&
          effectiveRegion != 'US') {
        final usQuery = widget.service!.providerQueryForRegion('US');
        final fallback = await fetchDiscover('US', usQuery);
        if (!mounted || targetKey != _cacheKey) return;
        if (fallback.statusCode == 200 && fallback.results.isNotEmpty) {
          fetchResult = fallback;
          effectiveRegion = 'US';
        } else if (widget.service!.defaultProviderIds.length > 1) {
          final allIdsQuery = widget.service!.defaultProviderIds.join('|');
          final broad = await fetchDiscover('US', allIdsQuery);
          if (!mounted || targetKey != _cacheKey) return;
          if (broad.statusCode == 200 && broad.results.isNotEmpty) {
            fetchResult = broad;
            effectiveRegion = 'US';
          }
        }
      }

      if (fetchResult.statusCode != 200) {
        setState(() {
          _isLoading = false;
          _isLoadingMore = false;
          _errorText =
              'TMDB returned HTTP ${fetchResult.statusCode} for $_headerTitle.';
        });
        return;
      }

      final results = fetchResult.results;
      final totalPages = fetchResult.totalPages;

      final parsed = <_TmdbDiscoverTitle>[];
      for (final raw in results) {
        if (raw is! Map) continue;
        final id = (raw['id'] ?? '').toString().trim();
        if (id.isEmpty) continue;
        final title = (_isTvTab
                ? (raw['name'] ?? raw['original_name'] ?? 'Untitled')
                : (raw['title'] ?? raw['original_title'] ?? 'Untitled'))
            .toString()
            .trim();
        final release = (_isTvTab
                ? (raw['first_air_date'] ?? '')
                : (raw['release_date'] ?? ''))
            .toString()
            .trim();
        final year = release.length >= 4 ? release.substring(0, 4) : '';
        final vote = raw['vote_average'] is num
            ? (raw['vote_average'] as num).toStringAsFixed(1)
            : '';
        final posterPath = (raw['poster_path'] ?? '').toString().trim();
        final backdropPath = (raw['backdrop_path'] ?? '').toString().trim();
        final posterUrl = posterPath.isNotEmpty
            ? 'https://image.tmdb.org/t/p/w342$posterPath'
            : (backdropPath.isNotEmpty
                ? 'https://image.tmdb.org/t/p/w500$backdropPath'
                : '');
        final backdropUrl = backdropPath.isNotEmpty
            ? 'https://image.tmdb.org/t/p/w780$backdropPath'
            : posterUrl;
        final synopsis = (raw['overview'] ?? '').toString().trim();

        parsed.add(
          _TmdbDiscoverTitle(
            tmdbId: id,
            mediaType: _isTvTab ? 'series' : 'movie',
            title: title,
            rating: vote == '0.0' ? '' : vote,
            meta: [
              _isTvTab ? 'Series' : 'Movie',
              if (year.isNotEmpty) year,
              if (widget.service != null) widget.service!.name,
            ].join(' • '),
            synopsis: synopsis.isNotEmpty
                ? synopsis
                : 'Stream on $_headerTitle via FLOX.',
            posterUrl: posterUrl,
            backdropUrl: backdropUrl,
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
      final type = _isTvTab ? 'series' : 'movie';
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
        final poster = (raw['poster'] ?? '').toString().trim();
        final bg = (raw['background'] ?? poster).toString().trim();
        parsed.add(
          _TmdbDiscoverTitle(
            tmdbId: id,
            mediaType: type,
            title: name,
            rating: (raw['imdbRating'] ?? '').toString().trim(),
            meta: [
              _isTvTab ? 'Series' : 'Movie',
              genre.name,
              (raw['releaseInfo'] ?? '').toString().trim(),
            ].where((s) => s.isNotEmpty).join(' • '),
            synopsis: (raw['description'] ?? '').toString().trim(),
            posterUrl: poster,
            backdropUrl: bg,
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
                        ),
                        child: const Icon(
                          Icons.arrow_back_rounded,
                          color: Colors.white,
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
                              child: (url != null && url.isNotEmpty)
                                  ? Image.network(
                                      url,
                                      width: 36,
                                      height: 36,
                                      fit: BoxFit.contain,
                                      webHtmlElementStrategy:
                                          WebHtmlElementStrategy.prefer,
                                      errorBuilder: (_, _, _) =>
                                          _ServiceFallbackWordmark(service: svc),
                                    )
                                  : _ServiceFallbackWordmark(service: svc),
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
                            '${_items.length} titles • ${_isTvTab ? 'TV Shows' : 'Movies'} • Region $_activeRegion',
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
                    _ServiceHeaderTabPill(
                      focusNode: _moviesTabNode,
                      autofocus: true,
                      label: 'Movies',
                      active: !_isTvTab,
                      accentColor: _accentColor,
                      onTap: () => _switchTab(false),
                    ),
                    const SizedBox(width: 8),
                    _ServiceHeaderTabPill(
                      focusNode: _tvTabNode,
                      label: 'TV Shows',
                      active: _isTvTab,
                      accentColor: _accentColor,
                      onTap: () => _switchTab(true),
                    ),
                    if (svc != null && svc.supportedRegions.length > 1) ...[
                      const SizedBox(width: 10),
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
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Expanded(
                child: _isLoading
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
                                  FloxTvFocusable(
                                    autofocus: true,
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
                                        borderRadius: BorderRadius.circular(12),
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
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active
                ? (accentColor.computeLuminance() > 0.55
                    ? Colors.black
                    : Colors.white)
                : Colors.white,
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
  final VoidCallback onTap;

  const _ServicePosterCard({
    required this.item,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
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
            if (item.posterUrl.isNotEmpty)
              Image.network(
                item.posterUrl,
                fit: BoxFit.cover,
                webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
                errorBuilder: (_, _, _) => Container(
                  color: const Color(0xFF1A202D),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.movie_outlined,
                    color: Colors.white24,
                    size: 32,
                  ),
                ),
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
            if (item.rating.isNotEmpty)
              Positioned(
                top: 8,
                right: 8,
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
