import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'flox_media_engine.dart';
import 'flox_platform_io.dart' as flox_io;
import 'iptv_ingestion.dart';
import 'iptv_service.dart';
import 'player_screen.dart';
import 'services/flox_nav_shell.dart';
import 'tv_focus.dart';

enum _MultiviewLayout { split2, split3, grid4 }

/// Shared Multi-view experience for OmiaTV LIVE and Sports Hub.
///
/// Supports `2-Split`, `3-Split`, and `4-Grid` layouts, D-pad-first tile
/// navigation, automatic single-tile audio routing with quick Audio On/Off
/// toggle, auto-fading corner channel + LIVE badge, `+ Add Channel` empty
/// slots, quick action bar (`Fullscreen`, `Change Channel`, `Toggle Audio`,
/// `Remove Tile`), and clean multi-decoder teardown on exit.
class FloxMultiviewScreen extends StatefulWidget {
  final IptvChannelEntry? initialPrimary;
  final IptvChannelEntry? initialSecondary;
  final List<IptvChannelEntry> availableChannels;
  final Map<String, int> maxConnections;
  final String sourceLabel;

  const FloxMultiviewScreen({
    super.key,
    this.initialPrimary,
    this.initialSecondary,
    this.availableChannels = const [],
    this.maxConnections = const {},
    this.sourceLabel = 'OmiaTV LIVE',
  });

  /// Returns `true` if a channel name/group suggests 4K/UHD/2160p.
  static bool isUhdOr4kChannel(IptvChannelEntry ch) {
    final probe = '${ch.name} ${ch.group}'.toUpperCase();
    return RegExp(r'\b(4K|UHD|2160P?)\b').hasMatch(probe);
  }

  /// Scores and picks the best HD/FHD (`1080p`/`720p`) channel over `4K`/`UHD`.
  static IptvChannelEntry? pickPreferredHdChannel(
    List<IptvChannelEntry> candidates,
  ) {
    if (candidates.isEmpty) return null;
    IptvChannelEntry? best;
    int bestScore = -999999;
    for (final ch in candidates) {
      final upper = '${ch.name} ${ch.group}'.toUpperCase();
      int score = 0;
      if (isUhdOr4kChannel(ch)) {
        score -= 50;
      } else if (RegExp(r'\b(FHD|1080P?|HD|720P?)\b').hasMatch(upper)) {
        score += 30;
      } else {
        score += 10;
      }
      if (upper.contains('RAW') || upper.contains('HEVC')) {
        score -= 5;
      }
      if (score > bestScore) {
        bestScore = score;
        best = ch;
      }
    }
    return best ?? candidates.first;
  }

  @override
  State<FloxMultiviewScreen> createState() => _FloxMultiviewScreenState();
}

class _MultiviewPaneState {
  IptvChannelEntry? channel;
  VideoPlayerController? nativeController;
  VoidCallback? nativeListener;
  flox_io.FloxWebStreamHandle? webHandle;
  int webRevision = 0;
  bool isLoading = false;
  bool isPlaying = false;
  bool isBuffering = false;
  String? errorMessage;
  int generation = 0;
  Completer<void>? readyCompleter;
}

class _FloxMultiviewScreenState extends State<FloxMultiviewScreen> {
  static const Color _bg = Color(0xFF070B12);
  static const Color _panelBg = Color(0xFF0D1422);
  static const Color _accentCyan = Color(0xFF00D4FF);
  static const Color _accentLive = Color(0xFFFF4D6D);
  static const Color _amberWarn = Color(0xFFFFB020);
  static const String _maxConnPrefsKey = 'flox_xtream_max_connections_v1';

  final List<_MultiviewPaneState> _panes =
      List.generate(4, (_) => _MultiviewPaneState());

  _MultiviewLayout _layout = _MultiviewLayout.split2;
  int _activePaneIndex = 0;
  int _focusedPaneIndex = -1;
  bool _activeAudioMuted = false;
  bool _badgesVisible = true;
  Timer? _badgeFadeTimer;

  bool _isExiting = false;
  bool _showExitCurtain = false;
  bool _isFullscreenOpen = false;
  int? _quickActionPaneIndex;

  // Inline virtualized channel picker state
  int? _pickerTargetPane;
  final TextEditingController _pickerSearchCtrl = TextEditingController();
  final FocusNode _pickerSearchFocus =
      FocusNode(debugLabel: 'mv_picker_search');
  final FocusNode _pickerCloseFocus = FocusNode(debugLabel: 'mv_picker_close');
  final ScrollController _pickerScrollCtrl = ScrollController();
  List<IptvChannelEntry> _pickerResults = const [];
  bool _pickerLoading = false;
  Timer? _pickerDebounce;

  // Provider max_connections cache (non-blocking)
  final Map<String, int> _maxConnectionsCache = {};
  final Set<String> _probedProviderKeys = {};

  // Deterministic D-pad FocusNodes
  final FocusNode _topLeftBackFocus =
      FocusNode(debugLabel: 'mv_top_left_back');
  final List<FocusNode> _layoutFocusNodes = List.generate(
    3,
    (i) => FocusNode(debugLabel: 'mv_layout_$i'),
  );
  final FocusNode _swapFocus = FocusNode(debugLabel: 'mv_swap');
  final FocusNode _fullscreenFocus = FocusNode(debugLabel: 'mv_fullscreen');
  final FocusNode _audioToggleFocus = FocusNode(debugLabel: 'mv_audio_toggle');
  final List<FocusNode> _paneFocusNodes = List.generate(
    4,
    (i) => FocusNode(debugLabel: 'mv_pane_$i'),
  );
  final List<FocusNode> _paneSelectFocusNodes = List.generate(
    4,
    (i) => FocusNode(debugLabel: 'mv_pane_select_$i'),
  );

