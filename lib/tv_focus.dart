import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'flox_typography.dart';

const Color kFloxTvAccent = Color(0xFF38BDF8);
const Color kFloxTvFocusFill = Color(0xFF162032);
const Color kFloxTvBg = Color(0xFF090B10);

bool isTvSelectKey(LogicalKeyboardKey key) {
  return key == LogicalKeyboardKey.select ||
      key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.numpadEnter ||
      key == LogicalKeyboardKey.gameButtonA;
}

bool isTvBackKey(LogicalKeyboardKey key) {
  return key == LogicalKeyboardKey.goBack ||
      key == LogicalKeyboardKey.escape ||
      key == LogicalKeyboardKey.browserBack;
}

bool isTvMenuKey(LogicalKeyboardKey key) {
  return key == LogicalKeyboardKey.contextMenu ||
      key == LogicalKeyboardKey.tvContentsMenu ||
      key == LogicalKeyboardKey.mediaTopMenu ||
      key == LogicalKeyboardKey.gameButtonStart;
}

void restoreFloxFocusNode(FocusNode? node) {
  if (node == null) return;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (node.context != null && node.canRequestFocus) {
      node.requestFocus();
    }
  });
}

Future<T?> showFloxDialogWithFocusRestore<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  FocusNode? returnFocusNode,
}) async {
  final previousFocus = returnFocusNode ?? FocusManager.instance.primaryFocus;
  try {
    return await showDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (dialogContext) => _FloxModalFocusTrap(
        child: builder(dialogContext),
      ),
    );
  } finally {
    restoreFloxFocusNode(previousFocus);
  }
}

class _FloxModalFocusTrap extends StatefulWidget {
  final Widget child;
  const _FloxModalFocusTrap({required this.child});

  @override
  State<_FloxModalFocusTrap> createState() => _FloxModalFocusTrapState();
}

class _FloxModalFocusTrapState extends State<_FloxModalFocusTrap> {
  final FocusScopeNode _scopeNode = FocusScopeNode(
    debugLabel: 'flox_modal_focus_trap',
    traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
  );

  @override
  void dispose() {
    _scopeNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FocusScope(
      node: _scopeNode,
      autofocus: true,
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
              if (FloxTvBackCoordinator.tryDismissActiveTextInput(context)) {
                return KeyEventResult.handled;
              }
              if (Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
                return KeyEventResult.handled;
              }
            }
            return KeyEventResult.ignored;
          },
          child: widget.child,
        ),
      ),
    );
  }
}

class FloxTvBackCoordinator {
  static final List<bool Function()> _handlers = [];

  static bool get hasHandlers => _handlers.isNotEmpty;

  static void register(bool Function() handler) {
    _handlers.remove(handler);
    _handlers.add(handler);
  }

  static void unregister(bool Function() handler) {
    _handlers.remove(handler);
  }

  static bool dispatchTopHandler() {
    for (int i = _handlers.length - 1; i >= 0; i--) {
      try {
        if (_handlers[i]()) return true;
      } catch (_) {}
    }
    return false;
  }

  /// Dismisses active software keyboard / focused EditableText before popping.
  static bool tryDismissActiveTextInput(BuildContext context) {
    final kbOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final focusedWidget = FocusManager.instance.primaryFocus?.context?.widget;
    final isEditableFocused = focusedWidget is EditableText;
    if (kbOpen || isEditableFocused) {
      FocusManager.instance.primaryFocus?.unfocus();
      SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
      return true;
    }
    return false;
  }
}

class FloxTvFocusable extends StatefulWidget {
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final KeyEventResult Function(FocusNode node, KeyEvent event)? onKeyEvent;
  final ValueChanged<bool>? onFocusChange;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool ensureVisible;
  final double scaleOnFocus;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry? padding;
  final Color? focusBorderColor;
  final Color? idleBorderColor;
  final Color? focusFillColor;
  final Color? idleFillColor;
  final Widget Function(BuildContext context, bool focused)? builder;
  final Widget? child;

  const FloxTvFocusable({
    super.key,
    this.onTap,
    this.onLongPress,
    this.onKeyEvent,
    this.onFocusChange,
    this.focusNode,
    this.autofocus = false,
    this.ensureVisible = true,
    this.scaleOnFocus = 1.0,
    this.borderRadius,
    this.padding,
    this.focusBorderColor,
    this.idleBorderColor,
    this.focusFillColor,
    this.idleFillColor,
    this.builder,
    this.child,
  });

  @override
  State<FloxTvFocusable> createState() => _FloxTvFocusableState();
}

