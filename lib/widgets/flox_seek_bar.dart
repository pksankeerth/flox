import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../tv_focus.dart';

/// Shared D-pad-focusable AND touch/pointer-draggable seek bar used across all
/// seekable OmiaTV players (Movies, Series, Catch-up, Recordings, Trailers, and
/// seekable Live TV with `duration > 0`).
///
/// Features:
/// - Automatically hidden on non-seekable live streams (`duration <= 0`).
/// - Clear focus ring on the track & thumb when focused via D-pad.
/// - Repeated/held Right/Left ramps scrub speed smoothly:
///   `1x -> 2x -> 4x -> 8x -> 16x -> 32x` with a `>> 32x` / `<< 32x` speed pill
///   and live target timestamp preview.
/// - Pressing OK/Select (or pausing input briefly) commits the seek position.
/// - Smooth touch/mouse dragging on Mobile, Tablet, and Web.
class FloxSeekBar extends StatefulWidget {
  final Duration position;
  final Duration duration;
  final FocusNode? focusNode;
  final ValueChanged<Duration> onSeekCommit;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback? onInteraction;
  final Color accentColor;
  final bool autofocus;

  const FloxSeekBar({
    super.key,
    required this.position,
    required this.duration,
    this.focusNode,
    required this.onSeekCommit,
    this.onMoveUp,
    this.onMoveDown,
    this.onInteraction,
    this.accentColor = const Color(0xFF00E5FF),
    this.autofocus = false,
  });

  static const List<int> speedSteps = [1, 2, 4, 8, 16, 32];

  static String formatDuration(Duration d) {
    final safe = d < Duration.zero ? Duration.zero : d;
    final hours = safe.inHours;
    final mins = safe.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = safe.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$mins:$secs';
    }
    return '${safe.inMinutes}:$secs';
  }

  @override
  State<FloxSeekBar> createState() => _FloxSeekBarState();
}

class _FloxSeekBarState extends State<FloxSeekBar> {
  FocusNode? _internalFocusNode;
  bool _focused = false;

  // Active scrub state (shared by D-pad ramp and touch/pointer drag)
  bool _isScrubbing = false;
  bool _isDragging = false;
  Duration _scrubTarget = Duration.zero;
  int _scrubDirection = 0; // -1 backward, +1 forward, 0 idle
  int _speedStepIndex = 0;
  DateTime? _lastStepAt;
  Timer? _autoCommitTimer;

  FocusNode get _effectiveFocusNode =>
      widget.focusNode ??
      (_internalFocusNode ??= FocusNode(debugLabel: 'flox_seek_bar'));

  @override
  void dispose() {
    _autoCommitTimer?.cancel();
    _internalFocusNode?.dispose();
    super.dispose();
  }

  Duration _clampDuration(Duration raw) {
    if (raw < Duration.zero) return Duration.zero;
    if (widget.duration > Duration.zero && raw > widget.duration) {
      return widget.duration;
    }
    return raw;
  }

  void _stepScrub(int direction) {
    if (widget.duration <= Duration.zero) return;
    widget.onInteraction?.call();
    final now = DateTime.now();
    final isContinuous = _isScrubbing &&
        _scrubDirection == direction &&
        _lastStepAt != null &&
        now.difference(_lastStepAt!) < const Duration(milliseconds: 900);

    if (isContinuous) {
      if (_speedStepIndex + 1 < FloxSeekBar.speedSteps.length) {
        _speedStepIndex++;
      }
    } else {
      _speedStepIndex = 0;
    }

    final speed = FloxSeekBar.speedSteps[_speedStepIndex];
    final stepSeconds = 5 * speed;
    final basePos = _isScrubbing ? _scrubTarget : widget.position;
    final nextPos = _clampDuration(
      basePos + Duration(seconds: direction * stepSeconds),
    );

    setState(() {
      _isScrubbing = true;
      _scrubDirection = direction;
      _scrubTarget = nextPos;
      _lastStepAt = now;
    });

    _autoCommitTimer?.cancel();
    _autoCommitTimer = Timer(const Duration(milliseconds: 1200), _commitScrub);
  }

  void _commitScrub() {
    _autoCommitTimer?.cancel();
    _autoCommitTimer = null;
    if (!_isScrubbing) return;
    final target = _clampDuration(_scrubTarget);
    setState(() {
      _isScrubbing = false;
      _isDragging = false;
      _scrubDirection = 0;
      _speedStepIndex = 0;
      _lastStepAt = null;
    });
    widget.onSeekCommit(target);
    widget.onInteraction?.call();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.duration <= Duration.zero) {
      return const SizedBox.shrink();
    }

