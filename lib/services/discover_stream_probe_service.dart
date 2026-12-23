import 'dart:async';
import 'dart:collection';
import 'package:flutter/foundation.dart';
import '../iptv_ingestion.dart';
import '../iptv_service.dart';
import '../playback_provider_service.dart';

enum DiscoverProbeStatus {
  idle,
  probing,
  ready,
  error,
}

class DiscoverStreamProbeResult {
  final String cacheKey;
  final String tmdbId;
  final String? imdbId;
  final String mediaType; // 'movie' | 'series'
  final String canonicalTitle;
  final String? releaseYear;
  final DiscoverProbeStatus status;
  final List<FloxUnifiedStreamCandidate> streams;
  final List<String> sourceBadges;
  final DateTime updatedAt;
  final String? errorMessage;

  const DiscoverStreamProbeResult({
    required this.cacheKey,
    required this.tmdbId,
    this.imdbId,
    required this.mediaType,
    required this.canonicalTitle,
    this.releaseYear,
    required this.status,
    this.streams = const [],
    this.sourceBadges = const [],
    required this.updatedAt,
    this.errorMessage,
  });

  bool get hasStreams => streams.isNotEmpty;
  int get streamCount => streams.length;
  bool get isProbing => status == DiscoverProbeStatus.probing;
  bool get isReady => status == DiscoverProbeStatus.ready;
}

class _ProbeJob {
  final String cacheKey;
  final String tmdbId;
  final String? imdbId;
  final String mediaType;
  final String canonicalTitle;
  final String originalTitle;
  final String? releaseYear;
  final bool forceRefresh;
  final Completer<DiscoverStreamProbeResult> completer;

  _ProbeJob({
    required this.cacheKey,
    required this.tmdbId,
    this.imdbId,
    required this.mediaType,
    required this.canonicalTitle,
    this.originalTitle = '',
    this.releaseYear,
    this.forceRefresh = false,
    required this.completer,
  });
}

/// Session-cached, concurrency-limited real-time stream probe service for the
/// Wave 10 Discover screen. Probes IPTV/Xtream VOD, Jellyfin, Emby, Stremio
/// addons, Real-Debrid, TorBox, and Easynews in parallel.
class DiscoverStreamProbeService extends ChangeNotifier {
  DiscoverStreamProbeService._();
  static final DiscoverStreamProbeService instance =
      DiscoverStreamProbeService._();

  static const int _maxConcurrentProbes = 6;

  final Map<String, DiscoverStreamProbeResult> _cache = {};
  final Map<String, Completer<DiscoverStreamProbeResult>> _inFlight = {};
  final Queue<_ProbeJob> _queue = Queue<_ProbeJob>();
  int _activeCount = 0;

  static String buildCacheKey(String mediaType, String tmdbId) {
    final normType =
        mediaType.toLowerCase().contains('series') || mediaType == 'tv'
            ? 'series'
            : 'movie';
    return '$normType:${tmdbId.trim()}';
  }

  DiscoverStreamProbeResult? getCached(String mediaType, String tmdbId) {
    return _cache[buildCacheKey(mediaType, tmdbId)];
  }

  void clearSessionCache() {
    _cache.clear();
    notifyListeners();
  }

  /// Queues a background probe for a visible Discover card if not already
  /// cached or in-flight.
  Future<DiscoverStreamProbeResult> probeTitle({
    required String tmdbId,
    required String mediaType,
    required String canonicalTitle,
    String originalTitle = '',
    String? releaseYear,
    String? imdbId,
    bool prioritize = false,
    bool forceRefresh = false,
  }) {
    final normType =
        mediaType.toLowerCase().contains('series') || mediaType == 'tv'
            ? 'series'
            : 'movie';
    final key = buildCacheKey(normType, tmdbId);

    if (!forceRefresh) {
      final existing = _cache[key];
      if (existing != null && existing.status == DiscoverProbeStatus.ready) {
        return Future.value(existing);
      }
      final pending = _inFlight[key];
      if (pending != null) {
        return pending.future;
      }
    }

    final existingPending = _inFlight[key];
    if (existingPending != null) {
      return existingPending.future;
    }

    final completer = Completer<DiscoverStreamProbeResult>();
    _inFlight[key] = completer;

    _cache[key] = DiscoverStreamProbeResult(
      cacheKey: key,
      tmdbId: tmdbId,
      imdbId: imdbId,
      mediaType: normType,
      canonicalTitle: canonicalTitle,
      releaseYear: releaseYear,
      status: DiscoverProbeStatus.probing,
      streams: _cache[key]?.streams ?? const [],
      sourceBadges: _cache[key]?.sourceBadges ?? const [],
      updatedAt: DateTime.now(),
    );
    notifyListeners();

    final job = _ProbeJob(
      cacheKey: key,
      tmdbId: tmdbId,
      imdbId: imdbId,
      mediaType: normType,
      canonicalTitle: canonicalTitle,
      originalTitle: originalTitle,
      releaseYear: releaseYear,
      forceRefresh: forceRefresh,
      completer: completer,
    );

    if (prioritize) {
      _queue.addFirst(job);
    } else {
      _queue.addLast(job);
    }
    _pumpQueue();

    return completer.future;
  }

