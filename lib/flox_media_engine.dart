import 'dart:async';
import 'package:flutter/foundation.dart'
    show TargetPlatform, ValueListenable, ValueNotifier, debugPrint, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'flox_platform_io.dart' as flox_io;
import 'iptv_ingestion.dart';
import 'services/subtitle_autoselect_service.dart';
import 'settings_theme_store.dart';

/// Sanitizes double-encoded UTF-8 mojibake sequences (e.g. `â€¢` -> `•`)
/// commonly returned in stream titles, episode labels, and badge strings.
String sanitizeFloxDisplayText(String raw) {
  if (raw.isEmpty) return raw;
  return raw
      .replaceAll('â€¢', '•')
      .replaceAll('â€“', '–')
      .replaceAll('â€”', '—')
      .replaceAll('â€™', "'")
      .replaceAll('â€˜', "'")
      .replaceAll('â€œ', '"')
      .replaceAll('â€\u009d', '"')
      .replaceAll('â˜…', '★')
      .replaceAll('â€¦', '…')
      .replaceAll('â†’', '→')
      .replaceAll("â†'", '→')
      .replaceAll('â†\u0092', '→')
      .replaceAll('Â·', '·')
      .replaceAll('Â ', ' ');
}

/// Playback buffering and latency profile for [FloxPlayerService].
enum FloxPlaybackProfile {
  liveIptv,
  vod,
}

/// Aspect ratio presets exposed in the full-screen FLOX OSD.
enum FloxVideoAspectMode {
  fit,
  fill,
  zoom,
}

class FloxAudioTrack {
  final int groupIndex;
  final int trackIndex;
  final String id;
  final String label;
  final String language;
  final String codecs;
  final int channelCount;
  final int bitrate;
  final bool selected;

  const FloxAudioTrack({
    required this.groupIndex,
    required this.trackIndex,
    required this.id,
    required this.label,
    required this.language,
    required this.codecs,
    required this.channelCount,
    required this.bitrate,
    required this.selected,
  });

  static const Map<String, String> _kIsoLanguageNames = {
    'en': 'English',
    'eng': 'English',
    'hi': 'Hindi',
    'hin': 'Hindi',
    'te': 'Telugu',
    'tel': 'Telugu',
    'ta': 'Tamil',
    'tam': 'Tamil',
    'kn': 'Kannada',
    'kan': 'Kannada',
    'ml': 'Malayalam',
    'mal': 'Malayalam',
    'ko': 'Korean',
    'kor': 'Korean',
    'ja': 'Japanese',
    'jpn': 'Japanese',
    'es': 'Spanish',
    'spa': 'Spanish',
    'fr': 'French',
    'fra': 'French',
    'fre': 'French',
    'de': 'German',
    'deu': 'German',
    'ger': 'German',
    'it': 'Italian',
    'ita': 'Italian',
    'pt': 'Portuguese',
    'por': 'Portuguese',
    'ru': 'Russian',
    'rus': 'Russian',
    'zh': 'Chinese',
    'zho': 'Chinese',
    'chi': 'Chinese',
    'ar': 'Arabic',
    'ara': 'Arabic',
    'bn': 'Bengali',
    'ben': 'Bengali',
    'mr': 'Marathi',
    'mar': 'Marathi',
    'pa': 'Punjabi',
    'pan': 'Punjabi',
    'gu': 'Gujarati',
    'guj': 'Gujarati',
    'ur': 'Urdu',
    'urd': 'Urdu',
    'tr': 'Turkish',
    'tur': 'Turkish',
    'th': 'Thai',
    'tha': 'Thai',
    'vi': 'Vietnamese',
    'vie': 'Vietnamese',
    'id': 'Indonesian',
    'ind': 'Indonesian',
    'pl': 'Polish',
    'pol': 'Polish',
    'nl': 'Dutch',
    'nld': 'Dutch',
    'dut': 'Dutch',
    'sv': 'Swedish',
    'swe': 'Swedish',
    'da': 'Danish',
    'dan': 'Danish',
    'no': 'Norwegian',
    'nor': 'Norwegian',
    'fi': 'Finnish',
    'fin': 'Finnish',
    'cs': 'Czech',
    'ces': 'Czech',
    'cze': 'Czech',
    'hu': 'Hungarian',
    'hun': 'Hungarian',
    'ro': 'Romanian',
    'ron': 'Romanian',
    'rum': 'Romanian',
    'el': 'Greek',
    'ell': 'Greek',
    'gre': 'Greek',
    'he': 'Hebrew',
    'heb': 'Hebrew',
    'uk': 'Ukrainian',
    'ukr': 'Ukrainian',
    'fa': 'Persian',
    'fas': 'Persian',
    'per': 'Persian',
    'fil': 'Filipino',
    'tgl': 'Filipino',
  };

  static final RegExp _kDomainOrReleaseNoiseRegex = RegExp(
    r'(?:https?://\S+|www\.[^\s•|]+|\b[a-z0-9-]+\.(?:com|org|net|in|co|cc|tv|to|io|vip|me|club|fun|site|company|app|info|xyz|biz|live|stream|ws|pw|pro|mov)\b|\b(?:movierulz|tamilmv|tamilrockers|yify|yts|rarbg|eztv|web-?dl|webrip|hdrip|brrip|bluray|dvdrip|hdtv|remux|hevc|avc|x264|x265|h\.?264|h\.?265|10bit|2160p|1080p|720p|480p|4k|uhd|fhd|hd|aac|ac3|eac3|ec-?3|ddp|dd\+|dts(?:-hd)?|truehd|flac|mp3|opus|vorbis|pcm)\b)',
    caseSensitive: false,
  );

  static bool _isUnknownOrRawAudioLabel(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return true;
    final lower = trimmed.toLowerCase();
    if (lower == 'und' ||
        lower == 'unknown' ||
        lower == 'zxx' ||
        lower == 'mul' ||
        lower == 'none' ||
        lower == 'n/a' ||
        lower.contains('unknown language')) {
      return true;
    }
    if (_kDomainOrReleaseNoiseRegex.hasMatch(trimmed)) {
      return true;
    }
    if (RegExp(r'^(track|audio|stream)\s*#?\d+$', caseSensitive: false)
            .hasMatch(trimmed) ||
        RegExp(
          r'^(aac|ac3|eac3|ec-3|dts|dts-hd|truehd|atmos|mp3|opus|vorbis|flac|pcm|stereo|mono|5\.1|7\.1)$',
          caseSensitive: false,
        ).hasMatch(trimmed)) {
      return true;
    }
    if (lower.startsWith('audio/') ||
        RegExp(r'^und\s*[-•]', caseSensitive: false).hasMatch(trimmed) ||
        RegExp(r'^[a-z]{2,3}\s*[-•]\s*audio/', caseSensitive: false)
            .hasMatch(trimmed)) {
      return true;
    }
    return false;
  }

  static String _formatChannelLayout(int count, {String hint = ''}) {
    final lower = hint.toLowerCase();
    if (lower.contains('atmos')) return 'Atmos';
    if (count >= 8 || lower.contains('7.1') || lower.contains('7ch')) {
      return '7.1';
    }
    if (count == 6 ||
        count == 5 ||
        lower.contains('5.1') ||
        lower.contains('6ch') ||
        lower.contains('ddp5') ||
        lower.contains('dd5')) {
      return '5.1';
    }
    if (count == 2 || lower.contains('stereo') || lower.contains('2.0')) {
      return 'Stereo';
    }
    if (count == 1 || lower.contains('mono') || lower.contains('1.0')) {
      return 'Mono';
    }
    if (count > 0) return '${count}ch';
    return '';
  }

  String? _resolveKnownLanguage(String rawLang) {
    final norm = rawLang.trim().toLowerCase();
    if (norm.isEmpty ||
        norm == 'und' ||
        norm == 'unknown' ||
        norm == 'zxx' ||
        norm == 'mul' ||
        norm == 'none') {
      return null;
    }
    final direct = _kIsoLanguageNames[norm];
    if (direct != null) return direct;
    final base = norm.split(RegExp(r'[-_]')).first;
    final fromBase = _kIsoLanguageNames[base];
    if (fromBase != null) return fromBase;
    for (final name in _kIsoLanguageNames.values) {
      if (name.toLowerCase() == norm) return name;
    }
    return null;
  }

