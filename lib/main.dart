import 'dart:async';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'flox_logo.dart';
import 'flox_platform_io.dart' as flox_io;
import 'flox_typography.dart';
import 'profile_screen.dart';
import 'profile_storage.dart';
import 'services/firebase_vault_service.dart';
import 'services/flox_nav_shell.dart';
import 'services/update_service.dart';
import 'settings_theme_store.dart';
import 'tv_focus.dart';

final GlobalKey<NavigatorState> floxRootNavigatorKey =
    GlobalKey<NavigatorState>();

Future<void> _startupBootstrap() async {
  try {
    await FloxProfileStorage.loadProfiles(allowEmpty: true, forceReload: false)
        .timeout(const Duration(seconds: 2));
  } catch (e, st) {
    debugPrint('Profile bootstrap warning: $e\n$st');
  }

  try {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  } catch (_) {}
}

void main() {
  FloxNavShell.instance.navigatorKey = floxRootNavigatorKey;
  runZonedGuarded(() {
    WidgetsFlutterBinding.ensureInitialized();
    // Bound in-memory decoded image cache for 1.5-2 GB RAM Fire TV devices.
    PaintingBinding.instance.imageCache.maximumSizeBytes = 64 * 1024 * 1024;
    PaintingBinding.instance.imageCache.maximumSize = 240;
    if (kIsWeb) {
      flox_io.initWebSqliteDatabaseFactory();
    }

    FlutterError.onError = (FlutterErrorDetails details) {
      FlutterError.presentError(details);
      debugPrint(
        'OmiaTV FlutterError [${details.library ?? 'app'}] '
        '(${details.context?.toDescription() ?? 'no-context'}): '
        '${details.exceptionAsString()}\n${details.stack ?? ''}',
      );
    };

    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      debugPrint('OmiaTV PlatformDispatcher error caught: $error\n$stack');
      return true;
    };

    ErrorWidget.builder = (FlutterErrorDetails details) {
      return Material(
        color: FloxBrandColors.matteBlack,
        child: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 420),
            margin: const EdgeInsets.all(24),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF111520),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: FloxBrandColors.softBlue.withValues(alpha: 0.45),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.shield_outlined,
                  color: FloxBrandColors.softBlue,
                  size: 32,
                ),
                const SizedBox(height: 10),
                const Text(
                  'Recovered from display error',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: FloxTypography.bodyTitleSize,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  details.exceptionAsString(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: FloxTypography.subtitleSize,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    };

    runApp(const FloxApp());
  }, (Object error, StackTrace stack) {
    debugPrint('FLOX Zoned error caught: $error\n$stack');
  });
}

class FloxApp extends StatefulWidget {
  const FloxApp({super.key});

  @override
  State<FloxApp> createState() => _FloxAppState();
}

class _FloxAppState extends State<FloxApp> {
  static const double _baseTextScale = 0.68;
  static const double _baseIconSize = 16.0;
  double _webZoom = 1.0;

  void _adjustWebZoom(double delta) {
    if (!kIsWeb) return;
    setState(() {
      _webZoom = (_webZoom + delta).clamp(0.75, 1.85);
    });
  }

