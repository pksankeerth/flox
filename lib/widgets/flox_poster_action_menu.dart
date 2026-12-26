import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/watchlist_repository.dart';
import '../tv_focus.dart';

bool isPosterContextMenuKey(KeyDownEvent event) {
  if (isTvMenuKey(event.logicalKey)) return true;
  if (event.logicalKey == LogicalKeyboardKey.f10 &&
      HardwareKeyboard.instance.isShiftPressed) {
    return true;
  }
  return false;
}

void setWebPosterContextMenuSuppressed(bool suppress) {
  if (!kIsWeb) return;
  try {
    if (suppress) {
      unawaited(BrowserContextMenu.disableContextMenu());
    } else {
      unawaited(BrowserContextMenu.enableContextMenu());
    }
  } catch (_) {}
}

Future<void> showFloxPosterActionModal({
  required BuildContext context,
  required FloxWatchlistItem item,
  required VoidCallback onOpenDetails,
  VoidCallback? onPlay,
  Future<void> Function()? onRemoveFromWatchlist,
  Future<void> Function()? onAddToWatchlist,
  Future<void> Function()? onRemoveFromContinueWatching,
}) async {
  if (!FloxWatchlistRepository.instance.isLoaded) {
    await FloxWatchlistRepository.instance.load();
  }
  if (!context.mounted) return;

  final inWatchlist = FloxWatchlistRepository.instance
      .contains(item.tmdbId, item.normalizedMediaType);

  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.72),
    builder: (dialogCtx) => _FloxPosterActionDialog(
      item: item,
      inWatchlist: inWatchlist,
      onOpenDetails: () {
        Navigator.of(dialogCtx).pop();
        onOpenDetails();
      },
      onPlay: onPlay == null
          ? null
          : () {
              Navigator.of(dialogCtx).pop();
              onPlay();
            },
      onToggleWatchlist: () async {
        Navigator.of(dialogCtx).pop();
        if (inWatchlist) {
          if (onRemoveFromWatchlist != null) {
            await onRemoveFromWatchlist();
          } else {
            await FloxWatchlistRepository.instance
                .removeItem(item.tmdbId, item.normalizedMediaType);
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  backgroundColor: const Color(0xFF1E293B),
                  content: Text('Removed "${item.title}" from Watchlist'),
                ),
              );
            }
          }
        } else {
          if (onAddToWatchlist != null) {
            await onAddToWatchlist();
          } else {
            await FloxWatchlistRepository.instance.addItem(
              item.copyWith(addedAt: DateTime.now().toUtc()),
            );
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  backgroundColor: const Color(0xFF1E293B),
                  content: Text('Added "${item.title}" to Watchlist'),
                ),
              );
            }
          }
        }
      },
      onRemoveFromContinueWatching: onRemoveFromContinueWatching == null
          ? null
          : () async {
              Navigator.of(dialogCtx).pop();
              await onRemoveFromContinueWatching();
            },
    ),
  );
}

class FloxPosterOverflowButton extends StatelessWidget {
  final VoidCallback onTap;
  final String tooltip;

  const FloxPosterOverflowButton({
    super.key,
    required this.onTap,
    this.tooltip = 'More options',
  });

