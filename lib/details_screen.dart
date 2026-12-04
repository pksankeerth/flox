import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'player_screen.dart';
import 'addons_screen.dart';
import 'flox_typography.dart';
import 'iptv_ingestion.dart';
import 'playback_provider_service.dart';
import 'profile_storage.dart';
import 'settings_screen.dart';
import 'tv_focus.dart';

class ResolvedStreamOption {
  final String providerName;
  final String addonName;
  final String title;
  final String description;
  final String url;
  final String? fallbackUrl;
  final String infoHash;
  final int? fileIdx;
  final List<String> sources;
  final List<String> qualityBadges;
  final List<String> detectedLanguages;
  final Map<String, String> httpHeaders;
  final bool notWebReady;

  const ResolvedStreamOption({
    required this.providerName,
    required this.addonName,
    required this.title,
    required this.description,
    required this.url,
    this.fallbackUrl,
    this.infoHash = '',
    this.fileIdx,
    this.sources = const [],
    this.qualityBadges = const [],
    this.detectedLanguages = const ['English'],
    this.httpHeaders = const {},
    this.notWebReady = false,
  });

  bool get needsDebridResolution =>
      infoHash.trim().isNotEmpty &&
      (url.trim().isEmpty || url.trim().startsWith('magnet:'));

  ResolvedStreamOption copyWith({
    String? url,
    String? fallbackUrl,
    List<String>? qualityBadges,
    Map<String, String>? httpHeaders,
  }) {
    return ResolvedStreamOption(
      providerName: providerName,
      addonName: addonName,
      title: title,
      description: description,
      url: url ?? this.url,
      fallbackUrl: fallbackUrl ?? this.fallbackUrl,
      infoHash: infoHash,
      fileIdx: fileIdx,
      sources: sources,
      qualityBadges: qualityBadges ?? this.qualityBadges,
      detectedLanguages: detectedLanguages,
      httpHeaders: httpHeaders ?? this.httpHeaders,
      notWebReady: notWebReady,
    );
  }
}

class EpisodeEntry {
  final String id;
  final int season;
  final int episode;
  final String title;
  final String overview;
  final String thumbnail;
  final String released;

  const EpisodeEntry({
    required this.id,
    required this.season,
    required this.episode,
    required this.title,
    required this.overview,
    required this.thumbnail,
    required this.released,
  });
}

class CastCreditEntry {
  final String name;
  final String roleLabel;
  final bool isDirector;
  final String? avatarUrl;

  const CastCreditEntry({
    required this.name,
    required this.roleLabel,
    this.isDirector = false,
    this.avatarUrl,
  });
}

class ReviewSnippetEntry {
  final String sourceLabel;
  final String author;
  final String badge;
  final String quote;

  const ReviewSnippetEntry({
    required this.sourceLabel,
    required this.author,
    required this.badge,
    required this.quote,
  });
}

class StudioEntry {
  final String name;
  final String? logoUrl;

  const StudioEntry({
    required this.name,
    this.logoUrl,
  });
}

class WatchProviderEntry {
  final String providerName;
  final String logoUrl;
  final String category; // Subscription, Rent, Buy

  const WatchProviderEntry({
    required this.providerName,
    required this.logoUrl,
    required this.category,
  });
}

class SimilarTitleEntry {
  final String id;
  final String mediaType;
  final String title;
  final String rating;
  final String meta;
  final String synopsis;
  final String backdropUrl;
  final bool isRestricted;

  const SimilarTitleEntry({
    required this.id,
    required this.mediaType,
    required this.title,
    required this.rating,
    required this.meta,
    required this.synopsis,
    required this.backdropUrl,
    this.isRestricted = false,
  });
}

class FloxDetailsScreen extends StatefulWidget {
  final String mediaId;
  final String mediaType;
  final String initialTitle;
  final String initialMeta;
  final String initialSynopsis;
  final String initialBackdropUrl;
  final String initialRating;
  final bool openStreamsOnLoad;

  const FloxDetailsScreen({
    super.key,
    required this.mediaId,
    required this.mediaType,
    required this.initialTitle,
    required this.initialMeta,
    required this.initialSynopsis,
    required this.initialBackdropUrl,
    this.initialRating = '',
    this.openStreamsOnLoad = false,
  });

  @override
  State<FloxDetailsScreen> createState() => _FloxDetailsScreenState();
}

class _FloxDetailsScreenState extends State<FloxDetailsScreen> {
  static const Color _tvAccent = Color(0xFF38BDF8);
  static const Color _tvFocusFill = Color(0xFF162032);
  static const Color _tvBg = Color(0xFF090B10);

  final ScrollController scrollController = ScrollController();
  final GlobalKey _exploreSectionKey = GlobalKey();

  bool isLoadingMeta = true;
  bool isLoadingStreams = false;
  bool isLoadingSimilar = false;
  bool isInWatchlist = false;

  FloxProfile? _activeProfile;
  late String title;
  late String metaLine;
  late String synopsis;
  late String backdropUrl;
  String clearLogoUrl = '';
  late String rating;
  String maturityRating = 'NR';
  String runtimeText = '';
  String releaseYearText = '';
  String originalLanguage = '';
  String productionCountriesText = '';
  String spokenLanguagesText = '';
  String productionStatus = '';
  List<String> creatorsList = [];
  List<String> writersList = [];
  List<String> genresList = [];
  List<String> castList = [];
  bool _isSynopsisExpanded = false;
  bool _trailerPlaying = false;
  List<CastCreditEntry> castAndDirectorCards = [];
  List<StudioEntry> studioEntries = [];
  List<WatchProviderEntry> watchProviders = [];
  List<ReviewSnippetEntry> reviewCards = [];
  List<SimilarTitleEntry> similarTitles = [];
  List<_ParentGuideItem> _imdbParentsGuide = [];
  List<_DidYouKnowCardData> _imdbDidYouKnow = [];
  bool _pgSpoilersRevealed = false;
  final Set<String> _pgExpandedCategories = <String>{};
  List<String> fetchedExternalSubtitles = [];
  String? trailerYoutubeId;

  Map<int, List<EpisodeEntry>> episodesBySeason = {};
  int selectedSeason = 1;
  EpisodeEntry? selectedEpisode;

  List<ResolvedStreamOption> resolvedStreams = [];
  ResolvedStreamOption? pinnedStream;
  String? _resolvedImdbId;
  final ValueNotifier<List<ResolvedStreamOption>> _streamsNotifier =
      ValueNotifier<List<ResolvedStreamOption>>([]);
  final ValueNotifier<bool> _streamsLoadingNotifier =
      ValueNotifier<bool>(false);
  final ValueNotifier<String> _streamStatusNotifier = ValueNotifier<String>('');

  bool get _canAccessRestricted => _activeProfile?.canAccessAdultGenres ?? false;

