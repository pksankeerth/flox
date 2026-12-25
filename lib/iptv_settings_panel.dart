import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'flox_typography.dart';
import 'iptv_ingestion.dart';
import 'iptv_service.dart';
import 'profile_storage.dart';
import 'settings_screen.dart';
import 'settings_theme_store.dart';
import 'tv_focus.dart';
import 'widgets/initial_sync_screen.dart';

class FloxIptvSettingsPanel extends StatefulWidget {
  final VoidCallback onOpenPlaylistsScreen;
  final VoidCallback onOpenSportsHub;
  final VoidCallback onDisconnectPlaylist;
  final Future<void> Function()? onQuickAddPlaylist;

  const FloxIptvSettingsPanel({
    super.key,
    required this.onOpenPlaylistsScreen,
    required this.onOpenSportsHub,
    required this.onDisconnectPlaylist,
    this.onQuickAddPlaylist,
  });

  @override
  State<FloxIptvSettingsPanel> createState() => _FloxIptvSettingsPanelState();
}

class _FloxIptvSettingsPanelState extends State<FloxIptvSettingsPanel> {
  static const Color _accent = Color(0xFF38BDF8);
  static const Color _crimson = Color(0xFFF43F5E);
  static const Color _emerald = Color(0xFF34D399);
  static const Color _surface = Color(0xFF111520);
  static const Color _focusFill = Color(0xFF162032);
  static const Color _bg = Color(0xFF090B10);

  String _groupTab = 'TV'; // TV | Movies | Series | Custom groups
  String _connectionTestStatus = '';
  bool _isTestingConnection = false;
  bool _isCloudSyncing = false;
  String _cloudSyncMessage = '';

  late final TextEditingController _dohUrlCtrl =
      TextEditingController(text: FloxExtendedSettingsStore.iptvDohUrl);
  late final TextEditingController _userAgentCtrl =
      TextEditingController(text: FloxExtendedSettingsStore.iptvUserAgent);
  final FocusNode _dohPresetFocus =
      FocusNode(debugLabel: 'net_doh_preset_controld');
  final FocusNode _dohUrlFocus = FocusNode(debugLabel: 'net_doh_url');
  final FocusNode _userAgentPresetFocus =
      FocusNode(debugLabel: 'net_ua_preset_default');
  final FocusNode _userAgentFocus = FocusNode(debugLabel: 'net_user_agent');
  final FocusNode _saveNetworkFocus = FocusNode(debugLabel: 'net_save_btn');
  final FocusNode _updateRowFocus = FocusNode(debugLabel: 'iptv_update_row');
  final FocusNode _testConnectionRowFocus =
      FocusNode(debugLabel: 'iptv_test_connection_row');

  @override
  void initState() {
    super.initState();
    FloxTvBackCoordinator.register(_handlePanelBack);
    FloxIptvIngestionStore.resetStaleSyncStateOnColdStart(
      hasActiveWorker: FloxIptvDatabase.instance.isSyncing.value,
    );
    FloxIptvIngestionStore.hydrateFromSources(FloxSettingsStore.iptvSources);
    FloxIptvIngestionStore.progressNotifier.addListener(_onProgressChanged);
    FloxIptvIngestionStore.countsNotifier.addListener(_onProgressChanged);
    FloxIptvDatabase.instance.isSyncing.addListener(_onProgressChanged);
    FloxSettingsStore.syncRevision.addListener(_onProgressChanged);
  }

  @override
  void dispose() {
    FloxTvBackCoordinator.unregister(_handlePanelBack);
    _dohUrlCtrl.dispose();
    _userAgentCtrl.dispose();
    _dohPresetFocus.dispose();
    _dohUrlFocus.dispose();
    _userAgentPresetFocus.dispose();
    _userAgentFocus.dispose();
    _saveNetworkFocus.dispose();
    _updateRowFocus.dispose();
    _testConnectionRowFocus.dispose();
    FloxIptvIngestionStore.progressNotifier.removeListener(_onProgressChanged);
    FloxIptvIngestionStore.countsNotifier.removeListener(_onProgressChanged);
    FloxIptvDatabase.instance.isSyncing.removeListener(_onProgressChanged);
    FloxSettingsStore.syncRevision.removeListener(_onProgressChanged);
    super.dispose();
  }

  bool _handlePanelBack() {
    if (!mounted) return false;
    if (_dohUrlFocus.hasFocus) {
      _dohUrlFocus.unfocus();
      SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
      if (_dohPresetFocus.canRequestFocus) {
        _dohPresetFocus.requestFocus();
      }
      return true;
    }
    if (_userAgentFocus.hasFocus) {
      _userAgentFocus.unfocus();
      SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
      if (_userAgentPresetFocus.canRequestFocus) {
        _userAgentPresetFocus.requestFocus();
      }
      return true;
    }
    if (FloxTvBackCoordinator.tryDismissActiveTextInput(context)) {
      return true;
    }
    return false;
  }

