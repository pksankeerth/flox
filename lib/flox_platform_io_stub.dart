import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';
import 'package:web/web.dart' as web;

void initWebSqliteDatabaseFactory() {
  databaseFactory = databaseFactoryFfiWeb;
}

http.Client createFloxHttpClient({
  Duration connectionTimeout = const Duration(seconds: 60),
  Future<String?> Function(String host)? dohHostResolver,
}) =>
    http.Client();

Future<String?> ensureLocalDohProxyStarted(
  Future<String?> Function(String host) dohHostResolver,
) async =>
    null;

Future<void> stopLocalDohProxy() async {}

bool isPrivateOrLanHost(String host) {
  final lower = host.trim().toLowerCase();
  return lower == 'localhost' ||
      lower == '::1' ||
      lower.startsWith('127.') ||
      lower.startsWith('10.') ||
      lower.startsWith('192.168.') ||
      lower.endsWith('.local') ||
      lower.endsWith('.lan');
}

Future<String?> registerLocalStreamRelay(
  String url,
  Map<String, String> headers, {
  Future<String?> Function(String host)? dohHostResolver,
}) async =>
    null;

void unregisterLocalStreamRelay(String? localRelayUrl) {}

bool _pointerInterceptorRegistered = false;
const String _pointerInterceptorViewType = 'flox-pointer-interceptor';

void _ensurePointerInterceptorRegistered() {
  if (_pointerInterceptorRegistered) return;
  _pointerInterceptorRegistered = true;
  ui_web.platformViewRegistry.registerViewFactory(
    _pointerInterceptorViewType,
    (int viewId) => web.HTMLDivElement()
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.backgroundColor = 'transparent'
      ..style.pointerEvents = 'auto',
  );
}

class FloxPointerInterceptor extends StatelessWidget {
  final Widget child;
  const FloxPointerInterceptor({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    _ensurePointerInterceptorRegistered();
    return Stack(
      alignment: Alignment.center,
      children: [
        const Positioned.fill(
          child: HtmlElementView(viewType: _pointerInterceptorViewType),
        ),
        child,
      ],
    );
  }
}

Future<void> saveGzipJsonCache(
  String pid,
  List<Map<String, dynamic>> rawMaps,
) async {}

Future<List<Map<String, dynamic>>> loadGzipJsonCache(String pid) async =>
    const <Map<String, dynamic>>[];

bool isIpLiteral(String host) => false;

Exception? mapNetworkException(Object error, String host) => null;

Future<List<int>?> readLocalFileBytes(String path) async => null;

Future<T> runInBackground<T>(Future<T> Function() fn) => fn();

bool localFileExistsSync(String path) => false;

Widget? buildLocalFileImage(
  String path, {
  BoxFit fit = BoxFit.cover,
  bool gaplessPlayback = true,
  ImageErrorWidgetBuilder? errorBuilder,
}) =>
    null;

List<({String path, String name})> listLocalFiles(
  List<String> dirs,
  List<String> extensions,
) =>
    const [];

Future<String?> readLocalTextFile(String path) async => null;

Future<String?> downloadStreamToApkFile({
  required String url,
  required String version,
  String? preferredDir,
  void Function(double fraction)? onProgress,
}) async =>
    null;

Future<void> clearWebCachesAndReload() async {
  try {
    web.window.dispatchEvent(web.CustomEvent('flox-web-hard-reload'));
    await Future<void>.delayed(const Duration(milliseconds: 600));
  } catch (_) {}
  try {
    web.window.location.reload();
  } catch (_) {}
}

Future<String?> downloadDesktopReleaseToDownloads({
  required String url,
  required String fileName,
  void Function(double fraction)? onProgress,
}) async =>
    null;

Future<bool> launchLocalInstallerFile(String filePath) async => false;

void downloadWebM3uPlaylist(String title, String url) {
  final safeTitle = title.trim().isEmpty ? 'OmiaTV Stream' : title.trim();
  final fileBase = safeTitle
      .replaceAll(RegExp(r'[^a-zA-Z0-9_\- ]+'), '')
      .trim()
      .replaceAll(RegExp(r'\s+'), '_');
  final fileName = '${fileBase.isEmpty ? 'flox_stream' : fileBase}.m3u';
  final m3u = '#EXTM3U\n#EXTINF:-1,$safeTitle\n$url\n';
  final blob = web.Blob(
    <JSAny>[m3u.toJS].toJS,
    web.BlobPropertyBag(type: 'audio/x-mpegurl'),
  );
  final objectUrl = web.URL.createObjectURL(blob);
  final anchor = web.HTMLAnchorElement()
    ..href = objectUrl
    ..setAttribute('download', fileName)
    ..style.display = 'none';
  web.document.body?.appendChild(anchor);
  anchor.click();
  anchor.remove();
  web.URL.revokeObjectURL(objectUrl);
}

int _webHlsViewSeq = 0;

class FloxWebStreamHandle {
  final String viewType;
  final web.HTMLVideoElement _video;
  final List<void Function()> _cleanups = [];
  bool _hlsActive = false;
  bool _disposed = false;

