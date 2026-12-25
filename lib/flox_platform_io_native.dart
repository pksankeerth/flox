import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

Future<ConnectionTask<Socket>> _startDohAwareConnection(
  Uri uri, {
  Future<String?> Function(String host)? dohHostResolver,
  bool allowBadCert = true,
}) async {
  final targetHost = uri.host;
  final isHttps = uri.scheme.toLowerCase() == 'https';
  final targetPort = uri.hasPort ? uri.port : (isHttps ? 443 : 80);

  Object connectTarget = targetHost;
  if (dohHostResolver != null &&
      targetHost.isNotEmpty &&
      !isIpLiteral(targetHost) &&
      !isPrivateOrLanHost(targetHost)) {
    try {
      final resolvedIp = await dohHostResolver(targetHost);
      if (resolvedIp != null && resolvedIp.isNotEmpty) {
        final addr = InternetAddress.tryParse(resolvedIp);
        if (addr != null) {
          connectTarget = addr;
        }
      }
    } catch (_) {}
  }

  final tcpTask = await Socket.startConnect(connectTarget, targetPort);
  if (!isHttps) {
    return tcpTask;
  }
  // Upgrade raw TCP socket to TLS with original SNI hostname; otherwise Dart
  // writes plaintext HTTP onto port 443 (causing HTTP 400 on HTTPS endpoints).
  final secureFuture = tcpTask.socket.then(
    (rawSocket) => SecureSocket.secure(
      rawSocket,
      host: targetHost,
      onBadCertificate: allowBadCert ? (_) => true : null,
    ),
  );
  return ConnectionTask.fromSocket(secureFuture, tcpTask.cancel);
}

http.Client createFloxHttpClient({
  Duration connectionTimeout = const Duration(seconds: 60),
  Future<String?> Function(String host)? dohHostResolver,
}) {
  final ioClient = HttpClient()
    ..connectionTimeout = connectionTimeout
    ..idleTimeout = const Duration(seconds: 30)
    ..userAgent = 'VLC/3.0.20 LibVLC/3.0.20'
    ..badCertificateCallback = (X509Certificate cert, String host, int port) {
      return true;
    };
  if (dohHostResolver != null) {
    ioClient.connectionFactory =
        (Uri uri, String? proxyHost, int? proxyPort) => _startDohAwareConnection(
              uri,
              dohHostResolver: dohHostResolver,
              allowBadCert: true,
            );
  }
  return IOClient(ioClient);
}

HttpServer? _localDohProxyServer;
Future<String?>? _localDohProxyStartFuture;
Future<String?> Function(String host)? _activeProxyDohResolver;
int _relaySeq = 0;
final Map<String, ({Uri uri, Map<String, String> headers})> _streamRelayRegistry =
    {};

Future<String?> ensureLocalDohProxyStarted(
  Future<String?> Function(String host) dohHostResolver,
) {
  _activeProxyDohResolver = dohHostResolver;
  if (_localDohProxyServer != null) {
    return Future<String?>.value(
      'http://127.0.0.1:${_localDohProxyServer!.port}',
    );
  }
  if (_localDohProxyStartFuture != null) {
    return _localDohProxyStartFuture!;
  }
  final future = _startLocalDohProxyImpl().whenComplete(() {
    _localDohProxyStartFuture = null;
  });
  _localDohProxyStartFuture = future;
  return future;
}

Future<String?> _ensureRelayServerStarted() {
  if (_localDohProxyServer != null) {
    return Future<String?>.value(
      'http://127.0.0.1:${_localDohProxyServer!.port}',
    );
  }
  if (_localDohProxyStartFuture != null) {
    return _localDohProxyStartFuture!;
  }
  final future = _startLocalDohProxyImpl().whenComplete(() {
    _localDohProxyStartFuture = null;
  });
  _localDohProxyStartFuture = future;
  return future;
}

