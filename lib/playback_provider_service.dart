import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'addons_screen.dart';
import 'flox_qr_import.dart';
import 'flox_typography.dart';
import 'iptv_ingestion.dart';
import 'iptv_service.dart';
import 'profile_storage.dart';
import 'settings_screen.dart';
import 'settings_theme_store.dart';
import 'tv_focus.dart';

class FloxResolvedPlayback {
  final String url;
  final String providerId;
  final String providerLabel;
  final String title;
  final Map<String, String> headers;
  final List<String> subtitles;

  const FloxResolvedPlayback({
    required this.url,
    required this.providerId,
    required this.providerLabel,
    required this.title,
    this.headers = const {},
    this.subtitles = const [],
  });
}

class FloxEmbyJellyfinResolvedPlayback {
  final String directUrl;
  final String hlsFallbackUrl;
  final String mediaSourceId;
  final String container;
  final Map<String, String> headers;

  const FloxEmbyJellyfinResolvedPlayback({
    required this.directUrl,
    required this.hlsFallbackUrl,
    required this.mediaSourceId,
    required this.container,
    required this.headers,
  });
}

class FloxUnifiedStreamCandidate {
  final String providerName;
  final String addonName;
  final String title;
  final String description;
  final String url;
  final String infoHash;
  final int? fileIdx;
  final List<String> sources;
  final List<String> qualityBadges;
  final Map<String, String> httpHeaders;
  final bool notWebReady;
  final List<String> subtitles;
  final List<String> inlineSubtitles;
  final String filename;
  final String fileSizeLabel;
  final String sourceCategory;
  final int score;
  final int? seeders;
  final int? leechers;
  final String trackerName;
  final String ageLabel;
  final double sizeBytes;
  final bool isCachedDebrid;

  const FloxUnifiedStreamCandidate({
    required this.providerName,
    required this.addonName,
    required this.title,
    required this.description,
    required this.url,
    this.infoHash = '',
    this.fileIdx,
    this.sources = const [],
    this.qualityBadges = const [],
    this.httpHeaders = const {},
    this.notWebReady = false,
    this.subtitles = const [],
    this.inlineSubtitles = const [],
    this.filename = '',
    this.fileSizeLabel = '',
    this.sourceCategory = '',
    this.score = 0,
    this.seeders,
    this.leechers,
    this.trackerName = '',
    this.ageLabel = '',
    this.sizeBytes = 0,
    this.isCachedDebrid = false,
  });

  FloxUnifiedStreamCandidate copyWith({
    String? providerName,
    String? addonName,
    String? title,
    String? description,
    String? url,
    String? infoHash,
    int? fileIdx,
    List<String>? sources,
    List<String>? qualityBadges,
    Map<String, String>? httpHeaders,
    bool? notWebReady,
    List<String>? subtitles,
    List<String>? inlineSubtitles,
    String? filename,
    String? fileSizeLabel,
    String? sourceCategory,
    int? score,
    int? seeders,
    int? leechers,
    String? trackerName,
    String? ageLabel,
    double? sizeBytes,
    bool? isCachedDebrid,
  }) {
    return FloxUnifiedStreamCandidate(
      providerName: providerName ?? this.providerName,
      addonName: addonName ?? this.addonName,
      title: title ?? this.title,
      description: description ?? this.description,
      url: url ?? this.url,
      infoHash: infoHash ?? this.infoHash,
      fileIdx: fileIdx ?? this.fileIdx,
      sources: sources ?? this.sources,
      qualityBadges: qualityBadges ?? this.qualityBadges,
      httpHeaders: httpHeaders ?? this.httpHeaders,
      notWebReady: notWebReady ?? this.notWebReady,
      subtitles: subtitles ?? this.subtitles,
      inlineSubtitles: inlineSubtitles ?? this.inlineSubtitles,
      filename: filename ?? this.filename,
      fileSizeLabel: fileSizeLabel ?? this.fileSizeLabel,
      sourceCategory: sourceCategory ?? this.sourceCategory,
      score: score ?? this.score,
      seeders: seeders ?? this.seeders,
      leechers: leechers ?? this.leechers,
      trackerName: trackerName ?? this.trackerName,
      ageLabel: ageLabel ?? this.ageLabel,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      isCachedDebrid: isCachedDebrid ?? this.isCachedDebrid,
    );
  }

  bool get needsDebridResolution =>
      infoHash.isNotEmpty || url.toLowerCase().startsWith('magnet:');
}

class FloxPlaybackProviderService {
  static final RegExp validImdbRegex = RegExp(r'^tt\d+$');
  static String lastImdbResolutionTrace = '';

  @visibleForTesting
  static Future<http.Response> Function(
    String url, {
    Map<String, String>? extraHeaders,
    Duration timeout,
  })? debugHttpGetOverride;

  static Future<http.Response> _httpGet(
    String url, {
    Map<String, String>? extraHeaders,
    Duration timeout = const Duration(seconds: 6),
  }) {
    final override = debugHttpGetOverride;
    if (override != null) {
      return override(url, extraHeaders: extraHeaders, timeout: timeout);
    }
    return FloxIptvIngestionService.resilientGet(
      url,
      extraHeaders: extraHeaders,
      retryOnAuthFailure: false,
      timeout: timeout,
    );
  }

  /// Extracts a numeric TMDB ID from raw inputs like `"693134"`,
  /// `"tmdb:693134"`, `"movie:693134"`, or `"tv:1396"`.
  static String? normalizeNumericTmdbId(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (validImdbRegex.hasMatch(trimmed)) return null;
    final stripped = trimmed
        .replaceFirst(RegExp(r'^(tmdb|movie|tv):?', caseSensitive: false), '')
        .trim();
    return RegExp(r'^\d+$').hasMatch(stripped) ? stripped : null;
  }

  /// Returns `true` only when [raw] is a strict IMDb ID (`tt` + digits).
  static bool isValidImdbId(String? raw) => normalizeValidImdbId(raw) != null;

  /// Normalizes and validates an IMDb ID (`tt1234567`), stripping episode
  /// suffixes if present and rejecting numeric TMDB IDs or malformed values.
  static String? normalizeValidImdbId(String? raw) {
    if (raw == null) return null;
    final head = raw.trim().split(':').first.trim();
    return validImdbRegex.hasMatch(head) ? head : null;
  }
  static const Color _bg = Color(0xFF090B10);
  static const Color _surface = Color(0xFF131824);
  static const Color _focusFill = Color(0xFF162032);
  static const Color _accent = Color(0xFF38BDF8);
  static const Color _crimson = Color(0xFFF43F5E);

  /// Fast check verifying that a direct server/IPTV URL is reachable and
  /// actually resolves to media rather than an empty/HTML error or dummy sample.
  static Future<bool> verifyDirectPlayableUrl(
    String rawUrl, {
    Map<String, String>? extraHeaders,
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty ||
        trimmed.startsWith('magnet:') ||
        !trimmed.startsWith('http') ||
        trimmed.contains('ForBiggerBlazes.mp4')) {
      return false;
    }

    final authPrep = kIsWeb
        ? (
            url: trimmed,
            headers: <String, String>{
              ...FloxIptvIngestionService.buildRequestHeaders(),
              ...?extraHeaders,
            },
          )
        : FloxIptvIngestionService.extractUrlAuthAndHeaders(
            trimmed,
            baseHeaders: extraHeaders,
            useStreamHeaders: true,
          );
    final uri = Uri.tryParse(authPrep.url);
    if (uri == null || uri.host.isEmpty) return false;

    try {
      final headRes = await FloxIptvIngestionService.resilientSend(
        method: 'HEAD',
        rawUrl: authPrep.url,
        extraHeaders: authPrep.headers,
        useStreamHeaders: true,
        timeout: timeout,
      );
      if (headRes.statusCode >= 200 && headRes.statusCode < 400) {
        final ct = (headRes.headers['content-type'] ?? '').toLowerCase();
        if (ct.contains('text/html') && !trimmed.toLowerCase().contains('.m3u8')) {
          return false;
        }
        return true;
      }
      if (headRes.statusCode == 405 ||
          headRes.statusCode == 403 ||
          headRes.statusCode == 401 ||
          headRes.statusCode == 501) {
        final req = http.Request('GET', uri);
        req.headers.addAll(authPrep.headers);
        req.headers['Range'] = 'bytes=0-1023';
        final client =
            FloxIptvIngestionService.createClient(connectionTimeout: timeout);
        try {
          final streamed = await client.send(req).timeout(timeout);
          final code = streamed.statusCode;
          final ct = (streamed.headers['content-type'] ?? '').toLowerCase();
          await streamed.stream.drain<void>();
          if (code >= 200 && code < 400) {
            if (ct.contains('text/html') &&
                !trimmed.toLowerCase().contains('.m3u8')) {
              return false;
            }
            return true;
          }
        } finally {
          client.close();
        }
      }
    } catch (_) {}

    return false;
  }

  static String normalizeMediaType(String mediaType) {
    final lower = mediaType.trim().toLowerCase();
    if (lower.contains('series') ||
        lower == 'tv' ||
        lower.contains('episode') ||
        lower == 'show') {
      return 'series';
    }
    return 'movie';
  }

  static bool isTorrentSearchEngineUrl(String url) {
    final l = url.toLowerCase();
    return l.contains('apibay.org') ||
        l.contains('knaben.org') ||
        l.contains('nyaa.si') ||
        l.contains('solidtorrents.to') ||
        l.contains('therarbg.to');
  }

  /// Converts a Stremio addon `manifest.json` (or base) URL into a
  /// `/stream/<type>/<id>.json` (or `/subtitles/...`) endpoint WITHOUT decoding
  /// percent-encoded config segments (`%2F`, `%2B`, `%3D`, `%7C`).
  static String buildStremioResourceUrl(
    String manifestOrBaseUrl, {
    required String resource,
    required String mediaType,
    required String targetId,
  }) {
    final normalized =
        FloxExtensionItem.normalizeAddonUrl(manifestOrBaseUrl).trim();
    if (!normalized.startsWith('http')) return '';
    final qIdx = normalized.indexOf('?');
    final queryPart = qIdx >= 0 ? normalized.substring(qIdx) : '';
    var basePart = qIdx >= 0 ? normalized.substring(0, qIdx) : normalized;
    final lowerBase = basePart.toLowerCase();
    if (lowerBase.endsWith('/manifest.json')) {
      basePart = basePart.substring(0, basePart.length - '/manifest.json'.length);
    } else {
      while (basePart.endsWith('/')) {
        basePart = basePart.substring(0, basePart.length - 1);
      }
    }
    return '$basePart/$resource/$mediaType/$targetId.json$queryPart';
  }

  static const String _tmdbImdbCachePrefsKey = 'flox_tmdb_to_imdb_cache_v1';
  static final Map<String, String> _tmdbImdbMemoryCache = <String, String>{};
  static bool _tmdbImdbCacheLoaded = false;

  static String _tmdbCacheKey(String normalizedType, String numericTmdbId) {
    final tmdbType = normalizeMediaType(normalizedType) == 'series' ? 'tv' : 'movie';
    return '$tmdbType:$numericTmdbId';
  }

