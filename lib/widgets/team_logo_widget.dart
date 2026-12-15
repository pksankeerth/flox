import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../services/sports_service.dart';

/// Cross-platform team logo medallion that renders real ESPN/Cricinfo logos on
/// Android, Fire TV, Windows, and Flutter Web.
///
/// On Flutter Web (`kIsWeb`), if direct `Image.network` from `a.espncdn.com`
/// fails due to browser CORS restrictions, it automatically retries via the
/// CORS-enabled image proxy (`wsrv.nl`) before falling back to a styled
/// team-colored crest badge.
class TeamLogoWidget extends StatefulWidget {
  final String logoUrl;
  final String teamName;
  final Color accentColor;
  final Color? alternateColor;
  final double size;
  final bool showGlow;
  final double padding;

  const TeamLogoWidget({
    super.key,
    required this.logoUrl,
    required this.teamName,
    required this.accentColor,
    this.alternateColor,
    this.size = 64,
    this.showGlow = true,
    this.padding = 7,
  });

  @override
  State<TeamLogoWidget> createState() => _TeamLogoWidgetState();
}

class _TeamLogoWidgetState extends State<TeamLogoWidget> {
  bool _useCorsProxy = false;
  bool _failedAll = false;
  String _resolvedUrl = '';

  @override
  void initState() {
    super.initState();
    _maybeResolveCrest();
  }

  @override
  void didUpdateWidget(covariant TeamLogoWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.logoUrl != widget.logoUrl ||
        oldWidget.teamName != widget.teamName) {
      _useCorsProxy = false;
      _failedAll = false;
      _resolvedUrl = '';
      _maybeResolveCrest();
    }
  }

  void _maybeResolveCrest() {
    if (widget.logoUrl.trim().isNotEmpty || widget.teamName.trim().isEmpty) {
      return;
    }
    FloxSportsService.instance
        .resolveTeamCrest(widget.teamName)
        .then((url) {
      if (!mounted || url.isEmpty) return;
      if (widget.logoUrl.trim().isEmpty && _resolvedUrl != url) {
        setState(() {
          _resolvedUrl = url;
          _failedAll = false;
          _useCorsProxy = false;
        });
      }
    });
  }

  String _effectiveUrl() {
    final raw = widget.logoUrl.trim().isNotEmpty
        ? widget.logoUrl.trim()
        : _resolvedUrl;
    if (raw.isEmpty) return '';
    if (kIsWeb && _useCorsProxy && !raw.contains('wsrv.nl')) {
      return 'https://wsrv.nl/?url=${Uri.encodeComponent(raw)}&w=200&h=200&output=png';
    }
    return raw;
  }

  void _handleImageError() {
    if (!mounted) return;
    final raw = widget.logoUrl.trim().isNotEmpty
        ? widget.logoUrl.trim()
        : _resolvedUrl;
    if (kIsWeb && !_useCorsProxy && raw.isNotEmpty && !raw.contains('wsrv.nl')) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_useCorsProxy) {
          setState(() => _useCorsProxy = true);
        }
      });
      return;
    }
    if (!_failedAll) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_failedAll) {
          setState(() => _failedAll = true);
        }
      });
    }
  }

  String _initials() {
    final words = widget.teamName
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return '?';
    if (words.length == 1) {
      return words.first
          .substring(0, words.first.length >= 2 ? 2 : 1)
          .toUpperCase();
    }
    return words.take(2).map((w) => w[0].toUpperCase()).join();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveUrl = _effectiveUrl();
    final secondary = widget.alternateColor ?? widget.accentColor;

    return Container(
      width: widget.size,
      height: widget.size,
      padding: EdgeInsets.all(widget.padding),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            widget.accentColor.withValues(alpha: 0.28),
            secondary.withValues(alpha: 0.14),
            Colors.black.withValues(alpha: 0.52),
          ],
          stops: const [0.0, 0.6, 1.0],
        ),
        border: Border.all(
          color: widget.accentColor.withValues(alpha: 0.72),
          width: widget.size >= 80 ? 2.0 : 1.5,
        ),
        boxShadow: widget.showGlow
            ? [
                BoxShadow(
                  color: widget.accentColor.withValues(alpha: 0.35),
                  blurRadius: widget.size >= 80 ? 22 : 14,
                  spreadRadius: widget.size >= 80 ? 1 : 0,
                ),
              ]
            : null,
      ),
      child: effectiveUrl.isNotEmpty && !_failedAll
          ? ClipOval(
              child: Image.network(
                effectiveUrl,
                key: ValueKey(effectiveUrl),
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) {
                  _handleImageError();
                  return _buildCrestBadge(secondary);
                },
              ),
            )
          : _buildCrestBadge(secondary),
    );
  }

  Widget _buildCrestBadge(Color secondary) {
    final fontSize = (widget.size * 0.24).clamp(11.0, 22.0);
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            widget.accentColor.withValues(alpha: 0.48),
            secondary.withValues(alpha: 0.30),
          ],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.24),
          width: 1.2,
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(
            Icons.shield_rounded,
            size: widget.size * 0.62,
            color: Colors.white.withValues(alpha: 0.14),
          ),
          Text(
            _initials(),
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: fontSize,
              letterSpacing: 0.6,
            ),
          ),
        ],
      ),
    );
  }
}

