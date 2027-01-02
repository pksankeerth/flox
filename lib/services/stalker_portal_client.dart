import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugPrint, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException, PlatformException;
import 'package:http/http.dart' as http;
import '../iptv_service.dart'
    show computeSportsClassification, isDummySeparatorChannelName;

/// Result of probing and performing a Stalker Portal STB handshake + profile check.
class StalkerHandshakeResult {
  final bool ok;
  final String resolvedEndpoint;
  final String token;
  final String normalizedMac;
  final int latencyMs;
  final String errorMessage;
  final bool returnedHtml;
  final bool macRejected;
  final bool timedOut;
  final Map<String, dynamic>? profile;
  final Map<String, String> cookies;

  const StalkerHandshakeResult({
    required this.ok,
    this.resolvedEndpoint = '',
    this.token = '',
    this.normalizedMac = '',
    this.latencyMs = 0,
    this.errorMessage = '',
    this.returnedHtml = false,
    this.macRejected = false,
    this.timedOut = false,
    this.profile,
    this.cookies = const {},
  });

  factory StalkerHandshakeResult.failure(
    String message, {
    bool returnedHtml = false,
    bool macRejected = false,
    bool timedOut = false,
    int latencyMs = 0,
  }) =>
      StalkerHandshakeResult(
        ok: false,
        errorMessage: message,
        returnedHtml: returnedHtml,
        macRejected: macRejected,
        timedOut: timedOut,
        latencyMs: latencyMs,
      );
}

/// Self-contained Stalker Portal client with:
/// - URL normalization (`/c`, `/c/`, trailing slash stripping)
/// - Ordered PHP API endpoint probing (`.php`, `portal.php`, `server/load.php`,
///   `stalker_portal/server/load.php`, host-level fallbacks)
/// - Strict HTML response rejection (`<!DOCTYPE`, `<html`, `text/html`)
/// - Redirect-preserving HTTP requests (`301`/`302`/`303`/`307`/`308`) with
///   required MAG STB `User-Agent`, `X-User-Agent`, `Cookie`, and `Bearer` token
class StalkerPortalClient {
  StalkerPortalClient._();

  static const String stbUserAgent =
      'Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 '
      '(KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3';

  static const String stbXUserAgent = 'Model: MAG250; Link: WiFi';

  static const int _maxRedirects = 5;
  static const MethodChannel _nativeHttpChannel =
      MethodChannel('com.omiatv/stalker_http');
  static bool get _useAndroidNativeHttp =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static const Duration _handshakeCacheTtl = Duration(minutes: 10);
  static final Map<String, ({StalkerHandshakeResult result, DateTime fetchedAt})>
      _handshakeCache = {};
  static final RegExp _setCookieSplitRegex =
      RegExp(r",(?=\s*[A-Za-z0-9!#$%&'*+.^_`|~-]+=)");

  /// Returns `true` when a Stalker `type=vod` row represents a series/folder
  /// item rather than a single standalone movie (`is_series == 1` or non-empty
  /// `series` field).
  static bool isSeriesEntry(Map raw) {
    final isSeriesFlag = raw['is_series'];
    if (isSeriesFlag == true || isSeriesFlag == 1) return true;
    final flagStr = (isSeriesFlag ?? '').toString().trim().toLowerCase();
    if (flagStr == '1' || flagStr == 'true') return true;

    final seriesField = raw['series'];
    if (seriesField is List) return seriesField.isNotEmpty;
    if (seriesField is Map) return seriesField.isNotEmpty;
    if (seriesField is num) return seriesField > 0;
    if (seriesField is String) {
      final trimmed = seriesField.trim().toLowerCase();
      if (trimmed.isNotEmpty &&
          trimmed != '0' &&
          trimmed != 'false' &&
          trimmed != 'null' &&
          trimmed != '[]' &&
          trimmed != '{}') {
        return true;
      }
    }
    return false;
  }

  /// Encodes a Stalker episode playback command (+ optional `series` episode
  /// number) into a compact string safe to store on [FloxVodEpisode.streamUrl].
  static String encodeEpisodeRef({
    required String cmd,
    String seriesNumber = '',
  }) {
    final cleanCmd = cmd.trim();
    final cleanSeries = seriesNumber.trim();
    if (cleanSeries.isEmpty) return cleanCmd;
    final payload = jsonEncode({'cmd': cleanCmd, 'series': cleanSeries});
    return 'stalker-ep://${base64Url.encode(utf8.encode(payload))}';
  }

