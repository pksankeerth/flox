import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../iptv_ingestion.dart';
import '../profile_storage.dart';
import 'parental_control_service.dart';

/// Cached, rate-safe TMDB maturity/certification resolver for `2:3` posters.
///
/// - Movies: `GET /3/movie/{tmdb_id}/release_dates`
/// - TV Series: `GET /3/tv/{tmdb_id}/content_ratings`
/// - Region priority: `IN` -> `US` -> first non-empty certification.
/// - Caches in memory + `SharedPreferences` (`cert_movie_{id}` / `cert_tv_{id}`):
///   14-day TTL for valid ratings, 3-day TTL for `"NONE"`.
/// - Throttles concurrent network lookups to max 4 at a time.
class FloxContentRatingService {
  FloxContentRatingService._();
  static final FloxContentRatingService instance = FloxContentRatingService._();

  static const Duration _validTtl = Duration(days: 14);
  static const Duration _emptyTtl = Duration(days: 3);
  static const int _maxConcurrent = 4;

  final Map<String, String> _memoryCache = {};
  final Map<String, Future<String?>> _inFlight = {};
  final Queue<Completer<void>> _waitQueue = Queue<Completer<void>>();
  int _activeRequests = 0;

  static String? extractNumericTmdbId(String rawId) {
    final clean = rawId.trim();
    if (clean.isEmpty) return null;
    if (clean.startsWith('tmdb:')) {
      final numPart = clean.substring(5).trim();
      return RegExp(r'^\d+$').hasMatch(numPart) ? numPart : null;
    }
    if (RegExp(r'^\d+$').hasMatch(clean)) return clean;
    return null;
  }

  static String _cacheKey(String tmdbId, bool isTv) =>
      isTv ? 'cert_tv_$tmdbId' : 'cert_movie_$tmdbId';

  /// Synchronous memory lookup for instant rendering without flicker.
  /// Returns `null` if not yet cached or if cached as `"NONE"`.
  String? getCachedSync(String rawId, {required bool isTv}) {
    final tmdbId = extractNumericTmdbId(rawId);
    if (tmdbId == null) return null;
    final val = _memoryCache[_cacheKey(tmdbId, isTv)];
    if (val == null || val.isEmpty || val == 'NONE') return null;
    return val;
  }

  /// Normalizes a certification string (e.g. `U/A 13+` -> `UA 13+`) and
  /// returns `null` if it's empty or a placeholder like `NR`.
  static String? normalizeCertification(String? raw) {
    if (raw == null) return null;
    var s = raw.trim().toUpperCase();
    if (s.isEmpty || s == 'NR' || s == 'UNRATED' || s == 'NONE' || s == 'N/A') {
      return null;
    }
    s = s.replaceAll('U/A', 'UA').replaceAll(RegExp(r'\s+'), ' ').trim();
    return s.isEmpty ? null : s;
  }

  /// Parses `/3/movie/{id}/release_dates` JSON with priority `IN` -> `US` -> first non-empty.
  static String? parseMovieReleaseDates(Map<String, dynamic> decoded) {
    final results = decoded['results'];
    if (results is! List) return null;

    String? findForRegion(String iso) {
      for (final entry in results) {
        if (entry is! Map) continue;
        if ((entry['iso_3166_1'] ?? '').toString().toUpperCase() != iso) {
          continue;
        }
        final rels = entry['release_dates'];
        if (rels is! List) continue;
        for (final r in rels) {
          if (r is! Map) continue;
          final cert = normalizeCertification(r['certification']?.toString());
          if (cert != null) return cert;
        }
      }
      return null;
    }

    final inCert = findForRegion('IN');
    if (inCert != null) return inCert;
    final usCert = findForRegion('US');
    if (usCert != null) return usCert;

    for (final entry in results) {
      if (entry is! Map) continue;
      final rels = entry['release_dates'];
      if (rels is! List) continue;
      for (final r in rels) {
        if (r is! Map) continue;
        final cert = normalizeCertification(r['certification']?.toString());
        if (cert != null) return cert;
      }
    }
    return null;
  }

  /// Parses `/3/tv/{id}/content_ratings` JSON with priority `IN` -> `US` -> first non-empty.
  static String? parseTvContentRatings(Map<String, dynamic> decoded) {
    final results = decoded['results'];
    if (results is! List) return null;

    String? findForRegion(String iso) {
      for (final entry in results) {
        if (entry is! Map) continue;
        if ((entry['iso_3166_1'] ?? '').toString().toUpperCase() != iso) {
          continue;
        }
        final rating = normalizeCertification(entry['rating']?.toString());
        if (rating != null) return rating;
      }
      return null;
    }

    final inRating = findForRegion('IN');
    if (inRating != null) return inRating;
    final usRating = findForRegion('US');
    if (usRating != null) return usRating;

    for (final entry in results) {
      if (entry is! Map) continue;
      final rating = normalizeCertification(entry['rating']?.toString());
      if (rating != null) return rating;
    }
    return null;
  }

