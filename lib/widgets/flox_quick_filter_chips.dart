import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../flox_typography.dart';
import '../profile_storage.dart';
import '../services/media_taxonomy.dart';
import '../services/parental_control_service.dart';
import '../settings_theme_store.dart';
import '../tv_focus.dart';
import 'flox_filter_box_dialog.dart';

/// Compact, D-pad focusable Font Size quick filter chip (`8, 9, 10, 11, 12`)
/// shared across main catalog screens. Persists globally via
/// [FloxExtendedSettingsStore] + [FloxProfileStorage.saveConnections].
class FloxFontSizeFilterChip extends StatelessWidget {
  final FocusNode? focusNode;
  final VoidCallback? onMoveLeft;
  final VoidCallback? onMoveRight;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final double height;
  final BorderRadius? borderRadius;

  const FloxFontSizeFilterChip({
    super.key,
    this.focusNode,
    this.onMoveLeft,
    this.onMoveRight,
    this.onMoveUp,
    this.onMoveDown,
    this.height = 38,
    this.borderRadius,
  });

  static const List<({int value, String label, String subtitle})> _choices = [
    (value: 8, label: '8 (Compact)', subtitle: 'Maximum content density'),
    (value: 9, label: '9 (Small)', subtitle: 'Slightly smaller UI text'),
    (value: 10, label: '10 (Default)', subtitle: 'Standard 10-foot TV scale'),
    (value: 11, label: '11 (Large)', subtitle: 'Easier reading from distance'),
    (value: 12, label: '12 (Extra Large)', subtitle: 'Largest UI text scale'),
  ];

  static Future<void> openPicker(
    BuildContext context, {
    FocusNode? returnFocusNode,
  }) async {
    final current = FloxExtendedSettingsStore.appFontSize.clamp(8, 12);
    final picked = await showFloxFilterBoxDialog<int>(
      context: context,
      title: 'Font Size',
      currentValue: current,
      returnFocusNode: returnFocusNode,
      options: [
        for (final c in _choices)
          FloxFilterBoxOption<int>(
            value: c.value,
            label: c.label,
            subtitle: c.subtitle,
          ),
      ],
    );
    if (picked == null || picked == current) return;
    FloxExtendedSettingsStore.appFontSize = picked.clamp(8, 12);
    FloxExtendedSettingsStore.notifyChanged();
    unawaited(FloxProfileStorage.saveConnections());
  }