  int get _visiblePaneCount => switch (_layout) {
        _MultiviewLayout.split2 => 2,
        _MultiviewLayout.split3 => 3,
        _MultiviewLayout.grid4 => 4,
      };

  String _paneLabel(int index) => switch (index) {
        0 => 'Tile A',
        1 => 'Tile B',
        2 => 'Tile C',
        _ => 'Tile D',
      };

  @override
  void initState() {
    super.initState();
    _maxConnectionsCache.addAll(widget.maxConnections);
    unawaited(_loadCachedMaxConnections());

    _panes[0].channel = widget.initialPrimary;
    _panes[1].channel = widget.initialSecondary;
    _bumpBadges();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_startVisibleStreams());
      if (widget.initialPrimary != null &&
          widget.initialSecondary == null &&
          widget.sourceLabel == 'OmiaTV LIVE') {
        _openChannelPicker(1);
      } else if (widget.initialPrimary == null &&
          widget.initialSecondary == null) {
        _focusSafe(_paneFocusNodes[0]);
      } else {
        _focusSafe(_paneFocusNodes[0]);
      }
    });
  }

  @override
  void dispose() {
    _badgeFadeTimer?.cancel();
    _pickerDebounce?.cancel();
    _pickerSearchCtrl.dispose();
    _pickerSearchFocus.dispose();
    _pickerCloseFocus.dispose();
    _pickerScrollCtrl.dispose();
    _topLeftBackFocus.dispose();
    for (final n in _layoutFocusNodes) {
      n.dispose();
    }
    _swapFocus.dispose();
    _fullscreenFocus.dispose();
    _audioToggleFocus.dispose();
    for (final n in _paneFocusNodes) {
      n.dispose();
    }
    for (final n in _paneSelectFocusNodes) {
      n.dispose();
    }
    unawaited(_teardownAllDecoders(timeout: const Duration(milliseconds: 500)));
    super.dispose();
  }

  void _bumpBadges() {
    _badgeFadeTimer?.cancel();
    if (!_badgesVisible && mounted) {
      setState(() => _badgesVisible = true);
    } else {
      _badgesVisible = true;
    }
    _badgeFadeTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted || _quickActionPaneIndex != null) return;
      setState(() => _badgesVisible = false);
    });
  }

  void _focusSafe(FocusNode node) {
    if (!mounted) return;
    if (node.context != null && node.canRequestFocus) {
      node.requestFocus();
    }
  }

  Future<void> _startVisibleStreams() async {
    final count = _visiblePaneCount;
    for (int i = 0; i < count; i++) {
      final ch = _panes[i].channel;
      if (ch == null || _isExiting) continue;
      final readyCompleter = Completer<void>();
      _panes[i].readyCompleter = readyCompleter;
      unawaited(_openPaneStream(i, ch));
      if (i + 1 < count && _panes[i + 1].channel != null) {
        await Future.any([
          readyCompleter.future,
          Future<void>.delayed(const Duration(milliseconds: 300)),
        ]);
      }
      if (!mounted || _isExiting) return;
    }
  }

  Future<void> _loadCachedMaxConnections() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_maxConnPrefsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map && mounted) {
        setState(() {
          for (final entry in decoded.entries) {
            final v = int.tryParse(entry.value.toString());
            if (v != null) {
              _maxConnectionsCache[entry.key.toString()] = v;
            }
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _saveMaxConnectionToCache(String key, int maxConn) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final existing = <String, dynamic>{};
      final raw = prefs.getString(_maxConnPrefsKey);
      if (raw != null && raw.isNotEmpty) {
        final dec = jsonDecode(raw);
        if (dec is Map) {
          existing.addAll(Map<String, dynamic>.from(dec));
        }
      }
      existing[key] = maxConn;
      await prefs.setString(_maxConnPrefsKey, jsonEncode(existing));
    } catch (_) {}
  }

  String _providerAccountKey(IptvChannelEntry ch) {
    if (ch.xtreamBaseUrl.trim().isNotEmpty &&
        ch.xtreamUsername.trim().isNotEmpty) {
      return '${ch.xtreamBaseUrl.trim().toLowerCase()}|${ch.xtreamUsername.trim().toLowerCase()}';
    }
    if (ch.sourceName.trim().isNotEmpty) {
      return 'source:${ch.sourceName.trim().toLowerCase()}';
    }
    final uri = Uri.tryParse(ch.streamUrl.trim());
    if (uri != null && uri.host.isNotEmpty) {
      return 'host:${uri.host.toLowerCase()}';
    }
    return '';
  }

  int? _lookupKnownMaxConnections(IptvChannelEntry ch) {
    final key = _providerAccountKey(ch);
    if (key.isNotEmpty && _maxConnectionsCache.containsKey(key)) {
      return _maxConnectionsCache[key];
    }
    final srcKey = ch.sourceName.trim().toLowerCase();
    if (srcKey.isNotEmpty && _maxConnectionsCache.containsKey(srcKey)) {
      return _maxConnectionsCache[srcKey];
    }
    return null;
  }

  void _probeMaxConnectionsIfNeeded(IptvChannelEntry ch) {
    final key = _providerAccountKey(ch);
    if (key.isEmpty ||
        _maxConnectionsCache.containsKey(key) ||
        _probedProviderKeys.contains(key)) {
      return;
    }
    final srv = ch.xtreamBaseUrl.trim();
    final usr = ch.xtreamUsername.trim();
    final pwd = ch.xtreamPassword.trim();
    if (srv.isEmpty || usr.isEmpty || pwd.isEmpty) return;

    _probedProviderKeys.add(key);
    unawaited(() async {
      try {
        final base = srv.endsWith('/') ? srv.substring(0, srv.length - 1) : srv;
        final uri = Uri.parse(
          '$base/player_api.php?username=${Uri.encodeQueryComponent(usr)}&password=${Uri.encodeQueryComponent(pwd)}',
        );
        final res = await http
            .get(
              uri,
              headers: FloxPlayerService.buildPlaybackHeaders(
                customHeader: ch.customHeader,
              ),
            )
            .timeout(const Duration(seconds: 4));
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final dec =
              jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
          if (dec is Map && dec['user_info'] is Map) {
            final maxStr =
                (dec['user_info']['max_connections'] ?? '').toString().trim();
            final parsed = int.tryParse(maxStr);
            if (parsed != null && parsed > 0) {
              _maxConnectionsCache[key] = parsed;
              await _saveMaxConnectionToCache(key, parsed);
              if (mounted) setState(() {});
            }
          }
        }
      } catch (_) {}
    }());
  }

  bool get _shouldShowSingleConnectionWarning {
    final activeKeys = <String, IptvChannelEntry>{};
    final activeCounts = <String, int>{};
    for (int i = 0; i < _visiblePaneCount; i++) {
      final ch = _panes[i].channel;
      if (ch == null) continue;
      final key = _providerAccountKey(ch);
      if (key.isEmpty) continue;
      activeKeys[key] = ch;
      activeCounts[key] = (activeCounts[key] ?? 0) + 1;
    }
    for (final entry in activeCounts.entries) {
      if (entry.value >= 2) {
        final ch = activeKeys[entry.key];
        final maxConn = ch != null ? _lookupKnownMaxConnections(ch) : null;
        if (maxConn != null && maxConn <= 1) return true;
      }
    }
    return false;
  }

  String _normalizeLiveUrlForWeb(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return trimmed;
    final lower = trimmed.toLowerCase();
    if (lower.endsWith('.ts')) {
      return '${trimmed.substring(0, trimmed.length - 3)}.m3u8';
    }
    if (lower.contains('.ts?')) {
      return trimmed.replaceFirst(
        RegExp(r'\.ts\?', caseSensitive: false),
        '.m3u8?',
      );
    }
    if (lower.contains('output=ts')) {
      return trimmed.replaceAll(
        RegExp(r'output=ts', caseSensitive: false),
        'output=m3u8',
      );
    }
    return trimmed;
  }

  Future<void> _disposePaneDecoder(int index) async {
    final pane = _panes[index];
    pane.generation++;
    pane.isLoading = false;
    pane.isPlaying = false;
    pane.isBuffering = false;
    final completer = pane.readyCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
    pane.readyCompleter = null;

    final web = pane.webHandle;
    pane.webHandle = null;
    if (web != null) {
      try {
        web.setMuted(true);
        web.dispose();
      } catch (_) {}
      pane.webRevision++;
    }

    final ctrl = pane.nativeController;
    final listener = pane.nativeListener;
    pane.nativeController = null;
    pane.nativeListener = null;
    if (ctrl != null) {
      if (listener != null) {
        try {
          ctrl.removeListener(listener);
        } catch (_) {}
      }
      try {
        await ctrl.setVolume(0.0).timeout(const Duration(milliseconds: 200));
        await ctrl.pause().timeout(const Duration(milliseconds: 200));
      } catch (_) {}
      try {
        await ctrl.dispose().timeout(const Duration(milliseconds: 400));
      } catch (_) {}
    }
  }

  Future<void> _teardownAllDecoders({
    Duration timeout = const Duration(milliseconds: 700),
  }) async {
    try {
      await Future.wait([
        for (int i = 0; i < _panes.length; i++) _disposePaneDecoder(i),
      ]).timeout(timeout);
    } catch (_) {}
  }

  void _applyAudioRouting() {
    for (int i = 0; i < _panes.length; i++) {
      final hasAudio =
          i == _activePaneIndex && !_activeAudioMuted && i < _visiblePaneCount;
      final pane = _panes[i];
      if (kIsWeb) {
        pane.webHandle?.setMuted(!hasAudio);
        pane.webHandle?.setVolume(hasAudio ? 100.0 : 0.0);
      } else {
        final ctrl = pane.nativeController;
        if (ctrl != null) {
          unawaited(ctrl.setVolume(hasAudio ? 1.0 : 0.0));
        }
      }
    }
  }

  void _setActiveAudioPane(int index, {bool unmute = false}) {
    if (index < 0 || index >= _visiblePaneCount) return;
    _bumpBadges();
    final changed = _activePaneIndex != index || (unmute && _activeAudioMuted);
    if (changed && mounted) {
      setState(() {
        _activePaneIndex = index;
        if (unmute) _activeAudioMuted = false;
      });
    } else {
      _activePaneIndex = index;
      if (unmute) _activeAudioMuted = false;
    }
    _applyAudioRouting();
  }

  void _toggleAudioForPane(int index) {
    _bumpBadges();
    if (_activePaneIndex != index) {
      setState(() {
        _activePaneIndex = index;
        _activeAudioMuted = false;
      });
    } else {
      setState(() => _activeAudioMuted = !_activeAudioMuted);
    }
    _applyAudioRouting();
  }

  Future<void> _removePane(int index) async {
    _bumpBadges();
    await _disposePaneDecoder(index);
    if (!mounted) return;
    setState(() {
      _panes[index].channel = null;
      _panes[index].errorMessage = null;
      if (_quickActionPaneIndex == index) {
        _quickActionPaneIndex = null;
      }
    });
    _focusSafe(_paneFocusNodes[index]);
  }

  void _setLayout(_MultiviewLayout next) {
    if (_layout == next) return;
    _bumpBadges();
    final prevCount = _visiblePaneCount;
    setState(() {
      _layout = next;
      _quickActionPaneIndex = null;
      if (_activePaneIndex >= _visiblePaneCount) {
        _activePaneIndex = 0;
      }
    });
    final nextCount = _visiblePaneCount;
    // Tear down decoders for tiles hidden by switching to a smaller layout.
    if (nextCount < prevCount) {
      for (int i = nextCount; i < prevCount; i++) {
        unawaited(_disposePaneDecoder(i));
      }
    } else {
      // Start any previously hidden tiles that already have a channel assigned.
      for (int i = prevCount; i < nextCount; i++) {
        final ch = _panes[i].channel;
        if (ch != null) {
          unawaited(_openPaneStream(i, ch));
        }
      }
    }
    _applyAudioRouting();
  }

  Future<void> _openPaneStream(int index, IptvChannelEntry channel) async {
    if (_isExiting) return;
    await _disposePaneDecoder(index);
    if (!mounted || _isExiting) return;

    final pane = _panes[index];
    final gen = ++pane.generation;
    setState(() {
      pane.channel = channel;
      pane.isLoading = true;
      pane.isBuffering = true;
      pane.isPlaying = false;
      pane.errorMessage = null;
    });

    _probeMaxConnectionsIfNeeded(channel);

    final bool hasAudio = index == _activePaneIndex && !_activeAudioMuted;
    final String rawUrl = channel.streamUrl.trim();
    if (rawUrl.isEmpty) {
      if (mounted) {
        setState(() {
          pane.isLoading = false;
          pane.isBuffering = false;
          pane.errorMessage = 'Missing stream URL';
        });
      }
      final c = pane.readyCompleter;
      if (c != null && !c.isCompleted) c.complete();
      return;
    }

    try {
      if (kIsWeb) {
        final handle = flox_io.createWebHlsStreamHandle();
        if (handle == null) {
          throw Exception('Web stream handle unavailable');
        }
        handle.onPlayingChanged = (playing) {
          if (!mounted || pane.generation != gen || _isExiting) return;
          setState(() {
            pane.isPlaying = playing;
            if (playing) {
              pane.isLoading = false;
              pane.isBuffering = false;
              pane.errorMessage = null;
            }
          });
          final c = pane.readyCompleter;
          if (playing && c != null && !c.isCompleted) c.complete();
        };
        handle.onBufferingChanged = (buf) {
          if (!mounted || pane.generation != gen || _isExiting) return;
          setState(() => pane.isBuffering = buf);
        };
        handle.onError = (err) {
          if (!mounted || pane.generation != gen || _isExiting) return;
          setState(() {
            pane.isLoading = false;
            pane.isBuffering = false;
            pane.isPlaying = false;
            pane.errorMessage = err;
          });
          final c = pane.readyCompleter;
          if (c != null && !c.isCompleted) c.complete();
        };

        pane.webHandle = handle;
        pane.webRevision++;
        handle.setMuted(!hasAudio);
        handle.setVolume(hasAudio ? 100.0 : 0.0);

        final webSrc = FloxIptvIngestionService.proxiedUri(
          _normalizeLiveUrlForWeb(rawUrl),
        ).toString();
        await handle.open(webSrc, isLiveIptv: true, play: true);
        if (mounted && pane.generation == gen) {
          setState(() {});
        }
      } else {
        final headers = FloxPlayerService.buildPlaybackHeaders(
          customHeader: channel.customHeader,
        );
        final ctrl = VideoPlayerController.networkUrl(
          Uri.parse(rawUrl),
          httpHeaders: headers,
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        );
        pane.nativeController = ctrl;

        await ctrl.initialize().timeout(const Duration(seconds: 12));
        if (!mounted || pane.generation != gen || _isExiting) {
          try {
            await ctrl.dispose();
          } catch (_) {}
          return;
        }

        void onTick() {
          if (!mounted || pane.generation != gen || _isExiting) return;
          final v = ctrl.value;
          final nextErr = v.hasError
              ? (v.errorDescription ?? 'Decoder / stream error')
              : null;
          if (pane.isPlaying != v.isPlaying ||
              pane.isBuffering != v.isBuffering ||
              pane.errorMessage != nextErr) {
            setState(() {
              pane.isPlaying = v.isPlaying;
              pane.isBuffering = v.isBuffering;
              if (v.isPlaying) {
                pane.isLoading = false;
              }
              if (nextErr != null) {
                pane.isLoading = false;
                pane.errorMessage = nextErr;
              }
            });
          }
        }

        pane.nativeListener = onTick;
        ctrl.addListener(onTick);
        await ctrl.setVolume(hasAudio ? 1.0 : 0.0);
        await ctrl.play();

        if (mounted && pane.generation == gen) {
          setState(() {
            pane.isLoading = false;
            pane.isPlaying = ctrl.value.isPlaying;
            pane.isBuffering = ctrl.value.isBuffering;
          });
        }
        final c = pane.readyCompleter;
        if (c != null && !c.isCompleted) c.complete();
      }
    } catch (e) {
      if (!mounted || pane.generation != gen || _isExiting) return;
      setState(() {
        pane.isLoading = false;
        pane.isBuffering = false;
        pane.isPlaying = false;
        pane.errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
      final c = pane.readyCompleter;
      if (c != null && !c.isCompleted) c.complete();
    }
  }

  Future<void> _swapFirstTwoPanes() async {
    final chA = _panes[0].channel;
    final chB = _panes[1].channel;
    if (chA == null && chB == null) return;
    _bumpBadges();
    setState(() => _quickActionPaneIndex = null);
    await _disposePaneDecoder(0);
    await _disposePaneDecoder(1);
    if (!mounted || _isExiting) return;
    setState(() {
      _panes[0].channel = chB;
      _panes[1].channel = chA;
    });
    if (chB != null) {
      unawaited(_openPaneStream(0, chB));
      if (chA != null) {
        await Future<void>.delayed(const Duration(milliseconds: 280));
      }
    }
    if (chA != null && mounted && !_isExiting) {
      unawaited(_openPaneStream(1, chA));
    }
  }

  Future<void> _expandPaneToFullscreen(int index) async {
    final ch = _panes[index].channel ?? _panes[0].channel ?? _panes[1].channel;
    if (ch == null || _isFullscreenOpen || _isExiting) return;
    _isFullscreenOpen = true;
    setState(() => _quickActionPaneIndex = null);

    await _teardownAllDecoders(timeout: const Duration(milliseconds: 650));
    if (!mounted || _isExiting) {
      _isFullscreenOpen = false;
      return;
    }

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxPlayerScreen(
          title: ch.name,
          subtitle: ch.currentProgram,
          streamUrl: ch.streamUrl,
          isLive: true,
          mediaId: ch.id,
          mediaType: 'iptv',
          iptvChannel: ch,
          customHeader: ch.customHeader,
          httpHeaders: FloxPlayerService.buildPlaybackHeaders(
            customHeader: ch.customHeader,
          ),
          promoteActivePreview: false,
        ),
      ),
    );

    _isFullscreenOpen = false;
    await FloxPlayerService.instance.safeStopAndRelease();
    if (!mounted || _isExiting) return;

    await _startVisibleStreams();
    _focusSafe(_paneFocusNodes[index]);
  }

  Future<void> _handleBackExit() async {
    if (_pickerTargetPane != null) {
      _closeChannelPicker();
      return;
    }
    if (_quickActionPaneIndex != null) {
      setState(() => _quickActionPaneIndex = null);
      _focusSafe(_paneFocusNodes[_activePaneIndex]);
      return;
    }
    if (_isExiting) return;
    _isExiting = true;
    if (mounted) {
      setState(() => _showExitCurtain = true);
    }
    await _teardownAllDecoders(timeout: const Duration(milliseconds: 650));
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  void _openChannelPicker(int paneIndex) {
    _bumpBadges();
    setState(() {
      _pickerTargetPane = paneIndex;
      _quickActionPaneIndex = null;
    });
    unawaited(_refreshPickerResults(_pickerSearchCtrl.text));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusSafe(_pickerSearchFocus);
    });
  }

  void _closeChannelPicker() {
    final target = _pickerTargetPane ?? _activePaneIndex;
    setState(() => _pickerTargetPane = null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (target >= 0 && target < _paneFocusNodes.length) {
        _focusSafe(_paneFocusNodes[target]);
      }
    });
  }

  Future<void> _refreshPickerResults(String query) async {
    if (!mounted) return;
    setState(() => _pickerLoading = true);
    final q = query.trim().toLowerCase();

    List<IptvChannelEntry> results = const [];
    try {
      if (widget.availableChannels.isNotEmpty) {
        final filtered = q.isEmpty
            ? widget.availableChannels
            : widget.availableChannels
                .where(
                  (c) =>
                      c.name.toLowerCase().contains(q) ||
                      c.group.toLowerCase().contains(q),
                )
                .toList(growable: false);
        results = filtered.take(150).toList(growable: false);
      } else {
        final page = await FloxIptvDatabase.instance.queryLiveChannels(
          search: q,
          limit: 150,
          offset: 0,
        );
        results = page.channels;
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _pickerResults = results;
      _pickerLoading = false;
    });
  }

  KeyEventResult _handlePaneArrowKey(int index, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    _bumpBadges();
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.arrowUp) {
      if (_layout == _MultiviewLayout.split3 && index == 2) {
        _focusSafe(_paneFocusNodes[1]);
      } else if (_layout == _MultiviewLayout.grid4 && index >= 2) {
        _focusSafe(_paneFocusNodes[index - 2]);
      } else {
        _focusSafe(_topLeftBackFocus);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      if (_layout == _MultiviewLayout.split3 && index == 1) {
        _focusSafe(_paneFocusNodes[2]);
        return KeyEventResult.handled;
      }
      if (_layout == _MultiviewLayout.grid4 && index < 2) {
        _focusSafe(_paneFocusNodes[index + 2]);
        return KeyEventResult.handled;
      }
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (_layout == _MultiviewLayout.split2 && index == 0) {
        _focusSafe(_paneFocusNodes[1]);
        return KeyEventResult.handled;
      }
      if (_layout == _MultiviewLayout.split3 && index == 0) {
        _focusSafe(_paneFocusNodes[1]);
        return KeyEventResult.handled;
      }
      if (_layout == _MultiviewLayout.grid4 && index.isEven) {
        _focusSafe(_paneFocusNodes[index + 1]);
        return KeyEventResult.handled;
      }
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (_layout == _MultiviewLayout.split2 && index == 1) {
        _focusSafe(_paneFocusNodes[0]);
        return KeyEventResult.handled;
      }
      if (_layout == _MultiviewLayout.split3 && (index == 1 || index == 2)) {
        _focusSafe(_paneFocusNodes[0]);
        return KeyEventResult.handled;
      }
      if (_layout == _MultiviewLayout.grid4 && index.isOdd) {
        _focusSafe(_paneFocusNodes[index - 1]);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        unawaited(_handleBackExit());
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              unawaited(_handleBackExit()),
          const SingleActivator(LogicalKeyboardKey.goBack): () =>
              unawaited(_handleBackExit()),
        },
        child: Scaffold(
          backgroundColor: _bg,
          body: SafeArea(
            child: Stack(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildTopControlBar(),
                    if (_shouldShowSingleConnectionWarning)
                      _buildSingleConnectionWarningBanner(),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                        child: _buildPaneLayout(),
                      ),
                    ),
                  ],
                ),
                if (_pickerTargetPane != null)
                  _buildInlineChannelPickerOverlay(),
                if (_showExitCurtain)
                  const Positioned.fill(
                    child: ColoredBox(color: Colors.black),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPaneLayout() {
    switch (_layout) {
      case _MultiviewLayout.split2:
        return Row(
          children: [
            Expanded(child: _buildPaneCard(0)),
            const SizedBox(width: 12),
            Expanded(child: _buildPaneCard(1)),
          ],
        );
      case _MultiviewLayout.split3:
        return Row(
          children: [
            Expanded(flex: 6, child: _buildPaneCard(0)),
            const SizedBox(width: 12),
            Expanded(
              flex: 4,
              child: Column(
                children: [
                  Expanded(child: _buildPaneCard(1)),
                  const SizedBox(height: 12),
                  Expanded(child: _buildPaneCard(2)),
                ],
              ),
            ),
          ],
        );
      case _MultiviewLayout.grid4:
        return Column(
          children: [
            Expanded(
              child: Row(
                children: [
                  Expanded(child: _buildPaneCard(0)),
                  const SizedBox(width: 12),
                  Expanded(child: _buildPaneCard(1)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: Row(
                children: [
                  Expanded(child: _buildPaneCard(2)),
                  const SizedBox(width: 12),
                  Expanded(child: _buildPaneCard(3)),
                ],
              ),
            ),
          ],
        );
    }
  }

  Widget _buildTopControlBar() {
    final activeLabel = _paneLabel(_activePaneIndex);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: _panelBg,
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            FloxCompactBackButton(
              focusNode: _topLeftBackFocus,
              tooltip: 'Back',
              onKeyEvent: (_, event) {
                if (event is! KeyDownEvent) return KeyEventResult.ignored;
                if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                  _focusSafe(_layoutFocusNodes[0]);
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                  _focusSafe(_paneFocusNodes[0]);
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              onPressed: () => unawaited(_handleBackExit()),
            ),
            const SizedBox(width: 12),
            const Icon(Icons.view_column_rounded, color: _accentCyan, size: 20),
            const SizedBox(width: 8),
            Text(
              'MULTI-VIEW • ${widget.sourceLabel}',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 13.5,
                letterSpacing: 0.7,
              ),
            ),
            const SizedBox(width: 14),
            _TopActionPill(
              focusNode: _layoutFocusNodes[0],
              icon: Icons.vertical_split_rounded,
              label: '2-Split',
              selected: _layout == _MultiviewLayout.split2,
              onLeft: () => _focusSafe(_topLeftBackFocus),
              onRight: () => _focusSafe(_layoutFocusNodes[1]),
              onDown: () => _focusSafe(_paneFocusNodes[0]),
              onTap: () => _setLayout(_MultiviewLayout.split2),
            ),
            const SizedBox(width: 6),
            _TopActionPill(
              focusNode: _layoutFocusNodes[1],
              icon: Icons.dashboard_outlined,
              label: '3-Split',
              selected: _layout == _MultiviewLayout.split3,
              onLeft: () => _focusSafe(_layoutFocusNodes[0]),
              onRight: () => _focusSafe(_layoutFocusNodes[2]),
              onDown: () => _focusSafe(_paneFocusNodes[0]),
              onTap: () => _setLayout(_MultiviewLayout.split3),
            ),
            const SizedBox(width: 6),
            _TopActionPill(
              focusNode: _layoutFocusNodes[2],
              icon: Icons.grid_view_rounded,
              label: '4-Grid',
              selected: _layout == _MultiviewLayout.grid4,
              onLeft: () => _focusSafe(_layoutFocusNodes[1]),
              onRight: () => _focusSafe(_swapFocus),
              onDown: () => _focusSafe(_paneFocusNodes[0]),
              onTap: () => _setLayout(_MultiviewLayout.grid4),
            ),
            const SizedBox(width: 12),
            _TopActionPill(
              focusNode: _swapFocus,
              icon: Icons.swap_horiz_rounded,
              label: 'Swap',
              onLeft: () => _focusSafe(_layoutFocusNodes[2]),
              onRight: () => _focusSafe(_fullscreenFocus),
              onDown: () => _focusSafe(_paneFocusNodes[_activePaneIndex]),
              onTap: () => unawaited(_swapFirstTwoPanes()),
            ),
            const SizedBox(width: 6),
            _TopActionPill(
              focusNode: _fullscreenFocus,
              icon: Icons.fullscreen_rounded,
              label: 'Fullscreen',
              onLeft: () => _focusSafe(_swapFocus),
              onRight: () => _focusSafe(_audioToggleFocus),
              onDown: () => _focusSafe(_paneFocusNodes[_activePaneIndex]),
              onTap: () => unawaited(_expandPaneToFullscreen(_activePaneIndex)),
            ),
            const SizedBox(width: 10),
            _TopActionPill(
              focusNode: _audioToggleFocus,
              icon: _activeAudioMuted
                  ? Icons.volume_off_rounded
                  : Icons.volume_up_rounded,
              label: _activeAudioMuted
                  ? '$activeLabel: Muted'
                  : '$activeLabel: Audio On',
              selected: !_activeAudioMuted,
              onLeft: () => _focusSafe(_fullscreenFocus),
              onDown: () => _focusSafe(_paneFocusNodes[_activePaneIndex]),
              onTap: () => _toggleAudioForPane(_activePaneIndex),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSingleConnectionWarningBanner() {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: _amberWarn.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _amberWarn.withValues(alpha: 0.65)),
      ),
      child: const Row(
        children: [
          Icon(Icons.warning_amber_rounded, color: _amberWarn, size: 18),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Single-connection line detected — simultaneous streams may buffer or disconnect',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: _amberWarn,
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaneCard(int index) {
    final pane = _panes[index];
    final ch = pane.channel;
    final isAudioActive = _activePaneIndex == index && !_activeAudioMuted;
    final isFocused = _focusedPaneIndex == index;
    final focusNode = _paneFocusNodes[index];
    final selectFocusNode = _paneSelectFocusNodes[index];
    final paneTag = _paneLabel(index);
    final showBadgeOverlay =
        _badgesVisible || isFocused || pane.isLoading || pane.isBuffering || pane.errorMessage != null;

    return FloxTvFocusable(
      focusNode: focusNode,
      onFocusChange: (focused) {
        if (mounted) {
          setState(() {
            if (focused) {
              _focusedPaneIndex = index;
            } else if (_focusedPaneIndex == index) {
              _focusedPaneIndex = -1;
            }
          });
        }
        if (focused) {
          _setActiveAudioPane(index);
        }
      },
      onKeyEvent: (_, event) => _handlePaneArrowKey(index, event),
      onTap: () {
        _setActiveAudioPane(index);
        if (ch == null) {
          _openChannelPicker(index);
        } else {
          setState(() {
            _quickActionPaneIndex =
                _quickActionPaneIndex == index ? null : index;
          });
        }
      },
      borderRadius: BorderRadius.circular(14),
      padding: EdgeInsets.zero,
      idleFillColor: Colors.black,
      focusBorderColor: _accentCyan,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        decoration: BoxDecoration(
          color: Colors.black,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isFocused
                ? Colors.white
                : isAudioActive
                    ? _accentCyan
                    : Colors.white.withValues(alpha: 0.14),
            width: isFocused ? 2.8 : (isAudioActive ? 2.2 : 1.0),
          ),
          boxShadow: isFocused || isAudioActive
              ? [
                  BoxShadow(
                    color: _accentCyan.withValues(alpha: isFocused ? 0.35 : 0.18),
                    blurRadius: isFocused ? 20 : 12,
                    spreadRadius: 1,
                  ),
                ]
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (ch != null) _buildPaneVideoSurface(index),
              if (ch == null)
                Container(
                  color: const Color(0xFF0A101B),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.add_circle_outline_rounded,
                          color: _accentCyan.withValues(alpha: 0.8),
                          size: 40,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          paneTag,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                          ),
                        ),
                        const SizedBox(height: 10),
                        FloxTvFocusable(
                          focusNode: selectFocusNode,
                          onTap: () => _openChannelPicker(index),
                          borderRadius: BorderRadius.circular(10),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          idleFillColor: _accentCyan.withValues(alpha: 0.18),
                          focusFillColor: _accentCyan,
                          idleBorderColor: _accentCyan,
                          focusBorderColor: Colors.white,
                          child: const Text(
                            '+ Add Channel',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (ch != null &&
                  (pane.isLoading || pane.isBuffering) &&
                  pane.errorMessage == null)
                const Center(
                  child: CircularProgressIndicator(
                    color: _accentCyan,
                    strokeWidth: 2.5,
                  ),
                ),
              if (ch != null && pane.errorMessage != null)
                _buildPaneErrorOverlay(index, pane.errorMessage!),
              // Auto-fading corner Channel Name + LIVE + Audio status badge
              if (ch != null)
                Positioned(
                  left: 10,
                  right: 10,
                  top: 10,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 260),
                    opacity: showBadgeOverlay ? 1.0 : 0.18,
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: _accentLive,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'LIVE',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 10,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xD9090E18),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.16),
                              ),
                            ),
                            child: Text(
                              ch.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: isAudioActive
                                ? _accentCyan
                                : const Color(0xD9090E18),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Icon(
                            isAudioActive
                                ? Icons.volume_up_rounded
                                : Icons.volume_off_rounded,
                            size: 13,
                            color: isAudioActive ? Colors.black : Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (_quickActionPaneIndex == index && ch != null)
                _buildQuickActionsOverlay(index),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPaneVideoSurface(int index) {
    final pane = _panes[index];
    if (kIsWeb) {
      final handle = pane.webHandle;
      if (handle == null) return const SizedBox.shrink();
      return Center(
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: flox_io.buildWebHlsVideoWidget(handle, fit: BoxFit.contain),
        ),
      );
    }

    final ctrl = pane.nativeController;
    if (ctrl == null || !ctrl.value.isInitialized) {
      return const SizedBox.shrink();
    }
    final ar = ctrl.value.aspectRatio > 0 ? ctrl.value.aspectRatio : (16 / 9);
    return Center(
      child: FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: 1000 * ar,
          height: 1000,
          child: VideoPlayer(ctrl),
        ),
      ),
    );
  }

  Widget _buildPaneErrorOverlay(int index, String msg) {
    return Container(
      color: Colors.black.withValues(alpha: 0.84),
      padding: const EdgeInsets.all(14),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              color: Color(0xFFFF5E7E),
              size: 30,
            ),
            const SizedBox(height: 8),
            Text(
              msg,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                FloxTvFocusable(
                  onTap: () {
                    final ch = _panes[index].channel;
                    if (ch != null) unawaited(_openPaneStream(index, ch));
                  },
                  borderRadius: BorderRadius.circular(8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  idleFillColor: _accentCyan.withValues(alpha: 0.2),
                  child: const Text(
                    'Retry',
                    style: TextStyle(
                      color: _accentCyan,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ),
                FloxTvFocusable(
                  onTap: () => _openChannelPicker(index),
                  borderRadius: BorderRadius.circular(8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  idleFillColor: Colors.white.withValues(alpha: 0.12),
                  child: const Text(
                    'Change Channel',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickActionsOverlay(int index) {
    final isAudioOn = _activePaneIndex == index && !_activeAudioMuted;
    return Container(
      color: Colors.black.withValues(alpha: 0.78),
      padding: const EdgeInsets.all(14),
      child: Center(
        child: Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.center,
          children: [
            _QuickActionChip(
              icon: Icons.fullscreen_rounded,
              label: 'Fullscreen',
              onTap: () {
                _setActiveAudioPane(index, unmute: true);
                unawaited(_expandPaneToFullscreen(index));
              },
            ),
            _QuickActionChip(
              icon: Icons.live_tv_rounded,
              label: 'Change Channel',
              onTap: () => _openChannelPicker(index),
            ),
            _QuickActionChip(
              icon: isAudioOn
                  ? Icons.volume_off_rounded
                  : Icons.volume_up_rounded,
              label: isAudioOn ? 'Mute Audio' : 'Audio On',
              onTap: () {
                _toggleAudioForPane(index);
                setState(() => _quickActionPaneIndex = null);
              },
            ),
            _QuickActionChip(
              icon: Icons.delete_outline_rounded,
              label: 'Remove Tile',
              destructive: true,
              onTap: () => unawaited(_removePane(index)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInlineChannelPickerOverlay() {
    final target = _pickerTargetPane ?? 0;
    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: 0.78),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: Container(
          width: 620,
          height: 520,
          decoration: BoxDecoration(
            color: _panelBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _accentCyan.withValues(alpha: 0.5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 14, 10),
                child: Row(
                  children: [
                    const Icon(
                      Icons.live_tv_rounded,
                      color: _accentCyan,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Select Channel for ${_paneLabel(target)}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    FloxTvFocusable(
                      focusNode: _pickerCloseFocus,
                      onTap: _closeChannelPicker,
                      borderRadius: BorderRadius.circular(8),
                      padding: const EdgeInsets.all(6),
                      idleFillColor: Colors.white.withValues(alpha: 0.08),
                      child: const Icon(
                        Icons.close_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _pickerSearchCtrl,
                  focusNode: _pickerSearchFocus,
                  style: const TextStyle(color: Colors.white, fontSize: 13.5),
                  decoration: InputDecoration(
                    hintText: 'Search channels or categories…',
                    hintStyle:
                        TextStyle(color: Colors.white.withValues(alpha: 0.45)),
                    prefixIcon:
                        const Icon(Icons.search, color: _accentCyan, size: 18),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.07),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  onChanged: (val) {
                    _pickerDebounce?.cancel();
                    _pickerDebounce = Timer(
                      const Duration(milliseconds: 180),
                      () => unawaited(_refreshPickerResults(val)),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: _pickerLoading
                    ? const Center(
                        child: CircularProgressIndicator(color: _accentCyan),
                      )
                    : _pickerResults.isEmpty
                        ? Center(
                            child: Text(
                              'No matching channels found',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.6),
                              ),
                            ),
                          )
                        : ListView.builder(
                            controller: _pickerScrollCtrl,
                            itemCount: _pickerResults.length,
                            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                            itemBuilder: (context, idx) {
                              final ch = _pickerResults[idx];
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: FloxTvFocusable(
                                  onTap: () {
                                    _closeChannelPicker();
                                    unawaited(_openPaneStream(target, ch));
                                  },
                                  borderRadius: BorderRadius.circular(10),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  idleFillColor:
                                      Colors.white.withValues(alpha: 0.05),
                                  focusBorderColor: _accentCyan,
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              ch.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w800,
                                                fontSize: 13.5,
                                              ),
                                            ),
                                            if (ch.group.isNotEmpty)
                                              Text(
                                                ch.group,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.55),
                                                  fontSize: 11.5,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      if (FloxMultiviewScreen.isUhdOr4kChannel(
                                        ch,
                                      ))
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: _amberWarn
                                                .withValues(alpha: 0.2),
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                          child: const Text(
                                            '4K',
                                            style: TextStyle(
                                              color: _amberWarn,
                                              fontWeight: FontWeight.w800,
                                              fontSize: 10,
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
        ),
      ),
    );
  }
}

class _TopActionPill extends StatelessWidget {
  final FocusNode focusNode;
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onLeft;
  final VoidCallback? onRight;
  final VoidCallback? onDown;
  final VoidCallback onTap;

  const _TopActionPill({
    required this.focusNode,
    required this.icon,
    required this.label,
    this.selected = false,
    this.onLeft,
    this.onRight,
    this.onDown,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF00D4FF);
    return FloxTvFocusable(
      focusNode: focusNode,
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final left = onLeft;
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft && left != null) {
          left();
          return KeyEventResult.handled;
        }
        final right = onRight;
        if (event.logicalKey == LogicalKeyboardKey.arrowRight &&
            right != null) {
          right();
          return KeyEventResult.handled;
        }
        final down = onDown;
        if (event.logicalKey == LogicalKeyboardKey.arrowDown && down != null) {
          down();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      idleFillColor: selected
          ? accent.withValues(alpha: 0.2)
          : Colors.white.withValues(alpha: 0.07),
      idleBorderColor: selected ? accent : Colors.white.withValues(alpha: 0.14),
      focusBorderColor: Colors.white,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            color: selected ? accent : Colors.white,
            size: 16,
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: selected ? accent : Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 12.2,
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickActionChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool destructive;
  final VoidCallback onTap;

  const _QuickActionChip({
    required this.icon,
    required this.label,
    this.destructive = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent =
        destructive ? const Color(0xFFFF5E7E) : const Color(0xFF00D4FF);
    return FloxTvFocusable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      idleFillColor: const Color(0xFF131D30),
      idleBorderColor: accent.withValues(alpha: 0.45),
      focusBorderColor: Colors.white,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: accent, size: 16),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 12.5,
            ),
          ),
        ],
      ),
    );
  }
}