  /// Color palette for age / maturity rating badges.
  static Color badgeColorForRating(String rating) {
    final r = rating.trim().toUpperCase().replaceAll('U/A', 'UA');
    // Crimson (#DC2626): TV-MA, R, NC-17, A, 18, 18+, 21, 21+
    if (r == 'TV-MA' ||
        r == 'R' ||
        r == 'NC-17' ||
        r == 'A' ||
        r == '18' ||
        r == '18+' ||
        r == '21' ||
        r == '21+' ||
        r.startsWith('18') ||
        r.startsWith('21')) {
      return const Color(0xFFDC2626);
    }
    // Amber (#D97706): TV-14, PG-13, UA 13+, UA 16+, 14, 15, 16
    if (r == 'TV-14' ||
        r == 'PG-13' ||
        r == 'UA 13+' ||
        r == 'UA 16+' ||
        r == '14' ||
        r == '15' ||
        r == '16' ||
        r == '13+' ||
        r == '16+' ||
        r.contains('13+') ||
        r.contains('16+')) {
      return const Color(0xFFD97706);
    }
    // Royal Blue (#2563EB): PG, TV-PG, UA, UA 7+, 12
    if (r == 'PG' ||
        r == 'TV-PG' ||
        r == 'UA' ||
        r == 'UA 7+' ||
        r == '12' ||
        r == '12A' ||
        r == '12+' ||
        r.contains('7+')) {
      return const Color(0xFF2563EB);
    }
    // Emerald (#059669): G, TV-G, TV-Y, TV-Y7, U
    if (r == 'G' ||
        r == 'TV-G' ||
        r == 'TV-Y' ||
        r == 'TV-Y7' ||
        r == 'U' ||
        r == 'ALL') {
      return const Color(0xFF059669);
    }
    return const Color(0xFF475569);
  }

  Future<void> _acquireSlot() async {
    if (_activeRequests < _maxConcurrent) {
      _activeRequests++;
      return;
    }
    final completer = Completer<void>();
    _waitQueue.addLast(completer);
    await completer.future;
  }

  void _releaseSlot() {
    if (_waitQueue.isNotEmpty) {
      final next = _waitQueue.removeFirst();
      next.complete();
    } else if (_activeRequests > 0) {
      _activeRequests--;
    }
  }

  Future<String?> resolveRating(String rawId, {required bool isTv}) {
    final tmdbId = extractNumericTmdbId(rawId);
    if (tmdbId == null) return Future<String?>.value(null);
    final key = _cacheKey(tmdbId, isTv);
    if (_memoryCache.containsKey(key)) {
      final v = _memoryCache[key]!;
      return Future<String?>.value(v == 'NONE' ? null : v);
    }
    final existing = _inFlight[key];
    if (existing != null) return existing;

    final future = _fetchAndCache(tmdbId, isTv: isTv, key: key)
        .whenComplete(() => _inFlight.remove(key));
    _inFlight[key] = future;
    return future;
  }

  Future<String?> _fetchAndCache(
    String tmdbId, {
    required bool isTv,
    required String key,
  }) async {
    // 1. Check SharedPreferences cache first
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw != null && raw.isNotEmpty) {
        final dec = jsonDecode(raw);
        if (dec is Map) {
          final val = (dec['v'] ?? '').toString();
          final ts = (dec['t'] as num?)?.toInt() ?? 0;
          final ageMs = DateTime.now().millisecondsSinceEpoch - ts;
          final maxAge = val == 'NONE'
              ? _emptyTtl.inMilliseconds
              : _validTtl.inMilliseconds;
          if (val.isNotEmpty && ts > 0 && ageMs >= 0 && ageMs < maxAge) {
            _memoryCache[key] = val;
            return val == 'NONE' ? null : val;
          }
        }
      }
    } catch (_) {}

    final apiKey = await FloxProfileStorage.hydrateTmdbApiKeyFromPrefs();
    if (apiKey.isEmpty) return null;

    await _acquireSlot();
    try {
      final path = isTv
          ? '/3/tv/$tmdbId/content_ratings'
          : '/3/movie/$tmdbId/release_dates';
      final req = FloxIptvIngestionService.buildTmdbRequest(
        path,
        apiKeyOrToken: apiKey,
      );
      final res = await FloxIptvIngestionService.resilientGet(
        req.uri.toString(),
        extraHeaders: req.headers,
        timeout: const Duration(seconds: 6),
      );
      if (res.statusCode != 200) return null;
      final dec = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      if (dec is! Map<String, dynamic>) return null;
      final cert = isTv
          ? parseTvContentRatings(dec)
          : parseMovieReleaseDates(dec);
      final stored = cert ?? 'NONE';
      _memoryCache[key] = stored;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          key,
          jsonEncode({
            'v': stored,
            't': DateTime.now().millisecondsSinceEpoch,
          }),
        );
      } catch (_) {}
      return cert;
    } catch (_) {
      return null;
    } finally {
      _releaseSlot();
    }
  }
}