  String? _extractLanguageFromText(String raw) {
    if (raw.trim().isEmpty) return null;
    final stripped = raw
        .replaceAll(_kDomainOrReleaseNoiseRegex, ' ')
        .replaceAll(RegExp(r'[^\p{L}0-9]+', unicode: true), ' ');
    for (final token in stripped.split(RegExp(r'\s+'))) {
      final t = token.trim().toLowerCase();
      if (t.length < 2) continue;
      // Avoid accidental 2-letter English noise words when scanning release labels
      if (const {'in', 'is', 'it', 'no', 'to', 'on', 'or', 'id', 'he', 'da', 'de', 'fi'}
          .contains(t)) {
        continue;
      }
      final hit = _resolveKnownLanguage(t);
      if (hit != null) return hit;
    }
    return null;
  }

  String get displayLabel {
    final mappedLang = _resolveKnownLanguage(language) ??
        _resolveKnownLanguage(id) ??
        _extractLanguageFromText(label);

    final String primary;
    if (mappedLang != null) {
      primary = mappedLang;
    } else if (!_isUnknownOrRawAudioLabel(label)) {
      final cleanLabel = label
          .replaceAll(RegExp(r'\s*-\s*AUDIO/[^\s•]+', caseSensitive: false), '')
          .replaceAll(RegExp(r'^AUDIO/[^\s•]+\s*', caseSensitive: false), '')
          .replaceAll(RegExp(r'[\[\(].*?[\]\)]'), ' ')
          .replaceAll(RegExp(r'\s*(?:•|\|)\s*(?:5\.1|7\.1|2\.0|stereo|mono|atmos)\b', caseSensitive: false), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final mappedLabelLang = _resolveKnownLanguage(cleanLabel);
      primary = mappedLabelLang ??
          (cleanLabel.isNotEmpty && !_isUnknownOrRawAudioLabel(cleanLabel)
              ? cleanLabel
              : 'Audio Track ${trackIndex + 1}');
    } else {
      final normLang = language.trim();
      final lowerLang = normLang.toLowerCase();
      if (normLang.isNotEmpty &&
          lowerLang != 'und' &&
          lowerLang != 'unknown' &&
          lowerLang != 'zxx' &&
          lowerLang != 'none' &&
          !_kDomainOrReleaseNoiseRegex.hasMatch(normLang)) {
        primary = normLang.length <= 3
            ? normLang.toUpperCase()
            : '${normLang[0].toUpperCase()}${normLang.substring(1)}';
      } else {
        primary = 'Audio Track ${trackIndex + 1}';
      }
    }

    final parts = <String>[primary];
    final layout = _formatChannelLayout(
      channelCount,
      hint: '$label $codecs',
    );
    if (layout.isNotEmpty && !primary.toLowerCase().contains(layout.toLowerCase())) {
      parts.add(layout);
    }
    return parts.join(' • ');
  }
}

class FloxSubtitleTrack {
  final int groupIndex;
  final int trackIndex;
  final String id;
  final String label;
  final String language;
  final String mimeType;
  final bool selected;

  const FloxSubtitleTrack({
    required this.groupIndex,
    required this.trackIndex,
    required this.id,
    required this.label,
    required this.language,
    required this.mimeType,
    required this.selected,
  });

  String get displayLabel {
    if (label.isNotEmpty && language.isNotEmpty) {
      return '$label (${language.toUpperCase()})';
    }
    if (label.isNotEmpty) return label;
    if (language.isNotEmpty) return language.toUpperCase();
    return 'Subtitle ${trackIndex + 1}';
  }
}

class FloxMediaOpenResult {
  final bool opened;
  final bool cancelled;
  final bool reusedSurface;
  final String resolvedUrl;
  final Map<String, String> headers;
  final String? errorMessage;

  const FloxMediaOpenResult({
    required this.opened,
    this.cancelled = false,
    this.reusedSurface = false,
    this.resolvedUrl = '',
    this.headers = const {},
    this.errorMessage,
  });

  factory FloxMediaOpenResult.cancelled() =>
      const FloxMediaOpenResult(opened: false, cancelled: true);
}

/// App-wide unified FLOX player service backed by one singleton native Media3
/// ExoPlayer instance on Android (`FloxExoPlayerBridge`), HLS.js / `<video>` on Web,
/// and `VideoPlayerController` on Windows.
///
/// Guarantees a single active decoder and seamless `Texture` surface reparenting
/// between the Live TV inline preview box and the full-screen `FloxPlayerScreen`.
class FloxPlayerService {
  FloxPlayerService._() {
    position.addListener(_syncExternalCuesForCurrentPosition);
  }

  static final FloxPlayerService instance = FloxPlayerService._();

  static const String defaultUserAgent = 'VLC/3.0.20 LibVLC/3.0.20';

  static const MethodChannel _methodChannel =
      MethodChannel('com.flox.app.flox/player');
  static const EventChannel _eventChannel =
      EventChannel('com.flox.app.flox/player_events');

  final ValueNotifier<int?> textureId = ValueNotifier<int?>(null);
  final ValueNotifier<bool> isPlaying = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isBuffering = ValueNotifier<bool>(false);
  final ValueNotifier<Duration> position = ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<Duration> duration = ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<Duration> bufferedPosition =
      ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<Size> videoSize = ValueNotifier<Size>(const Size(16, 9));
  final ValueNotifier<double> playbackSpeed = ValueNotifier<double>(1.0);
  final ValueNotifier<List<FloxAudioTrack>> audioTracks =
      ValueNotifier<List<FloxAudioTrack>>(const []);
  final ValueNotifier<List<FloxSubtitleTrack>> subtitleTracks =
      ValueNotifier<List<FloxSubtitleTrack>>(const []);
  final ValueNotifier<List<FloxExternalSubtitleOption>> externalSubtitles =
      ValueNotifier<List<FloxExternalSubtitleOption>>(const []);
  final ValueNotifier<String?> selectedExternalSubtitleId =
      ValueNotifier<String?>(null);
  final ValueNotifier<bool> isLoadingExternalSubtitles =
      ValueNotifier<bool>(false);
  final ValueNotifier<List<String>> activeCues = ValueNotifier<List<String>>(const []);
  final ValueNotifier<Duration> subtitleSyncOffset =
      ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<bool> isReconnectingNative = ValueNotifier<bool>(false);
  final ValueNotifier<String?> reconnectingStatus = ValueNotifier<String?>(null);
  final ValueNotifier<String?> errorMessage = ValueNotifier<String?>(null);
  final ValueNotifier<bool> isCompleted = ValueNotifier<bool>(false);
  final ValueNotifier<String> activeUrl = ValueNotifier<String>('');
  final ValueNotifier<String> activeOwnerId = ValueNotifier<String>('');
  final ValueNotifier<String> activeChannelId = ValueNotifier<String>('');
  final ValueNotifier<int> sessionGeneration = ValueNotifier<int>(0);
  final ValueNotifier<bool> firstFrameRendered = ValueNotifier<bool>(false);
  final ValueNotifier<int> vodStallCount = ValueNotifier<int>(0);
  final ValueNotifier<String> lastVodStallReason = ValueNotifier<String>('none');
  DateTime? _vodBufferingStartedAt;
  int _lastVodSessionStalls = 0;
  String _lastVodSessionReason = 'none';

  // Web & Desktop handles when not using Android native ExoPlayer bridge.
  flox_io.FloxWebStreamHandle? _webHandle;
  final ValueNotifier<int> webHandleRevision = ValueNotifier<int>(0);
  VideoPlayerController? _desktopController;
  VoidCallback? _desktopListener;
  final ValueNotifier<VideoPlayerController?> desktopControllerNotifier =
      ValueNotifier<VideoPlayerController?>(null);