class _FloxTvFocusableState extends State<FloxTvFocusable> {
  FocusNode? _internalFocusNode;
  bool _focused = false;
  DateTime? _lastRepeatKeyAt;

  FocusNode get _effectiveFocusNode =>
      widget.focusNode ?? (_internalFocusNode ??= FocusNode());

  @override
  void dispose() {
    _internalFocusNode?.dispose();
    super.dispose();
  }

  void _handleFocusChange(bool focused) {
    if (mounted && _focused != focused) {
      setState(() => _focused = focused);
    }
    widget.onFocusChange?.call(focused);
    if (focused && widget.ensureVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_focused) return;
        if (!_effectiveFocusNode.hasFocus) return;
        Scrollable.ensureVisible(
          context,
          alignment: 0.45,
          duration: const Duration(milliseconds: 65),
          curve: Curves.easeOut,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final radius = widget.borderRadius ?? BorderRadius.circular(12);
    final focusBorder = widget.focusBorderColor ?? kFloxTvAccent;
    final idleBorder =
        widget.idleBorderColor ?? Colors.white.withValues(alpha: 0.12);
    final focusFill = widget.focusFillColor ?? kFloxTvFocusFill;
    final idleFill = widget.idleFillColor ?? Colors.transparent;

    Widget content;
    if (widget.builder != null) {
      content = widget.builder!(context, _focused);
    } else {
      content = AnimatedContainer(
        duration: const Duration(milliseconds: 80),
        curve: Curves.easeOut,
        padding: widget.padding,
        decoration: BoxDecoration(
          color: _focused ? focusFill : idleFill,
          borderRadius: radius,
          border: Border.all(
            color: _focused ? focusBorder : idleBorder,
            width: _focused ? 2.0 : 1.0,
          ),
        ),
        child: widget.child,
      );
    }

    if (widget.scaleOnFocus != 1.0) {
      content = AnimatedScale(
        scale: _focused ? widget.scaleOnFocus : 1.0,
        duration: const Duration(milliseconds: 80),
        curve: Curves.easeOutCubic,
        child: content,
      );
    }

    return RepaintBoundary(
      child: MouseRegion(
        onEnter: (_) {
          if (mounted && !_focused) setState(() => _focused = true);
        },
        onExit: (_) {
          final hasFocus = _effectiveFocusNode.hasFocus;
          if (mounted && _focused != hasFocus) {
            setState(() => _focused = hasFocus);
          }
        },
        child: Focus(
          focusNode: _effectiveFocusNode,
          autofocus: widget.autofocus,
          onFocusChange: _handleFocusChange,
          onKeyEvent: (node, event) {
            if (event is KeyRepeatEvent) {
              final now = DateTime.now();
              if (_lastRepeatKeyAt != null &&
                  now.difference(_lastRepeatKeyAt!) <
                      const Duration(milliseconds: 50)) {
                return KeyEventResult.handled;
              }
              _lastRepeatKeyAt = now;
            }
            if (widget.onKeyEvent != null) {
              final custom = widget.onKeyEvent!(node, event);
              if (custom != KeyEventResult.ignored) return custom;
            }
            if (event is KeyDownEvent &&
                widget.onTap != null &&
                isTvSelectKey(event.logicalKey)) {
              widget.onTap!();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            child: content,
          ),
        ),
      ),
    );
  }
}

class FloxTvOption<T> {
  final T value;
  final String label;
  final String? subtitle;
  final Color? labelColor;

  const FloxTvOption({
    required this.value,
    required this.label,
    this.subtitle,
    this.labelColor,
  });
}

Future<T?> showFloxTvPickerModal<T>({
  required BuildContext context,
  required String title,
  required List<FloxTvOption<T>> options,
  required T currentValue,
  FocusNode? returnFocusNode,
}) async {
  final effectiveReturnNode =
      returnFocusNode ?? FocusManager.instance.primaryFocus;
  try {
    return await showDialog<T>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) {
      return PopScope(
        canPop: true,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
              Navigator.of(ctx).pop();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Dialog(
          backgroundColor: const Color(0xFF0E131F),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: kFloxTvAccent.withValues(alpha: 0.55)),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420, maxHeight: 420),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
              child: FocusTraversalGroup(
                policy: OrderedTraversalPolicy(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.tune_rounded,
                          color: kFloxTvAccent,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.sectionHeaderSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Text(
                          'UP/DOWN • SELECT',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.45),
                            fontSize: FloxTypography.badgeSize,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: options.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final opt = options[index];
                          final isSelected = opt.value == currentValue;
                          return FloxTvFocusable(
                            autofocus: isSelected ||
                                (index == 0 &&
                                    !options
                                        .any((o) => o.value == currentValue)),
                            onTap: () => Navigator.of(ctx).pop(opt.value),
                            builder: (context, focused) => AnimatedContainer(
                              duration: const Duration(milliseconds: 65),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: focused
                                    ? kFloxTvFocusFill
                                    : (isSelected
                                        ? kFloxTvAccent.withValues(alpha: 0.14)
                                        : const Color(0xFF131824)),
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(
                                  color: focused
                                      ? kFloxTvAccent
                                      : (isSelected
                                          ? kFloxTvAccent.withValues(
                                              alpha: 0.45,
                                            )
                                          : Colors.white12),
                                  width: focused ? 2.0 : 1.0,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          opt.label,
                                          style: TextStyle(
                                            color: opt.labelColor ??
                                                (focused || isSelected
                                                    ? Colors.white
                                                    : Colors.white
                                                        .withValues(alpha: 0.85)),
                                            fontSize: FloxTypography.bodyTitleSize,
                                            fontWeight: focused || isSelected
                                                ? FontWeight.w800
                                                : FontWeight.w600,
                                          ),
                                        ),
                                        if (opt.subtitle != null &&
                                            opt.subtitle!.isNotEmpty) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            opt.subtitle!,
                                            style: TextStyle(
                                              color: Colors.white
                                                  .withValues(alpha: 0.55),
                                              fontSize: FloxTypography.subtitleSize,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  if (isSelected)
                                    const Icon(
                                      Icons.check_circle_rounded,
                                      color: kFloxTvAccent,
                                      size: 18,
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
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
    },
    );
  } finally {
    restoreFloxFocusNode(effectiveReturnNode);
  }
}

class FloxTvDialogTextField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final FocusNode? nextFocusNode;
  final FocusNode? prevFocusNode;
  final TextInputAction? textInputAction;
  final String? labelText;
  final String? hintText;
  final IconData? prefixIcon;
  final bool obscureText;
  final bool autofocus;
  final int maxLines;
  final TextInputType? keyboardType;
  final TextStyle? style;
  final InputDecoration? decoration;
  final ValueChanged<String>? onSubmittedExtra;

  const FloxTvDialogTextField({
    super.key,
    required this.controller,
    required this.focusNode,
    this.nextFocusNode,
    this.prevFocusNode,
    this.textInputAction,
    this.labelText,
    this.hintText,
    this.prefixIcon,
    this.obscureText = false,
    this.autofocus = false,
    this.maxLines = 1,
    this.keyboardType,
    this.style,
    this.decoration,
    this.onSubmittedExtra,
  });

  void _dismissAndMove(BuildContext context, FocusNode? target) {
    focusNode.unfocus();
    SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
    if (target != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (target.canRequestFocus) {
          target.requestFocus();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;
        if (isTvBackKey(key)) {
          final kbOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
          if (kbOpen || focusNode.hasFocus) {
            _dismissAndMove(context, prevFocusNode ?? nextFocusNode);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        }
        if (maxLines == 1 && key == LogicalKeyboardKey.arrowDown) {
          if (nextFocusNode != null) {
            _dismissAndMove(context, nextFocusNode);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        }
        if (maxLines == 1 && key == LogicalKeyboardKey.arrowUp) {
          if (prevFocusNode != null) {
            _dismissAndMove(context, prevFocusNode);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        }
        return KeyEventResult.ignored;
      },
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        obscureText: obscureText,
        maxLines: maxLines,
        keyboardType: keyboardType,
        textInputAction: textInputAction ??
            (nextFocusNode != null ? TextInputAction.next : TextInputAction.done),
        onSubmitted: (val) {
          _dismissAndMove(context, nextFocusNode);
          onSubmittedExtra?.call(val);
        },
        style: style ??
            const TextStyle(
              color: Colors.white,
              fontSize: FloxTypography.bodyTitleSize,
            ),
        decoration: decoration ??
            InputDecoration(
              labelText: labelText,
              hintText: hintText,
              prefixIcon: prefixIcon != null
                  ? Icon(prefixIcon, size: 16, color: Colors.white54)
                  : null,
              labelStyle: TextStyle(
                color: Colors.white.withValues(alpha: 0.65),
                fontSize: FloxTypography.bodyTitleSize,
              ),
              hintStyle: TextStyle(
                color: Colors.white.withValues(alpha: 0.35),
                fontSize: FloxTypography.bodyTitleSize,
              ),
              filled: true,
              fillColor: kFloxTvBg,
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: Colors.white12),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: kFloxTvAccent, width: 1.8),
              ),
            ),
      ),
    );
  }
}
