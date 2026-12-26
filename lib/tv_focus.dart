import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'flox_typography.dart';
import 'widgets/flox_filter_box_dialog.dart';

const Color kFloxTvAccent = Color(0xFF00D4FF);
const Color kFloxTvAccentLight = Color(0xFF38E8FF);
const Color kFloxTvFocusFill = Color(0xFF00D4FF);
const Color kFloxTvInvertedText = Color(0xFF06121E);
const Color kFloxTvGapColor = Color(0xFF050B14);
const Color kFloxTvBg = Color(0xFF090B10);
const LinearGradient kTvFocusGradient = LinearGradient(
  colors: [kFloxTvAccent, kFloxTvAccentLight],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);
const BoxShadow kFloxTvFocusGlow = BoxShadow(
  color: Color(0x8C00D4FF),
  blurRadius: 14,
  spreadRadius: 1,
);
const List<BoxShadow> kFloxTvDoubleRingShadows = [
  BoxShadow(
    color: Color(0x6600D4FF),
    blurRadius: 14,
    spreadRadius: 5,
  ),
  BoxShadow(
    color: kFloxTvAccent,
    blurRadius: 0,
    spreadRadius: 4.5,
  ),
  BoxShadow(
    color: kFloxTvGapColor,
    blurRadius: 0,
    spreadRadius: 2.5,
  ),
];

/// Reusable high-contrast `#00D4FF` TV focus wrapper (2.5px border, glow,
/// subtle cyan tint, and 1.03x scale lift).
class TvFocusHighlight extends StatelessWidget {
  final Widget? child;
  final Widget Function(BuildContext context, bool focused)? builder;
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

  const TvFocusHighlight({
    super.key,
    this.child,
    this.builder,
    this.onTap,
    this.onLongPress,
    this.onKeyEvent,
    this.onFocusChange,
    this.focusNode,
    this.autofocus = false,
    this.ensureVisible = true,
    this.scaleOnFocus = 1.03,
    this.borderRadius,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      onTap: onTap,
      onLongPress: onLongPress,
      onKeyEvent: onKeyEvent,
      onFocusChange: onFocusChange,
      focusNode: focusNode,
      autofocus: autofocus,
      ensureVisible: ensureVisible,
      scaleOnFocus: scaleOnFocus,
      borderRadius: borderRadius,
      padding: padding,
      builder: builder,
      child: child,
    );
  }
}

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

bool safeRequestFocus(FocusNode? node, {bool Function()? isMounted}) {
  if (node == null) return false;
  if (isMounted != null && !isMounted()) return false;
  try {
    final ctx = node.context;
    if (ctx == null || !ctx.mounted || !node.canRequestFocus) return false;
    node.requestFocus();
    return true;
  } catch (_) {
    return false;
  }
}

void safeEnsureVisible(
  BuildContext? ctx, {
  double alignment = 0.2,
  Duration duration = const Duration(milliseconds: 120),
  Curve curve = Curves.easeOut,
}) {
  if (ctx == null) return;
  try {
    if (!ctx.mounted) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: alignment,
      duration: duration,
      curve: curve,
    );
  } catch (_) {}
}

void restoreFloxFocusNode(FocusNode? node) {
  if (node == null) return;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    safeRequestFocus(node);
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
    this.scaleOnFocus = 1.03,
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
        if (!mounted || !context.mounted || !_focused) return;
        if (!_effectiveFocusNode.hasFocus) return;
        safeEnsureVisible(
          context,
          alignment: 0.2,
          duration: const Duration(milliseconds: 120),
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

    final invertText = widget.focusFillColor == null ||
        widget.focusFillColor == kFloxTvFocusFill;

    Widget wrapInverted(Widget child) {
      if (!_focused || !invertText) return child;
      return IconTheme.merge(
        data: const IconThemeData(color: kFloxTvInvertedText),
        child: DefaultTextStyle.merge(
          style: const TextStyle(
            color: kFloxTvInvertedText,
            fontWeight: FontWeight.w700,
          ),
          child: child,
        ),
      );
    }

    Widget content;
    if (widget.builder != null) {
      content = wrapInverted(widget.builder!(context, _focused));
    } else {
      content = AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        padding: widget.padding,
        decoration: BoxDecoration(
          gradient: _focused && invertText ? kTvFocusGradient : null,
          color: _focused ? focusFill : idleFill,
          borderRadius: radius,
          border: Border.all(
            color: _focused ? focusBorder : idleBorder,
            width: _focused ? 2.0 : 1.0,
          ),
          boxShadow: _focused
              ? (invertText
                  ? kFloxTvDoubleRingShadows
                  : [
                      BoxShadow(
                        color: focusBorder.withValues(alpha: 0.55),
                        blurRadius: 14,
                        spreadRadius: 1,
                      ),
                    ])
              : null,
        ),
        child: wrapInverted(widget.child ?? const SizedBox.shrink()),
      );
    }

    if (widget.scaleOnFocus != 1.0) {
      content = AnimatedScale(
        scale: _focused ? widget.scaleOnFocus : 1.0,
        duration: const Duration(milliseconds: 120),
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
  final IconData? trailingIcon;
  final Color? trailingColor;

  const FloxTvOption({
    required this.value,
    required this.label,
    this.subtitle,
    this.labelColor,
    this.trailingIcon,
    this.trailingColor,
  });
}

Future<T?> showFloxTvPickerModal<T>({
  required BuildContext context,
  required String title,
  required List<FloxTvOption<T>> options,
  required T currentValue,
  FocusNode? returnFocusNode,
}) {
  return showFloxFilterBoxDialog<T>(
    context: context,
    title: title,
    currentValue: currentValue,
    returnFocusNode: returnFocusNode,
    options: [
      for (final opt in options)
        FloxFilterBoxOption<T>(
          value: opt.value,
          label: opt.label,
          subtitle: opt.subtitle,
          labelColor: opt.labelColor,
          trailingIcon: opt.trailingIcon,
          trailingColor: opt.trailingColor,
        ),
    ],
  );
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
        safeRequestFocus(target);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      onFocusChange: (focused) {
        if (focused) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            safeEnsureVisible(
              context,
              alignment: 0.2,
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOut,
            );
          });
        }
      },
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;
        if (isTvBackKey(key)) {
          final kbOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
          if (kbOpen) {
            focusNode.unfocus();
            SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
            return KeyEventResult.handled;
          }
          // Let screen-level Back / PopScope handle navigation cleanly instead
          // of bouncing focus back into another text field.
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
        cursorColor: kFloxTvAccent,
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
              floatingLabelStyle: const TextStyle(
                color: kFloxTvAccent,
                fontSize: FloxTypography.bodyTitleSize,
                fontWeight: FontWeight.w700,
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
                borderSide: const BorderSide(color: kFloxTvAccent, width: 2.5),
              ),
            ),
      ),
    );
  }
}