Future<String?> registerLocalStreamRelay(
  String url,
  Map<String, String> headers, {
  Future<String?> Function(String host)? dohHostResolver,
}) async {
  final parsed = Uri.tryParse(url.trim());
  if (parsed == null || !parsed.hasScheme) return null;
  if (dohHostResolver != null) {
    _activeProxyDohResolver = dohHostResolver;
  }
  final base = await _ensureRelayServerStarted();
  if (base == null) return null;
  final token = 'r${++_relaySeq}';
  _streamRelayRegistry[token] = (
    uri: parsed,
    headers: Map<String, String>.from(headers),
  );
  if (_streamRelayRegistry.length > 24) {
    final oldestKey = _streamRelayRegistry.keys.first;
    if (oldestKey != token) _streamRelayRegistry.remove(oldestKey);
  }
  final lastSeg = parsed.pathSegments.isNotEmpty
      ? parsed.pathSegments.last.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')
      : 'stream.mkv';
  final fileName = lastSeg.isEmpty ? 'stream.mkv' : lastSeg;
  return '$base/__flox_relay/$token/$fileName';
}

void unregisterLocalStreamRelay(String? localRelayUrl) {
  if (localRelayUrl == null || localRelayUrl.isEmpty) return;
  final uri = Uri.tryParse(localRelayUrl);
  if (uri == null) return;
  final segs = uri.pathSegments;
  if (segs.length >= 2 && segs[0] == '__flox_relay') {
    _streamRelayRegistry.remove(segs[1]);
  }
}

Future<void> stopLocalDohProxy() async {
  _activeProxyDohResolver = null;
  _streamRelayRegistry.clear();
  final srv = _localDohProxyServer;
  _localDohProxyServer = null;
  if (srv != null) {
    try {
      await srv.close(force: true);
    } catch (_) {}
  }
}

Future<String?> _startLocalDohProxyImpl() async {
  try {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _localDohProxyServer = server;
    unawaited(_serveLocalDohProxy(server));
    return 'http://127.0.0.1:${server.port}';
  } catch (_) {
    return null;
  }
}

Future<void> _serveLocalDohProxy(HttpServer server) async {
  final ioClient = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..idleTimeout = const Duration(seconds: 30)
    ..autoUncompress = false
    ..userAgent = 'VLC/3.0.20 LibVLC/3.0.20'
    ..badCertificateCallback = (_, __, ___) => true;
  ioClient.connectionFactory =
      (Uri uri, String? proxyHost, int? proxyPort) => _startDohAwareConnection(
            uri,
            dohHostResolver: _activeProxyDohResolver,
            allowBadCert: true,
          );

  await for (final req in server) {
    unawaited(_handleProxyRequest(req, ioClient));
  }
  ioClient.close(force: true);
}

Future<void> _handleRelayRequest(
  HttpRequest req,
  HttpClient upstreamClient,
  String token,
) async {
  final reg = _streamRelayRegistry[token];
  if (reg == null) {
    req.response.statusCode = HttpStatus.notFound;
    await req.response.close();
    return;
  }
  try {
    var currentUri = reg.uri;
    HttpClientResponse? upRes;
    for (int hop = 0; hop < 5; hop++) {
      final upReq = await upstreamClient.openUrl(req.method, currentUri);
      upReq.followRedirects = false;
      reg.headers.forEach((k, v) {
        final lower = k.toLowerCase();
        if (lower == 'host' && hop > 0) return;
        upReq.headers.set(k, v);
      });
      final rangeVal = req.headers.value(HttpHeaders.rangeHeader);
      if (rangeVal != null && rangeVal.isNotEmpty) {
        upReq.headers.set(HttpHeaders.rangeHeader, rangeVal);
      }
      final ifRangeVal = req.headers.value(HttpHeaders.ifRangeHeader);
      if (ifRangeVal != null && ifRangeVal.isNotEmpty) {
        upReq.headers.set(HttpHeaders.ifRangeHeader, ifRangeVal);
      }
      final res = await upReq.close();
      final code = res.statusCode;
      if (code == 301 ||
          code == 302 ||
          code == 303 ||
          code == 307 ||
          code == 308) {
        final loc = res.headers.value(HttpHeaders.locationHeader)?.trim() ?? '';
        await res.drain<void>().catchError((_) {});
        if (loc.isEmpty) {
          upRes = res;
          break;
        }
        currentUri = currentUri.resolve(loc);
        continue;
      }
      upRes = res;
      break;
    }
    if (upRes == null) {
      req.response.statusCode = HttpStatus.badGateway;
      await req.response.close();
      return;
    }
    req.response.statusCode = upRes.statusCode;
    req.response.bufferOutput = false;
    final ct = upRes.headers.value(HttpHeaders.contentTypeHeader) ?? '';
    final isPlaylist = ct.toLowerCase().contains('mpegurl') ||
        currentUri.path.toLowerCase().endsWith('.m3u8');
    upRes.headers.forEach((name, values) {
      final lower = name.toLowerCase();
      if (lower == 'transfer-encoding' ||
          lower == 'connection' ||
          (isPlaylist && lower == 'content-length')) {
        return;
      }
      for (final v in values) {
        req.response.headers.add(name, v);
      }
    });
    if (req.method.toUpperCase() == 'HEAD') {
      await upRes.drain<void>().catchError((_) {});
      await req.response.close();
      return;
    }
    if (isPlaylist) {
      final rawBytes = await upRes.fold<List<int>>(
        <int>[],
        (prev, chunk) => prev..addAll(chunk),
      );
      final text = utf8.decode(rawBytes, allowMalformed: true);
      final rewrittenLines = text.split('\n').map((line) {
        final t = line.trim();
        if (t.isEmpty || t.startsWith('#')) return line;
        return currentUri.resolve(t).toString();
      }).join('\n');
      final encoded = utf8.encode(rewrittenLines);
      req.response.headers.set(HttpHeaders.contentLengthHeader, encoded.length);
      req.response.add(encoded);
      await req.response.close();
      return;
    }
    await req.response.addStream(upRes);
    await req.response.close();
  } catch (_) {
    try {
      req.response.statusCode = HttpStatus.badGateway;
      await req.response.close();
    } catch (_) {}
  }
}

