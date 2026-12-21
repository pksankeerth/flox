import 'dart:async';
import 'dart:ui' show ImageFilter;
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/material.dart';
import '../services/content_rating_service.dart';

/// Lightweight artwork health ring buffer & cache management helper surfaced in
/// `Settings -> About`.
class FloxArtworkDiagnostics {
  FloxArtworkDiagnostics._();

  static const int _maxSamples = 5;
  static int loadedCount = 0;
  static int failedCount = 0;
  static final Map<String, int> _errorCategories = <String, int>{};
  static final List<String> _recentFailures = <String>[];
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static String _categorize(Object error) {
    final msg = error.toString().toLowerCase();
    if (msg.contains('failed host lookup') ||
        msg.contains('socketexception') ||
        msg.contains('dns')) {
      return 'DNS';
    }
    if (msg.contains('timeout') || msg.contains('timed out')) {
      return 'timeout';
    }
    if (msg.contains('404')) return '404';
    if (msg.contains('429')) return '429';
    if (msg.contains('cors') ||
        msg.contains('xmlhttprequest') ||
        msg.contains('statuscode: 0')) {
      return 'CORS';
    }
    if (msg.contains('decode') ||
        msg.contains('codec') ||
        msg.contains('invalid image data')) {
      return 'decode';
    }
    return 'other';
  }

  static void recordLoaded() {
    loadedCount++;
  }

  static void recordFailure(String url, Object error) {
    failedCount++;
    final cat = _categorize(error);
    _errorCategories[cat] = (_errorCategories[cat] ?? 0) + 1;
    final uri = Uri.tryParse(url);
    final label = uri != null && uri.host.isNotEmpty
        ? '${uri.host}${uri.path} ($cat)'
        : '$url ($cat)';
    _recentFailures.add(label);
    if (_recentFailures.length > _maxSamples) {
      _recentFailures.removeAt(0);
    }
    revision.value++;
  }

  static String get topErrorCategory {
    if (_errorCategories.isEmpty) return 'none';
    String bestKey = 'other';
    int bestCount = -1;
    for (final e in _errorCategories.entries) {
      if (e.value > bestCount) {
        bestCount = e.value;
        bestKey = e.key;
      }
    }
    return bestKey;
  }

  static List<String> get sampleFailures => List.unmodifiable(_recentFailures);

  static String get summaryLine {
    if (failedCount == 0) {
      return 'Loaded: $loadedCount  |  Failed: 0  |  Status: Healthy';
    }
    final sample = _recentFailures.isNotEmpty ? '  |  ${_recentFailures.last}' : '';
    return 'Loaded: $loadedCount  |  Failed: $failedCount (Top: $topErrorCategory)$sample';
  }

  static void clearImageCache() {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    loadedCount = 0;
    failedCount = 0;
    _errorCategories.clear();
    _recentFailures.clear();
    revision.value++;
  }
}

/// Crisp 4K-ready poster artwork widget with automatic multi-tier fallbacks:
/// 1. [primaryUrl] (typically TMDB `w500` poster)
/// 2. [secondaryUrl] (alternative/secondary poster URL if distinct)
/// 3. Metahub poster (`https://images.metahub.space/poster/medium/<imdbId>/img`) when valid `tt\d+`
/// 4. [fallbackBackdropUrl] (typically TMDB `w780` backdrop)
/// 5. Styled gradient poster card with title, badge, and year (never a blank box).
class FloxPosterArtwork extends StatelessWidget {
  final String primaryUrl;
  final String fallbackBackdropUrl;
  final String secondaryUrl;
  final String imdbId;
  final String title;
  final String badge;
  final String year;
  final Color accentColor;
  final BoxFit fit;
  final Alignment alignment;
  final int? cacheWidth;
  final int? cacheHeight;
  final bool showTitleInFallback;
  final bool isBackdrop;
  final bool preferW500;

  const FloxPosterArtwork({
    super.key,
    required this.primaryUrl,
    this.fallbackBackdropUrl = '',
    this.secondaryUrl = '',
    this.imdbId = '',
    required this.title,
    this.badge = '',
    this.year = '',
    this.accentColor = const Color(0xFF38BDF8),
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.cacheWidth,
    this.cacheHeight,
    this.showTitleInFallback = true,
    this.isBackdrop = false,
    this.preferW500 = false,
  });

