import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'flox_media_engine.dart';
import 'flox_typography.dart';
import 'services/flox_nav_shell.dart';
import 'services/trailer_service.dart';
import 'widgets/flox_seek_bar.dart';

/// Resolves the best official trailer and plays it strictly inside OmiaTV
/// (never handing off to an external app or browser).
class FloxTrailerLauncher {
  FloxTrailerLauncher._();

  static Future<void> play(
    BuildContext context, {
    required String mediaId,
    required bool isTv,
    required String title,
    String? knownYoutubeId,
  }) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    final key = await FloxTrailerService.instance.resolveTrailerKey(
      mediaId: mediaId,
      isTv: isTv,
      knownYoutubeId: knownYoutubeId,
    );
    if (key == null || key.isEmpty) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            backgroundColor: const Color(0xEB141923),
            content: const Text(
              'No trailer available',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
            ),
          ),
        );
      return;
    }
    await navigator.push(
      MaterialPageRoute(
        builder: (_) => FloxTrailerPlayerScreen(videoKey: key, title: title),
      ),
    );
  }
}

/// Full-screen, D-pad friendly in-app trailer player.
/// Direct stream playback first (Media3 via [FloxPlayerService]); automatic
/// fallback to an embedded youtube-nocookie WebView.
class FloxTrailerPlayerScreen extends StatefulWidget {
  final String videoKey;
  final String title;

  const FloxTrailerPlayerScreen({
    super.key,
    required this.videoKey,
    required this.title,
  });

  @override
  State<FloxTrailerPlayerScreen> createState() =>
      _FloxTrailerPlayerScreenState();
}

class _FloxTrailerPlayerScreenState extends State<FloxTrailerPlayerScreen> {
  static const Color _accent = Color(0xFF00E5FF);

  final FloxPlayerService _player = FloxPlayerService.instance;
  late final String _ownerId = 'trailer_${identityHashCode(this)}';
  final FocusNode _closeNode = FocusNode(debugLabel: 'trailer_close');
  final FocusNode _stageNode = FocusNode(debugLabel: 'trailer_stage');

  bool _resolving = true;
  bool _useWebView = false;
  bool _directStarted = false;
  String? _errorMessage;
  WebViewController? _webController;
  Timer? _startWatchdog;

  @override
  void initState() {
    super.initState();
    FloxNavShell.instance.pushFullScreenVideo();
    _player.errorMessage.addListener(_onPlayerError);
    _player.isPlaying.addListener(_onPlayingChanged);
    unawaited(_start());
  }

  @override
  void dispose() {
    FloxNavShell.instance.popFullScreenVideo();
    _startWatchdog?.cancel();
    _player.errorMessage.removeListener(_onPlayerError);
    _player.isPlaying.removeListener(_onPlayingChanged);
    if (_directStarted) {
      unawaited(_player.stop(ifOwnerId: _ownerId));
    }
    _closeNode.dispose();
    _stageNode.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (kIsWeb) {
      // Browsers cannot read googlevideo streams (CORS); use the embed.
      _enterWebViewFallback();
      return;
    }
    final url =
        await FloxTrailerService.instance.resolveDirectStreamUrl(widget.videoKey);
    if (!mounted) return;
    if (url == null) {
      _enterWebViewFallback();
      return;
    }
    setState(() => _resolving = false);
    _directStarted = true;
    final res = await _player.openStream(
      rawUrl: url,
      ownerId: _ownerId,
      isLive: false,
      headers: const {
        'User-Agent':
            'Mozilla/5.0 (Linux; Android 11; AFTMM) AppleWebKit/537.36 Chrome/120 Mobile Safari/537.36',
      },
    );
    if (!mounted) return;
    if (!res.opened) {
      _enterWebViewFallback();
      return;
    }
    _startWatchdog = Timer(const Duration(seconds: 14), () {
      if (mounted && !_useWebView && !_player.isPlaying.value) {
        _enterWebViewFallback();
      }
    });
  }

  void _onPlayingChanged() {
    if (_player.isPlaying.value) _startWatchdog?.cancel();
  }

  void _onPlayerError() {
    if (_player.errorMessage.value != null && _directStarted && !_useWebView) {
      _enterWebViewFallback();
    }
  }

