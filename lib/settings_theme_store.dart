import 'package:flutter/material.dart';

class FloxLookPreset {
  final String id;
  final String name;
  final String tagline;
  final Color background;
  final Color surface;
  final Color focusFill;
  final Color accent;
  final Color secondaryAccent;
  final Color textPrimary;
  final Color border;

  const FloxLookPreset({
    required this.id,
    required this.name,
    required this.tagline,
    required this.background,
    required this.surface,
    required this.focusFill,
    required this.accent,
    required this.secondaryAccent,
    required this.textPrimary,
    required this.border,
  });
}

class FloxCollectionEntry {
  final String id;
  final String name;
  final String sourceLabel;
  final List<String> itemIds;
  final String? gifPreviewUrl;
  bool isEnabled;

  FloxCollectionEntry({
    required this.id,
    required this.name,
    this.sourceLabel = 'Local',
    this.itemIds = const [],
    this.gifPreviewUrl,
    this.isEnabled = true,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'sourceLabel': sourceLabel,
        'itemIds': itemIds,
        'gifPreviewUrl': gifPreviewUrl,
        'isEnabled': isEnabled,
      };

  factory FloxCollectionEntry.fromJson(Map<String, dynamic> json) {
    return FloxCollectionEntry(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Collection').toString(),
      sourceLabel: (json['sourceLabel'] ?? 'Local').toString(),
      itemIds: (json['itemIds'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      gifPreviewUrl: json['gifPreviewUrl'] as String?,
      isEnabled: json['isEnabled'] != false,
    );
  }
}

class FloxExtendedSettingsStore {
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);
  static void notifyChanged() => revision.value++;

  // ================= METADATA =================
  static String metaCoreProvider = 'TMDB';
  static String metaGenresProvider = 'TMDB';
  static String metaRatingsProvider = 'IMDb';
  static String metaPosterProvider = 'TMDB';
  static String metaBackdropProvider = 'TMDB';
  static String metaLogoProvider = 'TMDB';
  static String metaCastProvider = 'IMDb';
  static String metaTrailersProvider = 'Current behaviour';
  static String metaEpisodesProvider = 'TMDB';
  static String metaEpisodeArtworkProvider = 'Current behaviour';
  static String metaRecommendationsProvider = 'Current behaviour';
  static bool metaUseOtherSourcesFallback = true;
  static String metaLanguage = 'English';
  static String metaArtworkLanguage = 'Same as metadata';
  static String metaTrailerLanguage = 'Same as metadata';
  static String metaCountryRegion = 'United States';
  static bool metaOptFranchiseCollections = true;
  static bool metaOptActorDirectorPages = true;
  static bool metaOptStudioNetworkBrowsing = true;
  static bool metaOptWhereToWatch = true;
  static bool metaOptTmdbDiscovery = true;
  static bool metaPreferLogoOverText = true;
  static bool metaIncludeAdult = false;
  static bool metaShowProviderBadges = true;
  static bool metaAutoFetchClearLogos = true;
  static bool metaAutoFetchCastPortraits = true;

  // ================= DEBRID PLAYBACK CHOICE =================
  static String preferredDebridProvider = '';

  static void restoreMetadataDefaults() {
    metaCoreProvider = 'TMDB';
    metaGenresProvider = 'TMDB';
    metaRatingsProvider = 'IMDb';
    metaPosterProvider = 'TMDB';
    metaBackdropProvider = 'TMDB';
    metaLogoProvider = 'TMDB';
    metaCastProvider = 'IMDb';
    metaTrailersProvider = 'Current behaviour';
    metaEpisodesProvider = 'TMDB';
    metaEpisodeArtworkProvider = 'Current behaviour';
    metaRecommendationsProvider = 'Current behaviour';
    metaUseOtherSourcesFallback = true;
    metaLanguage = 'English';
    metaArtworkLanguage = 'Same as metadata';
    metaTrailerLanguage = 'Same as metadata';
    metaCountryRegion = 'United States';
    metaOptFranchiseCollections = true;
    metaOptActorDirectorPages = true;
    metaOptStudioNetworkBrowsing = true;
    metaOptWhereToWatch = true;
    metaOptTmdbDiscovery = true;
    metaPreferLogoOverText = true;
    metaIncludeAdult = false;
    metaShowProviderBadges = true;
    metaAutoFetchClearLogos = true;
    metaAutoFetchCastPortraits = true;
    notifyChanged();
  }

  // ================= APPEARANCE (7 FLOX LOOKS + TOKENS) =================
  static const List<FloxLookPreset> lookPresets = [
    FloxLookPreset(
      id: 'flox_classic',
      name: 'OmiaTV Classic',
      tagline: 'Signature midnight canvas & cyan telemetry focus',
      background: Color(0xFF090B10),
      surface: Color(0xFF111520),
      focusFill: Color(0xFF162032),
      accent: Color(0xFF38BDF8),
      secondaryAccent: Color(0xFFF43F5E),
      textPrimary: Color(0xFFF8FAFC),
      border: Color(0x2838BDF8),
    ),
    FloxLookPreset(
      id: 'spotlight',
      name: 'Spotlight',
      tagline: 'High-contrast silver & crimson theatrical stage',
      background: Color(0xFF0A0B0F),
      surface: Color(0xFF141720),
      focusFill: Color(0xFF211722),
      accent: Color(0xFFF43F5E),
      secondaryAccent: Color(0xFFF8FAFC),
      textPrimary: Color(0xFFF8FAFC),
      border: Color(0x33F43F5E),
    ),
    FloxLookPreset(
      id: 'midnight_signal',
      name: 'Midnight Signal',
      tagline: 'Deep twilight cobalt glass with telemetry blue',
      background: Color(0xFF060B16),
      surface: Color(0xFF0E172A),
      focusFill: Color(0xFF172744),
      accent: Color(0xFF60A5FA),
      secondaryAccent: Color(0xFF38BDF8),
      textPrimary: Color(0xFFF1F5F9),
      border: Color(0x3060A5FA),
    ),
    FloxLookPreset(
      id: 'console',
      name: 'Console',
      tagline: 'Crisp emerald slate inspired by living-room consoles',
      background: Color(0xFF070D0C),
      surface: Color(0xFF101917),
      focusFill: Color(0xFF132924),
      accent: Color(0xFF34D399),
      secondaryAccent: Color(0xFF10B981),
      textPrimary: Color(0xFFF8FAFC),
      border: Color(0x3034D399),
    ),
    FloxLookPreset(
      id: 'cinema',
      name: 'Cinema',
      tagline: 'Warm mastering-room amber on dark graphite',
      background: Color(0xFF0B0A08),
      surface: Color(0xFF15130F),
      focusFill: Color(0xFF282012),
      accent: Color(0xFFFBBF24),
      secondaryAccent: Color(0xFFF59E0B),
      textPrimary: Color(0xFFFFFBEB),
      border: Color(0x33FBBF24),
    ),
    FloxLookPreset(
      id: 'neon_arcade',
      name: 'Neon Arcade',
      tagline: 'Electric ultraviolet glow with arcade magenta',
      background: Color(0xFF090812),
      surface: Color(0xFF131122),
      focusFill: Color(0xFF221A3D),
      accent: Color(0xFFA78BFA),
      secondaryAccent: Color(0xFFF43F5E),
      textPrimary: Color(0xFFF8FAFC),
      border: Color(0x33A78BFA),
    ),
    FloxLookPreset(
      id: 'quiet_hours',
      name: 'Quiet Hours',
      tagline: 'Zero-glare OLED black for late-night viewing',
      background: Color(0xFF000000),
      surface: Color(0xFF0B0D12),
      focusFill: Color(0xFF141B29),
      accent: Color(0xFFE2E8F0),
      secondaryAccent: Color(0xFF38BDF8),
      textPrimary: Color(0xFFFFFFFF),
      border: Color(0x28FFFFFF),
    ),
  ];

  static String activeLookId = 'flox_classic';
  static int? tokenBgOverride;
  static int? tokenSurfaceOverride;
  static int? tokenAccentOverride;
  static int? tokenFocusFillOverride;
  static int? tokenTextOverride;
  static int? tokenBorderOverride;
  static int? tokenProgressOverride;
  static int? tokenCalloutOverride;

  static String tokenShapeCorners = 'Rounded';
  static String tokenShapeButtons = 'Pill';
  static String tokenTypeTitles = 'Bold Display';
  static String tokenTypeBody = 'Clean Sans';
  static String tokenFocusCursor = 'Glow Ring';
  static String tokenMotionCharacter = 'Fluid';
  static String tokenMotionEntrances = 'Fade & Scale';
  static String tokenMotionIdle = 'Subtle Pulse';
  static String tokenSurfacesSeparation = 'Glass Borders';
  static String tokenSurfacesScrims = 'Deep Cinema';
  static String tokenArtworkFrames = 'Bordered';
  static String tokenArtworkGrade = 'Balanced';
  static String tokenArtworkRoomColor = 'Adaptive';
  static bool tokenAccentFromArtwork = false;
  static String tokenTextureFilmGrain = 'Off';
  static String tokenTextureSheen = 'Subtle';
  static String tokenTextureVignette = 'Medium';
  static String tokenTextureFocusGlow = 'Soft';
  static String tokenFeedbackSoundHaptics = 'Subtle';
  static String tokenFeedbackWhileLoading = 'Shimmer';

  static String appearanceThemeMode = 'Dark Cinema';
  static String themeTextBrightness = 'Standard';
  static int appFontSize = 10;
  static String themeLaunchAnimation = 'OmiaTV Pulse';
  static String screenLayoutDensity = 'Balanced';
  static String layoutHome = 'Hero + Rails';
  static String layoutDiscover = 'Poster Grid';
  static String layoutCollectionStyle = 'Cards';
  static String layoutDetailsPage = 'Cinema Hero';
  static String layoutSidebarStyle = 'Frosted Floating';
  static String layoutIptvAppearance = 'Modern Guide';
  static String layoutFloxTv = 'Channel Cards';
  static String layoutPlayerGuide = 'Bottom Dock';
  static String layoutPlayLoader = 'Minimal Ring';
  static String layoutParentsGuide = 'Category Cards';
  static String layoutProfilePicker = 'Portrait Cards';
  static String displayScreenSize = 'Fit 100%';
  static String displayRendering = 'Hardware (HW)';
  static String displayHeroArtworkQuality = 'Original (4K)';
  static String playerControlsStyle = 'OmiaTV Modern';
  static String floxTvPlayerStyle = 'Channel Overlay';
  static String homeHeroLayout = 'Edge-to-Edge Bottom';
  static double displayOverscanPx = 0.0;
  static double focusRingWidth = 2.0;
  static double cardCornerRadius = 12.0;
  static bool showPosterRatings = true;
  static String playerOsdStyle = 'Floating Pill';
  static int playerOsdTimeoutSec = 5;

  static FloxLookPreset get currentPreset => lookPresets.firstWhere(
        (l) => l.id == activeLookId,
        orElse: () => lookPresets.first,
      );

  static Color get effectiveBackground =>
      tokenBgOverride != null ? Color(tokenBgOverride!) : currentPreset.background;
  static Color get effectiveSurface =>
      tokenSurfaceOverride != null ? Color(tokenSurfaceOverride!) : currentPreset.surface;
  static Color get effectiveAccent =>
      tokenAccentOverride != null ? Color(tokenAccentOverride!) : currentPreset.accent;
  static Color get effectiveFocusFill =>
      tokenFocusFillOverride != null ? Color(tokenFocusFillOverride!) : currentPreset.focusFill;
  static Color get effectiveTextPrimary =>
      tokenTextOverride != null ? Color(tokenTextOverride!) : currentPreset.textPrimary;
  static Color get effectiveBorder =>
      tokenBorderOverride != null ? Color(tokenBorderOverride!) : currentPreset.border;

  static void selectLook(String id) {
    activeLookId = id;
    tokenBgOverride = null;
    tokenSurfaceOverride = null;
    tokenAccentOverride = null;
    tokenFocusFillOverride = null;
    tokenTextOverride = null;
    tokenBorderOverride = null;
    tokenProgressOverride = null;
    tokenCalloutOverride = null;
    notifyChanged();
  }

  static void resetAppearanceEverything() {
    activeLookId = 'flox_classic';
    tokenBgOverride = null;
    tokenSurfaceOverride = null;
    tokenAccentOverride = null;
    tokenFocusFillOverride = null;
    tokenTextOverride = null;
    tokenBorderOverride = null;
    tokenProgressOverride = null;
    tokenCalloutOverride = null;
    tokenShapeCorners = 'Rounded';
    tokenShapeButtons = 'Pill';
    tokenTypeTitles = 'Bold Display';
    tokenTypeBody = 'Clean Sans';
    tokenFocusCursor = 'Glow Ring';
    tokenMotionCharacter = 'Fluid';
    tokenMotionEntrances = 'Fade & Scale';
    tokenMotionIdle = 'Subtle Pulse';
    tokenSurfacesSeparation = 'Glass Borders';
    tokenSurfacesScrims = 'Deep Cinema';
    tokenArtworkFrames = 'Bordered';
    tokenArtworkGrade = 'Balanced';
    tokenArtworkRoomColor = 'Adaptive';
    tokenAccentFromArtwork = false;
    tokenTextureFilmGrain = 'Off';
    tokenTextureSheen = 'Subtle';
    tokenTextureVignette = 'Medium';
    tokenTextureFocusGlow = 'Soft';
    tokenFeedbackSoundHaptics = 'Subtle';
    tokenFeedbackWhileLoading = 'Shimmer';
    appearanceThemeMode = 'Dark Cinema';
    themeTextBrightness = 'Standard';
    appFontSize = 10;
    themeLaunchAnimation = 'OmiaTV Pulse';
    screenLayoutDensity = 'Balanced';
    layoutHome = 'Hero + Rails';
    layoutDiscover = 'Poster Grid';
    layoutCollectionStyle = 'Cards';
    layoutDetailsPage = 'Cinema Hero';
    layoutSidebarStyle = 'Frosted Floating';
    layoutIptvAppearance = 'Modern Guide';
    layoutFloxTv = 'Channel Cards';
    layoutPlayerGuide = 'Bottom Dock';
    layoutPlayLoader = 'Minimal Ring';
    layoutParentsGuide = 'Category Cards';
    layoutProfilePicker = 'Portrait Cards';
    displayScreenSize = 'Fit 100%';
    displayRendering = 'Hardware (HW)';
    displayHeroArtworkQuality = 'Original (4K)';
    playerControlsStyle = 'OmiaTV Modern';
    floxTvPlayerStyle = 'Channel Overlay';
    homeHeroLayout = 'Edge-to-Edge Bottom';
    displayOverscanPx = 0.0;
    focusRingWidth = 2.0;
    cardCornerRadius = 12.0;
    showPosterRatings = true;
    playerOsdStyle = 'Floating Pill';
    playerOsdTimeoutSec = 5;
    notifyChanged();
  }

  // ================= PLAYBACK + SUBTITLES (NESTED) =================
  static bool autoPlayNextEpisode = true;
  static bool confirmNextEpisode = true;
  static int resumeThresholdSec = 30;
  static int markWatchedPercent = 90;
  static int markMoviesWatchedPercent = 90;
  static int markEpisodesWatchedPercent = 90;
  static bool playbackSkipIntrosCredits = true;
  static String playbackTimestampProvider = 'IntroDB';
  static String playbackConnectionPatience = 'Normal (10s)';
  static String playbackStreamBuffer = 'Default (Recommended)';
  static String playbackIptvDecoder = 'Hardware (MediaCodec)';
  static bool playbackAllowSystemAudioEffects = true;
  static String playbackNightModeLabel = 'Off';
  static List<String> subtitlePriorityOrder = [
    'Embedded subtitles',
    'opensubtitles PRO',
    'OpenSubtitles v3',
    'SubDL',
    'Addons',
  ];
  static String normalizeSkipMode(String? raw) {
    final lower = (raw ?? '').trim().toLowerCase();
    if (lower == 'no button' || lower == 'off' || lower == 'none') {
      return 'No button';
    }
    if (lower == 'skip by itself' ||
        lower == 'auto' ||
        lower == 'auto-skip' ||
        lower == 'auto skip') {
      return 'Skip by itself';
    }
    return 'Button';
  }

  static bool saveWatchHistory = true;
  static String skipIntroMode = 'Button';
  static String skipRecapMode = 'Button';
  static String skipCreditsMode = 'Button';
  static bool alwaysShowClockWhileWatching = true;
  static bool playTrailerBehindDetailsArtwork = true;
  static String networkBufferProfile = 'Balanced (12s)';
  static int streamTimeoutSec = 10;
  static bool autoReconnectStream = true;
  static bool showOsdCodecBadges = true;
  static bool dimBackgroundOnPause = true;
  static String matchFrameRateMode = 'Start & Stop';
  static String hdrToneMapping = 'Auto / Native';
  static String defaultAspectRatio = 'Fit';
  static String preferredAudioLang = 'English';
  static bool audioPassthrough = true;
  static bool blurLockedPosters = false;
  static String audioCompatibilityMode = 'Auto'; // 'Auto' | 'Stereo PCM Compatibility' | 'Software Decode'
  static String videoOutputMode = 'Auto'; // 'Auto' | 'Texture' | 'Software Fallback'
  static int nightModeDrcLevel = 0; // 0 = Off, 1..7 levels

  static String get nativeAudioCompatibilityMode {
    switch (audioCompatibilityMode) {
      case 'Stereo PCM Compatibility':
        return 'stereo_pcm';
      case 'Software Decode':
        return 'software';
      default:
        return 'auto';
    }
  }

  static String get nativeVideoOutputMode {
    switch (videoOutputMode) {
      case 'Texture':
        return 'texture';
      case 'Software Fallback':
        return 'software';
      default:
        return 'auto';
    }
  }

  // Nested Subtitles inside Playback
  static String preferredSubLang = 'English';
  static String secondarySubLang = 'Off';
  static bool autoSelectSubtitles = true;
  static bool externalSubtitleLookup = true;
  static String subtitleFontFamily = 'Roboto';
  static String subtitleCustomFontPath = '';
  static double subtitleFontSize = 18.0;
  static String subtitleTextColor = '#FFFFFF';
  static bool subtitleBold = true;
  static double subtitleBgOpacity = 0.55;
  static String subtitleEdgeStyle = 'Drop Shadow';
  static double subtitleBottomMargin = 32.0;
  static String subtitlePosition = 'top'; // 'top' (below clock) | 'bottom'
  static int subtitleMaxLines = 2; // 1 | 2

  // ================= HOME & DISPLAY + FLOX KEYBOARD =================
  static bool useFloxKeyboard = true;
  static bool homeAutoRotateHero = true;
  static int homeHeroRotateSec = 9;
  static bool homeShowContinueWatching = true;
  static bool homeShowTrackerUpNext = true;
  static bool homeShowWatchlistRow = true;
  static bool homeShowCollectionsRow = true;
  static bool homeShowCardTrailers = true;
  static String homeRowDensity = 'Compact';

  // ================= COLLECTIONS =================
  static final List<FloxCollectionEntry> collections = [
    FloxCollectionEntry(
      id: 'flox_4k_hdr_showcase',
      name: 'OmiaTV 4K HDR Showcase',
      sourceLabel: 'Built-in',
      itemIds: ['tt15239678', 'tt0816692', 'tt15398776'],
    ),
    FloxCollectionEntry(
      id: 'weekend_binge',
      name: 'Weekend Watchlist',
      sourceLabel: 'Profile',
      itemIds: ['tt0903747', 'tt5491994'],
    ),
  ];
  static bool hideCollectionNames = false;
  static String collectionGifMode = 'On Focus Only';
  static bool collectionTabbedFolders = true;

  // ================= FLOX IPTV & SPORTS HUB =================
  static String iptvActivePlaylistId = 'all';
  static String iptvAutoUpdateMode = 'active_only'; // 'active_only' | 'multiple'
  static List<String> iptvMultiPlaylistIds = [];
  static bool iptvAutoSyncOnLogin = true;
  static String iptvAutoUpdateInterval = 'Every 24 hours';
  static String iptvStandbyUpdates = 'Not required';
  static int iptvEpgPastRetentionDays = 7;
  static bool iptvHideNewGroupsOnUpdate = false;

  static Duration? get iptvAutoUpdateIntervalDuration {
    switch (iptvAutoUpdateInterval) {
      case 'Every 6 hours':
        return const Duration(hours: 6);
      case 'Every 12 hours':
        return const Duration(hours: 12);
      case 'Every 24 hours':
        return const Duration(hours: 24);
      case 'Every 48 hours':
        return const Duration(hours: 48);
      case 'Manual':
        return null;
      default:
        return const Duration(hours: 24);
    }
  }

  // FLOX IPTV Display
  static List<String> iptvTvTabOrder = [
    'Channels',
    'Favorites',
    'Recent',
    'EPG',
    'Categories',
  ];
  static List<String> iptvMoviesOrder = [
    'Last added',
    'Recent releases',
    'Trending',
    'Popular',
  ];
  static List<String> iptvSeriesOrder = [
    'Last added',
    'Recent releases',
    'Trending',
    'Popular',
  ];
  static bool iptvShowLastAdded = true;
  static bool iptvShowRecentReleases = true;
  static bool iptvShowTrending = true;
  static bool iptvShowPopular = true;

  static bool iptvShowBanner = true;
  static bool iptvBannerChangesWithHover = true;
  static int iptvBannerItems = 6;
  static int iptvBannerRotationSec = 8;
  static bool iptvBannerAutoRotation = true;

  static String iptvContentMatchingMode =
      'ID first, then name if needed';
  static bool iptvHideUnavailableContent = false;
  static bool iptvShowUnavailableBadge = true;

  // Group & Channel Visibility
  static List<String> iptvCustomGroups = ['Sports Hub', '4K Movies', 'Kids'];
  static String iptvGroupSortMode = 'Original order'; // 'Original order' | 'Sort A-Z'
  static bool iptvStripGroupAffixes = false;
  static List<String> iptvHiddenGroups = [];
  static List<String> iptvHiddenChannelIds = [];
  static List<String> iptvChannelOrderIds = [];
  static bool iptvParentalUnlocked = false;

  // Player, Network & Remote Shortcuts
  static String iptvScreenLayout = 'Schedule beside the list'; // 'Classic' | 'Schedule beside the list' | 'Guide grid'
  static String iptvStartOnMode = 'All channels';
  static bool iptvHomeScreenEnabled = true;
  static bool iptvSeparateMoviesSeries = true;
  static bool iptvResumeLastChannel = false;
  static bool iptvResumeFullscreen = false;
  static double iptvEpgTimeOffsetHours = 0.0;
  static String iptvChannelZappingMode = 'Up / Down in Full Screen';
  static String iptvUpArrowDirection = 'Next channel';
  static String iptvHoldOkAction = 'Channel menu / Catch-up';
  static String iptvDoubleOkAction = 'Show EPG & Quick Menu';
  static String externalPlayerApp = 'flox';
  static String playbackFormat = 'hls'; // 'auto' | 'hls' | 'mpegts'
  static final ValueNotifier<String> playbackFormatNotifier =
      ValueNotifier<String>('hls');
  static String videoDecoder = 'hardware'; // 'hardware' | 'software' | 'auto'
  static final ValueNotifier<String> videoDecoderNotifier =
      ValueNotifier<String>('hardware');
  static String dolbyVisionMode = 'auto'; // 'auto' | 'hevc' | 'hdr10'
  static final ValueNotifier<String> dolbyVisionModeNotifier =
      ValueNotifier<String>('auto');
  static bool playbackLearningEnabled = true;
  static Map<String, Map<String, dynamic>> learnedChannelWorkarounds = {};
  static String iptvDeliveryFormat = 'HLS (.m3u8)';
  static String iptvHlsBuffering = 'Default (recommended)';
  static bool iptvLocalTimeshift = false;
  static bool iptvAutoFramerateTv = true;
  static bool iptvAutoFramerateVod = true;
  static bool autoAttachIptvSubtitles = true;
  static bool aiLiveCaptionsBeta = false;
  static String iptvUserAgent = 'VLC/3.0.20 LibVLC/3.0.20';
  static String iptvDnsProvider = 'System DNS';
  static bool iptvDohEnabled = false;
  static String iptvDohUrl = 'https://cloudflare-dns.com/dns-query';

  static String iptvShortcutOk = 'Play / Open Channel';
  static String iptvShortcutDirections = 'Switch Category / Seek 10s';
  static String iptvShortcutVodPlayer = 'Seekr Scrub & -10s/+10s';
  static String iptvShortcutColorButtons =
      'Guide / Favorites / Record / Sources';
  static String iptvBackupDestination = 'Local Device Storage';

  // Sports Hub Visibility & Order
  static List<String> iptvSportsOrder = [
    'Football',
    'American football',
    'Basketball',
    'Boxing',
    'Cricket',
    'Motor racing',
    'Tennis',
    'Fights',
  ];
  static List<String> iptvDisabledSports = [];

  static String normalizePlaybackFormat(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower == 'hls' || lower.contains('m3u8')) return 'hls';
    if (lower == 'mpegts' || lower == 'ts' || lower.contains('mpeg-ts')) {
      return 'mpegts';
    }
    return 'auto';
  }

  static void setPlaybackFormat(String raw, {bool syncDelivery = true}) {
    final normalized = normalizePlaybackFormat(raw);
    playbackFormat = normalized;
    if (playbackFormatNotifier.value != normalized) {
      playbackFormatNotifier.value = normalized;
    }
    if (syncDelivery) {
      if (normalized == 'hls') {
        iptvDeliveryFormat = 'HLS (.m3u8)';
      } else if (normalized == 'mpegts') {
        iptvDeliveryFormat = 'Transport Stream (.ts)';
      }
    }
    notifyChanged();
  }

  static String normalizeVideoDecoder(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower == 'software' ||
        lower.contains('software') ||
        lower.contains('ffmpeg') ||
        lower == 'no') {
      return 'software';
    }
    if (lower == 'auto' || lower == 'auto-safe') {
      return 'auto';
    }
    return 'hardware';
  }