    final maxMs = widget.duration.inMilliseconds;
    final displayPos =
        (_isScrubbing || _isDragging) ? _scrubTarget : widget.position;
    final clampedMs = displayPos.inMilliseconds.clamp(0, maxMs);
    final activeSpeed = FloxSeekBar.speedSteps[_speedStepIndex];
    final showSpeedBadge = _isScrubbing && _scrubDirection != 0;
    final speedText = _scrubDirection > 0
        ? '>> ${activeSpeed}x'
        : '<< ${activeSpeed}x';

    return Focus(
      focusNode: _effectiveFocusNode,
      autofocus: widget.autofocus,
      onFocusChange: (f) {
        if (mounted && _focused != f) {
          setState(() => _focused = f);
        }
        if (!f && _isScrubbing && !_isDragging) {
          _commitScrub();
        }
      },
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.arrowRight ||
            key == LogicalKeyboardKey.mediaFastForward) {
          _stepScrub(1);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowLeft ||
            key == LogicalKeyboardKey.mediaRewind) {
          _stepScrub(-1);
          return KeyEventResult.handled;
        }
        if (event is KeyDownEvent && isTvSelectKey(key)) {
          if (_isScrubbing) {
            _commitScrub();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        }
        if (event is KeyDownEvent && key == LogicalKeyboardKey.arrowDown) {
          if (_isScrubbing) _commitScrub();
          final onMoveDown = widget.onMoveDown;
          if (onMoveDown != null) {
            onMoveDown();
            return KeyEventResult.handled;
          }
        }
        if (event is KeyDownEvent && key == LogicalKeyboardKey.arrowUp) {
          if (_isScrubbing) _commitScrub();
          final onMoveUp = widget.onMoveUp;
          if (onMoveUp != null) {
            onMoveUp();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: _focused
              ? widget.accentColor.withValues(alpha: 0.1)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: _focused ? widget.accentColor : Colors.transparent,
            width: _focused ? 1.8 : 1.0,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showSpeedBadge || _isDragging)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0E1420),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: widget.accentColor),
                      ),
                      child: Text(
                        showSpeedBadge
                            ? '$speedText  •  ${FloxSeekBar.formatDuration(displayPos)} / ${FloxSeekBar.formatDuration(widget.duration)}'
                            : '${FloxSeekBar.formatDuration(displayPos)} / ${FloxSeekBar.formatDuration(widget.duration)}',
                        style: TextStyle(
                          color: widget.accentColor,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Row(
              children: [
                SizedBox(
                  width: 52,
                  child: Text(
                    FloxSeekBar.formatDuration(displayPos),
                    style: TextStyle(
                      color: _focused || _isScrubbing
                          ? widget.accentColor
                          : Colors.white70,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: _focused ? 5.0 : 3.5,
                      thumbShape: RoundSliderThumbShape(
                        enabledThumbRadius: _focused ? 8.5 : 6.0,
                      ),
                      overlayShape: RoundSliderOverlayShape(
                        overlayRadius: _focused ? 16.0 : 12.0,
                      ),
                      activeTrackColor: widget.accentColor,
                      inactiveTrackColor: Colors.white24,
                      thumbColor: _focused ? Colors.white : widget.accentColor,
                      overlayColor:
                          widget.accentColor.withValues(alpha: 0.25),
                    ),
                    child: Slider(
                      value: clampedMs.toDouble(),
                      min: 0.0,
                      max: maxMs.toDouble(),
                      onChangeStart: (v) {
                        _autoCommitTimer?.cancel();
                        setState(() {
                          _isDragging = true;
                          _scrubTarget = Duration(milliseconds: v.round());
                        });
                        widget.onInteraction?.call();
                      },
                      onChanged: (v) {
                        setState(() {
                          _isDragging = true;
                          _scrubTarget = Duration(milliseconds: v.round());
                        });
                        widget.onInteraction?.call();
                      },
                      onChangeEnd: (v) {
                        final target = Duration(milliseconds: v.round());
                        setState(() {
                          _isDragging = false;
                          _isScrubbing = false;
                          _scrubDirection = 0;
                          _speedStepIndex = 0;
                        });
                        widget.onSeekCommit(target);
                        widget.onInteraction?.call();
                      },
                    ),
                  ),
                ),
                SizedBox(
                  width: 52,
                  child: Text(
                    FloxSeekBar.formatDuration(widget.duration),
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
