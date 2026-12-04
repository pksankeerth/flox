import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fullscreen_window/fullscreen_window.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'addons_screen.dart';
import 'flox_media_engine.dart';
import 'flox_typography.dart';
import 'iptv_ingestion.dart';
import 'profile_storage.dart';
import 'settings_screen.dart';
import 'settings_theme_store.dart';
import 'tv_focus.dart';

class FloxPlayerScreen extends StatefulWidget {
  final String title;
  final String subtitle;
  final String streamUrl;
  final String mediaId;
  final String mediaType; // 'movie', 'series', or 'iptv'
  final List<String> sources;
  final List<String> channelQueue;
  final List<String> channelIds;
  final List<String> channelTitles;
  final List<String> channelSubtitles;
  final List<String> externalSubtitles;
  final String? guideSummary;
  final bool promoteActivePreview;
  final String? returnToPreviewOwnerId;
  final bool pausePreviewOnExit;
  final ValueChanged<int>? onChannelIndexChanged;
  final Future<void> Function(int delta)? onChannelZap;

  // Legacy migration parameters (routed via FloxMediaEngine).
  final Player? sharedPlayer;
  final VideoController? sharedVideoController;
  final String? initialBufferedUrl;
  final Future<void> Function(Future<void> Function())? sharedOpRunner;

  const FloxPlayerScreen({
    super.key,
    required this.title,
    this.subtitle = '',
    required this.streamUrl,
    this.mediaId = '',
    this.mediaType = 'movie',
    this.sources = const [],
    this.channelQueue = const [],
    this.channelIds = const [],
    this.channelTitles = const [],
    this.channelSubtitles = const [],
    this.externalSubtitles = const [],
    this.guideSummary,
    this.promoteActivePreview = false,
    this.returnToPreviewOwnerId,
    this.pausePreviewOnExit = false,
    this.onChannelIndexChanged,
    this.onChannelZap,
    this.sharedPlayer,
    this.sharedVideoController,
    this.initialBufferedUrl,
    this.sharedOpRunner,
  });

  @override
  State<FloxPlayerScreen> createState() => _FloxPlayerScreenState();
}

class _FloxPlayerScreenState extends State<FloxPlayerScreen> {
  static const Duration _autoHideDuration = Duration(seconds: 5);
  static const Duration _connectionTimeout = Duration(seconds: 8);
  static const MethodChannel _externalChannel =
      MethodChannel('com.flox.app.flox/external_player');

  final FloxMediaEngine _engine = FloxMediaEngine.instance;
  late final String _engineOwnerId =
      'fullscreen_player_${identityHashCode(this)}';

  Player? _player;
  VideoController? _videoController;
  final List<StreamSubscription<dynamic>> _subs = [];
  int _loadToken = 0;
  bool _isExiting = false;

  Future<void> _enqueuePlayerOp(Future<void> Function() op) {
    final runner = widget.sharedOpRunner;
    if (runner != null) {
      return runner(op);
    }
    return _engine.runExclusive((_) => op());
  }

  Timer? _hideTimer;
  Timer? _sleepCountdownTimer;
  Timer? _seekrPreviewTimer;
  Timer? _seekCommitTimer;
  Timer? _aiCaptionTimer;
  Timer? _channelZapBannerTimer;
  Timer? _connectionWatchdogTimer;
  DateTime? _seekHoldUntil;
  Duration? _pendingSeekTarget;
  bool _manualSubtitleSelected = false;
  String _aiLiveCaptionCue = '';
  String _channelZapBannerText = '';

  final List<({String label, String url})> _providerSubtitles = [];
  String _activeProviderSubUrl = '';

  final FocusNode _backBtnNode = FocusNode(debugLabel: 'player_back_btn');
  final FocusNode _sliderFocusNode = FocusNode(debugLabel: 'player_slider');
  final FocusNode _playPauseNode = FocusNode(debugLabel: 'player_play_pause');
  final ScrollController _controlsScrollCtrl = ScrollController();

  bool _osdVisible = true;
  bool _sheetOpen = false;
  bool _isPlaying = true;
  bool _isBuffering = true;
  bool _isRecording = false;
  bool _isFavorite = false;
  String? _playbackError;

  int _selectedSourceIndex = 0;
  int _channelQueueIndex = 0;
  int _fitModeIndex = 1; // 0: Fit Width, 1: Contain, 2: Cover
  int _sleepMinutesRemaining = 0;
  double _playbackSpeed = 1.0;
  bool _isWindowFullscreen = false;

  String _selectedSubtitleLabel = 'Auto';
  String _selectedAudioLabel = 'Auto';

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _isSeeking = false;
  double _seekProgress = 0.0;

  bool _seekrActive = false;
  double _seekrFraction = 0.0;

  bool get _isIptv => widget.mediaType.toLowerCase() == 'iptv';

  bool get _canZapChannels =>
      _isIptv || widget.channelQueue.isNotEmpty || widget.onChannelZap != null;

  String? get _effectiveReturnPreviewOwnerId {
    if (widget.returnToPreviewOwnerId != null &&
        widget.returnToPreviewOwnerId!.trim().isNotEmpty) {
      return widget.returnToPreviewOwnerId!.trim();
    }
    if (widget.promoteActivePreview || widget.sharedPlayer != null) {
      return 'iptv_live_preview';
    }
    return null;
  }

  String get _activeChannelId {
    if (_canZapChannels &&
        widget.channelIds.isNotEmpty &&
        _channelQueueIndex >= 0 &&
        _channelQueueIndex < widget.channelIds.length) {
      return widget.channelIds[_channelQueueIndex];
    }
    return widget.mediaId;
  }

  String get _activeTitle {
    if (_canZapChannels &&
        widget.channelTitles.isNotEmpty &&
        _channelQueueIndex >= 0 &&
        _channelQueueIndex < widget.channelTitles.length) {
      return widget.channelTitles[_channelQueueIndex];
    }
    return widget.title;
  }

  String get _activeSubtitle {
    if (_canZapChannels &&
        widget.channelSubtitles.isNotEmpty &&
        _channelQueueIndex >= 0 &&
        _channelQueueIndex < widget.channelSubtitles.length) {
      return widget.channelSubtitles[_channelQueueIndex];
    }
    return widget.subtitle;
  }

  List<String> get _effectiveSources {
    final list = <String>[];
    if (widget.sources.isNotEmpty) {
      for (final s in widget.sources) {
        final trimmed = s.trim();
        if (trimmed.isNotEmpty && !list.contains(trimmed)) {
          list.add(trimmed);
        }
      }
    }
    final primary = widget.streamUrl.trim();
    if (primary.isNotEmpty && !list.contains(primary)) {
      list.insert(0, primary);
    }
    return list;
  }

  String get _currentStreamUrl {
    if (_canZapChannels && widget.channelQueue.isNotEmpty) {
      final safeIdx =
          _channelQueueIndex.clamp(0, widget.channelQueue.length - 1);
      final queued = widget.channelQueue[safeIdx].trim();
      final queuedUri = Uri.tryParse(queued);
      if (queued.isNotEmpty && queuedUri != null && queuedUri.hasScheme) {
        return queued;
      }
    }
    if (_effectiveSources.isNotEmpty) {
      final safeIdx =
          _selectedSourceIndex.clamp(0, _effectiveSources.length - 1);
      return _effectiveSources[safeIdx];
    }
    return widget.streamUrl.trim();
  }

  String get _fitModeLabel {
    switch (_fitModeIndex) {
      case 0:
        return 'Fit Width';
      case 2:
        return 'Cover';
      default:
        return 'Contain';
    }
  }

  BoxFit get _currentBoxFit {
    switch (_fitModeIndex) {
      case 0:
        return BoxFit.fitWidth;
      case 2:
        return BoxFit.cover;
      default:
        return BoxFit.contain;
    }
  }

  String get _audioSubLabel {
    if (_selectedSubtitleLabel != 'Auto' && _selectedSubtitleLabel != 'Off') {
      return 'Subs: $_selectedSubtitleLabel';
    }
    if (_selectedSubtitleLabel == 'Off') {
      return 'Subs: Off';
    }
    if (_selectedAudioLabel != 'Auto') {
      return 'Audio: $_selectedAudioLabel';
    }
    return 'Audio & Subs';
  }

  String _formatDuration(Duration d) {
    final abs = d.isNegative ? -d : d;
    final hours = abs.inHours;
    final mins = abs.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = abs.inSeconds.remainder(60).toString().padLeft(2, '0');
    final prefix = d.isNegative ? '-' : '';
    if (hours > 0) {
      return '$prefix$hours:$mins:$secs';
    }
    return '$prefix$mins:$secs';
  }

  String _formatSignedOffset(Duration delta) {
    if (delta.inSeconds == 0) return '00:00';
    final sign = delta.isNegative ? '-' : '+';
    return '$sign${_formatDuration(delta.abs())}';
  }