Future<void> _handleProxyRequest(
  HttpRequest req,
  HttpClient upstreamClient,
) async {
  try {
    final segs = req.uri.pathSegments;
    if (segs.length >= 2 && segs[0] == '__flox_relay') {
      await _handleRelayRequest(req, upstreamClient, segs[1]);
      return;
    }
    if (req.method.toUpperCase() == 'CONNECT') {
      final authority = req.uri.path.isNotEmpty ? req.uri.path : req.uri.toString();
      final parts = authority.split(':');
      final host = parts.first.trim();
      final port = parts.length > 1 ? (int.tryParse(parts.last) ?? 443) : 443;
      if (host.isEmpty) {
        req.response.statusCode = HttpStatus.badRequest;
        await req.response.close();
        return;
      }
      dynamic target = host;
      final resolver = _activeProxyDohResolver;
      if (resolver != null &&
          !isIpLiteral(host) &&
          !isPrivateOrLanHost(host)) {
        final ip = await resolver(host);
        final addr = ip != null ? InternetAddress.tryParse(ip) : null;
        if (addr != null) target = addr;
      }
      final upstream = await Socket.connect(
        target,
        port,
        timeout: const Duration(seconds: 12),
      );
      final clientSocket = await req.response.detachSocket(writeHeaders: false);
      clientSocket.add(
        utf8.encode('HTTP/1.1 200 Connection Established\r\n\r\n'),
      );
      unawaited(
        clientSocket.addStream(upstream).then((_) {
          clientSocket.close();
        }).catchError((_) {
          clientSocket.destroy();
          upstream.destroy();
        }),
      );
      unawaited(
        upstream.addStream(clientSocket).then((_) {
          upstream.close();
        }).catchError((_) {
          upstream.destroy();
          clientSocket.destroy();
        }),
      );
      return;
    }

    var targetUri = req.requestedUri;
    if (!targetUri.hasScheme || targetUri.host.isEmpty) {
      final hostHeader = req.headers.value(HttpHeaders.hostHeader) ?? '';
      if (hostHeader.isNotEmpty) {
        targetUri = Uri.parse('http://$hostHeader${req.uri}');
      }
    }
    final upReq = await upstreamClient.openUrl(req.method, targetUri);
    upReq.followRedirects = false;
    req.headers.forEach((name, values) {
      final lower = name.toLowerCase();
      if (lower == 'proxy-connection' ||
          lower == 'proxy-authorization' ||
          lower == 'connection' ||
          lower == 'keep-alive' ||
          lower == 'transfer-encoding' ||
          lower == 'content-length') {
        return;
      }
      for (final v in values) {
        upReq.headers.add(name, v);
      }
    });
    if (req.contentLength > 0) {
      await upReq.addStream(req);
    }
    final upRes = await upReq.close();
    req.response.statusCode = upRes.statusCode;
    upRes.headers.forEach((name, values) {
      final lower = name.toLowerCase();
      if (lower == 'transfer-encoding' || lower == 'connection') return;
      for (final v in values) {
        req.response.headers.add(name, v);
      }
    });
    await req.response.addStream(upRes);
    await req.response.close();
  } catch (_) {
    try {
      req.response.statusCode = HttpStatus.badGateway;
      await req.response.close();
    } catch (_) {}
  }
}