  static final RegExp _imdbRx = RegExp(r'^tt\d+$', caseSensitive: false);

  static String metahubPosterUrl(String rawImdbId) {
    final id = rawImdbId.trim();
    if (!_imdbRx.hasMatch(id)) return '';
    return 'https://images.metahub.space/poster/medium/$id/img';
  }

  static String metahubPosterSmallUrl(String rawImdbId) {
    final id = rawImdbId.trim();
    if (!_imdbRx.hasMatch(id)) return '';
    return 'https://images.metahub.space/poster/small/$id/img';
  }

  static String metahubBackdropUrl(String rawImdbId) {
    final id = rawImdbId.trim();
    if (!_imdbRx.hasMatch(id)) return '';
    return 'https://images.metahub.space/background/medium/$id/img';
  }

  /// Normalizes TMDB relative paths and external poster/backdrop/avatar URLs:
  /// trims whitespace, rejects `"null"`/`"N/A"`/`"undefined"`, upgrades
  /// `http://image.tmdb.org` -> `https://image.tmdb.org`, strips duplicate
  /// slashes/prefixes, and resolves relative TMDB paths.
  static String normalizeImageUrl(
    String raw, {
    bool isBackdrop = false,
    bool isAvatar = false,
    bool preferW500 = false,
  }) {
    var url = raw.trim();
    if (url.isEmpty) return '';
    final lower = url.toLowerCase();
    if (lower == 'null' ||
        lower == 'n/a' ||
        lower == 'na' ||
        lower == 'undefined' ||
        lower == 'none') {
      return '';
    }
    final targetPosterSize = preferW500 ? 'w500' : 'w342';
    final targetSize =
        isAvatar ? 'w185' : (isBackdrop ? 'w1280' : targetPosterSize);
    if (url.startsWith('//')) {
      url = 'https:$url';
    } else if (url.startsWith('http://')) {
      url = 'https://${url.substring(7)}';
    } else if (!url.startsWith('https://') && !url.startsWith('http')) {
      final path = url.startsWith('/') ? url : '/$url';
      if (path.startsWith('/t/p/')) {
        url = 'https://image.tmdb.org$path';
      } else {
        url = 'https://image.tmdb.org/t/p/$targetSize$path';
      }
    }
    // Never use TMDB `original` (multi-megabyte bitmaps); cap backdrops at w1280,
    // avatars at w185, and posters at w342 (or w500 when requested).
    if (url.contains('image.tmdb.org/t/p/')) {
      url = url.replaceFirst(
        RegExp(r'https://image\.tmdb\.org/t/p/original/'),
        'https://image.tmdb.org/t/p/$targetSize/',
      );
      if (isAvatar) {
        url = url.replaceFirst(
          RegExp(r'https://image\.tmdb\.org/t/p/(w300|w342|w500|w780|w1280)/'),
          'https://image.tmdb.org/t/p/w185/',
        );
      } else if (!isBackdrop) {
        url = url.replaceFirst(
          RegExp(r'https://image\.tmdb\.org/t/p/(w780|w1280)/'),
          'https://image.tmdb.org/t/p/$targetPosterSize/',
        );
      }
    }
    url = url.replaceAll(
      RegExp(r'(https://image\.tmdb\.org/t/p/[^/]+)/+'),
      r'$1/',
    );
    return url;
  }

  static const Map<String, String> defaultImageHeaders = <String, String>{
    'User-Agent':
        'Mozilla/5.0 (Linux; Android 12; AFTKA) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
    'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
  };