  static Future<void> _ensureTmdbImdbCacheLoaded() async {
    if (_tmdbImdbCacheLoaded) return;
    _tmdbImdbCacheLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_tmdbImdbCachePrefsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        decoded.forEach((k, v) {
          final key = k.toString().trim();
          final val = v?.toString().trim() ?? '';
          if (key.isNotEmpty && val.startsWith('tt')) {
            _tmdbImdbMemoryCache[key] = val;
          }
        });
      }
    } catch (_) {}
  }

  /// Persists a `tmdb_id -> imdb_id` mapping locally so repeated opens avoid redundant TMDB lookups.
  static Future<void> cacheTmdbToImdbMapping({
    required String mediaType,
    required String tmdbId,
    required String imdbId,
  }) async {
    final cleanNumeric = tmdbId
        .trim()
        .replaceFirst(RegExp(r'^tmdb:?', caseSensitive: false), '')
        .trim();
    final cleanImdb = normalizeValidImdbId(imdbId);
    if (!RegExp(r'^\d+$').hasMatch(cleanNumeric) || cleanImdb == null) {
      return;
    }
    final key = _tmdbCacheKey(mediaType, cleanNumeric);
    if (_tmdbImdbMemoryCache[key] == cleanImdb) return;
    _tmdbImdbMemoryCache[key] = cleanImdb;
    try {
      final prefs = await SharedPreferences.getInstance();
      // Keep cache bounded to the most recent 600 entries.
      if (_tmdbImdbMemoryCache.length > 600) {
        final removeCount = _tmdbImdbMemoryCache.length - 500;
        final keysToRemove = _tmdbImdbMemoryCache.keys.take(removeCount).toList();
        for (final k in keysToRemove) {
          _tmdbImdbMemoryCache.remove(k);
        }
      }
      await prefs.setString(
        _tmdbImdbCachePrefsKey,
        jsonEncode(_tmdbImdbMemoryCache),
      );
    } catch (_) {}
  }

  /// Synchronously returns a cached IMDb ID (`tt...`) if already known in memory.
  static String? lookupCachedImdbId({
    required String mediaType,
    required String tmdbId,
  }) {
    final cleanNumeric = tmdbId
        .trim()
        .replaceFirst(RegExp(r'^tmdb:?', caseSensitive: false), '')
        .trim();
    if (!RegExp(r'^\d+$').hasMatch(cleanNumeric)) return null;
    return normalizeValidImdbId(
      _tmdbImdbMemoryCache[_tmdbCacheKey(mediaType, cleanNumeric)],
    );
  }

  /// Resolves an IMDb ID (`tt...`) from an ID, local TMDB cache, TMDB `/external_ids`, or Cinemeta.
  static Future<String?> resolveImdbId({
    String mediaId = '',
    required String title,
    required String mediaType,
    String? releaseYear,
    int? season,
    int? episode,
  }) async {
    final normalizedType = normalizeMediaType(mediaType);
    final rawId = mediaId.trim();
    final directImdb = normalizeValidImdbId(rawId);
    if (directImdb != null) {
      lastImdbResolutionTrace = 'Direct IMDb ($directImdb)';
      return directImdb;
    }

    final cleanNumeric = normalizeNumericTmdbId(rawId) ?? '';
    final isNumericTmdb = cleanNumeric.isNotEmpty;
    if (isNumericTmdb) {
      await _ensureTmdbImdbCacheLoaded();
      final cached = normalizeValidImdbId(
        _tmdbImdbMemoryCache[_tmdbCacheKey(normalizedType, cleanNumeric)],
      );
      if (cached != null) {
        lastImdbResolutionTrace = 'Cached TMDB:$cleanNumeric -> $cached';
        return cached;
      }
    }

    final tmdbKey = FloxSettingsStore.tmdbApiKey.trim();
    final tmdbType = normalizedType == 'series' ? 'tv' : 'movie';
    String tmdbNote = isNumericTmdb
        ? (tmdbKey.isEmpty ? 'TMDB key missing' : 'TMDB lookup skipped')
        : 'No numeric TMDB ID';

    debugPrint(
      '[StreamAggregator] resolveImdbId: mediaId="$rawId" tmdb=${isNumericTmdb ? cleanNumeric : "none"} title="$title" year="${releaseYear ?? ""}" tmdbKey=${tmdbKey.isNotEmpty ? "present(len=${tmdbKey.length})" : "MISSING"}',
    );

    if (isNumericTmdb && tmdbKey.isNotEmpty) {
      try {
        final tmdbReq = FloxIptvIngestionService.buildTmdbRequest(
          '/3/$tmdbType/$cleanNumeric/external_ids',
          apiKeyOrToken: tmdbKey,
        );
        final res = await _httpGet(
          tmdbReq.uri.toString(),
          extraHeaders: tmdbReq.headers,
          timeout: const Duration(seconds: 6),
        );
        if (res.statusCode == 200) {
          final data =
              jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
          if (data is Map) {
            final imdb = normalizeValidImdbId(data['imdb_id']?.toString());
            if (imdb != null) {
              unawaited(
                cacheTmdbToImdbMapping(
                  mediaType: normalizedType,
                  tmdbId: cleanNumeric,
                  imdbId: imdb,
                ),
              );
              lastImdbResolutionTrace = 'via TMDB /external_ids';
              return imdb;
            }
          }
          tmdbNote = 'TMDB HTTP 200 (no imdb_id)';
          if (tmdbType == 'tv' && season != null && episode != null) {
            try {
              final epReq = FloxIptvIngestionService.buildTmdbRequest(
                '/3/tv/$cleanNumeric/season/$season/episode/$episode/external_ids',
                apiKeyOrToken: tmdbKey,
              );
              final epRes = await _httpGet(
                epReq.uri.toString(),
                extraHeaders: epReq.headers,
                timeout: const Duration(seconds: 5),
              );
              if (epRes.statusCode == 200) {
                final epData = jsonDecode(
                  utf8.decode(epRes.bodyBytes, allowMalformed: true),
                );
                if (epData is Map) {
                  final epImdb =
                      normalizeValidImdbId(epData['imdb_id']?.toString());
                  if (epImdb != null) {
                    lastImdbResolutionTrace = 'via TMDB episode /external_ids';
                    return epImdb;
                  }
                }
              }
            } catch (_) {}
          }
        } else {
          tmdbNote = 'TMDB HTTP ${res.statusCode}';
          debugPrint(
            '[StreamAggregator] TMDB /3/$tmdbType/$cleanNumeric/external_ids returned HTTP ${res.statusCode}',
          );
        }
      } catch (e) {
        tmdbNote = 'TMDB failed ($e)';
        debugPrint('[StreamAggregator] TMDB external_ids lookup failed: $e');
      }
    }

    final yearFromTitle =
        RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(title)?.group(1) ?? '';
    final targetYear =
        RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(releaseYear ?? '')?.group(1) ??
            yearFromTitle;

    final cleanTitle = title
        .replaceAll(RegExp(r'\.(mkv|mp4|avi|mov|webm|m3u8|ts)$', caseSensitive: false), '')
        .replaceAll(RegExp(r'[\(\[]\d{4}[\)\]]'), ' ')
        .replaceAll(RegExp(r'[\._]+'), ' ')
        .replaceAll(RegExp(r'\b(2160p|1080p|720p|480p|x264|x265|hevc|bluray|webrip|web-dl)\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleanTitle.isNotEmpty) {
      try {
        final searchUrl =
            'https://v3-cinemeta.strem.io/catalog/$normalizedType/top/search=${Uri.encodeComponent(cleanTitle)}.json';
        final res = await _httpGet(
          searchUrl,
          timeout: const Duration(seconds: 7),
        );
        if (res.statusCode == 200) {
          final dec =
              jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
          final metas = (dec is Map ? dec['metas'] as List? : null) ?? const [];
          final normTitle = cleanTitle.toLowerCase();
          final normTargetAlnum =
              normTitle.replaceAll(RegExp(r'[^a-z0-9]'), '');

          String? bestTt;
          int bestScore = -1;
          for (final m in metas) {
            if (m is! Map) continue;
            final mid = normalizeValidImdbId((m['id'] ?? '').toString());
            if (mid == null) continue;
            final mName = (m['name'] ?? '').toString().toLowerCase().trim();
            final normMAlnum = mName.replaceAll(RegExp(r'[^a-z0-9]'), '');
            final mYearStr =
                '${m['releaseInfo'] ?? ''} ${m['year'] ?? ''}'.trim();
            final mYearMatch =
                RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(mYearStr)?.group(1) ??
                    '';

            int score = 1;
            if (mName == normTitle ||
                (normTargetAlnum.isNotEmpty && normMAlnum == normTargetAlnum)) {
              score = 100;
            } else if (normTargetAlnum.isNotEmpty &&
                (normMAlnum.contains(normTargetAlnum) ||
                    normTargetAlnum.contains(normMAlnum))) {
              score = 40;
            }
            if (targetYear.isNotEmpty && mYearMatch.isNotEmpty) {
              if (mYearMatch == targetYear) {
                score += 50;
              } else {
                score -= 20;
              }
            }
            if (score > bestScore) {
              bestScore = score;
              bestTt = mid;
            }
          }
          if (bestTt != null) {
            if (isNumericTmdb) {
              unawaited(
                cacheTmdbToImdbMapping(
                  mediaType: normalizedType,
                  tmdbId: cleanNumeric,
                  imdbId: bestTt,
                ),
              );
            }
            lastImdbResolutionTrace = '$tmdbNote -> via Cinemeta ($bestTt)';
            return bestTt;
          }
          lastImdbResolutionTrace =
              '$tmdbNote -> Cinemeta HTTP 200 (${metas.length} metas, 0 tt matches)';
        } else {
          lastImdbResolutionTrace =
              '$tmdbNote -> Cinemeta HTTP ${res.statusCode}';
        }
      } catch (e) {
        lastImdbResolutionTrace = '$tmdbNote -> Cinemeta error ($e)';
        debugPrint('[StreamAggregator] Cinemeta IMDb lookup failed: $e');
      }
    } else {
      lastImdbResolutionTrace = '$tmdbNote (empty title)';
    }
    return null;
  }

  /// Displays the `Choose provider` modal (`Real-Debrid`, `TorBox`, `AllDebrid`,
  /// `Premiumize`, `Remember my choice`), or returns the remembered provider immediately when configured.
  static Future<String?> showChooseProviderModal(
    BuildContext context, {
    bool forcePrompt = false,
  }) async {
    final rdConn = FloxSettingsStore.connectionById('real_debrid');
    final tbConn = FloxSettingsStore.connectionById('torbox');
    final adConn = FloxSettingsStore.connectionById('alldebrid');
    final pmConn = FloxSettingsStore.connectionById('premiumize');
    final rdReady = rdConn.apiKey.trim().isNotEmpty;
    final tbReady = tbConn.apiKey.trim().isNotEmpty;
    final adReady = adConn.apiKey.trim().isNotEmpty;
    final pmReady = pmConn.apiKey.trim().isNotEmpty;

    final saved = FloxExtendedSettingsStore.preferredDebridProvider.trim();
    if (!forcePrompt && saved.isNotEmpty) {
      if (saved == 'real_debrid' && rdReady) return 'real_debrid';
      if (saved == 'torbox' && tbReady) return 'torbox';
      if (saved == 'alldebrid' && adReady) return 'alldebrid';
      if (saved == 'premiumize' && pmReady) return 'premiumize';
      if (saved == 'both' && (rdReady || tbReady || adReady || pmReady)) {
        return 'both';
      }
    }

    bool rememberChoice = saved.isNotEmpty;
    final rdFocus = FocusNode(debugLabel: 'choose_provider_rd');
    final tbFocus = FocusNode(debugLabel: 'choose_provider_tb');
    final adFocus = FocusNode(debugLabel: 'choose_provider_ad');
    final pmFocus = FocusNode(debugLabel: 'choose_provider_pm');
    final bothFocus = FocusNode(debugLabel: 'choose_provider_both');
    final rememberFocus = FocusNode(debugLabel: 'choose_provider_remember');

    final chosen = await showFloxDialogWithFocusRestore<String>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => PopScope(
        canPop: true,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
              Navigator.pop(ctx);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: StatefulBuilder(
            builder: (context, setDlgState) => Dialog(
              backgroundColor: _surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: const BorderSide(color: Colors.white12),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: FocusTraversalGroup(
                    policy: OrderedTraversalPolicy(),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Choose provider',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: FloxTypography.screenTitleSize,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Where should we add this torrent?',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontSize: FloxTypography.bodyTitleSize,
                          ),
                        ),
                        const SizedBox(height: 16),
                        _ProviderChoiceRow(
                          focusNode: rdFocus,
                          autofocus: saved != 'torbox' &&
                              saved != 'alldebrid' &&
                              saved != 'premiumize' &&
                              saved != 'both',
                          label: 'Real-Debrid',
                          badgeText: rdReady ? 'Active' : 'Connect key',
                          isActive: rdReady,
                          onTap: () => Navigator.pop(ctx, 'real_debrid'),
                        ),
                        const SizedBox(height: 10),
                        _ProviderChoiceRow(
                          focusNode: tbFocus,
                          autofocus: saved == 'torbox',
                          label: 'TorBox',
                          badgeText: tbReady ? 'Active' : 'Connect key',
                          isActive: tbReady,
                          onTap: () => Navigator.pop(ctx, 'torbox'),
                        ),
                        const SizedBox(height: 10),
                        _ProviderChoiceRow(
                          focusNode: adFocus,
                          autofocus: saved == 'alldebrid',
                          label: 'AllDebrid',
                          badgeText: adReady ? 'Active' : 'Connect key',
                          isActive: adReady,
                          onTap: () => Navigator.pop(ctx, 'alldebrid'),
                        ),
                        const SizedBox(height: 10),
                        _ProviderChoiceRow(
                          focusNode: pmFocus,
                          autofocus: saved == 'premiumize',
                          label: 'Premiumize',
                          badgeText: pmReady ? 'Active' : 'Connect key',
                          isActive: pmReady,
                          onTap: () => Navigator.pop(ctx, 'premiumize'),
                        ),
                        const SizedBox(height: 10),
                        _ProviderChoiceRow(
                          focusNode: bothFocus,
                          autofocus: saved == 'both',
                          label: 'All Active (Select All)',
                          badgeText: (rdReady || tbReady || adReady || pmReady)
                              ? 'Multi-Debrid'
                              : 'Connect keys',
                          isActive: rdReady || tbReady || adReady || pmReady,
                          onTap: () => Navigator.pop(ctx, 'both'),
                        ),
                        const SizedBox(height: 14),
                        FloxTvFocusable(
                          focusNode: rememberFocus,
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => setDlgState(
                            () => rememberChoice = !rememberChoice,
                          ),
                          builder: (_, focused) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: focused ? _focusFill : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: focused ? _accent : Colors.transparent,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  rememberChoice
                                      ? Icons.check_box_rounded
                                      : Icons.check_box_outline_blank_rounded,
                                  size: 20,
                                  color: rememberChoice
                                      ? _accent
                                      : Colors.white54,
                                ),
                                const SizedBox(width: 10),
                                const Expanded(
                                  child: Text(
                                    'Remember my choice',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: FloxTypography.bodyTitleSize,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    rdFocus.dispose();
    tbFocus.dispose();
    adFocus.dispose();
    pmFocus.dispose();
    bothFocus.dispose();
    rememberFocus.dispose();

    if (chosen == null || !context.mounted) return null;

    if (rememberChoice) {
      FloxExtendedSettingsStore.preferredDebridProvider = chosen;
      FloxExtendedSettingsStore.notifyChanged();
      await FloxProfileStorage.saveExtendedSettings();
      if (!context.mounted) return null;
    }

    if (chosen == 'both') {
      final hasAny = FloxSettingsStore.configuredDebridConnections.isNotEmpty;
      if (!hasAny) {
        final savedKey = await _promptQuickDebridKeyDialog(
          context,
          providerId: 'real_debrid',
        );
        if (savedKey == null || savedKey.trim().isEmpty) {
          return null;
        }
      }
      return 'both';
    }

    final targetConn = FloxSettingsStore.connectionById(chosen);
    if (targetConn.apiKey.trim().isEmpty) {
      final savedKey = await _promptQuickDebridKeyDialog(
        context,
        providerId: chosen,
      );
      if (savedKey == null || savedKey.trim().isEmpty) {
        return null;
      }
    }

    return chosen;
  }

  static Future<String?> _promptQuickDebridKeyDialog(
    BuildContext context, {
    required String providerId,
  }) async {
    final label = switch (providerId) {
      'torbox' => 'TorBox',
      'alldebrid' => 'AllDebrid',
      'premiumize' => 'Premiumize',
      _ => 'Real-Debrid',
    };
    final ctrl = TextEditingController();
    final keyFocus = FocusNode();
    final cancelFocus = FocusNode();
    final saveFocus = FocusNode();
    bool obscureToken = true;
    bool isSaving = false;
    String? errorText;

    final result = await showFloxDialogWithFocusRestore<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          Future<void> handleSave() async {
            if (isSaving) return;
            final token =
                FloxIptvIngestionService.stripBearerPrefix(ctrl.text).trim();
            if (token.isEmpty) {
              setDialogState(() {
                errorText = 'Please enter your $label API key.';
              });
              return;
            }
            setDialogState(() {
              isSaving = true;
              errorText = null;
            });

            String statusText = 'Connected ($label Active)';
            try {
              if (providerId == 'real_debrid') {
                final uri = Uri.https('api.real-debrid.com', '/rest/1.0/user');
                final res = await http
                    .get(uri, headers: {'Authorization': 'Bearer $token'})
                    .timeout(const Duration(seconds: 10));
                if (res.statusCode == 200) {
                  final data = jsonDecode(res.body);
                  if (data is Map &&
                      (data['username'] ?? '').toString().trim().isNotEmpty) {
                    statusText =
                        'Connected (${data['username'].toString().trim()})';
                  }
                } else if (res.statusCode == 401 || res.statusCode == 403) {
                  setDialogState(() {
                    isSaving = false;
                    errorText =
                        'Invalid or expired Real-Debrid API key (HTTP ${res.statusCode}).';
                  });
                  return;
                } else {
                  setDialogState(() {
                    isSaving = false;
                    errorText =
                        'Real-Debrid verification failed (HTTP ${res.statusCode}).';
                  });
                  return;
                }
              } else if (providerId == 'torbox') {
                final uri = Uri.https('api.torbox.app', '/v1/api/user/me');
                final res = await http
                    .get(uri, headers: {'Authorization': 'Bearer $token'})
                    .timeout(const Duration(seconds: 10));
                if (res.statusCode == 401 || res.statusCode == 403) {
                  setDialogState(() {
                    isSaving = false;
                    errorText =
                        'Invalid or expired TorBox API key (HTTP ${res.statusCode}).';
                  });
                  return;
                } else if (res.statusCode != 200) {
                  setDialogState(() {
                    isSaving = false;
                    errorText =
                        'TorBox verification failed (HTTP ${res.statusCode}).';
                  });
                  return;
                }
              } else if (providerId == 'alldebrid') {
                final uri = Uri.https(
                  'api.alldebrid.com',
                  '/v4/user',
                  {'agent': 'FLOX', 'apikey': token},
                );
                final res =
                    await http.get(uri).timeout(const Duration(seconds: 10));
                if (res.statusCode == 401 || res.statusCode == 403) {
                  setDialogState(() {
                    isSaving = false;
                    errorText =
                        'Invalid or expired AllDebrid API key (HTTP ${res.statusCode}).';
                  });
                  return;
                } else if (res.statusCode != 200) {
                  setDialogState(() {
                    isSaving = false;
                    errorText =
                        'AllDebrid verification failed (HTTP ${res.statusCode}).';
                  });
                  return;
                }
              } else if (providerId == 'premiumize') {
                final uri = Uri.https(
                  'www.premiumize.me',
                  '/api/account/info',
                  {'apikey': token},
                );
                final res =
                    await http.get(uri).timeout(const Duration(seconds: 10));
                if (res.statusCode == 401 || res.statusCode == 403) {
                  setDialogState(() {
                    isSaving = false;
                    errorText =
                        'Invalid or expired Premiumize API key (HTTP ${res.statusCode}).';
                  });
                  return;
                } else if (res.statusCode == 200) {
                  final data = jsonDecode(res.body);
                  if (data is Map && data['status'] != 'success') {
                    setDialogState(() {
                      isSaving = false;
                      errorText = (data['message'] ??
                              'Invalid Premiumize API key.')
                          .toString();
                    });
                    return;
                  }
                } else {
                  setDialogState(() {
                    isSaving = false;
                    errorText =
                        'Premiumize verification failed (HTTP ${res.statusCode}).';
                  });
                  return;
                }
              }

              final conn = FloxSettingsStore.connectionById(providerId);
              conn.apiKey = token;
              conn.isConnected = true;
              conn.statusText = statusText;
              await FloxProfileStorage.saveConnections();
              FloxSettingsStore.notifySyncChanged();
              if (ctx.mounted) Navigator.pop(ctx, token);
            } on TimeoutException {
              if (!ctx.mounted) return;
              setDialogState(() {
                isSaving = false;
                errorText =
                    'Verification timed out. Check your connection and try again.';
              });
            } catch (e) {
              if (!ctx.mounted) return;
              setDialogState(() {
                isSaving = false;
                errorText = kIsWeb
                    ? 'Unable to verify $label key from browser (network or CORS blocked).'
                    : 'Unable to verify $label key: $e';
              });
            }
          }

          return PopScope(
            canPop: true,
            child: Focus(
              canRequestFocus: false,
              onKeyEvent: (_, event) {
                if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
                  if (MediaQuery.viewInsetsOf(ctx).bottom > 0) {
                    FocusScope.of(ctx).unfocus();
                    SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
                    if (saveFocus.canRequestFocus) saveFocus.requestFocus();
                  } else {
                    Navigator.pop(ctx);
                  }
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: AlertDialog(
                backgroundColor: _surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: _accent),
                ),
                title: Text(
                  'Connect $label API Key',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: FloxTypography.sectionHeaderSize,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                content: SizedBox(
                  width: 440,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FloxTvDialogTextField(
                        controller: ctrl,
                        focusNode: keyFocus,
                        nextFocusNode: saveFocus,
                        autofocus: true,
                        obscureText: obscureToken,
                        textInputAction: TextInputAction.done,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: FloxTypography.bodyTitleSize,
                          fontFamily: 'monospace',
                        ),
                        decoration: InputDecoration(
                          labelText: '$label API Key',
                          hintText: 'Paste your $label API token',
                          labelStyle: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontSize: FloxTypography.bodyTitleSize,
                          ),
                          hintStyle: TextStyle(
                            color: Colors.white.withValues(alpha: 0.35),
                            fontSize: FloxTypography.bodyTitleSize,
                          ),
                          suffixIcon: IconButton(
                            tooltip: obscureToken ? 'Show token' : 'Hide token',
                            onPressed: () => setDialogState(
                              () => obscureToken = !obscureToken,
                            ),
                            icon: Icon(
                              obscureToken
                                  ? Icons.visibility_rounded
                                  : Icons.visibility_off_rounded,
                              color: Colors.white60,
                              size: 18,
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(
                              color: Colors.white.withValues(alpha: 0.2),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(
                              color: _accent,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                      if (errorText != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          errorText!,
                          style: const TextStyle(
                            color: Color(0xFFF87171),
                            fontSize: FloxTypography.subtitleSize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    focusNode: cancelFocus,
                    onPressed: isSaving ? null : () => Navigator.pop(ctx),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(color: Colors.white70),
                    ),
                  ),
                  ElevatedButton(
                    focusNode: saveFocus,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _accent,
                      foregroundColor: _bg,
                    ),
                    onPressed: isSaving ? null : handleSave,
                    child: isSaving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: _bg,
                            ),
                          )
                        : const Text(
                            'Save & Continue',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    ctrl.dispose();
    keyFocus.dispose();
    cancelFocus.dispose();
    saveFocus.dispose();
    return result;
  }

  /// Resolves a magnet or infoHash specifically via the chosen Debrid provider.
  static Future<String?> resolveMagnetViaProvider({
    required String providerId,
    required String magnetOrHash,
    int? fileIdx,
  }) async {
    final trimmed = magnetOrHash.trim();
    if (trimmed.isEmpty) return null;
    final magnetUri =
        trimmed.startsWith('magnet:') ? trimmed : 'magnet:?xt=urn:btih:$trimmed';

    if (providerId == 'real_debrid') {
      final rdKey = FloxIptvIngestionService.stripBearerPrefix(
        FloxSettingsStore.connectionById('real_debrid').apiKey,
      );
      if (rdKey.isEmpty) return null;
      final headers = {
        'Authorization': 'Bearer $rdKey',
        'User-Agent': FloxIptvIngestionService.defaultBrowserUserAgent,
      };
      final client = FloxIptvIngestionService.createClient(
        connectionTimeout: const Duration(seconds: 12),
      );
      try {
        final addRes = await client
            .post(
              Uri.parse('https://api.real-debrid.com/rest/1.0/torrents/addMagnet'),
              headers: headers,
              body: {'magnet': magnetUri},
            )
            .timeout(const Duration(seconds: 12));
        if (addRes.statusCode != 200 && addRes.statusCode != 201) return null;
        final addJson = jsonDecode(addRes.body);
        final torrentId =
            (addJson is Map ? addJson['id'] : null)?.toString() ?? '';
        if (torrentId.isEmpty) return null;

        await client
            .post(
              Uri.parse(
                'https://api.real-debrid.com/rest/1.0/torrents/selectFiles/$torrentId',
              ),
              headers: headers,
              body: {'files': fileIdx != null ? '${fileIdx + 1}' : 'all'},
            )
            .timeout(const Duration(seconds: 10));

        List<dynamic> links = const [];
        for (int attempt = 0; attempt < 8; attempt++) {
          final infoRes = await client
              .get(
                Uri.parse(
                  'https://api.real-debrid.com/rest/1.0/torrents/info/$torrentId',
                ),
                headers: headers,
              )
              .timeout(const Duration(seconds: 10));
          if (infoRes.statusCode == 200) {
            final infoJson = jsonDecode(infoRes.body);
            if (infoJson is Map &&
                infoJson['links'] is List &&
                (infoJson['links'] as List).isNotEmpty) {
              links = infoJson['links'] as List;
              break;
            }
          }
          await Future.delayed(const Duration(milliseconds: 700));
        }
        if (links.isEmpty) return null;

        final unrestrictRes = await client
            .post(
              Uri.parse('https://api.real-debrid.com/rest/1.0/unrestrict/link'),
              headers: headers,
              body: {'link': links.first.toString()},
            )
            .timeout(const Duration(seconds: 12));
        if (unrestrictRes.statusCode == 200) {
          final uJson = jsonDecode(unrestrictRes.body);
          final dl = (uJson is Map ? uJson['download'] : null)?.toString() ?? '';
          if (dl.startsWith('http')) return dl;
        }
        return null;
      } finally {
        client.close();
      }
    }

    if (providerId == 'torbox') {
      final tbKey = FloxIptvIngestionService.stripBearerPrefix(
        FloxSettingsStore.connectionById('torbox').apiKey,
      );
      if (tbKey.isEmpty) return null;
      final tbHeaders = {
        'Authorization': 'Bearer $tbKey',
        'User-Agent': FloxIptvIngestionService.defaultBrowserUserAgent,
      };
      final client = FloxIptvIngestionService.createClient(
        connectionTimeout: const Duration(seconds: 12),
      );
      try {
        final createReq = http.MultipartRequest(
          'POST',
          Uri.parse('https://api.torbox.app/v1/api/torrents/createtorrent'),
        );
        createReq.headers.addAll(tbHeaders);
        createReq.fields['magnet'] = magnetUri;
        final createStreamed =
            await client.send(createReq).timeout(const Duration(seconds: 12));
        final createBody = await createStreamed.stream.bytesToString();
        if (createStreamed.statusCode != 200 &&
            createStreamed.statusCode != 201) {
          return null;
        }
        final cJson = jsonDecode(createBody);
        final data = cJson is Map ? cJson['data'] : null;
        final torrentId =
            (data is Map ? data['torrent_id'] : null)?.toString() ?? '';
        if (torrentId.isEmpty) return null;

        String? fileId = fileIdx?.toString();
        for (int attempt = 0; attempt < 6 && fileId == null; attempt++) {
          final listRes = await client
              .get(
                Uri.parse(
                  'https://api.torbox.app/v1/api/torrents/mylist?id=$torrentId',
                ),
                headers: tbHeaders,
              )
              .timeout(const Duration(seconds: 10));
          if (listRes.statusCode == 200) {
            final lJson = jsonDecode(listRes.body);
            final tData = lJson is Map ? lJson['data'] : null;
            final files =
                (tData is Map ? tData['files'] as List? : null) ?? const [];
            if (files.isNotEmpty) {
              Map? best;
              num bestSize = -1;
              for (final f in files) {
                if (f is! Map) continue;
                final n = (f['short_name'] ?? f['name'] ?? '')
                    .toString()
                    .toLowerCase();
                final sz = (f['size'] is num) ? f['size'] as num : 0;
                if ((n.endsWith('.mkv') ||
                        n.endsWith('.mp4') ||
                        n.endsWith('.avi') ||
                        n.endsWith('.mov')) &&
                    sz >= bestSize) {
                  best = f;
                  bestSize = sz;
                }
              }
              best ??= files.first is Map ? files.first as Map : null;
              fileId = best?['id']?.toString();
            }
          }
          if (fileId == null) {
            await Future.delayed(const Duration(milliseconds: 650));
          }
        }
        if (fileId == null) return null;

        final dlRes = await client
            .get(
              Uri.parse(
                'https://api.torbox.app/v1/api/torrents/requestdl?token=${Uri.encodeQueryComponent(tbKey)}&torrent_id=$torrentId&file_id=$fileId&zip_link=false',
              ),
              headers: tbHeaders,
            )
            .timeout(const Duration(seconds: 12));
        if (dlRes.statusCode == 200) {
          final dlJson = jsonDecode(dlRes.body);
          final dl = (dlJson is Map ? dlJson['data'] : null)?.toString() ?? '';
          if (dl.startsWith('http')) return dl;
        }
          return null;
        } finally {
          client.close();
        }
      }

      if (providerId == 'alldebrid') {
        final adKey = FloxIptvIngestionService.stripBearerPrefix(
          FloxSettingsStore.connectionById('alldebrid').apiKey,
        );
        if (adKey.isEmpty) return null;
        final client = FloxIptvIngestionService.createClient(
          connectionTimeout: const Duration(seconds: 12),
        );
        try {
          final uploadRes = await client
              .post(
                Uri.parse(
                  'https://api.alldebrid.com/v4/magnet/upload?agent=FLOX&apikey=${Uri.encodeQueryComponent(adKey)}',
                ),
                headers: const {
                  'User-Agent': FloxIptvIngestionService.defaultBrowserUserAgent,
                },
                body: {'magnets[]': magnetUri},
              )
              .timeout(const Duration(seconds: 10));
          if (uploadRes.statusCode != 200) return null;
          final upJson = jsonDecode(uploadRes.body);
          final magnets = (upJson is Map && upJson['data'] is Map)
              ? (upJson['data']['magnets'] as List? ?? const [])
              : const [];
          if (magnets.isEmpty || magnets.first is! Map) return null;
          final magnetId = (magnets.first['id'] ?? '').toString().trim();
          if (magnetId.isEmpty) return null;

          List<dynamic> rawLinks = const [];
          for (int attempt = 0; attempt < 8; attempt++) {
            final stRes = await client
                .get(
                  Uri.parse(
                    'https://api.alldebrid.com/v4/magnet/status?agent=FLOX&apikey=${Uri.encodeQueryComponent(adKey)}&id=${Uri.encodeQueryComponent(magnetId)}',
                  ),
                  headers: const {
                    'User-Agent':
                        FloxIptvIngestionService.defaultBrowserUserAgent,
                  },
                )
                .timeout(const Duration(seconds: 8));
            if (stRes.statusCode == 200) {
              final stJson = jsonDecode(stRes.body);
              final mag = (stJson is Map && stJson['data'] is Map)
                  ? stJson['data']['magnets']
                  : null;
              final links =
                  (mag is Map ? mag['links'] as List? : null) ?? const [];
              if (links.isNotEmpty) {
                rawLinks = links;
                break;
              }
            }
            await Future.delayed(const Duration(milliseconds: 650));
          }
          if (rawLinks.isEmpty) return null;

          String? chosenLink;
          num bestSize = -1;
          if (fileIdx != null && fileIdx >= 0 && fileIdx < rawLinks.length) {
            final cand = rawLinks[fileIdx];
            if (cand is Map) {
              chosenLink = (cand['link'] ?? '').toString().trim();
            }
          }
          if (chosenLink == null || chosenLink.isEmpty) {
            for (final l in rawLinks) {
              if (l is! Map) continue;
              final fn = (l['filename'] ?? '').toString().toLowerCase();
              final sz = (l['size'] is num) ? l['size'] as num : 0;
              final u = (l['link'] ?? '').toString().trim();
              if (u.isEmpty) continue;
              if ((fn.endsWith('.mkv') ||
                      fn.endsWith('.mp4') ||
                      fn.endsWith('.avi') ||
                      fn.endsWith('.mov')) &&
                  sz >= bestSize) {
                chosenLink = u;
                bestSize = sz;
              }
            }
            chosenLink ??= (rawLinks.first is Map
                    ? (rawLinks.first['link'] ?? '')
                    : '')
                .toString()
                .trim();
          }
          if (chosenLink.isEmpty) return null;

          final unlockRes = await client
              .get(
                Uri.parse(
                  'https://api.alldebrid.com/v4/link/unlock?agent=FLOX&apikey=${Uri.encodeQueryComponent(adKey)}&link=${Uri.encodeQueryComponent(chosenLink)}',
                ),
                headers: const {
                  'User-Agent': FloxIptvIngestionService.defaultBrowserUserAgent,
                },
              )
              .timeout(const Duration(seconds: 10));
          if (unlockRes.statusCode == 200) {
            final ulJson = jsonDecode(unlockRes.body);
            final dl = (ulJson is Map && ulJson['data'] is Map
                    ? ulJson['data']['link']
                    : '')
                .toString()
                .trim();
            if (dl.startsWith('http')) return dl;
          }
          return null;
        } finally {
          client.close();
        }
      }

      if (providerId == 'premiumize') {
        final pmKey = FloxIptvIngestionService.stripBearerPrefix(
          FloxSettingsStore.connectionById('premiumize').apiKey,
        );
        if (pmKey.isEmpty) return null;
        final client = FloxIptvIngestionService.createClient(
          connectionTimeout: const Duration(seconds: 12),
        );
        try {
          final res = await client
              .post(
                Uri.parse(
                  'https://www.premiumize.me/api/transfer/directdl?apikey=${Uri.encodeQueryComponent(pmKey)}',
                ),
                headers: const {
                  'User-Agent': FloxIptvIngestionService.defaultBrowserUserAgent,
                },
                body: {'src': magnetUri},
              )
              .timeout(const Duration(seconds: 12));
          if (res.statusCode != 200) return null;
          final dec = jsonDecode(res.body);
          if (dec is! Map || dec['status'] != 'success') return null;
          final content = (dec['content'] as List?) ?? const [];
          if (fileIdx != null && fileIdx >= 0 && fileIdx < content.length) {
            final item = content[fileIdx];
            if (item is Map) {
              final link =
                  (item['link'] ?? item['stream_link'] ?? '').toString().trim();
              if (link.startsWith('http')) return link;
            }
          }
          String? bestLink;
          num bestSize = -1;
          for (final item in content) {
            if (item is! Map) continue;
            final path = (item['path'] ?? '').toString().toLowerCase();
            final sz = (item['size'] is num) ? item['size'] as num : 0;
            final link =
                (item['link'] ?? item['stream_link'] ?? '').toString().trim();
            if (!link.startsWith('http')) continue;
            if ((path.endsWith('.mkv') ||
                    path.endsWith('.mp4') ||
                    path.endsWith('.avi') ||
                    path.endsWith('.mov')) &&
                sz >= bestSize) {
              bestLink = link;
              bestSize = sz;
            }
            bestLink ??= link;
          }
          return bestLink;
        } finally {
          client.close();
        }
      }

      return null;
  }

  /// Opens `Choose provider`, resolves IMDb ID + streams for the title, and
  /// returns a ready HTTP URL for immediate FLOX Player playback.
  static Future<FloxResolvedPlayback?> discoverAndResolveDebridStream(
    BuildContext context, {
    required String title,
    required String mediaType,
    String mediaId = '',
    String? imdbId,
    int? season,
    int? episode,
    String? initialMagnetOrHash,
    int? initialFileIdx,
    bool forcePrompt = false,
  }) async {
    final chosenProvider = await showChooseProviderModal(
      context,
      forcePrompt: forcePrompt,
    );
    if (chosenProvider == null || !context.mounted) return null;

    final rdKey = FloxSettingsStore.connectionById('real_debrid').apiKey.trim();
    final tbKey = FloxSettingsStore.connectionById('torbox').apiKey.trim();
    final adKey = FloxSettingsStore.connectionById('alldebrid').apiKey.trim();
    final pmKey = FloxSettingsStore.connectionById('premiumize').apiKey.trim();
    final List<String> activeProviders = chosenProvider == 'both'
        ? [
            if (rdKey.isNotEmpty) 'real_debrid',
            if (tbKey.isNotEmpty) 'torbox',
            if (adKey.isNotEmpty) 'alldebrid',
            if (pmKey.isNotEmpty) 'premiumize',
          ]
        : [chosenProvider];
    if (activeProviders.isEmpty) {
      activeProviders.add(chosenProvider == 'torbox'
          ? 'torbox'
          : (chosenProvider == 'alldebrid'
              ? 'alldebrid'
              : (chosenProvider == 'premiumize'
                  ? 'premiumize'
                  : 'real_debrid')));
    }

    var resolvedProviderId = activeProviders.first;
    var providerLabel = switch (chosenProvider) {
      'both' => 'RD / TB / AD / PM',
      'torbox' => 'TorBox',
      'alldebrid' => 'AllDebrid',
      'premiumize' => 'Premiumize',
      _ => 'Real-Debrid',
    };
    final apiKey = FloxSettingsStore.connectionById(resolvedProviderId).apiKey.trim();

    var dialogOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Dialog(
        backgroundColor: _surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Colors.white12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: _crimson,
                ),
              ),
              const SizedBox(width: 16),
              Flexible(
                child: Text(
                  'Resolving stream via $providerLabel...',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    String? finalUrl;
    String? err;
    try {
      if (initialMagnetOrHash != null &&
          initialMagnetOrHash.trim().isNotEmpty) {
        if (activeProviders.length > 1) {
          final resolvedList = await Future.wait(
            activeProviders.map((pid) async {
              final url = await resolveMagnetViaProvider(
                providerId: pid,
                magnetOrHash: initialMagnetOrHash,
                fileIdx: initialFileIdx,
              );
              return (pid: pid, url: url);
            }),
          );
          for (final item in resolvedList) {
            if (item.url != null && item.url!.startsWith('http')) {
              finalUrl = item.url;
              resolvedProviderId = item.pid;
              providerLabel = switch (item.pid) {
                'torbox' => 'TorBox',
                'alldebrid' => 'AllDebrid',
                'premiumize' => 'Premiumize',
                _ => 'Real-Debrid',
              };
              break;
            }
          }
        } else {
          finalUrl = await resolveMagnetViaProvider(
            providerId: resolvedProviderId,
            magnetOrHash: initialMagnetOrHash,
            fileIdx: initialFileIdx,
          );
        }
      }

      if (finalUrl == null) {
        final normalizedType = normalizeMediaType(mediaType);
        final effectiveImdb = normalizeValidImdbId(imdbId) ??
            await resolveImdbId(
              mediaId: mediaId,
              title: title,
              mediaType: normalizedType,
            );

        final List<String> directUrls = [];
        final List<({String hash, int? fileIdx})> magnetCandidates = [];

        if (effectiveImdb != null && isValidImdbId(effectiveImdb)) {
          final targetId = normalizedType == 'series'
              ? '$effectiveImdb:${season ?? 1}:${episode ?? 1}'
              : effectiveImdb;
          final endpoints = <String>[
            for (final pid in activeProviders)
              if (FloxSettingsStore.connectionById(pid).apiKey.trim().isNotEmpty)
                () {
                  final cleanKey = Uri.encodeComponent(
                    FloxIptvIngestionService.stripBearerPrefix(
                      FloxSettingsStore.connectionById(pid).apiKey,
                    ),
                  );
                  final pName = switch (pid) {
                    'torbox' => 'torbox',
                    'alldebrid' => 'alldebrid',
                    'premiumize' => 'premiumize',
                    _ => 'realdebrid',
                  };
                  return 'https://torrentio.strem.fun/$pName=$cleanKey/stream/$normalizedType/$targetId.json';
                }(),
            if (apiKey.isEmpty)
              'https://torrentio.strem.fun/stream/$normalizedType/$targetId.json',
          ];
          for (final addon in AddonsRegistry.sharedStremioAddons) {
            final u = addon.url.trim();
            if (!addon.isEnabled || !u.startsWith('http') || !addon.providesStreams) {
              continue;
            }
            final ep = buildStremioResourceUrl(
              u,
              resource: 'stream',
              mediaType: normalizedType,
              targetId: targetId,
            );
            if (ep.isNotEmpty) endpoints.add(ep);
          }

          for (final ep in endpoints.take(5)) {
            try {
              final res = await FloxIptvIngestionService.resilientGet(
                ep,
                retryOnAuthFailure: false,
                timeout: const Duration(seconds: 8),
              );
              if (res.statusCode != 200) continue;
              final dec =
                  jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
              final streams = (dec is Map ? dec['streams'] as List? : null) ??
                  const [];
              for (final st in streams) {
                if (st is! Map) continue;
                final sUrl = (st['url'] ?? '').toString().trim();
                final sHash = (st['infoHash'] ?? '').toString().trim();
                final fIdx = st['fileIdx'] is int ? st['fileIdx'] as int : null;
                if (sUrl.startsWith('http')) {
                  directUrls.add(sUrl);
                } else if (sHash.isNotEmpty) {
                  magnetCandidates.add((hash: sHash, fileIdx: fIdx));
                }
              }
              if (directUrls.isNotEmpty) break;
            } catch (_) {}
          }
        }

        if (directUrls.isNotEmpty) {
          finalUrl = directUrls.first;
        } else {
          if (magnetCandidates.isEmpty) {
            final queryTitle = title
                .replaceAll(
                  RegExp(r'\.(mkv|mp4|avi|mov|webm)$', caseSensitive: false),
                  '',
                )
                .replaceAll('.', ' ')
                .trim();
            final searchQuery = normalizedType == 'series' &&
                    season != null &&
                    episode != null
                ? '$queryTitle S${season.toString().padLeft(2, '0')}E${episode.toString().padLeft(2, '0')}'
                : queryTitle;
            try {
              final res = await FloxIptvIngestionService.resilientPost(
                'https://api.knaben.org/v1',
                headers: const {
                  'Content-Type': 'application/json',
                  'Accept': 'application/json',
                },
                body: jsonEncode({
                  'search_type': '100%',
                  'search_field': 'title',
                  'query': searchQuery,
                  'order_by': 'seeders',
                  'order_direction': 'desc',
                  'from': 0,
                  'size': 8,
                }),
                retryOnAuthFailure: false,
                timeout: const Duration(seconds: 8),
              );
              if (res.statusCode == 200) {
                final dec =
                    jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
                final hits =
                    (dec is Map ? dec['hits'] as List? : null) ?? const [];
                for (final h in hits.take(4)) {
                  if (h is Map) {
                    final ih = (h['hash'] ?? h['infoHash'] ?? '')
                        .toString()
                        .trim();
                    if (ih.isNotEmpty) {
                      magnetCandidates.add((hash: ih, fileIdx: null));
                    }
                  }
                }
              }
            } catch (_) {}
          }

          for (final cand in magnetCandidates.take(3)) {
            if (activeProviders.length > 1) {
              final hits = await Future.wait(
                activeProviders.map((pid) async {
                  final url = await resolveMagnetViaProvider(
                    providerId: pid,
                    magnetOrHash: cand.hash,
                    fileIdx: cand.fileIdx,
                  );
                  return (pid: pid, url: url);
                }),
              );
              for (final hit in hits) {
                if (hit.url != null && hit.url!.startsWith('http')) {
                  finalUrl = hit.url;
                  resolvedProviderId = hit.pid;
                  providerLabel = switch (hit.pid) {
                    'torbox' => 'TorBox',
                    'alldebrid' => 'AllDebrid',
                    'premiumize' => 'Premiumize',
                    _ => 'Real-Debrid',
                  };
                  break;
                }
              }
            } else {
              final resolved = await resolveMagnetViaProvider(
                providerId: resolvedProviderId,
                magnetOrHash: cand.hash,
                fileIdx: cand.fileIdx,
              );
              if (resolved != null && resolved.startsWith('http')) {
                finalUrl = resolved;
              }
            }
            if (finalUrl != null) break;
          }
        }
      }
    } catch (e) {
      err = '$providerLabel resolution failed: $e';
    } finally {
      if (dialogOpen && context.mounted) {
        Navigator.of(context, rootNavigator: true).maybePop();
        dialogOpen = false;
      }
    }

    if (finalUrl != null && finalUrl.startsWith('http')) {
      final streamUa =
          FloxIptvIngestionService.buildRequestHeaders()['User-Agent'] ??
              FloxIptvIngestionService.defaultStreamUserAgent;
      return FloxResolvedPlayback(
        url: finalUrl,
        providerId: resolvedProviderId,
        providerLabel: providerLabel,
        title: title,
        headers: {'User-Agent': streamUa},
      );
    }

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF7F1D1D),
          content: Text(
            err ??
                'No cached streams returned from $providerLabel for "$title". Try switching providers in Settings.',
          ),
        ),
      );
    }
    return null;
  }

  /// Queries Emby/Jellyfin `/Items/{itemId}/PlaybackInfo` to resolve
  /// `MediaSourceId` and container, returning both a true Direct-Play URL
  /// (`stream.<container>?Static=true&mediaSourceId=...&deviceId=...&api_key=...`)
  /// and an automatic HLS (`master.m3u8`) transcode fallback URL.
  static Future<FloxEmbyJellyfinResolvedPlayback> resolveEmbyJellyfinPlayback({
    required String serverUrl,
    required String accessToken,
    required String itemId,
    String userId = '',
    String initialMediaSourceId = '',
    String initialContainer = '',
  }) async {
    final base = FloxIptvIngestionService.normalizeServerBase(serverUrl);
    final token = accessToken.trim();
    final cleanItemId = itemId.trim();
    const deviceId = 'flox-tv';
    final streamUa =
        FloxIptvIngestionService.buildRequestHeaders()['User-Agent'] ??
            FloxIptvIngestionService.defaultStreamUserAgent;

    final headers = <String, String>{
      'User-Agent': streamUa,
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'X-Emby-Authorization':
          'MediaBrowser Client="FLOX", Device="FireTV", DeviceId="$deviceId", Version="1.0.0"${token.isNotEmpty ? ', Token="$token"' : ''}',
      if (token.isNotEmpty) 'X-Emby-Token': token,
      if (token.isNotEmpty) 'X-MediaBrowser-Token': token,
    };

    String msId = initialMediaSourceId.trim();
    String container = initialContainer
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]'), '');
    String transcodingPath = '';

    if (base.isNotEmpty && cleanItemId.isNotEmpty) {
      final infoEndpoint =
          '$base/Items/${Uri.encodeComponent(cleanItemId)}/PlaybackInfo';
      final infoUri = Uri.parse(infoEndpoint).replace(
        queryParameters: {
          if (userId.trim().isNotEmpty) 'UserId': userId.trim(),
          'DeviceId': deviceId,
          if (token.isNotEmpty) 'api_key': token,
        },
      );
      try {
        var res = await FloxIptvIngestionService.resilientPost(
          infoUri.toString(),
          headers: headers,
          body: jsonEncode({
            if (userId.trim().isNotEmpty) 'UserId': userId.trim(),
            'DeviceId': deviceId,
            'AutoOpenLiveStream': true,
          }),
          timeout: const Duration(seconds: 6),
        );
        if (res.statusCode != 200) {
          res = await FloxIptvIngestionService.resilientGet(
            infoUri.toString(),
            extraHeaders: headers,
            timeout: const Duration(seconds: 6),
          );
        }
        if (res.statusCode == 200) {
          final dec = jsonDecode(
            utf8.decode(res.bodyBytes, allowMalformed: true),
          );
          final sources = (dec is Map ? dec['MediaSources'] as List? : null) ??
              const [];
          Map? chosen;
          for (final s in sources) {
            if (s is! Map) continue;
            if (msId.isNotEmpty && (s['Id'] ?? '').toString() == msId) {
              chosen = s;
              break;
            }
            chosen ??= s;
          }
          if (chosen != null) {
            final resolvedId = (chosen['Id'] ?? '').toString().trim();
            if (resolvedId.isNotEmpty) msId = resolvedId;

            final rawContainer = (chosen['Container'] ?? '').toString().trim();
            if (rawContainer.isNotEmpty) {
              container = rawContainer
                  .split(',')
                  .first
                  .trim()
                  .toLowerCase()
                  .replaceAll(RegExp(r'[^a-z0-9]'), '');
            } else {
              final rawPath = (chosen['Path'] ?? '').toString().trim();
              final dotIdx = rawPath.lastIndexOf('.');
              if (dotIdx > 0 && dotIdx < rawPath.length - 1) {
                final ext = rawPath
                    .substring(dotIdx + 1)
                    .toLowerCase()
                    .replaceAll(RegExp(r'[^a-z0-9]'), '');
                if (ext.isNotEmpty && ext.length <= 5) {
                  container = ext;
                }
              }
            }
            transcodingPath =
                (chosen['TranscodingUrl'] ?? '').toString().trim();
          }
        }
      } catch (_) {}
    }

    if (msId.isEmpty) msId = cleanItemId;
    if (container.isEmpty) container = 'mkv';

    final tokenQ = token.isNotEmpty
        ? '&api_key=${Uri.encodeQueryComponent(token)}'
        : '';
    final msQ = msId.isNotEmpty
        ? '&mediaSourceId=${Uri.encodeQueryComponent(msId)}'
        : '';

    final directUrl =
        '$base/Videos/${Uri.encodeComponent(cleanItemId)}/stream.$container?Static=true$msQ&deviceId=$deviceId$tokenQ';

    String hlsFallbackUrl =
        '$base/Videos/${Uri.encodeComponent(cleanItemId)}/master.m3u8?MediaSourceId=${Uri.encodeQueryComponent(msId)}&DeviceId=$deviceId$tokenQ';
    if (transcodingPath.startsWith('/')) {
      final cand = '$base$transcodingPath';
      if (token.isNotEmpty && !cand.contains('api_key=')) {
        hlsFallbackUrl =
            cand.contains('?') ? '$cand$tokenQ' : '$cand?api_key=${Uri.encodeQueryComponent(token)}';
      } else {
        hlsFallbackUrl = cand;
      }
    }

    final playbackHeaders = <String, String>{
      'User-Agent': streamUa,
      'X-Emby-Authorization': headers['X-Emby-Authorization']!,
      if (token.isNotEmpty) 'X-Emby-Token': token,
      if (token.isNotEmpty) 'X-MediaBrowser-Token': token,
    };

    return FloxEmbyJellyfinResolvedPlayback(
      directUrl: directUrl,
      hlsFallbackUrl: hlsFallbackUrl,
      mediaSourceId: msId,
      container: container,
      headers: playbackHeaders,
    );
  }

  static final RegExp _kEnAudioTokenRegex = RegExp(
    r'(?<![A-Z0-9])(ENGLISH|ENG|EN|EN-US|EN-GB|EN-AU|EN-CA)(?![A-Z0-9])|(?<![A-Z0-9])EN\+|(?<![A-Z0-9])EN[\s._-]*AUDIO(?![A-Z0-9])|(?<![A-Z0-9])AUDIO[\s._:=/-]*(?:ENG|ENGLISH|EN)(?![A-Z0-9])|[🇺🇸🇬🇧]',
    caseSensitive: false,
  );

  static final RegExp _kDualOrMultiAudioRegex = RegExp(
    r'(?<![A-Z0-9])(DUAL(?:[\s._-]*AUDIO)?|MULTI(?:[\s._-]*AUDIO)?)(?![A-Z0-9])',
    caseSensitive: false,
  );

  static final RegExp _kStripSubTokensForAudioRegex = RegExp(
    r'(?<![A-Z0-9])(?:ENG|ENGLISH|EN|EN-US|EN-GB|MULTI)[\s._-]*(?:SUB|SUBS|SUBBED|SUBTITLE|SUBTITLES|CC|SDH)(?![A-Z0-9])|(?<![A-Z0-9])(?:SUB|SUBS|SUBBED|SUBTITLE|SUBTITLES)[\s._:=/-]*(?:ENG|ENGLISH|EN|EN-US|EN-GB|MULTI)(?![A-Z0-9])|(?<![A-Z0-9])(?:MULTISUBS?|MSUBS?|ESUBS?)(?![A-Z0-9])',
    caseSensitive: false,
  );

  static final RegExp _kNonEnglishAudioOnlyRegex = RegExp(
    r'(?<![A-Z0-9])(FRENCH|TRUEFRENCH|VOSTFR|FRE|FRA|GERMAN|GER|DEU|SPANISH|SPA|ESP|LATINO|CASTELLANO|ITALIAN|ITA|RUSSIAN|RUS|HINDI|HIN|TAMIL|TAM|TELUGU|TEL|MALAYALAM|KANNADA|BENGALI|JAPANESE|JPN|KOREAN|KOR|CHINESE|CHI|MANDARIN|CANTONESE|ARABIC|ARA|CZECH|CZE|POLISH|POL|TURKISH|TUR|PORTUGUESE|POR|PT-BR|DUTCH|DUT|NLD)(?![A-Z0-9])',
    caseSensitive: false,
  );

  static final List<({RegExp pattern, String code})> _kForeignAudioLangCodes = [
    (pattern: RegExp(r'(?<![A-Z0-9])(FRENCH|TRUEFRENCH|VOSTFR|FRE|FRA)(?![A-Z0-9])', caseSensitive: false), code: 'FR'),
    (pattern: RegExp(r'(?<![A-Z0-9])(GERMAN|GER|DEU)(?![A-Z0-9])', caseSensitive: false), code: 'DE'),
    (pattern: RegExp(r'(?<![A-Z0-9])(SPANISH|SPA|ESP|LATINO|CASTELLANO)(?![A-Z0-9])', caseSensitive: false), code: 'ES'),
    (pattern: RegExp(r'(?<![A-Z0-9])(ITALIAN|ITA)(?![A-Z0-9])', caseSensitive: false), code: 'IT'),
    (pattern: RegExp(r'(?<![A-Z0-9])(RUSSIAN|RUS)(?![A-Z0-9])', caseSensitive: false), code: 'RU'),
    (pattern: RegExp(r'(?<![A-Z0-9])(HINDI|HIN)(?![A-Z0-9])', caseSensitive: false), code: 'HI'),
    (pattern: RegExp(r'(?<![A-Z0-9])(TAMIL|TAM)(?![A-Z0-9])', caseSensitive: false), code: 'TA'),
    (pattern: RegExp(r'(?<![A-Z0-9])(TELUGU|TEL)(?![A-Z0-9])', caseSensitive: false), code: 'TE'),
    (pattern: RegExp(r'(?<![A-Z0-9])MALAYALAM(?![A-Z0-9])', caseSensitive: false), code: 'ML'),
    (pattern: RegExp(r'(?<![A-Z0-9])KANNADA(?![A-Z0-9])', caseSensitive: false), code: 'KN'),
    (pattern: RegExp(r'(?<![A-Z0-9])BENGALI(?![A-Z0-9])', caseSensitive: false), code: 'BN'),
    (pattern: RegExp(r'(?<![A-Z0-9])(JAPANESE|JPN)(?![A-Z0-9])', caseSensitive: false), code: 'JA'),
    (pattern: RegExp(r'(?<![A-Z0-9])(KOREAN|KOR)(?![A-Z0-9])', caseSensitive: false), code: 'KO'),
    (pattern: RegExp(r'(?<![A-Z0-9])(CHINESE|CHI|MANDARIN|CANTONESE)(?![A-Z0-9])', caseSensitive: false), code: 'ZH'),
    (pattern: RegExp(r'(?<![A-Z0-9])(ARABIC|ARA)(?![A-Z0-9])', caseSensitive: false), code: 'AR'),
    (pattern: RegExp(r'(?<![A-Z0-9])(CZECH|CZE)(?![A-Z0-9])', caseSensitive: false), code: 'CS'),
    (pattern: RegExp(r'(?<![A-Z0-9])(POLISH|POL)(?![A-Z0-9])', caseSensitive: false), code: 'PL'),
    (pattern: RegExp(r'(?<![A-Z0-9])(TURKISH|TUR)(?![A-Z0-9])', caseSensitive: false), code: 'TR'),
    (pattern: RegExp(r'(?<![A-Z0-9])(PORTUGUESE|POR|PT-BR)(?![A-Z0-9])', caseSensitive: false), code: 'PT'),
    (pattern: RegExp(r'(?<![A-Z0-9])(DUTCH|DUT|NLD)(?![A-Z0-9])', caseSensitive: false), code: 'NL'),
  ];

  static final RegExp _kNoSubRegex = RegExp(
    r'(?<![A-Z0-9])(NO[\s._-]*(?:EN|ENG|ENGLISH)?[\s._-]*SUBS?|WITHOUT[\s._-]*SUBS?|UNSUBBED)(?![A-Z0-9])',
    caseSensitive: false,
  );

  static final RegExp _kEsubRegex = RegExp(
    r'(?<![A-Z0-9])ESUBS?(?![A-Z0-9])',
    caseSensitive: false,
  );

  static final RegExp _kExplicitEnSubRegex = RegExp(
    r'(?<![A-Z0-9])(?:ENG|ENGLISH|EN|EN-US|EN-GB)[\s._-]*(?:SUB|SUBS|SUBBED|SUBTITLE|SUBTITLES|CC|SDH)(?![A-Z0-9])'
    r'|(?<![A-Z0-9])(?:SUB|SUBS|SUBBED|SUBTITLE|SUBTITLES)[\s._:=/-]*(?:ENG|ENGLISH|EN|EN-US|EN-GB)(?![A-Z0-9])'
    r'|(?<![A-Z0-9])(?:SUB|SUBS|SUBTITLES?)[\s._:=/-]+(?:[A-Z]{2,12}[\s,./|+\-]+)+(?:ENG|ENGLISH|EN|EN-US|EN-GB)(?![A-Z0-9])',
    caseSensitive: false,
  );

  static final RegExp _kMultiSubRegex = RegExp(
    r'(?<![A-Z0-9])(MULTISUBS?|MULTI[\s._-]*SUBS?|MSUBS?)(?![A-Z0-9])',
    caseSensitive: false,
  );

  static final RegExp _kCcSdhRegex = RegExp(
    r'(?<![A-Z0-9])(CC|SDH)(?![A-Z0-9])',
    caseSensitive: false,
  );

  static final RegExp _kNonEnSubRegex = RegExp(
    r'(?<![A-Z0-9])VOSTFR(?![A-Z0-9])'
    r'|(?<![A-Z0-9])(?:FRE|FRA|FRENCH|GER|DEU|GERMAN|SPA|ESP|SPANISH|LATINO|ITA|ITALIAN|RUS|RUSSIAN|HIN|HINDI|TAM|TAMIL|TEL|TELUGU|JPN|JAPANESE|KOR|KOREAN|CHI|CHINESE|ARA|ARABIC|POL|POLISH|TUR|TURKISH|POR|PORTUGUESE|DUT|DUTCH|NLD|CZE|CZECH)[\s._-]*(?:SUB|SUBS|SUBBED|SUBTITLE|SUBTITLES)(?![A-Z0-9])'
    r'|(?<![A-Z0-9])(?:SUB|SUBS|SUBBED|SUBTITLE|SUBTITLES)[\s._:=/-]*(?:FRE|FRA|FRENCH|GER|DEU|GERMAN|SPA|ESP|SPANISH|LATINO|ITA|ITALIAN|RUS|RUSSIAN|HIN|HINDI|TAM|TAMIL|TEL|TELUGU|JPN|JAPANESE|KOR|KOREAN|CHI|CHINESE|ARA|ARABIC|POL|POLISH|TUR|TURKISH|POR|PORTUGUESE|DUT|DUTCH|NLD|CZE|CZECH)(?![A-Z0-9])',
    caseSensitive: false,
  );

  static final RegExp _kEnglishSubEntryRegex = RegExp(
    r'^(?:en|eng|en[-_][a-z]{2}|english)(?:$|[\s._\-/])',
    caseSensitive: false,
  );

  static final RegExp _kSdResolutionRegex = RegExp(
    r'(?<![A-Z0-9])(480P|576P|360P|SD)(?![A-Z0-9])',
    caseSensitive: false,
  );

  static List<String> extractInlineSubtitleLanguages(dynamic rawSubtitles) {
    if (rawSubtitles is! List) return const [];
    final out = <String>[];
    for (final sub in rawSubtitles) {
      if (sub is String) {
        final v = sub.trim();
        if (v.isNotEmpty && !out.contains(v)) out.add(v);
      } else if (sub is Map) {
        final lang = (sub['lang'] ?? sub['language'] ?? sub['label'] ?? '')
            .toString()
            .trim();
        if (lang.isNotEmpty && !out.contains(lang)) out.add(lang);
      }
    }
    return out;
  }

  static bool _isEnglishSubtitleEntry(String entry) {
    final raw = entry.trim().toLowerCase();
    if (raw.isEmpty) return false;
    final colonIdx = raw.indexOf(':');
    final langPart = colonIdx >= 0 ? raw.substring(0, colonIdx).trim() : raw;
    return _kEnglishSubEntryRegex.hasMatch(langPart);
  }

  static int resolutionRankOf(String combinedText) {
    final upper = combinedText.toUpperCase();
    if (upper.contains('2160P') ||
        upper.contains('4K') ||
        upper.contains('UHD')) {
      return 4;
    }
    if (upper.contains('1080P') || upper.contains('FHD')) return 3;
    if (upper.contains('720P')) return 2;
    if (_kSdResolutionRegex.hasMatch(upper)) return 1;
    return 0;
  }

  static ({String label, bool confirmed, int rank}) detectResolutionBadge(
    String combinedText,
  ) {
    final rank = resolutionRankOf(combinedText);
    if (rank >= 4) return (label: '4K', confirmed: true, rank: rank);
    if (rank == 3) return (label: '1080p', confirmed: true, rank: rank);
    if (rank == 2) return (label: '720p', confirmed: true, rank: rank);
    if (rank == 1) return (label: 'SD', confirmed: true, rank: rank);
    return (label: 'Res: Unknown', confirmed: false, rank: 0);
  }

  static bool hasExplicitEnglishAudio(String combinedText) {
    final audioText = combinedText.replaceAll(_kStripSubTokensForAudioRegex, ' ');
    if (_kEnAudioTokenRegex.hasMatch(audioText)) return true;
    if (_kDualOrMultiAudioRegex.hasMatch(audioText)) return true;
    return false;
  }

  static bool hasEnglishAudioMatch(String combinedText) {
    if (hasExplicitEnglishAudio(combinedText)) return true;
    final audioText = combinedText.replaceAll(_kStripSubTokensForAudioRegex, ' ');
    // Standard releases without explicit foreign language tags remain eligible over foreign-only.
    return !_kNonEnglishAudioOnlyRegex.hasMatch(audioText);
  }

  static ({String label, bool confirmed, bool isUnknown}) detectAudioBadge(
    String combinedText,
  ) {
    if (hasExplicitEnglishAudio(combinedText)) {
      return (label: 'EN Audio', confirmed: true, isUnknown: false);
    }
    final audioText = combinedText.replaceAll(_kStripSubTokensForAudioRegex, ' ');
    for (final entry in _kForeignAudioLangCodes) {
      if (entry.pattern.hasMatch(audioText)) {
        return (
          label: '${entry.code} Audio',
          confirmed: false,
          isUnknown: false,
        );
      }
    }
    return (label: 'Audio: Unknown', confirmed: false, isUnknown: true);
  }

  static ({String label, bool confirmed, bool isUnknown}) detectSubtitleBadge(
    String combinedText, {
    List<String> subtitles = const [],
  }) {
    if (_kNoSubRegex.hasMatch(combinedText)) {
      return (label: 'No EN Sub', confirmed: false, isUnknown: false);
    }
    if (_kEsubRegex.hasMatch(combinedText)) {
      return (label: 'ESub', confirmed: true, isUnknown: false);
    }
    if (_kExplicitEnSubRegex.hasMatch(combinedText) ||
        _kMultiSubRegex.hasMatch(combinedText)) {
      return (label: 'EN Sub', confirmed: true, isUnknown: false);
    }
    if (subtitles.any(_isEnglishSubtitleEntry)) {
      return (label: 'EN Sub', confirmed: true, isUnknown: false);
    }
    if (_kCcSdhRegex.hasMatch(combinedText)) {
      return (label: 'CC', confirmed: true, isUnknown: false);
    }
    if (subtitles.isNotEmpty || _kNonEnSubRegex.hasMatch(combinedText)) {
      return (label: 'No EN Sub', confirmed: false, isUnknown: false);
    }
    return (label: 'Sub: Unknown', confirmed: false, isUnknown: true);
  }

  static bool hasEnglishSubtitlesMatch(
    String combinedText, {
    List<String> subtitles = const [],
  }) {
    return detectSubtitleBadge(combinedText, subtitles: subtitles).confirmed;
  }

  /// Default "4K | EN Audio | EN Subtitles" preference rank with graceful fallback:
  /// 6: 4K + confirmed EN Audio + confirmed EN Sub/ESub/CC
  /// 5: 4K + non-foreign audio + confirmed EN Sub/ESub/CC
  /// 4: 4K + confirmed EN Audio
  /// 3: 1080p + confirmed EN Audio + confirmed EN Sub/ESub/CC
  /// 2: 4K + non-foreign audio
  /// 1: 1080p + non-foreign audio + confirmed EN Sub/ESub/CC
  /// 0: Best remaining stream
  static int defaultPreferenceRank(
    String combinedText, {
    List<String> subtitles = const [],
  }) {
    final res = resolutionRankOf(combinedText);
    final hasExplicitEn = hasExplicitEnglishAudio(combinedText);
    final hasNonForeign = hasEnglishAudioMatch(combinedText);
    final hasEnSubs = hasEnglishSubtitlesMatch(
      combinedText,
      subtitles: subtitles,
    );
    if (res >= 4 && hasExplicitEn && hasEnSubs) return 6;
    if (res >= 4 && hasNonForeign && hasEnSubs) return 5;
    if (res >= 4 && hasExplicitEn) return 4;
    if (res == 3 && hasExplicitEn && hasEnSubs) return 3;
    if (res >= 4 && hasNonForeign) return 2;
    if (res == 3 && hasNonForeign && hasEnSubs) return 1;
    return 0;
  }

  /// Strict Source Priority Hierarchy:
  /// Tier 1 (0): Cached Real-Debrid (RD/RD+) and TorBox (TB/TB+)
  /// Tier 2 (1..3): FlixStreams (1) -> Easynews (2) -> HDHub (3)
  /// Tier 3 (4): Remaining External Add-ons (sorted dynamically by stream count desc)
  static int sourcePriorityTierForMetadata({
    required String providerName,
    String addonName = '',
    String trackerName = '',
    String sourceCategory = '',
    List<String> qualityBadges = const [],
    bool isCachedDebrid = false,
  }) {
    final cat = sourceCategory.trim().toUpperCase();
    final upper =
        '$providerName $addonName $trackerName ${qualityBadges.join(' ')}'
            .toUpperCase();

    final isRdOrTb = cat == 'RD' ||
        cat == 'TB' ||
        upper.contains('RD+') ||
        upper.contains('TB+') ||
        upper.contains('REAL-DEBRID') ||
        upper.contains('REALDEBRID') ||
        upper.contains('TORBOX') ||
        upper.contains('(RD)') ||
        upper.contains('(TB)');

    final hasExplicitCachedMarker = isCachedDebrid ||
        upper.contains('RD+') ||
        upper.contains('TB+') ||
        upper.contains('CACHED') ||
        upper.contains('INSTANT') ||
        upper.contains('CLOUD');

    if (isRdOrTb && hasExplicitCachedMarker) {
      return 0; // Tier 1: Cached RD / TB
    }
    if (upper.contains('FLIXSTREAMS')) return 1; // Tier 2.1
    if (upper.contains('EASYNEWS')) return 2; // Tier 2.2
    if (upper.contains('HDHUB')) return 3; // Tier 2.3
    return 4; // Tier 3: Remaining External Add-ons
  }

  static void sortUnifiedStreamCandidates(
    List<FloxUnifiedStreamCandidate> items,
  ) {
    if (items.length <= 1) return;
    final providerCounts = <String, int>{};
    for (final c in items) {
      providerCounts[c.providerName] =
          (providerCounts[c.providerName] ?? 0) + 1;
    }

    items.sort((a, b) {
      final aText =
          '${a.providerName} ${a.addonName} ${a.title} ${a.description} ${a.filename} ${a.qualityBadges.join(' ')}';
      final bText =
          '${b.providerName} ${b.addonName} ${b.title} ${b.description} ${b.filename} ${b.qualityBadges.join(' ')}';

      final aTier = sourcePriorityTierForMetadata(
        providerName: a.providerName,
        addonName: a.addonName,
        trackerName: a.trackerName,
        sourceCategory: a.sourceCategory,
        qualityBadges: a.qualityBadges,
        isCachedDebrid: a.isCachedDebrid,
      );
      final bTier = sourcePriorityTierForMetadata(
        providerName: b.providerName,
        addonName: b.addonName,
        trackerName: b.trackerName,
        sourceCategory: b.sourceCategory,
        qualityBadges: b.qualityBadges,
        isCachedDebrid: b.isCachedDebrid,
      );
      final tierCmp = aTier.compareTo(bTier);
      if (tierCmp != 0) return tierCmp;

      // Tier 3: Remaining External Add-ons sorted dynamically by available stream count (descending).
      if (aTier == 4) {
        final aCount = providerCounts[a.providerName] ?? 0;
        final bCount = providerCounts[b.providerName] ?? 0;
        final cntCmp = bCount.compareTo(aCount);
        if (cntCmp != 0) return cntCmp;
      }

      // Intra-Tier Sort:
      // 1) Default "4K | EN Audio | EN Subtitles" preference score (inline subtitles only)
      final aPref = defaultPreferenceRank(aText, subtitles: a.inlineSubtitles);
      final bPref = defaultPreferenceRank(bText, subtitles: b.inlineSubtitles);
      final prefCmp = bPref.compareTo(aPref);
      if (prefCmp != 0) return prefCmp;

      // Explicit EN audio tie-breaker within same preference tier
      final aExpEn = hasExplicitEnglishAudio(aText) ? 1 : 0;
      final bExpEn = hasExplicitEnglishAudio(bText) ? 1 : 0;
      if (aExpEn != bExpEn) return bExpEn.compareTo(aExpEn);

      // 2) Cached / direct playable status
      final aCached = a.isCachedDebrid ? 1 : 0;
      final bCached = b.isCachedDebrid ? 1 : 0;
      if (aCached != bCached) return bCached.compareTo(aCached);

      final aDirect = a.url.startsWith('http') ? 1 : 0;
      final bDirect = b.url.startsWith('http') ? 1 : 0;
      if (aDirect != bDirect) return bDirect.compareTo(aDirect);

      // 3) Resolution (4K -> 1080p -> 720p -> SD)
      final resCmp = resolutionRankOf(bText).compareTo(resolutionRankOf(aText));
      if (resCmp != 0) return resCmp;

      // 4) Size / bitrate & seeders
      final sizeCmp = b.sizeBytes.compareTo(a.sizeBytes);
      if (sizeCmp != 0) return sizeCmp;

      final seedCmp = (b.seeders ?? -1).compareTo(a.seeders ?? -1);
      if (seedCmp != 0) return seedCmp;

      return b.score.compareTo(a.score);
    });
  }

  static int scoreStreamCandidate(
    String combinedText, {
    required bool isDirect,
    bool notWebReady = false,
  }) {
    final upper = combinedText.toUpperCase();
    int score = 0;
    if (upper.contains('2160P') || upper.contains('4K') || upper.contains('UHD')) {
      score += 4000;
    } else if (upper.contains('1080P') || upper.contains('FHD')) {
      score += 3000;
    } else if (upper.contains('720P') || upper.contains('HD')) {
      score += 2000;
    } else if (upper.contains('480P') || upper.contains('SD')) {
      score += 1000;
    }
    if (upper.contains('RD+') ||
        upper.contains('TB+') ||
        upper.contains('AD+') ||
        upper.contains('PM+') ||
        upper.contains('CACHED') ||
        upper.contains('INSTANT')) {
      score += 400;
    }
    if (isDirect) score += 250;
    if (upper.contains('DV') || upper.contains('DOLBY VISION')) score += 120;
    if (upper.contains('HDR')) score += 80;
    if (upper.contains('HEVC') || upper.contains('X265')) score += 40;
    if (kIsWeb && notWebReady) score -= 50;
    return score;
  }

  static String formatFileSizeBytes(dynamic bytesRaw) {
    final b = double.tryParse(bytesRaw?.toString() ?? '') ?? 0;
    if (b <= 0) return '';
    final tb = b / (1024 * 1024 * 1024 * 1024);
    if (tb >= 1.0) return '${tb.toStringAsFixed(2)} TB';
    final gb = b / (1024 * 1024 * 1024);
    if (gb >= 1.0) return '${gb.toStringAsFixed(2)} GB';
    final mb = b / (1024 * 1024);
    return '${mb.toStringAsFixed(0)} MB';
  }

  static double parseFileSizeBytes(String text) {
    final m = RegExp(
      r'(\d+(?:\.\d+)?)\s*(TB|TiB|GB|GiB|MB|MiB|KB|KiB)\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (m == null) return 0;
    final val = double.tryParse(m.group(1) ?? '') ?? 0;
    if (val <= 0) return 0;
    final unit = (m.group(2) ?? '').toUpperCase();
    if (unit == 'TB' || unit == 'TIB') return val * 1024 * 1024 * 1024 * 1024;
    if (unit == 'GB' || unit == 'GIB') return val * 1024 * 1024 * 1024;
    if (unit == 'MB' || unit == 'MIB') return val * 1024 * 1024;
    if (unit == 'KB' || unit == 'KIB') return val * 1024;
    return val;
  }

  static String extractFileSizeLabel(String text) {
    final m = RegExp(
      r'\b(\d+(?:\.\d+)?\s*(?:TB|TiB|GB|GiB|MB|MiB))\b',
      caseSensitive: false,
    ).firstMatch(text);
    return (m?.group(1) ?? '').replaceAll(RegExp(r'\s+'), ' ').toUpperCase();
  }

  static int? extractSeedersCount(String text) {
    final patterns = [
      RegExp(r'(?:👤|↑)\s*(\d+)'),
      RegExp(r'\bseeders?\s*[:=]?\s*(\d+)\b', caseSensitive: false),
      RegExp(r'\b(\d+)\s*seeders?\b', caseSensitive: false),
      RegExp(r'(?:^|\s|\|)S:\s*(\d+)\b', caseSensitive: false),
    ];
    for (final rx in patterns) {
      final m = rx.firstMatch(text);
      if (m != null) {
        return int.tryParse(m.group(1) ?? '');
      }
    }
    return null;
  }

  static int? extractLeechersCount(String text) {
    final patterns = [
      RegExp(r'↓\s*(\d+)'),
      RegExp(r'\bleechers?\s*[:=]?\s*(\d+)\b', caseSensitive: false),
      RegExp(r'\b(\d+)\s*leechers?\b', caseSensitive: false),
      RegExp(r'(?:^|\s|\|)L:\s*(\d+)\b', caseSensitive: false),
    ];
    for (final rx in patterns) {
      final m = rx.firstMatch(text);
      if (m != null) {
        return int.tryParse(m.group(1) ?? '');
      }
    }
    return null;
  }

  static String extractTrackerName(String text, {String fallback = ''}) {
    final emojiMatch =
        RegExp(r'(?:⚙️|🌐|🔎|🔍|📡)\s*([^\n·•|]{2,28})').firstMatch(text);
    if (emojiMatch != null) {
      final cand = (emojiMatch.group(1) ?? '').trim();
      if (cand.isNotEmpty) return cand;
    }
    const knownTrackers = [
      'Torrentio',
      'Comet',
      'MediaFusion',
      'Sootio',
      'AIOStreams',
      'Flix-Streams',
      'YTS',
      'RARBG',
      'TheRARBG',
      '1337x',
      'TorrentGalaxy',
      'TGx',
      'EZTV',
      'Nyaa',
      'Rutracker',
      'Knaben',
      'SolidTorrents',
      'ThePirateBay',
      'Zilean',
      'BitSearch',
      'Kickass',
      'LimeTorrents',
    ];
    final lower = text.toLowerCase();
    for (final t in knownTrackers) {
      if (lower.contains(t.toLowerCase())) return t;
    }
    return fallback.trim();
  }

  static String extractAgeLabel(String text) {
    final m = RegExp(
      r'(?:^|[\s·•|])(\d+\s*(?:y|yr|yrs|mo|mos|w|wk|wks|d|h))\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (m == null) return '';
    return (m.group(1) ?? '').replaceAll(RegExp(r'\s+'), '').toLowerCase();
  }

  static bool isCachedDebridText(String text, {bool hasDirectHttp = false}) {
    final upper = text.toUpperCase();
    if (upper.contains('[RD+]') ||
        upper.contains('[TB+]') ||
        upper.contains('[AD+]') ||
        upper.contains('[PM+]') ||
        upper.contains('RD+') ||
        upper.contains('TB+') ||
        upper.contains('AD+') ||
        upper.contains('PM+') ||
        upper.contains('CACHED') ||
        upper.contains('INSTANT') ||
        text.contains('⚡')) {
      return true;
    }
    return hasDirectHttp &&
        (upper.contains('DEBRID') ||
            upper.contains('TORBOX') ||
            upper.contains('REAL-DEBRID') ||
            upper.contains('ALLDEBRID') ||
            upper.contains('PREMIUMIZE'));
  }

  static List<String> extractQualityBadges(
    String combinedText, {
    String? extraBadge,
  }) {
    final badges = <String>[];
    final upper = combinedText.toUpperCase();
    if (extraBadge != null && extraBadge.isNotEmpty) badges.add(extraBadge);
    if (upper.contains('RD+') || upper.contains('REALDEBRID')) {
      badges.add('[RD+]');
    }
    if (upper.contains('TB+') || upper.contains('TORBOX')) {
      badges.add('[TB+]');
    }
    if (upper.contains('AD+') || upper.contains('ALLDEBRID')) {
      badges.add('[AD+]');
    }
    if (upper.contains('PM+') || upper.contains('PREMIUMIZE')) {
      badges.add('[PM+]');
    }
    if (upper.contains('2160P') || upper.contains('4K') || upper.contains('UHD')) {
      badges.add('4K');
    } else if (upper.contains('1080P') || upper.contains('FHD')) {
      badges.add('1080p');
    } else if (upper.contains('720P')) {
      badges.add('720p');
    } else if (upper.contains('480P')) {
      badges.add('480p');
    }
    if (upper.contains('REMUX')) badges.add('REMUX');
    if (upper.contains('WEB-DL') || upper.contains('WEBDL')) {
      badges.add('WEB-DL');
    } else if (upper.contains('WEBRIP')) {
      badges.add('WEBRip');
    }
    if (upper.contains('BLURAY') ||
        upper.contains('BLU-RAY') ||
        upper.contains('BDRIP')) {
      badges.add('BluRay');
    }
    if (upper.contains('DV') ||
        upper.contains('DOVI') ||
        upper.contains('DOLBY VISION') ||
        upper.contains('DOLBY.VISION')) {
      badges.add('Dolby Vision');
    }
    if (upper.contains('HDR10+') || upper.contains('HDR10PLUS')) {
      badges.add('HDR10+');
    } else if (upper.contains('HDR')) {
      badges.add('HDR');
    }
    if (upper.contains('IMAX')) badges.add('IMAX');
    if (upper.contains('HEVC') ||
        upper.contains('X265') ||
        upper.contains('H265') ||
        upper.contains('H.265')) {
      badges.add('HEVC');
    }
    if (upper.contains('AV1')) badges.add('AV1');
    if (upper.contains('ATMOS')) badges.add('Atmos');
    if (upper.contains('DTS-HD') ||
        upper.contains('DTSHD') ||
        upper.contains('DTS:X')) {
      badges.add('DTS-HD');
    }
    if (upper.contains('DD+') ||
        upper.contains('DDP') ||
        upper.contains('EAC3') ||
        upper.contains('E-AC3')) {
      badges.add('DD+');
    }
    return badges.isEmpty ? ['DIRECT'] : badges.toSet().toList();
  }

  static bool _matchesMediaNameAndEpisode(
    String candidateName, {
    required String title,
    required String mediaType,
    int? season,
    int? episode,
  }) {
    final normTitle = title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (normTitle.length < 3) return false;
    final normCand =
        candidateName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (!normCand.contains(normTitle)) return false;
    if (mediaType == 'series' && season != null && episode != null) {
      final s2 = season.toString().padLeft(2, '0');
      final e2 = episode.toString().padLeft(2, '0');
      final hasAnyEpTag =
          RegExp(r's\d{1,2}e\d{1,2}|\d{1,2}x\d{1,2}', caseSensitive: false)
              .hasMatch(candidateName);
      if (hasAnyEpTag) {
        final matchesExact = RegExp(
          '(s0*$season\\s*e0*$episode|s${s2}e$e2|\\b${season}x$e2\\b|\\b${season}x$episode\\b)',
          caseSensitive: false,
        ).hasMatch(candidateName);
        if (!matchesExact) return false;
      }
    }
    return true;
  }

  /// Queries configured Real-Debrid [RD], TorBox [TB], AllDebrid [AD], and
  /// Premiumize [PM] cloud accounts in parallel (8s timeout per provider).
  static Future<List<FloxUnifiedStreamCandidate>> resolveDebridCloudStreams({
    required String title,
    required String mediaType,
    int? season,
    int? episode,
    void Function(String providerName, int count, String? error)?
        onProviderResult,
  }) async {
    final normType = normalizeMediaType(mediaType);
    final rdKey = FloxIptvIngestionService.stripBearerPrefix(
      FloxSettingsStore.connectionById('real_debrid').apiKey,
    );
    final tbKey = FloxIptvIngestionService.stripBearerPrefix(
      FloxSettingsStore.connectionById('torbox').apiKey,
    );
    final adKey = FloxIptvIngestionService.stripBearerPrefix(
      FloxSettingsStore.connectionById('alldebrid').apiKey,
    );
    final pmKey = FloxIptvIngestionService.stripBearerPrefix(
      FloxSettingsStore.connectionById('premiumize').apiKey,
    );

    final out = <FloxUnifiedStreamCandidate>[];
    final tasks = <Future<void>>[];

    if (rdKey.isNotEmpty) {
      tasks.add(() async {
        final batch = <FloxUnifiedStreamCandidate>[];
        final headers = {
          'Authorization': 'Bearer $rdKey',
          'User-Agent': FloxIptvIngestionService.defaultBrowserUserAgent,
        };
        try {
          final responses = await Future.wait([
            FloxIptvIngestionService.resilientGet(
              'https://api.real-debrid.com/rest/1.0/downloads?limit=50',
              extraHeaders: headers,
              retryOnAuthFailure: false,
              timeout: const Duration(seconds: 8),
            ),
            FloxIptvIngestionService.resilientGet(
              'https://api.real-debrid.com/rest/1.0/torrents?limit=50',
              extraHeaders: headers,
              retryOnAuthFailure: false,
              timeout: const Duration(seconds: 8),
            ),
          ]).timeout(const Duration(seconds: 8));
          final dlRes = responses[0];
          final tRes = responses[1];

          if (dlRes.statusCode == 200) {
            final dec = jsonDecode(
              utf8.decode(dlRes.bodyBytes, allowMalformed: true),
            );
            if (dec is List) {
              for (final d in dec) {
                if (d is! Map) continue;
                final fn = (d['filename'] ?? '').toString().trim();
                final dl = (d['download'] ?? '').toString().trim();
                if (fn.isEmpty || !dl.startsWith('http')) continue;
                if (!_matchesMediaNameAndEpisode(
                  fn,
                  title: title,
                  mediaType: normType,
                  season: season,
                  episode: episode,
                )) {
                  continue;
                }
                final rawBytes = double.tryParse(d['filesize']?.toString() ?? '') ?? 0;
                final sizeStr = formatFileSizeBytes(d['filesize']);
                batch.add(
                  FloxUnifiedStreamCandidate(
                    providerName: 'RD Cloud',
                    addonName: 'Real-Debrid Cloud',
                    title: fn,
                    description:
                        'Real-Debrid Cloud Download${sizeStr.isNotEmpty ? ' • $sizeStr' : ''}',
                    url: dl,
                    qualityBadges: extractQualityBadges(
                      fn,
                      extraBadge: '[RD+]',
                    ),
                    fileSizeLabel: sizeStr,
                    sizeBytes: rawBytes > 0 ? rawBytes : parseFileSizeBytes(fn),
                    isCachedDebrid: true,
                    sourceCategory: 'RD',
                    httpHeaders: {
                      'User-Agent':
                          FloxIptvIngestionService.defaultStreamUserAgent,
                    },
                    score: scoreStreamCandidate('RD+ $fn', isDirect: true),
                  ),
                );
              }
            }
          }
          if (tRes.statusCode == 200) {
            final dec = jsonDecode(
              utf8.decode(tRes.bodyBytes, allowMalformed: true),
            );
            if (dec is List) {
              for (final t in dec) {
                if (t is! Map) continue;
                final status = (t['status'] ?? '').toString().toLowerCase();
                if (status != 'downloaded') continue;
                final fn = (t['filename'] ?? '').toString().trim();
                final ih = (t['hash'] ?? '').toString().trim();
                if (fn.isEmpty || ih.isEmpty) continue;
                if (!_matchesMediaNameAndEpisode(
                  fn,
                  title: title,
                  mediaType: normType,
                  season: season,
                  episode: episode,
                )) {
                  continue;
                }
                final rawBytes = double.tryParse(t['bytes']?.toString() ?? '') ?? 0;
                final sizeStr = formatFileSizeBytes(t['bytes']);
                batch.add(
                  FloxUnifiedStreamCandidate(
                    providerName: 'RD Cloud',
                    addonName: 'Real-Debrid Torrent',
                    title: fn,
                    description:
                        'Real-Debrid Cached Cloud${sizeStr.isNotEmpty ? ' • $sizeStr' : ''}',
                    url: 'magnet:?xt=urn:btih:$ih',
                    infoHash: ih,
                    qualityBadges: extractQualityBadges(
                      fn,
                      extraBadge: '[RD+]',
                    ),
                    fileSizeLabel: sizeStr,
                    sizeBytes: rawBytes > 0 ? rawBytes : parseFileSizeBytes(fn),
                    isCachedDebrid: true,
                    sourceCategory: 'RD',
                    score: scoreStreamCandidate('RD+ $fn', isDirect: true),
                  ),
                );
              }
            }
          }
          out.addAll(batch);
          final errCode = (dlRes.statusCode != 200 && tRes.statusCode != 200)
              ? 'HTTP ${dlRes.statusCode}/${tRes.statusCode}'
              : null;
          debugPrint(
            '[StreamAggregator] Real-Debrid Cloud: ${batch.length} streams${errCode != null ? ' / $errCode' : ''}',
          );
          onProviderResult?.call('Real-Debrid Cloud', batch.length, errCode);
        } catch (e) {
          debugPrint('[StreamAggregator] Real-Debrid Cloud: 0 streams / $e');
          onProviderResult?.call('Real-Debrid Cloud', 0, '$e');
        }
      }());
    }

    if (tbKey.isNotEmpty) {
      tasks.add(() async {
        final batch = <FloxUnifiedStreamCandidate>[];
        final headers = {
          'Authorization': 'Bearer $tbKey',
          'User-Agent': FloxIptvIngestionService.defaultBrowserUserAgent,
        };
        try {
          final res = await FloxIptvIngestionService.resilientGet(
            'https://api.torbox.app/v1/api/torrents/mylist',
            extraHeaders: headers,
            retryOnAuthFailure: false,
            timeout: const Duration(seconds: 8),
          );
          if (res.statusCode == 200) {
            final dec = jsonDecode(
              utf8.decode(res.bodyBytes, allowMalformed: true),
            );
            final list =
                (dec is Map ? dec['data'] as List? : null) ?? const [];
            for (final t in list) {
              if (t is! Map) continue;
              final name = (t['name'] ?? '').toString().trim();
              final ih = (t['hash'] ?? '').toString().trim();
              final torrentId = (t['id'] ?? '').toString().trim();
              final files = (t['files'] as List?) ?? const [];
              final firstMatchName = files
                      .whereType<Map>()
                      .map((f) => (f['short_name'] ?? f['name'] ?? '').toString())
                      .firstWhere(
                        (f) => _matchesMediaNameAndEpisode(
                          '$name $f',
                          title: title,
                          mediaType: normType,
                          season: season,
                          episode: episode,
                        ),
                        orElse: () => '',
                      );
              final matchedName = firstMatchName.isNotEmpty
                  ? firstMatchName
                  : (_matchesMediaNameAndEpisode(
                        name,
                        title: title,
                        mediaType: normType,
                        season: season,
                        episode: episode,
                      )
                      ? name
                      : '');
              if (matchedName.isEmpty) continue;
              String directUrl = '';
              String fileId = '';
              for (final f in files.whereType<Map>()) {
                final fn = (f['short_name'] ?? f['name'] ?? '').toString();
                if (fn == firstMatchName ||
                    fn.toLowerCase().endsWith('.mkv') ||
                    fn.toLowerCase().endsWith('.mp4')) {
                  fileId = (f['id'] ?? '').toString();
                  if (fn == firstMatchName) break;
                }
              }
              if (torrentId.isNotEmpty && fileId.isNotEmpty) {
                try {
                  final dlRes = await FloxIptvIngestionService.resilientGet(
                    'https://api.torbox.app/v1/api/torrents/requestdl?token=${Uri.encodeQueryComponent(tbKey)}&torrent_id=$torrentId&file_id=$fileId&zip_link=false',
                    extraHeaders: headers,
                    retryOnAuthFailure: false,
                    timeout: const Duration(seconds: 5),
                  );
                  if (dlRes.statusCode == 200) {
                    final dlJson = jsonDecode(dlRes.body);
                    final link =
                        (dlJson is Map ? dlJson['data'] : '').toString().trim();
                    if (link.startsWith('http')) directUrl = link;
                  }
                } catch (_) {}
              }
              if (directUrl.isEmpty && ih.isEmpty) continue;
              final rawBytes = double.tryParse(t['size']?.toString() ?? '') ?? 0;
              final sizeStr = formatFileSizeBytes(t['size']);
              batch.add(
                FloxUnifiedStreamCandidate(
                  providerName: 'TB Cloud',
                  addonName: 'TorBox Cloud',
                  title: matchedName,
                  description:
                      'TorBox Cloud${sizeStr.isNotEmpty ? ' • $sizeStr' : ''}',
                  url: directUrl.isNotEmpty
                      ? directUrl
                      : 'magnet:?xt=urn:btih:$ih',
                  infoHash: ih,
                  qualityBadges: extractQualityBadges(
                    matchedName,
                    extraBadge: '[TB+]',
                  ),
                  fileSizeLabel: sizeStr,
                  sizeBytes:
                      rawBytes > 0 ? rawBytes : parseFileSizeBytes(matchedName),
                  isCachedDebrid: true,
                  sourceCategory: 'TB',
                  score: scoreStreamCandidate(
                    'TB+ $matchedName',
                    isDirect: directUrl.isNotEmpty,
                  ),
                ),
              );
            }
          }
          out.addAll(batch);
          final errCode = res.statusCode != 200 ? 'HTTP ${res.statusCode}' : null;
          debugPrint(
            '[StreamAggregator] TorBox Cloud: ${batch.length} streams${errCode != null ? ' / $errCode' : ''}',
          );
          onProviderResult?.call('TorBox Cloud', batch.length, errCode);
        } catch (e) {
          debugPrint('[StreamAggregator] TorBox Cloud: 0 streams / $e');
          onProviderResult?.call('TorBox Cloud', 0, '$e');
        }
      }());
    }

    if (adKey.isNotEmpty) {
      tasks.add(() async {
        final batch = <FloxUnifiedStreamCandidate>[];
        try {
          final magRes = await FloxIptvIngestionService.resilientGet(
            'https://api.alldebrid.com/v4/magnet/status?agent=FLOX&apikey=${Uri.encodeQueryComponent(adKey)}',
            retryOnAuthFailure: false,
            timeout: const Duration(seconds: 8),
          );
          if (magRes.statusCode == 200) {
            final dec = jsonDecode(
              utf8.decode(magRes.bodyBytes, allowMalformed: true),
            );
            final magnets = (dec is Map && dec['data'] is Map)
                ? (dec['data']['magnets'] as List? ?? const [])
                : const [];
            for (final m in magnets) {
              if (m is! Map) continue;
              final statusCode = m['statusCode'];
              if (statusCode != null && statusCode != 4) continue;
              final fn = (m['filename'] ?? '').toString().trim();
              final ih = (m['hash'] ?? '').toString().trim();
              if (fn.isEmpty) continue;
              if (!_matchesMediaNameAndEpisode(
                fn,
                title: title,
                mediaType: normType,
                season: season,
                episode: episode,
              )) {
                continue;
              }
              String unlockedUrl = '';
              final links = (m['links'] as List?) ?? const [];
              if (links.isNotEmpty && links.first is Map) {
                final rawLink =
                    (links.first['link'] ?? '').toString().trim();
                if (rawLink.isNotEmpty) {
                  try {
                    final ulRes = await FloxIptvIngestionService.resilientGet(
                      'https://api.alldebrid.com/v4/link/unlock?agent=FLOX&apikey=${Uri.encodeQueryComponent(adKey)}&link=${Uri.encodeQueryComponent(rawLink)}',
                      retryOnAuthFailure: false,
                      timeout: const Duration(seconds: 5),
                    );
                    if (ulRes.statusCode == 200) {
                      final ulJson = jsonDecode(ulRes.body);
                      final dl = (ulJson is Map && ulJson['data'] is Map
                              ? ulJson['data']['link']
                              : '')
                          .toString()
                          .trim();
                      if (dl.startsWith('http')) unlockedUrl = dl;
                    }
                  } catch (_) {}
                }
              }
              if (unlockedUrl.isEmpty && ih.isEmpty) continue;
              final rawBytes = double.tryParse(m['size']?.toString() ?? '') ?? 0;
              final sizeStr = formatFileSizeBytes(m['size']);
              batch.add(
                FloxUnifiedStreamCandidate(
                  providerName: 'AD Cloud',
                  addonName: 'AllDebrid Cloud',
                  title: fn,
                  description:
                      'AllDebrid Cloud${sizeStr.isNotEmpty ? ' • $sizeStr' : ''}',
                  url: unlockedUrl.isNotEmpty
                      ? unlockedUrl
                      : 'magnet:?xt=urn:btih:$ih',
                  infoHash: ih,
                  qualityBadges: extractQualityBadges(
                    fn,
                    extraBadge: '[AD+]',
                  ),
                  fileSizeLabel: sizeStr,
                  sizeBytes: rawBytes > 0 ? rawBytes : parseFileSizeBytes(fn),
                  isCachedDebrid: true,
                  sourceCategory: 'AD',
                  score: scoreStreamCandidate(
                    'AD+ $fn',
                    isDirect: unlockedUrl.isNotEmpty,
                  ),
                ),
              );
            }
          }
          out.addAll(batch);
          final errCode =
              magRes.statusCode != 200 ? 'HTTP ${magRes.statusCode}' : null;
          debugPrint(
            '[StreamAggregator] AllDebrid Cloud: ${batch.length} streams${errCode != null ? ' / $errCode' : ''}',
          );
          onProviderResult?.call('AllDebrid Cloud', batch.length, errCode);
        } catch (e) {
          debugPrint('[StreamAggregator] AllDebrid Cloud: 0 streams / $e');
          onProviderResult?.call('AllDebrid Cloud', 0, '$e');
        }
      }());
    }

    if (pmKey.isNotEmpty) {
      tasks.add(() async {
        final batch = <FloxUnifiedStreamCandidate>[];
        try {
          final res = await FloxIptvIngestionService.resilientGet(
            'https://www.premiumize.me/api/item/listall?apikey=${Uri.encodeQueryComponent(pmKey)}',
            retryOnAuthFailure: false,
            timeout: const Duration(seconds: 8),
          );
          if (res.statusCode == 200) {
            final dec = jsonDecode(
              utf8.decode(res.bodyBytes, allowMalformed: true),
            );
            final files =
                (dec is Map ? dec['files'] as List? : null) ?? const [];
            for (final f in files) {
              if (f is! Map) continue;
              final name = (f['name'] ?? '').toString().trim();
              final lower = name.toLowerCase();
              if (!(lower.endsWith('.mkv') ||
                  lower.endsWith('.mp4') ||
                  lower.endsWith('.avi') ||
                  lower.endsWith('.mov'))) {
                continue;
              }
              if (!_matchesMediaNameAndEpisode(
                name,
                title: title,
                mediaType: normType,
                season: season,
                episode: episode,
              )) {
                continue;
              }
              final itemId = (f['id'] ?? '').toString().trim();
              String directUrl =
                  (f['link'] ?? f['stream_link'] ?? '').toString().trim();
              if (!directUrl.startsWith('http') && itemId.isNotEmpty) {
                try {
                  final detRes = await FloxIptvIngestionService.resilientGet(
                    'https://www.premiumize.me/api/item/details?apikey=${Uri.encodeQueryComponent(pmKey)}&id=${Uri.encodeQueryComponent(itemId)}',
                    retryOnAuthFailure: false,
                    timeout: const Duration(seconds: 5),
                  );
                  if (detRes.statusCode == 200) {
                    final det = jsonDecode(detRes.body);
                    if (det is Map) {
                      directUrl = (det['link'] ?? det['stream_link'] ?? '')
                          .toString()
                          .trim();
                    }
                  }
                } catch (_) {}
              }
              if (!directUrl.startsWith('http')) continue;
              final rawBytes = double.tryParse(f['size']?.toString() ?? '') ?? 0;
              final sizeStr = formatFileSizeBytes(f['size']);
              batch.add(
                FloxUnifiedStreamCandidate(
                  providerName: 'PM Cloud',
                  addonName: 'Premiumize Cloud',
                  title: name,
                  description:
                      'Premiumize Cloud${sizeStr.isNotEmpty ? ' • $sizeStr' : ''}',
                  url: directUrl,
                  qualityBadges: extractQualityBadges(
                    name,
                    extraBadge: '[PM+]',
                  ),
                  fileSizeLabel: sizeStr,
                  sizeBytes: rawBytes > 0 ? rawBytes : parseFileSizeBytes(name),
                  isCachedDebrid: true,
                  sourceCategory: 'PM',
                  score: scoreStreamCandidate('PM+ $name', isDirect: true),
                ),
              );
            }
          }
          out.addAll(batch);
          final errCode = res.statusCode != 200 ? 'HTTP ${res.statusCode}' : null;
          debugPrint(
            '[StreamAggregator] Premiumize Cloud: ${batch.length} streams${errCode != null ? ' / $errCode' : ''}',
          );
          onProviderResult?.call('Premiumize Cloud', batch.length, errCode);
        } catch (e) {
          debugPrint('[StreamAggregator] Premiumize Cloud: 0 streams / $e');
          onProviderResult?.call('Premiumize Cloud', 0, '$e');
        }
      }());
    }

    try {
      await Future.wait(tasks).timeout(const Duration(seconds: 15));
    } catch (_) {}
    return out;
  }

  /// Queries all configured Emby, Jellyfin, Silo/Sillo, and WebDAV connections
  /// in parallel (15s timeout per server) for matching direct-play streams.
  static Future<List<FloxUnifiedStreamCandidate>>
      resolvePersonalMediaServerStreams({
    required String title,
    required String mediaType,
    String? imdbId,
    String? tmdbId,
    int? season,
    int? episode,
    void Function(String providerName, int count, String? error)?
        onProviderResult,
  }) async {
    final normType = mediaType.toLowerCase().contains('series') ||
            mediaType.toLowerCase() == 'tv'
        ? 'series'
        : 'movie';
    final out = <FloxUnifiedStreamCandidate>[];
    final tasks = <Future<void>>[];

    for (final serverId in const ['emby', 'jellyfin', 'jellyfin_emby_plex']) {
      final srv = FloxSettingsStore.connectionById(serverId);
      if (srv.serverUrl.trim().isEmpty ||
          (!srv.isConnected &&
              srv.apiKey.trim().isEmpty &&
              srv.username.trim().isEmpty)) {
        continue;
      }
      final label = serverId == 'emby'
          ? 'Emby'
          : (serverId == 'jellyfin' ? 'Jellyfin' : srv.name);
      tasks.add(() async {
        int foundCount = 0;
        final client = FloxIptvIngestionService.createClient(
          connectionTimeout: const Duration(seconds: 15),
        );
        try {
          final base =
              FloxIptvIngestionService.normalizeServerBase(srv.serverUrl);
          var token = srv.apiKey.trim();
          String userId = '';
          final streamUa =
              FloxIptvIngestionService.buildRequestHeaders()['User-Agent'] ??
                  FloxIptvIngestionService.defaultStreamUserAgent;
          final headers = <String, String>{
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'User-Agent': streamUa,
            'X-Emby-Authorization':
                'MediaBrowser Client="FLOX", Device="FireTV", DeviceId="flox-tv", Version="1.0.3"${token.isNotEmpty ? ', Token="$token"' : ''}',
            if (token.isNotEmpty) 'X-Emby-Token': token,
            if (token.isNotEmpty) 'X-MediaBrowser-Token': token,
          };

          if (token.isEmpty && srv.username.trim().isNotEmpty) {
            final authRes = await client
                .post(
                  Uri.parse('$base/Users/AuthenticateByName'),
                  headers: headers,
                  body: jsonEncode({
                    'Username': srv.username.trim(),
                    'Pw': srv.password.trim(),
                  }),
                )
                .timeout(const Duration(seconds: 6));
            if (authRes.statusCode == 200) {
              final ad = jsonDecode(authRes.body);
              if (ad is Map) {
                token = (ad['AccessToken'] ?? '').toString();
                userId = (ad['User']?['Id'] ?? '').toString();
                if (token.isNotEmpty) {
                  headers['X-Emby-Token'] = token;
                  headers['X-MediaBrowser-Token'] = token;
                  headers['X-Emby-Authorization'] =
                      'MediaBrowser Client="FLOX", Device="FireTV", DeviceId="flox-tv", Version="1.0.3", Token="$token"';
                }
              }
            }
          }
          if (userId.isEmpty && token.isNotEmpty) {
            final uRes = await client
                .get(
                  Uri.parse(
                    '$base/Users?api_key=${Uri.encodeQueryComponent(token)}',
                  ),
                  headers: headers,
                )
                .timeout(const Duration(seconds: 5));
            if (uRes.statusCode == 200) {
              final users = jsonDecode(uRes.body);
              if (users is List && users.isNotEmpty && users.first is Map) {
                userId = (users.first['Id'] ?? '').toString();
              }
            }
          }

          final endpoint =
              userId.isNotEmpty ? '$base/Users/$userId/Items' : '$base/Items';
          final uri = Uri.parse(endpoint).replace(
            queryParameters: {
              if (token.isNotEmpty) 'api_key': token,
              'SearchTerm': title,
              'Recursive': 'true',
              'IncludeItemTypes': 'Movie,Episode',
              'Fields': 'MediaSources,ProviderIds,SeriesName',
              'Limit': '15',
            },
          );
          final res = await client
              .get(uri, headers: headers)
              .timeout(const Duration(seconds: 15));
          if (res.statusCode == 200) {
            final dec = jsonDecode(
              utf8.decode(res.bodyBytes, allowMalformed: true),
            );
            final items = (dec is Map ? dec['Items'] as List? : null) ?? const [];
            final normTargetTitle =
                title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
            final cleanTmdb = (tmdbId ?? '')
                .replaceFirst(RegExp(r'^tmdb:?', caseSensitive: false), '')
                .trim();

            for (final raw in items) {
              if (raw is! Map) continue;
              final itemType = (raw['Type'] ?? '').toString().toLowerCase();
              if (itemType == 'tvchannel' || itemType.contains('livetv')) {
                continue;
              }
              final itemImdb = (raw['ProviderIds']?['Imdb'] ?? '').toString();
              final itemTmdb = (raw['ProviderIds']?['Tmdb'] ?? '').toString();
              final itemName = (raw['Name'] ?? '').toString();
              final seriesName = (raw['SeriesName'] ?? '').toString();
              final normItem = (normType == 'series' && seriesName.isNotEmpty
                      ? seriesName
                      : itemName)
                  .toLowerCase()
                  .replaceAll(RegExp(r'[^a-z0-9]'), '');
              final matchesImdb = imdbId != null &&
                  imdbId.isNotEmpty &&
                  itemImdb.toLowerCase() == imdbId.toLowerCase();
              final matchesTmdb = cleanTmdb.isNotEmpty &&
                  RegExp(r'^\d+$').hasMatch(cleanTmdb) &&
                  itemTmdb == cleanTmdb;
              final matchesTitle = normItem == normTargetTitle ||
                  (normTargetTitle.length >= 4 &&
                      normItem.contains(normTargetTitle));
              if (!matchesImdb && !matchesTmdb && !matchesTitle) continue;
              if (normType == 'series' &&
                  season != null &&
                  episode != null) {
                final sIdx = raw['ParentIndexNumber'];
                final eIdx = raw['IndexNumber'];
                if (sIdx != null &&
                    eIdx != null &&
                    (sIdx != season || eIdx != episode)) {
                  continue;
                }
              }
              final id = (raw['Id'] ?? '').toString();
              if (id.isEmpty) continue;
              final msList = raw['MediaSources'] as List?;
              final msMap = (msList != null &&
                      msList.isNotEmpty &&
                      msList.first is Map)
                  ? (msList.first as Map)
                  : const <String, dynamic>{};
              final msId = (msMap['Id'] ?? '').toString();
              final containerHint = (msMap['Container'] ?? '').toString();
              final rawBytes = double.tryParse(msMap['Size']?.toString() ?? '') ?? 0;
              final sizeStr = formatFileSizeBytes(msMap['Size']);
              final pb = await resolveEmbyJellyfinPlayback(
                serverUrl: base,
                accessToken: token,
                itemId: id,
                userId: userId,
                initialMediaSourceId: msId,
                initialContainer: containerHint,
              );
              final badge = serverId == 'emby' ? '[EMBY]' : '[JELLYFIN]';
              foundCount++;
              out.add(
                FloxUnifiedStreamCandidate(
                  providerName: label,
                  addonName: label,
                  title: seriesName.isNotEmpty
                      ? '$seriesName • $itemName'
                      : itemName,
                  description:
                      '$label Direct Play (${pb.container.toUpperCase()})${sizeStr.isNotEmpty ? ' • $sizeStr' : ''}',
                  url: pb.directUrl,
                  qualityBadges: [
                    badge,
                    ...extractQualityBadges('$itemName ${pb.container}'),
                  ],
                  fileSizeLabel: sizeStr,
                  sizeBytes: rawBytes > 0 ? rawBytes : parseFileSizeBytes(itemName),
                  sourceCategory: 'Emby / Media',
                  httpHeaders: pb.headers,
                  score: scoreStreamCandidate('$badge $itemName 1080p', isDirect: true),
                ),
              );
            }
          }
          onProviderResult?.call(
            label,
            foundCount,
            res.statusCode == 200 ? null : 'HTTP ${res.statusCode}',
          );
        } catch (e) {
          onProviderResult?.call(label, foundCount, '$e');
        } finally {
          client.close();
        }
      }());
    }

    for (final davId in const ['sillo', 'silo', 'webdav']) {
      final srv = FloxSettingsStore.connectionById(davId);
      if (srv.serverUrl.trim().isEmpty ||
          (!srv.isConnected &&
              srv.apiKey.trim().isEmpty &&
              srv.username.trim().isEmpty)) {
        continue;
      }
      final label = davId == 'webdav' ? 'WebDAV' : 'Silo';
      tasks.add(() async {
        int foundCount = 0;
        final client = FloxIptvIngestionService.createClient(
          connectionTimeout: const Duration(seconds: 15),
        );
        try {
          final base =
              FloxIptvIngestionService.normalizeServerBase(srv.serverUrl);
          final streamUa =
              FloxIptvIngestionService.buildRequestHeaders()['User-Agent'] ??
                  FloxIptvIngestionService.defaultStreamUserAgent;
          final davHeaders = <String, String>{'User-Agent': streamUa};
          if (srv.username.trim().isNotEmpty) {
            davHeaders['Authorization'] =
                'Basic ${base64Encode(utf8.encode('${srv.username.trim()}:${srv.password.trim()}'))}';
          } else if (srv.apiKey.trim().isNotEmpty) {
            davHeaders['Authorization'] =
                'Bearer ${FloxIptvIngestionService.stripBearerPrefix(srv.apiKey)}';
          }
          final req = http.Request('PROPFIND', Uri.parse('$base/'));
          req.headers['Depth'] = '2';
          req.headers.addAll(davHeaders);
          final streamed =
              await client.send(req).timeout(const Duration(seconds: 15));
          final body = await streamed.stream.bytesToString();
          if (streamed.statusCode == 207 || streamed.statusCode == 200) {
            final hrefs = RegExp(
              r'<[^:>]*:?href[^>]*>([^<]+)</[^:>]*:?href>',
              caseSensitive: false,
            ).allMatches(body);
            for (final m in hrefs) {
              final rawHref = Uri.decodeFull((m.group(1) ?? '').trim());
              final lower = rawHref.toLowerCase();
              if (!(lower.endsWith('.mp4') ||
                  lower.endsWith('.mkv') ||
                  lower.endsWith('.avi') ||
                  lower.endsWith('.mov'))) {
                continue;
              }
              if (!_matchesMediaNameAndEpisode(
                rawHref,
                title: title,
                mediaType: normType,
                season: season,
                episode: episode,
              )) {
                continue;
              }
              final resolved = Uri.parse('$base/').resolve(rawHref).toString();
              final badge = davId == 'webdav' ? '[WEBDAV]' : '[SILO]';
              final fileName =
                  rawHref.split('/').where((s) => s.isNotEmpty).last;
              foundCount++;
              out.add(
                FloxUnifiedStreamCandidate(
                  providerName: label,
                  addonName: label,
                  title: fileName,
                  description: '$label Storage ($base)',
                  url: resolved,
                  qualityBadges: [badge, ...extractQualityBadges(fileName)],
                  fileSizeLabel: extractFileSizeLabel(fileName),
                  sizeBytes: parseFileSizeBytes(fileName),
                  sourceCategory: 'Emby / Media',
                  httpHeaders: davHeaders,
                  score: scoreStreamCandidate('$badge $fileName', isDirect: true),
                ),
              );
            }
          }
          onProviderResult?.call(label, foundCount, null);
        } catch (e) {
          onProviderResult?.call(label, foundCount, '$e');
        } finally {
          client.close();
        }
      }());
    }

    if (FloxIptvIngestionStore.entries.isNotEmpty) {
      final normTarget =
          title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (normTarget.length >= 3) {
        int vodCount = 0;
        for (final entry in FloxIptvIngestionStore.entries) {
          // Completely exclude Live IPTV channels from Movie/TV stream results.
          if (entry.isLive || entry.currentlyOnLive) continue;
          final mk = entry.mediaKind.toLowerCase();
          if (mk == 'live' || mk == 'tv' || mk == 'channel') continue;
          if (mk != 'movie' && mk != 'vod' && mk != 'series') continue;
          if (normType == 'movie' && mk == 'series') continue;
          final rawUrl = entry.streamUrl.trim();
          if (rawUrl.isEmpty) continue;
          final lowerUrl = rawUrl.toLowerCase();
          final lowerGroup = entry.group.toLowerCase();
          if (lowerUrl.contains('/live/') ||
              lowerUrl.contains('type=live') ||
              lowerGroup.contains('live tv') ||
              lowerGroup.startsWith('live ')) {
            continue;
          }
          final normName =
              entry.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
          final isMatch = normName == normTarget ||
              normName.contains(normTarget) ||
              (normName.length >= 4 && normTarget.contains(normName));
          if (!isMatch) continue;
          if (normType == 'series' &&
              season != null &&
              episode != null &&
              !_matchesMediaNameAndEpisode(
                entry.name,
                title: title,
                mediaType: normType,
                season: season,
                episode: episode,
              )) {
            continue;
          }
          final iptvHeaders = FloxIptvIngestionService.buildRequestHeaders(
            customHeader: entry.customHeader,
          );
          final label = entry.sourceName.isNotEmpty
              ? entry.sourceName
              : 'VOD Library';
          vodCount++;
          out.add(
            FloxUnifiedStreamCandidate(
              providerName: label,
              addonName: label,
              title: entry.name,
              description:
                  '$label • ${entry.group.isNotEmpty ? entry.group : 'VOD Library'}',
              url: rawUrl,
              qualityBadges: [
                '[VOD]',
                ...extractQualityBadges(entry.name),
              ],
              sourceCategory: 'Emby / Media',
              httpHeaders: iptvHeaders,
              score: scoreStreamCandidate(
                'VOD ${entry.name} 1080p',
                isDirect: true,
              ),
            ),
          );
        }
        if (vodCount > 0) {
          onProviderResult?.call('VOD Library', vodCount, null);
        }
      }
    }

    try {
      await Future.wait(tasks).timeout(const Duration(seconds: 15));
    } catch (_) {}
    return out;
  }

  static String _substituteTemplate(
    String template, {
    required String query,
    required String mediaType,
    String? imdbId,
    int? season,
    int? episode,
  }) {
    final encodedQ = Uri.encodeQueryComponent(query);
    return template
        .replaceAll('{query}', encodedQ)
        .replaceAll('{title}', encodedQ)
        .replaceAll('{imdb}', Uri.encodeComponent(imdbId ?? ''))
        .replaceAll('{imdbId}', Uri.encodeComponent(imdbId ?? ''))
        .replaceAll('{type}', Uri.encodeComponent(mediaType))
        .replaceAll('{season}', '${season ?? 1}')
        .replaceAll('{episode}', '${episode ?? 1}');
  }

  /// Safely parses a CloudStream `repo.json` -> `pluginLists` (`plugins.json`)
  /// and runs JSON/HTTP search & link-extractor definitions in Dart (strictly
  /// never loading `.cs3` Android DEX bytecode).
  static Future<List<FloxUnifiedStreamCandidate>> resolveCloudStreamRepoStreams({
    required FloxExtensionItem repo,
    required String title,
    required String mediaType,
    String? imdbId,
    int? season,
    int? episode,
  }) async {
    final out = <FloxUnifiedStreamCandidate>[];
    final seenUrls = <String>{};
    final repoUrl = FloxExtensionItem.normalizeAddonUrl(repo.url);
    if (!repoUrl.startsWith('http')) return out;

    final normalizedType = normalizeMediaType(mediaType);
    final streamTargetId = (imdbId != null && imdbId.isNotEmpty)
        ? (normalizedType == 'series'
            ? '$imdbId:${season ?? 1}:${episode ?? 1}'
            : imdbId)
        : null;

    void addCandidate({
      required String addonName,
      required String streamTitle,
      required String desc,
      required String url,
      Map<String, String> headers = const {},
    }) {
      final clean = url.trim();
      if (!clean.startsWith('http') ||
          clean.toLowerCase().endsWith('.cs3') ||
          !seenUrls.add(clean)) {
        return;
      }
      final combined = '$addonName $streamTitle $desc';
      out.add(
        FloxUnifiedStreamCandidate(
          providerName: 'CloudStream • ${repo.name}',
          addonName: addonName,
          title: streamTitle.isNotEmpty ? streamTitle : title,
          description: desc.isNotEmpty ? desc : 'CloudStream HTTP/JSON extractor',
          url: clean,
          qualityBadges: extractQualityBadges(
            combined,
            extraBadge: 'CLOUDSTREAM',
          ),
          fileSizeLabel: extractFileSizeLabel('$streamTitle $desc'),
          sourceCategory: 'CloudStream',
          httpHeaders: headers,
          score: scoreStreamCandidate(combined, isDirect: true),
        ),
      );
    }

    final res = await FloxIptvIngestionService.resilientGet(
      repoUrl,
      retryOnAuthFailure: false,
      timeout: const Duration(seconds: 6),
    );
    if (res.statusCode != 200) {
      throw Exception('HTTP ${res.statusCode}');
    }
    final dec = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
    final lists = (dec is Map ? dec['pluginLists'] as List? : null) ??
        (dec is List ? [repoUrl] : const []);

    await Future.wait(
      lists.take(3).map((lUrl) async {
        final sUrl = lUrl.toString().trim();
        if (!sUrl.startsWith('http')) return;
        try {
          final pRes = await FloxIptvIngestionService.resilientGet(
            sUrl,
            retryOnAuthFailure: false,
            timeout: const Duration(seconds: 5),
          );
          if (pRes.statusCode != 200) return;
          final pDec =
              jsonDecode(utf8.decode(pRes.bodyBytes, allowMalformed: true));
          if (pDec is! List) return;

          await Future.wait(
            pDec.take(12).map((plugin) async {
              if (plugin is! Map) return;
              final pluginName =
                  (plugin['name'] ?? plugin['internalName'] ?? repo.name)
                      .toString()
                      .trim();

              // 1. Stremio manifest bridges embedded in CloudStream plugin entries
              final stremioManifest =
                  (plugin['stremioUrl'] ?? plugin['manifestUrl'] ?? '')
                      .toString()
                      .trim();
              if (stremioManifest.isNotEmpty && streamTargetId != null) {
                final ep = buildStremioResourceUrl(
                  stremioManifest,
                  resource: 'stream',
                  mediaType: normalizedType,
                  targetId: streamTargetId,
                );
                if (ep.isNotEmpty) {
                  try {
                    final sr = await FloxIptvIngestionService.resilientGet(
                      ep,
                      retryOnAuthFailure: false,
                      timeout: const Duration(seconds: 5),
                    );
                    if (sr.statusCode == 200) {
                      final sd = jsonDecode(
                        utf8.decode(sr.bodyBytes, allowMalformed: true),
                      );
                      final arr =
                          (sd is Map ? sd['streams'] as List? : null) ??
                              const [];
                      for (final st in arr) {
                        if (st is! Map) continue;
                        addCandidate(
                          addonName: pluginName,
                          streamTitle: (st['title'] ?? title).toString(),
                          desc:
                              (st['description'] ?? 'CloudStream plugin stream')
                                  .toString(),
                          url: (st['url'] ?? '').toString(),
                        );
                      }
                    }
                  } catch (_) {}
                }
              }

              // 2. JSON/HTTP search + link-extractor endpoints declared in Dart-safe JSON fields
              final searchTmpl = (plugin['searchUrl'] ??
                      plugin['apiSearchUrl'] ??
                      plugin['streamUrl'] ??
                      plugin['streamsUrl'] ??
                      plugin['endpoint'] ??
                      '')
                  .toString()
                  .trim();
              if (!searchTmpl.startsWith('http') ||
                  searchTmpl.toLowerCase().endsWith('.cs3')) {
                return;
              }
              final reqUrl = _substituteTemplate(
                searchTmpl,
                query: title,
                mediaType: normalizedType,
                imdbId: imdbId,
                season: season,
                episode: episode,
              );
              try {
                final er = await FloxIptvIngestionService.resilientGet(
                  reqUrl,
                  retryOnAuthFailure: false,
                  timeout: const Duration(seconds: 5),
                );
                if (er.statusCode != 200) return;
                final rawBody = utf8.decode(er.bodyBytes, allowMalformed: true);
                try {
                  final jsonOut = jsonDecode(rawBody);
                  void inspectNode(dynamic node) {
                    if (node is Map) {
                      final directU = (node['url'] ??
                              node['streamUrl'] ??
                              node['file'] ??
                              node['src'] ??
                              node['link'] ??
                              '')
                          .toString()
                          .trim();
                      if (directU.startsWith('http') &&
                          (directU.contains('.m3u8') ||
                              directU.contains('.mp4') ||
                              directU.contains('.mkv'))) {
                        final h = <String, String>{};
                        if (node['headers'] is Map) {
                          for (final e in (node['headers'] as Map).entries) {
                            h[e.key.toString()] = e.value.toString();
                          }
                        }
                        addCandidate(
                          addonName: pluginName,
                          streamTitle: (node['title'] ??
                                  node['label'] ??
                                  node['quality'] ??
                                  title)
                              .toString(),
                          desc: (node['description'] ??
                                  node['server'] ??
                                  pluginName)
                              .toString(),
                          url: directU,
                          headers: h,
                        );
                      }
                      for (final v in node.values) {
                        if (v is List || v is Map) inspectNode(v);
                      }
                    } else if (node is List) {
                      for (final v in node.take(15)) {
                        inspectNode(v);
                      }
                    }
                  }

                  inspectNode(jsonOut);
                } catch (_) {
                  // Safe regex extractor fallback over HTTP response text for direct media URLs
                  final mediaMatches = RegExp(
                    r'''https?://[^\s"'<>]+?\.(?:m3u8|mp4|mkv)(?:\?[^\s"'<>]*)?''',
                    caseSensitive: false,
                  ).allMatches(rawBody);
                  for (final m in mediaMatches.take(8)) {
                    final foundUrl = m.group(0) ?? '';
                    addCandidate(
                      addonName: pluginName,
                      streamTitle: title,
                      desc: 'Extracted from $pluginName',
                      url: foundUrl,
                    );
                  }
                }
              } catch (_) {}
            }),
          );
        } catch (_) {}
      }),
    );

    return out;
  }

  static String _resolveExtraMagnetBadge({
    required String rdKey,
    required String tbKey,
    required String adKey,
    required String pmKey,
  }) {
    if (rdKey.isNotEmpty) return 'RD RESOLVE';
    if (tbKey.isNotEmpty) return 'TB RESOLVE';
    if (adKey.isNotEmpty) return 'AD RESOLVE';
    if (pmKey.isNotEmpty) return 'PM RESOLVE';
    return 'MAGNET';
  }

  /// Queries a single enabled Torrent search indexer (APIBay, Knaben,
  /// SolidTorrents, Nyaa, TheRARBG) with an isolated 8s timeout.
  static Future<List<FloxUnifiedStreamCandidate>> _querySingleTorrentIndexer({
    required FloxExtensionItem engine,
    required String torrentQuery,
    required String rdKey,
    required String tbKey,
    required String adKey,
    required String pmKey,
  }) async {
    final lowerUrl = engine.url.toLowerCase();
    final resolveBadge = _resolveExtraMagnetBadge(
      rdKey: rdKey,
      tbKey: tbKey,
      adKey: adKey,
      pmKey: pmKey,
    );
    final found = <FloxUnifiedStreamCandidate>[];

    void addTorrentHit({
      required String providerLabel,
      required String infoHash,
      required String tName,
      required String seeds,
      required String sizeStr,
      String leeches = '',
      String age = '',
      double rawSizeBytes = 0,
    }) {
      final cleanHash = infoHash.trim();
      if (cleanHash.isEmpty ||
          cleanHash == '0000000000000000000000000000000000000000') {
        return;
      }
      final seedCount = int.tryParse(seeds.trim());
      final leechCount = int.tryParse(leeches.trim());
      final resolvedBytes =
          rawSizeBytes > 0 ? rawSizeBytes : parseFileSizeBytes(sizeStr);
      found.add(
        FloxUnifiedStreamCandidate(
          providerName: providerLabel,
          addonName: providerLabel,
          title: tName,
          description:
              'Seeders: $seeds${sizeStr.isNotEmpty ? ' • $sizeStr' : ''}',
          url: 'magnet:?xt=urn:btih:$cleanHash',
          infoHash: cleanHash,
          qualityBadges: {
            '[TORRENT]',
            ...extractQualityBadges(tName, extraBadge: resolveBadge),
          }.toList(),
          fileSizeLabel: sizeStr,
          sizeBytes: resolvedBytes,
          seeders: seedCount,
          leechers: leechCount,
          trackerName: providerLabel,
          ageLabel: age,
          sourceCategory: 'Torrent / External',
          score: scoreStreamCandidate(tName, isDirect: false),
        ),
      );
    }

    if (lowerUrl.contains('apibay.org')) {
      final res = await FloxIptvIngestionService.resilientGet(
        'https://apibay.org/q.php?q=${Uri.encodeQueryComponent(torrentQuery)}',
        retryOnAuthFailure: false,
        timeout: const Duration(seconds: 8),
      );
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final dec = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      if (dec is List) {
        for (final item in dec.take(12)) {
          if (item is! Map) continue;
          addTorrentHit(
            providerLabel: 'ThePirateBay',
            infoHash: (item['info_hash'] ?? '').toString(),
            tName: (item['name'] ?? torrentQuery).toString(),
            seeds: (item['seeders'] ?? '0').toString(),
            sizeStr: formatFileSizeBytes(item['size']),
          );
        }
      }
    } else if (lowerUrl.contains('knaben.org')) {
      final res = await FloxIptvIngestionService.resilientPost(
        'https://api.knaben.org/v1',
        headers: const {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({
          'query': torrentQuery,
          'order_by': 'seeders',
          'order_direction': 'desc',
          'size': 12,
        }),
        retryOnAuthFailure: false,
        timeout: const Duration(seconds: 8),
      );
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final dec = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      final hits = (dec is Map ? dec['hits'] as List? : null) ?? const [];
      for (final item in hits.take(12)) {
        if (item is! Map) continue;
        addTorrentHit(
          providerLabel: 'Knaben',
          infoHash: (item['hash'] ?? item['infoHash'] ?? '').toString(),
          tName: (item['title'] ?? torrentQuery).toString(),
          seeds: (item['seeders'] ?? '0').toString(),
          sizeStr: formatFileSizeBytes(item['bytes']),
        );
      }
    } else if (lowerUrl.contains('solidtorrents.to')) {
      final res = await FloxIptvIngestionService.resilientGet(
        'https://solidtorrents.to/api/v1/search?q=${Uri.encodeQueryComponent(torrentQuery)}&sort=seeders',
        retryOnAuthFailure: false,
        timeout: const Duration(seconds: 8),
      );
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final dec = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      final results =
          (dec is Map ? dec['results'] as List? : null) ?? const [];
      for (final item in results.take(12)) {
        if (item is! Map) continue;
        final swarm = item['swarm'];
        final seeds = (swarm is Map ? swarm['seeders'] : item['seeders']) ?? 0;
        addTorrentHit(
          providerLabel: 'SolidTorrents',
          infoHash: (item['infohash'] ?? '').toString(),
          tName: (item['title'] ?? torrentQuery).toString(),
          seeds: seeds.toString(),
          sizeStr: formatFileSizeBytes(item['size']),
        );
      }
    } else if (lowerUrl.contains('nyaa.si')) {
      final res = await FloxIptvIngestionService.resilientGet(
        'https://nyaa.si/?page=rss&q=${Uri.encodeQueryComponent(torrentQuery)}',
        retryOnAuthFailure: false,
        timeout: const Duration(seconds: 8),
      );
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final xml = utf8.decode(res.bodyBytes, allowMalformed: true);
      final items =
          RegExp(r'<item>(.*?)</item>', dotAll: true).allMatches(xml).take(12);
      for (final m in items) {
        final block = m.group(1) ?? '';
        final tName = RegExp(r'<title>(.*?)</title>', dotAll: true)
                .firstMatch(block)
                ?.group(1)
                ?.replaceAll('<![CDATA[', '')
                .replaceAll(']]>', '')
                .trim() ??
            torrentQuery;
        final ih = RegExp(r'<nyaa:infoHash>([^<]+)</nyaa:infoHash>')
                .firstMatch(block)
                ?.group(1)
                ?.trim() ??
            '';
        final seeds = RegExp(r'<nyaa:seeders>([^<]+)</nyaa:seeders>')
                .firstMatch(block)
                ?.group(1)
                ?.trim() ??
            '0';
        final size = RegExp(r'<nyaa:size>([^<]+)</nyaa:size>')
                .firstMatch(block)
                ?.group(1)
                ?.trim() ??
            '';
        addTorrentHit(
          providerLabel: 'Nyaa',
          infoHash: ih,
          tName: tName,
          seeds: seeds,
          sizeStr: size,
        );
      }
    } else if (lowerUrl.contains('therarbg.to')) {
      final res = await FloxIptvIngestionService.resilientGet(
        'https://therarbg.to/get-posts/keywords:${Uri.encodeComponent(torrentQuery)}/?format=json',
        retryOnAuthFailure: false,
        timeout: const Duration(seconds: 8),
      );
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final dec = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      final results =
          (dec is Map ? dec['results'] as List? : null) ?? const [];
      for (final item in results.take(12)) {
        if (item is! Map) continue;
        addTorrentHit(
          providerLabel: 'TheRARBG',
          infoHash: (item['h'] ?? item['info_hash'] ?? '').toString(),
          tName: (item['n'] ?? item['name'] ?? torrentQuery).toString(),
          seeds: (item['se'] ?? item['seeders'] ?? '0').toString(),
          sizeStr: formatFileSizeBytes(item['s'] ?? item['size']),
        );
      }
    }

    // Optional fast TorBox instant-cache check so cached torrents sort higher.
    if (found.isNotEmpty && tbKey.isNotEmpty) {
      try {
        final hashesParam = found.map((e) => e.infoHash).join(',');
        final cleanTb = FloxIptvIngestionService.stripBearerPrefix(tbKey);
        final cacheRes = await FloxIptvIngestionService.resilientGet(
          'https://api.torbox.app/v1/api/torrents/checkcached?hash=$hashesParam&format=list',
          extraHeaders: {'Authorization': 'Bearer $cleanTb'},
          retryOnAuthFailure: false,
          timeout: const Duration(seconds: 3),
        );
        if (cacheRes.statusCode == 200) {
          final cDec = jsonDecode(cacheRes.body);
          final cList =
              (cDec is Map ? cDec['data'] as List? : null) ?? const [];
          final cachedHashes = <String>{};
          for (final c in cList) {
            if (c is Map && c['hash'] != null) {
              cachedHashes.add(c['hash'].toString().toLowerCase());
            }
          }
          for (int i = 0; i < found.length; i++) {
            final opt = found[i];
            if (cachedHashes.contains(opt.infoHash.toLowerCase())) {
              found[i] = opt.copyWith(
                qualityBadges: {'TB+ CACHED', ...opt.qualityBadges}.toList(),
                isCachedDebrid: true,
                score: opt.score + 400,
              );
            }
          }
        }
      } catch (_) {}
    }

    return found;
  }

  /// Queries a configured Prowlarr or Jackett custom indexer aggregator.
  static Future<List<FloxUnifiedStreamCandidate>> _queryProwlarrJackettStreams({
    required String query,
    required String rdKey,
    required String tbKey,
    required String adKey,
    required String pmKey,
  }) async {
    final conn = FloxSettingsStore.connectionById('jackett_prowlarr');
    final base = FloxIptvIngestionService.normalizeServerBase(conn.serverUrl);
    final apiKey = conn.apiKey.trim();
    if (base.isEmpty || apiKey.isEmpty) return const [];

    final resolveBadge = _resolveExtraMagnetBadge(
      rdKey: rdKey,
      tbKey: tbKey,
      adKey: adKey,
      pmKey: pmKey,
    );
    final out = <FloxUnifiedStreamCandidate>[];
    final prowlarrUrl =
        '$base/api/v1/search?query=${Uri.encodeQueryComponent(query)}&type=search';
    final res = await FloxIptvIngestionService.resilientGet(
      prowlarrUrl,
      extraHeaders: {'X-Api-Key': apiKey, 'Accept': 'application/json'},
      retryOnAuthFailure: false,
      timeout: const Duration(seconds: 7),
    );
    if (res.statusCode == 200) {
      final dec = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      if (dec is List) {
        for (final item in dec.take(15)) {
          if (item is! Map) continue;
          final tName = (item['title'] ?? query).toString().trim();
          final ih = (item['infoHash'] ?? '').toString().trim();
          final mag = (item['magnetUrl'] ?? '').toString().trim();
          final dl = (item['downloadUrl'] ?? '').toString().trim();
          final effectiveUrl = mag.startsWith('magnet:')
              ? mag
              : (ih.isNotEmpty
                  ? 'magnet:?xt=urn:btih:$ih'
                  : (dl.startsWith('http') ? dl : ''));
          if (effectiveUrl.isEmpty) continue;
          final seeds = (item['seeders'] ?? 0).toString();
          final rawBytes =
              double.tryParse(item['size']?.toString() ?? '') ?? 0;
          final sizeStr = formatFileSizeBytes(item['size']);
          final indexer = (item['indexer'] ?? 'Prowlarr').toString();
          out.add(
            FloxUnifiedStreamCandidate(
              providerName: 'Prowlarr • $indexer',
              addonName: indexer,
              title: tName,
              description:
                  'Seeders: $seeds${sizeStr.isNotEmpty ? ' • $sizeStr' : ''}',
              url: effectiveUrl,
              infoHash: ih,
              qualityBadges: {
                '[TORRENT]',
                ...extractQualityBadges(tName, extraBadge: resolveBadge),
              }.toList(),
              fileSizeLabel: sizeStr,
              sizeBytes: rawBytes > 0 ? rawBytes : parseFileSizeBytes(sizeStr),
              seeders: int.tryParse(seeds),
              trackerName: indexer,
              sourceCategory: 'Torrent / External',
              score: scoreStreamCandidate(
                tName,
                isDirect: effectiveUrl.startsWith('http'),
              ),
            ),
          );
        }
        return out;
      }
    }

    // Fallback to Jackett Torznab XML search endpoint
    final jackettUrl =
        '$base/api/v2.0/indexers/all/results/torznab/api?apikey=${Uri.encodeQueryComponent(apiKey)}&t=search&q=${Uri.encodeQueryComponent(query)}';
    final jRes = await FloxIptvIngestionService.resilientGet(
      jackettUrl,
      retryOnAuthFailure: false,
      timeout: const Duration(seconds: 7),
    );
    if (jRes.statusCode != 200) {
      throw Exception('HTTP ${res.statusCode}/${jRes.statusCode}');
    }
    final xml = utf8.decode(jRes.bodyBytes, allowMalformed: true);
    final items =
        RegExp(r'<item>(.*?)</item>', dotAll: true).allMatches(xml).take(15);
    for (final m in items) {
      final block = m.group(1) ?? '';
      final tName = RegExp(r'<title>(.*?)</title>', dotAll: true)
              .firstMatch(block)
              ?.group(1)
              ?.replaceAll('<![CDATA[', '')
              .replaceAll(']]>', '')
              .trim() ??
          query;
      final ih = RegExp(
            r'name="infohash"\s+value="([^"]+)"',
            caseSensitive: false,
          ).firstMatch(block)?.group(1)?.trim() ??
          '';
      final mag = RegExp(
            r'name="magneturl"\s+value="([^"]+)"',
            caseSensitive: false,
          ).firstMatch(block)?.group(1)?.trim() ??
          '';
      final effectiveUrl = mag.startsWith('magnet:')
          ? mag
          : (ih.isNotEmpty ? 'magnet:?xt=urn:btih:$ih' : '');
      if (effectiveUrl.isEmpty) continue;
      final seeds = RegExp(
            r'name="seeders"\s+value="([^"]+)"',
            caseSensitive: false,
          ).firstMatch(block)?.group(1)?.trim() ??
          '0';
      final sizeBytes = RegExp(r'<size>([^<]+)</size>').firstMatch(block)?.group(1);
      final rawBytes = double.tryParse(sizeBytes ?? '') ?? 0;
      final sizeStr = formatFileSizeBytes(sizeBytes);
      out.add(
        FloxUnifiedStreamCandidate(
          providerName: 'Jackett',
          addonName: 'Jackett',
          title: tName,
          description:
              'Seeders: $seeds${sizeStr.isNotEmpty ? ' • $sizeStr' : ''}',
          url: effectiveUrl,
          infoHash: ih,
          qualityBadges: {
            '[TORRENT]',
            ...extractQualityBadges(tName, extraBadge: resolveBadge),
          }.toList(),
          fileSizeLabel: sizeStr,
          sizeBytes: rawBytes > 0 ? rawBytes : parseFileSizeBytes(sizeStr),
          seeders: int.tryParse(seeds),
          trackerName: 'Jackett',
          sourceCategory: 'Torrent / External',
          score: scoreStreamCandidate(tName, isDirect: false),
        ),
      );
    }
    return out;
  }

  /// Queries configured EasyNews direct Usenet HTTP search when credentials are saved.
  static Future<List<FloxUnifiedStreamCandidate>> _queryEasyNewsDirectStreams({
    required String query,
  }) async {
    final conn = FloxSettingsStore.connectionById('easynews');
    var user = conn.username.trim();
    var pass = conn.password.trim();
    if ((user.isEmpty || pass.isEmpty) && conn.apiKey.contains(':')) {
      final idx = conn.apiKey.indexOf(':');
      user = conn.apiKey.substring(0, idx).trim();
      pass = conn.apiKey.substring(idx + 1).trim();
    }
    if (user.isEmpty || pass.isEmpty) return const [];

    final authHeader = 'Basic ${base64Encode(utf8.encode('$user:$pass'))}';
    final cleanedQuery = query
        .replaceAll(RegExp(r"['’`:,;/\\]"), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final uri = Uri.https(
      'members.easynews.com',
      '/2.0/search/solr-search/',
      {
        'fly': '2',
        'gps': cleanedQuery.isNotEmpty ? cleanedQuery : query,
        'fex': 'mkv,mp4,avi,m4v,ts',
        's1': 'dsize',
        's1d': '-',
        'pby': '25',
        'pno': '1',
      },
    );
    final res = await FloxIptvIngestionService.resilientGet(
      uri.toString(),
      extraHeaders: {
        'Authorization': authHeader,
        'Accept': 'application/json',
      },
      retryOnAuthFailure: false,
      timeout: const Duration(seconds: 6),
    );
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
    final dec = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
    if (dec is! Map) return const [];
    final downUrl = (dec['downURL'] ?? 'https://members.easynews.com/dl').toString();
    final dlFarm = (dec['dlFarm'] ?? '').toString();
    final dlPort = (dec['dlPort'] ?? '').toString();
    final dataList = (dec['data'] as List?) ?? const [];
    final out = <FloxUnifiedStreamCandidate>[];
    for (final raw in dataList.take(20)) {
      if (raw is! Map) continue;
      final hash = (raw['0'] ?? '').toString().trim();
      final fn = (raw['10'] ?? raw['filename'] ?? '').toString().trim();
      final ext = (raw['11'] ?? raw['ext'] ?? '.mkv').toString().trim();
      final sizeLabel = (raw['4'] ?? '').toString().trim();
      final sig = (raw['sig'] ?? '').toString().trim();
      if (hash.isEmpty || fn.isEmpty) continue;
      final farmPart = dlFarm.isNotEmpty
          ? '/$dlFarm${dlPort.isNotEmpty ? '/$dlPort' : ''}'
          : '';
      final streamUrl =
          '$downUrl$farmPart/${Uri.encodeComponent('$hash$ext')}/${Uri.encodeComponent('$fn$ext')}${sig.isNotEmpty ? '?sid=${Uri.encodeQueryComponent(sig)}' : ''}';
      out.add(
        FloxUnifiedStreamCandidate(
          providerName: 'EasyNews',
          addonName: 'EasyNews Usenet',
          title: '$fn$ext',
          description:
              'EasyNews Direct Usenet${sizeLabel.isNotEmpty ? ' • $sizeLabel' : ''}',
          url: streamUrl,
          qualityBadges: {
            '[EXTERNAL]',
            '[EASYNEWS]',
            ...extractQualityBadges('$fn$ext'),
          }.toList(),
          fileSizeLabel: sizeLabel.toUpperCase(),
          sizeBytes: parseFileSizeBytes(sizeLabel),
          trackerName: 'EasyNews',
          isCachedDebrid: true,
          sourceCategory: 'Torrent / External',
          httpHeaders: {'Authorization': authHeader},
          score: scoreStreamCandidate('EASYNEWS $fn$ext', isDirect: true),
        ),
      );
    }
    return out;
  }

  /// Unified Stream Aggregator: queries ALL configured and enabled providers
  /// concurrently with isolated per-provider 8s timeouts and streams results
  /// progressively via [onProgress]:
  /// 1. Debrid services (Real-Debrid, TorBox, AllDebrid, Premiumize)
  /// 2. Stremio addons (manifest-based stream endpoints)
  /// 3. CloudStream repositories / extractors
  /// 4. Torrent indexers / scrapers (Knaben, APIBay, Nyaa, SolidTorrents, TheRARBG, Prowlarr/Jackett)
  /// 5. External addons (Umax, FlixStreams, EasyNews, AIOStreams, StremThru, Nuvio, etc.)
  /// + Personal media servers (Emby, Jellyfin, Silo, WebDAV, IPTV VOD)
  static Future<List<FloxUnifiedStreamCandidate>> discoverUnifiedMultiSourceStreams({
    required String title,
    required String mediaType,
    String mediaId = '',
    String? imdbId,
    String? releaseYear,
    int? season,
    int? episode,
    void Function(List<String> providerNames)? onProvidersQueued,
    void Function(List<FloxUnifiedStreamCandidate> partial)? onProgress,
    void Function(String statusLine)? onStatus,
    void Function(String traceLine)? onDiagnosticTrace,
    void Function(String providerName, int count, String? error)? onProviderResult,
  }) async {
    await FloxProfileStorage.reloadConnectionsAndAddonsOnly();
    final normalizedType = normalizeMediaType(mediaType);
    final tmdbId = normalizeNumericTmdbId(mediaId);

    final validInputImdb = normalizeValidImdbId(imdbId);
    final resolvedImdb = validInputImdb ??
        await resolveImdbId(
          mediaId: mediaId,
          title: title,
          mediaType: normalizedType,
          releaseYear: releaseYear,
          season: season,
          episode: episode,
        );
    if (validInputImdb != null) {
      lastImdbResolutionTrace = 'Provided IMDb ($validInputImdb)';
    }
    final imdbTargetId = resolvedImdb != null
        ? (normalizedType == 'series'
            ? '$resolvedImdb:${season ?? 1}:${episode ?? 1}'
            : resolvedImdb)
        : null;

    debugPrint(
      '[StreamAggregator] Starting query: title="$title" type=$normalizedType mediaId="$mediaId" imdb=${resolvedImdb ?? "none"} tmdb=${tmdbId ?? "none"} S${season ?? "-"}E${episode ?? "-"}',
    );

    final rdKey = FloxIptvIngestionService.stripBearerPrefix(
      FloxSettingsStore.connectionById('real_debrid').apiKey,
    );
    final tbKey = FloxIptvIngestionService.stripBearerPrefix(
      FloxSettingsStore.connectionById('torbox').apiKey,
    );
    final adKey = FloxIptvIngestionService.stripBearerPrefix(
      FloxSettingsStore.connectionById('alldebrid').apiKey,
    );
    final pmKey = FloxIptvIngestionService.stripBearerPrefix(
      FloxSettingsStore.connectionById('premiumize').apiKey,
    );

    final stremioEndpoints =
        <({String name, String url, String sourceCategory, String badge})>[];
    final subtitleUrls = <String>[];
    final seenUrls = <String>{};

    // 1. Debrid-injected Torrentio endpoints for all configured Debrid services (RD, TB, AD, PM)
    if (imdbTargetId != null) {
      for (final conn in FloxSettingsStore.configuredDebridConnections) {
        final cleanKey = FloxIptvIngestionService.stripBearerPrefix(conn.apiKey);
        if (cleanKey.isEmpty) continue;
        final paramName = switch (conn.id) {
          'real_debrid' => 'realdebrid',
          'torbox' => 'torbox',
          'alldebrid' => 'alldebrid',
          'premiumize' => 'premiumize',
          _ => '',
        };
        if (paramName.isEmpty) continue;
        final cat = switch (conn.id) {
          'real_debrid' => 'RD',
          'torbox' => 'TB',
          'alldebrid' => 'AD',
          'premiumize' => 'PM',
          _ => 'Stremio',
        };
        final torrentioUrl =
            'https://torrentio.strem.fun/$paramName=${Uri.encodeComponent(cleanKey)}/stream/$normalizedType/$imdbTargetId.json';
        if (seenUrls.add(torrentioUrl)) {
          stremioEndpoints.add((
            name: 'Torrentio (${conn.badgeCode})',
            url: torrentioUrl,
            sourceCategory: cat,
            badge: '[${conn.badgeCode}+]',
          ));
        }
      }
    }

    final enConnEarly = FloxSettingsStore.connectionById('easynews');
    final hasEasyNewsEarly = (enConnEarly.username.trim().isNotEmpty &&
            enConnEarly.password.trim().isNotEmpty) ||
        enConnEarly.apiKey.contains(':');

    // 2 & 5. Enabled Stremio Addons & External Addons (Umax, FlixStreams, EasyNews, AIOStreams, etc.)
    final seenAddonIds = <String>{};
    final skippedAddons = <({String name, String reason})>[];
    for (final addon in [
      ...AddonsRegistry.sharedStremioAddons,
      ...AddonsRegistry.sharedTorrentEngines,
    ]) {
      if (!addon.isEnabled) continue;
      final normalizedRaw = FloxExtensionItem.normalizeAddonUrl(addon.url);
      if (!normalizedRaw.startsWith('http') ||
          normalizedRaw.contains('.example') ||
          isTorrentSearchEngineUrl(normalizedRaw) ||
          normalizedRaw.toLowerCase().endsWith('repo.json') ||
          normalizedRaw.toLowerCase().endsWith('cs.json')) {
        continue;
      }
      if (!addon.providesStreams) continue;
      if (!seenAddonIds.add('${addon.id}:${normalizedRaw.toLowerCase()}')) {
        continue;
      }

      var addonTargetId = addon.resolveStreamTargetId(
        mediaType: normalizedType,
        imdbId: resolvedImdb,
        tmdbId: tmdbId,
        season: season,
        episode: episode,
      );
      // Never skip a stream addon when a valid IMDb ID (tt...) is resolved.
      if (addonTargetId == null && imdbTargetId != null) {
        addonTargetId = imdbTargetId;
      }
      if (addonTargetId == null) {
        final reason = 'Skipped (IMDb unresolved)';
        debugPrint(
          '[StreamAggregator] ${addon.name}: $reason (prefixes=${addon.idPrefixes})',
        );
        skippedAddons.add((name: addon.name, reason: reason));
        continue;
      }

      final lowerRaw = normalizedRaw.toLowerCase();
      final isUnconfiguredEasynewsManifest =
          lowerRaw.contains('easynews') &&
              (lowerRaw.contains('baby-beamup.club/manifest.json') ||
                  lowerRaw.endsWith('pantelx.com/manifest.json'));
      if (isUnconfiguredEasynewsManifest) {
        final reason = hasEasyNewsEarly
            ? 'Using direct EasyNews credentials'
            : 'Configure EasyNews credentials in Settings > Connections';
        skippedAddons.add((name: addon.name, reason: reason));
        continue;
      }

      final preparedUrl = addon.needsDebrid
          ? injectDebridTokenIntoAddonUrl(normalizedRaw)
          : normalizedRaw;
      final ep = buildStremioResourceUrl(
        preparedUrl,
        resource: 'stream',
        mediaType: normalizedType,
        targetId: addonTargetId,
      );
      if (ep.isEmpty) continue;

      final isExternal = addon.sourceType == AddonSourceFilter.external;
      final isTorrentEngine = AddonsRegistry.sharedTorrentEngines.contains(addon);
      final cat =
          (isExternal || isTorrentEngine) ? 'Torrent / External' : 'Stremio';
      final badge = isExternal
          ? '[EXTERNAL]'
          : (isTorrentEngine ? '[TORRENT]' : '[STREMIO]');
      if (seenUrls.add(ep)) {
        stremioEndpoints.add((
          name: addon.name,
          url: ep,
          sourceCategory: cat,
          badge: badge,
        ));
      }
      if (addon.providesSubtitles && imdbTargetId != null) {
        final subEp = buildStremioResourceUrl(
          normalizedRaw,
          resource: 'subtitles',
          mediaType: normalizedType,
          targetId: imdbTargetId,
        );
        if (subEp.isNotEmpty) subtitleUrls.add(subEp);
      }
    }

    // Public Torrentio fallback when IMDb ID is known and no Torrentio endpoint is queued yet
    if (imdbTargetId != null &&
        !stremioEndpoints.any((e) => e.url.contains('torrentio.strem.fun'))) {
      final publicTorrentio =
          'https://torrentio.strem.fun/stream/$normalizedType/$imdbTargetId.json';
      if (seenUrls.add(publicTorrentio)) {
        stremioEndpoints.add((
          name: 'Torrentio',
          url: publicTorrentio,
          sourceCategory: 'Stremio',
          badge: '[STREMIO]',
        ));
      }
    }

    final results = <FloxUnifiedStreamCandidate>[];
    final seenStreamKeys = <String>{};
    final collectedSubs = <String>[];
    int providersCompleted = 0;

    String buildLiveCountsSummary() {
      final counts = <String, int>{};
      for (final c in results) {
        final cat = c.sourceCategory.trim().isNotEmpty ? c.sourceCategory : 'Other';
        counts[cat] = (counts[cat] ?? 0) + 1;
      }
      if (counts.isEmpty) {
        return 'Queried $providersCompleted provider(s) • 0 streams found';
      }
      final parts = counts.entries.map((e) => '${e.key}: ${e.value}').join(' • ');
      return '${results.length} streams ($parts)';
    }

    void reportProvider(String providerName, int count, String? error) {
      providersCompleted++;
      final errSuffix =
          (error != null && error.trim().isNotEmpty) ? ' / $error' : '';
      debugPrint('[StreamAggregator] $providerName: $count streams$errSuffix');
      onProviderResult?.call(providerName, count, error);
      onStatus?.call(buildLiveCountsSummary());
    }

    void addAllAndNotify(Iterable<FloxUnifiedStreamCandidate> items) {
      bool changed = false;
      for (final c in items) {
        final k = c.infoHash.isNotEmpty
            ? 'ih:${c.infoHash.toLowerCase()}:${c.fileIdx ?? 0}:${c.providerName}'
            : 'url:${c.url}';
        if (seenStreamKeys.add(k)) {
          results.add(c);
          changed = true;
        }
      }
      if (changed) {
        sortUnifiedStreamCandidates(results);
        onProgress?.call(List<FloxUnifiedStreamCandidate>.from(results));
        onStatus?.call(buildLiveCountsSummary());
      }
    }

    final tasks = <Future<void>>[];

    final cleanSearchTitle = title
        .replaceAll(RegExp(r'[\(\[]\d{4}[\)\]]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final torrentQuery = normalizedType == 'series'
        ? '$cleanSearchTitle S${(season ?? 1).toString().padLeft(2, '0')}E${(episode ?? 1).toString().padLeft(2, '0')}'
        : cleanSearchTitle;
    final enabledCloudRepos = AddonsRegistry.sharedCloudStreamRepos
        .where((r) => r.isEnabled && r.url.startsWith('http'))
        .toList();
    final enabledSearchEngines = torrentQuery.isNotEmpty
        ? AddonsRegistry.sharedTorrentEngines
            .where((e) => e.isEnabled && isTorrentSearchEngineUrl(e.url))
            .toList()
        : const <FloxExtensionItem>[];
    final pjConn = FloxSettingsStore.connectionById('jackett_prowlarr');
    final hasPj = pjConn.serverUrl.trim().isNotEmpty && pjConn.apiKey.trim().isNotEmpty;
    final enConn = FloxSettingsStore.connectionById('easynews');
    final hasEasyNews = (enConn.username.trim().isNotEmpty &&
            enConn.password.trim().isNotEmpty) ||
        enConn.apiKey.contains(':');

    final queuedProviders = <String>[
      for (final ep in stremioEndpoints) ep.name,
      for (final sk in skippedAddons) sk.name,
      if (rdKey.isNotEmpty) 'Real-Debrid Cloud',
      if (tbKey.isNotEmpty) 'TorBox Cloud',
      if (adKey.isNotEmpty) 'AllDebrid Cloud',
      if (pmKey.isNotEmpty) 'Premiumize Cloud',
      for (final serverId in const ['emby', 'jellyfin', 'jellyfin_emby_plex'])
        if (FloxSettingsStore.connectionById(serverId).serverUrl.trim().isNotEmpty &&
            (FloxSettingsStore.connectionById(serverId).isConnected ||
                FloxSettingsStore.connectionById(serverId).apiKey.trim().isNotEmpty ||
                FloxSettingsStore.connectionById(serverId).username.trim().isNotEmpty))
          serverId == 'emby'
              ? 'Emby'
              : (serverId == 'jellyfin'
                  ? 'Jellyfin'
                  : FloxSettingsStore.connectionById(serverId).name),
      for (final davId in const ['sillo', 'silo', 'webdav'])
        if (FloxSettingsStore.connectionById(davId).serverUrl.trim().isNotEmpty &&
            (FloxSettingsStore.connectionById(davId).isConnected ||
                FloxSettingsStore.connectionById(davId).apiKey.trim().isNotEmpty ||
                FloxSettingsStore.connectionById(davId).username.trim().isNotEmpty))
          davId == 'webdav' ? 'WebDAV' : 'Silo',
      for (final repo in enabledCloudRepos) 'CloudStream (${repo.name})',
      for (final engine in enabledSearchEngines) engine.name,
      if (hasPj && torrentQuery.isNotEmpty) 'Prowlarr / Jackett',
      if (hasEasyNews && torrentQuery.isNotEmpty) 'EasyNews',
      if (cleanSearchTitle.isNotEmpty) 'IPTV VOD',
    ];
    onProvidersQueued?.call(queuedProviders);
    onDiagnosticTrace?.call(
      'TMDB: ${tmdbId ?? 'n/a'} | '
      'IMDb: ${resolvedImdb ?? 'NONE'} | '
      'Addons loaded: ${stremioEndpoints.length}'
      '${skippedAddons.isNotEmpty ? ' (${skippedAddons.length} skipped)' : ''}'
      '${lastImdbResolutionTrace.isNotEmpty ? ' • $lastImdbResolutionTrace' : ''}',
    );
    for (final sk in skippedAddons) {
      reportProvider(sk.name, 0, sk.reason);
    }

    // Group 1 (Cloud): Configured Debrid Cloud Libraries (RD, TB, AD, PM)
    if (rdKey.isNotEmpty ||
        tbKey.isNotEmpty ||
        adKey.isNotEmpty ||
        pmKey.isNotEmpty) {
      tasks.add(() async {
        try {
          final cloudItems = await resolveDebridCloudStreams(
            title: title,
            mediaType: normalizedType,
            season: season,
            episode: episode,
            onProviderResult: (name, count, err) {
              providersCompleted++;
              onProviderResult?.call(name, count, err);
              onStatus?.call(buildLiveCountsSummary());
            },
          ).timeout(const Duration(seconds: 15));
          addAllAndNotify(cloudItems);
        } catch (e) {
          debugPrint('[StreamAggregator] Debrid Cloud: 0 streams / $e');
        }
      }());
    }

    // Personal Media Servers (Emby, Jellyfin, Silo, WebDAV, non-live VOD)
    tasks.add(() async {
      try {
        final serverItems = await resolvePersonalMediaServerStreams(
          title: title,
          mediaType: normalizedType,
          imdbId: resolvedImdb,
          tmdbId: mediaId,
          season: season,
          episode: episode,
          onProviderResult: reportProvider,
        ).timeout(const Duration(seconds: 15));
        addAllAndNotify(serverItems);
      } catch (e) {
        debugPrint('[StreamAggregator] Personal Media: 0 streams / $e');
      }
    }());

    // Subtitles fetch (when IMDb ID is known)
    if (imdbTargetId != null) {
      tasks.add(() async {
        final subEndpoints = <String>[
          ...subtitleUrls.take(2),
          'https://opensubtitles-v3.strem.io/subtitles/$normalizedType/$imdbTargetId.json',
        ];
        await Future.wait(
          subEndpoints.take(3).map((ep) async {
            try {
              final res = await FloxIptvIngestionService.resilientGet(
                ep,
                retryOnAuthFailure: false,
                timeout: const Duration(seconds: 6),
              );
              if (res.statusCode != 200) return;
              final dec = jsonDecode(
                utf8.decode(res.bodyBytes, allowMalformed: true),
              );
              final subs = (dec is Map ? dec['subtitles'] as List? : null) ??
                  const [];
              for (final s in subs.take(8)) {
                if (s is! Map) continue;
                final url = (s['url'] ?? '').toString().trim();
                if (!url.startsWith('http')) continue;
                final lang = (s['lang'] ?? 'sub').toString().trim();
                final entry = '$lang: $url';
                if (!collectedSubs.contains(entry)) collectedSubs.add(entry);
              }
            } catch (_) {}
          }),
        );
      }());
    }

    // Groups 1 (Debrid Scrapers), 2 (Stremio Addons) & 5 (External Manifest Addons)
    final resolveBadge = _resolveExtraMagnetBadge(
      rdKey: rdKey,
      tbKey: tbKey,
      adKey: adKey,
      pmKey: pmKey,
    );
    for (final ep in stremioEndpoints) {
      tasks.add(() async {
        try {
          final res = await FloxIptvIngestionService.resilientGet(
            ep.url,
            retryOnAuthFailure: false,
            timeout: const Duration(seconds: 8),
          ).timeout(const Duration(seconds: 8));
          if (res.statusCode == 404) {
            reportProvider(ep.name, 0, 'Not found (404)');
            return;
          }
          if (res.statusCode != 200) {
            reportProvider(ep.name, 0, 'HTTP ${res.statusCode}');
            return;
          }
          final decoded = jsonDecode(
            utf8.decode(res.bodyBytes, allowMalformed: true),
          );
          final List rawStreams = decoded is Map
              ? ((decoded['streams'] as List?) ??
                  (decoded['data'] is Map
                      ? ((decoded['data']['streams'] as List?) ?? const [])
                      : const []))
              : (decoded is List ? decoded : const []);
          final batch = <FloxUnifiedStreamCandidate>[];
          for (final s in rawStreams) {
            if (s is! Map) continue;
            var directUrl = (s['url'] ??
                    s['externalUrl'] ??
                    s['streamUrl'] ??
                    s['link'] ??
                    s['file'] ??
                    s['src'] ??
                    '')
                .toString()
                .trim();
            final infoHash = (s['infoHash'] ?? '').toString().trim();
            final fileIdx = s['fileIdx'] is int
                ? s['fileIdx'] as int
                : int.tryParse((s['fileIdx'] ?? '').toString());
            final trackers = (s['sources'] as List?)
                    ?.map((e) => e.toString())
                    .toList() ??
                const <String>[];
            if (directUrl.isEmpty && s['ytId'] != null) {
              directUrl = 'https://www.youtube.com/watch?v=${s['ytId']}';
            }
            if (directUrl.isEmpty && infoHash.isEmpty) continue;

            final rawName = (s['name'] ?? s['provider'] ?? ep.name).toString();
            final rawTitle = (s['title'] ??
                    s['description'] ??
                    s['label'] ??
                    'Direct Stream')
                .toString();
            final extraBadge =
                (directUrl.isEmpty && infoHash.isNotEmpty) ? resolveBadge : null;
            final headers = <String, String>{};
            bool notWebReady = false;
            String hintFilename = '';
            final bHints = s['behaviorHints'];
            if (bHints is Map) {
              notWebReady = bHints['notWebReady'] == true;
              hintFilename = (bHints['filename'] ?? '').toString().trim();
              final pHeaders = bHints['proxyHeaders'];
              if (pHeaders is Map && pHeaders['request'] is Map) {
                for (final e in (pHeaders['request'] as Map).entries) {
                  final k = e.key.toString().trim();
                  final v = e.value.toString().trim();
                  if (k.isNotEmpty && v.isNotEmpty) headers[k] = v;
                }
              }
            }
            final inlineSubs = extractInlineSubtitleLanguages(s['subtitles']);
            final combined = hintFilename.isNotEmpty
                ? '$rawName $rawTitle $hintFilename'
                : '$rawName $rawTitle';
            final sizeLabel = extractFileSizeLabel(rawTitle);
            final sizeBytesVal = parseFileSizeBytes(
              sizeLabel.isNotEmpty ? sizeLabel : rawTitle,
            );
            final seedersCount = extractSeedersCount(combined);
            final leechersCount = extractLeechersCount(combined);
            final trackerLabel = extractTrackerName(
              combined,
              fallback: ep.name,
            );
            final ageStr = extractAgeLabel(combined);
            final cachedDebrid = isCachedDebridText(
              combined,
              hasDirectHttp: directUrl.startsWith('http') &&
                  (ep.sourceCategory == 'RD' ||
                      ep.sourceCategory == 'TB' ||
                      ep.sourceCategory == 'AD' ||
                      ep.sourceCategory == 'PM'),
            );
            batch.add(
              FloxUnifiedStreamCandidate(
                providerName: ep.name,
                addonName: rawName.replaceAll('\n', ' '),
                title: rawTitle.split('\n').first,
                description: rawTitle,
                filename: hintFilename,
                inlineSubtitles: inlineSubs,
                url: directUrl.isNotEmpty
                    ? directUrl
                    : 'magnet:?xt=urn:btih:$infoHash',
                infoHash: infoHash,
                fileIdx: fileIdx,
                sources: trackers,
                qualityBadges: {
                  ep.badge,
                  ...extractQualityBadges(combined, extraBadge: extraBadge),
                  if (notWebReady) 'NATIVE ONLY',
                }.toList(),
                fileSizeLabel: sizeLabel,
                sizeBytes: sizeBytesVal,
                seeders: seedersCount,
                leechers: leechersCount,
                trackerName: trackerLabel,
                ageLabel: ageStr,
                isCachedDebrid: cachedDebrid,
                sourceCategory: ep.sourceCategory,
                httpHeaders: headers,
                notWebReady: notWebReady,
                score: scoreStreamCandidate(
                  combined,
                  isDirect: directUrl.startsWith('http'),
                  notWebReady: notWebReady,
                ),
              ),
            );
          }
          addAllAndNotify(batch);
          reportProvider(ep.name, batch.length, null);
        } on TimeoutException {
          reportProvider(ep.name, 0, 'Timeout (8s)');
        } catch (e) {
          reportProvider(ep.name, 0, '$e');
        }
      }());
    }

    // Group 3: Parallel CloudStream Repositories / Extractors (15s timeout per repo)
    for (final repo in enabledCloudRepos) {
      tasks.add(() async {
        final label = 'CloudStream (${repo.name})';
        try {
          final found = await resolveCloudStreamRepoStreams(
            repo: repo,
            title: title,
            mediaType: normalizedType,
            imdbId: resolvedImdb,
            season: season,
            episode: episode,
          ).timeout(const Duration(seconds: 15));
          final normalizedBatch = found
              .map(
                (c) => c.copyWith(
                  qualityBadges: {'[CLOUDSTREAM]', ...c.qualityBadges}.toList(),
                  fileSizeLabel: c.fileSizeLabel.isNotEmpty
                      ? c.fileSizeLabel
                      : extractFileSizeLabel(c.description),
                  sizeBytes: c.sizeBytes > 0
                      ? c.sizeBytes
                      : parseFileSizeBytes(c.description),
                  sourceCategory: 'CloudStream',
                ),
              )
              .toList();
          addAllAndNotify(normalizedBatch);
          reportProvider(label, normalizedBatch.length, null);
        } catch (e) {
          reportProvider(label, 0, '$e');
        }
      }());
    }

    // Group 4: Parallel Torrent Indexers / Scrapers (Knaben, APIBay, Nyaa, SolidTorrents, TheRARBG, Prowlarr/Jackett)
    if (torrentQuery.isNotEmpty) {
      for (final engine in enabledSearchEngines) {
        tasks.add(() async {
          try {
            final hits = await _querySingleTorrentIndexer(
              engine: engine,
              torrentQuery: torrentQuery,
              rdKey: rdKey,
              tbKey: tbKey,
              adKey: adKey,
              pmKey: pmKey,
            ).timeout(const Duration(seconds: 15));
            addAllAndNotify(hits);
            reportProvider(engine.name, hits.length, null);
          } catch (e) {
            reportProvider(engine.name, 0, '$e');
          }
        }());
      }

      // Configured Prowlarr / Jackett connection
      if (hasPj) {
        tasks.add(() async {
          try {
            final hits = await _queryProwlarrJackettStreams(
              query: torrentQuery,
              rdKey: rdKey,
              tbKey: tbKey,
              adKey: adKey,
              pmKey: pmKey,
            ).timeout(const Duration(seconds: 15));
            addAllAndNotify(hits);
            reportProvider('Prowlarr / Jackett', hits.length, null);
          } catch (e) {
            reportProvider('Prowlarr / Jackett', 0, '$e');
          }
        }());
      }

      // Group 5 (Direct): Configured EasyNews credentials
      if (hasEasyNews) {
        tasks.add(() async {
          try {
            final hits = await _queryEasyNewsDirectStreams(
              query: torrentQuery,
            ).timeout(const Duration(seconds: 15));
            addAllAndNotify(hits);
            reportProvider('EasyNews', hits.length, null);
          } catch (e) {
            reportProvider('EasyNews', 0, '$e');
          }
        }());
      }
    }

    // Group 6 (Local/Cached): Multi-provider Xtream IPTV VOD catalog
    if (cleanSearchTitle.isNotEmpty) {
      tasks.add(() async {
        try {
          String normalizeSeriesMatchTitle(String raw) {
            return raw
                .toLowerCase()
                .replaceAll(RegExp(r'[\(\[]\s*(19\d{2}|20\d{2})\s*[\)\]]'), ' ')
                .replaceAll(
                  RegExp(
                    r'\b(2160p|1080p|720p|480p|4k|uhd|hd|hevc|x264|x265|multi|dubbed|subbed|us|uk|in|complete)\b',
                    caseSensitive: false,
                  ),
                  ' ',
                )
                .replaceAll(RegExp(r'[^a-z0-9]+'), '');
          }

          final vodItems = await FloxIptvDatabase.instance
              .searchVodPrefixRanked(query: cleanSearchTitle, limit: 20);
          final normTarget = normalizeSeriesMatchTitle(cleanSearchTitle);
          final hits = <FloxUnifiedStreamCandidate>[];
          for (final v in vodItems) {
            if (normalizedType == 'series' && !v.isSeries) continue;
            if (normalizedType == 'movie' && v.isSeries) continue;
            final normName = normalizeSeriesMatchTitle(v.name);
            if (normTarget.isNotEmpty &&
                !normName.contains(normTarget) &&
                !normTarget.contains(normName)) {
              continue;
            }
            String streamUrl = v.isSeries ? '' : v.streamUrl;
            final targetS = season ?? 1;
            final targetE = episode ?? 1;
            if (v.isSeries && v.xtreamSeriesId.isNotEmpty) {
              try {
                final details = await FloxIptvDatabase.instance
                    .fetchSeriesDetails(v)
                    .timeout(const Duration(seconds: 8));
                for (final s in details.seasons) {
                  if (s.seasonNumber != targetS) continue;
                  for (final ep in s.episodes) {
                    if (ep.episodeNumber == targetE &&
                        ep.streamUrl.isNotEmpty) {
                      streamUrl = ep.streamUrl;
                      break;
                    }
                  }
                  if (streamUrl.isNotEmpty) break;
                }
              } catch (_) {}
            } else if (v.isSeries) {
              streamUrl = v.streamUrl;
            }
            if (streamUrl.isEmpty) continue;
            final epCode = v.isSeries
                ? 'S${targetS.toString().padLeft(2, '0')}E${targetE.toString().padLeft(2, '0')}'
                : '';
            hits.add(
              FloxUnifiedStreamCandidate(
                providerName: 'IPTV VOD',
                addonName: v.sourceName.isNotEmpty ? v.sourceName : 'IPTV VOD',
                sourceCategory: 'IPTV',
                title: epCode.isNotEmpty ? '${v.name} • $epCode' : v.name,
                description: v.group.isNotEmpty ? 'IPTV VOD • ${v.group}' : 'IPTV VOD',
                url: streamUrl,
                qualityBadges: [
                  '1080p',
                  if (epCode.isNotEmpty) epCode,
                  '[VOD]',
                ],
              ),
            );
          }
          addAllAndNotify(hits);
          reportProvider('IPTV VOD', hits.length, null);
        } catch (e) {
          reportProvider('IPTV VOD', 0, '$e');
        }
      }());
    }

    try {
      await Future.wait(tasks).timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('[StreamAggregator] Global ceiling reached: $e');
    }

    debugPrint(
      '[StreamAggregator] Completed: ${results.length} total streams from $providersCompleted provider(s)',
    );

    sortUnifiedStreamCandidates(results);

    if (collectedSubs.isNotEmpty && results.isNotEmpty) {
      return results
          .map(
            (c) => c.copyWith(
              subtitles: {...c.subtitles, ...collectedSubs}.toList(),
            ),
          )
          .toList();
    }
    return results;
  }

  static Future<List<FloxUnifiedStreamCandidate>> _fetchStremioEndpointCandidates({
    required String name,
    required String url,
    required String sourceCategory,
    required String badge,
    String? resolveBadge,
  }) async {
    final res = await FloxIptvIngestionService.resilientGet(
      url,
      retryOnAuthFailure: false,
      timeout: const Duration(seconds: 9),
    ).timeout(const Duration(seconds: 9));
    if (res.statusCode != 200) return const [];
    final decoded = jsonDecode(
      utf8.decode(res.bodyBytes, allowMalformed: true),
    );
    final List rawStreams = decoded is Map
        ? ((decoded['streams'] as List?) ??
            (decoded['data'] is Map
                ? ((decoded['data']['streams'] as List?) ?? const [])
                : const []))
        : (decoded is List ? decoded : const []);
    final batch = <FloxUnifiedStreamCandidate>[];
    for (final s in rawStreams) {
      if (s is! Map) continue;
      var directUrl = (s['url'] ??
              s['externalUrl'] ??
              s['streamUrl'] ??
              s['link'] ??
              s['file'] ??
              s['src'] ??
              '')
          .toString()
          .trim();
      final infoHash = (s['infoHash'] ?? '').toString().trim();
      final fileIdx = s['fileIdx'] is int
          ? s['fileIdx'] as int
          : int.tryParse((s['fileIdx'] ?? '').toString());
      final trackers =
          (s['sources'] as List?)?.map((e) => e.toString()).toList() ??
              const <String>[];
      if (directUrl.isEmpty && s['ytId'] != null) {
        directUrl = 'https://www.youtube.com/watch?v=${s['ytId']}';
      }
      if (directUrl.isEmpty && infoHash.isEmpty) continue;

      final rawName = (s['name'] ?? s['provider'] ?? name).toString();
      final rawTitle =
          (s['title'] ?? s['description'] ?? s['label'] ?? 'Direct Stream')
              .toString();
      final extraBadge =
          (directUrl.isEmpty && infoHash.isNotEmpty) ? resolveBadge : null;
      final headers = <String, String>{};
      bool notWebReady = false;
      String hintFilename = '';
      final bHints = s['behaviorHints'];
      if (bHints is Map) {
        notWebReady = bHints['notWebReady'] == true;
        hintFilename = (bHints['filename'] ?? '').toString().trim();
        final pHeaders = bHints['proxyHeaders'];
        if (pHeaders is Map && pHeaders['request'] is Map) {
          for (final e in (pHeaders['request'] as Map).entries) {
            final k = e.key.toString().trim();
            final v = e.value.toString().trim();
            if (k.isNotEmpty && v.isNotEmpty) headers[k] = v;
          }
        }
      }
      final inlineSubs = extractInlineSubtitleLanguages(s['subtitles']);
      final combined = hintFilename.isNotEmpty
          ? '$rawName $rawTitle $hintFilename'
          : '$rawName $rawTitle';
      final sizeLabel = extractFileSizeLabel(rawTitle);
      final sizeBytesVal = parseFileSizeBytes(
        sizeLabel.isNotEmpty ? sizeLabel : rawTitle,
      );
      final seedersCount = extractSeedersCount(combined);
      final leechersCount = extractLeechersCount(combined);
      final trackerLabel = extractTrackerName(combined, fallback: name);
      final ageStr = extractAgeLabel(combined);
      final cachedDebrid = isCachedDebridText(
        combined,
        hasDirectHttp: directUrl.startsWith('http') &&
            (sourceCategory == 'RD' ||
                sourceCategory == 'TB' ||
                sourceCategory == 'AD' ||
                sourceCategory == 'PM'),
      );
      batch.add(
        FloxUnifiedStreamCandidate(
          providerName: name,
          addonName: rawName.replaceAll('\n', ' '),
          title: rawTitle.split('\n').first,
          description: rawTitle,
          filename: hintFilename,
          inlineSubtitles: inlineSubs,
          url: directUrl.isNotEmpty
              ? directUrl
              : 'magnet:?xt=urn:btih:$infoHash',
          infoHash: infoHash,
          fileIdx: fileIdx,
          sources: trackers,
          qualityBadges: {
            badge,
            ...extractQualityBadges(combined, extraBadge: extraBadge),
            if (notWebReady) 'NATIVE ONLY',
          }.toList(),
          fileSizeLabel: sizeLabel,
          sizeBytes: sizeBytesVal,
          seeders: seedersCount,
          leechers: leechersCount,
          trackerName: trackerLabel,
          ageLabel: ageStr,
          isCachedDebrid: cachedDebrid,
          sourceCategory: sourceCategory,
          httpHeaders: headers,
          notWebReady: notWebReady,
          score: scoreStreamCandidate(
            combined,
            isDirect: directUrl.startsWith('http'),
            notWebReady: notWebReady,
          ),
        ),
      );
    }
    return batch;
  }

  /// Active on-demand Debrid search & cache check for Real-Debrid and/or TorBox.
  /// Uses normalized IMDb ID (preferred) with TMDB ID + title/year fallback,
  /// merges results, and sorts via [sortUnifiedStreamCandidates] (`4K | EN Audio | EN Subtitles`).
  static Future<List<FloxUnifiedStreamCandidate>> searchDebridOnDemand({
    required String title,
    required String mediaType,
    String mediaId = '',
    String? imdbId,
    String? releaseYear,
    int? season,
    int? episode,
    required bool includeRealDebrid,
    required bool includeTorBox,
  }) async {
    if (!includeRealDebrid && !includeTorBox) return const [];
    await FloxProfileStorage.reloadConnectionsAndAddonsOnly();

    final normalizedType = normalizeMediaType(mediaType);
    final tmdbId = normalizeNumericTmdbId(mediaId);
    final validInputImdb =
        normalizeValidImdbId(imdbId) ?? normalizeValidImdbId(mediaId);
    final resolvedImdb = validInputImdb ??
        await resolveImdbId(
          mediaId: mediaId,
          title: title,
          mediaType: normalizedType,
          releaseYear: releaseYear,
          season: season,
          episode: episode,
        );
    final imdbTargetId = resolvedImdb != null
        ? (normalizedType == 'series'
            ? '$resolvedImdb:${season ?? 1}:${episode ?? 1}'
            : resolvedImdb)
        : null;

    final rdKey = includeRealDebrid
        ? FloxIptvIngestionService.stripBearerPrefix(
            FloxSettingsStore.connectionById('real_debrid').apiKey,
          )
        : '';
    final tbKey = includeTorBox
        ? FloxIptvIngestionService.stripBearerPrefix(
            FloxSettingsStore.connectionById('torbox').apiKey,
          )
        : '';

    final cleanTitle = title.trim();
    final yearClean = (releaseYear ?? '').trim();
    final torrentQuery = normalizedType == 'movie' &&
            yearClean.length == 4 &&
            !cleanTitle.contains(yearClean)
        ? '$cleanTitle $yearClean'
        : cleanTitle;

    final results = <FloxUnifiedStreamCandidate>[];
    final seenKeys = <String>{};

    void addBatch(List<FloxUnifiedStreamCandidate> batch) {
      for (final c in batch) {
        final u = c.url.trim().toLowerCase();
        final h = c.infoHash.trim().toLowerCase();
        final key = u.isNotEmpty
            ? 'u:$u'
            : (h.isNotEmpty ? 'h:$h' : 't:${c.providerName}:${c.title}');
        if (seenKeys.add(key)) {
          results.add(c);
        }
      }
    }

    final tasks = <Future<void>>[];

    // 1. Direct Cloud Library Checks (RD Cloud & TorBox Cloud)
    if (includeRealDebrid && rdKey.isNotEmpty) {
      tasks.add(() async {
        try {
          final headers = {'Authorization': 'Bearer $rdKey'};
          final res = await Future.wait([
            FloxIptvIngestionService.resilientGet(
              'https://api.real-debrid.com/rest/1.0/downloads?limit=50',
              extraHeaders: headers,
              retryOnAuthFailure: false,
              timeout: const Duration(seconds: 7),
            ),
            FloxIptvIngestionService.resilientGet(
              'https://api.real-debrid.com/rest/1.0/torrents?limit=50',
              extraHeaders: headers,
              retryOnAuthFailure: false,
              timeout: const Duration(seconds: 7),
            ),
          ]);
          final batch = <FloxUnifiedStreamCandidate>[];
          if (res[0].statusCode == 200) {
            final dec = jsonDecode(
              utf8.decode(res[0].bodyBytes, allowMalformed: true),
            );
            if (dec is List) {
              for (final d in dec) {
                if (d is! Map) continue;
                final fn = (d['filename'] ?? '').toString().trim();
                final dl = (d['download'] ?? '').toString().trim();
                if (fn.isEmpty || !dl.startsWith('http')) continue;
                if (!_matchesMediaNameAndEpisode(
                  fn,
                  title: title,
                  mediaType: normalizedType,
                  season: season,
                  episode: episode,
                )) {
                  continue;
                }
                final rawBytes =
                    double.tryParse(d['filesize']?.toString() ?? '') ?? 0;
                final sizeStr = formatFileSizeBytes(d['filesize']);
                batch.add(
                  FloxUnifiedStreamCandidate(
                    providerName: 'RD Cloud',
                    addonName: 'Real-Debrid Cloud',
                    title: fn,
                    description:
                        'Real-Debrid Cloud Download${sizeStr.isNotEmpty ? ' • $sizeStr' : ''}',
                    url: dl,
                    qualityBadges:
                        extractQualityBadges(fn, extraBadge: '[RD+]'),
                    fileSizeLabel: sizeStr,
                    sizeBytes: rawBytes > 0 ? rawBytes : parseFileSizeBytes(fn),
                    isCachedDebrid: true,
                    sourceCategory: 'RD',
                    httpHeaders: {
                      'User-Agent':
                          FloxIptvIngestionService.defaultStreamUserAgent,
                    },
                    score: scoreStreamCandidate('RD+ $fn', isDirect: true),
                  ),
                );
              }
            }
          }
          if (res[1].statusCode == 200) {
            final dec = jsonDecode(
              utf8.decode(res[1].bodyBytes, allowMalformed: true),
            );
            if (dec is List) {
              for (final t in dec) {
                if (t is! Map) continue;
                final status = (t['status'] ?? '').toString().toLowerCase();
                if (status != 'downloaded') continue;
                final fn = (t['filename'] ?? '').toString().trim();
                final ih = (t['hash'] ?? '').toString().trim();
                if (fn.isEmpty || ih.isEmpty) continue;
                if (!_matchesMediaNameAndEpisode(
                  fn,
                  title: title,
                  mediaType: normalizedType,
                  season: season,
                  episode: episode,
                )) {
                  continue;
                }
                final rawBytes =
                    double.tryParse(t['bytes']?.toString() ?? '') ?? 0;
                final sizeStr = formatFileSizeBytes(t['bytes']);
                batch.add(
                  FloxUnifiedStreamCandidate(
                    providerName: 'RD Cloud',
                    addonName: 'Real-Debrid Torrent',
                    title: fn,
                    description:
                        'Real-Debrid Cached Cloud${sizeStr.isNotEmpty ? ' • $sizeStr' : ''}',
                    url: 'magnet:?xt=urn:btih:$ih',
                    infoHash: ih,
                    qualityBadges:
                        extractQualityBadges(fn, extraBadge: '[RD+]'),
                    fileSizeLabel: sizeStr,
                    sizeBytes: rawBytes > 0 ? rawBytes : parseFileSizeBytes(fn),
                    isCachedDebrid: true,
                    sourceCategory: 'RD',
                    score: scoreStreamCandidate('RD+ $fn', isDirect: true),
                  ),
                );
              }
            }
          }
          addBatch(batch);
        } catch (_) {}
      }());
    }

    if (includeTorBox && tbKey.isNotEmpty) {
      tasks.add(() async {
        try {
          final headers = {
            'Authorization': 'Bearer $tbKey',
            'User-Agent': FloxIptvIngestionService.defaultBrowserUserAgent,
          };
          final res = await FloxIptvIngestionService.resilientGet(
            'https://api.torbox.app/v1/api/torrents/mylist',
            extraHeaders: headers,
            retryOnAuthFailure: false,
            timeout: const Duration(seconds: 7),
          );
          if (res.statusCode != 200) return;
          final dec = jsonDecode(
            utf8.decode(res.bodyBytes, allowMalformed: true),
          );
          final list = (dec is Map ? dec['data'] as List? : null) ?? const [];
          final batch = <FloxUnifiedStreamCandidate>[];
          for (final t in list) {
            if (t is! Map) continue;
            final name = (t['name'] ?? '').toString().trim();
            final ih = (t['hash'] ?? '').toString().trim();
            final torrentId = (t['id'] ?? '').toString().trim();
            final files = (t['files'] as List?) ?? const [];
            final firstMatchName = files
                    .whereType<Map>()
                    .map((f) => (f['short_name'] ?? f['name'] ?? '').toString())
                    .firstWhere(
                      (f) => _matchesMediaNameAndEpisode(
                        '$name $f',
                        title: title,
                        mediaType: normalizedType,
                        season: season,
                        episode: episode,
                      ),
                      orElse: () => '',
                    );
            final matched = firstMatchName.isNotEmpty ||
                _matchesMediaNameAndEpisode(
                  name,
                  title: title,
                  mediaType: normalizedType,
                  season: season,
                  episode: episode,
                );
            if (!matched) continue;
            final rawBytes = double.tryParse(t['size']?.toString() ?? '') ?? 0;
            final sizeStr = formatFileSizeBytes(t['size']);
            final displayFn = firstMatchName.isNotEmpty ? firstMatchName : name;
            final directDl = torrentId.isNotEmpty
                ? 'https://api.torbox.app/v1/api/torrents/requestdl?token=${Uri.encodeQueryComponent(tbKey)}&torrent_id=${Uri.encodeQueryComponent(torrentId)}'
                : '';
            batch.add(
              FloxUnifiedStreamCandidate(
                providerName: 'TorBox Cloud',
                addonName: 'TorBox Cloud',
                title: displayFn,
                description:
                    'TorBox Cached Cloud${sizeStr.isNotEmpty ? ' • $sizeStr' : ''}',
                url: directDl.isNotEmpty
                    ? directDl
                    : 'magnet:?xt=urn:btih:$ih',
                infoHash: ih,
                qualityBadges:
                    extractQualityBadges(displayFn, extraBadge: '[TB+]'),
                fileSizeLabel: sizeStr,
                sizeBytes:
                    rawBytes > 0 ? rawBytes : parseFileSizeBytes(displayFn),
                isCachedDebrid: true,
                sourceCategory: 'TB',
                score: scoreStreamCandidate('TB+ $displayFn', isDirect: true),
              ),
            );
          }
          addBatch(batch);
        } catch (_) {}
      }());
    }

    // 2. Debrid-injected Torrentio & Debrid-capable Stremio Addons
    final stremioTargets =
        <({String name, String url, String sourceCategory, String badge})>[];
    final seenStremioUrls = <String>{};

    if (imdbTargetId != null) {
      if (includeRealDebrid && rdKey.isNotEmpty) {
        final u =
            'https://torrentio.strem.fun/realdebrid=${Uri.encodeComponent(rdKey)}/stream/$normalizedType/$imdbTargetId.json';
        if (seenStremioUrls.add(u)) {
          stremioTargets.add((
            name: 'Torrentio (RD)',
            url: u,
            sourceCategory: 'RD',
            badge: '[RD+]',
          ));
        }
      }
      if (includeTorBox && tbKey.isNotEmpty) {
        final u =
            'https://torrentio.strem.fun/torbox=${Uri.encodeComponent(tbKey)}/stream/$normalizedType/$imdbTargetId.json';
        if (seenStremioUrls.add(u)) {
          stremioTargets.add((
            name: 'Torrentio (TB)',
            url: u,
            sourceCategory: 'TB',
            badge: '[TB+]',
          ));
        }
      }
    }

    for (final addon in [
      ...AddonsRegistry.sharedStremioAddons,
      ...AddonsRegistry.sharedTorrentEngines,
    ]) {
      if (!addon.isEnabled || !addon.providesStreams) continue;
      final normalizedRaw = FloxExtensionItem.normalizeAddonUrl(addon.url);
      if (!normalizedRaw.startsWith('http') ||
          normalizedRaw.contains('.example') ||
          isTorrentSearchEngineUrl(normalizedRaw) ||
          normalizedRaw.toLowerCase().endsWith('repo.json') ||
          normalizedRaw.toLowerCase().endsWith('cs.json')) {
        continue;
      }
      final targetId = addon.resolveStreamTargetId(
            mediaType: normalizedType,
            imdbId: resolvedImdb,
            tmdbId: tmdbId,
            season: season,
            episode: episode,
          ) ??
          imdbTargetId;
      if (targetId == null) continue;
      if (!addon.needsDebrid &&
          !normalizedRaw.toLowerCase().contains('torrentio') &&
          !normalizedRaw.toLowerCase().contains('comet') &&
          !normalizedRaw.toLowerCase().contains('mediafusion') &&
          !normalizedRaw.toLowerCase().contains('stremthru') &&
          !normalizedRaw.toLowerCase().contains('aiostreams')) {
        continue;
      }
      final preparedUrl = addon.needsDebrid
          ? injectDebridTokenIntoAddonUrl(normalizedRaw)
          : normalizedRaw;
      final epUrl = buildStremioResourceUrl(
        preparedUrl,
        resource: 'stream',
        mediaType: normalizedType,
        targetId: targetId,
      );
      if (epUrl.isEmpty || !seenStremioUrls.add(epUrl)) continue;
      final cat = (includeRealDebrid && rdKey.isNotEmpty)
          ? 'RD'
          : ((includeTorBox && tbKey.isNotEmpty) ? 'TB' : 'Stremio');
      final badge = cat == 'RD' ? '[RD+]' : (cat == 'TB' ? '[TB+]' : '[DEBRID]');
      stremioTargets.add((
        name: addon.name,
        url: epUrl,
        sourceCategory: cat,
        badge: badge,
      ));
    }

    final resolveBadge = _resolveExtraMagnetBadge(
      rdKey: rdKey,
      tbKey: tbKey,
      adKey: '',
      pmKey: '',
    );
    for (final ep in stremioTargets) {
      tasks.add(() async {
        try {
          final batch = await _fetchStremioEndpointCandidates(
            name: ep.name,
            url: ep.url,
            sourceCategory: ep.sourceCategory,
            badge: ep.badge,
            resolveBadge: resolveBadge,
          );
          addBatch(batch);
        } catch (_) {}
      }());
    }

    // 3. Title/Year Torrent Indexer Fallback + TorBox Instant-Cache Check
    if (torrentQuery.isNotEmpty) {
      final enabledEngines = [
        ...AddonsRegistry.sharedTorrentEngines,
        ...AddonsRegistry.sharedStremioAddons,
      ].where((a) {
        if (!a.isEnabled) return false;
        return isTorrentSearchEngineUrl(FloxExtensionItem.normalizeAddonUrl(a.url));
      }).toList();

      final enginesToQuery = enabledEngines.isNotEmpty
          ? enabledEngines
          : <FloxExtensionItem>[
              FloxExtensionItem(
                id: 'debrid-fallback-knaben',
                name: 'Knaben',
                version: 'v1.0.0',
                categoryLabel: 'Torrent Indexer',
                badges: const ['TORRENT'],
                description: 'Torrent Indexer',
                url: 'https://api.knaben.org/v1',
                sourceType: AddonSourceFilter.external,
                isInstalled: true,
                isEnabled: true,
              ),
              FloxExtensionItem(
                id: 'debrid-fallback-apibay',
                name: 'APIBay',
                version: 'v1.0.0',
                categoryLabel: 'Torrent Indexer',
                badges: const ['TORRENT'],
                description: 'Torrent Indexer',
                url: 'https://apibay.org/q.php',
                sourceType: AddonSourceFilter.external,
                isInstalled: true,
                isEnabled: true,
              ),
              FloxExtensionItem(
                id: 'debrid-fallback-therarbg',
                name: 'TheRARBG',
                version: 'v1.0.0',
                categoryLabel: 'Torrent Indexer',
                badges: const ['TORRENT'],
                description: 'Torrent Indexer',
                url: 'https://therarbg.to/get-posts/',
                sourceType: AddonSourceFilter.external,
                isInstalled: true,
                isEnabled: true,
              ),
            ];

      for (final engine in enginesToQuery) {
        tasks.add(() async {
          try {
            final hits = await _querySingleTorrentIndexer(
              engine: engine,
              torrentQuery: torrentQuery,
              rdKey: rdKey,
              tbKey: tbKey,
              adKey: '',
              pmKey: '',
            ).timeout(const Duration(seconds: 10));
            addBatch(hits);
          } catch (_) {}
        }());
      }
    }

    try {
      await Future.wait(tasks).timeout(const Duration(seconds: 12));
    } catch (_) {}

    sortUnifiedStreamCandidates(results);
    return results;
  }

  /// Displays FLOX's unified glassmorphic TV multi-source stream picker combining
  /// enabled Debrid, Stremio, CloudStream, Torrent, and External providers.
  static Future<FloxResolvedPlayback?> showUnifiedMultiSourcePicker(
    BuildContext context, {
    required String title,
    required String mediaType,
    String mediaId = '',
    String? imdbId,
    int? season,
    int? episode,
  }) async {
    final streamsNotifier = ValueNotifier<List<FloxUnifiedStreamCandidate>>(
      const [],
    );
    final loadingNotifier = ValueNotifier<bool>(true);
    bool disposed = false;

    unawaited(
      discoverUnifiedMultiSourceStreams(
        title: title,
        mediaType: mediaType,
        mediaId: mediaId,
        imdbId: imdbId,
        season: season,
        episode: episode,
        onProgress: (partial) {
          if (!disposed) streamsNotifier.value = partial;
        },
      ).then((finalList) {
        if (!disposed) {
          streamsNotifier.value = finalList;
          loadingNotifier.value = false;
        }
      }).catchError((_) {
        if (!disposed) loadingNotifier.value = false;
      }),
    );

    final picked = await showFloxDialogWithFocusRestore<FloxUnifiedStreamCandidate>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => PopScope(
        canPop: true,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
              Navigator.pop(ctx);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Center(
            child: Material(
              color: Colors.transparent,
              child: FocusTraversalGroup(
                policy: OrderedTraversalPolicy(),
                child: Container(
                  width: 580,
                  constraints: const BoxConstraints(maxHeight: 540),
                  padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
                  decoration: BoxDecoration(
                    color: _surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: _accent.withValues(alpha: 0.45),
                      width: 1.4,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0xD0000000),
                        blurRadius: 34,
                        spreadRadius: 6,
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: _accent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.layers_rounded,
                              color: _accent,
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'More Sources (Addons / Debrid)',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: FloxTypography.sectionHeaderSize,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  '$title • Debrid, Stremio, CloudStream, Torrent & External',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.62),
                                    fontSize: FloxTypography.subtitleSize,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          ValueListenableBuilder<bool>(
                            valueListenable: loadingNotifier,
                            builder: (_, loading, _) => loading
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: _accent,
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Flexible(
                        child: AnimatedBuilder(
                          animation: Listenable.merge([
                            streamsNotifier,
                            loadingNotifier,
                          ]),
                          builder: (ctx2, _) {
                            final list = streamsNotifier.value;
                            final isLoading = loadingNotifier.value;
                            if (list.isEmpty) {
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 28),
                                child: Center(
                                  child: isLoading
                                      ? const Text(
                                          'Querying Debrid, Stremio, CloudStream, Torrent & External providers...',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: Colors.white70,
                                            fontSize: FloxTypography.bodyTitleSize,
                                          ),
                                        )
                                      : Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Text(
                                              'No streams returned by enabled providers.',
                                              style: TextStyle(
                                                color: Colors.white70,
                                                fontSize:
                                                    FloxTypography.bodyTitleSize,
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            Container(
                                              constraints: const BoxConstraints(maxWidth: 440),
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 14,
                                                vertical: 10,
                                              ),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF0E1420),
                                                borderRadius: BorderRadius.circular(10),
                                                border: Border.all(
                                                  color: const Color(0xFF38BDF8)
                                                      .withValues(alpha: 0.35),
                                                ),
                                              ),
                                              child: const Text(
                                                'Tip: Install a Stremio addon that carries Indian streams in Settings → Addons & Extensions. Connecting Real-Debrid or TorBox can also make uncached titles playable.',
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  color: Color(0xFFCBD5E1),
                                                  fontSize: 12.5,
                                                  height: 1.4,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(height: 12),
                                            ElevatedButton.icon(
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: _accent,
                                                foregroundColor: _bg,
                                              ),
                                              onPressed: () => Navigator.pop(
                                                ctx,
                                                const FloxUnifiedStreamCandidate(
                                                  providerName: 'Debrid Fallback',
                                                  addonName: 'Debrid Discovery',
                                                  title: 'Search Debrid (RD / TB / AD / PM)',
                                                  description:
                                                      'Choose Real-Debrid, TorBox, AllDebrid, or Premiumize',
                                                  url: '__debrid_fallback__',
                                                ),
                                              ),
                                              icon: const Icon(Icons.bolt_rounded),
                                              label: const Text(
                                                'Choose Debrid Provider',
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                ),
                              );
                            }
                            return ListView.separated(
                              shrinkWrap: true,
                              itemCount: list.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (_, idx) {
                                final item = list[idx];
                                return _ProviderChoiceRow(
                                  autofocus: idx == 0,
                                  label: item.title,
                                  badgeText:
                                      '${item.providerName} • ${item.qualityBadges.take(2).join(' ')}',
                                  isActive: !item.needsDebridResolution,
                                  onTap: () => Navigator.pop(ctx, item),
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
            ),
          ),
        ),
      ),
    );

    disposed = true;
    streamsNotifier.dispose();
    loadingNotifier.dispose();

    if (picked == null || !context.mounted) return null;
    if (picked.url == '__debrid_fallback__' || picked.needsDebridResolution) {
      final hashOrMagnet = picked.url == '__debrid_fallback__'
          ? null
          : (picked.url.startsWith('magnet:') ? picked.url : picked.infoHash);
      final resolved = await discoverAndResolveDebridStream(
        context,
        title: title,
        mediaType: mediaType,
        mediaId: mediaId,
        imdbId: imdbId,
        season: season,
        episode: episode,
        initialMagnetOrHash: hashOrMagnet,
        initialFileIdx: picked.fileIdx,
      );
      if (resolved == null) return null;
      return FloxResolvedPlayback(
        url: resolved.url,
        providerId: resolved.providerId,
        providerLabel: '${picked.providerName} (${resolved.providerLabel})',
        title: picked.title,
        headers: {...picked.httpHeaders, ...resolved.headers},
        subtitles: picked.subtitles,
      );
    }

    final streamUa =
        FloxIptvIngestionService.buildRequestHeaders()['User-Agent'] ??
            FloxIptvIngestionService.defaultStreamUserAgent;
    return FloxResolvedPlayback(
      url: picked.url,
      providerId: picked.providerName.toLowerCase(),
      providerLabel: picked.providerName,
      title: picked.title,
      headers: {'User-Agent': streamUa, ...picked.httpHeaders},
      subtitles: picked.subtitles,
    );
  }

  static const Duration _communityCacheTtl = Duration(hours: 6);

  static String _communityCacheKey(FloxAddonManageCategory category) =>
      'flox_community_catalog_v1_${category.name}';

  static List<FloxExtensionItem> curatedExternalCommunityAddons() => [
        FloxExtensionItem(
          id: 'ext-umax-streams',
          name: 'Umax | External Streams',
          version: 'v1.0.0',
          categoryLabel: 'External Direct HTTP & Multi-Server Streams',
          badges: ['STREAMS', 'EXTERNAL'],
          description:
              'External Umax movie & series direct stream provider (Stremio manifest compatible).',
          url: 'https://umax.strem.fun/manifest.json',
          sourceType: AddonSourceFilter.external,
          needsDebrid: false,
          isInstalled: false,
          isEnabled: false,
          resources: ['stream'],
          types: ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'ext-flixstreams',
          name: 'FlixStreams | External HLS',
          version: 'v1.0.0',
          categoryLabel: 'External Direct HTTP / HLS Streams',
          badges: ['STREAMS', 'EXTERNAL'],
          description:
              'External FlixStreams direct HTTP/HLS stream resolver for movies and TV episodes.',
          url: 'https://flixstreams.strem.fun/manifest.json',
          sourceType: AddonSourceFilter.external,
          needsDebrid: false,
          isInstalled: false,
          isEnabled: false,
          resources: ['stream'],
          types: ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'ext-easynews-plus',
          name: 'EasyNews++ | External Usenet',
          version: 'v2.0.0',
          categoryLabel: 'External EasyNews Usenet Direct Streams',
          badges: ['STREAMS', 'USENET', 'EXTERNAL'],
          description:
              'Direct Usenet HTTP streaming via EasyNews++. Generate a configured manifest URL with your EasyNews login or save EasyNews credentials in Settings > Connections.',
          url: 'https://en.pantelx.com/manifest.json',
          sourceType: AddonSourceFilter.external,
          needsDebrid: false,
          isInstalled: false,
          isEnabled: false,
          resources: ['stream'],
          types: ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'ext-aiostreams-elfhosted',
          name: 'AIOStreams | ElfHosted',
          version: 'v2.14.0',
          categoryLabel: 'External Aggregator • Debrid & Usenet',
          badges: ['STREAMS', 'DEBRID'],
          description:
              'All-in-one external aggregator unifying Debrid, Usenet, and codec filters.',
          url: 'https://aiostreams.elfhosted.com/manifest.json',
          sourceType: AddonSourceFilter.external,
          needsDebrid: true,
          isInstalled: false,
          isEnabled: false,
          resources: ['stream'],
          types: ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'ext-stremthru-elfhosted',
          name: 'StremThru Store | ElfHosted',
          version: 'v0.75.0',
          categoryLabel: 'External Debrid & WebDAV Bridge',
          badges: ['STREAMS', 'CATALOG', 'DEBRID'],
          description:
              'External Debrid cloud & WebDAV media resolver for Real-Debrid & TorBox.',
          url: 'https://stremthru.elfhosted.com/stremio/store/manifest.json',
          sourceType: AddonSourceFilter.external,
          needsDebrid: true,
          isInstalled: false,
          isEnabled: false,
          resources: ['catalog', 'stream'],
          types: ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'ext-peerflix-rd',
          name: 'Peerflix | Debrid Resolver',
          version: 'v1.1.0',
          categoryLabel: 'External P2P & Debrid Streams',
          badges: ['STREAMS', 'DEBRID'],
          description:
              'External multi-language torrent & cached Debrid resolver.',
          url: 'https://peerflix-addon.onrender.com/manifest.json',
          sourceType: AddonSourceFilter.external,
          needsDebrid: true,
          isInstalled: false,
          isEnabled: false,
          resources: ['stream'],
          types: ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'ext-mediafusion-external',
          name: 'MediaFusion | External Debrid',
          version: 'v4.3.0',
          categoryLabel: 'External Sports, Regional & 4K Debrid',
          badges: ['STREAMS', 'CATALOG', 'DEBRID'],
          description:
              'External universal sports, regional cinema, and Debrid cache resolver.',
          url: 'https://mediafusion.elfhosted.com/manifest.json',
          sourceType: AddonSourceFilter.external,
          needsDebrid: true,
          isInstalled: false,
          isEnabled: false,
          resources: ['catalog', 'stream'],
          types: ['movie', 'series', 'tv'],
        ),
        FloxExtensionItem(
          id: 'ext-usenetstreamer',
          name: 'UsenetStreamer | External NZB',
          version: 'v1.2.0',
          categoryLabel: 'External Usenet & TorBox',
          badges: ['STREAMS', 'DEBRID'],
          description:
              'External Usenet/NZB resolver compatible with TorBox Pro & Easynews.',
          url: 'https://usenetstreamer.elfhosted.com/manifest.json',
          sourceType: AddonSourceFilter.external,
          needsDebrid: true,
          isInstalled: false,
          isEnabled: false,
          resources: ['stream'],
          types: ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'ext-nuvio-streams',
          name: 'Nuvio Streams | ElfHosted',
          version: 'v1.0.0',
          categoryLabel: 'External HTTP & HLS Streams',
          badges: ['STREAMS'],
          description:
              'External direct HTTP/HLS stream provider without torrent requirements.',
          url: 'https://nuviostreams.hayd.uk/manifest.json',
          sourceType: AddonSourceFilter.external,
          needsDebrid: false,
          isInstalled: false,
          isEnabled: false,
          resources: ['stream'],
          types: ['movie', 'series'],
        ),
      ];

  /// Attaches the user's configured Real-Debrid / TorBox / AllDebrid / Premiumize
  /// token to compatible Debrid Stremio manifest URLs when present.
  static String injectDebridTokenIntoAddonUrl(String rawUrl) {
    final normalized = FloxExtensionItem.normalizeAddonUrl(rawUrl).trim();
    final configured = FloxSettingsStore.configuredDebridConnections;
    if (configured.isEmpty) {
      return normalized;
    }
    final lower = normalized.toLowerCase();
    // Do not double-inject if a Debrid config segment is already present in the URL.
    if (lower.contains('realdebrid=') ||
        lower.contains('torbox=') ||
        lower.contains('alldebrid=') ||
        lower.contains('premiumize=')) {
      return normalized;
    }

    final activeDebrid = FloxSettingsStore.activeDebrid ?? configured.first;
    final cleanKey = FloxIptvIngestionService.stripBearerPrefix(activeDebrid.apiKey);
    if (cleanKey.isEmpty) return normalized;
    final key = Uri.encodeComponent(cleanKey);
    final paramName = switch (activeDebrid.id) {
      'real_debrid' => 'realdebrid',
      'torbox' => 'torbox',
      'alldebrid' => 'alldebrid',
      _ => 'premiumize',
    };
    if (lower.contains('torrentio.strem.fun/manifest.json')) {
      return normalized.replaceFirst(
        '/manifest.json',
        '/$paramName=$key/manifest.json',
      );
    }
    if (lower.contains('knightcrawler.elfhosted.com/manifest.json')) {
      return normalized.replaceFirst(
        '/manifest.json',
        '/$paramName=$key/manifest.json',
      );
    }
    return normalized;
  }

  static List<FloxExtensionItem> _targetListForCategory(
    FloxAddonManageCategory category,
  ) {
    return switch (category) {
      FloxAddonManageCategory.stremioAddons => AddonsRegistry.sharedStremioAddons,
      FloxAddonManageCategory.external => AddonsRegistry.sharedStremioAddons,
      FloxAddonManageCategory.cloudStreamRepos =>
        AddonsRegistry.sharedCloudStreamRepos,
      FloxAddonManageCategory.torrent => AddonsRegistry.sharedTorrentEngines,
    };
  }

  static String _canonicalAddonUrlKey(String url) {
    var clean = FloxExtensionItem.normalizeAddonUrl(url).trim().toLowerCase();
    while (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    return clean;
  }

  static void _mergeDiscoveredIntoRegistry(
    FloxAddonManageCategory category,
    List<FloxExtensionItem> items,
  ) {
    final target = _targetListForCategory(category);
    final existingUrls = target.map((e) => _canonicalAddonUrlKey(e.url)).toSet();
    final existingIds = target.map((e) => e.id.toLowerCase()).toSet();

    for (final item in items) {
      final key = _canonicalAddonUrlKey(item.url);
      if (key.isEmpty) continue;
      if (existingUrls.contains(key)) {
        final idx = target.indexWhere((e) => _canonicalAddonUrlKey(e.url) == key);
        if (idx >= 0) {
          final current = target[idx];
          if (item.version.isNotEmpty && current.version != item.version) {
            current.version = item.version;
          }
          if (item.description.isNotEmpty && current.description.isEmpty) {
            current.description = item.description;
          }
          if (current.resources.isEmpty && item.resources.isNotEmpty) {
            current.resources = List<String>.from(item.resources);
          }
          if (current.types.isEmpty && item.types.isNotEmpty) {
            current.types = List<String>.from(item.types);
          }
        }
        continue;
      }
      if (existingIds.contains(item.id.toLowerCase())) continue;
      target.add(item);
      existingUrls.add(key);
      existingIds.add(item.id.toLowerCase());
    }
    AddonsRegistry.notifyChanged();
  }

  /// Auto-fetches and locally caches live community catalogs for [category].
  /// Returns curated/cached items immediately when offline or unreachable.
  static Future<List<FloxExtensionItem>> fetchCommunityCatalogForCategory(
    FloxAddonManageCategory category, {
    bool forceRefresh = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final cacheKey = _communityCacheKey(category);
    final tsKey = '${cacheKey}_ts';

    if (!forceRefresh) {
      final cachedRaw = prefs.getString(cacheKey);
      final cachedTs = prefs.getInt(tsKey) ?? 0;
      final age = DateTime.now().millisecondsSinceEpoch - cachedTs;
      if (cachedRaw != null &&
          cachedRaw.isNotEmpty &&
          age < _communityCacheTtl.inMilliseconds) {
        try {
          final decoded = jsonDecode(cachedRaw);
          if (decoded is List) {
            final parsed = decoded
                .whereType<Map>()
                .map(
                  (e) => FloxExtensionItem.fromJson(
                    Map<String, dynamic>.from(e),
                  ),
                )
                .toList();
            if (parsed.isNotEmpty) {
              _mergeDiscoveredIntoRegistry(category, parsed);
              return parsed;
            }
          }
        } catch (_) {}
      }
    }

    final discovered = <FloxExtensionItem>[];
    final seenUrls = <String>{};

    void addCandidate(FloxExtensionItem item) {
      final key = _canonicalAddonUrlKey(item.url);
      if (key.isEmpty || !seenUrls.add(key)) return;
      discovered.add(item);
    }

    if (category == FloxAddonManageCategory.stremioAddons) {
      for (final def in AddonsRegistry.defaultStremioAddons()) {
        addCandidate(def);
      }
      final catalogEndpoints = <String>[
        'https://raw.githubusercontent.com/Stremio-Community/stremio-addons-list/main/catalog.json',
        'https://stremio-addons.net/api/addon_catalog',
      ];
      for (final endpoint in catalogEndpoints) {
        try {
          final res = await FloxIptvIngestionService.resilientGet(
            endpoint,
            timeout: const Duration(seconds: 7),
          );
          if (res.statusCode != 200) continue;
          final decoded = jsonDecode(
            utf8.decode(res.bodyBytes, allowMalformed: true),
          );
          final list = decoded is List
              ? decoded
              : (decoded is Map
                  ? ((decoded['addons'] ?? decoded['data'] ?? decoded['items'])
                          as List? ??
                      const [])
                  : const []);
          for (final raw in list) {
            if (raw is! Map) continue;
            final rawMap = Map<String, dynamic>.from(raw);
            final manifest = rawMap['manifest'] is Map
                ? Map<String, dynamic>.from(rawMap['manifest'] as Map)
                : rawMap;
            final transportUrl = FloxExtensionItem.normalizeAddonUrl(
              (rawMap['transportUrl'] ??
                      rawMap['manifestUrl'] ??
                      rawMap['url'] ??
                      '')
                  .toString(),
            );
            if (!transportUrl.startsWith('http')) continue;
            final meta = FloxExtensionItem.parseStremioManifestMetadata(
              manifest,
              fallbackId: 'stremio_${transportUrl.hashCode.abs()}',
              fallbackName: 'Community Stremio Addon',
              fallbackDescription: 'Community Stremio addon ($transportUrl)',
            );
            final lowerDesc = meta.description.toLowerCase();
            final needsDebrid = lowerDesc.contains('debrid') ||
                lowerDesc.contains('torrent') ||
                meta.badges.contains('STREAMS');
            addCandidate(
              FloxExtensionItem(
                id: meta.id,
                name: meta.name,
                version: meta.version,
                categoryLabel: meta.types.isNotEmpty
                    ? meta.types.take(3).map((t) => t.toUpperCase()).join(' • ')
                    : 'Stremio Community',
                badges: meta.badges,
                description: meta.description,
                url: transportUrl,
                sourceType: AddonSourceFilter.community,
                needsDebrid: needsDebrid,
                resources: meta.resources,
                types: meta.types,
                idPrefixes: meta.idPrefixes,
                isInstalled: false,
                isEnabled: false,
              ),
            );
          }
          if (discovered.length > AddonsRegistry.defaultStremioAddons().length) {
            break;
          }
        } catch (_) {}
      }
    } else if (category == FloxAddonManageCategory.cloudStreamRepos) {
      for (final def in AddonsRegistry.defaultCloudStreamRepos()) {
        addCandidate(def);
      }
      const repoEndpoints = <String>[
        'https://raw.githubusercontent.com/recloudstream/cs-repos/master/repos-db.json',
      ];
      for (final endpoint in repoEndpoints) {
        try {
          final res = await FloxIptvIngestionService.resilientGet(
            endpoint,
            timeout: const Duration(seconds: 7),
          );
          if (res.statusCode != 200) continue;
          final decoded = jsonDecode(
            utf8.decode(res.bodyBytes, allowMalformed: true),
          );
          if (decoded is List) {
            for (final entry in decoded) {
              final repoUrl = entry is String
                  ? entry.trim()
                  : (entry is Map ? (entry['url'] ?? '').toString().trim() : '');
              if (!repoUrl.startsWith('http')) continue;
              final parsed = Uri.tryParse(repoUrl);
              final segs = parsed?.pathSegments ?? const <String>[];
              final label = segs.length >= 2
                  ? '${segs[0]} / ${segs[1]}'
                  : (parsed?.host ?? 'CloudStream Repo');
              final nameFromMap = entry is Map
                  ? (entry['name'] ?? '').toString().trim()
                  : '';
              final descFromMap = entry is Map
                  ? (entry['description'] ?? '').toString().trim()
                  : '';
              addCandidate(
                FloxExtensionItem(
                  id: 'cs_${repoUrl.hashCode.abs()}',
                  name: nameFromMap.isNotEmpty ? nameFromMap : label,
                  version: 'v1.0.0',
                  categoryLabel: 'CloudStream Community Repo',
                  badges: const ['CATALOG', 'STREAMS'],
                  description: descFromMap.isNotEmpty
                      ? descFromMap
                      : 'CloudStream repository directory ($repoUrl)',
                  url: repoUrl,
                  sourceType: AddonSourceFilter.community,
                  resources: const ['catalog', 'stream'],
                  types: const ['movie', 'series'],
                  isInstalled: false,
                  isEnabled: false,
                ),
              );
            }
          }
        } catch (_) {}
      }
    } else if (category == FloxAddonManageCategory.torrent) {
      for (final def in AddonsRegistry.defaultTorrentEngines()) {
        addCandidate(def);
      }
      // Refresh live manifest metadata for torrent Stremio endpoints in parallel.
      await Future.wait(
        discovered
            .where((e) => e.url.contains('manifest.json'))
            .map((engine) async {
          try {
            final res = await FloxIptvIngestionService.resilientGet(
              engine.url,
              timeout: const Duration(seconds: 5),
            );
            if (res.statusCode != 200) return;
            final dec = jsonDecode(
              utf8.decode(res.bodyBytes, allowMalformed: true),
            );
            if (dec is Map<String, dynamic>) {
              final meta = FloxExtensionItem.parseStremioManifestMetadata(
                dec,
                fallbackId: engine.id,
                fallbackName: engine.name,
                fallbackVersion: engine.version,
                fallbackDescription: engine.description,
              );
              engine.version = meta.version;
              if (meta.description.isNotEmpty) {
                engine.description = meta.description;
              }
              engine.resources = meta.resources;
              engine.types = meta.types;
              engine.idPrefixes = meta.idPrefixes;
            }
          } catch (_) {}
        }),
      );
    } else {
      for (final ext in curatedExternalCommunityAddons()) {
        addCandidate(ext);
      }
      await Future.wait(
        discovered
            .where((e) => e.url.contains('manifest.json'))
            .map((ext) async {
          try {
            final res = await FloxIptvIngestionService.resilientGet(
              ext.url,
              timeout: const Duration(seconds: 5),
            );
            if (res.statusCode != 200) return;
            final dec = jsonDecode(
              utf8.decode(res.bodyBytes, allowMalformed: true),
            );
            if (dec is Map<String, dynamic>) {
              final meta = FloxExtensionItem.parseStremioManifestMetadata(
                dec,
                fallbackId: ext.id,
                fallbackName: ext.name,
                fallbackVersion: ext.version,
                fallbackDescription: ext.description,
              );
              ext.version = meta.version;
              if (meta.description.isNotEmpty) {
                ext.description = meta.description;
              }
              ext.resources = meta.resources;
              ext.types = meta.types;
              ext.idPrefixes = meta.idPrefixes;
            }
          } catch (_) {}
        }),
      );
    }

    _mergeDiscoveredIntoRegistry(category, discovered);
    try {
      await prefs.setString(
        cacheKey,
        jsonEncode(discovered.map((e) => e.toJson()).toList()),
      );
      await prefs.setInt(tsKey, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}

    return discovered;
  }

  /// Fetches live manifest/repo metadata for [item], auto-attaches active Debrid
  /// credentials when compatible, marks it installed+enabled, and persists it.
  static Future<FloxExtensionItem> installAddonWithManifestFetch(
    FloxExtensionItem item, {
    FloxAddonManageCategory? category,
    bool saveImmediately = true,
  }) async {
    final normalizedUrl = item.needsDebrid
        ? injectDebridTokenIntoAddonUrl(item.url)
        : FloxExtensionItem.normalizeAddonUrl(item.url);

    String nextVersion = item.version;
    String nextDesc = item.description;
    List<String> nextBadges = List<String>.from(item.badges);
    List<String> nextResources = List<String>.from(item.resources);
    List<String> nextTypes = List<String>.from(item.types);
    List<String> nextPrefixes = List<String>.from(item.idPrefixes);
    List<String> nextPlugins = List<String>.from(item.pluginNames);

    if (normalizedUrl.startsWith('http')) {
      final lower = normalizedUrl.toLowerCase();
      if (lower.endsWith('repo.json') || lower.endsWith('cs.json')) {
        try {
          final plugins =
              await FloxQrImportService.fetchCloudStreamPluginsFromRepo(
            normalizedUrl,
          ).timeout(const Duration(seconds: 7));
          if (plugins.isNotEmpty) {
            nextPlugins = plugins;
            if (nextDesc.trim().isEmpty ||
                nextDesc.contains('CloudStream repository directory')) {
              nextDesc =
                  '${plugins.length} plugins: ${plugins.take(4).join(', ')}';
            }
          }
        } catch (_) {}
      } else if (lower.contains('manifest.json')) {
        try {
          final res = await FloxIptvIngestionService.resilientGet(
            normalizedUrl,
            timeout: const Duration(seconds: 7),
          );
          if (res.statusCode == 200) {
            final decoded = jsonDecode(
              utf8.decode(res.bodyBytes, allowMalformed: true),
            );
            if (decoded is Map<String, dynamic>) {
              final meta = FloxExtensionItem.parseStremioManifestMetadata(
                decoded,
                fallbackId: item.id,
                fallbackName: item.name,
                fallbackVersion: item.version,
                fallbackDescription: item.description,
              );
              nextVersion = meta.version;
              if (meta.description.isNotEmpty) nextDesc = meta.description;
              if (meta.badges.isNotEmpty) nextBadges = meta.badges;
              if (meta.resources.isNotEmpty) nextResources = meta.resources;
              if (meta.types.isNotEmpty) nextTypes = meta.types;
              if (meta.idPrefixes.isNotEmpty) nextPrefixes = meta.idPrefixes;
            }
          }
        } catch (_) {}
      }
    }

    final updated = FloxExtensionItem(
      id: item.id,
      name: item.name,
      version: nextVersion,
      categoryLabel: item.categoryLabel,
      badges: nextBadges,
      description: nextDesc,
      url: normalizedUrl,
      sourceType: category == FloxAddonManageCategory.external
          ? AddonSourceFilter.external
          : item.sourceType,
      needsDebrid: item.needsDebrid,
      isInstalled: true,
      isEnabled: true,
      pluginNames: nextPlugins,
      resources: nextResources,
      types: nextTypes,
      idPrefixes: nextPrefixes,
    );

    final targetList = category != null
        ? _targetListForCategory(category)
        : (AddonsRegistry.sharedCloudStreamRepos.contains(item)
            ? AddonsRegistry.sharedCloudStreamRepos
            : (AddonsRegistry.sharedTorrentEngines.contains(item)
                ? AddonsRegistry.sharedTorrentEngines
                : AddonsRegistry.sharedStremioAddons));
    final idx = targetList.indexWhere(
      (e) =>
          identical(e, item) ||
          e.id == item.id ||
          _canonicalAddonUrlKey(e.url) == _canonicalAddonUrlKey(item.url),
    );
    if (idx >= 0) {
      targetList[idx] = updated;
    } else {
      targetList.add(updated);
    }

    AddonsRegistry.notifyChanged();
    if (saveImmediately) {
      await FloxProfileStorage.saveAddons();
    }
    return updated;
  }

  /// Installs and enables all [items] in parallel chunks while reporting progress.
  static Future<int> batchInstallAddons(
    List<FloxExtensionItem> items, {
    FloxAddonManageCategory? category,
    void Function(int completed, int total)? onProgress,
  }) async {
    if (items.isEmpty) return 0;
    final total = items.length;
    int completed = 0;
    const chunkSize = 5;
    for (int i = 0; i < items.length; i += chunkSize) {
      final chunk = items.sublist(
        i,
        (i + chunkSize) > items.length ? items.length : (i + chunkSize),
      );
      await Future.wait(
        chunk.map((item) async {
          try {
            await installAddonWithManifestFetch(
              item,
              category: category,
              saveImmediately: false,
            );
          } catch (_) {
            item.isInstalled = true;
            item.isEnabled = true;
          } finally {
            completed++;
            onProgress?.call(completed, total);
          }
        }),
      );
    }
    await FloxProfileStorage.saveAddons();
    AddonsRegistry.notifyChanged();
    return completed;
  }

  /// Exports all installed & configured addons cleanly as formatted JSON.
  static String exportAddonsBackupJson() {
    final payload = {
      'app': 'FLOX',
      'schemaVersion': 2,
      'exportedAt': DateTime.now().toIso8601String(),
      'metaCoreProvider': FloxExtendedSettingsStore.metaCoreProvider,
      'stremioAddons': AddonsRegistry.sharedStremioAddons
          .where((a) => a.isInstalled || a.sourceType == AddonSourceFilter.external)
          .map((a) => a.toJson())
          .toList(),
      'torrentEngines': AddonsRegistry.sharedTorrentEngines
          .where((a) => a.isInstalled)
          .map((a) => a.toJson())
          .toList(),
      'cloudStreamRepos': AddonsRegistry.sharedCloudStreamRepos
          .where((a) => a.isInstalled)
          .map((a) => a.toJson())
          .toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Imports addons from a FLOX JSON backup (or raw Stremio catalog/array) and saves them.
  static Future<int> importAddonsBackupJson(String rawJson) async {
    final decoded = jsonDecode(rawJson.trim());
    int imported = 0;

    void mergeItems(
      List<FloxExtensionItem> target,
      List<dynamic> list, {
      AddonSourceFilter? overrideSource,
    }) {
      final seenUrls = target.map((e) => _canonicalAddonUrlKey(e.url)).toSet();
      final seenIds = target.map((e) => e.id.toLowerCase()).toSet();
      for (final raw in list) {
        if (raw is! Map) continue;
        final map = Map<String, dynamic>.from(raw);
        final item = map.containsKey('manifest') || map.containsKey('transportUrl')
            ? () {
                final manifest = map['manifest'] is Map
                    ? Map<String, dynamic>.from(map['manifest'] as Map)
                    : map;
                final transportUrl = FloxExtensionItem.normalizeAddonUrl(
                  (map['transportUrl'] ?? map['url'] ?? '').toString(),
                );
                final meta = FloxExtensionItem.parseStremioManifestMetadata(
                  manifest,
                  fallbackId: 'imp_${transportUrl.hashCode.abs()}',
                  fallbackName: 'Imported Addon',
                );
                return FloxExtensionItem(
                  id: meta.id,
                  name: meta.name,
                  version: meta.version,
                  categoryLabel: 'Imported',
                  badges: meta.badges,
                  description: meta.description,
                  url: transportUrl,
                  sourceType: overrideSource ?? AddonSourceFilter.external,
                  needsDebrid: meta.badges.contains('STREAMS'),
                  isInstalled: true,
                  isEnabled: true,
                  resources: meta.resources,
                  types: meta.types,
                  idPrefixes: meta.idPrefixes,
                );
              }()
            : FloxExtensionItem.fromJson(map);

        item.isInstalled = true;
        final urlKey = _canonicalAddonUrlKey(item.url);
        if (urlKey.isEmpty) continue;
        final existingIdx = target.indexWhere(
          (e) =>
              _canonicalAddonUrlKey(e.url) == urlKey ||
              (item.id.isNotEmpty && seenIds.contains(item.id.toLowerCase()) && e.id == item.id),
        );
        if (existingIdx >= 0) {
          target[existingIdx].isInstalled = true;
          target[existingIdx].isEnabled = item.isEnabled;
          imported++;
        } else if (seenUrls.add(urlKey)) {
          target.add(item);
          seenIds.add(item.id.toLowerCase());
          imported++;
        }
      }
    }

    if (decoded is Map) {
      final metaProv = (decoded['metaCoreProvider'] ?? '').toString().trim();
      if (metaProv.isNotEmpty) {
        FloxExtendedSettingsStore.metaCoreProvider = metaProv;
        await FloxProfileStorage.saveExtendedSettings();
      }
      if (decoded['stremioAddons'] is List) {
        mergeItems(
          AddonsRegistry.sharedStremioAddons,
          decoded['stremioAddons'] as List,
        );
      }
      if (decoded['torrentEngines'] is List) {
        mergeItems(
          AddonsRegistry.sharedTorrentEngines,
          decoded['torrentEngines'] as List,
        );
      }
      if (decoded['cloudStreamRepos'] is List) {
        mergeItems(
          AddonsRegistry.sharedCloudStreamRepos,
          decoded['cloudStreamRepos'] as List,
        );
      }
      if (decoded['addons'] is List) {
        mergeItems(
          AddonsRegistry.sharedStremioAddons,
          decoded['addons'] as List,
          overrideSource: AddonSourceFilter.community,
        );
      }
    } else if (decoded is List) {
      mergeItems(
        AddonsRegistry.sharedStremioAddons,
        decoded,
        overrideSource: AddonSourceFilter.community,
      );
    }

    if (imported > 0) {
      AddonsRegistry.notifyChanged();
      await FloxProfileStorage.saveAddons();
    }
    return imported;
  }
}

enum FloxAddonManageCategory {
  stremioAddons,
  cloudStreamRepos,
  torrent,
  external,
}

class _ProviderChoiceRow extends StatelessWidget {
  final FocusNode? focusNode;
  final bool autofocus;
  final String label;
  final String badgeText;
  final bool isActive;
  final VoidCallback onTap;

  const _ProviderChoiceRow({
    this.focusNode,
    required this.autofocus,
    required this.label,
    required this.badgeText,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: focusNode,
      autofocus: autofocus,
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      builder: (_, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          color: focused
              ? FloxPlaybackProviderService._focusFill
              : const Color(0xFF1A2030),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: focused
                ? FloxPlaybackProviderService._accent
                : Colors.white12,
            width: focused ? 2.0 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.bodyTitleSize,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: isActive
                    ? const Color(0xFF34D399).withValues(alpha: 0.14)
                    : Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                badgeText,
                style: TextStyle(
                  color: isActive ? const Color(0xFF34D399) : Colors.white54,
                  fontSize: FloxTypography.badgeSize,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: focused
                  ? FloxPlaybackProviderService._accent
                  : Colors.white54,
            ),
          ],
        ),
      ),
    );
  }
}