class FloxPointerInterceptor extends StatelessWidget {
  final Widget child;
  const FloxPointerInterceptor({super.key, required this.child});

  @override
  Widget build(BuildContext context) => child;
}

Future<void> saveGzipJsonCache(
  String pid,
  List<Map<String, dynamic>> rawMaps,
) async {
  try {
    final path = '${Directory.systemTemp.path}/flox_iptv_cache_$pid.json.gz';
    await Isolate.run(() {
      final tmpFile = File('$path.tmp');
      final sink = gzip.encoder.startChunkedConversion(
        _FileByteSink(tmpFile.openSync(mode: FileMode.write)),
      );
      for (int i = 0; i < rawMaps.length; i += 400) {
        final end = (i + 400 < rawMaps.length) ? i + 400 : rawMaps.length;
        final buf = StringBuffer();
        for (int j = i; j < end; j++) {
          buf.writeln(jsonEncode(rawMaps[j]));
        }
        sink.add(utf8.encode(buf.toString()));
      }
      sink.close();
      tmpFile.renameSync(path);
    });
  } catch (_) {}
}

class _FileByteSink implements Sink<List<int>> {
  final RandomAccessFile _raf;
  _FileByteSink(this._raf);

  @override
  void add(List<int> data) {
    if (data.isNotEmpty) {
      _raf.writeFromSync(data);
    }
  }

  @override
  void close() {
    _raf.flushSync();
    _raf.closeSync();
  }
}

Future<List<Map<String, dynamic>>> loadGzipJsonCache(String pid) async {
  try {
    final file =
        File('${Directory.systemTemp.path}/flox_iptv_cache_$pid.json.gz');
    if (!await file.exists()) return const <Map<String, dynamic>>[];
    return await Isolate.run(() async {
      final out = <Map<String, dynamic>>[];
      final lines = file
          .openRead()
          .transform(gzip.decoder)
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter());
      await for (final rawLine in lines) {
        final line = rawLine.trim();
        if (line.isEmpty) continue;
        if (line.startsWith('[')) {
          final decoded = jsonDecode(line);
          if (decoded is List) {
            for (final item in decoded) {
              if (item is Map) out.add(Map<String, dynamic>.from(item));
            }
          }
          break;
        }
        final decoded = jsonDecode(line);
        if (decoded is Map) {
          out.add(Map<String, dynamic>.from(decoded));
        }
      }
      return out;
    });
  } catch (_) {
    return const <Map<String, dynamic>>[];
  }
}

bool isIpLiteral(String host) => InternetAddress.tryParse(host) != null;

bool isPrivateOrLanHost(String host) {
  final lower = host.trim().toLowerCase();
  if (lower.isEmpty) return false;
  if (lower == 'localhost' ||
      lower == '::1' ||
      lower.endsWith('.local') ||
      lower.endsWith('.lan') ||
      lower.endsWith('.home.arpa') ||
      lower.endsWith('.internal')) {
    return true;
  }
  final addr = InternetAddress.tryParse(lower);
  if (addr == null) return false;
  if (addr.isLoopback || addr.isLinkLocal) return true;
  if (addr.type == InternetAddressType.IPv4) {
    final b = addr.rawAddress;
    if (b.length == 4) {
      if (b[0] == 10) return true; // 10.0.0.0/8
      if (b[0] == 127) return true; // 127.0.0.0/8
      if (b[0] == 192 && b[1] == 168) return true; // 192.168.0.0/16
      if (b[0] == 172 && b[1] >= 16 && b[1] <= 31) return true; // 172.16.0.0/12
      if (b[0] == 169 && b[1] == 254) return true; // 169.254.0.0/16
      if (b[0] == 0) return true;
    }
  } else if (addr.type == InternetAddressType.IPv6) {
    final b = addr.rawAddress;
    if (b.isNotEmpty) {
      if ((b[0] & 0xfe) == 0xfc) return true; // fc00::/7
      if (b[0] == 0xfe && (b[1] & 0xc0) == 0x80) return true; // fe80::/10
    }
  }
  return false;
}