  StreamSubscription<dynamic>? _eventSub;
  Future<void> _opQueue = Future<void>.value();
  int _openToken = 0;
  int _sessionGeneration = 0;
  bool _isStopping = false;
  bool _isReleased = false;
  bool _bridgeInitialized = false;
  bool _isLiveStream = false;
  bool _userDisabledSubtitles = false;
  bool _userPickedSubtitle = false;
  bool _userPickedAudio = false;
  bool _englishAudioApplied = false;
  bool _englishSubApplied = false;
  bool _openSubsAttempted = false;
  Timer? _openSubsTimer;
  String _subImdbId = '';
  String _subTmdbId = '';
  bool _subIsSeries = false;
  int _subSeason = 0;
  int _subEpisode = 0;
  List<FloxSubtitleCue> _loadedExternalCues = const [];
  List<String> _latestRawEmbeddedCues = const [];
  final List<Timer> _embeddedCueDelayTimers = <Timer>[];
  int _embeddedCueGen = 0;

  /// Brief non-intrusive toast text (e.g. `English subtitles loaded`).
  final ValueNotifier<String?> toastMessage = ValueNotifier<String?>(null);
  String _activeRawUrl = '';
  Map<String, String> _activeHeaders = const {};

  bool get isAndroidNative =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get isLiveStream => _isLiveStream;
  String get activeRawUrl => _activeRawUrl;
  Map<String, String> get activeHeaders => _activeHeaders;
  flox_io.FloxWebStreamHandle? get webHandle => _webHandle;
  int get currentGeneration => _sessionGeneration;
  bool get isSessionActive =>
      !_isStopping && !_isReleased && _activeRawUrl.isNotEmpty;

  String get lastVodStallsSummary {
    final count = vodStallCount.value > 0 ? vodStallCount.value : _lastVodSessionStalls;
    final reason = vodStallCount.value > 0 ? lastVodStallReason.value : _lastVodSessionReason;
    if (count == 0) return '0 stalls (Clean)';
    return '$count stalls (Last: $reason)';
  }

  void recordVodStall(String reason) {
    if (_isLiveStream) return;
    vodStallCount.value = vodStallCount.value + 1;
    lastVodStallReason.value = reason;
    _lastVodSessionStalls = vodStallCount.value;
    _lastVodSessionReason = reason;
  }

  void _trackVodBufferingTransition(bool buffering) {
    if (_isLiveStream || !firstFrameRendered.value) return;
    if (buffering) {
      _vodBufferingStartedAt ??= DateTime.now();
    } else if (_vodBufferingStartedAt != null) {
      final elapsedMs =
          DateTime.now().difference(_vodBufferingStartedAt!).inMilliseconds;
      _vodBufferingStartedAt = null;
      if (elapsedMs >= 400) {
        recordVodStall('buffering');
      }
    }
  }

  static const String _prefBreadcrumbKey = 'flox_last_playback_breadcrumb';

