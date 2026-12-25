import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'flox_media_engine.dart';
import 'flox_typography.dart';
import 'services/flox_nav_shell.dart';
import 'services/trailer_service.dart';
import 'services/trailer_webview_config.dart';
import 'tv_focus.dart';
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
    bool muted = false,
  }) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    final previousFocus = FocusManager.instance.primaryFocus;

    String? key = (knownYoutubeId != null && knownYoutubeId.trim().isNotEmpty)
        ? knownYoutubeId.trim()
        : FloxTrailerService.instance
            .peekCachedKey(mediaId: mediaId, isTv: isTv);
    key ??= await FloxTrailerService.instance.resolveTrailerKey(
      mediaId: mediaId,
      isTv: isTv,
      knownYoutubeId: knownYoutubeId,
    );
    if (key == null || key.isEmpty) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            duration: Duration(seconds: 2),
            backgroundColor: Color(0xEB141923),
            content: Text(
              'No trailer available',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
            ),
          ),
        );
      return;
    }

    final resolvedKey = key;
    await navigator.push(
      MaterialPageRoute(
        builder: (_) => FloxTrailerPlayerScreen(
          videoKey: resolvedKey,
          title: title,
          muted: muted,
        ),
      ),
    );

    // Restore focus cleanly back to the triggering button on Details/Home.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (previousFocus != null &&
          previousFocus.context != null &&
          previousFocus.canRequestFocus) {
        previousFocus.requestFocus();
      }
    });
  }
}

/// Full-screen, D-pad friendly in-app trailer player.
/// Direct stream playback first (Media3 via [FloxPlayerService]); automatic
/// fallback to an embedded youtube-nocookie WebView.
class FloxTrailerPlayerScreen extends StatefulWidget {
  final String videoKey;
  final String title;
  final bool muted;