Exception? mapNetworkException(Object error, String host) {
  if (error is SocketException) {
    return Exception('SocketException ($host): ${error.message}');
  }
  if (error is HandshakeException) {
    return Exception('HandshakeException ($host): ${error.message}');
  }
  return null;
}

Future<List<int>?> readLocalFileBytes(String path) async {
  final file = File(path);
  if (await file.exists()) {
    return await file.readAsBytes();
  }
  return null;
}

Future<T> runInBackground<T>(Future<T> Function() fn) => Isolate.run(fn);

bool localFileExistsSync(String path) {
  try {
    return File(path).existsSync();
  } catch (_) {
    return false;
  }
}

Widget? buildLocalFileImage(
  String path, {
  BoxFit fit = BoxFit.cover,
  bool gaplessPlayback = true,
  ImageErrorWidgetBuilder? errorBuilder,
}) {
  return Image.file(
    File(path),
    fit: fit,
    gaplessPlayback: gaplessPlayback,
    errorBuilder: errorBuilder,
  );
}

List<({String path, String name})> listLocalFiles(
  List<String> dirs,
  List<String> extensions,
) {
  final out = <({String path, String name})>[];
  for (final dirPath in dirs) {
    try {
      final dir = Directory(dirPath);
      if (!dir.existsSync()) continue;
      for (final entity in dir.listSync()) {
        if (entity is File) {
          final lower = entity.path.toLowerCase();
          if (extensions.any(lower.endsWith)) {
            out.add((
              path: entity.path,
              name: entity.path.split(RegExp(r'[/\\]')).last,
            ));
          }
        }
      }
    } catch (_) {}
  }
  return out;
}

Future<String?> readLocalTextFile(String path) async {
  try {
    final f = File(path);
    if (await f.exists()) {
      return await f.readAsString();
    }
  } catch (_) {}
  return null;
}

Future<String?> downloadStreamToApkFile({
  required String url,
  required String version,
  String? preferredDir,
  void Function(double fraction)? onProgress,
}) async {
  final client = createFloxHttpClient(connectionTimeout: const Duration(seconds: 15));
  IOSink? sink;
  try {
    final dirPath = (preferredDir != null && preferredDir.isNotEmpty)
        ? preferredDir
        : Directory.systemTemp.path;
    final outFile = File('$dirPath/flox_update_$version.apk');
    final parsed = Uri.parse(url.trim());
    final cleanUri = parsed.userInfo.isNotEmpty
        ? parsed.replace(userInfo: '')
        : parsed;
    final req = http.Request('GET', cleanUri);
    req.headers['User-Agent'] = 'VLC/3.0.20 LibVLC/3.0.20';
    req.headers['Accept'] = '*/*';
    if (parsed.userInfo.isNotEmpty) {
      req.headers['Authorization'] =
          'Basic ${base64Encode(utf8.encode(parsed.userInfo))}';
    }
    final streamed = await client.send(req).timeout(const Duration(seconds: 15));
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw Exception('HTTP ${streamed.statusCode}');
    }
    final total = streamed.contentLength ?? 0;
    int received = 0;
    sink = outFile.openWrite();
    await for (final chunk
        in streamed.stream.timeout(const Duration(seconds: 20))) {
      sink.add(chunk);
      received += chunk.length;
      if (total > 0) {
        onProgress?.call((received / total).clamp(0.0, 1.0));
      }
    }
    await sink.flush();
    await sink.close();
    sink = null;
    return outFile.path;
  } finally {
    try {
      await sink?.close();
    } catch (_) {}
    client.close();
  }
}

Future<void> clearWebCachesAndReload() async {}