  void Function(bool playing)? onPlayingChanged;
  void Function(bool buffering)? onBufferingChanged;
  void Function(Duration position, Duration duration)? onProgressChanged;
  void Function(String errorMessage)? onError;
  void Function(List<Map<String, dynamic>> tracks)? onSubtitleTracksChanged;

  void _listen(
    web.EventTarget target,
    String type,
    void Function(web.Event event) handler,
  ) {
    final jsListener = handler.toJS;
    target.addEventListener(type, jsListener);
    _cleanups.add(() => target.removeEventListener(type, jsListener));
  }

  FloxWebStreamHandle._(this.viewType, this._video) {
    ui_web.platformViewRegistry.registerViewFactory(
      viewType,
      (int _) => _video,
    );
    _listen(_video, 'playing', (_) {
      if (_disposed) return;
      onBufferingChanged?.call(false);
      onPlayingChanged?.call(true);
    });
    _listen(_video, 'pause', (_) {
      if (_disposed) return;
      onPlayingChanged?.call(false);
    });
    _listen(_video, 'waiting', (_) {
      if (_disposed) return;
      onBufferingChanged?.call(true);
    });
    _listen(_video, 'canplay', (_) {
      if (_disposed) return;
      onBufferingChanged?.call(false);
    });
    _listen(_video, 'timeupdate', (_) {
      if (_disposed) return;
      final cur = _video.currentTime;
      final dur = _video.duration;
      final posDur = cur.isFinite && cur >= 0
          ? Duration(milliseconds: (cur * 1000).round())
          : Duration.zero;
      final totDur = dur.isFinite && dur > 0
          ? Duration(milliseconds: (dur * 1000).round())
          : Duration.zero;
      onProgressChanged?.call(posDur, totDur);
    });
    _listen(_video, 'error', (_) {
      if (_disposed || _hlsActive) return;
      onBufferingChanged?.call(false);
      onError?.call(_diagnoseWebStreamError(_video.src, 'MEDIA_ELEMENT_ERROR'));
    });
    _listen(web.window, 'flox-hls-state', (web.Event ev) {
      if (_disposed) return;
      try {
        final customEv = ev as web.CustomEvent;
        final dynamic raw = customEv.detail.dartify();
        if (raw == null) return;
        final Map<String, dynamic> data = raw is String
            ? Map<String, dynamic>.from(jsonDecode(raw) as Map)
            : Map<String, dynamic>.from(raw as Map);
        if (data['viewType'] != viewType) return;
        final t = (data['type'] ?? '').toString();
        if (t == 'buffering') {
          onBufferingChanged?.call(data['value'] == true);
        } else if (t == 'subtitleTracks') {
          final rawTracks = data['tracks'];
          if (rawTracks is List) {
            final parsedTracks = rawTracks
                .whereType<Map>()
                .map((m) => Map<String, dynamic>.from(m))
                .toList();
            onSubtitleTracksChanged?.call(parsedTracks);
          }
        } else if (t == 'error') {
          _hlsActive = false;
          onBufferingChanged?.call(false);
          final code = data['code'];
          final details = (data['details'] ?? 'manifestLoadError').toString();
          final detailMsg =
              code != null ? 'HTTP $code • $details' : details;
          onError?.call(
            _diagnoseWebStreamError((data['url'] ?? '').toString(), detailMsg),
          );
        }
      } catch (_) {}
    });
  }