  @override
  Widget build(BuildContext context) {
    return ExcludeFocus(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          canRequestFocus: false,
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Tooltip(
            message: tooltip,
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.68),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white24),
              ),
              alignment: Alignment.center,
              child: const Icon(
                Icons.more_vert_rounded,
                color: Colors.white,
                size: 16,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FloxPosterActionDialog extends StatefulWidget {
  final FloxWatchlistItem item;
  final bool inWatchlist;
  final VoidCallback onOpenDetails;
  final VoidCallback? onPlay;
  final Future<void> Function() onToggleWatchlist;
  final Future<void> Function()? onRemoveFromContinueWatching;

  const _FloxPosterActionDialog({
    required this.item,
    required this.inWatchlist,
    required this.onOpenDetails,
    required this.onToggleWatchlist,
    this.onPlay,
    this.onRemoveFromContinueWatching,
  });

  @override
  State<_FloxPosterActionDialog> createState() =>
      _FloxPosterActionDialogState();
}

class _FloxPosterActionDialogState extends State<_FloxPosterActionDialog> {
  static const Color _accent = Color(0xFF00D4FF);
  static const Color _mint = Color(0xFF34D399);
  static const Color _danger = Color(0xFFF87171);

  final List<FocusNode> _nodes = <FocusNode>[];

  @override
  void initState() {
    super.initState();
    final count = widget.onPlay != null ? 4 : 3;
    for (int i = 0; i < count; i++) {
      _nodes.add(FocusNode(debugLabel: 'poster_action_$i'));
    }
  }

  @override
  void dispose() {
    for (final node in _nodes) {
      node.dispose();
    }
    super.dispose();
  }

  void _moveFocus(int index) {
    if (index < 0 || index >= _nodes.length) return;
    final node = _nodes[index];
    if (node.canRequestFocus) {
      node.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final posterUrl = widget.item.resolvedPosterUrl;
    final typeLabel = widget.item.isSeries ? 'SERIES' : 'MOVIE';

    final actions = <Widget>[];
    int idx = 0;

    void addAction({
      required IconData icon,
      required String label,
      required Color accentColor,
      required VoidCallback onActivate,
      bool autofocus = false,
    }) {
      final currentIdx = idx++;
      actions.add(
        _PosterActionRowButton(
          focusNode: _nodes[currentIdx],
          autofocus: autofocus,
          icon: icon,
          label: label,
          accentColor: accentColor,
          onTap: onActivate,
          onMoveUp:
              currentIdx > 0 ? () => _moveFocus(currentIdx - 1) : null,
          onMoveDown: currentIdx + 1 < _nodes.length
              ? () => _moveFocus(currentIdx + 1)
              : null,
        ),
      );
    }

    addAction(
      icon: Icons.info_outline_rounded,
      label: 'Open Details',
      accentColor: _accent,
      onActivate: widget.onOpenDetails,
      autofocus: true,
    );

    if (widget.onPlay != null) {
      addAction(
        icon: Icons.play_arrow_rounded,
        label: 'Play',
        accentColor: _mint,
        onActivate: widget.onPlay!,
      );
    }

    addAction(
      icon: widget.inWatchlist
          ? Icons.bookmark_added_rounded
          : Icons.bookmark_add_rounded,
      label: widget.inWatchlist ? 'In Watchlist' : 'Add to Watchlist',
      accentColor: widget.inWatchlist ? _accent : _mint,
      onActivate: () => unawaited(widget.onToggleWatchlist()),
    );

    if (widget.onRemoveFromContinueWatching != null) {
      addAction(
        icon: Icons.delete_outline_rounded,
        label: 'Remove from Continue Watching',
        accentColor: _danger,
        onActivate: () => unawaited(widget.onRemoveFromContinueWatching!()),
      );
    }

    addAction(
      icon: Icons.close_rounded,
      label: 'Cancel',
      accentColor: Colors.white70,
      onActivate: () => Navigator.of(context).pop(),
    );

    return Dialog(
      backgroundColor: const Color(0xFF101624),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Colors.white12),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (posterUrl.isNotEmpty) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.network(
                        posterUrl,
                        width: 48,
                        height: 72,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => _thumbPlaceholder(),
                      ),
                    ),
                    const SizedBox(width: 14),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.item.title.isNotEmpty
                              ? widget.item.title
                              : 'Title',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: (widget.item.isSeries ? _mint : _accent)
                                    .withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: (widget.item.isSeries ? _mint : _accent)
                                      .withValues(alpha: 0.55),
                                ),
                              ),
                              child: Text(
                                typeLabel,
                                style: TextStyle(
                                  color: widget.item.isSeries ? _mint : _accent,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            if (widget.item.releaseYear.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              Text(
                                widget.item.releaseYear,
                                style: const TextStyle(
                                  color: Colors.white60,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(color: Colors.white12, height: 1),
              const SizedBox(height: 12),
              ...actions,
            ],
          ),
        ),
      ),
    );
  }

  Widget _thumbPlaceholder() {
    return Container(
      width: 48,
      height: 72,
      color: const Color(0xFF1A2030),
      alignment: Alignment.center,
      child: const Icon(Icons.movie_creation_outlined,
          color: Colors.white24, size: 22),
    );
  }
}

class _PosterActionRowButton extends StatefulWidget {
  final FocusNode focusNode;
  final bool autofocus;
  final IconData icon;
  final String label;
  final Color accentColor;
  final VoidCallback onTap;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  const _PosterActionRowButton({
    required this.focusNode,
    required this.autofocus,
    required this.icon,
    required this.label,
    required this.accentColor,
    required this.onTap,
    this.onMoveUp,
    this.onMoveDown,
  });

  @override
  State<_PosterActionRowButton> createState() => _PosterActionRowButtonState();
}

class _PosterActionRowButtonState extends State<_PosterActionRowButton> {
  bool _focused = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final active = _focused || _hovered;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Focus(
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        onFocusChange: (hasFocus) {
          if (mounted) setState(() => _focused = hasFocus);
        },
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
              widget.onMoveUp != null) {
            widget.onMoveUp!();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
              widget.onMoveDown != null) {
            widget.onMoveDown!();
            return KeyEventResult.handled;
          }
          if (isTvSelectKey(event.logicalKey)) {
            widget.onTap();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: widget.onTap,
              borderRadius: BorderRadius.circular(12),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: active
                      ? widget.accentColor.withValues(alpha: 0.18)
                      : const Color(0xFF161E2E),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: active ? widget.accentColor : Colors.white12,
                    width: active ? 1.8 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(widget.icon, color: widget.accentColor, size: 20),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        widget.label,
                        style: TextStyle(
                          color: active ? Colors.white : Colors.white.withValues(alpha: 0.9),
                          fontSize: 14,
                          fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
