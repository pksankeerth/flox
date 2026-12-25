import 'dart:convert';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import '../iptv_ingestion.dart';
import '../profile_storage.dart';

/// Resolves official YouTube trailers via TMDB and extracts a direct stream URL
/// so trailers can play inside OmiaTV without leaving to an external app.
class FloxTrailerService {
  FloxTrailerService._();
  static final FloxTrailerService instance = FloxTrailerService._();

  static const Duration _cacheTtl = Duration(minutes: 20);

  final Map<String, String?> _keyCache = {};
  final Map<String, ({String url, DateTime cachedAt})> _directUrlCache = {};
  final Map<String, Future<String?>> _inFlightDirectUrl = {};
  final Set<String> _prewarmedKeys = {};
  YoutubeExplode? _sharedYt;

  String? peekCachedKey({required String mediaId, required bool isTv}) {
    final cacheKey = '${isTv ? 'tv' : 'movie'}:$mediaId';
    return _keyCache[cacheKey];
  }

  String? peekCachedDirectStreamUrl(
    String videoKey, {
    bool allowVideoOnly = false,
  }) {
    final key = allowVideoOnly ? '$videoKey#vo' : videoKey;
    final cached = _directUrlCache[key] ?? _directUrlCache[videoKey];
    if (cached != null &&
        DateTime.now().difference(cached.cachedAt) < _cacheTtl) {
      return cached.url;
    }
    return null;
  }

  /// Pre-warms trailer key + direct stream URL in the background so tapping
  /// Trailer starts playback immediately without a long black spinner.
  Future<void> prewarm({
    required String mediaId,
    required bool isTv,
    String? knownYoutubeId,
  }) async {
    try {
      final key = (knownYoutubeId != null && knownYoutubeId.trim().isNotEmpty)
          ? knownYoutubeId.trim()
          : await resolveTrailerKey(
              mediaId: mediaId,
              isTv: isTv,
              knownYoutubeId: knownYoutubeId,
            );
      if (key == null || key.isEmpty) return;
      if (!_prewarmedKeys.add(key)) return;
      await resolveDirectStreamUrl(
        key,
        timeout: const Duration(seconds: 6),
        allowVideoOnly: true,
      );
    } catch (_) {}
  }

  /// Picks the best YouTube video key from a TMDB `/videos` payload:
  /// official Trailers first, then Trailers, then official Teasers, then Clips.
  static String? pickBestTrailerKey(Map<String, dynamic> decoded) {
    final results = decoded['results'];
    if (results is! List) return null;
    int score(Map v) {
      final type = (v['type'] ?? '').toString().toLowerCase();
      final official = v['official'] == true;
      var s = 0;
      if (type == 'trailer') {
        s += 100;
      } else if (type == 'teaser') {
        s += 50;
      } else if (type == 'clip') {
        s += 20;
      } else {
        s += 5;
      }
      if (official) s += 30;
      final lang = (v['iso_639_1'] ?? '').toString().toLowerCase();
      if (lang == 'en') s += 8;
      return s;
    }

    Map? best;
    var bestScore = -1;
    for (final v in results) {
      if (v is! Map) continue;
      if ((v['site'] ?? '').toString().toLowerCase() != 'youtube') continue;
      final key = (v['key'] ?? '').toString().trim();
      if (key.isEmpty) continue;
      final sc = score(v);
      if (sc > bestScore) {
        bestScore = sc;
        best = v;
      }
    }
    return best == null ? null : (best['key'] ?? '').toString().trim();
  }

  static String? extractNumericId(String rawId) {
    final c = rawId.trim();
    if (c.startsWith('tmdb:')) {
      final n = c.substring(5).trim();
      return RegExp(r'^\d+$').hasMatch(n) ? n : null;
    }
    return RegExp(r'^\d+$').hasMatch(c) ? c : null;
  }

  Future<Map<String, dynamic>?> _tmdbGet(
    String path,
    String apiKey, {
    Map<String, String> query = const {},
  }) async {
    try {
      final req = FloxIptvIngestionService.buildTmdbRequest(
        path,
        queryParameters: query,
        apiKeyOrToken: apiKey,
      );
      final res = await FloxIptvIngestionService.resilientGet(
        req.uri.toString(),
        extraHeaders: req.headers,
        timeout: const Duration(seconds: 7),
      );
      if (res.statusCode != 200) return null;
      final dec = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      return dec is Map<String, dynamic> ? dec : null;
    } catch (_) {
      return null;
    }
  }

