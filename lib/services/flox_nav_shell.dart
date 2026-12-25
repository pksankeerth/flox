import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../flox_logo.dart';
import '../flox_media_engine.dart';
import '../flox_platform_io.dart';
import '../flox_typography.dart';
import '../flox_version_service.dart';
import '../iptv_ingestion.dart';
import '../profile_screen.dart';
import '../profile_storage.dart';
import '../tv_focus.dart';
import 'update_service.dart';

class FloxMenuEntry {
  final String label;
  final IconData icon;
  final bool hasSubmenu;
  const FloxMenuEntry({
    required this.label,
    required this.icon,
    this.hasSubmenu = false,
  });
}

enum FloxSubmenuTarget {
  ottSports,
  ottIndian,
  ottGlobal,
  iptvLive,
  iptvMovies,
  iptvSeries,
  iptvCatchup,
  iptvMultiView,
  watchlistSaved,
  watchlistContinue,
}

const List<FloxMenuEntry> kFloxMenuEntries = [
  FloxMenuEntry(label: 'Search', icon: Icons.search_rounded),
  FloxMenuEntry(label: 'Home', icon: Icons.home_rounded),
  FloxMenuEntry(label: 'OTT Hub', icon: Icons.apps_rounded, hasSubmenu: true),
  FloxMenuEntry(label: 'Discover', icon: Icons.explore_outlined),
  FloxMenuEntry(label: 'IPTV', icon: Icons.live_tv_rounded, hasSubmenu: true),
  FloxMenuEntry(label: 'SportsHub', icon: Icons.sports_soccer_rounded),
  FloxMenuEntry(label: 'Addons', icon: Icons.extension_rounded),
  FloxMenuEntry(
    label: 'Watchlist',
    icon: Icons.bookmark_rounded,
    hasSubmenu: true,
  ),
  FloxMenuEntry(label: 'Settings', icon: Icons.settings_rounded),
];

/// Global navigation, 1x/2x/3x Back state machine, anywhere-in-app Left Menu
/// Drawer with focus memory, and 26px bottom hint bar controller.
class FloxNavShell extends ChangeNotifier {
  FloxNavShell._();
  static final FloxNavShell instance = FloxNavShell._();

  GlobalKey<NavigatorState>? navigatorKey;
  ValueChanged<int>? onSelectMenuIndex;
  ValueChanged<FloxSubmenuTarget>? onSelectSubmenuTarget;
  VoidCallback? onResetToHome;

  int _selectedMenuIndex = 1;
  int get selectedMenuIndex => _selectedMenuIndex;

  bool _shellVisible = false;
  bool get shellVisible => _shellVisible;

  bool _isMenuOpen = false;
  bool get isMenuOpen => _isMenuOpen;

  int _fullScreenVideoDepth = 0;
  bool get isFullScreenVideo => _fullScreenVideoDepth > 0;

  int _pushedSubRouteDepth = 0;
  bool _settingsSubPageOpen = false;
  bool get isSubScreen => _pushedSubRouteDepth > 0 || _settingsSubPageOpen;

  bool _isModalPopupOpen = false;
  bool get isModalPopupOpen => _isModalPopupOpen;

  final ValueNotifier<int> hintPulseNotifier = ValueNotifier<int>(0);

  bool Function()? _activeIsAtFirstItem;
  VoidCallback? _activeFocusFirstItem;

  FocusNode? _savedFocusNode;
  DateTime? _lastBackAt;
  int _backStreak = 0;
  bool _openedMenuViaBack = false;
  bool _isExitDialogOpen = false;
  bool get isExitDialogOpen => _isExitDialogOpen;
  DateTime? _exitDialogOpenedAt;
  bool get isExitDialogWithinDebounce {
    final openedAt = _exitDialogOpenedAt;
    if (openedAt == null) return false;
    return DateTime.now().difference(openedAt) <
        const Duration(milliseconds: 400);
  }
  bool _isExitingApp = false;
  bool get isExitingApp => _isExitingApp;

  void attachHomeShell({
    required GlobalKey<NavigatorState> navKey,
    required ValueChanged<int> onSelectMenu,
    ValueChanged<FloxSubmenuTarget>? onSelectSubmenu,
  }) {
    navigatorKey = navKey;
    onSelectMenuIndex = onSelectMenu;
    onSelectSubmenuTarget = onSelectSubmenu;
    _shellVisible = true;
    notifyListeners();
    pulseBottomHint();
  }

  void setSelectedMenuIndex(int index) {
    if (_selectedMenuIndex == index) return;
    _selectedMenuIndex = index;
    notifyListeners();
    pulseBottomHint();
  }

  void setSettingsSubPageOpen(bool open) {
    if (_settingsSubPageOpen == open) return;
    _settingsSubPageOpen = open;
    notifyListeners();
    pulseBottomHint();
  }

  void pushFullScreenVideo() {
    _fullScreenVideoDepth++;
    notifyListeners();
  }

  void popFullScreenVideo() {
    if (_fullScreenVideoDepth > 0) {
      _fullScreenVideoDepth--;
      notifyListeners();
      if (_fullScreenVideoDepth == 0) {
        pulseBottomHint();
      }
    }
  }

  void updateSubRouteDepth(int depth) {
    if (_pushedSubRouteDepth == depth) return;
    _pushedSubRouteDepth = depth;
    notifyListeners();
  }

  void updateModalPopupOpen(bool open) {
    if (_isModalPopupOpen == open) return;
    _isModalPopupOpen = open;
    notifyListeners();
  }

  void pulseBottomHint() {
    if (!_shellVisible || _isExitDialogOpen || _isModalPopupOpen) {
      return;
    }
    hintPulseNotifier.value = hintPulseNotifier.value + 1;
  }

  void registerTopLevelFocusAnchor({
    required bool Function() isAtFirstItem,
    required VoidCallback focusFirstItem,
  }) {
    _activeIsAtFirstItem = isAtFirstItem;
    _activeFocusFirstItem = focusFirstItem;
  }

