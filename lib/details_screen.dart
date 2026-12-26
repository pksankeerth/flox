import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'player_screen.dart';
import 'addons_screen.dart';
import 'flox_media_engine.dart';
import 'flox_platform_io.dart';
import 'flox_services_rail.dart';
import 'flox_typography.dart';
import 'iptv_ingestion.dart';
import 'iptv_service.dart';
import 'playback_provider_service.dart';
import 'profile_storage.dart';
import 'services/content_rating_service.dart';
import 'services/flox_nav_shell.dart';
import 'services/parental_control_service.dart';
import 'services/playback_context_store.dart';
import 'services/trailer_service.dart';
import 'services/watchlist_repository.dart';
import 'settings_screen.dart';
import 'settings_theme_store.dart';
import 'tv_focus.dart';
import 'trailer_player_screen.dart';
import 'widgets/flox_poster_artwork.dart';

class FloxProviderSourceStatus {
  final String name;
  final bool isLoading;
  final int count;
  final String? error;

  const FloxProviderSourceStatus({
    required this.name,
    this.isLoading = true,
    this.count = 0,
    this.error,
  });

  bool get isNotFound {
    final lower = (error ?? '').toLowerCase();
    return lower.contains('404') || lower.contains('not found');
  }

  bool get isRealError =>
      count == 0 && !isNotFound && (error ?? '').trim().isNotEmpty;

