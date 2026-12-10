import 'dart:async';
import 'package:flutter/foundation.dart'
    show
        TargetPlatform,
        ValueListenable,
        ValueNotifier,
        debugPrint,
        defaultTargetPlatform,
        kIsWeb;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'flox_platform_io.dart' as flox_io;
import 'iptv_ingestion.dart';
import 'settings_theme_store.dart';

/// Playback buffering and latency profile for [FloxMediaEngine].
enum FloxPlaybackProfile {
  liveIptv,
  vod,
}

/// Represents the active single-decoder playback session managed by [FloxMediaEngine].
class FloxMediaSession {
  final Player player;
  final VideoController videoController;
  final bool promotedFromPreview;
  final String ownerId;
  final String activeChannelId;
  final String activeRawUrl;
  final String activeResolvedUrl;

  const FloxMediaSession({
    required this.player,
    required this.videoController,
    required this.promotedFromPreview,
    required this.ownerId,
    required this.activeChannelId,
    required this.activeRawUrl,
    required this.activeResolvedUrl,
  });
}

/// Result returned by [FloxMediaEngine.openStream].
class FloxMediaOpenResult {
  final bool opened;
  final bool cancelled;
  final bool reusedBuffered;
  final String resolvedUrl;
  final Map<String, String> headers;
  final String? errorMessage;

  const FloxMediaOpenResult({
    required this.opened,
    this.cancelled = false,
    this.reusedBuffered = false,
    this.resolvedUrl = '',
    this.headers = const {},
    this.errorMessage,
  });

  factory FloxMediaOpenResult.cancelled() =>
      const FloxMediaOpenResult(opened: false, cancelled: true);
}

/// App-wide singleton media engine enforcing a SINGLE hardware decoder (`Player`)
/// across fullscreen `FloxPlayerScreen`, Live TV previews, and Sports Hub Match Center.
///
/// Guarantees:
/// - At most one active `media_kit` [Player] & [VideoController] at any instant.
/// - Single-flight mutex (`_isOpeningStream` + serialized operation queue) around
///   every `open()`, `dispose()`, and preview <-> fullscreen handoff transition.
/// - `hwdec=auto-safe` and conservative Fire TV demuxer/cache limits applied safely.
/// - Strict 6–8s stream connection timeout.
class FloxMediaEngine {
  FloxMediaEngine._();

  static final FloxMediaEngine instance = FloxMediaEngine._();

  static const Duration minConnectionTimeout = Duration(seconds: 6);
  static const Duration defaultConnectionTimeout = Duration(seconds: 10);
  static const Duration maxConnectionTimeout = Duration(seconds: 12);
  static const Duration vodConnectionTimeout = Duration(seconds: 30);

  /// Live IPTV buffer ceiling: 64 MiB forward buffer, 24 MiB back buffer.
  static const int fireTvDemuxerMaxBytes = 64 * 1024 * 1024;
  static const int fireTvDemuxerMaxBackBytes = 24 * 1024 * 1024;

  /// Generous VOD read-ahead profile for Emby, Jellyfin, Silo, WebDAV, RD, TB+, Movies & Series:
  /// 200 MiB forward buffer, 48 MiB back buffer, 25s readahead.
  static const int vodDemuxerMaxBytes = 200 * 1024 * 1024;
  static const int vodDemuxerMaxBackBytes = 48 * 1024 * 1024;

  Player? _player;
  VideoController? _videoController;
  VideoPlayerController? _media3Controller;
  flox_io.FloxWebStreamHandle? _webHlsHandle;
  String? _media3RelayUrl;
  bool _nativePropertiesConfigured = false;
  FloxPlaybackProfile _activeProfile = FloxPlaybackProfile.liveIptv;
  String _activeVideoDecoder = 'hardware';
  String _activeDolbyVisionMode = 'auto';
  String _activeLearningKey = '';
  String _activeProxyUrl = '';
  String _activeTargetHost = '';

  Future<void> _switchLock = Future<void>.value();
  bool _isOpeningStream = false;
  int _streamToken = 0;

  String? _activeOwnerId;
  String _activeChannelId = '';
  String _activeRawUrl = '';
  String _activeResolvedUrl = '';
  Map<String, String> _activeHeaders = const {};
  bool _isFullscreenActive = false;
  bool _hasBufferedMedia = false;

  final ValueNotifier<bool> _isOpeningStreamNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _hasVideoOutputNotifier = ValueNotifier<bool>(false);

  Player? get player => _player;
  VideoController? get videoController => _videoController;
  VideoPlayerController? get media3Controller => _media3Controller;
  flox_io.FloxWebStreamHandle? get webHlsHandle => _webHlsHandle;
  bool get isUsingMedia3 => _media3Controller != null;
  bool get isUsingWebHls => _webHlsHandle != null;
  bool get hasActivePlayer =>
      _player != null || _media3Controller != null || _webHlsHandle != null;
  bool get isOpeningStream => _isOpeningStream;
  ValueListenable<bool> get isOpeningStreamNotifier => _isOpeningStreamNotifier;
  ValueListenable<bool> get hasVideoOutputNotifier => _hasVideoOutputNotifier;
  bool get isFullscreenActive => _isFullscreenActive;
  FloxPlaybackProfile get activeProfile => _activeProfile;
  String get activeVideoDecoder => _activeVideoDecoder;
  String get activeDolbyVisionMode => _activeDolbyVisionMode;
  String get activeLearningKey => _activeLearningKey;
  String? get activeOwnerId => _activeOwnerId;
  String get activeChannelId => _activeChannelId;
  String get activeRawUrl => _activeRawUrl;
  String get activeResolvedUrl => _activeResolvedUrl;
  Map<String, String> get activeHeaders => _activeHeaders;
  bool get hasBufferedMedia => _hasBufferedMedia;