  void clearTopLevelFocusAnchor(VoidCallback focusFirstItem) {
    if (_activeFocusFirstItem == focusFirstItem) {
      _activeIsAtFirstItem = null;
      _activeFocusFirstItem = null;
    }
  }

  void resetBackStreak() {
    _backStreak = 0;
    _lastBackAt = null;
    _openedMenuViaBack = false;
  }

  /// Pops any pushed sub-routes (e.g. stale Movie Details or Settings screens)
  /// back to the root `FloxHomeScreen` shell route.
  void clearPushedRoutesToRoot() {
    final nav = navigatorKey?.currentState;
    if (nav != null && nav.canPop()) {
      nav.popUntil((route) => route.isFirst);
    }
  }

  void selectMenuFromDrawer(int index) {
    final nav = navigatorKey?.currentState;
    if (_isMenuOpen && nav != null && nav.canPop()) {
      _isMenuOpen = false;
      nav.pop();
    }
    _isMenuOpen = false;
    _savedFocusNode = null;
    resetBackStreak();

    // Clear any stale pushed sub-routes (e.g. DetailsScreen, SettingsScreen,
    // SportsMatchDetail) so switching from Settings -> IPTV never reveals a
    // stale Movie Details route underneath.
    if (nav != null && nav.canPop()) {
      nav.popUntil((route) => route.isFirst);
    }
    FocusManager.instance.primaryFocus?.unfocus();

    _selectedMenuIndex = index;
    _settingsSubPageOpen = false;
    onSelectMenuIndex?.call(index);
    notifyListeners();
    pulseBottomHint();
  }

  void selectSubmenuFromDrawer(int parentMenuIndex, FloxSubmenuTarget target) {
    final nav = navigatorKey?.currentState;
    if (_isMenuOpen && nav != null && nav.canPop()) {
      _isMenuOpen = false;
      nav.pop();
    }
    _isMenuOpen = false;
    _savedFocusNode = null;
    resetBackStreak();

    if (nav != null && nav.canPop()) {
      nav.popUntil((route) => route.isFirst);
    }
    FocusManager.instance.primaryFocus?.unfocus();

    _selectedMenuIndex = parentMenuIndex;
    _settingsSubPageOpen = false;
    onSelectSubmenuTarget?.call(target);
    notifyListeners();
    pulseBottomHint();
  }

