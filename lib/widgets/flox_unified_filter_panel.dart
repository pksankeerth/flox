import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../flox_typography.dart';
import '../tv_focus.dart';

/// Descriptor for a single filter tile in the shared compact 2x2 / 2-column
/// unified filter panel used across TMDB, Cinemeta, and installed addons.
class FloxUnifiedFilterSlot {
  final IconData icon;
  final String label;
  final String valueLabel;
  final bool active;
  final VoidCallback onTap;

  const FloxUnifiedFilterSlot({
    required this.icon,
    required this.label,
    required this.valueLabel,
    this.active = false,
    required this.onTap,
  });
}

/// Opens the standardized compact 2-column filter panel exposing the same core
/// filters (`Type`, `Genre`, `Country / Language`, `Year`, `Rating`, `Sort`)
/// across TMDB, Cinemeta, and installed addon sources.
Future<void> showFloxUnifiedFilterPanel({
  required BuildContext context,
  required String title,
  required List<FloxUnifiedFilterSlot> slots,
  VoidCallback? onResetAll,
}) {
  return showFloxDialogWithFocusRestore<void>(
    context: context,
    builder: (dialogCtx) => _FloxUnifiedFilterPanelDialog(
      title: title,
      slots: slots,
      onResetAll: onResetAll,
    ),
  );
}

class _FloxUnifiedFilterPanelDialog extends StatelessWidget {
  final String title;
  final List<FloxUnifiedFilterSlot> slots;
  final VoidCallback? onResetAll;

  const _FloxUnifiedFilterPanelDialog({
    required this.title,
    required this.slots,
    this.onResetAll,
  });

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final dialogWidth = (screenWidth * 0.72).clamp(320.0, 620.0);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
            Navigator.of(context).pop();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Container(
          width: dialogWidth,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xF50E1422),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.16),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.65),
                blurRadius: 32,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.tune_rounded,
                    color: kFloxTvAccent,
                    size: 20,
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
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  if (onResetAll != null)
                    FloxTvFocusable(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        Navigator.of(context).pop();
                        onResetAll!();
                      },
                      builder: (_, focused) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: focused
                              ? const Color(0xFFF59E0B).withValues(alpha: 0.25)
                              : Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: focused
                                ? const Color(0xFFF59E0B)
                                : Colors.white24,
                          ),
                        ),
                        child: const Text(
                          'Reset',
                          style: TextStyle(
                            color: Color(0xFFFCD34D),
                            fontSize: FloxTypography.badge,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 3.1,
                ),
                itemCount: slots.length,
                itemBuilder: (ctx, i) {
                  final slot = slots[i];
                  return FloxTvFocusable(
                    autofocus: i == 0,
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      Navigator.of(context).pop();
                      slot.onTap();
                    },
                    builder: (_, focused) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: focused
                            ? const Color(0xFF1B2740)
                            : (slot.active
                                ? kFloxTvAccent.withValues(alpha: 0.14)
                                : const Color(0xFF121826)),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: focused
                              ? kFloxTvAccent
                              : (slot.active
                                  ? kFloxTvAccent.withValues(alpha: 0.55)
                                  : Colors.white12),
                          width: focused ? 2.2 : 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            slot.icon,
                            size: 18,
                            color: focused || slot.active
                                ? kFloxTvAccent
                                : Colors.white60,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  slot.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.62),
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  slot.valueLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: FloxTypography.bodyTitleSize,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: Colors.white38,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: FloxTvFocusable(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => Navigator.of(context).pop(),
                  builder: (_, focused) => Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: focused
                          ? kFloxTvAccent
                          : Colors.white.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Done',
                      style: TextStyle(
                        color: focused ? Colors.black : Colors.white,
                        fontSize: FloxTypography.bodyTitleSize,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