  /// Decodes a string produced by [encodeEpisodeRef] back into its raw Stalker
  /// `cmd` and optional `series` episode number.
  static ({String cmd, String seriesNumber}) decodeEpisodeRef(String raw) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('stalker-ep://')) {
      final encoded = trimmed.substring('stalker-ep://'.length);
      try {
        final decoded = jsonDecode(utf8.decode(base64Url.decode(encoded)));
        if (decoded is Map) {
          return (
            cmd: (decoded['cmd'] ?? '').toString().trim(),
            seriesNumber: (decoded['series'] ?? '').toString().trim(),
          );
        }
      } catch (_) {}
    }
    return (cmd: trimmed, seriesNumber: '');
  }

  static String _handshakeCacheKey(
    String rawUrl,
    String macAddress, {
    String serialNumber = '',
    String deviceId = '',
    String deviceId2 = '',
    String signature = '',
  }) =>
      '${rawUrl.trim().toLowerCase()}::${normalizeMac(macAddress)}'
      '::${serialNumber.trim()}::${deviceId.trim()}::${deviceId2.trim()}::${signature.trim()}';

  /// Clears all cached Stalker handshakes (e.g. after user WebView verification).
  static void clearHandshakeCache() {
    _handshakeCache.clear();
  }

  /// Returns a cached valid handshake if younger than [_handshakeCacheTtl], or
  /// performs a fresh [connectAndHandshake] and caches it.
  static Future<StalkerHandshakeResult> getOrRefreshHandshake({
    required String rawUrl,
    required String macAddress,
    String serialNumber = '',
    String deviceId = '',
    String deviceId2 = '',
    String signature = '',
    String customHeader = '',
    bool forceRefresh = false,
    Duration timeoutPerEndpoint = const Duration(seconds: 8),
  }) async {
    final key = _handshakeCacheKey(
      rawUrl,
      macAddress,
      serialNumber: serialNumber,
      deviceId: deviceId,
      deviceId2: deviceId2,
      signature: signature,
    );
    if (!forceRefresh) {
      final cached = _handshakeCache[key];
      if (cached != null &&
          cached.result.ok &&
          DateTime.now().difference(cached.fetchedAt) < _handshakeCacheTtl) {
        return cached.result;
      }
    }
    final fresh = await connectAndHandshake(
      rawUrl: rawUrl,
      macAddress: macAddress,
      serialNumber: serialNumber,
      deviceId: deviceId,
      deviceId2: deviceId2,
      signature: signature,
      customHeader: customHeader,
      timeoutPerEndpoint: timeoutPerEndpoint,
    );
    if (fresh.ok) {
      _handshakeCache[key] = (result: fresh, fetchedAt: DateTime.now());
      if (fresh.resolvedEndpoint.isNotEmpty) {
        _handshakeCache[_handshakeCacheKey(
          fresh.resolvedEndpoint,
          macAddress,
          serialNumber: serialNumber,
          deviceId: deviceId,
          deviceId2: deviceId2,
          signature: signature,
        )] = (result: fresh, fetchedAt: DateTime.now());
      }
    }
    return fresh;
  }

  /// Normalizes a user-entered MAC address to uppercase colon-separated form.
  static String normalizeMac(String raw) {
    final trimmed = raw.trim().replaceAll('-', ':').toUpperCase();
    return trimmed;
  }

  /// Parses `Set-Cookie` headers from [res] into [jar] without splitting on
  /// commas inside `Expires=...` attributes.
  static void _mergeSetCookies(
    http.BaseResponse res,
    Map<String, String> jar,
  ) {
    String? rawHeader;
    for (final entry in res.headers.entries) {
      if (entry.key.toLowerCase() == 'set-cookie') {
        rawHeader = entry.value;
        break;
      }
    }
    if (rawHeader == null || rawHeader.trim().isEmpty) return;
    for (final part in rawHeader.split(_setCookieSplitRegex)) {
      final firstSegment = part.split(';').first.trim();
      final eqIdx = firstSegment.indexOf('=');
      if (eqIdx <= 0) continue;
      final name = firstSegment.substring(0, eqIdx).trim();
      final value = firstSegment.substring(eqIdx + 1).trim();
      if (name.isNotEmpty &&
          value.isNotEmpty &&
          value.toLowerCase() != 'deleted') {
        jar[name] = value;
      }
    }
  }

  /// Builds the `Cookie` header combining default Stalker STB cookies with any
  /// persisted session/WAF cookies returned during `handshake` or redirects.
  static String _buildCookieHeader({
    required String normalizedMac,
    Map<String, String> cookies = const {},
  }) {
    final encodedMac = Uri.encodeComponent(normalizedMac);
    final merged = <String, String>{
      'mac': encodedMac,
      'stb_lang': 'en',
      'timezone': 'UTC',
    };
    for (final entry in cookies.entries) {
      final key = entry.key.trim();
      final val = entry.value.trim();
      if (key.isNotEmpty && val.isNotEmpty && !merged.containsKey(key)) {
        merged[key] = val;
      }
    }
    return merged.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  /// Classifies an HTTP 403 response into either a Cloudflare/WAF challenge
  /// or a portal-level rejection, returning a sanitized diagnostic label.
  static String classify403Response(http.Response res) {
    final raw = utf8.decode(res.bodyBytes, allowMalformed: true);
    final lower = raw.toLowerCase();
    if (lower.contains('cloudflare') ||
        lower.contains('cf-ray') ||
        lower.contains('just a moment')) {
      return 'Cloudflare / WAF Challenge (403)';
    }
    final sanitized = raw
        .replaceAll(RegExp(r'Bearer\s+[A-Za-z0-9\-._~+/]+=*', caseSensitive: false), 'Bearer [redacted]')
        .replaceAll(RegExp(r'mac=[^;\s&]+', caseSensitive: false), 'mac=[redacted]')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (sanitized.isEmpty || isHtmlResponse(res)) {
      return 'Portal Rejected Headers/MAC/IP (403)';
    }
    final snippet = sanitized.length > 90 ? '${sanitized.substring(0, 90)}...' : sanitized;
    return 'Portal Rejected Headers/MAC/IP (403) — $snippet';
  }

  /// Derives MAG250 `sn`, `device_id`, `device_id2`, and `signature` values
  /// from [normalizedMac] unless explicit custom overrides are provided.
  /// When a custom [serialNumber] is supplied without custom device IDs or
  /// signature, `device_id`/`device_id2`/`signature` are omitted (`''`) so
  /// portals that only bind `MAC + SN` do not reject auto-generated hashes.
  static ({
    String sn,
    String deviceId,
    String deviceId2,
    String signature,
    bool snIsCustom,
    String deviceIdMode,
  }) deriveDeviceIds(
    String normalizedMac, {
    String serialNumber = '',
    String deviceId = '',
    String deviceId2 = '',
    String signature = '',
  }) {
    final mac = normalizeMac(normalizedMac);
    final macHash = _sha256UpperHex(mac);
    final customSn = serialNumber.trim();
    final customDevId = deviceId.trim();
    final customDevId2 = deviceId2.trim();
    final customSig = signature.trim();
    final snIsCustom = customSn.isNotEmpty;
    final sn = snIsCustom ? customSn : macHash.substring(0, 13);

    final String effDeviceId;
    final String effDeviceId2;
    final String effSignature;
    final String deviceIdMode;

    if (snIsCustom) {
      effDeviceId = customDevId;
      effDeviceId2 = customDevId2;
      effSignature = customSig;
      deviceIdMode = customDevId.isNotEmpty ? 'custom' : 'omitted';
    } else {
      effDeviceId =
          customDevId.isNotEmpty ? customDevId : _sha256UpperHex('$mac:device_id');
      effDeviceId2 =
          customDevId2.isNotEmpty ? customDevId2 : _sha256UpperHex('$sn:$mac');
      effSignature = customSig.isNotEmpty
          ? customSig
          : _sha256UpperHex('$sn$mac$effDeviceId$effDeviceId2');
      deviceIdMode = customDevId.isNotEmpty ? 'custom' : 'auto';
    }
    return (
      sn: sn,
      deviceId: effDeviceId,
      deviceId2: effDeviceId2,
      signature: effSignature,
      snIsCustom: snIsCustom,
      deviceIdMode: deviceIdMode,
    );
  }

  static Map<String, String> _buildProfileQueryParams(({
    String sn,
    String deviceId,
    String deviceId2,
    String signature,
    bool snIsCustom,
    String deviceIdMode,
  }) deviceIds) {
    final params = <String, String>{
      'type': 'stb',
      'action': 'get_profile',
      'hd': '1',
      'ver':
          'ImageDescription: 0.2.18-r14-pub-250; ImageDate: Fri Jan 15 15:20:44 EET 2016; PORTAL version: 5.1.0; API Version: JS API version: 328; STB API version: 134; Player Engine version: 0x566',
      'num_banks': '2',
      'sn': deviceIds.sn,
      'stb_type': 'MAG250',
      'client_type': 'STB',
      'image_version': '218',
      'video_out': 'hdmi',
      'auth_second_step': '1',
      'hw_version': '1.7-BD-00',
      'not_valid_token': '0',
      'JsHttpRequest': '1-xml',
    };
    if (deviceIds.deviceId.isNotEmpty) {
      params['device_id'] = deviceIds.deviceId;
    }
    if (deviceIds.deviceId2.isNotEmpty) {
      params['device_id2'] = deviceIds.deviceId2;
    }
    if (deviceIds.signature.isNotEmpty) {
      params['signature'] = deviceIds.signature;
    }
    return params;
  }

  static String _maskIdForDiag(String value) {
    if (value.isEmpty) return '(empty)';
    if (value.length <= 4) return '${value[0]}...${value[value.length - 1]}';
    return '${value.substring(0, 2)}...${value.substring(value.length - 2)}';
  }

  static String _formatDeviceProof(({
    String sn,
    String deviceId,
    String deviceId2,
    String signature,
    bool snIsCustom,
    String deviceIdMode,
  }) deviceIds) {
    final snKind = deviceIds.snIsCustom ? 'custom' : 'auto';
    return 'sn=$snKind(len=${deviceIds.sn.length}, ${_maskIdForDiag(deviceIds.sn)}), '
        'device_id=${deviceIds.deviceIdMode}';
  }

  static String _sha256UpperHex(String input) {
    const k = <int>[
      0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
      0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
      0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
      0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
      0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
      0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
      0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
      0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ];
    final bytes = utf8.encode(input);
    final bitLen = bytes.length * 8;
    final paddedLen = ((bytes.length + 9 + 63) ~/ 64) * 64;
    final msg = List<int>.filled(paddedLen, 0);
    for (int i = 0; i < bytes.length; i++) {
      msg[i] = bytes[i];
    }
    msg[bytes.length] = 0x80;
    for (int i = 0; i < 8; i++) {
      msg[paddedLen - 1 - i] = (bitLen >> (i * 8)) & 0xff;
    }

    int h0 = 0x6a09e667, h1 = 0xbb67ae85, h2 = 0x3c6ef372, h3 = 0xa54ff53a;
    int h4 = 0x510e527f, h5 = 0x9b05688c, h6 = 0x1f83d9ab, h7 = 0x5be0cd19;

    int rotr(int x, int n) => ((x & 0xffffffff) >> n) | ((x << (32 - n)) & 0xffffffff);

    final w = List<int>.filled(64, 0);
    for (int offset = 0; offset < paddedLen; offset += 64) {
      for (int i = 0; i < 16; i++) {
        final j = offset + i * 4;
        w[i] = ((msg[j] << 24) | (msg[j + 1] << 16) | (msg[j + 2] << 8) | msg[j + 3]) & 0xffffffff;
      }
      for (int i = 16; i < 64; i++) {
        final s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ ((w[i - 15] & 0xffffffff) >> 3);
        final s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ ((w[i - 2] & 0xffffffff) >> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
      }
      int a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7;
      for (int i = 0; i < 64; i++) {
        final S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        final ch = (e & f) ^ ((~e & 0xffffffff) & g);
        final temp1 = (h + S1 + ch + k[i] + w[i]) & 0xffffffff;
        final S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (S0 + maj) & 0xffffffff;
        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xffffffff;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xffffffff;
      }
      h0 = (h0 + a) & 0xffffffff;
      h1 = (h1 + b) & 0xffffffff;
      h2 = (h2 + c) & 0xffffffff;
      h3 = (h3 + d) & 0xffffffff;
      h4 = (h4 + e) & 0xffffffff;
      h5 = (h5 + f) & 0xffffffff;
      h6 = (h6 + g) & 0xffffffff;
      h7 = (h7 + h) & 0xffffffff;
    }
    String hex32(int v) => (v & 0xffffffff).toRadixString(16).padLeft(8, '0').toUpperCase();
    return '${hex32(h0)}${hex32(h1)}${hex32(h2)}${hex32(h3)}'
        '${hex32(h4)}${hex32(h5)}${hex32(h6)}${hex32(h7)}';
  }

  /// Logs the HTTP 403 status code and first 200 characters of the response
  /// body so diagnostics can distinguish a WAF/HTML challenge from a bad path.
  static void _logForbiddenResponse(
    String stage,
    Uri uri,
    http.Response res,
  ) {
    if (res.statusCode != 403) return;
    final body = utf8.decode(res.bodyBytes, allowMalformed: true);
    final snippet = body.length > 200 ? body.substring(0, 200) : body;
    final singleLine = snippet.replaceAll(RegExp(r'\s+'), ' ').trim();
    debugPrint(
      '[StalkerPortalClient] $stage HTTP ${res.statusCode} '
      '(${uri.host}${uri.path}) body[0..200]: $singleLine',
    );
  }

  /// Builds required Stalker STB headers including URL-encoded uppercase MAC
  /// cookie, persisted session cookies, `Referer`, and optional `Bearer` token.
  static Map<String, String> buildHeaders({
    required String mac,
    String token = '',
    String customHeader = '',
    String referer = '',
    Map<String, String> cookies = const {},
  }) {
    final normMac = normalizeMac(mac);
    final headers = <String, String>{
      'User-Agent': stbUserAgent,
      'X-User-Agent': stbXUserAgent,
      'Cookie': _buildCookieHeader(
        normalizedMac: normMac,
        cookies: cookies,
      ),
      'Accept': '*/*',
      'Connection': 'keep-alive',
    };
    final cleanReferer = referer.trim();
    if (cleanReferer.isNotEmpty) {
      headers['Referer'] = cleanReferer;
    }
    final cleanToken = token.trim();
    if (cleanToken.isNotEmpty) {
      headers['Authorization'] = 'Bearer $cleanToken';
    }
    if (customHeader.trim().isNotEmpty) {
      for (final part in customHeader.split(RegExp(r'[\r\n]+'))) {
        final line = part.trim();
        if (line.isEmpty) continue;
        final colon = line.indexOf(':');
        final eq = line.indexOf('=');
        final split = (colon > 0 && (eq == -1 || colon < eq)) ? colon : eq;
        if (split <= 0) continue;
        final key = line.substring(0, split).trim();
        final val = line.substring(split + 1).trim();
        if (key.isEmpty || val.isEmpty) continue;
        final lk = key.toLowerCase();
        if (lk == 'cookie' ||
            lk == 'user-agent' ||
            lk == 'x-user-agent' ||
            lk == 'authorization') {
          continue;
        }
        headers[key] = val;
      }
    }
    return headers;
  }

  /// Builds a newline-delimited header string safe for `FloxIptvIngestionService`
  /// playback header parsing (never contains `;` delimiters inside lines).
  static String buildPlaybackHeaderString({
    required String mac,
    String token = '',
  }) {
    final encodedMac = Uri.encodeComponent(normalizeMac(mac));
    final lines = <String>[
      'User-Agent: $stbUserAgent',
      'X-User-Agent: $stbXUserAgent',
      'Cookie: mac=$encodedMac',
    ];
    final cleanToken = token.trim();
    if (cleanToken.isNotEmpty) {
      lines.add('Authorization: Bearer $cleanToken');
    }
    return lines.join('\n');
  }

  static ({String host, String basePath, String cleanPath, bool isPhpPath})?
      _parsePortalBase(String rawUrl) {
    var input = rawUrl.trim();
    if (input.isEmpty) return null;
    if (!input.contains('://')) {
      input = 'http://$input';
    }
    final parsed = Uri.tryParse(input);
    if (parsed == null || parsed.host.isEmpty) return null;

    final host = '${parsed.scheme}://${parsed.authority}';
    var cleanPath = parsed.path;
    while (cleanPath.endsWith('/')) {
      cleanPath = cleanPath.substring(0, cleanPath.length - 1);
    }

    final lowerPath = cleanPath.toLowerCase();
    final isPhpPath = lowerPath.endsWith('.php');

    var basePath = cleanPath;
    if (isPhpPath) {
      // Derive base directory by stripping the `.php` filename (and `/server`
      // if pointing directly at `.../server/load.php`).
      final slashIdx = basePath.lastIndexOf('/');
      basePath = slashIdx >= 0 ? basePath.substring(0, slashIdx) : '';
      if (basePath.toLowerCase().endsWith('/server')) {
        basePath = basePath.substring(0, basePath.length - '/server'.length);
      }
    } else if (lowerPath == '/c') {
      basePath = '';
    } else if (lowerPath.endsWith('/c')) {
      basePath = basePath.substring(0, basePath.length - 2);
    }
    while (basePath.endsWith('/')) {
      basePath = basePath.substring(0, basePath.length - 1);
    }

    return (
      host: host,
      basePath: basePath,
      cleanPath: cleanPath,
      isPhpPath: isPhpPath,
    );
  }

  /// Builds the canonical MAG STB `Referer` header (`<base>/c/`) for [rawUrl].
  static String buildReferer(String rawUrl) {
    final info = _parsePortalBase(rawUrl);
    if (info == null) return '';
    return '${info.host}${info.basePath}/c/';
  }

  /// Strips trailing slashes and any `/c` or `/c/` suffix, then produces the
  /// ordered, deduplicated list of candidate PHP endpoints to probe:
  /// 1) `<entered_url>` (if it already ends with `.php`)
  /// 2) `<base>/portal.php`
  /// 3) `<base>/server/load.php`
  /// 4) `<base>/stalker_portal/server/load.php`
  /// 5) `<host>/portal.php`
  /// 6) `<host>/stalker_portal/server/load.php`
  static List<String> buildCandidateEndpoints(String rawUrl) {
    final info = _parsePortalBase(rawUrl);
    if (info == null) return const [];

    final host = info.host;
    final base = '$host${info.basePath}';
    final candidates = <String>[];
    final seen = <String>{};

    void addCandidate(String url) {
      final key = url.trim().toLowerCase();
      if (url.trim().isNotEmpty && seen.add(key)) {
        candidates.add(url.trim());
      }
    }

    if (info.isPhpPath) {
      addCandidate('$host${info.cleanPath}');
    }
    addCandidate('$base/portal.php');
    addCandidate('$base/stalker_portal/server/load.php');
    addCandidate('$base/server/load.php');
    addCandidate('$host/portal.php');
    addCandidate('$host/stalker_portal/server/load.php');

    return candidates;
  }

  /// Appends query parameters cleanly onto a resolved PHP endpoint URL,
  /// preserving explicit `key=` for empty values (e.g. `&token=`).
  static Uri buildActionUri(
    String endpoint,
    Map<String, String> queryParams,
  ) {
    final base = Uri.parse(endpoint);
    final merged = <String, String>{
      ...base.queryParameters,
      ...queryParams,
    };
    final query = merged.entries
        .map(
          (e) =>
              '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
        )
        .join('&');
    return base.replace(query: query);
  }

  /// Returns `true` when [res] appears to be an HTML document rather than API JSON.
  static bool isHtmlResponse(http.Response res) {
    final ct = (res.headers['content-type'] ??
            res.headers['Content-Type'] ??
            '')
        .toLowerCase();
    if (ct.contains('text/html')) return true;

    final bytes = res.bodyBytes;
    if (bytes.isEmpty) return false;
    final sampleLen = bytes.length < 512 ? bytes.length : 512;
    final sample = utf8
        .decode(bytes.sublist(0, sampleLen), allowMalformed: true)
        .trimLeft()
        .toLowerCase();
    return sample.startsWith('<!doctype') ||
        sample.startsWith('<html') ||
        sample.contains('<html') ||
        sample.contains('<!doctype html');
  }

  /// Returns `true` when [res] is HTTP 401/403 or an HTML/challenge page.
  static bool isChallengeOrAuthFailure(http.Response res) {
    return res.statusCode == 401 ||
        res.statusCode == 403 ||
        isHtmlResponse(res);
  }

  /// Extracts a compact single-line diagnostic snippet (up to [maxChars] chars) from [res].
  static String extractDiagnosticSnippet(
    http.Response res, {
    int maxChars = 120,
  }) {
    final raw = utf8.decode(res.bodyBytes, allowMalformed: true);
    final singleLine = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (singleLine.isEmpty) return '(empty body)';
    final titleMatch = RegExp(
      r'<title[^>]*>(.*?)</title>',
      caseSensitive: false,
    ).firstMatch(singleLine);
    final title = titleMatch?.group(1)?.trim() ?? '';
    final snippet = singleLine.length > maxChars
        ? singleLine.substring(0, maxChars)
        : singleLine;
    if (title.isNotEmpty && !snippet.toLowerCase().contains(title.toLowerCase())) {
      final combined = '[$title] $snippet';
      final limit = maxChars + 30;
      return combined.length > limit ? combined.substring(0, limit) : combined;
    }
    return snippet;
  }

  /// Formats a diagnostic message for a failed Stalker HTTP response.
  static String describeHttpFailure(http.Response res) {
    final finalUrl = res.request?.url.toString() ?? '';
    final urlPart = finalUrl.isNotEmpty ? ' ($finalUrl)' : '';
    if (res.statusCode == 403) {
      return '${classify403Response(res)}$urlPart';
    }
    if (res.statusCode == 401) {
      return 'MAC rejected / unauthorized (HTTP 401)$urlPart';
    }
    if (isHtmlResponse(res)) {
      final snippet = extractDiagnosticSnippet(res);
      return 'Server returned HTML instead of Stalker API JSON$urlPart — $snippet';
    }
    return 'Stalker API returned HTTP ${res.statusCode}$urlPart';
  }

  /// Parses [res] as JSON only if it is not HTML and contains `js` or `token`.
  static Map<String, dynamic>? tryParseStalkerJson(http.Response res) {
    if (isHtmlResponse(res)) return null;
    if (res.bodyBytes.isEmpty) return null;
    final text = utf8.decode(res.bodyBytes, allowMalformed: true).trim();
    if (text.isEmpty) return null;
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map) {
        final map = Map<String, dynamic>.from(decoded);
        if (map.containsKey('js') || map.containsKey('token')) {
          return map;
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<http.Response?> _getViaAndroidNativeHttp(
    Uri initialUri, {
    required Map<String, String> headers,
    String normalizedMac = '',
    Map<String, String>? cookieJar,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final requestHeaders = Map<String, String>.from(headers);
    if (cookieJar != null &&
        cookieJar.isNotEmpty &&
        normalizedMac.isNotEmpty) {
      requestHeaders['Cookie'] = _buildCookieHeader(
        normalizedMac: normalizedMac,
        cookies: cookieJar,
      );
    }
    try {
      final raw = await _nativeHttpChannel.invokeMethod<Map<Object?, Object?>>(
        'get',
        <String, Object?>{
          'url': initialUri.toString(),
          'headers': requestHeaders,
          'connectTimeoutMs': timeout.inMilliseconds.clamp(1000, 30000),
          'readTimeoutMs': timeout.inMilliseconds.clamp(1000, 60000),
        },
      );
      if (raw == null) return null;
      final statusCode = (raw['statusCode'] as num?)?.toInt() ?? 0;
      if (statusCode <= 0) return null;
      final body = (raw['body'] ?? '').toString();
      final finalUrlStr = (raw['finalUrl'] ?? '').toString().trim();
      final finalUri =
          finalUrlStr.isNotEmpty ? (Uri.tryParse(finalUrlStr) ?? initialUri) : initialUri;
      final respHeaders = <String, String>{};
      final rawHeaders = raw['headers'];
      if (rawHeaders is Map) {
        for (final entry in rawHeaders.entries) {
          final k = entry.key?.toString().trim().toLowerCase() ?? '';
          final v = entry.value?.toString() ?? '';
          if (k.isNotEmpty) {
            respHeaders[k] = v;
          }
        }
      }
      final res = http.Response(
        body,
        statusCode,
        headers: respHeaders,
        request: http.Request('GET', finalUri),
      );
      if (cookieJar != null) {
        _mergeSetCookies(res, cookieJar);
      }
      return res;
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      if (e.code == 'TIMEOUT') {
        throw TimeoutException(e.message ?? 'Native Stalker HTTP timed out');
      }
      debugPrint('[StalkerPortalClient] Native HTTP fallback: ${e.code} ${e.message}');
      return null;
    } catch (e) {
      debugPrint('[StalkerPortalClient] Native HTTP fallback: $e');
      return null;
    }
  }

  /// Performs an HTTP GET following 301/302/303/307/308 redirects manually so
  /// all Stalker cookies, User-Agent, X-User-Agent, and Bearer headers are
  /// preserved across every redirect hop.
  /// On Android / Fire TV, routes through native `HttpURLConnection` first to
  /// use Android's Conscrypt TLS stack, falling back to Dart's `http.Client`
  /// on non-Android platforms or if the native channel returns HTTP 403.
  static Future<http.Response> _getWithRedirects(
    Uri initialUri, {
    required Map<String, String> headers,
    String normalizedMac = '',
    Map<String, String>? cookieJar,
    Duration timeout = const Duration(seconds: 10),
    http.Client? client,
  }) async {
    http.Response? nativeRes;
    if (_useAndroidNativeHttp) {
      nativeRes = await _getViaAndroidNativeHttp(
        initialUri,
        headers: headers,
        normalizedMac: normalizedMac,
        cookieJar: cookieJar,
        timeout: timeout,
      );
      if (nativeRes != null && nativeRes.statusCode != 403) {
        return nativeRes;
      }
    }

    final ownsClient = client == null;
    final httpClient = client ?? http.Client();
    try {
      var currentUri = initialUri;
      final currentHeaders = Map<String, String>.from(headers);
      for (int hop = 0; hop <= _maxRedirects; hop++) {
        if (cookieJar != null &&
            cookieJar.isNotEmpty &&
            normalizedMac.isNotEmpty) {
          currentHeaders['Cookie'] = _buildCookieHeader(
            normalizedMac: normalizedMac,
            cookies: cookieJar,
          );
        }
        final req = http.Request('GET', currentUri)
          ..followRedirects = false
          ..headers.addAll(currentHeaders);
        final streamed = await httpClient.send(req).timeout(timeout);
        final res = await http.Response.fromStream(streamed).timeout(timeout);
        if (cookieJar != null) {
          _mergeSetCookies(res, cookieJar);
        }
        final code = res.statusCode;
        final isRedirect = code == 301 ||
            code == 302 ||
            code == 303 ||
            code == 307 ||
            code == 308;
        if (!isRedirect) {
          if (res.statusCode == 403 && nativeRes != null) {
            return nativeRes;
          }
          return res;
        }

        final location =
            (res.headers['location'] ?? res.headers['Location'] ?? '').trim();
        if (location.isEmpty || hop == _maxRedirects) {
          return res;
        }
        currentUri = currentUri.resolve(location);
      }
      throw TimeoutException('Too many redirects from $initialUri');
    } catch (e) {
      if (nativeRes != null) return nativeRes;
      rethrow;
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  /// Returns `true` when [res] indicates Stalker rejected authentication
  /// (HTTP 401, HTML response, or `Authorization failed.` body).
  static bool _isAuthFailureResponse(http.Response res) {
    if (res.statusCode == 401 || isHtmlResponse(res)) return true;
    final body = utf8.decode(res.bodyBytes, allowMalformed: true).toLowerCase();
    return body.contains('authorization failed') ||
        body.contains('unauthorized') ||
        body.contains('access denied');
  }

  /// Executes an authenticated Stalker GET request reusing the unified
  /// [client], [cookieJar], and [baseHeaders] (or freshly built STB headers),
  /// and retries once with `&token=<token>` on the query string if the portal
  /// returns `Authorization failed.` / HTTP 401 / HTML.
  static Future<({
    http.Response response,
    Map<String, String> headersUsed,
    Uri uriUsed,
  })> _sendAuthenticatedGet({
    required String endpoint,
    required Map<String, String> queryParams,
    required String normalizedMac,
    required String token,
    String customHeader = '',
    required Map<String, String> cookieJar,
    Map<String, String>? baseHeaders,
    required Duration timeout,
    required http.Client client,
  }) async {
    final cleanToken = token.trim();
    final headers = baseHeaders != null
        ? Map<String, String>.from(baseHeaders)
        : buildHeaders(
            mac: normalizedMac,
            token: cleanToken,
            customHeader: customHeader,
            referer: buildReferer(endpoint),
            cookies: cookieJar,
          );
    if (normalizedMac.isNotEmpty) {
      headers['Cookie'] = _buildCookieHeader(
        normalizedMac: normalizedMac,
        cookies: cookieJar,
      );
    }
    if (cleanToken.isNotEmpty) {
      headers['Authorization'] = 'Bearer $cleanToken';
    }

    var uri = buildActionUri(endpoint, queryParams);
    var res = await _getWithRedirects(
      uri,
      headers: headers,
      normalizedMac: normalizedMac,
      cookieJar: cookieJar,
      timeout: timeout,
      client: client,
    ).timeout(timeout);

    if (cleanToken.isNotEmpty &&
        !queryParams.containsKey('token') &&
        _isAuthFailureResponse(res)) {
      final retryParams = <String, String>{
        ...queryParams,
        'token': cleanToken,
      };
      uri = buildActionUri(endpoint, retryParams);
      if (normalizedMac.isNotEmpty) {
        headers['Cookie'] = _buildCookieHeader(
          normalizedMac: normalizedMac,
          cookies: cookieJar,
        );
      }
      res = await _getWithRedirects(
        uri,
        headers: headers,
        normalizedMac: normalizedMac,
        cookieJar: cookieJar,
        timeout: timeout,
        client: client,
      ).timeout(timeout);
    }

    return (response: res, headersUsed: headers, uriUsed: uri);
  }

  static String _formatStage4Failure(
    String action,
    http.Response res,
    Map<String, String> headersUsed,
  ) {
    final hasAuth = (headersUsed['Authorization'] ?? '').trim().isNotEmpty;
    final hasCookie = (headersUsed['Cookie'] ?? '').trim().isNotEmpty;
    final snippet = extractDiagnosticSnippet(res, maxChars: 160);
    debugPrint(
      '[StalkerPortalClient] Stage 4 $action failed: '
      'HTTP ${res.statusCode} | Auth=${hasAuth ? 'yes' : 'no'} | '
      'Cookie=${hasCookie ? 'yes' : 'no'} | body[0..160]: $snippet',
    );
    if (res.statusCode == 403) {
      return '${classify403Response(res)} '
          '(HTTP 403, Auth: ${hasAuth ? 'non-empty' : 'empty'}, '
          'Cookie: ${hasCookie ? 'non-empty' : 'empty'}) — $snippet';
    }
    return 'HTTP ${res.statusCode} ($action, '
        'Auth: ${hasAuth ? 'non-empty' : 'empty'}, '
        'Cookie: ${hasCookie ? 'non-empty' : 'empty'}) — $snippet';
  }

  static String _extractToken(Map<String, dynamic> json) {
    final js = json['js'];
    if (js is Map) {
      final tok = (js['token'] ?? '').toString().trim();
      if (tok.isNotEmpty) return tok;
    }
    return (json['token'] ?? '').toString().trim();
  }

  static String _summarizeProfilePayload(Map<String, dynamic> profileJson) {
    final js = profileJson['js'];
    if (js is! Map) {
      return 'js=${js ?? 'null'}';
    }
    final parts = <String>[];
    if (js.containsKey('status')) {
      parts.add('status=${js['status']}');
    }
    if (js.containsKey('blocked')) {
      parts.add('blocked=${js['blocked']}');
    }
    final msg = (js['msg'] ?? '').toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (msg.isNotEmpty) {
      final shortMsg = msg.length > 60 ? '${msg.substring(0, 60)}...' : msg;
      parts.add('msg=$shortMsg');
    }
    if (js.containsKey('random') && (js['random'] ?? '').toString().isNotEmpty) {
      parts.add('random=yes');
    }
    return parts.isEmpty ? 'keys=${js.keys.take(4).join(',')}' : parts.join(', ');
  }

  static bool _isUnauthorizedProfile(Map<String, dynamic> profileJson) {
    final js = profileJson['js'];
    if (js == null || js == false || (js is List && js.isEmpty)) {
      return true;
    }
    if (js is Map) {
      final status = js['status'];
      final msg = (js['msg'] ?? '').toString().toLowerCase();
      if (msg.contains('conflict') ||
          msg.contains('mismatch') ||
          msg.contains('blocked') ||
          msg.contains('invalid') ||
          msg.contains('mac') ||
          msg.contains('auth') ||
          msg.contains('block') ||
          msg.contains('deny') ||
          msg.contains('denied') ||
          msg.contains('expire') ||
          msg.contains('unauthorized') ||
          msg.contains('not allowed')) {
        return true;
      }
      if (status == 1 || status == '1' || status == true) {
        return true;
      }
      if ((status == 0 || status == '0' || status == false) && msg.isNotEmpty) {
        return true;
      }
      if (js['blocked'] == 1 || js['blocked'] == '1' || js['blocked'] == true) {
        return true;
      }
    }
    return false;
  }

  /// Probes candidate PHP endpoints in order, runs the Stalker handshake and
  /// `get_profile`, and returns the resolved endpoint + Bearer token or a clear
  /// diagnostic error.
  static Future<StalkerHandshakeResult> connectAndHandshake({
    required String rawUrl,
    required String macAddress,
    String serialNumber = '',
    String deviceId = '',
    String deviceId2 = '',
    String signature = '',
    String customHeader = '',
    Duration timeoutPerEndpoint = const Duration(seconds: 8),
  }) async {
    final normMac = normalizeMac(macAddress);
    if (normMac.isEmpty) {
      return StalkerHandshakeResult.failure(
        'Please enter a valid MAC address.',
      );
    }

    final candidates = buildCandidateEndpoints(rawUrl);
    if (candidates.isEmpty) {
      return StalkerHandshakeResult.failure(
        'Please enter a valid Stalker Portal URL.',
      );
    }

    final sw = Stopwatch()..start();

    bool sawHtml = false;
    http.Response? lastHtmlRes;
    bool sawForbiddenHtml = false;
    String lastForbiddenDetail = '';
    bool sawUnauthorized = false;
    bool sawTimeout = false;
    bool sawEmpty = false;
    int lastStatusCode = 0;
    String lastErrorDetail = '';

    final client = http.Client();
    try {
      for (final endpoint in candidates) {
        final cookieJar = <String, String>{};
        final referer = buildReferer(endpoint);
        final baseHeaders = buildHeaders(
          mac: normMac,
          customHeader: customHeader,
          referer: referer,
          cookies: cookieJar,
        );
        final handshakeParams = <String, String>{
          'type': 'stb',
          'action': 'handshake',
          'token': '',
          'prehash': '0',
          'JsHttpRequest': '1-xml',
        };
        if (serialNumber.trim().isNotEmpty) {
          handshakeParams['sn'] = serialNumber.trim();
        }
        final handshakeUri = buildActionUri(endpoint, handshakeParams);

        http.Response res;
        try {
          res = await _getWithRedirects(
            handshakeUri,
            headers: baseHeaders,
            normalizedMac: normMac,
            cookieJar: cookieJar,
            timeout: timeoutPerEndpoint,
            client: client,
          );
        } on TimeoutException {
          sawTimeout = true;
          continue;
        } catch (e) {
          lastErrorDetail = e.toString();
          continue;
        }

        if (res.statusCode == 401 || res.statusCode == 403) {
          _logForbiddenResponse('handshake', handshakeUri, res);
          if (res.statusCode == 403) {
            lastForbiddenDetail = describeHttpFailure(res);
            if (isHtmlResponse(res)) {
              sawForbiddenHtml = true;
            }
          }
          sawUnauthorized = true;
          lastStatusCode = res.statusCode;
          continue;
        }
        if (res.statusCode < 200 || res.statusCode >= 300) {
          lastStatusCode = res.statusCode;
          continue;
        }
        if (isHtmlResponse(res)) {
          sawHtml = true;
          lastHtmlRes = res;
          continue;
        }
        final trimmed = utf8.decode(res.bodyBytes, allowMalformed: true).trim();
        if (trimmed.isEmpty) {
          sawEmpty = true;
          continue;
        }

        final json = tryParseStalkerJson(res);
        if (json == null) {
          lastErrorDetail = 'Endpoint returned non-Stalker JSON';
          continue;
        }

        var activeToken = _extractToken(json);
        final authedHeaders = buildHeaders(
          mac: normMac,
          token: activeToken,
          customHeader: customHeader,
          referer: referer,
          cookies: cookieJar,
        );

        Map<String, dynamic>? profileData;
        final deviceIds = deriveDeviceIds(
          normMac,
          serialNumber: serialNumber,
          deviceId: deviceId,
          deviceId2: deviceId2,
          signature: signature,
        );
        final profileUri =
            buildActionUri(endpoint, _buildProfileQueryParams(deviceIds));

        try {
          final profRes = await _getWithRedirects(
            profileUri,
            headers: authedHeaders,
            normalizedMac: normMac,
            cookieJar: cookieJar,
            timeout: timeoutPerEndpoint,
            client: client,
          );
          if (profRes.statusCode == 401 || profRes.statusCode == 403) {
            _logForbiddenResponse('get_profile', profileUri, profRes);
            sw.stop();
            if (profRes.statusCode == 403 && isHtmlResponse(profRes)) {
              return StalkerHandshakeResult.failure(
                describeHttpFailure(profRes),
                returnedHtml: true,
                latencyMs: sw.elapsedMilliseconds,
              );
            }
            return StalkerHandshakeResult.failure(
              'MAC rejected / unauthorized (HTTP ${profRes.statusCode})',
              macRejected: true,
              latencyMs: sw.elapsedMilliseconds,
            );
          }
          if (profRes.statusCode >= 200 && profRes.statusCode < 300) {
            if (!isHtmlResponse(profRes)) {
              profileData = tryParseStalkerJson(profRes);
              if (profileData != null) {
                if (_isUnauthorizedProfile(profileData)) {
                  sw.stop();
                  return StalkerHandshakeResult.failure(
                    'MAC rejected / unauthorized by Stalker Portal',
                    macRejected: true,
                    latencyMs: sw.elapsedMilliseconds,
                  );
                }
                final profToken = _extractToken(profileData);
                if (profToken.isNotEmpty) {
                  activeToken = profToken;
                }
              }
            }
          }
        } on TimeoutException {
          // Handshake already succeeded; continue with token if profile timed out.
        } catch (_) {}

        sw.stop();
        return StalkerHandshakeResult(
          ok: true,
          resolvedEndpoint: endpoint,
          token: activeToken,
          normalizedMac: normMac,
          latencyMs: sw.elapsedMilliseconds,
          profile: profileData,
          cookies: Map<String, String>.unmodifiable(cookieJar),
        );
      }
    } finally {
      client.close();
    }

    sw.stop();
    if (sawForbiddenHtml) {
      return StalkerHandshakeResult.failure(
        lastForbiddenDetail.isNotEmpty
            ? lastForbiddenDetail
            : 'HTTP 403 (provider returned HTML/challenge page)',
        returnedHtml: true,
        latencyMs: sw.elapsedMilliseconds,
      );
    }
    if (sawUnauthorized) {
      return StalkerHandshakeResult.failure(
        'MAC rejected / unauthorized (HTTP ${lastStatusCode > 0 ? lastStatusCode : 403})',
        macRejected: true,
        latencyMs: sw.elapsedMilliseconds,
      );
    }
    if (sawHtml) {
      return StalkerHandshakeResult.failure(
        lastHtmlRes != null
            ? describeHttpFailure(lastHtmlRes)
            : 'Server returned HTML instead of Stalker API JSON',
        returnedHtml: true,
        latencyMs: sw.elapsedMilliseconds,
      );
    }
    if (sawTimeout) {
      return StalkerHandshakeResult.failure(
        'Connection timed out',
        timedOut: true,
        latencyMs: sw.elapsedMilliseconds,
      );
    }
    if (sawEmpty) {
      return StalkerHandshakeResult.failure(
        'Server returned an empty response',
        latencyMs: sw.elapsedMilliseconds,
      );
    }
    if (lastStatusCode > 0) {
      return StalkerHandshakeResult.failure(
        'Stalker Portal returned HTTP $lastStatusCode',
        latencyMs: sw.elapsedMilliseconds,
      );
    }
    return StalkerHandshakeResult.failure(
      lastErrorDetail.isNotEmpty
          ? lastErrorDetail
          : 'Could not reach Stalker Portal API endpoint',
      latencyMs: sw.elapsedMilliseconds,
    );
  }

  /// Strips leading Stalker `ffmpeg ` / `ffrt ` / `auto ` wrappers from channel `cmd`.
  static String cleanStreamCmd(String rawCmd) {
    var cmd = rawCmd.trim();
    for (final prefix in const ['ffmpeg ', 'ffrt ', 'ffrt2 ', 'ffrt3 ', 'auto ']) {
      if (cmd.toLowerCase().startsWith(prefix)) {
        cmd = cmd.substring(prefix.length).trim();
      }
    }
    return cmd;
  }

  /// Fetches genres + live channel list using the authenticated Bearer token
  /// and converts them into SQLite `live_channels` rows.
  static Future<({
    List<Map<String, Object?>> rows,
    String? error,
  })> fetchLiveChannelRows({
    required StalkerHandshakeResult handshake,
    required String sourceLabel,
    String customHeader = '',
    int startOrder = 0,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (!handshake.ok || handshake.resolvedEndpoint.isEmpty) {
      return (
        rows: const <Map<String, Object?>>[],
        error: handshake.errorMessage.isNotEmpty
            ? handshake.errorMessage
            : 'Stalker handshake failed',
      );
    }

    final cookieJar = Map<String, String>.from(handshake.cookies);
    final headers = buildHeaders(
      mac: handshake.normalizedMac,
      token: handshake.token,
      customHeader: customHeader,
      referer: buildReferer(handshake.resolvedEndpoint),
      cookies: cookieJar,
    );
    final playbackHeader = buildPlaybackHeaderString(
      mac: handshake.normalizedMac,
      token: handshake.token,
    );

    final client = http.Client();
    try {
      // 1. Load genre map (best-effort)
      final genreMap = <String, String>{};
      try {
        final gResult = await _sendAuthenticatedGet(
          endpoint: handshake.resolvedEndpoint,
          queryParams: const {
            'type': 'itv',
            'action': 'get_genres',
            'JsHttpRequest': '1-xml',
          },
          normalizedMac: handshake.normalizedMac,
          token: handshake.token,
          customHeader: customHeader,
          cookieJar: cookieJar,
          baseHeaders: headers,
          timeout: const Duration(seconds: 12),
          client: client,
        );
        _logForbiddenResponse('get_genres', gResult.uriUsed, gResult.response);
        final gJson = tryParseStalkerJson(gResult.response);
        final rawGenres = gJson?['js'];
        if (rawGenres is List) {
          for (final g in rawGenres) {
            if (g is Map) {
              final gid = (g['id'] ?? '').toString().trim();
              final gtitle = (g['title'] ?? '').toString().trim();
              if (gid.isNotEmpty && gtitle.isNotEmpty) {
                genreMap[gid] = gtitle;
              }
            }
          }
        }
      } catch (_) {}

      // 2. Load all live channels (`get_all_channels`).
      final allResult = await _sendAuthenticatedGet(
        endpoint: handshake.resolvedEndpoint,
        queryParams: const {
          'type': 'itv',
          'action': 'get_all_channels',
          'JsHttpRequest': '1-xml',
        },
        normalizedMac: handshake.normalizedMac,
        token: handshake.token,
        customHeader: customHeader,
        cookieJar: cookieJar,
        baseHeaders: headers,
        timeout: timeout,
        client: client,
      );
      final res = allResult.response;
      final allUri = allResult.uriUsed;
      if (res.statusCode == 401 || res.statusCode == 403) {
        _logForbiddenResponse('get_all_channels', allUri, res);
        if (res.statusCode == 403 && isHtmlResponse(res)) {
          return (
            rows: const <Map<String, Object?>>[],
            error: 'HTTP 403 (provider returned HTML/challenge page)',
          );
        }
        return (
          rows: const <Map<String, Object?>>[],
          error: 'MAC rejected / unauthorized (HTTP ${res.statusCode})',
        );
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return (
          rows: const <Map<String, Object?>>[],
          error: 'Stalker API returned HTTP ${res.statusCode}',
        );
      }
      if (isHtmlResponse(res)) {
        return (
          rows: const <Map<String, Object?>>[],
          error: describeHttpFailure(res),
        );
      }
      final json = tryParseStalkerJson(res);
      final js = json?['js'];
      List<dynamic> list = const [];
      if (js is Map && js['data'] is List) {
        list = js['data'] as List;
      } else if (js is List) {
        list = js;
      }

      final rows = <Map<String, Object?>>[];
      for (int i = 0; i < list.length; i++) {
        final item = list[i];
        if (item is! Map) continue;
        final id = (item['id'] ?? '').toString().trim();
        final name = (item['name'] ?? '').toString().trim();
        if (id.isEmpty || isDummySeparatorChannelName(name)) continue;

        final rawCmd = (item['cmd'] ?? '').toString();
        final streamUrl = cleanStreamCmd(rawCmd);
        if (streamUrl.isEmpty) continue;

        final genreId = (item['tv_genre_id'] ?? '').toString().trim();
        final group = genreMap[genreId] ?? 'Live TV';
        final logo = (item['logo'] ?? '').toString().trim();
        final numVal =
            int.tryParse((item['number'] ?? '').toString()) ?? (startOrder + i + 1);
        final lowerName = name.toLowerCase();
        final lowerGroup = group.toLowerCase();
        final restricted = lowerName.contains('adult') ||
            lowerName.contains('xxx') ||
            lowerGroup.contains('adult') ||
            lowerGroup.contains('xxx') ||
            item['censored'] == 1 ||
            item['censored'] == '1';
        final cls = computeSportsClassification(name, group);

        rows.add({
          'id': 'stk-$sourceLabel-live-$id',
          'num': numVal,
          'name': name,
          'name_lower': lowerName,
          'group_name': group,
          'group_lower': lowerGroup,
          'source_name': sourceLabel,
          'logo': logo,
          'stream_url': streamUrl,
          'epg_channel_id': (item['xmltv_id'] ?? '').toString().trim(),
          'xtream_base_url': '',
          'xtream_user': '',
          'xtream_pass': '',
          'xtream_stream_id': id,
          'custom_header': playbackHeader,
          'is_restricted': restricted ? 1 : 0,
          'sort_index': startOrder + i,
          'region_tag': cls.regionTag,
          'sports_tags': cls.sportsTags,
          'tv_archive':
              (int.tryParse((item['enable_tv_archive'] ?? '0').toString()) ?? 0) > 0
                  ? 1
                  : 0,
          'tv_archive_duration':
              int.tryParse((item['tv_archive_duration'] ?? '0').toString()) ?? 0,
        });
      }

      return (rows: rows, error: null);
    } on TimeoutException {
      return (
        rows: const <Map<String, Object?>>[],
        error: 'Connection timed out fetching Stalker channels',
      );
    } catch (e) {
      return (
        rows: const <Map<String, Object?>>[],
        error: e.toString(),
      );
    } finally {
      client.close();
    }
  }

  /// Fetches VOD Movie categories (`?type=vod&action=get_categories&JsHttpRequest=1-xml`).
  static Future<List<StalkerVodCategory>> fetchVodCategories({
    required StalkerHandshakeResult handshake,
    String rawUrl = '',
    String customHeader = '',
    Duration timeout = const Duration(seconds: 20),
    void Function(String error)? onError,
  }) =>
      _fetchVodOrSeriesCategories(
        handshake: handshake,
        type: 'vod',
        rawUrl: rawUrl,
        customHeader: customHeader,
        timeout: timeout,
        onError: onError,
      );

  /// Fetches Series categories (`?type=series&action=get_categories&JsHttpRequest=1-xml`).
  static Future<List<StalkerVodCategory>> fetchSeriesCategories({
    required StalkerHandshakeResult handshake,
    String rawUrl = '',
    String customHeader = '',
    Duration timeout = const Duration(seconds: 20),
    void Function(String error)? onError,
  }) =>
      _fetchVodOrSeriesCategories(
        handshake: handshake,
        type: 'series',
        rawUrl: rawUrl,
        customHeader: customHeader,
        timeout: timeout,
        onError: onError,
      );

  static Future<List<StalkerVodCategory>> _fetchVodOrSeriesCategories({
    required StalkerHandshakeResult handshake,
    required String type,
    String rawUrl = '',
    String customHeader = '',
    Duration timeout = const Duration(seconds: 20),
    void Function(String error)? onError,
  }) async {
    if (!handshake.ok || handshake.resolvedEndpoint.isEmpty) {
      onError?.call(
        handshake.errorMessage.isNotEmpty
            ? handshake.errorMessage
            : 'Stalker handshake failed',
      );
      return const [];
    }

    final client = http.Client();
    try {
      var activeHs = handshake;
      for (int attempt = 0; attempt < 2; attempt++) {
        if (attempt == 1) {
          final refreshTarget = rawUrl.trim().isNotEmpty
              ? rawUrl.trim()
              : handshake.resolvedEndpoint;
          final freshHs = await getOrRefreshHandshake(
            rawUrl: refreshTarget,
            macAddress: handshake.normalizedMac,
            customHeader: customHeader,
            forceRefresh: true,
          );
          if (!freshHs.ok || freshHs.resolvedEndpoint.isEmpty) {
            onError?.call(
              freshHs.errorMessage.isNotEmpty
                  ? freshHs.errorMessage
                  : 'Stalker handshake failed',
            );
            return const [];
          }
          activeHs = freshHs;
        }

        final cookieJar = Map<String, String>.from(activeHs.cookies);
        final catResult = await _sendAuthenticatedGet(
          endpoint: activeHs.resolvedEndpoint,
          queryParams: {
            'type': type,
            'action': 'get_categories',
            'JsHttpRequest': '1-xml',
          },
          normalizedMac: activeHs.normalizedMac,
          token: activeHs.token,
          customHeader: customHeader,
          cookieJar: cookieJar,
          timeout: timeout,
          client: client,
        );
        final res = catResult.response;
        final uri = catResult.uriUsed;
        if (isChallengeOrAuthFailure(res)) {
          _logForbiddenResponse('get_categories($type)', uri, res);
          if (attempt == 0) continue;
          onError?.call(describeHttpFailure(res));
          return const [];
        }
        if (res.statusCode < 200 || res.statusCode >= 300) {
          onError?.call('Stalker API returned HTTP ${res.statusCode}');
          return const [];
        }
        final json = tryParseStalkerJson(res);
        final js = json?['js'];
        if (js is! List) return const [];

        final out = <StalkerVodCategory>[];
        for (final raw in js) {
          if (raw is! Map) continue;
          final id = (raw['id'] ?? '').toString().trim();
          final title = (raw['title'] ?? raw['name'] ?? '').toString().trim();
          if (id.isEmpty && title.isEmpty) continue;
          out.add(StalkerVodCategory(
            id: id,
            title: title.isEmpty ? 'Uncategorized' : title,
            alias: (raw['alias'] ?? '').toString().trim(),
            isCensored: (raw['censored'] ?? '0').toString() == '1',
          ));
        }
        return out;
      }
      return const [];
    } catch (e) {
      onError?.call(e.toString());
      return const [];
    } finally {
      client.close();
    }
  }

  /// Fetches a page of VOD Movies (`?type=vod&action=get_ordered_list&category=<id>&p=<page>&sortby=added&JsHttpRequest=1-xml`).
  static Future<StalkerPaginatedResult> fetchVodItems({
    required StalkerHandshakeResult handshake,
    required String categoryId,
    int page = 1,
    String categoryName = '',
    String rawUrl = '',
    String customHeader = '',
    Duration timeout = const Duration(seconds: 20),
    http.Client? client,
    void Function(String error)? onError,
  }) =>
      _fetchOrderedList(
        handshake: handshake,
        type: 'vod',
        categoryId: categoryId,
        categoryName: categoryName,
        page: page,
        rawUrl: rawUrl,
        customHeader: customHeader,
        timeout: timeout,
        sharedClient: client,
        onError: onError,
      );

  /// Fetches a page of Series (`?type=series&action=get_ordered_list&category=<id>&p=<page>&sortby=added&JsHttpRequest=1-xml`).
  static Future<StalkerPaginatedResult> fetchSeriesItems({
    required StalkerHandshakeResult handshake,
    required String categoryId,
    int page = 1,
    String categoryName = '',
    String rawUrl = '',
    String customHeader = '',
    Duration timeout = const Duration(seconds: 20),
    http.Client? client,
    void Function(String error)? onError,
  }) =>
      _fetchOrderedList(
        handshake: handshake,
        type: 'series',
        categoryId: categoryId,
        categoryName: categoryName,
        page: page,
        rawUrl: rawUrl,
        customHeader: customHeader,
        timeout: timeout,
        sharedClient: client,
        onError: onError,
      );

  static Future<StalkerPaginatedResult> _fetchOrderedList({
    required StalkerHandshakeResult handshake,
    required String type,
    required String categoryId,
    required String categoryName,
    required int page,
    String rawUrl = '',
    String customHeader = '',
    Duration timeout = const Duration(seconds: 20),
    http.Client? sharedClient,
    void Function(String error)? onError,
  }) async {
    if (!handshake.ok || handshake.resolvedEndpoint.isEmpty) {
      onError?.call(
        handshake.errorMessage.isNotEmpty
            ? handshake.errorMessage
            : 'Stalker handshake failed',
      );
      return StalkerPaginatedResult(
        items: const [],
        totalItems: 0,
        maxPageItems: 0,
        page: page,
      );
    }

    final client = sharedClient ?? http.Client();
    try {
      var activeHs = handshake;
      for (int hsAttempt = 0; hsAttempt < 2; hsAttempt++) {
        if (hsAttempt == 1) {
          final refreshTarget = rawUrl.trim().isNotEmpty
              ? rawUrl.trim()
              : handshake.resolvedEndpoint;
          final freshHs = await getOrRefreshHandshake(
            rawUrl: refreshTarget,
            macAddress: handshake.normalizedMac,
            customHeader: customHeader,
            forceRefresh: true,
          );
          if (!freshHs.ok || freshHs.resolvedEndpoint.isEmpty) {
            onError?.call(
              freshHs.errorMessage.isNotEmpty
                  ? freshHs.errorMessage
                  : 'Stalker handshake failed',
            );
            return StalkerPaginatedResult(
              items: const [],
              totalItems: 0,
              maxPageItems: 0,
              page: page,
            );
          }
          activeHs = freshHs;
        }

        final cookieJar = Map<String, String>.from(activeHs.cookies);
        final headers = buildHeaders(
          mac: activeHs.normalizedMac,
          token: activeHs.token,
          customHeader: customHeader,
          referer: buildReferer(activeHs.resolvedEndpoint),
          cookies: cookieJar,
        );
        final uri = buildActionUri(activeHs.resolvedEndpoint, {
          'type': type,
          'action': 'get_ordered_list',
          'category': categoryId.isEmpty ? '*' : categoryId,
          'p': '$page',
          'sortby': 'added',
          'JsHttpRequest': '1-xml',
        });

        final originUri = Uri.tryParse(activeHs.resolvedEndpoint);
        final origin = (originUri != null &&
                originUri.hasScheme &&
                originUri.host.isNotEmpty)
            ? '${originUri.scheme}://${originUri.host}${originUri.hasPort ? ':${originUri.port}' : ''}'
            : '';

        http.Response? res;
        for (int attempt = 0; attempt < 2; attempt++) {
          res = await _getWithRedirects(
            uri,
            headers: headers,
            normalizedMac: activeHs.normalizedMac,
            cookieJar: cookieJar,
            timeout: timeout,
            client: client,
          );
          if ((res.statusCode == 429 || res.statusCode == 503) && attempt == 0) {
            await Future<void>.delayed(const Duration(milliseconds: 1500));
            continue;
          }
          break;
        }
        if (res != null && isChallengeOrAuthFailure(res)) {
          _logForbiddenResponse('get_ordered_list($type)', uri, res);
          if (hsAttempt == 0) continue;
          onError?.call(describeHttpFailure(res));
          return StalkerPaginatedResult(
            items: const [],
            totalItems: 0,
            maxPageItems: 0,
            page: page,
          );
        }
        if (res == null || res.statusCode < 200 || res.statusCode >= 300) {
          if (res != null) {
            onError?.call('Stalker API returned HTTP ${res.statusCode}');
          }
          return StalkerPaginatedResult(
            items: const [],
            totalItems: 0,
            maxPageItems: 0,
            page: page,
          );
        }

        final json = tryParseStalkerJson(res);
        final js = json?['js'];
        if (js is! Map) {
          return StalkerPaginatedResult(
            items: const [],
            totalItems: 0,
            maxPageItems: 0,
            page: page,
          );
        }

        final totalItems = _parseDynamicInt(js['total_items']);
        final maxPageItems = _parseDynamicInt(js['max_page_items']);
        final rawList = js['data'];
        if (rawList is! List) {
          return StalkerPaginatedResult(
            items: const [],
            totalItems: totalItems,
            maxPageItems: maxPageItems,
            page: page,
          );
        }

        final isSeries = type == 'series';
        final items = <StalkerVodItem>[];
        for (final raw in rawList) {
          if (raw is! Map) continue;
          final id = (raw['id'] ?? '').toString().trim();
          if (id.isEmpty) continue;
          final name =
              (raw['name'] ?? raw['o_name'] ?? 'Untitled').toString().trim();
          final itemCatId = (raw['category_id'] ?? categoryId).toString().trim();
          final rawPoster =
              (raw['screenshot_uri'] ?? raw['pic'] ?? raw['cover'] ?? '')
                  .toString()
                  .trim();
          final posterUrl = _resolveMediaUrl(rawPoster, origin);
          final rawAdded = (raw['added'] ?? '').toString().trim();
          final genre = (raw['genres_str'] ?? raw['genre'] ?? categoryName)
              .toString()
              .trim();
          final itemIsSeries = isSeries || isSeriesEntry(raw);

          items.add(StalkerVodItem(
            id: id,
            name: name,
            categoryId: itemCatId,
            categoryName: categoryName,
            cmd: (raw['cmd'] ?? '').toString().trim(),
            posterUrl: posterUrl,
            description:
                (raw['description'] ?? raw['plot'] ?? '').toString().trim(),
            genre: genre,
            year: (raw['year'] ?? '').toString().trim(),
            rating: (raw['rating_imdb'] ?? raw['rating_kinopoisk'] ?? '')
                .toString()
                .trim(),
            duration: (raw['time'] ?? '').toString().trim(),
            addedTs: _parseAddedTs(rawAdded),
            tmdbId: (raw['tmdb_id'] ?? '').toString().trim(),
            isSeries: itemIsSeries,
          ));
        }

        return StalkerPaginatedResult(
          items: items,
          totalItems: totalItems,
          maxPageItems: maxPageItems,
          page: page,
        );
      }
      return StalkerPaginatedResult(
        items: const [],
        totalItems: 0,
        maxPageItems: 0,
        page: page,
      );
    } catch (e) {
      onError?.call(e.toString());
      return StalkerPaginatedResult(
        items: const [],
        totalItems: 0,
        maxPageItems: 0,
        page: page,
      );
    } finally {
      if (sharedClient == null) {
        client.close();
      }
    }
  }

  /// Fetches seasons and episodes on demand for a unified Stalker `type=vod`
  /// series/folder item via `?type=vod&action=get_ordered_list&movie_id=<id>`.
  /// Supports single-level episode lists, two-level season -> episode lists,
  /// and inline `series` episode-number arrays.
  static Future<List<StalkerVodSeason>> fetchVodEpisodes({
    required String endpoint,
    required String macAddress,
    required String movieId,
    String type = 'vod',
    String fallbackCmd = '',
    String customHeader = '',
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final cleanMovieId = movieId.trim();
    if (endpoint.trim().isEmpty ||
        macAddress.trim().isEmpty ||
        cleanMovieId.isEmpty) {
      return const [];
    }

    for (int attempt = 0; attempt < 2; attempt++) {
      final hs = await getOrRefreshHandshake(
        rawUrl: endpoint,
        macAddress: macAddress,
        customHeader: customHeader,
        forceRefresh: attempt > 0,
      );
      if (!hs.ok) continue;

      final client = http.Client();
      try {
        final topRows = await _fetchMovieOrderedListAllPages(
          handshake: hs,
          type: type,
          movieId: cleanMovieId,
          customHeader: customHeader,
          timeout: timeout,
          client: client,
        );
        if (topRows.isEmpty) {
          if (attempt == 0) continue;
          return const [];
        }

        final seasonsOut = <StalkerVodSeason>[];
        final directEpisodes = <StalkerVodEpisode>[];

        for (int i = 0; i < topRows.length; i++) {
          final row = topRows[i];
          final rowId = (row['id'] ?? '').toString().trim();
          final rowName =
              (row['name'] ?? row['title'] ?? '').toString().trim();
          final rowCmd = (row['cmd'] ?? '').toString().trim();
          final isSeasonFlag = row['is_season'] == 1 ||
              row['is_season'] == '1' ||
              row['is_season'] == true;
          final rawSeries = row['series'];
          final seriesNums = _extractSeriesNumbers(rawSeries);
          final seasonNum = _parseDynamicInt(
            row['season_number'] ??
                row['season_num'] ??
                row['season'] ??
                _extractTrailingNumber(rowName),
          );

          if (isSeasonFlag ||
              (rowCmd.isEmpty && seriesNums.isEmpty && rowId.isNotEmpty)) {
            final sNum = seasonNum > 0 ? seasonNum : (seasonsOut.length + 1);
            final sTitle = rowName.isNotEmpty ? rowName : 'Season $sNum';
            final epRows = await _fetchMovieOrderedListAllPages(
              handshake: hs,
              type: type,
              movieId: cleanMovieId,
              seasonId: rowId,
              customHeader: customHeader,
              timeout: timeout,
              client: client,
            );
            final eps = <StalkerVodEpisode>[];
            for (int j = 0; j < epRows.length; j++) {
              final epRow = epRows[j];
              final epCmd = (epRow['cmd'] ?? '').toString().trim();
              final epId =
                  (epRow['id'] ?? '${rowId}_ep_${j + 1}').toString().trim();
              final epSeriesNums = _extractSeriesNumbers(epRow['series']);
              final epNum = _parseDynamicInt(
                epRow['series_number'] ??
                    epRow['episode_num'] ??
                    epRow['episode'] ??
                    epRow['number'],
              );
              final epName = (epRow['name'] ?? epRow['title'] ?? '').toString().trim();
              if (epSeriesNums.isNotEmpty && epCmd.isNotEmpty) {
                for (final sn in epSeriesNums) {
                  eps.add(StalkerVodEpisode(
                    id: '${epId}_$sn',
                    seasonNumber: sNum,
                    episodeNumber: sn,
                    title: epName.isNotEmpty ? '$epName - Ep $sn' : 'Episode $sn',
                    cmd: epCmd,
                    seriesNumber: '$sn',
                    plot: (epRow['description'] ?? epRow['plot'] ?? '').toString().trim(),
                    duration: (epRow['time'] ?? '').toString().trim(),
                    posterUrl: (epRow['screenshot_uri'] ?? epRow['pic'] ?? '').toString().trim(),
                  ));
                }
              } else if (epCmd.isNotEmpty) {
                eps.add(StalkerVodEpisode(
                  id: epId,
                  seasonNumber: sNum,
                  episodeNumber: epNum > 0 ? epNum : (j + 1),
                  title: epName.isNotEmpty ? epName : 'Episode ${j + 1}',
                  cmd: epCmd,
                  plot: (epRow['description'] ?? epRow['plot'] ?? '').toString().trim(),
                  duration: (epRow['time'] ?? '').toString().trim(),
                  posterUrl: (epRow['screenshot_uri'] ?? epRow['pic'] ?? '').toString().trim(),
                ));
              }
            }
            if (eps.isNotEmpty) {
              seasonsOut.add(StalkerVodSeason(
                seasonNumber: sNum,
                title: sTitle,
                episodes: eps,
              ));
            } else if (seriesNums.isNotEmpty &&
                (rowCmd.isNotEmpty || fallbackCmd.trim().isNotEmpty)) {
              final useCmd = rowCmd.isNotEmpty ? rowCmd : fallbackCmd.trim();
              seasonsOut.add(StalkerVodSeason(
                seasonNumber: sNum,
                title: sTitle,
                episodes: [
                  for (final sn in seriesNums)
                    StalkerVodEpisode(
                      id: '${rowId}_$sn',
                      seasonNumber: sNum,
                      episodeNumber: sn,
                      title: 'Episode $sn',
                      cmd: useCmd,
                      seriesNumber: '$sn',
                    ),
                ],
              ));
            }
            continue;
          }

          if (seriesNums.isNotEmpty) {
            final useCmd = rowCmd.isNotEmpty ? rowCmd : fallbackCmd.trim();
            if (useCmd.isNotEmpty) {
              final sNum = seasonNum > 0 ? seasonNum : (seasonsOut.length + 1);
              seasonsOut.add(StalkerVodSeason(
                seasonNumber: sNum,
                title: rowName.isNotEmpty ? rowName : 'Season $sNum',
                episodes: [
                  for (final sn in seriesNums)
                    StalkerVodEpisode(
                      id: '${rowId.isNotEmpty ? rowId : cleanMovieId}_s${sNum}_e$sn',
                      seasonNumber: sNum,
                      episodeNumber: sn,
                      title: 'Episode $sn',
                      cmd: useCmd,
                      seriesNumber: '$sn',
                      plot: (row['description'] ?? row['plot'] ?? '').toString().trim(),
                      duration: (row['time'] ?? '').toString().trim(),
                      posterUrl: (row['screenshot_uri'] ?? row['pic'] ?? '').toString().trim(),
                    ),
                ],
              ));
              continue;
            }
          }

          if (rowCmd.isNotEmpty) {
            final epNum = _parseDynamicInt(
              row['series_number'] ??
                  row['episode_num'] ??
                  row['episode'] ??
                  row['number'],
            );
            final sNum = seasonNum > 0 ? seasonNum : 1;
            directEpisodes.add(StalkerVodEpisode(
              id: rowId.isNotEmpty ? rowId : '${cleanMovieId}_ep_${i + 1}',
              seasonNumber: sNum,
              episodeNumber: epNum > 0 ? epNum : (i + 1),
              title: rowName.isNotEmpty ? rowName : 'Episode ${i + 1}',
              cmd: rowCmd,
              plot: (row['description'] ?? row['plot'] ?? '').toString().trim(),
              duration: (row['time'] ?? '').toString().trim(),
              posterUrl: (row['screenshot_uri'] ?? row['pic'] ?? '').toString().trim(),
            ));
          }
        }

        if (directEpisodes.isNotEmpty) {
          final bySeason = <int, List<StalkerVodEpisode>>{};
          for (final ep in directEpisodes) {
            bySeason.putIfAbsent(ep.seasonNumber, () => []).add(ep);
          }
          final sortedKeys = bySeason.keys.toList()..sort();
          for (final sNum in sortedKeys) {
            final eps = bySeason[sNum]!
              ..sort((a, b) => a.episodeNumber.compareTo(b.episodeNumber));
            seasonsOut.add(StalkerVodSeason(
              seasonNumber: sNum,
              title: 'Season $sNum',
              episodes: eps,
            ));
          }
        }

        if (seasonsOut.isNotEmpty) return seasonsOut;
      } finally {
        client.close();
      }
    }
    return const [];
  }

  static Future<List<Map<String, dynamic>>> _fetchMovieOrderedListAllPages({
    required StalkerHandshakeResult handshake,
    required String type,
    required String movieId,
    String seasonId = '',
    String customHeader = '',
    Duration timeout = const Duration(seconds: 20),
    required http.Client client,
  }) async {
    const int maxPages = 100;
    final cookieJar = Map<String, String>.from(handshake.cookies);
    final headers = buildHeaders(
      mac: handshake.normalizedMac,
      token: handshake.token,
      customHeader: customHeader,
      referer: buildReferer(handshake.resolvedEndpoint),
      cookies: cookieJar,
    );
    final out = <Map<String, dynamic>>[];
    final seenIds = <String>{};

    for (int page = 1; page <= maxPages; page++) {
      final params = <String, String>{
        'type': type,
        'action': 'get_ordered_list',
        'movie_id': movieId,
        'p': '$page',
        'sortby': 'number',
        'JsHttpRequest': '1-xml',
      };
      if (seasonId.trim().isNotEmpty) {
        params['season_id'] = seasonId.trim();
      }
      final uri = buildActionUri(handshake.resolvedEndpoint, params);
      try {
        final res = await _getWithRedirects(
          uri,
          headers: headers,
          normalizedMac: handshake.normalizedMac,
          cookieJar: cookieJar,
          timeout: timeout,
          client: client,
        );
        _logForbiddenResponse('get_ordered_list(movie_id=$movieId)', uri, res);
        if (res.statusCode < 200 || res.statusCode >= 300) break;
        final json = tryParseStalkerJson(res);
        final js = json?['js'];
        if (js is! Map) break;
        final rawList = js['data'];
        if (rawList is! List || rawList.isEmpty) break;
        final totalItems = _parseDynamicInt(js['total_items']);
        final maxPageItems = _parseDynamicInt(js['max_page_items']);

        int added = 0;
        for (final item in rawList) {
          if (item is! Map) continue;
          final map = Map<String, dynamic>.from(item);
          final key = (map['id'] ?? '${map['name']}_${map['cmd']}').toString();
          if (key.isNotEmpty && !seenIds.add(key)) continue;
          out.add(map);
          added++;
        }
        if (added == 0) break;
        final effPageSize = maxPageItems > 0 ? maxPageItems : rawList.length;
        if (totalItems <= 0 || (page * effPageSize) >= totalItems) break;
      } catch (_) {
        break;
      }
    }
    return out;
  }

  static List<int> _extractSeriesNumbers(dynamic rawSeries) {
    final nums = <int>[];
    if (rawSeries is List) {
      for (final entry in rawSeries) {
        final n = _parseDynamicInt(entry);
        if (n > 0) nums.add(n);
      }
    }
    return nums;
  }

  static int _extractTrailingNumber(String text) {
    final match = RegExp(r'(\d+)\s*$').firstMatch(text.trim());
    if (match == null) return 0;
    return int.tryParse(match.group(1)!) ?? 0;
  }

  /// Resolves a Stalker VOD `cmd` (and optional `seriesNumber`) using a cached
  /// or refreshed handshake, returning both the playable URL and auth headers.
  static Future<({String url, Map<String, String> headers})?>
      resolvePlaybackLink({
    required String endpoint,
    required String macAddress,
    required String cmd,
    String type = 'vod',
    String seriesNumber = '',
    String customHeader = '',
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final cleanCmd = cmd.trim();
    if (endpoint.trim().isEmpty ||
        macAddress.trim().isEmpty ||
        cleanCmd.isEmpty) {
      return null;
    }
    for (int attempt = 0; attempt < 2; attempt++) {
      final hs = await getOrRefreshHandshake(
        rawUrl: endpoint,
        macAddress: macAddress,
        customHeader: customHeader,
        forceRefresh: attempt > 0,
      );
      if (!hs.ok) continue;
      final resolved = await createLink(
        handshake: hs,
        cmd: cleanCmd,
        type: type,
        seriesNumber: seriesNumber,
        customHeader: customHeader,
        timeout: timeout,
      );
      if (resolved != null && resolved.trim().isNotEmpty) {
        final headers = buildHeaders(
          mac: hs.normalizedMac,
          token: hs.token,
          customHeader: customHeader,
          referer: buildReferer(hs.resolvedEndpoint),
          cookies: hs.cookies,
        );
        return (url: resolved.trim(), headers: headers);
      }
    }
    return null;
  }

  /// Resolves a Stalker VOD `cmd` into a playable stream URL via
  /// `?type=vod&action=create_link&cmd=<cmd>&JsHttpRequest=1-xml`.
  static Future<String?> createLink({
    required StalkerHandshakeResult handshake,
    required String cmd,
    String type = 'vod',
    String seriesNumber = '',
    String customHeader = '',
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final trimmedCmd = cmd.trim();
    if (!handshake.ok ||
        handshake.resolvedEndpoint.isEmpty ||
        trimmedCmd.isEmpty) {
      return null;
    }

    final cookieJar = Map<String, String>.from(handshake.cookies);
    final headers = buildHeaders(
      mac: handshake.normalizedMac,
      token: handshake.token,
      customHeader: customHeader,
      referer: buildReferer(handshake.resolvedEndpoint),
      cookies: cookieJar,
    );
    final params = <String, String>{
      'type': type,
      'action': 'create_link',
      'cmd': trimmedCmd,
      'JsHttpRequest': '1-xml',
    };
    if (seriesNumber.trim().isNotEmpty) {
      params['series'] = seriesNumber.trim();
    }

    final client = http.Client();
    try {
      final linkResult = await _sendAuthenticatedGet(
        endpoint: handshake.resolvedEndpoint,
        queryParams: params,
        normalizedMac: handshake.normalizedMac,
        token: handshake.token,
        customHeader: customHeader,
        cookieJar: cookieJar,
        baseHeaders: headers,
        timeout: timeout,
        client: client,
      );
      final res = linkResult.response;
      final uri = linkResult.uriUsed;
      _logForbiddenResponse('create_link($type)', uri, res);
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final json = tryParseStalkerJson(res);
      final js = json?['js'];
      String rawLink = '';
      if (js is Map) {
        rawLink = (js['cmd'] ?? js['url'] ?? '').toString().trim();
      } else if (js is String) {
        rawLink = js.trim();
      }
      if (rawLink.isEmpty) return null;
      final cleaned = cleanStreamCmd(rawLink);
      return cleaned.isEmpty ? null : cleaned;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  static String _resolveMediaUrl(String raw, String origin) {
    if (raw.isEmpty) return '';
    if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
    if (origin.isEmpty) return raw;
    return raw.startsWith('/') ? '$origin$raw' : '$origin/$raw';
  }

  static int _parseDynamicInt(dynamic val) {
    if (val is int) return val;
    if (val is num) return val.toInt();
    return int.tryParse((val ?? '').toString().trim()) ?? 0;
  }

  static int _parseAddedTs(String raw) {
    if (raw.isEmpty) return 0;
    final asInt = int.tryParse(raw);
    if (asInt != null) return asInt;
    final dt = DateTime.tryParse(raw);
    if (dt != null) return dt.millisecondsSinceEpoch ~/ 1000;
    return 0;
  }
  static String _formatNetworkError(Object e) {
    if (e is TimeoutException) return 'Timed out';
    if (e is FormatException) return 'Invalid JSON / HTML response';
    final msg = e.toString();
    final lower = msg.toLowerCase();
    if (lower.contains('socketexception') || lower.contains('failed host lookup')) {
      return 'DNS / Socket error';
    }
    if (lower.contains('handshakeexception') || lower.contains('certificate')) {
      return 'TLS Handshake error';
    }
    final sanitized = msg
        .replaceAll(RegExp(r'Bearer\s+[A-Za-z0-9\-._~+/]+=*', caseSensitive: false), 'Bearer [redacted]')
        .replaceAll(RegExp(r'mac=[^;\s&]+', caseSensitive: false), 'mac=[redacted]')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return sanitized.length > 100 ? '${sanitized.substring(0, 100)}...' : sanitized;
  }

  /// Runs a non-blocking, stage-by-stage Stalker diagnostic with a hard 7s
  /// per-stage timeout and live progress callbacks.
  static Future<StalkerDiagnosticReport> runStageByStageDiagnostic({
    required String sourceName,
    required String rawUrl,
    required String macAddress,
    String serialNumber = '',
    String deviceId = '',
    String deviceId2 = '',
    String signature = '',
    String customHeader = '',
    StalkerCancelToken? cancelToken,
    Duration stageTimeout = const Duration(seconds: 7),
    void Function(StalkerDiagnosticReport report)? onUpdate,
  }) async {
    final token = cancelToken ?? StalkerCancelToken();
    final normMac = normalizeMac(macAddress);
    final totalSw = Stopwatch()..start();

    var stages = <StalkerDiagnosticStage>[
      const StalkerDiagnosticStage(
        stepNumber: 1,
        name: 'DNS / Connect',
        status: StalkerStageStatus.pending,
        detail: 'Waiting...',
      ),
      const StalkerDiagnosticStage(
        stepNumber: 2,
        name: 'Handshake (action=handshake)',
        status: StalkerStageStatus.pending,
        detail: 'Waiting...',
      ),
      const StalkerDiagnosticStage(
        stepNumber: 3,
        name: 'Get Profile (action=get_profile)',
        status: StalkerStageStatus.pending,
        detail: 'Waiting...',
      ),
      const StalkerDiagnosticStage(
        stepNumber: 4,
        name: 'Catalog Probe (get_genres / get_categories)',
        status: StalkerStageStatus.pending,
        detail: 'Waiting...',
      ),
    ];

    String resolvedEndpoint = '';
    bool overallOk = false;

    StalkerDiagnosticReport emit({
      required bool isRunning,
      required String summary,
    }) {
      final report = StalkerDiagnosticReport(
        sourceName: sourceName,
        portalUrl: rawUrl.trim(),
        resolvedEndpoint: resolvedEndpoint,
        stages: List<StalkerDiagnosticStage>.unmodifiable(stages),
        isRunning: isRunning,
        isCancelled: token.isCancelled,
        overallOk: overallOk,
        totalLatencyMs: totalSw.elapsedMilliseconds,
        summary: summary,
      );
      onUpdate?.call(report);
      return report;
    }

    void updateStage(
      int index, {
      required StalkerStageStatus status,
      int? httpStatus,
      int latencyMs = 0,
      required String detail,
    }) {
      stages[index] = StalkerDiagnosticStage(
        stepNumber: stages[index].stepNumber,
        name: stages[index].name,
        status: status,
        httpStatus: httpStatus,
        latencyMs: latencyMs,
        detail: detail,
      );
    }

    if (normMac.isEmpty) {
      updateStage(0, status: StalkerStageStatus.failed, detail: 'Missing MAC address');
      for (int i = 1; i < 4; i++) {
        updateStage(i, status: StalkerStageStatus.skipped, detail: 'Skipped');
      }
      totalSw.stop();
      return emit(isRunning: false, summary: 'Invalid MAC address');
    }

    final parsedInfo = _parsePortalBase(rawUrl);
    if (parsedInfo == null) {
      updateStage(0, status: StalkerStageStatus.failed, detail: 'Invalid portal URL');
      for (int i = 1; i < 4; i++) {
        updateStage(i, status: StalkerStageStatus.skipped, detail: 'Skipped');
      }
      totalSw.stop();
      return emit(isRunning: false, summary: 'Invalid Stalker Portal URL');
    }

    final client = http.Client();
    token.attachClient(client);

    try {
      // ── Stage 1: DNS / Connect ─────────────────────────────────────────────
      updateStage(0, status: StalkerStageStatus.running, detail: 'Connecting...');
      emit(isRunning: true, summary: 'Stage 1/4: DNS / Connect...');
      if (token.isCancelled) {
        return emit(isRunning: false, summary: 'Cancelled');
      }

      final connectUri = Uri.parse('${parsedInfo.host}${parsedInfo.basePath}/c/');
      final stage1Sw = Stopwatch()..start();
      try {
        final probeRes = await _getWithRedirects(
          connectUri,
          headers: buildHeaders(
            mac: normMac,
            customHeader: customHeader,
            referer: '${parsedInfo.host}${parsedInfo.basePath}/c/',
          ),
          normalizedMac: normMac,
          timeout: stageTimeout,
          client: client,
        ).timeout(stageTimeout);
        stage1Sw.stop();
        final hostLabel = Uri.tryParse(rawUrl.trim())?.host ?? parsedInfo.host;
        updateStage(
          0,
          status: StalkerStageStatus.success,
          httpStatus: probeRes.statusCode,
          latencyMs: stage1Sw.elapsedMilliseconds,
          detail: 'Reachable ($hostLabel) • HTTP ${probeRes.statusCode} • ${stage1Sw.elapsedMilliseconds}ms',
        );
      } catch (e) {
        stage1Sw.stop();
        if (token.isCancelled) {
          updateStage(0, status: StalkerStageStatus.cancelled, detail: 'Cancelled');
          return emit(isRunning: false, summary: 'Cancelled');
        }
        final errText = _formatNetworkError(e);
        updateStage(
          0,
          status: StalkerStageStatus.failed,
          latencyMs: stage1Sw.elapsedMilliseconds,
          detail: '$errText (${stage1Sw.elapsedMilliseconds}ms)',
        );
        for (int i = 1; i < 4; i++) {
          updateStage(i, status: StalkerStageStatus.skipped, detail: 'Skipped (Stage 1 failed)');
        }
        totalSw.stop();
        return emit(isRunning: false, summary: errText);
      }

      if (token.isCancelled) {
        return emit(isRunning: false, summary: 'Cancelled');
      }

      // ── Stage 2: Handshake (action=handshake) ──────────────────────────────
      updateStage(1, status: StalkerStageStatus.running, detail: 'Running handshake...');
      emit(isRunning: true, summary: 'Stage 2/4: Handshake...');

      // Ordered probe: primary stalker_portal/server/load.php (or entered .php),
      // then fallback /server/load.php, /portal.php, and /c/ path detection once on 404/403.
      final base = '${parsedInfo.host}${parsedInfo.basePath}';
      final probeOrder = <String>[];
      final seenProbe = <String>{};
      void addProbe(String u) {
        final k = u.trim().toLowerCase();
        if (u.trim().isNotEmpty && seenProbe.add(k)) probeOrder.add(u.trim());
      }

      if (parsedInfo.isPhpPath) {
        addProbe('${parsedInfo.host}${parsedInfo.cleanPath}');
      }
      addProbe('$base/stalker_portal/server/load.php');
      addProbe('$base/server/load.php');
      addProbe('$base/portal.php');
      addProbe('${parsedInfo.host}/stalker_portal/server/load.php');
      addProbe('${parsedInfo.host}/server/load.php');

      final cookieJar = <String, String>{};
      String hsToken = '';
      int? lastHsStatus;
      String lastHsError = 'Handshake failed';
      final stage2Sw = Stopwatch()..start();

      for (int idx = 0; idx < probeOrder.length; idx++) {
        if (token.isCancelled) {
          updateStage(1, status: StalkerStageStatus.cancelled, detail: 'Cancelled');
          return emit(isRunning: false, summary: 'Cancelled');
        }
        final endpoint = probeOrder[idx];
        final referer = buildReferer(endpoint);
        final headers = buildHeaders(
          mac: normMac,
          customHeader: customHeader,
          referer: referer,
          cookies: cookieJar,
        );
        final hsParams = <String, String>{
          'type': 'stb',
          'action': 'handshake',
          'token': '',
          'prehash': '0',
          'JsHttpRequest': '1-xml',
        };
        if (serialNumber.trim().isNotEmpty) {
          hsParams['sn'] = serialNumber.trim();
        }
        final hsUri = buildActionUri(endpoint, hsParams);

        try {
          final res = await _getWithRedirects(
            hsUri,
            headers: headers,
            normalizedMac: normMac,
            cookieJar: cookieJar,
            timeout: stageTimeout,
            client: client,
          ).timeout(stageTimeout);
          lastHsStatus = res.statusCode;

          if (res.statusCode == 403) {
            _logForbiddenResponse('diag_handshake', hsUri, res);
            lastHsError = classify403Response(res);
            // Fallback probe on 404/403 continues to next candidate
            continue;
          }
          if (res.statusCode == 404) {
            lastHsError = 'HTTP 404 ($endpoint)';
            continue;
          }
          if (res.statusCode == 401) {
            lastHsError = 'HTTP 401 Unauthorized';
            continue;
          }
          if (res.statusCode < 200 || res.statusCode >= 300) {
            lastHsError = 'HTTP ${res.statusCode}';
            continue;
          }
          if (isHtmlResponse(res)) {
            lastHsError = describeHttpFailure(res);
            continue;
          }
          final bodyText = utf8.decode(res.bodyBytes, allowMalformed: true).trim();
          final dynamic decoded = jsonDecode(bodyText);
          if (decoded is! Map) {
            lastHsError = 'Invalid JSON structure';
            continue;
          }
          final map = Map<String, dynamic>.from(decoded);
          final tok = _extractToken(map);
          if (tok.isNotEmpty || map.containsKey('js')) {
            resolvedEndpoint = endpoint;
            hsToken = tok;
            break;
          }
          lastHsError = 'Missing token/js in response';
        } on FormatException {
          lastHsError = 'FormatException: HTML/non-JSON returned';
          continue;
        } catch (e) {
          if (token.isCancelled) {
            updateStage(1, status: StalkerStageStatus.cancelled, detail: 'Cancelled');
            return emit(isRunning: false, summary: 'Cancelled');
          }
          lastHsError = _formatNetworkError(e);
          continue;
        }
      }
      stage2Sw.stop();

      if (resolvedEndpoint.isEmpty) {
        updateStage(
          1,
          status: StalkerStageStatus.failed,
          httpStatus: lastHsStatus,
          latencyMs: stage2Sw.elapsedMilliseconds,
          detail: '$lastHsError (${stage2Sw.elapsedMilliseconds}ms)',
        );
        for (int i = 2; i < 4; i++) {
          updateStage(i, status: StalkerStageStatus.skipped, detail: 'Skipped (Handshake failed)');
        }
        totalSw.stop();
        return emit(isRunning: false, summary: lastHsError);
      }

      updateStage(
        1,
        status: hsToken.isNotEmpty ? StalkerStageStatus.success : StalkerStageStatus.warning,
        httpStatus: lastHsStatus ?? 200,
        latencyMs: stage2Sw.elapsedMilliseconds,
        detail: 'HTTP ${lastHsStatus ?? 200} • Token: ${hsToken.isNotEmpty ? 'Yes' : 'No'} • ${stage2Sw.elapsedMilliseconds}ms',
      );

      if (token.isCancelled) {
        return emit(isRunning: false, summary: 'Cancelled');
      }

      // ── Stage 3: Get Profile (action=get_profile) ──────────────────────────
      updateStage(2, status: StalkerStageStatus.running, detail: 'Fetching profile...');
      emit(isRunning: true, summary: 'Stage 3/4: Get Profile...');

      final referer = buildReferer(resolvedEndpoint);
      final authedHeaders = buildHeaders(
        mac: normMac,
        token: hsToken,
        customHeader: customHeader,
        referer: referer,
        cookies: cookieJar,
      );
      final deviceIds = deriveDeviceIds(
        normMac,
        serialNumber: serialNumber,
        deviceId: deviceId,
        deviceId2: deviceId2,
        signature: signature,
      );
      final deviceProof = _formatDeviceProof(deviceIds);
      final profileUri =
          buildActionUri(resolvedEndpoint, _buildProfileQueryParams(deviceIds));

      final stage3Sw = Stopwatch()..start();
      bool profileAccepted = false;
      String profileSummary = '';
      String stage3Error = '';
      int? stage3Status;
      try {
        final profRes = await _getWithRedirects(
          profileUri,
          headers: authedHeaders,
          normalizedMac: normMac,
          cookieJar: cookieJar,
          timeout: stageTimeout,
          client: client,
        ).timeout(stageTimeout);
        stage3Sw.stop();
        stage3Status = profRes.statusCode;

        if (profRes.statusCode == 403) {
          _logForbiddenResponse('diag_get_profile', profileUri, profRes);
          stage3Error = '${classify403Response(profRes)} • $deviceProof';
        } else if (profRes.statusCode == 401) {
          stage3Error = 'HTTP 401 • MAC/Device rejected (No) • $deviceProof';
        } else if (profRes.statusCode < 200 || profRes.statusCode >= 300) {
          stage3Error = 'HTTP ${profRes.statusCode} • $deviceProof';
        } else if (isHtmlResponse(profRes)) {
          stage3Error = '${describeHttpFailure(profRes)} • $deviceProof';
        } else {
          final bodyText = utf8.decode(profRes.bodyBytes, allowMalformed: true).trim();
          final dynamic decoded = jsonDecode(bodyText);
          if (decoded is Map) {
            final map = Map<String, dynamic>.from(decoded);
            profileSummary = _summarizeProfilePayload(map);
            if (_isUnauthorizedProfile(map)) {
              stage3Error =
                  'HTTP ${profRes.statusCode} • MAC/Device accepted: No ($profileSummary) • $deviceProof';
            } else {
              profileAccepted = true;
              final profToken = _extractToken(map);
              if (profToken.isNotEmpty) {
                hsToken = profToken;
              }
            }
          } else {
            stage3Error = 'Invalid JSON structure • $deviceProof';
          }
        }
      } on FormatException {
        stage3Sw.stop();
        stage3Error = 'FormatException: HTML/non-JSON returned • $deviceProof';
      } catch (e) {
        stage3Sw.stop();
        if (token.isCancelled) {
          updateStage(2, status: StalkerStageStatus.cancelled, detail: 'Cancelled');
          return emit(isRunning: false, summary: 'Cancelled');
        }
        stage3Error = '${_formatNetworkError(e)} • $deviceProof';
      }

      if (!profileAccepted) {
        updateStage(
          2,
          status: StalkerStageStatus.failed,
          httpStatus: stage3Status,
          latencyMs: stage3Sw.elapsedMilliseconds,
          detail: '$stage3Error (${stage3Sw.elapsedMilliseconds}ms)',
        );
        updateStage(3, status: StalkerStageStatus.skipped, detail: 'Skipped (Profile failed)');
        totalSw.stop();
        return emit(isRunning: false, summary: stage3Error);
      }

      final summarySuffix =
          profileSummary.isNotEmpty ? ' ($profileSummary)' : '';
      updateStage(
        2,
        status: StalkerStageStatus.success,
        httpStatus: stage3Status,
        latencyMs: stage3Sw.elapsedMilliseconds,
        detail:
            'HTTP $stage3Status • MAC/Device accepted: Yes$summarySuffix • $deviceProof • ${stage3Sw.elapsedMilliseconds}ms',
      );

      if (token.isCancelled) {
        return emit(isRunning: false, summary: 'Cancelled');
      }

      // ── Stage 4: Catalog Probe (get_genres / get_categories) ───────────────
      updateStage(3, status: StalkerStageStatus.running, detail: 'Probing live & VOD catalogs...');
      emit(isRunning: true, summary: 'Stage 4/4: Catalog Probe...');

      final stage4Sw = Stopwatch()..start();
      int liveGenreCount = 0;
      int vodCatCount = 0;
      int? stage4Status;
      String stage4Error = '';

      try {
        final gResult = await _sendAuthenticatedGet(
          endpoint: resolvedEndpoint,
          queryParams: const {
            'type': 'itv',
            'action': 'get_genres',
            'JsHttpRequest': '1-xml',
          },
          normalizedMac: normMac,
          token: hsToken,
          customHeader: customHeader,
          cookieJar: cookieJar,
          baseHeaders: authedHeaders,
          timeout: stageTimeout,
          client: client,
        );
        final gRes = gResult.response;
        final genreUri = gResult.uriUsed;
        stage4Status = gRes.statusCode;

        if (gRes.statusCode == 403) {
          _logForbiddenResponse('diag_get_genres', genreUri, gRes);
          stage4Error =
              _formatStage4Failure('get_genres', gRes, gResult.headersUsed);
        } else if (gRes.statusCode == 401 || isHtmlResponse(gRes)) {
          stage4Error =
              _formatStage4Failure('get_genres', gRes, gResult.headersUsed);
        } else if (gRes.statusCode < 200 || gRes.statusCode >= 300) {
          stage4Error =
              _formatStage4Failure('get_genres', gRes, gResult.headersUsed);
        } else {
          final gDecoded = tryParseStalkerJson(gRes);
          if (gDecoded == null) {
            stage4Error =
                _formatStage4Failure('get_genres', gRes, gResult.headersUsed);
          } else if (gDecoded['js'] is List) {
            liveGenreCount = (gDecoded['js'] as List).length;
          }
        }

        if (stage4Error.isEmpty && !token.isCancelled) {
          final vResult = await _sendAuthenticatedGet(
            endpoint: resolvedEndpoint,
            queryParams: const {
              'type': 'vod',
              'action': 'get_categories',
              'JsHttpRequest': '1-xml',
            },
            normalizedMac: normMac,
            token: hsToken,
            customHeader: customHeader,
            cookieJar: cookieJar,
            baseHeaders: authedHeaders,
            timeout: stageTimeout,
            client: client,
          );
          final vRes = vResult.response;
          final vodUri = vResult.uriUsed;
          stage4Status = vRes.statusCode;
          if (vRes.statusCode == 403) {
            _logForbiddenResponse('diag_get_categories', vodUri, vRes);
            stage4Error = _formatStage4Failure(
                'get_categories', vRes, vResult.headersUsed);
          } else if (vRes.statusCode == 401 || isHtmlResponse(vRes)) {
            stage4Error = _formatStage4Failure(
                'get_categories', vRes, vResult.headersUsed);
          } else if (vRes.statusCode < 200 || vRes.statusCode >= 300) {
            stage4Error = _formatStage4Failure(
                'get_categories', vRes, vResult.headersUsed);
          } else {
            final vDecoded = tryParseStalkerJson(vRes);
            if (vDecoded == null) {
              stage4Error = _formatStage4Failure(
                  'get_categories', vRes, vResult.headersUsed);
            } else if (vDecoded['js'] is List) {
              vodCatCount = (vDecoded['js'] as List).length;
            }
          }
        }
      } on FormatException {
        stage4Error = 'FormatException: HTML/non-JSON returned';
      } catch (e) {
        if (token.isCancelled) {
          updateStage(3, status: StalkerStageStatus.cancelled, detail: 'Cancelled');
          return emit(isRunning: false, summary: 'Cancelled');
        }
        stage4Error = _formatNetworkError(e);
      }
      stage4Sw.stop();

      if (stage4Error.isNotEmpty) {
        updateStage(
          3,
          status: StalkerStageStatus.failed,
          httpStatus: stage4Status,
          latencyMs: stage4Sw.elapsedMilliseconds,
          detail: '$stage4Error (${stage4Sw.elapsedMilliseconds}ms)',
        );
        totalSw.stop();
        return emit(isRunning: false, summary: stage4Error);
      }

      overallOk = true;
      updateStage(
        3,
        status: StalkerStageStatus.success,
        httpStatus: stage4Status,
        latencyMs: stage4Sw.elapsedMilliseconds,
        detail: 'HTTP ${stage4Status ?? 200} • Live: $liveGenreCount genres • VOD: $vodCatCount categories • ${stage4Sw.elapsedMilliseconds}ms',
      );
      totalSw.stop();
      return emit(
        isRunning: false,
        summary: 'Online (Live: $liveGenreCount genres, VOD: $vodCatCount categories)',
      );
    } finally {
      token.detachClient();
      client.close();
    }
  }
}

/// Cancellation handle for [StalkerPortalClient.runStageByStageDiagnostic].
class StalkerCancelToken {
  bool _cancelled = false;
  http.Client? _client;

  bool get isCancelled => _cancelled;

  void attachClient(http.Client client) {
    _client = client;
    if (_cancelled) {
      try {
        client.close();
      } catch (_) {}
    }
  }

  void detachClient() {
    _client = null;
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    try {
      _client?.close();
    } catch (_) {}
  }
}

enum StalkerStageStatus {
  pending,
  running,
  success,
  warning,
  failed,
  skipped,
  cancelled,
}

class StalkerDiagnosticStage {
  final int stepNumber;
  final String name;
  final StalkerStageStatus status;
  final int? httpStatus;
  final int latencyMs;
  final String detail;

  const StalkerDiagnosticStage({
    required this.stepNumber,
    required this.name,
    required this.status,
    this.httpStatus,
    this.latencyMs = 0,
    this.detail = '',
  });
}

class StalkerDiagnosticReport {
  final String sourceName;
  final String portalUrl;
  final String resolvedEndpoint;
  final List<StalkerDiagnosticStage> stages;
  final bool isRunning;
  final bool isCancelled;
  final bool overallOk;
  final int totalLatencyMs;
  final String summary;

  const StalkerDiagnosticReport({
    required this.sourceName,
    required this.portalUrl,
    required this.resolvedEndpoint,
    required this.stages,
    required this.isRunning,
    required this.isCancelled,
    required this.overallOk,
    required this.totalLatencyMs,
    required this.summary,
  });
}

/// VOD Movie or Series category returned by Stalker `get_categories`.
class StalkerVodCategory {
  final String id;
  final String title;
  final String alias;
  final bool isCensored;

  const StalkerVodCategory({
    required this.id,
    required this.title,
    this.alias = '',
    this.isCensored = false,
  });

  bool get isAllWildcard => id.trim() == '*' || id.trim().isEmpty;

  bool get isHindi =>
      title.toLowerCase().contains('hindi') ||
      alias.toLowerCase().contains('hindi');
}

/// VOD Movie or Series item returned by Stalker `get_ordered_list`.
class StalkerVodItem {
  final String id;
  final String name;
  final String categoryId;
  final String categoryName;
  final String cmd;
  final String posterUrl;
  final String description;
  final String genre;
  final String year;
  final String rating;
  final String duration;
  final int addedTs;
  final String tmdbId;
  final bool isSeries;

  const StalkerVodItem({
    required this.id,
    required this.name,
    required this.categoryId,
    required this.categoryName,
    this.cmd = '',
    this.posterUrl = '',
    this.description = '',
    this.genre = '',
    this.year = '',
    this.rating = '',
    this.duration = '',
    this.addedTs = 0,
    this.tmdbId = '',
    this.isSeries = false,
  });
}

/// Paginated response wrapper for Stalker `get_ordered_list`.
class StalkerPaginatedResult {
  final List<StalkerVodItem> items;
  final int totalItems;
  final int maxPageItems;
  final int page;

  const StalkerPaginatedResult({
    required this.items,
    required this.totalItems,
    required this.maxPageItems,
    required this.page,
  });

  bool get hasMore {
    if (items.isEmpty) return false;
    if (totalItems > 0) {
      final effectivePageSize = maxPageItems > 0 ? maxPageItems : items.length;
      return (page * effectivePageSize) < totalItems;
    }
    return false;
  }
}

/// Episode row fetched on demand for a unified Stalker `type=vod` series item.
class StalkerVodEpisode {
  final String id;
  final int seasonNumber;
  final int episodeNumber;
  final String title;
  final String cmd;
  final String seriesNumber;
  final String plot;
  final String duration;
  final String posterUrl;

  const StalkerVodEpisode({
    required this.id,
    required this.seasonNumber,
    required this.episodeNumber,
    required this.title,
    required this.cmd,
    this.seriesNumber = '',
    this.plot = '',
    this.duration = '',
    this.posterUrl = '',
  });
}

/// Season grouping returned by [StalkerPortalClient.fetchVodEpisodes].
class StalkerVodSeason {
  final int seasonNumber;
  final String title;
  final List<StalkerVodEpisode> episodes;

  const StalkerVodSeason({
    required this.seasonNumber,
    required this.title,
    required this.episodes,
  });
}