  static void setVideoDecoder(String raw) {
    final normalized = normalizeVideoDecoder(raw);
    videoDecoder = normalized;
    if (videoDecoderNotifier.value != normalized) {
      videoDecoderNotifier.value = normalized;
    }
    playbackIptvDecoder = switch (normalized) {
      'software' => 'Software (FFmpeg)',
      'auto' => 'Auto',
      _ => 'Hardware (MediaCodec)',
    };
    notifyChanged();
  }

  static String normalizeDolbyVisionMode(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower == 'hevc' || lower.contains('hevc')) return 'hevc';
    if (lower == 'hdr10' || lower.contains('hdr10') || lower.contains('sdr')) {
      return 'hdr10';
    }
    return 'auto';
  }

  static void setDolbyVisionMode(String raw) {
    final normalized = normalizeDolbyVisionMode(raw);
    dolbyVisionMode = normalized;
    if (dolbyVisionModeNotifier.value != normalized) {
      dolbyVisionModeNotifier.value = normalized;
    }
    notifyChanged();
  }

  static Map<String, dynamic>? getLearnedWorkaround(String streamKey) {
    if (!playbackLearningEnabled) return null;
    final key = streamKey.trim();
    if (key.isEmpty) return null;
    final entry = learnedChannelWorkarounds[key];
    if (entry == null) return null;
    return Map<String, dynamic>.from(entry);
  }

  static void recordLearnedWorkaround(
    String streamKey, {
    String? videoDecoderOverride,
    String? dolbyVisionOverride,
    String? reason,
  }) {
    if (!playbackLearningEnabled) return;
    final key = streamKey.trim();
    if (key.isEmpty) return;
    final existing = Map<String, dynamic>.from(
      learnedChannelWorkarounds[key] ?? const <String, dynamic>{},
    );
    if (videoDecoderOverride != null && videoDecoderOverride.trim().isNotEmpty) {
      existing['videoDecoder'] = normalizeVideoDecoder(videoDecoderOverride);
    }
    if (dolbyVisionOverride != null && dolbyVisionOverride.trim().isNotEmpty) {
      existing['dolbyVisionMode'] =
          normalizeDolbyVisionMode(dolbyVisionOverride);
    }
    if (reason != null && reason.trim().isNotEmpty) {
      existing['reason'] = reason.trim();
    }
    existing['updatedAt'] = DateTime.now().toIso8601String();
    learnedChannelWorkarounds[key] = existing;
    notifyChanged();
  }

  static void resetPlaybackLearning() {
    learnedChannelWorkarounds.clear();
    notifyChanged();
  }

  static void resetIptvSectionOrderDefaults() {
    iptvTvTabOrder = ['Channels', 'Favorites', 'Recent', 'EPG', 'Categories'];
    iptvMoviesOrder = ['Last added', 'Recent releases', 'Trending', 'Popular'];
    iptvSeriesOrder = ['Last added', 'Recent releases', 'Trending', 'Popular'];
    notifyChanged();
  }

  static void resetIptvVisibleSectionsDefaults() {
    iptvShowLastAdded = true;
    iptvShowRecentReleases = true;
    iptvShowTrending = true;
    iptvShowPopular = true;
    notifyChanged();
  }

  static void resetIptvBannerDefaults() {
    iptvShowBanner = true;
    iptvBannerChangesWithHover = true;
    iptvBannerItems = 6;
    iptvBannerRotationSec = 8;
    iptvBannerAutoRotation = true;
    notifyChanged();
  }

  static void resetIptvAvailabilityDefaults() {
    iptvContentMatchingMode = 'ID first, then name if needed';
    iptvHideUnavailableContent = false;
    iptvShowUnavailableBadge = true;
    notifyChanged();
  }

  static void resetIptvShortcutDefaults() {
    iptvShortcutOk = 'Play / Open Channel';
    iptvShortcutDirections = 'Switch Category / Seek 10s';
    iptvShortcutVodPlayer = 'Seekr Scrub & -10s/+10s';
    iptvShortcutColorButtons = 'Guide / Favorites / Record / Sources';
    notifyChanged();
  }

  static void resetSportsDefaults() {
    iptvSportsOrder = [
      'Football',
      'American football',
      'Basketball',
      'Boxing',
      'Cricket',
      'Motor racing',
      'Tennis',
      'Fights',
    ];
    iptvDisabledSports = [];
    notifyChanged();
  }

  static Map<String, dynamic> toJson() => {
        'metaCoreProvider': metaCoreProvider,
        'metaGenresProvider': metaGenresProvider,
        'metaRatingsProvider': metaRatingsProvider,
        'metaPosterProvider': metaPosterProvider,
        'metaBackdropProvider': metaBackdropProvider,
        'metaLogoProvider': metaLogoProvider,
        'metaCastProvider': metaCastProvider,
        'metaTrailersProvider': metaTrailersProvider,
        'metaEpisodesProvider': metaEpisodesProvider,
        'metaEpisodeArtworkProvider': metaEpisodeArtworkProvider,
        'metaRecommendationsProvider': metaRecommendationsProvider,
        'metaUseOtherSourcesFallback': metaUseOtherSourcesFallback,
        'metaLanguage': metaLanguage,
        'metaArtworkLanguage': metaArtworkLanguage,
        'metaTrailerLanguage': metaTrailerLanguage,
        'metaCountryRegion': metaCountryRegion,
        'metaOptFranchiseCollections': metaOptFranchiseCollections,
        'metaOptActorDirectorPages': metaOptActorDirectorPages,
        'metaOptStudioNetworkBrowsing': metaOptStudioNetworkBrowsing,
        'metaOptWhereToWatch': metaOptWhereToWatch,
        'metaOptTmdbDiscovery': metaOptTmdbDiscovery,
        'preferredDebridProvider': preferredDebridProvider,
        'metaPreferLogoOverText': metaPreferLogoOverText,
        'metaIncludeAdult': metaIncludeAdult,
        'metaShowProviderBadges': metaShowProviderBadges,
        'metaAutoFetchClearLogos': metaAutoFetchClearLogos,
        'metaAutoFetchCastPortraits': metaAutoFetchCastPortraits,
        'activeLookId': activeLookId,
        'tokenBgOverride': tokenBgOverride,
        'tokenSurfaceOverride': tokenSurfaceOverride,
        'tokenAccentOverride': tokenAccentOverride,
        'tokenFocusFillOverride': tokenFocusFillOverride,
        'tokenTextOverride': tokenTextOverride,
        'tokenBorderOverride': tokenBorderOverride,
        'tokenProgressOverride': tokenProgressOverride,
        'tokenCalloutOverride': tokenCalloutOverride,
        'tokenShapeCorners': tokenShapeCorners,
        'tokenShapeButtons': tokenShapeButtons,
        'tokenTypeTitles': tokenTypeTitles,
        'tokenTypeBody': tokenTypeBody,
        'tokenFocusCursor': tokenFocusCursor,
        'tokenMotionCharacter': tokenMotionCharacter,
        'tokenMotionEntrances': tokenMotionEntrances,
        'tokenMotionIdle': tokenMotionIdle,
        'tokenSurfacesSeparation': tokenSurfacesSeparation,
        'tokenSurfacesScrims': tokenSurfacesScrims,
        'tokenArtworkFrames': tokenArtworkFrames,
        'tokenArtworkGrade': tokenArtworkGrade,
        'tokenArtworkRoomColor': tokenArtworkRoomColor,
        'tokenAccentFromArtwork': tokenAccentFromArtwork,
        'tokenTextureFilmGrain': tokenTextureFilmGrain,
        'tokenTextureSheen': tokenTextureSheen,
        'tokenTextureVignette': tokenTextureVignette,
        'tokenTextureFocusGlow': tokenTextureFocusGlow,
        'tokenFeedbackSoundHaptics': tokenFeedbackSoundHaptics,
        'tokenFeedbackWhileLoading': tokenFeedbackWhileLoading,
        'appearanceThemeMode': appearanceThemeMode,
        'themeTextBrightness': themeTextBrightness,
        'appFontSize': appFontSize,
        'themeLaunchAnimation': themeLaunchAnimation,
        'screenLayoutDensity': screenLayoutDensity,
        'layoutHome': layoutHome,
        'layoutDiscover': layoutDiscover,
        'layoutCollectionStyle': layoutCollectionStyle,
        'layoutDetailsPage': layoutDetailsPage,
        'layoutSidebarStyle': layoutSidebarStyle,
        'layoutIptvAppearance': layoutIptvAppearance,
        'layoutFloxTv': layoutFloxTv,
        'layoutPlayerGuide': layoutPlayerGuide,
        'layoutPlayLoader': layoutPlayLoader,
        'layoutParentsGuide': layoutParentsGuide,
        'layoutProfilePicker': layoutProfilePicker,
        'displayScreenSize': displayScreenSize,
        'displayRendering': displayRendering,
        'displayHeroArtworkQuality': displayHeroArtworkQuality,
        'playerControlsStyle': playerControlsStyle,
        'floxTvPlayerStyle': floxTvPlayerStyle,
        'homeHeroLayout': homeHeroLayout,
        'displayOverscanPx': displayOverscanPx,
        'focusRingWidth': focusRingWidth,
        'cardCornerRadius': cardCornerRadius,
        'showPosterRatings': showPosterRatings,
        'playerOsdStyle': playerOsdStyle,
        'playerOsdTimeoutSec': playerOsdTimeoutSec,
        'autoPlayNextEpisode': autoPlayNextEpisode,
        'confirmNextEpisode': confirmNextEpisode,
        'resumeThresholdSec': resumeThresholdSec,
        'markWatchedPercent': markWatchedPercent,
        'markMoviesWatchedPercent': markMoviesWatchedPercent,
        'markEpisodesWatchedPercent': markEpisodesWatchedPercent,
        'playbackSkipIntrosCredits': playbackSkipIntrosCredits,
        'playbackTimestampProvider': playbackTimestampProvider,
        'playbackConnectionPatience': playbackConnectionPatience,
        'playbackStreamBuffer': playbackStreamBuffer,
        'playbackIptvDecoder': playbackIptvDecoder,
        'playbackAllowSystemAudioEffects': playbackAllowSystemAudioEffects,
        'playbackNightModeLabel': playbackNightModeLabel,
        'subtitlePriorityOrder': subtitlePriorityOrder,
        'saveWatchHistory': saveWatchHistory,
        'skipIntroMode': skipIntroMode,
        'skipRecapMode': skipRecapMode,
        'skipCreditsMode': skipCreditsMode,
        'alwaysShowClockWhileWatching': alwaysShowClockWhileWatching,
        'playTrailerBehindDetailsArtwork': playTrailerBehindDetailsArtwork,
        'networkBufferProfile': networkBufferProfile,
        'streamTimeoutSec': streamTimeoutSec,
        'autoReconnectStream': autoReconnectStream,
        'showOsdCodecBadges': showOsdCodecBadges,
        'dimBackgroundOnPause': dimBackgroundOnPause,
        'matchFrameRateMode': matchFrameRateMode,
        'hdrToneMapping': hdrToneMapping,
        'defaultAspectRatio': defaultAspectRatio,
        'preferredAudioLang': preferredAudioLang,
        'audioPassthrough': audioPassthrough,
        'blurLockedPosters': blurLockedPosters,
        'audioCompatibilityMode': audioCompatibilityMode,
        'videoOutputMode': videoOutputMode,
        'nightModeDrcLevel': nightModeDrcLevel,
        'preferredSubLang': preferredSubLang,
        'secondarySubLang': secondarySubLang,
        'autoSelectSubtitles': autoSelectSubtitles,
        'externalSubtitleLookup': externalSubtitleLookup,
        'subtitleFontFamily': subtitleFontFamily,
        'subtitleCustomFontPath': subtitleCustomFontPath,
        'subtitleFontSize': subtitleFontSize,
        'subtitleTextColor': subtitleTextColor,
        'subtitleBold': subtitleBold,
        'subtitleBgOpacity': subtitleBgOpacity,
        'subtitleEdgeStyle': subtitleEdgeStyle,
        'subtitleBottomMargin': subtitleBottomMargin,
        'subtitlePosition': subtitlePosition,
        'subtitleMaxLines': subtitleMaxLines,
        'useFloxKeyboard': useFloxKeyboard,
        'homeAutoRotateHero': homeAutoRotateHero,
        'homeHeroRotateSec': homeHeroRotateSec,
        'homeShowContinueWatching': homeShowContinueWatching,
        'homeShowTrackerUpNext': homeShowTrackerUpNext,
        'homeShowWatchlistRow': homeShowWatchlistRow,
        'homeShowCollectionsRow': homeShowCollectionsRow,
        'homeShowCardTrailers': homeShowCardTrailers,
        'homeRowDensity': homeRowDensity,
        'collections': collections.map((c) => c.toJson()).toList(),
        'hideCollectionNames': hideCollectionNames,
        'collectionGifMode': collectionGifMode,
        'collectionTabbedFolders': collectionTabbedFolders,
        'iptvActivePlaylistId': iptvActivePlaylistId,
        'iptvAutoUpdateMode': iptvAutoUpdateMode,
        'iptvMultiPlaylistIds': iptvMultiPlaylistIds,
        'iptvAutoSyncOnLogin': iptvAutoSyncOnLogin,
        'iptvAutoUpdateInterval': iptvAutoUpdateInterval,
        'iptvStandbyUpdates': iptvStandbyUpdates,
        'iptvEpgPastRetentionDays': iptvEpgPastRetentionDays,
        'iptvHideNewGroupsOnUpdate': iptvHideNewGroupsOnUpdate,
        'iptvTvTabOrder': iptvTvTabOrder,
        'iptvMoviesOrder': iptvMoviesOrder,
        'iptvSeriesOrder': iptvSeriesOrder,
        'iptvShowLastAdded': iptvShowLastAdded,
        'iptvShowRecentReleases': iptvShowRecentReleases,
        'iptvShowTrending': iptvShowTrending,
        'iptvShowPopular': iptvShowPopular,
        'iptvShowBanner': iptvShowBanner,
        'iptvBannerChangesWithHover': iptvBannerChangesWithHover,
        'iptvBannerItems': iptvBannerItems,
        'iptvBannerRotationSec': iptvBannerRotationSec,
        'iptvBannerAutoRotation': iptvBannerAutoRotation,
        'iptvContentMatchingMode': iptvContentMatchingMode,
        'iptvHideUnavailableContent': iptvHideUnavailableContent,
        'iptvShowUnavailableBadge': iptvShowUnavailableBadge,
        'iptvCustomGroups': iptvCustomGroups,
        'iptvGroupSortMode': iptvGroupSortMode,
        'iptvStripGroupAffixes': iptvStripGroupAffixes,
        'iptvHiddenGroups': iptvHiddenGroups,
        'iptvHiddenChannelIds': iptvHiddenChannelIds,
        'iptvChannelOrderIds': iptvChannelOrderIds,
        'iptvParentalUnlocked': iptvParentalUnlocked,
        'iptvDeliveryFormat': iptvDeliveryFormat,
        'playbackFormat': playbackFormat,
        'videoDecoder': videoDecoder,
        'dolbyVisionMode': dolbyVisionMode,
        'playbackLearningEnabled': playbackLearningEnabled,
        'learnedChannelWorkarounds': learnedChannelWorkarounds,
        'iptvHlsBuffering': iptvHlsBuffering,
        'iptvLocalTimeshift': iptvLocalTimeshift,
        'iptvAutoFramerateTv': iptvAutoFramerateTv,
        'iptvAutoFramerateVod': iptvAutoFramerateVod,
        'autoAttachIptvSubtitles': autoAttachIptvSubtitles,
        'aiLiveCaptionsBeta': aiLiveCaptionsBeta,
        'iptvScreenLayout': iptvScreenLayout,
        'iptvStartOnMode': iptvStartOnMode,
        'iptvHomeScreenEnabled': iptvHomeScreenEnabled,
        'iptvSeparateMoviesSeries': iptvSeparateMoviesSeries,
        'iptvResumeLastChannel': iptvResumeLastChannel,
        'iptvResumeFullscreen': iptvResumeFullscreen,
        'iptvEpgTimeOffsetHours': iptvEpgTimeOffsetHours,
        'iptvChannelZappingMode': iptvChannelZappingMode,
        'iptvUpArrowDirection': iptvUpArrowDirection,
        'iptvHoldOkAction': iptvHoldOkAction,
        'iptvDoubleOkAction': iptvDoubleOkAction,
        'externalPlayerApp': externalPlayerApp,
        'iptvUserAgent': iptvUserAgent,
        'iptvDnsProvider': iptvDnsProvider,
        'iptvDohEnabled': iptvDohEnabled,
        'iptvDohUrl': iptvDohUrl,
        'iptvShortcutOk': iptvShortcutOk,
        'iptvShortcutDirections': iptvShortcutDirections,
        'iptvShortcutVodPlayer': iptvShortcutVodPlayer,
        'iptvShortcutColorButtons': iptvShortcutColorButtons,
        'iptvBackupDestination': iptvBackupDestination,
        'iptvSportsOrder': iptvSportsOrder,
        'iptvDisabledSports': iptvDisabledSports,
      };

  static void loadFromJson(Map<String, dynamic> m) {
    metaCoreProvider = (m['metaCoreProvider'] ?? 'TMDB').toString();
    metaGenresProvider = (m['metaGenresProvider'] ?? 'TMDB').toString();
    metaRatingsProvider = (m['metaRatingsProvider'] ?? 'IMDb').toString();
    metaPosterProvider = (m['metaPosterProvider'] ?? 'TMDB').toString();
    metaBackdropProvider = (m['metaBackdropProvider'] ?? 'TMDB').toString();
    metaLogoProvider = (m['metaLogoProvider'] ?? 'TMDB').toString();
    metaCastProvider = (m['metaCastProvider'] ?? 'IMDb').toString();
    metaTrailersProvider =
        (m['metaTrailersProvider'] ?? 'Current behaviour').toString();
    metaEpisodesProvider = (m['metaEpisodesProvider'] ?? 'TMDB').toString();
    metaEpisodeArtworkProvider =
        (m['metaEpisodeArtworkProvider'] ?? 'Current behaviour').toString();
    metaRecommendationsProvider =
        (m['metaRecommendationsProvider'] ?? 'Current behaviour').toString();
    metaUseOtherSourcesFallback = m['metaUseOtherSourcesFallback'] != false;
    final rawLang = (m['metaLanguage'] ?? 'English').toString();
    metaLanguage = rawLang == 'en-US' ? 'English' : rawLang;
    metaArtworkLanguage =
        (m['metaArtworkLanguage'] ?? 'Same as metadata').toString();
    metaTrailerLanguage =
        (m['metaTrailerLanguage'] ?? 'Same as metadata').toString();
    metaCountryRegion = (m['metaCountryRegion'] ?? 'United States').toString();
    metaOptFranchiseCollections = m['metaOptFranchiseCollections'] != false;
    metaOptActorDirectorPages = m['metaOptActorDirectorPages'] != false;
    metaOptStudioNetworkBrowsing = m['metaOptStudioNetworkBrowsing'] != false;
    metaOptWhereToWatch = m['metaOptWhereToWatch'] != false;
    metaOptTmdbDiscovery = m['metaOptTmdbDiscovery'] != false;
    preferredDebridProvider = (m['preferredDebridProvider'] ?? '').toString();
    metaPreferLogoOverText = m['metaPreferLogoOverText'] != false;
    metaIncludeAdult = m['metaIncludeAdult'] == true;
    metaShowProviderBadges = m['metaShowProviderBadges'] != false;
    metaAutoFetchClearLogos = m['metaAutoFetchClearLogos'] != false;
    metaAutoFetchCastPortraits = m['metaAutoFetchCastPortraits'] != false;

    activeLookId = (m['activeLookId'] ?? 'flox_classic').toString();
    tokenBgOverride = m['tokenBgOverride'] as int?;
    tokenSurfaceOverride = m['tokenSurfaceOverride'] as int?;
    tokenAccentOverride = m['tokenAccentOverride'] as int?;
    tokenFocusFillOverride = m['tokenFocusFillOverride'] as int?;
    tokenTextOverride = m['tokenTextOverride'] as int?;
    tokenBorderOverride = m['tokenBorderOverride'] as int?;
    tokenProgressOverride = m['tokenProgressOverride'] as int?;
    tokenCalloutOverride = m['tokenCalloutOverride'] as int?;
    tokenShapeCorners = (m['tokenShapeCorners'] ?? 'Rounded').toString();
    tokenShapeButtons = (m['tokenShapeButtons'] ?? 'Pill').toString();
    tokenTypeTitles = (m['tokenTypeTitles'] ?? 'Bold Display').toString();
    tokenTypeBody = (m['tokenTypeBody'] ?? 'Clean Sans').toString();
    tokenFocusCursor = (m['tokenFocusCursor'] ?? 'Glow Ring').toString();
    tokenMotionCharacter = (m['tokenMotionCharacter'] ?? 'Fluid').toString();
    tokenMotionEntrances =
        (m['tokenMotionEntrances'] ?? 'Fade & Scale').toString();
    tokenMotionIdle = (m['tokenMotionIdle'] ?? 'Subtle Pulse').toString();
    tokenSurfacesSeparation =
        (m['tokenSurfacesSeparation'] ?? 'Glass Borders').toString();
    tokenSurfacesScrims =
        (m['tokenSurfacesScrims'] ?? 'Deep Cinema').toString();
    tokenArtworkFrames = (m['tokenArtworkFrames'] ?? 'Bordered').toString();
    tokenArtworkGrade = (m['tokenArtworkGrade'] ?? 'Balanced').toString();
    tokenArtworkRoomColor =
        (m['tokenArtworkRoomColor'] ?? 'Adaptive').toString();
    tokenAccentFromArtwork = m['tokenAccentFromArtwork'] == true;
    tokenTextureFilmGrain = (m['tokenTextureFilmGrain'] ?? 'Off').toString();
    tokenTextureSheen = (m['tokenTextureSheen'] ?? 'Subtle').toString();
    tokenTextureVignette = (m['tokenTextureVignette'] ?? 'Medium').toString();
    tokenTextureFocusGlow = (m['tokenTextureFocusGlow'] ?? 'Soft').toString();
    tokenFeedbackSoundHaptics =
        (m['tokenFeedbackSoundHaptics'] ?? 'Subtle').toString();
    tokenFeedbackWhileLoading =
        (m['tokenFeedbackWhileLoading'] ?? 'Shimmer').toString();

    appearanceThemeMode = (m['appearanceThemeMode'] ?? 'Dark Cinema').toString();
    themeTextBrightness = (m['themeTextBrightness'] ?? 'Standard').toString();
    appFontSize = ((m['appFontSize'] as num?)?.toInt() ?? 10).clamp(8, 12);
    final rawLaunchAnim =
        (m['themeLaunchAnimation'] ?? 'OmiaTV Pulse').toString();
    themeLaunchAnimation =
        rawLaunchAnim == 'FLOX Pulse' ? 'OmiaTV Pulse' : rawLaunchAnim;
    screenLayoutDensity = (m['screenLayoutDensity'] ?? 'Balanced').toString();
    layoutHome = (m['layoutHome'] ?? 'Hero + Rails').toString();
    layoutDiscover = (m['layoutDiscover'] ?? 'Poster Grid').toString();
    layoutCollectionStyle = (m['layoutCollectionStyle'] ?? 'Cards').toString();
    layoutDetailsPage = (m['layoutDetailsPage'] ?? 'Cinema Hero').toString();
    layoutSidebarStyle =
        (m['layoutSidebarStyle'] ?? 'Frosted Floating').toString();
    layoutIptvAppearance =
        (m['layoutIptvAppearance'] ?? 'Modern Guide').toString();
    layoutFloxTv = (m['layoutFloxTv'] ?? 'Channel Cards').toString();
    layoutPlayerGuide = (m['layoutPlayerGuide'] ?? 'Bottom Dock').toString();
    layoutPlayLoader = (m['layoutPlayLoader'] ?? 'Minimal Ring').toString();
    layoutParentsGuide =
        (m['layoutParentsGuide'] ?? 'Category Cards').toString();
    layoutProfilePicker =
        (m['layoutProfilePicker'] ?? 'Portrait Cards').toString();
    displayScreenSize = (m['displayScreenSize'] ?? 'Fit 100%').toString();
    displayRendering = (m['displayRendering'] ?? 'Hardware (HW)').toString();
    displayHeroArtworkQuality =
        (m['displayHeroArtworkQuality'] ?? 'Original (4K)').toString();
    final rawControlsStyle =
        (m['playerControlsStyle'] ?? 'OmiaTV Modern').toString();
    playerControlsStyle =
        rawControlsStyle == 'FLOX Modern' ? 'OmiaTV Modern' : rawControlsStyle;
    floxTvPlayerStyle =
        (m['floxTvPlayerStyle'] ?? 'Channel Overlay').toString();
    homeHeroLayout = (m['homeHeroLayout'] ?? 'Edge-to-Edge Bottom').toString();
    displayOverscanPx = (m['displayOverscanPx'] as num?)?.toDouble() ?? 0.0;
    focusRingWidth = (m['focusRingWidth'] as num?)?.toDouble() ?? 2.0;
    cardCornerRadius = (m['cardCornerRadius'] as num?)?.toDouble() ?? 12.0;
    showPosterRatings = m['showPosterRatings'] != false;
    playerOsdStyle = (m['playerOsdStyle'] ?? 'Floating Pill').toString();
    playerOsdTimeoutSec = (m['playerOsdTimeoutSec'] as int?) ?? 5;

    autoPlayNextEpisode = m['autoPlayNextEpisode'] != false;
    confirmNextEpisode = m['confirmNextEpisode'] != false;
    resumeThresholdSec = (m['resumeThresholdSec'] as int?) ?? 30;
    markWatchedPercent = (m['markWatchedPercent'] as int?) ?? 90;
    markMoviesWatchedPercent = (m['markMoviesWatchedPercent'] as int?) ?? 90;
    markEpisodesWatchedPercent =
        (m['markEpisodesWatchedPercent'] as int?) ?? 90;
    playbackSkipIntrosCredits = m['playbackSkipIntrosCredits'] != false;
    playbackTimestampProvider =
        (m['playbackTimestampProvider'] ?? 'IntroDB').toString();
    playbackConnectionPatience =
        (m['playbackConnectionPatience'] ?? 'Normal (10s)').toString();
    playbackStreamBuffer =
        (m['playbackStreamBuffer'] ?? 'Default (Recommended)').toString();
    playbackIptvDecoder =
        (m['playbackIptvDecoder'] ?? 'Hardware (MediaCodec)').toString();
    playbackAllowSystemAudioEffects =
        m['playbackAllowSystemAudioEffects'] != false;
    playbackNightModeLabel = (m['playbackNightModeLabel'] ?? 'Off').toString();
    if (m['subtitlePriorityOrder'] is List) {
      final list =
          (m['subtitlePriorityOrder'] as List).map((e) => e.toString()).toList();
      if (list.isNotEmpty) subtitlePriorityOrder = list;
    }
    saveWatchHistory = m['saveWatchHistory'] != false;
    skipIntroMode = normalizeSkipMode(m['skipIntroMode']?.toString());
    skipRecapMode = normalizeSkipMode(m['skipRecapMode']?.toString());
    skipCreditsMode = normalizeSkipMode(m['skipCreditsMode']?.toString());
    alwaysShowClockWhileWatching = m['alwaysShowClockWhileWatching'] != false;
    playTrailerBehindDetailsArtwork =
        m['playTrailerBehindDetailsArtwork'] != false;
    networkBufferProfile = (m['networkBufferProfile'] ?? 'Balanced (12s)').toString();
    streamTimeoutSec = (m['streamTimeoutSec'] as int?) ?? 10;
    autoReconnectStream = m['autoReconnectStream'] != false;
    showOsdCodecBadges = m['showOsdCodecBadges'] != false;
    dimBackgroundOnPause = m['dimBackgroundOnPause'] != false;
    matchFrameRateMode = (m['matchFrameRateMode'] ?? 'Start & Stop').toString();
    hdrToneMapping = (m['hdrToneMapping'] ?? 'Auto / Native').toString();
    defaultAspectRatio = (m['defaultAspectRatio'] ?? 'Fit').toString();
    preferredAudioLang = (m['preferredAudioLang'] ?? 'English').toString();
    audioPassthrough = m['audioPassthrough'] != false;
    blurLockedPosters = m['blurLockedPosters'] == true;
    audioCompatibilityMode =
        (m['audioCompatibilityMode'] ?? 'Auto').toString();
    videoOutputMode = (m['videoOutputMode'] ?? 'Auto').toString();
    nightModeDrcLevel = (m['nightModeDrcLevel'] as int?) ?? 0;

    preferredSubLang = (m['preferredSubLang'] ?? 'English').toString();
    secondarySubLang = (m['secondarySubLang'] ?? 'Off').toString();
    autoSelectSubtitles = m['autoSelectSubtitles'] != false;
    externalSubtitleLookup = m['externalSubtitleLookup'] != false;
    subtitleFontFamily = (m['subtitleFontFamily'] ?? 'Roboto').toString();
    subtitleCustomFontPath = (m['subtitleCustomFontPath'] ?? '').toString();
    subtitleFontSize = (m['subtitleFontSize'] as num?)?.toDouble() ?? 18.0;
    subtitleTextColor = (m['subtitleTextColor'] ?? '#FFFFFF').toString();
    subtitleBold = m['subtitleBold'] != false;
    subtitleBgOpacity = (m['subtitleBgOpacity'] as num?)?.toDouble() ?? 0.55;
    subtitleEdgeStyle = (m['subtitleEdgeStyle'] ?? 'Drop Shadow').toString();
    subtitleBottomMargin = (m['subtitleBottomMargin'] as num?)?.toDouble() ?? 32.0;
    final rawSubPos = (m['subtitlePosition'] ?? 'top').toString().toLowerCase();
    subtitlePosition = rawSubPos == 'bottom' ? 'bottom' : 'top';
    final rawMaxLines = (m['subtitleMaxLines'] as num?)?.toInt() ?? 2;
    subtitleMaxLines = rawMaxLines == 1 ? 1 : 2;

    useFloxKeyboard = m['useFloxKeyboard'] != false;
    homeAutoRotateHero = m['homeAutoRotateHero'] != false;
    homeHeroRotateSec = (m['homeHeroRotateSec'] as int?) ?? 9;
    homeShowContinueWatching = m['homeShowContinueWatching'] != false;
    homeShowTrackerUpNext = m['homeShowTrackerUpNext'] != false;
    homeShowWatchlistRow = m['homeShowWatchlistRow'] != false;
    homeShowCollectionsRow = m['homeShowCollectionsRow'] != false;
    homeShowCardTrailers = m['homeShowCardTrailers'] != false;
    homeRowDensity = (m['homeRowDensity'] ?? 'Compact').toString();

    if (m['collections'] is List) {
      collections
        ..clear()
        ..addAll(
          (m['collections'] as List)
              .whereType<Map<String, dynamic>>()
              .map(FloxCollectionEntry.fromJson),
        );
    }
    hideCollectionNames = m['hideCollectionNames'] == true;
    collectionGifMode = (m['collectionGifMode'] ?? 'On Focus Only').toString();
    collectionTabbedFolders = m['collectionTabbedFolders'] != false;

    iptvActivePlaylistId = (m['iptvActivePlaylistId'] ?? 'all').toString();
    iptvAutoUpdateMode = (m['iptvAutoUpdateMode'] ?? 'active_only').toString();
    iptvMultiPlaylistIds = (m['iptvMultiPlaylistIds'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        [];
    iptvAutoSyncOnLogin = m['iptvAutoSyncOnLogin'] != false;
    iptvAutoUpdateInterval =
        (m['iptvAutoUpdateInterval'] ?? 'Every 24 hours').toString();
    iptvStandbyUpdates = (m['iptvStandbyUpdates'] ?? 'Not required').toString();
    iptvEpgPastRetentionDays = (m['iptvEpgPastRetentionDays'] as int?) ?? 7;
    iptvHideNewGroupsOnUpdate = m['iptvHideNewGroupsOnUpdate'] == true;
    if (m['iptvTvTabOrder'] is List) {
      iptvTvTabOrder =
          (m['iptvTvTabOrder'] as List).map((e) => e.toString()).toList();
    }
    if (m['iptvMoviesOrder'] is List) {
      iptvMoviesOrder =
          (m['iptvMoviesOrder'] as List).map((e) => e.toString()).toList();
    }
    if (m['iptvSeriesOrder'] is List) {
      iptvSeriesOrder =
          (m['iptvSeriesOrder'] as List).map((e) => e.toString()).toList();
    }
    iptvShowLastAdded = m['iptvShowLastAdded'] != false;
    iptvShowRecentReleases = m['iptvShowRecentReleases'] != false;
    iptvShowTrending = m['iptvShowTrending'] != false;
    iptvShowPopular = m['iptvShowPopular'] != false;
    iptvShowBanner = m['iptvShowBanner'] != false;
    iptvBannerChangesWithHover = m['iptvBannerChangesWithHover'] != false;
    iptvBannerItems = (m['iptvBannerItems'] as int?) ?? 6;
    iptvBannerRotationSec = (m['iptvBannerRotationSec'] as int?) ?? 8;
    iptvBannerAutoRotation = m['iptvBannerAutoRotation'] != false;
    iptvContentMatchingMode =
        (m['iptvContentMatchingMode'] ?? 'ID first, then name if needed')
            .toString();
    iptvHideUnavailableContent = m['iptvHideUnavailableContent'] == true;
    iptvShowUnavailableBadge = m['iptvShowUnavailableBadge'] != false;
    if (m['iptvCustomGroups'] is List) {
      iptvCustomGroups =
          (m['iptvCustomGroups'] as List).map((e) => e.toString()).toList();
    }
    iptvGroupSortMode =
        (m['iptvGroupSortMode'] ?? 'Original order').toString();
    iptvStripGroupAffixes = m['iptvStripGroupAffixes'] == true;
    iptvHiddenGroups = (m['iptvHiddenGroups'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        [];
    iptvHiddenChannelIds = (m['iptvHiddenChannelIds'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        [];
    iptvChannelOrderIds = (m['iptvChannelOrderIds'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        [];
    iptvParentalUnlocked = m['iptvParentalUnlocked'] == true;
    iptvDeliveryFormat =
        (m['iptvDeliveryFormat'] ?? 'HLS (.m3u8)').toString();
    playbackFormat = normalizePlaybackFormat(
      (m['playbackFormat'] ??
              (iptvDeliveryFormat.toLowerCase().contains('.ts')
                  ? 'mpegts'
                  : 'hls'))
          .toString(),
    );
    if (playbackFormatNotifier.value != playbackFormat) {
      playbackFormatNotifier.value = playbackFormat;
    }
    videoDecoder = normalizeVideoDecoder(
      (m['videoDecoder'] ?? m['playbackIptvDecoder'] ?? 'hardware').toString(),
    );
    if (videoDecoderNotifier.value != videoDecoder) {
      videoDecoderNotifier.value = videoDecoder;
    }
    playbackIptvDecoder = switch (videoDecoder) {
      'software' => 'Software (FFmpeg)',
      'auto' => 'Auto',
      _ => 'Hardware (MediaCodec)',
    };
    dolbyVisionMode = normalizeDolbyVisionMode(
      (m['dolbyVisionMode'] ?? 'auto').toString(),
    );
    if (dolbyVisionModeNotifier.value != dolbyVisionMode) {
      dolbyVisionModeNotifier.value = dolbyVisionMode;
    }
    playbackLearningEnabled = m['playbackLearningEnabled'] != false;
    final rawWorkarounds = m['learnedChannelWorkarounds'];
    if (rawWorkarounds is Map) {
      learnedChannelWorkarounds = {
        for (final entry in rawWorkarounds.entries)
          if (entry.value is Map)
            entry.key.toString(): Map<String, dynamic>.from(entry.value as Map),
      };
    } else {
      learnedChannelWorkarounds = {};
    }
    iptvHlsBuffering =
        (m['iptvHlsBuffering'] ?? 'Default (recommended)').toString();
    iptvLocalTimeshift = m['iptvLocalTimeshift'] == true;
    iptvAutoFramerateTv = m['iptvAutoFramerateTv'] != false;
    iptvAutoFramerateVod = m['iptvAutoFramerateVod'] != false;
    autoAttachIptvSubtitles = m['autoAttachIptvSubtitles'] != false;
    aiLiveCaptionsBeta = m['aiLiveCaptionsBeta'] == true;
    iptvScreenLayout =
        (m['iptvScreenLayout'] ?? 'Schedule beside the list').toString();
    iptvStartOnMode = (m['iptvStartOnMode'] ?? 'All channels').toString();
    iptvHomeScreenEnabled = m['iptvHomeScreenEnabled'] != false;
    iptvSeparateMoviesSeries = m['iptvSeparateMoviesSeries'] != false;
    iptvResumeLastChannel = m['iptvResumeLastChannel'] == true;
    iptvResumeFullscreen = m['iptvResumeFullscreen'] == true;
    iptvEpgTimeOffsetHours =
        (m['iptvEpgTimeOffsetHours'] as num?)?.toDouble() ?? 0.0;
    iptvChannelZappingMode =
        (m['iptvChannelZappingMode'] ?? 'Up / Down in Full Screen').toString();
    iptvUpArrowDirection =
        (m['iptvUpArrowDirection'] ?? 'Next channel').toString();
    iptvHoldOkAction =
        (m['iptvHoldOkAction'] ?? 'Channel menu / Catch-up').toString();
    iptvDoubleOkAction =
        (m['iptvDoubleOkAction'] ?? 'Show EPG & Quick Menu').toString();
    externalPlayerApp = 'flox';
    final loadedUa =
        (m['iptvUserAgent'] ?? 'VLC/3.0.20 LibVLC/3.0.20').toString().trim();
    iptvUserAgent = (loadedUa.isEmpty ||
            loadedUa == 'FLOX TV Player/1.0' ||
            loadedUa.startsWith('Dalvik') ||
            loadedUa.startsWith('Dart/') ||
            loadedUa.startsWith('AndroidXMedia3') ||
            loadedUa.startsWith('ExoPlayerLib'))
        ? 'VLC/3.0.20 LibVLC/3.0.20'
        : loadedUa;
    iptvDnsProvider = (m['iptvDnsProvider'] ?? 'System DNS').toString();
    iptvDohEnabled = m['iptvDohEnabled'] == true;
    iptvDohUrl =
        (m['iptvDohUrl'] ?? 'https://cloudflare-dns.com/dns-query').toString();
    iptvShortcutOk =
        (m['iptvShortcutOk'] ?? 'Play / Open Channel').toString();
    iptvShortcutDirections =
        (m['iptvShortcutDirections'] ?? 'Switch Category / Seek 10s')
            .toString();
    iptvShortcutVodPlayer =
        (m['iptvShortcutVodPlayer'] ?? 'Seekr Scrub & -10s/+10s').toString();
    iptvShortcutColorButtons = (m['iptvShortcutColorButtons'] ??
            'Guide / Favorites / Record / Sources')
        .toString();
    iptvBackupDestination =
        (m['iptvBackupDestination'] ?? 'Local Device Storage').toString();
    if (m['iptvSportsOrder'] is List) {
      iptvSportsOrder =
          (m['iptvSportsOrder'] as List).map((e) => e.toString()).toList();
    }
    iptvDisabledSports = (m['iptvDisabledSports'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        [];
  }
}