  List<String> get _candidates {
    final seen = <String>{};
    final out = <String>[];
    final entries = isBackdrop
        ? [
            (raw: primaryUrl, isBackdrop: true),
            (raw: secondaryUrl, isBackdrop: true),
            (raw: metahubBackdropUrl(imdbId), isBackdrop: true),
            (raw: fallbackBackdropUrl, isBackdrop: false),
          ]
        : [
            (raw: primaryUrl, isBackdrop: false),
            (raw: secondaryUrl, isBackdrop: false),
            (raw: metahubPosterUrl(imdbId), isBackdrop: false),
            (raw: metahubPosterSmallUrl(imdbId), isBackdrop: false),
            (raw: fallbackBackdropUrl, isBackdrop: true),
          ];
    for (final e in entries) {
      final url = normalizeImageUrl(
        e.raw,
        isBackdrop: e.isBackdrop,
        preferW500: preferW500,
      );
      if (url.isNotEmpty && seen.add(url)) {
        out.add(url);
      }
      // If a non-TMDB http:// URL was upgraded to https://, keep the original
      // http:// URL as a last-resort fallback for legacy CDNs.
      final trimmedRaw = e.raw.trim();
      if (trimmedRaw.startsWith('http://') &&
          !trimmedRaw.contains('image.tmdb.org') &&
          seen.add(trimmedRaw)) {
        out.add(trimmedRaw);
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final urls = _candidates;
    if (urls.isEmpty) {
      return _StyledPosterFallbackCard(
        title: title,
        badge: badge,
        year: year,
        accentColor: accentColor,
        showTitleInFallback: showTitleInFallback,
        isBackdrop: isBackdrop,
      );
    }
    final effectiveCacheWidth =
        cacheWidth ?? (isBackdrop ? 1280 : (preferW500 ? 500 : 342));
    return _ChainedNetworkArtwork(
      urls: urls,
      index: 0,
      fit: fit,
      alignment: alignment,
      cacheWidth: effectiveCacheWidth,
      filterQuality: isBackdrop ? FilterQuality.medium : FilterQuality.low,
      fallbackBuilder: () => _StyledPosterFallbackCard(
        title: title,
        badge: badge,
        year: year,
        accentColor: accentColor,
        showTitleInFallback: showTitleInFallback,
        isBackdrop: isBackdrop,
      ),
    );
  }
}

/// Shared Hero Banner / Details Backdrop widget with sequential fallback chain:
/// 1. Normalized primary backdrop URL (`w780` / `w1280`)
/// 2. Metahub background (`https://images.metahub.space/background/medium/<imdbId>/img`)
/// 3. Normalized poster URL softly blurred as ambient backdrop
/// 4. Dark gradient backdrop (never broken).
class FloxBannerArtwork extends StatelessWidget {
  final String primaryUrl;
  final String posterFallbackUrl;
  final String imdbId;
  final BoxFit fit;
  final Alignment alignment;
  final FilterQuality filterQuality;
  final int? cacheWidth;
  final Widget? emptyFallback;

  const FloxBannerArtwork({
    super.key,
    required this.primaryUrl,
    this.posterFallbackUrl = '',
    this.imdbId = '',
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.filterQuality = FilterQuality.high,
    this.cacheWidth,
    this.emptyFallback,
  });

  List<String> get _bannerCandidates {
    final seen = <String>{};
    final out = <String>[];
    final normPrimary =
        FloxPosterArtwork.normalizeImageUrl(primaryUrl, isBackdrop: true);
    if (normPrimary.isNotEmpty && seen.add(normPrimary)) {
      out.add(normPrimary);
    }
    final meta = FloxPosterArtwork.metahubBackdropUrl(imdbId);
    if (meta.isNotEmpty && seen.add(meta)) {
      out.add(meta);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final banners = _bannerCandidates;
    final normPoster = FloxPosterArtwork.normalizeImageUrl(posterFallbackUrl);

    Widget buildGradientFallback() {
      return emptyFallback ??
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [Color(0xFF162032), Color(0xFF090B10)],
              ),
            ),
          );
    }

    Widget buildPosterBlurFallback() {
      if (normPoster.isEmpty) return buildGradientFallback();
      return _ChainedNetworkArtwork(
        urls: [normPoster],
        index: 0,
        fit: BoxFit.cover,
        alignment: Alignment.center,
        cacheWidth: cacheWidth,
        filterQuality: FilterQuality.medium,
        imageWrapper: (img) => ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Transform.scale(scale: 1.08, child: img),
        ),
        fallbackBuilder: buildGradientFallback,
      );
    }

    if (banners.isEmpty) {
      return buildPosterBlurFallback();
    }