  /// Resolves the best trailer key for a TMDB id (`123` / `tmdb:123`) or an
  /// IMDb id (`tt...`). Falls back to [knownYoutubeId] when TMDB has none.
  Future<String?> resolveTrailerKey({
    required String mediaId,
    required bool isTv,
    String? knownYoutubeId,
  }) async {
    final cacheKey = '${isTv ? 'tv' : 'movie'}:$mediaId';
    if (_keyCache.containsKey(cacheKey) && _keyCache[cacheKey] != null) {
      return _keyCache[cacheKey];
    }
    final apiKey = await FloxProfileStorage.hydrateTmdbApiKeyFromPrefs();
    String? key;
    if (apiKey.isNotEmpty) {
      var tmdbId = extractNumericId(mediaId);
      var tv = isTv;
      if (tmdbId == null && RegExp(r'^tt\d+$').hasMatch(mediaId.trim())) {
        final found = await _tmdbGet(
          '/3/find/${mediaId.trim()}',
          apiKey,
          query: {'external_source': 'imdb_id'},
        );
        final movies = found?['movie_results'];
        final tvs = found?['tv_results'];
        if (!isTv && movies is List && movies.isNotEmpty) {
          tmdbId = (movies.first['id'] ?? '').toString();
          tv = false;
        } else if (tvs is List && tvs.isNotEmpty) {
          tmdbId = (tvs.first['id'] ?? '').toString();
          tv = true;
        } else if (movies is List && movies.isNotEmpty) {
          tmdbId = (movies.first['id'] ?? '').toString();
          tv = false;
        }
      }
      if (tmdbId != null && tmdbId.isNotEmpty) {
        final dec = await _tmdbGet(
          '/3/${tv ? 'tv' : 'movie'}/$tmdbId/videos',
          apiKey,
          query: {'language': 'en-US', 'include_video_language': 'en,null'},
        );
        if (dec != null) key = pickBestTrailerKey(dec);
        key ??= await _retryWithoutLanguage(tv, tmdbId, apiKey);
      }
    }
    key ??= (knownYoutubeId != null && knownYoutubeId.trim().isNotEmpty)
        ? knownYoutubeId.trim()
        : null;
    if (key != null) _keyCache[cacheKey] = key;
    return key;
  }

  Future<String?> _retryWithoutLanguage(
    bool tv,
    String tmdbId,
    String apiKey,
  ) async {
    final dec = await _tmdbGet('/3/${tv ? 'tv' : 'movie'}/$tmdbId/videos', apiKey);
    return dec == null ? null : pickBestTrailerKey(dec);
  }

  /// Extracts a direct stream URL for [videoKey] for strict in-app playback.
  /// Prefers muxed (audio+video <= 1080p); retries with a fresh extractor on
  /// transient cipher/session failures, and supports [allowVideoOnly] for muted
  /// background preview behind details artwork.
  Future<String?> resolveDirectStreamUrl(
    String videoKey, {
    Duration timeout = const Duration(seconds: 5),
    bool allowVideoOnly = false,
  }) async {
    final cacheKey = allowVideoOnly ? '$videoKey#vo' : videoKey;
    final cached = _directUrlCache[cacheKey] ??
        (allowVideoOnly ? null : _directUrlCache[videoKey]);
    if (cached != null &&
        DateTime.now().difference(cached.cachedAt) < _cacheTtl) {
      return cached.url;
    }

    final existing = _inFlightDirectUrl[cacheKey] ??
        (allowVideoOnly ? null : _inFlightDirectUrl[videoKey]);
    if (existing != null) return existing;

    final future = _extractDirectStreamUrl(
      videoKey: videoKey,
      cacheKey: cacheKey,
      timeout: timeout,
      allowVideoOnly: allowVideoOnly,
    );
    _inFlightDirectUrl[cacheKey] = future;
    try {
      return await future;
    } finally {
      _inFlightDirectUrl.remove(cacheKey);
    }
  }

