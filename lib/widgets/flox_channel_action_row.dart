import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../tv_focus.dart';

/// Shared compact 3-button action capsule (`Favorite`, `Play / Live Waveform`,
/// `Fullscreen`) used by both `IPTV / FLOX LIVE` and `SportsHub Match Detail`.
class FloxChannelActionRow extends StatefulWidget {
  final bool isFavorite;
  final bool isPlaying;
  final VoidCallback onToggleFavorite;
  final VoidCallback onPlayTap;
  final VoidCallback onFullscreenTap;

  final FocusNode? favoriteFocusNode;
  final FocusNode? playFocusNode;
  final FocusNode? fullscreenFocusNode;

  final VoidCallback? onArrowLeftFromFirst;
  final VoidCallback? onArrowRightFromLast;
  final VoidCallback? onArrowUp;
  final VoidCallback? onArrowDown;

  final Color accentColor;
  final Color favoriteColor;
  final double buttonSize;
  final double spacing;

  const FloxChannelActionRow({
    super.key,
    required this.isFavorite,
    required this.isPlaying,
    required this.onToggleFavorite,
    required this.onPlayTap,
    required this.onFullscreenTap,
    this.favoriteFocusNode,
    this.playFocusNode,
    this.fullscreenFocusNode,
    this.onArrowLeftFromFirst,
    this.onArrowRightFromLast,
    this.onArrowUp,
    this.onArrowDown,
    this.accentColor = const Color(0xFF00E5FF),
    this.favoriteColor = const Color(0xFFFBBF24),
    this.buttonSize = 34,
    this.spacing = 6,
  });

  @override
  State<FloxChannelActionRow> createState() => _FloxChannelActionRowState();
}

class _FloxChannelActionRowState extends State<FloxChannelActionRow> {
  FocusNode? _ownedFavFocus;
  FocusNode? _ownedPlayFocus;
  FocusNode? _ownedFullscreenFocus;

  FocusNode get _favFocus =>
      widget.favoriteFocusNode ??
      (_ownedFavFocus ??= FocusNode(debugLabel: 'flox_ch_act_fav'));

  FocusNode get _playFocus =>
      widget.playFocusNode ??
      (_ownedPlayFocus ??= FocusNode(debugLabel: 'flox_ch_act_play'));

  FocusNode get _fullscreenFocus =>
      widget.fullscreenFocusNode ??
      (_ownedFullscreenFocus ??= FocusNode(debugLabel: 'flox_ch_act_fs'));

  @override
  void dispose() {
    _ownedFavFocus?.dispose();
    _ownedPlayFocus?.dispose();
    _ownedFullscreenFocus?.dispose();
    super.dispose();
  }

  void _safeRequestFocus(FocusNode? node) {
    if (!mounted || node == null) return;
    if (node.context != null && node.canRequestFocus) {
      node.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.08),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _CapsuleActionButton(
            focusNode: _favFocus,
            size: widget.buttonSize,
            tooltip:
                widget.isFavorite ? 'Remove Favorite' : 'Add to Favorites',
            active: widget.isFavorite,
            activeColor: widget.favoriteColor,
            focusRingColor: widget.favoriteColor,
            onTap: widget.onToggleFavorite,
            onArrowLeft: widget.onArrowLeftFromFirst,
            onArrowRight: () => _safeRequestFocus(_playFocus),
            onArrowUp: widget.onArrowUp,
            onArrowDown: widget.onArrowDown,
            child: Icon(
              widget.isFavorite
                  ? Icons.star_rounded
                  : Icons.star_outline_rounded,
              size: 18,
              color: widget.isFavorite
                  ? widget.favoriteColor
                  : Colors.white.withValues(alpha: 0.72),
            ),
          ),
          SizedBox(width: widget.spacing),
          _CapsuleActionButton(
            focusNode: _playFocus,
            size: widget.buttonSize,
            tooltip: widget.isPlaying ? 'Playing Preview' : 'Preview Channel',
            active: widget.isPlaying,
            activeColor: widget.accentColor,
            focusRingColor: widget.accentColor,
            onTap: widget.onPlayTap,
            onArrowLeft: () => _safeRequestFocus(_favFocus),
            onArrowRight: () => _safeRequestFocus(_fullscreenFocus),
            onArrowUp: widget.onArrowUp,
            onArrowDown: widget.onArrowDown,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              switchInCurve: Curves.easeOut,
              switchOutCurve: Curves.easeIn,
              child: widget.isPlaying
                  ? FloxLiveWaveformIndicator(
                      key: const ValueKey('waveform_active'),
                      isPlaying: widget.isPlaying,
                      color: widget.accentColor,
                    )
                  : Icon(
                      Icons.play_arrow_rounded,
                      key: const ValueKey('play_idle'),
                      size: 20,
                      color: Colors.white.withValues(alpha: 0.88),
                    ),
            ),
          ),
          SizedBox(width: widget.spacing),
          _CapsuleActionButton(
            focusNode: _fullscreenFocus,
            size: widget.buttonSize,
            tooltip: 'Fullscreen',
            active: false,
            activeColor: widget.accentColor,
            focusRingColor: widget.accentColor,
            onTap: widget.onFullscreenTap,
            onArrowLeft: () => _safeRequestFocus(_playFocus),
            onArrowRight: widget.onArrowRightFromLast,
            onArrowUp: widget.onArrowUp,
            onArrowDown: widget.onArrowDown,
            child: Icon(
              Icons.fullscreen_rounded,
              size: 19,
              color: Colors.white.withValues(alpha: 0.88),
            ),
          ),
        ],
      ),
    );
  }
}

