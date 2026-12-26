import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../flox_typography.dart';
import '../tv_focus.dart';

/// Option item rendered inside [FloxFilterBoxDialog].
class FloxFilterBoxOption<T> {
  final T value;
  final String label;
  final String? subtitle;
  final Color? labelColor;
  final IconData? trailingIcon;
  final Color? trailingColor;
  final VoidCallback? onLongPress;

  const FloxFilterBoxOption({
    required this.value,
    required this.label,
    this.subtitle,
    this.labelColor,
    this.trailingIcon,
    this.trailingColor,
    this.onLongPress,
  });
}

/// Centered cyan-bordered modal box filter picker shared across Discover,
/// OTT / Provider Catalogs, IPTV, SportsHub, Watchlist, and Add-ons.
///
/// Features:
/// - `UP/DOWN • SELECT` header badge
/// - Rounded option tiles with active checkmark
/// - Exclusive D-pad focus trap via [FocusTraversalGroup]
/// - `Back` / Escape dismissal with automatic focus restoration
class FloxFilterBoxDialog<T> extends StatelessWidget {
  final String title;
  final List<FloxFilterBoxOption<T>> options;
  final T currentValue;
  final bool Function(T a, T b)? equals;
  final ValueChanged<T> onSelected;
  final int columns;
  final String headerHint;

  const FloxFilterBoxDialog({
    super.key,
    required this.title,
    required this.options,
    required this.currentValue,
    this.equals,
    required this.onSelected,
    this.columns = 1,
    this.headerHint = 'UP/DOWN • SELECT',
  });

  bool _isSame(T a, T b) {
    if (equals != null) return equals!(a, b);
    return a == b;
  }

  @override
  Widget build(BuildContext context) {
    final selectedIdx = options.indexWhere((o) => _isSame(o.value, currentValue));
    final focusIdx = selectedIdx >= 0 ? selectedIdx : 0;

    final screenSize = MediaQuery.sizeOf(context);
    final effectiveCols =
        (columns == 1 && options.length > 4) ? 2 : columns.clamp(1, 3);
    final modalMaxWidth = math.min(
      effectiveCols > 1 ? 740.0 : 540.0,
      math.max(320.0, screenSize.width - 72.0),
    );
    final modalMaxHeight = screenSize.height * 0.78;

    return PopScope(
      canPop: true,
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
            Navigator.of(context).pop();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Dialog(
          backgroundColor: const Color(0xFF0E131F),
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 48, vertical: 28),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: kFloxTvAccent.withValues(alpha: 0.58),
              width: 1.4,
            ),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: modalMaxWidth,
              maxHeight: modalMaxHeight,
            ),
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
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.sectionHeaderSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          flex: 0,
                          child: Text(
                            headerHint,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.48),
                              fontSize: FloxTypography.badgeSize,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Divider(
                      height: 1,
                      color: Colors.white.withValues(alpha: 0.10),
                    ),
                    const SizedBox(height: 10),
                    Flexible(
                      child: effectiveCols > 1
                          ? GridView.builder(
                              shrinkWrap: true,
                              itemCount: options.length,
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: effectiveCols,
                                mainAxisSpacing: 6,
                                crossAxisSpacing: 8,
                                childAspectRatio: effectiveCols == 3 ? 3.8 : 4.3,
                              ),
                              itemBuilder: (itemContext, index) {
                                final opt = options[index];
                                final isSelected =
                                    _isSame(opt.value, currentValue);
                                return _buildOptionTile(
                                  opt: opt,
                                  isSelected: isSelected,
                                  autofocus: index == focusIdx,
                                );
                              },
                            )
                          : ListView.builder(
                              shrinkWrap: true,
                              itemCount: options.length,
                              itemBuilder: (itemContext, index) {
                                final opt = options[index];
                                final isSelected =
                                    _isSame(opt.value, currentValue);
                                return Padding(
                                  padding: EdgeInsets.only(
                                    bottom: index < options.length - 1 ? 8 : 0,
                                  ),
                                  child: _buildOptionTile(
                                    opt: opt,
                                    isSelected: isSelected,
                                    autofocus: index == focusIdx,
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
  }

  Widget _buildOptionTile({
    required FloxFilterBoxOption<T> opt,
    required bool isSelected,
    required bool autofocus,
  }) {
    return Builder(
      builder: (tileCtx) => FloxTvFocusable(
        autofocus: autofocus,
        borderRadius: BorderRadius.circular(11),
        onFocusChange: (focused) {
          if (focused) {
            Scrollable.ensureVisible(
              tileCtx,
              alignment: 0.4,
              duration: const Duration(milliseconds: 90),
            );
          }
        },
        onTap: () => onSelected(opt.value),
        onLongPress: opt.onLongPress,
        builder: (context, focused) => Container(
          padding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 7,
          ),
          decoration: BoxDecoration(
            color: focused
                ? kFloxTvFocusFill
                : (isSelected
                    ? kFloxTvAccent.withValues(alpha: 0.14)
                    : const Color(0xFF131824)),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: focused
                  ? kFloxTvAccent
                  : (isSelected
                      ? kFloxTvAccent.withValues(alpha: 0.45)
                      : Colors.white12),
              width: focused ? 2.0 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      opt.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: focused
                            ? kFloxTvInvertedText
                            : (opt.labelColor ??
                                (isSelected
                                    ? Colors.white
                                    : Colors.white.withValues(alpha: 0.86))),
                        fontSize: FloxTypography.bodyTitleSize,
                        fontWeight: focused || isSelected
                            ? FontWeight.w800
                            : FontWeight.w600,
                      ),
                    ),
                    if (opt.subtitle != null && opt.subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        opt.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.55),
                          fontSize: FloxTypography.subtitleSize,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (opt.trailingIcon != null) ...[
                const SizedBox(width: 8),
                Icon(
                  opt.trailingIcon,
                  color: opt.trailingColor ?? Colors.white54,
                  size: 16,
                ),
              ],
              if (isSelected) ...[
                const SizedBox(width: 8),
                const Icon(
                  Icons.check_circle_rounded,
                  color: kFloxTvAccent,
                  size: 18,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _FloxFilterBoxSelection<T> {
  final T value;
  const _FloxFilterBoxSelection(this.value);
}

/// Shows a centered [FloxFilterBoxDialog] with automatic D-pad focus
/// restoration when dismissed.
Future<T?> showFloxFilterBoxDialog<T>({
  required BuildContext context,
  required String title,
  required List<FloxFilterBoxOption<T>> options,
  required T currentValue,
  bool Function(T a, T b)? equals,
  FocusNode? returnFocusNode,
  int columns = 1,
}) async {
  final result = await showFloxDialogWithFocusRestore<_FloxFilterBoxSelection<T>>(
    context: context,
    barrierDismissible: true,
    returnFocusNode: returnFocusNode,
    builder: (ctx) => FloxFilterBoxDialog<T>(
      title: title,
      options: options,
      currentValue: currentValue,
      equals: equals,
      columns: columns,
      onSelected: (value) =>
          Navigator.of(ctx).pop(_FloxFilterBoxSelection<T>(value)),
    ),
  );
  return result?.value;
}
