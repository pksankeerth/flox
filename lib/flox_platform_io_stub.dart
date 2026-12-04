// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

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
    (int viewId) => html.DivElement()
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


void downloadWebM3uPlaylist(String title, String url) {
  final safeTitle = title.trim().isEmpty ? 'FLOX Stream' : title.trim();
  final fileBase = safeTitle
      .replaceAll(RegExp(r'[^a-zA-Z0-9_\- ]+'), '')
      .trim()
      .replaceAll(RegExp(r'\s+'), '_');
  final fileName = '${fileBase.isEmpty ? 'flox_stream' : fileBase}.m3u';
  final m3u = '#EXTM3U\n#EXTINF:-1,$safeTitle\n$url\n';
  final blob = html.Blob([m3u], 'audio/x-mpegurl');
  final objectUrl = html.Url.createObjectUrlFromBlob(blob);
  final anchor = html.AnchorElement(href: objectUrl)
    ..setAttribute('download', fileName)
    ..style.display = 'none';
  html.document.body?.children.add(anchor);
  anchor.click();
  anchor.remove();
  html.Url.revokeObjectUrl(objectUrl);
}