  void _resetWebZoom() {
    if (!kIsWeb) return;
    setState(() {
      _webZoom = 1.0;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: FloxExtendedSettingsStore.revision,
      builder: (context, _, __) {
        final fontSizeRatio =
            FloxExtendedSettingsStore.appFontSize.clamp(8, 12) / 10.0;
        final effectiveScale =
            _baseTextScale * fontSizeRatio * (kIsWeb ? _webZoom : 1.0);
        final effectiveIconSize = _baseIconSize * (kIsWeb ? _webZoom : 1.0);
        return Listener(
        onPointerSignal: (event) {
          if (!kIsWeb || event is! PointerScrollEvent) return;
          if (HardwareKeyboard.instance.isControlPressed) {
            if (event.scrollDelta.dy < 0) {
              _adjustWebZoom(0.08);
            } else if (event.scrollDelta.dy > 0) {
              _adjustWebZoom(-0.08);
            }
          }
        },
        child: CallbackShortcuts(
          bindings: kIsWeb
              ? <ShortcutActivator, VoidCallback>{
                  const SingleActivator(LogicalKeyboardKey.equal, control: true):
                      () => _adjustWebZoom(0.08),
                  const SingleActivator(LogicalKeyboardKey.numpadAdd, control: true):
                      () => _adjustWebZoom(0.08),
                  const SingleActivator(LogicalKeyboardKey.minus, control: true):
                      () => _adjustWebZoom(-0.08),
                  const SingleActivator(LogicalKeyboardKey.numpadSubtract, control: true):
                      () => _adjustWebZoom(-0.08),
                  const SingleActivator(LogicalKeyboardKey.digit0, control: true):
                      _resetWebZoom,
                  const SingleActivator(LogicalKeyboardKey.numpad0, control: true):
                      _resetWebZoom,
                }
              : const <ShortcutActivator, VoidCallback>{},
          child: MaterialApp(
            navigatorKey: floxRootNavigatorKey,
            navigatorObservers: [FloxNavRouteObserver(), floxRouteObserver],
            title: 'OmiaTV',
            debugShowCheckedModeBanner: false,
            shortcuts: <ShortcutActivator, Intent>{
              ...WidgetsApp.defaultShortcuts,
              const SingleActivator(LogicalKeyboardKey.select):
                  const ActivateIntent(),
              const SingleActivator(LogicalKeyboardKey.enter):
                  const ActivateIntent(),
              const SingleActivator(LogicalKeyboardKey.numpadEnter):
                  const ActivateIntent(),
              const SingleActivator(LogicalKeyboardKey.gameButtonA):
                  const ActivateIntent(),
            },
            theme: ThemeData.dark().copyWith(
              scaffoldBackgroundColor: FloxBrandColors.matteBlack,
              focusColor: const Color(0x2400D4FF),
              colorScheme: ColorScheme.dark(
                primary: FloxExtendedSettingsStore.effectiveAccent,
                surface: FloxExtendedSettingsStore.effectiveSurface,
              ),
              textSelectionTheme: const TextSelectionThemeData(
                cursorColor: Color(0xFF00D4FF),
                selectionColor: Color(0x4400D4FF),
                selectionHandleColor: Color(0xFF00D4FF),
              ),
              inputDecorationTheme: InputDecorationTheme(
                floatingLabelStyle: const TextStyle(
                  color: Color(0xFF00D4FF),
                  fontWeight: FontWeight.w700,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(
                    color: Color(0xFF00D4FF),
                    width: 2.5,
                  ),
                ),
              ),
              elevatedButtonTheme: ElevatedButtonThemeData(
                style: ButtonStyle(
                  backgroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.focused)) {
                      return const Color(0xFF00D4FF);
                    }
                    return null;
                  }),
                  foregroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.focused)) {
                      return const Color(0xFF06121E);
                    }
                    return null;
                  }),
                  textStyle: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.focused)) {
                      return const TextStyle(
                        color: Color(0xFF06121E),
                        fontWeight: FontWeight.w700,
                      );
                    }
                    return null;
                  }),
                  side: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.focused)) {
                      return const BorderSide(
                        color: Color(0xFF38E8FF),
                        width: 2.0,
                      );
                    }
                    return null;
                  }),
                ),
              ),
              textButtonTheme: TextButtonThemeData(
                style: ButtonStyle(
                  backgroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.focused)) {
                      return const Color(0xFF00D4FF);
                    }
                    return null;
                  }),
                  foregroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.focused)) {
                      return const Color(0xFF06121E);
                    }
                    return null;
                  }),
                  textStyle: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.focused)) {
                      return const TextStyle(
                        color: Color(0xFF06121E),
                        fontWeight: FontWeight.w700,
                      );
                    }
                    return null;
                  }),
                  side: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.focused)) {
                      return const BorderSide(
                        color: Color(0xFF38E8FF),
                        width: 2.0,
                      );
                    }
                    return null;
                  }),
                ),
              ),
              outlinedButtonTheme: OutlinedButtonThemeData(
                style: ButtonStyle(
                  backgroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.focused)) {
                      return const Color(0xFF00D4FF);
                    }
                    return null;
                  }),
                  foregroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.focused)) {
                      return const Color(0xFF06121E);
                    }
                    return null;
                  }),
                  textStyle: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.focused)) {
                      return const TextStyle(
                        color: Color(0xFF06121E),
                        fontWeight: FontWeight.w700,
                      );
                    }
                    return null;
                  }),
                  side: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.focused)) {
                      return const BorderSide(
                        color: Color(0xFF38E8FF),
                        width: 2.0,
                      );
                    }
                    return null;
                  }),
                ),
              ),
              iconTheme: IconThemeData(size: effectiveIconSize),
              textTheme: FloxTypography.buildTextTheme(),
            ),
            builder: (context, child) {
              final mediaQuery = MediaQuery.of(context);
              return MediaQuery(
                data: mediaQuery.copyWith(
                  textScaler: TextScaler.linear(effectiveScale),
                ),
                child: IconTheme(
                  data: IconTheme.of(context).copyWith(size: effectiveIconSize),
                  child: Focus(
                    canRequestFocus: false,
                    onKeyEvent: (node, event) {
                      if (event is KeyDownEvent &&
                          isTvMenuKey(event.logicalKey)) {
                        final shell = FloxNavShell.instance;
                        if (shell.shellVisible && !shell.isFullScreenVideo) {
                          if (shell.isMenuOpen) {
                            shell.closeMenuDrawer(restoreFocus: true);
                          } else {
                            shell.openMenuDrawer(context);
                          }
                          return KeyEventResult.handled;
                        }
                      }
                      return KeyEventResult.ignored;
                    },
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: child ?? const SizedBox.shrink(),
                        ),
                        const Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: FloxBottomHintBar(),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          home: const FloxSplashScreen(),
          ),
        ),
      );
      },
    );
  }
}