  Future<String?> _extractDirectStreamUrl({
    required String videoKey,
    required String cacheKey,
    required Duration timeout,
    required bool allowVideoOnly,
  }) async {
    Future<String?> attempt(YoutubeExplode yt, Duration limit) async {
      final manifest =
          await yt.videos.streamsClient.getManifest(videoKey).timeout(limit);
      final muxed = manifest.muxed.toList()
        ..sort((a, b) => b.videoResolution.height
            .compareTo(a.videoResolution.height));
      if (muxed.isNotEmpty) {
        final preferred = muxed.firstWhere(
          (s) => s.videoResolution.height <= 1080,
          orElse: () => muxed.first,
        );
        final muxedUrl = preferred.url.toString();
        // Always cache the muxed URL under the base key so a muted preview
        // pre-warm also makes full-screen sound-on Trailer playback instant.
        _directUrlCache[videoKey] = (url: muxedUrl, cachedAt: DateTime.now());
        return muxedUrl;
      }
      if (allowVideoOnly) {
        final videoOnly = manifest.videoOnly
            .where((s) => s.container.name.toLowerCase() == 'mp4')
            .toList()
          ..sort((a, b) => b.videoResolution.height
              .compareTo(a.videoResolution.height));
        if (videoOnly.isNotEmpty) {
          final preferred = videoOnly.firstWhere(
            (s) => s.videoResolution.height <= 720,
            orElse: () => videoOnly.first,
          );
          return preferred.url.toString();
        }
      }
      return null;
    }

    try {
      final yt = _sharedYt ??= YoutubeExplode();
      final url = await attempt(yt, timeout);
      if (url != null && url.isNotEmpty) {
        _directUrlCache[cacheKey] = (url: url, cachedAt: DateTime.now());
        return url;
      }
    } catch (e) {
      debugPrint('[FloxTrailerService] direct extraction attempt 1 failed: $e');
      try {
        _sharedYt?.close();
      } catch (_) {}
      _sharedYt = null;
    }

    // Retry once quickly with a fresh YoutubeExplode instance in case the
    // previous session had stale player JS / cipher state.
    final retryTimeout = timeout < const Duration(seconds: 4)
        ? timeout
        : const Duration(seconds: 4);
    final fresh = YoutubeExplode();
    try {
      final url = await attempt(fresh, retryTimeout);
      if (url != null && url.isNotEmpty) {
        _sharedYt = fresh;
        _directUrlCache[cacheKey] = (url: url, cachedAt: DateTime.now());
        return url;
      }
      fresh.close();
      return null;
    } catch (e) {
      fresh.close();
      debugPrint('[FloxTrailerService] direct extraction attempt 2 failed: $e');
      return null;
    }
  }

  static String embedUrl(String videoKey, {bool muted = false}) =>
      'https://www.youtube-nocookie.com/embed/$videoKey'
      '?autoplay=1&mute=${muted ? 1 : 0}&controls=0&rel=0&modestbranding=1'
      '&playsinline=1&fs=0&disablekb=1&iv_load_policy=3&enablejsapi=1'
      '&origin=https%3A%2F%2Fwww.youtube-nocookie.com';

  static String buildEmbedHtml(String videoKey, {bool muted = false}) {
    final embed = embedUrl(videoKey, muted: muted);
    final soundCmd = muted ? 'mute' : 'unMute';
    return '<!DOCTYPE html><html><head>'
        '<meta name="viewport" content="width=device-width,initial-scale=1">'
        '<style>'
        'html,body{margin:0;padding:0;width:100%;height:100%;background:#000;overflow:hidden}'
        '.wrap{position:relative;width:100%;height:100%;overflow:hidden;background:#000}'
        'iframe{position:absolute;left:0;top:0;width:100%;height:100%;border:0;pointer-events:none;background:#000}'
        '</style></head><body>'
        '<div class="wrap">'
        '<iframe id="yt" src="$embed" '
        'allow="autoplay; encrypted-media; picture-in-picture" '
        'referrerpolicy="strict-origin-when-cross-origin"></iframe>'
        '</div>'
        '<script>'
        'function kickPlay(){'
        'var f=document.getElementById("yt");'
        'if(!f||!f.contentWindow)return;'
        'f.contentWindow.postMessage(\'{"event":"command","func":"$soundCmd","args":""}\',"*");'
        'f.contentWindow.postMessage(\'{"event":"command","func":"playVideo","args":""}\',"*");'
        '}'
        'var frame=document.getElementById("yt");'
        'if(frame){frame.addEventListener("load",function(){'
        'setTimeout(kickPlay,120);setTimeout(kickPlay,480);setTimeout(kickPlay,1000);setTimeout(kickPlay,1800);'
        '});}'
        '</script></body></html>';
  }
}
