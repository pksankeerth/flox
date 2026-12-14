import 'dart:async';
import 'package:flutter/material.dart';

/// Lightweight 1-second ticking real-time local clock widget.
///
/// Renders `HH:MM:SS` in tabular figures alongside a local date + timezone
/// label. Used in both the Sports HUB header and the live IPTV player HUD.
class LiveClockWidget extends StatefulWidget {
  final bool compact;
  final Color accentColor;
  final Color? backgroundColor;

  const LiveClockWidget({
    super.key,
    this.compact = false,
    this.accentColor = const Color(0xFF00E5FF),
    this.backgroundColor,
  });

  @override
  State<LiveClockWidget> createState() => _LiveClockWidgetState();
}

class _LiveClockWidgetState extends State<LiveClockWidget> {
  static const List<String> _weekdays = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  static const List<String> _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  late DateTime _now;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _now = DateTime.now();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _formatTime(DateTime dt) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  String _formatDateTz(DateTime dt) {
    final wd = _weekdays[(dt.weekday - 1).clamp(0, 6)];
    final mo = _months[(dt.month - 1).clamp(0, 11)];
    final tz = dt.timeZoneName.trim();
    final tzLabel = tz.isNotEmpty && tz.length <= 6
        ? tz
        : _formatUtcOffset(dt.timeZoneOffset);
    return '$wd, $mo ${dt.day} • $tzLabel';
  }

  String _formatUtcOffset(Duration offset) {
    final sign = offset.isNegative ? '-' : '+';
    final abs = offset.abs();
    final h = abs.inHours.toString().padLeft(2, '0');
    final m = (abs.inMinutes % 60).toString().padLeft(2, '0');
    return 'UTC$sign$h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final timeStr = _formatTime(_now);
    final dateTzStr = _formatDateTz(_now);
    final bg = widget.backgroundColor ??
        (widget.compact
            ? Colors.black.withValues(alpha: 0.56)
            : const Color(0xFF0F172A).withValues(alpha: 0.85));

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: widget.compact ? 11 : 14,
        vertical: widget.compact ? 6 : 8,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(widget.compact ? 10 : 12),
        border: Border.all(
          color: widget.accentColor.withValues(
            alpha: widget.compact ? 0.35 : 0.45,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: widget.accentColor.withValues(alpha: 0.12),
            blurRadius: 12,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: widget.accentColor,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: widget.accentColor.withValues(alpha: 0.7),
                  blurRadius: 6,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                timeStr,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: widget.compact ? 13.5 : 15.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                dateTzStr,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.72),
                  fontSize: widget.compact ? 10 : 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
