import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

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

  @override
  void didUpdateWidget(covariant TeamLogoWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.logoUrl != widget.logoUrl) {
      _useCorsProxy = false;
      _failedAll = false;
    }
  }

  String _effectiveUrl() {
    final raw = widget.logoUrl.trim();
    if (raw.isEmpty) return '';
    if (kIsWeb && _useCorsProxy && !raw.contains('wsrv.nl')) {
      return 'https://wsrv.nl/?url=${Uri.encodeComponent(raw)}&w=200&h=200&output=png';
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
    final fontSize = (widget.size * 0.27).clamp(12.0, 26.0);
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            widget.accentColor.withValues(alpha: 0.42),
            secondary.withValues(alpha: 0.28),
          ],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.18),
          width: 1,
        ),
      ),
      child: Center(
        child: Text(
          _initials(),
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: fontSize,
            letterSpacing: 0.6,
          ),
        ),
      ),
    );
  }
}