  void _pumpQueue() {
    while (_activeCount < _maxConcurrentProbes && _queue.isNotEmpty) {
      final job = _queue.removeFirst();
      _activeCount++;
      unawaited(_runJob(job));
    }
  }

  Future<void> _runJob(_ProbeJob job) async {
    try {
      final result =
          await _executeProbe(job).timeout(const Duration(seconds: 8));
      _cache[job.cacheKey] = result;
      if (!job.completer.isCompleted) {
        job.completer.complete(result);
      }
    } catch (e) {
      final fallback = DiscoverStreamProbeResult(
        cacheKey: job.cacheKey,
        tmdbId: job.tmdbId,
        imdbId: job.imdbId,
        mediaType: job.mediaType,
        canonicalTitle: job.canonicalTitle,
        releaseYear: job.releaseYear,
        status: DiscoverProbeStatus.error,
        streams: const [],
        sourceBadges: const [],
        updatedAt: DateTime.now(),
        errorMessage: '$e',
      );
      _cache[job.cacheKey] = fallback;
      if (!job.completer.isCompleted) {
        job.completer.complete(fallback);
      }
    } finally {
      _inFlight.remove(job.cacheKey);
      _activeCount--;
      notifyListeners();
      _pumpQueue();
    }
  }

  Future<DiscoverStreamProbeResult> _executeProbe(_ProbeJob job) async {
    final validInputImdb =
        FloxPlaybackProviderService.normalizeValidImdbId(job.imdbId);
    final resolvedImdb = validInputImdb ??
        await FloxPlaybackProviderService.resolveImdbId(
          mediaId: job.tmdbId,
          title: job.canonicalTitle,
          mediaType: job.mediaType,
          releaseYear: job.releaseYear,
        ).timeout(const Duration(seconds: 4), onTimeout: () => null);

    final multiFuture =
        FloxPlaybackProviderService.discoverUnifiedMultiSourceStreams(
      title: job.canonicalTitle,
      mediaType: job.mediaType,
      mediaId: job.tmdbId,
      imdbId: resolvedImdb,
      releaseYear: job.releaseYear,
      season: job.mediaType == 'series' ? 1 : null,
      episode: job.mediaType == 'series' ? 1 : null,
    ).timeout(const Duration(seconds: 7), onTimeout: () => const []);

    final iptvVodFuture = _probeIptvSqliteVod(
      canonicalTitle: job.canonicalTitle,
      originalTitle: job.originalTitle,
      mediaType: job.mediaType,
      releaseYear: job.releaseYear,
    );

    final results = await Future.wait([multiFuture, iptvVodFuture]);
    final unifiedStreams = results[0];
    final iptvStreams = results[1];

    final merged = <FloxUnifiedStreamCandidate>[];
    final seenKeys = <String>{};

    void addCandidate(FloxUnifiedStreamCandidate c) {
      final urlKey = c.url.trim().toLowerCase();
      final hashKey = c.infoHash.trim().toLowerCase();
      final key = urlKey.isNotEmpty
          ? 'u:$urlKey'
          : (hashKey.isNotEmpty ? 'h:$hashKey' : 't:${c.providerName}:${c.title}');
      if (seenKeys.add(key)) {
        merged.add(c);
      }
    }

    for (final c in iptvStreams) {
      addCandidate(c);
    }
    for (final c in unifiedStreams) {
      addCandidate(c);
    }

    merged.sort((a, b) => b.score.compareTo(a.score));

    final badges = _extractSourceBadges(merged);

    return DiscoverStreamProbeResult(
      cacheKey: job.cacheKey,
      tmdbId: job.tmdbId,
      imdbId: resolvedImdb,
      mediaType: job.mediaType,
      canonicalTitle: job.canonicalTitle,
      releaseYear: job.releaseYear,
      status: DiscoverProbeStatus.ready,
      streams: merged,
      sourceBadges: badges,
      updatedAt: DateTime.now(),
    );
  }

  Future<List<FloxUnifiedStreamCandidate>> _probeIptvSqliteVod({
    required String canonicalTitle,
    required String originalTitle,
    required String mediaType,
    String? releaseYear,
  }) async {
    try {
      final queries = <String>{
        canonicalTitle.trim(),
        if (originalTitle.trim().isNotEmpty &&
            originalTitle.trim().toLowerCase() !=
                canonicalTitle.trim().toLowerCase())
          originalTitle.trim(),
      }..removeWhere((q) => q.length < 2);

      if (queries.isEmpty) return const [];

      final normTargets = queries
          .map((q) => q.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), ''))
          .where((n) => n.length >= 2)
          .toSet();