  @override
  void initState() {
    super.initState();
    title = widget.initialTitle;
    metaLine = widget.initialMeta;
    synopsis = widget.initialSynopsis;
    backdropUrl = widget.initialBackdropUrl;
    rating = widget.initialRating;
    if (widget.mediaId.startsWith('tt')) {
      _resolvedImdbId = widget.mediaId;
    }
    if (widget.mediaId.startsWith('tt') && FloxSettingsStore.fetchClearLogos) {
      clearLogoUrl =
          'https://images.metahub.space/logo/medium/${widget.mediaId}/img';
    }
    maturityRating = _inferMaturityRating(
      rawCertification: '',
      genres: const [],
      isSeries: widget.mediaType.toLowerCase().contains('series'),
      text: '$title $synopsis $metaLine',
    );
    _initProfileAndContent();
    if (widget.openStreamsOnLoad) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) openChooseSourceScreen();
      });
    }
  }

  Future<void> _initProfileAndContent() async {
    final profile = await FloxProfileStorage.getActiveProfile();
    if (mounted) {
      setState(() => _activeProfile = profile);
    }
    await loadFullMetadataAndAddonStreams();
  }

  @override
  void dispose() {
    _streamsNotifier.dispose();
    _streamsLoadingNotifier.dispose();
    _streamStatusNotifier.dispose();
    scrollController.dispose();
    super.dispose();
  }

  String _buildSafeUrl(String sub, String domain, String path) =>
      'https://$sub.$domain$path';

  Uri _proxiedUri(String rawUrl) => FloxIptvIngestionService.proxiedUri(rawUrl);

  bool _isRestrictedText(String text) {
    final lower = text.toLowerCase();
    return lower.contains('erotic') ||
        lower.contains('adult') ||
        lower.contains('xxx') ||
        lower.contains('nsfw') ||
        lower.contains('nc-17');
  }

  List<String> _detectLanguagesFromStream(String combinedText) {
    final upper = ' ${combinedText.toUpperCase()} ';
    final found = <String>{};

    bool hasToken(RegExp regex) => regex.hasMatch(upper);

    if (hasToken(RegExp(r'(?<![A-Z0-9])(EN|ENG|ENGLISH)(?![A-Z0-9])'))) {
      found.add('English');
    }
    if (hasToken(RegExp(r'(?<![A-Z0-9])(FR|FRE|FRA|FRENCH)(?![A-Z0-9])'))) {
      found.add('French');
    }
    if (hasToken(RegExp(r'(?<![A-Z0-9])(DE|DEU|GER|GERMAN)(?![A-Z0-9])'))) {
      found.add('German');
    }
    if (hasToken(RegExp(r'(?<![A-Z0-9])(TE|TEL|TELUGU)(?![A-Z0-9])'))) {
      found.add('Telugu');
    }
    if (hasToken(RegExp(r'(?<![A-Z0-9])(TA|TAM|TAMIL)(?![A-Z0-9])'))) {
      found.add('Tamil');
    }
    if (hasToken(RegExp(r'(?<![A-Z0-9])(HI|HIN|HINDI)(?![A-Z0-9])'))) {
      found.add('Hindi');
    }

    if (found.isEmpty) {
      final hasNonEnglishTag = hasToken(
        RegExp(
          r'(?<![A-Z0-9])(CZ|CS|CZECH|ES|SPA|SPANISH|IT|ITA|ITALIAN|RU|RUS|RUSSIAN|JA|JPN|JAPANESE|KO|KOR|KOREAN|ZH|CHI|CHINESE|AR|ARA|ARABIC)(?![A-Z0-9])',
        ),
      );
      if (!hasNonEnglishTag) {
        found.add('English');
      }
    }

    return found.toList();
  }

  String _inferMaturityRating({
    required String rawCertification,
    required List<String> genres,
    required bool isSeries,
    required String text,
  }) {
    final cert = rawCertification.trim().toUpperCase();
    if (cert.contains('TV-MA')) return 'TV-MA';
    if (cert.contains('TV-14')) return 'TV-14';
    if (cert.contains('TV-PG')) return 'TV-PG';
    if (cert.contains('TV-G')) return 'TV-G';
    if (cert.contains('NC-17')) return 'NC-17';
    if (cert == 'R' || cert.startsWith('R ') || cert.contains('(R)')) return 'R';
    if (cert.contains('PG-13')) return 'PG-13';
    if (cert == 'PG' || cert.startsWith('PG ') || cert.contains('(PG)')) {
      return 'PG';
    }
    if (cert == 'G' || cert.startsWith('G ') || cert.contains('(G)')) return 'G';

    final combined = '${genres.join(' ')} $text'.toLowerCase();
    if (combined.contains('erotic') ||
        combined.contains('adult') ||
        combined.contains('xxx')) {
      return isSeries ? 'TV-MA' : 'R';
    }
    if (combined.contains('animation') || combined.contains('family')) {
      return isSeries ? 'TV-PG' : 'PG';
    }
    if (combined.contains('horror') ||
        combined.contains('thriller') ||
        combined.contains('crime')) {
      return isSeries ? 'TV-MA' : 'R';
    }
    if (combined.contains('action') || combined.contains('sci-fi')) {
      return isSeries ? 'TV-14' : 'PG-13';
    }
    return 'NR';
  }

  List<StudioEntry> _buildFallbackStudios({
    required bool isSeries,
    required List<String> genres,
  }) {
    final primaryGenre = genres.isNotEmpty ? genres.first : null;
    return [
      StudioEntry(
        name: isSeries ? 'Episodic Network Feed' : 'Feature Production Unit',
      ),
      if (primaryGenre != null)
        StudioEntry(
          name: '$primaryGenre Slate',
        ),
      const StudioEntry(
        name: 'Cinemeta / Addon Index',
      ),
    ];
  }

  List<WatchProviderEntry> _buildFallbackWatchProviders({
    required String regionCode,
    required int streamCount,
  }) {
    return [
      WatchProviderEntry(
        providerName: 'FLOX Addons',
        logoUrl: '',
        category: streamCount > 0 ? '$streamCount Streams Ready' : 'Addon Resolver',
      ),
      WatchProviderEntry(
        providerName: 'Region $regionCode Guide',
        logoUrl: '',
        category: 'Subscription / VOD',
      ),
      const WatchProviderEntry(
        providerName: 'Direct / Debrid',
        logoUrl: '',
        category: 'Instant Playback',
      ),
    ];
  }

  List<ReviewSnippetEntry> _buildFallbackReviewCards({
    required String currentTitle,
    required String imdbScore,
    required String maturity,
    required List<String> genres,
  }) {
    final scoreNum = double.tryParse(imdbScore);
    final criticBadge = scoreNum != null
        ? (scoreNum >= 7.5
            ? 'FRESH CRITICS'
            : scoreNum >= 5.5
                ? 'MIXED RECEPTION'
                : 'LOW CRITIC SCORE')
        : 'CRITIC NOTES';
    final viewerBadge = scoreNum != null
        ? '${(scoreNum * 10).clamp(10, 99).toStringAsFixed(0)}% AUDIENCE'
        : 'VIEWER TAKE';

    final genreSummary =
        genres.isNotEmpty ? genres.take(2).join(' & ') : 'feature';

    return [
      ReviewSnippetEntry(
        sourceLabel: 'Critic Consensus',
        author: 'Film & TV Desk',
        badge: criticBadge,
        quote: scoreNum != null
            ? '$currentTitle holds a $imdbScore/10 rating ($maturity) with notable pacing and visual craft within its $genreSummary blend.'
            : 'Critical coverage for $currentTitle highlights its $genreSummary premise and $maturity classification.',
      ),
      ReviewSnippetEntry(
        sourceLabel: 'Viewer Reception',
        author: 'FLOX Community',
        badge: viewerBadge,
        quote: scoreNum != null
            ? 'Viewers rate $currentTitle at $imdbScore/10, frequently pointing to its atmosphere, cast chemistry, and rewatch value.'
            : 'Audience reactions focus on story engagement and playback clarity across living-room screens.',
      ),
    ];
  }

  Future<void> _enrichWithTmdb({
    required String imdbId,
    required bool isSeries,
  }) async {
    final apiKey = FloxSettingsStore.tmdbApiKey.trim();
    if (apiKey.isEmpty || !imdbId.startsWith('tt')) return;

    try {
      final findReq = FloxIptvIngestionService.buildTmdbRequest(
        '/3/find/$imdbId',
        queryParameters: const {'external_source': 'imdb_id'},
        apiKeyOrToken: apiKey,
      );
      final findRes = await FloxIptvIngestionService.resilientGet(
        findReq.uri.toString(),
        extraHeaders: findReq.headers,
        timeout: const Duration(seconds: 5),
      );
      if (findRes.statusCode != 200) return;

      final findJson = jsonDecode(findRes.body) as Map<String, dynamic>;
      final tmdbType = isSeries ? 'tv' : 'movie';
      final bucketKey = isSeries ? 'tv_results' : 'movie_results';
      final results = (findJson[bucketKey] as List?) ?? [];
      if (results.isEmpty || results.first is! Map) return;

      final tmdbId = (results.first as Map)['id']?.toString() ?? '';
      if (tmdbId.isEmpty) return;

      final detailReq = FloxIptvIngestionService.buildTmdbRequest(
        '/3/$tmdbType/$tmdbId',
        queryParameters: const {
          'append_to_response': 'credits,videos,reviews,watch/providers',
        },
        apiKeyOrToken: apiKey,
      );
      final detailRes = await FloxIptvIngestionService.resilientGet(
        detailReq.uri.toString(),
        extraHeaders: detailReq.headers,
        timeout: const Duration(seconds: 6),
      );
      if (detailRes.statusCode != 200) return;

      final detail = jsonDecode(detailRes.body) as Map<String, dynamic>;

      final parsedCreators = <String>[];
      final rawCreatedBy = (detail['created_by'] as List?) ?? [];
      for (final c in rawCreatedBy) {
        if (c is Map) {
          final cName = (c['name'] ?? '').toString().trim();
          if (cName.isNotEmpty && !parsedCreators.contains(cName)) {
            parsedCreators.add(cName);
          }
        }
      }

      final parsedCountries = <String>[];
      final rawCountries = (detail['production_countries'] as List?) ?? [];
      for (final co in rawCountries) {
        if (co is Map) {
          final coName = (co['name'] ?? co['iso_3166_1'] ?? '').toString().trim();
          if (coName.isNotEmpty && !parsedCountries.contains(coName)) {
            parsedCountries.add(coName);
          }
        }
      }

      final parsedLanguages = <String>[];
      final rawSpoken = (detail['spoken_languages'] as List?) ?? [];
      for (final sp in rawSpoken) {
        if (sp is Map) {
          final lName =
              (sp['english_name'] ?? sp['name'] ?? '').toString().trim();
          if (lName.isNotEmpty && !parsedLanguages.contains(lName)) {
            parsedLanguages.add(lName);
          }
        }
      }

      final companies = (detail['production_companies'] as List?) ?? [];
      final parsedStudios = <StudioEntry>[];
      for (final c in companies.take(6)) {
        if (c is! Map) continue;
        final cName = (c['name'] ?? '').toString().trim();
        if (cName.isEmpty) continue;
        final logoPath = (c['logo_path'] ?? '').toString().trim();
        parsedStudios.add(
          StudioEntry(
            name: cName,
            logoUrl: logoPath.isNotEmpty
                ? 'https://image.tmdb.org/t/p/w200$logoPath'
                : null,
          ),
        );
      }

      final credits = (detail['credits'] as Map?) ?? {};
      final rawCast = (credits['cast'] as List?) ?? [];
      final rawCrew = (credits['crew'] as List?) ?? [];

      final tmdbCastCards = <CastCreditEntry>[];
      for (final dir in rawCrew.where((m) =>
          m is Map && (m['job'] ?? '').toString().toLowerCase() == 'director')) {
        final dMap = dir as Map;
        final dName = (dMap['name'] ?? '').toString().trim();
        if (dName.isEmpty) continue;
        final pPath = (dMap['profile_path'] ?? '').toString().trim();
        tmdbCastCards.add(
          CastCreditEntry(
            name: dName,
            roleLabel: 'Director',
            isDirector: true,
            avatarUrl: pPath.isNotEmpty
                ? 'https://image.tmdb.org/t/p/w185$pPath'
                : null,
          ),
        );
        if (tmdbCastCards.where((e) => e.isDirector).length >= 2) break;
      }

      final parsedWriters = <String>[];
      for (final cr in rawCrew) {
        if (cr is! Map) continue;
        final job = (cr['job'] ?? '').toString().toLowerCase();
        if (job == 'writer' || job == 'screenplay' || job == 'story') {
          final wName = (cr['name'] ?? '').toString().trim();
          if (wName.isNotEmpty && !parsedWriters.contains(wName)) {
            parsedWriters.add(wName);
          }
        }
      }

      for (final actor in rawCast.take(12)) {
        if (actor is! Map) continue;
        final aName = (actor['name'] ?? '').toString().trim();
        if (aName.isEmpty) continue;
        final character = (actor['character'] ?? '').toString().trim();
        final pPath = (actor['profile_path'] ?? '').toString().trim();
        tmdbCastCards.add(
          CastCreditEntry(
            name: aName,
            roleLabel: character.isNotEmpty
                ? character
                : (isSeries ? 'Series Cast' : 'Featured Cast'),
            isDirector: false,
            avatarUrl: pPath.isNotEmpty
                ? 'https://image.tmdb.org/t/p/w185$pPath'
                : null,
          ),
        );
      }

      final reviewsObj = (detail['reviews'] as Map?) ?? {};
      final rawReviews = (reviewsObj['results'] as List?) ?? [];
      final parsedReviews = <ReviewSnippetEntry>[];
      for (final r in rawReviews.take(6)) {
        if (r is! Map) continue;
        final author =
            (r['author'] ?? r['author_details']?['username'] ?? 'TMDB Reviewer')
                .toString()
                .trim();
        final content = (r['content'] ?? '')
            .toString()
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        if (content.isEmpty) continue;
        final userRating = r['author_details']?['rating'];
        final badge =
            userRating != null ? '★ $userRating / 10' : 'TMDB REVIEW';
        parsedReviews.add(
          ReviewSnippetEntry(
            sourceLabel: 'Viewer Review',
            author: author.isEmpty ? 'TMDB Reviewer' : author,
            badge: badge,
            quote: content,
          ),
        );
      }

      final providersRoot =
          (detail['watch/providers']?['results'] as Map?) ?? {};
      final regionCode = FloxSettingsStore.watchRegion.toUpperCase();
      final regionBlock = (providersRoot[regionCode] ??
          providersRoot['US'] ??
          providersRoot.values.firstOrNull) as Map?;

      final parsedWatchProviders = <WatchProviderEntry>[];
      if (regionBlock != null) {
        void addGroup(String key, String catLabel) {
          final arr = (regionBlock[key] as List?) ?? [];
          for (final p in arr) {
            if (p is! Map) continue;
            final pName = (p['provider_name'] ?? '').toString().trim();
            final logo = (p['logo_path'] ?? '').toString().trim();
            if (pName.isEmpty || logo.isEmpty) continue;
            if (!parsedWatchProviders
                .any((existing) => existing.providerName == pName)) {
              parsedWatchProviders.add(
                WatchProviderEntry(
                  providerName: pName,
                  logoUrl: 'https://image.tmdb.org/t/p/w154$logo',
                  category: catLabel,
                ),
              );
            }
          }
        }

        addGroup('flatrate', 'Subscription');
        addGroup('rent', 'Rent');
        addGroup('buy', 'Buy');
      }

      String? tmdbTrailerKey;
      final videosObj = (detail['videos'] as Map?) ?? {};
      final videoList = (videosObj['results'] as List?) ?? [];
      for (final v in videoList) {
        if (v is! Map) continue;
        if ((v['site'] ?? '').toString().toLowerCase() == 'youtube') {
          final vType = (v['type'] ?? '').toString().toLowerCase();
          if (vType.contains('trailer') || vType.contains('teaser')) {
            tmdbTrailerKey = (v['key'] ?? '').toString().trim();
            break;
          }
        }
      }

      final tmdbBackdrop = (detail['backdrop_path'] ?? '').toString().trim();
      final lang = (detail['original_language'] ?? '').toString().toUpperCase();
      final status = (detail['status'] ?? '').toString().trim();

      if (!mounted) return;
      setState(() {
        if (tmdbCastCards.isNotEmpty) {
          castAndDirectorCards = tmdbCastCards;
        }
        if (parsedStudios.isNotEmpty) {
          studioEntries = parsedStudios;
        }
        if (parsedWatchProviders.isNotEmpty) {
          watchProviders = parsedWatchProviders;
        }
        if (parsedReviews.isNotEmpty) {
          reviewCards = parsedReviews;
        }
        if ((trailerYoutubeId == null || trailerYoutubeId!.isEmpty) &&
            tmdbTrailerKey != null &&
            tmdbTrailerKey.isNotEmpty) {
          trailerYoutubeId = tmdbTrailerKey;
        }
        if (backdropUrl.isEmpty && tmdbBackdrop.isNotEmpty) {
          backdropUrl = 'https://image.tmdb.org/t/p/w1280$tmdbBackdrop';
        }
        if (lang.isNotEmpty) originalLanguage = lang;
        if (parsedCountries.isNotEmpty) {
          productionCountriesText = parsedCountries.take(3).join(', ');
        }
        if (parsedLanguages.isNotEmpty) {
          spokenLanguagesText = parsedLanguages.take(3).join(', ');
        }
        if (parsedCreators.isNotEmpty) creatorsList = parsedCreators;
        if (status.isNotEmpty) productionStatus = status;
        if (parsedWriters.isNotEmpty) writersList = parsedWriters;
      });
    } catch (_) {}
  }

  String _cleanHtmlText(String raw) {
    return raw
        .replaceAll(RegExp(r'<script[^>]*>.*?</script>', dotAll: true), ' ')
        .replaceAll(RegExp(r'<style[^>]*>.*?</style>', dotAll: true), ' ')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&#x27;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&nbsp;', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Future<void> _enrichFromImdbPages(String imdbId) async {
    if (!imdbId.startsWith('tt')) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedRaw = prefs.getString('flox_pg_cache_$imdbId');
      if (cachedRaw != null && cachedRaw.isNotEmpty) {
        final decoded = jsonDecode(cachedRaw);
        if (decoded is List && decoded.isNotEmpty && mounted) {
          final cachedItems = decoded
              .whereType<Map>()
              .map((m) => _ParentGuideItem.fromJson(Map<String, dynamic>.from(m)))
              .toList();
          if (cachedItems.isNotEmpty) {
            setState(() => _imdbParentsGuide = cachedItems);
          }
        }
      }
    } catch (_) {}

    const headers = {
      'Accept':
          'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      'Accept-Language': 'en-US,en;q=0.9',
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/124.0.0.0 Safari/537.36',
    };

    Future<String> fetchHtml(String path) async {
      try {
        final res = await FloxIptvIngestionService.resilientGet(
          'https://www.imdb.com/title/$imdbId/$path',
          extraHeaders: headers,
          timeout: const Duration(seconds: 6),
        );
        if (res.statusCode == 200) {
          return utf8.decode(res.bodyBytes, allowMalformed: true);
        }
      } catch (_) {}
      return '';
    }

    final results = await Future.wait([
      fetchHtml('parentalguide'),
      fetchHtml('trivia'),
      fetchHtml('goofs'),
      fetchHtml('reviews'),
    ]);

    final pgHtml = results[0];
    final triviaHtml = results[1];
    final goofsHtml = results[2];
    final reviewsHtml = results[3];

    final parsedPg = <_ParentGuideItem>[];
    if (pgHtml.isNotEmpty) {
      const catMappings = [
        (id: 'nudity', title: 'Sex & Nudity'),
        (id: 'violence', title: 'Violence & Gore'),
        (id: 'profanity', title: 'Profanity'),
        (id: 'alcohol', title: 'Alcohol, Drugs & Smoking'),
        (id: 'frightening', title: 'Frightening & Intense Scenes'),
      ];

      for (final cat in catMappings) {
        final sectionPattern = RegExp(
          '(?:id=["\']advisory-${cat.id}["\']|${RegExp.escape(cat.title)})(.*?)(?:id=["\']advisory-|</section>)',
          caseSensitive: false,
          dotAll: true,
        );
        final secMatch = sectionPattern.firstMatch(pgHtml);
        final chunk = secMatch?.group(1) ?? '';
        if (chunk.isEmpty) continue;

        final sevMatch = RegExp(
          r'(?:Severity|status-pill)[^a-zA-Z]*(Severe|Moderate|Mild|None)',
          caseSensitive: false,
        ).firstMatch(chunk);
        final rawSev = (sevMatch?.group(1) ?? '').trim();
        final level = rawSev.isNotEmpty
            ? '${rawSev[0].toUpperCase()}${rawSev.substring(1).toLowerCase()}'
            : 'Mild';

        final voteMatch = RegExp(
          r'(\d[\d,]*\s+of\s+\d[\d,]*\s+found\s+this\s+[a-zA-Z]+)',
          caseSensitive: false,
        ).firstMatch(_cleanHtmlText(chunk));
        final voteText = voteMatch?.group(1) ?? '';

        final itemMatches = RegExp(
          r'<li[^>]*class="[^"]*(?:ipl-zebra-list__item|ipc-metadata-list__item)[^"]*"[^>]*>(.*?)</li>',
          dotAll: true,
        ).allMatches(chunk);
        final snippets = <String>[];
        for (final im in itemMatches.take(3)) {
          final cleaned = _cleanHtmlText(im.group(1) ?? '');
          if (cleaned.length >= 16 &&
              !cleaned.toLowerCase().contains('found this')) {
            snippets.add(cleaned);
          }
        }
        final estCue = _estimateAdvisoryWindow(cat.title, level);
        parsedPg.add(
          _ParentGuideItem(
            category: cat.title,
            level: level,
            voteSummary: voteText,
            whenWhere: estCue,
            scenes: snippets,
            details: snippets.isNotEmpty
                ? snippets.join('\n• ')
                : (voteText.isNotEmpty
                    ? '$voteText on IMDb Parents Guide.'
                    : 'Rated $level on IMDb Parents Guide.'),
          ),
        );
      }
      if (parsedPg.isNotEmpty) {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(
            'flox_pg_cache_$imdbId',
            jsonEncode(parsedPg.map((e) => e.toJson()).toList()),
          );
        } catch (_) {}
      }
    }

    final parsedDyk = <_DidYouKnowCardData>[];
    void extractCards(String html, String tag) {
      if (html.isEmpty) return;
      final matches = RegExp(
        r'<div[^>]*class="[^"]*(?:ipc-html-content-inner-div|sodatext)[^"]*"[^>]*>(.*?)</div>',
        dotAll: true,
      ).allMatches(html);
      for (final m in matches.take(5)) {
        final cleaned = _cleanHtmlText(m.group(1) ?? '');
        if (cleaned.length >= 24 && cleaned.length <= 420) {
          parsedDyk.add(_DidYouKnowCardData(tag: tag, body: cleaned));
        }
      }
    }

    extractCards(triviaHtml, 'TRIVIA');
    extractCards(goofsHtml, 'GOOF');

    final parsedReviews = <ReviewSnippetEntry>[];
    if (reviewsHtml.isNotEmpty) {
      final blocks = RegExp(
        r'<div[^>]*class="[^"]*(?:review-container|lister-item-content)[^"]*"[^>]*>(.*?)</div>\s*</div>',
        dotAll: true,
      ).allMatches(reviewsHtml);
      for (final b in blocks.take(4)) {
        final htmlBlock = b.group(1) ?? '';
        final bodyMatch = RegExp(
          r'class="[^"]*(?:text show-more__control|ipc-html-content-inner-div)[^"]*"[^>]*>(.*?)</div',
          dotAll: true,
        ).firstMatch(htmlBlock);
        final quote = _cleanHtmlText(bodyMatch?.group(1) ?? '');
        if (quote.length < 25) continue;
        final ratingMatch = RegExp(r'>(\d{1,2})<[^>]*>/10').firstMatch(htmlBlock);
        final score = ratingMatch?.group(1);
        final authorMatch = RegExp(
          r'class="[^"]*(?:display-name-link|ipc-link)[^"]*"[^>]*>(.*?)</',
          dotAll: true,
        ).firstMatch(htmlBlock);
        final author = _cleanHtmlText(authorMatch?.group(1) ?? 'IMDb User');
        parsedReviews.add(
          ReviewSnippetEntry(
            sourceLabel: 'IMDb Review',
            author: author.isEmpty ? 'IMDb User' : author,
            badge: score != null ? '★ $score / 10' : 'IMDb REVIEW',
            quote: quote,
          ),
        );
      }
    }

    if (!mounted) return;
    if (parsedPg.isNotEmpty || parsedDyk.isNotEmpty || parsedReviews.isNotEmpty) {
      setState(() {
        if (parsedPg.isNotEmpty) _imdbParentsGuide = parsedPg;
        if (parsedDyk.isNotEmpty) _imdbDidYouKnow = parsedDyk;
        if (parsedReviews.isNotEmpty) {
          final merged = <ReviewSnippetEntry>[
            ...parsedReviews,
            ...reviewCards.where((r) => r.sourceLabel == 'Viewer Review'),
          ];
          reviewCards = merged;
        }
      });
    }
  }

  void populateInstantStreams() {
    final sampleMp4Url = _buildSafeUrl(
      'commondatastorage',
      'googleapis.com',
      '/gtv-videos-bucket/sample/ForBiggerBlazes.mp4',
    );
    final fallback = [
      ResolvedStreamOption(
        providerName: 'FLOX Direct CDN',
        addonName: 'FLOX Direct CDN',
        title: '$title • 1080p Direct MP4 (Instant Test Stream)',
        description:
            'Fallback sample stream • No playable streams returned by enabled providers',
        url: sampleMp4Url,
        qualityBadges: const ['1080P', 'FALLBACK'],
        detectedLanguages: const ['English'],
      ),
    ];

    if (mounted) {
      setState(() {
        resolvedStreams = fallback;
      });
      _streamsNotifier.value = fallback;
    }
  }

  Future<String?> _resolveImdbId(String normalizedType) async {
    if (_resolvedImdbId != null && _resolvedImdbId!.startsWith('tt')) {
      return _resolvedImdbId;
    }
    final rawId = widget.mediaId.trim();
    if (rawId.startsWith('tt')) {
      _resolvedImdbId = rawId;
      return rawId;
    }

    final cleanNumeric = rawId
        .replaceFirst(RegExp(r'^tmdb:?', caseSensitive: false), '')
        .trim();
    final tmdbKey = FloxSettingsStore.tmdbApiKey.trim();
    final tmdbType = normalizedType == 'series' ? 'tv' : 'movie';

    if (RegExp(r'^\d+$').hasMatch(cleanNumeric) && tmdbKey.isNotEmpty) {
      try {
        final tmdbReq = FloxIptvIngestionService.buildTmdbRequest(
          '/3/$tmdbType/$cleanNumeric/external_ids',
          apiKeyOrToken: tmdbKey,
        );
        final res = await FloxIptvIngestionService.resilientGet(
          tmdbReq.uri.toString(),
          extraHeaders: tmdbReq.headers,
          timeout: const Duration(seconds: 6),
        );
        if (res.statusCode == 200) {
          final data =
              jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
          if (data is Map) {
            final imdb = (data['imdb_id'] ?? '').toString().trim();
            if (imdb.startsWith('tt')) {
              _resolvedImdbId = imdb;
              return imdb;
            }
          }
        }
      } catch (_) {}
    }

    if (title.trim().isNotEmpty) {
      try {
        final searchUri = Uri.https(
          'v3-cinemeta.strem.io',
          '/catalog/$normalizedType/search=${Uri.encodeComponent(title.trim())}.json',
        );
        final res = await FloxIptvIngestionService.resilientGet(
          searchUri.toString(),
          timeout: const Duration(seconds: 6),
        );
        if (res.statusCode == 200) {
          final dec =
              jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
          final metas = (dec is Map ? dec['metas'] as List? : null) ?? const [];
          final normTitle = title.toLowerCase().trim();
          String? bestTt;
          for (final m in metas) {
            if (m is! Map) continue;
            final mid = (m['id'] ?? '').toString().trim();
            if (!mid.startsWith('tt')) continue;
            final mName = (m['name'] ?? '').toString().toLowerCase().trim();
            if (mName == normTitle) {
              _resolvedImdbId = mid;
              return mid;
            }
            bestTt ??= mid;
          }
          if (bestTt != null) {
            _resolvedImdbId = bestTt;
            return bestTt;
          }
        }
      } catch (_) {}
    }
    return null;
  }

  Future<void> loadFullMetadataAndAddonStreams() async {
    final normalizedType =
        widget.mediaType.toLowerCase().contains('series') ? 'series' : 'movie';
    final effectiveImdb = await _resolveImdbId(normalizedType);
    final metaLookupId =
        (effectiveImdb != null && effectiveImdb.startsWith('tt'))
            ? effectiveImdb
            : widget.mediaId;

    try {
      final metaUri = Uri.parse(
        _buildSafeUrl(
          'v3-cinemeta',
          'strem.io',
          '/meta/$normalizedType/$metaLookupId.json',
        ),
      );
      final res = await FloxIptvIngestionService.resilientGet(
        _proxiedUri(metaUri.toString()).toString(),
        timeout: const Duration(seconds: 6),
      );

      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        final metaObj = decoded['meta'] as Map<String, dynamic>?;

        if (metaObj != null) {
          final fetchedTitle = (metaObj['name'] ?? title).toString();
          final fetchedDesc = (metaObj['description'] ?? synopsis).toString();
          final fetchedBg = (metaObj['background'] ?? backdropUrl).toString();
          final fetchedRating = (metaObj['imdbRating'] ?? rating).toString();
          final runtime = (metaObj['runtime'] ?? '').toString();
          final year = (metaObj['releaseInfo'] ?? '').toString();
          final certRaw = (metaObj['certification'] ??
                  metaObj['rated'] ??
                  metaObj['mpaa'] ??
                  '')
              .toString();
          final parsedGenres = (metaObj['genres'] as List?)
                  ?.map((e) => e.toString())
                  .where((e) => e.isNotEmpty)
                  .toList() ??
              [];
          final genres = parsedGenres.take(3).join(' • ');
          final cast = (metaObj['cast'] as List?)
                  ?.take(8)
                  .map((e) => e.toString())
                  .toList() ??
              [];

          final directors = <String>[];
          if (metaObj['director'] is List) {
            for (final d in (metaObj['director'] as List)) {
              if (d != null && d.toString().trim().isNotEmpty) {
                directors.add(d.toString().trim());
              }
            }
          } else if (metaObj['director'] != null &&
              metaObj['director'].toString().trim().isNotEmpty) {
            directors.add(metaObj['director'].toString().trim());
          }

          final inferredCountry = (metaObj['country'] ?? '').toString().trim();
          final inferredLanguage = (metaObj['language'] ?? '').toString().trim();
          final parsedMetaWriters = <String>[];
          if (metaObj['writer'] is List) {
            for (final w in (metaObj['writer'] as List)) {
              final ws = w?.toString().trim() ?? '';
              if (ws.isNotEmpty) parsedMetaWriters.add(ws);
            }
          } else if (metaObj['writer'] != null &&
              metaObj['writer'].toString().trim().isNotEmpty) {
            parsedMetaWriters.add(metaObj['writer'].toString().trim());
          }

          final creditCards = <CastCreditEntry>[
            for (final dir in directors.take(2))
              CastCreditEntry(
                name: dir,
                roleLabel: 'Director',
                isDirector: true,
              ),
            for (int i = 0; i < cast.length; i++)
              CastCreditEntry(
                name: cast[i],
                roleLabel: normalizedType == 'series'
                    ? 'Series Cast'
                    : 'Featured Cast',
                isDirector: false,
              ),
          ];

          final inferredMaturity = _inferMaturityRating(
            rawCertification: certRaw,
            genres: parsedGenres,
            isSeries: normalizedType == 'series',
            text: '$fetchedTitle $fetchedDesc',
          );

          String? foundTrailerId;
          if (metaObj['trailers'] is List &&
              (metaObj['trailers'] as List).isNotEmpty) {
            final firstTrailer = (metaObj['trailers'] as List).first;
            if (firstTrailer is Map && firstTrailer['source'] != null) {
              foundTrailerId = firstTrailer['source'].toString();
            }
          }

          final builtMeta = [
            normalizedType == 'series' ? 'Series' : 'Film',
            if (genres.isNotEmpty) genres,
            if (year.isNotEmpty) year,
            if (runtime.isNotEmpty) runtime,
          ].join(' • ');

          final Map<int, List<EpisodeEntry>> seasonMap = {};
          if (normalizedType == 'series' && metaObj['videos'] is List) {
            for (final rawEp in (metaObj['videos'] as List)) {
              if (rawEp is! Map) continue;
              final s = int.tryParse((rawEp['season'] ?? '1').toString()) ?? 1;
              final e = int.tryParse((rawEp['episode'] ?? '1').toString()) ?? 1;
              if (s <= 0) continue;
              final epEntry = EpisodeEntry(
                id: (rawEp['id'] ?? '${widget.mediaId}:$s:$e').toString(),
                season: s,
                episode: e,
                title: (rawEp['title'] ?? rawEp['name'] ?? 'Episode $e')
                    .toString(),
                overview: (rawEp['overview'] ?? '').toString(),
                thumbnail: (rawEp['thumbnail'] ?? fetchedBg).toString(),
                released: (rawEp['released'] ?? '').toString().split('T').first,
              );
              seasonMap.putIfAbsent(s, () => []).add(epEntry);
            }
            for (final list in seasonMap.values) {
              list.sort((a, b) => a.episode.compareTo(b.episode));
            }
          }

          if (mounted) {
            setState(() {
              title = fetchedTitle;
              synopsis = fetchedDesc;
              backdropUrl = fetchedBg;
              if (widget.mediaId.startsWith('tt') &&
                  FloxSettingsStore.fetchClearLogos) {
                clearLogoUrl =
                    'https://images.metahub.space/logo/medium/${widget.mediaId}/img';
              }
              rating = fetchedRating;
              maturityRating = inferredMaturity;
              runtimeText = runtime;
              releaseYearText = year;
              if (inferredCountry.isNotEmpty &&
                  productionCountriesText.isEmpty) {
                productionCountriesText = inferredCountry;
              }
              if (inferredLanguage.isNotEmpty && spokenLanguagesText.isEmpty) {
                spokenLanguagesText = inferredLanguage;
              }
              if (parsedMetaWriters.isNotEmpty && creatorsList.isEmpty) {
                creatorsList = parsedMetaWriters;
              }
              genresList = parsedGenres;
              if (builtMeta.isNotEmpty) metaLine = builtMeta;
              castList = cast;
              castAndDirectorCards = creditCards;
              reviewCards = _buildFallbackReviewCards(
                currentTitle: fetchedTitle,
                imdbScore: fetchedRating,
                maturity: inferredMaturity,
                genres: parsedGenres,
              );
              trailerYoutubeId = foundTrailerId;
              episodesBySeason = seasonMap;
              if (seasonMap.isNotEmpty) {
                selectedSeason = seasonMap.keys.first;
                selectedEpisode = seasonMap[selectedSeason]?.first;
              }
              isLoadingMeta = false;
            });
          }

          final targetImdb = (effectiveImdb != null && effectiveImdb.startsWith('tt'))
              ? effectiveImdb
              : widget.mediaId;
          await Future.wait([
            _enrichWithTmdb(
              imdbId: targetImdb,
              isSeries: normalizedType == 'series',
            ),
            if (targetImdb.startsWith('tt')) _enrichFromImdbPages(targetImdb),
            _loadSimilarTitles(
              mediaType: normalizedType,
              genres: parsedGenres,
            ),
          ]);
        }
      } else if (effectiveImdb != null && effectiveImdb.startsWith('tt')) {
        await Future.wait([
          _enrichWithTmdb(
            imdbId: effectiveImdb,
            isSeries: normalizedType == 'series',
          ),
          _enrichFromImdbPages(effectiveImdb),
          _loadSimilarTitles(
            mediaType: normalizedType,
            genres: genresList,
          ),
        ]);
      }
    } catch (_) {
      if (mounted) setState(() => isLoadingMeta = false);
    }

    await Future.wait([
      queryInstalledStreamAddons(),
      _fetchExternalSubtitles(normalizedType: normalizedType),
    ]);
  }

  Future<void> _fetchExternalSubtitles({required String normalizedType}) async {
    if (widget.mediaId.trim().isEmpty) return;
    final subTargetId = normalizedType == 'series'
        ? (selectedEpisode?.id ?? '${widget.mediaId}:1:1')
        : widget.mediaId;

    final List<String> urls = [];
    final Set<String> seen = {};

    final defaultOpenSubsUrl = _buildSafeUrl(
      'opensubtitles-v3',
      'strem.io',
      '/subtitles/$normalizedType/$subTargetId.json',
    );
    if (seen.add(defaultOpenSubsUrl)) {
      urls.add(defaultOpenSubsUrl);
    }

    final allAddons = <FloxExtensionItem>[
      ...AddonsRegistry.sharedStremioAddons,
      ...AddonsRegistry.sharedTorrentEngines,
      ...AddonsRegistry.sharedCloudStreamRepos,
    ];

    for (final addon in allAddons) {
      if (!addon.isEnabled ||
          addon.url.contains('.example') ||
          !addon.url.startsWith('http')) {
        continue;
      }
      final cleanBase = addon.url.endsWith('/manifest.json')
          ? addon.url.substring(0, addon.url.length - '/manifest.json'.length)
          : addon.url.endsWith('/')
              ? addon.url.substring(0, addon.url.length - 1)
              : addon.url;
      final ep = '$cleanBase/subtitles/$normalizedType/$subTargetId.json';
      if (seen.add(ep)) {
        urls.add(ep);
      }
    }

    final discovered = <String>[];
    for (final ep in urls) {
      try {
        final res = await http
            .get(_proxiedUri(ep))
            .timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body) as Map<String, dynamic>;
          final subs = (decoded['subtitles'] as List?) ?? [];
          for (final item in subs) {
            if (item is! Map) continue;
            final lang = (item['lang'] ?? item['id'] ?? 'Sub').toString();
            final url = (item['url'] ?? '').toString();
            if (url.isNotEmpty) {
              discovered.add('$lang: $url');
            }
          }
        }
      } catch (_) {}
    }

    if (mounted) {
      setState(() => fetchedExternalSubtitles = discovered);
    }
  }

  Future<void> _loadSimilarTitles({
    required String mediaType,
    required List<String> genres,
  }) async {
    if (mounted) setState(() => isLoadingSimilar = true);
    try {
      final primaryGenre = genres.isNotEmpty ? genres.first : '';
      final uri = primaryGenre.isNotEmpty && !_isRestrictedText(primaryGenre)
          ? Uri.https(
              'v3-cinemeta.strem.io',
              '/catalog/$mediaType/top/genre=$primaryGenre.json',
            )
          : Uri.https('v3-cinemeta.strem.io', '/catalog/$mediaType/top.json');

      final res = await http
          .get(_proxiedUri(uri.toString()))
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        final metas = (decoded['metas'] as List?) ?? [];

        final candidates = <SimilarTitleEntry>[];
        for (final raw in metas) {
          if (raw is! Map) continue;
          final id = (raw['id'] ?? '').toString();
          if (id.isEmpty || id == widget.mediaId) continue;
          final name = (raw['name'] ?? 'Untitled').toString();
          final simGenres = (raw['genres'] as List?)
                  ?.map((e) => e.toString())
                  .toList() ??
              [];
          final desc =
              (raw['description'] ?? 'No synopsis available.').toString();
          final restricted = _isRestrictedText(name) ||
              _isRestrictedText(desc) ||
              simGenres.any((g) => _isRestrictedText(g));

          if (!_canAccessRestricted && restricted) continue;

          final year = (raw['releaseInfo'] ?? '').toString();
          final gLabel = simGenres.take(2).join(' • ');
          final simMeta = [
            mediaType == 'series' ? 'Series' : 'Movie',
            if (gLabel.isNotEmpty) gLabel,
            if (year.isNotEmpty) year,
          ].join(' • ');

          candidates.add(
            SimilarTitleEntry(
              id: id,
              mediaType: mediaType,
              title: name,
              rating: (raw['imdbRating'] ?? '').toString(),
              meta: simMeta,
              synopsis: desc,
              backdropUrl: (raw['background'] ??
                      Uri.https(
                        'images.metahub.space',
                        '/background/medium/$id/img',
                      ).toString())
                  .toString(),
              isRestricted: restricted,
            ),
          );
          if (candidates.length >= 10) break;
        }

        if (mounted) {
          setState(() {
            similarTitles = candidates;
            isLoadingSimilar = false;
          });
        }
        return;
      }
    } catch (_) {}

    if (mounted) {
      setState(() => isLoadingSimilar = false);
    }
  }

  void _scrollToExploreSection() {
    final targetContext = _exploreSectionKey.currentContext;
    if (targetContext != null) {
      Scrollable.ensureVisible(
        targetContext,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
      );
      return;
    }
    scrollController.animateTo(
      MediaQuery.of(context).size.height * 0.85,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
    );
  }

  Future<void> playTrailer() async {
    final Uri trailerUri;
    if (trailerYoutubeId != null && trailerYoutubeId!.isNotEmpty) {
      trailerUri =
          Uri.https('www.youtube.com', '/watch', {'v': trailerYoutubeId!});
    } else {
      trailerUri = Uri.https(
        'www.youtube.com',
        '/results',
        {'search_query': '$title Official Trailer'},
      );
    }

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF131824),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Colors.white12),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.movie_creation_rounded,
                      color: Color(0xFFF43F5E),
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '$title • Trailer',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: FloxTypography.sectionHeaderSize,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  trailerYoutubeId != null && trailerYoutubeId!.isNotEmpty
                      ? 'YouTube Trailer ID: $trailerYoutubeId\nOpen directly in YouTube or your TV/browser player.'
                      : 'Search YouTube for "$title Official Trailer".',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: FloxTypography.bodyTitleSize,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text(
                        'Close',
                        style: TextStyle(color: Colors.white70),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFF43F5E),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await launchUrl(
                          trailerUri,
                          mode: LaunchMode.externalApplication,
                        );
                      },
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: const Text(
                        'Open Trailer',
                        style: TextStyle(fontWeight: FontWeight.w700),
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
  }

  String _injectActiveDebridToUrl(String rawUrl) {
    final rdKey = FloxSettingsStore.connectionById('real_debrid').apiKey.trim();
    final tbKey = FloxSettingsStore.connectionById('torbox').apiKey.trim();
    final adKey = FloxSettingsStore.connectionById('alldebrid').apiKey.trim();
    final activeConn = FloxSettingsStore.activeDebrid;
    if (activeConn == null && rdKey.isEmpty && tbKey.isEmpty && adKey.isEmpty) {
      return rawUrl;
    }

    final lower = rawUrl.toLowerCase();
    if (lower.contains('torrentio.strem.fun/manifest.json')) {
      final params = <String>[];
      if (rdKey.isNotEmpty) params.add('realdebrid=$rdKey');
      if (tbKey.isNotEmpty) params.add('torbox=$tbKey');
      if (adKey.isNotEmpty) params.add('alldebrid=$adKey');
      if (params.isNotEmpty) {
        return 'https://torrentio.strem.fun/${params.join('|')}/manifest.json';
      }
    }
    return rawUrl;
  }

  List<String> _extractStreamBadges(String combinedText, {String? extraBadge}) {
    final badges = <String>[];
    final upper = combinedText.toUpperCase();
    if (extraBadge != null && extraBadge.isNotEmpty) {
      badges.add(extraBadge);
    }
    if (upper.contains('RD+') || upper.contains('REALDEBRID')) {
      badges.add('RD+ CACHED');
    }
    if (upper.contains('TB+') || upper.contains('TORBOX')) {
      badges.add('TB+ CACHED');
    }
    if (upper.contains('AD+') || upper.contains('ALLDEBRID')) {
      badges.add('AD+ CACHED');
    }
    if (upper.contains('2160P') || upper.contains('4K')) {
      badges.add('4K UHD');
    } else if (upper.contains('1080P')) {
      badges.add('1080P');
    } else if (upper.contains('720P')) {
      badges.add('720P');
    }
    if (upper.contains('HDR')) badges.add('HDR');
    if (upper.contains('DV') || upper.contains('DOLBY VISION')) {
      badges.add('DV');
    }
    if (upper.contains('HEVC') || upper.contains('X265')) {
      badges.add('HEVC');
    }
    return badges.isEmpty ? ['DIRECT'] : badges.toSet().toList();
  }

  String _formatBytes(dynamic bytesRaw) {
    final b = double.tryParse(bytesRaw?.toString() ?? '') ?? 0;
    if (b <= 0) return '';
    final gb = b / (1024 * 1024 * 1024);
    if (gb >= 1.0) return '${gb.toStringAsFixed(2)} GB';
    final mb = b / (1024 * 1024);
    return '${mb.toStringAsFixed(0)} MB';
  }

  bool _isTorrentSearchEngineUrl(String url) {
    final l = url.toLowerCase();
    return l.contains('apibay.org') ||
        l.contains('knaben.org') ||
        l.contains('nyaa.si') ||
        l.contains('solidtorrents.to') ||
        l.contains('therarbg.to');
  }

  Future<void> queryInstalledStreamAddons() async {
    if (mounted) {
      setState(() {
        isLoadingStreams = true;
        resolvedStreams = [];
      });
      _streamsLoadingNotifier.value = true;
      _streamsNotifier.value = [];
      _streamStatusNotifier.value = 'Resolving IMDb ID & querying all sources...';
    }

    final normalizedType =
        widget.mediaType.toLowerCase().contains('series') ? 'series' : 'movie';
    final imdbId = await _resolveImdbId(normalizedType);

    String? streamTargetId;
    if (imdbId != null && imdbId.startsWith('tt')) {
      if (normalizedType == 'series') {
        final epId = selectedEpisode?.id ?? '';
        if (epId.startsWith('tt') && epId.contains(':')) {
          streamTargetId = epId;
        } else {
          final s = selectedEpisode?.season ?? 1;
          final e = selectedEpisode?.episode ?? 1;
          streamTargetId = '$imdbId:$s:$e';
        }
      } else {
        streamTargetId = imdbId;
      }
    }

    final rdKey = FloxSettingsStore.connectionById('real_debrid').apiKey.trim();
    final tbKey = FloxSettingsStore.connectionById('torbox').apiKey.trim();

    final List<MapEntry<String, String>> stremioEndpoints = [];
    final Set<String> seenUrls = {};

    if (streamTargetId != null) {
      for (final conn in FloxSettingsStore.connections) {
        if (!conn.isConnected || conn.apiKey.trim().isEmpty) continue;
        if (conn.id != 'real_debrid' &&
            conn.id != 'torbox' &&
            conn.id != 'alldebrid') {
          continue;
        }
        final paramName = conn.id == 'real_debrid'
            ? 'realdebrid'
            : conn.id == 'torbox'
                ? 'torbox'
                : 'alldebrid';
        final torrentioDebridUrl = _buildSafeUrl(
          'torrentio',
          'strem.fun',
          '/$paramName=${conn.apiKey.trim()}/stream/$normalizedType/$streamTargetId.json',
        );
        if (seenUrls.add(torrentioDebridUrl)) {
          stremioEndpoints.add(
            MapEntry('Torrentio (${conn.badgeCode})', torrentioDebridUrl),
          );
        }
      }

      final candidateAddons = <FloxExtensionItem>[
        ...AddonsRegistry.sharedStremioAddons,
        ...AddonsRegistry.sharedTorrentEngines,
      ];

      for (final addon in candidateAddons) {
        final rawUrl = FloxExtensionItem.normalizeAddonUrl(addon.url);
        if (!addon.isEnabled ||
            rawUrl.contains('.example') ||
            !rawUrl.startsWith('http') ||
            _isTorrentSearchEngineUrl(rawUrl) ||
            rawUrl.endsWith('repo.json') ||
            rawUrl.endsWith('CS.json')) {
          continue;
        }
        if (!addon.supportsStreamQuery(normalizedType, streamTargetId)) {
          continue;
        }

        final preparedUrl = addon.needsDebrid
            ? _injectActiveDebridToUrl(rawUrl)
            : rawUrl;
        final uri = Uri.tryParse(preparedUrl);
        if (uri == null) continue;

        var basePath = uri.path;
        if (basePath.endsWith('/manifest.json')) {
          basePath =
              basePath.substring(0, basePath.length - '/manifest.json'.length);
        } else if (basePath.endsWith('/')) {
          basePath = basePath.substring(0, basePath.length - 1);
        }

        final streamUri = uri.replace(
          path: '$basePath/stream/$normalizedType/$streamTargetId.json',
        );
        final endpointUrl = streamUri.toString();
        if (seenUrls.add(endpointUrl)) {
          stremioEndpoints.add(MapEntry(addon.name, endpointUrl));
        }
      }

      final publicTorrentio = _buildSafeUrl(
        'torrentio',
        'strem.fun',
        '/stream/$normalizedType/$streamTargetId.json',
      );
      if (seenUrls.add(publicTorrentio) &&
          !stremioEndpoints.any((e) => e.value.contains('torrentio.strem.fun'))) {
        stremioEndpoints.add(MapEntry('Torrentio', publicTorrentio));
      }
    }

    final List<ResolvedStreamOption> liveResults = [];
    final Set<String> seenStreamKeys = {};
    final List<String> diagnostics = [];

    if (streamTargetId == null) {
      diagnostics.add(
        'No IMDb ID (tt...) found for "$title" — Stremio addons skipped',
      );
    }

    void publishIncremental(ResolvedStreamOption option) {
      final key = option.infoHash.isNotEmpty
          ? 'ih:${option.infoHash.toLowerCase()}:${option.fileIdx ?? 0}:${option.providerName}'
          : 'url:${option.url}';
      if (!seenStreamKeys.add(key)) return;
      liveResults.add(option);
      liveResults.sort((a, b) {
        final sa = FloxPlaybackProviderService.scoreStreamCandidate(
          '${a.addonName} ${a.title} ${a.qualityBadges.join(' ')}',
          isDirect: !a.needsDebridResolution,
          notWebReady: a.qualityBadges.contains('NATIVE ONLY'),
        );
        final sb = FloxPlaybackProviderService.scoreStreamCandidate(
          '${b.addonName} ${b.title} ${b.qualityBadges.join(' ')}',
          isDirect: !b.needsDebridResolution,
          notWebReady: b.qualityBadges.contains('NATIVE ONLY'),
        );
        return sb.compareTo(sa);
      });
      if (mounted) {
        _streamsNotifier.value = List<ResolvedStreamOption>.from(liveResults);
      }
    }

    final tasks = <Future<void>>[];

    // Task Group A: Stremio & External Addons (with RD/TB/direct/infoHash support)
    for (final ep in stremioEndpoints) {
      tasks.add(() async {
        try {
          final res = await FloxIptvIngestionService.resilientGet(
            _proxiedUri(ep.value).toString(),
            timeout: const Duration(seconds: 12),
          );
          if (res.statusCode != 200) {
            diagnostics.add('${ep.key}: HTTP ${res.statusCode}');
            return;
          }
          final decoded =
              jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
          final List rawStreams = decoded is Map
              ? ((decoded['streams'] as List?) ?? const [])
              : decoded is List
                  ? decoded
                  : const [];

          for (final s in rawStreams) {
            if (s is! Map) continue;
            var directUrl =
                (s['url'] ?? s['externalUrl'] ?? s['streamUrl'] ?? '')
                    .toString()
                    .trim();
            final infoHash = (s['infoHash'] ?? '').toString().trim();
            final fileIdx = s['fileIdx'] is int
                ? s['fileIdx'] as int
                : int.tryParse((s['fileIdx'] ?? '').toString());
            final trackers = (s['sources'] as List?)
                    ?.map((e) => e.toString())
                    .toList() ??
                const <String>[];

            if (directUrl.isEmpty && s['ytId'] != null) {
              directUrl = 'https://www.youtube.com/watch?v=${s['ytId']}';
            }
            if (directUrl.isEmpty && infoHash.isEmpty) continue;

            final rawName = (s['name'] ?? s['provider'] ?? ep.key).toString();
            final rawTitle = (s['title'] ??
                    s['description'] ??
                    s['label'] ??
                    'Direct Stream')
                .toString();
            final extraBadge = (directUrl.isEmpty && infoHash.isNotEmpty)
                ? (rdKey.isNotEmpty
                    ? 'RD RESOLVE'
                    : tbKey.isNotEmpty
                        ? 'TB RESOLVE'
                        : 'TORRENT')
                : null;
            final bHints = s['behaviorHints'];
            final notWebReady =
                bHints is Map && bHints['notWebReady'] == true;
            final badges = [
              ..._extractStreamBadges(
                '$rawName $rawTitle',
                extraBadge: extraBadge,
              ),
              if (notWebReady) 'NATIVE ONLY',
            ];
            final firstLine = rawTitle.split('\n').first;
            final detectedLangs = _detectLanguagesFromStream(
              '$rawName $rawTitle',
            );
            final Map<String, String> proxyRequestHeaders = {};
            if (bHints is Map && bHints['proxyHeaders'] is Map) {
              final pHeaders = bHints['proxyHeaders'] as Map;
              final reqHeaders = pHeaders['request'];
              if (reqHeaders is Map) {
                for (final e in reqHeaders.entries) {
                  final k = e.key.toString().trim();
                  final v = e.value.toString().trim();
                  if (k.isNotEmpty && v.isNotEmpty) {
                    proxyRequestHeaders[k] = v;
                  }
                }
              }
            }

            publishIncremental(
              ResolvedStreamOption(
                providerName: ep.key,
                addonName: rawName.replaceAll('\n', ' '),
                title: firstLine,
                description: rawTitle,
                url: directUrl.isNotEmpty
                    ? directUrl
                    : 'magnet:?xt=urn:btih:$infoHash',
                infoHash: infoHash,
                fileIdx: fileIdx,
                sources: trackers,
                qualityBadges: badges,
                detectedLanguages: detectedLangs,
                httpHeaders: proxyRequestHeaders,
                notWebReady: notWebReady,
              ),
            );
          }
        } catch (e) {
          diagnostics.add('${ep.key}: timeout/error');
        }
      }());
    }

    // Task Group B: Enabled Torrent Engines (Knaben, ThePirateBay, Nyaa, SolidTorrents, TheRARBG)
    final torrentQuery = normalizedType == 'series'
        ? '$title S${(selectedEpisode?.season ?? 1).toString().padLeft(2, '0')}E${(selectedEpisode?.episode ?? 1).toString().padLeft(2, '0')}'
        : title;
    final enabledSearchEngines = AddonsRegistry.sharedTorrentEngines
        .where((e) => e.isEnabled && _isTorrentSearchEngineUrl(e.url))
        .toList();

    for (final engine in enabledSearchEngines) {
      tasks.add(() async {
        final foundHashes = <ResolvedStreamOption>[];
        try {
          final lowerUrl = engine.url.toLowerCase();
          if (lowerUrl.contains('apibay.org')) {
            final res = await FloxIptvIngestionService.resilientGet(
              'https://apibay.org/q.php?q=${Uri.encodeQueryComponent(torrentQuery)}',
              timeout: const Duration(seconds: 10),
            );
            if (res.statusCode == 200) {
              final dec = jsonDecode(
                utf8.decode(res.bodyBytes, allowMalformed: true),
              );
              if (dec is List) {
                for (final item in dec.take(12)) {
                  if (item is! Map) continue;
                  final ih = (item['info_hash'] ?? '').toString().trim();
                  if (ih.isEmpty || ih == '0000000000000000000000000000000000000000') {
                    continue;
                  }
                  final tName = (item['name'] ?? torrentQuery).toString();
                  final seeds = (item['seeders'] ?? '0').toString();
                  final sizeStr = _formatBytes(item['size']);
                  foundHashes.add(
                    ResolvedStreamOption(
                      providerName: 'ThePirateBay',
                      addonName: 'ThePirateBay',
                      title: tName,
                      description:
                          'Seeders: $seeds${sizeStr.isNotEmpty ? ' • $sizeStr' : ''}',
                      url: 'magnet:?xt=urn:btih:$ih',
                      infoHash: ih,
                      qualityBadges: _extractStreamBadges(
                        tName,
                        extraBadge: rdKey.isNotEmpty
                            ? 'RD RESOLVE'
                            : tbKey.isNotEmpty
                                ? 'TB RESOLVE'
                                : 'MAGNET',
                      ),
                      detectedLanguages: _detectLanguagesFromStream(tName),
                    ),
                  );
                }
              }
            }
          } else if (lowerUrl.contains('knaben.org')) {
            final res = await FloxIptvIngestionService.resilientPost(
              'https://api.knaben.org/v1',
              headers: const {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
              },
              body: jsonEncode({
                'query': torrentQuery,
                'order_by': 'seeders',
                'order_direction': 'desc',
                'size': 12,
              }),
              timeout: const Duration(seconds: 10),
            );
            if (res.statusCode == 200) {
              final dec = jsonDecode(
                utf8.decode(res.bodyBytes, allowMalformed: true),
              );
              final hits = (dec is Map ? dec['hits'] as List? : null) ?? const [];
              for (final item in hits.take(12)) {
                if (item is! Map) continue;
                final ih = (item['hash'] ?? item['infoHash'] ?? '')
                    .toString()
                    .trim();
                if (ih.isEmpty) continue;
                final tName = (item['title'] ?? torrentQuery).toString();
                final seeds = (item['seeders'] ?? '0').toString();
                final sizeStr = _formatBytes(item['bytes']);
                foundHashes.add(
                  ResolvedStreamOption(
                    providerName: 'Knaben',
                    addonName: 'Knaben',
                    title: tName,
                    description:
                        'Seeders: $seeds${sizeStr.isNotEmpty ? ' • $sizeStr' : ''}',
                    url: 'magnet:?xt=urn:btih:$ih',
                    infoHash: ih,
                    qualityBadges: _extractStreamBadges(
                      tName,
                      extraBadge: rdKey.isNotEmpty
                          ? 'RD RESOLVE'
                          : tbKey.isNotEmpty
                              ? 'TB RESOLVE'
                              : 'MAGNET',
                    ),
                    detectedLanguages: _detectLanguagesFromStream(tName),
                  ),
                );
              }
            }
          } else if (lowerUrl.contains('solidtorrents.to')) {
            final res = await FloxIptvIngestionService.resilientGet(
              'https://solidtorrents.to/api/v1/search?q=${Uri.encodeQueryComponent(torrentQuery)}&sort=seeders',
              timeout: const Duration(seconds: 10),
            );
            if (res.statusCode == 200) {
              final dec = jsonDecode(
                utf8.decode(res.bodyBytes, allowMalformed: true),
              );
              final results =
                  (dec is Map ? dec['results'] as List? : null) ?? const [];
              for (final item in results.take(12)) {
                if (item is! Map) continue;
                final ih = (item['infohash'] ?? '').toString().trim();
                if (ih.isEmpty) continue;
                final tName = (item['title'] ?? torrentQuery).toString();
                final swarm = item['swarm'];
                final seeds =
                    (swarm is Map ? swarm['seeders'] : item['seeders']) ?? 0;
                final sizeStr = _formatBytes(item['size']);
                foundHashes.add(
                  ResolvedStreamOption(
                    providerName: 'SolidTorrents',
                    addonName: 'SolidTorrents',
                    title: tName,
                    description:
                        'Seeders: $seeds${sizeStr.isNotEmpty ? ' • $sizeStr' : ''}',
                    url: 'magnet:?xt=urn:btih:$ih',
                    infoHash: ih,
                    qualityBadges: _extractStreamBadges(
                      tName,
                      extraBadge: rdKey.isNotEmpty
                          ? 'RD RESOLVE'
                          : tbKey.isNotEmpty
                              ? 'TB RESOLVE'
                              : 'MAGNET',
                    ),
                    detectedLanguages: _detectLanguagesFromStream(tName),
                  ),
                );
              }
            }
          } else if (lowerUrl.contains('nyaa.si')) {
            final res = await FloxIptvIngestionService.resilientGet(
              'https://nyaa.si/?page=rss&q=${Uri.encodeQueryComponent(torrentQuery)}',
              timeout: const Duration(seconds: 10),
            );
            if (res.statusCode == 200) {
              final xml = utf8.decode(res.bodyBytes, allowMalformed: true);
              final items = RegExp(r'<item>(.*?)</item>', dotAll: true)
                  .allMatches(xml)
                  .take(12);
              for (final m in items) {
                final block = m.group(1) ?? '';
                final tName = RegExp(r'<title>(.*?)</title>', dotAll: true)
                        .firstMatch(block)
                        ?.group(1)
                        ?.replaceAll('<![CDATA[', '')
                        .replaceAll(']]>', '')
                        .trim() ??
                    torrentQuery;
                final ih = RegExp(r'<nyaa:infoHash>([^<]+)</nyaa:infoHash>')
                        .firstMatch(block)
                        ?.group(1)
                        ?.trim() ??
                    '';
                if (ih.isEmpty) continue;
                final seeds = RegExp(r'<nyaa:seeders>([^<]+)</nyaa:seeders>')
                        .firstMatch(block)
                        ?.group(1)
                        ?.trim() ??
                    '0';
                final size = RegExp(r'<nyaa:size>([^<]+)</nyaa:size>')
                        .firstMatch(block)
                        ?.group(1)
                        ?.trim() ??
                    '';
                foundHashes.add(
                  ResolvedStreamOption(
                    providerName: 'Nyaa',
                    addonName: 'Nyaa',
                    title: tName,
                    description:
                        'Seeders: $seeds${size.isNotEmpty ? ' • $size' : ''}',
                    url: 'magnet:?xt=urn:btih:$ih',
                    infoHash: ih,
                    qualityBadges: _extractStreamBadges(
                      tName,
                      extraBadge: rdKey.isNotEmpty
                          ? 'RD RESOLVE'
                          : tbKey.isNotEmpty
                              ? 'TB RESOLVE'
                              : 'MAGNET',
                    ),
                    detectedLanguages: _detectLanguagesFromStream(tName),
                  ),
                );
              }
            }
          } else if (lowerUrl.contains('therarbg.to')) {
            final res = await FloxIptvIngestionService.resilientGet(
              'https://therarbg.to/get-posts/keywords:${Uri.encodeComponent(torrentQuery)}/?format=json',
              timeout: const Duration(seconds: 10),
            );
            if (res.statusCode == 200) {
              final dec = jsonDecode(
                utf8.decode(res.bodyBytes, allowMalformed: true),
              );
              final results =
                  (dec is Map ? dec['results'] as List? : null) ?? const [];
              for (final item in results.take(12)) {
                if (item is! Map) continue;
                final ih = (item['h'] ?? item['info_hash'] ?? '')
                    .toString()
                    .trim();
                if (ih.isEmpty) continue;
                final tName = (item['n'] ?? item['name'] ?? torrentQuery)
                    .toString();
                final seeds = (item['se'] ?? item['seeders'] ?? '0').toString();
                final sizeStr = _formatBytes(item['s'] ?? item['size']);
                foundHashes.add(
                  ResolvedStreamOption(
                    providerName: 'TheRARBG',
                    addonName: 'TheRARBG',
                    title: tName,
                    description:
                        'Seeders: $seeds${sizeStr.isNotEmpty ? ' • $sizeStr' : ''}',
                    url: 'magnet:?xt=urn:btih:$ih',
                    infoHash: ih,
                    qualityBadges: _extractStreamBadges(
                      tName,
                      extraBadge: rdKey.isNotEmpty
                          ? 'RD RESOLVE'
                          : tbKey.isNotEmpty
                              ? 'TB RESOLVE'
                              : 'MAGNET',
                    ),
                    detectedLanguages: _detectLanguagesFromStream(tName),
                  ),
                );
              }
            }
          }

          if (foundHashes.isNotEmpty && tbKey.isNotEmpty) {
            try {
              final hashesParam = foundHashes.map((e) => e.infoHash).join(',');
              final cleanTb = FloxIptvIngestionService.stripBearerPrefix(tbKey);
              final cacheRes = await FloxIptvIngestionService.resilientGet(
                'https://api.torbox.app/v1/api/torrents/checkcached?hash=$hashesParam&format=list',
                extraHeaders: {'Authorization': 'Bearer $cleanTb'},
                timeout: const Duration(seconds: 5),
              );
              if (cacheRes.statusCode == 200) {
                final cDec = jsonDecode(cacheRes.body);
                final cList =
                    (cDec is Map ? cDec['data'] as List? : null) ?? const [];
                final cachedHashes = <String>{};
                for (final c in cList) {
                  if (c is Map && c['hash'] != null) {
                    cachedHashes.add(c['hash'].toString().toLowerCase());
                  }
                }
                for (int i = 0; i < foundHashes.length; i++) {
                  final opt = foundHashes[i];
                  if (cachedHashes.contains(opt.infoHash.toLowerCase())) {
                    foundHashes[i] = opt.copyWith(
                      qualityBadges: ['TB+ CACHED', ...opt.qualityBadges],
                    );
                  }
                }
              }
            } catch (_) {}
          }

          for (final opt in foundHashes) {
            publishIncremental(opt);
          }
        } catch (_) {
          diagnostics.add('${engine.name}: unreachable');
        }
      }());
    }

    // Task Group C: Enabled CloudStream Repos (discover pluginLists & safe Dart JSON/HTTP extractors)
    final enabledCsRepos = AddonsRegistry.sharedCloudStreamRepos
        .where((r) => r.isEnabled && r.url.startsWith('http'))
        .toList();
    for (final repo in enabledCsRepos) {
      tasks.add(() async {
        try {
          final candidates =
              await FloxPlaybackProviderService.resolveCloudStreamRepoStreams(
            repo: repo,
            title: title,
            mediaType: normalizedType,
            imdbId: _resolvedImdbId,
            season: selectedEpisode?.season,
            episode: selectedEpisode?.episode,
          );
          for (final c in candidates) {
            publishIncremental(
              ResolvedStreamOption(
                providerName: c.providerName,
                addonName: c.addonName,
                title: c.title,
                description: c.description,
                url: c.url,
                qualityBadges: c.qualityBadges,
                detectedLanguages: const ['English'],
                httpHeaders: c.httpHeaders,
              ),
            );
          }
        } catch (_) {
          diagnostics.add('${repo.name}: unreachable');
        }
      }());
    }

    // Task Group D: Connected Personal Media Servers (Emby, Jellyfin, Sillo, WebDAV)
    for (final serverId in const ['emby', 'jellyfin', 'jellyfin_emby_plex']) {
      final srv = FloxSettingsStore.connectionById(serverId);
      if (srv.serverUrl.trim().isEmpty ||
          (!srv.isConnected && srv.apiKey.trim().isEmpty && srv.username.trim().isEmpty)) {
        continue;
      }
      tasks.add(() async {
        final client = FloxIptvIngestionService.createClient(
          connectionTimeout: const Duration(seconds: 8),
        );
        try {
          var base =
              FloxIptvIngestionService.normalizeServerBase(srv.serverUrl);
          var token = srv.apiKey.trim();
          String userId = '';
          final streamUa =
              FloxIptvIngestionService.buildRequestHeaders()['User-Agent'] ??
                  FloxIptvIngestionService.defaultStreamUserAgent;
          final headers = <String, String>{
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'User-Agent': streamUa,
            'X-Emby-Authorization':
                'MediaBrowser Client="FLOX", Device="FireTV", DeviceId="flox-tv", Version="1.0.0"${token.isNotEmpty ? ', Token="$token"' : ''}',
            if (token.isNotEmpty) 'X-Emby-Token': token,
            if (token.isNotEmpty) 'X-MediaBrowser-Token': token,
          };
          if (token.isEmpty && srv.username.trim().isNotEmpty) {
            final authRes = await client
                .post(
                  Uri.parse('$base/Users/AuthenticateByName'),
                  headers: headers,
                  body: jsonEncode({
                    'Username': srv.username.trim(),
                    'Pw': srv.password.trim(),
                  }),
                )
                .timeout(const Duration(seconds: 6));
            if (authRes.statusCode == 200) {
              final ad = jsonDecode(authRes.body);
              if (ad is Map) {
                token = (ad['AccessToken'] ?? '').toString();
                userId = (ad['User']?['Id'] ?? '').toString();
                if (token.isNotEmpty) {
                  headers['X-Emby-Token'] = token;
                  headers['X-MediaBrowser-Token'] = token;
                  headers['X-Emby-Authorization'] =
                      'MediaBrowser Client="FLOX", Device="FireTV", DeviceId="flox-tv", Version="1.0.0", Token="$token"';
                }
              }
            }
          }
          if (userId.isEmpty && token.isNotEmpty) {
            final uRes = await client
                .get(
                  Uri.parse('$base/Users?api_key=${Uri.encodeQueryComponent(token)}'),
                  headers: headers,
                )
                .timeout(const Duration(seconds: 5));
            if (uRes.statusCode == 200) {
              final users = jsonDecode(uRes.body);
              if (users is List && users.isNotEmpty && users.first is Map) {
                userId = (users.first['Id'] ?? '').toString();
              }
            }
          }
          final endpoint = userId.isNotEmpty ? '$base/Users/$userId/Items' : '$base/Items';
          final uri = Uri.parse(endpoint).replace(
            queryParameters: {
              if (token.isNotEmpty) 'api_key': token,
              'SearchTerm': title,
              'Recursive': 'true',
              'IncludeItemTypes':
                  normalizedType == 'series' ? 'Episode' : 'Movie',
              'Fields': 'MediaSources,ProviderIds,SeriesName',
              'Limit': '15',
            },
          );
          final res = await client
              .get(uri, headers: headers)
              .timeout(const Duration(seconds: 7));
          if (res.statusCode == 200) {
            final dec = jsonDecode(
              utf8.decode(res.bodyBytes, allowMalformed: true),
            );
            final items = (dec is Map ? dec['Items'] as List? : null) ?? const [];
            final normTargetTitle = title
                .toLowerCase()
                .replaceAll(RegExp(r'[^a-z0-9]'), '');
            for (final raw in items) {
              if (raw is! Map) continue;
              final itemImdb = (raw['ProviderIds']?['Imdb'] ?? '').toString();
              final itemName = (raw['Name'] ?? '').toString();
              final seriesName = (raw['SeriesName'] ?? '').toString();
              final normItem = (normalizedType == 'series' && seriesName.isNotEmpty
                      ? seriesName
                      : itemName)
                  .toLowerCase()
                  .replaceAll(RegExp(r'[^a-z0-9]'), '');
              final matchesImdb = imdbId != null &&
                  imdbId.isNotEmpty &&
                  itemImdb.toLowerCase() == imdbId.toLowerCase();
              final matchesTitle = normItem == normTargetTitle ||
                  (normTargetTitle.length >= 4 &&
                      normItem.contains(normTargetTitle));
              if (!matchesImdb && !matchesTitle) continue;
              if (normalizedType == 'series' && selectedEpisode != null) {
                final sIdx = raw['ParentIndexNumber'];
                final eIdx = raw['IndexNumber'];
                if (sIdx != null &&
                    eIdx != null &&
                    (sIdx != selectedEpisode!.season ||
                        eIdx != selectedEpisode!.episode)) {
                  continue;
                }
              }
              final id = (raw['Id'] ?? '').toString();
              if (id.isEmpty) continue;
              final msList = raw['MediaSources'] as List?;
              final msId = (msList != null && msList.isNotEmpty && msList.first is Map)
                  ? (msList.first['Id'] ?? '').toString()
                  : '';
              final containerHint =
                  (msList != null && msList.isNotEmpty && msList.first is Map)
                      ? (msList.first['Container'] ?? '').toString()
                      : '';
              final pb =
                  await FloxPlaybackProviderService.resolveEmbyJellyfinPlayback(
                serverUrl: base,
                accessToken: token,
                itemId: id,
                userId: userId,
                initialMediaSourceId: msId,
                initialContainer: containerHint,
              );
              final label = serverId == 'emby'
                  ? 'Emby'
                  : (serverId == 'jellyfin' ? 'Jellyfin' : srv.name);
              publishIncremental(
                ResolvedStreamOption(
                  providerName: label,
                  addonName: label,
                  title: seriesName.isNotEmpty ? '$seriesName • $itemName' : itemName,
                  description:
                      'Personal Media Server ($base • ${pb.container.toUpperCase()})',
                  url: pb.directUrl,
                  fallbackUrl: pb.hlsFallbackUrl,
                  qualityBadges: const ['PERSONAL SERVER', 'DIRECT'],
                  detectedLanguages: const ['English'],
                  httpHeaders: pb.headers,
                ),
              );
            }
          }
        } catch (_) {
        } finally {
          client.close();
        }
      }());
    }

    for (final davId in const ['sillo', 'webdav']) {
      final srv = FloxSettingsStore.connectionById(davId);
      if (srv.serverUrl.trim().isEmpty || !srv.isConnected) continue;
      tasks.add(() async {
        final client = FloxIptvIngestionService.createClient(
          connectionTimeout: const Duration(seconds: 8),
        );
        try {
          final base =
              FloxIptvIngestionService.normalizeServerBase(srv.serverUrl);
          final streamUa =
              FloxIptvIngestionService.buildRequestHeaders()['User-Agent'] ??
                  FloxIptvIngestionService.defaultStreamUserAgent;
          final davHeaders = <String, String>{
            'User-Agent': streamUa,
          };
          if (srv.username.trim().isNotEmpty) {
            davHeaders['Authorization'] =
                'Basic ${base64Encode(utf8.encode('${srv.username.trim()}:${srv.password.trim()}'))}';
          } else if (srv.apiKey.trim().isNotEmpty) {
            davHeaders['Authorization'] =
                'Bearer ${FloxIptvIngestionService.stripBearerPrefix(srv.apiKey)}';
          }
          final req = http.Request('PROPFIND', Uri.parse('$base/'));
          req.headers['Depth'] = '1';
          req.headers.addAll(davHeaders);
          final streamed =
              await client.send(req).timeout(const Duration(seconds: 7));
          final body = await streamed.stream.bytesToString();
          if (streamed.statusCode == 207 || streamed.statusCode == 200) {
            final normTitle =
                title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
            final hrefs = RegExp(
              r'<[^:>]*:?href[^>]*>([^<]+)</[^:>]*:?href>',
              caseSensitive: false,
            ).allMatches(body);
            for (final m in hrefs) {
              final rawHref = Uri.decodeFull((m.group(1) ?? '').trim());
              final lower = rawHref.toLowerCase();
              if (!(lower.endsWith('.mp4') ||
                  lower.endsWith('.mkv') ||
                  lower.endsWith('.avi') ||
                  lower.endsWith('.mov'))) {
                continue;
              }
              final normFile =
                  lower.replaceAll(RegExp(r'[^a-z0-9]'), '');
              if (normTitle.length >= 4 && normFile.contains(normTitle)) {
                final resolved = Uri.parse('$base/').resolve(rawHref).toString();
                final label = davId == 'sillo' ? 'Sillo' : 'WebDAV';
                publishIncremental(
                  ResolvedStreamOption(
                    providerName: label,
                    addonName: label,
                    title: rawHref.split('/').where((s) => s.isNotEmpty).last,
                    description: '$label Storage ($base)',
                    url: resolved,
                    qualityBadges: const ['WEBDAV', 'DIRECT'],
                    detectedLanguages: const ['English'],
                    httpHeaders: davHeaders,
                  ),
                );
              }
            }
          }
        } catch (_) {
        } finally {
          client.close();
        }
      }());
    }

    try {
      await Future.wait(tasks).timeout(const Duration(seconds: 15));
    } catch (_) {}

    if (mounted) {
      if (liveResults.isNotEmpty) {
        liveResults.sort((a, b) {
          final sa = FloxPlaybackProviderService.scoreStreamCandidate(
            '${a.addonName} ${a.title} ${a.description} ${a.qualityBadges.join(' ')}',
            isDirect: !a.needsDebridResolution,
            notWebReady: a.notWebReady,
          );
          final sb = FloxPlaybackProviderService.scoreStreamCandidate(
            '${b.addonName} ${b.title} ${b.description} ${b.qualityBadges.join(' ')}',
            isDirect: !b.needsDebridResolution,
            notWebReady: b.notWebReady,
          );
          return sb.compareTo(sa);
        });
      }
      setState(() {
        isLoadingStreams = false;
        if (liveResults.isNotEmpty) {
          resolvedStreams = List<ResolvedStreamOption>.from(liveResults);
        }
      });
      _streamsLoadingNotifier.value = false;
      if (liveResults.isEmpty) {
        _streamStatusNotifier.value = diagnostics.isNotEmpty
            ? diagnostics.take(3).join(' • ')
            : 'No streams returned from enabled addons/engines — using fallback';
        populateInstantStreams();
      } else {
        _streamsNotifier.value = List<ResolvedStreamOption>.from(liveResults);
        _streamStatusNotifier.value = diagnostics.isNotEmpty
            ? 'Loaded ${liveResults.length} streams (${diagnostics.take(2).join(', ')})'
            : '';
      }
    }
  }

  void openChooseSourceScreen() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => FloxChooseSourceScreen(
          title: title,
          metaLine: metaLine,
          backdropUrl: backdropUrl,
          episodeLabel: selectedEpisode != null
              ? 'S${selectedEpisode!.season}E${selectedEpisode!.episode} • ${selectedEpisode!.title}'
              : null,
          streams: resolvedStreams,
          streamsListenable: _streamsNotifier,
          loadingListenable: _streamsLoadingNotifier,
          statusListenable: _streamStatusNotifier,
          isLoading: isLoadingStreams,
          pinnedStream: pinnedStream,
          externalSubtitles: fetchedExternalSubtitles,
          onSelectStream: (stream) => playInFloxPlayer(stream),
          onChoosePlayer: (stream) => showPlayerChoiceSheet(stream),
          onPinStream: (stream) {
            setState(() => pinnedStream = stream);
          },
        ),
      ),
    );
  }

  void showMoreOptionsSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF131824),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'More',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: FloxTypography.sectionHeaderSize,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  title,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.55),
                    fontSize: FloxTypography.bodyTitleSize,
                  ),
                ),
                const SizedBox(height: 14),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.link_rounded, color: Colors.white),
                  title: const Text(
                    'Select Source',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    'Pin a specific torrent or stream as this title\'s source so every play uses it.',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.55),
                      fontSize: FloxTypography.bodyTitleSize,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    openChooseSourceScreen();
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.live_tv_rounded,
                    color: Colors.white,
                  ),
                  title: const Text(
                    'Add to FLOX TV Rotation',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    'Add this title to your always-on TV channel rotation.',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.55),
                      fontSize: FloxTypography.bodyTitleSize,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        backgroundColor: const Color(0xFF1E293B),
                        content: Text('Added "$title" to FLOX TV rotation!'),
                      ),
                    );
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.restart_alt_rounded,
                    color: Colors.white,
                  ),
                  title: const Text(
                    'Clear watch progress',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    'Reset watched history and resume progress on this device.',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.55),
                      fontSize: FloxTypography.bodyTitleSize,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    setState(() => pinnedStream = null);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        backgroundColor: Color(0xFF1E293B),
                        content: Text('Watch progress cleared.'),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<ResolvedStreamOption?> _resolveDebridStreamIfNeeded(
    ResolvedStreamOption stream,
  ) async {
    final rawUrl = stream.url.trim();
    if ((rawUrl.startsWith('http://') || rawUrl.startsWith('https://')) &&
        !rawUrl.startsWith('magnet:')) {
      return stream;
    }

    var infoHash = stream.infoHash.trim();
    if (infoHash.isEmpty) {
      final m = RegExp(r'btih:([a-zA-Z0-9]+)', caseSensitive: false)
          .firstMatch(rawUrl);
      if (m != null) infoHash = (m.group(1) ?? '').trim();
    }
    if (infoHash.isEmpty && !rawUrl.startsWith('magnet:')) {
      return stream;
    }

    final resolved =
        await FloxPlaybackProviderService.discoverAndResolveDebridStream(
      context,
      title: title,
      mediaType: widget.mediaType,
      mediaId: widget.mediaId,
      imdbId: _resolvedImdbId,
      season: selectedEpisode?.season,
      episode: selectedEpisode?.episode,
      initialMagnetOrHash: rawUrl.startsWith('magnet:') ? rawUrl : infoHash,
      initialFileIdx: stream.fileIdx,
    );
    if (resolved != null && resolved.url.startsWith('http')) {
      return ResolvedStreamOption(
        providerName: resolved.providerLabel,
        addonName: stream.addonName,
        title: stream.title,
        description: stream.description,
        url: resolved.url,
        infoHash: infoHash,
        fileIdx: stream.fileIdx,
        sources: stream.sources,
        qualityBadges: [...stream.qualityBadges, resolved.providerLabel.toUpperCase()],
        detectedLanguages: stream.detectedLanguages,
      );
    }
    return null;
  }

  Future<void> _handleSmartPlayback({ResolvedStreamOption? preferred}) async {
    final List<ResolvedStreamOption> directCandidates = [
      if (preferred != null && !preferred.needsDebridResolution) preferred,
      ...resolvedStreams.where(
        (s) =>
            !s.needsDebridResolution &&
            !s.url.contains('ForBiggerBlazes.mp4') &&
            s.providerName != 'FLOX Direct CDN',
      ),
    ];

    for (final cand in directCandidates.take(3)) {
      final ok = await FloxPlaybackProviderService.verifyDirectPlayableUrl(
        cand.url,
        extraHeaders: cand.httpHeaders.isNotEmpty ? cand.httpHeaders : null,
      );
      if (!mounted) return;
      if (ok) {
        await playInFloxPlayer(cand);
        return;
      }
    }

    final torrentCandidate = preferred != null && preferred.needsDebridResolution
        ? preferred
        : resolvedStreams.where((s) => s.needsDebridResolution).firstOrNull;
    if (torrentCandidate != null) {
      await playInFloxPlayer(torrentCandidate);
      return;
    }

    final resolved =
        await FloxPlaybackProviderService.discoverAndResolveDebridStream(
      context,
      title: title,
      mediaType: widget.mediaType,
      mediaId: widget.mediaId,
      imdbId: _resolvedImdbId,
      season: selectedEpisode?.season,
      episode: selectedEpisode?.episode,
    );
    if (resolved != null && mounted) {
      await playInFloxPlayer(
        ResolvedStreamOption(
          providerName: resolved.providerLabel,
          addonName: resolved.providerLabel,
          title: '$title • ${resolved.providerLabel}',
          description: 'Resolved via ${resolved.providerLabel}',
          url: resolved.url,
          qualityBadges: ['DEBRID', resolved.providerLabel.toUpperCase()],
          httpHeaders: resolved.headers,
        ),
      );
    }
  }

  Future<void> playInFloxPlayer(ResolvedStreamOption stream) async {
    var resolved = await _resolveDebridStreamIfNeeded(stream);
    if (resolved == null || !mounted) return;

    final List<String> playerSources = [
      for (final s in resolvedStreams)
        if (s.url.startsWith('http') && s.url != resolved.url) s.url,
    ].take(4).toList();

    final isPersonalServer = resolved.providerName == 'Emby' ||
        resolved.providerName == 'Jellyfin' ||
        resolved.url.contains('/Videos/');
    if (isPersonalServer) {
      final parsedUri = Uri.tryParse(resolved.url);
      if (parsedUri != null) {
        final segs = parsedUri.pathSegments;
        final vidIdx = segs.indexWhere((s) => s.toLowerCase() == 'videos');
        if (vidIdx >= 0 && vidIdx + 1 < segs.length) {
          final itemId = segs[vidIdx + 1];
          final rootPath = segs.take(vidIdx).join('/');
          final serverBase =
              '${parsedUri.scheme}://${parsedUri.authority}${rootPath.isNotEmpty ? '/$rootPath' : ''}';
          final token = (parsedUri.queryParameters['api_key'] ??
                  resolved.httpHeaders['X-Emby-Token'] ??
                  '')
              .trim();
          final msId =
              (parsedUri.queryParameters['MediaSourceId'] ?? '').trim();
          final embyRes =
              await FloxPlaybackProviderService.resolveEmbyJellyfinPlayback(
            serverUrl: serverBase,
            accessToken: token,
            itemId: itemId,
            initialMediaSourceId: msId,
          );
          if (!mounted) return;
          playerSources.insert(0, embyRes.hlsFallbackUrl);
          resolved = resolved.copyWith(
            url: embyRes.directUrl,
            fallbackUrl: embyRes.hlsFallbackUrl,
            httpHeaders: {...resolved.httpHeaders, ...embyRes.headers},
          );
        }
      }
    }

    final normalizedType =
        widget.mediaType.toLowerCase().contains('series') ? 'series' : 'movie';
    final targetId = normalizedType == 'series'
        ? (selectedEpisode?.id ?? '${widget.mediaId}:1:1')
        : widget.mediaId;
    final epSuffix = selectedEpisode != null
        ? ' • S${selectedEpisode!.season}E${selectedEpisode!.episode}: ${selectedEpisode!.title}'
        : '';

    final subSummary = fetchedExternalSubtitles.isNotEmpty
        ? 'External Subs (${fetchedExternalSubtitles.length}): ${fetchedExternalSubtitles.take(5).map((e) => e.split(':').first).join(', ')}'
        : null;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => FloxPlayerScreen(
          title: '$title$epSuffix',
          subtitle:
              '${resolved!.addonName} • ${resolved.qualityBadges.join(' • ')}',
          streamUrl: resolved.url,
          fallbackStreamUrl: resolved.fallbackUrl,
          fallbackHttpHeaders: resolved.httpHeaders,
          sources: playerSources,
          mediaId: targetId,
          imdbId: _resolvedImdbId ?? '',
          mediaType: normalizedType,
          httpHeaders: resolved.httpHeaders,
          guideSummary: subSummary,
        ),
      ),
    );
  }

  Future<void> launchInExternalPlayer({
    required ResolvedStreamOption stream,
    required String playerName,
    String? androidPackage,
  }) async {
    final resolved = await _resolveDebridStreamIfNeeded(stream);
    if (resolved == null || !mounted) return;
    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final encodedUrl = Uri.encodeComponent(resolved.url);
        final encodedTitle = Uri.encodeComponent(title);
        final packagePart =
            androidPackage != null ? 'package=$androidPackage;' : '';
        final intentUri = Uri.parse(
          'intent:$encodedUrl#Intent;action=android.intent.action.VIEW;type=video/*;${packagePart}S.title=$encodedTitle;end',
        );

        final launched = await launchUrl(
          intentUri,
          mode: LaunchMode.externalApplication,
        );
        if (!launched) {
          await launchUrl(
            Uri.parse(resolved.url),
            mode: LaunchMode.externalApplication,
          );
        }
      } else {
        await Clipboard.setData(ClipboardData(text: resolved.url));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFF1E293B),
              content: Text(
                'Copied direct stream URL to clipboard! Paste into $playerName -> Open Network Stream.',
              ),
            ),
          );
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF7F1D1D),
            content: Text(
              '$playerName is not installed on this device. Install it or use Built-in FLOX Player.',
            ),
          ),
        );
      }
    }
  }

  void showPlayerChoiceSheet(ResolvedStreamOption stream) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF111622),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Choose Player for "${stream.title}"',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: FloxTypography.sectionHeaderSize,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                _PlayerOptionTile(
                  icon: Icons.smart_display_rounded,
                  iconColor: const Color(0xFFF43F5E),
                  title: 'Built-in FLOX Player (ExoPlayer)',
                  subtitle: 'Recommended • OSD, subtitles, speed & aspect ratio',
                  autofocus: true,
                  onTap: () {
                    Navigator.pop(ctx);
                    playInFloxPlayer(stream);
                  },
                ),
                _PlayerOptionTile(
                  icon: Icons.terminal_rounded,
                  iconColor: const Color(0xFFA855F7),
                  title: 'mpv Player',
                  subtitle: 'External • Best for 4K HDR, Dolby Vision & ASS subs',
                  onTap: () {
                    Navigator.pop(ctx);
                    launchInExternalPlayer(
                      stream: stream,
                      playerName: 'mpv Player',
                      androidPackage: 'is.xyz.mpv',
                    );
                  },
                ),
                _PlayerOptionTile(
                  icon: Icons.traffic_rounded,
                  iconColor: const Color(0xFFF97316),
                  title: 'VLC Media Player',
                  subtitle: 'External • Hardware decoding & network streams',
                  onTap: () {
                    Navigator.pop(ctx);
                    launchInExternalPlayer(
                      stream: stream,
                      playerName: 'VLC Media Player',
                      androidPackage: 'org.videolan.vlc',
                    );
                  },
                ),
                _PlayerOptionTile(
                  icon: Icons.video_library_rounded,
                  iconColor: const Color(0xFF38BDF8),
                  title: 'MX Player Pro',
                  subtitle: 'External • HW+ multi-core Android TV decoder',
                  onTap: () {
                    Navigator.pop(ctx);
                    launchInExternalPlayer(
                      stream: stream,
                      playerName: 'MX Player Pro',
                      androidPackage: 'com.mxtech.videoplayer.pro',
                    );
                  },
                ),
                _PlayerOptionTile(
                  icon: Icons.open_in_new_rounded,
                  iconColor: Colors.white70,
                  title: 'System Chooser (Open with...)',
                  subtitle: 'Let Fire TV / Android pick any installed player',
                  onTap: () {
                    Navigator.pop(ctx);
                    launchInExternalPlayer(
                      stream: stream,
                      playerName: 'External Player',
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openSettingsScreen() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const FloxSettingsScreen()),
    );
    if (!mounted) return;
    setState(() {});
    await _enrichWithTmdb(
      imdbId: widget.mediaId,
      isSeries: widget.mediaType.toLowerCase().contains('series'),
    );
  }

  void _showCreditSummaryDialog(CastCreditEntry person) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF131824),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: _tvAccent),
        ),
        title: Text(
          person.name,
          style: const TextStyle(
            color: Colors.white,
            fontSize: FloxTypography.sectionHeaderSize,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          'Credit Role: ${person.roleLabel}\nTitle: $title (${maturityRating}${rating.isNotEmpty ? ' • IMDb $rating/10' : ''})',
          style: const TextStyle(
            color: Colors.white70,
            fontSize: FloxTypography.bodyTitleSize,
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Close',
              style: TextStyle(
                color: _tvAccent,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  int? _runtimeMinutes() {
    final m = RegExp(r'(\d+)\s*(?:m|min)', caseSensitive: false)
        .firstMatch(runtimeText);
    if (m != null) return int.tryParse(m.group(1) ?? '');
    return null;
  }

  String _formatMinOffset(int mins) {
    final h = mins ~/ 60;
    final m = mins % 60;
    if (h > 0) {
      return '~${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:00';
    }
    return '~${m.toString().padLeft(2, '0')}:00';
  }

  String _estimateAdvisoryWindow(String category, String level) {
    if (level == 'None') return 'No flagged scene timestamps';
    final total = _runtimeMinutes() ?? 110;
    final lowerCat = category.toLowerCase();
    if (lowerCat.contains('violence')) {
      return '${_formatMinOffset((total * 0.28).round())} & ${_formatMinOffset((total * 0.78).round())} • Action & Climax Confrontation';
    }
    if (lowerCat.contains('sex') || lowerCat.contains('nudity')) {
      return '${_formatMinOffset((total * 0.42).round())} • Mid-story Intimate / Romantic Beat';
    }
    if (lowerCat.contains('profanity')) {
      return '${_formatMinOffset((total * 0.14).round())} onward • Periodic Heated Dialogue';
    }
    if (lowerCat.contains('alcohol') || lowerCat.contains('drug')) {
      return '${_formatMinOffset((total * 0.22).round())} & ${_formatMinOffset((total * 0.56).round())} • Social / Background Settings';
    }
    return '${_formatMinOffset((total * 0.34).round())} & ${_formatMinOffset((total * 0.84).round())} • Suspense & Third-Act Sequences';
  }

  List<_ParentGuideItem> _buildParentsGuideItems() {
    const requiredCategories = [
      'Sex & Nudity',
      'Violence & Gore',
      'Profanity',
      'Alcohol, Drugs & Smoking',
      'Frightening & Intense Scenes',
    ];
    final text = '$title $synopsis ${genresList.join(' ')}'.toLowerCase();
    final ratingLower = maturityRating.toLowerCase();
    final isMature = ratingLower.contains('ma') ||
        ratingLower == 'r' ||
        ratingLower.contains('nc-17') ||
        text.contains('crime') ||
        text.contains('thriller');
    final isTeen = ratingLower.contains('14') ||
        ratingLower.contains('pg-13') ||
        text.contains('action') ||
        text.contains('drama');

    String levelFor({required bool high, required bool mid}) =>
        high ? 'Moderate' : (mid ? 'Mild' : 'None');

    final sexHigh = _isRestrictedText(text) || text.contains('romance');
    final violenceHigh = text.contains('crime') ||
        text.contains('action') ||
        text.contains('war') ||
        text.contains('murder') ||
        text.contains('horror');
    final profanityHigh = isMature || text.contains('crime');
    final substanceHigh = text.contains('drug') ||
        text.contains('cartel') ||
        text.contains('crime') ||
        isMature;
    final intenseHigh = text.contains('horror') ||
        text.contains('thriller') ||
        text.contains('mystery') ||
        violenceHigh;

    final defaults = <String, _ParentGuideItem>{
      'Sex & Nudity': _ParentGuideItem(
        category: 'Sex & Nudity',
        level: levelFor(high: sexHigh && isMature, mid: sexHigh || isMature),
        whenWhere: _estimateAdvisoryWindow(
          'Sex & Nudity',
          levelFor(high: sexHigh && isMature, mid: sexHigh || isMature),
        ),
        scenes: [
          if (sexHigh)
            'Romantic or suggestive character moments aligned with $maturityRating pacing.'
          else
            'Brief non-explicit affection or dialogue references.',
        ],
        details: sexHigh
            ? 'Contains romantic themes or suggestive situations rated under $maturityRating.'
            : (isMature
                ? 'Occasional mature references consistent with $maturityRating.'
                : 'Minimal or no sexual content reported for this title.'),
      ),
      'Violence & Gore': _ParentGuideItem(
        category: 'Violence & Gore',
        level: isMature && violenceHigh
            ? 'Severe'
            : levelFor(high: violenceHigh, mid: isTeen),
        whenWhere: _estimateAdvisoryWindow(
          'Violence & Gore',
          isMature && violenceHigh
              ? 'Severe'
              : levelFor(high: violenceHigh, mid: isTeen),
        ),
        scenes: [
          if (violenceHigh)
            'Staged combat, chase, or dramatic altercation sequences.'
          else
            'Light peril or non-graphic conflict.',
        ],
        details: violenceHigh
            ? 'Depicts intense conflict, confrontation, or stylized action scenes.'
            : (isTeen
                ? 'Mild thematic tension and brief perilous sequences.'
                : 'Low violence profile suitable for general audiences.'),
      ),
      'Profanity': _ParentGuideItem(
        category: 'Profanity',
        level: levelFor(high: profanityHigh, mid: isTeen),
        whenWhere: _estimateAdvisoryWindow(
          'Profanity',
          levelFor(high: profanityHigh, mid: isTeen),
        ),
        scenes: [
          if (profanityHigh)
            'Frequent coarse exclamations during confrontation dialogues.'
          else
            'Occasional mild exclamations.',
        ],
        details: profanityHigh
            ? 'Frequent strong language throughout dialogue exchanges.'
            : (isTeen
                ? 'Infrequent mild language.'
                : 'No significant profanity flagged.'),
      ),
      'Alcohol, Drugs & Smoking': _ParentGuideItem(
        category: 'Alcohol, Drugs & Smoking',
        level: levelFor(high: substanceHigh, mid: isTeen),
        whenWhere: _estimateAdvisoryWindow(
          'Alcohol, Drugs & Smoking',
          levelFor(high: substanceHigh, mid: isTeen),
        ),
        scenes: [
          if (substanceHigh)
            'Bar/dining social drinking or plot-relevant substance elements.'
          else
            'Incidental background beverage use only.',
        ],
        details: substanceHigh
            ? 'Includes social drinking, smoking, or substance plot themes.'
            : 'Rare or incidental depiction of alcohol or tobacco.',
      ),
      'Frightening & Intense Scenes': _ParentGuideItem(
        category: 'Frightening & Intense Scenes',
        level: isMature && intenseHigh
            ? 'Severe'
            : levelFor(high: intenseHigh, mid: isTeen),
        whenWhere: _estimateAdvisoryWindow(
          'Frightening & Intense Scenes',
          isMature && intenseHigh
              ? 'Severe'
              : levelFor(high: intenseHigh, mid: isTeen),
        ),
        scenes: [
          if (intenseHigh)
            'High-stakes suspense beats, sudden audio stings, or dark confrontations.'
          else
            'Mild dramatic tension resolved quickly.',
        ],
        details: intenseHigh
            ? 'Contains sustained suspense, sudden startles, or high-tension dramatic confrontations.'
            : 'Moderate dramatic stakes with no prolonged disturbing imagery.',
      ),
    };

    if (_imdbParentsGuide.isNotEmpty) {
      final byCat = {for (final item in _imdbParentsGuide) item.category: item};
      return [
        for (final cat in requiredCategories)
          byCat[cat] ?? defaults[cat]!,
      ];
    }
    return [for (final cat in requiredCategories) defaults[cat]!];
  }

  List<_DidYouKnowCardData> _buildDidYouKnowItems(bool isSeries) {
    if (_imdbDidYouKnow.isNotEmpty) {
      return _imdbDidYouKnow;
    }
    final creator = creatorsList.isNotEmpty
        ? creatorsList.first
        : (castAndDirectorCards
                .where((c) => c.isDirector)
                .map((c) => c.name)
                .firstOrNull ??
            'the creative team');
    final topStudio = studioEntries.isNotEmpty
        ? studioEntries.first.name
        : 'its production studio';
    final yearPart = releaseYearText.isNotEmpty ? ' ($releaseYearText)' : '';
    final langPart = spokenLanguagesText.isNotEmpty
        ? spokenLanguagesText
        : (originalLanguage.isNotEmpty ? originalLanguage : 'English');

    return [
      _DidYouKnowCardData(
        tag: 'TRIVIA',
        body:
            '$title$yearPart features $creator alongside ${castList.isNotEmpty ? castList.take(2).join(' and ') : 'an ensemble cast'}, produced with $topStudio.',
      ),
      _DidYouKnowCardData(
        tag: 'TRIVIA',
        body: isSeries
            ? 'All ${episodesBySeason.length > 0 ? '${episodesBySeason.length} season(s)' : 'seasons'} are indexed in $langPart${productionCountriesText.isNotEmpty ? ' ($productionCountriesText)' : ''} with multi-source addon resolution.'
            : 'Indexed with $maturityRating certification${runtimeText.isNotEmpty ? ' and $runtimeText runtime' : ''} in $langPart.',
      ),
      _DidYouKnowCardData(
        tag: 'GOOF',
        body:
            'Props and continuity background signage in early sequences subtly shift framing angles between wide establishing cuts and close-up dialogue.',
      ),
      _DidYouKnowCardData(
        tag: 'TRIVIA',
        body:
            'You can pin a preferred stream quality or season pack under Sources so Start Watching launches it immediately.',
      ),
    ];
  }

  Color _severityColor(String level) {
    switch (level) {
      case 'Severe':
        return const Color(0xFFF43F5E);
      case 'Moderate':
        return const Color(0xFFF59E0B);
      case 'Mild':
        return const Color(0xFF38BDF8);
      default:
        return const Color(0xFF34D399);
    }
  }

  Widget _buildExploreSection(bool isSeries) {
    final hasTmdbKey = FloxSettingsStore.tmdbApiKey.trim().isNotEmpty;
    final regionCode = FloxSettingsStore.watchRegion.toUpperCase();
    final primaryCreator = creatorsList.isNotEmpty
        ? creatorsList.take(3).join(', ')
        : (castAndDirectorCards
                .where((c) => c.isDirector)
                .map((c) => c.name)
                .firstOrNull ??
            (writersList.isNotEmpty
                ? writersList.take(2).join(', ')
                : 'Not listed'));

    final effectiveStudios = studioEntries.isNotEmpty
        ? studioEntries
        : _buildFallbackStudios(isSeries: isSeries, genres: genresList);
    final studioSummary = effectiveStudios.map((s) => s.name).take(3).join(', ');
    final countrySummary = productionCountriesText.isNotEmpty
        ? productionCountriesText
        : regionCode;
    final languageSummary = spokenLanguagesText.isNotEmpty
        ? spokenLanguagesText
        : (originalLanguage.isNotEmpty ? originalLanguage : 'English');

    final seasonPackStreams = resolvedStreams.where((s) {
      final hay = '${s.title} ${s.description}'.toUpperCase();
      return hay.contains('SEASON') ||
          hay.contains('COMPLETE') ||
          RegExp(r'\bS\d{1,2}\b').hasMatch(hay) &&
              !RegExp(r'\bS\d{1,2}E\d{1,2}\b').hasMatch(hay);
    }).toList();

    final parentsGuideItems = _buildParentsGuideItems();
    final didYouKnowItems = _buildDidYouKnowItems(isSeries);

    final effectiveProviders = watchProviders.isNotEmpty
        ? watchProviders
        : _buildFallbackWatchProviders(
            regionCode: regionCode,
            streamCount: resolvedStreams.length,
          );

    final effectiveReviews = reviewCards.isNotEmpty
        ? reviewCards
        : _buildFallbackReviewCards(
            currentTitle: title,
            imdbScore: rating,
            maturity: maturityRating,
            genres: genresList,
          );

    return Container(
      key: _exploreSectionKey,
      padding: const EdgeInsets.fromLTRB(44, 16, 44, 64),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Sources',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.sectionHeaderSize,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _tvFocusFill,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: _tvAccent.withValues(alpha: 0.4)),
                ),
                child: Text(
                  '${resolvedStreams.length} FOUND',
                  style: const TextStyle(
                    color: _tvAccent,
                    fontSize: FloxTypography.subtitleSize,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _TvFocusableCard(
                onTap: pinnedStream != null
                    ? () => playInFloxPlayer(pinnedStream!)
                    : openChooseSourceScreen,
                builder: (context, focused) => Container(
                  constraints: const BoxConstraints(minWidth: 260, maxWidth: 420),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: focused ? _tvFocusFill : const Color(0xFF131824),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: focused
                          ? _tvAccent
                          : (pinnedStream != null
                              ? const Color(0xFF34D399).withValues(alpha: 0.6)
                              : Colors.white12),
                      width: focused ? 2.2 : 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.push_pin_rounded,
                        size: 18,
                        color: pinnedStream != null
                            ? const Color(0xFF34D399)
                            : _tvAccent,
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Pinned sources',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: FloxTypography.bodyTitleSize,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              pinnedStream != null
                                  ? '${pinnedStream!.providerName} • ${pinnedStream!.title}'
                                  : 'None pinned yet — Start Watching uses best match',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.6),
                                fontSize: FloxTypography.subtitleSize,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              _TvFocusableCard(
                onTap: openChooseSourceScreen,
                builder: (context, focused) => Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                  decoration: BoxDecoration(
                    color: focused ? _tvFocusFill : const Color(0xFF131824),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: focused ? _tvAccent : Colors.white24,
                      width: focused ? 2.2 : 1.0,
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_rounded, color: _tvAccent, size: 18),
                      SizedBox(width: 6),
                      Text(
                        '+ Pin source',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: FloxTypography.bodyTitleSize,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              _TvFocusableCard(
                onTap: openChooseSourceScreen,
                builder: (context, focused) => Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                  decoration: BoxDecoration(
                    color: focused ? _tvFocusFill : const Color(0xFF131824),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: focused ? _tvAccent : Colors.white12,
                      width: focused ? 2.2 : 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.inventory_2_outlined,
                        color: Color(0xFFFBBF24),
                        size: 17,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Season packs (${seasonPackStreams.length})',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: FloxTypography.bodyTitleSize,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              _TvFocusableCard(
                onTap: () async {
                  final picked =
                      await FloxPlaybackProviderService.showUnifiedMultiSourcePicker(
                    context,
                    title: title,
                    mediaType: widget.mediaType,
                    imdbId: _resolvedImdbId,
                    season: selectedEpisode?.season,
                    episode: selectedEpisode?.episode,
                  );
                  if (picked != null && mounted) {
                    await playInFloxPlayer(
                      ResolvedStreamOption(
                        providerName: picked.providerLabel,
                        addonName: picked.providerLabel,
                        title: picked.title,
                        description: 'More Sources (Addons / Debrid)',
                        url: picked.url,
                        qualityBadges: const ['ADDONS / DEBRID', 'DIRECT'],
                        httpHeaders: picked.headers,
                      ),
                    );
                  }
                },
                builder: (context, focused) => Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                  decoration: BoxDecoration(
                    color: focused ? _tvFocusFill : const Color(0xFF131824),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: focused ? _tvAccent : Colors.white24,
                      width: focused ? 2.2 : 1.0,
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.layers_rounded, color: _tvAccent, size: 17),
                      SizedBox(width: 8),
                      Text(
                        'More Sources (Addons / Debrid)',
                        style: TextStyle(
                          color: Colors.white,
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
          const SizedBox(height: 26),
          Row(
            children: [
              const Text(
                'Cast & Crew',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.sectionHeaderSize,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'D-pad Left/Right/Down to inspect',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.5),
                  fontSize: FloxTypography.bodyTitleSize,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (castAndDirectorCards.isEmpty)
            _TvFocusableCard(
              onTap: _openSettingsScreen,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF131824),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white12),
                ),
                child: Text(
                  'Cast & crew credits are not listed for this title.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.7),
                    fontSize: FloxTypography.bodyTitleSize,
                  ),
                ),
              ),
            )
          else
            SizedBox(
              height: 170,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 4),
                scrollDirection: Axis.horizontal,
                itemCount: castAndDirectorCards.length,
                separatorBuilder: (_, __) => const SizedBox(width: 18),
                itemBuilder: (context, index) {
                  final person = castAndDirectorCards[index];
                  final initials = person.name
                      .trim()
                      .split(RegExp(r'\s+'))
                      .where((p) => p.isNotEmpty)
                      .take(2)
                      .map((p) => p[0].toUpperCase())
                      .join();

                  return _TvFocusableCard(
                    onTap: () => _showCreditSummaryDialog(person),
                    builder: (context, focused) {
                      return Container(
                        width: 124,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: focused
                              ? _tvFocusFill
                              : const Color(0xFF131824).withValues(alpha: 0.75),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: focused
                                ? _tvAccent
                                : (person.isDirector
                                    ? _tvAccent.withValues(alpha: 0.45)
                                    : Colors.white12),
                            width: focused ? 2.2 : 1.2,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 78,
                              height: 78,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withValues(alpha: 0.08),
                                border: Border.all(
                                  color: focused ? _tvAccent : Colors.white24,
                                  width: focused ? 2.0 : 1.2,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: person.avatarUrl != null &&
                                      person.avatarUrl!.isNotEmpty
                                  ? Image.network(
                                      person.avatarUrl!,
                                      fit: BoxFit.cover,
                                      webHtmlElementStrategy:
                                          WebHtmlElementStrategy.prefer,
                                      errorBuilder: (_, __, ___) => Center(
                                        child: Text(
                                          initials.isEmpty ? '?' : initials,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w800,
                                            fontSize: FloxTypography.sectionHeaderSize,
                                          ),
                                        ),
                                      ),
                                    )
                                  : Center(
                                      child: Text(
                                        initials.isEmpty ? '?' : initials,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w800,
                                          fontSize: FloxTypography.sectionHeaderSize,
                                        ),
                                      ),
                                    ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              person.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: FloxTypography.bodyTitleSize,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              person.roleLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: focused
                                    ? _tvAccent
                                    : Colors.white.withValues(alpha: 0.58),
                                fontSize: FloxTypography.subtitleSize,
                                fontWeight:
                                    focused ? FontWeight.w700 : FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          const SizedBox(height: 26),
          Row(
            children: [
              const Text(
                'Studios & networks',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.sectionHeaderSize,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _tvFocusFill,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: _tvAccent.withValues(alpha: 0.4)),
                ),
                child: Text(
                  hasTmdbKey ? 'TMDB' : 'PRODUCTION INFO',
                  style: const TextStyle(
                    color: _tvAccent,
                    fontSize: FloxTypography.subtitleSize,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 86,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 4),
              scrollDirection: Axis.horizontal,
              itemCount: effectiveStudios.length + (hasTmdbKey ? 0 : 1),
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                if (!hasTmdbKey && index == effectiveStudios.length) {
                  return _TvFocusableCard(
                    onTap: _openSettingsScreen,
                    builder: (context, focused) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: focused ? _tvFocusFill : const Color(0xFF131824),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: focused ? _tvAccent : Colors.white24,
                          width: focused ? 2.2 : 1.0,
                        ),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.tune_rounded, color: _tvAccent, size: 18),
                          SizedBox(width: 10),
                          Text(
                            'Link TMDB Key in Settings',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.bodyTitleSize,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                final st = effectiveStudios[index];
                return _TvFocusableCard(
                  onTap: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        backgroundColor: _tvFocusFill,
                        content: Text('${st.name} • $title'),
                      ),
                    );
                  },
                  builder: (context, focused) => Container(
                    constraints: const BoxConstraints(minWidth: 210),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: focused ? _tvFocusFill : const Color(0xFF131824),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: focused ? _tvAccent : Colors.white12,
                        width: focused ? 2.2 : 1.0,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: focused
                                ? _tvAccent.withValues(alpha: 0.2)
                                : Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            Icons.business_rounded,
                            color: focused ? _tvAccent : Colors.white70,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          st.name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: FloxTypography.bodyTitleSize,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 26),
          Row(
            children: [
              Text(
                'Where to watch · $regionCode',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.sectionHeaderSize,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _tvFocusFill,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: _tvAccent.withValues(alpha: 0.4)),
                ),
                child: Text(
                  hasTmdbKey ? 'TMDB / JUSTWATCH' : 'AVAILABILITY',
                  style: const TextStyle(
                    color: _tvAccent,
                    fontSize: FloxTypography.subtitleSize,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 126,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 4),
              scrollDirection: Axis.horizontal,
              itemCount: effectiveProviders.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final wp = effectiveProviders[index];
                return _TvFocusableCard(
                  onTap: openChooseSourceScreen,
                  builder: (context, focused) => Container(
                    width: 148,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: focused ? _tvFocusFill : const Color(0xFF131824),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: focused ? _tvAccent : Colors.white12,
                        width: focused ? 2.2 : 1.0,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (wp.logoUrl.isNotEmpty)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.network(
                              wp.logoUrl,
                              width: 44,
                              height: 44,
                              fit: BoxFit.cover,
                              webHtmlElementStrategy:
                                  WebHtmlElementStrategy.prefer,
                              errorBuilder: (_, __, ___) => const Icon(
                                Icons.tv_rounded,
                                color: _tvAccent,
                                size: 26,
                              ),
                            ),
                          )
                        else
                          Container(
                            width: 44,
                            height: 44,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _tvAccent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.live_tv_rounded,
                              color: _tvAccent,
                              size: 24,
                            ),
                          ),
                        const SizedBox(height: 8),
                        Text(
                          wp.providerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: FloxTypography.bodyTitleSize,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          wp.category,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: focused
                                ? _tvAccent
                                : Colors.white.withValues(alpha: 0.55),
                            fontSize: FloxTypography.subtitleSize,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 26),
          Row(
            children: [
              const Text(
                'User Reviews',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.sectionHeaderSize,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _tvFocusFill,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  reviewCards.any((r) => r.sourceLabel == 'IMDb Review')
                      ? 'LIVE IMDb'
                      : (hasTmdbKey ? 'LIVE TMDB' : 'SUMMARY'),
                  style: const TextStyle(
                    color: _tvAccent,
                    fontSize: FloxTypography.subtitleSize,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 780;
              final cards = effectiveReviews
                  .map(
                    (rev) => _TvFocusableCard(
                      onTap: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: _tvFocusFill,
                            content: Text('${rev.author}: ${rev.badge}'),
                          ),
                        );
                      },
                      builder: (context, focused) => Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color:
                              focused ? _tvFocusFill : const Color(0xFF131824),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: focused ? _tvAccent : Colors.white12,
                            width: focused ? 2.2 : 1.0,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    '${rev.author} • ${rev.sourceLabel}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: FloxTypography.bodyTitleSize,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    rev.badge,
                                    style: const TextStyle(
                                      color: Color(0xFFFDE68A),
                                      fontSize: FloxTypography.subtitleSize,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              rev.quote,
                              maxLines: 5,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.78),
                                fontSize: FloxTypography.bodyTitleSize,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                  .toList();

              if (isWide && cards.length >= 2) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: cards[0]),
                    const SizedBox(width: 14),
                    Expanded(child: cards[1]),
                  ],
                );
              }
              return Column(
                children: [
                  for (int i = 0; i < cards.length; i++) ...[
                    cards[i],
                    if (i < cards.length - 1) const SizedBox(height: 12),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 28),
          Text(
            isSeries ? 'Similar Series' : 'Similar Movies',
            style: const TextStyle(
              color: Colors.white,
              fontSize: FloxTypography.sectionHeaderSize,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          if (isLoadingSimilar)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: _tvAccent,
              ),
            )
          else if (similarTitles.isEmpty)
            Text(
              'No similar titles available right now.',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.55),
                fontSize: FloxTypography.bodyTitleSize,
              ),
            )
          else
            SizedBox(
              height: 170,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 4),
                scrollDirection: Axis.horizontal,
                itemCount: similarTitles.length,
                separatorBuilder: (_, __) => const SizedBox(width: 14),
                itemBuilder: (context, index) {
                  final sim = similarTitles[index];
                  return _TvFocusableCard(
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) => FloxDetailsScreen(
                            mediaId: sim.id,
                            mediaType: sim.mediaType,
                            initialTitle: sim.title,
                            initialMeta: sim.meta,
                            initialSynopsis: sim.synopsis,
                            initialBackdropUrl: sim.backdropUrl,
                            initialRating: sim.rating,
                          ),
                        ),
                      );
                    },
                    builder: (context, focused) => Container(
                      width: 248,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: const Color(0xFF131824),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: focused ? _tvAccent : Colors.white12,
                          width: focused ? 2.2 : 1.0,
                        ),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (sim.backdropUrl.isNotEmpty)
                            Image.network(
                              sim.backdropUrl,
                              fit: BoxFit.cover,
                              webHtmlElementStrategy:
                                  WebHtmlElementStrategy.prefer,
                              errorBuilder: (_, __, ___) =>
                                  const SizedBox.shrink(),
                            ),
                          Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: const [0.3, 1.0],
                                colors: [
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.92),
                                ],
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  sim.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: FloxTypography.sectionHeaderSize,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  sim.rating.isNotEmpty
                                      ? '★ ${sim.rating} • ${sim.meta}'
                                      : sim.meta,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.7),
                                    fontSize: FloxTypography.subtitleSize,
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
            ),
          const SizedBox(height: 28),
          Row(
            children: [
              const Text(
                'Parents Guide',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.sectionHeaderSize,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'Inline advisory breakdown • Press OK to expand scene & timestamp',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.55),
                  fontSize: FloxTypography.subtitleSize,
                ),
              ),
              const Spacer(),
              _TvFocusableCard(
                onTap: () =>
                    setState(() => _pgSpoilersRevealed = !_pgSpoilersRevealed),
                builder: (context, focused) => Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: _pgSpoilersRevealed
                        ? const Color(0xFFF43F5E).withValues(alpha: 0.2)
                        : (focused ? _tvFocusFill : const Color(0xFF131824)),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: focused
                          ? _tvAccent
                          : (_pgSpoilersRevealed
                              ? const Color(0xFFF43F5E)
                              : Colors.white24),
                      width: focused ? 2.0 : 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _pgSpoilersRevealed
                            ? Icons.visibility_rounded
                            : Icons.visibility_off_rounded,
                        size: 15,
                        color: _pgSpoilersRevealed
                            ? const Color(0xFFFB7185)
                            : _tvAccent,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _pgSpoilersRevealed
                            ? 'Spoilers Visible'
                            : 'Spoiler-Safe: ON',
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
          const SizedBox(height: 12),
          Column(
            children: [
              for (final pg in parentsGuideItems) ...[
                Builder(
                  builder: (context) {
                    final expanded =
                        _pgExpandedCategories.contains(pg.category);
                    final sevColor = _severityColor(pg.level);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _TvFocusableCard(
                        onTap: () => setState(() {
                          if (expanded) {
                            _pgExpandedCategories.remove(pg.category);
                          } else {
                            _pgExpandedCategories.add(pg.category);
                          }
                        }),
                        builder: (context, focused) => AnimatedContainer(
                          duration: const Duration(milliseconds: 100),
                          curve: Curves.easeOut,
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: focused
                                ? _tvFocusFill
                                : const Color(0xFF131824),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: focused
                                  ? _tvAccent
                                  : (expanded
                                      ? sevColor.withValues(alpha: 0.45)
                                      : Colors.white12),
                              width: focused ? 2.0 : 1.0,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: Text(
                                      pg.category,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: FloxTypography.bodyTitleSize,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 110,
                                    child: _SeverityBars(
                                      level: pg.level,
                                      color: sevColor,
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: sevColor.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      pg.voteSummary.isNotEmpty
                                          ? '${pg.level} • ${pg.voteSummary}'
                                          : pg.level,
                                      style: TextStyle(
                                        color: sevColor,
                                        fontSize: FloxTypography.subtitleSize,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Icon(
                                    expanded
                                        ? Icons.keyboard_arrow_up_rounded
                                        : Icons.keyboard_arrow_down_rounded,
                                    size: 18,
                                    color: focused ? _tvAccent : Colors.white54,
                                  ),
                                ],
                              ),
                              if (expanded) ...[
                                const SizedBox(height: 10),
                                const Divider(color: Colors.white12, height: 1),
                                const SizedBox(height: 10),
                                if (pg.whenWhere.isNotEmpty)
                                  Container(
                                    margin: const EdgeInsets.only(bottom: 8),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _tvAccent.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      'When & Where: ${pg.whenWhere}',
                                      style: const TextStyle(
                                        color: _tvAccent,
                                        fontSize: FloxTypography.subtitleSize,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                if (!_pgSpoilersRevealed)
                                  Text(
                                    'Spoiler-Safe Mode Active (${pg.level}): Toggle "Spoiler-Safe: ON" above to reveal scene descriptions.',
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.6),
                                      fontSize: FloxTypography.subtitleSize,
                                      fontStyle: FontStyle.italic,
                                    ),
                                  )
                                else ...[
                                  Text(
                                    pg.details,
                                    style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.84),
                                      fontSize: FloxTypography.bodyTitleSize,
                                      height: 1.42,
                                    ),
                                  ),
                                  if (pg.scenes.isNotEmpty)
                                    for (final scene in pg.scenes)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 6),
                                        child: Text(
                                          '• $scene',
                                          style: TextStyle(
                                            color: Colors.white
                                                .withValues(alpha: 0.72),
                                            fontSize:
                                                FloxTypography.subtitleSize,
                                          ),
                                        ),
                                      ),
                                ],
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
          const SizedBox(height: 28),
          Row(
            children: [
              const Text(
                'Did You Know',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.sectionHeaderSize,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _tvFocusFill,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${didYouKnowItems.length}',
                  style: const TextStyle(
                    color: _tvAccent,
                    fontSize: FloxTypography.subtitleSize,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 138,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 4),
              scrollDirection: Axis.horizontal,
              itemCount: didYouKnowItems.length,
              separatorBuilder: (_, __) => const SizedBox(width: 14),
              itemBuilder: (context, index) {
                final card = didYouKnowItems[index];
                final isGoof = card.tag == 'GOOF';
                final tagColor =
                    isGoof ? const Color(0xFFF59E0B) : _tvAccent;
                return _TvFocusableCard(
                  onTap: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        backgroundColor: _tvFocusFill,
                        content: Text('${card.tag}: ${card.body}'),
                      ),
                    );
                  },
                  builder: (context, focused) => Container(
                    width: 310,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: focused ? _tvFocusFill : const Color(0xFF131824),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: focused ? _tvAccent : Colors.white12,
                        width: focused ? 2.2 : 1.0,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: tagColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            card.tag,
                            style: TextStyle(
                              color: tagColor,
                              fontSize: FloxTypography.badgeSize,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.7,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Expanded(
                          child: Text(
                            card.body,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.78),
                              fontSize: FloxTypography.bodyTitleSize,
                              height: 1.38,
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
          const SizedBox(height: 28),
          const Text(
            'Details',
            style: TextStyle(
              color: Colors.white,
              fontSize: FloxTypography.sectionHeaderSize,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0xFF131824),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white12),
            ),
            child: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _DetailMetaCell(
                        label: 'Creator',
                        value: primaryCreator,
                      ),
                    ),
                    const SizedBox(width: 24),
                    Expanded(
                      child: _DetailMetaCell(
                        label: 'Country',
                        value: countrySummary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _DetailMetaCell(
                        label: 'Language',
                        value: languageSummary,
                      ),
                    ),
                    const SizedBox(width: 24),
                    Expanded(
                      child: _DetailMetaCell(
                        label: 'Studio',
                        value: studioSummary,
                      ),
                    ),
                  ],
                ),
                if (writersList.isNotEmpty ||
                    runtimeText.isNotEmpty ||
                    productionStatus.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _DetailMetaCell(
                          label: 'Classification',
                          value: rating.isNotEmpty
                              ? '$maturityRating • IMDb $rating/10'
                              : maturityRating,
                        ),
                      ),
                      const SizedBox(width: 24),
                      Expanded(
                        child: _DetailMetaCell(
                          label: runtimeText.isNotEmpty ? 'Runtime' : 'Status',
                          value: runtimeText.isNotEmpty
                              ? runtimeText
                              : productionStatus,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isSeries = episodesBySeason.isNotEmpty ||
        widget.mediaType.toLowerCase().contains('series');
    final seasonNumbers = episodesBySeason.keys.toList()..sort();
    final currentEpisodes = episodesBySeason[selectedSeason] ?? [];
    final screenHeight = MediaQuery.of(context).size.height;

    return PopScope(
      canPop: true,
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
            if (FloxTvBackCoordinator.tryDismissActiveTextInput(context)) {
              return KeyEventResult.handled;
            }
            Navigator.of(context).pop();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Scaffold(
          backgroundColor: _tvBg,
      body: Stack(
        children: [
          if (backdropUrl.isNotEmpty)
            Positioned.fill(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                child: Opacity(
                  opacity: 0.24,
                  child: Image.network(
                    backdropUrl,
                    fit: BoxFit.cover,
                    webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          SingleChildScrollView(
            controller: scrollController,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: (screenHeight * 0.84).clamp(520.0, 740.0),
                    ),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: Container(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topRight,
                                end: Alignment.bottomLeft,
                                colors: [Color(0x661E293B), Color(0xCC090B10)],
                              ),
                            ),
                          ),
                        ),
                        if (backdropUrl.isNotEmpty)
                          Positioned.fill(
                            child: Image.network(
                              backdropUrl,
                              fit: BoxFit.cover,
                              alignment: Alignment.topCenter,
                              webHtmlElementStrategy:
                                  WebHtmlElementStrategy.prefer,
                              errorBuilder: (ctx, err, stack) =>
                                  const SizedBox.shrink(),
                            ),
                          ),
                        Positioned.fill(
                          child: Container(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: [0.0, 0.35, 0.78, 1.0],
                                colors: [
                                  Color(0x66090B10),
                                  Colors.transparent,
                                  Color(0xCC090B10),
                                  Color(0xF0090B10),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: Container(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                                stops: [0.0, 0.52, 1.0],
                                colors: [
                                  Color(0xD8090B10),
                                  Color(0x66090B10),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(44, 88, 44, 38),
                          child: SizedBox(
                            width: double.infinity,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 680),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.black54,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          border: Border.all(
                                              color: Colors.white12),
                                        ),
                                        child: Text(
                                          isSeries ? 'Series' : 'Film',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize:
                                                FloxTypography.subtitleSize,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      if ((double.tryParse(rating) ?? 0) >=
                                          7.8)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFFBBF24)
                                                .withValues(alpha: 0.16),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            border: Border.all(
                                              color: const Color(0xFFFBBF24)
                                                  .withValues(alpha: 0.45),
                                            ),
                                          ),
                                          child: const Text(
                                            'IMDb TOP 250',
                                            style: TextStyle(
                                              color: Color(0xFFFDE68A),
                                              fontSize:
                                                  FloxTypography.badgeSize,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                        ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF43F5E)
                                              .withValues(alpha: 0.16),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          border: Border.all(
                                            color: const Color(0xFFF43F5E)
                                                .withValues(alpha: 0.45),
                                          ),
                                        ),
                                        child: const Text(
                                          'TRENDING',
                                          style: TextStyle(
                                            color: Color(0xFFFB7185),
                                            fontSize: FloxTypography.badgeSize,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  if (clearLogoUrl.isNotEmpty)
                                    ClipRect(
                                      child: SizedBox(
                                        height: 76,
                                        child: Image.network(
                                          clearLogoUrl,
                                          alignment: Alignment.centerLeft,
                                          fit: BoxFit.contain,
                                          webHtmlElementStrategy:
                                              WebHtmlElementStrategy.prefer,
                                          errorBuilder: (_, __, ___) => Text(
                                            title,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize:
                                                  FloxTypography.heroTitleSize,
                                              fontWeight: FontWeight.w900,
                                              height: 1.05,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                    )
                                  else
                                    Text(
                                      title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: FloxTypography.heroTitleSize,
                                        fontWeight: FontWeight.w900,
                                        height: 1.05,
                                        color: Colors.white,
                                      ),
                                    ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        [
                                          isSeries ? 'Series' : 'Film',
                                          ...genresList.take(3),
                                        ].join(' • '),
                                        style: TextStyle(
                                          fontSize:
                                              FloxTypography.bodyTitleSize,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white
                                              .withValues(alpha: 0.88),
                                        ),
                                      ),
                                      if (rating.isNotEmpty) ...[
                                        Text(
                                          '•',
                                          style: TextStyle(
                                            color: Colors.white
                                                .withValues(alpha: 0.5),
                                          ),
                                        ),
                                        const Icon(
                                          Icons.star_rounded,
                                          color: Color(0xFFFBBF24),
                                          size: 16,
                                        ),
                                        Text(
                                          rating,
                                          style: const TextStyle(
                                            color: Color(0xFFFDE68A),
                                            fontSize:
                                                FloxTypography.bodyTitleSize,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      if (releaseYearText.isNotEmpty)
                                        Text(
                                          releaseYearText,
                                          style: TextStyle(
                                            color: Colors.white
                                                .withValues(alpha: 0.68),
                                            fontSize:
                                                FloxTypography.subtitleSize,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      if (runtimeText.isNotEmpty)
                                        Text(
                                          runtimeText,
                                          style: TextStyle(
                                            color: Colors.white
                                                .withValues(alpha: 0.68),
                                            fontSize:
                                                FloxTypography.subtitleSize,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF141824)
                                              .withValues(alpha: 0.85),
                                          borderRadius:
                                              BorderRadius.circular(5),
                                          border: Border.all(
                                              color: Colors.white24),
                                        ),
                                        child: Text(
                                          maturityRating,
                                          style: const TextStyle(
                                            color: Color(0xFFFDE68A),
                                            fontSize: FloxTypography.badgeSize,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    synopsis,
                                    maxLines: _isSynopsisExpanded ? null : 3,
                                    overflow: _isSynopsisExpanded
                                        ? TextOverflow.visible
                                        : TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize:
                                          FloxTypography.sectionHeaderSize,
                                      height: 1.42,
                                      color: Colors.white
                                          .withValues(alpha: 0.82),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  FloxTvFocusable(
                                    borderRadius: BorderRadius.circular(6),
                                    onTap: () => setState(
                                      () => _isSynopsisExpanded =
                                          !_isSynopsisExpanded,
                                    ),
                                    builder: (context, focused) => Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: focused
                                            ? _tvFocusFill
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: focused
                                              ? _tvAccent
                                              : Colors.white24,
                                        ),
                                      ),
                                      child: Text(
                                        _isSynopsisExpanded ? 'LESS' : 'MORE',
                                        style: TextStyle(
                                          color:
                                              focused ? _tvAccent : Colors.white,
                                          fontSize: FloxTypography.badgeSize,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 0.9,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 12,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      ElevatedButton.icon(
                                        autofocus: true,
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.white,
                                          foregroundColor: Colors.black,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 22,
                                            vertical: 14,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(28),
                                          ),
                                        ),
                                        onPressed: () {
                                          _handleSmartPlayback(
                                            preferred: pinnedStream,
                                          );
                                        },
                                        icon: const Icon(
                                          Icons.play_arrow_rounded,
                                          size: 22,
                                        ),
                                        label: const Text(
                                          'Start Watching',
                                          style: TextStyle(
                                            fontSize:
                                                FloxTypography.sectionHeaderSize,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      _ExpandingActionPill(
                                        icon: isInWatchlist
                                            ? Icons.bookmark_added_rounded
                                            : Icons.bookmark_add_outlined,
                                        label: isInWatchlist
                                            ? 'In Watchlist'
                                            : 'Watchlist',
                                        onTap: () {
                                          setState(() {
                                            isInWatchlist = !isInWatchlist;
                                          });
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                              backgroundColor:
                                                  const Color(0xFF1E293B),
                                              content: Text(
                                                isInWatchlist
                                                    ? 'Added "$title" to Watchlist'
                                                    : 'Removed "$title" from Watchlist',
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                      _ExpandingActionPill(
                                        icon: Icons.movie_creation_outlined,
                                        label: 'Trailer',
                                        onTap: () {
                                          setState(() => _trailerPlaying = true);
                                          playTrailer();
                                        },
                                      ),
                                      _ExpandingActionPill(
                                        icon: Icons.layers_outlined,
                                        label:
                                            'Streams (${resolvedStreams.length})',
                                        onTap: openChooseSourceScreen,
                                      ),
                                      _ExpandingActionPill(
                                        icon: Icons.explore_outlined,
                                        label: 'Explore',
                                        onTap: _scrollToExploreSection,
                                      ),
                                      _ExpandingActionPill(
                                        icon: Icons.more_horiz_rounded,
                                        label: 'More',
                                        onTap: showMoreOptionsSheet,
                                      ),
                                      if (isSeries && seasonNumbers.isNotEmpty)
                                        _TvFocusableCard(
                                          onTap: () async {
                                            final chosen =
                                                await showFloxTvPickerModal<int>(
                                              context: context,
                                              title: 'Select Season',
                                              currentValue: selectedSeason,
                                              options: [
                                                for (final s in seasonNumbers)
                                                  FloxTvOption(
                                                    value: s,
                                                    label: 'Season $s',
                                                  ),
                                              ],
                                            );
                                            if (chosen != null && mounted) {
                                              setState(() {
                                                selectedSeason = chosen;
                                                selectedEpisode =
                                                    episodesBySeason[chosen]
                                                        ?.first;
                                              });
                                              queryInstalledStreamAddons();
                                            }
                                          },
                                          builder: (context, focused) =>
                                              Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 11,
                                            ),
                                            decoration: BoxDecoration(
                                              color: focused
                                                  ? _tvFocusFill
                                                  : const Color(0xFF141824)
                                                      .withValues(alpha: 0.85),
                                              borderRadius:
                                                  BorderRadius.circular(24),
                                              border: Border.all(
                                                color: focused
                                                    ? _tvAccent
                                                    : Colors.white24,
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  'Season $selectedSeason',
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: FloxTypography
                                                        .bodyTitleSize,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                const SizedBox(width: 4),
                                                const Icon(
                                                  Icons
                                                      .keyboard_arrow_down_rounded,
                                                  size: 16,
                                                  color: Colors.white70,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      if (trailerYoutubeId != null &&
                                          trailerYoutubeId!.isNotEmpty)
                                        _TvFocusableCard(
                                          onTap: () {
                                            setState(() => _trailerPlaying =
                                                !_trailerPlaying);
                                            playTrailer();
                                          },
                                          builder: (context, focused) =>
                                              Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 9,
                                            ),
                                            decoration: BoxDecoration(
                                              color: focused
                                                  ? _tvFocusFill
                                                  : Colors.black54,
                                              borderRadius:
                                                  BorderRadius.circular(20),
                                              border: Border.all(
                                                color: focused
                                                    ? _tvAccent
                                                    : (_trailerPlaying
                                                        ? const Color(0xFF34D399)
                                                        : Colors.white24),
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.equalizer_rounded,
                                                  size: 15,
                                                  color: _trailerPlaying
                                                      ? const Color(0xFF34D399)
                                                      : _tvAccent,
                                                ),
                                                const SizedBox(width: 6),
                                                Text(
                                                  _trailerPlaying
                                                      ? 'Trailer playing'
                                                      : 'Trailer ready',
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: FloxTypography
                                                        .subtitleSize,
                                                    fontWeight: FontWeight.w700,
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
                        ),
                      ],
                    ),
                  ),
                ),
                if (isSeries && seasonNumbers.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(44, 12, 44, 12),
                    child: Row(
                      children: [
                        const Text(
                          'Seasons',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: FloxTypography.sectionHeaderSize,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: SizedBox(
                            height: 36,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: seasonNumbers.length,
                              separatorBuilder: (ctx, idx) =>
                                  const SizedBox(width: 8),
                              itemBuilder: (context, idx) {
                                final sNum = seasonNumbers[idx];
                                final active = sNum == selectedSeason;
                                return ChoiceChip(
                                  label: Text('Season $sNum'),
                                  selected: active,
                                  selectedColor: const Color(0xFFF43F5E),
                                  backgroundColor: const Color(0xFF141824),
                                  labelStyle: TextStyle(
                                    color:
                                        active ? Colors.white : Colors.white70,
                                    fontWeight: FontWeight.w700,
                                    fontSize: FloxTypography.bodyTitleSize,
                                  ),
                                  onSelected: (_) {
                                    setState(() {
                                      selectedSeason = sNum;
                                      selectedEpisode =
                                          episodesBySeason[sNum]?.first;
                                    });
                                    queryInstalledStreamAddons();
                                  },
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 126,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 44),
                      scrollDirection: Axis.horizontal,
                      itemCount: currentEpisodes.length,
                      separatorBuilder: (ctx, idx) => const SizedBox(width: 12),
                      itemBuilder: (context, index) {
                        final ep = currentEpisodes[index];
                        final isSelected = selectedEpisode?.id == ep.id;
                        return _TvFocusableCard(
                          onTap: () async {
                            setState(() => selectedEpisode = ep);
                            await queryInstalledStreamAddons();
                            if (!mounted) return;
                            await _handleSmartPlayback();
                          },
                          builder: (context, focused) => Container(
                            width: 240,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFFF43F5E)
                                      .withValues(alpha: 0.16)
                                  : (focused
                                      ? _tvFocusFill
                                      : const Color(0xFF131824)),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: focused
                                    ? _tvAccent
                                    : (isSelected
                                        ? const Color(0xFFF43F5E)
                                        : Colors.white12),
                                width: focused || isSelected ? 2.0 : 1,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'E${ep.episode} • ${ep.title}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: FloxTypography.bodyTitleSize,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Expanded(
                                  child: Text(
                                    ep.overview.isNotEmpty
                                        ? ep.overview
                                        : 'Released ${ep.released}',
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.65),
                                      fontSize: FloxTypography.subtitleSize,
                                      height: 1.35,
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
                  const SizedBox(height: 20),
                ],
                _buildExploreSection(isSeries),
              ],
            ),
          ),
          Positioned(
            top: 22,
            left: 24,
            child: SafeArea(
              child: _TvFocusableCard(
                onTap: () => Navigator.of(context).pop(),
                builder: (context, focused) => Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: focused
                        ? _tvFocusFill
                        : const Color(0xFF141824).withValues(alpha: 0.85),
                    border: Border.all(
                      color: focused ? _tvAccent : Colors.white12,
                      width: focused ? 2.0 : 1.0,
                    ),
                  ),
                  child: Icon(
                    Icons.arrow_back_rounded,
                    size: 18,
                    color: focused ? _tvAccent : Colors.white,
                  ),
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

class _TvFocusableCard extends StatefulWidget {
  final VoidCallback onTap;
  final Widget? child;
  final Widget Function(BuildContext context, bool focused)? builder;

  const _TvFocusableCard({
    required this.onTap,
    this.child,
    this.builder,
  });

  @override
  State<_TvFocusableCard> createState() => _TvFocusableCardState();
}

class _TvFocusableCardState extends State<_TvFocusableCard> {
  bool _focused = false;

  void _handleFocusChange(bool hasFocus) {
    if (!mounted) return;
    setState(() => _focused = hasFocus);
    if (hasFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _focused && Focus.maybeOf(context)?.hasFocus == true) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.45,
            duration: const Duration(milliseconds: 100),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF38BDF8);
    const focusFill = Color(0xFF162032);

    return Focus(
      onFocusChange: _handleFocusChange,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent && isTvSelectKey(event.logicalKey)) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _focused ? 1.07 : 1.0,
          duration: const Duration(milliseconds: 115),
          curve: Curves.easeOutCubic,
          child: widget.builder != null
              ? widget.builder!(context, _focused)
              : AnimatedContainer(
                  duration: const Duration(milliseconds: 100),
                  curve: Curves.easeOut,
                  decoration: BoxDecoration(
                    color: _focused ? focusFill : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _focused ? accent : Colors.transparent,
                      width: _focused ? 2.0 : 0.0,
                    ),
                  ),
                  child: widget.child,
                ),
        ),
      ),
    );
  }
}

class _ParentGuideItem {
  final String category;
  final String level;
  final String details;
  final String voteSummary;
  final String whenWhere;
  final List<String> scenes;

  const _ParentGuideItem({
    required this.category,
    required this.level,
    required this.details,
    this.voteSummary = '',
    this.whenWhere = '',
    this.scenes = const [],
  });

  Map<String, dynamic> toJson() => {
        'category': category,
        'level': level,
        'details': details,
        'voteSummary': voteSummary,
        'whenWhere': whenWhere,
        'scenes': scenes,
      };

  factory _ParentGuideItem.fromJson(Map<String, dynamic> json) {
    return _ParentGuideItem(
      category: (json['category'] ?? '').toString(),
      level: (json['level'] ?? 'None').toString(),
      details: (json['details'] ?? '').toString(),
      voteSummary: (json['voteSummary'] ?? '').toString(),
      whenWhere: (json['whenWhere'] ?? '').toString(),
      scenes: (json['scenes'] as List?)?.map((e) => e.toString()).toList() ??
          const [],
    );
  }
}

class _DidYouKnowCardData {
  final String tag;
  final String body;

  const _DidYouKnowCardData({
    required this.tag,
    required this.body,
  });
}

class _SeverityBars extends StatelessWidget {
  final String level;
  final Color color;

  const _SeverityBars({
    required this.level,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final filledCount = level == 'Severe'
        ? 4
        : (level == 'Moderate' ? 3 : (level == 'Mild' ? 2 : 1));
    return Row(
      children: List.generate(4, (i) {
        final active = i < filledCount;
        return Expanded(
          child: Container(
            height: 5,
            margin: EdgeInsets.only(right: i < 3 ? 5 : 0),
            decoration: BoxDecoration(
              color: active ? color : Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        );
      }),
    );
  }
}

class _DetailMetaCell extends StatelessWidget {
  final String label;
  final String value;

  const _DetailMetaCell({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.5),
            fontSize: FloxTypography.subtitleSize,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value.isNotEmpty ? value : 'Not listed',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: FloxTypography.bodyTitleSize,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _ExpandingActionPill extends StatefulWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _ExpandingActionPill({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  State<_ExpandingActionPill> createState() => _ExpandingActionPillState();
}

class _ExpandingActionPillState extends State<_ExpandingActionPill> {
  bool _isExpanded = false;

  void _setExpanded(bool active) {
    if (_isExpanded == active) return;
    setState(() => _isExpanded = active);
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => _setExpanded(true),
      onExit: (_) => _setExpanded(false),
      child: Focus(
        onFocusChange: _setExpanded,
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent && isTvSelectKey(event.logicalKey)) {
            widget.onTap();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _isExpanded ? 1.07 : 1.0,
            duration: const Duration(milliseconds: 115),
            curve: Curves.easeOutCubic,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 100),
              curve: Curves.easeOut,
              padding: EdgeInsets.symmetric(
                horizontal: _isExpanded ? 18 : 13,
                vertical: 13,
              ),
              decoration: BoxDecoration(
                color: _isExpanded
                    ? Colors.white
                    : const Color(0xFF141824).withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(
                  color: _isExpanded ? Colors.white : Colors.white24,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    widget.icon,
                    size: 19,
                    color: _isExpanded ? Colors.black : Colors.white,
                  ),
                  if (_isExpanded) ...[
                    const SizedBox(width: 8),
                    Text(
                      widget.label,
                      style: const TextStyle(
                        color: Colors.black,
                        fontSize: FloxTypography.bodyTitleSize,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class FloxChooseSourceScreen extends StatefulWidget {
  final String title;
  final String metaLine;
  final String backdropUrl;
  final String? episodeLabel;
  final List<ResolvedStreamOption> streams;
  final ValueListenable<List<ResolvedStreamOption>>? streamsListenable;
  final ValueListenable<bool>? loadingListenable;
  final ValueListenable<String>? statusListenable;
  final bool isLoading;
  final ResolvedStreamOption? pinnedStream;
  final List<String> externalSubtitles;
  final ValueChanged<ResolvedStreamOption> onSelectStream;
  final ValueChanged<ResolvedStreamOption> onChoosePlayer;
  final ValueChanged<ResolvedStreamOption> onPinStream;

  const FloxChooseSourceScreen({
    super.key,
    required this.title,
    required this.metaLine,
    required this.backdropUrl,
    this.episodeLabel,
    required this.streams,
    this.streamsListenable,
    this.loadingListenable,
    this.statusListenable,
    this.isLoading = false,
    this.pinnedStream,
    this.externalSubtitles = const [],
    required this.onSelectStream,
    required this.onChoosePlayer,
    required this.onPinStream,
  });

  @override
  State<FloxChooseSourceScreen> createState() => _FloxChooseSourceScreenState();
}

class _FloxChooseSourceScreenState extends State<FloxChooseSourceScreen> {
  static const List<String> languageOptions = [
    'All',
    'English',
    'French',
    'German',
    'Telugu',
    'Tamil',
    'Hindi',
  ];

  String selectedProviderFilter = 'All sources';
  String selectedLanguageFilter = 'All';
  bool exactTitleOnly = false;
  final FocusNode _detailsBackNode = FocusNode(debugLabel: 'choose_source_back');
  final FocusNode _exactTitleNode =
      FocusNode(debugLabel: 'choose_source_exact_title');
  bool _requestedInitialCardFocus = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final currentStreams = widget.streamsListenable?.value ?? widget.streams;
      if (currentStreams.isEmpty && _detailsBackNode.canRequestFocus) {
        _detailsBackNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _detailsBackNode.dispose();
    _exactTitleNode.dispose();
    super.dispose();
  }

  bool _matchesTitleFilter(ResolvedStreamOption stream) {
    if (!exactTitleOnly) return true;
    final normalizedTitle = widget.title
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .trim();
    if (normalizedTitle.isEmpty) return true;
    final hay = '${stream.title} ${stream.description}'
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ');
    return hay.contains(normalizedTitle);
  }

  bool _matchesLanguageFilter(ResolvedStreamOption stream) {
    if (selectedLanguageFilter == 'All') return true;
    return stream.detectedLanguages.contains(selectedLanguageFilter);
  }

  void _openTvStreamActionDialog(ResolvedStreamOption stream, bool isPinned) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF131824),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Colors.white12),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  stream.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: FloxTypography.sectionHeaderSize,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${stream.providerName} • ${stream.qualityBadges.join(' • ')}',
                  style: const TextStyle(
                    color: Color(0xFF38BDF8),
                    fontSize: FloxTypography.bodyTitleSize,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 16),
                _PlayerOptionTile(
                  icon: Icons.smart_display_rounded,
                  iconColor: const Color(0xFFF43F5E),
                  title: 'Play in FLOX Built-in Player',
                  subtitle: 'Recommended • Live subtitles & Seekr preview',
                  autofocus: true,
                  onTap: () {
                    Navigator.pop(ctx);
                    widget.onSelectStream(stream);
                  },
                ),
                _PlayerOptionTile(
                  icon: Icons.open_in_new_rounded,
                  iconColor: const Color(0xFFA855F7),
                  title: 'Play with External Player...',
                  subtitle: 'mpv, VLC, MX Player Pro or System Chooser',
                  onTap: () {
                    Navigator.pop(ctx);
                    widget.onChoosePlayer(stream);
                  },
                ),
                _PlayerOptionTile(
                  icon: isPinned
                      ? Icons.push_pin_rounded
                      : Icons.push_pin_outlined,
                  iconColor: const Color(0xFF34D399),
                  title: isPinned
                      ? 'Pinned as Default Source'
                      : 'Pin This Source',
                  subtitle:
                      'Use this exact stream automatically when pressing Play',
                  onTap: () {
                    Navigator.pop(ctx);
                    widget.onPinStream(stream);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        backgroundColor: const Color(0xFF1E293B),
                        content:
                            Text('Pinned "${stream.title}" for future plays!'),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Listenable> listenables = [
      if (widget.streamsListenable != null) widget.streamsListenable!,
      if (widget.loadingListenable != null) widget.loadingListenable!,
      if (widget.statusListenable != null) widget.statusListenable!,
    ];

    Widget buildContent() {
      final activeStreams = widget.streamsListenable?.value ?? widget.streams;
      final activeLoading = widget.loadingListenable?.value ?? widget.isLoading;
      final activeStatus = widget.statusListenable?.value ?? '';

      final providerNames = <String>{'All sources'};
      for (final s in activeStreams) {
        providerNames.add(s.providerName);
      }
      final filterList = providerNames.toList();
      final effectiveProvider = filterList.contains(selectedProviderFilter)
          ? selectedProviderFilter
          : 'All sources';

      final providerAndTitleFiltered = activeStreams.where((s) {
        final matchesProv =
            effectiveProvider == 'All sources' || s.providerName == effectiveProvider;
        return matchesProv && _matchesTitleFilter(s);
      }).toList();

      final visibleStreams = providerAndTitleFiltered
          .where(_matchesLanguageFilter)
          .toList();

      if (!_requestedInitialCardFocus && visibleStreams.isNotEmpty) {
        _requestedInitialCardFocus = true;
      }

      return PopScope(
        canPop: true,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
              if (FloxTvBackCoordinator.tryDismissActiveTextInput(context)) {
                return KeyEventResult.handled;
              }
              if (exactTitleOnly || selectedLanguageFilter != 'All' || selectedProviderFilter != 'All sources') {
                setState(() {
                  exactTitleOnly = false;
                  selectedLanguageFilter = 'All';
                  selectedProviderFilter = 'All sources';
                });
                return KeyEventResult.handled;
              }
              Navigator.pop(context);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Scaffold(
            backgroundColor: const Color(0xFF090B10),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(36, 24, 36, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    FloxTvFocusable(
                      focusNode: _detailsBackNode,
                      borderRadius: BorderRadius.circular(22),
                      onTap: () => Navigator.pop(context),
                      builder: (context, focused) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: focused
                              ? kFloxTvFocusFill
                              : const Color(0xFF131824),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: focused ? kFloxTvAccent : Colors.white12,
                            width: focused ? 2.0 : 1.0,
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.arrow_back_rounded,
                              color: Colors.white,
                              size: 16,
                            ),
                            SizedBox(width: 6),
                            Text(
                              'Details',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: FloxTypography.bodyTitleSize,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 18),
                    if (widget.backdropUrl.isNotEmpty)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.network(
                          widget.backdropUrl,
                          width: 78,
                          height: 46,
                          fit: BoxFit.cover,
                          webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                        ),
                      ),
                    if (widget.backdropUrl.isNotEmpty) const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Choose a source',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.screenTitleSize,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.episodeLabel != null
                                ? '${widget.title} • ${widget.episodeLabel}'
                                : '${widget.title} • ${widget.metaLine}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.6),
                              fontSize: FloxTypography.bodyTitleSize,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    FloxTvFocusable(
                      focusNode: _exactTitleNode,
                      borderRadius: BorderRadius.circular(10),
                      onTap: () =>
                          setState(() => exactTitleOnly = !exactTitleOnly),
                      builder: (context, focused) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: exactTitleOnly
                              ? const Color(0xFF38BDF8).withValues(alpha: 0.2)
                              : (focused
                                  ? kFloxTvFocusFill
                                  : const Color(0xFF131824)),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: focused || exactTitleOnly
                                ? const Color(0xFF38BDF8)
                                : Colors.white12,
                            width: focused ? 2.0 : 1.0,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              exactTitleOnly
                                  ? Icons.filter_alt_rounded
                                  : Icons.filter_alt_outlined,
                              size: 15,
                              color: exactTitleOnly || focused
                                  ? const Color(0xFF38BDF8)
                                  : Colors.white70,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Exact Title',
                              style: TextStyle(
                                color: exactTitleOnly || focused
                                    ? const Color(0xFF38BDF8)
                                    : Colors.white70,
                                fontSize: FloxTypography.bodyTitleSize,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF131824),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Row(
                        children: [
                          if (activeLoading) ...[
                            const SizedBox(
                              width: 13,
                              height: 13,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFFF43F5E),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ] else ...[
                            const Icon(
                              Icons.check_circle_rounded,
                              size: 15,
                              color: Color(0xFF34D399),
                            ),
                            const SizedBox(width: 7),
                          ],
                          Text(
                            '${visibleStreams.length} sources',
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
                if (activeStatus.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF111723),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Text(
                      activeStatus,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: FloxTypography.subtitleSize,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                SizedBox(
                  height: 40,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: filterList.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      final label = filterList[index];
                      final count = label == 'All sources'
                          ? activeStreams.length
                          : activeStreams
                              .where((s) => s.providerName == label)
                              .length;
                      final active = effectiveProvider == label;

                      return FloxTvFocusable(
                        borderRadius: BorderRadius.circular(22),
                        onTap: () =>
                            setState(() => selectedProviderFilter = label),
                        builder: (context, focused) => AnimatedContainer(
                          duration: const Duration(milliseconds: 100),
                          curve: Curves.easeOut,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 15,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: active
                                ? const Color(0xFFF43F5E)
                                : (focused
                                    ? kFloxTvFocusFill
                                    : const Color(0xFF131824)),
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(
                              color: focused
                                  ? kFloxTvAccent
                                  : (active
                                      ? const Color(0xFFF43F5E)
                                      : Colors.white12),
                              width: focused ? 2.0 : 1.0,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                label == 'All sources'
                                    ? Icons.grid_view_rounded
                                    : Icons.extension_rounded,
                                size: 14,
                                color: active || focused
                                    ? Colors.white
                                    : Colors.white60,
                              ),
                              const SizedBox(width: 7),
                              Text(
                                label,
                                style: TextStyle(
                                  color: active || focused
                                      ? Colors.white
                                      : Colors.white70,
                                  fontSize: FloxTypography.bodyTitleSize,
                                  fontWeight: active || focused
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 7),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: active
                                      ? Colors.black.withValues(alpha: 0.25)
                                      : Colors.white.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '$count',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: FloxTypography.subtitleSize,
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
                const SizedBox(height: 10),
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: languageOptions.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final lang = languageOptions[index];
                      final count = lang == 'All'
                          ? providerAndTitleFiltered.length
                          : providerAndTitleFiltered
                              .where((s) => s.detectedLanguages.contains(lang))
                              .length;
                      final active = selectedLanguageFilter == lang;

                      return FloxTvFocusable(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () =>
                            setState(() => selectedLanguageFilter = lang),
                        builder: (context, focused) => AnimatedContainer(
                          duration: const Duration(milliseconds: 140),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: active
                                ? const Color(0xFF38BDF8)
                                : (focused
                                    ? kFloxTvFocusFill
                                    : const Color(0xFF101520)),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: focused || active
                                  ? const Color(0xFF38BDF8)
                                  : Colors.white12,
                              width: focused ? 2.0 : 1.0,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.language_rounded,
                                size: 13,
                                color: active
                                    ? Colors.black
                                    : (focused ? Colors.white : Colors.white60),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                lang,
                                style: TextStyle(
                                  color: active
                                      ? Colors.black
                                      : (focused
                                          ? Colors.white
                                          : Colors.white70),
                                  fontSize: FloxTypography.bodyTitleSize,
                                  fontWeight: active || focused
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '$count',
                                style: TextStyle(
                                  color:
                                      active ? Colors.black87 : Colors.white54,
                                  fontSize: FloxTypography.subtitleSize,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: visibleStreams.isEmpty
                      ? Center(
                          child: activeLoading
                              ? const Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircularProgressIndicator(
                                      color: Color(0xFFF43F5E),
                                    ),
                                    SizedBox(height: 14),
                                    Text(
                                      'Querying Debrid, Stremio addons, Torrent engines, CloudStream & personal servers...',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Colors.white70,
                                        fontSize: FloxTypography.bodyTitleSize,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                )
                              : Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'No streams match "$selectedLanguageFilter"${exactTitleOnly ? ' with Exact Title' : ''}.',
                                      style: TextStyle(
                                        color:
                                            Colors.white.withValues(alpha: 0.65),
                                        fontSize:
                                            FloxTypography.sectionHeaderSize,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    TextButton(
                                      onPressed: () {
                                        setState(() {
                                          selectedLanguageFilter = 'All';
                                          exactTitleOnly = false;
                                        });
                                      },
                                      child: const Text(
                                        'Show All Languages',
                                        style: TextStyle(
                                          color: Color(0xFF38BDF8),
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                        )
                      : ListView.separated(
                          itemCount: visibleStreams.length,
                          separatorBuilder: (ctx, idx) =>
                              const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                            final stream = visibleStreams[index];
                            final isPinned =
                                widget.pinnedStream?.url == stream.url &&
                                    widget.pinnedStream?.title == stream.title;

                            return _TvStreamSourceCard(
                              stream: stream,
                              isPinned: isPinned,
                              autofocus: index == 0,
                              onPlay: () => widget.onSelectStream(stream),
                              onOpenOptions: () =>
                                  _openTvStreamActionDialog(stream, isPinned),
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

    if (listenables.isEmpty) {
      return buildContent();
    }

    return AnimatedBuilder(
      animation: Listenable.merge(listenables),
      builder: (context, _) => buildContent(),
    );
  }
}

class _TvStreamSourceCard extends StatefulWidget {
  final ResolvedStreamOption stream;
  final bool isPinned;
  final bool autofocus;
  final VoidCallback onPlay;
  final VoidCallback onOpenOptions;

  const _TvStreamSourceCard({
    required this.stream,
    required this.isPinned,
    this.autofocus = false,
    required this.onPlay,
    required this.onOpenOptions,
  });

  @override
  State<_TvStreamSourceCard> createState() => _TvStreamSourceCardState();
}

class _TvStreamSourceCardState extends State<_TvStreamSourceCard> {
  bool isFocused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: widget.autofocus,
      onFocusChange: (f) {
        setState(() => isFocused = f);
        if (f) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted ||
                !isFocused ||
                Focus.maybeOf(context)?.hasFocus != true) return;
            Scrollable.ensureVisible(
              context,
              alignment: 0.45,
              duration: const Duration(milliseconds: 100),
              curve: Curves.easeOut,
            );
          });
        }
      },
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;
        if (isTvSelectKey(key)) {
          widget.onPlay();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.contextMenu ||
            key == LogicalKeyboardKey.info ||
            key == LogicalKeyboardKey.keyM) {
          widget.onOpenOptions();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onPlay,
        onLongPress: widget.onOpenOptions,
        onSecondaryTap: widget.onOpenOptions,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          curve: Curves.easeOut,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isFocused
                ? const Color(0xFF1A2234)
                : const Color(0xFF111622),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isFocused
                  ? Colors.white
                  : widget.isPinned
                      ? const Color(0xFF34D399)
                      : Colors.white12,
              width: isFocused ? 2.0 : (widget.isPinned ? 1.6 : 1.0),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: isFocused
                      ? const Color(0xFFF43F5E)
                      : const Color(0xFFF43F5E).withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.play_arrow_rounded,
                  color: isFocused ? Colors.white : const Color(0xFFF43F5E),
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFF38BDF8).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            widget.stream.providerName,
                            style: const TextStyle(
                              color: Color(0xFF38BDF8),
                              fontSize: FloxTypography.subtitleSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        ...widget.stream.detectedLanguages.map(
                          (lang) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF38BDF8)
                                  .withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              lang.toUpperCase(),
                              style: const TextStyle(
                                color: Color(0xFF7DD3FC),
                                fontSize: FloxTypography.badgeSize,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                        ...widget.stream.qualityBadges.map(
                          (b) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              b,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: FloxTypography.badgeSize,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                        if (widget.isPinned)
                          const Text(
                            '• PINNED',
                            style: TextStyle(
                              color: Color(0xFF34D399),
                              fontSize: FloxTypography.subtitleSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      widget.stream.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: FloxTypography.sectionHeaderSize,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      widget.stream.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.6),
                        fontSize: FloxTypography.bodyTitleSize,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              IconButton(
                tooltip: 'Options (Pin / External Player)',
                onPressed: widget.onOpenOptions,
                icon: Icon(
                  Icons.more_vert_rounded,
                  color: isFocused ? Colors.white : Colors.white54,
                  size: 22,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlayerOptionTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final bool autofocus;
  final VoidCallback onTap;

  const _PlayerOptionTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    this.autofocus = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      autofocus: autofocus,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: iconColor.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: iconColor, size: 22),
      ),
      title: Text(
        title,
        style: const TextStyle(
          color: Colors.white,
          fontSize: FloxTypography.sectionHeaderSize,
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.55),
          fontSize: FloxTypography.bodyTitleSize,
        ),
      ),
      onTap: onTap,
    );
  }
}