  static Future<void> recordExitBreadcrumb(String tag) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ts = DateTime.now().toIso8601String();
      await prefs.setString(_prefBreadcrumbKey, '$tag @ $ts');
    } catch (_) {}
  }

  static Future<String> readExitBreadcrumb() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_prefBreadcrumbKey) ?? '';
    } catch (_) {
      return '';
    }
  }

  bool get hasActiveMedia =>
      _activeRawUrl.isNotEmpty &&
      (isAndroidNative
          ? textureId.value != null
          : kIsWeb
              ? _webHandle != null
              : _desktopController != null);

  ValueListenable<flox_io.FloxWebStreamHandle?> get webHandleListenable {
    _webHandleMirror.value = _webHandle;
    return _webHandleMirror;
  }

  final ValueNotifier<flox_io.FloxWebStreamHandle?> _webHandleMirror =
      ValueNotifier<flox_io.FloxWebStreamHandle?>(null);

  Future<T> _serialize<T>(Future<T> Function() fn) {
    final completer = Completer<T>();
    _opQueue = _opQueue.then((_) async {
      try {
        completer.complete(await fn());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  void cancelPendingOpens() {
    _openToken++;
  }

  static Map<String, String> buildPlaybackHeaders({
    Map<String, String>? headers,
    String customHeader = '',
    bool useStreamHeaders = true,
  }) {
    final base = useStreamHeaders
        ? FloxIptvIngestionService.buildRequestHeaders(customHeader: customHeader)
        : FloxIptvIngestionService.buildApiHeaders(customHeader: customHeader);
    final merged = <String, String>{
      ...base,
      ...?headers,
    };
    final hasUa = merged.keys
        .any((k) => k.toLowerCase() == 'user-agent' && (merged[k] ?? '').trim().isNotEmpty);
    if (!hasUa && !kIsWeb) {
      merged['User-Agent'] = defaultUserAgent;
    }
    if (!merged.keys.any((k) => k.toLowerCase() == 'accept')) {
      merged['Accept'] = '*/*';
    }
    return merged;
  }

  static bool shouldUseWebHls({
    required String streamUrl,
    String mediaType = 'iptv',
  }) {
    if (!kIsWeb) return false;
    final clean = streamUrl.trim().toLowerCase();
    return clean.isNotEmpty;
  }

  Future<void> _ensureAndroidBridge() async {
    if (!isAndroidNative) return;
    if (_eventSub == null) {
      _eventSub = _eventChannel.receiveBroadcastStream().listen(
        (dynamic raw) {
          if (raw is Map) {
            _handleNativeEvent(Map<Object?, Object?>.from(raw));
          }
        },
        onError: (Object err) {
          debugPrint('[FloxPlayerService] EventChannel error: $err');
        },
      );
    }
    if (!_bridgeInitialized || textureId.value == null) {
      final res = await _methodChannel.invokeMapMethod<String, dynamic>('initialize');
      final tid = (res?['textureId'] as num?)?.toInt();
      if (tid != null && tid >= 0) {
        textureId.value = tid;
        _bridgeInitialized = true;
      }
    }
  }

  void _handleNativeEvent(Map<Object?, Object?> event) {
    if (_isStopping || _isReleased || _activeRawUrl.isEmpty) return;
    final type = event['type']?.toString() ?? '';
    switch (type) {
      case 'position':
      case 'state':
        final posMs = (event['positionMs'] as num?)?.toInt() ?? 0;
        final durMs = (event['durationMs'] as num?)?.toInt() ?? 0;
        final bufMs = (event['bufferedMs'] as num?)?.toInt() ?? 0;
        final playing = event['isPlaying'] == true;
        final buffering = event['isBuffering'] == true;
        final w = (event['videoWidth'] as num?)?.toDouble() ?? 0.0;
        final h = (event['videoHeight'] as num?)?.toDouble() ?? 0.0;
        final par = (event['pixelWidthHeightRatio'] as num?)?.toDouble() ?? 1.0;
        final spd = (event['speed'] as num?)?.toDouble() ?? 1.0;

        position.value = Duration(milliseconds: posMs < 0 ? 0 : posMs);
        duration.value = Duration(milliseconds: durMs < 0 ? 0 : durMs);
        bufferedPosition.value = Duration(milliseconds: bufMs < 0 ? 0 : bufMs);
        isPlaying.value = playing;
        isBuffering.value = buffering;
        _trackVodBufferingTransition(buffering);
        playbackSpeed.value = spd;
        if (w > 0 && h > 0) {
          final displayW = w * (par > 0 ? par : 1.0);
          videoSize.value = Size(displayW, h);
        }
        if (playing && (w > 0 && h > 0 || posMs > 0)) {
          firstFrameRendered.value = true;
        }
        if (playing) {
          isReconnectingNative.value = false;
          reconnectingStatus.value = null;
          errorMessage.value = null;
        }
        break;
      case 'tracks':
        final rawAudio = event['audio'];
        final rawSubs = event['subtitles'];
        if (rawAudio is List) {
          audioTracks.value = rawAudio.whereType<Map>().map((m) {
            return FloxAudioTrack(
              groupIndex: (m['groupIndex'] as num?)?.toInt() ?? 0,
              trackIndex: (m['trackIndex'] as num?)?.toInt() ?? 0,
              id: (m['id'] ?? '').toString(),
              label: (m['label'] ?? '').toString(),
              language: (m['language'] ?? '').toString(),
              codecs: (m['codecs'] ?? '').toString(),
              channelCount: (m['channelCount'] as num?)?.toInt() ?? 0,
              bitrate: (m['bitrate'] as num?)?.toInt() ?? -1,
              selected: m['selected'] == true,
            );
          }).toList(growable: false);
        }
        if (rawSubs is List) {
          final parsedSubs = rawSubs.whereType<Map>().map((m) {
            return FloxSubtitleTrack(
              groupIndex: (m['groupIndex'] as num?)?.toInt() ?? 0,
              trackIndex: (m['trackIndex'] as num?)?.toInt() ?? 0,
              id: (m['id'] ?? '').toString(),
              label: (m['label'] ?? '').toString(),
              language: (m['language'] ?? '').toString(),
              mimeType: (m['mimeType'] ?? '').toString(),
              selected: m['selected'] == true,
            );
          }).toList(growable: false);
          subtitleTracks.value = parsedSubs;
          _autoEnableDefaultSubtitleIfNeeded(parsedSubs);
        }
        _applyEnglishPreferences();
        break;
      case 'cues':
        final rawLines = event['lines'];
        if (rawLines is List) {
          final lines =
              rawLines.map((e) => e.toString()).toList(growable: false);
          _latestRawEmbeddedCues = lines;
          if (_loadedExternalCues.isNotEmpty) break;
          final delay = subtitleSyncOffset.value;
          if (delay > Duration.zero) {
            final gen = _embeddedCueGen;
            if (_embeddedCueDelayTimers.length > 16) {
              _embeddedCueDelayTimers.removeAt(0).cancel();
            }
            late final Timer timer;
            timer = Timer(delay, () {
              _embeddedCueDelayTimers.remove(timer);
              if (gen != _embeddedCueGen || _loadedExternalCues.isNotEmpty) {
                return;
              }
              activeCues.value = lines;
            });
            _embeddedCueDelayTimers.add(timer);
          } else {
            activeCues.value = lines;
          }
        }
        break;
      case 'reconnecting':
        final attempt = (event['attempt'] as num?)?.toInt() ?? 1;
        final maxAtt = (event['maxAttempts'] as num?)?.toInt() ?? 3;
        isReconnectingNative.value = true;
        if (!_isLiveStream) {
          reconnectingStatus.value = 'Reconnecting stream ($attempt/$maxAtt)...';
        }
        isBuffering.value = true;
        break;
      case 'completed':
        isReconnectingNative.value = false;
        isPlaying.value = false;
        isBuffering.value = false;
        isCompleted.value = true;
        break;
      case 'error':
        isReconnectingNative.value = false;
        reconnectingStatus.value = null;
        isBuffering.value = false;
        isPlaying.value = false;
        errorMessage.value =
            (event['message'] ?? 'Stream playback error').toString();
        break;
    }
  }

  /// Opens [rawUrl] in the unified FLOX singleton player.
  /// Handles URL auth normalization (`user:pass@`), VLC User-Agent injection,
  /// DoH / local stream relay when enabled, and adaptive Live/VOD load profiles.
  Future<FloxMediaOpenResult> openStream({
    required String rawUrl,
    required String ownerId,
    String channelId = '',
    bool isLive = false,
    FloxPlaybackProfile? profile,
    Map<String, String>? headers,
    String customHeader = '',
    Duration? startPosition,
    String? subtitleUrl,
    String? subtitleMimeType,
    String? subtitleLabel,
    bool autoPlay = true,
    double initialVolume = 1.0,
    String imdbId = '',
    String tmdbId = '',
    bool isSeriesContent = false,
    int season = 0,
    int episode = 0,
    List<String> initialExternalSubtitles = const [],
  }) async {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) {
      return const FloxMediaOpenResult(
        opened: false,
        errorMessage: 'Empty stream URL',
      );
    }

    final token = ++_openToken;
    final gen = ++_sessionGeneration;
    sessionGeneration.value = gen;
    _isStopping = false;
    _isReleased = false;
    firstFrameRendered.value = false;
    isPlaying.value = false;
    isBuffering.value = true;
    errorMessage.value = null;
    reconnectingStatus.value = null;
    final effectiveLive = profile != null
        ? profile == FloxPlaybackProfile.liveIptv
        : isLive;
    _vodBufferingStartedAt = null;
    if (!effectiveLive) {
      vodStallCount.value = 0;
      lastVodStallReason.value = 'none';
      _lastVodSessionStalls = 0;
      _lastVodSessionReason = 'none';
    }

    return _serialize<FloxMediaOpenResult>(() async {
      if (token != _openToken || gen != _sessionGeneration) {
        return FloxMediaOpenResult.cancelled();
      }

      _isLiveStream = effectiveLive;
      _userDisabledSubtitles = false;
      _userPickedSubtitle = false;
      _userPickedAudio = false;
      _englishAudioApplied = false;
      _englishSubApplied = false;
      _openSubsAttempted = false;
      _openSubsTimer?.cancel();
      _openSubsTimer = null;
      _subImdbId = imdbId.trim();
      _subTmdbId = tmdbId.trim();
      _subIsSeries = isSeriesContent;
      _subSeason = season;
      _subEpisode = episode;
      _loadedExternalCues = const [];
      _latestRawEmbeddedCues = const [];
      _cancelEmbeddedCueTimers();
      selectedExternalSubtitleId.value = null;
      externalSubtitles.value = _parseInitialExternalSubtitles(
        initialExternalSubtitles,
      );
      if (subtitleUrl != null && subtitleUrl.trim().isNotEmpty) {
        _openSubsAttempted = true;
      }
      isCompleted.value = false;
      isReconnectingNative.value = false;
      errorMessage.value = null;
      reconnectingStatus.value = null;
      activeCues.value = const [];
      audioTracks.value = const [];
      subtitleTracks.value = const [];
      videoSize.value = const Size(16, 9);
      isBuffering.value = true;
      position.value = startPosition ?? Duration.zero;
      duration.value = Duration.zero;

      if (!effectiveLive &&
          (_subImdbId.isNotEmpty || _subTmdbId.isNotEmpty)) {
        unawaited(discoverExternalSubtitles(token: token));
      }

      final auth = FloxIptvIngestionService.extractUrlAuthAndHeaders(
        trimmed,
        baseHeaders: headers,
        customHeader: customHeader,
        useStreamHeaders: true,
      );
      String resolvedUrl = auth.url;
      final resolvedHeaders = buildPlaybackHeaders(
        headers: auth.headers,
        customHeader: customHeader,
        useStreamHeaders: true,
      );

      if (!kIsWeb) {
        try {
          if (FloxIptvIngestionService.isDohActive) {
            final relay = await flox_io.registerLocalStreamRelay(
              resolvedUrl,
              resolvedHeaders,
              dohHostResolver: (host) =>
                  FloxIptvIngestionService.resolveHostViaDoh(host),
            );
            if (relay != null && relay.isNotEmpty) {
              resolvedUrl = relay;
            }
          }
        } catch (e) {
          debugPrint('[FloxPlayerService] Local DoH relay skipped: $e');
        }
      }

      if (token != _openToken) return FloxMediaOpenResult.cancelled();

      _activeRawUrl = trimmed;
      _activeHeaders = resolvedHeaders;
      activeUrl.value = resolvedUrl;
      activeOwnerId.value = ownerId;
      activeChannelId.value = channelId;

      if (isAndroidNative) {
        await _ensureAndroidBridge();
        if (token != _openToken) return FloxMediaOpenResult.cancelled();
        final res = await _methodChannel.invokeMapMethod<String, dynamic>('open', {
          'url': resolvedUrl,
          'headers': resolvedHeaders,
          'isLive': effectiveLive,
          'autoPlay': autoPlay,
          'volume': initialVolume.clamp(0.0, 1.0),
          'audioCompatMode':
              FloxExtendedSettingsStore.nativeAudioCompatibilityMode,
          'videoOutputMode':
              FloxExtendedSettingsStore.nativeVideoOutputMode,
          'positionMs':
              (!effectiveLive && startPosition != null) ? startPosition.inMilliseconds : 0,
          if (subtitleUrl != null && subtitleUrl.trim().isNotEmpty)
            'subtitleUrl': subtitleUrl.trim(),
          if (subtitleMimeType != null && subtitleMimeType.trim().isNotEmpty)
            'subtitleMimeType': subtitleMimeType.trim(),
          if (subtitleLabel != null && subtitleLabel.trim().isNotEmpty)
            'subtitleLabel': subtitleLabel.trim(),
        });
        final tid = (res?['textureId'] as num?)?.toInt();
        if (tid != null && tid >= 0) {
          textureId.value = tid;
          _bridgeInitialized = true;
        }
        return FloxMediaOpenResult(
          opened: true,
          resolvedUrl: resolvedUrl,
          headers: resolvedHeaders,
        );
      }

      if (kIsWeb) {
        await _disposeWebLocked();
        final handle = flox_io.createWebHlsStreamHandle();
        if (handle == null) {
          return const FloxMediaOpenResult(
            opened: false,
            errorMessage: 'Web player handle unavailable',
          );
        }
        handle.onPlayingChanged = (playing) {
          if (gen != _sessionGeneration || _isStopping) return;
          isPlaying.value = playing;
          if (playing) {
            firstFrameRendered.value = true;
            isBuffering.value = false;
            errorMessage.value = null;
          }
        };
        handle.onBufferingChanged = (buf) {
          if (gen != _sessionGeneration || _isStopping) return;
          isBuffering.value = buf;
          _trackVodBufferingTransition(buf);
        };
        handle.onProgressChanged = (pos, dur) {
          if (gen != _sessionGeneration || _isStopping) return;
          position.value = pos;
          duration.value = dur;
        };
        handle.onError = (err) {
          if (gen != _sessionGeneration || _isStopping) return;
          isBuffering.value = false;
          isPlaying.value = false;
          errorMessage.value = err;
        };
        handle.onSubtitleTracksChanged = (rawList) {
          final parsedSubs = rawList.map((m) {
            final idx = (m['index'] as num?)?.toInt() ?? 0;
            return FloxSubtitleTrack(
              groupIndex: 0,
              trackIndex: idx,
              id: 'web_sub_$idx',
              label: (m['label'] ?? 'Subtitle ${idx + 1}').toString(),
              language: (m['language'] ?? '').toString(),
              mimeType: 'text/vtt',
              selected: m['selected'] == true,
            );
          }).toList(growable: false);
          subtitleTracks.value = parsedSubs;
          _autoEnableDefaultSubtitleIfNeeded(parsedSubs);
        };
        _webHandle = handle;
        _webHandleMirror.value = handle;
        webHandleRevision.value++;
        final normalizedWebUrl = effectiveLive
            ? _normalizeLiveUrlForWeb(resolvedUrl)
            : resolvedUrl;
        final webSrc =
            FloxIptvIngestionService.proxiedUri(normalizedWebUrl).toString();
        await handle.open(
          webSrc,
          isLiveIptv: effectiveLive,
          play: autoPlay,
        );
        if (!effectiveLive && startPosition != null && startPosition > Duration.zero) {
          handle.seek(startPosition);
        }
        return FloxMediaOpenResult(
          opened: true,
          resolvedUrl: webSrc,
          headers: resolvedHeaders,
        );
      }

      // Desktop (Windows / macOS / Linux) fallback via video_player
      await _disposeDesktopLocked();
      final ctrl = VideoPlayerController.networkUrl(
        Uri.parse(resolvedUrl),
        httpHeaders: resolvedHeaders,
      );
      _desktopController = ctrl;
      desktopControllerNotifier.value = ctrl;
      await ctrl.initialize();
      if (token != _openToken) {
        await _disposeDesktopLocked();
        return FloxMediaOpenResult.cancelled();
      }
      _desktopListener = () {
        if (gen != _sessionGeneration || _isStopping) return;
        final v = ctrl.value;
        isPlaying.value = v.isPlaying;
        isBuffering.value = v.isBuffering;
        _trackVodBufferingTransition(v.isBuffering);
        position.value = v.position;
        duration.value = v.duration;
        if (v.size.width > 0 && v.size.height > 0) {
          videoSize.value = v.size;
        }
        if (v.isPlaying && (v.size.width > 0 && v.size.height > 0 || v.position > Duration.zero)) {
          firstFrameRendered.value = true;
        }
        if (v.hasError) {
          errorMessage.value = v.errorDescription ?? 'Playback error';
        } else if (!effectiveLive &&
            v.duration > Duration.zero &&
            v.position >= v.duration - const Duration(milliseconds: 400) &&
            !v.isPlaying) {
          isCompleted.value = true;
        }
      };
      ctrl.addListener(_desktopListener!);
      if (!effectiveLive && startPosition != null && startPosition > Duration.zero) {
        await ctrl.seekTo(startPosition);
      }
      if (autoPlay) {
        await ctrl.play();
      }
      return FloxMediaOpenResult(
        opened: true,
        resolvedUrl: resolvedUrl,
        headers: resolvedHeaders,
      );
    });
  }

  /// Checks if the current singleton surface is already streaming [url] for [ownerId]
  /// (or a preview channel) so fullscreen transition reparents seamlessly without reopening.
  bool canPromoteActiveStream({
    required String url,
    String? channelId,
  }) {
    if (!hasActiveMedia || errorMessage.value != null) return false;
    if (channelId != null &&
        channelId.isNotEmpty &&
        activeChannelId.value == channelId) {
      return true;
    }
    return _activeRawUrl == url.trim() || activeUrl.value == url.trim();
  }

  void transferOwnership(String newOwnerId) {
    activeOwnerId.value = newOwnerId;
  }

  Future<void> play() => _serialize(() async {
        if (isAndroidNative) {
          await _methodChannel.invokeMethod('play');
        } else if (kIsWeb) {
          _webHandle?.play();
        } else {
          await _desktopController?.play();
        }
      });

  Future<void> pause({String? ifOwnerId}) => _serialize(() async {
        if (ifOwnerId != null && activeOwnerId.value != ifOwnerId) return;
        if (isAndroidNative) {
          await _methodChannel.invokeMethod('pause');
        } else if (kIsWeb) {
          _webHandle?.pause();
        } else {
          await _desktopController?.pause();
        }
      });

  /// Idempotent hard reset & teardown for Back, Stop, and Channel/Movie switches.
  /// Increments generation, clears all displayed metadata synchronously, mutes,
  /// and bounds native stop/dispose waits so a stalled codec cannot freeze UI.
  Future<void> safeStopAndRelease({
    String? ifOwnerId,
    Duration timeout = const Duration(milliseconds: 650),
  }) async {
    if (ifOwnerId != null && activeOwnerId.value != ifOwnerId) return;
    if (_isStopping) return;
    _isStopping = true;
    _openToken++;
    _sessionGeneration++;
    sessionGeneration.value = _sessionGeneration;
    _openSubsTimer?.cancel();
    _openSubsTimer = null;

    _activeRawUrl = '';
    _activeHeaders = const {};
    activeUrl.value = '';
    activeChannelId.value = '';
    activeOwnerId.value = '';
    isPlaying.value = false;
    isBuffering.value = false;
    isCompleted.value = false;
    firstFrameRendered.value = false;
    errorMessage.value = null;
    isReconnectingNative.value = false;
    reconnectingStatus.value = null;
    activeCues.value = const [];
    audioTracks.value = const [];
    subtitleTracks.value = const [];
    externalSubtitles.value = const [];
    selectedExternalSubtitleId.value = null;
    _loadedExternalCues = const [];
    _latestRawEmbeddedCues = const [];
    _cancelEmbeddedCueTimers();
    videoSize.value = const Size(16, 9);
    position.value = Duration.zero;
    duration.value = Duration.zero;
    bufferedPosition.value = Duration.zero;

    try {
      await _serialize(() async {
        if (isAndroidNative) {
          try {
            await _methodChannel
                .invokeMethod('setVolume', {'volume': 0.0})
                .timeout(const Duration(milliseconds: 250));
          } catch (_) {}
          try {
            await _methodChannel.invokeMethod('stop').timeout(timeout);
          } catch (e) {
            debugPrint('[FloxPlayerService] native stop bounded/ignored: $e');
          }
          textureId.value = null;
          _bridgeInitialized = false;
        } else if (kIsWeb) {
          await _disposeWebLocked();
        } else {
          await _disposeDesktopLocked().timeout(timeout);
        }
      }).timeout(timeout + const Duration(milliseconds: 150));
    } catch (e) {
      debugPrint('[FloxPlayerService] safeStopAndRelease bounded: $e');
    } finally {
      _isStopping = false;
      _isReleased = true;
    }
  }

  Future<void> hardResetForNextSession({String? ifOwnerId}) =>
      safeStopAndRelease(ifOwnerId: ifOwnerId);

  Future<void> stop({String? ifOwnerId}) =>
      safeStopAndRelease(ifOwnerId: ifOwnerId);

  Future<void> seekTo(Duration target) => _serialize(() async {
        final clamped = target < Duration.zero ? Duration.zero : target;
        if (isAndroidNative) {
          await _methodChannel.invokeMethod('seekTo', {
            'positionMs': clamped.inMilliseconds,
          });
        } else if (kIsWeb) {
          _webHandle?.seek(clamped);
        } else {
          await _desktopController?.seekTo(clamped);
        }
      });

  Future<void> setVolume(double volume) => _serialize(() async {
        final v = volume.clamp(0.0, 1.0);
        if (isAndroidNative) {
          await _methodChannel.invokeMethod('setVolume', {'volume': v});
        } else if (kIsWeb) {
          _webHandle?.setVolume(v * 100.0);
        } else {
          await _desktopController?.setVolume(v);
        }
      });

  Future<void> setPlaybackSpeed(double speed) => _serialize(() async {
        final s = speed.clamp(0.25, 4.0);
        if (isAndroidNative) {
          await _methodChannel.invokeMethod('setPlaybackSpeed', {'speed': s});
        } else if (kIsWeb) {
          _webHandle?.setPlaybackSpeed(s);
        } else {
          await _desktopController?.setPlaybackSpeed(s);
        }
      });

  Future<void> setAudioCompatibilityMode(String nativeMode) =>
      _serialize(() async {
        if (isAndroidNative) {
          await _methodChannel.invokeMethod('setAudioCompatibilityMode', {
            'mode': nativeMode,
          });
        }
      });

  Future<void> setVideoOutputMode(String nativeMode) =>
      _serialize(() async {
        if (isAndroidNative) {
          final res = await _methodChannel.invokeMapMethod<String, dynamic>(
            'setVideoOutputMode',
            {'mode': nativeMode},
          );
          final tid = (res?['textureId'] as num?)?.toInt();
          if (tid != null && tid >= 0) {
            textureId.value = tid;
          }
        }
      });

  Future<void> selectAudioTrack(int groupIndex, int trackIndex) =>
      _serialize(() async {
        if (!isAndroidNative) return;
        await _methodChannel.invokeMethod('selectAudioTrack', {
          'groupIndex': groupIndex,
          'trackIndex': trackIndex,
        });
      });

  /// User-initiated audio pick (OSD) - stops English auto-selection from
  /// overriding the choice later in the session.
  Future<void> selectAudioTrackByUser(int groupIndex, int trackIndex) {
    _userPickedAudio = true;
    return selectAudioTrack(groupIndex, trackIndex);
  }

  void _showToast(String message) {
    toastMessage.value = message;
    Timer(const Duration(milliseconds: 2800), () {
      if (toastMessage.value == message) toastMessage.value = null;
    });
  }

  /// Auto-selects English audio when several audio tracks exist, then prefers
  /// an embedded English subtitle (or provider-default CC on Live IPTV);
  /// otherwise schedules an OpenSubtitles lookup for VOD.
  void _applyEnglishPreferences() {
    if (_isLiveStream) {
      if (_userDisabledSubtitles || !FloxExtendedSettingsStore.autoSelectSubtitles) {
        return;
      }
      final subs = subtitleTracks.value;
      if (!_englishSubApplied && subs.isNotEmpty) {
        final pick = FloxSubtitleAutoSelect.pickEnglishSubtitle(subs) ??
            (subs.any((t) => t.selected) ? null : subs.first);
        if (pick != null) {
          _englishSubApplied = true;
          if (!pick.selected) {
            unawaited(_selectSubtitleInternal(pick.groupIndex, pick.trackIndex));
          }
        }
      }
      return;
    }

    final audio = audioTracks.value;
    if (isAndroidNative &&
        !_englishAudioApplied &&
        !_userPickedAudio &&
        audio.length > 1) {
      _englishAudioApplied = true;
      final pick = FloxSubtitleAutoSelect.pickEnglishAudio(audio);
      if (pick != null) {
        unawaited(selectAudioTrack(pick.groupIndex, pick.trackIndex));
      }
    }

    if (_userDisabledSubtitles || !FloxExtendedSettingsStore.autoSelectSubtitles) {
      return;
    }

    final subs = subtitleTracks.value;
    if (!_englishSubApplied) {
      final pick = FloxSubtitleAutoSelect.pickEnglishSubtitle(subs);
      if (pick != null) {
        _englishSubApplied = true;
        _openSubsTimer?.cancel();
        _openSubsTimer = null;
        if (!pick.selected) {
          unawaited(_selectSubtitleInternal(pick.groupIndex, pick.trackIndex));
        }
        return;
      }
    }

    // No embedded English track yet: wait briefly for late-arriving tracks,
    // then fall back to OpenSubtitles (once per open).
    if (!_openSubsAttempted && _openSubsTimer == null) {
      final token = _openToken;
      _openSubsTimer = Timer(const Duration(milliseconds: 2500), () {
        _openSubsTimer = null;
        if (token != _openToken) return;
        unawaited(_injectOpenSubtitlesIfNeeded(token));
      });
    }
  }

  void _cancelEmbeddedCueTimers() {
    _embeddedCueGen++;
    for (final t in _embeddedCueDelayTimers) {
      t.cancel();
    }
    _embeddedCueDelayTimers.clear();
  }

  /// Dynamically adjusts subtitle timing without restarting playback.
  /// Positive delay shows cues later; negative offset shows external cues earlier.
  void setSubtitleSyncOffset(Duration offset) {
    final clampedMs = offset.inMilliseconds.clamp(-10000, 10000);
    final clamped = Duration(milliseconds: clampedMs);
    _cancelEmbeddedCueTimers();
    subtitleSyncOffset.value = clamped;
    if (_loadedExternalCues.isNotEmpty) {
      _syncExternalCuesForCurrentPosition();
    } else if (clamped <= Duration.zero) {
      activeCues.value = _latestRawEmbeddedCues;
    }
  }

  void _syncExternalCuesForCurrentPosition() {
    if (_loadedExternalCues.isEmpty) return;
    final shifted = position.value - subtitleSyncOffset.value;
    final effectivePos = shifted < Duration.zero ? Duration.zero : shifted;
    final lines =
        FloxSubtitleCueParser.activeLinesAt(_loadedExternalCues, effectivePos);
    final prev = activeCues.value;
    if (lines.length != prev.length) {
      activeCues.value = lines;
      return;
    }
    for (int i = 0; i < lines.length; i++) {
      if (lines[i] != prev[i]) {
        activeCues.value = lines;
        return;
      }
    }
  }

  List<FloxExternalSubtitleOption> _parseInitialExternalSubtitles(
    List<String> rawList,
  ) {
    final out = <FloxExternalSubtitleOption>[];
    for (int i = 0; i < rawList.length; i++) {
      final raw = rawList[i].trim();
      if (raw.isEmpty) continue;
      final sepPipe = raw.indexOf('|');
      final sepColon = raw.indexOf(': http');
      final String label;
      final String url;
      if (sepPipe > 0) {
        label = raw.substring(0, sepPipe).trim();
        url = raw.substring(sepPipe + 1).trim();
      } else if (sepColon > 0) {
        label = FloxSubtitleAutoSelect.formatLanguageDisplay(
          raw.substring(0, sepColon).trim(),
        );
        url = raw.substring(sepColon + 2).trim();
      } else {
        label = 'External Subtitle';
        url = raw;
      }
      if (!url.startsWith('http')) continue;
      out.add(
        FloxExternalSubtitleOption(
          id: 'passed_$i',
          label: sanitizeFloxDisplayText(
            label.contains('•') ? label : '$label • OpenSubtitles',
          ),
          language: label,
          url: url,
          source: 'OpenSubtitles',
          isEnglish: FloxSubtitleAutoSelect.isEnglishLanguage(label, label),
        ),
      );
    }
    return out;
  }

  Future<List<FloxExternalSubtitleOption>> discoverExternalSubtitles({
    int? token,
    bool forceRefresh = false,
  }) async {
    final activeToken = token ?? _openToken;
    if (_isLiveStream) return const [];
    if (_subImdbId.isEmpty && _subTmdbId.isEmpty) {
      return externalSubtitles.value;
    }
    isLoadingExternalSubtitles.value = true;
    try {
      final fetched = await FloxSubtitleAutoSelect.fetchExternalSubtitles(
        imdbId: _subImdbId,
        tmdbId: _subTmdbId,
        isSeries: _subIsSeries,
        season: _subSeason,
        episode: _subEpisode,
      );
      if (activeToken != _openToken) return const [];
      final merged = <FloxExternalSubtitleOption>[];
      final seenUrls = <String>{};
      for (final opt in [...externalSubtitles.value, ...fetched]) {
        if (opt.url.isEmpty) {
          merged.add(opt);
          continue;
        }
        if (seenUrls.add(opt.url)) merged.add(opt);
      }
      externalSubtitles.value = merged;

      if (!forceRefresh &&
          !_userDisabledSubtitles &&
          !_englishSubApplied &&
          selectedExternalSubtitleId.value == null &&
          !FloxSubtitleAutoSelect.hasEnglishSubtitle(subtitleTracks.value) &&
          FloxExtendedSettingsStore.autoSelectSubtitles) {
        final topEn = merged.where((e) => e.isEnglish).firstOrNull;
        if (topEn != null) {
          await selectExternalSubtitleOption(topEn, showToast: true);
        }
      }
      return merged;
    } finally {
      if (activeToken == _openToken) {
        isLoadingExternalSubtitles.value = false;
      }
    }
  }

  Future<bool> selectExternalSubtitleOption(
    FloxExternalSubtitleOption option, {
    bool showToast = false,
  }) async {
    _userDisabledSubtitles = false;
    selectedExternalSubtitleId.value = option.id;
    _englishSubApplied = true;
    // Deselect any embedded subtitle track so only the chosen external track renders.
    if (isAndroidNative && subtitleTracks.value.any((t) => t.selected)) {
      await _selectSubtitleInternal(-1, 0);
    } else if (kIsWeb) {
      _webHandle?.selectSubtitleTrack(-1);
    }

    if (option.rawContent != null && option.rawContent!.trim().isNotEmpty) {
      final cues = FloxSubtitleCueParser.parseSrtOrVtt(option.rawContent!);
      _loadedExternalCues = cues;
      _syncExternalCuesForCurrentPosition();
      if (showToast) _showToast('${option.label} loaded');
      return cues.isNotEmpty;
    }

    final text = await FloxSubtitleAutoSelect.downloadSubtitleText(option.url);
    if (text != null && text.trim().isNotEmpty) {
      final cues = FloxSubtitleCueParser.parseSrtOrVtt(text);
      _loadedExternalCues = cues;
      _syncExternalCuesForCurrentPosition();
      if (isAndroidNative && option.url.startsWith('http')) {
        await setExternalSubtitle(
          url: option.url,
          mimeType: FloxSubtitleAutoSelect.mimeForUrl(option.url),
          label: option.label,
        );
      }
      if (showToast) _showToast('${option.label} loaded');
      return true;
    }
    if (isAndroidNative && option.url.startsWith('http')) {
      await setExternalSubtitle(
        url: option.url,
        mimeType: FloxSubtitleAutoSelect.mimeForUrl(option.url),
        label: option.label,
      );
      if (showToast) _showToast('${option.label} loaded');
      return true;
    }
    return false;
  }

  Future<void> applyAiGeneratedCues({
    required String id,
    required String label,
    required List<FloxSubtitleCue> cues,
  }) async {
    _userDisabledSubtitles = false;
    _englishSubApplied = true;
    _loadedExternalCues = cues;
    selectedExternalSubtitleId.value = id;
    if (isAndroidNative && subtitleTracks.value.any((t) => t.selected)) {
      await _selectSubtitleInternal(-1, 0);
    } else if (kIsWeb) {
      _webHandle?.selectSubtitleTrack(-1);
    }
    final vtt = FloxSubtitleCueParser.formatAsVtt(cues);
    final aiOption = FloxExternalSubtitleOption(
      id: id,
      label: label,
      language: 'en',
      url: '',
      source: 'Gemini AI',
      isEnglish: true,
      isAiGenerated: true,
      rawContent: vtt,
    );
    final existing = externalSubtitles.value
        .where((e) => e.id != id)
        .toList(growable: false);
    externalSubtitles.value = [aiOption, ...existing];
    _syncExternalCuesForCurrentPosition();
    _showToast('$label ready (${cues.length} cues)');
  }

  Future<void> _injectOpenSubtitlesIfNeeded(int token) async {
    if (_openSubsAttempted || _userDisabledSubtitles || _isLiveStream) return;
    if (FloxSubtitleAutoSelect.hasEnglishSubtitle(subtitleTracks.value)) return;
    if (_subImdbId.isEmpty && _subTmdbId.isEmpty) return;
    _openSubsAttempted = true;
    try {
      await discoverExternalSubtitles(token: token);
    } catch (e) {
      debugPrint('[FloxPlayerService] OpenSubtitles injection skipped: $e');
    }
  }

  Future<void> _selectSubtitleInternal(int groupIndex, int trackIndex) =>
      _serialize(() async {
        if (kIsWeb) {
          _webHandle?.selectSubtitleTrack(groupIndex < 0 ? -1 : trackIndex);
          return;
        }
        if (!isAndroidNative) return;
        try {
          await _methodChannel.invokeMethod('selectSubtitleTrack', {
            'groupIndex': groupIndex,
            'trackIndex': trackIndex,
          });
        } catch (e) {
          debugPrint('[FloxPlayerService] _selectSubtitleInternal failed: $e');
        }
      });

  String _normalizeLiveUrlForWeb(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return trimmed;
    final lower = trimmed.toLowerCase();
    if (lower.endsWith('.ts')) {
      return '${trimmed.substring(0, trimmed.length - 3)}.m3u8';
    }
    if (lower.contains('.ts?')) {
      return trimmed.replaceFirst(RegExp(r'\.ts\?', caseSensitive: false), '.m3u8?');
    }
    if (lower.contains('output=ts')) {
      return trimmed.replaceAll(RegExp(r'output=ts', caseSensitive: false), 'output=m3u8');
    }
    return trimmed;
  }

  List<String> _languageMatchTokens(String pref) {
    final p = pref.trim().toLowerCase();
    if (p.isEmpty || p == 'off' || p == 'none') return const [];
    return switch (p) {
      'english' => const ['en', 'eng', 'english'],
      'spanish' => const ['es', 'spa', 'spanish', 'español'],
      'french' => const ['fr', 'fra', 'fre', 'french', 'français'],
      'german' => const ['de', 'deu', 'ger', 'german', 'deutsch'],
      'hindi' => const ['hi', 'hin', 'hindi'],
      'tamil' => const ['ta', 'tam', 'tamil'],
      'telugu' => const ['te', 'tel', 'telugu'],
      'korean' => const ['ko', 'kor', 'korean'],
      'japanese' => const ['ja', 'jpn', 'japanese'],
      'portuguese' => const ['pt', 'por', 'portuguese'],
      'arabic' => const ['ar', 'ara', 'arabic'],
      _ => [p],
    };
  }

  void _autoEnableDefaultSubtitleIfNeeded(List<FloxSubtitleTrack> tracks) {
    if (_userDisabledSubtitles || _userPickedSubtitle || tracks.isEmpty) return;
    if (!FloxExtendedSettingsStore.autoSelectSubtitles) return;
    final pref = FloxExtendedSettingsStore.preferredSubLang.trim();
    final tokens = _languageMatchTokens(pref);
    if (tokens.isEmpty) return;
    if (tracks.any((t) => t.selected)) {
      _englishSubApplied = true;
      return;
    }

    for (final t in tracks) {
      final langL = t.language.trim().toLowerCase();
      final labelL = t.label.trim().toLowerCase();
      final matches = tokens.any(
        (tok) =>
            langL == tok ||
            langL.startsWith('$tok-') ||
            langL.startsWith('${tok}_') ||
            labelL.contains(tok),
      );
      if (matches) {
        _englishSubApplied = true;
        unawaited(_selectSubtitleInternal(t.groupIndex, t.trackIndex));
        return;
      }
    }
  }

  /// Active embedded subtitle track, or `null` when subtitles are off.
  FloxSubtitleTrack? get activeSubtitleTrack {
    for (final t in subtitleTracks.value) {
      if (t.selected) return t;
    }
    return null;
  }

  /// Toggles embedded subtitles Off <-> Auto/first available track without
  /// requiring any external API key.
  Future<void> toggleEmbeddedSubtitles() async {
    final tracks = subtitleTracks.value;
    if (tracks.isEmpty) return;
    if (activeSubtitleTrack != null) {
      await selectSubtitleTrack(-1, 0);
      _showToast('Subtitles Off');
      return;
    }
    final pick = FloxSubtitleAutoSelect.pickEnglishSubtitle(tracks) ?? tracks.first;
    await selectSubtitleTrack(pick.groupIndex, pick.trackIndex);
    _showToast('Subtitles: ${sanitizeFloxDisplayText(pick.displayLabel)}');
  }

  Future<void> selectSubtitleTrack(int groupIndex, int trackIndex) =>
      _serialize(() async {
        _userPickedSubtitle = true;
        _userDisabledSubtitles = groupIndex < 0;
        _loadedExternalCues = const [];
        _latestRawEmbeddedCues = const [];
        _cancelEmbeddedCueTimers();
        selectedExternalSubtitleId.value = null;
        activeCues.value = const [];
        if (kIsWeb) {
          _webHandle?.selectSubtitleTrack(groupIndex < 0 ? -1 : trackIndex);
          return;
        }
        if (!isAndroidNative) return;
        try {
          await _methodChannel.invokeMethod('selectSubtitleTrack', {
            'groupIndex': groupIndex,
            'trackIndex': trackIndex,
          });
        } catch (e) {
          debugPrint('[FloxPlayerService] selectSubtitleTrack failed: $e');
        }
      });

  Future<void> setExternalSubtitle({
    String? url,
    String? mimeType,
    String? label,
  }) =>
      _serialize(() async {
        if (!isAndroidNative) return;
        await _methodChannel.invokeMethod('setExternalSubtitle', {
          'subtitleUrl': url,
          'subtitleMimeType': mimeType,
          'subtitleLabel': label,
        });
      });

  Future<void> refreshTracks() => _serialize(() async {
        if (!isAndroidNative) return;
        final res =
            await _methodChannel.invokeMapMethod<String, dynamic>('getTracks');
        if (res != null) {
          _handleNativeEvent({'type': 'tracks', ...res});
        }
      });

  /// Builds the live hardware-accelerated video surface widget cleanly for both
  /// the inline Live TV preview pane and full-screen playback.
  Widget buildVideoSurface({
    FloxVideoAspectMode aspectMode = FloxVideoAspectMode.fit,
    Key? surfaceKey,
  }) {
    final fit = switch (aspectMode) {
      FloxVideoAspectMode.fit => BoxFit.contain,
      FloxVideoAspectMode.fill => BoxFit.fill,
      FloxVideoAspectMode.zoom => BoxFit.cover,
    };

    if (isAndroidNative) {
      return ValueListenableBuilder<int?>(
        key: surfaceKey,
        valueListenable: textureId,
        builder: (context, tid, _) {
          if (tid == null || tid < 0) {
            return const SizedBox.shrink();
          }
          return ValueListenableBuilder<Size>(
            valueListenable: videoSize,
            builder: (context, sz, __) {
              final hasDecodedSize = sz.width > 0 && sz.height > 0;
              final ar = hasDecodedSize ? (sz.width / sz.height) : (16.0 / 9.0);
              final safeAr = (ar.isFinite && ar > 0.1 && ar < 10.0) ? ar : (16.0 / 9.0);
              return ColoredBox(
                color: Color(0xFF000000),
                child: ClipRect(
                  child: SizedBox.expand(
                    child: FittedBox(
                      fit: fit,
                      alignment: Alignment.center,
                      child: SizedBox(
                        width: 1000.0 * safeAr,
                        height: 1000.0,
                        child: Texture(
                          textureId: tid,
                          filterQuality: FilterQuality.medium,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      );
    }

    if (kIsWeb) {
      return ValueListenableBuilder<int>(
        key: surfaceKey,
        valueListenable: webHandleRevision,
        builder: (context, _, __) {
          final handle = _webHandle;
          if (handle == null) return const SizedBox.shrink();
          return ColoredBox(
            color: Color(0xFF000000),
            child: ClipRect(
              child: SizedBox.expand(
                child: flox_io.buildWebHlsVideoWidget(handle, fit: fit),
              ),
            ),
          );
        },
      );
    }

    return ValueListenableBuilder<VideoPlayerController?>(
      key: surfaceKey,
      valueListenable: desktopControllerNotifier,
      builder: (context, ctrl, _) {
        if (ctrl == null || !ctrl.value.isInitialized) {
          return const SizedBox.shrink();
        }
        final ar = ctrl.value.aspectRatio > 0 ? ctrl.value.aspectRatio : (16 / 9);
        return ColoredBox(
          color: Color(0xFF000000),
          child: ClipRect(
            child: SizedBox.expand(
              child: FittedBox(
                fit: fit,
                alignment: Alignment.center,
                child: SizedBox(
                  width: 1000 * ar,
                  height: 1000,
                  child: VideoPlayer(ctrl),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _disposeWebLocked() async {
    final old = _webHandle;
    _webHandle = null;
    _webHandleMirror.value = null;
    webHandleRevision.value++;
    old?.dispose();
  }

  Future<void> _disposeDesktopLocked() async {
    final old = _desktopController;
    final listener = _desktopListener;
    _desktopController = null;
    _desktopListener = null;
    desktopControllerNotifier.value = null;
    if (old != null) {
      if (listener != null) old.removeListener(listener);
      try {
        await old.setVolume(0.0);
        await old.pause();
      } catch (_) {}
      try {
        await old.dispose();
      } catch (_) {}
    }
  }

  Future<void> dispose() => _serialize(() async {
        _openToken++;
        await _eventSub?.cancel();
        _eventSub = null;
        if (isAndroidNative) {
          try {
            await _methodChannel.invokeMethod('dispose');
          } catch (e) {
            debugPrint('[FloxPlayerService] native dispose ignored: $e');
          }
          textureId.value = null;
          _bridgeInitialized = false;
        } else if (kIsWeb) {
          await _disposeWebLocked();
        } else {
          await _disposeDesktopLocked();
        }
      });
}