Future<String?> downloadDesktopReleaseToDownloads({
  required String url,
  required String fileName,
  void Function(double fraction)? onProgress,
}) async {
  final client = createFloxHttpClient(connectionTimeout: const Duration(seconds: 20));
  IOSink? sink;
  try {
    String? downloadsDir;
    if (Platform.isWindows) {
      final home = Platform.environment['USERPROFILE'] ?? '';
      if (home.isNotEmpty) {
        final candidate = Directory('$home\\Downloads');
        if (await candidate.exists()) {
          downloadsDir = candidate.path;
        }
      }
    } else {
      final home = Platform.environment['HOME'] ?? '';
      if (home.isNotEmpty) {
        final candidate = Directory('$home/Downloads');
        if (await candidate.exists()) {
          downloadsDir = candidate.path;
        }
      }
    }
    downloadsDir ??= Directory.systemTemp.path;
    final cleanName =
        fileName.trim().replaceAll(RegExp(r'[^a-zA-Z0-9._\-]'), '_');
    final sep = Platform.isWindows ? '\\' : '/';
    final outFile = File('$downloadsDir$sep$cleanName');

    final req = http.Request('GET', Uri.parse(url.trim()));
    req.headers['User-Agent'] = 'FLOX-Updater/1.1';
    req.headers['Accept'] = '*/*';
    final streamed = await client.send(req).timeout(const Duration(seconds: 20));
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw Exception('HTTP ${streamed.statusCode}');
    }
    final total = streamed.contentLength ?? 0;
    int received = 0;
    sink = outFile.openWrite();
    await for (final chunk
        in streamed.stream.timeout(const Duration(seconds: 30))) {
      sink.add(chunk);
      received += chunk.length;
      if (total > 0) {
        onProgress?.call((received / total).clamp(0.0, 1.0));
      }
    }
    await sink.flush();
    await sink.close();
    sink = null;
    return outFile.path;
  } finally {
    try {
      await sink?.close();
    } catch (_) {}
    client.close();
  }
}

Future<bool> launchLocalInstallerFile(String filePath) async {
  try {
    if (Platform.isWindows) {
      await Process.start(
        'cmd',
        ['/c', 'start', '', filePath],
        mode: ProcessStartMode.detached,
      );
      return true;
    }
    if (Platform.isMacOS) {
      await Process.start('open', [filePath], mode: ProcessStartMode.detached);
      return true;
    }
    if (Platform.isLinux) {
      await Process.start(
        'xdg-open',
        [filePath],
        mode: ProcessStartMode.detached,
      );
      return true;
    }
  } catch (_) {}
  return false;
}

void downloadWebM3uPlaylist(String title, String url) {}

class FloxWebStreamHandle {
  void Function(bool playing)? onPlayingChanged;
  void Function(bool buffering)? onBufferingChanged;
  void Function(Duration position, Duration duration)? onProgressChanged;
  void Function(String errorMessage)? onError;
  void Function(List<Map<String, dynamic>> tracks)? onSubtitleTracksChanged;

  bool get isPlaying => false;

  Future<void> open(
    String streamUrl, {
    bool isLiveIptv = false,
    bool play = true,
  }) async {}

  void play() {}
  void pause() {}
  void seek(Duration target) {}
  void setVolume(double percent) {}
  void setMuted(bool muted) {}
  void setPlaybackSpeed(double speed) {}
  void selectSubtitleTrack(int trackIndex) {}
  void setBoxFit(BoxFit fit) {}
  void dispose() {}
}

FloxWebStreamHandle? createWebHlsStreamHandle() => null;

Widget buildWebHlsVideoWidget(
  FloxWebStreamHandle handle, {
  BoxFit fit = BoxFit.contain,
}) =>
    const SizedBox.shrink();

void initWebSqliteDatabaseFactory() {}

const MethodChannel _floxSystemChannel =
    MethodChannel('com.flox.app.flox/system');
String? _cachedPersistentConfigDir;

