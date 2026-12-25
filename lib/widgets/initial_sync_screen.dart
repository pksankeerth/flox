import 'dart:async';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../flox_logo.dart';
import '../iptv_ingestion.dart';
import '../iptv_service.dart';
import '../tv_focus.dart';

/// Post-profile & new-playlist sync gate modes:
/// - [noPlaylist]: Case A — new user / no active playlist configured.
/// - [upToDate]: Case B — already synced & within configured interval/cooldown.
/// - [needsSync]: Case C — never completed initial sync or interval expired.
enum FloxInitialSyncMode {
  noPlaylist,
  upToDate,
  needsSync,
}

typedef FloxProfileSyncGateResult = ({
  FloxInitialSyncMode mode,
  List<String>? onlySourceIds,
  String? playlistLabel,
});

/// Dedicated full-screen sync gate shown after profile selection and when a
/// new playlist is added (or its credentials change).
///
/// - Case A ([FloxInitialSyncMode.noPlaylist]): informs the user that sync is
///   skipped until a playlist is configured, with D-pad-focusable
///   `Configure Playlist` and `Continue to App` buttons.
/// - Case B ([FloxInitialSyncMode.upToDate]): briefly shows
///   "Playlist up to date — loading cached channels…" (~1.1s) with ZERO
///   network re-download or blocking XMLTV parsing, then enters the app.
/// - Case C ([FloxInitialSyncMode.needsSync]): runs the live sync flow with
///   spinner, progress bar, step text, optional retry on error, and a
///   D-pad-focusable `Skip / Go to App` button.
class FloxInitialSyncScreen extends StatefulWidget {
  final FloxInitialSyncMode mode;
  final List<String>? onlySourceIds;
  final String? playlistLabel;
  final VoidCallback onDone;
  final VoidCallback? onConfigurePlaylist;
  final Future<FloxProfileSyncGateResult> Function()? onPrepareProfile;

  const FloxInitialSyncScreen({
    super.key,
    this.mode = FloxInitialSyncMode.needsSync,
    this.onlySourceIds,
    this.playlistLabel,
    required this.onDone,
    this.onConfigurePlaylist,
    this.onPrepareProfile,
  });

  @override
  State<FloxInitialSyncScreen> createState() => _FloxInitialSyncScreenState();
}

class _FloxInitialSyncScreenState extends State<FloxInitialSyncScreen> {
  static const Color _bgDark = Color(0xFF0B0E14);
  static const Color _cardDark = Color(0xFF121722);
  static const Color _accentCyan = Color(0xFF00E5FF);
  static const Color _accentPink = Color(0xFFFF4D8D);
  static const Color _accentGreen = Color(0xFF34D399);
  static const MethodChannel _systemChannel =
      MethodChannel('com.flox.app.flox/system');