  const FloxTrailerPlayerScreen({
    super.key,
    required this.videoKey,
    required this.title,
    this.muted = false,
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
  bool _isClosing = false;
  String? _errorMessage;
  WebViewController? _webController;
  Timer? _startWatchdog;

  @override
  void initState() {
    super.initState();
    FloxNavShell.instance.pushFullScreenVideo();
    _player.errorMessage.addListener(_onPlayerError);
    _player.isPlaying.addListener(_onPlayingChanged);
    if (!kIsWeb &&
        FloxTrailerService.instance.peekCachedDirectStreamUrl(
              widget.videoKey,
              allowVideoOnly: widget.muted,
            ) !=
            null) {
      _resolving = false;
    }
    unawaited(_start());
  }

  @override
  void dispose() {
    FloxNavShell.instance.popFullScreenVideo();
    _startWatchdog?.cancel();
    _player.errorMessage.removeListener(_onPlayerError);
    _player.isPlaying.removeListener(_onPlayingChanged);
    _stopWebViewMedia();
    if (_directStarted) {
      unawaited(_player.stop(ifOwnerId: _ownerId));
    }
    _closeNode.dispose();
    _stageNode.dispose();
    super.dispose();
  }

  void _stopWebViewMedia() {
    final wc = _webController;
    if (wc == null) return;
    try {
      unawaited(wc.runJavaScript(
        'try{var f=document.getElementById("yt");if(f&&f.contentWindow){f.contentWindow.postMessage(\'{"event":"command","func":"stopVideo","args":""}\',"*");}}catch(_){}',
      ));
      unawaited(wc.loadHtmlString('<html><body style="background:#000"></body></html>'));
    } catch (_) {}
  }

  Future<void> _start() async {
    if (kIsWeb) {
      // Browsers cannot read googlevideo streams (CORS); use the embed path.
      _enterWebViewFallback();
      return;
    }
    final cachedUrl = FloxTrailerService.instance.peekCachedDirectStreamUrl(
      widget.videoKey,
      allowVideoOnly: widget.muted,
    );
    final url = cachedUrl ??
        await FloxTrailerService.instance.resolveDirectStreamUrl(
          widget.videoKey,
          timeout: const Duration(seconds: 5),
          allowVideoOnly: widget.muted,
        );
    if (!mounted || _isClosing) return;
    if (url == null) {
      _enterWebViewFallback();
      return;
    }
    if (_resolving) {
      setState(() => _resolving = false);
    }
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
    if (!mounted || _isClosing) return;
    if (!res.opened) {
      _enterWebViewFallback();
      return;
    }
    _startWatchdog = Timer(const Duration(seconds: 6), () {
      if (mounted && !_isClosing && !_useWebView && !_player.isPlaying.value) {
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
    if (!mounted || _isClosing || _useWebView) return;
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
    final html = FloxTrailerService.buildEmbedHtml(
      widget.videoKey,
      muted: widget.muted,
    );
    unawaited(_setupAndShowWebView(html));
  }

  Future<void> _setupAndShowWebView(String html) async {
    try {
      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.black)
        ..setNavigationDelegate(
          NavigationDelegate(
            onNavigationRequest: (NavigationRequest request) {
              final lower = request.url.trim().toLowerCase();
              if (lower == 'about:blank' ||
                  lower.startsWith('data:') ||
                  lower.startsWith('https://www.youtube-nocookie.com/embed/') ||
                  lower.startsWith('https://www.youtube.com/embed/')) {
                return NavigationDecision.navigate;
              }
              // Keep trailer playback strictly inside OmiaTV.
              return NavigationDecision.prevent;
            },
          ),
        );
      await configureTrailerWebViewAutoplay(controller);
      if (!mounted || _isClosing) return;
      await controller.loadHtmlString(
        html,
        baseUrl: 'https://www.youtube-nocookie.com',
      );
      if (!mounted || _isClosing) return;
      setState(() {
        _webController = controller;
        _useWebView = true;
        _resolving = false;
        _errorMessage = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isClosing && _closeNode.canRequestFocus) {
          _closeNode.requestFocus();
        }
      });
    } catch (_) {
      if (!mounted || _isClosing) return;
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
    if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
      _close();
      return KeyEventResult.handled;
    }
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
        isTvSelectKey(key) &&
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

  void _close() {
    if (_isClosing || !mounted) return;
    _isClosing = true;
    _startWatchdog?.cancel();
    _stopWebViewMedia();
    if (_directStarted) {
      unawaited(_player.stop(ifOwnerId: _ownerId));
      _directStarted = false;
    }
    Navigator.of(context).pop();
  }

  Widget _buildCloseBar({bool withScrim = false}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      decoration: withScrim
          ? BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.78),
                  Colors.black.withValues(alpha: 0.0),
                ],
              ),
            )
          : const BoxDecoration(
              color: Color(0xFF090C12),
              border: Border(
                bottom: BorderSide(color: Colors.white12, width: 1),
              ),
            ),
      child: Row(
        children: [
          Focus(
            focusNode: _closeNode,
            autofocus: true,
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
                _close();
                return KeyEventResult.handled;
              }
              if (event is KeyDownEvent && isTvSelectKey(event.logicalKey)) {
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
                        horizontal: 16,
                        vertical: 9,
                      ),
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
                color: Colors.white.withValues(alpha: 0.92),
                fontWeight: FontWeight.w700,
                fontSize: FloxTypography.bodyTitleSize,
                shadows: withScrim ? const [Shadow(blurRadius: 6)] : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final useHeaderBar = _useWebView && _webController != null;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          canRequestFocus: false,
          onKeyEvent: _onKey,
          child: useHeaderBar
              ? SafeArea(
                  bottom: false,
                  child: Column(
                    children: [
                      _buildCloseBar(withScrim: false),
                      Expanded(
                        child: WebViewWidget(controller: _webController!),
                      ),
                    ],
                  ),
                )
              : Stack(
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
                    ValueListenableBuilder<bool>(
                      valueListenable: _player.isBuffering,
                      builder: (_, buffering, _) => buffering && !_resolving
                          ? const Center(
                              child: CircularProgressIndicator(color: _accent),
                            )
                          : const SizedBox.shrink(),
                    ),
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: SafeArea(
                        bottom: false,
                        child: _buildCloseBar(withScrim: true),
                      ),
                    ),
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
