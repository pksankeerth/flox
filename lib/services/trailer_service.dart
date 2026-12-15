import 'dart:convert';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import '../iptv_ingestion.dart';
import '../profile_storage.dart';

/// Resolves official YouTube trailers via TMDB and extracts a direct stream URL
/// so trailers can play inside FLOX without leaving to an external app.
class FloxTrailerService {
  FloxTrailerService._();
  static final FloxTrailerService instance = FloxTrailerService._();

  final Map<String, String?> _keyCache = {};
  final Map<String, ({String url, DateTime cachedAt})> _directUrlCache = {};
  YoutubeExplode? _sharedYt;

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

  /// Extracts a muxed (audio+video) direct stream URL for [videoKey].
  /// Returns `null` when extraction fails so the UI can fall back to WebView.
  Future<String?> resolveDirectStreamUrl(
    String videoKey, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final cached = _directUrlCache[videoKey];
    if (cached != null &&
        DateTime.now().difference(cached.cachedAt) <
            const Duration(minutes: 20)) {
      return cached.url;
    }
    final yt = _sharedYt ??= YoutubeExplode();
    try {
      final manifest = await yt.videos.streamsClient
          .getManifest(videoKey)
          .timeout(timeout);
      final muxed = manifest.muxed.toList()
        ..sort((a, b) => b.videoResolution.height
            .compareTo(a.videoResolution.height));
      if (muxed.isEmpty) return null;
      // Prefer <= 1080p muxed (Fire TV hardware friendly).
      final preferred = muxed.firstWhere(
        (s) => s.videoResolution.height <= 1080,
        orElse: () => muxed.first,
      );
      final url = preferred.url.toString();
      _directUrlCache[videoKey] = (url: url, cachedAt: DateTime.now());
      return url;
    } catch (e) {
      debugPrint('[FloxTrailerService] direct extraction failed: $e');
      return null;
    }
  }

  static String embedUrl(String videoKey) =>
      'https://www.youtube-nocookie.com/embed/$videoKey'
      '?autoplay=1&controls=1&rel=0&playsinline=1';
}