class _CapsuleActionButton extends StatefulWidget {
  final FocusNode focusNode;
  final double size;
  final String tooltip;
  final bool active;
  final Color activeColor;
  final Color focusRingColor;
  final VoidCallback onTap;
  final VoidCallback? onArrowLeft;
  final VoidCallback? onArrowRight;
  final VoidCallback? onArrowUp;
  final VoidCallback? onArrowDown;
  final Widget child;

  const _CapsuleActionButton({
    required this.focusNode,
    required this.size,
    required this.tooltip,
    required this.active,
    required this.activeColor,
    required this.focusRingColor,
    required this.onTap,
    this.onArrowLeft,
    this.onArrowRight,
    this.onArrowUp,
    this.onArrowDown,
    required this.child,
  });

  @override
  State<_CapsuleActionButton> createState() => _CapsuleActionButtonState();
}

class _CapsuleActionButtonState extends State<_CapsuleActionButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: FloxTvFocusable(
        focusNode: widget.focusNode,
        ensureVisible: true,
        onFocusChange: (f) {
          if (mounted && _focused != f) {
            setState(() => _focused = f);
          }
        },
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
              widget.onArrowLeft != null) {
            widget.onArrowLeft!();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowRight &&
              widget.onArrowRight != null) {
            widget.onArrowRight!();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
              widget.onArrowUp != null) {
            widget.onArrowUp!();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
              widget.onArrowDown != null) {
            widget.onArrowDown!();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        onTap: widget.onTap,
        builder: (_, focused) {
          final isFocused = focused || _focused;
          return AnimatedScale(
            duration: const Duration(milliseconds: 100),
            scale: isFocused ? 1.08 : 1.0,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 100),
              width: widget.size,
              height: widget.size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isFocused
                    ? widget.focusRingColor.withValues(alpha: 0.22)
                    : widget.active
                        ? widget.activeColor.withValues(alpha: 0.14)
                        : Colors.transparent,
                border: isFocused
                    ? Border.all(
                        color: widget.focusRingColor,
                        width: 2.0,
                      )
                    : null,
                boxShadow: isFocused
                    ? [
                        BoxShadow(
                          color: widget.focusRingColor.withValues(alpha: 0.42),
                          blurRadius: 10,
                        ),
                      ]
                    : null,
              ),
              child: widget.child,
            ),
          );
        },
      ),
    );
  }
}

/// Lightweight animated equalizer/waveform bars that pause completely when
/// [isPlaying] is false so idle rows consume zero animation ticks on Fire TV.
class FloxLiveWaveformIndicator extends StatefulWidget {
  final bool isPlaying;
  final Color color;
  final double size;

  const FloxLiveWaveformIndicator({
    super.key,
    required this.isPlaying,
    this.color = const Color(0xFF00E5FF),
    this.size = 16,
  });

  @override
  State<FloxLiveWaveformIndicator> createState() =>
      _FloxLiveWaveformIndicatorState();
}

class _FloxLiveWaveformIndicatorState extends State<FloxLiveWaveformIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 680),
    );
    if (widget.isPlaying) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant FloxLiveWaveformIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying != oldWidget.isPlaying) {
      if (widget.isPlaying) {
        _controller.repeat(reverse: true);
      } else {
        _controller.stop();
        _controller.reset();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (_, _) {
          final t = _controller.value;
          final h1 = 0.35 + 0.65 * ((t * 1.0) % 1.0);
          final h2 = 0.35 + 0.65 * (((1.0 - t) * 0.85 + 0.15) % 1.0);
          final h3 = 0.35 + 0.65 * (((t + 0.45) % 1.0));
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _bar(h1),
              const SizedBox(width: 2),
              _bar(h2),
              const SizedBox(width: 2),
              _bar(h3),
            ],
          );
        },
      ),
    );
  }

  Widget _bar(double factor) {
    return Container(
      width: 2.8,
      height: (widget.size * 0.85) * factor.clamp(0.28, 1.0),
      decoration: BoxDecoration(
        color: widget.color,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}