  Future<void> _setKeepScreenOn(bool enabled) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _systemChannel.invokeMethod<void>(
        'setKeepScreenOn',
        {'enabled': enabled},
      );
    } catch (_) {}
  }

  final FocusNode _primaryFocus =
      FocusNode(debugLabel: 'initial_sync_primary_btn');
  final FocusNode _skipFocus = FocusNode(debugLabel: 'initial_sync_skip_btn');
  final FocusNode _retryFocus = FocusNode(debugLabel: 'initial_sync_retry_btn');

  late FloxInitialSyncMode _mode;
  List<String>? _onlySourceIds;
  String? _playlistLabel;
  bool _preparingProfile = false;

  Timer? _autoAdvanceTimer;
  bool _running = false;
  bool _navigated = false;
  String? _errorText;
  String _stepText = 'Syncing Categories…';

  @override
  void initState() {
    super.initState();
    _mode = widget.mode;
    _onlySourceIds = widget.onlySourceIds;
    _playlistLabel = widget.playlistLabel;
    _preparingProfile = widget.onPrepareProfile != null;
    _running = !_preparingProfile && _mode == FloxInitialSyncMode.needsSync;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_preparingProfile) {
        if (_skipFocus.canRequestFocus) {
          _skipFocus.requestFocus();
        }
        unawaited(_runProfilePrepare());
        return;
      }
      _startForCurrentMode();
    });
  }

  void _startForCurrentMode() {
    if (!mounted || _navigated) return;
    if (_mode == FloxInitialSyncMode.noPlaylist) {
      if (_primaryFocus.canRequestFocus) {
        _primaryFocus.requestFocus();
      }
      return;
    }
    if (_skipFocus.canRequestFocus) {
      _skipFocus.requestFocus();
    }
    if (_mode == FloxInitialSyncMode.upToDate) {
      _autoAdvanceTimer?.cancel();
      _autoAdvanceTimer = Timer(
        const Duration(milliseconds: 180),
        _finishToApp,
      );
      return;
    }
    unawaited(_runInitialSync());
  }

  Future<void> _runProfilePrepare() async {
    final prep = widget.onPrepareProfile;
    if (prep == null) return;
    try {
      final result = await prep().timeout(const Duration(seconds: 4));
      if (!mounted || _navigated) return;
      setState(() {
        _preparingProfile = false;
        _mode = result.mode;
        _onlySourceIds = result.onlySourceIds;
        _playlistLabel = result.playlistLabel;
        _running = result.mode == FloxInitialSyncMode.needsSync;
      });
      _startForCurrentMode();
    } catch (e) {
      debugPrint('Profile bootstrap warning: $e');
      if (!mounted || _navigated) return;
      setState(() {
        _preparingProfile = false;
        _mode = FloxInitialSyncMode.upToDate;
        _playlistLabel = 'Ready to watch';
        _running = false;
      });
      _startForCurrentMode();
    }
  }

  @override
  void dispose() {
    _autoAdvanceTimer?.cancel();
    unawaited(_setKeepScreenOn(false));
    _primaryFocus.dispose();
    _skipFocus.dispose();
    _retryFocus.dispose();
    super.dispose();
  }

  void _finishToApp() {
    if (_navigated) return;
    _navigated = true;
    _autoAdvanceTimer?.cancel();
    unawaited(_setKeepScreenOn(false));
    widget.onDone();
  }

  void _openConfigurePlaylist() {
    if (_navigated) return;
    _navigated = true;
    _autoAdvanceTimer?.cancel();
    if (widget.onConfigurePlaylist != null) {
      widget.onConfigurePlaylist!();
    } else {
      widget.onDone();
    }
  }

  String _formatStepText(String rawPhase) {
    final lower = rawPhase.toLowerCase();
    if (lower.contains('xmltv') ||
        lower.contains('tv guide') ||
        lower.contains('epg')) {
      return 'Syncing TV Guide…';
    }
    if (lower.contains('categor')) {
      return 'Syncing Categories…';
    }
    if (lower.contains('live')) {
      return 'Syncing Live TV…';
    }
    if (lower.contains('movie')) {
      return 'Syncing Movies…';
    }
    if (lower.contains('series')) {
      return 'Syncing Series…';
    }
    if (lower.contains('connect')) {
      return 'Connecting to playlist…';
    }
    if (rawPhase.trim().isEmpty || rawPhase == 'Idle') {
      return _stepText;
    }
    return rawPhase;
  }

  Future<void> _runInitialSync() async {
    if (!mounted) return;
    setState(() {
      _running = true;
      _errorText = null;
      _stepText = 'Syncing Live TV Index…';
    });
    unawaited(_setKeepScreenOn(true));

    try {
      final res = await FloxIptvDatabase.instance.syncLiveIndexFast(
        onlySourceIds: _onlySourceIds,
        timeout: const Duration(seconds: 7),
      );
      if (!mounted || _navigated) return;

      // Continue indexing Movies (VOD), Series (VOD), and EPG silently in the background.
      unawaited(
        FloxIptvDatabase.instance.syncConfiguredSources(
          includeEpg: true,
          force: true,
          onlySourceIds: _onlySourceIds,
          silentBackground: true,
          skipLive: res.liveCount > 0,
        ),
      );

      final isTimeout =
          (res.error ?? '').toLowerCase().contains('timed out');
      if (res.liveCount > 0 || res.error == null || res.error!.isEmpty || isTimeout) {
        _finishToApp();
        return;
      }

      unawaited(_setKeepScreenOn(false));
      setState(() {
        _running = false;
        _errorText = res.error;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _retryFocus.canRequestFocus) {
          _retryFocus.requestFocus();
        }
      });
    } catch (e) {
      if (!mounted || _navigated) return;
      unawaited(_setKeepScreenOn(false));
      setState(() {
        _running = false;
        _errorText = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final subtitle = (_playlistLabel != null &&
            _playlistLabel!.trim().isNotEmpty)
        ? _playlistLabel!.trim()
        : (_preparingProfile
            ? 'Loading profile settings & playlists…'
            : (_mode == FloxInitialSyncMode.noPlaylist
                ? 'No active playlist configured yet'
                : _mode == FloxInitialSyncMode.upToDate
                    ? 'Using cached Live TV, Movies, Series & TV Guide'
                    : 'Preparing your Live TV, Movies, Series, and TV Guide cache'));

    final heading = _preparingProfile
        ? 'Opening OmiaTV'
        : switch (_mode) {
            FloxInitialSyncMode.noPlaylist => 'Welcome to OmiaTV',
            FloxInitialSyncMode.upToDate => 'OmiaTV Ready',
            FloxInitialSyncMode.needsSync => 'Setting up OmiaTV',
          };

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _finishToApp();
      },
      child: Scaffold(
        backgroundColor: _bgDark,
        body: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): _finishToApp,
            const SingleActivator(LogicalKeyboardKey.goBack): _finishToApp,
          },
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Container(
                  margin: const EdgeInsets.all(24),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 30,
                  ),
                  decoration: BoxDecoration(
                    color: _cardDark,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: (!_preparingProfile &&
                                  _mode == FloxInitialSyncMode.upToDate
                              ? _accentGreen
                              : _accentCyan)
                          .withValues(alpha: 0.25),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.45),
                        blurRadius: 32,
                      ),
                    ],
                  ),
                  child: ValueListenableBuilder<IptvIngestionProgress>(
                    valueListenable: FloxIptvIngestionStore.progressNotifier,
                    builder: (context, progress, _) {
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          const FloxBrandLogo(
                            iconSize: 56,
                            showWordmark: false,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            heading,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.4,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            subtitle,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.65),
                              fontSize: 13.5,
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: 26),
                          if (_preparingProfile) ...[
                            const SizedBox(
                              width: 36,
                              height: 36,
                              child: CircularProgressIndicator(
                                strokeWidth: 3,
                                color: _accentCyan,
                              ),
                            ),
                            const SizedBox(height: 20),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                minHeight: 6,
                                color: _accentCyan,
                                backgroundColor:
                                    Colors.white.withValues(alpha: 0.12),
                              ),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'Preparing your profile & playlists…',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 24),
                            _SyncActionButton(
                              focusNode: _skipFocus,
                              label: 'Skip / Go to App',
                              icon: Icons.arrow_forward_rounded,
                              accent: _accentCyan,
                              filled: true,
                              onPressed: _finishToApp,
                            ),
                          ] else if (_mode ==
                              FloxInitialSyncMode.noPlaylist) ...[
                            const Icon(
                              Icons.playlist_add_rounded,
                              color: _accentCyan,
                              size: 40,
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'Skipping sync — please configure a playlist to load channels.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                height: 1.35,
                              ),
                            ),
                            const SizedBox(height: 26),
                            Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 12,
                              runSpacing: 10,
                              children: [
                                _SyncActionButton(
                                  focusNode: _primaryFocus,
                                  label: 'Configure Playlist',
                                  icon: Icons.playlist_add_rounded,
                                  accent: _accentCyan,
                                  filled: true,
                                  onPressed: _openConfigurePlaylist,
                                ),
                                _SyncActionButton(
                                  focusNode: _skipFocus,
                                  label: 'Continue to App',
                                  icon: Icons.arrow_forward_rounded,
                                  accent: _accentCyan,
                                  filled: false,
                                  onPressed: _finishToApp,
                                ),
                              ],
                            ),
                          ] else if (_mode ==
                              FloxInitialSyncMode.upToDate) ...[
                            const Icon(
                              Icons.check_circle_outline_rounded,
                              color: _accentGreen,
                              size: 40,
                            ),
                            const SizedBox(height: 16),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: const LinearProgressIndicator(
                                minHeight: 6,
                                value: 1.0,
                                color: _accentGreen,
                                backgroundColor: Colors.white12,
                              ),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'Playlist up to date — loading cached channels…',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 24),
                            _SyncActionButton(
                              focusNode: _skipFocus,
                              label: 'Go to App',
                              icon: Icons.arrow_forward_rounded,
                              accent: _accentGreen,
                              filled: true,
                              onPressed: _finishToApp,
                            ),
                          ] else ...[
                            ..._buildSyncingSection(progress),
                          ],
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildSyncingSection(IptvIngestionProgress progress) {
    final activeLabel = _running
        ? _formatStepText(progress.phaseLabel)
        : (_errorText != null ? 'Setup paused' : 'Ready to watch');
    final barValue = _running ? progress.fraction : 0.0;
    final countText = progress.processedCount > 0
        ? '${progress.processedCount} items indexed'
        : '';
    final elapsedText = progress.elapsedSeconds > 0
        ? '${progress.elapsedSeconds}s elapsed'
        : '';
    final meta = [
      if (countText.isNotEmpty) countText,
      if (elapsedText.isNotEmpty) elapsedText,
    ].join(' • ');

    return [
      if (_running) ...[
        const SizedBox(
          width: 36,
          height: 36,
          child: CircularProgressIndicator(
            strokeWidth: 3,
            color: _accentCyan,
          ),
        ),
        const SizedBox(height: 20),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            minHeight: 6,
            value: barValue,
            color: _accentCyan,
            backgroundColor: Colors.white.withValues(alpha: 0.12),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          activeLabel,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (meta.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            meta,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.55),
              fontSize: 12,
            ),
          ),
        ],
      ] else if (_errorText != null) ...[
        const Icon(
          Icons.error_outline_rounded,
          color: _accentPink,
          size: 38,
        ),
        const SizedBox(height: 12),
        Text(
          _errorText!,
          textAlign: TextAlign.center,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Color(0xFFFCA5A5),
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
      const SizedBox(height: 26),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 12,
        runSpacing: 10,
        children: [
          if (!_running && _errorText != null)
            _SyncActionButton(
              focusNode: _retryFocus,
              label: 'Retry Sync',
              icon: Icons.refresh_rounded,
              accent: _accentCyan,
              filled: true,
              onPressed: () => unawaited(_runInitialSync()),
            ),
          _SyncActionButton(
            focusNode: _skipFocus,
            label: 'Skip / Go to App',
            icon: Icons.arrow_forward_rounded,
            accent: _accentCyan,
            filled: _running || _errorText == null,
            onPressed: _finishToApp,
          ),
        ],
      ),
    ];
  }
}