    return _ChainedNetworkArtwork(
      urls: banners,
      index: 0,
      fit: fit,
      alignment: alignment,
      cacheWidth: cacheWidth,
      filterQuality: filterQuality,
      fallbackBuilder: buildPosterBlurFallback,
    );
  }
}

/// Crisp portrait artwork widget for Cast & Crew cards with a rich styled
/// gradient profile fallback (role badge + initials + name) when missing/broken.
class FloxProfileArtwork extends StatelessWidget {
  final String? avatarUrl;
  final String name;
  final String roleLabel;
  final bool isDirector;
  final Color accentColor;

  const FloxProfileArtwork({
    super.key,
    required this.avatarUrl,
    required this.name,
    this.roleLabel = 'Cast',
    this.isDirector = false,
    this.accentColor = const Color(0xFF38BDF8),
  });

  String get _initials {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .toList();
    if (parts.isEmpty) return '?';
    return parts.map((p) => p[0].toUpperCase()).join();
  }

  @override
  Widget build(BuildContext context) {
    final url = FloxPosterArtwork.normalizeImageUrl(
      avatarUrl ?? '',
      isAvatar: true,
    );
    if (url.isEmpty) {
      return _StyledProfileFallbackCard(
        initials: _initials,
        name: name,
        roleLabel: isDirector ? 'DIRECTOR' : roleLabel,
        isDirector: isDirector,
        accentColor: accentColor,
      );
    }
    return _ChainedNetworkArtwork(
      urls: [url],
      index: 0,
      fit: BoxFit.cover,
      alignment: Alignment.topCenter,
      cacheWidth: 220,
      fallbackBuilder: () => _StyledProfileFallbackCard(
        initials: _initials,
        name: name,
        roleLabel: isDirector ? 'DIRECTOR' : roleLabel,
        isDirector: isDirector,
        accentColor: accentColor,
      ),
    );
  }
}

class _ChainedNetworkArtwork extends StatefulWidget {
  final List<String> urls;
  final int index;
  final BoxFit fit;
  final Alignment alignment;
  final int? cacheWidth;
  final int? cacheHeight;
  final FilterQuality filterQuality;
  final Widget Function(Widget child)? imageWrapper;
  final Widget Function() fallbackBuilder;

  const _ChainedNetworkArtwork({
    required this.urls,
    required this.index,
    required this.fit,
    required this.alignment,
    this.cacheWidth,
    this.cacheHeight,
    this.filterQuality = FilterQuality.medium,
    this.imageWrapper,
    required this.fallbackBuilder,
  });

  @override
  State<_ChainedNetworkArtwork> createState() => _ChainedNetworkArtworkState();
}

class _ChainedNetworkArtworkState extends State<_ChainedNetworkArtwork> {
  bool _recordedLoaded = false;
  bool _frameArrived = false;
  bool _timedOut = false;
  int _retryGeneration = 0;
  Timer? _timeoutTimer;

  @override
  void initState() {
    super.initState();
    _armTimeout();
  }