  void _enterWebViewFallback() {
    if (!mounted || _useWebView) return;
    _startWatchdog?.cancel();
    if (_directStarted) {
      unawaited(_player.stop(ifOwnerId: _ownerId));
      _directStarted = false;
    }
    if (kIsWeb) {
      // Never launch an external app/tab for trailers; show inline message if
      // in-app Web video stream is unavailable due to browser CORS restrictions.
      setState(() {
        _resolving = false;
        _useWebView = false;
        _errorMessage =
            'Trailer stream could not be played in-app on Web. Try opening on Android / Fire TV for direct playback.';
      });
      return;
    }
    final embed = FloxTrailerService.embedUrl(widget.videoKey);
    final html = '<!DOCTYPE html><html><head>'
        '<meta name="viewport" content="width=device-width,initial-scale=1">'
        '<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}'
        'iframe{border:0;width:100%;height:100%}</style></head><body>'
        '<iframe src="$embed" allow="autoplay; encrypted-media; fullscreen" '
        'allowfullscreen></iframe></body></html>';
    try {
      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.black)
        ..loadHtmlString(html, baseUrl: 'https://www.youtube-nocookie.com');
      setState(() {
        _webController = controller;
        _useWebView = true;
        _resolving = false;
        _errorMessage = null;
      });
    } catch (e) {
      setState(() {
        _resolving = false;
        _useWebView = false;
        _errorMessage = 'Trailer could not be loaded in-app.';
      });
    }
  }

  void _togglePlay() {
    if (_player.isPlaying.value) {
      unawaited(_player.pause());
    } else {
      unawaited(_player.play());
    }
  }

  void _seekBy(int seconds) {
    final target = _player.position.value + Duration(seconds: seconds);
    final dur = _player.duration.value;
    var clamped = target < Duration.zero ? Duration.zero : target;
    if (dur > Duration.zero && clamped > dur) clamped = dur;
    unawaited(_player.seekTo(clamped));
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (_useWebView) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      _seekBy(-10);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _seekBy(10);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.mediaPlay ||
        key == LogicalKeyboardKey.mediaPause ||
        key == LogicalKeyboardKey.space) {
      _togglePlay();
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent &&
        isTvSelectKeyLocal(key) &&
        !_closeNode.hasFocus) {
      _togglePlay();
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent && key == LogicalKeyboardKey.arrowDown) {
      if (_closeNode.hasFocus) {
        _stageNode.requestFocus();
        return KeyEventResult.handled;
      }
    }
    if (event is KeyDownEvent && key == LogicalKeyboardKey.arrowUp) {
      if (!_closeNode.hasFocus) {
        _closeNode.requestFocus();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  static bool isTvSelectKeyLocal(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.select ||
      key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.numpadEnter ||
      key == LogicalKeyboardKey.gameButtonA;

  void _close() {
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          canRequestFocus: false,
          onKeyEvent: _onKey,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_errorMessage != null)
                Center(
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 460),
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: const Color(0xFF111622),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.videocam_off_rounded,
                          color: _accent,
                          size: 36,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _errorMessage!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: FloxTypography.bodyTitleSize,
                            fontWeight: FontWeight.w700,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else if (_useWebView && _webController != null)
                WebViewWidget(controller: _webController!)
              else
                Focus(
                  focusNode: _stageNode,
                  child: ExcludeFocus(
                    child: _player.buildVideoSurface(),
                  ),
                ),
              if (_resolving)
                const Center(
                  child: CircularProgressIndicator(color: _accent),
                ),
              if (!_useWebView)
                ValueListenableBuilder<bool>(
                  valueListenable: _player.isBuffering,
                  builder: (_, buffering, _) => buffering && !_resolving
                      ? const Center(
                          child: CircularProgressIndicator(color: _accent),
                        )
                      : const SizedBox.shrink(),
                ),
              Positioned(
                top: 18,
                left: 22,
                right: 22,
                child: Row(
                  children: [
                    Focus(
                      focusNode: _closeNode,
                      autofocus: true,
                      onKeyEvent: (node, event) {
                        if (event is KeyDownEvent &&
                            isTvSelectKeyLocal(event.logicalKey)) {
                          _close();
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: Builder(
                        builder: (ctx) {
                          final focused = Focus.of(ctx).hasFocus;
                          return GestureDetector(
                            onTap: _close,
                            child: AnimatedScale(
                              scale: focused ? 1.05 : 1.0,
                              duration: const Duration(milliseconds: 110),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 10),
                                decoration: BoxDecoration(
                                  color: const Color(0xEB141923),
                                  borderRadius: BorderRadius.circular(22),
                                  border: Border.all(
                                    color: focused ? _accent : Colors.white24,
                                    width: focused ? 2.5 : 1.5,
                                  ),
                                  boxShadow: focused
                                      ? [
                                          BoxShadow(
                                            color: _accent.withValues(alpha: 0.4),
                                            blurRadius: 14,
                                          ),
                                        ]
                                      : null,
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.close_rounded,
                                        color: Colors.white, size: 18),
                                    SizedBox(width: 8),
                                    Text(
                                      'Close Trailer',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                        fontSize: FloxTypography.bodyTitleSize,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontWeight: FontWeight.w700,
                          fontSize: FloxTypography.bodyTitleSize,
                          shadows: const [Shadow(blurRadius: 6)],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (!_useWebView)
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: 18,
                  child: ValueListenableBuilder<Duration>(
                    valueListenable: _player.position,
                    builder: (context, pos, _) {
                      return ValueListenableBuilder<Duration>(
                        valueListenable: _player.duration,
                        builder: (context, dur, _) {
                          if (dur <= Duration.zero) {
                            return const SizedBox.shrink();
                          }
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0E131F)
                                  .withValues(alpha: 0.88),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.14),
                              ),
                            ),
                            child: FloxSeekBar(
                              position: pos,
                              duration: dur,
                              accentColor: _accent,
                              onSeekCommit: (target) =>
                                  unawaited(_player.seekTo(target)),
                            ),
                          );
                        },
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