/// Compact color-coded age/maturity rating pill for `2:3` poster cards.
class FloxMaturityBadge extends StatelessWidget {
  final String rating;
  final bool showNrFallback;
  final bool showLockIcon;

  const FloxMaturityBadge({
    super.key,
    required this.rating,
    this.showNrFallback = true,
    this.showLockIcon = false,
  });

  @override
  Widget build(BuildContext context) {
    final normalized = FloxContentRatingService.normalizeCertification(rating);
    final displayText = normalized ?? (showNrFallback ? 'NR' : null);
    if (displayText == null) return const SizedBox.shrink();
    final bg = normalized != null
        ? FloxContentRatingService.badgeColorForRating(normalized)
        : const Color(0xFF475569);
    return ExcludeFocus(
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
          decoration: BoxDecoration(
            color: bg.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.28),
              width: 0.8,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showLockIcon) ...[
                const Icon(
                  Icons.lock_rounded,
                  size: 10,
                  color: Colors.white,
                ),
                const SizedBox(width: 3),
              ],
              Text(
                displayText,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.35,
                  height: 1.05,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact top-left audience score pill (`★ 7.8`). Hides cleanly when 0/missing.
class FloxScoreBadge extends StatelessWidget {
  final String? scoreText;
  final double? scoreValue;

  const FloxScoreBadge({
    super.key,
    this.scoreText,
    this.scoreValue,
  });

  @override
  Widget build(BuildContext context) {
    double? parsed = scoreValue;
    if (parsed == null && scoreText != null && scoreText!.trim().isNotEmpty) {
      parsed = double.tryParse(scoreText!.trim());
    }
    if (parsed == null || parsed <= 0.0) return const SizedBox.shrink();
    final label = parsed.toStringAsFixed(1);
    return ExcludeFocus(
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
          decoration: BoxDecoration(
            color: const Color(0xDE090B10),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: const Color(0xFFFBBF24).withValues(alpha: 0.55),
              width: 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.star_rounded,
                size: 11,
                color: Color(0xFFFBBF24),
              ),
              const SizedBox(width: 2.5),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w900,
                  height: 1.05,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Self-hydrating top-right maturity badge overlay for `2:3` poster cards.
/// Uses `ExcludeFocus` + `IgnorePointer` so it never intercepts D-pad navigation.
class FloxPosterMaturityOverlay extends StatefulWidget {
  final String mediaId;
  final bool isTv;
  final String? fallbackRating;
  final bool showNrFallback;
  final bool showLockIfBlocked;

  const FloxPosterMaturityOverlay({
    super.key,
    required this.mediaId,
    required this.isTv,
    this.fallbackRating,
    this.showNrFallback = true,
    this.showLockIfBlocked = true,
  });

  @override
  State<FloxPosterMaturityOverlay> createState() =>
      _FloxPosterMaturityOverlayState();
}

class _FloxPosterMaturityOverlayState extends State<FloxPosterMaturityOverlay> {
  String? _rating;

  @override
  void initState() {
    super.initState();
    _initRating();
  }

  @override
  void didUpdateWidget(covariant FloxPosterMaturityOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mediaId != widget.mediaId ||
        oldWidget.isTv != widget.isTv ||
        oldWidget.fallbackRating != widget.fallbackRating) {
      _initRating();
    }
  }

  void _initRating() {
    final cached = FloxContentRatingService.instance.getCachedSync(
      widget.mediaId,
      isTv: widget.isTv,
    );
    _rating = cached ??
        FloxContentRatingService.normalizeCertification(widget.fallbackRating);
    if (cached == null &&
        FloxContentRatingService.extractNumericTmdbId(widget.mediaId) != null) {
      final targetId = widget.mediaId;
      final targetIsTv = widget.isTv;
      unawaited(
        FloxContentRatingService.instance
            .resolveRating(targetId, isTv: targetIsTv)
            .then((resolved) {
          if (!mounted ||
              widget.mediaId != targetId ||
              widget.isTv != targetIsTv) {
            return;
          }
          if (resolved != null && resolved != _rating) {
            setState(() => _rating = resolved);
          }
        }),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _rating ?? '';
    final isLocked = widget.showLockIfBlocked &&
        r.isNotEmpty &&
        ParentalControlService.instance.isRatingBlocked(r);
    if (r.isEmpty && !widget.showNrFallback) return const SizedBox.shrink();
    return FloxMaturityBadge(
      rating: r,
      showNrFallback: widget.showNrFallback,
      showLockIcon: isLocked,
    );
  }
}