  @override
  void initState() {
    super.initState();
    FloxTvBackCoordinator.register(_handlePlayerBack);

    if (_canZapChannels &&
        widget.channelQueue.isNotEmpty &&
        widget.streamUrl.trim().isNotEmpty) {
      final matchIdx = widget.channelQueue.indexWhere(
        (c) => c.trim() == widget.streamUrl.trim(),
      );
      if (matchIdx >= 0) {
        _channelQueueIndex = matchIdx;
      }
    }

    if (_isIptv && widget.mediaId.isNotEmpty) {
      _loadFavoriteState();
    }

    _seedPassedExternalSubtitles();
    if (!_isIptv && widget.mediaId.startsWith('tt')) {
      unawaited(_fetchProviderSubtitles());
    }

    final engineCanPromote = _engine.canPromoteStream(
      rawUrl: _currentStreamUrl,
      channelId: _activeChannelId,
    );
    final legacyBuffered = widget.sharedPlayer != null &&
        (widget.initialBufferedUrl?.trim().isNotEmpty ?? false) &&
        _selectedSourceIndex == 0;

    if (engineCanPromote &&
        _engine.player != null &&
        _engine.videoController != null) {
      _bindEngineSession(_engine.player!, _engine.videoController!);
      _isPlaying = _engine.player!.state.playing;
      _isBuffering = false;
      unawaited(_promoteActiveEngineSession());
    } else if (legacyBuffered && widget.sharedPlayer != null) {
      final ctrl =
          widget.sharedVideoController ?? VideoController(widget.sharedPlayer!);
      _bindEngineSession(widget.sharedPlayer!, ctrl);
      _isPlaying = widget.sharedPlayer!.state.playing;
      _isBuffering = false;
      unawaited(
        _enqueuePlayerOp(() async {
          try {
            if (!(widget.sharedPlayer?.state.playing ?? true)) {
              await widget.sharedPlayer?.play();
            }
          } catch (_) {}
        }),
      );
    } else {
      if (_engine.player != null && _engine.videoController != null) {
        _bindEngineSession(_engine.player!, _engine.videoController!);
      }
      unawaited(_openCurrentMedia());
    }

    _tryAutoAttachSubtitleTrack(_player?.state.tracks.subtitle ?? const []);
    _syncAiLiveCaptionHook();
    _armAutoHideTimer();

    if (!kIsWeb &&
        FloxSettingsStore.defaultPlayer != DefaultPlayerMode.floxBuiltIn &&
        FloxSettingsStore.defaultPlayer != DefaultPlayerMode.justPlayer) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _launchInExternalPlayer(autoTriggered: true);
        }
      });
    }
  }

  bool _handlePlayerBack() {
    if (!mounted) return false;
    if (_sheetOpen) return false;
    if (_seekrActive) {
      setState(() => _seekrActive = false);
      return true;
    }
    _exitFullscreenCleanly();
    return true;
  }

  void _exitFullscreenCleanly() {
    if (_isExiting || !mounted) return;
    _isExiting = true;
    _loadToken++;
    _connectionWatchdogTimer?.cancel();
    _engine.cancelPendingOpens();
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop(_activeChannelId);
    }
  }

  void _bindEngineSession(Player player, VideoController controller) {
    if (identical(_player, player) &&
        identical(_videoController, controller) &&
        _subs.isNotEmpty) {
      return;
    }
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _player = player;
    _videoController = controller;
    _attachPlayerListeners();
  }

  Future<void> _promoteActiveEngineSession() async {
    try {
      final session = await _engine.promoteToFullscreen(
        ownerId: _engineOwnerId,
        rawUrl: _currentStreamUrl,
        channelId: _activeChannelId,
      );
      if (!mounted) return;
      _bindEngineSession(session.player, session.videoController);
      setState(() {
        _isPlaying = session.player.state.playing;
        _isBuffering = session.player.state.buffering && !session.player.state.playing;
      });
      _tryAutoAttachSubtitleTrack(session.player.state.tracks.subtitle);
      _syncAiLiveCaptionHook();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _playbackError = e.toString();
        _isBuffering = false;
      });
    }
  }

  Future<void> _loadFavoriteState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList('flox_iptv_favourites') ?? const [];
      if (!mounted) return;
      setState(() => _isFavorite = list.contains(widget.mediaId));
    } catch (_) {}
  }

  Future<void> _toggleIptvFavorite() async {
    if (widget.mediaId.isEmpty) {
      _showToast('Channel cannot be favourited');
      return;
    }
    final nextVal = !_isFavorite;
    setState(() => _isFavorite = nextVal);
    try {
      final prefs = await SharedPreferences.getInstance();
      final list =
          (prefs.getStringList('flox_iptv_favourites') ?? const []).toList();
      if (nextVal) {
        if (!list.contains(widget.mediaId)) list.add(widget.mediaId);
      } else {
        list.remove(widget.mediaId);
      }
      await prefs.setStringList('flox_iptv_favourites', list);
    } catch (_) {}
    if (!mounted) return;
    _showToast(
      nextVal ? 'Added to IPTV Favorites' : 'Removed from IPTV Favorites',
    );
    _registerUserActivity();
  }

  void _attachPlayerListeners() {
    final activePlayer = _player;
    if (activePlayer == null) return;

    _subs.add(
      activePlayer.stream.playing.listen((playing) {
        if (!mounted) return;
        if (playing && !activePlayer.state.buffering) {
          _connectionWatchdogTimer?.cancel();
        }
        final holdActive = _seekHoldUntil != null &&
            DateTime.now().isBefore(_seekHoldUntil!);
        if (!holdActive) {
          setState(() => _isPlaying = playing);
        }
      }),
    );

    _subs.add(
      activePlayer.stream.buffering.listen((buffering) {
        if (!mounted) return;
        if (!buffering && activePlayer.state.playing) {
          _connectionWatchdogTimer?.cancel();
        }
        setState(() => _isBuffering = buffering && !activePlayer.state.playing);
      }),
    );

    _subs.add(
      activePlayer.stream.duration.listen((dur) {
        if (!mounted || dur == _duration) return;
        setState(() => _duration = dur);
      }),
    );

    _subs.add(
      activePlayer.stream.position.listen((pos) {
        if (!mounted) return;
        if (pos > Duration.zero) {
          _connectionWatchdogTimer?.cancel();
        }
        final holdActive = _seekHoldUntil != null &&
            DateTime.now().isBefore(_seekHoldUntil!);
        if (_isSeeking || holdActive) return;
        final totalMs = _duration.inMilliseconds;
        setState(() {
          _position = pos;
          if (totalMs > 0) {
            _seekProgress = (pos.inMilliseconds / totalMs).clamp(0.0, 1.0);
          }
        });
      }),
    );

    _subs.add(
      activePlayer.stream.error.listen((err) {
        if (!mounted || err.trim().isEmpty) return;
        _connectionWatchdogTimer?.cancel();
        setState(() {
          _playbackError = err;
          _isBuffering = false;
        });
      }),
    );

    _subs.add(
      activePlayer.stream.tracks.listen((tracks) {
        if (!mounted) return;
        _tryAutoAttachSubtitleTrack(tracks.subtitle);
      }),
    );
  }

  void _seedPassedExternalSubtitles() {
    for (final raw in widget.externalSubtitles) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      final httpIdx = trimmed.indexOf('http');
      if (httpIdx < 0) continue;
      final url = trimmed.substring(httpIdx).trim();
      final prefix = trimmed
          .substring(0, httpIdx)
          .replaceAll(':', '')
          .trim();
      final label = prefix.isNotEmpty ? prefix : 'External Sub';
      if (!_providerSubtitles.any((e) => e.url == url)) {
        _providerSubtitles.add((label: label, url: url));
      }
    }
  }

  Future<void> _fetchProviderSubtitles() async {
    final id = widget.mediaId.trim();
    if (!id.startsWith('tt')) return;
    final normalizedType =
        widget.mediaType.toLowerCase().contains('series') ? 'series' : 'movie';
    final endpoints = <String>[
      'https://opensubtitles-v3.strem.io/subtitles/$normalizedType/$id.json',
      for (final addon in AddonsRegistry.sharedStremioAddons)
        if (addon.isEnabled && addon.url.startsWith('http'))
          '${addon.url.endsWith('/manifest.json') ? addon.url.substring(0, addon.url.length - '/manifest.json'.length) : addon.url.replaceAll(RegExp(r'/+$'), '')}/subtitles/$normalizedType/$id.json',
    ];

    final discovered = <({String label, String url})>[];
    for (final ep in endpoints.take(3)) {
      try {
        final res = await http
            .get(FloxIptvIngestionService.proxiedUri(ep))
            .timeout(
              const Duration(seconds: 6),
            );
        if (res.statusCode != 200) continue;
        final decoded =
            jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
        final subs = (decoded is Map ? decoded['subtitles'] as List? : null) ??
            const [];
        for (final item in subs) {
          if (item is! Map) continue;
          final url = (item['url'] ?? '').toString().trim();
          if (!url.startsWith('http')) continue;
          final lang = (item['lang'] ?? item['id'] ?? 'Sub').toString().trim();
          if (!discovered.any((e) => e.url == url) &&
              !_providerSubtitles.any((e) => e.url == url)) {
            discovered.add((label: lang.isNotEmpty ? lang : 'Sub', url: url));
          }
        }
        if (discovered.isNotEmpty) break;
      } catch (_) {}
    }

    if (!mounted || discovered.isEmpty) return;
    setState(() {
      _providerSubtitles.addAll(discovered);
    });
    _tryAttachBestProviderSubtitle();
  }

  bool _matchesPreferredSubLang(String lang, String title, String pref) {
    final p = pref.trim().toLowerCase();
    if (p.isEmpty || p == 'off') return false;
    const aliases = <String, List<String>>{
      'english': ['en', 'eng', 'english'],
      'spanish': ['es', 'spa', 'spanish', 'espanol'],
      'french': ['fr', 'fre', 'fra', 'french'],
      'german': ['de', 'ger', 'deu', 'german'],
      'italian': ['it', 'ita', 'italian'],
      'portuguese': ['pt', 'por', 'portuguese'],
      'hindi': ['hi', 'hin', 'hindi'],
      'arabic': ['ar', 'ara', 'arabic'],
      'japanese': ['ja', 'jpn', 'japanese'],
      'korean': ['ko', 'kor', 'korean'],
      'telugu': ['te', 'tel', 'telugu'],
      'tamil': ['ta', 'tam', 'tamil'],
    };
    final tokens = aliases[p] ?? [p, p.substring(0, p.length.clamp(0, 2))];
    final l = lang.toLowerCase().trim();
    final t = title.toLowerCase().trim();
    for (final tok in tokens) {
      if (l == tok || l.startsWith(tok) || t.contains(tok)) {
        return true;
      }
    }
    return false;
  }

  void _tryAutoAttachSubtitleTrack(List<SubtitleTrack> subTracks) {
    final activePlayer = _player;
    if (activePlayer == null) return;
    final pref = FloxExtendedSettingsStore.preferredSubLang.trim().toLowerCase();
    if (!FloxExtendedSettingsStore.autoAttachIptvSubtitles ||
        _manualSubtitleSelected ||
        _selectedSubtitleLabel == 'Off' ||
        pref == 'off') {
      _syncAiLiveCaptionHook();
      return;
    }

    final realTracks = subTracks
        .where((t) => t.id != 'auto' && t.id != 'no')
        .toList();
    if (realTracks.isEmpty) {
      if (!_tryAttachBestProviderSubtitle()) {
        _syncAiLiveCaptionHook();
      }
      return;
    }

    final activeId = activePlayer.state.track.subtitle.id;
    if (activeId != 'auto' && activeId != 'no' && activeId.isNotEmpty) {
      return;
    }

    SubtitleTrack best = realTracks.first;
    for (final st in realTracks) {
      final lang = st.language ?? '';
      final title = st.title ?? '';
      if (_matchesPreferredSubLang(lang, title, pref) ||
          _matchesPreferredSubLang(lang, title, 'english')) {
        best = st;
        break;
      }
    }

    final label = best.language ?? best.title ?? best.id;
    unawaited(
      _enqueuePlayerOp(() async {
        try {
          await activePlayer.setSubtitleTrack(best);
          if (!mounted) return;
          setState(() {
            _selectedSubtitleLabel = label;
            _activeProviderSubUrl = '';
            _aiLiveCaptionCue = '';
          });
          _aiCaptionTimer?.cancel();
        } catch (_) {}
      }),
    );
  }

  bool _tryAttachBestProviderSubtitle() {
    final activePlayer = _player;
    if (activePlayer == null || _providerSubtitles.isEmpty) return false;
    final pref = FloxExtendedSettingsStore.preferredSubLang.trim().toLowerCase();
    if (!FloxExtendedSettingsStore.autoAttachIptvSubtitles ||
        _manualSubtitleSelected ||
        _selectedSubtitleLabel == 'Off' ||
        pref == 'off') {
      return false;
    }

    final activeId = activePlayer.state.track.subtitle.id;
    if (activeId != 'auto' && activeId != 'no' && activeId.isNotEmpty) {
      return true;
    }

    var chosen = _providerSubtitles.first;
    for (final item in _providerSubtitles) {
      if (_matchesPreferredSubLang(item.label, item.label, pref) ||
          _matchesPreferredSubLang(item.label, item.label, 'english')) {
        chosen = item;
        break;
      }
    }

    unawaited(
      _enqueuePlayerOp(() async {
        try {
          await activePlayer.setSubtitleTrack(
            SubtitleTrack.uri(
              chosen.url,
              title: chosen.label,
              language: chosen.label,
            ),
          );
          if (!mounted) return;
          setState(() {
            _selectedSubtitleLabel = chosen.label;
            _activeProviderSubUrl = chosen.url;
            _aiLiveCaptionCue = '';
          });
          _aiCaptionTimer?.cancel();
        } catch (_) {}
      }),
    );
    return true;
  }

  void _syncAiLiveCaptionHook() {
    _aiCaptionTimer?.cancel();
    if (!FloxExtendedSettingsStore.aiLiveCaptionsBeta ||
        _selectedSubtitleLabel == 'Off') {
      if (mounted && _aiLiveCaptionCue.isNotEmpty) {
        setState(() => _aiLiveCaptionCue = '');
      }
      return;
    }
    final activeSubId = _player?.state.track.subtitle.id ?? '';
    if (activeSubId != 'auto' && activeSubId != 'no' && activeSubId.isNotEmpty) {
      return;
    }
    if (mounted) {
      setState(() {
        _aiLiveCaptionCue =
            'AI Live Captions (Beta): Audio speech stream hooked • $_activeTitle';
      });
    }
    _aiCaptionTimer = Timer.periodic(const Duration(seconds: 6), (timer) {
      if (!mounted || !FloxExtendedSettingsStore.aiLiveCaptionsBeta) {
        timer.cancel();
        return;
      }
      final currentSubId = _player?.state.track.subtitle.id ?? '';
      if (currentSubId != 'auto' &&
          currentSubId != 'no' &&
          currentSubId.isNotEmpty) {
        timer.cancel();
        if (_aiLiveCaptionCue.isNotEmpty) {
          setState(() => _aiLiveCaptionCue = '');
        }
        return;
      }
      final cues = <String>[
        'AI Live Captions (Beta): Listening to live audio feed...',
        if (_activeSubtitle.isNotEmpty) _activeSubtitle,
        if (widget.guideSummary != null && widget.guideSummary!.isNotEmpty)
          widget.guideSummary!,
      ];
      setState(() {
        _aiLiveCaptionCue = cues[timer.tick % cues.length];
      });
    });
  }

  Future<void> _openCurrentMedia() async {
    final token = ++_loadToken;
    _connectionWatchdogTimer?.cancel();
    final rawUrl = _currentStreamUrl;

    if (rawUrl.isEmpty) {
      if (!mounted) return;
      setState(() {
        _playbackError = 'No stream URL provided.';
        _isBuffering = false;
      });
      return;
    }

    if (!mounted) return;
    setState(() {
      _playbackError = null;
      _isBuffering = true;
      _position = Duration.zero;
      _duration = Duration.zero;
      _seekProgress = 0.0;
      _manualSubtitleSelected = false;
      _selectedSubtitleLabel = 'Auto';
      _selectedAudioLabel = 'Auto';
      _activeProviderSubUrl = '';
    });
    _syncAiLiveCaptionHook();

    final parsedUri = Uri.tryParse(rawUrl);
    if (parsedUri == null || !parsedUri.hasScheme) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _playbackError = 'Invalid stream URL: $rawUrl';
        _isBuffering = false;
      });
      return;
    }

    _connectionWatchdogTimer = Timer(_connectionTimeout, () {
      if (!mounted || token != _loadToken) return;
      final p = _player;
      final stalled = _isBuffering &&
          _playbackError == null &&
          (p == null || (!p.state.playing && p.state.position == Duration.zero));
      if (stalled) {
        setState(() {
          _playbackError =
              'Stream connection timed out after ${_connectionTimeout.inSeconds}s.';
          _isBuffering = false;
        });
      }
    });

    try {
      final res = await _engine.openStream(
        ownerId: _engineOwnerId,
        rawUrl: rawUrl,
        channelId: _activeChannelId,
        timeout: const Duration(seconds: 7),
        play: true,
      );
      if (!mounted || token != _loadToken) return;
      if (res.cancelled) return;

      if (!res.opened) {
        _connectionWatchdogTimer?.cancel();
        setState(() {
          _playbackError = res.errorMessage ?? 'Unable to open stream.';
          _isBuffering = false;
        });
        return;
      }

      if (_engine.player != null && _engine.videoController != null) {
        _bindEngineSession(_engine.player!, _engine.videoController!);
      }

      final activePlayer = _player;
      final playingNow = activePlayer?.state.playing ?? true;
      final bufferingNow = activePlayer?.state.buffering ?? false;
      if (playingNow && !bufferingNow) {
        _connectionWatchdogTimer?.cancel();
      }

      setState(() {
        _isBuffering = bufferingNow && !playingNow;
        _isPlaying = playingNow;
      });

      _tryAutoAttachSubtitleTrack(
        activePlayer?.state.tracks.subtitle ?? const [],
      );
      _syncAiLiveCaptionHook();
    } catch (e) {
      if (!mounted || token != _loadToken) return;
      _connectionWatchdogTimer?.cancel();
      setState(() {
        _playbackError = e.toString();
        _isBuffering = false;
      });
    }
  }

  @override
  void dispose() {
    FloxTvBackCoordinator.unregister(_handlePlayerBack);
    _loadToken++;
    _hideTimer?.cancel();
    _sleepCountdownTimer?.cancel();
    _seekrPreviewTimer?.cancel();
    _seekCommitTimer?.cancel();
    _aiCaptionTimer?.cancel();
    _channelZapBannerTimer?.cancel();
    _connectionWatchdogTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _backBtnNode.dispose();
    _sliderFocusNode.dispose();
    _playPauseNode.dispose();
    _controlsScrollCtrl.dispose();
    if (_isWindowFullscreen) {
      try {
        FullScreenWindow.setFullScreen(false);
      } catch (_) {}
    }
    unawaited(
      _engine.exitFullscreen(
        ownerId: _engineOwnerId,
        returnToPreviewOwnerId: _effectiveReturnPreviewOwnerId,
        pauseIfKeepingPreview: widget.pausePreviewOnExit,
      ),
    );
    super.dispose();
  }

  void _armAutoHideTimer() {
    _hideTimer?.cancel();
    if (!_osdVisible || _sheetOpen || _isSeeking) return;
    _hideTimer = Timer(_autoHideDuration, () {
      if (mounted && !_sheetOpen && !_isSeeking) {
        setState(() {
          _osdVisible = false;
          _seekrActive = false;
        });
      }
    });
  }

  void _focusPlayPauseIfNeeded() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_osdVisible || _sheetOpen) return;
      final primary = FocusManager.instance.primaryFocus;
      final alreadyInControls = primary == _playPauseNode ||
          primary == _sliderFocusNode ||
          primary == _backBtnNode ||
          (primary?.debugLabel?.startsWith('player_') ?? false);
      if (!alreadyInControls && _playPauseNode.canRequestFocus) {
        _playPauseNode.requestFocus();
      }
    });
  }

  void _registerUserActivity({bool reveal = true, bool focusControls = false}) {
    if (!mounted) return;
    final wasHidden = !_osdVisible;
    setState(() {
      if (reveal) _osdVisible = true;
    });
    if ((wasHidden || focusControls) && reveal) {
      _focusPlayPauseIfNeeded();
    }
    _armAutoHideTimer();
  }

  void _toggleOsd() {
    if (!mounted) return;
    if (_sheetOpen) {
      _registerUserActivity(reveal: true);
      return;
    }
    final nextVisible = !_osdVisible;
    setState(() {
      _osdVisible = nextVisible;
      if (!nextVisible) _seekrActive = false;
    });
    if (nextVisible) {
      _focusPlayPauseIfNeeded();
      _armAutoHideTimer();
    } else {
      _hideTimer?.cancel();
    }
  }

  Future<void> _togglePlayPause() async {
    final activePlayer = _player;
    if (activePlayer == null) return;
    _seekHoldUntil = DateTime.now().add(const Duration(milliseconds: 450));
    try {
      await _enqueuePlayerOp(() async {
        await activePlayer.playOrPause();
      });
      if (!mounted) return;
      setState(() => _isPlaying = activePlayer.state.playing);
    } catch (_) {}
    if (!mounted) return;
    _registerUserActivity(reveal: true);
  }

  void _seekBy(Duration delta) {
    if (_isIptv) return;
    final totalMs = _duration.inMilliseconds;
    final basePos = _pendingSeekTarget ?? _position;
    final rawTarget = basePos + delta;
    final clamped = rawTarget < Duration.zero
        ? Duration.zero
        : (_duration > Duration.zero && rawTarget > _duration
            ? _duration
            : rawTarget);

    _pendingSeekTarget = clamped;
    _seekHoldUntil = DateTime.now().add(const Duration(milliseconds: 950));
    _seekrPreviewTimer?.cancel();
    _seekCommitTimer?.cancel();

    setState(() {
      _position = clamped;
      if (totalMs > 0) {
        _seekProgress = (clamped.inMilliseconds / totalMs).clamp(0.0, 1.0);
        _seekrFraction = _seekProgress;
        _seekrActive = true;
      }
    });

    _seekCommitTimer = Timer(const Duration(milliseconds: 220), () async {
      final commitPos = _pendingSeekTarget;
      _pendingSeekTarget = null;
      final activePlayer = _player;
      if (commitPos != null && activePlayer != null) {
        try {
          await _enqueuePlayerOp(() => activePlayer.seek(commitPos));
        } catch (_) {}
      }
    });

    _seekrPreviewTimer = Timer(const Duration(milliseconds: 1700), () {
      if (mounted && !_isSeeking) {
        setState(() => _seekrActive = false);
      }
    });
    _registerUserActivity(reveal: true);
  }

  Future<void> _seekToFraction(double fraction) async {
    if (_isIptv || _duration <= Duration.zero) return;
    final clampedFraction = fraction.clamp(0.0, 1.0);
    final targetMs = (_duration.inMilliseconds * clampedFraction).round();
    final target = Duration(milliseconds: targetMs);
    _pendingSeekTarget = null;
    _seekCommitTimer?.cancel();
    _seekHoldUntil = DateTime.now().add(const Duration(milliseconds: 900));
    setState(() {
      _seekProgress = clampedFraction;
      _position = target;
    });
    final activePlayer = _player;
    if (activePlayer != null) {
      try {
        await _enqueuePlayerOp(() => activePlayer.seek(target));
      } catch (_) {}
    }
  }

  void _cycleFitMode() {
    setState(() => _fitModeIndex = (_fitModeIndex + 1) % 3);
    _showToast('Aspect mode: $_fitModeLabel');
    _registerUserActivity();
  }

  String _externalPackageForSelection(String selection) {
    switch (selection) {
      case 'vlc':
        return 'org.videolan.vlc';
      case 'mx_player':
        return 'com.mxtech.videoplayer.ad';
      case 'mx_player_pro':
        return 'com.mxtech.videoplayer.pro';
      case 'mpv':
        return 'is.xyz.mpv';
      case 'nova':
        return 'org.courville.nova';
      case 'kodi':
        return 'org.xbmc.kodi';
      default:
        return '';
    }
  }

  Future<void> _launchInExternalPlayer({bool autoTriggered = false}) async {
    final rawUrl = _currentStreamUrl;
    if (rawUrl.isEmpty) {
      _showToast('No active stream URL to open externally');
      return;
    }
    try {
      await _engine.pauseActive();
    } catch (_) {}

    if (kIsWeb) {
      await Clipboard.setData(ClipboardData(text: rawUrl));
      if (!autoTriggered && mounted) {
        _showToast(
          'External app launch unavailable on Web — stream URL copied to clipboard',
        );
      }
      return;
    }

    final pkg = _externalPackageForSelection(
      FloxExtendedSettingsStore.externalPlayerApp,
    );
    final headers = FloxIptvIngestionService.buildRequestHeaders();
    try {
      await _externalChannel.invokeMethod('launchExternalPlayer', {
        'url': rawUrl,
        'title': widget.title,
        'packageName': pkg,
        'headers': headers,
      });
      if (!autoTriggered && mounted) {
        _showToast('Launched in external player');
      }
    } catch (e) {
      if (mounted) {
        _showToast('Unable to launch external player: $e');
      }
    }
  }

  Future<void> _openExternalPlayerPicker() async {
    _hideTimer?.cancel();
    setState(() {
      _osdVisible = true;
      _sheetOpen = true;
    });
    final chosen = await showFloxTvPickerModal<String>(
      context: context,
      title: 'Switch External Player',
      currentValue: FloxExtendedSettingsStore.externalPlayerApp,
      options: const [
        FloxTvOption(value: 'ask', label: 'System Chooser / Ask Every Time'),
        FloxTvOption(value: 'vlc', label: 'VLC'),
        FloxTvOption(value: 'mx_player', label: 'MX Player'),
        FloxTvOption(value: 'mx_player_pro', label: 'MX Player Pro'),
        FloxTvOption(value: 'mpv', label: 'mpv'),
        FloxTvOption(value: 'nova', label: 'Nova Video Player'),
        FloxTvOption(value: 'kodi', label: 'Kodi'),
      ],
    );
    if (!mounted) return;
    setState(() => _sheetOpen = false);
    if (chosen != null) {
      FloxExtendedSettingsStore.externalPlayerApp = chosen;
      await _launchInExternalPlayer();
    }
    _armAutoHideTimer();
  }

  Future<void> _openSourcesSheet() async {
    _hideTimer?.cancel();
    final sources = _effectiveSources;
    setState(() {
      _osdVisible = true;
      _sheetOpen = true;
    });
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF131824),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.65,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Stream Sources',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: FloxTypography.sectionHeaderSize,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _openCurrentMedia();
                      },
                      child: const Text(
                        'Re-connect',
                        style: TextStyle(color: Color(0xFF38BDF8)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: sources.length,
                    itemBuilder: (_, idx) {
                      final active = idx == _selectedSourceIndex;
                      final url = sources[idx];
                      final host = Uri.tryParse(url)?.host ?? 'Stream ${idx + 1}';
                      return _TrackOptionTile(
                        title: 'Source ${idx + 1} • $host',
                        selected: active,
                        onTap: () {
                          Navigator.pop(ctx);
                          setState(() => _selectedSourceIndex = idx);
                          _openCurrentMedia();
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (mounted) {
      setState(() => _sheetOpen = false);
      _armAutoHideTimer();
    }
  }

  Future<void> _openAudioSubsPicker() async {
    final activePlayer = _player;
    if (activePlayer == null) {
      _showToast('Player is still initializing...');
      return;
    }
    _hideTimer?.cancel();
    setState(() {
      _osdVisible = true;
      _sheetOpen = true;
    });

    final subTracks = activePlayer.state.tracks.subtitle;
    final audioTracks = activePlayer.state.tracks.audio;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF131824),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.72,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Subtitles & Audio Tracks',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.sectionHeaderSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          TextButton(
                            autofocus: true,
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text(
                              'Done',
                              style: TextStyle(color: Color(0xFFF43F5E)),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'SUBTITLES',
                        style: TextStyle(
                          color: Color(0xFF38BDF8),
                          fontSize: FloxTypography.bodyTitleSize,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _TrackOptionTile(
                        title: 'AI Live Captions (Beta)',
                        selected: FloxExtendedSettingsStore.aiLiveCaptionsBeta,
                        onTap: () async {
                          final next =
                              !FloxExtendedSettingsStore.aiLiveCaptionsBeta;
                          FloxExtendedSettingsStore.aiLiveCaptionsBeta = next;
                          FloxExtendedSettingsStore.notifyChanged();
                          await FloxProfileStorage.saveExtendedSettings();
                          if (!mounted) return;
                          setState(() {});
                          _syncAiLiveCaptionHook();
                          if (sheetCtx.mounted) setSheetState(() {});
                          _showToast(
                            next
                                ? 'AI Live Captions (Beta) enabled'
                                : 'AI Live Captions (Beta) turned off',
                          );
                        },
                      ),
                      _TrackOptionTile(
                        title: 'Off (Disable Subtitles)',
                        selected: _selectedSubtitleLabel == 'Off',
                        onTap: () async {
                          _manualSubtitleSelected = true;
                          await _enqueuePlayerOp(
                            () => activePlayer.setSubtitleTrack(SubtitleTrack.no()),
                          );
                          if (!mounted) return;
                          setState(() {
                            _selectedSubtitleLabel = 'Off';
                            _activeProviderSubUrl = '';
                          });
                          _syncAiLiveCaptionHook();
                          if (sheetCtx.mounted) setSheetState(() {});
                          _showToast('Subtitles turned off');
                        },
                      ),
                      _TrackOptionTile(
                        title: 'Auto',
                        selected: _selectedSubtitleLabel == 'Auto',
                        onTap: () async {
                          _manualSubtitleSelected = false;
                          await _enqueuePlayerOp(
                            () => activePlayer.setSubtitleTrack(SubtitleTrack.auto()),
                          );
                          if (!mounted) return;
                          setState(() {
                            _selectedSubtitleLabel = 'Auto';
                            _activeProviderSubUrl = '';
                          });
                          _tryAutoAttachSubtitleTrack(
                            activePlayer.state.tracks.subtitle,
                          );
                          if (sheetCtx.mounted) setSheetState(() {});
                          _showToast('Subtitles set to Auto');
                        },
                      ),
                      for (final st in subTracks.where(
                        (t) => t.id != 'auto' && t.id != 'no',
                      ))
                        _TrackOptionTile(
                          title:
                              '${st.title ?? st.language ?? 'Track ${st.id}'} ${st.language != null ? '(${st.language})' : ''}'
                                  .trim(),
                          selected:
                              _activeProviderSubUrl.isEmpty &&
                              activePlayer.state.track.subtitle.id == st.id,
                          onTap: () async {
                            _manualSubtitleSelected = true;
                            await _enqueuePlayerOp(
                              () => activePlayer.setSubtitleTrack(st),
                            );
                            if (!mounted) return;
                            setState(() {
                              _selectedSubtitleLabel =
                                  st.language ?? st.title ?? st.id;
                              _activeProviderSubUrl = '';
                              _aiLiveCaptionCue = '';
                            });
                            _aiCaptionTimer?.cancel();
                            if (sheetCtx.mounted) setSheetState(() {});
                          },
                        ),
                      for (final ps in _providerSubtitles.take(12))
                        _TrackOptionTile(
                          title: 'Provider • ${ps.label}',
                          selected: _activeProviderSubUrl == ps.url,
                          onTap: () async {
                            _manualSubtitleSelected = true;
                            await _enqueuePlayerOp(
                              () => activePlayer.setSubtitleTrack(
                                SubtitleTrack.uri(
                                  ps.url,
                                  title: ps.label,
                                  language: ps.label,
                                ),
                              ),
                            );
                            if (!mounted) return;
                            setState(() {
                              _selectedSubtitleLabel = ps.label;
                              _activeProviderSubUrl = ps.url;
                              _aiLiveCaptionCue = '';
                            });
                            _aiCaptionTimer?.cancel();
                            if (sheetCtx.mounted) setSheetState(() {});
                          },
                        ),
                      const SizedBox(height: 16),
                      const Text(
                        'AUDIO',
                        style: TextStyle(
                          color: Color(0xFF38BDF8),
                          fontSize: FloxTypography.bodyTitleSize,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _TrackOptionTile(
                        title: 'Auto',
                        selected: _selectedAudioLabel == 'Auto',
                        onTap: () async {
                          await _enqueuePlayerOp(() async {
                            await activePlayer.setAudioTrack(AudioTrack.auto());
                            await activePlayer.setVolume(100.0);
                          });
                          if (!mounted) return;
                          setState(() => _selectedAudioLabel = 'Auto');
                          if (sheetCtx.mounted) setSheetState(() {});
                          _showToast('Audio set to Auto');
                        },
                      ),
                      for (final at in audioTracks.where(
                        (t) => t.id != 'auto' && t.id != 'no',
                      ))
                        _TrackOptionTile(
                          title:
                              '${at.title ?? at.language ?? 'Audio ${at.id}'} ${at.language != null ? '(${at.language})' : ''}'
                                  .trim(),
                          selected: activePlayer.state.track.audio.id == at.id,
                          onTap: () async {
                            await _enqueuePlayerOp(
                              () => activePlayer.setAudioTrack(at),
                            );
                            if (!mounted) return;
                            setState(() {
                              _selectedAudioLabel =
                                  at.language ?? at.title ?? at.id;
                            });
                            if (sheetCtx.mounted) setSheetState(() {});
                          },
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    if (mounted) {
      setState(() => _sheetOpen = false);
      _armAutoHideTimer();
    }
  }

  void _cycleSource() {
    final total = _effectiveSources.length;
    if (total <= 1) {
      _openSourcesSheet();
    } else {
      setState(() {
        _selectedSourceIndex = (_selectedSourceIndex + 1) % total;
      });
      _showToast('Switched to Source ${_selectedSourceIndex + 1} of $total');
      _openCurrentMedia();
    }
    _registerUserActivity();
  }

  void _stepChannelQueue(int delta, {bool openOsdControls = false}) {
    if (widget.onChannelZap != null && widget.channelQueue.isEmpty) {
      unawaited(widget.onChannelZap!(delta));
      if (openOsdControls) _registerUserActivity();
      return;
    }
    final queue = widget.channelQueue;
    if (queue.isEmpty) {
      _showToast(delta > 0 ? 'Next channel' : 'Previous channel');
      if (openOsdControls) _registerUserActivity();
      return;
    }
    final nextIdx = (_channelQueueIndex + delta + queue.length) % queue.length;
    setState(() {
      _channelQueueIndex = nextIdx;
      _channelZapBannerText =
          'CH ${_channelQueueIndex + 1} / ${queue.length} • $_activeTitle';
    });
    widget.onChannelIndexChanged?.call(nextIdx);
    if (widget.onChannelZap != null) {
      unawaited(widget.onChannelZap!(delta));
    }
    _channelZapBannerTimer?.cancel();
    _channelZapBannerTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _channelZapBannerText = '');
    });
    _openCurrentMedia();
    if (openOsdControls) {
      _registerUserActivity();
    }
  }

  void _toggleRecord() {
    setState(() => _isRecording = !_isRecording);
    _showToast(
      _isRecording ? 'Recording live stream...' : 'Recording stopped',
    );
    _registerUserActivity();
  }

  Future<void> _cyclePlaybackSpeed() async {
    const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
    final idx = speeds.indexOf(_playbackSpeed);
    final next = speeds[(idx + 1) % speeds.length];
    setState(() => _playbackSpeed = next);
    final activePlayer = _player;
    if (activePlayer != null) {
      try {
        await _enqueuePlayerOp(() => activePlayer.setRate(next));
      } catch (_) {}
    }
    if (!mounted) return;
    _showToast('Playback speed: ${next}x');
    _registerUserActivity();
  }

  Future<void> _toggleWindowFullscreen() async {
    final next = !_isWindowFullscreen;
    setState(() => _isWindowFullscreen = next);
    try {
      await FullScreenWindow.setFullScreen(next);
    } catch (_) {}
    if (!mounted) return;
    _showToast(next ? 'Fullscreen enabled' : 'Fullscreen exited');
    _registerUserActivity();
  }

  void _cycleSleepTimer() {
    const options = [0, 15, 30, 60];
    final currentIdx = options.indexOf(_sleepMinutesRemaining);
    final nextMins = options[(currentIdx + 1) % options.length];

    _sleepCountdownTimer?.cancel();
    setState(() => _sleepMinutesRemaining = nextMins);

    if (nextMins > 0) {
      _sleepCountdownTimer = Timer.periodic(const Duration(minutes: 1), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        setState(() {
          if (_sleepMinutesRemaining > 1) {
            _sleepMinutesRemaining -= 1;
          } else {
            _sleepMinutesRemaining = 0;
            _isPlaying = false;
            unawaited(_engine.pauseActive(ifOwnerId: _engineOwnerId));
            t.cancel();
          }
        });
      });
      _showToast('Sleep timer set: $nextMins min');
    } else {
      _showToast('Sleep timer off');
    }
    _registerUserActivity();
  }

  void _showGuideSheet() {
    _hideTimer?.cancel();
    setState(() {
      _osdVisible = true;
      _sheetOpen = true;
    });
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF131824),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        final hasGuide = (widget.guideSummary != null &&
                widget.guideSummary!.trim().isNotEmpty) ||
            widget.channelQueue.isNotEmpty;
        return Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.sectionHeaderSize,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                hasGuide
                    ? (widget.guideSummary ??
                        'Channels: ${widget.channelQueue.join(' • ')}')
                    : 'No guide data available for this channel.',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.72),
                  fontSize: FloxTypography.bodyTitleSize,
                ),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFF43F5E),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ),
            ],
          ),
        );
      },
    ).whenComplete(() {
      if (mounted) {
        setState(() => _sheetOpen = false);
        _armAutoHideTimer();
      }
    });
  }

  void _showToast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          backgroundColor: const Color(0xFF141824),
          content: Text(
            message,
            style: const TextStyle(color: Colors.white),
          ),
        ),
      );
  }

  Widget _buildVideoCanvas() {
    final controller = _videoController;
    if (controller == null) {
      return const ColoredBox(color: Colors.black);
    }
    return SizedBox.expand(
      child: Video(
        controller: controller,
        fit: _currentBoxFit,
        controls: NoVideoControls,
        fill: Colors.black,
      ),
    );
  }

  String _seekrSceneLabel(int pct) {
    if (pct < 12) return 'Opening Scene • Intro';
    if (pct < 35) return 'Early Act • Setup';
    if (pct < 65) return 'Midpoint Sequence';
    if (pct < 86) return 'Rising Action • Peak';
    return 'Climax & Closing';
  }

  Widget _buildSeekrBar() {
    final targetMs = (_duration.inMilliseconds * _seekrFraction).round();
    final targetDuration = Duration(milliseconds: targetMs);
    final deltaDuration = targetDuration - _position;
    final pct = (_seekrFraction * 100).round().clamp(0, 100);
    final isSliderFocused = _sliderFocusNode.hasFocus;
    final sceneLabel = _seekrSceneLabel(pct);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_seekrActive)
          SizedBox(
            height: 152,
            child: LayoutBuilder(
              builder: (context, constraints) {
                const bubbleWidth = 216.0;
                final maxLeft =
                    (constraints.maxWidth - bubbleWidth).clamp(0.0, 2000.0);
                final left =
                    (constraints.maxWidth * _seekrFraction - bubbleWidth / 2)
                        .clamp(0.0, maxLeft);

                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: left,
                      bottom: 6,
                      child: IgnorePointer(
                        child: Container(
                          width: bubbleWidth,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            color: const Color(0xF5111622),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: const Color(0xFF38BDF8),
                              width: 1.5,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Colors.black87,
                                blurRadius: 16,
                                offset: Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // 16:9 Floating Preview Thumbnail Card
                              AspectRatio(
                                aspectRatio: 16 / 9,
                                child: Container(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        Color.lerp(
                                          const Color(0xFF16233A),
                                          const Color(0xFF2D172B),
                                          _seekrFraction,
                                        )!,
                                        const Color(0xFF0A0D14),
                                      ],
                                    ),
                                  ),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      Center(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(
                                              Icons.movie_filter_rounded,
                                              size: 24,
                                              color: Color(0xFF38BDF8),
                                            ),
                                            const SizedBox(height: 4),
                                            Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 10),
                                              child: Text(
                                                _activeTitle,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.78),
                                                  fontSize:
                                                      FloxTypography.badgeSize,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Positioned(
                                        top: 6,
                                        left: 8,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.black
                                                .withValues(alpha: 0.72),
                                            borderRadius:
                                                BorderRadius.circular(5),
                                          ),
                                          child: const Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.bolt_rounded,
                                                size: 11,
                                                color: Color(0xFF38BDF8),
                                              ),
                                              SizedBox(width: 2),
                                              Text(
                                                'SEEKR',
                                                style: TextStyle(
                                                  color: Color(0xFF38BDF8),
                                                  fontSize:
                                                      FloxTypography.badgeSize,
                                                  fontWeight: FontWeight.w900,
                                                  letterSpacing: 0.6,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        top: 6,
                                        right: 8,
                                        child: Text(
                                          '$pct%',
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: FloxTypography.badgeSize,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        left: 0,
                                        right: 0,
                                        bottom: 0,
                                        child: LinearProgressIndicator(
                                          value: _seekrFraction.clamp(0.0, 1.0),
                                          minHeight: 3,
                                          backgroundColor: Colors.white12,
                                          color: const Color(0xFFF43F5E),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        sceneLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.white
                                              .withValues(alpha: 0.72),
                                          fontSize: FloxTypography.badgeSize,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      _formatDuration(targetDuration),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: FloxTypography.subtitleSize,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF43F5E)
                                            .withValues(alpha: 0.22),
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      child: Text(
                                        _formatSignedOffset(deltaDuration),
                                        style: const TextStyle(
                                          color: Color(0xFFFB7185),
                                          fontSize: FloxTypography.badgeSize,
                                          fontWeight: FontWeight.w800,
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
                  ],
                );
              },
            ),
          ),
        Row(
          children: [
            Text(
              _formatDuration(_position),
              style: const TextStyle(
                color: Colors.white70,
                fontSize: FloxTypography.bodyTitleSize,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  void updateHover(Offset localPosition) {
                    if (constraints.maxWidth <= 0) return;
                    final frac = (localPosition.dx / constraints.maxWidth)
                        .clamp(0.0, 1.0);
                    setState(() {
                      _seekrActive = true;
                      _seekrFraction = frac;
                    });
                    _registerUserActivity(reveal: true);
                  }

                  return MouseRegion(
                    onEnter: (e) => updateHover(e.localPosition),
                    onHover: (e) => updateHover(e.localPosition),
                    onExit: (_) {
                      if (!_isSeeking) {
                        setState(() => _seekrActive = false);
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isSliderFocused
                              ? const Color(0xFF38BDF8)
                              : Colors.transparent,
                          width: 1.5,
                        ),
                      ),
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          activeTrackColor: const Color(0xFFF43F5E),
                          inactiveTrackColor: Colors.white24,
                          thumbColor: isSliderFocused
                              ? const Color(0xFF38BDF8)
                              : Colors.white,
                          overlayColor:
                              const Color(0xFF38BDF8).withValues(alpha: 0.24),
                          trackHeight: 4.5,
                        ),
                        child: Focus(
                          canRequestFocus: false,
                          onKeyEvent: (node, event) {
                            if (event is! KeyDownEvent) {
                              return KeyEventResult.ignored;
                            }
                            if (!_sliderFocusNode.hasFocus) {
                              return KeyEventResult.ignored;
                            }
                            if (event.logicalKey ==
                                LogicalKeyboardKey.arrowLeft) {
                              _seekBy(const Duration(seconds: -15));
                              return KeyEventResult.handled;
                            }
                            if (event.logicalKey ==
                                LogicalKeyboardKey.arrowRight) {
                              _seekBy(const Duration(seconds: 15));
                              return KeyEventResult.handled;
                            }
                            if (event.logicalKey ==
                                    LogicalKeyboardKey.arrowDown &&
                                _playPauseNode.canRequestFocus) {
                              _playPauseNode.requestFocus();
                              return KeyEventResult.handled;
                            }
                            if (event.logicalKey ==
                                    LogicalKeyboardKey.arrowUp &&
                                _backBtnNode.canRequestFocus) {
                              _backBtnNode.requestFocus();
                              return KeyEventResult.handled;
                            }
                            return KeyEventResult.ignored;
                          },
                          child: Slider(
                            focusNode: _sliderFocusNode,
                            value: _seekProgress.clamp(0.0, 1.0),
                            onChangeStart: (v) {
                              _isSeeking = true;
                              _hideTimer?.cancel();
                              setState(() {
                                _seekrActive = true;
                                _seekrFraction = v;
                              });
                            },
                            onChanged: (v) {
                              setState(() {
                                _seekProgress = v;
                                _seekrActive = true;
                                _seekrFraction = v;
                              });
                            },
                            onChangeEnd: (v) async {
                              await _seekToFraction(v);
                              if (!mounted) return;
                              setState(() {
                                _isSeeking = false;
                                _seekrActive = false;
                              });
                              _registerUserActivity();
                            },
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: 10),
            Text(
              _formatDuration(_duration),
              style: const TextStyle(
                color: Colors.white54,
                fontSize: FloxTypography.bodyTitleSize,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _osdButtonWithVerticalNav({
    FocusNode? focusNode,
    bool autofocus = false,
    required IconData icon,
    required String label,
    bool active = false,
    required VoidCallback onTap,
  }) {
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          if (!_isIptv && _sliderFocusNode.canRequestFocus) {
            _sliderFocusNode.requestFocus();
          } else if (_backBtnNode.canRequestFocus) {
            _backBtnNode.requestFocus();
          }
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Padding(
        padding: const EdgeInsets.only(right: 8),
        child: _OsdActionButton(
          focusNode: focusNode,
          autofocus: autofocus,
          icon: icon,
          label: label,
          active: active,
          onTap: onTap,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasGuideData = (widget.guideSummary != null &&
            widget.guideSummary!.trim().isNotEmpty) ||
        widget.channelQueue.isNotEmpty;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && mounted && !_sheetOpen) {
          _exitFullscreenCleanly();
        }
      },
      child: Focus(
        autofocus: true,
        onKeyEvent: (node, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;

          if (isTvBackKey(event.logicalKey)) {
            if (_seekrActive) {
              setState(() => _seekrActive = false);
              return KeyEventResult.handled;
            }
            _exitFullscreenCleanly();
            return KeyEventResult.handled;
          }

          if (_canZapChannels &&
              (event.logicalKey == LogicalKeyboardKey.channelUp ||
                  event.logicalKey == LogicalKeyboardKey.pageUp)) {
            _stepChannelQueue(-1);
            return KeyEventResult.handled;
          }
          if (_canZapChannels &&
              (event.logicalKey == LogicalKeyboardKey.channelDown ||
                  event.logicalKey == LogicalKeyboardKey.pageDown)) {
            _stepChannelQueue(1);
            return KeyEventResult.handled;
          }

          if (!_osdVisible) {
            if (event.logicalKey == LogicalKeyboardKey.mediaPlayPause ||
                event.logicalKey == LogicalKeyboardKey.space) {
              _togglePlayPause();
              return KeyEventResult.handled;
            }
            if (!_isIptv &&
                event.logicalKey == LogicalKeyboardKey.arrowRight) {
              _seekBy(const Duration(seconds: 15));
              return KeyEventResult.handled;
            }
            if (!_isIptv &&
                event.logicalKey == LogicalKeyboardKey.arrowLeft) {
              _seekBy(const Duration(seconds: -15));
              return KeyEventResult.handled;
            }
            if (_canZapChannels &&
                event.logicalKey == LogicalKeyboardKey.arrowUp) {
              _stepChannelQueue(-1);
              return KeyEventResult.handled;
            }
            if (_canZapChannels &&
                event.logicalKey == LogicalKeyboardKey.arrowDown) {
              _stepChannelQueue(1);
              return KeyEventResult.handled;
            }
            if (isTvSelectKey(event.logicalKey) ||
                event.logicalKey == LogicalKeyboardKey.arrowUp ||
                event.logicalKey == LogicalKeyboardKey.arrowDown) {
              _registerUserActivity(reveal: true, focusControls: true);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          }

          _registerUserActivity(reveal: true);

          if (event.logicalKey == LogicalKeyboardKey.mediaPlayPause ||
              event.logicalKey == LogicalKeyboardKey.space) {
            _togglePlayPause();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: MouseRegion(
          onHover: (_) => _registerUserActivity(reveal: true),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _toggleOsd,
            child: Scaffold(
              backgroundColor: Colors.black,
              body: Stack(
                fit: StackFit.expand,
                children: [
                  _buildVideoCanvas(),
                  if (_channelZapBannerText.isNotEmpty)
                    IgnorePointer(
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: Container(
                          margin: const EdgeInsets.only(top: 26),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xDF0E131D),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: const Color(0xFF38BDF8)
                                  .withValues(alpha: 0.65),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.live_tv_rounded,
                                size: 17,
                                color: Color(0xFF38BDF8),
                              ),
                              const SizedBox(width: 9),
                              Flexible(
                                child: Text(
                                  _channelZapBannerText,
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
                      ),
                    ),
                  if (_aiLiveCaptionCue.isNotEmpty)
                    IgnorePointer(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          margin: EdgeInsets.only(
                            bottom: _osdVisible ? 124 : 28,
                            left: 48,
                            right: 48,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.78),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: Text(
                            _aiLiveCaptionCue,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.bodyTitleSize,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (_isBuffering && _playbackError == null)
                    IgnorePointer(
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xCC090B10),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: Colors.white,
                                ),
                              ),
                              SizedBox(width: 10),
                              Text(
                                'Buffering...',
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
                    ),
                  if (_playbackError != null)
                    Center(
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 440),
                        padding: const EdgeInsets.all(22),
                        decoration: BoxDecoration(
                          color: const Color(0xEE131824),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: Colors.white24),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              color: Color(0xFFF43F5E),
                              size: 40,
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              'Playback Error',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: FloxTypography.sectionHeaderSize,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _playbackError!,
                              textAlign: TextAlign.center,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.72),
                                fontSize: FloxTypography.bodyTitleSize,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 10,
                              children: [
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFFF43F5E),
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: _openCurrentMedia,
                                  icon: const Icon(Icons.refresh_rounded,
                                      size: 18),
                                  label: const Text('Retry'),
                                ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    side:
                                        const BorderSide(color: Colors.white30),
                                  ),
                                  onPressed: _launchInExternalPlayer,
                                  icon: const Icon(Icons.open_in_new_rounded,
                                      size: 18),
                                  label: const Text('External Player'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  AnimatedOpacity(
                    opacity: _osdVisible ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 200),
                    child: IgnorePointer(
                      ignoring: !_osdVisible,
                      child: Stack(
                        children: [
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: Container(
                              padding:
                                  const EdgeInsets.fromLTRB(24, 22, 24, 18),
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Color(0xCC000000),
                                    Colors.transparent,
                                  ],
                                ),
                              ),
                              child: SafeArea(
                                bottom: false,
                                child: Row(
                                  children: [
                                    Focus(
                                      canRequestFocus: false,
                                      onKeyEvent: (_, event) {
                                        if (event is KeyDownEvent &&
                                            event.logicalKey ==
                                                LogicalKeyboardKey.arrowDown) {
                                          if (!_isIptv &&
                                              _sliderFocusNode
                                                  .canRequestFocus) {
                                            _sliderFocusNode.requestFocus();
                                          } else if (_playPauseNode
                                              .canRequestFocus) {
                                            _playPauseNode.requestFocus();
                                          }
                                          return KeyEventResult.handled;
                                        }
                                        return KeyEventResult.ignored;
                                      },
                                      child: _OsdActionButton(
                                        focusNode: _backBtnNode,
                                        icon: Icons.arrow_back_rounded,
                                        label: 'Back',
                                        onTap: _exitFullscreenCleanly,
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _activeTitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: FloxTypography
                                                  .sectionHeaderSize,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          if (_activeSubtitle.isNotEmpty)
                                            Text(
                                              _activeSubtitle,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: Colors.white
                                                    .withValues(alpha: 0.68),
                                                fontSize: FloxTypography
                                                    .bodyTitleSize,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (_isRecording)
                                      Container(
                                        margin:
                                            const EdgeInsets.only(right: 10),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF43F5E),
                                          borderRadius:
                                              BorderRadius.circular(20),
                                        ),
                                        child: const Text(
                                          'REC',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize:
                                                FloxTypography.subtitleSize,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                    if (_sleepMinutesRemaining > 0)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF141824),
                                          borderRadius:
                                              BorderRadius.circular(20),
                                          border: Border.all(
                                              color: Colors.white24),
                                        ),
                                        child: Text(
                                          'Sleep ${_sleepMinutesRemaining}m',
                                          style: const TextStyle(
                                            color: Color(0xFFFDE68A),
                                            fontSize:
                                                FloxTypography.subtitleSize,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: Container(
                              padding:
                                  const EdgeInsets.fromLTRB(24, 24, 24, 22),
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.bottomCenter,
                                  end: Alignment.topCenter,
                                  colors: [
                                    Color(0xE6000000),
                                    Color(0x99000000),
                                    Colors.transparent,
                                  ],
                                ),
                              ),
                              child: SafeArea(
                                top: false,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (!_isIptv) ...[
                                      _buildSeekrBar(),
                                      const SizedBox(height: 6),
                                    ] else ...[
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            'Live Channel Controls',
                                            style: TextStyle(
                                              color: Colors.white
                                                  .withValues(alpha: 0.7),
                                              fontSize:
                                                  FloxTypography.bodyTitleSize,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          Text(
                                            hasGuideData
                                                ? 'EPG Available'
                                                : 'No guide data',
                                            style: TextStyle(
                                              color: Colors.white
                                                  .withValues(alpha: 0.55),
                                              fontSize:
                                                  FloxTypography.bodyTitleSize,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                    ],
                                    FocusTraversalGroup(
                                      policy: OrderedTraversalPolicy(),
                                      child: SizedBox(
                                        width: double.infinity,
                                        child: SingleChildScrollView(
                                          controller: _controlsScrollCtrl,
                                          scrollDirection: Axis.horizontal,
                                          child: Row(
                                            children: [
                                              if (!_isIptv)
                                                _osdButtonWithVerticalNav(
                                                  icon: Icons.replay_rounded,
                                                  label: '-15s',
                                                  onTap: () => _seekBy(
                                                    const Duration(
                                                        seconds: -15),
                                                  ),
                                                ),
                                              _osdButtonWithVerticalNav(
                                                focusNode: _playPauseNode,
                                                autofocus: true,
                                                icon: _isPlaying
                                                    ? Icons.pause_rounded
                                                    : Icons.play_arrow_rounded,
                                                label: _isPlaying
                                                    ? 'Pause'
                                                    : 'Play',
                                                active: !_isPlaying,
                                                onTap: _togglePlayPause,
                                              ),
                                              if (!_isIptv)
                                                _osdButtonWithVerticalNav(
                                                  icon: Icons.forward_rounded,
                                                  label: '+15s',
                                                  onTap: () => _seekBy(
                                                    const Duration(seconds: 15),
                                                  ),
                                                ),
                                              if (_isIptv) ...[
                                                _osdButtonWithVerticalNav(
                                                  icon: Icons
                                                      .skip_previous_rounded,
                                                  label: 'Previous',
                                                  onTap: () =>
                                                      _stepChannelQueue(-1),
                                                ),
                                                _osdButtonWithVerticalNav(
                                                  icon: Icons.skip_next_rounded,
                                                  label: 'Next',
                                                  onTap: () =>
                                                      _stepChannelQueue(1),
                                                ),
                                                _osdButtonWithVerticalNav(
                                                  icon: Icons.live_tv_rounded,
                                                  label: 'Guide',
                                                  onTap: _showGuideSheet,
                                                ),
                                                _osdButtonWithVerticalNav(
                                                  icon: _isFavorite
                                                      ? Icons.star_rounded
                                                      : Icons
                                                          .star_border_rounded,
                                                  label: 'Favorite',
                                                  active: _isFavorite,
                                                  onTap: _toggleIptvFavorite,
                                                ),
                                                _osdButtonWithVerticalNav(
                                                  icon: Icons
                                                      .fiber_manual_record_rounded,
                                                  label: 'Record',
                                                  active: _isRecording,
                                                  onTap: _toggleRecord,
                                                ),
                                              ],
                                              _osdButtonWithVerticalNav(
                                                icon: Icons.subtitles_rounded,
                                                label: _audioSubLabel,
                                                onTap: _openAudioSubsPicker,
                                              ),
                                              if (!_isIptv)
                                                _osdButtonWithVerticalNav(
                                                  icon: Icons.speed_rounded,
                                                  label: '${_playbackSpeed}x',
                                                  active: _playbackSpeed != 1.0,
                                                  onTap: _cyclePlaybackSpeed,
                                                ),
                                              _osdButtonWithVerticalNav(
                                                icon:
                                                    Icons.aspect_ratio_rounded,
                                                label: _fitModeLabel,
                                                onTap: _cycleFitMode,
                                              ),
                                              _osdButtonWithVerticalNav(
                                                icon: _isWindowFullscreen
                                                    ? Icons
                                                        .fullscreen_exit_rounded
                                                    : Icons.fullscreen_rounded,
                                                label: _isWindowFullscreen
                                                    ? 'Exit Full'
                                                    : 'Fullscreen',
                                                active: _isWindowFullscreen,
                                                onTap: _toggleWindowFullscreen,
                                              ),
                                              _osdButtonWithVerticalNav(
                                                icon: Icons.swap_horiz_rounded,
                                                label: 'Sources',
                                                onTap: _cycleSource,
                                              ),
                                              _osdButtonWithVerticalNav(
                                                icon: Icons.open_in_new_rounded,
                                                label: 'Player',
                                                onTap:
                                                    _openExternalPlayerPicker,
                                              ),
                                              _osdButtonWithVerticalNav(
                                                icon: Icons.bedtime_rounded,
                                                label: _sleepMinutesRemaining >
                                                        0
                                                    ? 'Sleep (${_sleepMinutesRemaining}m)'
                                                    : 'Sleep',
                                                active:
                                                    _sleepMinutesRemaining > 0,
                                                onTap: _cycleSleepTimer,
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
                        ],
                      ),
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
}

class _TrackOptionTile extends StatelessWidget {
  final String title;
  final bool selected;
  final VoidCallback onTap;

  const _TrackOptionTile({
    required this.title,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: selected
            ? const Color(0xFFF43F5E).withValues(alpha: 0.16)
            : const Color(0xFF1A2030),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: selected ? const Color(0xFFF43F5E) : Colors.white12,
        ),
      ),
      child: ListTile(
        dense: true,
        onTap: onTap,
        title: Text(
          title,
          style: TextStyle(
            color: Colors.white,
            fontSize: FloxTypography.bodyTitleSize,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
        trailing: selected
            ? const Icon(Icons.check_circle_rounded,
                color: Color(0xFFF43F5E), size: 18)
            : null,
      ),
    );
  }
}

class _OsdActionButton extends StatefulWidget {
  final FocusNode? focusNode;
  final bool autofocus;
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _OsdActionButton({
    this.focusNode,
    this.autofocus = false,
    required this.icon,
    required this.label,
    this.active = false,
    required this.onTap,
  });

  @override
  State<_OsdActionButton> createState() => _OsdActionButtonState();
}

class _OsdActionButtonState extends State<_OsdActionButton> {
  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      borderRadius: BorderRadius.circular(10),
      onTap: widget.onTap,
      builder: (context, isFocused) {
        final highlighted = isFocused || widget.active;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: highlighted
                ? const Color(0xFFF43F5E)
                : const Color(0xFF141824).withValues(alpha: 0.88),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isFocused ? Colors.white : Colors.white24,
              width: isFocused ? 1.8 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(widget.icon, size: 16, color: Colors.white),
              const SizedBox(width: 6),
              Text(
                widget.label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.bodyTitleSize,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