  void _armTimeout() {
    _timeoutTimer?.cancel();
    _timeoutTimer = null;
    if (widget.index + 1 >= widget.urls.length) return;
    _timeoutTimer = Timer(const Duration(milliseconds: 4500), () {
      if (!mounted || _frameArrived || _timedOut) return;
      _timedOut = true;
      FloxArtworkDiagnostics.recordFailure(
        widget.urls[widget.index],
        'timeout',
      );
      setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant _ChainedNetworkArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.urls != widget.urls || oldWidget.index != widget.index) {
      _recordedLoaded = false;
      _frameArrived = false;
      _timedOut = false;
      _retryGeneration = 0;
      _armTimeout();
    }
  }

  @override
  void dispose() {
    _timeoutTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.index >= widget.urls.length) return widget.fallbackBuilder();
    if (_timedOut) {
      return _ChainedNetworkArtwork(
        urls: widget.urls,
        index: widget.index + 1,
        fit: widget.fit,
        alignment: widget.alignment,
        cacheWidth: widget.cacheWidth,
        cacheHeight: widget.cacheHeight,
        filterQuality: widget.filterQuality,
        imageWrapper: widget.imageWrapper,
        fallbackBuilder: widget.fallbackBuilder,
      );
    }
    final currentUrl = widget.urls[widget.index];
    final effectiveCacheWidth = !kIsWeb ? widget.cacheWidth : null;
    final effectiveCacheHeight = !kIsWeb ? widget.cacheHeight : null;
    final img = Image.network(
      currentUrl,
      key: ValueKey('$currentUrl#${widget.index}#$_retryGeneration'),
      fit: widget.fit,
      alignment: widget.alignment,
      cacheWidth: effectiveCacheWidth,
      cacheHeight: effectiveCacheHeight,
      headers: kIsWeb ? null : FloxPosterArtwork.defaultImageHeaders,
      filterQuality: widget.filterQuality,
      webHtmlElementStrategy:
          kIsWeb ? WebHtmlElementStrategy.prefer : WebHtmlElementStrategy.never,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if ((wasSynchronouslyLoaded || frame != null) && !_recordedLoaded) {
          _recordedLoaded = true;
          _frameArrived = true;
          _timeoutTimer?.cancel();
          FloxArtworkDiagnostics.recordLoaded();
        }
        if (wasSynchronouslyLoaded || frame != null) {
          return child;
        }
        return widget.fallbackBuilder();
      },
      errorBuilder: (_, error, _) {
        _timeoutTimer?.cancel();
        debugPrint(
          '[FloxPosterArtwork] image load failed for $currentUrl: $error',
        );
        FloxArtworkDiagnostics.recordFailure(currentUrl, error);
        if (_retryGeneration == 0 && widget.index == 0) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            setState(() => _retryGeneration = 1);
          });
        }
        return _ChainedNetworkArtwork(
          urls: widget.urls,
          index: widget.index + 1,
          fit: widget.fit,
          alignment: widget.alignment,
          cacheWidth: widget.cacheWidth,
          cacheHeight: widget.cacheHeight,
          filterQuality: widget.filterQuality,
          imageWrapper: widget.imageWrapper,
          fallbackBuilder: widget.fallbackBuilder,
        );
      },
    );
    return widget.imageWrapper != null ? widget.imageWrapper!(img) : img;
  }
}

/// Shared poster + standardized certification badge loader used consistently
/// across Home, Discover, OTT Hub, and Search cards.
class FloxPosterCard extends StatelessWidget {
  final String mediaId;
  final String imdbId;
  final bool isTv;
  final String primaryUrl;
  final String fallbackBackdropUrl;
  final String title;
  final String badge;
  final String year;
  final String? fallbackRating;
  final Color accentColor;
  final int? cacheWidth;
  final bool preferW500;
  final bool showRatingBadge;
  final bool showTitleInFallback;
  final Widget? topLeftOverlay;
  final Widget? topRightTrailing;
  final Widget? bottomOverlay;

  const FloxPosterCard({
    super.key,
    required this.mediaId,
    this.imdbId = '',
    required this.isTv,
    required this.primaryUrl,
    this.fallbackBackdropUrl = '',
    required this.title,
    this.badge = '',
    this.year = '',
    this.fallbackRating,
    this.accentColor = const Color(0xFF38BDF8),
    this.cacheWidth,
    this.preferW500 = true,
    this.showRatingBadge = true,
    this.showTitleInFallback = true,
    this.topLeftOverlay,
    this.topRightTrailing,
    this.bottomOverlay,
  });