class FloxSplashScreen extends StatefulWidget {
  const FloxSplashScreen({super.key});

  @override
  State<FloxSplashScreen> createState() => _FloxSplashScreenState();
}

class _FloxSplashScreenState extends State<FloxSplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _entryController;
  late final AnimationController _pulseController;
  late final Animation<double> _scaleAnim;
  late final Animation<double> _fadeAnim;
  late final Animation<double> _textSlideAnim;
  Timer? _navTimer;
  bool _hasNavigated = false;
  late final Future<void> _bootstrapFuture;

  @override
  void initState() {
    super.initState();

    _entryController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);

    _scaleAnim = Tween<double>(begin: 0.82, end: 1.0).animate(
      CurvedAnimation(parent: _entryController, curve: Curves.easeOutCubic),
    );

    _fadeAnim = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _entryController,
        curve: const Interval(0.0, 0.7, curve: Curves.easeIn),
      ),
    );

    _textSlideAnim = Tween<double>(begin: 16.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _entryController,
        curve: const Interval(0.25, 1.0, curve: Curves.easeOutCubic),
      ),
    );

    _entryController.forward();

    _bootstrapFuture = Future<void>.microtask(_startupBootstrap);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.any([
        Future.wait([
          _bootstrapFuture,
          Future<void>.delayed(const Duration(milliseconds: 450)),
        ]),
        Future<void>.delayed(const Duration(milliseconds: 850)),
      ]).then((_) => _goToProfiles());
    });

    _navTimer = Timer(const Duration(milliseconds: 1000), _goToProfiles);
  }

  void _goToProfiles() {
    if (!mounted || _hasNavigated) return;
    _hasNavigated = true;
    _navTimer?.cancel();
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => const ProfileSelectionScreen(),
        transitionsBuilder: (_, anim, __, child) =>
            FadeTransition(opacity: anim, child: child),
        transitionDuration: const Duration(milliseconds: 280),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 500), () async {
          try {
            await FloxFirebaseVaultService.instance
                .initSafely()
                .timeout(const Duration(seconds: 4));
          } catch (_) {}
          try {
            await UpdateService.instance
                .checkForUpdate()
                .timeout(const Duration(seconds: 5));
          } catch (_) {}
        }),
      );
    });
  }

  @override
  void dispose() {
    _navTimer?.cancel();
    _entryController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
if (event is KeyDownEvent &&
(isTvSelectKey(event.logicalKey) ||
event.logicalKey == LogicalKeyboardKey.goBack ||
event.logicalKey == LogicalKeyboardKey.escape)) {
_goToProfiles();
return KeyEventResult.handled;
}
return KeyEventResult.ignored;
},
child: GestureDetector(
onTap: _goToProfiles,
child: Scaffold(
backgroundColor: FloxBrandColors.matteBlack,
body: Container(
color: FloxBrandColors.matteBlack,
child: Center(
child: AnimatedBuilder(
animation: Listenable.merge([_entryController, _pulseController]),
builder: (context, child) {
final glowStrength = 0.25 + (_pulseController.value * 0.22);
return Opacity(
opacity: _fadeAnim.value,
child: Transform.scale(
scale: _scaleAnim.value,
child: Column(
mainAxisSize: MainAxisSize.min,
children: [
SizedBox(
width: 140,
height: 140,
child: Stack(
alignment: Alignment.center,
children: [
Container(
width: 108,
height: 108,
decoration: BoxDecoration(
shape: BoxShape.circle,
boxShadow: [
BoxShadow(
color: const Color(0xFFFF7A6B)
.withValues(alpha: glowStrength),
blurRadius: 36,
spreadRadius: 4,
),
BoxShadow(
color: const Color(0xFF934CFF)
.withValues(alpha: glowStrength * 0.75),
blurRadius: 44,
spreadRadius: 2,
),
],
),
),
                                            ClipRRect(
                                              clipBehavior: Clip.antiAlias,
                                              borderRadius: BorderRadius.circular(28),
                                              child: Image.asset(
                                                'assets/images/omiatv_icon.png',
                                                width: 112,
                                                height: 112,
                                                cacheWidth: (112 *
                                                        MediaQuery.devicePixelRatioOf(
                                                          context,
                                                        ))
                                                    .round()
                                                    .clamp(112, 256),
                                                cacheHeight: (112 *
                                                        MediaQuery.devicePixelRatioOf(
                                                          context,
                                                        ))
                                                    .round()
                                                    .clamp(112, 256),
                                                fit: BoxFit.cover,
                                                filterQuality: FilterQuality.medium,
                                                isAntiAlias: true,
                                                errorBuilder: (_, _, _) =>
                                                    CustomPaint(
                                                  size: const Size(112, 112),
                                                  painter:
                                                      FloxPlayMonogramPainter(
                                                    shimmer:
                                                        _pulseController.value,
                                                  ),
                                                ),
                                              ),
                                            ),
],
),
),
const SizedBox(height: 14),
Transform.translate(
offset: Offset(0, _textSlideAnim.value),
child: const FloxWordmark(
fontSize: 28,
letterSpacing: 4.0,
),
),
const SizedBox(height: 8),
Text(
'VIEW • PLAY • STREAM',
style: TextStyle(
fontSize: FloxTypography.subtitleSize,
fontWeight: FontWeight.w700,
letterSpacing: 4.5,
color: Colors.white.withValues(alpha: 0.45),
),
),
],
),
),
);
},
),
),
),
),
),
);
}
}