Future<String?> _resolvePersistentConfigDir() async {
  if (_cachedPersistentConfigDir != null &&
      _cachedPersistentConfigDir!.isNotEmpty) {
    return _cachedPersistentConfigDir;
  }
  try {
    if (Platform.isAndroid) {
      final androidFilesDir =
          await _floxSystemChannel.invokeMethod<String>('getFilesDir');
      if (androidFilesDir != null && androidFilesDir.trim().isNotEmpty) {
        _cachedPersistentConfigDir = androidFilesDir.trim();
        return _cachedPersistentConfigDir;
      }
    } else if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'] ??
          Platform.environment['LOCALAPPDATA'] ??
          '';
      if (appData.trim().isNotEmpty) {
        final dir = Directory('$appData${Platform.pathSeparator}FLOX');
        if (!dir.existsSync()) dir.createSync(recursive: true);
        _cachedPersistentConfigDir = dir.path;
        return _cachedPersistentConfigDir;
      }
    } else {
      final xdg = Platform.environment['XDG_CONFIG_HOME'] ?? '';
      final home = Platform.environment['HOME'] ?? '';
      final base = xdg.trim().isNotEmpty
          ? '$xdg/flox'
          : (home.trim().isNotEmpty ? '$home/.config/flox' : '');
      if (base.isNotEmpty) {
        final dir = Directory(base);
        if (!dir.existsSync()) dir.createSync(recursive: true);
        _cachedPersistentConfigDir = dir.path;
        return _cachedPersistentConfigDir;
      }
    }
  } catch (_) {}
  return null;
}

Future<void> writePersistentAppConfigFile(
  String fileName,
  String content,
) async {
  try {
    final dirPath = await _resolvePersistentConfigDir();
    if (dirPath == null || dirPath.isEmpty) return;
    final dir = Directory(dirPath);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final sep = Platform.pathSeparator;
    final target = File('$dirPath$sep$fileName');
    final tmp = File('$dirPath$sep$fileName.tmp');
    await tmp.writeAsString(content, flush: true);
    await tmp.rename(target.path);
  } catch (_) {}
}

Future<String?> readPersistentAppConfigFile(String fileName) async {
  try {
    final dirPath = await _resolvePersistentConfigDir();
    if (dirPath == null || dirPath.isEmpty) return null;
    final sep = Platform.pathSeparator;
    final target = File('$dirPath$sep$fileName');
    if (!target.existsSync()) return null;
    final text = await target.readAsString();
    return text.trim().isEmpty ? null : text;
  } catch (_) {
    return null;
  }
}

Future<List<String>> _resolveExternalBackupDirs() async {
  final dirs = <String>[];
  final sep = Platform.pathSeparator;
  try {
    if (Platform.isAndroid) {
      String? downloadsDir;
      try {
        downloadsDir = await _floxSystemChannel.invokeMethod<String>(
          'getDownloadsDir',
        );
      } catch (_) {}
      final dl = (downloadsDir != null && downloadsDir.trim().isNotEmpty)
          ? downloadsDir.trim()
          : '/storage/emulated/0/Download';
      dirs.add('$dl${sep}Flox');

      try {
        final extDir = await _floxSystemChannel.invokeMethod<String>(
          'getExternalFilesDir',
        );
        if (extDir != null && extDir.trim().isNotEmpty) {
          dirs.add('${extDir.trim()}${sep}Flox');
        }
      } catch (_) {}
    } else if (Platform.isWindows) {
      final home = Platform.environment['USERPROFILE'] ?? '';
      if (home.trim().isNotEmpty) {
        dirs.add('${home.trim()}${sep}Downloads${sep}Flox');
      }
    } else {
      final home = Platform.environment['HOME'] ?? '';
      if (home.trim().isNotEmpty) {
        dirs.add('${home.trim()}${sep}Downloads${sep}Flox');
      }
    }
  } catch (_) {}
  return dirs;
}

Future<void> writeExternalConnectionsBackup(String content) async {
  const fileName = 'flox_connections_backup.json';
  final sep = Platform.pathSeparator;
  final candidateDirs = await _resolveExternalBackupDirs();
  for (final dirPath in candidateDirs) {
    try {
      final dir = Directory(dirPath);
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      final target = File('$dirPath$sep$fileName');
      final tmp = File('$dirPath$sep$fileName.tmp');
      await tmp.writeAsString(content, flush: true);
      await tmp.rename(target.path);
      return;
    } catch (e) {
      debugPrint('writeExternalConnectionsBackup fallback ($dirPath): $e');
    }
  }
}

Future<String?> readExternalConnectionsBackup() async {
  const fileName = 'flox_connections_backup.json';
  final sep = Platform.pathSeparator;
  final candidateDirs = await _resolveExternalBackupDirs();
  for (final dirPath in candidateDirs) {
    try {
      final target = File('$dirPath$sep$fileName');
      if (!target.existsSync()) continue;
      final text = await target.readAsString();
      if (text.trim().isNotEmpty) return text;
    } catch (e) {
      debugPrint('readExternalConnectionsBackup warning ($dirPath): $e');
    }
  }
  return null;
}