  void openMenuDrawer(
    BuildContext context, {
    FocusNode? returnFocusNode,
    bool fromBackKey = false,
  }) {
    if (_isMenuOpen || isFullScreenVideo) return;
    final nav = navigatorKey?.currentState ?? Navigator.of(context, rootNavigator: true);
    _savedFocusNode = returnFocusNode ?? FocusManager.instance.primaryFocus;
    _isMenuOpen = true;
    _openedMenuViaBack = fromBackKey;
    notifyListeners();
    pulseBottomHint();

    unawaited(
      nav.push<void>(
        PageRouteBuilder<void>(
          opaque: false,
          barrierDismissible: true,
          barrierColor: Colors.black.withValues(alpha: 0.65),
          transitionDuration: const Duration(milliseconds: 140),
          reverseTransitionDuration: const Duration(milliseconds: 110),
          settings: const RouteSettings(name: '__flox_menu_drawer__'),
          pageBuilder: (_, _, _) => _FloxMenuDrawerOverlay(
            initialIndex: _selectedMenuIndex.clamp(0, kFloxMenuEntries.length - 1),
          ),
          transitionsBuilder: (_, animation, _, child) {
            final slide = Tween<Offset>(
              begin: const Offset(-0.18, 0),
              end: Offset.zero,
            ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic));
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(position: slide, child: child),
            );
          },
        ),
      ).whenComplete(() {
        final wasOpen = _isMenuOpen;
        _isMenuOpen = false;
        _openedMenuViaBack = false;
        notifyListeners();
        if (wasOpen) {
          _restoreSavedFocus();
        }
      }),
    );
  }

  void closeMenuDrawer({bool restoreFocus = true}) {
    if (!_isMenuOpen) return;
    _isMenuOpen = false;
    _openedMenuViaBack = false;
    final nav = navigatorKey?.currentState;
    if (nav != null && nav.canPop()) {
      nav.pop();
    }
    notifyListeners();
    pulseBottomHint();
    if (restoreFocus) {
      _restoreSavedFocus();
    }
  }

  void _restoreSavedFocus() {
    final target = _savedFocusNode;
    _savedFocusNode = null;
    if (target == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (target.context != null && target.canRequestFocus) {
        target.requestFocus();
        final ctx = target.context;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            alignment: 0.45,
            duration: const Duration(milliseconds: 100),
            curve: Curves.easeOut,
          );
        }
      }
    });
  }

  /// Standardized 1x / 2x / 3x Back handler for top-level screens and open drawer.
  void handleTopLevelBack(BuildContext context) {
    if (_isExitDialogOpen || _isExitingApp || isExitDialogWithinDebounce) {
      return;
    }
    if (FloxTvBackCoordinator.dispatchTopHandler()) {
      resetBackStreak();
      return;
    }
    if (FloxTvBackCoordinator.tryDismissActiveTextInput(context)) {
      resetBackStreak();
      return;
    }

    final now = DateTime.now();
    if (_lastBackAt == null ||
        now.difference(_lastBackAt!) > const Duration(seconds: 2)) {
      _backStreak = 0;
    }
    _lastBackAt = now;
    _backStreak++;

    void showBackToast(String message) {
      final navCtx = navigatorKey?.currentContext ?? context;
      final messenger = ScaffoldMessenger.maybeOf(navCtx);
      if (messenger == null) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(milliseconds: 1800),
            behavior: SnackBarBehavior.floating,
            backgroundColor: const Color(0xFF0E131F),
            content: Text(
              message,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        );
    }

    if (_isMenuOpen) {
      if (_backStreak >= 3) {
        _backStreak = 0;
        ScaffoldMessenger.maybeOf(navigatorKey?.currentContext ?? context)
            ?.hideCurrentSnackBar();
        unawaited(showExitConfirmation(context));
        return;
      }
      if (_backStreak == 2 && _openedMenuViaBack) {
        // User pressed Back twice rapidly to reach menu; wait for 3rd press to exit.
        showBackToast('Press Back once more to exit');
        return;
      }
      // 1x Back inside menu returns directly to the saved poster/screen.
      closeMenuDrawer(restoreFocus: true);
      return;
    }

    // Top-level screen (menu closed):
    if (_backStreak >= 3) {
      _backStreak = 0;
      ScaffoldMessenger.maybeOf(navigatorKey?.currentContext ?? context)
          ?.hideCurrentSnackBar();
      unawaited(showExitConfirmation(context));
      return;
    }

    if (_backStreak == 2) {
      showBackToast('Press Back once more to exit');
      openMenuDrawer(context, fromBackKey: true);
      return;
    }

    showBackToast('Press Back 2 more times to exit');

    // 1x Back: jump to 1st item on screen, or open Left Menu Drawer if already on 1st item.
    final atFirst = _activeIsAtFirstItem?.call() ?? false;
    if (atFirst) {
      openMenuDrawer(context, fromBackKey: true);
    } else if (_activeFocusFirstItem != null) {
      _activeFocusFirstItem!.call();
    } else {
      openMenuDrawer(context, fromBackKey: true);
    }
  }

  Future<void> showExitConfirmation(BuildContext context) async {
    if (_isExitDialogOpen || _isExitingApp) return;
    _isExitDialogOpen = true;
    _exitDialogOpenedAt = DateTime.now();
    notifyListeners();
    final navCtx = navigatorKey?.currentContext ?? context;
    final previousFocus = FocusManager.instance.primaryFocus;
    try {
      await showDialog<void>(
        context: navCtx,
        barrierDismissible: false,
        builder: (dialogCtx) => PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (isExitDialogWithinDebounce) return;
            resetBackStreak();
            if (Navigator.of(dialogCtx).canPop()) {
              Navigator.of(dialogCtx).pop();
            }
          },
          child: FocusScope(
            autofocus: true,
            child: FocusTraversalGroup(
              policy: OrderedTraversalPolicy(),
              child: Focus(
                canRequestFocus: false,
                onKeyEvent: (_, event) {
                  if (isTvBackKey(event.logicalKey)) {
                    if (event is KeyDownEvent && !isExitDialogWithinDebounce) {
                      resetBackStreak();
                      if (Navigator.of(dialogCtx).canPop()) {
                        Navigator.of(dialogCtx).pop();
                      }
                    }
                    // Consume all Back key events (KeyDown/KeyRepeat/KeyUp)
                    // so trailing KeyUpEvent from the 3rd Back press never leaks.
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: AlertDialog(
                  backgroundColor: const Color(0xFF0E131F),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: kFloxTvAccent.withValues(alpha: 0.45),
                    ),
                  ),
                  title: const Row(
                    children: [
                      Icon(
                        Icons.power_settings_new_rounded,
                        color: kFloxTvAccent,
                        size: 20,
                      ),
                      SizedBox(width: 10),
                      Text(
                        'Exit OmiaTV?',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: FloxTypography.sectionHeaderSize,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  content: Text(
                    'Do you want to close OmiaTV?',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.78),
                      fontSize: FloxTypography.bodyTitleSize,
                    ),
                  ),
                  actions: [
                    FloxTvFocusable(
                      autofocus: true,
                      borderRadius: BorderRadius.circular(10),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 9,
                      ),
                      idleFillColor: const Color(0xFF3B1520),
                      focusFillColor: const Color(0xFFDC2626),
                      focusBorderColor: const Color(0xFFFCA5A5),
                      onTap: () {
                        Navigator.of(dialogCtx).pop();
                        unawaited(exitApplication());
                      },
                      child: const Text(
                        'Exit',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: FloxTypography.bodyTitleSize,
                        ),
                      ),
                    ),
                    FloxTvFocusable(
                      borderRadius: BorderRadius.circular(10),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 9,
                      ),
                      idleFillColor: const Color(0xFF151C2C),
                      focusFillColor: kFloxTvFocusFill,
                      onTap: () {
                        resetBackStreak();
                        Navigator.of(dialogCtx).pop();
                      },
                      child: const Text(
                        'Stay',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: FloxTypography.bodyTitleSize,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    } finally {
      _isExitDialogOpen = false;
      _exitDialogOpenedAt = null;
      resetBackStreak();
      notifyListeners();
      if (!_isExitingApp) {
        restoreFloxFocusNode(previousFocus);
      }
    }
  }

  /// Bypasses any swallowing PopScope, stops active playback, and cleanly exits
  /// the application on Android / Fire TV without requiring Force Stop.
  Future<void> exitApplication() async {
    _isExitingApp = true;
    _isExitDialogOpen = false;
    _exitDialogOpenedAt = null;
    resetBackStreak();
    if (_isMenuOpen) {
      closeMenuDrawer(restoreFocus: false);
    }
    notifyListeners();
    try {
      FloxPlayerService.instance.cancelPendingOpens();
      await FloxPlayerService.instance.stop();
    } catch (_) {}
    try {
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    } catch (_) {}
    if (!kIsWeb) {
      try {
        const systemChannel = MethodChannel('com.flox.app.flox/system');
        await systemChannel
            .invokeMethod<bool>('clearTempCache')
            .timeout(const Duration(milliseconds: 1400));
      } catch (_) {}
    }
    await SystemNavigator.pop();
    exitFloxApp();
  }
}

final RouteObserver<ModalRoute<void>> floxRouteObserver =
    RouteObserver<ModalRoute<void>>();

class FloxNavRouteObserver extends NavigatorObserver {
  final List<Route<dynamic>> _stack = [];

  void _sync() {
    int subDepth = 0;
    bool hasModalPopup = false;
    for (int i = 0; i < _stack.length; i++) {
      final r = _stack[i];
      if (r is PopupRoute) {
        if (r.settings.name != '__flox_menu_drawer__') {
          hasModalPopup = true;
        }
        continue;
      }
      if (i == 0) continue;
      if (r.settings.name == '__flox_menu_drawer__') continue;
      subDepth++;
    }
    FloxNavShell.instance.updateSubRouteDepth(subDepth);
    FloxNavShell.instance.updateModalPopupOpen(hasModalPopup);
    if (!hasModalPopup) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        FloxNavShell.instance.pulseBottomHint();
      });
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.add(route);
    _sync();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _sync();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _sync();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final idx = oldRoute != null ? _stack.indexOf(oldRoute) : -1;
    if (idx >= 0 && newRoute != null) {
      _stack[idx] = newRoute;
    } else {
      if (oldRoute != null) _stack.remove(oldRoute);
      if (newRoute != null) _stack.add(newRoute);
    }
    _sync();
  }
}

/// Slim 26px translucent bottom remote-navigation hint footer bar that
/// auto-hides after 4s of inactivity and collapses cleanly when hidden.
class FloxBottomHintBar extends StatefulWidget {
  const FloxBottomHintBar({super.key});

  @override
  State<FloxBottomHintBar> createState() => _FloxBottomHintBarState();
}

class _FloxBottomHintBarState extends State<FloxBottomHintBar> {
  static const Duration _autoHideDuration = Duration(milliseconds: 3500);

  bool _visible = false;
  bool _collapsed = true;
  bool _wasFullScreen = false;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    FloxNavShell.instance.hintPulseNotifier.addListener(_onPulse);
    FloxNavShell.instance.addListener(_onShellChanged);
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointerRoute);
    _wasFullScreen = FloxNavShell.instance.isFullScreenVideo;
    if (FloxNavShell.instance.shellVisible && !_wasFullScreen) {
      _showTemporarily();
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _hideTimer = null;
    FloxNavShell.instance.hintPulseNotifier.removeListener(_onPulse);
    FloxNavShell.instance.removeListener(_onShellChanged);
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointerRoute);
    super.dispose();
  }

  void _onPointerRoute(PointerEvent event) {
    if (event is PointerDownEvent) {
      _showTemporarily();
    }
  }

  void _onPulse() {
    _showTemporarily();
  }

  void _onShellChanged() {
    final shell = FloxNavShell.instance;
    final blocked = !shell.shellVisible ||
        shell.isExitDialogOpen ||
        shell.isModalPopupOpen;
    if (blocked && _visible) {
      _hideNow();
      return;
    }
    if (shell.isFullScreenVideo != _wasFullScreen) {
      _wasFullScreen = shell.isFullScreenVideo;
      if (_wasFullScreen) {
        // Hide smoothly during uninterrupted playback; reappear briefly on key/controls.
        _hideNow();
      }
    }
  }

  bool _onHardwareKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final shell = FloxNavShell.instance;
    if (!shell.shellVisible ||
        shell.isExitDialogOpen ||
        shell.isModalPopupOpen) {
      return false;
    }
    final key = event.logicalKey;
    final isRemoteKey = key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight ||
        isTvSelectKey(key) ||
        isTvBackKey(key) ||
        isTvMenuKey(key) ||
        key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.mediaPlay ||
        key == LogicalKeyboardKey.mediaPause ||
        key == LogicalKeyboardKey.mediaStop ||
        key == LogicalKeyboardKey.mediaRewind ||
        key == LogicalKeyboardKey.mediaFastForward;
    if (isRemoteKey) {
      _showTemporarily();
    }
    return false;
  }

  void _showTemporarily() {
    if (!mounted) return;
    final shell = FloxNavShell.instance;
    if (!shell.shellVisible ||
        shell.isExitDialogOpen ||
        shell.isModalPopupOpen) {
      return;
    }
    _hideTimer?.cancel();
    if (!_visible || _collapsed) {
      setState(() {
        _visible = true;
        _collapsed = false;
      });
    }
    _hideTimer = Timer(_autoHideDuration, () {
      if (mounted && _visible) {
        setState(() => _visible = false);
      }
    });
  }

  void _hideNow() {
    _hideTimer?.cancel();
    _hideTimer = null;
    if (mounted && (_visible || !_collapsed)) {
      setState(() {
        _visible = false;
        _collapsed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: FloxNavShell.instance,
      builder: (_, _) {
        final shell = FloxNavShell.instance;
        final canShow = shell.shellVisible &&
            !shell.isExitDialogOpen &&
            !shell.isModalPopupOpen;
        final isShown = canShow && _visible;

        final String hintText;
        if (shell.isFullScreenVideo) {
          hintText =
              'Back: Exit Player  •  OK / Up / Down: Controls  •  Left / Right: Seek';
        } else if (shell.isMenuOpen) {
          hintText =
              'OK: Open Screen  •  Right / Back: Return to Poster  •  3× Back: Exit';
        } else if (shell.isSubScreen) {
          hintText =
              'Back: Previous Screen  •  ☰ / 2× Back: Menu  •  OK: Select';
        } else {
          hintText =
              'Back: First Item  •  2× Back: Menu  •  3× Back: Exit  •  OK: Select';
        }

        return ExcludeFocus(
          child: IgnorePointer(
            ignoring: true,
            child: Visibility(
              visible: isShown || !_collapsed,
              child: AnimatedSlide(
                offset: isShown ? Offset.zero : const Offset(0, 1),
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: isShown ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  onEnd: () {
                    if (mounted && !isShown && !_collapsed) {
                      setState(() => _collapsed = true);
                    }
                  },
                  child: Container(
                    height: 26,
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    decoration: BoxDecoration(
                      color: const Color(0xDC080B12),
                      border: Border(
                        top: BorderSide(
                          color: Colors.white.withValues(alpha: 0.08),
                          width: 0.8,
                        ),
                      ),
                    ),
                    child: Center(
                      child: Text(
                        hintText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.68),
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.3,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Opaque top-left Menu button usable on any screen.
class FloxMenuHeaderButton extends StatelessWidget {
  final FocusNode? focusNode;
  final VoidCallback? onMoveRight;
  final VoidCallback? onMoveDown;
  final String label;

  const FloxMenuHeaderButton({
    super.key,
    this.focusNode,
    this.onMoveRight,
    this.onMoveDown,
    this.label = 'Menu',
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: focusNode,
      borderRadius: BorderRadius.circular(18),
      idleFillColor: const Color(0xF0111622),
      focusFillColor: kFloxTvFocusFill,
      idleBorderColor: Colors.white.withValues(alpha: 0.16),
      focusBorderColor: kFloxTvAccent,
      onTap: () => FloxNavShell.instance.openMenuDrawer(
        context,
        returnFocusNode: focusNode,
      ),
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.arrowRight &&
            onMoveRight != null) {
          onMoveRight!();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
            onMoveDown != null) {
          onMoveDown!();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.menu_rounded, color: Colors.white, size: 16),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: FloxTypography.subtitleSize,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

/// Standardized compact (`38x38`) top-left `<-` arrow button for all IPTV
/// top-level screens (opens main navigation rail) and sub-screens (pops cleanly).
/// Supports both D-pad focus (high-contrast cyan ring) and touch/mouse click.
class FloxCompactBackButton extends StatelessWidget {
  final FocusNode? focusNode;
  final VoidCallback onPressed;
  final KeyEventResult Function(FocusNode node, KeyEvent event)? onKeyEvent;
  final bool autofocus;
  final String tooltip;

  const FloxCompactBackButton({
    super.key,
    this.focusNode,
    required this.onPressed,
    this.onKeyEvent,
    this.autofocus = false,
    this.tooltip = 'Back',
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: FloxTvFocusable(
        focusNode: focusNode,
        autofocus: autofocus,
        onKeyEvent: onKeyEvent,
        borderRadius: BorderRadius.circular(10),
        idleFillColor: const Color(0xFF141B29),
        focusFillColor: kFloxTvFocusFill,
        idleBorderColor: Colors.white.withValues(alpha: 0.16),
        focusBorderColor: kFloxTvAccent,
        onTap: onPressed,
        child: const SizedBox(
          width: 38,
          height: 38,
          child: Center(
            child: Icon(
              Icons.arrow_back_rounded,
              color: Colors.white,
              size: 19,
            ),
          ),
        ),
      ),
    );
  }
}

/// Opaque top-left Back button for sub-screens.
class FloxBackHeaderButton extends StatelessWidget {
  final FocusNode? focusNode;
  final VoidCallback onPressed;
  final String label;
  final bool autofocus;

  const FloxBackHeaderButton({
    super.key,
    this.focusNode,
    required this.onPressed,
    this.label = 'Back',
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: focusNode,
      autofocus: autofocus,
      borderRadius: BorderRadius.circular(18),
      idleFillColor: const Color(0xF0111622),
      focusFillColor: kFloxTvFocusFill,
      idleBorderColor: Colors.white.withValues(alpha: 0.16),
      focusBorderColor: kFloxTvAccent,
      onTap: onPressed,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 16),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: FloxTypography.subtitleSize,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _FloxMenuDrawerOverlay extends StatefulWidget {
  final int initialIndex;
  const _FloxMenuDrawerOverlay({required this.initialIndex});

  @override
  State<_FloxMenuDrawerOverlay> createState() => _FloxMenuDrawerOverlayState();
}

class _FloxSubmenuItem {
  final String label;
  final IconData icon;
  final FloxSubmenuTarget? target;
  final bool isBackItem;

  const _FloxSubmenuItem({
    required this.label,
    required this.icon,
    this.target,
    this.isBackItem = false,
  });
}

const Map<int, ({String title, List<_FloxSubmenuItem> items})>
    _kFloxFlyoutMenus = {
  2: (
    title: 'OTT Hub',
    items: [
      _FloxSubmenuItem(
        label: 'Sports',
        icon: Icons.sports_rounded,
        target: FloxSubmenuTarget.ottSports,
      ),
      _FloxSubmenuItem(
        label: 'Indian OTT',
        icon: Icons.tv_rounded,
        target: FloxSubmenuTarget.ottIndian,
      ),
      _FloxSubmenuItem(
        label: 'Global OTT',
        icon: Icons.public_rounded,
        target: FloxSubmenuTarget.ottGlobal,
      ),
      _FloxSubmenuItem(
        label: '← Back to Menu',
        icon: Icons.arrow_back_rounded,
        isBackItem: true,
      ),
    ],
  ),
  4: (
    title: 'IPTV',
    items: [
      _FloxSubmenuItem(
        label: 'IPTV (Live TV)',
        icon: Icons.live_tv_rounded,
        target: FloxSubmenuTarget.iptvLive,
      ),
      _FloxSubmenuItem(
        label: 'Movies',
        icon: Icons.movie_outlined,
        target: FloxSubmenuTarget.iptvMovies,
      ),
      _FloxSubmenuItem(
        label: 'Series',
        icon: Icons.video_library_rounded,
        target: FloxSubmenuTarget.iptvSeries,
      ),
      _FloxSubmenuItem(
        label: 'Catchup',
        icon: Icons.replay_circle_filled_outlined,
        target: FloxSubmenuTarget.iptvCatchup,
      ),
      _FloxSubmenuItem(
        label: 'MultiView',
        icon: Icons.grid_view_rounded,
        target: FloxSubmenuTarget.iptvMultiView,
      ),
      _FloxSubmenuItem(
        label: '← Back to Menu',
        icon: Icons.arrow_back_rounded,
        isBackItem: true,
      ),
    ],
  ),
  7: (
    title: 'Watchlist',
    items: [
      _FloxSubmenuItem(
        label: 'Watchlist',
        icon: Icons.bookmark_rounded,
        target: FloxSubmenuTarget.watchlistSaved,
      ),
      _FloxSubmenuItem(
        label: 'Continuous Screening',
        icon: Icons.play_circle_outline_rounded,
        target: FloxSubmenuTarget.watchlistContinue,
      ),
      _FloxSubmenuItem(
        label: '← Back to Menu',
        icon: Icons.arrow_back_rounded,
        isBackItem: true,
      ),
    ],
  ),
};

class _FloxMenuDrawerOverlayState extends State<_FloxMenuDrawerOverlay> {
  late final List<FocusNode> _itemNodes;
  late final Map<int, List<FocusNode>> _flyoutNodesByParent;
  final FocusNode _profileNode = FocusNode(debugLabel: 'global_drawer_profile');
  late int _focusedIndex;
  int? _openFlyoutParentIndex;
  int _focusedFlyoutIndex = 0;
  bool _profileFocused = false;
  FloxProfile? _profile;
  Timer? _clockTimer;

  @override
  void initState() {
    super.initState();
    _focusedIndex = widget.initialIndex;
    _itemNodes = List.generate(
      kFloxMenuEntries.length,
      (i) => FocusNode(debugLabel: 'global_drawer_item_$i'),
    );
    _flyoutNodesByParent = {
      for (final entry in _kFloxFlyoutMenus.entries)
        entry.key: List.generate(
          entry.value.items.length,
          (i) => FocusNode(debugLabel: 'global_drawer_flyout_${entry.key}_$i'),
        ),
    };
    unawaited(_loadProfile());
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _requestFocusSafe(_itemNodes[_focusedIndex]);
    });
  }

  Future<void> _loadProfile() async {
    final p = await FloxProfileStorage.getActiveProfile();
    if (mounted) setState(() => _profile = p);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    for (final n in _itemNodes) {
      n.dispose();
    }
    for (final nodes in _flyoutNodesByParent.values) {
      for (final n in nodes) {
        n.dispose();
      }
    }
    _profileNode.dispose();
    super.dispose();
  }

  void _requestFocusSafe(FocusNode node) {
    if (!mounted) return;
    if (node.context != null && node.canRequestFocus) {
      node.requestFocus();
    }
  }

  void _openFlyout(int parentIndex) {
    final flyoutNodes = _flyoutNodesByParent[parentIndex];
    if (flyoutNodes == null || flyoutNodes.isEmpty) return;
    setState(() {
      _profileFocused = false;
      _focusedIndex = parentIndex;
      _openFlyoutParentIndex = parentIndex;
      _focusedFlyoutIndex = 0;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _openFlyoutParentIndex != parentIndex) return;
      _requestFocusSafe(flyoutNodes.first);
    });
  }

  void _closeFlyout() {
    final parentIndex = _openFlyoutParentIndex;
    if (parentIndex == null) return;
    setState(() {
      _openFlyoutParentIndex = null;
      _focusedFlyoutIndex = 0;
      _profileFocused = false;
      _focusedIndex = parentIndex;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _requestFocusSafe(_itemNodes[parentIndex]);
    });
  }

  void _activateFlyoutItem(int parentIndex, _FloxSubmenuItem item) {
    if (item.isBackItem || item.target == null) {
      _closeFlyout();
      return;
    }
    FloxNavShell.instance.selectSubmenuFromDrawer(parentIndex, item.target!);
  }

  String _formattedClock() {
    final now = DateTime.now();
    final h12 = now.hour % 12 == 0 ? 12 : now.hour % 12;
    final m = now.minute.toString().padLeft(2, '0');
    final suffix = now.hour >= 12 ? 'PM' : 'AM';
    return '$h12:$m $suffix';
  }

  @override
  Widget build(BuildContext context) {
    final profileName = _profile?.name ?? 'Admin';
    final profileRole = switch (_profile?.role ?? ProfileRole.admin) {
      ProfileRole.admin => 'Admin',
      ProfileRole.member => 'Member',
      ProfileRole.kid => 'Kid',
    };
    final selectedMenu = FloxNavShell.instance.selectedMenuIndex;

    return Material(
      type: MaterialType.transparency,
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (_openFlyoutParentIndex != null) {
            if (isTvBackKey(event.logicalKey)) {
              _closeFlyout();
              return KeyEventResult.handled;
            }
            if (isTvMenuKey(event.logicalKey)) {
              FloxNavShell.instance.closeMenuDrawer(restoreFocus: true);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          }
          if (isTvBackKey(event.logicalKey)) {
            FloxNavShell.instance.handleTopLevelBack(context);
            return KeyEventResult.handled;
          }
          if (isTvMenuKey(event.logicalKey) ||
              event.logicalKey == LogicalKeyboardKey.arrowRight) {
            FloxNavShell.instance.closeMenuDrawer(restoreFocus: true);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () =>
                    FloxNavShell.instance.closeMenuDrawer(restoreFocus: true),
                child: const SizedBox.expand(),
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    margin: const EdgeInsets.fromLTRB(18, 18, 0, 18),
                    width: 268,
                    decoration: BoxDecoration(
                      color: const Color(0xF50D121D),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                        width: 1.0,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          child: Row(
                            children: [
                              const FloxBrandLogo(
                                iconSize: 22,
                                fontSize: FloxTypography.sectionHeaderSize,
                                letterSpacing: 1.4,
                              ),
                              const SizedBox(width: 8),
                              ValueListenableBuilder<FloxAppVersionInfo>(
                                valueListenable:
                                    FloxVersionService.instance.versionNotifier,
                                builder: (_, verInfo, _) => GestureDetector(
                                  onTap: () =>
                                      FloxVersionService.showChangelogModal(
                                    context,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF34D399)
                                          .withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      verInfo.versionTag,
                                      style: const TextStyle(
                                        color: Color(0xFF34D399),
                                        fontSize: FloxTypography.badgeSize,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const Spacer(),
                              Text(
                                _formattedClock(),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.72),
                                  fontSize: FloxTypography.subtitleSize,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Expanded(
                          child: ListView.builder(
                            itemCount: kFloxMenuEntries.length,
                            itemBuilder: (_, index) {
                              final entry = kFloxMenuEntries[index];
                              final isSelected = selectedMenu == index;
                              final isFlyoutParentOpen =
                                  _openFlyoutParentIndex == index;
                              final isFocused = !_profileFocused &&
                                  _openFlyoutParentIndex == null &&
                                  _focusedIndex == index;
                              final node = _itemNodes[index];

                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2),
                                child: Focus(
                                  focusNode: node,
                                  onFocusChange: (hasFocus) {
                                    if (hasFocus && mounted) {
                                      setState(() {
                                        _profileFocused = false;
                                        _focusedIndex = index;
                                      });
                                    }
                                  },
                                  onKeyEvent: (_, event) {
                                    if (event is! KeyDownEvent) {
                                      return KeyEventResult.ignored;
                                    }
                                    if (event.logicalKey ==
                                        LogicalKeyboardKey.arrowDown) {
                                      if (index + 1 < kFloxMenuEntries.length) {
                                        final next = index + 1;
                                        setState(() {
                                          _profileFocused = false;
                                          _focusedIndex = next;
                                        });
                                        _requestFocusSafe(_itemNodes[next]);
                                      } else {
                                        setState(() => _profileFocused = true);
                                        _requestFocusSafe(_profileNode);
                                      }
                                      return KeyEventResult.handled;
                                    }
                                    if (event.logicalKey ==
                                        LogicalKeyboardKey.arrowUp) {
                                      final prev = (index -
                                              1 +
                                              kFloxMenuEntries.length) %
                                          kFloxMenuEntries.length;
                                      setState(() {
                                        _profileFocused = false;
                                        _focusedIndex = prev;
                                      });
                                      _requestFocusSafe(_itemNodes[prev]);
                                      return KeyEventResult.handled;
                                    }
                                    if (isTvSelectKey(event.logicalKey) ||
                                        event.logicalKey ==
                                            LogicalKeyboardKey.arrowRight) {
                                      if (entry.hasSubmenu) {
                                        _openFlyout(index);
                                        return KeyEventResult.handled;
                                      }
                                      if (isTvSelectKey(event.logicalKey)) {
                                        FloxNavShell.instance
                                            .selectMenuFromDrawer(index);
                                        return KeyEventResult.handled;
                                      }
                                      FloxNavShell.instance.closeMenuDrawer(
                                        restoreFocus: true,
                                      );
                                      return KeyEventResult.handled;
                                    }
                                    return KeyEventResult.ignored;
                                  },
                                  child: GestureDetector(
                                    onTap: () {
                                      if (entry.hasSubmenu) {
                                        _openFlyout(index);
                                      } else {
                                        FloxNavShell.instance
                                            .selectMenuFromDrawer(index);
                                      }
                                    },
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 80),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 9,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isFocused
                                            ? Colors.white
                                            : (isFlyoutParentOpen
                                                ? kFloxTvAccent
                                                    .withValues(alpha: 0.18)
                                                : (isSelected
                                                    ? Colors.white
                                                        .withValues(alpha: 0.1)
                                                    : Colors.transparent)),
                                        borderRadius: BorderRadius.circular(11),
                                        border: isFlyoutParentOpen
                                            ? Border.all(
                                                color: kFloxTvAccent
                                                    .withValues(alpha: 0.55),
                                              )
                                            : null,
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            entry.icon,
                                            size: 18,
                                            color: isFocused
                                                ? const Color(0xFF090B10)
                                                : (isSelected
                                                    ? Colors.white
                                                    : Colors.white70),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Text(
                                              entry.label,
                                              style: TextStyle(
                                                color: isFocused
                                                    ? const Color(0xFF090B10)
                                                    : (isSelected
                                                        ? Colors.white
                                                        : Colors.white70),
                                                fontWeight:
                                                    isFocused || isSelected
                                                        ? FontWeight.w800
                                                        : FontWeight.w600,
                                                fontSize: FloxTypography
                                                    .bodyTitleSize,
                                              ),
                                            ),
                                          ),
                                          if (index == 4)
                                            ValueListenableBuilder<
                                                IptvHydratedCounts>(
                                              valueListenable:
                                                  FloxIptvIngestionStore
                                                      .countsNotifier,
                                              builder: (_, counts, _) {
                                                final count =
                                                    counts.liveCount > 0
                                                        ? counts.liveCount
                                                        : FloxIptvIngestionStore
                                                            .effectiveLiveCount;
                                                if (count <= 0) {
                                                  return const SizedBox.shrink();
                                                }
                                                return Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 6,
                                                    vertical: 2,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: isFocused
                                                        ? const Color(
                                                                0xFF090B10)
                                                            .withValues(
                                                                alpha: 0.14)
                                                        : kFloxTvAccent
                                                            .withValues(
                                                                alpha: 0.18),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            8),
                                                  ),
                                                  child: Text(
                                                    '$count',
                                                    style: TextStyle(
                                                      color: isFocused
                                                          ? const Color(
                                                              0xFF090B10)
                                                          : kFloxTvAccent,
                                                      fontSize:
                                                          FloxTypography.badge,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                    ),
                                                  ),
                                                );
                                              },
                                            ),
                                          if (index == 8)
                                            ListenableBuilder(
                                              listenable:
                                                  UpdateService.instance,
                                              builder: (_, _) {
                                                if (!UpdateService
                                                    .instance.hasUpdate) {
                                                  return const SizedBox.shrink();
                                                }
                                                return Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 6,
                                                    vertical: 2,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: isFocused
                                                        ? const Color(
                                                                0xFF090B10)
                                                            .withValues(
                                                                alpha: 0.14)
                                                        : const Color(
                                                                0xFF34D399)
                                                            .withValues(
                                                                alpha: 0.22),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            8),
                                                    border: Border.all(
                                                      color: isFocused
                                                          ? const Color(
                                                                  0xFF090B10)
                                                              .withValues(
                                                                  alpha: 0.3)
                                                          : const Color(
                                                              0xFF34D399),
                                                    ),
                                                  ),
                                                  child: Text(
                                                    'UPDATE',
                                                    style: TextStyle(
                                                      color: isFocused
                                                          ? const Color(
                                                              0xFF090B10)
                                                          : const Color(
                                                              0xFF34D399),
                                                      fontSize:
                                                          FloxTypography.badge,
                                                      fontWeight:
                                                          FontWeight.w900,
                                                    ),
                                                  ),
                                                );
                                              },
                                            ),
                                          if (entry.hasSubmenu) ...[
                                            const SizedBox(width: 6),
                                            Text(
                                              '▸',
                                              style: TextStyle(
                                                color: isFocused
                                                    ? const Color(0xFF090B10)
                                                    : (isFlyoutParentOpen
                                                        ? kFloxTvAccent
                                                        : Colors.white60),
                                                fontSize: 13,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 8),
                        Focus(
                          focusNode: _profileNode,
                          onFocusChange: (hasFocus) {
                            if (hasFocus && mounted) {
                              setState(() => _profileFocused = true);
                            }
                          },
                          onKeyEvent: (_, event) {
                            if (event is! KeyDownEvent) {
                              return KeyEventResult.ignored;
                            }
                            if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                              final last = kFloxMenuEntries.length - 1;
                              setState(() {
                                _profileFocused = false;
                                _focusedIndex = last;
                              });
                              _requestFocusSafe(_itemNodes[last]);
                              return KeyEventResult.handled;
                            }
                            if (event.logicalKey ==
                                LogicalKeyboardKey.arrowRight) {
                              FloxNavShell.instance.closeMenuDrawer(
                                restoreFocus: true,
                              );
                              return KeyEventResult.handled;
                            }
                            if (isTvSelectKey(event.logicalKey)) {
                              FloxNavShell.instance.closeMenuDrawer(
                                restoreFocus: false,
                              );
                              Navigator.of(context).pushReplacement(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      const ProfileSelectionScreen(),
                                ),
                              );
                              return KeyEventResult.handled;
                            }
                            return KeyEventResult.ignored;
                          },
                          child: GestureDetector(
                            onTap: () {
                              FloxNavShell.instance.closeMenuDrawer(
                                restoreFocus: false,
                              );
                              Navigator.of(context).pushReplacement(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      const ProfileSelectionScreen(),
                                ),
                              );
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 80),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: _profileFocused
                                    ? Colors.white
                                    : Colors.white.withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(13),
                                border: Border.all(
                                  color: _profileFocused
                                      ? Colors.white
                                      : Colors.white12,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      color: kFloxTvAccent
                                          .withValues(alpha: 0.22),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Center(
                                      child: Text(
                                        profileName.isNotEmpty
                                            ? profileName[0].toUpperCase()
                                            : 'A',
                                        style: TextStyle(
                                          color: _profileFocused
                                              ? const Color(0xFF090B10)
                                              : kFloxTvAccent,
                                          fontWeight: FontWeight.w900,
                                          fontSize: 15,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          profileName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: _profileFocused
                                                ? const Color(0xFF090B10)
                                                : Colors.white,
                                            fontWeight: FontWeight.w800,
                                            fontSize:
                                                FloxTypography.bodyTitleSize,
                                          ),
                                        ),
                                        Text(
                                          '$profileRole • Switch Profile',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: _profileFocused
                                                ? const Color(0xFF475569)
                                                : Colors.white54,
                                            fontSize:
                                                FloxTypography.subtitleSize,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    Icons.swap_horiz_rounded,
                                    size: 18,
                                    color: _profileFocused
                                        ? const Color(0xFF090B10)
                                        : Colors.white54,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_openFlyoutParentIndex != null)
                _buildFlyoutPanel(_openFlyoutParentIndex!),
            ],
          ),
        ),
          ],
        ),
      ),
    );
  }

  Widget _buildFlyoutPanel(int parentIndex) {
    final spec = _kFloxFlyoutMenus[parentIndex];
    final nodes = _flyoutNodesByParent[parentIndex];
    if (spec == null || nodes == null) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.fromLTRB(10, 18, 0, 18),
      width: 248,
      decoration: BoxDecoration(
        color: const Color(0xF50D121D),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: kFloxTvAccent.withValues(alpha: 0.32),
          width: 1.0,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                  children: [
                    Text(
                      spec.title.toUpperCase(),
                      style: const TextStyle(
                        color: kFloxTvAccent,
                        fontSize: FloxTypography.badgeSize,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.builder(
                  itemCount: spec.items.length,
                  itemBuilder: (_, idx) {
                    final item = spec.items[idx];
                    final node = nodes[idx];
                    final isFocused = _focusedFlyoutIndex == idx;

                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (item.isBackItem)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Divider(
                              height: 1,
                              color: Colors.white.withValues(alpha: 0.12),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Focus(
                            focusNode: node,
                            onFocusChange: (hasFocus) {
                              if (hasFocus && mounted) {
                                setState(() => _focusedFlyoutIndex = idx);
                              }
                            },
                            onKeyEvent: (_, event) {
                              if (event is! KeyDownEvent) {
                                return KeyEventResult.ignored;
                              }
                              if (event.logicalKey ==
                                  LogicalKeyboardKey.arrowDown) {
                                final next = (idx + 1) % spec.items.length;
                                setState(() => _focusedFlyoutIndex = next);
                                _requestFocusSafe(nodes[next]);
                                return KeyEventResult.handled;
                              }
                              if (event.logicalKey ==
                                  LogicalKeyboardKey.arrowUp) {
                                final prev = (idx - 1 + spec.items.length) %
                                    spec.items.length;
                                setState(() => _focusedFlyoutIndex = prev);
                                _requestFocusSafe(nodes[prev]);
                                return KeyEventResult.handled;
                              }
                              if (event.logicalKey ==
                                      LogicalKeyboardKey.arrowLeft ||
                                  isTvBackKey(event.logicalKey)) {
                                _closeFlyout();
                                return KeyEventResult.handled;
                              }
                              if (isTvSelectKey(event.logicalKey)) {
                                _activateFlyoutItem(parentIndex, item);
                                return KeyEventResult.handled;
                              }
                              return KeyEventResult.ignored;
                            },
                            child: GestureDetector(
                              onTap: () =>
                                  _activateFlyoutItem(parentIndex, item),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 80),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: isFocused
                                      ? Colors.white
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      item.icon,
                                      size: 18,
                                      color: isFocused
                                          ? const Color(0xFF090B10)
                                          : (item.isBackItem
                                              ? kFloxTvAccent
                                              : Colors.white70),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        item.label,
                                        style: TextStyle(
                                          color: isFocused
                                              ? const Color(0xFF090B10)
                                              : (item.isBackItem
                                                  ? kFloxTvAccent
                                                  : Colors.white),
                                          fontWeight: isFocused
                                              ? FontWeight.w800
                                              : FontWeight.w600,
                                          fontSize:
                                              FloxTypography.bodyTitleSize,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