/// Crisp global broadcaster/EPG network badge (`Willow`, `Star Sports`,
/// `Sky Sports`, `Fox Cricket`, `ESPN`, `TNT`, etc.) for SportsHub cards & detail headers.
class BroadcasterLogoBadge extends StatelessWidget {
  final String network;
  final bool compact;

  const BroadcasterLogoBadge({
    super.key,
    required this.network,
    this.compact = true,
  });

  static ({Color bg, Color accent, String monogram}) _brandStyle(String raw) {
    final n = raw.trim().toLowerCase();
    if (n.contains('willow')) {
      return (
        bg: const Color(0xFF0A3622),
        accent: const Color(0xFF2EE59D),
        monogram: 'W',
      );
    }
    if (n.contains('star sports') || n.contains('hotstar')) {
      return (
        bg: const Color(0xFF0B2559),
        accent: const Color(0xFF47B5FF),
        monogram: '★',
      );
    }
    if (n.contains('sky sports') || n.contains('sky')) {
      return (
        bg: const Color(0xFF1A1F4D),
        accent: const Color(0xFFFF3B5C),
        monogram: 'SKY',
      );
    }
    if (n.contains('fox cricket') || n.contains('fox') || n.contains('fs1')) {
      return (
        bg: const Color(0xFF0B2347),
        accent: const Color(0xFFFFB703),
        monogram: 'FOX',
      );
    }
    if (n.contains('espn')) {
      return (
        bg: const Color(0xFF4B0912),
        accent: const Color(0xFFFF4D6D),
        monogram: 'E',
      );
    }
    if (n.contains('tnt')) {
      return (
        bg: const Color(0xFF142A4C),
        accent: const Color(0xFF00E5FF),
        monogram: 'TNT',
      );
    }
    if (n.contains('sony')) {
      return (
        bg: const Color(0xFF1B193D),
        accent: const Color(0xFFA855F7),
        monogram: 'TEN',
      );
    }
    if (n.contains('dazn')) {
      return (
        bg: const Color(0xFF141820),
        accent: const Color(0xFFE5FF00),
        monogram: 'DZ',
      );
    }
    if (n.contains('bein')) {
      return (
        bg: const Color(0xFF2B124C),
        accent: const Color(0xFFC084FC),
        monogram: 'bN',
      );
    }
    if (n.contains('apple')) {
      return (
        bg: const Color(0xFF1C1F26),
        accent: Colors.white,
        monogram: 'ATV',
      );
    }
    if (n.contains('cbs') || n.contains('nbc') || n.contains('abc')) {
      return (
        bg: const Color(0xFF162238),
        accent: const Color(0xFF38BDF8),
        monogram: raw.trim().substring(0, raw.trim().length >= 3 ? 3 : raw.trim().length).toUpperCase(),
      );
    }
    return (
      bg: const Color(0xFF151E2E),
      accent: const Color(0xFF00E5FF),
      monogram: raw.trim().isNotEmpty ? raw.trim()[0].toUpperCase() : 'TV',
    );
  }

  @override
  Widget build(BuildContext context) {
    final style = _brandStyle(network);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 10,
        vertical: compact ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: style.bg.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: style.accent.withValues(alpha: 0.55),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: style.accent.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              style.monogram,
              style: TextStyle(
                color: style.accent,
                fontSize: compact ? 8.5 : 9.5,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.4,
              ),
            ),
          ),
          const SizedBox(width: 5),
          Text(
            network,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.94),
              fontSize: compact ? 10 : 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