  String get _effectiveImdbId {
    final clean = imdbId.trim();
    if (RegExp(r'^tt\d+$', caseSensitive: false).hasMatch(clean)) return clean;
    final cleanMedia = mediaId.trim();
    if (RegExp(r'^tt\d+$', caseSensitive: false).hasMatch(cleanMedia)) {
      return cleanMedia;
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        FloxPosterArtwork(
          primaryUrl: primaryUrl,
          fallbackBackdropUrl: fallbackBackdropUrl,
          imdbId: _effectiveImdbId,
          title: title,
          badge: badge,
          year: year,
          accentColor: accentColor,
          cacheWidth: cacheWidth,
          preferW500: preferW500,
          showTitleInFallback: showTitleInFallback,
        ),
        if (topLeftOverlay != null || showRatingBadge || topRightTrailing != null)
          Positioned(
            top: 6,
            left: 6,
            right: 6,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (topLeftOverlay != null)
                  Flexible(child: topLeftOverlay!)
                else
                  const Spacer(),
                if (topLeftOverlay != null) const Spacer(),
                if (showRatingBadge)
                  FloxPosterMaturityOverlay(
                    mediaId: mediaId,
                    isTv: isTv,
                    fallbackRating: fallbackRating,
                  ),
                if (topRightTrailing != null) ...[
                  if (showRatingBadge) const SizedBox(width: 4),
                  topRightTrailing!,
                ],
              ],
            ),
          ),
        if (bottomOverlay != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: bottomOverlay!,
          ),
      ],
    );
  }
}

class _StyledPosterFallbackCard extends StatelessWidget {
  final String title;
  final String badge;
  final String year;
  final Color accentColor;
  final bool showTitleInFallback;
  final bool isBackdrop;

  const _StyledPosterFallbackCard({
    required this.title,
    required this.badge,
    required this.year,
    required this.accentColor,
    this.showTitleInFallback = true,
    this.isBackdrop = false,
  });

  @override
  Widget build(BuildContext context) {
    final cleanTitle = title.trim().isEmpty ? 'Untitled' : title.trim();
    final palette = _paletteForTitle(cleanTitle, accentColor);
    if (isBackdrop) {
      return Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: palette,
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              top: -60,
              right: -40,
              child: Container(
                width: 260,
                height: 260,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accentColor.withValues(alpha: 0.12),
                ),
              ),
            ),
            if (showTitleInFallback)
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 48),
                  child: Opacity(
                    opacity: 0.22,
                    child: Text(
                      cleanTitle,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 36,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: palette,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: -28,
            right: -28,
            child: Container(
              width: 110,
              height: 110,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: accentColor.withValues(alpha: 0.14),
              ),
            ),
          ),
          if (!showTitleInFallback)
            Center(
              child: Icon(
                Icons.movie_filter_rounded,
                color: accentColor.withValues(alpha: 0.36),
                size: 34,
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (badge.trim().isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: accentColor.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: accentColor.withValues(alpha: 0.55),
                            ),
                          ),
                          child: Text(
                            badge.trim().toUpperCase(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      const Spacer(),
                      if (year.trim().isNotEmpty)
                        Text(
                          year.trim(),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.7),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                  const Spacer(),
                  Icon(
                    Icons.movie_filter_rounded,
                    color: accentColor.withValues(alpha: 0.48),
                    size: 26,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    cleanTitle,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w900,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _StyledProfileFallbackCard extends StatelessWidget {
  final String initials;
  final String name;
  final String roleLabel;
  final bool isDirector;
  final Color accentColor;

  const _StyledProfileFallbackCard({
    required this.initials,
    required this.name,
    required this.roleLabel,
    required this.isDirector,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final palette = _paletteForTitle(name, accentColor);
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: palette,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accentColor.withValues(alpha: 0.18),
                    border: Border.all(
                      color: accentColor.withValues(alpha: 0.55),
                      width: 1.4,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    initials,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 22,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                if (roleLabel.trim().isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: isDirector
                            ? accentColor.withValues(alpha: 0.6)
                            : Colors.white24,
                      ),
                    ),
                    child: Text(
                      roleLabel.trim().toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isDirector ? accentColor : Colors.white70,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                const SizedBox(height: 18),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

List<Color> _paletteForTitle(String seedText, Color accent) {
  final hash = seedText.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0xFFFF);
  const bases = <List<Color>>[
    [Color(0xFF14213D), Color(0xFF0B1221)],
    [Color(0xFF1E1B4B), Color(0xFF0C1020)],
    [Color(0xFF132A3E), Color(0xFF09111B)],
    [Color(0xFF28183B), Color(0xFF0F0D1D)],
    [Color(0xFF12302B), Color(0xFF091314)],
  ];
  final pair = bases[hash % bases.length];
  return [
    Color.lerp(pair[0], accent, 0.14) ?? pair[0],
    pair[1],
  ];
}