  factory FloxWebStreamHandle.create() {
    final vt = 'flox-web-hls-${++_webHlsViewSeq}';
    final video = web.HTMLVideoElement()
      ..id = vt
      ..controls = false
      ..autoplay = false
      ..preload = 'auto'
      ..setAttribute('playsinline', 'true')
      ..setAttribute('webkit-playsinline', 'true')
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.backgroundColor = '#000000'
      ..style.objectFit = 'contain'
      ..style.pointerEvents = 'none';
    return FloxWebStreamHandle._(vt, video);
  }

  bool get isPlaying => !_video.paused && !_video.ended;

  String _diagnoseWebStreamError(String streamUrl, String detail) {
    final lower = streamUrl.trim().toLowerCase();
    final pageIsHttps = web.window.location.protocol.toLowerCase() == 'https:';
    if (pageIsHttps && lower.startsWith('http://')) {
      return 'Browser blocked insecure HTTP stream on HTTPS page. Copy stream URL to play externally.';
    }
    return 'Browser playback blocked (CORS policy or unsupported TS/codec stream: $detail).';
  }

  void _dispatchCmd(Map<String, dynamic> payload) {
    web.window.dispatchEvent(
      web.CustomEvent(
        'flox-hls-cmd',
        web.CustomEventInit(detail: jsonEncode(payload).toJS),
      ),
    );
  }

  void _destroyHls() {
    _hlsActive = false;
    _dispatchCmd({'viewType': viewType, 'action': 'destroy'});
  }

  void _safePlayVideo() {
    try {
      _video.play().toDart.catchError((_) => null);
    } catch (_) {}
  }

  Future<void> open(
    String streamUrl, {
    bool isLiveIptv = false,
    bool play = true,
  }) async {
    if (_disposed) return;
    _destroyHls();

    final cleanUrl = streamUrl.trim();
    final uri = Uri.tryParse(cleanUrl);
    final innerUrl = (uri?.queryParameters['url'] ?? cleanUrl).toLowerCase();
    final lower = cleanUrl.toLowerCase();
    final probe = '$lower $innerUrl';

    final isHls = probe.contains('.m3u8') ||
        probe.contains('output=m3u8') ||
        probe.contains('type=m3u8');
    final isNativeVod = probe.contains('.mp4') ||
        probe.contains('.webm') ||
        probe.contains('.m4v') ||
        probe.contains('.ogg');
    final isMpegTs = !isHls &&
        !isNativeVod &&
        (probe.contains('.ts') ||
            probe.contains('output=ts') ||
            probe.contains('type=ts') ||
            isLiveIptv);

    final engine = isHls
        ? 'hls'
        : (isMpegTs ? 'mpegts' : 'native');

    _hlsActive = isHls || isMpegTs;
    onBufferingChanged?.call(true);
    _dispatchCmd({
      'viewType': viewType,
      'action': 'open',
      'url': cleanUrl,
      'engine': engine,
      'isHls': isHls,
      'isLive': isLiveIptv,
      'play': play,
    });
  }

  void play() => _safePlayVideo();

  void pause() {
    try {
      _video.pause();
    } catch (_) {}
  }

  void seek(Duration target) {
    try {
      _video.currentTime = target.inMilliseconds / 1000.0;
    } catch (_) {}
  }

  void setVolume(double percent) {
    try {
      _video.volume = (percent / 100.0).clamp(0.0, 1.0);
    } catch (_) {}
  }

  void setMuted(bool muted) {
    try {
      _video.muted = muted;
    } catch (_) {}
  }

  void setPlaybackSpeed(double speed) {
    try {
      _video.playbackRate = speed.clamp(0.25, 4.0);
    } catch (_) {}
  }

  void selectSubtitleTrack(int trackIndex) {
    if (_disposed) return;
    _dispatchCmd({
      'viewType': viewType,
      'action': 'selectSubtitleTrack',
      'trackIndex': trackIndex,
    });
  }

