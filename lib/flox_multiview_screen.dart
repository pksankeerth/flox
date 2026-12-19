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
import 'tv_focus.dart';

/// Shared 2-Screen Multiview experience for FLOX LIVE and SportsHub.
///
/// Features:
/// - Side-by-side 16:9 aspect-safe (`BoxFit.contain`) dual panes
/// - Single active audio focus (`_activePaneIndex`) with instant mute/unmute
/// - Non-blocking amber warning when both panes share a `max_connections <= 1` line
/// - HD/FHD (`720p`/`1080p`) variant preference & soft 4K/UHD hint
/// - Staggered dual-decoder startup & isolated per-pane error recovery
/// - Clean dual-decoder teardown on Back (`PopScope`) and Fullscreen handoff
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
  static const Color _amberWarn = Color(0xFFFFB020);
  static const String _maxConnPrefsKey = 'flox_xtream_max_connections_v1';

  final List<_MultiviewPaneState> _panes = [
    _MultiviewPaneState(),
    _MultiviewPaneState(),
  ];

  int _activePaneIndex = 0;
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
  final FocusNode _swapFocus = FocusNode(debugLabel: 'mv_swap');
  final FocusNode _fullscreenFocus = FocusNode(debugLabel: 'mv_fullscreen');
  final FocusNode _changeChannelFocus =
      FocusNode(debugLabel: 'mv_change_channel');
  final FocusNode _paneAFocus = FocusNode(debugLabel: 'mv_pane_a');
  final FocusNode _paneBFocus = FocusNode(debugLabel: 'mv_pane_b');
  final FocusNode _paneASelectFocus = FocusNode(debugLabel: 'mv_pane_a_select');
  final FocusNode _paneBSelectFocus = FocusNode(debugLabel: 'mv_pane_b_select');

  @override
  void initState() {
    super.initState();
    _maxConnectionsCache.addAll(widget.maxConnections);
    unawaited(_loadCachedMaxConnections());

    _panes[0].channel = widget.initialPrimary;
    _panes[1].channel = widget.initialSecondary;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_startInitialStreams());
      // When launched from FLOX LIVE with only Pane A, open Pane B picker
      // (or focus Pane A if both are pre-loaded).
      if (widget.initialPrimary != null &&
          widget.initialSecondary == null &&
          widget.sourceLabel == 'OmiaTV LIVE') {
        _openChannelPicker(1);
      } else if (widget.initialPrimary == null &&
          widget.initialSecondary == null) {
        _openChannelPicker(0);
      } else {
        _focusSafe(_paneAFocus);
      }
    });
  }

  @override
  void dispose() {
    _pickerDebounce?.cancel();
    _pickerSearchCtrl.dispose();
    _pickerSearchFocus.dispose();
    _pickerCloseFocus.dispose();
    _pickerScrollCtrl.dispose();
    _topLeftBackFocus.dispose();
    _swapFocus.dispose();
    _fullscreenFocus.dispose();
    _changeChannelFocus.dispose();
    _paneAFocus.dispose();
    _paneBFocus.dispose();
    _paneASelectFocus.dispose();
    _paneBSelectFocus.dispose();
    unawaited(_teardownBothDecoders(timeout: const Duration(milliseconds: 500)));
    super.dispose();
  }

  void _focusSafe(FocusNode node) {
    if (!mounted) return;
    if (node.context != null && node.canRequestFocus) {
      node.requestFocus();
    }
  }

  Future<void> _startInitialStreams() async {
    final chA = _panes[0].channel;
    final chB = _panes[1].channel;

    if (chA != null) {
      final readyCompleter = Completer<void>();
      _panes[0].readyCompleter = readyCompleter;
      unawaited(_openPaneStream(0, chA));
      // Stagger Pane B startup until Pane A signals first ready/error or ~320ms
      // to keep peak codec/RAM spikes low on Fire TV AFTKA (2 GB RAM).
      if (chB != null) {
        await Future.any([
          readyCompleter.future,
          Future<void>.delayed(const Duration(milliseconds: 320)),
        ]);
      }
    }
    if (!mounted || _isExiting) return;
    if (chB != null) {
      unawaited(_openPaneStream(1, chB));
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

  /// Non-blocking background probe for Xtream `max_connections` if not cached yet.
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
            .get(uri, headers: FloxPlayerService.buildPlaybackHeaders(customHeader: ch.customHeader))
            .timeout(const Duration(seconds: 4));
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final dec = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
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
    final chA = _panes[0].channel;
    final chB = _panes[1].channel;
    if (chA == null || chB == null) return false;
    final keyA = _providerAccountKey(chA);
    final keyB = _providerAccountKey(chB);
    if (keyA.isEmpty || keyA != keyB) return false;
    final maxConn = _lookupKnownMaxConnections(chA);
    return maxConn != null && maxConn <= 1;
  }

  bool get _hasAnyUhdChannel {
    final chA = _panes[0].channel;
    final chB = _panes[1].channel;
    return (chA != null && FloxMultiviewScreen.isUhdOr4kChannel(chA)) ||
        (chB != null && FloxMultiviewScreen.isUhdOr4kChannel(chB));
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
    if (pane.readyCompleter != null && !pane.readyCompleter!.isCompleted) {
      pane.readyCompleter!.complete();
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

  Future<void> _teardownBothDecoders({
    Duration timeout = const Duration(milliseconds: 700),
  }) async {
    try {
      await Future.wait([
        _disposePaneDecoder(0),
        _disposePaneDecoder(1),
      ]).timeout(timeout);
    } catch (_) {}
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

    // On Flutter Web, keep secondary pane muted initially so browser autoplay
    // policies allow both streams to start cleanly.
    final bool hasAudio = index == _activePaneIndex;
    final String rawUrl = channel.streamUrl.trim();
    if (rawUrl.isEmpty) {
      if (mounted) {
        setState(() {
          pane.isLoading = false;
          pane.isBuffering = false;
          pane.errorMessage = 'Missing stream URL';
        });
      }
      if (pane.readyCompleter != null && !pane.readyCompleter!.isCompleted) {
        pane.readyCompleter!.complete();
      }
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
          if (playing &&
              pane.readyCompleter != null &&
              !pane.readyCompleter!.isCompleted) {
            pane.readyCompleter!.complete();
          }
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
          if (pane.readyCompleter != null &&
              !pane.readyCompleter!.isCompleted) {
            pane.readyCompleter!.complete();
          }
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
        // Native Android / Fire TV / Windows: VideoPlayerController with
        // mixWithOthers so two simultaneous decoders never steal audio focus.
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
        await ctrl.setVolume(index == _activePaneIndex ? 1.0 : 0.0);
        await ctrl.play();

        if (mounted && pane.generation == gen) {
          setState(() {
            pane.isLoading = false;
            pane.isPlaying = ctrl.value.isPlaying;
            pane.isBuffering = ctrl.value.isBuffering;
          });
        }
        if (pane.readyCompleter != null && !pane.readyCompleter!.isCompleted) {
          pane.readyCompleter!.complete();
        }
      }
    } catch (e) {
      if (!mounted || pane.generation != gen || _isExiting) return;
      setState(() {
        pane.isLoading = false;
        pane.isBuffering = false;
        pane.isPlaying = false;
        pane.errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
      if (pane.readyCompleter != null && !pane.readyCompleter!.isCompleted) {
        pane.readyCompleter!.complete();
      }
    }
  }

  void _setActiveAudioPane(int index) {
    if (index < 0 || index > 1) return;
    if (_activePaneIndex != index) {
      setState(() {
        _activePaneIndex = index;
        _quickActionPaneIndex = null;
      });
    }
    for (int i = 0; i < 2; i++) {
      final active = i == _activePaneIndex;
      final pane = _panes[i];
      if (kIsWeb) {
        pane.webHandle?.setMuted(!active);
        pane.webHandle?.setVolume(active ? 100.0 : 0.0);
      } else {
        unawaited(pane.nativeController?.setVolume(active ? 1.0 : 0.0));
      }
    }
  }

  Future<void> _swapPanes() async {
    final chA = _panes[0].channel;
    final chB = _panes[1].channel;
    if (chA == null && chB == null) return;
    setState(() => _quickActionPaneIndex = null);
    await _teardownBothDecoders(timeout: const Duration(milliseconds: 550));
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

  Future<void> _expandActivePaneToFullscreen() async {
    final ch = _panes[_activePaneIndex].channel ??
        _panes[0].channel ??
        _panes[1].channel;
    if (ch == null || _isFullscreenOpen || _isExiting) return;
    _isFullscreenOpen = true;
    setState(() => _quickActionPaneIndex = null);

    // Tear down BOTH multiview decoders FIRST so 2 decoders never linger behind
    // the fullscreen player on Fire TV AFTKA.
    await _teardownBothDecoders(timeout: const Duration(milliseconds: 650));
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

    // Re-open the panes cleanly on return
    await _startInitialStreams();
    _focusSafe(_activePaneIndex == 0 ? _paneAFocus : _paneBFocus);
  }

  Future<void> _handleBackExit() async {
    if (_pickerTargetPane != null) {
      _closeChannelPicker();
      return;
    }
    if (_quickActionPaneIndex != null) {
      setState(() => _quickActionPaneIndex = null);
      return;
    }
    if (_isExiting) return;
    _isExiting = true;
    if (mounted) {
      setState(() => _showExitCurtain = true);
    }
    await _teardownBothDecoders(timeout: const Duration(milliseconds: 650));
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  void _openChannelPicker(int paneIndex) {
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
      _focusSafe(target == 0 ? _paneAFocus : _paneBFocus);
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

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        unawaited(_handleBackExit());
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
                      child: Row(
                        children: [
                          Expanded(child: _buildPaneCard(0)),
                          const SizedBox(width: 12),
                          Expanded(child: _buildPaneCard(1)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (_pickerTargetPane != null) _buildInlineChannelPickerOverlay(),
              if (_showExitCurtain)
                const Positioned.fill(
                  child: ColoredBox(color: Colors.black),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopControlBar() {
    final audioPaneLabel = _activePaneIndex == 0 ? 'Audio: Pane A' : 'Audio: Pane B';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: _panelBg,
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Row(
        children: [
          FloxTvFocusable(
            focusNode: _topLeftBackFocus,
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent) return KeyEventResult.ignored;
              if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                _focusSafe(_swapFocus);
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                _focusSafe(_paneAFocus);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            onTap: () => unawaited(_handleBackExit()),
            borderRadius: BorderRadius.circular(10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            idleFillColor: Colors.white.withValues(alpha: 0.08),
            focusBorderColor: _accentCyan,
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.arrow_back_rounded, color: Colors.white, size: 18),
                SizedBox(width: 6),
                Text(
                  'Back',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          const Icon(Icons.view_column_rounded, color: _accentCyan, size: 20),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              'MULTIVIEW • ${widget.sourceLabel}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 14,
                letterSpacing: 0.8,
              ),
            ),
          ),
          const SizedBox(width: 12),
          _TopActionPill(
            focusNode: _swapFocus,
            icon: Icons.swap_horiz_rounded,
            label: 'Swap',
            onLeft: () => _focusSafe(_topLeftBackFocus),
            onRight: () => _focusSafe(_fullscreenFocus),
            onDown: () =>
                _focusSafe(_activePaneIndex == 0 ? _paneAFocus : _paneBFocus),
            onTap: () => unawaited(_swapPanes()),
          ),
          const SizedBox(width: 8),
          _TopActionPill(
            focusNode: _fullscreenFocus,
            icon: Icons.fullscreen_rounded,
            label: 'Fullscreen',
            onLeft: () => _focusSafe(_swapFocus),
            onRight: () => _focusSafe(_changeChannelFocus),
            onDown: () =>
                _focusSafe(_activePaneIndex == 0 ? _paneAFocus : _paneBFocus),
            onTap: () => unawaited(_expandActivePaneToFullscreen()),
          ),
          const SizedBox(width: 8),
          _TopActionPill(
            focusNode: _changeChannelFocus,
            icon: Icons.live_tv_rounded,
            label: 'Change Channel',
            onLeft: () => _focusSafe(_fullscreenFocus),
            onDown: () =>
                _focusSafe(_activePaneIndex == 0 ? _paneAFocus : _paneBFocus),
            onTap: () => _openChannelPicker(_activePaneIndex),
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: _accentCyan.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _accentCyan.withValues(alpha: 0.45)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.volume_up_rounded, color: _accentCyan, size: 15),
                const SizedBox(width: 6),
                Text(
                  audioPaneLabel,
                  style: const TextStyle(
                    color: _accentCyan,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
                if (_hasAnyUhdChannel) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: _amberWarn.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      '4K/UHD',
                      style: TextStyle(
                        color: _amberWarn,
                        fontWeight: FontWeight.w800,
                        fontSize: 10,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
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
              'Single-connection line detected — 2 simultaneous streams may buffer or disconnect',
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
    final isAudioActive = _activePaneIndex == index;
    final focusNode = index == 0 ? _paneAFocus : _paneBFocus;
    final selectFocusNode = index == 0 ? _paneASelectFocus : _paneBSelectFocus;
    final paneTag = index == 0 ? 'PANE A' : 'PANE B';

    return FloxTvFocusable(
      focusNode: focusNode,
      onFocusChange: (focused) {
        if (focused && _activePaneIndex != index) {
          _setActiveAudioPane(index);
        }
      },
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          _focusSafe(_topLeftBackFocus);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft && index == 1) {
          _setActiveAudioPane(0);
          _focusSafe(_paneAFocus);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight && index == 0) {
          _setActiveAudioPane(1);
          _focusSafe(_paneBFocus);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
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
      child: Container(
        decoration: BoxDecoration(
          color: Colors.black,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isAudioActive
                ? _accentCyan
                : Colors.white.withValues(alpha: 0.14),
            width: isAudioActive ? 2.5 : 1.0,
          ),
          boxShadow: isAudioActive
              ? [
                  BoxShadow(
                    color: _accentCyan.withValues(alpha: 0.22),
                    blurRadius: 18,
                    spreadRadius: 1,
                  ),
                ]
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 16:9 aspect-safe video surface with subtle dark letterboxing
              Expanded(
                child: Container(
                  color: Colors.black,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (ch != null) _buildPaneVideoSurface(index),
                      if (ch == null)
                        Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.add_to_queue_rounded,
                                color: Colors.white.withValues(alpha: 0.45),
                                size: 42,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                '$paneTag • No Channel Selected',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.72),
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                ),
                              ),
                              const SizedBox(height: 12),
                              FloxTvFocusable(
                                focusNode: selectFocusNode,
                                onTap: () => _openChannelPicker(index),
                                borderRadius: BorderRadius.circular(10),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 9,
                                ),
                                idleFillColor: _accentCyan.withValues(alpha: 0.18),
                                focusBorderColor: _accentCyan,
                                child: const Text(
                                  'Select Channel',
                                  style: TextStyle(
                                    color: _accentCyan,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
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
                      // Top-left audio focus & pane badge
                      Positioned(
                        top: 10,
                        left: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: isAudioActive
                                ? _accentCyan.withValues(alpha: 0.92)
                                : Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isAudioActive
                                  ? _accentCyan
                                  : Colors.white.withValues(alpha: 0.2),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isAudioActive
                                    ? Icons.volume_up_rounded
                                    : Icons.volume_off_rounded,
                                size: 14,
                                color: isAudioActive
                                    ? Colors.black
                                    : Colors.white70,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                isAudioActive
                                    ? '$paneTag • Audio On'
                                    : '$paneTag • Muted',
                                style: TextStyle(
                                  color: isAudioActive
                                      ? Colors.black
                                      : Colors.white70,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 11,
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
              // Compact bottom channel metadata bar
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                color: _panelBg,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            ch?.name ?? 'Empty Slot',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                          if (ch != null && ch.currentProgram.isNotEmpty)
                            Text(
                              ch.currentProgram,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.65),
                                fontSize: 11.5,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (ch != null && FloxMultiviewScreen.isUhdOr4kChannel(ch))
                      Container(
                        margin: const EdgeInsets.only(left: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: _amberWarn.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: const Text(
                          '4K',
                          style: TextStyle(
                            color: _amberWarn,
                            fontWeight: FontWeight.w900,
                            fontSize: 10,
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
      color: Colors.black.withValues(alpha: 0.82),
      padding: const EdgeInsets.all(16),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded,
                color: Color(0xFFFF5E7E), size: 32),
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
              spacing: 10,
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
    return Container(
      color: Colors.black.withValues(alpha: 0.72),
      child: Center(
        child: Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.center,
          children: [
            _QuickActionChip(
              icon: Icons.volume_up_rounded,
              label: 'Audio',
              onTap: () => _setActiveAudioPane(index),
            ),
            _QuickActionChip(
              icon: Icons.live_tv_rounded,
              label: 'Change Channel',
              onTap: () => _openChannelPicker(index),
            ),
            _QuickActionChip(
              icon: Icons.swap_horiz_rounded,
              label: 'Swap',
              onTap: () => unawaited(_swapPanes()),
            ),
            _QuickActionChip(
              icon: Icons.fullscreen_rounded,
              label: 'Fullscreen',
              onTap: () {
                _setActiveAudioPane(index);
                unawaited(_expandActivePaneToFullscreen());
              },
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
        color: Colors.black.withValues(alpha: 0.76),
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
                    const Icon(Icons.live_tv_rounded,
                        color: _accentCyan, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Select Channel for Pane ${target == 0 ? 'A' : 'B'}',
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
                      child: const Icon(Icons.close_rounded,
                          color: Colors.white, size: 18),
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
                    hintText: 'Search channels or categories...',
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
                                          ch))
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
  final VoidCallback? onLeft;
  final VoidCallback? onRight;
  final VoidCallback? onDown;
  final VoidCallback onTap;

  const _TopActionPill({
    required this.focusNode,
    required this.icon,
    required this.label,
    this.onLeft,
    this.onRight,
    this.onDown,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: focusNode,
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
            onLeft != null) {
          onLeft!();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight &&
            onRight != null) {
          onRight!();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
            onDown != null) {
          onDown!();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      idleFillColor: Colors.white.withValues(alpha: 0.07),
      focusBorderColor: const Color(0xFF00D4FF),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 16),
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

class _QuickActionChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _QuickActionChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      idleFillColor: const Color(0xFF131D30),
      focusBorderColor: const Color(0xFF00D4FF),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: const Color(0xFF00D4FF), size: 16),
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
