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
                cacheWidth: (widget.size * 2.5).round().clamp(96, 320),
                cacheHeight: (widget.size * 2.5).round().clamp(96, 320),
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

/// Real global league emblem widget for SportsHub's left LEAGUES rail.
/// Wraps emblems in a subtle light-translucent pill so dark crests stay readable
/// on dark blue cards, retries via `wsrv.nl` on Web CORS failure, and falls back
/// to a crisp stylized league monogram badge.
class LeagueLogoWidget extends StatefulWidget {
  final String leagueId;
  final String leagueLabel;
  final String logoUrl;
  final bool selected;
  final double size;

  const LeagueLogoWidget({
    super.key,
    required this.leagueId,
    required this.leagueLabel,
    required this.logoUrl,
    this.selected = false,
    this.size = 26,
  });

  @override
  State<LeagueLogoWidget> createState() => _LeagueLogoWidgetState();
}

class _LeagueLogoWidgetState extends State<LeagueLogoWidget> {
  bool _useCorsProxy = false;
  bool _failedAll = false;

  @override
  void didUpdateWidget(covariant LeagueLogoWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.logoUrl != widget.logoUrl ||
        oldWidget.leagueId != widget.leagueId) {
      _useCorsProxy = false;
      _failedAll = false;
    }
  }

  String _effectiveUrl() {
    final raw = widget.logoUrl.trim();
    if (raw.isEmpty) return '';
    if (kIsWeb && _useCorsProxy && !raw.contains('wsrv.nl')) {
      return 'https://wsrv.nl/?url=${Uri.encodeComponent(raw)}&w=120&h=120&output=png';
    }
    return raw;
  }

  void _handleImageError() {
    if (!mounted) return;
    final raw = widget.logoUrl.trim();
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

  static ({String code, Color bg, Color fg}) _monogramFor(
    String id,
    String label,
  ) {
    return switch (id) {
      'nfl' => (code: 'NFL', bg: const Color(0xFF013369), fg: Colors.white),
      'nba' => (code: 'NBA', bg: const Color(0xFF1D428A), fg: Colors.white),
      'mlb' => (code: 'MLB', bg: const Color(0xFF002D72), fg: Colors.white),
      'nhl' => (code: 'NHL', bg: const Color(0xFF111827), fg: Colors.white),
      'mls' => (code: 'MLS', bg: const Color(0xFF1E293B), fg: Colors.white),
      'ufc' => (code: 'UFC', bg: const Color(0xFFD20A0A), fg: Colors.white),
      'premier_league' => (
        code: 'EPL',
        bg: const Color(0xFF38003C),
        fg: Colors.white
      ),
      'champions_league' => (
        code: 'UCL',
        bg: const Color(0xFF0A1E5E),
        fg: Colors.white
      ),
      'eredivisie' => (
        code: 'ERE',
        bg: const Color(0xFF00387B),
        fg: Colors.white
      ),
      'f1' => (code: 'F1', bg: const Color(0xFFE10600), fg: Colors.white),
      'afl' => (code: 'AFL', bg: const Color(0xFF002B5C), fg: Colors.white),
      'nrl' => (code: 'NRL', bg: const Color(0xFF0B3D2E), fg: Colors.white),
      'rugby' => (code: 'RUG', bg: const Color(0xFF133863), fg: Colors.white),
      'cricket_uk' => (
        code: 'ICC',
        bg: const Color(0xFF0E3A5D),
        fg: Colors.white
      ),
      'cricket_bbl' => (
        code: 'BBL',
        bg: const Color(0xFF007B8A),
        fg: Colors.white
      ),
      'cricket_in' => (
        code: 'IPL',
        bg: const Color(0xFF19398A),
        fg: Colors.white
      ),
      'isl' => (code: 'ISL', bg: const Color(0xFF0A2463), fg: Colors.white),
      'pro_kabaddi' => (
        code: 'PKL',
        bg: const Color(0xFFB45309),
        fg: Colors.white
      ),
      _ => (
        code: label.trim().isNotEmpty
            ? label.trim().substring(0, label.trim().length >= 3 ? 3 : label.trim().length).toUpperCase()
            : 'SP',
        bg: const Color(0xFF1E293B),
        fg: Colors.white,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final effectiveUrl = _effectiveUrl();
    final mono = _monogramFor(widget.leagueId, widget.leagueLabel);
    final cachePx = (widget.size * 3).round().clamp(64, 192);

    return Container(
      width: widget.size,
      height: widget.size,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: effectiveUrl.isNotEmpty && !_failedAll
            ? Colors.white.withValues(alpha: widget.selected ? 0.14 : 0.08)
            : mono.bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: widget.selected
              ? const Color(0xFF00E5FF)
              : Colors.white.withValues(alpha: 0.18),
          width: widget.selected ? 1.3 : 0.8,
        ),
      ),
      child: effectiveUrl.isNotEmpty && !_failedAll
          ? Image.network(
              effectiveUrl,
              key: ValueKey('league_logo_${widget.leagueId}_$effectiveUrl'),
              fit: BoxFit.contain,
              cacheWidth: cachePx,
              cacheHeight: cachePx,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, _, _) {
                _handleImageError();
                return _buildMonogram(mono);
              },
            )
          : _buildMonogram(mono),
    );
  }

  Widget _buildMonogram(({String code, Color bg, Color fg}) mono) {
    return Container(
      decoration: BoxDecoration(
        color: mono.bg,
        borderRadius: BorderRadius.circular(4),
      ),
      alignment: Alignment.center,
      child: Text(
        mono.code,
        maxLines: 1,
        style: TextStyle(
          color: mono.fg,
          fontSize: widget.size * 0.34,
          fontWeight: FontWeight.w900,
          letterSpacing: -0.3,
        ),
      ),
    );
  }
}