      final candidates = <FloxUnifiedStreamCandidate>[];
      final seenUrls = <String>{};

      for (final q in queries) {
        final vodItems = await FloxIptvDatabase.instance
            .searchVodPrefixRanked(query: q, limit: 25);
        for (final item in vodItems) {
          final itemKind = item.kind.toLowerCase();
          if (mediaType == 'movie' && itemKind == 'series') continue;
          if (mediaType == 'series' && itemKind == 'movie') continue;

          final rawUrl = item.streamUrl.trim();
          if (rawUrl.isEmpty || !seenUrls.add(rawUrl)) continue;

          final cleanName = item.name
              .replaceAll(RegExp(r'\(\d{4}\)'), '')
              .replaceAll(RegExp(r'\[[^\]]+\]'), '')
              .toLowerCase()
              .replaceAll(RegExp(r'[^a-z0-9]'), '');

          final exactOrClose = normTargets.any(
            (t) =>
                cleanName == t ||
                (cleanName.length >= 4 &&
                    (cleanName.contains(t) || t.contains(cleanName))),
          );
          if (!exactOrClose) continue;

          if (releaseYear != null &&
              releaseYear.length == 4 &&
              item.name.contains(RegExp(r'\b(19|20)\d{2}\b')) &&
              !item.name.contains(releaseYear)) {
            continue;
          }

          final headers = FloxIptvIngestionService.buildRequestHeaders();
          candidates.add(
            FloxUnifiedStreamCandidate(
              providerName: 'IPTV VOD',
              addonName: item.group.isNotEmpty ? item.group : 'IPTV Catalog',
              title: item.name,
              description:
                  'IPTV VOD • ${item.group.isNotEmpty ? item.group : 'Catalog'}',
              url: rawUrl,
              qualityBadges: [
                '[IPTV]',
                ...FloxPlaybackProviderService.extractQualityBadges(item.name),
              ],
              sourceCategory: 'IPTV',
              httpHeaders: headers,
              score: FloxPlaybackProviderService.scoreStreamCandidate(
                'IPTV VOD ${item.name} 1080p',
                isDirect: true,
              ),
            ),
          );
        }
      }
      return candidates;
    } catch (_) {
      return const [];
    }
  }

  static List<String> _extractSourceBadges(
    List<FloxUnifiedStreamCandidate> streams,
  ) {
    final badges = <String>{};
    for (final s in streams) {
      final cat = s.sourceCategory.trim().toUpperCase();
      final p = '${s.providerName} ${s.addonName} ${s.qualityBadges.join(' ')}'
          .toUpperCase();
      if (cat == 'IPTV' ||
          p.contains('IPTV') ||
          p.contains('VOD LIBRARY') ||
          p.contains('XTREAM') ||
          p.contains('[VOD]')) {
        badges.add('IPTV');
      } else if (cat == 'RD' || p.contains('RD+') || p.contains('REAL-DEBRID')) {
        badges.add('RD');
      } else if (cat == 'TB' || p.contains('TB+') || p.contains('TORBOX')) {
        badges.add('TorBox');
      } else if (p.contains('EASYNEWS')) {
        badges.add('Easynews');
      } else if (p.contains('JELLYFIN')) {
        badges.add('Jellyfin');
      } else if (p.contains('EMBY')) {
        badges.add('Emby');
      } else if (cat == 'AD' || p.contains('ALLDEBRID')) {
        badges.add('AD');
      } else if (cat == 'PM' || p.contains('PREMIUMIZE')) {
        badges.add('PM');
      } else if (p.contains('STREMIO') ||
          p.contains('TORRENTIO') ||
          p.contains('COMET') ||
          p.contains('MEDIAFUSION') ||
          p.contains('AIOSTREAMS')) {
        badges.add('Stremio');
      } else if (s.providerName.trim().isNotEmpty) {
        badges.add(s.providerName.trim());
      }
    }

    const order = [
      'IPTV',
      'Jellyfin',
      'Emby',
      'RD',
      'TorBox',
      'Easynews',
      'AD',
      'PM',
      'Stremio',
    ];
    final sorted = badges.toList()
      ..sort((a, b) {
        final ia = order.indexOf(a);
        final ib = order.indexOf(b);
        if (ia >= 0 && ib >= 0) return ia.compareTo(ib);
        if (ia >= 0) return -1;
        if (ib >= 0) return 1;
        return a.compareTo(b);
      });
    return sorted;
  }
}
