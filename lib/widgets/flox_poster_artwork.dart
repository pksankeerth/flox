import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/material.dart';

/// Crisp 4K-ready poster artwork widget with automatic multi-tier fallbacks:
/// 1. [primaryUrl] (typically TMDB `w500` poster)
/// 2. [fallbackBackdropUrl] (typically TMDB `w780` backdrop)
/// 3. [secondaryUrl] (IMDb / Metahub / addon artwork)
/// 4. Styled gradient poster card with title, badge, and year (never a blank box).
class FloxPosterArtwork extends StatelessWidget {
  final String primaryUrl;
  final String fallbackBackdropUrl;
  final String secondaryUrl;
  final String title;
  final String badge;
  final String year;
  final Color accentColor;
  final BoxFit fit;
  final Alignment alignment;
  final int? cacheWidth;
  final bool showTitleInFallback;

  const FloxPosterArtwork({
    super.key,
    required this.primaryUrl,
    this.fallbackBackdropUrl = '',
    this.secondaryUrl = '',
    required this.title,
    this.badge = '',
    this.year = '',
    this.accentColor = const Color(0xFF38BDF8),
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.cacheWidth,
    this.showTitleInFallback = true,
  });

  /// Normalizes TMDB relative paths and external poster/backdrop URLs:
  /// trims whitespace, forces `https://`, strips duplicate slashes after
  /// `/t/p/w500` or `/t/p/w780`, and resolves relative TMDB paths.
  static String normalizeImageUrl(String raw, {bool isBackdrop = false}) {
    var url = raw.trim();
    if (url.isEmpty) return '';
    if (url.startsWith('//')) {
      url = 'https:$url';
    } else if (url.startsWith('http://')) {
      url = 'https://${url.substring(7)}';
    } else if (!url.startsWith('https://') && !url.startsWith('http')) {
      final path = url.startsWith('/') ? url : '/$url';
      final size = isBackdrop ? 'w780' : 'w500';
      url = 'https://image.tmdb.org/t/p/$size$path';
    }
    url = url.replaceAll(RegExp(r'(https://image\.tmdb\.org/t/p/[^/]+)/+'), r'$1/');
    return url;
  }

  List<String> get _candidates {
    final seen = <String>{};
    final out = <String>[];
    final entries = [
      (raw: primaryUrl, isBackdrop: false),
      (raw: fallbackBackdropUrl, isBackdrop: true),
      (raw: secondaryUrl, isBackdrop: false),
    ];
    for (final e in entries) {
      final url = normalizeImageUrl(e.raw, isBackdrop: e.isBackdrop);
      if (url.isNotEmpty && seen.add(url)) {
        out.add(url);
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
      );
    }
    return _ChainedNetworkArtwork(
      urls: urls,
      index: 0,
      fit: fit,
      alignment: alignment,
      cacheWidth: cacheWidth,
      fallbackBuilder: () => _StyledPosterFallbackCard(
        title: title,
        badge: badge,
        year: year,
        accentColor: accentColor,
        showTitleInFallback: showTitleInFallback,
      ),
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
    final url = (avatarUrl ?? '').trim();
    if (url.isEmpty) {
      return _StyledProfileFallbackCard(
        initials: _initials,
        name: name,
        roleLabel: isDirector ? 'DIRECTOR' : roleLabel,
        isDirector: isDirector,
        accentColor: accentColor,
      );
    }
    return Image.network(
      url,
      fit: BoxFit.cover,
      alignment: Alignment.topCenter,
      filterQuality: FilterQuality.medium,
      webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
      errorBuilder: (_, _, _) => _StyledProfileFallbackCard(
        initials: _initials,
        name: name,
        roleLabel: isDirector ? 'DIRECTOR' : roleLabel,
        isDirector: isDirector,
        accentColor: accentColor,
      ),
    );
  }
}

class _ChainedNetworkArtwork extends StatelessWidget {
  final List<String> urls;
  final int index;
  final BoxFit fit;
  final Alignment alignment;
  final int? cacheWidth;
  final Widget Function() fallbackBuilder;

  const _ChainedNetworkArtwork({
    required this.urls,
    required this.index,
    required this.fit,
    required this.alignment,
    this.cacheWidth,
    required this.fallbackBuilder,
  });

  @override
  Widget build(BuildContext context) {
    if (index >= urls.length) return fallbackBuilder();
    return Image.network(
      urls[index],
      fit: fit,
      alignment: alignment,
      cacheWidth: cacheWidth,
      filterQuality: FilterQuality.medium,
      webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
      errorBuilder: (_, error, _) {
        debugPrint(
          '[FloxPosterArtwork] image load failed for ${urls[index]}: $error',
        );
        return _ChainedNetworkArtwork(
          urls: urls,
          index: index + 1,
          fit: fit,
          alignment: alignment,
          cacheWidth: cacheWidth,
          fallbackBuilder: fallbackBuilder,
        );
      },
    );
  }
}

class _StyledPosterFallbackCard extends StatelessWidget {
  final String title;
  final String badge;
  final String year;
  final Color accentColor;
  final bool showTitleInFallback;

  const _StyledPosterFallbackCard({
    required this.title,
    required this.badge,
    required this.year,
    required this.accentColor,
    this.showTitleInFallback = true,
  });

  @override
  Widget build(BuildContext context) {
    final cleanTitle = title.trim().isEmpty ? 'Untitled' : title.trim();
    final palette = _paletteForTitle(cleanTitle, accentColor);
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