  FloxProviderSourceStatus copyWith({
    bool? isLoading,
    int? count,
    String? error,
  }) {
    return FloxProviderSourceStatus(
      name: name,
      isLoading: isLoading ?? this.isLoading,
      count: count ?? this.count,
      error: error ?? this.error,
    );
  }
}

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
  final List<String> inlineSubtitles;
  final String filename;
  final Map<String, String> httpHeaders;
  final bool notWebReady;
  final String sourceCategory;
  final String fileSizeLabel;
  final int? seeders;
  final int? leechers;
  final String trackerName;
  final String ageLabel;
  final double sizeBytes;
  final bool isCachedDebrid;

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
    this.inlineSubtitles = const [],
    this.filename = '',
    this.httpHeaders = const {},
    this.notWebReady = false,
    this.sourceCategory = '',
    this.fileSizeLabel = '',
    this.seeders,
    this.leechers,
    this.trackerName = '',
    this.ageLabel = '',
    this.sizeBytes = 0,
    this.isCachedDebrid = false,
  });

  bool get needsDebridResolution =>
      infoHash.trim().isNotEmpty &&
      (url.trim().isEmpty || url.trim().startsWith('magnet:'));

  String get effectiveSourceCategory {
    if (sourceCategory.trim().isNotEmpty) return sourceCategory;
    final p = '${providerName.toUpperCase()} ${qualityBadges.join(' ').toUpperCase()}';
    if (p.contains('RD+') || p.contains('REAL-DEBRID') || p.contains('REALDEBRID') || p.contains('(RD)')) {
      return 'RD';
    }
    if (p.contains('TB+') || p.contains('TORBOX') || p.contains('(TB)')) {
      return 'TB';
    }
    if (p.contains('AD+') || p.contains('ALLDEBRID') || p.contains('(AD)')) {
      return 'AD';
    }
    if (p.contains('PM+') || p.contains('PREMIUMIZE') || p.contains('(PM)')) {
      return 'PM';
    }
    if (p.contains('EMBY') || p.contains('JELLYFIN') || p.contains('SILO') || p.contains('SILLO') || p.contains('WEBDAV') || p.contains('PERSONAL SERVER')) {
      return 'Emby / Media';
    }
    if (p.contains('CLOUDSTREAM')) return 'CloudStream';
    if (p.contains('TORRENT') || p.contains('KNABEN') || p.contains('PIRATEBAY') || p.contains('NYAA') || p.contains('SOLIDTORRENTS') || p.contains('RARBG') || p.contains('PROWLARR') || p.contains('JACKETT') || p.contains('EASYNEWS') || p.contains('UMAX') || p.contains('FLIXSTREAMS') || p.contains('EXTERNAL')) {
      return 'Torrent / External';
    }
    return 'Stremio';
  }

  String get effectiveFileSizeLabel {
    if (fileSizeLabel.trim().isNotEmpty) return fileSizeLabel.trim();
    return FloxPlaybackProviderService.extractFileSizeLabel(
      '$title $description',
    );
  }

  double get effectiveSizeBytes {
    if (sizeBytes > 0) return sizeBytes;
    return FloxPlaybackProviderService.parseFileSizeBytes(
      effectiveFileSizeLabel.isNotEmpty
          ? effectiveFileSizeLabel
          : '$title $description',
    );
  }

  String get releaseDisplayName {
    final cleanTitle = title.trim();
    final descLines = description
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (cleanTitle.isNotEmpty &&
        cleanTitle.toLowerCase() != 'direct stream' &&
        (cleanTitle.length >= 16 || descLines.isEmpty)) {
      return cleanTitle;
    }
    if (descLines.isNotEmpty) {
      return descLines.first;
    }
    return cleanTitle.isNotEmpty ? cleanTitle : providerName;
  }

  int get resolutionRank =>
      FloxPlaybackProviderService.resolutionRankOf(_combinedMetaText);

  static final RegExp _kSubtitleMarkerRegex = RegExp(
    r'\b(SUB|SUBS|SUBBED|ESUB|ESUBS|MSUB|MSUBS|MULTISUB|MULTI[- ]?SUB|CC|SDH|CAPTIONS?|SOFTSUB|SOFT[- ]?SUB|HARDSUB|HC|SRT|VTT)\b',
    caseSensitive: false,
  );

  String get _combinedMetaText =>
      '$providerName $addonName $title $description $filename ${qualityBadges.join(' ')}';

  bool get hasSubtitlesOrCc =>
      inlineSubtitles.isNotEmpty ||
      _kSubtitleMarkerRegex.hasMatch(_combinedMetaText);

  ({String label, bool confirmed, int rank}) get resolutionBadge =>
      FloxPlaybackProviderService.detectResolutionBadge(_combinedMetaText);

  ({String label, bool confirmed, bool isUnknown}) get audioBadge =>
      FloxPlaybackProviderService.detectAudioBadge(_combinedMetaText);

  ({String label, bool confirmed, bool isUnknown}) get subtitleBadge =>
      FloxPlaybackProviderService.detectSubtitleBadge(
        _combinedMetaText,
        subtitles: inlineSubtitles,
      );

  bool get hasEnglishAudio => audioBadge.confirmed;

  bool get hasEnglishSubtitlesOrCc => subtitleBadge.confirmed;

  int get defaultPreferenceRank =>
      FloxPlaybackProviderService.defaultPreferenceRank(
        _combinedMetaText,
        subtitles: inlineSubtitles,
      );

  int get sourcePriorityTier =>
      FloxPlaybackProviderService.sourcePriorityTierForMetadata(
        providerName: providerName,
        addonName: addonName,
        trackerName: trackerName,
        sourceCategory: sourceCategory,
        qualityBadges: qualityBadges,
        isCachedDebrid: isCachedDebrid,
      );

  String? get providerBadgeLabel {
    final cat = effectiveSourceCategory;
    if (cat == 'RD') return isCachedDebrid ? 'RD+' : 'RD';
    if (cat == 'TB') return isCachedDebrid ? 'TB+' : 'TB';
    if (cat == 'AD') return isCachedDebrid ? 'AD+' : 'AD';
    if (cat == 'PM') return isCachedDebrid ? 'PM+' : 'PM';
    if (sourcePriorityTier == 1) return 'FlixStreams';
    if (sourcePriorityTier == 2) return 'Easynews';
    if (sourcePriorityTier == 3) return 'HDHub';
    final trimmed = providerName.trim();
    return trimmed.isNotEmpty ? trimmed : null;
  }

  List<String> get conciseMatchBadges {
    final pLabel = providerBadgeLabel;
    return [
      resolutionBadge.label,
      audioBadge.label,
      subtitleBadge.label,
      if (pLabel != null) pLabel,
    ];
  }

  ResolvedStreamOption copyWith({
    String? url,
    String? fallbackUrl,
    List<String>? qualityBadges,
    List<String>? inlineSubtitles,
    String? filename,
    Map<String, String>? httpHeaders,
    String? sourceCategory,
    String? fileSizeLabel,
    int? seeders,
    int? leechers,
    String? trackerName,
    String? ageLabel,
    double? sizeBytes,
    bool? isCachedDebrid,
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
      inlineSubtitles: inlineSubtitles ?? this.inlineSubtitles,
      filename: filename ?? this.filename,
      httpHeaders: httpHeaders ?? this.httpHeaders,
      notWebReady: notWebReady,
      sourceCategory: sourceCategory ?? this.sourceCategory,
      fileSizeLabel: fileSizeLabel ?? this.fileSizeLabel,
      seeders: seeders ?? this.seeders,
      leechers: leechers ?? this.leechers,
      trackerName: trackerName ?? this.trackerName,
      ageLabel: ageLabel ?? this.ageLabel,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      isCachedDebrid: isCachedDebrid ?? this.isCachedDebrid,
    );
  }

  static List<String> detectLanguagesFromText(String combinedText) {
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

  factory ResolvedStreamOption.fromUnifiedCandidate(
    FloxUnifiedStreamCandidate c,
  ) {
    return ResolvedStreamOption(
      providerName: c.providerName,
      addonName: c.addonName,
      title: c.title,
      description: c.description,
      url: c.url,
      infoHash: c.infoHash,
      fileIdx: c.fileIdx,
      sources: c.sources,
      qualityBadges: c.qualityBadges,
      detectedLanguages: detectLanguagesFromText(
        '${c.addonName} ${c.title} ${c.description} ${c.filename}',
      ),
      inlineSubtitles: c.inlineSubtitles,
      filename: c.filename,
      httpHeaders: c.httpHeaders,
      notWebReady: c.notWebReady,
      sourceCategory: c.sourceCategory,
      fileSizeLabel: c.fileSizeLabel,
      seeders: c.seeders,
      leechers: c.leechers,
      trackerName: c.trackerName,
      ageLabel: c.ageLabel,
      sizeBytes: c.sizeBytes,
      isCachedDebrid: c.isCachedDebrid,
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
  final int? tmdbPersonId;
  final String name;
  final String roleLabel;
  final bool isDirector;
  final String? avatarUrl;

  const CastCreditEntry({
    this.tmdbPersonId,
    required this.name,
    required this.roleLabel,
    this.isDirector = false,
    this.avatarUrl,
  });
}

class TmdbPersonCreditItem {
  final int tmdbId;
  final String mediaType; // 'movie' | 'series'
  final String title;
  final String character;
  final String releaseYear;
  final String rating;
  final String overview;
  final String posterUrl;
  final String backdropUrl;
  final double popularity;
  final int voteCount;

  const TmdbPersonCreditItem({
    required this.tmdbId,
    required this.mediaType,
    required this.title,
    required this.character,
    required this.releaseYear,
    required this.rating,
    required this.overview,
    required this.posterUrl,
    required this.backdropUrl,
    required this.popularity,
    required this.voteCount,
  });
}

class TmdbActorProfile {
  final int personId;
  final String name;
  final String biography;
  final String? birthday;
  final String? placeOfBirth;
  final String? profileUrl;
  final List<TmdbPersonCreditItem> movies;
  final List<TmdbPersonCreditItem> series;

  const TmdbActorProfile({
    required this.personId,
    required this.name,
    required this.biography,
    this.birthday,
    this.placeOfBirth,
    this.profileUrl,
    this.movies = const [],
    this.series = const [],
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
  final int? tmdbId;
  final bool isNetwork;
  final String name;
  final String? logoUrl;

  const StudioEntry({
    this.tmdbId,
    this.isNetwork = false,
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
  final String maturityRating;
  final bool isRestricted;

  const SimilarTitleEntry({
    required this.id,
    required this.mediaType,
    required this.title,
    required this.rating,
    required this.meta,
    required this.synopsis,
    required this.backdropUrl,
    this.maturityRating = '',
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
  static const Color _tvAccent = Color(0xFF00D4FF);
  static const Color _tvFocusFill = Color(0x2400D4FF);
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
  FloxPlaybackContextRecord? _resumeRecord;
  VideoPlayerController? _bgTrailerCtrl;
  bool _bgTrailerStarting = false;
  bool _bgTrailerReady = false;
  bool _bgTrailerMuted = true;
  bool _bgTrailerStopped = false;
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
  String? _resolvedTmdbSeriesId;
  bool _tmdbSimilarStarted = false;
  final Set<int> _fetchedTmdbSeasons = {};
  Map<String, FloxWatchHistoryItem> _episodeWatchHistory = {};
  String _nextEpisodeAirDate = '';
  String _nextEpisodeLabel = '';

  List<ResolvedStreamOption> resolvedStreams = [];
  ResolvedStreamOption? pinnedStream;
  String? _resolvedImdbId;
  int _streamQueryToken = 0;
  bool _hasStartedInitialStreamQuery = false;
  final ValueNotifier<List<ResolvedStreamOption>> _streamsNotifier =
      ValueNotifier<List<ResolvedStreamOption>>([]);
  final ValueNotifier<bool> _streamsLoadingNotifier =
      ValueNotifier<bool>(false);
  final ValueNotifier<String> _streamStatusNotifier = ValueNotifier<String>('');
  final ValueNotifier<String> _diagnosticTraceNotifier =
      ValueNotifier<String>('');
  final ValueNotifier<List<FloxProviderSourceStatus>> _providerStatusesNotifier =
      ValueNotifier<List<FloxProviderSourceStatus>>([]);

  bool get _canAccessRestricted => _activeProfile?.canAccessAdultGenres ?? false;

  String get _watchlistId {
    final media = widget.mediaId.trim().split(':').first.trim();
    if (media.isNotEmpty) return media;
    return (_resolvedImdbId ?? '').trim();
  }

  String get _watchlistMediaType =>
      FloxWatchlistItem.normalizeMediaType(widget.mediaType);

  String _extractWatchlistYear() {
    if (releaseYearText.trim().isNotEmpty) return releaseYearText.trim();
    final match = RegExp(r'\b(19|20)\d{2}\b').firstMatch(metaLine);
    return match?.group(0) ?? '';
  }

  void _syncWatchlistState() {
    if (!mounted) return;
    final id = _watchlistId;
    final next = id.isNotEmpty &&
        FloxWatchlistRepository.instance.contains(id, _watchlistMediaType);
    if (next != isInWatchlist) {
      setState(() => isInWatchlist = next);
    }
  }

  @override
  void initState() {
    super.initState();
    title = widget.initialTitle;
    metaLine = widget.initialMeta;
    synopsis = widget.initialSynopsis;
    backdropUrl = widget.initialBackdropUrl;
    rating = widget.initialRating;
    final directImdb =
        FloxPlaybackProviderService.normalizeValidImdbId(widget.mediaId);
    if (directImdb != null) {
      _resolvedImdbId = directImdb;
    }
    if (directImdb != null && FloxSettingsStore.fetchClearLogos) {
      clearLogoUrl =
          'https://images.metahub.space/logo/medium/$directImdb/img';
    }
    maturityRating = _inferMaturityRating(
      rawCertification: '',
      genres: const [],
      isSeries: FloxPlaybackProviderService.normalizeMediaType(widget.mediaType) ==
          'series',
      text: '$title $synopsis $metaLine',
    );
    isInWatchlist = _watchlistId.isNotEmpty &&
        FloxWatchlistRepository.instance
            .contains(_watchlistId, _watchlistMediaType);
    FloxWatchlistRepository.instance.addListener(_syncWatchlistState);
    if (!FloxWatchlistRepository.instance.isLoaded) {
      unawaited(FloxWatchlistRepository.instance.load());
    }
    _initProfileAndContent();
    unawaited(_loadResumeContext());
    _scheduleBackgroundTrailer();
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
    unawaited(_loadEpisodeWatchHistory());
    await loadFullMetadataAndAddonStreams();
  }

  Future<void> _loadEpisodeWatchHistory() async {
    try {
      final hist = await FloxIptvDatabase.instance
          .getWatchHistoryForParent(widget.mediaId);
      if (!mounted) return;
      final byEp = <String, FloxWatchHistoryItem>{};
      for (final item in hist.values) {
        if (item.seasonNum > 0 && item.episodeNum > 0) {
          byEp['${item.seasonNum}:${item.episodeNum}'] = item;
        }
        byEp[item.itemId] = item;
      }
      setState(() => _episodeWatchHistory = byEp);
    } catch (_) {}
  }

  Future<void> _fetchTmdbSeasonEpisodes(int seasonNumber) async {
    final tmdbId = _resolvedTmdbSeriesId;
    if (tmdbId == null ||
        tmdbId.isEmpty ||
        seasonNumber <= 0 ||
        _fetchedTmdbSeasons.contains(seasonNumber)) {
      return;
    }
    final apiKey = FloxSettingsStore.tmdbApiKey.trim();
    if (apiKey.isEmpty) return;
    _fetchedTmdbSeasons.add(seasonNumber);

    try {
      final req = FloxIptvIngestionService.buildTmdbRequest(
        '/3/tv/$tmdbId/season/$seasonNumber',
        queryParameters: const {'language': 'en-US'},
        apiKeyOrToken: apiKey,
      );
      final res = await FloxIptvIngestionService.resilientGet(
        req.uri.toString(),
        extraHeaders: req.headers,
        timeout: const Duration(seconds: 6),
      );
      if (res.statusCode != 200) return;
      final dec = jsonDecode(res.body);
      if (dec is! Map<String, dynamic>) return;
      final rawEps = dec['episodes'];
      if (rawEps is! List || rawEps.isEmpty) return;

      final existingList =
          List<EpisodeEntry>.from(episodesBySeason[seasonNumber] ?? const []);
      final byEpNum = <int, EpisodeEntry>{
        for (final ep in existingList) ep.episode: ep,
      };

      for (final raw in rawEps) {
        if (raw is! Map) continue;
        final epNum = (raw['episode_number'] as num?)?.toInt() ?? 0;
        if (epNum <= 0) continue;
        final stillPath = (raw['still_path'] ?? '').toString().trim();
        final stillUrl = stillPath.isNotEmpty
            ? FloxPosterArtwork.normalizeImageUrl(stillPath, preferW500: true)
            : '';
        final epTitle = (raw['name'] ?? '').toString().trim();
        final epOverview = (raw['overview'] ?? '').toString().trim();
        final airDate = (raw['air_date'] ?? '').toString().trim();

        final prev = byEpNum[epNum];
        if (prev != null) {
          byEpNum[epNum] = EpisodeEntry(
            id: prev.id,
            season: seasonNumber,
            episode: epNum,
            title: prev.title.isNotEmpty && !prev.title.startsWith('Episode ')
                ? prev.title
                : (epTitle.isNotEmpty ? epTitle : prev.title),
            overview: prev.overview.isNotEmpty ? prev.overview : epOverview,
            thumbnail: stillUrl.isNotEmpty ? stillUrl : prev.thumbnail,
            released: prev.released.isNotEmpty ? prev.released : airDate,
          );
        } else {
          byEpNum[epNum] = EpisodeEntry(
            id: '${widget.mediaId}:$seasonNumber:$epNum',
            season: seasonNumber,
            episode: epNum,
            title: epTitle.isNotEmpty ? epTitle : 'Episode $epNum',
            overview: epOverview,
            thumbnail: stillUrl,
            released: airDate,
          );
        }
      }

      final updated = byEpNum.values.toList()
        ..sort((a, b) => a.episode.compareTo(b.episode));
      if (!mounted || updated.isEmpty) return;
      setState(() {
        episodesBySeason[seasonNumber] = updated;
        if (selectedSeason == seasonNumber && selectedEpisode == null) {
          selectedEpisode = updated.first;
        } else if (selectedSeason == seasonNumber && selectedEpisode != null) {
          selectedEpisode = updated.firstWhere(
            (e) => e.episode == selectedEpisode!.episode,
            orElse: () => updated.first,
          );
        }
      });
    } catch (_) {}
  }

  Widget _buildEpisodeStillFallback(String epLabel) {
    return Stack(
      fit: StackFit.expand,
      children: [
        if (backdropUrl.isNotEmpty)
          Image.network(
            backdropUrl,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.high,
            webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
            errorBuilder: (_, _, _) => Container(color: const Color(0xFF1A2233)),
          )
        else
          Container(color: const Color(0xFF1A2233)),
        Container(
          color: const Color(0x99090B10),
          alignment: Alignment.center,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xCC090B10),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: Colors.white24),
            ),
            child: Text(
              epLabel,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _loadResumeContext() async {
    final normalizedType =
        FloxPlaybackProviderService.normalizeMediaType(widget.mediaType);
    FloxPlaybackContextRecord? rec;
    if (normalizedType == 'series') {
      rec = await FloxPlaybackContextStore.instance
          .getLatestForSeries(widget.mediaId);
    } else {
      rec = await FloxPlaybackContextStore.instance.getRecord(widget.mediaId);
    }
    if (!mounted) return;
    if (rec != null && rec.isResumable) {
      setState(() => _resumeRecord = rec);
    }
  }

  void _scheduleBackgroundTrailer() {
    if (kIsWeb ||
        !FloxExtendedSettingsStore.playTrailerBehindDetailsArtwork ||
        _bgTrailerStopped) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _bgTrailerStopped) return;
      unawaited(_startBackgroundTrailer());
    });
  }

  Future<void> _startBackgroundTrailer() async {
    if (!mounted ||
        kIsWeb ||
        _bgTrailerStopped ||
        !FloxExtendedSettingsStore.playTrailerBehindDetailsArtwork ||
        _bgTrailerCtrl != null ||
        _bgTrailerStarting) {
      return;
    }
    _bgTrailerStarting = true;
    try {
      final isTv =
          FloxPlaybackProviderService.normalizeMediaType(widget.mediaType) ==
              'series';
      final key = await FloxTrailerService.instance.resolveTrailerKey(
        mediaId: widget.mediaId,
        isTv: isTv,
        knownYoutubeId: trailerYoutubeId,
      );
      if (key == null || key.isEmpty || !mounted || _bgTrailerStopped) return;
      final url = await FloxTrailerService.instance.resolveDirectStreamUrl(
        key,
        timeout: const Duration(seconds: 6),
        allowVideoOnly: true,
      );
      if (url == null || url.isEmpty || !mounted || _bgTrailerStopped) return;

      final ctrl = VideoPlayerController.networkUrl(
        Uri.parse(url),
        httpHeaders: const {
          'User-Agent':
              'Mozilla/5.0 (Linux; Android 11; AFTMM) AppleWebKit/537.36 Chrome/120 Mobile Safari/537.36',
        },
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      _bgTrailerCtrl = ctrl;
      await ctrl.initialize().timeout(const Duration(seconds: 8));
      if (!mounted || _bgTrailerStopped || _bgTrailerCtrl != ctrl) {
        await ctrl.dispose();
        return;
      }
      await ctrl.setLooping(true);
      await ctrl.setVolume(_bgTrailerMuted ? 0.0 : 0.9);
      await ctrl.play();
      if (!mounted || _bgTrailerStopped) return;
      setState(() => _bgTrailerReady = true);
    } catch (_) {
      // Fail silently to the static backdrop artwork on auto-preview errors.
      await _stopBackgroundTrailer(preventRestart: false);
    } finally {
      _bgTrailerStarting = false;
    }
  }

  Future<void> _stopBackgroundTrailer({bool preventRestart = true}) async {
    if (preventRestart) _bgTrailerStopped = true;
    final ctrl = _bgTrailerCtrl;
    _bgTrailerCtrl = null;
    if (mounted && _bgTrailerReady) {
      setState(() => _bgTrailerReady = false);
    } else {
      _bgTrailerReady = false;
    }
    if (ctrl != null) {
      try {
        await ctrl.pause();
      } catch (_) {}
      try {
        await ctrl.dispose();
      } catch (_) {}
    }
  }

  Future<void> _launchContinueWatching({
    FloxPlaybackContextRecord? record,
    EpisodeEntry? targetEpisode,
  }) async {
    await _stopBackgroundTrailer();
    if (!mounted) return;
    final normalizedType =
        FloxPlaybackProviderService.normalizeMediaType(widget.mediaType);
    final rec = record ?? _resumeRecord;
    final startPos = (rec != null && rec.isResumable)
        ? Duration(milliseconds: rec.positionMs)
        : null;

    if (rec != null &&
        rec.lastStreamUrl.trim().startsWith('http') &&
        rec.isResumable) {
      final epSuffix = targetEpisode != null
          ? ' • S${targetEpisode.season}E${targetEpisode.episode}: ${targetEpisode.title}'
          : (rec.seasonNum > 0
              ? ' • S${rec.seasonNum}E${rec.episodeNum}'
              : '');
      final epQueue = <FloxPlayerEpisodeItem>[];
      int initEpIdx = 0;
      if (normalizedType == 'series' && episodesBySeason.isNotEmpty) {
        final sortedSeasons = episodesBySeason.keys.toList()..sort();
        for (final sNum in sortedSeasons) {
          final eps = List<EpisodeEntry>.from(episodesBySeason[sNum] ?? const [])
            ..sort((a, b) => a.episode.compareTo(b.episode));
          for (final ep in eps) {
            if ((targetEpisode != null &&
                    ep.season == targetEpisode.season &&
                    ep.episode == targetEpisode.episode) ||
                (targetEpisode == null &&
                    ep.season == rec.seasonNum &&
                    ep.episode == rec.episodeNum)) {
              initEpIdx = epQueue.length;
            }
            epQueue.add(
              FloxPlayerEpisodeItem(
                historyId: ep.id,
                title: '$title • S${ep.season}E${ep.episode}: ${ep.title}',
                streamUrl: '',
                seasonNum: ep.season,
                episodeNum: ep.episode,
              ),
            );
          }
        }
      }
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => FloxPlayerScreen(
            title: '$title$epSuffix',
            subtitle: rec.lastStreamTitle.isNotEmpty
                ? rec.lastStreamTitle
                : rec.lastStreamProviderId,
            streamUrl: rec.lastStreamUrl,
            mediaId: targetEpisode?.id ??
                (rec.itemId.isNotEmpty ? rec.itemId : widget.mediaId),
            imdbId: _resolvedImdbId ?? '',
            mediaType: normalizedType,
            historyId: targetEpisode?.id ?? rec.itemId,
            historyParentId: widget.mediaId,
            seasonNumber: targetEpisode?.season ?? rec.seasonNum,
            episodeNumber: targetEpisode?.episode ?? rec.episodeNum,
            posterUrl: backdropUrl,
            initialPosition: startPos,
            episodeQueue: epQueue,
            initialQueueIndex: initEpIdx,
            initialProviderId: rec.lastStreamProviderId,
            initialQuality: rec.lastStreamQuality,
            initialAudioLang: rec.lastAudioTrackLang,
            initialAudioIndex: rec.lastAudioTrackIndex,
            initialSubtitleLang: rec.lastSubtitleLang,
            initialSubtitleEnabled: rec.lastSubtitleEnabled,
            initialFilterSnapshot: rec.lastFilterSnapshot,
          ),
        ),
      );
      if (mounted) unawaited(_loadResumeContext());
      return;
    }

    await _handleSmartPlayback(preferred: pinnedStream);
    if (mounted) unawaited(_loadResumeContext());
  }

  @override
  void dispose() {
    _bgTrailerStopped = true;
    final bgCtrl = _bgTrailerCtrl;
    _bgTrailerCtrl = null;
    if (bgCtrl != null) {
      unawaited(bgCtrl.dispose());
    }
    FloxWatchlistRepository.instance.removeListener(_syncWatchlistState);
    _streamsNotifier.dispose();
    _streamsLoadingNotifier.dispose();
    _streamStatusNotifier.dispose();
    _diagnosticTraceNotifier.dispose();
    _providerStatusesNotifier.dispose();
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
        providerName: 'OmiaTV Addons',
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
        author: 'OmiaTV Community',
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
    final normalizedNumeric =
        FloxPlaybackProviderService.normalizeNumericTmdbId(imdbId);
    final directTmdbNumeric = normalizedNumeric != null;
    if (apiKey.isEmpty || (!imdbId.startsWith('tt') && !directTmdbNumeric)) {
      return;
    }

    try {
      final tmdbType = isSeries ? 'tv' : 'movie';
      String tmdbId = directTmdbNumeric ? normalizedNumeric : '';
      if (tmdbId.isEmpty) {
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
        final bucketKey = isSeries ? 'tv_results' : 'movie_results';
        final results = (findJson[bucketKey] as List?) ?? [];
        if (results.isEmpty || results.first is! Map) return;

        tmdbId = (results.first as Map)['id']?.toString() ?? '';
        if (tmdbId.isEmpty) return;
      }

      final detailReq = FloxIptvIngestionService.buildTmdbRequest(
        '/3/$tmdbType/$tmdbId',
        queryParameters: {
          'append_to_response': isSeries
              ? 'external_ids,credits,videos,reviews,watch/providers,content_ratings'
              : 'external_ids,credits,videos,reviews,watch/providers,release_dates',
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

      final tmdbExtImdb = FloxPlaybackProviderService.normalizeValidImdbId(
        (detail['external_ids'] is Map
                ? detail['external_ids']['imdb_id']
                : detail['imdb_id'])
            ?.toString(),
      );
      if (tmdbExtImdb != null) {
        _resolvedImdbId ??= tmdbExtImdb;
        unawaited(
          FloxPlaybackProviderService.cacheTmdbToImdbMapping(
            mediaType: isSeries ? 'series' : 'movie',
            tmdbId: tmdbId,
            imdbId: tmdbExtImdb,
          ),
        );
      }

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

      final networks = (detail['networks'] as List?) ?? [];
      final companies = (detail['production_companies'] as List?) ?? [];
      final parsedStudios = <StudioEntry>[];
      final seenStudioNames = <String>{};
      void addStudioMap(dynamic raw, {required bool isNetwork}) {
        if (raw is! Map) return;
        final cName = (raw['name'] ?? '').toString().trim();
        if (cName.isEmpty) return;
        final key = cName.toLowerCase();
        if (!seenStudioNames.add(key)) return;
        final logoPath = (raw['logo_path'] ?? '').toString().trim();
        final normLogo = logoPath.isNotEmpty
            ? FloxPosterArtwork.normalizeImageUrl(logoPath, isAvatar: true)
            : '';
        parsedStudios.add(
          StudioEntry(
            tmdbId: (raw['id'] as num?)?.toInt(),
            isNetwork: isNetwork,
            name: cName,
            logoUrl: normLogo.isNotEmpty ? normLogo : null,
          ),
        );
      }

      for (final n in networks.take(4)) {
        addStudioMap(n, isNetwork: true);
      }
      for (final c in companies.take(6)) {
        addStudioMap(c, isNetwork: false);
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
        final avatarUrl = pPath.isNotEmpty
            ? FloxPosterArtwork.normalizeImageUrl(pPath, isAvatar: true)
            : '';
        tmdbCastCards.add(
          CastCreditEntry(
            tmdbPersonId: (dMap['id'] as num?)?.toInt(),
            name: dName,
            roleLabel: 'Director',
            isDirector: true,
            avatarUrl: avatarUrl.isNotEmpty ? avatarUrl : null,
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
        final avatarUrl = pPath.isNotEmpty
            ? FloxPosterArtwork.normalizeImageUrl(pPath, isAvatar: true)
            : '';
        tmdbCastCards.add(
          CastCreditEntry(
            tmdbPersonId: (actor['id'] as num?)?.toInt(),
            name: aName,
            roleLabel: character.isNotEmpty
                ? character
                : (isSeries ? 'Series Cast' : 'Featured Cast'),
            isDirector: false,
            avatarUrl: avatarUrl.isNotEmpty ? avatarUrl : null,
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
            final normLogo =
                FloxPosterArtwork.normalizeImageUrl(logo, isAvatar: true);
            if (normLogo.isNotEmpty &&
                !parsedWatchProviders
                    .any((existing) => existing.providerName == pName)) {
              parsedWatchProviders.add(
                WatchProviderEntry(
                  providerName: pName,
                  logoUrl: normLogo,
                  category: catLabel,
                ),
              );
            }
          }
        }

        addGroup('flatrate', 'Subscription');
        addGroup('ads', 'With Ads');
        addGroup('free', 'Free');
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

      final sourceGenreIds = <int>[];
      final rawDetailGenres = detail['genres'];
      if (rawDetailGenres is List) {
        for (final g in rawDetailGenres) {
          if (g is Map) {
            final gid = (g['id'] as num?)?.toInt();
            if (gid != null && gid > 0) sourceGenreIds.add(gid);
          }
        }
      }
      final rawDate =
          (detail[isSeries ? 'first_air_date' : 'release_date'] ?? '')
              .toString()
              .trim();
      final sourceYear =
          rawDate.length >= 4 ? (int.tryParse(rawDate.substring(0, 4)) ?? 0) : 0;
      String? tmdbCert;
      final certPayload = isSeries
          ? detail['content_ratings']
          : detail['release_dates'];
      if (certPayload is Map<String, dynamic>) {
        tmdbCert = isSeries
            ? FloxContentRatingService.parseTvContentRatings(certPayload)
            : FloxContentRatingService.parseMovieReleaseDates(certPayload);
      } else if (certPayload is Map) {
        final casted = Map<String, dynamic>.from(certPayload);
        tmdbCert = isSeries
            ? FloxContentRatingService.parseTvContentRatings(casted)
            : FloxContentRatingService.parseMovieReleaseDates(casted);
      }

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
          unawaited(
            FloxTrailerService.instance.prewarm(
              mediaId: widget.mediaId,
              isTv: isSeries,
              knownYoutubeId: tmdbTrailerKey,
            ),
          );
          _scheduleBackgroundTrailer();
        }
        if (backdropUrl.isEmpty && tmdbBackdrop.isNotEmpty) {
          backdropUrl = FloxPosterArtwork.normalizeImageUrl(
            tmdbBackdrop,
            isBackdrop: true,
          );
        }
        if (lang.isNotEmpty) originalLanguage = lang;
        if (tmdbCert != null && tmdbCert.isNotEmpty) {
          maturityRating = tmdbCert;
        }
        if (parsedCountries.isNotEmpty) {
          productionCountriesText = parsedCountries.take(3).join(', ');
        }
        if (parsedLanguages.isNotEmpty) {
          spokenLanguagesText = parsedLanguages.take(3).join(', ');
        }
        if (parsedCreators.isNotEmpty) creatorsList = parsedCreators;
        if (status.isNotEmpty) productionStatus = status;
        if (parsedWriters.isNotEmpty) writersList = parsedWriters;
        if (isSeries) {
          _resolvedTmdbSeriesId = tmdbId;
          final nextEp = detail['next_episode_to_air'];
          if (nextEp is Map) {
            final nSeason = (nextEp['season_number'] as num?)?.toInt() ?? 0;
            final nEp = (nextEp['episode_number'] as num?)?.toInt() ?? 0;
            final nAir = (nextEp['air_date'] ?? '').toString().trim();
            if (nAir.isNotEmpty && _isFutureAirDate(nAir)) {
              _nextEpisodeAirDate = nAir;
              _nextEpisodeLabel = nSeason > 0 && nEp > 0
                  ? 'S${nSeason.toString().padLeft(2, '0')}E${nEp.toString().padLeft(2, '0')}'
                  : 'Upcoming';
            }
          }
          final rawSeasons = detail['seasons'];
          if (episodesBySeason.isEmpty && rawSeasons is List) {
            for (final rs in rawSeasons) {
              if (rs is! Map) continue;
              final sNum = (rs['season_number'] as num?)?.toInt() ?? 0;
              if (sNum > 0) {
                episodesBySeason.putIfAbsent(sNum, () => <EpisodeEntry>[]);
              }
            }
            if (episodesBySeason.isNotEmpty &&
                !episodesBySeason.containsKey(selectedSeason)) {
              selectedSeason = episodesBySeason.keys.first;
            }
          }
        }
      });
      if (isSeries) {
        unawaited(_fetchTmdbSeasonEpisodes(selectedSeason));
      }
      _tmdbSimilarStarted = true;
      unawaited(
        _loadSimilarTitlesFromTmdb(
          tmdbId: tmdbId,
          isSeries: isSeries,
          sourceGenreIds: sourceGenreIds,
          sourceLanguage: lang.toLowerCase(),
          sourceYear: sourceYear,
          sourceCertification: tmdbCert ?? maturityRating,
        ),
      );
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
        for (final im in itemMatches.take(12)) {
          final rawLi = im.group(1) ?? '';
          final cleaned = _cleanHtmlText(rawLi);
          if (cleaned.length >= 16 &&
              !cleaned.toLowerCase().contains('found this') &&
              !cleaned.toLowerCase().startsWith('edit') &&
              !snippets.contains(cleaned)) {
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
                ? '${snippets.length} scene advisories documented on IMDb Parents Guide.'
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

  Future<String?> _resolveImdbId(String normalizedType) async {
    final existing =
        FloxPlaybackProviderService.normalizeValidImdbId(_resolvedImdbId);
    if (existing != null) {
      return existing;
    }
    final resolved = await FloxPlaybackProviderService.resolveImdbId(
      mediaId: widget.mediaId,
      title: title,
      mediaType: normalizedType,
      releaseYear: _resolveDisplayYear(),
      season: selectedEpisode?.season ??
          (normalizedType == 'series' ? selectedSeason : null),
      episode: selectedEpisode?.episode ??
          (normalizedType == 'series' ? 1 : null),
    );
    final validResolved =
        FloxPlaybackProviderService.normalizeValidImdbId(resolved);
    if (validResolved != null) {
      _resolvedImdbId = validResolved;
      return validResolved;
    }
    return null;
  }

  DateTime? _parseIsoDateOnly(String raw) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(raw.trim());
    if (m == null) return null;
    final y = int.tryParse(m.group(1)!) ?? 0;
    final mo = int.tryParse(m.group(2)!) ?? 0;
    final d = int.tryParse(m.group(3)!) ?? 0;
    if (y <= 0 || mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    return DateTime(y, mo, d);
  }

  bool _isFutureAirDate(String raw) {
    final dt = _parseIsoDateOnly(raw);
    if (dt == null) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return dt.isAfter(today);
  }

  String _formatReleaseDate(String raw, {bool includeRelative = false}) {
    final dt = _parseIsoDateOnly(raw);
    if (dt == null) return raw.trim();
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
    final base = '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
    if (!includeRelative) return base;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = dt.difference(today).inDays;
    if (days == 1) return '$base (Tomorrow)';
    if (days > 1 && days <= 14) return '$base (in $days days)';
    return base;
  }

  Future<void> loadFullMetadataAndAddonStreams() async {
    final normalizedType =
        FloxPlaybackProviderService.normalizeMediaType(widget.mediaType);
    final effectiveImdb = await _resolveImdbId(normalizedType);
    final metaLookupId = effectiveImdb ?? widget.mediaId;

    // Kick off movie stream aggregation immediately in parallel with metadata
    // enrichment instead of blocking behind IMDb HTML scrapes and TMDB calls.
    if (normalizedType == 'movie' && !_hasStartedInitialStreamQuery) {
      unawaited(queryInstalledStreamAddons());
    }

    Future<void> enrichmentFuture = Future<void>.value();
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
        retryOnAuthFailure: false,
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
                thumbnail: (rawEp['thumbnail'] ?? '').toString(),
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
              if (foundTrailerId != null && foundTrailerId.isNotEmpty) {
                unawaited(
                  FloxTrailerService.instance.prewarm(
                    mediaId: widget.mediaId,
                    isTv: normalizedType == 'series',
                    knownYoutubeId: foundTrailerId,
                  ),
                );
                _scheduleBackgroundTrailer();
              }
              episodesBySeason = seasonMap;
              if (seasonMap.isNotEmpty) {
                selectedSeason = seasonMap.keys.first;
                selectedEpisode = seasonMap[selectedSeason]?.first;
              }
              isLoadingMeta = false;
            });
          }

          final targetImdb = effectiveImdb ??
              FloxPlaybackProviderService.normalizeNumericTmdbId(
                widget.mediaId,
              ) ??
              widget.mediaId;
          enrichmentFuture = Future.wait([
            _enrichWithTmdb(
              imdbId: targetImdb,
              isSeries: normalizedType == 'series',
            ),
            if (FloxPlaybackProviderService.isValidImdbId(targetImdb))
              _enrichFromImdbPages(targetImdb),
          ]);
        }
      } else if (FloxPlaybackProviderService.isValidImdbId(effectiveImdb) ||
          FloxPlaybackProviderService.normalizeNumericTmdbId(widget.mediaId) !=
              null) {
        final targetId = effectiveImdb ??
            FloxPlaybackProviderService.normalizeNumericTmdbId(
              widget.mediaId,
            ) ??
            widget.mediaId.trim();
        if (mounted) setState(() => isLoadingMeta = false);
        enrichmentFuture = Future.wait([
          _enrichWithTmdb(
            imdbId: targetId,
            isSeries: normalizedType == 'series',
          ),
          if (FloxPlaybackProviderService.isValidImdbId(targetId))
            _enrichFromImdbPages(targetId),
        ]);
      } else {
        if (mounted) setState(() => isLoadingMeta = false);
      }
    } catch (_) {
      if (mounted) setState(() => isLoadingMeta = false);
    }

    await Future.wait([
      if (!_hasStartedInitialStreamQuery) queryInstalledStreamAddons(),
      _fetchExternalSubtitles(normalizedType: normalizedType),
      enrichmentFuture,
    ]);
    if (!_tmdbSimilarStarted && mounted) {
      unawaited(
        _loadSimilarTitles(
          mediaType: normalizedType,
          genres: genresList,
        ),
      );
    }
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

  static final Map<String, List<SimilarTitleEntry>> _similarTmdbCache = {};

  static const Map<int, String> _tmdbGenreLabels = {
    28: 'Action',
    12: 'Adventure',
    16: 'Animation',
    35: 'Comedy',
    80: 'Crime',
    99: 'Documentary',
    18: 'Drama',
    10751: 'Family',
    14: 'Fantasy',
    36: 'History',
    27: 'Horror',
    10402: 'Music',
    9648: 'Mystery',
    10749: 'Romance',
    878: 'Sci-Fi',
    53: 'Thriller',
    10752: 'War',
    37: 'Western',
    10759: 'Action & Adventure',
    10762: 'Kids',
    10763: 'News',
    10764: 'Reality',
    10765: 'Sci-Fi & Fantasy',
    10766: 'Soap',
    10767: 'Talk',
    10768: 'War & Politics',
  };

  static int _maturityTierRank(String rawCert) {
    final c = FloxContentRatingService.normalizeCertification(rawCert) ?? '';
    if (c.isEmpty) return 0;
    const kids = {'G', 'TV-Y', 'TV-G', 'U', 'ALL', 'KIDS', 'AL', '0', 'TP'};
    if (kids.contains(c)) return 1;
    const pg = {'PG', 'TV-Y7', 'TV-Y7-FV', 'TV-PG', 'UA 7+', '7+', '7', '6'};
    if (pg.contains(c)) return 2;
    const teen = {
      'PG-13',
      'TV-14',
      'UA 13+',
      'UA 16+',
      'UA',
      '12',
      '12A',
      '13',
      '13+',
      '14',
      '15',
      '16',
      '16+',
    };
    if (teen.contains(c)) return 3;
    const mature = {
      'R',
      'TV-MA',
      'NC-17',
      'A',
      '18',
      '18+',
      '21',
      '21+',
      'X',
      'XXX',
      'MA15+',
      'R18+',
      'ADULT',
    };
    if (mature.contains(c)) return 4;
    if (c.contains('18') ||
        c.contains('21') ||
        c.contains('MA') ||
        c.contains('NC-17')) {
      return 4;
    }
    if (c.contains('16') ||
        c.contains('14') ||
        c.contains('13') ||
        c.contains('12') ||
        c.contains('15')) {
      return 3;
    }
    if (c.contains('7') || c.contains('PG')) return 2;
    return 0;
  }

  Future<List<Map<String, dynamic>>> _fetchTmdbSimilarPool(
    String path, {
    required Map<String, String> queryParameters,
    required String apiKey,
  }) async {
    try {
      final req = FloxIptvIngestionService.buildTmdbRequest(
        path,
        queryParameters: queryParameters,
        apiKeyOrToken: apiKey,
      );
      final res = await FloxIptvIngestionService.resilientGet(
        req.uri.toString(),
        extraHeaders: req.headers,
        timeout: const Duration(seconds: 4),
      );
      if (res.statusCode != 200) return const [];
      final dec = jsonDecode(res.body);
      if (dec is! Map<String, dynamic>) return const [];
      final results = dec['results'];
      if (results is! List) return const [];
      return results
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  List<SimilarTitleEntry> _buildRankedSimilarEntries({
    required List<
        ({
          Map<String, dynamic> raw,
          List<int> candGenres,
          int candYear,
          int preScore,
          double voteAvg,
          double pop,
        })> candidates,
    required Map<int, String?> certById,
    required bool isSeries,
    required int sourceTier,
    required ParentalControlService parental,
  }) {
    final scored =
        <({SimilarTitleEntry entry, int score, double voteAvg, double pop})>[];

    for (final item in candidates) {
      final raw = item.raw;
      final candId = (raw['id'] as num).toInt();
      final cert = certById[candId];

      int totalScore = item.preScore;
      if (cert != null && cert.isNotEmpty) {
        if (parental.isRatingBlocked(cert)) continue;
        final candTier = _maturityTierRank(cert);
        if (sourceTier > 0 && candTier > 0) {
          if ((sourceTier - candTier).abs() >= 2) continue;
          if (candTier == sourceTier) totalScore += 4;
        }
      }

      final candTitle = (raw['title'] ??
              raw['name'] ??
              raw['original_title'] ??
              raw['original_name'] ??
              'Untitled')
          .toString()
          .trim();
      final overview =
          (raw['overview'] ?? 'No synopsis available.').toString().trim();
      final gLabels = item.candGenres
          .map((gid) => _tmdbGenreLabels[gid])
          .whereType<String>()
          .take(2)
          .join(' • ');
      final simMeta = [
        isSeries ? 'Series' : 'Movie',
        if (gLabels.isNotEmpty) gLabels,
        if (item.candYear > 0) '${item.candYear}',
      ].join(' • ');
      final bPath = (raw['backdrop_path'] ?? '').toString().trim();
      final pPath = (raw['poster_path'] ?? '').toString().trim();
      final imgUrl = bPath.isNotEmpty
          ? FloxPosterArtwork.normalizeImageUrl(bPath, isBackdrop: true)
          : (pPath.isNotEmpty
              ? FloxPosterArtwork.normalizeImageUrl(pPath, isBackdrop: false)
              : '');

      scored.add((
        entry: SimilarTitleEntry(
          id: 'tmdb:$candId',
          mediaType: isSeries ? 'series' : 'movie',
          title: candTitle,
          rating: item.voteAvg > 0 ? item.voteAvg.toStringAsFixed(1) : '',
          meta: simMeta,
          synopsis: overview.isNotEmpty ? overview : 'No synopsis available.',
          backdropUrl: imgUrl,
          maturityRating: cert ?? '',
          isRestricted: false,
        ),
        score: totalScore,
        voteAvg: item.voteAvg,
        pop: item.pop,
      ));
    }

    scored.sort((a, b) {
      final cmpScore = b.score.compareTo(a.score);
      if (cmpScore != 0) return cmpScore;
      final cmpVote = b.voteAvg.compareTo(a.voteAvg);
      if (cmpVote != 0) return cmpVote;
      return b.pop.compareTo(a.pop);
    });

    return scored.take(10).map((e) => e.entry).toList(growable: false);
  }

  Future<void> _enrichSimilarRatingsInBackground({
    required List<
        ({
          Map<String, dynamic> raw,
          List<int> candGenres,
          int candYear,
          int preScore,
          double voteAvg,
          double pop,
        })> candidates,
    required Map<int, String?> certById,
    required bool isSeries,
    required int sourceTier,
    required String cacheKey,
    required ParentalControlService parental,
  }) async {
    final pendingIds = <int>[];
    for (final c in candidates.take(16)) {
      final id = (c.raw['id'] as num).toInt();
      if (!certById.containsKey(id) || (certById[id] ?? '').isEmpty) {
        pendingIds.add(id);
      }
    }
    if (pendingIds.isEmpty) return;

    final deadline = DateTime.now().add(const Duration(seconds: 8));

    for (int i = 0; i < pendingIds.length; i += 4) {
      if (!mounted || DateTime.now().isAfter(deadline)) break;
      final batch = pendingIds.skip(i).take(4).toList();
      final results = await Future.wait(
        batch.map(
          (id) => FloxContentRatingService.instance
              .resolveRating('$id', isTv: isSeries)
              .timeout(const Duration(seconds: 5), onTimeout: () => null)
              .catchError((_) => null),
        ),
      );
      bool batchUpdated = false;
      for (int j = 0; j < batch.length; j++) {
        final cert = results[j];
        if (cert != null && cert.isNotEmpty) {
          certById[batch[j]] = cert;
          batchUpdated = true;
        }
      }
      if (!mounted || !batchUpdated) continue;
      final refined = _buildRankedSimilarEntries(
        candidates: candidates,
        certById: certById,
        isSeries: isSeries,
        sourceTier: sourceTier,
        parental: parental,
      );
      if (refined.isNotEmpty) {
        _similarTmdbCache[cacheKey] = refined;
      }
      if (mounted) {
        setState(() {
          similarTitles = refined;
        });
      }
    }
  }

  Future<void> _loadSimilarTitlesFromTmdb({
    required String tmdbId,
    required bool isSeries,
    required List<int> sourceGenreIds,
    required String sourceLanguage,
    required int sourceYear,
    required String sourceCertification,
  }) async {
    final apiKey = FloxSettingsStore.tmdbApiKey.trim();
    if (apiKey.isEmpty) {
      await _loadSimilarTitles(
        mediaType: isSeries ? 'series' : 'movie',
        genres: genresList,
      );
      return;
    }

    final tmdbType = isSeries ? 'tv' : 'movie';
    final parental = ParentalControlService.instance;
    final cacheKey =
        '${tmdbType}_${tmdbId}_${parental.isAdultUnlocked}_${parental.effectiveMaxRating}';
    final cached = _similarTmdbCache[cacheKey];
    if (cached != null && cached.isNotEmpty) {
      if (mounted) {
        setState(() {
          similarTitles = cached;
          isLoadingSimilar = false;
        });
      }
      return;
    }

    if (mounted) setState(() => isLoadingSimilar = true);

    bool fellBackToCinemeta = false;
    try {
      await (() async {
        final sourceIdInt = int.tryParse(tmdbId) ?? -1;
        final sourceGenreSet = sourceGenreIds.toSet();
        final sourceTier = _maturityTierRank(sourceCertification);
        final baseParams = parental.enforceTmdbDiscoverParams(
          const {'page': '1'},
          isDiscoverEndpoint: false,
          isTv: isSeries,
        );

        final responses = await Future.wait([
          _fetchTmdbSimilarPool(
            '/3/$tmdbType/$tmdbId/recommendations',
            queryParameters: baseParams,
            apiKey: apiKey,
          ),
          _fetchTmdbSimilarPool(
            '/3/$tmdbType/$tmdbId/similar',
            queryParameters: baseParams,
            apiKey: apiKey,
          ),
        ]);

        final Map<int, Map<String, dynamic>> deduped = {};

        void absorb(List<Map<String, dynamic>> items) {
          for (final raw in items) {
            final candId = (raw['id'] as num?)?.toInt();
            if (candId == null || candId <= 0 || candId == sourceIdInt) {
              continue;
            }
            final rawMediaType =
                (raw['media_type'] ?? '').toString().trim().toLowerCase();
            if (rawMediaType.isNotEmpty && rawMediaType != tmdbType) continue;
            if (deduped.containsKey(candId)) continue;
            if (parental.isAdultTmdbItem(raw)) continue;

            final candTitle = (raw['title'] ??
                    raw['name'] ??
                    raw['original_title'] ??
                    raw['original_name'] ??
                    '')
                .toString()
                .trim();
            final overview = (raw['overview'] ?? '').toString().trim();
            if (candTitle.isEmpty) continue;
            if (_isRestrictedText(candTitle) || _isRestrictedText(overview)) {
              continue;
            }

            final candGenres = ((raw['genre_ids'] as List?) ?? const [])
                .map((g) =>
                    g is num ? g.toInt() : int.tryParse(g.toString()) ?? 0)
                .where((g) => g > 0)
                .toList();
            if (sourceGenreSet.isNotEmpty) {
              final overlap = candGenres.where(sourceGenreSet.contains).length;
              if (overlap == 0) continue;
            }
            if (parental.shouldHideItem(
              title: candTitle,
              genres: candGenres
                  .map((gid) => _tmdbGenreLabels[gid])
                  .whereType<String>(),
            )) {
              continue;
            }
            deduped[candId] = raw;
          }
        }

        absorb(responses[0]);
        absorb(responses[1]);

        if (deduped.length < 8) {
          final discoverParams = parental.enforceTmdbDiscoverParams(
            {
              'sort_by': 'popularity.desc',
              'page': '1',
              if (sourceGenreIds.isNotEmpty)
                'with_genres': sourceGenreIds.take(2).join(','),
              if (sourceLanguage.isNotEmpty)
                'with_original_language': sourceLanguage,
            },
            isDiscoverEndpoint: true,
            isTv: isSeries,
          );
          final discovered = await _fetchTmdbSimilarPool(
            '/3/discover/$tmdbType',
            queryParameters: discoverParams,
            apiKey: apiKey,
          );
          absorb(discovered);

          if (deduped.length < 8 && sourceLanguage.isNotEmpty) {
            final relaxedParams = parental.enforceTmdbDiscoverParams(
              {
                'sort_by': 'popularity.desc',
                'page': '1',
                if (sourceGenreIds.isNotEmpty)
                  'with_genres': sourceGenreIds.take(2).join(','),
              },
              isDiscoverEndpoint: true,
              isTv: isSeries,
            );
            final relaxed = await _fetchTmdbSimilarPool(
              '/3/discover/$tmdbType',
              queryParameters: relaxedParams,
              apiKey: apiKey,
            );
            absorb(relaxed);
          }
        }

        if (deduped.isEmpty) {
          fellBackToCinemeta = true;
          await _loadSimilarTitles(
            mediaType: isSeries ? 'series' : 'movie',
            genres: genresList,
          );
          return;
        }

        final preScored = deduped.values.map((raw) {
          final candGenres = ((raw['genre_ids'] as List?) ?? const [])
              .map(
                  (g) => g is num ? g.toInt() : int.tryParse(g.toString()) ?? 0)
              .where((g) => g > 0)
              .toList();
          final overlap = sourceGenreSet.isEmpty
              ? 0
              : candGenres.where(sourceGenreSet.contains).length;
          final candLang =
              (raw['original_language'] ?? '').toString().trim().toLowerCase();
          final rawDate =
              (raw[isSeries ? 'first_air_date' : 'release_date'] ?? '')
                  .toString()
                  .trim();
          final candYear = rawDate.length >= 4
              ? (int.tryParse(rawDate.substring(0, 4)) ?? 0)
              : 0;
          int preScore = overlap * 3;
          if (sourceLanguage.isNotEmpty && candLang == sourceLanguage) {
            preScore += 2;
          }
          if (sourceYear > 0 &&
              candYear > 0 &&
              (candYear - sourceYear).abs() <= 8) {
            preScore += 1;
          }
          final voteAvg = (raw['vote_average'] as num?)?.toDouble() ?? 0.0;
          final pop = (raw['popularity'] as num?)?.toDouble() ?? 0.0;
          return (
            raw: raw,
            candGenres: candGenres,
            candYear: candYear,
            preScore: preScore,
            voteAvg: voteAvg,
            pop: pop,
          );
        }).toList()
          ..sort((a, b) {
            final cmpScore = b.preScore.compareTo(a.preScore);
            if (cmpScore != 0) return cmpScore;
            final cmpVote = b.voteAvg.compareTo(a.voteAvg);
            if (cmpVote != 0) return cmpVote;
            return b.pop.compareTo(a.pop);
          });

        final topCandidates = preScored.take(20).toList();
        final Map<int, String?> certById = {};
        for (final c in topCandidates) {
          final id = (c.raw['id'] as num).toInt();
          final cachedCert = FloxContentRatingService.instance
              .getCachedSync('$id', isTv: isSeries);
          if (cachedCert != null && cachedCert.isNotEmpty) {
            certById[id] = cachedCert;
          }
        }

        // Phase 1: Render immediately using fast local scoring + cached certs.
        final initialEntries = _buildRankedSimilarEntries(
          candidates: topCandidates,
          certById: certById,
          isSeries: isSeries,
          sourceTier: sourceTier,
          parental: parental,
        );

        if (initialEntries.isNotEmpty) {
          _similarTmdbCache[cacheKey] = initialEntries;
        }
        if (mounted) {
          setState(() {
            similarTitles = initialEntries;
            isLoadingSimilar = false;
          });
        }

        // Phase 2: Enrich missing maturity badges & refine order in background.
        unawaited(
          _enrichSimilarRatingsInBackground(
            candidates: topCandidates,
            certById: certById,
            isSeries: isSeries,
            sourceTier: sourceTier,
            cacheKey: cacheKey,
            parental: parental,
          ),
        );
      })().timeout(const Duration(seconds: 6));
    } catch (_) {
      if (!fellBackToCinemeta && similarTitles.isEmpty) {
        await _loadSimilarTitles(
          mediaType: isSeries ? 'series' : 'movie',
          genres: genresList,
        );
      }
    } finally {
      if (mounted && isLoadingSimilar) {
        setState(() => isLoadingSimilar = false);
      }
    }
  }

  Future<void> _loadSimilarTitles({
    required String mediaType,
    required List<String> genres,
  }) async {
    if (mounted) setState(() => isLoadingSimilar = true);
    try {
      final sourceGenresLower =
          genres.map((g) => g.trim().toLowerCase()).where((g) => g.isNotEmpty).toSet();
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
        final parental = ParentalControlService.instance;

        final scored = <({SimilarTitleEntry entry, int overlap, double ratingVal})>[];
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

          if ((!_canAccessRestricted && restricted) ||
              parental.shouldHideItem(
                isAdult: restricted,
                title: name,
                genres: simGenres,
              )) {
            continue;
          }

          final overlap = sourceGenresLower.isEmpty
              ? 0
              : simGenres
                  .where((g) => sourceGenresLower.contains(g.trim().toLowerCase()))
                  .length;
          if (sourceGenresLower.isNotEmpty && overlap == 0) continue;

          final year = (raw['releaseInfo'] ?? '').toString();
          final gLabel = simGenres.take(2).join(' • ');
          final simMeta = [
            mediaType == 'series' ? 'Series' : 'Movie',
            if (gLabel.isNotEmpty) gLabel,
            if (year.isNotEmpty) year,
          ].join(' • ');
          final ratingStr = (raw['imdbRating'] ?? '').toString();
          final ratingVal = double.tryParse(ratingStr) ?? 0.0;

          scored.add((
            entry: SimilarTitleEntry(
              id: id,
              mediaType: mediaType,
              title: name,
              rating: ratingStr,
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
            overlap: overlap,
            ratingVal: ratingVal,
          ));
        }

        scored.sort((a, b) {
          final cmp = b.overlap.compareTo(a.overlap);
          if (cmp != 0) return cmp;
          return b.ratingVal.compareTo(a.ratingVal);
        });

        final candidates =
            scored.take(10).map((e) => e.entry).toList(growable: false);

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
    if (!mounted) return;
    await _stopBackgroundTrailer();
    if (!mounted) return;
    final isTv =
        FloxPlaybackProviderService.normalizeMediaType(widget.mediaType) ==
            'series';
    await FloxTrailerLauncher.play(
      context,
      mediaId: widget.mediaId,
      isTv: isTv,
      title: title,
      knownYoutubeId: trailerYoutubeId,
      muted: false,
    );
    if (mounted) {
      setState(() => _trailerPlaying = false);
    }
  }

  ResolvedStreamOption _mapUnifiedCandidate(FloxUnifiedStreamCandidate c) =>
      ResolvedStreamOption.fromUnifiedCandidate(c);

  Future<void> queryInstalledStreamAddons() async {
    _hasStartedInitialStreamQuery = true;
    final token = ++_streamQueryToken;

    if (mounted) {
      setState(() {
        isLoadingStreams = true;
        resolvedStreams = [];
      });
      _streamsLoadingNotifier.value = true;
      _streamsNotifier.value = [];
      _providerStatusesNotifier.value = [];
      final tmdbNum =
          FloxPlaybackProviderService.normalizeNumericTmdbId(widget.mediaId) ??
              'n/a';
      _diagnosticTraceNotifier.value =
          'TMDB: $tmdbNum | IMDb: resolving... | Addons loaded: ...';
      _streamStatusNotifier.value =
          'Reloading profile sources & resolving IMDb / TMDB ID...';
    }

    await FloxProfileStorage.reloadConnectionsAndAddonsOnly();
    if (!mounted || token != _streamQueryToken) return;

    final normalizedType =
        FloxPlaybackProviderService.normalizeMediaType(widget.mediaType);
    final imdbId = await _resolveImdbId(normalizedType);
    if (!mounted || token != _streamQueryToken) return;

    final tmdbDisplay =
        FloxPlaybackProviderService.normalizeNumericTmdbId(widget.mediaId) ??
            'n/a';
    final idsDiag = 'TMDB: $tmdbDisplay | IMDb: ${imdbId ?? 'NONE'}';
    final activeConnLabels = <String>[
      for (final conn in FloxSettingsStore.connections)
        if (conn.isConnected ||
            conn.apiKey.trim().isNotEmpty ||
            conn.serverUrl.trim().isNotEmpty ||
            conn.username.trim().isNotEmpty)
          (conn.badgeCode.trim().isNotEmpty ? conn.badgeCode.trim() : conn.name),
    ];
    final activeStreamAddonsCount = [
      ...AddonsRegistry.sharedStremioAddons,
      ...AddonsRegistry.sharedTorrentEngines,
      ...AddonsRegistry.sharedCloudStreamRepos,
    ].where((a) => a.isEnabled && a.providesStreams).length;
    final countsDiag =
        'Connections: ${activeConnLabels.isNotEmpty ? activeConnLabels.join('/') : 'none'} • Active Providers: $activeStreamAddonsCount';

    if (mounted && token == _streamQueryToken) {
      _diagnosticTraceNotifier.value =
          '$idsDiag | Addons loaded: $activeStreamAddonsCount';
      _streamStatusNotifier.value =
          '$idsDiag • $countsDiag • Querying providers in parallel...';
    }

    final List<String> diagnostics = [];
    if (imdbId == null) {
      diagnostics.add(
        'No IMDb ID (tt...) found for "$title" (${FloxPlaybackProviderService.lastImdbResolutionTrace})',
      );
    }

    try {
      final finalCandidates = await FloxPlaybackProviderService
          .discoverUnifiedMultiSourceStreams(
        title: title,
        mediaType: normalizedType,
        mediaId: widget.mediaId,
        imdbId: imdbId,
        releaseYear: _resolveDisplayYear(),
        season: selectedEpisode?.season ?? (normalizedType == 'series' ? selectedSeason : null),
        episode: selectedEpisode?.episode ?? (normalizedType == 'series' ? 1 : null),
        onDiagnosticTrace: (traceLine) {
          if (!mounted || token != _streamQueryToken) return;
          _diagnosticTraceNotifier.value = traceLine;
        },
        onProvidersQueued: (providerNames) {
          if (!mounted || token != _streamQueryToken) return;
          _providerStatusesNotifier.value = [
            for (final name in providerNames)
              FloxProviderSourceStatus(name: name, isLoading: true),
          ];
        },
        onProgress: (partial) {
          if (!mounted || token != _streamQueryToken) return;
          final mapped = partial.map(_mapUnifiedCandidate).toList();
          _streamsNotifier.value = mapped;
          setState(() {
            resolvedStreams = mapped;
          });
        },
        onProviderResult: (providerName, count, error) {
          if (!mounted || token != _streamQueryToken) return;
          final errLower = (error ?? '').toLowerCase();
          if (error != null &&
              error.trim().isNotEmpty &&
              !errLower.contains('404') &&
              !errLower.contains('not found')) {
            diagnostics.add('$providerName: $error');
          }
          final current = List<FloxProviderSourceStatus>.from(
            _providerStatusesNotifier.value,
          );
          final idx = current.indexWhere((e) => e.name == providerName);
          final updated = FloxProviderSourceStatus(
            name: providerName,
            isLoading: false,
            count: count,
            error: error,
          );
          if (idx >= 0) {
            current[idx] = updated;
          } else {
            current.add(updated);
          }
          _providerStatusesNotifier.value = current;
          _streamStatusNotifier.value =
              'Streaming results (${_streamsNotifier.value.length} found) • $idsDiag\n$countsDiag';
        },
      );

      if (!mounted || token != _streamQueryToken) return;

      final mappedFinal = finalCandidates.map(_mapUnifiedCandidate).toList();
      if (finalCandidates.isNotEmpty &&
          finalCandidates.first.subtitles.isNotEmpty) {
        final mergedSubs = <String>{
          ...fetchedExternalSubtitles,
          ...finalCandidates.first.subtitles,
        }.toList();
        fetchedExternalSubtitles = mergedSubs;
      }

      final finishedStatuses = <FloxProviderSourceStatus>[
        for (final p in _providerStatusesNotifier.value)
          p.isLoading
              ? p.copyWith(
                  isLoading: false,
                  count: mappedFinal
                      .where((s) => s.providerName == p.name)
                      .length,
                )
              : p,
      ];
      for (final s in mappedFinal) {
        if (!finishedStatuses.any((p) => p.name == s.providerName)) {
          finishedStatuses.add(
            FloxProviderSourceStatus(
              name: s.providerName,
              isLoading: false,
              count: mappedFinal
                  .where((m) => m.providerName == s.providerName)
                  .length,
            ),
          );
        }
      }
      _providerStatusesNotifier.value = finishedStatuses;

      setState(() {
        isLoadingStreams = false;
        resolvedStreams = mappedFinal;
      });
      _streamsLoadingNotifier.value = false;
      _streamsNotifier.value = mappedFinal;
      if (mappedFinal.isEmpty) {
        final futureAir = selectedEpisode != null &&
            _isFutureAirDate(selectedEpisode!.released);
        if (futureAir) {
          final relLabel = _formatReleaseDate(
            selectedEpisode!.released,
            includeRelative: true,
          );
          _streamStatusNotifier.value =
              'Releases $relLabel — streams appear after broadcast.';
        } else {
          final errPart = diagnostics.isNotEmpty
              ? diagnostics.take(3).join(' • ')
              : 'No playable streams returned by enabled providers.';
          _streamStatusNotifier.value = '$idsDiag\n$countsDiag\n$errPart';
        }
      } else {
        final notePart = diagnostics.isNotEmpty
            ? ' • Notes: ${diagnostics.take(2).join(', ')}'
            : '';
        _streamStatusNotifier.value =
            'Loaded ${mappedFinal.length} streams • $idsDiag\n$countsDiag$notePart';
      }
    } catch (e) {
      debugPrint('[StreamAggregator] Fatal error: $e');
      if (!mounted || token != _streamQueryToken) return;
      _providerStatusesNotifier.value = [
        for (final p in _providerStatusesNotifier.value)
          p.isLoading ? p.copyWith(isLoading: false) : p,
      ];
      setState(() {
        isLoadingStreams = false;
      });
      _streamsLoadingNotifier.value = false;
      _streamStatusNotifier.value =
          '$idsDiag\n$countsDiag\nStream query error: $e';
    }
  }

  String _resolveDisplayYear() {
    if (releaseYearText.trim().isNotEmpty) return releaseYearText.trim();
    final m = RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(metaLine);
    return m?.group(1) ?? '';
  }

  void openChooseSourceScreen() {
    if (!isLoadingStreams && resolvedStreams.isEmpty) {
      unawaited(queryInstalledStreamAddons());
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => FloxChooseSourceScreen(
          title: title,
          releaseYear: _resolveDisplayYear(),
          metaLine: metaLine,
          backdropUrl: backdropUrl,
          episodeLabel: selectedEpisode != null
              ? sanitizeFloxDisplayText(
                  'S${selectedEpisode!.season}E${selectedEpisode!.episode} • ${selectedEpisode!.title}',
                )
              : null,
          streams: resolvedStreams,
          streamsListenable: _streamsNotifier,
          loadingListenable: _streamsLoadingNotifier,
          statusListenable: _streamStatusNotifier,
          diagnosticTraceListenable: _diagnosticTraceNotifier,
          providerStatusesListenable: _providerStatusesNotifier,
          isLoading: isLoadingStreams,
          pinnedStream: pinnedStream,
          externalSubtitles: fetchedExternalSubtitles,
          onSelectStream: (stream) => playInFloxPlayer(stream),
          onChoosePlayer: (stream) => playInFloxPlayer(stream),
          onPinStream: (stream) {
            setState(() => pinnedStream = stream);
          },
          onRefresh: () {
            unawaited(queryInstalledStreamAddons());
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
                    'Add to OmiaTV Rotation',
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
                        content: Text('Added "$title" to OmiaTV rotation!'),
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
        inlineSubtitles: stream.inlineSubtitles,
        filename: stream.filename,
        httpHeaders: resolved.headers,
      );
    }
    return null;
  }

  Future<void> _handleSmartPlayback({ResolvedStreamOption? preferred}) async {
    final List<ResolvedStreamOption> directCandidates = [
      if (preferred != null && !preferred.needsDebridResolution) preferred,
      ...resolvedStreams.where(
        (s) => !s.needsDebridResolution,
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
    await _stopBackgroundTrailer();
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
        FloxPlaybackProviderService.normalizeMediaType(widget.mediaType);
    final targetId = normalizedType == 'series'
        ? (selectedEpisode?.id ?? '${widget.mediaId}:1:1')
        : widget.mediaId;
    final epSuffix = selectedEpisode != null
        ? ' • S${selectedEpisode!.season}E${selectedEpisode!.episode}: ${selectedEpisode!.title}'
        : '';

    final subSummary = fetchedExternalSubtitles.isNotEmpty
        ? 'External Subs (${fetchedExternalSubtitles.length}): ${fetchedExternalSubtitles.take(5).map((e) => e.split(':').first).join(', ')}'
        : null;

    final List<FloxPlayerEpisodeItem> epQueue = <FloxPlayerEpisodeItem>[];
    int initEpIdx = 0;
    if (normalizedType == 'series' && episodesBySeason.isNotEmpty) {
      final sortedSeasons = episodesBySeason.keys.toList()..sort();
      for (final sNum in sortedSeasons) {
        final eps = List<EpisodeEntry>.from(episodesBySeason[sNum] ?? const [])
          ..sort((a, b) => a.episode.compareTo(b.episode));
        for (final ep in eps) {
          if (selectedEpisode != null &&
              ep.season == selectedEpisode!.season &&
              ep.episode == selectedEpisode!.episode) {
            initEpIdx = epQueue.length;
          }
          epQueue.add(
            FloxPlayerEpisodeItem(
              historyId: ep.id,
              title: '$title • S${ep.season}E${ep.episode}: ${ep.title}',
              streamUrl: '',
              seasonNum: ep.season,
              episodeNum: ep.episode,
            ),
          );
        }
      }
    }

    final activeResolved = resolved;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => FloxPlayerScreen(
          title: '$title$epSuffix',
          subtitle:
              '${activeResolved.addonName} • ${activeResolved.qualityBadges.join(' • ')}',
          streamUrl: activeResolved.url,
          fallbackStreamUrl: activeResolved.fallbackUrl,
          fallbackHttpHeaders: activeResolved.httpHeaders,
          sources: playerSources,
          mediaId: targetId,
          imdbId: _resolvedImdbId ?? '',
          mediaType: normalizedType,
          historyParentId: widget.mediaId,
          seasonNumber: selectedEpisode?.season ?? 0,
          episodeNumber: selectedEpisode?.episode ?? 0,
          externalSubtitles: fetchedExternalSubtitles,
          episodeQueue: epQueue,
          initialQueueIndex: initEpIdx,
          initialProviderId: activeResolved.providerName,
          initialQuality: activeResolved.qualityBadges.join(' '),
          initialFilterSnapshot: {
            'provider': activeResolved.providerName,
            'quality': activeResolved.qualityBadges,
          },
          httpHeaders: activeResolved.httpHeaders,
          guideSummary: subSummary,
        ),
      ),
    ).then((_) {
      if (mounted) unawaited(_loadResumeContext());
    });
  }

  void showPlayerChoiceSheet(ResolvedStreamOption stream) {
    playInFloxPlayer(stream);
  }

  Future<void> _openSettingsScreen() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const FloxSettingsScreen()),
    );
    if (!mounted) return;
    setState(() {});
    unawaited(queryInstalledStreamAddons());
    await _enrichWithTmdb(
      imdbId: widget.mediaId,
      isSeries:
          FloxPlaybackProviderService.normalizeMediaType(widget.mediaType) ==
              'series',
    );
  }

  static final Map<String, TmdbActorProfile> _actorProfileCache = {};

  Future<TmdbActorProfile?> _fetchActorProfile(CastCreditEntry person) async {
    final idKey = person.tmdbPersonId != null && person.tmdbPersonId! > 0
        ? 'id:${person.tmdbPersonId}'
        : null;
    final nameKey = 'name:${person.name.trim().toLowerCase()}';
    if (idKey != null && _actorProfileCache.containsKey(idKey)) {
      return _actorProfileCache[idKey];
    }
    if (_actorProfileCache.containsKey(nameKey)) {
      return _actorProfileCache[nameKey];
    }

    final apiKey = FloxSettingsStore.tmdbApiKey.trim();
    if (apiKey.isEmpty) return null;

    try {
      int? personId = person.tmdbPersonId;
      if (personId == null || personId <= 0) {
        final searchUri = Uri.https(
          'api.themoviedb.org',
          '/3/search/person',
          {
            'api_key': apiKey,
            'query': person.name.trim(),
            'include_adult':
                ParentalControlService.instance.isAdultUnlocked.toString(),
          },
        );
        final searchRes =
            await http.get(searchUri).timeout(const Duration(seconds: 8));
        if (searchRes.statusCode == 200) {
          final searchJson = jsonDecode(searchRes.body);
          final results = (searchJson is Map ? searchJson['results'] : null)
                  as List? ??
              const [];
          if (results.isNotEmpty && results.first is Map) {
            personId = (results.first['id'] as num?)?.toInt();
          }
        }
      }
      if (personId == null || personId <= 0) return null;

      final detailUri = Uri.https(
        'api.themoviedb.org',
        '/3/person/$personId',
        {
          'api_key': apiKey,
          'append_to_response': 'combined_credits',
        },
      );
      final res =
          await http.get(detailUri).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      final data = jsonDecode(res.body);
      if (data is! Map) return null;

      final pPath = (data['profile_path'] ?? '').toString().trim();
      final bio = (data['biography'] ?? '').toString().trim();
      final birthday = (data['birthday'] ?? '').toString().trim();
      final birthPlace = (data['place_of_birth'] ?? '').toString().trim();
      final adultUnlocked = ParentalControlService.instance.isAdultUnlocked;

      final combinedCredits =
          (data['combined_credits'] as Map?) ?? const <String, dynamic>{};
      final rawCast = (combinedCredits['cast'] as List?) ?? const [];

      final seenKeys = <String>{};
      final movies = <TmdbPersonCreditItem>[];
      final series = <TmdbPersonCreditItem>[];

      for (final raw in rawCast) {
        if (raw is! Map) continue;
        if (!adultUnlocked && raw['adult'] == true) continue;
        final rawType = (raw['media_type'] ?? '').toString().trim().toLowerCase();
        if (rawType != 'movie' && rawType != 'tv') continue;
        final tmdbId = (raw['id'] as num?)?.toInt();
        if (tmdbId == null || tmdbId <= 0) continue;
        final dedupKey = '${rawType}_$tmdbId';
        if (!seenKeys.add(dedupKey)) continue;

        final itemTitle =
            (raw['title'] ?? raw['name'] ?? '').toString().trim();
        if (itemTitle.isEmpty) continue;

        final posterPath = (raw['poster_path'] ?? '').toString().trim();
        final backdropPath = (raw['backdrop_path'] ?? '').toString().trim();
        if (posterPath.isEmpty) continue;

        final rawDate =
            (raw['release_date'] ?? raw['first_air_date'] ?? '').toString();
        final year = rawDate.length >= 4 ? rawDate.substring(0, 4) : '';
        final voteAvg = (raw['vote_average'] as num?)?.toDouble() ?? 0.0;
        final voteCount = (raw['vote_count'] as num?)?.toInt() ?? 0;
        final popularity = (raw['popularity'] as num?)?.toDouble() ?? 0.0;

        final normPoster = FloxPosterArtwork.normalizeImageUrl(
          posterPath,
          preferW500: true,
        );
        final normBackdrop = FloxPosterArtwork.normalizeImageUrl(
          backdropPath,
          isBackdrop: true,
        );
        final item = TmdbPersonCreditItem(
          tmdbId: tmdbId,
          mediaType: rawType == 'tv' ? 'series' : 'movie',
          title: itemTitle,
          character: (raw['character'] ?? '').toString().trim(),
          releaseYear: year,
          rating: voteAvg > 0 ? voteAvg.toStringAsFixed(1) : '',
          overview: (raw['overview'] ?? '').toString().trim(),
          posterUrl: normPoster.isNotEmpty ? normPoster : normBackdrop,
          backdropUrl: normBackdrop.isNotEmpty ? normBackdrop : normPoster,
          popularity: popularity,
          voteCount: voteCount,
        );
        if (rawType == 'tv') {
          series.add(item);
        } else {
          movies.add(item);
        }
      }

      int creditComparator(TmdbPersonCreditItem a, TmdbPersonCreditItem b) {
        final scoreA = a.popularity + (a.voteCount * 0.05);
        final scoreB = b.popularity + (b.voteCount * 0.05);
        return scoreB.compareTo(scoreA);
      }

      movies.sort(creditComparator);
      series.sort(creditComparator);

      final profile = TmdbActorProfile(
        personId: personId,
        name: (data['name'] ?? person.name).toString().trim(),
        biography: bio,
        birthday: birthday.isNotEmpty ? birthday : null,
        placeOfBirth: birthPlace.isNotEmpty ? birthPlace : null,
        profileUrl: pPath.isNotEmpty
            ? FloxPosterArtwork.normalizeImageUrl(pPath, isAvatar: true)
            : person.avatarUrl,
        movies: movies.take(24).toList(),
        series: series.take(24).toList(),
      );

      _actorProfileCache['id:$personId'] = profile;
      _actorProfileCache[nameKey] = profile;
      return profile;
    } catch (_) {
      return null;
    }
  }

  void _showCreditSummaryDialog(CastCreditEntry person) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.78),
      builder: (ctx) => _FloxActorProfileModal(
        person: person,
        profileFuture: _fetchActorProfile(person),
        onOpenTitle: (item) {
          Navigator.of(ctx).pop();
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => FloxDetailsScreen(
                mediaId: 'tmdb:${item.tmdbId}',
                mediaType: item.mediaType,
                initialTitle: item.title,
                initialMeta: item.releaseYear,
                initialSynopsis: item.overview,
                initialBackdropUrl: item.backdropUrl,
                initialRating: item.rating,
              ),
            ),
          );
        },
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

  ({String whenText, String whereText, String summary}) _extractSceneMetadata(
    String rawScene,
    int index,
    int totalCount,
  ) {
    final text = rawScene.trim();
    final timeMatch = RegExp(
      r'\b(?:\d{1,2}:\d{2}(?::\d{2})?(?:\s*[-–]\s*\d{1,2}:\d{2}(?::\d{2})?)?|\d+\s*(?:hours?|hrs?|minutes?|mins?)\s*(?:in|mark)?)\b',
      caseSensitive: false,
    ).firstMatch(text);
    final epMatch = RegExp(
      r'\b(?:S\d{1,2}\s*E\d{1,2}|Season\s*\d+(?:,\s*Episode\s*\d+)?|Episode\s*\d+)\b',
      caseSensitive: false,
    ).firstMatch(text);

    String whenText;
    if (timeMatch != null && epMatch != null) {
      whenText = '${epMatch.group(0)} @ ${timeMatch.group(0)}';
    } else if (timeMatch != null) {
      whenText = timeMatch.group(0)!;
    } else if (epMatch != null) {
      whenText = epMatch.group(0)!;
    } else {
      final lower = text.toLowerCase();
      final total = _runtimeMinutes() ?? 110;
      if (lower.contains('opening') || lower.contains('beginning')) {
        whenText = '~0:04:00 (Opening)';
      } else if (lower.contains('climax') ||
          lower.contains('ending') ||
          lower.contains('finale')) {
        whenText = '~${_formatMinOffset((total * 0.85).round())} (Climax)';
      } else if (lower.contains('credits')) {
        whenText = '~${_formatMinOffset((total * 0.96).round())} (Credits)';
      } else {
        final frac = totalCount <= 1
            ? 0.35
            : (0.12 + (index / totalCount) * 0.76).clamp(0.10, 0.90);
        whenText = '~${_formatMinOffset((total * frac).round())} (Est.)';
      }
    }

    final locMatch = RegExp(
      r'\b(?:at|in|inside|outside|during|on)\s+(?:a|an|the)\s+([a-zA-Z0-9\s\-]{3,32}?)(?=[,\.\;\)]|\s+(?:when|where|while|and|with|who|as)\b)',
      caseSensitive: false,
    ).firstMatch(text);
    String whereText;
    if (epMatch != null && locMatch != null) {
      whereText = '${epMatch.group(0)} • ${locMatch.group(1)!.trim()}';
    } else if (locMatch != null) {
      whereText = locMatch.group(1)!.trim();
    } else if (epMatch != null) {
      whereText = epMatch.group(0)!;
    } else {
      whereText = 'Scene ${index + 1}';
    }

    return (whenText: whenText, whereText: whereText, summary: text);
  }

  Widget _buildSceneBreakdownCard({
    required int index,
    required int totalCount,
    required String rawScene,
    required Color sevColor,
  }) {
    final parsed = _extractSceneMetadata(rawScene, index, totalCount);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _tvAccent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'When: ${parsed.whenText}',
                  style: const TextStyle(
                    color: _tvAccent,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: sevColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Where: ${parsed.whereText}',
                  style: TextStyle(
                    color: sevColor,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '• ${parsed.summary}',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.86),
              fontSize: FloxTypography.subtitleSize,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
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
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _TvFocusableCard(
                  onTap: pinnedStream != null
                      ? () => playInFloxPlayer(pinnedStream!)
                      : openChooseSourceScreen,
                  builder: (context, focused) => Container(
                    height: 46,
                    constraints: const BoxConstraints(minWidth: 210, maxWidth: 340),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: focused
                          ? _tvFocusFill.withValues(alpha: 0.90)
                          : const Color(0x940D1322),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: focused
                            ? _tvAccent
                            : (pinnedStream != null
                                ? const Color(0xFF34D399).withValues(alpha: 0.55)
                                : Colors.white.withValues(alpha: 0.10)),
                        width: focused ? 2.2 : 1.0,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.push_pin_rounded,
                          size: 16,
                          color: pinnedStream != null
                              ? const Color(0xFF34D399)
                              : _tvAccent,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Pinned sources',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: FloxTypography.subtitleSize,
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
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _TvFocusableCard(
                  onTap: openChooseSourceScreen,
                  builder: (context, focused) => Container(
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: focused
                          ? _tvFocusFill.withValues(alpha: 0.90)
                          : const Color(0x940D1322),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: focused
                            ? _tvAccent
                            : Colors.white.withValues(alpha: 0.14),
                        width: focused ? 2.2 : 1.0,
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add_rounded, color: _tvAccent, size: 15),
                        SizedBox(width: 5),
                        Text(
                          '+ Pin source',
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
                _TvFocusableCard(
                  onTap: openChooseSourceScreen,
                  builder: (context, focused) => Container(
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: focused
                          ? _tvFocusFill.withValues(alpha: 0.90)
                          : const Color(0x940D1322),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: focused
                            ? _tvAccent
                            : Colors.white.withValues(alpha: 0.14),
                        width: focused ? 2.2 : 1.0,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.inventory_2_outlined,
                          color: Color(0xFFFBBF24),
                          size: 14,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Season packs (${seasonPackStreams.length})',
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
                _TvFocusableCard(
                  onTap: () async {
                    final picked =
                        await FloxPlaybackProviderService.showUnifiedMultiSourcePicker(
                      context,
                      title: title,
                      mediaType: widget.mediaType,
                      mediaId: widget.mediaId,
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
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: focused
                          ? _tvFocusFill.withValues(alpha: 0.90)
                          : const Color(0x940D1322),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: focused
                            ? _tvAccent
                            : Colors.white.withValues(alpha: 0.14),
                        width: focused ? 2.2 : 1.0,
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.layers_rounded, color: _tvAccent, size: 14),
                        SizedBox(width: 6),
                        Text(
                          'More Sources (Addons / Debrid)',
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
              ],
            ),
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
                  color: const Color(0x940D1322),
                  borderRadius: BorderRadius.circular(14),
                  border:
                      Border.all(color: Colors.white.withValues(alpha: 0.10)),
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
            _TvCarouselFirstItemGuard(
              builder: (context, firstNode) => SizedBox(
                height: 206,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  scrollDirection: Axis.horizontal,
                  itemCount: castAndDirectorCards.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 14),
                  itemBuilder: (context, index) {
                    final person = castAndDirectorCards[index];

                    return _TvFocusableCard(
                      focusNode: index == 0 ? firstNode : null,
                      onTap: () => _showCreditSummaryDialog(person),
                    builder: (context, focused) {
                      return Container(
                        width: 136,
                        decoration: BoxDecoration(
                          color: focused
                              ? _tvFocusFill.withValues(alpha: 0.90)
                              : const Color(0x940D1322),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: focused
                                ? _tvAccent
                                : (person.isDirector
                                    ? _tvAccent.withValues(alpha: 0.45)
                                    : Colors.white.withValues(alpha: 0.10)),
                            width: focused ? 2.2 : 1.0,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            FloxProfileArtwork(
                              avatarUrl: person.avatarUrl,
                              name: person.name,
                              roleLabel: person.roleLabel,
                              isDirector: person.isDirector,
                              accentColor: _tvAccent,
                            ),
                            if (person.isDirector)
                              Positioned(
                                top: 8,
                                left: 8,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.72),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: _tvAccent.withValues(alpha: 0.5),
                                    ),
                                  ),
                                  child: const Text(
                                    'DIRECTOR',
                                    style: TextStyle(
                                      color: _tvAccent,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 0.4,
                                    ),
                                  ),
                                ),
                              ),
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              height: 92,
                              child: Container(
                                decoration: const BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    stops: [0.0, 0.45, 1.0],
                                    colors: [
                                      Colors.transparent,
                                      Color(0xCC090D18),
                                      Color(0xF5090D18),
                                    ],
                                  ),
                                ),
                                padding:
                                    const EdgeInsets.fromLTRB(10, 20, 10, 9),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      person.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: FloxTypography.bodyTitleSize,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      person.roleLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: focused
                                            ? _tvAccent
                                            : Colors.white
                                                .withValues(alpha: 0.72),
                                        fontSize: FloxTypography.subtitleSize,
                                        fontWeight: focused
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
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
          _TvCarouselFirstItemGuard(
            builder: (context, firstNode) => SizedBox(
              height: 68,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 2),
                scrollDirection: Axis.horizontal,
                itemCount: effectiveStudios.length + (hasTmdbKey ? 0 : 1),
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  if (!hasTmdbKey && index == effectiveStudios.length) {
                    return _TvFocusableCard(
                      focusNode: index == 0 ? firstNode : null,
                      onTap: _openSettingsScreen,
                    builder: (context, focused) => Container(
                      height: 64,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: focused
                            ? _tvFocusFill.withValues(alpha: 0.90)
                            : const Color(0x940D1322),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: focused
                              ? _tvAccent
                              : Colors.white.withValues(alpha: 0.10),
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
                final hasLogo =
                    st.logoUrl != null && st.logoUrl!.trim().isNotEmpty;
                return _TvFocusableCard(
                  focusNode: index == 0 ? firstNode : null,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => FloxServiceCatalogScreen.forStudio(
                          studioId: st.tmdbId,
                          studioName: st.name,
                          isNetwork: st.isNetwork,
                          initialIsTv: st.isNetwork || isSeries,
                        ),
                      ),
                    );
                  },
                  builder: (context, focused) => Container(
                    height: 64,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: focused
                          ? _tvFocusFill.withValues(alpha: 0.90)
                          : const Color(0x940D1322),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: focused
                            ? _tvAccent
                            : Colors.white.withValues(alpha: 0.10),
                        width: focused ? 2.2 : 1.0,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (hasLogo)
                          Container(
                            height: 40,
                            constraints: const BoxConstraints(maxWidth: 96),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.90),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Image.network(
                              st.logoUrl!,
                              fit: BoxFit.contain,
                              filterQuality: FilterQuality.high,
                              webHtmlElementStrategy:
                                  WebHtmlElementStrategy.prefer,
                              errorBuilder: (_, __, ___) => Icon(
                                Icons.business_rounded,
                                color: focused
                                    ? _tvAccent
                                    : const Color(0xFF0D1322),
                                size: 20,
                              ),
                            ),
                          )
                        else
                          Container(
                            width: 36,
                            height: 36,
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
          ),
          const SizedBox(height: 26),
          Row(
            children: [
              Text(
                'Where to watch • $regionCode',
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
          _TvCarouselFirstItemGuard(
            builder: (context, firstNode) => SizedBox(
              height: 68,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 2),
                scrollDirection: Axis.horizontal,
                itemCount: effectiveProviders.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  final wp = effectiveProviders[index];
                  return _TvFocusableCard(
                    focusNode: index == 0 ? firstNode : null,
                    onTap: openChooseSourceScreen,
                  builder: (context, focused) => Container(
                    height: 64,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: focused
                          ? _tvFocusFill.withValues(alpha: 0.90)
                          : const Color(0x940D1322),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: focused
                            ? _tvAccent
                            : Colors.white.withValues(alpha: 0.10),
                        width: focused ? 2.2 : 1.0,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (wp.logoUrl.isNotEmpty)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.network(
                              wp.logoUrl,
                              width: 42,
                              height: 42,
                              fit: BoxFit.cover,
                              filterQuality: FilterQuality.high,
                              webHtmlElementStrategy:
                                  WebHtmlElementStrategy.prefer,
                              errorBuilder: (_, __, ___) => Container(
                                width: 42,
                                height: 42,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: _tvAccent.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(
                                  Icons.tv_rounded,
                                  color: _tvAccent,
                                  size: 22,
                                ),
                              ),
                            ),
                          )
                        else
                          Container(
                            width: 42,
                            height: 42,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _tvAccent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.live_tv_rounded,
                              color: _tvAccent,
                              size: 22,
                            ),
                          ),
                        const SizedBox(width: 12),
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              wp.providerName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: FloxTypography.bodyTitleSize,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              wp.category,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: focused
                                    ? _tvAccent
                                    : Colors.white.withValues(alpha: 0.62),
                                fontSize: FloxTypography.subtitleSize,
                                fontWeight: FontWeight.w600,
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
            _TvCarouselFirstItemGuard(
              builder: (context, firstNode) => SizedBox(
                height: 170,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  scrollDirection: Axis.horizontal,
                  itemCount: similarTitles.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 14),
                  itemBuilder: (context, index) {
                    final sim = similarTitles[index];
                    return _TvFocusableCard(
                      focusNode: index == 0 ? firstNode : null,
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
                              filterQuality: FilterQuality.high,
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
                          Positioned(
                            top: 10,
                            right: 10,
                            child: FloxPosterMaturityOverlay(
                              mediaId: sim.id,
                              isTv: sim.mediaType == 'series',
                              fallbackRating: sim.maturityRating.isNotEmpty
                                  ? sim.maturityRating
                                  : null,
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
                                    for (int sIdx = 0;
                                        sIdx < pg.scenes.length;
                                        sIdx++)
                                      _buildSceneBreakdownCard(
                                        index: sIdx,
                                        totalCount: pg.scenes.length,
                                        rawScene: pg.scenes[sIdx],
                                        sevColor: sevColor,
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
                    productionStatus.isNotEmpty ||
                    _nextEpisodeAirDate.isNotEmpty) ...[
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
                          label: _nextEpisodeAirDate.isNotEmpty
                              ? 'Next Episode'
                              : (runtimeText.isNotEmpty ? 'Runtime' : 'Status'),
                          value: _nextEpisodeAirDate.isNotEmpty
                              ? '$_nextEpisodeLabel • ${_formatReleaseDate(_nextEpisodeAirDate, includeRelative: true)}'
                              : (runtimeText.isNotEmpty
                                  ? runtimeText
                                  : productionStatus),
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
        FloxPlaybackProviderService.normalizeMediaType(widget.mediaType) ==
            'series';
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
                    filterQuality: FilterQuality.high,
                    webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          if (_bgTrailerReady && _bgTrailerCtrl != null)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _bgTrailerReady ? 0.52 : 0.0,
                  duration: const Duration(milliseconds: 450),
                  child: FittedBox(
                    fit: BoxFit.cover,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox(
                      width: _bgTrailerCtrl!.value.size.width > 0
                          ? _bgTrailerCtrl!.value.size.width
                          : 1280,
                      height: _bgTrailerCtrl!.value.size.height > 0
                          ? _bgTrailerCtrl!.value.size.height
                          : 720,
                      child: VideoPlayer(_bgTrailerCtrl!),
                    ),
                  ),
                ),
              ),
            ),
          Column(
            children: [
              SafeArea(
                bottom: false,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(24, 14, 24, 10),
                  decoration: BoxDecoration(
                    color: _tvBg.withValues(alpha: 0.72),
                    border: Border(
                      bottom: BorderSide(
                        color: Colors.white.withValues(alpha: 0.06),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      FloxCompactBackButton(
                        tooltip: 'Back',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 8),
                      const FloxMenuHeaderButton(),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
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
                            child: FloxBannerArtwork(
                              primaryUrl: backdropUrl,
                              fit: BoxFit.cover,
                              alignment: Alignment.topCenter,
                              filterQuality: FilterQuality.high,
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
                                  const SizedBox(height: 14),
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 10,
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
                                          if (_resumeRecord != null &&
                                              _resumeRecord!.isResumable) {
                                            unawaited(
                                              _launchContinueWatching(
                                                record: _resumeRecord,
                                              ),
                                            );
                                          } else {
                                            _handleSmartPlayback(
                                              preferred: pinnedStream,
                                            );
                                          }
                                        },
                                        icon: const Icon(
                                          Icons.play_arrow_rounded,
                                          size: 22,
                                        ),
                                        label: Text(
                                          (_resumeRecord != null &&
                                                  _resumeRecord!.isResumable)
                                              ? 'Continue Watching${_resumeRecord!.remainingTimeLabel.isNotEmpty ? ' • ${_resumeRecord!.remainingTimeLabel}' : ''}'
                                              : 'Start Watching',
                                          style: const TextStyle(
                                            fontSize:
                                                FloxTypography.sectionHeaderSize,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      if (_bgTrailerReady &&
                                          _bgTrailerCtrl != null)
                                        _ExpandingActionPill(
                                          icon: _bgTrailerMuted
                                              ? Icons.volume_off_rounded
                                              : Icons.volume_up_rounded,
                                          label: _bgTrailerMuted
                                              ? 'Unmute Preview'
                                              : 'Mute Preview',
                                          onTap: () {
                                            setState(() {
                                              _bgTrailerMuted =
                                                  !_bgTrailerMuted;
                                            });
                                            final bgCtrl = _bgTrailerCtrl;
                                            if (bgCtrl != null) {
                                              unawaited(
                                                bgCtrl.setVolume(
                                                  _bgTrailerMuted ? 0.0 : 0.9,
                                                ),
                                              );
                                            }
                                          },
                                        ),
                                      _ExpandingActionPill(
                                        icon: isInWatchlist
                                            ? Icons.bookmark_added_rounded
                                            : Icons.bookmark_add_outlined,
                                        label: isInWatchlist
                                            ? 'In Watchlist'
                                            : 'Add to Watchlist',
                                        onTap: () async {
                                          final id = _watchlistId;
                                          if (id.isEmpty) return;
                                          final added =
                                              await FloxWatchlistRepository
                                                  .instance
                                                  .toggleItem(
                                            FloxWatchlistItem(
                                              tmdbId: id,
                                              mediaType: _watchlistMediaType,
                                              title: title,
                                              posterPath: backdropUrl,
                                              releaseYear:
                                                  _extractWatchlistYear(),
                                              addedAt: DateTime.now().toUtc(),
                                            ),
                                          );
                                          if (!context.mounted) return;
                                          setState(() {
                                            isInWatchlist = added;
                                          });
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                              backgroundColor:
                                                  const Color(0xFF1E293B),
                                              content: Text(
                                                added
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
                                                final list =
                                                    episodesBySeason[chosen];
                                                selectedEpisode =
                                                    (list != null &&
                                                            list.isNotEmpty)
                                                        ? list.first
                                                        : null;
                                              });
                                              unawaited(
                                                _fetchTmdbSeasonEpisodes(
                                                    chosen),
                                              );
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
                            height: 38,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: seasonNumbers.length,
                              separatorBuilder: (ctx, idx) =>
                                  const SizedBox(width: 8),
                              itemBuilder: (context, idx) {
                                final sNum = seasonNumbers[idx];
                                final active = sNum == selectedSeason;
                                return _TvFocusableCard(
                                  onTap: () {
                                    setState(() {
                                      selectedSeason = sNum;
                                      final list = episodesBySeason[sNum];
                                      selectedEpisode =
                                          (list != null && list.isNotEmpty)
                                              ? list.first
                                              : null;
                                    });
                                    unawaited(_fetchTmdbSeasonEpisodes(sNum));
                                    queryInstalledStreamAddons();
                                  },
                                  builder: (context, focused) => Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: active
                                          ? const Color(0xFFF43F5E)
                                          : (focused
                                              ? _tvFocusFill
                                              : const Color(0xFF141824)),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: focused
                                            ? _tvAccent
                                            : (active
                                                ? const Color(0xFFF43F5E)
                                                : Colors.white24),
                                        width: focused ? 2 : 1,
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      'Season $sNum',
                                      style: TextStyle(
                                        color: active || focused
                                            ? Colors.white
                                            : Colors.white70,
                                        fontWeight: FontWeight.w700,
                                        fontSize: FloxTypography.bodyTitleSize,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  _TvCarouselFirstItemGuard(
                    builder: (context, firstNode) => SizedBox(
                      height: 204,
                      child: ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: 44),
                        scrollDirection: Axis.horizontal,
                        itemCount: currentEpisodes.length,
                        separatorBuilder: (ctx, idx) => const SizedBox(width: 14),
                        itemBuilder: (context, index) {
                          final ep = currentEpisodes[index];
                          final isSelected = selectedEpisode?.id == ep.id;
                          final epLabel =
                              'S${ep.season.toString().padLeft(2, '0')} E${ep.episode.toString().padLeft(2, '0')}';
                          final hist =
                              _episodeWatchHistory['${ep.season}:${ep.episode}'] ??
                                  _episodeWatchHistory[ep.id];
                          final epProgress = hist == null
                              ? 0.0
                              : (hist.watched ? 1.0 : hist.progress);
                          final hasStill = ep.thumbnail.trim().isNotEmpty;

                          return _TvFocusableCard(
                            focusNode: index == 0 ? firstNode : null,
                            onTap: () async {
                            setState(() => selectedEpisode = ep);
                            final epRec = await FloxPlaybackContextStore
                                .instance
                                .getRecord(ep.id);
                            if (!mounted) return;
                            if (epRec != null && epRec.isResumable) {
                              await _launchContinueWatching(
                                record: epRec,
                                targetEpisode: ep,
                              );
                              return;
                            }
                            await queryInstalledStreamAddons();
                            if (!mounted) return;
                            await _handleSmartPlayback();
                          },
                          builder: (context, focused) => Container(
                            width: 244,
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
                                width: focused || isSelected ? 2.2 : 1,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ClipRRect(
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(10),
                                  ),
                                  child: AspectRatio(
                                    aspectRatio: 16 / 9,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        if (hasStill)
                                          Image.network(
                                            ep.thumbnail,
                                            fit: BoxFit.cover,
                                            filterQuality: FilterQuality.high,
                                            webHtmlElementStrategy:
                                                WebHtmlElementStrategy.prefer,
                                            errorBuilder: (_, _, _) {
                                              final orig =
                                                  ep.thumbnail.replaceFirst(
                                                RegExp(r'/t/p/w\d+/'),
                                                '/t/p/original/',
                                              );
                                              if (orig != ep.thumbnail) {
                                                return Image.network(
                                                  orig,
                                                  fit: BoxFit.cover,
                                                  filterQuality:
                                                      FilterQuality.high,
                                                  webHtmlElementStrategy:
                                                      WebHtmlElementStrategy
                                                          .prefer,
                                                  errorBuilder: (_, _, _) =>
                                                      _buildEpisodeStillFallback(
                                                    epLabel,
                                                  ),
                                                );
                                              }
                                              return _buildEpisodeStillFallback(
                                                epLabel,
                                              );
                                            },
                                          )
                                        else
                                          _buildEpisodeStillFallback(epLabel),
                                        Positioned(
                                          left: 0,
                                          right: 0,
                                          bottom: 0,
                                          child: Container(
                                            height: 28,
                                            decoration: const BoxDecoration(
                                              gradient: LinearGradient(
                                                begin: Alignment.bottomCenter,
                                                end: Alignment.topCenter,
                                                colors: [
                                                  Color(0xCC090B10),
                                                  Colors.transparent,
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                        if (epProgress > 0.01)
                                          Positioned(
                                            left: 0,
                                            right: 0,
                                            bottom: 0,
                                            child: Container(
                                              height: 3.5,
                                              color: Colors.white
                                                  .withValues(alpha: 0.18),
                                              alignment: Alignment.centerLeft,
                                              child: FractionallySizedBox(
                                                widthFactor: epProgress.clamp(
                                                  0.04,
                                                  1.0,
                                                ),
                                                child: Container(
                                                  color: hist?.watched == true
                                                      ? const Color(0xFF34D399)
                                                      : _tvAccent,
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      10,
                                      7,
                                      10,
                                      7,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Row(
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 6,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: (isSelected
                                                        ? const Color(
                                                            0xFFF43F5E)
                                                        : _tvAccent)
                                                    .withValues(alpha: 0.18),
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                epLabel,
                                                style: TextStyle(
                                                  color: isSelected
                                                      ? const Color(0xFFFDA4AF)
                                                      : _tvAccent,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: 0.3,
                                                ),
                                              ),
                                            ),
                                            if (ep.released.isNotEmpty) ...[
                                              const SizedBox(width: 6),
                                              Expanded(
                                                child: Builder(
                                                  builder: (_) {
                                                    final isUpcoming =
                                                        _isFutureAirDate(
                                                            ep.released);
                                                    final relText = isUpcoming
                                                        ? 'Releases ${_formatReleaseDate(ep.released, includeRelative: true)}'
                                                        : ep.released;
                                                    return Text(
                                                      relText,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        color: isUpcoming
                                                            ? const Color(
                                                                0xFF38BDF8)
                                                            : Colors.white
                                                                .withValues(
                                                                    alpha: 0.5),
                                                        fontSize: 10,
                                                        fontWeight: isUpcoming
                                                            ? FontWeight.w800
                                                            : FontWeight.w600,
                                                      ),
                                                    );
                                                  },
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          ep.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w700,
                                            fontSize:
                                                FloxTypography.bodyTitleSize,
                                          ),
                                        ),
                                      ],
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
                  ),
                  const SizedBox(height: 20),
                ],
                _buildExploreSection(isSeries),
              ],
            ),
          ),
              ),
            ],
          ),
        ],
      ),
    ),
    ),
    );
  }
}

class _TvCarouselFirstItemGuard extends StatefulWidget {
  final Widget Function(BuildContext context, FocusNode firstItemNode) builder;
  const _TvCarouselFirstItemGuard({required this.builder});

  @override
  State<_TvCarouselFirstItemGuard> createState() =>
      _TvCarouselFirstItemGuardState();
}

class _TvCarouselFirstItemGuardState extends State<_TvCarouselFirstItemGuard> {
  final FocusNode _firstItemNode = FocusNode(debugLabel: 'carousel_first_item');
  bool _hadFocus = false;

  @override
  void dispose() {
    _firstItemNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      onFocusChange: (hasFocus) {
        if (hasFocus && !_hadFocus) {
          _hadFocus = true;
          if (FocusManager.instance.highlightMode ==
              FocusHighlightMode.traditional) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              if (!_firstItemNode.hasFocus) {
                safeRequestFocus(_firstItemNode, isMounted: () => mounted);
              }
            });
          }
        } else if (!hasFocus) {
          _hadFocus = false;
        }
      },
      child: widget.builder(context, _firstItemNode),
    );
  }
}

class _TvFocusableCard extends StatefulWidget {
  final VoidCallback onTap;
  final FocusNode? focusNode;
  final Widget? child;
  final Widget Function(BuildContext context, bool focused)? builder;

  const _TvFocusableCard({
    required this.onTap,
    this.focusNode,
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
          safeEnsureVisible(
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
      focusNode: widget.focusNode,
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

enum _DebrifySortMode {
  addonOrder('Addon order'),
  quality('Quality'),
  size('Size'),
  seeders('Seeders');

  final String label;
  const _DebrifySortMode(this.label);
}

enum _DebrifyQualityFilter {
  all('All'),
  uhd4k('4K'),
  fhd1080('1080p'),
  cachedDebrid('Cached Debrid');

  final String label;
  const _DebrifyQualityFilter(this.label);
}

class FloxChooseSourceScreen extends StatefulWidget {
  final String title;
  final String releaseYear;
  final String metaLine;
  final String backdropUrl;
  final String? episodeLabel;
  final List<ResolvedStreamOption> streams;
  final ValueListenable<List<ResolvedStreamOption>>? streamsListenable;
  final ValueListenable<bool>? loadingListenable;
  final ValueListenable<String>? statusListenable;
  final ValueListenable<String>? diagnosticTraceListenable;
  final ValueListenable<List<FloxProviderSourceStatus>>?
      providerStatusesListenable;
  final bool isLoading;
  final ResolvedStreamOption? pinnedStream;
  final List<String> externalSubtitles;
  final ValueChanged<ResolvedStreamOption> onSelectStream;
  final ValueChanged<ResolvedStreamOption> onChoosePlayer;
  final ValueChanged<ResolvedStreamOption> onPinStream;
  final VoidCallback? onRefresh;

  const FloxChooseSourceScreen({
    super.key,
    required this.title,
    this.releaseYear = '',
    required this.metaLine,
    required this.backdropUrl,
    this.episodeLabel,
    required this.streams,
    this.streamsListenable,
    this.loadingListenable,
    this.statusListenable,
    this.diagnosticTraceListenable,
    this.providerStatusesListenable,
    this.isLoading = false,
    this.pinnedStream,
    this.externalSubtitles = const [],
    required this.onSelectStream,
    required this.onChoosePlayer,
    required this.onPinStream,
    this.onRefresh,
  });

  @override
  State<FloxChooseSourceScreen> createState() => _FloxChooseSourceScreenState();
}

enum _BestStreamProbeState { idle, checking, verified, fallback }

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

  static const List<String> subtitleOptions = [
    'All',
    'English CC / Subs',
    'Has Subtitles / CC',
  ];

  String selectedSourceName = 'All';
  _DebrifySortMode selectedSort = _DebrifySortMode.addonOrder;
  _DebrifyQualityFilter selectedQualityFilter = _DebrifyQualityFilter.all;
  String selectedLanguageFilter = 'All';
  String selectedSubtitleFilter = 'All';
  bool exactTitleOnly = false;
  bool showDiagnostics = false;
  bool _showZeroStreamProviders = false;

  _BestStreamProbeState _bestProbeState = _BestStreamProbeState.idle;
  ResolvedStreamOption? _verifiedBestStream;
  String _lastProbedSignature = '';
  int _probeRunId = 0;
  FloxHttpProbeCancelToken? _activeProbeCancel;

  final FocusNode _detailsBackNode = FocusNode(debugLabel: 'choose_source_back');
  final FocusNode _diagnosticsBtnNode =
      FocusNode(debugLabel: 'choose_source_diagnostics');
  final FocusNode _sortBtnNode = FocusNode(debugLabel: 'choose_source_sort');
  final FocusNode _filterBtnNode = FocusNode(debugLabel: 'choose_source_filter');
  bool _requestedInitialCardFocus = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final currentStreams = widget.streamsListenable?.value ?? widget.streams;
      if (currentStreams.isEmpty) {
        safeRequestFocus(_detailsBackNode, isMounted: () => mounted);
      }
    });
  }

  @override
  void dispose() {
    _activeProbeCancel?.cancel();
    _detailsBackNode.dispose();
    _diagnosticsBtnNode.dispose();
    _sortBtnNode.dispose();
    _filterBtnNode.dispose();
    super.dispose();
  }

  void _scheduleBestStreamVerification(List<ResolvedStreamOption> candidates) {
    if (candidates.isEmpty) {
      if (_lastProbedSignature.isNotEmpty) {
        _activeProbeCancel?.cancel();
        _probeRunId++;
        _lastProbedSignature = '';
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          setState(() {
            _bestProbeState = _BestStreamProbeState.idle;
            _verifiedBestStream = null;
          });
        });
      }
      return;
    }

    final ranked = List<ResolvedStreamOption>.from(candidates)
      ..sort((a, b) {
        final tierCmp = a.sourcePriorityTier.compareTo(b.sourcePriorityTier);
        if (tierCmp != 0) return tierCmp;
        final prefCmp = b.defaultPreferenceRank.compareTo(a.defaultPreferenceRank);
        if (prefCmp != 0) return prefCmp;
        final aCached = a.isCachedDebrid ? 1 : 0;
        final bCached = b.isCachedDebrid ? 1 : 0;
        if (aCached != bCached) return bCached.compareTo(aCached);
        final aDirect = a.url.startsWith('http') && !a.needsDebridResolution ? 1 : 0;
        final bDirect = b.url.startsWith('http') && !b.needsDebridResolution ? 1 : 0;
        if (aDirect != bDirect) return bDirect.compareTo(aDirect);
        final resCmp = b.resolutionRank.compareTo(a.resolutionRank);
        if (resCmp != 0) return resCmp;
        final sizeCmp = b.effectiveSizeBytes.compareTo(a.effectiveSizeBytes);
        if (sizeCmp != 0) return sizeCmp;
        return (b.seeders ?? -1).compareTo(a.seeders ?? -1);
      });
    final topCandidates = ranked.take(3).toList();
    final sig = topCandidates
        .map((c) => '${c.providerName}|${c.url}|${c.title}|${c.filename}|${c.inlineSubtitles.join(',')}')
        .join('||');
    if (sig == _lastProbedSignature) return;

    _lastProbedSignature = sig;
    _activeProbeCancel?.cancel();
    final cancelToken = FloxHttpProbeCancelToken();
    _activeProbeCancel = cancelToken;
    final runId = ++_probeRunId;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || runId != _probeRunId) return;
      setState(() {
        _bestProbeState = _BestStreamProbeState.checking;
        _verifiedBestStream = topCandidates.first;
      });
      unawaited(
        _runBestStreamProbe(
          candidates: topCandidates,
          runId: runId,
          cancelToken: cancelToken,
        ),
      );
    });
  }

  Future<void> _runBestStreamProbe({
    required List<ResolvedStreamOption> candidates,
    required int runId,
    required FloxHttpProbeCancelToken cancelToken,
  }) async {
    for (final cand in candidates) {
      if (!mounted || runId != _probeRunId || cancelToken.isCancelled) return;
      final url = cand.url.trim();
      if (!url.startsWith('http') || cand.needsDebridResolution) {
        continue;
      }
      final ok = await probePlayableStreamUrl(
        url,
        headers: cand.httpHeaders.isNotEmpty ? cand.httpHeaders : null,
        timeout: const Duration(milliseconds: 2800),
        cancelToken: cancelToken,
      );
      if (!mounted || runId != _probeRunId || cancelToken.isCancelled) return;
      if (ok) {
        setState(() {
          _verifiedBestStream = cand;
          _bestProbeState = _BestStreamProbeState.verified;
        });
        return;
      }
    }

    if (!mounted || runId != _probeRunId || cancelToken.isCancelled) return;
    setState(() {
      _verifiedBestStream = candidates.first;
      _bestProbeState = _BestStreamProbeState.fallback;
    });
  }

  static String _shortProviderError(String? rawError) {
    final err = (rawError ?? '').trim();
    if (err.isEmpty) return '';
    final httpMatch = RegExp(r'HTTP\s*\d+').firstMatch(err);
    if (httpMatch != null) return httpMatch.group(0)!;
    final lower = err.toLowerCase();
    if (lower.contains('timeout')) return 'Timeout';
    if (lower.contains('skipped')) return 'Skipped';
    if (lower.contains('socket') || lower.contains('failed host')) {
      return 'Network err';
    }
    return err.length > 22 ? '${err.substring(0, 19)}...' : err;
  }

  bool get _hasActiveFilters =>
      selectedSourceName != 'All' ||
      selectedQualityFilter != _DebrifyQualityFilter.all ||
      selectedLanguageFilter != 'All' ||
      selectedSubtitleFilter != 'All' ||
      exactTitleOnly;

  void _resetAllFilters() {
    setState(() {
      selectedSourceName = 'All';
      selectedQualityFilter = _DebrifyQualityFilter.all;
      selectedLanguageFilter = 'All';
      selectedSubtitleFilter = 'All';
      exactTitleOnly = false;
    });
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

  bool _matchesQualityFilter(ResolvedStreamOption stream) {
    switch (selectedQualityFilter) {
      case _DebrifyQualityFilter.all:
        return true;
      case _DebrifyQualityFilter.uhd4k:
        return stream.resolutionRank >= 4;
      case _DebrifyQualityFilter.fhd1080:
        return stream.resolutionRank == 3;
      case _DebrifyQualityFilter.cachedDebrid:
        if (stream.isCachedDebrid) return true;
        final upper = stream.qualityBadges.join(' ').toUpperCase();
        return upper.contains('RD+') ||
            upper.contains('TB+') ||
            upper.contains('AD+') ||
            upper.contains('PM+') ||
            upper.contains('CACHED');
    }
  }

  bool _matchesLanguageFilter(ResolvedStreamOption stream) {
    if (selectedLanguageFilter == 'All') return true;
    return stream.detectedLanguages.contains(selectedLanguageFilter);
  }

  bool _matchesSubtitleFilter(ResolvedStreamOption stream) {
    switch (selectedSubtitleFilter) {
      case 'English CC / Subs':
        return stream.hasEnglishSubtitlesOrCc;
      case 'Has Subtitles / CC':
        return stream.hasSubtitlesOrCc;
      default:
        return true;
    }
  }

  List<ResolvedStreamOption> _applySort(List<ResolvedStreamOption> input) {
    if (selectedSort == _DebrifySortMode.addonOrder || input.length <= 1) {
      return input;
    }
    final sorted = List<ResolvedStreamOption>.from(input);
    switch (selectedSort) {
      case _DebrifySortMode.addonOrder:
        break;
      case _DebrifySortMode.quality:
        sorted.sort((a, b) {
          final rCmp = b.resolutionRank.compareTo(a.resolutionRank);
          if (rCmp != 0) return rCmp;
          final cCmp = (b.isCachedDebrid ? 1 : 0)
              .compareTo(a.isCachedDebrid ? 1 : 0);
          if (cCmp != 0) return cCmp;
          return b.effectiveSizeBytes.compareTo(a.effectiveSizeBytes);
        });
      case _DebrifySortMode.size:
        sorted.sort(
          (a, b) => b.effectiveSizeBytes.compareTo(a.effectiveSizeBytes),
        );
      case _DebrifySortMode.seeders:
        sorted.sort(
          (a, b) => (b.seeders ?? -1).compareTo(a.seeders ?? -1),
        );
    }
    return sorted;
  }

  void _openSortPickerDialog() {
    showFloxDialogWithFocusRestore<void>(
      context: context,
      barrierDismissible: true,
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
          child: Dialog(
            backgroundColor: const Color(0xFF131824),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: Colors.white12),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Sort sources',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: FloxTypography.screenTitleSize,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (final mode in _DebrifySortMode.values) ...[
                      _ModalOptionRow(
                        label: mode.label,
                        isSelected: selectedSort == mode,
                        autofocus: selectedSort == mode,
                        icon: switch (mode) {
                          _DebrifySortMode.addonOrder =>
                            Icons.reorder_rounded,
                          _DebrifySortMode.quality => Icons.hd_rounded,
                          _DebrifySortMode.size => Icons.sd_storage_rounded,
                          _DebrifySortMode.seeders =>
                            Icons.north_rounded,
                        },
                        onTap: () {
                          setState(() => selectedSort = mode);
                          Navigator.pop(ctx);
                        },
                      ),
                      const SizedBox(height: 6),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openFilterPickerDialog() {
    showFloxDialogWithFocusRestore<void>(
      context: context,
      barrierDismissible: true,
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
            builder: (context, setDlgState) => Dialog(
              backgroundColor: const Color(0xFF131824),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: const BorderSide(color: Colors.white12),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Filter streams',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: FloxTypography.screenTitleSize,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            FloxTvFocusable(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () {
                                _resetAllFilters();
                                setDlgState(() {});
                              },
                              builder: (_, focused) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: focused
                                      ? kFloxTvFocusFill
                                      : Colors.white.withValues(alpha: 0.06),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: focused
                                        ? kFloxTvAccent
                                        : Colors.white12,
                                  ),
                                  boxShadow: focused
                                      ? kFloxTvDoubleRingShadows
                                      : null,
                                ),
                                child: Text(
                                  'Reset all',
                                  style: TextStyle(
                                    color: focused
                                        ? kFloxTvInvertedText
                                        : const Color(0xFF38BDF8),
                                    fontSize: FloxTypography.subtitleSize,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'QUALITY & CACHE',
                          style: TextStyle(
                            color: Colors.white54,
                            fontSize: FloxTypography.badgeSize,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (int i = 0;
                                i < _DebrifyQualityFilter.values.length;
                                i++)
                              _FilterChipFocusable(
                                label: _DebrifyQualityFilter.values[i].label,
                                selected: selectedQualityFilter ==
                                    _DebrifyQualityFilter.values[i],
                                autofocus: i == 0,
                                onTap: () {
                                  setState(
                                    () => selectedQualityFilter =
                                        _DebrifyQualityFilter.values[i],
                                  );
                                  setDlgState(() {});
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'LANGUAGE',
                          style: TextStyle(
                            color: Colors.white54,
                            fontSize: FloxTypography.badgeSize,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final lang in languageOptions)
                              _FilterChipFocusable(
                                label: lang,
                                selected: selectedLanguageFilter == lang,
                                onTap: () {
                                  setState(() => selectedLanguageFilter = lang);
                                  setDlgState(() {});
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'SUBTITLES / CC (Base: English)',
                          style: TextStyle(
                            color: Colors.white54,
                            fontSize: FloxTypography.badgeSize,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final subOpt in subtitleOptions)
                              _FilterChipFocusable(
                                label: subOpt,
                                selected: selectedSubtitleFilter == subOpt,
                                onTap: () {
                                  setState(
                                    () => selectedSubtitleFilter = subOpt,
                                  );
                                  setDlgState(() {});
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _ModalOptionRow(
                          label: 'Exact title match only',
                          isSelected: exactTitleOnly,
                          icon: exactTitleOnly
                              ? Icons.check_box_rounded
                              : Icons.check_box_outline_blank_rounded,
                          onTap: () {
                            setState(() => exactTitleOnly = !exactTitleOnly);
                            setDlgState(() {});
                          },
                        ),
                        const SizedBox(height: 14),
                        Align(
                          alignment: Alignment.centerRight,
                          child: FloxTvFocusable(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => Navigator.pop(ctx),
                            builder: (_, focused) => Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: focused
                                    ? const Color(0xFF38BDF8)
                                    : const Color(0xFFF43F5E),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: focused ? Colors.white : Colors.transparent,
                                  width: 2,
                                ),
                              ),
                              child: const Text(
                                'Done',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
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
                  sanitizeFloxDisplayText(stream.releaseDisplayName),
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
                  sanitizeFloxDisplayText(
                    '${stream.providerName} • ${stream.qualityBadges.join(' • ')}',
                  ),
                  style: const TextStyle(
                    color: Color(0xFF38BDF8),
                    fontSize: FloxTypography.bodyTitleSize,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 16),
                _PlayerOptionTile(
                  icon: Icons.smart_display_rounded,
                  iconColor: const Color(0xFF00E5FF),
                  title: 'Play in OmiaTV Player',
                  subtitle: 'Unified Media3 ExoPlayer • Audio & Subtitles',
                  autofocus: true,
                  onTap: () {
                    Navigator.pop(ctx);
                    widget.onSelectStream(stream);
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
                        content: Text(
                          'Pinned "${stream.releaseDisplayName}" for future plays!',
                        ),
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

  List<FloxProviderSourceStatus> _buildSidebarProviders(
    List<ResolvedStreamOption> activeStreams,
    List<FloxProviderSourceStatus> statuses,
  ) {
    final merged = <FloxProviderSourceStatus>[];
    final seen = <String>{};
    for (final st in statuses) {
      if (seen.add(st.name)) {
        final liveCount =
            activeStreams.where((s) => s.providerName == st.name).length;
        merged.add(
          st.copyWith(
            count: st.isLoading ? liveCount : (liveCount > 0 ? liveCount : st.count),
          ),
        );
      }
    }
    for (final s in activeStreams) {
      if (seen.add(s.providerName)) {
        merged.add(
          FloxProviderSourceStatus(
            name: s.providerName,
            isLoading: false,
            count: activeStreams
                .where((item) => item.providerName == s.providerName)
                .length,
          ),
        );
      }
    }
    // Sort Sources sidebar by Source Priority Order:
    // Tier 1 (Cached RD/TB) -> Tier 2 (FlixStreams, Easynews, HDHub) -> Tier 3 (by stream count desc).
    // 0-stream finished providers move to the bottom.
    final bestTierByProvider = <String, int>{};
    for (final s in activeStreams) {
      final t = s.sourcePriorityTier;
      final prev = bestTierByProvider[s.providerName];
      if (prev == null || t < prev) {
        bestTierByProvider[s.providerName] = t;
      }
    }

    int providerTier(FloxProviderSourceStatus p) {
      final fromStreams = bestTierByProvider[p.name];
      if (fromStreams != null) return fromStreams;
      return FloxPlaybackProviderService.sourcePriorityTierForMetadata(
        providerName: p.name,
      );
    }

    merged.sort((a, b) {
      final aHasStreams = a.count > 0 || a.isLoading;
      final bHasStreams = b.count > 0 || b.isLoading;
      if (aHasStreams != bHasStreams) return aHasStreams ? -1 : 1;

      if (aHasStreams) {
        final aTier = providerTier(a);
        final bTier = providerTier(b);
        if (aTier != bTier) return aTier.compareTo(bTier);
      }

      final countCmp = b.count.compareTo(a.count);
      if (countCmp != 0) return countCmp;
      if (a.isLoading != b.isLoading) return a.isLoading ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return merged;
  }

  Widget _buildLeftSidebar({
    required List<ResolvedStreamOption> activeStreams,
    required List<FloxProviderSourceStatus> providerRows,
    required bool activeLoading,
  }) {
    final completedCount = providerRows.where((p) => !p.isLoading).length;
    return Container(
      width: 260,
      decoration: BoxDecoration(
        color: const Color(0xFF0D1119),
        border: Border(
          right: BorderSide(
            color: Colors.white.withValues(alpha: 0.08),
          ),
        ),
      ),
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
              child: FloxTvFocusable(
                focusNode: _detailsBackNode,
                borderRadius: BorderRadius.circular(10),
                onTap: () => Navigator.pop(context),
                builder: (_, focused) => Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: focused
                        ? kFloxTvFocusFill
                        : Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: focused ? kFloxTvAccent : Colors.white12,
                      width: focused ? 2.0 : 1.0,
                    ),
                    boxShadow: focused ? kFloxTvDoubleRingShadows : null,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.arrow_back_rounded,
                        color: focused ? kFloxTvInvertedText : Colors.white,
                        size: 16,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Details',
                        style: TextStyle(
                          color: focused ? kFloxTvInvertedText : Colors.white,
                          fontSize: FloxTypography.bodyTitleSize,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: widget.backdropUrl.isNotEmpty
                        ? Image.network(
                            widget.backdropUrl,
                            width: 52,
                            height: 74,
                            fit: BoxFit.cover,
                            webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
                            errorBuilder: (_, _, _) => _posterFallback(),
                          )
                        : _posterFallback(),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                          ),
                        ),
                        if (widget.releaseYear.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            widget.releaseYear,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.58),
                              fontSize: FloxTypography.subtitleSize,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text(
                'SOURCES',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.45),
                  fontSize: FloxTypography.badgeSize,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                ),
              ),
            ),
            Expanded(
              child: Builder(
                builder: (context) {
                  final activeRows = providerRows
                      .where((p) => p.count > 0 || p.isLoading)
                      .toList();
                  final zeroRows = providerRows
                      .where((p) => !p.isLoading && p.count == 0)
                      .toList();
                  return ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    children: [
                      _SidebarSourceRow(
                        label: 'All sources',
                        count: activeStreams.length,
                        isSelected: selectedSourceName == 'All',
                        isLoading: false,
                        leadingIcon: Icons.layers_rounded,
                        onTap: () => setState(() => selectedSourceName = 'All'),
                      ),
                      const SizedBox(height: 4),
                      for (final prov in activeRows) ...[
                        _SidebarSourceRow(
                          label: prov.name,
                          count: prov.count,
                          isSelected: selectedSourceName == prov.name,
                          isLoading: prov.isLoading,
                          hasError: prov.isRealError,
                          errorText: prov.isNotFound ? null : prov.error,
                          onTap: () =>
                              setState(() => selectedSourceName = prov.name),
                        ),
                        const SizedBox(height: 3),
                      ],
                      if (zeroRows.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        FloxTvFocusable(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => setState(
                            () => _showZeroStreamProviders =
                                !_showZeroStreamProviders,
                          ),
                          builder: (_, focused) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: focused
                                  ? const Color(0x2400D4FF)
                                  : Colors.white.withValues(alpha: 0.03),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: focused
                                    ? kFloxTvAccent
                                    : Colors.white.withValues(alpha: 0.06),
                                width: focused ? 2.5 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  _showZeroStreamProviders
                                      ? Icons.expand_less_rounded
                                      : Icons.expand_more_rounded,
                                  size: 16,
                                  color: Colors.white54,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'No streams returned (${zeroRows.length})',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white54,
                                      fontSize: FloxTypography.badgeSize,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_showZeroStreamProviders) ...[
                          const SizedBox(height: 4),
                          for (final prov in zeroRows) ...[
                            _SidebarSourceRow(
                              label: prov.name,
                              count: prov.count,
                              isSelected: selectedSourceName == prov.name,
                              isLoading: prov.isLoading,
                              hasError: prov.isRealError,
                              errorText: prov.isNotFound ? null : prov.error,
                              onTap: () => setState(
                                () => selectedSourceName = prov.name,
                              ),
                            ),
                            const SizedBox(height: 3),
                          ],
                        ],
                      ],
                    ],
                  );
                },
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
              ),
              child: Row(
                children: [
                  if (activeLoading) ...[
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFF38BDF8),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        providerRows.isNotEmpty
                            ? 'Searching... ($completedCount/${providerRows.length})'
                            : 'Searching...',
                        style: const TextStyle(
                          color: Color(0xFF7DD3FC),
                          fontSize: FloxTypography.subtitleSize,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ] else ...[
                    const Icon(
                      Icons.check_circle_rounded,
                      size: 16,
                      color: Color(0xFF34D399),
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Search complete',
                        style: TextStyle(
                          color: Color(0xFF34D399),
                          fontSize: FloxTypography.subtitleSize,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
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

  Widget _posterFallback() {
    return Container(
      width: 52,
      height: 74,
      decoration: BoxDecoration(
        color: const Color(0xFF161D2E),
        borderRadius: BorderRadius.circular(8),
      ),
      child: const Icon(
        Icons.movie_creation_outlined,
        color: Colors.white38,
        size: 24,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Listenable> listenables = [
      if (widget.streamsListenable != null) widget.streamsListenable!,
      if (widget.loadingListenable != null) widget.loadingListenable!,
      if (widget.statusListenable != null) widget.statusListenable!,
      if (widget.diagnosticTraceListenable != null)
        widget.diagnosticTraceListenable!,
      if (widget.providerStatusesListenable != null)
        widget.providerStatusesListenable!,
    ];

    Widget buildContent() {
      final activeStreams = widget.streamsListenable?.value ?? widget.streams;
      final activeLoading = widget.loadingListenable?.value ?? widget.isLoading;
      final activeStatus = widget.statusListenable?.value ?? '';
      final diagnosticTrace = widget.diagnosticTraceListenable?.value ?? '';
      final rawStatuses =
          widget.providerStatusesListenable?.value ?? const [];
      final providerRows = _buildSidebarProviders(activeStreams, rawStatuses);

      final effectiveSource = (selectedSourceName == 'All' ||
              providerRows.any((p) => p.name == selectedSourceName))
          ? selectedSourceName
          : 'All';

      final filteredStreams = activeStreams.where((s) {
        if (effectiveSource != 'All' && s.providerName != effectiveSource) {
          return false;
        }
        return _matchesTitleFilter(s) &&
            _matchesQualityFilter(s) &&
            _matchesLanguageFilter(s) &&
            _matchesSubtitleFilter(s);
      }).toList();

      final visibleStreams = _applySort(filteredStreams);
      _scheduleBestStreamVerification(visibleStreams);
      if (!_requestedInitialCardFocus && visibleStreams.isNotEmpty) {
        _requestedInitialCardFocus = true;
      }

      final screenWidth = MediaQuery.of(context).size.width;
      final isWideLayout = screenWidth >= 720;
      final filterSummaryParts = <String>[
        if (selectedQualityFilter != _DebrifyQualityFilter.all)
          selectedQualityFilter.label,
        if (selectedLanguageFilter != 'All') selectedLanguageFilter,
        if (selectedSubtitleFilter != 'All')
          selectedSubtitleFilter == 'English CC / Subs' ? 'EN CC' : 'CC/Subs',
        if (exactTitleOnly) 'Exact',
      ];
      final filterLabel = filterSummaryParts.isEmpty
          ? 'Filter'
          : 'Filter (${filterSummaryParts.join(' Â· ')})';
      final titleWithYear = widget.releaseYear.isNotEmpty
          ? '${widget.title} (${widget.releaseYear})'
          : widget.title;

      return PopScope(
        canPop: true,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
              if (FloxTvBackCoordinator.tryDismissActiveTextInput(context)) {
                return KeyEventResult.handled;
              }
              if (_hasActiveFilters) {
                _resetAllFilters();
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
              child: Row(
                children: [
                  if (isWideLayout)
                    _buildLeftSidebar(
                      activeStreams: activeStreams,
                      providerRows: providerRows,
                      activeLoading: activeLoading,
                    ),
                  Expanded(
                    child: FocusTraversalGroup(
                      policy: OrderedTraversalPolicy(),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          isWideLayout ? 26 : 16,
                          20,
                          isWideLayout ? 28 : 16,
                          20,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                if (!isWideLayout) ...[
                                  FloxTvFocusable(
                                    focusNode: _detailsBackNode,
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () => Navigator.pop(context),
                                    builder: (_, focused) => Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: focused
                                            ? kFloxTvFocusFill
                                            : const Color(0xFF131824),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: focused
                                              ? kFloxTvAccent
                                              : Colors.white12,
                                        ),
                                        boxShadow: focused
                                            ? kFloxTvDoubleRingShadows
                                            : null,
                                      ),
                                      child: Icon(
                                        Icons.arrow_back_rounded,
                                        color: focused
                                            ? kFloxTvInvertedText
                                            : Colors.white,
                                        size: 18,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                ],
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Choose a source',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize:
                                              FloxTypography.screenTitleSize,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        sanitizeFloxDisplayText(
                                          widget.episodeLabel != null
                                              ? '$titleWithYear • ${widget.episodeLabel}'
                                              : titleWithYear,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.white
                                              .withValues(alpha: 0.62),
                                          fontSize:
                                              FloxTypography.bodyTitleSize,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF131824),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: Colors.white12),
                                  ),
                                  child: Text(
                                    '${visibleStreams.length} sources',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: FloxTypography.subtitleSize,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                FloxTvFocusable(
                                  focusNode: _diagnosticsBtnNode,
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () => setState(
                                    () => showDiagnostics = !showDiagnostics,
                                  ),
                                  builder: (_, focused) => Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: showDiagnostics
                                          ? const Color(0xFF38BDF8)
                                              .withValues(alpha: 0.16)
                                          : (focused
                                              ? kFloxTvFocusFill
                                              : const Color(0xFF131824)),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: focused || showDiagnostics
                                            ? const Color(0xFF38BDF8)
                                            : Colors.white12,
                                        width: focused ? 2.0 : 1.0,
                                      ),
                                      boxShadow: focused
                                          ? kFloxTvDoubleRingShadows
                                          : null,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.bug_report_outlined,
                                          size: 16,
                                          color: focused && !showDiagnostics
                                              ? kFloxTvInvertedText
                                              : (showDiagnostics
                                                  ? const Color(0xFF38BDF8)
                                                  : Colors.white70),
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          'Diagnostics',
                                          style: TextStyle(
                                            color: focused || showDiagnostics
                                                ? const Color(0xFF38BDF8)
                                                : Colors.white,
                                            fontSize:
                                                FloxTypography.subtitleSize,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                FloxTvFocusable(
                                  focusNode: _sortBtnNode,
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: _openSortPickerDialog,
                                  builder: (_, focused) => Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: focused
                                          ? kFloxTvFocusFill
                                          : const Color(0xFF131824),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: focused
                                            ? kFloxTvAccent
                                            : Colors.white12,
                                        width: focused ? 2.0 : 1.0,
                                      ),
                                      boxShadow: focused
                                          ? kFloxTvDoubleRingShadows
                                          : null,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.swap_vert_rounded,
                                          size: 16,
                                          color: focused
                                              ? kFloxTvInvertedText
                                              : Colors.white70,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          'Sort: ${selectedSort.label}',
                                          style: TextStyle(
                                            color: focused
                                                ? kFloxTvInvertedText
                                                : Colors.white,
                                            fontSize:
                                                FloxTypography.subtitleSize,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                FloxTvFocusable(
                                  focusNode: _filterBtnNode,
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: _openFilterPickerDialog,
                                  builder: (_, focused) => Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: filterSummaryParts.isNotEmpty
                                          ? const Color(0xFF38BDF8)
                                              .withValues(alpha: 0.16)
                                          : (focused
                                              ? kFloxTvFocusFill
                                              : const Color(0xFF131824)),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: focused ||
                                                filterSummaryParts.isNotEmpty
                                            ? const Color(0xFF38BDF8)
                                            : Colors.white12,
                                        width: focused ? 2.0 : 1.0,
                                      ),
                                      boxShadow: focused
                                          ? kFloxTvDoubleRingShadows
                                          : null,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.tune_rounded,
                                          size: 16,
                                          color: focused &&
                                                  filterSummaryParts.isEmpty
                                              ? kFloxTvInvertedText
                                              : (filterSummaryParts.isNotEmpty
                                                  ? const Color(0xFF38BDF8)
                                                  : Colors.white70),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          filterLabel,
                                          style: TextStyle(
                                            color: focused &&
                                                    filterSummaryParts.isEmpty
                                                ? kFloxTvInvertedText
                                                : (filterSummaryParts.isNotEmpty
                                                    ? const Color(0xFF38BDF8)
                                                    : Colors.white),
                                            fontSize:
                                                FloxTypography.subtitleSize,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                if (widget.onRefresh != null) ...[
                                  const SizedBox(width: 10),
                                  FloxTvFocusable(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: widget.onRefresh!,
                                    builder: (_, focused) => Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: focused
                                            ? kFloxTvFocusFill
                                            : const Color(0xFF131824),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: focused
                                              ? kFloxTvAccent
                                              : Colors.white12,
                                          width: focused ? 2.0 : 1.0,
                                        ),
                                      ),
                                      child: Icon(
                                        Icons.refresh_rounded,
                                        size: 18,
                                        color: focused
                                            ? kFloxTvAccent
                                            : Colors.white70,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            if (!isWideLayout && providerRows.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              SizedBox(
                                height: 34,
                                child: ListView(
                                  scrollDirection: Axis.horizontal,
                                  children: [
                                    _FilterChipFocusable(
                                      label:
                                          'All sources (${activeStreams.length})',
                                      selected: effectiveSource == 'All',
                                      onTap: () => setState(
                                        () => selectedSourceName = 'All',
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    for (final prov in providerRows) ...[
                                      _FilterChipFocusable(
                                        label: prov.isLoading
                                            ? '${prov.name} ...'
                                            : '${prov.name} (${prov.count})',
                                        selected: effectiveSource == prov.name,
                                        onTap: () => setState(
                                          () => selectedSourceName = prov.name,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                            if (showDiagnostics) ...[
                              const SizedBox(height: 10),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0E1420),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: diagnosticTrace.contains('IMDb: NONE') ||
                                            diagnosticTrace.contains(
                                                'Addons loaded: 0')
                                        ? const Color(0xFFF43F5E)
                                            .withValues(alpha: 0.45)
                                        : Colors.white12,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          diagnosticTrace
                                                  .contains('IMDb: NONE')
                                              ? Icons.warning_amber_rounded
                                              : Icons.monitor_heart_outlined,
                                          size: 14,
                                          color: diagnosticTrace
                                                  .contains('IMDb: NONE')
                                              ? const Color(0xFFFBBF24)
                                              : const Color(0xFF38BDF8),
                                        ),
                                        const SizedBox(width: 7),
                                        Expanded(
                                          child: Text(
                                            diagnosticTrace.isNotEmpty
                                                ? diagnosticTrace
                                                : (activeStatus.isNotEmpty
                                                    ? activeStatus
                                                    : 'Addons loaded: ${providerRows.length}'),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Color(0xFFCBD5E1),
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 7),
                                    if (providerRows.isEmpty)
                                      const Text(
                                        'Manifest 0 addons enabled/loaded — verify addons in Settings > Addons & Extensions.',
                                        style: TextStyle(
                                          color: Color(0xFFFCA5A5),
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      )
                                    else
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 5,
                                        children: [
                                          for (final prov in providerRows)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 3,
                                              ),
                                              decoration: BoxDecoration(
                                                color: prov.isLoading
                                                    ? const Color(0xFF38BDF8)
                                                        .withValues(alpha: 0.12)
                                                    : (prov.count > 0
                                                        ? const Color(
                                                                0xFF34D399)
                                                            .withValues(
                                                                alpha: 0.14)
                                                        : (prov.isRealError
                                                            ? const Color(
                                                                    0xFFF43F5E)
                                                                .withValues(
                                                                    alpha: 0.14)
                                                            : Colors.white
                                                                .withValues(
                                                                    alpha:
                                                                        0.06))),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                prov.isLoading
                                                    ? '${prov.name}: querying...'
                                                    : (prov.isNotFound &&
                                                            prov.count == 0
                                                        ? '${prov.name}: 0 streams (Not found)'
                                                        : (prov.isRealError
                                                            ? '${prov.name}: ${_shortProviderError(prov.error)}'
                                                            : '${prov.name}: ${prov.count} streams')),
                                                style: TextStyle(
                                                  color: prov.isLoading
                                                      ? const Color(0xFF7DD3FC)
                                                      : (prov.count > 0
                                                          ? const Color(
                                                              0xFF34D399)
                                                          : (prov.isRealError
                                                              ? const Color(
                                                                  0xFFFDA4AF)
                                                              : Colors
                                                                  .white60)),
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            Expanded(
                              child: visibleStreams.isEmpty
                                  ? Center(
                                      child: activeLoading
                                          ? const Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                CircularProgressIndicator(
                                                  color: Color(0xFF38BDF8),
                                                ),
                                                SizedBox(height: 14),
                                                Text(
                                                  'Querying Debrid, Stremio addons, Torrent engines, CloudStream & personal servers...',
                                                  textAlign: TextAlign.center,
                                                  style: TextStyle(
                                                    color: Colors.white70,
                                                    fontSize: FloxTypography
                                                        .bodyTitleSize,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ],
                                            )
                                          : Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  activeStreams.isEmpty
                                                      ? 'No streams returned by enabled providers.'
                                                      : 'No streams match the active filter.',
                                                  textAlign: TextAlign.center,
                                                  style: TextStyle(
                                                    color: Colors.white
                                                        .withValues(alpha: 0.72),
                                                    fontSize: FloxTypography
                                                        .sectionHeaderSize,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                if (activeStreams.isEmpty) ...[
                                                  const SizedBox(height: 12),
                                                  Container(
                                                    constraints:
                                                        const BoxConstraints(
                                                            maxWidth: 500),
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 16,
                                                      vertical: 12,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: const Color(
                                                          0xFF0E1420),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              12),
                                                      border: Border.all(
                                                        color: const Color(
                                                                0xFF38BDF8)
                                                            .withValues(
                                                                alpha: 0.35),
                                                      ),
                                                    ),
                                                    child: const Text(
                                                      'Tip: Install a Stremio addon that carries Indian streams in Settings → Addons & Extensions. Connecting Real-Debrid or TorBox in Settings → Connections can also make uncached titles playable.',
                                                      textAlign:
                                                          TextAlign.center,
                                                      style: TextStyle(
                                                        color:
                                                            Color(0xFFCBD5E1),
                                                        fontSize: 13,
                                                        height: 1.45,
                                                        fontWeight:
                                                            FontWeight.w500,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                                if (activeStatus.isNotEmpty) ...[
                                                  const SizedBox(height: 8),
                                                  Text(
                                                    activeStatus,
                                                    maxLines: 3,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    textAlign: TextAlign.center,
                                                    style: TextStyle(
                                                      color: Colors.white
                                                          .withValues(
                                                              alpha: 0.45),
                                                      fontSize: FloxTypography
                                                          .subtitleSize,
                                                    ),
                                                  ),
                                                ],
                                                const SizedBox(height: 14),
                                                Wrap(
                                                  spacing: 12,
                                                  children: [
                                                    if (_hasActiveFilters)
                                                      TextButton(
                                                        onPressed:
                                                            _resetAllFilters,
                                                        child: const Text(
                                                          'Reset Filters',
                                                          style: TextStyle(
                                                            color: Color(
                                                                0xFF38BDF8),
                                                            fontWeight:
                                                                FontWeight.w700,
                                                          ),
                                                        ),
                                                      ),
                                                    if (widget.onRefresh !=
                                                        null)
                                                      ElevatedButton.icon(
                                                        style: ElevatedButton
                                                            .styleFrom(
                                                          backgroundColor:
                                                              const Color(
                                                                  0xFF38BDF8),
                                                          foregroundColor:
                                                              const Color(
                                                                  0xFF090B10),
                                                        ),
                                                        onPressed:
                                                            widget.onRefresh,
                                                        icon: const Icon(
                                                          Icons.refresh_rounded,
                                                          size: 18,
                                                        ),
                                                        label: const Text(
                                                          'Retry / Refresh',
                                                          style: TextStyle(
                                                            fontWeight:
                                                                FontWeight.w800,
                                                          ),
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                    )
                                  : ListView.separated(
                                      itemCount: visibleStreams.length + 1,
                                      separatorBuilder: (ctx, idx) =>
                                          const SizedBox(height: 10),
                                      itemBuilder: (context, index) {
                                        if (index == 0) {
                                          final bestStream =
                                              _verifiedBestStream ??
                                                  visibleStreams.first;
                                          final bestPinned =
                                              widget.pinnedStream?.url ==
                                                      bestStream.url &&
                                                  widget.pinnedStream?.title ==
                                                      bestStream.title;
                                          return _PinnedBestStreamCard(
                                            stream: bestStream,
                                            probeState: _bestProbeState,
                                            autofocus: true,
                                            onPlay: () => widget
                                                .onSelectStream(bestStream),
                                            onOpenOptions: () =>
                                                _openTvStreamActionDialog(
                                              bestStream,
                                              bestPinned,
                                            ),
                                          );
                                        }
                                        final stream =
                                            visibleStreams[index - 1];
                                        final isPinned =
                                            widget.pinnedStream?.url ==
                                                    stream.url &&
                                                widget.pinnedStream?.title ==
                                                    stream.title;

                                        return _TvStreamSourceCard(
                                          stream: stream,
                                          isPinned: isPinned,
                                          showProviderName:
                                              effectiveSource == 'All',
                                          autofocus: false,
                                          onPlay: () =>
                                              widget.onSelectStream(stream),
                                          onOpenOptions: () =>
                                              _openTvStreamActionDialog(
                                            stream,
                                            isPinned,
                                          ),
                                        );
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

class _SidebarSourceRow extends StatelessWidget {
  final String label;
  final int count;
  final bool isSelected;
  final bool isLoading;
  final bool hasError;
  final String? errorText;
  final IconData? leadingIcon;
  final VoidCallback onTap;

  const _SidebarSourceRow({
    required this.label,
    required this.count,
    required this.isSelected,
    required this.isLoading,
    this.hasError = false,
    this.errorText,
    this.leadingIcon,
    required this.onTap,
  });

  String? get _shortErr {
    if (!hasError || errorText == null || errorText!.trim().isEmpty) return null;
    final err = errorText!.trim();
    final httpMatch = RegExp(r'HTTP\s*\d+').firstMatch(err);
    if (httpMatch != null) return httpMatch.group(0)!;
    final lower = err.toLowerCase();
    if (lower.contains('timeout')) return 'Timeout';
    if (lower.contains('skipped')) return 'Skipped';
    if (lower.contains('socket') || lower.contains('failed host')) return 'NetErr';
    return 'Err';
  }

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      builder: (_, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF1A253A)
              : (focused ? kFloxTvFocusFill : Colors.transparent),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: focused
                ? kFloxTvAccent
                : (isSelected
                    ? const Color(0xFF38BDF8).withValues(alpha: 0.45)
                    : Colors.transparent),
            width: focused ? 2.0 : 1.0,
          ),
        ),
        child: Row(
          children: [
            if (leadingIcon != null) ...[
              Icon(
                leadingIcon,
                size: 15,
                color: focused && !isSelected
                    ? kFloxTvInvertedText
                    : (isSelected
                        ? const Color(0xFF38BDF8)
                        : Colors.white60),
              ),
              const SizedBox(width: 8),
            ] else ...[
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isLoading
                      ? const Color(0xFF38BDF8)
                      : (count > 0
                          ? const Color(0xFF34D399)
                          : (hasError
                              ? const Color(0xFFF43F5E)
                              : Colors.white24)),
                ),
              ),
              const SizedBox(width: 9),
            ],
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isSelected || focused
                      ? Colors.white
                      : (count > 0 || isLoading
                          ? Colors.white.withValues(alpha: 0.85)
                          : Colors.white38),
                  fontSize: FloxTypography.bodyTitleSize,
                  fontWeight:
                      isSelected || focused ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 6),
            if (isLoading)
              const SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 1.8,
                  color: Color(0xFF38BDF8),
                ),
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 7,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: isSelected
                      ? const Color(0xFF38BDF8).withValues(alpha: 0.22)
                      : (_shortErr != null && count == 0
                          ? const Color(0xFFF43F5E).withValues(alpha: 0.16)
                          : Colors.white.withValues(alpha: 0.07)),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _shortErr != null && count == 0 ? _shortErr! : '$count',
                  style: TextStyle(
                    color: isSelected
                        ? const Color(0xFF7DD3FC)
                        : (_shortErr != null && count == 0
                            ? const Color(0xFFFDA4AF)
                            : (count > 0 ? Colors.white70 : Colors.white38)),
                    fontSize: FloxTypography.badgeSize,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ModalOptionRow extends StatelessWidget {
  final String label;
  final bool isSelected;
  final bool autofocus;
  final IconData icon;
  final VoidCallback onTap;

  const _ModalOptionRow({
    required this.label,
    required this.isSelected,
    this.autofocus = false,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      autofocus: autofocus,
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      builder: (_, focused) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF1A253A)
              : (focused ? kFloxTvFocusFill : Colors.white.withValues(alpha: 0.04)),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: focused
                ? kFloxTvAccent
                : (isSelected ? const Color(0xFF38BDF8) : Colors.white12),
            width: focused ? 2.0 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: focused && !isSelected
                  ? kFloxTvInvertedText
                  : (isSelected ? const Color(0xFF38BDF8) : Colors.white60),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: focused && !isSelected
                      ? kFloxTvInvertedText
                      : Colors.white,
                  fontSize: FloxTypography.bodyTitleSize,
                  fontWeight:
                      isSelected ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
            if (isSelected)
              const Icon(
                Icons.check_rounded,
                size: 18,
                color: Color(0xFF38BDF8),
              ),
          ],
        ),
      ),
    );
  }
}

class _FilterChipFocusable extends StatelessWidget {
  final String label;
  final bool selected;
  final bool autofocus;
  final VoidCallback onTap;

  const _FilterChipFocusable({
    required this.label,
    required this.selected,
    this.autofocus = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      autofocus: autofocus,
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      builder: (_, focused) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF38BDF8)
              : (focused ? kFloxTvFocusFill : const Color(0xFF101520)),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: focused || selected
                ? const Color(0xFF38BDF8)
                : Colors.white12,
            width: focused ? 2.0 : 1.0,
          ),
          boxShadow: focused ? kFloxTvDoubleRingShadows : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected
                ? Colors.black
                : (focused ? kFloxTvInvertedText : Colors.white70),
            fontSize: FloxTypography.subtitleSize,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _PinnedBestStreamCard extends StatefulWidget {
  final ResolvedStreamOption stream;
  final _BestStreamProbeState probeState;
  final bool autofocus;
  final VoidCallback onPlay;
  final VoidCallback onOpenOptions;

  const _PinnedBestStreamCard({
    required this.stream,
    required this.probeState,
    this.autofocus = true,
    required this.onPlay,
    required this.onOpenOptions,
  });

  @override
  State<_PinnedBestStreamCard> createState() => _PinnedBestStreamCardState();
}

class _PinnedBestStreamCardState extends State<_PinnedBestStreamCard> {
  bool isFocused = false;

  @override
  Widget build(BuildContext context) {
    final isChecking = widget.probeState == _BestStreamProbeState.checking;
    final isVerified = widget.probeState == _BestStreamProbeState.verified;
    final statusColor = isVerified
        ? const Color(0xFF34D399)
        : (isChecking ? const Color(0xFF00D4FF) : const Color(0xFF7DD3FC));

    final resBadge = widget.stream.resolutionBadge;
    final audioBadge = widget.stream.audioBadge;
    final subBadge = widget.stream.subtitleBadge;
    final providerLabel = widget.stream.providerBadgeLabel;
    final sizeLabel = widget.stream.effectiveFileSizeLabel;

    final Color resBg = resBadge.rank >= 4
        ? const Color(0xFFA855F7).withValues(alpha: 0.22)
        : resBadge.rank == 3
            ? const Color(0xFF06B6D4).withValues(alpha: 0.20)
            : resBadge.rank == 2
                ? const Color(0xFF3B82F6).withValues(alpha: 0.20)
                : Colors.white.withValues(alpha: 0.08);
    final Color resFg = resBadge.rank >= 4
        ? const Color(0xFFD8B4FE)
        : resBadge.rank == 3
            ? const Color(0xFF67E8F9)
            : resBadge.rank == 2
                ? const Color(0xFF93C5FD)
                : resBadge.confirmed
                    ? Colors.white
                    : Colors.white60;
    final Color resBorder = resBadge.confirmed
        ? resFg.withValues(alpha: 0.45)
        : Colors.white.withValues(alpha: 0.14);

    final Color audioBg = audioBadge.confirmed
        ? const Color(0xFF34D399).withValues(alpha: 0.20)
        : audioBadge.isUnknown
            ? Colors.white.withValues(alpha: 0.07)
            : const Color(0xFFF59E0B).withValues(alpha: 0.20);
    final Color audioFg = audioBadge.confirmed
        ? const Color(0xFF34D399)
        : audioBadge.isUnknown
            ? Colors.white60
            : const Color(0xFFFBBF24);
    final Color audioBorder = audioBadge.confirmed
        ? const Color(0xFF34D399).withValues(alpha: 0.55)
        : audioBadge.isUnknown
            ? Colors.white.withValues(alpha: 0.14)
            : const Color(0xFFF59E0B).withValues(alpha: 0.45);

    final Color subBg = subBadge.confirmed
        ? const Color(0xFF00D4FF).withValues(alpha: 0.18)
        : subBadge.isUnknown
            ? Colors.white.withValues(alpha: 0.07)
            : const Color(0xFFFB7185).withValues(alpha: 0.18);
    final Color subFg = subBadge.confirmed
        ? const Color(0xFF00D4FF)
        : subBadge.isUnknown
            ? Colors.white60
            : const Color(0xFFFDA4AF);
    final Color subBorder = subBadge.confirmed
        ? const Color(0xFF00D4FF).withValues(alpha: 0.55)
        : subBadge.isUnknown
            ? Colors.white.withValues(alpha: 0.14)
            : const Color(0xFFFB7185).withValues(alpha: 0.45);

    return Focus(
      autofocus: widget.autofocus,
      onFocusChange: (f) {
        setState(() => isFocused = f);
        if (f) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted ||
                !isFocused ||
                Focus.maybeOf(context)?.hasFocus != true) {
              return;
            }
            Scrollable.ensureVisible(
              context,
              alignment: 0.25,
              duration: const Duration(milliseconds: 100),
              curve: Curves.easeOut,
            );
          });
        }
      },
      onKeyEvent: (_, event) {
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
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isFocused
                  ? const [Color(0xFF162844), Color(0xFF102438)]
                  : const [Color(0xFF0F1B2E), Color(0xFF0B1524)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isFocused
                  ? const Color(0xFF00D4FF)
                  : statusColor.withValues(alpha: isVerified ? 0.72 : 0.45),
              width: isFocused ? 2.2 : 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: (isFocused ? const Color(0xFF00D4FF) : statusColor)
                    .withValues(alpha: isFocused ? 0.28 : 0.10),
                blurRadius: isFocused ? 18 : 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: isFocused
                      ? statusColor
                      : statusColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  isVerified
                      ? Icons.verified_rounded
                      : Icons.play_arrow_rounded,
                  color: isFocused ? const Color(0xFF090B10) : statusColor,
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          isVerified
                              ? 'Best Stream Available • Verified'
                              : (isChecking
                                  ? 'Best Stream Available • Checking…'
                                  : 'Best Stream Available'),
                          style: TextStyle(
                            color: statusColor,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.3,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: statusColor.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (isChecking) ...[
                                SizedBox(
                                  width: 10,
                                  height: 10,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.6,
                                    color: statusColor,
                                  ),
                                ),
                                const SizedBox(width: 5),
                              ] else if (isVerified) ...[
                                Icon(
                                  Icons.check_circle_rounded,
                                  size: 12,
                                  color: statusColor,
                                ),
                                const SizedBox(width: 4),
                              ],
                              Text(
                                isVerified
                                    ? 'Verified'
                                    : (isChecking ? 'Checking…' : 'Best Match'),
                                style: TextStyle(
                                  color: statusColor,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      sanitizeFloxDisplayText(widget.stream.releaseDisplayName),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _buildCriteriaPill(
                          label: resBadge.label,
                          bg: resBg,
                          fg: resFg,
                          border: resBorder,
                        ),
                        _buildCriteriaPill(
                          label: audioBadge.label,
                          bg: audioBg,
                          fg: audioFg,
                          border: audioBorder,
                          icon: audioBadge.confirmed
                              ? Icons.volume_up_rounded
                              : (audioBadge.isUnknown
                                  ? Icons.help_outline_rounded
                                  : Icons.translate_rounded),
                        ),
                        _buildCriteriaPill(
                          label: subBadge.label,
                          bg: subBg,
                          fg: subFg,
                          border: subBorder,
                          icon: subBadge.confirmed
                              ? Icons.subtitles_rounded
                              : (subBadge.isUnknown
                                  ? Icons.help_outline_rounded
                                  : Icons.subtitles_off_outlined),
                        ),
                        if (providerLabel != null)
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
                              providerLabel,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        if (sizeLabel.isNotEmpty)
                          Text(
                            sizeLabel,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.68),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Icon(
                Icons.play_circle_filled_rounded,
                size: 28,
                color: isFocused ? const Color(0xFF00D4FF) : statusColor,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCriteriaPill({
    required String label,
    required Color bg,
    required Color fg,
    required Color border,
    IconData? icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: border, width: 1.0),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11.5, color: fg),
            const SizedBox(width: 3.5),
          ],
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _TvStreamSourceCard extends StatefulWidget {
  final ResolvedStreamOption stream;
  final bool isPinned;
  final bool showProviderName;
  final bool autofocus;
  final VoidCallback onPlay;
  final VoidCallback onOpenOptions;

  const _TvStreamSourceCard({
    required this.stream,
    required this.isPinned,
    this.showProviderName = true,
    this.autofocus = false,
    required this.onPlay,
    required this.onOpenOptions,
  });

  @override
  State<_TvStreamSourceCard> createState() => _TvStreamSourceCardState();
}

class _TvStreamSourceCardState extends State<_TvStreamSourceCard> {
  bool isFocused = false;

  static ({Color bg, Color fg}) _tagColors(String rawTag) {
    final t = rawTag.toUpperCase();
    if (t.contains('RD+') ||
        t.contains('TB+') ||
        t.contains('AD+') ||
        t.contains('PM+') ||
        t.contains('CACHED') ||
        t.contains('INSTANT')) {
      return (
        bg: const Color(0xFF34D399).withValues(alpha: 0.16),
        fg: const Color(0xFF34D399),
      );
    }
    if (t.contains('REMUX')) {
      return (
        bg: const Color(0xFFF59E0B).withValues(alpha: 0.18),
        fg: const Color(0xFFFBBF24),
      );
    }
    if (t.contains('4K') || t.contains('2160')) {
      return (
        bg: const Color(0xFFA855F7).withValues(alpha: 0.18),
        fg: const Color(0xFFD8B4FE),
      );
    }
    if (t.contains('1080')) {
      return (
        bg: const Color(0xFF06B6D4).withValues(alpha: 0.18),
        fg: const Color(0xFF67E8F9),
      );
    }
    if (t.contains('DOLBY VISION') || t == 'DV' || t.contains('HDR')) {
      return (
        bg: const Color(0xFFE879F9).withValues(alpha: 0.16),
        fg: const Color(0xFFF0ABFC),
      );
    }
    if (t.contains('BLURAY') || t.contains('WEB-DL') || t.contains('WEBRIP')) {
      return (
        bg: const Color(0xFF3B82F6).withValues(alpha: 0.16),
        fg: const Color(0xFF93C5FD),
      );
    }
    if (t.contains('IMAX')) {
      return (
        bg: const Color(0xFF818CF8).withValues(alpha: 0.18),
        fg: const Color(0xFFA5B4FC),
      );
    }
    if (t.contains('ATMOS') || t.contains('DTS') || t.contains('DD+')) {
      return (
        bg: const Color(0xFFFB7185).withValues(alpha: 0.16),
        fg: const Color(0xFFFDA4AF),
      );
    }
    if (t.contains('HEVC') || t.contains('AV1')) {
      return (
        bg: const Color(0xFF2DD4BF).withValues(alpha: 0.14),
        fg: const Color(0xFF5EEAD4),
      );
    }
    if (t.contains('NATIVE ONLY')) {
      return (
        bg: const Color(0xFFF97316).withValues(alpha: 0.16),
        fg: const Color(0xFFFDBA74),
      );
    }
    return (
      bg: Colors.white.withValues(alpha: 0.08),
      fg: Colors.white70,
    );
  }

  String _buildMetadataLine() {
    final parts = <String>[];
    final size = widget.stream.effectiveFileSizeLabel;
    if (size.isNotEmpty) parts.add(size);
    if (widget.stream.seeders != null) {
      parts.add('â†‘ ${widget.stream.seeders}');
    }
    if (widget.stream.leechers != null) {
      parts.add('â†“ ${widget.stream.leechers}');
    }
    if (widget.stream.trackerName.isNotEmpty) {
      parts.add(widget.stream.trackerName);
    } else if (widget.stream.addonName.isNotEmpty &&
        widget.stream.addonName != widget.stream.providerName) {
      parts.add(widget.stream.addonName);
    }
    if (widget.stream.ageLabel.isNotEmpty) {
      parts.add(widget.stream.ageLabel);
    }
    if (parts.isEmpty) {
      parts.add(widget.stream.isCachedDebrid ? 'Instant Debrid' : widget.stream.providerName);
    }
    return parts.join(' Â· ');
  }

  @override
  Widget build(BuildContext context) {
    final visibleTags = widget.stream.qualityBadges
        .where(
          (b) =>
              b != '[STREMIO]' &&
              b != '[EXTERNAL]' &&
              b != '[TORRENT]' &&
              b != '[CLOUDSTREAM]',
        )
        .toList();
    final resBadge = widget.stream.resolutionBadge;
    final audioBadge = widget.stream.audioBadge;
    final subBadge = widget.stream.subtitleBadge;
    final hasResTagInVisible = visibleTags.any((t) {
      final u = t.toUpperCase();
      return u == '4K' ||
          u.contains('2160') ||
          u.contains('1080') ||
          u.contains('720') ||
          u == '480P' ||
          u == 'SD';
    });

    return Focus(
      autofocus: widget.autofocus,
      onFocusChange: (f) {
        setState(() => isFocused = f);
        if (f) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted ||
                !isFocused ||
                Focus.maybeOf(context)?.hasFocus != true) {
              return;
            }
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
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: isFocused
                ? const Color(0xFF1A2234)
                : const Color(0xFF111622),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isFocused
                  ? const Color(0xFF00D4FF)
                  : widget.isPinned
                      ? const Color(0xFF34D399)
                      : Colors.white12,
              width: isFocused ? 2.0 : (widget.isPinned ? 1.5 : 1.0),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: isFocused
                      ? const Color(0xFF38BDF8)
                      : (widget.stream.isCachedDebrid
                          ? const Color(0xFF34D399).withValues(alpha: 0.16)
                          : const Color(0xFFF43F5E).withValues(alpha: 0.14)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  widget.stream.isCachedDebrid
                      ? Icons.bolt_rounded
                      : Icons.play_arrow_rounded,
                  color: isFocused
                      ? const Color(0xFF090B10)
                      : (widget.stream.isCachedDebrid
                          ? const Color(0xFF34D399)
                          : const Color(0xFFF43F5E)),
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sanitizeFloxDisplayText(widget.stream.releaseDisplayName),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      sanitizeFloxDisplayText(_buildMetadataLine()),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.62),
                        fontSize: FloxTypography.subtitleSize,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 5,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (widget.showProviderName)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF38BDF8)
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              widget.stream.providerName,
                              style: const TextStyle(
                                color: Color(0xFF7DD3FC),
                                fontSize: FloxTypography.badgeSize,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        if (!hasResTagInVisible)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              resBadge.label,
                              style: TextStyle(
                                color: resBadge.confirmed
                                    ? Colors.white
                                    : Colors.white54,
                                fontSize: FloxTypography.badgeSize,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: audioBadge.confirmed
                                ? const Color(0xFF34D399)
                                    .withValues(alpha: 0.18)
                                : audioBadge.isUnknown
                                    ? Colors.white.withValues(alpha: 0.07)
                                    : const Color(0xFFF59E0B)
                                        .withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            audioBadge.label,
                            style: TextStyle(
                              color: audioBadge.confirmed
                                  ? const Color(0xFF34D399)
                                  : audioBadge.isUnknown
                                      ? Colors.white54
                                      : const Color(0xFFFBBF24),
                              fontSize: FloxTypography.badgeSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: subBadge.confirmed
                                ? const Color(0xFF00D4FF)
                                    .withValues(alpha: 0.16)
                                : subBadge.isUnknown
                                    ? Colors.white.withValues(alpha: 0.07)
                                    : const Color(0xFFFB7185)
                                        .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            subBadge.label,
                            style: TextStyle(
                              color: subBadge.confirmed
                                  ? const Color(0xFF00D4FF)
                                  : subBadge.isUnknown
                                      ? Colors.white54
                                      : const Color(0xFFFDA4AF),
                              fontSize: FloxTypography.badgeSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        for (final b in visibleTags)
                          Builder(
                            builder: (_) {
                              final c = _tagColors(b);
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: c.bg,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  b,
                                  style: TextStyle(
                                    color: c.fg,
                                    fontSize: FloxTypography.badgeSize,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              );
                            },
                          ),
                        for (final lang in widget.stream.detectedLanguages
                            .where((l) => l != 'English'))
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              lang.toUpperCase(),
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: FloxTypography.badgeSize,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        if (widget.isPinned)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF34D399)
                                  .withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: const Text(
                              'PINNED',
                              style: TextStyle(
                                color: Color(0xFF34D399),
                                fontSize: FloxTypography.badgeSize,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              IconButton(
                tooltip: 'Options (Pin / External Player)',
                onPressed: widget.onOpenOptions,
                icon: Icon(
                  Icons.more_vert_rounded,
                  color: isFocused ? Colors.white : Colors.white54,
                  size: 20,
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


class _FloxActorProfileModal extends StatefulWidget {
  final CastCreditEntry person;
  final Future<TmdbActorProfile?> profileFuture;
  final ValueChanged<TmdbPersonCreditItem> onOpenTitle;

  const _FloxActorProfileModal({
    required this.person,
    required this.profileFuture,
    required this.onOpenTitle,
  });

  @override
  State<_FloxActorProfileModal> createState() => _FloxActorProfileModalState();
}

class _FloxActorProfileModalState extends State<_FloxActorProfileModal> {
  static const Color _accent = Color(0xFF00D4FF);
  bool _bioExpanded = false;

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: FocusScope(
        autofocus: true,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
              Navigator.of(context).pop();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Container(
            constraints: BoxConstraints(
              maxWidth: 920,
              maxHeight: (screenSize.height * 0.86).clamp(420.0, 820.0),
            ),
            decoration: BoxDecoration(
              color: const Color(0xEB0D1322),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.14),
                width: 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.65),
                  blurRadius: 36,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: FutureBuilder<TmdbActorProfile?>(
                future: widget.profileFuture,
                builder: (context, snapshot) {
                  final loading =
                      snapshot.connectionState == ConnectionState.waiting;
                  final profile = snapshot.data;
                  final displayName = profile?.name.isNotEmpty == true
                      ? profile!.name
                      : widget.person.name;
                  final portraitUrl =
                      profile?.profileUrl ?? widget.person.avatarUrl;
                  final bio = profile?.biography ?? '';
                  final birthParts = <String>[
                    if (profile?.birthday?.isNotEmpty == true)
                      'Born ${profile!.birthday}',
                    if (profile?.placeOfBirth?.isNotEmpty == true)
                      profile!.placeOfBirth!,
                  ];

                  return FocusTraversalGroup(
                    policy: OrderedTraversalPolicy(),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(14),
                                child: Container(
                                  width: 112,
                                  height: 152,
                                  color: Colors.white.withValues(alpha: 0.08),
                                  child: portraitUrl != null &&
                                          portraitUrl.isNotEmpty
                                      ? Image.network(
                                          portraitUrl,
                                          fit: BoxFit.cover,
                                          filterQuality: FilterQuality.high,
                                          webHtmlElementStrategy:
                                              WebHtmlElementStrategy.prefer,
                                          errorBuilder: (_, _, _) => Center(
                                            child: Text(
                                              displayName.isNotEmpty
                                                  ? displayName[0].toUpperCase()
                                                  : '?',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 32,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                        )
                                      : Center(
                                          child: Text(
                                            displayName.isNotEmpty
                                                ? displayName[0].toUpperCase()
                                                : '?',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 32,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                ),
                              ),
                              const SizedBox(width: 20),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            displayName,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 24,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        FloxTvFocusable(
                                          autofocus: true,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          onTap: () =>
                                              Navigator.of(context).pop(),
                                          builder: (context, focused) =>
                                              Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 8,
                                            ),
                                            decoration: BoxDecoration(
                                              color: focused
                                                  ? const Color(0xFF162032)
                                                  : Colors.white
                                                      .withValues(alpha: 0.08),
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              border: Border.all(
                                                color: focused
                                                    ? _accent
                                                    : Colors.white24,
                                                width: focused ? 2.0 : 1.0,
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.close_rounded,
                                                  size: 16,
                                                  color: focused
                                                      ? _accent
                                                      : Colors.white,
                                                ),
                                                const SizedBox(width: 6),
                                                const Text(
                                                  'Close',
                                                  style: TextStyle(
                                                    color: Colors.white,
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 13,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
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
                                            color:
                                                _accent.withValues(alpha: 0.16),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: Border.all(
                                              color: _accent
                                                  .withValues(alpha: 0.45),
                                            ),
                                          ),
                                          child: Text(
                                            widget.person.roleLabel,
                                            style: const TextStyle(
                                              color: _accent,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                        if (birthParts.isNotEmpty)
                                          Text(
                                            birthParts.join(' • '),
                                            style: TextStyle(
                                              color: Colors.white
                                                  .withValues(alpha: 0.65),
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    if (bio.isNotEmpty) ...[
                                      Text(
                                        bio,
                                        maxLines: _bioExpanded ? null : 4,
                                        overflow: _bioExpanded
                                            ? TextOverflow.visible
                                            : TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.white
                                              .withValues(alpha: 0.84),
                                          fontSize: 13.5,
                                          height: 1.45,
                                        ),
                                      ),
                                      if (bio.length > 180) ...[
                                        const SizedBox(height: 8),
                                        FloxTvFocusable(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          onTap: () => setState(
                                            () => _bioExpanded = !_bioExpanded,
                                          ),
                                          builder: (context, focused) =>
                                              Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: focused
                                                  ? const Color(0xFF162032)
                                                  : Colors.white
                                                      .withValues(alpha: 0.06),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: focused
                                                    ? _accent
                                                    : Colors.white24,
                                              ),
                                            ),
                                            child: Text(
                                              _bioExpanded ? 'Less' : 'More',
                                              style: TextStyle(
                                                color: focused
                                                    ? _accent
                                                    : Colors.white,
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ] else if (!loading) ...[
                                      Text(
                                        FloxSettingsStore.tmdbApiKey
                                                .trim()
                                                .isEmpty
                                            ? 'Add a TMDB API key in Settings to load full actor biography and filmography.'
                                            : 'Biography not available on TMDB for this credit.',
                                        style: TextStyle(
                                          color: Colors.white
                                              .withValues(alpha: 0.58),
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (loading) ...[
                            const SizedBox(height: 28),
                            const Center(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: _accent,
                                    ),
                                  ),
                                  SizedBox(width: 12),
                                  Text(
                                    'Loading actor biography & filmography...',
                                    style: TextStyle(
                                      color: Colors.white70,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ] else if (profile != null) ...[
                            if (profile.movies.isNotEmpty) ...[
                              const SizedBox(height: 22),
                              _buildCreditRail(
                                heading: 'Movies (${profile.movies.length})',
                                items: profile.movies,
                              ),
                            ],
                            if (profile.series.isNotEmpty) ...[
                              const SizedBox(height: 20),
                              _buildCreditRail(
                                heading: 'Series (${profile.series.length})',
                                items: profile.series,
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCreditRail({
    required String heading,
    required List<TmdbPersonCreditItem> items,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          heading,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 238,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final item = items[index];
              return FloxTvFocusable(
                borderRadius: BorderRadius.circular(14),
                onTap: () => widget.onOpenTitle(item),
                builder: (context, focused) => Container(
                  width: 126,
                  decoration: BoxDecoration(
                    color: focused
                        ? const Color(0xFF162032)
                        : const Color(0x940D1322),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: focused
                          ? _accent
                          : Colors.white.withValues(alpha: 0.12),
                      width: focused ? 2.2 : 1.0,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            FloxPosterArtwork(
                              primaryUrl: item.posterUrl,
                              title: item.title,
                              cacheWidth: 320,
                              showTitleInFallback: false,
                            ),
                            if (item.rating.isNotEmpty)
                              Positioned(
                                top: 6,
                                right: 6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.78),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '★ ${item.rating}',
                                    style: const TextStyle(
                                      color: Color(0xFFFBBF24),
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 7, 8, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              [
                                if (item.releaseYear.isNotEmpty)
                                  item.releaseYear,
                                if (item.character.isNotEmpty)
                                  item.character,
                              ].join(' • '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: focused
                                    ? _accent
                                    : Colors.white.withValues(alpha: 0.6),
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
        ),
      ],
    );
  }
}