  @override
  Widget build(BuildContext context) {
    final radius = borderRadius ?? BorderRadius.circular(20);
    return ValueListenableBuilder<int>(
      valueListenable: FloxExtendedSettingsStore.revision,
      builder: (context, _, _) {
        final current = FloxExtendedSettingsStore.appFontSize.clamp(8, 12);
        final isDefault = current == 10;
        return FloxTvFocusable(
          focusNode: focusNode,
          borderRadius: radius,
          onTap: () => openPicker(context, returnFocusNode: focusNode),
          onKeyEvent: (_, event) {
            if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
              return KeyEventResult.ignored;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
                onMoveLeft != null) {
              onMoveLeft!();
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowRight &&
                onMoveRight != null) {
              onMoveRight!();
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
                onMoveUp != null) {
              onMoveUp!();
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
                onMoveDown != null) {
              onMoveDown!();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          builder: (_, focused) => AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: focused ? kFloxTvFocusFill : const Color(0xFF131824),
              borderRadius: radius,
              border: Border.all(
                color: focused
                    ? kFloxTvAccent
                    : (!isDefault
                        ? kFloxTvAccent.withValues(alpha: 0.55)
                        : Colors.white24),
                width: focused ? 2.0 : 1.0,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.format_size_rounded,
                  size: 15,
                  color: focused ? kFloxTvAccent : Colors.white70,
                ),
                const SizedBox(width: 6),
                Text(
                  'Text: $current',
                  style: TextStyle(
                    color: focused ? Colors.white : Colors.white70,
                    fontSize: FloxTypography.badge,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 3),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 15,
                  color: focused ? kFloxTvAccent : Colors.white54,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Standardized, PIN-aware Ratings / Maturity filter dropdown chip shared
/// across Home, OTT Hub, Movies, Series, IPTV, Watchlist, and Search.
class FloxRatingsFilterChip extends StatelessWidget {
  final FocusNode? focusNode;
  final VoidCallback? onMoveLeft;
  final VoidCallback? onMoveRight;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback? onChanged;
  final double height;
  final BorderRadius? borderRadius;

  const FloxRatingsFilterChip({
    super.key,
    this.focusNode,
    this.onMoveLeft,
    this.onMoveRight,
    this.onMoveUp,
    this.onMoveDown,
    this.onChanged,
    this.height = 38,
    this.borderRadius,
  });

  static String currentLabel() {
    final profile = FloxProfileStorage.activeProfileNotifier.value;
    final unlocked = ParentalControlService.instance.isAdultUnlocked;
    final maxR = ParentalControlService.instance.effectiveMaxRating;

    if (profile?.role == ProfileRole.kid) {
      return 'Ratings: <= ${maxR.isEmpty ? 'PG' : maxR}';
    }
    if (maxR == 'NR') {
      return 'Ratings: Unrated / NR';
    }
    if (unlocked) {
      return maxR.isEmpty ? 'Ratings: All (18+)' : 'Ratings: <= $maxR';
    }
    return maxR.isEmpty ? 'Ratings: <= PG-13' : 'Ratings: <= $maxR';
  }

  /// Shared helper indicating whether mature tiers (`18+`, `R / TV-MA (17+)`)
  /// are currently locked behind a profile PIN or Kid restriction.
  static bool isMatureTierLocked() {
    final profile = FloxProfileStorage.activeProfileNotifier.value;
    if (profile?.role == ProfileRole.kid) return true;
    return !ParentalControlService.instance.isAdultUnlocked;
  }

  /// Shared helper indicating whether a canonical [FloxGenreOption] should be
  /// shown with a padlock icon and require PIN unlock before selection.
  static bool isGenreLocked(FloxGenreOption genre) =>
      genre.includeAdult && isMatureTierLocked();

  /// Shared helper indicating whether a raw/canonical genre label should be
  /// shown with a padlock icon and require PIN unlock before selection.
  static bool isGenreNameLocked(String label) =>
      ParentalControlService.instance.isAdultLabel(label) &&
      isMatureTierLocked();

  /// Uniform PIN-gate check for selecting an adult/erotic genre on any screen.
  /// Returns `true` if allowed (non-adult genre, non-PIN adult profile, or
  /// PIN successfully verified), or `false` if cancelled / Kid profile.
  static Future<bool> ensureGenreUnlocked(
    BuildContext context,
    String genreLabel, {
    FloxProfile? profile,
  }) async {
    if (!ParentalControlService.instance.isAdultLabel(genreLabel)) {
      return true;
    }
    return promptUnlockWithPin(
      context,
      profile: profile,
      reason: 'Enter profile PIN to unlock $genreLabel genre & 18+ content.',
    );
  }

  /// Shared padlock/PIN prompt helper used uniformly across Home, Discover,
  /// OTT Hub, Provider Catalogs, Movies, Series, IPTV VOD, Watchlist & Search.
  static Future<bool> promptUnlockWithPin(
    BuildContext context, {
    FloxProfile? profile,
    String reason = 'Enter profile PIN to unlock 17+ / 18+ maturity ratings.',
  }) async {
    final target = profile ??
        FloxProfileStorage.activeProfileNotifier.value ??
        await FloxProfileStorage.getActiveProfile();
    if (!context.mounted || target == null) return false;
    if (target.role == ProfileRole.kid) return false;
    if (!target.hasPin) {
      ParentalControlService.instance.syncFromProfile(target);
      return true;
    }
    if (ParentalControlService.instance.isAdultUnlocked) return true;
    return _promptPinAndUnlock(context, target, reason: reason);
  }

  static Future<bool> _promptPinAndUnlock(
    BuildContext context,
    FloxProfile profile, {
    String reason = 'Enter profile PIN to unlock 17+ / 18+ maturity ratings.',
  }) async {
    final ctrl = TextEditingController();
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => FocusScope(
        autofocus: true,
        child: StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            backgroundColor: const Color(0xFF131824),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: kFloxTvAccent.withValues(alpha: 0.45)),
            ),
            title: Text(
              'PIN Required — ${profile.name}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: FloxTypography.sectionHeaderSize,
                fontWeight: FontWeight.w800,
              ),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  reason,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.7),
                    fontSize: FloxTypography.bodyTitleSize,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: FloxTypography.sectionHeaderSize,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Enter profile PIN',
                    hintStyle: TextStyle(
                      color: Colors.white.withValues(alpha: 0.35),
                    ),
                    errorText: error,
                    filled: true,
                    fillColor: const Color(0xFF090B10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Colors.white12),
                    ),
                  ),
                  onSubmitted: (_) {
                    if (FloxProfileStorage.verifyProfilePin(profile, ctrl.text)) {
                      Navigator.pop(ctx, true);
                    } else {
                      setDialogState(() => error = 'Incorrect PIN');
                    }
                  },
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text(
                  'Cancel',
                  style: TextStyle(color: Colors.white70),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: kFloxTvAccent,
                  foregroundColor: Colors.black,
                ),
                onPressed: () {
                  if (FloxProfileStorage.verifyProfilePin(profile, ctrl.text)) {
                    Navigator.pop(ctx, true);
                  } else {
                    setDialogState(() => error = 'Incorrect PIN');
                  }
                },
                child: const Text(
                  'Unlock',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    ctrl.dispose();
    if (ok == true) {
      await FloxProfileStorage.setAdultUnlocked(profile.id, true);
      return true;
    }
    return false;
  }

  static Future<void> openPicker(
    BuildContext context, {
    FocusNode? returnFocusNode,
    VoidCallback? onChanged,
  }) async {
    final profile = FloxProfileStorage.activeProfileNotifier.value ??
        await FloxProfileStorage.getActiveProfile();
    if (!context.mounted || profile == null) return;
    final isKid = profile.role == ProfileRole.kid;
    final unlocked = ParentalControlService.instance.isAdultUnlocked;
    final maxR = ParentalControlService.instance.effectiveMaxRating;

    final currentVal = unlocked
        ? (maxR.isEmpty ? 'UNRESTRICTED' : maxR)
        : (maxR.isEmpty ? 'PG-13' : maxR);

    final options = isKid
        ? const <FloxFilterBoxOption<String>>[
            FloxFilterBoxOption<String>(
              value: 'PG',
              label: '<= PG / TV-PG (Kids)',
              subtitle: 'Family & kids titles up to PG',
            ),
            FloxFilterBoxOption<String>(
              value: 'G',
              label: '<= G / TV-G (All Ages)',
              subtitle: 'All-ages & U-rated titles only',
            ),
          ]
        : <FloxFilterBoxOption<String>>[
            FloxFilterBoxOption<String>(
              value: 'UNRESTRICTED',
              label: 'All / Unrestricted (18+)',
              subtitle: unlocked
                  ? 'Show all titles including 18+'
                  : 'PIN required to unlock',
              trailingIcon: profile.hasPin
                  ? (unlocked
                      ? Icons.lock_open_rounded
                      : Icons.lock_outline_rounded)
                  : null,
              trailingColor: unlocked
                  ? const Color(0xFF34D399)
                  : const Color(0xFFFBBF24),
            ),
            FloxFilterBoxOption<String>(
              value: 'R',
              label: '<= R / TV-MA (17+)',
              subtitle: unlocked
                  ? 'Mature 17+ / R-rated content'
                  : 'PIN required to unlock',
              trailingIcon: profile.hasPin
                  ? (unlocked
                      ? Icons.lock_open_rounded
                      : Icons.lock_outline_rounded)
                  : null,
              trailingColor: unlocked
                  ? const Color(0xFF34D399)
                  : const Color(0xFFFBBF24),
            ),
            const FloxFilterBoxOption<String>(
              value: 'PG-13',
              label: '<= PG-13 / TV-14',
              subtitle: 'Teen 13+ & family content',
            ),
            const FloxFilterBoxOption<String>(
              value: 'PG',
              label: '<= PG / TV-PG',
              subtitle: 'Parental guidance suggested',
            ),
            const FloxFilterBoxOption<String>(
              value: 'G',
              label: '<= G / TV-G',
              subtitle: 'All-ages & U-rated titles only',
            ),
            const FloxFilterBoxOption<String>(
              value: 'NR',
              label: 'Unrated / NR',
              subtitle: 'Include unrated / not-rated titles',
            ),
            if (unlocked && profile.hasPin)
              const FloxFilterBoxOption<String>(
                value: 'LOCK',
                label: 'Lock Adult Content (<= PG-13)',
                subtitle: 'Re-lock 17+/18+ titles for this session',
                trailingIcon: Icons.lock_outline_rounded,
                trailingColor: Color(0xFFFBBF24),
              ),
          ];

    final picked = await showFloxFilterBoxDialog<String>(
      context: context,
      title: 'Ratings & Maturity',
      currentValue: currentVal,
      returnFocusNode: returnFocusNode,
      options: options,
    );
    if (!context.mounted || picked == null) return;

    if (picked == 'LOCK') {
      await FloxProfileStorage.setAdultUnlocked(profile.id, false);
      onChanged?.call();
      return;
    }

    if ((picked == 'UNRESTRICTED' || picked == 'R') &&
        !unlocked &&
        profile.hasPin) {
      final didUnlock = await _promptPinAndUnlock(context, profile);
      if (!didUnlock || !context.mounted) return;
    }

    final nextRating = picked == 'UNRESTRICTED' ? '' : picked;
    await FloxProfileStorage.setProfileMaxRating(profile.id, nextRating);
    onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final radius = borderRadius ?? BorderRadius.circular(20);
    return ValueListenableBuilder<FloxProfile?>(
      valueListenable: FloxProfileStorage.activeProfileNotifier,
      builder: (context, profile, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: ParentalControlService.instance.isAdultUnlockedNotifier,
          builder: (context, unlocked, _) {
            final label = currentLabel();
            final isRestricted = !unlocked ||
                (ParentalControlService.instance.effectiveMaxRating.isNotEmpty);
            return FloxTvFocusable(
              focusNode: focusNode,
              borderRadius: radius,
              onTap: () => openPicker(
                context,
                returnFocusNode: focusNode,
                onChanged: onChanged,
              ),
              onKeyEvent: (_, event) {
                if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                  return KeyEventResult.ignored;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
                    onMoveLeft != null) {
                  onMoveLeft!();
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowRight &&
                    onMoveRight != null) {
                  onMoveRight!();
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
                    onMoveUp != null) {
                  onMoveUp!();
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
                    onMoveDown != null) {
                  onMoveDown!();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              builder: (_, focused) => AnimatedContainer(
                duration: const Duration(milliseconds: 100),
                height: height,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: focused
                      ? kFloxTvFocusFill
                      : const Color(0xFF131824),
                  borderRadius: radius,
                  border: Border.all(
                    color: focused ? kFloxTvAccent : Colors.white24,
                    width: focused ? 2.0 : 1.0,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      (profile?.hasPin == true ||
                              profile?.role == ProfileRole.kid)
                          ? (unlocked
                              ? Icons.lock_open_rounded
                              : Icons.lock_outline_rounded)
                          : Icons.shield_outlined,
                      size: 14,
                      color: focused
                          ? kFloxTvAccent
                          : ((profile?.hasPin == true ||
                                      profile?.role == ProfileRole.kid) &&
                                  !unlocked &&
                                  isRestricted
                              ? const Color(0xFFFBBF24)
                              : Colors.white70),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: TextStyle(
                        color: focused ? Colors.white : Colors.white70,
                        fontSize: FloxTypography.badge,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 3),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 15,
                      color: focused ? kFloxTvAccent : Colors.white54,
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