class _SyncActionButton extends StatefulWidget {
  final FocusNode focusNode;
  final String label;
  final IconData icon;
  final Color accent;
  final bool filled;
  final VoidCallback onPressed;

  const _SyncActionButton({
    required this.focusNode,
    required this.label,
    required this.icon,
    required this.accent,
    required this.filled,
    required this.onPressed,
  });

  @override
  State<_SyncActionButton> createState() => _SyncActionButtonState();
}

class _SyncActionButtonState extends State<_SyncActionButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final bg = _focused
        ? widget.accent
        : widget.filled
            ? widget.accent.withValues(alpha: 0.16)
            : Colors.white.withValues(alpha: 0.08);
    final fg = _focused ? const Color(0xFF0B0E14) : Colors.white;
    final borderColor = _focused
        ? Colors.white
        : widget.filled
            ? widget.accent.withValues(alpha: 0.55)
            : Colors.white.withValues(alpha: 0.22);

    return Focus(
      focusNode: widget.focusNode,
      onFocusChange: (f) {
        if (mounted) setState(() => _focused = f);
      },
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent && isTvSelectKey(event.logicalKey)) {
          widget.onPressed();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: borderColor,
              width: _focused ? 2.2 : 1.1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(widget.icon, size: 17, color: fg),
              const SizedBox(width: 8),
              Text(
                widget.label,
                style: TextStyle(
                  color: fg,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