  void _onProgressChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _saveSettings() async {
    FloxExtendedSettingsStore.notifyChanged();
    await FloxProfileStorage.saveExtendedSettings();
    await FloxProfileStorage.saveConnections();
    if (mounted) setState(() {});
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          backgroundColor: isError ? const Color(0xFF7F1D1D) : _focusFill,
          content: Text(
            msg,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
          ),
        ),
      );
  }

  Future<void> _runTestConnectionModal() async {
    if (_isTestingConnection) return;
    setState(() => _isTestingConnection = true);
    final results = await FloxIptvIngestionService.testActiveConnectionsDetailed();
    if (!mounted) return;
    final summary = results.isEmpty
        ? 'No IPTV playlist configured to test.'
        : results
            .map((r) =>
                '${r.name}: ${r.ok ? r.auth : r.status} (${r.latencyMs}ms${r.connections != '—' ? ', ${r.connections}' : ''})')
            .join(' • ');
    setState(() {
      _isTestingConnection = false;
      _connectionTestStatus = summary;
    });
    if (results.isEmpty) {
      _showSnack(summary);
      if (_testConnectionRowFocus.canRequestFocus) {
        _testConnectionRowFocus.requestFocus();
      }
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: _bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Colors.white12),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 460),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'IPTV Connection Diagnostics',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: FloxTypography.sectionHeaderSize,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: results.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final r = results[idx];
                      final badgeColor = r.ok ? _emerald : _crimson;
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: _surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: badgeColor.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    r.name,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: FloxTypography.bodyTitleSize,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: badgeColor.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    r.ok ? 'ONLINE' : 'ERROR',
                                    style: TextStyle(
                                      color: badgeColor,
                                      fontSize: FloxTypography.badgeSize,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Server: ${r.server}  •  Auth: ${r.auth}  •  Latency: ${r.latencyMs}ms',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.78),
                                fontSize: FloxTypography.subtitleSize,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Active / Max Connections: ${r.connections}'
                              '${!r.ok ? '  •  ${r.status}' : ''}',
                              style: TextStyle(
                                color: r.ok
                                    ? Colors.white.withValues(alpha: 0.6)
                                    : const Color(0xFFFCA5A5),
                                fontSize: FloxTypography.subtitleSize,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 14),
                Align(
                  alignment: Alignment.centerRight,
                  child: FloxTvFocusable(
                    autofocus: true,
                    borderRadius: BorderRadius.circular(9),
                    onTap: () => Navigator.of(ctx).pop(),
                    builder: (_, focused) => Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 8),
                      decoration: BoxDecoration(
                        color: focused ? _accent : _surface,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: focused ? _accent : Colors.white24,
                        ),
                      ),
                      child: Text(
                        'Close',
                        style: TextStyle(
                          color: focused ? _bg : Colors.white,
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
      ),
    );

    if (mounted && _testConnectionRowFocus.canRequestFocus) {
      _testConnectionRowFocus.requestFocus();
    }
  }

  String _formatUpdatedTimestamp(DateTime? dt) {
    if (dt == null) return 'Not updated yet';
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final d = '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    return '$d $h:$m';
  }

  Future<void> _showEditPlaylistDialog(IptvPlaylistSource src) async {
    final nameCtrl = TextEditingController(text: src.name);
    final urlCtrl = TextEditingController(text: src.serverOrUrl);
    final userCtrl = TextEditingController(text: src.username);
    final passCtrl = TextEditingController(text: src.password);
    final expCtrl = TextEditingController(text: src.expirationDate);

    final nameFocus = FocusNode();
    final urlFocus = FocusNode();
    final userFocus = FocusNode();
    final passFocus = FocusNode();
    final saveFocus = FocusNode();

    await showFloxDialogWithFocusRestore<void>(
      context: context,
      builder: (ctx) => PopScope(
        canPop: true,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
              if (MediaQuery.viewInsetsOf(ctx).bottom > 0) {
                FocusScope.of(ctx).unfocus();
                SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
                if (saveFocus.canRequestFocus) saveFocus.requestFocus();
              } else {
                Navigator.pop(ctx);
              }
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: AlertDialog(
            backgroundColor: const Color(0xFF131824),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: _accent),
            ),
            title: Text(
              'Edit Playlist • ${src.name}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: FloxTypography.sectionHeaderSize,
                fontWeight: FontWeight.w800,
              ),
            ),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FloxTvDialogTextField(
                      controller: nameCtrl,
                      focusNode: nameFocus,
                      nextFocusNode: urlFocus,
                      autofocus: true,
                      labelText: 'Playlist Name',
                    ),
                    const SizedBox(height: 10),
                    FloxTvDialogTextField(
                      controller: urlCtrl,
                      focusNode: urlFocus,
                      prevFocusNode: nameFocus,
                      nextFocusNode: userFocus,
                      labelText: 'Server / M3U URL',
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: FloxTvDialogTextField(
                            controller: userCtrl,
                            focusNode: userFocus,
                            prevFocusNode: urlFocus,
                            nextFocusNode: passFocus,
                            labelText: 'Username',
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FloxTvDialogTextField(
                            controller: passCtrl,
                            focusNode: passFocus,
                            prevFocusNode: userFocus,
                            nextFocusNode: saveFocus,
                            obscureText: true,
                            labelText: 'Password',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    FloxTvDialogTextField(
                      controller: expCtrl,
                      focusNode: saveFocus,
                      prevFocusNode: passFocus,
                      textInputAction: TextInputAction.done,
                      labelText: 'Expiration Date (or N/A)',
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel',
                    style: TextStyle(color: Colors.white70)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _accent,
                  foregroundColor: _bg,
                ),
                onPressed: () async {
                  final idx = FloxSettingsStore.iptvSources
                      .indexWhere((e) => e.id == src.id);
                  if (idx >= 0) {
                    final sanitized = src.loginType ==
                            IptvSourceLoginType.xtreamLogin
                        ? FloxIptvIngestionService.sanitizeXtreamInputs(
                            serverUrl: urlCtrl.text.trim(),
                            username: userCtrl.text.trim(),
                            password: passCtrl.text.trim(),
                          )
                        : (
                            serverUrl: urlCtrl.text.trim(),
                            username: userCtrl.text.trim(),
                            password: passCtrl.text.trim(),
                            warning: null,
                            extractedFromInput: false,
                          );
                    if (src.loginType == IptvSourceLoginType.xtreamLogin &&
                        sanitized.warning != null &&
                        (sanitized.username.isEmpty ||
                            sanitized.password.isEmpty)) {
                      _showSnack(sanitized.warning!, isError: true);
                      return;
                    }
                    final nextServerUrl = sanitized.serverUrl.isNotEmpty
                        ? sanitized.serverUrl
                        : urlCtrl.text.trim();
                    final credsChanged =
                        nextServerUrl != src.serverOrUrl.trim() ||
                            sanitized.username != src.username.trim() ||
                            sanitized.password != src.password.trim();
                    FloxSettingsStore.iptvSources[idx] = src.copyWith(
                      name: nameCtrl.text.trim().isEmpty
                          ? src.name
                          : nameCtrl.text.trim(),
                      serverOrUrl: nextServerUrl,
                      username: sanitized.username,
                      password: sanitized.password,
                      expirationDate: expCtrl.text.trim().isEmpty
                          ? 'N/A'
                          : expCtrl.text.trim(),
                      initialSyncCompleted:
                          credsChanged ? false : src.initialSyncCompleted,
                      lastFullSyncAt: credsChanged ? '' : src.lastFullSyncAt,
                    );
                    FloxSettingsStore.syncIptvConnectionSummary();
                    await _saveSettings();
                    if (sanitized.warning != null) {
                      _showSnack(sanitized.warning!);
                    }
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (credsChanged && mounted) {
                      final updatedName =
                          FloxSettingsStore.iptvSources[idx].name;
                      unawaited(
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (syncCtx) => FloxInitialSyncScreen(
                              onlySourceIds: [src.id],
                              playlistLabel: 'Syncing "$updatedName"',
                              onDone: () {
                                if (Navigator.of(syncCtx).canPop()) {
                                  Navigator.of(syncCtx).pop();
                                }
                              },
                            ),
                          ),
                        ),
                      );
                    }
                    return;
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Save Changes',
                    style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ),
      ),
    );
    nameCtrl.dispose();
    urlCtrl.dispose();
    userCtrl.dispose();
    passCtrl.dispose();
    expCtrl.dispose();
    nameFocus.dispose();
    urlFocus.dispose();
    userFocus.dispose();
    passFocus.dispose();
    saveFocus.dispose();
  }

  Future<void> _movePlaylist(int index, int delta) async {
    final list = FloxSettingsStore.iptvSources;
    final target = index + delta;
    if (target < 0 || target >= list.length) return;
    final item = list.removeAt(index);
    list.insert(target, item);
    FloxSettingsStore.syncIptvConnectionSummary();
    await _saveSettings();
  }

  Future<void> _deletePlaylist(IptvPlaylistSource src) async {
    FloxSettingsStore.iptvSources.removeWhere((e) => e.id == src.id);
    if (FloxSettingsStore.iptvSources.isEmpty) {
      final iptvConn = FloxSettingsStore.connectionById('iptv');
      iptvConn.serverUrl = '';
      iptvConn.username = '';
      iptvConn.password = '';
      iptvConn.isConnected = false;
      iptvConn.statusText = 'Not connected';
      FloxIptvIngestionStore.clear();
    } else {
      FloxSettingsStore.syncIptvConnectionSummary();
    }
    await _saveSettings();
    _showSnack('Removed "${src.name}"');
  }

  Future<void> _openGroupVisibilityDialog() async {
    final entries = FloxIptvIngestionStore.entries;
    final groupsMap = <String, int>{};
    for (final e in entries) {
      final matchKind = switch (_groupTab) {
        'Movies' => e.mediaKind == 'movie',
        'Series' => e.mediaKind == 'series',
        'TV' => e.mediaKind == 'live',
        _ => true,
      };
      if (!matchKind) continue;
      final g = e.group.trim().isEmpty ? 'General' : e.group.trim();
      groupsMap[g] = (groupsMap[g] ?? 0) + 1;
    }
    if (_groupTab == 'Custom groups') {
      for (final cg in FloxExtendedSettingsStore.iptvCustomGroups) {
        groupsMap.putIfAbsent(cg, () => 0);
      }
    }
    var groupList = groupsMap.keys.toList();
    if (FloxExtendedSettingsStore.iptvGroupSortMode == 'Sort A-Z') {
      groupList.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    }

    await showFloxDialogWithFocusRestore<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => PopScope(
          canPop: true,
          child: Focus(
            canRequestFocus: false,
            onKeyEvent: (_, event) {
              if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
                Navigator.pop(ctx);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: Dialog(
              backgroundColor: const Color(0xFF131824),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: _accent),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560, maxHeight: 500),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Group Visibility • $_groupTab',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: FloxTypography.sectionHeaderSize,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () async {
                              FloxExtendedSettingsStore.iptvHiddenGroups =
                                  List.of(groupList);
                              setDlgState(() {});
                              await _saveSettings();
                        unawaited(FloxIptvIngestionService.ensureDohProxyUrl());
                            },
                            child: const Text('Hide all',
                                style: TextStyle(color: _crimson)),
                          ),
                          TextButton(
                            onPressed: () async {
                              FloxExtendedSettingsStore.iptvHiddenGroups
                                  .clear();
                              setDlgState(() {});
                              await _saveSettings();
                        unawaited(FloxIptvIngestionService.ensureDohProxyUrl());
                            },
                            child: const Text('Show all',
                                style: TextStyle(color: _emerald)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: groupList.isEmpty
                            ? const Center(
                                child: Text(
                                  'Sync an IPTV playlist first to see all channel/VOD groups.',
                                  style: TextStyle(color: Colors.white60),
                                ),
                              )
                            : ListView.separated(
                                itemCount: groupList.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 6),
                                itemBuilder: (context, idx) {
                                  final g = groupList[idx];
                                  final count = groupsMap[g] ?? 0;
                                  final isHidden = FloxExtendedSettingsStore
                                      .iptvHiddenGroups
                                      .contains(g);
                                  return FloxTvFocusable(
                                    autofocus: idx == 0,
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () async {
                                      if (isHidden) {
                                        FloxExtendedSettingsStore
                                            .iptvHiddenGroups
                                            .remove(g);
                                      } else {
                                        FloxExtendedSettingsStore
                                            .iptvHiddenGroups
                                            .add(g);
                                      }
                                      setDlgState(() {});
                                      await _saveSettings();
                        unawaited(FloxIptvIngestionService.ensureDohProxyUrl());
                                    },
                                    builder: (_, focused) => Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: focused ? _focusFill : _surface,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: focused
                                              ? _accent
                                              : Colors.white12,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            isHidden
                                                ? Icons.visibility_off_rounded
                                                : Icons.visibility_rounded,
                                            size: 16,
                                            color: isHidden
                                                ? Colors.white38
                                                : _emerald,
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              g,
                                              style: TextStyle(
                                                color: isHidden
                                                    ? Colors.white54
                                                    : Colors.white,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            '$count items',
                                            style: const TextStyle(
                                              color: _accent,
                                              fontSize:
                                                  FloxTypography.subtitleSize,
                                              fontWeight: FontWeight.w700,
                                            ),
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
      ),
    );
  }

  Future<void> _openChannelVisibilityDialog() async {
    final channels = FloxIptvIngestionStore.entries
        .where((e) => e.mediaKind == 'live')
        .take(80)
        .toList();
    await showFloxDialogWithFocusRestore<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => PopScope(
          canPop: true,
          child: Focus(
            canRequestFocus: false,
            onKeyEvent: (_, event) {
              if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
                Navigator.pop(ctx);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: Dialog(
              backgroundColor: const Color(0xFF131824),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: _accent),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560, maxHeight: 500),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Channel Visibility & Order',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: FloxTypography.sectionHeaderSize,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: channels.isEmpty
                            ? const Center(
                                child: Text(
                                  'Sync a playlist to manage individual live channels.',
                                  style: TextStyle(color: Colors.white60),
                                ),
                              )
                            : ListView.separated(
                                itemCount: channels.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 6),
                                itemBuilder: (_, idx) {
                                  final ch = channels[idx];
                                  final hidden = FloxExtendedSettingsStore
                                      .iptvHiddenChannelIds
                                      .contains(ch.id);
                                  return FloxTvFocusable(
                                    autofocus: idx == 0,
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () async {
                                      if (hidden) {
                                        FloxExtendedSettingsStore
                                            .iptvHiddenChannelIds
                                            .remove(ch.id);
                                      } else {
                                        FloxExtendedSettingsStore
                                            .iptvHiddenChannelIds
                                            .add(ch.id);
                                      }
                                      setDlgState(() {});
                                      await _saveSettings();
                        unawaited(FloxIptvIngestionService.ensureDohProxyUrl());
                                    },
                                    builder: (_, focused) => Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 9,
                                      ),
                                      decoration: BoxDecoration(
                                        color: focused ? _focusFill : _surface,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: focused
                                              ? _accent
                                              : Colors.white12,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            hidden
                                                ? Icons.visibility_off_rounded
                                                : Icons.live_tv_rounded,
                                            size: 16,
                                            color: hidden
                                                ? Colors.white38
                                                : _accent,
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              '${ch.number} • ${ch.name}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: hidden
                                                    ? Colors.white54
                                                    : Colors.white,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            hidden ? 'Hidden' : 'Visible',
                                            style: TextStyle(
                                              color: hidden
                                                  ? Colors.white38
                                                  : _emerald,
                                              fontSize:
                                                  FloxTypography.subtitleSize,
                                              fontWeight: FontWeight.w700,
                                            ),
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
      ),
    );
  }

  Future<void> _openSportsVisibilityModal() async {
    await showFloxDialogWithFocusRestore<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => PopScope(
          canPop: true,
          child: Focus(
            canRequestFocus: false,
            onKeyEvent: (_, event) {
              if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
                Navigator.pop(ctx);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: Dialog(
              backgroundColor: const Color(0xFF131824),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: _accent),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520, maxHeight: 480),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Sports Visibility & Order',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: FloxTypography.sectionHeaderSize,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () async {
                              FloxExtendedSettingsStore.resetSportsDefaults();
                              setDlgState(() {});
                              await _saveSettings();
                        unawaited(FloxIptvIngestionService.ensureDohProxyUrl());
                            },
                            child: const Text('Reset defaults',
                                style: TextStyle(color: _accent)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: ListView.separated(
                          itemCount:
                              FloxExtendedSettingsStore.iptvSportsOrder.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 6),
                          itemBuilder: (_, idx) {
                            final sport =
                                FloxExtendedSettingsStore.iptvSportsOrder[idx];
                            final disabled = FloxExtendedSettingsStore
                                .iptvDisabledSports
                                .contains(sport);
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: _surface,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.white12),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: FloxTvFocusable(
                                      autofocus: idx == 0,
                                      borderRadius: BorderRadius.circular(8),
                                      onTap: () async {
                                        if (disabled) {
                                          FloxExtendedSettingsStore
                                              .iptvDisabledSports
                                              .remove(sport);
                                        } else {
                                          FloxExtendedSettingsStore
                                              .iptvDisabledSports
                                              .add(sport);
                                        }
                                        setDlgState(() {});
                                        await _saveSettings();
                        unawaited(FloxIptvIngestionService.ensureDohProxyUrl());
                                      },
                                      builder: (_, focused) => Row(
                                        children: [
                                          Icon(
                                            disabled
                                                ? Icons.visibility_off_rounded
                                                : Icons.check_circle_rounded,
                                            size: 16,
                                            color: focused
                                                ? _accent
                                                : (disabled
                                                    ? Colors.white38
                                                    : _emerald),
                                          ),
                                          const SizedBox(width: 10),
                                          Text(
                                            sport,
                                            style: TextStyle(
                                              color: disabled
                                                  ? Colors.white54
                                                  : Colors.white,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(
                                        Icons.arrow_upward_rounded,
                                        size: 16,
                                        color: Colors.white70),
                                    onPressed: idx > 0
                                        ? () async {
                                            final list =
                                                FloxExtendedSettingsStore
                                                    .iptvSportsOrder;
                                            final item = list.removeAt(idx);
                                            list.insert(idx - 1, item);
                                            setDlgState(() {});
                                            await _saveSettings();
                        unawaited(FloxIptvIngestionService.ensureDohProxyUrl());
                                          }
                                        : null,
                                  ),
                                  IconButton(
                                    icon: const Icon(
                                        Icons.arrow_downward_rounded,
                                        size: 16,
                                        color: Colors.white70),
                                    onPressed: idx <
                                            FloxExtendedSettingsStore
                                                    .iptvSportsOrder.length -
                                                1
                                        ? () async {
                                            final list =
                                                FloxExtendedSettingsStore
                                                    .iptvSportsOrder;
                                            final item = list.removeAt(idx);
                                            list.insert(idx + 1, item);
                                            setDlgState(() {});
                                            await _saveSettings();
                        unawaited(FloxIptvIngestionService.ensureDohProxyUrl());
                                          }
                                        : null,
                                  ),
                                ],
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
      ),
    );
  }

  Future<void> _saveBackupNow() async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'flox_iptv_backup_${FloxProfileStorage.activeProfileId}';
    final snapshot = {
      'savedAt': DateTime.now().toIso8601String(),
      'playlists': FloxSettingsStore.iptvSources.map((s) => s.toJson()).toList(),
      'settings': FloxExtendedSettingsStore.toJson(),
    };
    await prefs.setString(key, jsonEncode(snapshot));
    _showSnack(
      'Backup saved to ${FloxExtendedSettingsStore.iptvBackupDestination}!',
    );
  }

  Future<void> _restoreBackup() async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'flox_iptv_backup_${FloxProfileStorage.activeProfileId}';
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) {
      _showSnack('No saved OmiaTV IPTV backup found for this profile.', isError: true);
      return;
    }
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      if (decoded['playlists'] is List) {
        FloxSettingsStore.iptvSources
          ..clear()
          ..addAll(
            (decoded['playlists'] as List)
                .whereType<Map>()
                .map((m) => IptvPlaylistSource.fromJson(Map<String, dynamic>.from(m))),
          );
        FloxSettingsStore.syncIptvConnectionSummary();
      }
      if (decoded['settings'] is Map) {
        FloxExtendedSettingsStore.loadFromJson(
          Map<String, dynamic>.from(decoded['settings'] as Map),
        );
      }
      await _saveSettings();
      FloxIptvIngestionStore.hydrateFromSources(FloxSettingsStore.iptvSources);
      _showSnack('Restored backup (${FloxSettingsStore.iptvSources.length} playlists)!');
    } catch (e) {
      _showSnack('Restore failed: $e', isError: true);
    }
  }

  Future<void> _runAiSportsMissingAdvisory() async {
    final liveEntries = FloxIptvIngestionStore.entries
        .where((e) => e.mediaKind == 'live')
        .toList();
    final String summary;
    if (liveEntries.isEmpty) {
      summary =
          'AI Sports Channel Check: 0 IPTV channels loaded. Add or sync a playlist (Dream4k / Trex / M3U / Xtream) to enable live match verification for NFL, NBA, Boxing, Premier League, F1, Cricket & UFC.';
    } else {
      final sportsKeywords = <String, List<String>>{
        'American football': ['nfl', 'redzone', 'fox', 'cbs', 'espn', 'nbc'],
        'Basketball': ['nba', 'espn', 'tnt', 'tsn', 'sky sports arena'],
        'Boxing': ['dazn', 'boxing', 'ppv', 'showtime', 'sky sports boxing'],
        'Football': ['premier', 'ucl', 'tnt', 'sky sports', 'bein', 'cbs'],
        'Cricket': ['willow', 'star sports', 'sky sports cricket', 'fox cricket'],
        'Motor racing': ['f1', 'formula', 'sky sports f1', 'espn'],
      };
      final missing = <String>[];
      int matchedSports = 0;
      for (final entry in sportsKeywords.entries) {
        final found = liveEntries.any((ch) {
          final hay = '${ch.name} ${ch.group}'.toLowerCase();
          return entry.value.any((kw) => hay.contains(kw));
        });
        if (found) {
          matchedSports++;
        } else {
          missing.add(entry.key);
        }
      }
      summary = missing.isEmpty
          ? 'AI Sports Channel Check: All $matchedSports tracked sports have active IPTV feeds (${liveEntries.length} channels scanned).'
          : 'AI Sports Channel Check: $matchedSports matched • Missing feeds for: ${missing.join(', ')}. Consider adding a sports-enabled playlist.';
    }
    if (!mounted) return;
    unawaited(
      showFloxDialogWithFocusRestore<void>(
        context: context,
      builder: (ctx) => PopScope(
        canPop: true,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
              Navigator.pop(ctx);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: AlertDialog(
            backgroundColor: const Color(0xFF131824),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: _emerald),
            ),
            title: const Text(
              'AI Sports Channel Verification & Advisory',
              style: TextStyle(
                color: Colors.white,
                fontSize: FloxTypography.sectionHeaderSize,
                fontWeight: FontWeight.w800,
              ),
            ),
            content: Text(
              summary,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.85),
                fontSize: FloxTypography.bodyTitleSize,
                height: 1.45,
              ),
            ),
            actions: [
              ElevatedButton(
                autofocus: true,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _accent,
                  foregroundColor: _bg,
                ),
                onPressed: () => Navigator.pop(ctx),
                child: const Text('OK', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }

  Widget _sectionLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          color: _accent,
          fontSize: FloxTypography.badgeSize,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.3,
        ),
      ),
    );
  }

  Widget _actionRow({
    required IconData icon,
    required String title,
    required String subtitle,
    String? trailing,
    Color? accentOverride,
    FocusNode? focusNode,
    required VoidCallback onTap,
  }) {
    final c = accentOverride ?? _accent;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: FloxTvFocusable(
        focusNode: focusNode,
        borderRadius: BorderRadius.circular(11),
        onTap: onTap,
        builder: (_, focused) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: focused ? _focusFill : _surface,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: focused ? c : Colors.white12,
              width: focused ? 2.0 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Icon(icon, size: 17, color: focused ? c : Colors.white70),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: FloxTypography.bodyTitleSize,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.56),
                        fontSize: FloxTypography.subtitleSize,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing != null && trailing.isNotEmpty) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: _bg,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: focused ? c : Colors.white12),
                  ),
                  child: Text(
                    trailing,
                    style: TextStyle(
                      color: focused ? c : Colors.white,
                      fontSize: FloxTypography.subtitleSize,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 6),
              Icon(Icons.chevron_right_rounded,
                  size: 16, color: focused ? c : Colors.white38),
            ],
          ),
        ),
      ),
    );
  }

  Widget _toggleRow({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: FloxTvFocusable(
        borderRadius: BorderRadius.circular(11),
        onTap: () => onChanged(!value),
        builder: (_, focused) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: focused ? _focusFill : _surface,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: focused ? _accent : Colors.white12,
              width: focused ? 2.0 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Icon(icon,
                  size: 17, color: focused || value ? _accent : Colors.white54),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: FloxTypography.bodyTitleSize,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.56),
                        fontSize: FloxTypography.subtitleSize,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: value
                      ? _accent.withValues(alpha: 0.18)
                      : Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: value ? _accent : Colors.white24),
                ),
                child: Text(
                  value ? 'ON' : 'OFF',
                  style: TextStyle(
                    color: value ? _accent : Colors.white54,
                    fontSize: FloxTypography.badgeSize,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pickerRow<T>({
    required IconData icon,
    required String title,
    required String subtitle,
    required T currentValue,
    required String displayValue,
    required List<FloxTvOption<T>> options,
    required Future<void> Function(T) onSelected,
  }) {
    return _actionRow(
      icon: icon,
      title: title,
      subtitle: subtitle,
      trailing: displayValue,
      onTap: () async {
        final chosen = await showFloxTvPickerModal<T>(
          context: context,
          title: title,
          currentValue: currentValue,
          options: options,
        );
        if (chosen != null) {
          await onSelected(chosen);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final sources = FloxSettingsStore.iptvSources;
    final progress = FloxIptvIngestionStore.progressNotifier.value;
    final mdblistConnected =
        FloxSettingsStore.connectionById('mdblist').isConnected ||
            FloxSettingsStore.connectionById('mdblist').apiKey.trim().isNotEmpty;
    final activePlaylistLabel =
        FloxExtendedSettingsStore.iptvActivePlaylistId == 'all'
            ? 'All Playlists (${sources.length})'
            : (sources
                    .where((s) =>
                        s.id == FloxExtendedSettingsStore.iptvActivePlaylistId)
                    .map((s) => s.name)
                    .firstOrNull ??
                'All Playlists');

    return ListView(
      padding: const EdgeInsets.only(right: 6, bottom: 32),
      children: [
        const Text(
          'OMIA TV IPTV & SPORTS HUB',
          style: TextStyle(
            color: _accent,
            fontSize: FloxTypography.badgeSize,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.4,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Multi-Playlist IPTV, Cloud Sync, EPG & Sports Hub',
          style: TextStyle(
            color: Colors.white,
            fontSize: FloxTypography.sectionHeaderSize,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 12),

        // Information, Statistics & Server Status card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _statPill(
                    'Server status',
                    FloxIptvIngestionStore.serverStatus,
                    FloxIptvIngestionStore.serverStatus == 'Online'
                        ? _emerald
                        : (FloxIptvIngestionStore.serverStatus
                                    .startsWith('Error') ||
                                FloxIptvIngestionStore.serverStatus == 'Offline'
                            ? _crimson
                            : _accent),
                  ),
                  _statPill('Network', FloxIptvIngestionStore.networkLabel,
                      Colors.white70),
                  _statPill('Auth', FloxIptvIngestionStore.authStatus, _emerald),
                  _statPill(
                    'Latency',
                    FloxIptvIngestionStore.lastLatencyMs > 0
                        ? '${FloxIptvIngestionStore.lastLatencyMs}ms'
                        : '—',
                    _accent,
                  ),
                  _statPill('Cloud Sync', 'Active', _emerald),
                  if (mdblistConnected)
                    _statPill('MDBList', 'Active', const Color(0xFFFBBF24)),
                ],
              ),
              const SizedBox(height: 10),
              Builder(
                builder: (_) {
                  final enabledSources =
                      sources.where((s) => s.isEnabled).toList();
                  final counts = FloxIptvIngestionStore.countsNotifier.value;
                  final dispLive = counts.liveCount > 0
                      ? counts.liveCount
                      : FloxIptvIngestionStore.effectiveLiveCount;
                  final dispVod = counts.vodCount > 0
                      ? counts.vodCount
                      : FloxIptvIngestionStore.effectiveVodCount;
                  final dispSeries = counts.seriesCount > 0
                      ? counts.seriesCount
                      : FloxIptvIngestionStore.effectiveSeriesCount;
                  final dispProg = counts.programCount > 0
                      ? counts.programCount
                      : FloxIptvIngestionStore.effectiveProgramCount;

                  DateTime? effectiveUpdated =
                      counts.lastUpdatedAt ?? FloxIptvIngestionStore.lastUpdatedAt;
                  if (effectiveUpdated == null) {
                    for (final s in enabledSources) {
                      final parsed = DateTime.tryParse(s.lastUpdatedAt.trim());
                      if (parsed != null &&
                          (effectiveUpdated == null ||
                              parsed.isAfter(effectiveUpdated))) {
                        effectiveUpdated = parsed;
                      }
                    }
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Live TV = $dispLive  •  Movies = $dispVod  •  Series = $dispSeries  •  TV Programs = $dispProg',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: FloxTypography.bodyTitleSize,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Last update: ${_formatUpdatedTimestamp(effectiveUpdated)}',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.6),
                          fontSize: FloxTypography.subtitleSize,
                        ),
                      ),
                      if (FloxIptvIngestionStore.lastError.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          FloxIptvIngestionStore.lastError,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFFCA5A5),
                            fontSize: FloxTypography.subtitleSize,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
              if (progress.isUpdating &&
                  !progress.isSilentBackground &&
                  !FloxIptvIngestionStore.stopRequested) ...[
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  value: progress.fraction,
                  color: _accent,
                  backgroundColor: Colors.white12,
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        progress.etaLabel.isNotEmpty
                            ? '${progress.phaseLabel} • ${progress.etaLabel}'
                            : progress.phaseLabel,
                        style: const TextStyle(
                          color: _accent,
                          fontSize: FloxTypography.subtitleSize,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    FloxTvFocusable(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () {
                        FloxIptvIngestionStore.requestStopUpdate();
                        FloxIptvDatabase.instance.cancelActiveSync();
                        setState(() {});
                        _showSnack('Update cancelled');
                      },
                      builder: (_, focused) => Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: focused ? _crimson : const Color(0xFF7F1D1D),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Stop update',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: FloxTypography.subtitleSize,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),

        // SPORTS HUB SUB-MENU UNDER IPTV
        _sectionLabel('Sports Hub'),
        _actionRow(
          icon: Icons.sports_soccer_rounded,
          title: 'Open Sports Hub',
          subtitle:
              'Direct jump into live scores, fixtures & matched IPTV sports channels',
          trailing: 'OPEN',
          accentOverride: _crimson,
          onTap: widget.onOpenSportsHub,
        ),
        _actionRow(
          icon: Icons.tune_rounded,
          title: 'Sports Visibility & Order',
          subtitle:
              'American Football, Basketball, Boxing, Football, Cricket, F1, Tennis & UFC',
          trailing:
              '${FloxExtendedSettingsStore.iptvSportsOrder.length} sports',
          onTap: _openSportsVisibilityModal,
        ),
        _actionRow(
          icon: Icons.verified_rounded,
          title: 'AI Channel Matcher & Advisory',
          subtitle:
              'Verify live sports broadcasts against active IPTV playlists & detect missing channels',
          trailing: 'Scan',
          accentOverride: _emerald,
          onTap: _runAiSportsMissingAdvisory,
        ),

        // MANAGE PLAYLISTS
        _sectionLabel('Manage Playlists (${sources.length})'),
        _actionRow(
          icon: Icons.add_circle_outline_rounded,
          title: 'Add New Playlist (+)',
          subtitle:
              'Configure multiple concurrent Xtream, M3U, File, Stalker or M3U8 playlists',
          trailing: '+',
          onTap: () {
            if (widget.onQuickAddPlaylist != null) {
              widget.onQuickAddPlaylist!();
            } else {
              widget.onOpenPlaylistsScreen();
            }
          },
        ),
        for (int i = 0; i < sources.length; i++)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _surface,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: sources[i].isEnabled
                    ? _emerald.withValues(alpha: 0.4)
                    : Colors.white12,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${sources[i].name} • ${sources[i].loginTypeLabel}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: FloxTypography.bodyTitleSize,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: _accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        sources[i].scopeLabel,
                        style: const TextStyle(
                          color: _accent,
                          fontSize: FloxTypography.badgeSize,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'URL: ${sources[i].serverOrUrl}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: FloxTypography.subtitleSize,
                  ),
                ),
                Text(
                  'User: ${sources[i].username.isNotEmpty ? sources[i].username : 'N/A'}  •  Expiration date: ${sources[i].expirationDate}  •  TV ${sources[i].tvCount} / Movies ${sources[i].movieCount} / Series ${sources[i].seriesCount}',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.58),
                    fontSize: FloxTypography.subtitleSize,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _miniPlaylistBtn(
                      'Edit',
                      Icons.edit_outlined,
                      () => _showEditPlaylistDialog(sources[i]),
                    ),
                    if (i > 0)
                      _miniPlaylistBtn(
                        'Move Up',
                        Icons.arrow_upward_rounded,
                        () => _movePlaylist(i, -1),
                      ),
                    if (i < sources.length - 1)
                      _miniPlaylistBtn(
                        'Move Down',
                        Icons.arrow_downward_rounded,
                        () => _movePlaylist(i, 1),
                      ),
                    _miniPlaylistBtn(
                      sources[i].isEnabled ? 'Enabled' : 'Disabled',
                      sources[i].isEnabled
                          ? Icons.toggle_on_rounded
                          : Icons.toggle_off_outlined,
                      () async {
                        sources[i].isEnabled = !sources[i].isEnabled;
                        await _saveSettings();
                        unawaited(FloxIptvIngestionService.ensureDohProxyUrl());
                      },
                    ),
                    _miniPlaylistBtn(
                      'Delete',
                      Icons.delete_outline_rounded,
                      () => _deletePlaylist(sources[i]),
                      isDestructive: true,
                    ),
                  ],
                ),
              ],
            ),
          ),

        // CLOUD SYNC (/api/sync)
        _sectionLabel('Cloud Sync (OmiaTV Companion /api/sync)'),
        _pickerRow<String>(
          icon: Icons.playlist_play_rounded,
          title: 'Active playlist',
          subtitle: 'Choose active single playlist or merge all enabled playlists',
          currentValue: FloxExtendedSettingsStore.iptvActivePlaylistId,
          displayValue: activePlaylistLabel,
          options: [
            const FloxTvOption(
              value: 'all',
              label: 'All Playlists (Merged)',
              subtitle: 'Merge Live TV, Movies & Series from every playlist',
            ),
            for (final s in sources)
              FloxTvOption(
                value: s.id,
                label: s.name,
                subtitle: s.loginTypeLabel,
              ),
          ],
          onSelected: (v) async {
            FloxExtendedSettingsStore.iptvActivePlaylistId = v;
            await _saveSettings();
          },
        ),
        _actionRow(
          icon: Icons.cloud_upload_outlined,
          title: 'Share a playlist via Cloud Sync',
          subtitle: _isCloudSyncing
              ? 'Syncing with OmiaTV Companion cloud...'
              : (_cloudSyncMessage.isNotEmpty
                  ? _cloudSyncMessage
                  : 'Push playlists, favorites, progress & preferences via code ${FloxSettingsStore.profilePairingKey}'),
          trailing: 'Push',
          onTap: () async {
            setState(() => _isCloudSyncing = true);
            final res = await FloxIptvIngestionService.sharePlaylistsViaCloudSync();
            if (!mounted) return;
            setState(() {
              _isCloudSyncing = false;
              _cloudSyncMessage = res;
            });
            _showSnack(res);
          },
        ),
        _actionRow(
          icon: Icons.cloud_download_outlined,
          title: 'Import a playlist via Cloud Sync',
          subtitle:
              'Pull playlists, favorites, history & settings from OmiaTV Companion (/api/sync)',
          trailing: 'Pull',
          onTap: () async {
            setState(() => _isCloudSyncing = true);
            final res =
                await FloxIptvIngestionService.importPlaylistsViaCloudSync();
            if (!mounted) return;
            setState(() {
              _isCloudSyncing = false;
              _cloudSyncMessage = res;
            });
            _showSnack(res);
          },
        ),

        // PLAYLISTS & UPDATES
        _sectionLabel('Playlists & Updates'),
        Builder(
          builder: (_) {
            final isReloadRunning = (((progress.isUpdating &&
                        !progress.isSilentBackground) ||
                    FloxIptvDatabase.instance.isSyncing.value ||
                    FloxIptvIngestionService.isRefreshing) &&
                !FloxIptvIngestionStore.stopRequested);
            return _actionRow(
              focusNode: _updateRowFocus,
              icon: isReloadRunning
                  ? Icons.stop_circle_outlined
                  : Icons.sync_rounded,
              title: isReloadRunning ? 'Stop Reload' : 'Reload Playlist',
              accentOverride: isReloadRunning ? _crimson : null,
              subtitle: isReloadRunning
                  ? (progress.etaLabel.isNotEmpty
                      ? '${progress.phaseLabel} • ${progress.etaLabel}'
                      : progress.phaseLabel)
                  : (FloxIptvIngestionStore.lastError.isNotEmpty
                      ? 'Last sync error: ${FloxIptvIngestionStore.lastError}'
                      : 'Manually refresh active playlists, Live TV, VOD Movies, Series & TV Guide'),
              trailing: isReloadRunning ? 'Stop' : 'Reload',
              onTap: () async {
                if (isReloadRunning ||
                    ((FloxIptvIngestionStore.progressNotifier.value.isUpdating ||
                            FloxIptvDatabase.instance.isSyncing.value ||
                            FloxIptvIngestionService.isRefreshing) &&
                        !FloxIptvIngestionStore.stopRequested)) {
                  FloxIptvIngestionStore.requestStopUpdate();
                  FloxIptvDatabase.instance.cancelActiveSync();
                  if (mounted) setState(() {});
                  _showSnack('Reload stopped');
                  return;
                }
                final res = await FloxIptvDatabase.instance
                    .syncConfiguredSources(force: true);
                if (!mounted) return;
                setState(() {});
                if (res.error == 'Update cancelled') {
                  _showSnack('Update cancelled');
                } else if (res.liveCount > 0 ||
                    res.vodCount > 0 ||
                    res.seriesCount > 0) {
                  _showSnack(
                    'Synced ${res.liveCount} Live • ${res.vodCount} Movies • ${res.seriesCount} Series',
                  );
                } else if (res.error != null && res.error!.isNotEmpty) {
                  _showSnack(
                    'Sync failed: ${res.error}',
                    isError: true,
                  );
                }
              },
            );
          },
        ),
        _actionRow(
          focusNode: _testConnectionRowFocus,
          icon: Icons.network_check_rounded,
          title: 'TEST CONNECTION',
          subtitle: _isTestingConnection
              ? 'Probing configured IPTV endpoints...'
              : (_connectionTestStatus.isNotEmpty
                  ? _connectionTestStatus
                  : 'Test server reachability, auth & latency across all playlists'),
          trailing: _isTestingConnection ? '...' : 'TEST',
          accentOverride: _emerald,
          onTap: _runTestConnectionModal,
        ),
        _actionRow(
          icon: Icons.assessment_outlined,
          title: 'Report',
          subtitle: FloxIptvIngestionStore.effectiveReportSummary,
          trailing: 'View',
          onTap: () => _showSnack(FloxIptvIngestionStore.effectiveReportSummary),
        ),
        _toggleRow(
          icon: Icons.update_rounded,
          title: 'Auto-update active playlist only',
          subtitle: FloxExtendedSettingsStore.iptvAutoUpdateMode == 'active_only'
              ? 'Only the active playlist refreshes automatically'
              : 'Multiple selected playlists refresh automatically',
          value: FloxExtendedSettingsStore.iptvAutoUpdateMode == 'active_only',
          onChanged: (v) async {
            FloxExtendedSettingsStore.iptvAutoUpdateMode =
                v ? 'active_only' : 'multiple';
            await _saveSettings();
          },
        ),
        _pickerRow<String>(
          icon: Icons.schedule_rounded,
          title: 'Auto-update interval',
          subtitle: 'Frequency for automatic playlist & EPG refresh',
          currentValue: FloxExtendedSettingsStore.iptvAutoUpdateInterval,
          displayValue: FloxExtendedSettingsStore.iptvAutoUpdateInterval,
          options: const [
            FloxTvOption(value: 'Every 6 hours', label: 'Every 6 hours'),
            FloxTvOption(value: 'Every 12 hours', label: 'Every 12 hours'),
            FloxTvOption(value: 'Every 24 hours', label: 'Every 24 hours'),
            FloxTvOption(value: 'Every 48 hours', label: 'Every 48 hours'),
            FloxTvOption(value: 'Manual', label: 'Manual only'),
          ],
          onSelected: (v) async {
            FloxExtendedSettingsStore.iptvAutoUpdateInterval = v;
            await _saveSettings();
          },
        ),
        _pickerRow<String>(
          icon: Icons.bedtime_outlined,
          title: 'Automatic updates in standby',
          subtitle: 'Background refresh behavior while TV is idle',
          currentValue: FloxExtendedSettingsStore.iptvStandbyUpdates,
          displayValue: FloxExtendedSettingsStore.iptvStandbyUpdates,
          options: const [
            FloxTvOption(value: 'Not required', label: 'Not required'),
            FloxTvOption(value: 'Wi-Fi idle', label: 'Wi-Fi idle'),
            FloxTvOption(value: 'Always allow', label: 'Always allow'),
          ],
          onSelected: (v) async {
            FloxExtendedSettingsStore.iptvStandbyUpdates = v;
            await _saveSettings();
          },
        ),
        _pickerRow<int>(
          icon: Icons.history_rounded,
          title: 'EPG past retention',
          subtitle: 'Days of past EPG program data to keep cached',
          currentValue: FloxExtendedSettingsStore.iptvEpgPastRetentionDays,
          displayValue:
              '${FloxExtendedSettingsStore.iptvEpgPastRetentionDays} days',
          options: const [
            FloxTvOption(value: 1, label: '1 day'),
            FloxTvOption(value: 3, label: '3 days'),
            FloxTvOption(value: 7, label: '7 days (Default)'),
            FloxTvOption(value: 14, label: '14 days'),
          ],
          onSelected: (v) async {
            FloxExtendedSettingsStore.iptvEpgPastRetentionDays = v;
            await _saveSettings();
          },
        ),
        _toggleRow(
          icon: Icons.visibility_off_outlined,
          title: 'Hide new groups added during updates',
          subtitle: 'Automatically hide newly discovered groups until enabled',
          value: FloxExtendedSettingsStore.iptvHideNewGroupsOnUpdate,
          onChanged: (v) async {
            FloxExtendedSettingsStore.iptvHideNewGroupsOnUpdate = v;
            await _saveSettings();
          },
        ),

        // FLOX IPTV DISPLAY: SECTION ORDER, VISIBLE SECTIONS, BANNER, AVAILABILITY
        _sectionLabel('OmiaTV IPTV Display • Section & Visible Sections'),
        _pickerRow<String>(
          icon: Icons.reorder_rounded,
          title: 'TV tab order',
          subtitle: FloxExtendedSettingsStore.iptvTvTabOrder.join(' • '),
          currentValue: FloxExtendedSettingsStore.iptvTvTabOrder.first,
          displayValue: FloxExtendedSettingsStore.iptvTvTabOrder.first,
          options: const [
            FloxTvOption(
              value: 'Channels',
              label: 'Channels first (Channels • Favorites • Recent • EPG)',
            ),
            FloxTvOption(
              value: 'Favorites',
              label: 'Favorites first (Favorites • Channels • Recent • EPG)',
            ),
            FloxTvOption(
              value: 'EPG',
              label: 'EPG Guide first (EPG • Channels • Favorites • Categories)',
            ),
          ],
          onSelected: (v) async {
            if (v == 'Favorites') {
              FloxExtendedSettingsStore.iptvTvTabOrder = [
                'Favorites',
                'Channels',
                'Recent',
                'EPG',
                'Categories',
              ];
            } else if (v == 'EPG') {
              FloxExtendedSettingsStore.iptvTvTabOrder = [
                'EPG',
                'Channels',
                'Favorites',
                'Categories',
                'Recent',
              ];
            } else {
              FloxExtendedSettingsStore.resetIptvSectionOrderDefaults();
            }
            await _saveSettings();
          },
        ),
        _toggleRow(
          icon: Icons.new_releases_outlined,
          title: 'Visible sections: Last added',
          subtitle: 'Show newly added IPTV movies & series shelf',
          value: FloxExtendedSettingsStore.iptvShowLastAdded,
          onChanged: (v) async {
            FloxExtendedSettingsStore.iptvShowLastAdded = v;
            await _saveSettings();
          },
        ),
        _toggleRow(
          icon: Icons.movie_filter_outlined,
          title: 'Visible sections: Recent releases',
          subtitle: 'Show recently released VOD entries',
          value: FloxExtendedSettingsStore.iptvShowRecentReleases,
          onChanged: (v) async {
            FloxExtendedSettingsStore.iptvShowRecentReleases = v;
            await _saveSettings();
          },
        ),
        _toggleRow(
          icon: Icons.trending_up_rounded,
          title: 'Visible sections: Trending',
          subtitle: 'Show trending channels & VOD rows',
          value: FloxExtendedSettingsStore.iptvShowTrending,
          onChanged: (v) async {
            FloxExtendedSettingsStore.iptvShowTrending = v;
            await _saveSettings();
          },
        ),
        _toggleRow(
          icon: Icons.star_outline_rounded,
          title: 'Visible sections: Popular',
          subtitle: 'Show popular VOD & live TV picks',
          value: FloxExtendedSettingsStore.iptvShowPopular,
          onChanged: (v) async {
            FloxExtendedSettingsStore.iptvShowPopular = v;
            await _saveSettings();
          },
        ),
        _sectionLabel('Banner & Availability'),
        _toggleRow(
          icon: Icons.view_carousel_outlined,
          title: 'Show banner',
          subtitle: 'Display featured OmiaTV IPTV spotlight banner',
          value: FloxExtendedSettingsStore.iptvShowBanner,
          onChanged: (v) async {
            FloxExtendedSettingsStore.iptvShowBanner = v;
            await _saveSettings();
          },
        ),
        _toggleRow(
          icon: Icons.image_search_rounded,
          title: 'Banner changes with hovered poster',
          subtitle: 'Update backdrop preview when D-pad highlights a card',
          value: FloxExtendedSettingsStore.iptvBannerChangesWithHover,
          onChanged: (v) async {
            FloxExtendedSettingsStore.iptvBannerChangesWithHover = v;
            await _saveSettings();
          },
        ),
        _pickerRow<int>(
          icon: Icons.timer_outlined,
          title: 'Banner rotation & items',
          subtitle:
              '${FloxExtendedSettingsStore.iptvBannerItems} items • Rotation: ${FloxExtendedSettingsStore.iptvBannerRotationSec}s • Auto rotation: ${FloxExtendedSettingsStore.iptvBannerAutoRotation ? 'ON' : 'OFF'}',
          currentValue: FloxExtendedSettingsStore.iptvBannerRotationSec,
          displayValue: '${FloxExtendedSettingsStore.iptvBannerRotationSec}s',
          options: const [
            FloxTvOption(value: 5, label: '5 seconds (Fast)'),
            FloxTvOption(value: 8, label: '8 seconds (Balanced)'),
            FloxTvOption(value: 12, label: '12 seconds (Relaxed)'),
            FloxTvOption(value: 0, label: 'Auto rotation off'),
          ],
          onSelected: (v) async {
            FloxExtendedSettingsStore.iptvBannerRotationSec = v;
            FloxExtendedSettingsStore.iptvBannerAutoRotation = v > 0;
            await _saveSettings();
          },
        ),
        _pickerRow<String>(
          icon: Icons.fact_check_outlined,
          title: 'Content matching',
          subtitle: 'Uses the TMDB IDs available in your playlists',
          currentValue: FloxExtendedSettingsStore.iptvContentMatchingMode,
          displayValue: FloxExtendedSettingsStore.iptvContentMatchingMode,
          options: const [
            FloxTvOption(
              value: 'ID first, then name if needed',
              label: 'ID first, then name if needed',
              subtitle: 'Uses the TMDB IDs available in your playlists',
            ),
            FloxTvOption(
              value: 'Name match only',
              label: 'Name match only',
            ),
            FloxTvOption(
              value: 'Strict TMDB ID only',
              label: 'Strict TMDB ID only',
            ),
          ],
          onSelected: (v) async {
            FloxExtendedSettingsStore.iptvContentMatchingMode = v;
            await _saveSettings();
          },
        ),
        _toggleRow(
          icon: Icons.hide_source_rounded,
          title: 'Hide content to check and unavailable',
          subtitle: 'Filter unverified or unreachable items from shelves',
          value: FloxExtendedSettingsStore.iptvHideUnavailableContent,
          onChanged: (v) async {
            FloxExtendedSettingsStore.iptvHideUnavailableContent = v;
            await _saveSettings();
          },
        ),
        _toggleRow(
          icon: Icons.badge_outlined,
          title: 'Show unavailable badge',
          subtitle: 'Mark unavailable items cleanly when shown',
          value: FloxExtendedSettingsStore.iptvShowUnavailableBadge,
          onChanged: (v) async {
            FloxExtendedSettingsStore.iptvShowUnavailableBadge = v;
            await _saveSettings();
          },
        ),

        // GROUP MANAGEMENT & CHANNEL VISIBILITY
        _sectionLabel('Group & Channel Management'),
        _pickerRow<String>(
          icon: Icons.folder_copy_outlined,
          title: 'Group management scope',
          subtitle: 'Switch between TV, Movies, Series & Custom groups',
          currentValue: _groupTab,
          displayValue: _groupTab,
          options: const [
            FloxTvOption(value: 'TV', label: 'TV Groups'),
            FloxTvOption(value: 'Movies', label: 'Movies Groups'),
            FloxTvOption(value: 'Series', label: 'Series Groups'),
            FloxTvOption(value: 'Custom groups', label: 'Custom groups'),
          ],
          onSelected: (v) async => setState(() => _groupTab = v),
        ),
        _pickerRow<String>(
          icon: Icons.sort_by_alpha_rounded,
          title: 'Group sort order',
          subtitle: 'Original provider order or alphabetical A-Z',
          currentValue: FloxExtendedSettingsStore.iptvGroupSortMode,
          displayValue: FloxExtendedSettingsStore.iptvGroupSortMode,
          options: const [
            FloxTvOption(value: 'Original order', label: 'Original order'),
            FloxTvOption(value: 'Sort A-Z', label: 'Sort A-Z'),
          ],
          onSelected: (v) async {
            FloxExtendedSettingsStore.iptvGroupSortMode = v;
            await _saveSettings();
          },
        ),
        _toggleRow(
          icon: Icons.cleaning_services_outlined,
          title: 'Prefixes / suffixes cleanup',
          subtitle: 'Strip provider tags (e.g. |UK|, 4K|) from group titles',
          value: FloxExtendedSettingsStore.iptvStripGroupAffixes,
          onChanged: (v) async {
            FloxExtendedSettingsStore.iptvStripGroupAffixes = v;
            await _saveSettings();
          },
        ),
        _toggleRow(
          icon: Icons.lock_open_rounded,
          title: 'Unlock parental controls',
          subtitle: 'Allow viewing & toggling restricted groups in this session',
          value: FloxExtendedSettingsStore.iptvParentalUnlocked,
          onChanged: (v) async {
            FloxExtendedSettingsStore.iptvParentalUnlocked = v;
            await _saveSettings();
          },
        ),
        _actionRow(
          icon: Icons.visibility_outlined,
          title: 'Group visibility',
          subtitle:
              '${FloxExtendedSettingsStore.iptvHiddenGroups.length} hidden • Manage $_groupTab groups & counts',
          trailing: 'Manage',
          onTap: _openGroupVisibilityDialog,
        ),
        _actionRow(
          icon: Icons.tune_rounded,
          title: 'Channel visibility & order',
          subtitle:
              '${FloxExtendedSettingsStore.iptvHiddenChannelIds.length} hidden channels',
          trailing: 'Manage',
          onTap: _openChannelVisibilityDialog,
        ),

        // PLAYER, NETWORK, REMOTE SHORTCUTS, CONNECTION TEST & BACKUP
        _sectionLabel('Player, Network, Shortcuts & Backup'),
        _pickerRow<String>(
          icon: Icons.stream_rounded,
          title: 'Streaming delivery format',
          subtitle: 'Preferred Xtream live stream transport container',
          currentValue: FloxExtendedSettingsStore.iptvDeliveryFormat,
          displayValue: FloxExtendedSettingsStore.iptvDeliveryFormat,
          options: const [
            FloxTvOption(
                value: 'Transport Stream (.ts)',
                label: 'Transport Stream (.ts)'),
            FloxTvOption(value: 'HLS (.m3u8)', label: 'HLS (.m3u8)'),
          ],
          onSelected: (v) async {
            FloxExtendedSettingsStore.iptvDeliveryFormat = v;
            FloxExtendedSettingsStore.setPlaybackFormat(
              v.toLowerCase().contains('m3u8') ? 'hls' : 'mpegts',
              syncDelivery: false,
            );
            await _saveSettings();
          },
        ),
        _pickerRow<String>(
          icon: Icons.memory_rounded,
          title: 'HLS Buffering (TV)',
          subtitle: 'OmiaTV Player live stream buffer target',
          currentValue: FloxExtendedSettingsStore.iptvHlsBuffering,
          displayValue: FloxExtendedSettingsStore.iptvHlsBuffering,
          options: const [
            FloxTvOption(
                value: 'Default (recommended)', label: 'Default (recommended)'),
            FloxTvOption(value: 'Low Latency (2s)', label: 'Low Latency (2s)'),
            FloxTvOption(
                value: 'Large Buffer (15s)', label: 'Large Buffer (15s)'),
          ],
          onSelected: (v) async {
            FloxExtendedSettingsStore.iptvHlsBuffering = v;
            await _saveSettings();
          },
        ),
        _toggleRow(
          icon: Icons.history_toggle_off_rounded,
          title: 'Local timeshift',
          subtitle: 'Enable local pause/rewind buffer during live broadcasts',
          value: FloxExtendedSettingsStore.iptvLocalTimeshift,
          onChanged: (v) async {
            FloxExtendedSettingsStore.iptvLocalTimeshift = v;
            await _saveSettings();
          },
        ),
        _toggleRow(
          icon: Icons.hd_outlined,
          title: 'Auto-framerate - TV',
          subtitle: 'Match TV refresh rate during live channels',
          value: FloxExtendedSettingsStore.iptvAutoFramerateTv,
          onChanged: (v) async {
            FloxExtendedSettingsStore.iptvAutoFramerateTv = v;
            await _saveSettings();
          },
        ),
        _toggleRow(
          icon: Icons.movie_outlined,
          title: 'Auto-framerate - VOD',
          subtitle: 'Match TV refresh rate during VOD Movies & Series',
          value: FloxExtendedSettingsStore.iptvAutoFramerateVod,
          onChanged: (v) async {
            FloxExtendedSettingsStore.iptvAutoFramerateVod = v;
            await _saveSettings();
          },
        ),
        _sectionLabel('Network, ControlD DNS & User-Agent'),
        _toggleRow(
          icon: Icons.security_rounded,
          title: 'Custom DNS / DNS-over-HTTPS (DoH)',
          subtitle: 'Route playlist & stream lookups via encrypted DNS-over-HTTPS',
          value: FloxExtendedSettingsStore.iptvDohEnabled,
          onChanged: (v) async {
            FloxExtendedSettingsStore.iptvDohEnabled = v;
            await _saveSettings();
          },
        ),
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: Colors.white12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'One-Tap DNS / DoH Presets',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.bodyTitleSize,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in const [
                    (
                      label: 'System DNS',
                      url: '',
                      enable: false,
                    ),
                    (
                      label: 'ControlD Free DNS',
                      url: 'https://freedns.controld.com/p0',
                      enable: true,
                    ),
                    (
                      label: 'Google DNS',
                      url: 'https://dns.google/dns-query',
                      enable: true,
                    ),
                    (
                      label: 'Cloudflare 1.1.1.1',
                      url: 'https://cloudflare-dns.com/dns-query',
                      enable: true,
                    ),
                    (
                      label: 'NextDNS',
                      url: 'https://dns.nextdns.io/dns-query',
                      enable: true,
                    ),
                  ])
                    FloxTvFocusable(
                      focusNode: preset.label == 'ControlD Free DNS'
                          ? _dohPresetFocus
                          : null,
                      borderRadius: BorderRadius.circular(18),
                      onTap: () async {
                        FloxExtendedSettingsStore.iptvDnsProvider = preset.label;
                        FloxExtendedSettingsStore.iptvDohEnabled = preset.enable;
                        if (preset.url.isNotEmpty) {
                          _dohUrlCtrl.text = preset.url;
                          FloxExtendedSettingsStore.iptvDohUrl = preset.url;
                        }
                        await _saveSettings();
                        unawaited(FloxIptvIngestionService.ensureDohProxyUrl());
                      },
                      builder: (_, focused) {
                        final selected =
                            FloxExtendedSettingsStore.iptvDnsProvider ==
                                preset.label;
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? _accent.withValues(alpha: 0.22)
                                : (focused ? _focusFill : _bg),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: focused
                                  ? Colors.white
                                  : (selected ? _accent : Colors.white24),
                              width: focused ? 1.8 : 1.0,
                            ),
                          ),
                          child: Text(
                            preset.label,
                            style: TextStyle(
                              color: selected ? _accent : Colors.white,
                              fontSize: FloxTypography.subtitleSize,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'DoH / DNS Endpoint URL',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.bodyTitleSize,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              FloxTvDialogTextField(
                controller: _dohUrlCtrl,
                focusNode: _dohUrlFocus,
                prevFocusNode: _dohPresetFocus,
                nextFocusNode: _userAgentPresetFocus,
                textInputAction: TextInputAction.next,
                labelText: 'DoH URL',
                hintText: 'https://dns.google/dns-query',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.bodyTitleSize,
                ),
              ),
            ],
          ),
        ),
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: Colors.white12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Stream User-Agent Presets',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.bodyTitleSize,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final uaPreset in const [
                    (
                      label: 'VLC/3.0.20 LibVLC/3.0.20',
                      ua: 'VLC/3.0.20 LibVLC/3.0.20',
                    ),
                    (
                      label: 'VLC/3.0.18 LibVLC/3.0.18',
                      ua: 'VLC/3.0.18 LibVLC/3.0.18',
                    ),
                    (
                      label: 'OmiaTV Player (Android TV)',
                      ua: 'FLOX/1.1.14 (Linux; Android TV) Media3',
                    ),
                    (
                      label: 'Google / Chrome Android TV',
                      ua:
                          'Mozilla/5.0 (Linux; Android 12; AFTMM) AppleWebKit/537.36 Chrome/120.0.0.0 Safari/537.36',
                    ),
                    (label: 'Lavf/60.3.100', ua: 'Lavf/60.3.100'),
                  ])
                    FloxTvFocusable(
                      focusNode: uaPreset.label == 'VLC/3.0.20 LibVLC/3.0.20'
                          ? _userAgentPresetFocus
                          : null,
                      borderRadius: BorderRadius.circular(18),
                      onTap: () async {
                        FloxExtendedSettingsStore.iptvUserAgent = uaPreset.ua;
                        _userAgentCtrl.text = uaPreset.ua;
                        await _saveSettings();
                        unawaited(FloxIptvIngestionService.ensureDohProxyUrl());
                      },
                      builder: (_, focused) {
                        final selected =
                            FloxExtendedSettingsStore.iptvUserAgent ==
                                uaPreset.ua;
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? _accent.withValues(alpha: 0.22)
                                : (focused ? _focusFill : _bg),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: focused
                                  ? Colors.white
                                  : (selected ? _accent : Colors.white24),
                              width: focused ? 1.8 : 1.0,
                            ),
                          ),
                          child: Text(
                            uaPreset.label,
                            style: TextStyle(
                              color: selected ? _accent : Colors.white,
                              fontSize: FloxTypography.subtitleSize,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Custom Stream User-Agent',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.bodyTitleSize,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              FloxTvDialogTextField(
                controller: _userAgentCtrl,
                focusNode: _userAgentFocus,
                prevFocusNode: _userAgentPresetFocus,
                nextFocusNode: _saveNetworkFocus,
                textInputAction: TextInputAction.done,
                labelText: 'User-Agent',
                hintText: 'VLC/3.0.20 LibVLC/3.0.20',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.bodyTitleSize,
                ),
              ),
              const SizedBox(height: 10),
              FloxTvFocusable(
                focusNode: _saveNetworkFocus,
                borderRadius: BorderRadius.circular(10),
                onTap: () async {
                  FloxExtendedSettingsStore.iptvDohUrl =
                      _dohUrlCtrl.text.trim();
                  final ua = _userAgentCtrl.text.trim();
                  FloxExtendedSettingsStore.iptvUserAgent =
                      ua.isNotEmpty ? ua : 'VLC/3.0.20 LibVLC/3.0.20';
                  await _saveSettings();
                  unawaited(FloxIptvIngestionService.ensureDohProxyUrl());
                  _showSnack('Network, DNS & User-Agent settings saved');
                },
                builder: (_, focused) => Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  decoration: BoxDecoration(
                    color: focused ? _accent : _focusFill,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: focused
                          ? Colors.white
                          : _accent.withValues(alpha: 0.6),
                      width: focused ? 2.0 : 1.0,
                    ),
                  ),
                  child: Center(
                    child: Text(
                      'Save Network Settings',
                      style: TextStyle(
                        color: focused ? _bg : Colors.white,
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
        _actionRow(
          icon: Icons.settings_remote_rounded,
          title: 'Remote shortcuts (TV / VOD / Directional & OK / EPG)',
          subtitle:
              'OK: ${FloxExtendedSettingsStore.iptvShortcutOk} • D-pad: ${FloxExtendedSettingsStore.iptvShortcutDirections}',
          trailing: 'Reset defaults',
          onTap: () async {
            FloxExtendedSettingsStore.resetIptvShortcutDefaults();
            await _saveSettings();
            _showSnack('Remote shortcuts reset to defaults');
          },
        ),
        _actionRow(
          icon: Icons.save_alt_rounded,
          title: 'Backup & restore • Save now',
          subtitle:
              'Destination: ${FloxExtendedSettingsStore.iptvBackupDestination}',
          trailing: 'Save now',
          onTap: _saveBackupNow,
        ),
        _actionRow(
          icon: Icons.restore_page_outlined,
          title: 'Restore a backup',
          subtitle: 'Restore playlists, groups & OmiaTV IPTV settings snapshot',
          trailing: 'Restore',
          onTap: _restoreBackup,
        ),
        if (sources.isNotEmpty ||
            FloxSettingsStore.connectionById('iptv').isConnected)
          _actionRow(
            icon: Icons.link_off_rounded,
            title: 'Disconnect / Delete Playlist',
            subtitle: 'Remove one or more saved IPTV sources from this profile',
            accentOverride: _crimson,
            onTap: widget.onDisconnectPlaylist,
          ),
      ],
    );
  }

  Widget _statPill(String label, String value, Color valueColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: _bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white12),
      ),
      child: RichText(
        text: TextSpan(
          children: [
            TextSpan(
              text: '$label: ',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.55),
                fontSize: FloxTypography.subtitleSize,
                fontWeight: FontWeight.w600,
              ),
            ),
            TextSpan(
              text: value,
              style: TextStyle(
                color: valueColor,
                fontSize: FloxTypography.subtitleSize,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniPlaylistBtn(
    String label,
    IconData icon,
    VoidCallback onTap, {
    bool isDestructive = false,
  }) {
    final c = isDestructive ? const Color(0xFFF87171) : _accent;
    return FloxTvFocusable(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      builder: (_, focused) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: focused ? (isDestructive ? _crimson : _focusFill) : _bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: focused ? c : Colors.white24),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: focused ? Colors.white : c),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: focused ? Colors.white : Colors.white70,
                fontSize: FloxTypography.subtitleSize,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