  void setBoxFit(BoxFit fit) {
    _video.style.objectFit = switch (fit) {
      BoxFit.cover => 'cover',
      BoxFit.fill || BoxFit.fitWidth => 'fill',
      _ => 'contain',
    };
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final cleanup in _cleanups) {
      cleanup();
    }
    _cleanups.clear();
    _destroyHls();
    try {
      _video.pause();
      _video.removeAttribute('src');
      _video.load();
    } catch (_) {}
  }
}

FloxWebStreamHandle? createWebHlsStreamHandle() => FloxWebStreamHandle.create();

Widget buildWebHlsVideoWidget(
  FloxWebStreamHandle handle, {
  BoxFit fit = BoxFit.contain,
}) {
  handle.setBoxFit(fit);
  return HtmlElementView(viewType: handle.viewType);
}

Future<void> writePersistentAppConfigFile(
  String fileName,
  String content,
) async {
  try {
    web.window.localStorage.setItem('flox_persistent_$fileName', content);
  } catch (_) {}
}

Future<String?> readPersistentAppConfigFile(String fileName) async {
  try {
    final raw = web.window.localStorage.getItem('flox_persistent_$fileName');
    if (raw == null || raw.trim().isEmpty) return null;
    return raw;
  } catch (_) {
    return null;
  }
}

Future<void> writeExternalConnectionsBackup(String content) async {
  try {
    web.window.localStorage.setItem('flox_connections_backup_v1', content);
  } catch (_) {}
}

Future<String?> readExternalConnectionsBackup() async {
  try {
    final raw = web.window.localStorage.getItem('flox_connections_backup_v1');
    if (raw == null || raw.trim().isEmpty) return null;
    return raw;
  } catch (_) {
    return null;
  }
}

void exitFloxApp() {}

class FloxHttpProbeCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _cancelled;

  void addListener(void Function() listener) {
    if (_cancelled) {
      listener();
    } else {
      _listeners.add(listener);
    }
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final fn in List<void Function()>.from(_listeners)) {
      try {
        fn();
      } catch (_) {}
    }
    _listeners.clear();
  }
}

Future<bool> probePlayableStreamUrl(
  String rawUrl, {
  Map<String, String>? headers,
  Duration timeout = const Duration(milliseconds: 2800),
  FloxHttpProbeCancelToken? cancelToken,
}) async {
  final trimmed = rawUrl.trim();
  if (trimmed.isEmpty ||
      trimmed.startsWith('magnet:') ||
      !trimmed.startsWith('http') ||
      trimmed.contains('ForBiggerBlazes.mp4')) {
    return false;
  }
  final uri = Uri.tryParse(trimmed);
  if (uri == null || uri.host.isEmpty) return false;
  if (cancelToken?.isCancelled == true) return false;

  final client = http.Client();
  cancelToken?.addListener(() {
    try {
      client.close();
    } catch (_) {}
  });

  try {
    final headReq = http.Request('HEAD', uri);
    if (headers != null && headers.isNotEmpty) {
      headReq.headers.addAll(headers);
    }
    final headRes = await client.send(headReq).timeout(timeout);
    await headRes.stream.drain<void>();
    if (headRes.statusCode == 200 ||
        headRes.statusCode == 206 ||
        headRes.statusCode == 302) {
      final ct = (headRes.headers['content-type'] ?? '').toLowerCase();
      if (ct.contains('text/html') && !trimmed.toLowerCase().endsWith('.m3u8')) {
        return false;
      }
      return true;
    }
    if (headRes.statusCode == 405 ||
        headRes.statusCode == 403 ||
        headRes.statusCode == 401 ||
        headRes.statusCode == 501 ||
        headRes.statusCode == 400) {
      final getReq = http.Request('GET', uri);
      if (headers != null && headers.isNotEmpty) {
        getReq.headers.addAll(headers);
      }
      getReq.headers['Range'] = 'bytes=0-1';
      final getRes = await client.send(getReq).timeout(timeout);
      await getRes.stream.drain<void>();
      if (getRes.statusCode == 200 ||
          getRes.statusCode == 206 ||
          getRes.statusCode == 302) {
        final ct = (getRes.headers['content-type'] ?? '').toLowerCase();
        if (ct.contains('text/html') &&
            !trimmed.toLowerCase().endsWith('.m3u8')) {
          return false;
        }
        return true;
      }
    }
  } catch (_) {
  } finally {
    client.close();
  }
  return false;
}