void exitFloxApp() {
  if (Platform.isAndroid) {
    exit(0);
  }
}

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

/// Fast non-blocking background stream verification probe.
/// Sends `HEAD` first (falling back to `GET` with `Range: bytes=0-1` if
/// rejected), accepts HTTP `200`, `206`, or `302` resolving to a playable
/// stream, and aborts the request on timeout or cancellation so slow hosts
/// never leak connections.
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
  final initialUri = Uri.tryParse(trimmed);
  if (initialUri == null || initialUri.host.isEmpty) return false;
  if (cancelToken?.isCancelled == true) return false;

  final client = HttpClient()
    ..connectionTimeout = timeout
    ..idleTimeout = const Duration(seconds: 2)
    ..autoUncompress = false
    ..badCertificateCallback = (_, _, _) => true;

  HttpClientRequest? activeReq;
  cancelToken?.addListener(() {
    try {
      activeReq?.abort();
    } catch (_) {}
    try {
      client.close(force: true);
    } catch (_) {}
  });

  final deadline = DateTime.now().add(timeout);

  Future<bool> sendProbe(
    String method,
    Uri uri,
    int redirectsLeft,
  ) async {
    if (cancelToken?.isCancelled == true) return false;
    final remaining = deadline.difference(DateTime.now());
    if (remaining <= Duration.zero) return false;

    HttpClientRequest? req;
    try {
      req = await client.openUrl(method, uri).timeout(remaining);
      activeReq = req;
      req.followRedirects = false;
      req.headers.set(
        HttpHeaders.userAgentHeader,
        headers?['User-Agent'] ??
            headers?['user-agent'] ??
            'VLC/3.0.20 LibVLC/3.0.20',
      );
      headers?.forEach((k, v) {
        if (k.toLowerCase() != 'user-agent' && v.trim().isNotEmpty) {
          req!.headers.set(k, v);
        }
      });
      if (method == 'GET') {
        req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1');
      }

      final rem2 = deadline.difference(DateTime.now());
      if (rem2 <= Duration.zero) {
        req.abort();
        return false;
      }

      final res = await req.close().timeout(
        rem2,
        onTimeout: () {
          try {
            req?.abort();
          } catch (_) {}
          throw TimeoutException('Probe timeout');
        },
      );
      activeReq = null;

      final code = res.statusCode;
      final ct = (res.headers.contentType?.mimeType ?? '').toLowerCase();
      final location = res.headers.value(HttpHeaders.locationHeader) ?? '';

      // Drain/cancel body stream immediately without buffering payload.
      try {
        await res.listen((_) {}).cancel();
      } catch (_) {}

      if (code == HttpStatus.movedTemporarily ||
          code == HttpStatus.movedPermanently ||
          code == HttpStatus.temporaryRedirect ||
          code == HttpStatus.permanentRedirect ||
          code == HttpStatus.seeOther) {
        if (location.trim().isNotEmpty && redirectsLeft > 0) {
          final nextUri = uri.resolve(location.trim());
          return await sendProbe(method, nextUri, redirectsLeft - 1);
        }
        return code == HttpStatus.movedTemporarily;
      }

      if (code == HttpStatus.ok || code == HttpStatus.partialContent) {
        if (ct.contains('text/html') &&
            !uri.path.toLowerCase().endsWith('.m3u8')) {
          return false;
        }
        return true;
      }

      if (method == 'HEAD' &&
          (code == HttpStatus.methodNotAllowed ||
              code == HttpStatus.forbidden ||
              code == HttpStatus.unauthorized ||
              code == HttpStatus.notImplemented ||
              code == HttpStatus.badRequest)) {
        return await sendProbe('GET', initialUri, 3);
      }
      return false;
    } catch (_) {
      try {
        req?.abort();
      } catch (_) {}
      return false;
    } finally {
      activeReq = null;
    }
  }

  try {
    return await sendProbe('HEAD', initialUri, 3);
  } finally {
    try {
      client.close(force: true);
    } catch (_) {}
  }
}