  static String learningKeyFor({
    String channelId = '',
    required String rawUrl,
  }) {
    final cleanId = channelId.trim();
    if (cleanId.isNotEmpty) return 'ch:$cleanId';
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri != null && uri.host.isNotEmpty) {
      final port = uri.hasPort ? ':${uri.port}' : '';
      return 'url:${uri.scheme}://${uri.host}$port${uri.path}';
    }
    return rawUrl.trim();
  }

  Duration _clampTimeout(
    Duration requested, {
    FloxPlaybackProfile profile = FloxPlaybackProfile.liveIptv,
  }) {
    final maxCap =
        profile == FloxPlaybackProfile.vod ? vodConnectionTimeout : maxConnectionTimeout;
    if (requested < minConnectionTimeout) return minConnectionTimeout;
    if (requested > maxCap) return maxCap;
    return requested;
  }

  Future<T> _serialize<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _switchLock = _switchLock.then((_) async {
      try {
        final result = await action();
        if (!completer.isCompleted) completer.complete(result);
      } catch (e, st) {
        if (!completer.isCompleted) completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// Runs any player mutation (`seek`, `setRate`, `setSubtitleTrack`, etc.)
  /// under the engine's single-flight mutex so it never races with `open()` or `dispose()`.
  Future<T> runExclusive<T>(Future<T> Function(Player? player) action) {
    return _serialize(() => action(_player));
  }

  /// Cancels any pending pre-flight stream resolution or queued open operation.
  void cancelPendingOpens() {
    _streamToken++;
    if (_isOpeningStream) {
      _isOpeningStream = false;
      _isOpeningStreamNotifier.value = false;
    }
  }

  /// Returns `true` when the currently active single decoder already holds a
  /// buffered stream matching [rawUrl] or [channelId] and can be promoted
  /// directly into fullscreen without re-initializing.
  bool canPromoteStream({
    required String rawUrl,
    String channelId = '',
  }) {
    if (_player == null || _videoController == null || !_hasBufferedMedia) {
      return false;
    }
    if (_activeResolvedUrl.isEmpty) return false;
    final cleanUrl = rawUrl.trim();
    final preparedUrl = FloxIptvIngestionService.preparePlayableStreamUrl(cleanUrl);
    final strippedUrl = kIsWeb
        ? preparedUrl
        : FloxIptvIngestionService.extractUrlAuthAndHeaders(
            preparedUrl,
            useStreamHeaders: true,
          ).url;
    if (channelId.isNotEmpty && _activeChannelId == channelId) {
      return true;
    }
    return cleanUrl.isNotEmpty &&
        (_activeRawUrl == cleanUrl ||
            _activeRawUrl == preparedUrl ||
            _activeRawUrl == strippedUrl);
  }

  Future<void> _disposeMedia3Locked() async {
    final m3 = _media3Controller;
    final relay = _media3RelayUrl;
    _media3Controller = null;
    _media3RelayUrl = null;
    if (relay != null && relay.isNotEmpty) {
      flox_io.unregisterLocalStreamRelay(relay);
    }
    if (m3 != null) {
      try {
        await m3.pause();
      } catch (_) {}
      try {
        await m3.dispose();
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
  }

  Future<void> _disposeWebHlsLocked() async {
    final handle = _webHlsHandle;
    _webHlsHandle = null;
    if (handle != null) {
      try {
        handle.dispose();
      } catch (_) {}
    }
  }

  Future<void> _disposeLibMpvLocked() async {
    final oldPlayer = _player;
    _player = null;
    _videoController = null;
    _nativePropertiesConfigured = false;
    _hasBufferedMedia = false;
    _hasVideoOutputNotifier.value = false;
    if (oldPlayer != null) {
      try {
        await oldPlayer.stop();
      } catch (_) {}
      try {
        await oldPlayer.dispose();
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
  }

  /// Builds desktop custom-protocol URI (`vlc://`, `potplayer://`, `mpv://`, `iina://`, `deovr://`)
  /// so Web browsers launch native desktop media players instead of downloading streams.
  static String buildDesktopExternalProtocolUri(
    String playerApp,
    String streamUrl,
  ) {
    final cleanUrl = streamUrl.trim();
    final lowerApp = playerApp.trim().toLowerCase();
    return switch (lowerApp) {
      'potplayer' => 'potplayer://$cleanUrl',
      'mpv' => 'mpv://$cleanUrl',
      'iina' => 'iina://weblink?url=${Uri.encodeComponent(cleanUrl)}',
      'deovr' => 'deovr://$cleanUrl',
      _ => 'vlc://$cleanUrl',
    };
  }

  static String desktopExternalPlayerLabel(String playerApp) {
    return switch (playerApp.trim().toLowerCase()) {
      'potplayer' => 'PotPlayer',
      'mpv' => 'MPV',
      'iina' => 'IINA',
      'deovr' => 'DeoVR',
      _ => 'VLC',
    };
  }

  static const String windowsVlcProtocolRegSnippet =
      'Windows Registry Editor Version 5.00\r\n\r\n'
      '[HKEY_CLASSES_ROOT\\vlc]\r\n'
      '@="URL:VLC Protocol"\r\n'
      '"URL Protocol"=""\r\n\r\n'
      '[HKEY_CLASSES_ROOT\\vlc\\shell\\open\\command]\r\n'
      '@="\\"C:\\\\Program Files\\\\VideoLAN\\\\VLC\\\\vlc.exe\\" \\"%1\\""\r\n';

  static Future<bool> launchDesktopExternalPlayer({
    required String playerApp,
    required String streamUrl,
  }) async {
    final proto = buildDesktopExternalProtocolUri(playerApp, streamUrl);
    try {
      return await launchUrl(
        Uri.parse(proto),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      return false;
    }
  }

  static bool shouldUseWebHls({
    required String streamUrl,
    required String mediaType,
  }) {
    if (!kIsWeb) return false;
    final clean = streamUrl.trim();
    return clean.isNotEmpty;
  }

  Future<flox_io.FloxWebStreamHandle?> acquireWebPreviewHandle({
    required String ownerId,
  }) {
    return _serialize(() async {
      if (!kIsWeb) return null;
      await _disposeMedia3Locked();
      await _disposeLibMpvLocked();
      final handle = _webHlsHandle ?? flox_io.createWebHlsStreamHandle();
      if (handle == null) return null;
      _webHlsHandle = handle;
      _activeOwnerId = ownerId;
      return handle;
    });
  }

  Future<flox_io.FloxWebStreamHandle> openWebHlsStream({
    required String ownerId,
    required String rawUrl,
    String channelId = '',
    FloxPlaybackProfile profile = FloxPlaybackProfile.liveIptv,
    bool play = true,
  }) async {
    final trimmedUrl =
        FloxIptvIngestionService.preparePlayableStreamUrl(rawUrl);
    if (trimmedUrl.isEmpty) {
      throw Exception('No stream URL provided.');
    }
    final int token = ++_streamToken;
    _isOpeningStream = true;
    _isOpeningStreamNotifier.value = true;

    return _serialize(() async {
      try {
        if (token != _streamToken) {
          throw Exception('Cancelled');
        }
        await _disposeMedia3Locked();
        await _disposeLibMpvLocked();

        final handle = _webHlsHandle ?? flox_io.createWebHlsStreamHandle();
        if (handle == null) {
          throw Exception('Web HLS controller unavailable on this platform.');
        }
        _webHlsHandle = handle;
        await handle.open(
          trimmedUrl,
          isLiveIptv: profile == FloxPlaybackProfile.liveIptv,
          play: play,
        );
        if (token != _streamToken) {
          throw Exception('Cancelled');
        }
        _activeOwnerId = ownerId;
        _activeChannelId = channelId;
        _activeRawUrl = trimmedUrl;
        _activeResolvedUrl = trimmedUrl;
        _activeHeaders = const {};
        _activeProfile = profile;
        _isFullscreenActive = true;
        _hasBufferedMedia = true;
        return handle;
      } finally {
        if (token == _streamToken) {
          _isOpeningStream = false;
          _isOpeningStreamNotifier.value = false;
        }
      }
    });
  }

  static bool _isDebridOrPublicCdnHost(String host) {
    final h = host.trim().toLowerCase();
    return h.contains('real-debrid.com') ||
        h.contains('torbox.app') ||
        h.contains('alldebrid.') ||
        h.contains('premiumize.') ||
        h.contains('easynews.com');
  }

  static Map<String, String> buildPlaybackHeaders({
    Map<String, String>? baseHeaders,
    String customHeader = '',
  }) {
    final merged = <String, String>{};
    if (baseHeaders != null) {
      merged.addAll(baseHeaders);
    }
    if (customHeader.trim().isNotEmpty) {
      for (final part in customHeader.split(RegExp(r'[\r\n;]+'))) {
        final seg = part.trim();
        if (seg.isEmpty) continue;
        final colon = seg.indexOf(':');
        final eq = seg.indexOf('=');
        final splitIdx = (colon > 0 && (eq == -1 || colon < eq))
            ? colon
            : (eq > 0 ? eq : -1);
        if (splitIdx > 0) {
          final k = seg.substring(0, splitIdx).trim();
          final v = seg.substring(splitIdx + 1).trim();
          if (k.isNotEmpty && v.isNotEmpty) merged[k] = v;
        }
      }
    }

    String? existingUaKey;
    String existingUaVal = '';
    bool hasAccept = false;
    for (final e in merged.entries) {
      final lk = e.key.toLowerCase();
      if (lk == 'user-agent') {
        existingUaKey = e.key;
        existingUaVal = e.value.trim();
      } else if (lk == 'accept' && e.value.trim().isNotEmpty) {
        hasAccept = true;
      }
    }
    if (existingUaKey == null ||
        existingUaVal.isEmpty ||
        existingUaVal == FloxIptvIngestionService.defaultStreamUserAgent) {
      if (existingUaKey != null) merged.remove(existingUaKey);
      merged['User-Agent'] = FloxIptvIngestionService.vlcFallbackUserAgent;
    }
    if (!hasAccept) {
      merged['Accept'] = '*/*';
    }
    return merged;
  }

  /// Determines whether Android native Media3 / ExoPlayer (`video_player`) should be
  /// tried first. Defaults to `true` on Android so EXO runs first and falls back
  /// seamlessly to MPV (`libmpv`) on any source, container, or Dolby Vision error.
  static bool shouldUseMedia3({
    required String streamUrl,
    required String mediaType,
    required String videoDecoder,
    bool promotedFromPreview = false,
    bool forceLibMpv = false,
  }) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    if (promotedFromPreview || forceLibMpv) {
      return false;
    }
    final normDecoder = FloxExtendedSettingsStore.normalizeVideoDecoder(
      videoDecoder,
    );
    if (normDecoder == 'software' && mediaType != 'iptv') {
      return false;
    }
    return true;
  }

  Future<void> _ensurePlayerLocked({
    Duration? networkTimeout,
    FloxPlaybackProfile profile = FloxPlaybackProfile.liveIptv,
    String? videoDecoder,
    String? dolbyVisionMode,
    String? targetUrl,
  }) async {
    // Enforce strict single hardware decoder invariant before bringing up libmpv.
    await _disposeWebHlsLocked();
    await _disposeMedia3Locked();

    final effectiveDecoder = FloxExtendedSettingsStore.normalizeVideoDecoder(
      videoDecoder ?? FloxExtendedSettingsStore.videoDecoder,
    );
    final effectiveDv = FloxExtendedSettingsStore.normalizeDolbyVisionMode(
      dolbyVisionMode ?? FloxExtendedSettingsStore.dolbyVisionMode,
    );

    final needsRecreate = _player != null &&
        (_activeProfile != profile || _activeVideoDecoder != effectiveDecoder);

    if (needsRecreate) {
      await _disposeLibMpvLocked();
    }

    final targetHost = targetUrl != null ? (Uri.tryParse(targetUrl)?.host ?? '') : '';
    final targetIsLan = flox_io.isPrivateOrLanHost(targetHost);
    final bypassDohRelay = targetIsLan || _isDebridOrPublicCdnHost(targetHost);
    final expectedProxy =
        (!kIsWeb && FloxIptvIngestionService.isDohActive && !bypassDohRelay)
            ? _activeProxyUrl
            : '';
    final dohNeedsRefresh = (!kIsWeb &&
            FloxIptvIngestionService.isDohActive &&
            !bypassDohRelay &&
            _activeProxyUrl.isEmpty) ||
        ((!FloxIptvIngestionService.isDohActive || bypassDohRelay) &&
            _activeProxyUrl.isNotEmpty) ||
        (targetHost.isNotEmpty && targetHost != _activeTargetHost);

    if (_player != null && _videoController != null) {
      if (!_nativePropertiesConfigured ||
          _activeDolbyVisionMode != effectiveDv ||
          dohNeedsRefresh ||
          expectedProxy != _activeProxyUrl) {
        await _configureFireTvNativeProperties(
          _player!,
          networkTimeout: networkTimeout ??
              (profile == FloxPlaybackProfile.vod
                  ? vodConnectionTimeout
                  : defaultConnectionTimeout),
          profile: profile,
          videoDecoder: effectiveDecoder,
          dolbyVisionMode: effectiveDv,
          targetUrl: targetUrl,
        );
      }
      return;
    }

    final isVod = profile == FloxPlaybackProfile.vod;
    final isAndroidNative =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final hwdecValue = effectiveDecoder == 'software'
        ? 'no'
        : (isAndroidNative ? 'mediacodec-copy,auto-safe,no' : 'auto-safe');
    final useHw = effectiveDecoder != 'software';
    final created = Player(
      configuration: PlayerConfiguration(
        bufferSize: isVod ? vodDemuxerMaxBytes : fireTvDemuxerMaxBytes,
        libass: true,
      ),
    );
    final controller = VideoController(
      created,
      configuration: VideoControllerConfiguration(
        hwdec: hwdecValue,
        enableHardwareAcceleration: useHw,
        androidAttachSurfaceAfterVideoParameters: false,
      ),
    );
    _player = created;
    _videoController = controller;
    _activeProfile = profile;
    _activeVideoDecoder = effectiveDecoder;
    _activeDolbyVisionMode = effectiveDv;
    _nativePropertiesConfigured = false;
    _hasVideoOutputNotifier.value = true;

    await _configureFireTvNativeProperties(
      created,
      networkTimeout: networkTimeout ??
          (isVod ? vodConnectionTimeout : defaultConnectionTimeout),
      profile: profile,
      videoDecoder: effectiveDecoder,
      dolbyVisionMode: effectiveDv,
      targetUrl: targetUrl,
    );
  }

  Future<void> _configureFireTvNativeProperties(
    Player player, {
    required Duration networkTimeout,
    String? userAgent,
    FloxPlaybackProfile profile = FloxPlaybackProfile.liveIptv,
    String? videoDecoder,
    String? dolbyVisionMode,
    String? targetUrl,
  }) async {
    final effectiveDecoder = FloxExtendedSettingsStore.normalizeVideoDecoder(
      videoDecoder ?? _activeVideoDecoder,
    );
    final effectiveDv = FloxExtendedSettingsStore.normalizeDolbyVisionMode(
      dolbyVisionMode ?? _activeDolbyVisionMode,
    );
    _activeProfile = profile;
    _activeVideoDecoder = effectiveDecoder;
    _activeDolbyVisionMode = effectiveDv;

    if (kIsWeb) {
      _nativePropertiesConfigured = true;
      return;
    }
    final platform = player.platform;
    if (platform is! NativePlayer) {
      _nativePropertiesConfigured = true;
      return;
    }

    final dynamic native = platform;
    try {
      await (native.waitForPlayerInitialization as Future<void>)
          .timeout(const Duration(seconds: 3));
    } catch (_) {}

    final isVod = profile == FloxPlaybackProfile.vod;
    final isAndroidNative =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final timeoutSecs =
        _clampTimeout(networkTimeout, profile: profile).inSeconds.toString();
    final effectiveUa = (userAgent != null &&
            userAgent.trim().isNotEmpty &&
            userAgent.trim() != FloxIptvIngestionService.defaultStreamUserAgent)
        ? userAgent.trim()
        : FloxIptvIngestionService.vlcFallbackUserAgent;
    final hwdecValue = effectiveDecoder == 'software'
        ? 'no'
        : (isAndroidNative ? 'mediacodec-copy,auto-safe,no' : 'auto-safe');
    final targetHost =
        targetUrl != null ? (Uri.tryParse(targetUrl)?.host ?? '') : _activeTargetHost;
    _activeTargetHost = targetHost;
    final targetIsLan = flox_io.isPrivateOrLanHost(targetHost);
    final bypassDohRelay = targetIsLan || _isDebridOrPublicCdnHost(targetHost);
    final dohProxyUrl =
        (!kIsWeb && FloxIptvIngestionService.isDohActive && !bypassDohRelay)
            ? (await FloxIptvIngestionService.ensureDohProxyUrl() ?? '')
            : '';
    _activeProxyUrl = dohProxyUrl;

    final props = <String, String>{
      if (!isAndroidNative) 'vo': 'gpu',
      'hwdec': hwdecValue,
      if (effectiveDecoder == 'software') 'vd-lavc-threads': '4',
      'cache': 'yes',
      'cache-on-disk': 'no',
      'demuxer-max-bytes': isVod ? '200MiB' : '64MiB',
      'demuxer-max-back-bytes': isVod ? '48MiB' : '24MiB',
      'demuxer-readahead-secs': isVod ? '25' : '8',
      'cache-pause': 'yes',
      'cache-pause-initial': 'yes',
      'cache-pause-wait': isVod ? '2' : '1.5',
      'network-timeout': timeoutSecs,
      'user-agent': effectiveUa,
      'tls-verify': 'no',
      'http-proxy': dohProxyUrl,
      'hls-bitrate': 'max',
      'video-sync': 'audio',
      'framedrop': 'vo',
      'audio-pitch-correction': 'yes',
      'audio-channels':
          FloxExtendedSettingsStore.audioPassthrough ? 'auto-safe' : 'stereo',
      'stream-lavf-o': isVod
          ? 'reconnect=1,reconnect_streamed=1,reconnect_on_network_error=1,reconnect_on_http_error=4xx,5xx,reconnect_delay_max=4,rw_timeout=15000000'
          : 'reconnect=1,reconnect_streamed=1,reconnect_on_network_error=1,reconnect_on_http_error=4xx,5xx,reconnect_delay_max=3,rw_timeout=10000000',
      if (effectiveDv == 'auto') ...{
        'hdr-compute-peak': 'auto',
        'tone-mapping': 'auto',
      } else if (effectiveDv == 'hevc') ...{
        'hdr-compute-peak': 'no',
        'tone-mapping': 'bt.2390',
        'gamut-mapping-mode': 'perceptual',
      } else if (effectiveDv == 'hdr10') ...{
        'hdr-compute-peak': 'no',
        'tone-mapping': 'reinhard',
        'target-trc': 'bt.1886',
        'target-prim': 'bt.709',
        'gamut-mapping-mode': 'clip',
      },
    };

    for (final entry in props.entries) {
      try {
        await (native.setProperty(
          entry.key,
          entry.value,
          waitForInitialization: false,
        ) as Future<void>);
      } catch (_) {}
    }
    _nativePropertiesConfigured = true;
  }

  /// Ensures the single [Player] + [VideoController] exists for preview usage.
  Future<FloxMediaSession> acquirePreviewSession({
    required String ownerId,
  }) {
    return _serialize(() async {
      await _ensurePlayerLocked();
      _activeOwnerId = ownerId;
      return FloxMediaSession(
        player: _player!,
        videoController: _videoController!,
        promotedFromPreview: false,
        ownerId: ownerId,
        activeChannelId: _activeChannelId,
        activeRawUrl: _activeRawUrl,
        activeResolvedUrl: _activeResolvedUrl,
      );
    });
  }

  /// Opens [rawUrl] on the single global [Player], guarded by [_isOpeningStream]
  /// and serialized through the engine mutex with profile-aware buffering & timeouts.
  Future<FloxMediaOpenResult> openStream({
    required String ownerId,
    required String rawUrl,
    String channelId = '',
    String customHeader = '',
    Map<String, String>? extraHeaders,
    Duration? timeout,
    FloxPlaybackProfile profile = FloxPlaybackProfile.liveIptv,
    String? videoDecoderOverride,
    String? dolbyVisionOverride,
    String? learningKey,
    bool play = true,
    bool resolveRedirects = true,
    bool forceReopen = false,
    Future<void> Function(Player player, VideoController controller)?
        onControllerReady,
  }) async {
    final trimmedUrl =
        FloxIptvIngestionService.preparePlayableStreamUrl(rawUrl);
    if (trimmedUrl.isEmpty) {
      return const FloxMediaOpenResult(
        opened: false,
        errorMessage: 'No stream URL provided.',
      );
    }

    final parsedUri = Uri.tryParse(trimmedUrl);
    if (parsedUri == null || !parsedUri.hasScheme) {
      return FloxMediaOpenResult(
        opened: false,
        errorMessage: 'Invalid stream URL: $trimmedUrl',
      );
    }

    final effectiveLearningKey = (learningKey != null && learningKey.trim().isNotEmpty)
        ? learningKey.trim()
        : learningKeyFor(channelId: channelId, rawUrl: trimmedUrl);
    final learned = FloxExtendedSettingsStore.getLearnedWorkaround(
      effectiveLearningKey,
    );
    final effectiveDecoder = FloxExtendedSettingsStore.normalizeVideoDecoder(
      videoDecoderOverride ??
          learned?['videoDecoder']?.toString() ??
          FloxExtendedSettingsStore.videoDecoder,
    );
    final effectiveDv = FloxExtendedSettingsStore.normalizeDolbyVisionMode(
      dolbyVisionOverride ??
          learned?['dolbyVisionMode']?.toString() ??
          FloxExtendedSettingsStore.dolbyVisionMode,
    );

    final defaultT = profile == FloxPlaybackProfile.vod
        ? vodConnectionTimeout
        : defaultConnectionTimeout;
    final effectiveTimeout = _clampTimeout(timeout ?? defaultT, profile: profile);
    final int token = ++_streamToken;

    if (!forceReopen &&
        _player != null &&
        _videoController != null &&
        _hasBufferedMedia &&
        _activeProfile == profile &&
        _activeVideoDecoder == effectiveDecoder &&
        (_activeRawUrl == trimmedUrl || _activeRawUrl == rawUrl.trim()) &&
        (channelId.isEmpty || _activeChannelId == channelId) &&
        _activeResolvedUrl.isNotEmpty) {
      return _serialize(() async {
        if (token != _streamToken) {
          return FloxMediaOpenResult.cancelled();
        }
        _activeOwnerId = ownerId;
        _activeLearningKey = effectiveLearningKey;
        if (_activeDolbyVisionMode != effectiveDv) {
          await _configureFireTvNativeProperties(
            _player!,
            networkTimeout: effectiveTimeout,
            profile: profile,
            videoDecoder: effectiveDecoder,
            dolbyVisionMode: effectiveDv,
          );
        }
        if (play && !_player!.state.playing) {
          try {
            await _player!.play();
          } catch (_) {}
        }
        return FloxMediaOpenResult(
          opened: true,
          reusedBuffered: true,
          resolvedUrl: _activeResolvedUrl,
          headers: _activeHeaders,
        );
      });
    }

    _isOpeningStream = true;
    _isOpeningStreamNotifier.value = true;

    final initialAuth = kIsWeb
        ? (
            url: trimmedUrl,
            headers: buildPlaybackHeaders(
              baseHeaders: extraHeaders,
              customHeader: customHeader,
            ),
          )
        : FloxIptvIngestionService.extractUrlAuthAndHeaders(
            trimmedUrl,
            baseHeaders: extraHeaders,
            customHeader: customHeader,
            useStreamHeaders: true,
          );
    String resolvedUrl = initialAuth.url;
    Map<String, String> mergedHeaders = buildPlaybackHeaders(
      baseHeaders: initialAuth.headers,
      customHeader: customHeader,
    );

    try {
      if (!kIsWeb &&
          resolveRedirects &&
          profile != FloxPlaybackProfile.liveIptv &&
          (parsedUri.scheme == 'http' || parsedUri.scheme == 'https')) {
        final resolved = await FloxIptvIngestionService.resolvePlayableStream(
          trimmedUrl,
          customHeader: customHeader,
          extraHeaders: buildPlaybackHeaders(
            baseHeaders: extraHeaders,
            customHeader: customHeader,
          ),
          timeout: effectiveTimeout,
        ).timeout(effectiveTimeout);
        resolvedUrl = resolved.url;
        mergedHeaders = buildPlaybackHeaders(
          baseHeaders: resolved.headers,
          customHeader: customHeader,
        );
      }

      if (token != _streamToken) {
        return FloxMediaOpenResult.cancelled();
      }

      return await _serialize(() async {
        if (token != _streamToken) {
          return FloxMediaOpenResult.cancelled();
        }

        _isOpeningStream = true;
        _isOpeningStreamNotifier.value = true;

        try {
          await _ensurePlayerLocked(
            networkTimeout: effectiveTimeout,
            profile: profile,
            videoDecoder: effectiveDecoder,
            dolbyVisionMode: effectiveDv,
            targetUrl: resolvedUrl,
          );
          if (token != _streamToken || _player == null) {
            return FloxMediaOpenResult.cancelled();
          }

          if (onControllerReady != null && _videoController != null) {
            await onControllerReady(_player!, _videoController!);
            if (token != _streamToken || _player == null) {
              return FloxMediaOpenResult.cancelled();
            }
          }

          final effectiveUa = mergedHeaders['User-Agent'] ??
              mergedHeaders['user-agent'] ??
              FloxIptvIngestionService.vlcFallbackUserAgent;
          if (!mergedHeaders.keys.any((k) => k.toLowerCase() == 'user-agent')) {
            mergedHeaders['User-Agent'] = effectiveUa;
          }
          if (!mergedHeaders.keys.any((k) => k.toLowerCase() == 'accept')) {
            mergedHeaders['Accept'] = '*/*';
          }

          await _configureFireTvNativeProperties(
            _player!,
            networkTimeout: effectiveTimeout,
            userAgent: effectiveUa,
            profile: profile,
            videoDecoder: effectiveDecoder,
            dolbyVisionMode: effectiveDv,
            targetUrl: resolvedUrl,
          );

          if (token != _streamToken || _player == null) {
            return FloxMediaOpenResult.cancelled();
          }

          try {
            debugPrint(
              '[FloxMediaEngine] MPV open (hwdec=$effectiveDecoder) -> $resolvedUrl',
            );
            await _player!
                .open(
                  Media(
                    resolvedUrl,
                    httpHeaders: kIsWeb ? const <String, String>{} : mergedHeaders,
                  ),
                  play: play,
                )
                .timeout(effectiveTimeout);
          } catch (firstErr) {
            if (!kIsWeb &&
                token == _streamToken &&
                _player != null &&
                effectiveUa != FloxIptvIngestionService.vlcFallbackUserAgent &&
                resolvedUrl.startsWith('http')) {
              final vlcHeaders = Map<String, String>.from(mergedHeaders)
                ..['User-Agent'] = FloxIptvIngestionService.vlcFallbackUserAgent;
              await _configureFireTvNativeProperties(
                _player!,
                networkTimeout: effectiveTimeout,
                userAgent: FloxIptvIngestionService.vlcFallbackUserAgent,
                profile: profile,
                videoDecoder: effectiveDecoder,
                dolbyVisionMode: effectiveDv,
                targetUrl: resolvedUrl,
              );
              await _player!
                  .open(
                    Media(resolvedUrl, httpHeaders: vlcHeaders),
                    play: play,
                  )
                  .timeout(effectiveTimeout);
              mergedHeaders
                ..clear()
                ..addAll(vlcHeaders);
            } else {
              rethrow;
            }
          }

          if (token != _streamToken) {
            return FloxMediaOpenResult.cancelled();
          }

          _activeOwnerId = ownerId;
          _activeChannelId = channelId;
          _activeLearningKey = effectiveLearningKey;
          _activeRawUrl = trimmedUrl;
          _activeResolvedUrl = resolvedUrl;
          _activeHeaders = Map<String, String>.unmodifiable(mergedHeaders);
          _hasBufferedMedia = true;

          return FloxMediaOpenResult(
            opened: true,
            resolvedUrl: resolvedUrl,
            headers: _activeHeaders,
          );
        } finally {
          if (token == _streamToken) {
            _isOpeningStream = false;
            _isOpeningStreamNotifier.value = false;
          }
        }
      });
    } on TimeoutException {
      if (token == _streamToken) {
        _isOpeningStream = false;
        _isOpeningStreamNotifier.value = false;
      }
      return FloxMediaOpenResult(
        opened: false,
        errorMessage:
            'Stream connection timed out after ${effectiveTimeout.inSeconds}s.',
      );
    } catch (e) {
      if (token == _streamToken) {
        _isOpeningStream = false;
        _isOpeningStreamNotifier.value = false;
      }
      return FloxMediaOpenResult(
        opened: false,
        errorMessage: e.toString(),
      );
    }
  }

  /// Applies decoder or Dolby Vision fixes to the active player and persists
  /// them under [learningKey] when [FloxExtendedSettingsStore.playbackLearningEnabled] is true.
  Future<void> applyPictureWorkaround({
    String? videoDecoder,
    String? dolbyVisionMode,
    String? learningKey,
    String? reason,
  }) async {
    final nextDecoder = videoDecoder != null
        ? FloxExtendedSettingsStore.normalizeVideoDecoder(videoDecoder)
        : _activeVideoDecoder;
    final nextDv = dolbyVisionMode != null
        ? FloxExtendedSettingsStore.normalizeDolbyVisionMode(dolbyVisionMode)
        : _activeDolbyVisionMode;

    final key = (learningKey != null && learningKey.trim().isNotEmpty)
        ? learningKey.trim()
        : _activeLearningKey;
    if (key.isNotEmpty) {
      FloxExtendedSettingsStore.recordLearnedWorkaround(
        key,
        videoDecoderOverride: nextDecoder,
        dolbyVisionOverride: nextDv,
        reason: reason,
      );
    }

    await _serialize(() async {
      final p = _player;
      if (p == null) return;
      await _configureFireTvNativeProperties(
        p,
        networkTimeout: _activeProfile == FloxPlaybackProfile.vod
            ? vodConnectionTimeout
            : defaultConnectionTimeout,
        profile: _activeProfile,
        videoDecoder: nextDecoder,
        dolbyVisionMode: nextDv,
      );
    });
  }

  /// Prepares the singleton decoder for a fullscreen transition when preview
  /// cannot be promoted seamlessly, ensuring two decoders never run together.
  Future<void> prepareForFullscreenPlayer({
    required bool canPromote,
    String? previewOwnerId,
  }) async {
    cancelPendingOpens();
    if (canPromote) return;
    if (previewOwnerId != null && previewOwnerId.isNotEmpty) {
      await stopAndDispose(ifOwnerId: previewOwnerId);
    } else {
      await pauseActive();
    }
  }

  /// Promotes an already-open preview [Player] + [VideoController] into fullscreen
  /// without re-initializing from scratch, or opens [rawUrl] on the single
  /// decoder if not already buffered.
  Future<FloxMediaSession> promoteToFullscreen({
    required String ownerId,
    required String rawUrl,
    String channelId = '',
    String customHeader = '',
    Map<String, String>? extraHeaders,
    FloxPlaybackProfile profile = FloxPlaybackProfile.liveIptv,
    Duration? timeout,
    bool playIfPaused = true,
  }) async {
    final canPromote = canPromoteStream(rawUrl: rawUrl, channelId: channelId);
    final effectiveTimeout = timeout ??
        (profile == FloxPlaybackProfile.vod
            ? vodConnectionTimeout
            : defaultConnectionTimeout);
    if (canPromote) {
      return _serialize(() async {
        _isFullscreenActive = true;
        _activeOwnerId = ownerId;
        await _ensurePlayerLocked(
          networkTimeout: effectiveTimeout,
          profile: profile,
        );
        if (playIfPaused && _player != null && !_player!.state.playing) {
          try {
            await _player!.play();
          } catch (_) {}
        }
        return FloxMediaSession(
          player: _player!,
          videoController: _videoController!,
          promotedFromPreview: true,
          ownerId: ownerId,
          activeChannelId: _activeChannelId,
          activeRawUrl: _activeRawUrl,
          activeResolvedUrl: _activeResolvedUrl,
        );
      });
    }

    _isFullscreenActive = true;
    await openStream(
      ownerId: ownerId,
      rawUrl: rawUrl,
      channelId: channelId,
      customHeader: customHeader,
      extraHeaders: extraHeaders,
      profile: profile,
      timeout: effectiveTimeout,
      play: playIfPaused,
    );

    return _serialize(() async {
      await _ensurePlayerLocked(
        networkTimeout: effectiveTimeout,
        profile: profile,
      );
      _activeOwnerId = ownerId;
      return FloxMediaSession(
        player: _player!,
        videoController: _videoController!,
        promotedFromPreview: false,
        ownerId: ownerId,
        activeChannelId: _activeChannelId,
        activeRawUrl: _activeRawUrl,
        activeResolvedUrl: _activeResolvedUrl,
      );
    });
  }

  /// Opens [rawUrl] using Android's native `Media3` (`VideoPlayerController`)
  /// after releasing any active `libmpv` decoder so only one hardware decoder
  /// exists in memory at once. Automatically bridges DoH, `Authorization`,
  /// `X-Emby-Token`, `Host`, and self-signed HTTPS LAN streams via loopback relay.
  Future<({VideoPlayerController controller, String resolvedUrl, Map<String, String> headers})>
      openMedia3Stream({
    required String ownerId,
    required String rawUrl,
    String channelId = '',
    String customHeader = '',
    Map<String, String>? extraHeaders,
    Duration? timeout,
    FloxPlaybackProfile profile = FloxPlaybackProfile.vod,
    String? learningKey,
    bool play = true,
    bool isFullscreen = true,
    Future<void> Function(VideoPlayerController controller)? onControllerCreated,
    Future<void> Function(VideoPlayerController controller)? onControllerDisposing,
  }) async {
    final trimmedUrl =
        FloxIptvIngestionService.preparePlayableStreamUrl(rawUrl);
    if (trimmedUrl.isEmpty) {
      throw Exception('No stream URL provided.');
    }
    final parsedUri = Uri.tryParse(trimmedUrl);
    if (parsedUri == null || !parsedUri.hasScheme) {
      throw Exception('Invalid stream URL: $trimmedUrl');
    }

    final defaultT = profile == FloxPlaybackProfile.vod
        ? vodConnectionTimeout
        : defaultConnectionTimeout;
    final effectiveTimeout = _clampTimeout(timeout ?? defaultT, profile: profile);
    final effectiveLearningKey = (learningKey != null && learningKey.trim().isNotEmpty)
        ? learningKey.trim()
        : learningKeyFor(channelId: channelId, rawUrl: trimmedUrl);
    final int token = ++_streamToken;

    _isOpeningStream = true;
    _isOpeningStreamNotifier.value = true;

    final playbackRequestHeaders = buildPlaybackHeaders(
      baseHeaders: extraHeaders,
      customHeader: customHeader,
    );
    final initialAuth = (!kIsWeb &&
            (parsedUri.scheme == 'http' || parsedUri.scheme == 'https'))
        ? FloxIptvIngestionService.extractUrlAuthAndHeaders(
            trimmedUrl,
            baseHeaders: playbackRequestHeaders,
            customHeader: customHeader,
            useStreamHeaders: true,
          )
        : (
            url: trimmedUrl,
            headers: playbackRequestHeaders,
          );
    final resolved = (!kIsWeb &&
            profile != FloxPlaybackProfile.liveIptv &&
            (parsedUri.scheme == 'http' || parsedUri.scheme == 'https'))
        ? await FloxIptvIngestionService.resolvePlayableStream(
            trimmedUrl,
            customHeader: customHeader,
            extraHeaders: playbackRequestHeaders,
            timeout: effectiveTimeout,
          ).timeout(effectiveTimeout)
        : (
            url: initialAuth.url,
            headers: buildPlaybackHeaders(
              baseHeaders: initialAuth.headers,
              customHeader: customHeader,
            ),
          );

    if (token != _streamToken) {
      _isOpeningStream = false;
      _isOpeningStreamNotifier.value = false;
      throw Exception('Cancelled');
    }

    return _serialize(() async {
      if (token != _streamToken) {
        throw Exception('Cancelled');
      }
      VideoPlayerController? created;
      String? relayUrl;
      try {
        // Strict single hardware decoder: tear down web HLS, libmpv & any prior Media3 instance first.
        await _disposeWebHlsLocked();
        await _disposeLibMpvLocked();
        await _disposeMedia3Locked();

        final resolvedUri = Uri.parse(resolved.url);
        final effectiveHeaders = buildPlaybackHeaders(
          baseHeaders: resolved.headers,
          customHeader: customHeader,
        );
        if (!effectiveHeaders.keys.any((k) => k.toLowerCase() == 'connection')) {
          effectiveHeaders['Connection'] = 'keep-alive';
        }
        final isLan = flox_io.isPrivateOrLanHost(resolvedUri.host);
        final isPublicDebridCdn = _isDebridOrPublicCdnHost(resolvedUri.host);
        final isHlsPlaylist = resolvedUri.path.toLowerCase().contains('.m3u8') ||
            resolvedUri.path.toLowerCase().contains('.m3u');
        final needsDoH = FloxIptvIngestionService.isDohActive &&
            !isLan &&
            !isPublicDebridCdn &&
            !isHlsPlaylist &&
            profile != FloxPlaybackProfile.liveIptv;
        final needsSelfSignedHttps = resolvedUri.scheme == 'https' &&
            (isLan ||
                resolvedUri.host.contains('sslip.io') ||
                flox_io.isIpLiteral(resolvedUri.host));
        final needsAuthOrHostRelay = effectiveHeaders.keys.any((k) {
          final lower = k.toLowerCase();
          return lower == 'host' ||
              lower == 'authorization' ||
              lower == 'x-emby-token' ||
              lower == 'x-mediabrowser-token' ||
              lower == 'x-emby-authorization';
        });

        Uri playbackUri = resolvedUri;
        Map<String, String> directHeaders = effectiveHeaders;
        if (!kIsWeb && (needsDoH || needsSelfSignedHttps || needsAuthOrHostRelay)) {
          final bridged = await flox_io.registerLocalStreamRelay(
            resolved.url,
            effectiveHeaders,
            dohHostResolver: (!kIsWeb && FloxIptvIngestionService.isDohActive)
                ? FloxIptvIngestionService.resolveHostViaDoh
                : null,
          );
          if (bridged != null && bridged.isNotEmpty) {
            relayUrl = bridged;
            playbackUri = Uri.parse(bridged);
            directHeaders = const <String, String>{};
          }
        }

        created = VideoPlayerController.networkUrl(
          playbackUri,
          httpHeaders: directHeaders,
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: false),
        );
        if (onControllerCreated != null) {
          await onControllerCreated(created);
          if (token != _streamToken) {
            throw Exception('Cancelled');
          }
        }
        debugPrint(
          '[FloxMediaEngine] EXO Media3 initialize -> $playbackUri (relay=${relayUrl != null})',
        );
        await created.initialize().timeout(effectiveTimeout);
        if (token != _streamToken) {
          throw Exception('Cancelled');
        }
        if (play) {
          await created.play();
        }
        _media3Controller = created;
        _media3RelayUrl = relayUrl;
        _activeOwnerId = ownerId;
        _activeChannelId = channelId;
        _activeLearningKey = effectiveLearningKey;
        _activeRawUrl = trimmedUrl;
        _activeResolvedUrl = resolved.url;
        _activeHeaders = Map<String, String>.unmodifiable(resolved.headers);
        _activeProfile = profile;
        _isFullscreenActive = isFullscreen;
        _hasBufferedMedia = true;
        return (
          controller: created,
          resolvedUrl: resolved.url,
          headers: _activeHeaders,
        );
      } catch (e) {
        if (relayUrl != null) {
          flox_io.unregisterLocalStreamRelay(relayUrl);
        }
        if (created != null && !identical(created, _media3Controller)) {
          if (onControllerDisposing != null) {
            try {
              await onControllerDisposing(created);
            } catch (_) {}
          }
          try {
            await created.pause();
          } catch (_) {}
          try {
            await created.dispose();
          } catch (_) {}
          await Future<void>.delayed(const Duration(milliseconds: 60));
        }
        rethrow;
      } finally {
        if (token == _streamToken) {
          _isOpeningStream = false;
          _isOpeningStreamNotifier.value = false;
        }
      }
    });
  }

  /// Exits fullscreen cleanly:
  /// - If [returnToPreviewOwnerId] is non-null and we hold a `libmpv` preview,
  ///   hands the active [Player] + [VideoController] back without disposing it.
  /// - Otherwise stops and disposes the active decoder under the mutex.
  Future<void> exitFullscreen({
    required String ownerId,
    String? returnToPreviewOwnerId,
    bool pauseIfKeepingPreview = false,
  }) async {
    if (returnToPreviewOwnerId != null &&
        returnToPreviewOwnerId.trim().isNotEmpty &&
        _player != null &&
        _media3Controller == null) {
      await _serialize(() async {
        _isFullscreenActive = false;
        if (_activeOwnerId == ownerId || _activeOwnerId == null) {
          _activeOwnerId = returnToPreviewOwnerId;
        }
        if (pauseIfKeepingPreview && _player != null) {
          try {
            await _player!.pause();
          } catch (_) {}
        }
      });
      return;
    }

    _isFullscreenActive = false;
    await stopAndDispose(ifOwnerId: ownerId);
  }

  /// Pauses active playback under the single-flight mutex.
  Future<void> pauseActive({String? ifOwnerId}) {
    return _serialize(() async {
      if (ifOwnerId != null && _activeOwnerId != ifOwnerId) return;
      final webHls = _webHlsHandle;
      if (webHls != null) {
        try {
          webHls.pause();
        } catch (_) {}
      }
      final m3 = _media3Controller;
      if (m3 != null) {
        try {
          await m3.pause();
        } catch (_) {}
      }
      final current = _player;
      if (current != null) {
        try {
          await current.pause();
        } catch (_) {}
      }
    });
  }

  /// Stops and disposes the active decoder (`Media3` or `libmpv`) under the mutex.
  Future<void> stopAndDispose({String? ifOwnerId}) {
    if (ifOwnerId != null && _activeOwnerId != ifOwnerId) {
      return Future<void>.value();
    }
    _streamToken++;
    return _serialize(() async {
      if (ifOwnerId != null && _activeOwnerId != ifOwnerId) {
        return;
      }
      _activeOwnerId = null;
      _activeChannelId = '';
      _activeLearningKey = '';
      _activeRawUrl = '';
      _activeResolvedUrl = '';
      _activeHeaders = const {};
      _isFullscreenActive = false;
      _isOpeningStream = false;
      _isOpeningStreamNotifier.value = false;
      await _disposeWebHlsLocked();
      await _disposeMedia3Locked();
      await _disposeLibMpvLocked();
    });
  }
}
