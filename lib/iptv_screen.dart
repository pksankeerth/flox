import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'flox_media_engine.dart';
import 'iptv_ingestion.dart';
import 'iptv_service.dart';
import 'player_screen.dart';
import 'profile_storage.dart';
import 'settings_screen.dart';
import 'settings_theme_store.dart';
import 'tv_focus.dart';
import 'vod_screen.dart';

export 'iptv_ingestion.dart';

/// Multi-level Sports filter constants (`Sports` -> `Region` -> `Sport/League`).
class FloxIptvSportsFilter {
  static const List<String> regionOptions = [
    'All Regions',
    'US',
    'UK',
    'India',
    'CA',
    'AU',
    'Global',
  ];

  static const List<String> sportOptions = [
    'All Sports',
    'NFL',
    'NBA',
    'Cricket',
    'Tennis',
    'Football / Soccer',
    'Motorsport',
  ];

  static bool matchesSportsChannel(IptvChannelEntry ch) {
    final cls = computeSportsClassification(ch.name, ch.group);
    return cls.sportsTags.contains('SPORTS');
  }

  static List<IptvChannelEntry> filterSportsChannels(
    List<IptvChannelEntry> input, {
    String region = 'All Regions',
    String sport = 'All Sports',
  }) {
    final regionCode = switch (region) {
      'All Regions' => '',
      'India' => 'IN',
      'Global' => 'GLOBAL',
      _ => region.toUpperCase(),
    };
    final leagueToken = switch (sport) {
      'All Sports' => '',
      'Football / Soccer' => 'FOOTBALL',
      _ => sport.toUpperCase().contains('CRICKET')
          ? 'CRICKET'
          : sport.toUpperCase().contains('TENNIS')
              ? 'TENNIS'
              : sport.toUpperCase().contains('MOTOR')
                  ? 'MOTORSPORT'
                  : sport.toUpperCase(),
    };

    return input.where((ch) {
      final cls = computeSportsClassification(ch.name, ch.group);
      if (!cls.sportsTags.contains('SPORTS')) return false;
      if (regionCode.isNotEmpty && cls.regionTag != regionCode) return false;
      if (leagueToken.isNotEmpty && !cls.sportsTags.contains(leagueToken)) {
        return false;
      }
      return true;
    }).toList();
  }
}

/// FLOX TV-First Live TV & Sports Hub screen (`Schedule beside the list` default,
/// plus `Classic` and `Guide grid` layouts), backed by SQLite (`FloxIptvDatabase`)
/// and unified `FloxPlayerService` singleton `Media3 ExoPlayer`.
class FloxIptvScreen extends StatefulWidget {
  final VoidCallback? onBackToChannels;
  final int initialTabIndex; // 0 = Live TV, 1 = Sports Hub
  final ValueChanged<String>? onNavigateAppSection;
  final IptvChannelEntry? initialChannel;

  const FloxIptvScreen({
    super.key,
    this.onBackToChannels,
    this.initialTabIndex = 0,
    this.onNavigateAppSection,
    this.initialChannel,
  });

  @override
  State<FloxIptvScreen> createState() => _FloxIptvScreenState();
}

class _FloxIptvScreenState extends State<FloxIptvScreen> {
  static const Color _bgDark = Color(0xFF070B12);
  static const Color _paneDark = Color(0xFF0C121E);
  static const Color _accentCyan = Color(0xFF00E5FF);
  static const Color _accentPink = Color(0xFFFF4D8D);
  static const String _previewOwnerId = 'flox_iptv_live_preview';
  static const String _prefLastChannelIdKey = 'flox_iptv_last_channel_id';

  final FloxPlayerService _player = FloxPlayerService.instance;
  final FloxIptvDatabase _db = FloxIptvDatabase.instance;

  late int _activeTab; // 0 = Live TV, 1 = Sports Hub
  int _drawerStep = 0; // 0 = Closed, 1 = Groups Drawer, 2 = Main App Rail

  // Filter state
  String _selectedProvider = 'All';
  String _selectedGroup = 'All';
  bool _favoritesOnly = false;
  bool _sportsOnly = false;
  String _sportsRegion = 'All Regions';
  String _sportsLeague = 'All Sports';
  String _searchQuery = '';
  bool _showSearchInput = false;

  // Paginated SQLite data
  List<({String providerName, int count})> _providers = const [];
  List<FloxGroupCount> _groups = const [];
  List<IptvChannelEntry> _channels = const [];
  int _totalChannels = 0;
  bool _loadingChannels = true;
  bool _loadingMore = false;
  Set<String> _favoriteIds = const {};

  // Active selection & preview
  IptvChannelEntry? _focusedChannel;
  IptvChannelEntry? _previewChannel;
  List<FloxEpgProgram> _epgSchedule = const [];
  bool _loadingEpg = false;
  bool _isFullscreenPushed = false;
  String _clockLabel = '';
  int _epgSeq = 0;

  final ScrollController _channelScroll = ScrollController();
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _firstChannelFocus = FocusNode(debugLabel: 'flox_live_first_ch');
  final FocusNode _firstGroupDrawerFocus =
      FocusNode(debugLabel: 'flox_drawer_groups_first');
  final FocusNode _drawerModeLiveFocus =
      FocusNode(debugLabel: 'flox_drawer_mode_live');
  final FocusNode _drawerModeMoviesFocus =
      FocusNode(debugLabel: 'flox_drawer_mode_movies');
  final FocusNode _drawerModeSeriesFocus =
      FocusNode(debugLabel: 'flox_drawer_mode_series');
  final FocusNode _firstAppRailFocus =
      FocusNode(debugLabel: 'flox_drawer_app_first');

  Timer? _clockTimer;

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTabIndex == 1 ? 1 : 0;
    if (_activeTab == 1) {
      _sportsOnly = true;
    }
    _updateClock();
    _clockTimer = Timer.periodic(const Duration(seconds: 20), (_) => _updateClock());
    _channelScroll.addListener(_onChannelListScroll);
    _db.revision.addListener(_onDbUpdated);
    _db.isSyncing.addListener(_onSyncStateChanged);
    FloxExtendedSettingsStore.revision.addListener(_onSettingsChanged);
    _bootstrapData();
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _channelScroll.dispose();
    _searchCtrl.dispose();
    _firstChannelFocus.dispose();
    _firstGroupDrawerFocus.dispose();
    _drawerModeLiveFocus.dispose();
    _drawerModeMoviesFocus.dispose();
    _drawerModeSeriesFocus.dispose();
    _firstAppRailFocus.dispose();
    _db.revision.removeListener(_onDbUpdated);
    _db.isSyncing.removeListener(_onSyncStateChanged);
    FloxExtendedSettingsStore.revision.removeListener(_onSettingsChanged);
    _player.cancelPendingOpens();
    if (!_isFullscreenPushed) {
      unawaited(_player.stop(ifOwnerId: _previewOwnerId));
    }
    super.dispose();
  }

  void _updateClock() {
    final now = DateTime.now();
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final wd = weekdays[(now.weekday - 1).clamp(0, 6)];
    final mo = months[(now.month - 1).clamp(0, 11)];
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    if (mounted) {
      setState(() => _clockLabel = '$hh:$mm  •  $wd, $mo ${now.day}');
    }
  }

  void _onSettingsChanged() {
    if (mounted) setState(() {});
  }

  void _onDbUpdated() {
    if (!mounted) return;
    _reloadGroupsAndChannels(resetScroll: _channels.isEmpty);
  }

  void _onSyncStateChanged() {
    if (!mounted) return;
    if (!_db.isSyncing.value) {
      _reloadGroupsAndChannels(resetScroll: _channels.isEmpty);
    } else {
      setState(() {});
    }
  }

  void _onChannelListScroll() {
    if (_loadingMore || _channels.length >= _totalChannels) return;
    if (_channelScroll.position.pixels >=
        _channelScroll.position.maxScrollExtent - 340) {
      _loadMoreChannels();
    }
  }

  Future<void> _bootstrapData() async {
    var counts = await _db.getCounts();
    if (counts.live == 0) {
      if (FloxIptvIngestionStore.entries.isEmpty) {
        await FloxIptvIngestionStore.loadCachedIntoStoreIfNeeded(
          FloxProfileStorage.activeProfileId,
        );
      }
      if (FloxIptvIngestionStore.entries.isNotEmpty) {
        await _db.seedFromLegacyEntriesIfEmpty(FloxIptvIngestionStore.entries);
        counts = await _db.getCounts();
      }
    }

    if (counts.live == 0 && _db.hasActiveConfiguredPlaylist()) {
      await _reloadGroupsAndChannels(resetScroll: true);
      final syncRes = await _db.syncActivePlaylistToSqlite();
      if (mounted && syncRes.liveCount > 0) {
        await _reloadGroupsAndChannels(resetScroll: true);
      }
    } else {
      await _reloadGroupsAndChannels(resetScroll: true);
    }

    if (widget.initialChannel != null && mounted) {
      final target = widget.initialChannel!;
      setState(() {
        _focusedChannel = target;
        if (!_channels.any((c) => c.id == target.id)) {
          _channels = [target, ..._channels];
        }
      });
      await _playChannelInPreview(target);
      return;
    }

    // Optional resume last channel ONLY when user enabled it in Settings (default OFF)
    if (FloxExtendedSettingsStore.iptvResumeLastChannel && _channels.isNotEmpty) {
      final prefs = await SharedPreferences.getInstance();
      final lastId = prefs.getString(_prefLastChannelIdKey) ?? '';
      final target = _channels.firstWhere(
        (c) => c.id == lastId,
        orElse: () => _channels.first,
      );
      if (mounted) {
        await _playChannelInPreview(target);
        if (FloxExtendedSettingsStore.iptvResumeFullscreen && mounted) {
          await _expandToFullscreen(target);
        }
      }
    }
  }

  Future<void> _reloadGroupsAndChannels({bool resetScroll = true}) async {
    final results = await Future.wait([
      _db.queryLiveGroups(providerName: _selectedProvider),
      _db.getFavoriteIds('live'),
      _db.queryLiveChannels(
        group: _selectedGroup,
        providerName: _selectedProvider,
        favoritesOnly: _favoritesOnly,
        sportsOnly: _sportsOnly,
        sportsRegion: _sportsRegion,
        sportsLeague: _sportsLeague,
        search: _searchQuery,
        limit: 120,
        offset: 0,
      ),
      _db.queryLiveProviders(),
    ]);
    if (!mounted) return;
    final grp = results[0] as List<FloxGroupCount>;
    final favs = results[1] as Set<String>;
    final page = results[2] as ({List<IptvChannelEntry> channels, int total});
    final provs = results[3] as List<({String providerName, int count})>;

    setState(() {
      _providers = provs;
      if (_selectedProvider != 'All' &&
          !provs.any((p) => p.providerName == _selectedProvider)) {
        _selectedProvider = 'All';
      }
      _groups = grp;
      _favoriteIds = favs;
      _channels = page.channels;
      _totalChannels = page.total;
      _loadingChannels = false;
      _loadingMore = false;
      if (_channels.isNotEmpty &&
          (_focusedChannel == null ||
              !_channels.any((c) => c.id == _focusedChannel!.id))) {
        _focusedChannel = _channels.first;
      }
    });
    if (resetScroll && _channelScroll.hasClients) {
      _channelScroll.jumpTo(0);
    }
    if (_focusedChannel != null) {
      unawaited(_loadEpgForChannel(_focusedChannel!));
    }
  }

  Future<void> _loadMoreChannels() async {
    if (_loadingMore || _channels.length >= _totalChannels) return;
    setState(() => _loadingMore = true);
    final page = await _db.queryLiveChannels(
      group: _selectedGroup,
      providerName: _selectedProvider,
      favoritesOnly: _favoritesOnly,
      sportsOnly: _sportsOnly,
      sportsRegion: _sportsRegion,
      sportsLeague: _sportsLeague,
      search: _searchQuery,
      limit: 120,
      offset: _channels.length,
    );
    if (!mounted) return;
    setState(() {
      _channels = [..._channels, ...page.channels];
      _totalChannels = page.total;
      _loadingMore = false;
    });
  }

  Future<void> _loadEpgForChannel(IptvChannelEntry channel) async {
    final seq = ++_epgSeq;
    setState(() => _loadingEpg = true);
    final list = await _db.queryChannelEpgSchedule(channel, limit: 16);
    if (!mounted || seq != _epgSeq) return;
    setState(() {
      _epgSchedule = list;
      _loadingEpg = false;
    });
  }

  Future<void> _playChannelInPreview(IptvChannelEntry ch) async {
    setState(() {
      _previewChannel = ch;
      _focusedChannel = ch;
    });
    unawaited(_loadEpgForChannel(ch));

    // Persist last watched & recent channel history cleanly
    unawaited(
      SharedPreferences.getInstance().then((prefs) => prefs.setString(_prefLastChannelIdKey, ch.id)),
    );
    unawaited(
      _db.upsertWatchHistory(
        itemId: ch.id,
        kind: 'live',
        title: ch.name,
        subtitle: ch.group,
        poster: ch.backdropUrl,
        streamUrl: ch.streamUrl,
        positionMs: 0,
        durationMs: 0,
        watched: false,
      ),
    );

    final headers = FloxPlayerService.buildPlaybackHeaders(
      customHeader: ch.customHeader,
    );
    await _player.stop();
    if (!mounted) return;
    await _player.openStream(
      rawUrl: ch.streamUrl,
      ownerId: _previewOwnerId,
      channelId: ch.id,
      isLive: true,
      headers: headers,
      customHeader: ch.customHeader,
      autoPlay: true,
    );
  }

  Future<void> _onChannelActivated(IptvChannelEntry ch) async {
    if (_previewChannel?.id == ch.id &&
        _player.canPromoteActiveStream(url: ch.streamUrl, channelId: ch.id)) {
      await _expandToFullscreen(ch);
      return;
    }
    await _playChannelInPreview(ch);
  }

  Future<void> _expandToFullscreen(IptvChannelEntry ch) async {
    if (_previewChannel?.id != ch.id ||
        !_player.canPromoteActiveStream(url: ch.streamUrl, channelId: ch.id)) {
      await _playChannelInPreview(ch);
    }

    _isFullscreenPushed = true;
    final queueUrls = [for (final c in _channels) c.streamUrl];
    final queueIds = [for (final c in _channels) c.id];
    final queueTitles = [for (final c in _channels) c.name];
    final queueSubs = [for (final c in _channels) c.currentProgram];

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxPlayerScreen(
          title: ch.name,
          subtitle: ch.currentProgram,
          streamUrl: ch.streamUrl,
          isLive: true,
          mediaId: ch.id,
          mediaType: 'iptv',
          channelQueue: queueUrls,
          channelIds: queueIds,
          channelTitles: queueTitles,
          channelSubtitles: queueSubs,
          customHeader: ch.customHeader,
          httpHeaders: FloxPlayerService.buildPlaybackHeaders(
            customHeader: ch.customHeader,
          ),
          promoteActivePreview: true,
          returnToPreviewOwnerId: _previewOwnerId,
          pausePreviewOnExit: false,
          onChannelIndexChanged: (nextIdx) {
            if (nextIdx >= 0 && nextIdx < _channels.length && mounted) {
              final switched = _channels[nextIdx];
              setState(() {
                _previewChannel = switched;
                _focusedChannel = switched;
              });
              unawaited(_loadEpgForChannel(switched));
            }
          },
        ),
      ),
    );
    _isFullscreenPushed = false;
  }

  Future<void> _showChannelContextMenu(IptvChannelEntry ch) async {
    final isFav = _favoriteIds.contains(ch.id);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF101828),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: _accentCyan.withValues(alpha: 0.45)),
        ),
        title: Text(
          ch.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.play_arrow, color: _accentCyan),
              title: const Text('Play in Full Screen',
                  style: TextStyle(color: Colors.white)),
              onTap: () {
                Navigator.pop(ctx);
                _expandToFullscreen(ch);
              },
            ),
            ListTile(
              leading: Icon(
                isFav ? Icons.star : Icons.star_outline,
                color: _accentPink,
              ),
              title: Text(
                isFav ? 'Remove from Favorites' : 'Add to Favorites',
                style: const TextStyle(color: Colors.white),
              ),
              onTap: () async {
                Navigator.pop(ctx);
                await _db.toggleFavorite(
                  itemId: ch.id,
                  kind: 'live',
                  name: ch.name,
                  groupName: ch.group,
                  logo: ch.backdropUrl,
                );
                await _reloadGroupsAndChannels(resetScroll: false);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _stepDrawerOut() {
    setState(() {
      _drawerStep = (_drawerStep + 1).clamp(0, 2);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_drawerStep == 1) {
        _firstGroupDrawerFocus.requestFocus();
      } else if (_drawerStep == 2) {
        _firstAppRailFocus.requestFocus();
      }
    });
  }

  void _stepDrawerIn() {
    if (_drawerStep <= 0) return;
    setState(() {
      _drawerStep = (_drawerStep - 1).clamp(0, 2);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_drawerStep == 1) {
        _firstGroupDrawerFocus.requestFocus();
      } else if (_drawerStep == 0) {
        _firstChannelFocus.requestFocus();
      }
    });
  }

  void _openVodScreen(String kind) {
    setState(() => _drawerStep = 0);
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => FloxVodScreen(initialKind: kind)),
    );
  }

  String get _activeCategoryHeading {
    if (_favoritesOnly) return 'Favorites';
    if (_sportsOnly) {
      final parts = ['Sports'];
      if (_sportsRegion != 'All Regions') parts.add(_sportsRegion);
      if (_sportsLeague != 'All Sports') parts.add(_sportsLeague);
      return parts.join(' • ');
    }
    return _selectedGroup == 'All' ? 'All channels' : _selectedGroup;
  }

  @override
  Widget build(BuildContext context) {
    final layout = FloxExtendedSettingsStore.iptvScreenLayout;
    final topGroups = _groups
        .where((g) => !g.name.toLowerCase().contains('sport'))
        .take(5)
        .toList();

    return Scaffold(
      backgroundColor: _bgDark,
      body: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (_drawerStep > 0) {
              _stepDrawerIn();
            } else if (widget.onBackToChannels != null) {
              widget.onBackToChannels!();
            } else {
              Navigator.of(context).maybePop();
            }
          },
          const SingleActivator(LogicalKeyboardKey.goBack): () {
            if (_drawerStep > 0) {
              _stepDrawerIn();
            } else if (widget.onBackToChannels != null) {
              widget.onBackToChannels!();
            } else {
              Navigator.of(context).maybePop();
            }
          },
        },
        child: SafeArea(
          child: Stack(
            children: [
              // Main Live TV Canvas
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildTopBarAndSportsFilters(topGroups),
                  Expanded(
                    child: layout == 'Guide grid'
                        ? _buildGuideGridLayout()
                        : layout == 'Classic'
                            ? _buildClassicLayout()
                            : _buildScheduleBesideListLayout(),
                  ),
                ],
              ),

              // Two-step Left-Arrow Slide-Out Drawers
              if (_drawerStep >= 1)
                Positioned.fill(
                  child: GestureDetector(
                    onTap: () => setState(() => _drawerStep = 0),
                    child: Container(
                      color: Colors.black.withValues(alpha: 0.55),
                    ),
                  ),
                ),

              if (_drawerStep >= 1)
                Positioned(
                  top: 0,
                  bottom: 0,
                  left: _drawerStep == 2 ? 236 : 0,
                  width: 286,
                  child: _buildGroupsDrawer(),
                ),

              if (_drawerStep == 2)
                Positioned(
                  top: 0,
                  bottom: 0,
                  left: 0,
                  width: 236,
                  child: _buildMainAppRailDrawer(),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openProviderPicker() async {
    final allTotal =
        _providers.fold<int>(0, (sum, p) => sum + p.count);
    final options = <FloxTvOption<String>>[
      FloxTvOption<String>(
        value: 'All',
        label: 'All Providers ($allTotal)',
        subtitle: 'Show channels from every synced IPTV playlist',
      ),
      for (final p in _providers)
        FloxTvOption<String>(
          value: p.providerName,
          label: '${p.providerName} (${p.count})',
          subtitle: 'Filter Live TV & Groups to ${p.providerName}',
        ),
    ];
    final chosen = await showFloxTvPickerModal<String>(
      context: context,
      title: 'Select IPTV Provider',
      currentValue: _selectedProvider,
      options: options,
    );
    if (chosen != null && chosen != _selectedProvider && mounted) {
      setState(() {
        _selectedProvider = chosen;
        _selectedGroup = 'All';
      });
      await _reloadGroupsAndChannels(resetScroll: true);
    }
  }

  Widget _buildTopBarAndSportsFilters(List<FloxGroupCount> topGroups) {
    final allProviderTotal =
        _providers.fold<int>(0, (sum, p) => sum + p.count);
    final activeProviderCount = _selectedProvider == 'All'
        ? allProviderTotal
        : _providers
            .where((p) => p.providerName == _selectedProvider)
            .map((p) => p.count)
            .firstOrNull ??
            _totalChannels;
    final providerPillLabel = _selectedProvider == 'All'
        ? 'All Providers ($allProviderTotal)'
        : '$_selectedProvider ($activeProviderCount)';

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      decoration: BoxDecoration(
        color: _paneDark,
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header strip: Brand + Drawer Hint + Provider Dropdown + Active Category Count + Clock/Sync
          Row(
            children: [
              // Clear outer left Home pill button when embedded in FloxHomeScreen
              if (widget.onBackToChannels != null) const SizedBox(width: 124),
              _LiveChipPill(
                icon: Icons.menu,
                label: 'Groups',
                selected: _drawerStep > 0,
                onPressed: _stepDrawerOut,
              ),
              const SizedBox(width: 8),
              _LiveChipPill(
                icon: Icons.dns_outlined,
                label: providerPillLabel,
                selected: _selectedProvider != 'All',
                onPressed: _openProviderPicker,
              ),
              const SizedBox(width: 10),
              Text(
                'FLOX',
                style: TextStyle(
                  color: _accentCyan,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '$_activeCategoryHeading  •  $_totalChannels',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (_showSearchInput)
                SizedBox(
                  width: 220,
                  height: 32,
                  child: TextField(
                    controller: _searchCtrl,
                    autofocus: true,
                    style: const TextStyle(color: Colors.white, fontSize: 12.5),
                    decoration: InputDecoration(
                      hintText: 'Filter channels...',
                      hintStyle: const TextStyle(color: Colors.white38),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.08),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(color: _accentCyan),
                      ),
                    ),
                    onChanged: (v) {
                      _searchQuery = v.trim();
                      unawaited(_reloadGroupsAndChannels(resetScroll: true));
                    },
                  ),
                ),
              const SizedBox(width: 8),
              _LiveChipPill(
                icon: Icons.search,
                label: 'Search',
                selected: _showSearchInput,
                onPressed: () {
                  setState(() {
                    _showSearchInput = !_showSearchInput;
                    if (!_showSearchInput && _searchQuery.isNotEmpty) {
                      _searchQuery = '';
                      _searchCtrl.clear();
                      unawaited(_reloadGroupsAndChannels(resetScroll: true));
                    }
                  });
                },
              ),
              const SizedBox(width: 8),
              ValueListenableBuilder<bool>(
                valueListenable: _db.isSyncing,
                builder: (context, syncing, _) => _LiveChipPill(
                  icon: syncing ? Icons.sync : Icons.refresh,
                  label: syncing ? 'Syncing...' : 'Sync',
                  selected: syncing,
                  onPressed:
                      syncing ? () {} : () => _db.syncActivePlaylistToSqlite(),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                _clockLabel,
                softWrap: false,
                overflow: TextOverflow.fade,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Row 1: Primary Filter Chips (All, Favorites, Sports, Top Groups)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _LiveChipPill(
                  label: 'All',
                  selected: !_favoritesOnly &&
                      !_sportsOnly &&
                      _selectedGroup == 'All',
                  onPressed: () {
                    setState(() {
                      _favoritesOnly = false;
                      _sportsOnly = false;
                      _selectedGroup = 'All';
                    });
                    unawaited(_reloadGroupsAndChannels(resetScroll: true));
                  },
                ),
                const SizedBox(width: 8),
                _LiveChipPill(
                  icon: Icons.star,
                  label: 'Favorites',
                  selected: _favoritesOnly,
                  onPressed: () {
                    setState(() {
                      _favoritesOnly = true;
                      _sportsOnly = false;
                      _selectedGroup = 'Favorites';
                    });
                    unawaited(_reloadGroupsAndChannels(resetScroll: true));
                  },
                ),
                const SizedBox(width: 8),
                _LiveChipPill(
                  icon: Icons.sports_football,
                  label: 'Sports',
                  selected: _sportsOnly,
                  accentColor: _accentPink,
                  onPressed: () {
                    setState(() {
                      _sportsOnly = true;
                      _favoritesOnly = false;
                      _selectedGroup = 'Sports';
                    });
                    unawaited(_reloadGroupsAndChannels(resetScroll: true));
                  },
                ),
                for (final g in topGroups) ...[
                  const SizedBox(width: 8),
                  _LiveChipPill(
                    label: '${g.name} (${g.count})',
                    selected: !_sportsOnly &&
                        !_favoritesOnly &&
                        _selectedGroup == g.name,
                    onPressed: () {
                      setState(() {
                        _sportsOnly = false;
                        _favoritesOnly = false;
                        _selectedGroup = g.name;
                      });
                      unawaited(_reloadGroupsAndChannels(resetScroll: true));
                    },
                  ),
                ],
              ],
            ),
          ),

          // Row 2 & Row 3: Multi-level Cascading Sports Filter (`Region` -> `Sport/League`)
          if (_sportsOnly) ...[
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final reg in FloxIptvSportsFilter.regionOptions) ...[
                    _LiveChipPill(
                      label: reg,
                      compact: true,
                      selected: _sportsRegion == reg,
                      onPressed: () {
                        setState(() => _sportsRegion = reg);
                        unawaited(_reloadGroupsAndChannels(resetScroll: true));
                      },
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final lg in FloxIptvSportsFilter.sportOptions) ...[
                    _LiveChipPill(
                      label: lg,
                      compact: true,
                      accentColor: _accentPink,
                      selected: _sportsLeague == lg,
                      onPressed: () {
                        setState(() => _sportsLeague = lg);
                        unawaited(_reloadGroupsAndChannels(resetScroll: true));
                      },
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Default 3-Zone FLOX TV Layout (`Schedule beside the list`):
  /// Left (~46%): Compact 2-line channel rows
  /// Top-Right (~54%, 66% height): Clean borderless preview surface
  /// Bottom-Right (~54%, 34% height): Live EPG Schedule list
  Widget _buildScheduleBesideListLayout() {
    return Row(
      children: [
        Expanded(
          flex: 46,
          child: _buildChannelListPane(),
        ),
        Container(width: 1, color: Colors.white.withValues(alpha: 0.08)),
        Expanded(
          flex: 54,
          child: Column(
            children: [
              Expanded(
                flex: 66,
                child: _buildPreviewPane(),
              ),
              Container(height: 1, color: Colors.white.withValues(alpha: 0.08)),
              Expanded(
                flex: 34,
                child: _buildEpgSchedulePane(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildClassicLayout() {
    return Row(
      children: [
        Expanded(
          flex: 44,
          child: _buildChannelListPane(),
        ),
        Container(width: 1, color: Colors.white.withValues(alpha: 0.08)),
        Expanded(
          flex: 56,
          child: Column(
            children: [
              Expanded(flex: 65, child: _buildPreviewPane()),
              Expanded(
                flex: 35,
                child: _buildClassicChannelSummary(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGuideGridLayout() {
    return Column(
      children: [
        SizedBox(
          height: 220,
          child: Row(
            children: [
              Expanded(flex: 45, child: _buildPreviewPane()),
              Expanded(flex: 55, child: _buildEpgSchedulePane()),
            ],
          ),
        ),
        Container(height: 1, color: Colors.white.withValues(alpha: 0.08)),
        Expanded(child: _buildChannelListPane()),
      ],
    );
  }

  Widget _buildChannelListPane() {
    return ValueListenableBuilder<bool>(
      valueListenable: _db.isSyncing,
      builder: (context, syncing, _) {
        if (_loadingChannels || (_channels.isEmpty && syncing)) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(color: _accentCyan),
                const SizedBox(height: 12),
                ValueListenableBuilder<String>(
                  valueListenable: _db.syncStatus,
                  builder: (_, msg, __) => Text(
                    msg.isNotEmpty ? msg : 'Syncing channels...',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ),
              ],
            ),
          );
        }
        if (_channels.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.live_tv_outlined, size: 46, color: Colors.white24),
                  const SizedBox(height: 12),
                  Text(
                    'No channels found in $_activeCategoryHeading',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _LiveChipPill(
                    icon: Icons.refresh,
                    label: 'Sync IPTV Playlist',
                    selected: true,
                    onPressed: () => _db.syncActivePlaylistToSqlite(),
                  ),
                ],
              ),
            ),
          );
        }

        return ListView.separated(
          controller: _channelScroll,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          itemCount: _channels.length + (_loadingMore ? 1 : 0),
          separatorBuilder: (_, __) => const SizedBox(height: 5),
          itemBuilder: (context, idx) {
            if (idx >= _channels.length) {
              return const Padding(
                padding: EdgeInsets.all(14),
                child: Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                        strokeWidth: 2.2, color: _accentCyan),
                  ),
                ),
              );
            }
            final ch = _channels[idx];
            return _LiveChannelRow(
              channel: ch,
              focusNode: idx == 0 ? _firstChannelFocus : null,
              isPreviewing: _previewChannel?.id == ch.id,
              isFavorite: _favoriteIds.contains(ch.id),
              onLeftArrow: _stepDrawerOut,
              onFocusGained: () {
                if (_focusedChannel?.id != ch.id) {
                  setState(() => _focusedChannel = ch);
                  unawaited(_loadEpgForChannel(ch));
                }
              },
              onPlayArrowTap: () => _playChannelInPreview(ch),
              onActivate: () => _onChannelActivated(ch),
              onLongPress: () => _showChannelContextMenu(ch),
            );
          },
        );
      },
    );
  }

  /// Borderless clean preview frame using FloxPlayerService shared Texture.
  /// Zero player-switcher pills or visual clutter.
  Widget _buildPreviewPane() {
    final active = _previewChannel ?? _focusedChannel;
    return Container(
      color: Colors.black,
      child: FloxTvFocusable(
        onTap: () {
          if (active != null) {
            _expandToFullscreen(active);
          }
        },
        builder: (context, focused) => Container(
          decoration: BoxDecoration(
            color: Colors.black,
            border: focused
                ? Border.all(color: _accentCyan, width: 2.5)
                : null,
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_previewChannel != null)
                ValueListenableBuilder<String>(
                  valueListenable: _player.activeOwnerId,
                  builder: (context, ownerId, _) {
                    return ValueListenableBuilder<String>(
                      valueListenable: _player.activeUrl,
                      builder: (context, activeUrl, __) {
                        final isPreviewActive = _previewChannel != null &&
                            ownerId == _previewOwnerId &&
                            activeUrl.trim().isNotEmpty;
                        if (!isPreviewActive) {
                          return const ColoredBox(color: Colors.black);
                        }
                        return _player.buildVideoSurface(
                          aspectMode: FloxVideoAspectMode.fit,
                          surfaceKey: ValueKey(
                            'iptv_preview_${_previewChannel!.streamUrl}',
                          ),
                        );
                      },
                    );
                  },
                )
              else
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.live_tv_rounded,
                        size: 46,
                        color: Colors.white.withValues(alpha: 0.25),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        active != null
                            ? 'Press OK or ▶ on ${active.name} to preview'
                            : 'Select a channel to preview',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.65),
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),

              // Subtle top-left channel tag when previewing or buffering
              if (_previewChannel != null)
                Positioned(
                  top: 10,
                  left: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      _previewChannel!.sourceName.trim().isNotEmpty
                          ? '${_previewChannel!.number}  ${_previewChannel!.name}  •  ${_previewChannel!.sourceName}'
                          : '${_previewChannel!.number}  ${_previewChannel!.name}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),

              if (_previewChannel != null)
                ValueListenableBuilder<bool>(
                  valueListenable: _player.isBuffering,
                  builder: (context, buffering, _) {
                    return ValueListenableBuilder<String?>(
                      valueListenable: _player.errorMessage,
                      builder: (context, err, __) {
                        if (err != null) {
                          return Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.8),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                err,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                style: const TextStyle(
                                    color: Colors.redAccent, fontSize: 12),
                              ),
                            ),
                          );
                        }
                        if (!buffering) return const SizedBox.shrink();
                        return const Center(
                          child: SizedBox(
                            width: 26,
                            height: 26,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: _accentCyan,
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEpgSchedulePane() {
    final target = _focusedChannel ?? _previewChannel;
    final nowUtc = DateTime.now().toUtc();
    return Container(
      color: _paneDark,
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (target != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    target.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                Text(
                  target.group,
                  style: TextStyle(
                    color: _accentCyan.withValues(alpha: 0.85),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          const SizedBox(height: 6),
          if (_loadingEpg)
            const Expanded(
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: _accentCyan,
                  ),
                ),
              ),
            )
          else if (_epgSchedule.isEmpty)
            Expanded(
              child: Center(
                child: Text(
                  'No upcoming EPG guide programs available.',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.5)),
                ),
              ),
            )
          else
            Expanded(
              child: ListView.separated(
                itemCount: _epgSchedule.length,
                separatorBuilder: (_, __) => const SizedBox(height: 4),
                itemBuilder: (context, idx) {
                  final prog = _epgSchedule[idx];
                  final isCurrent = idx == 0;
                  final frac = isCurrent ? prog.progressAt(nowUtc) : 0.0;
                  return Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: isCurrent
                          ? _accentCyan.withValues(alpha: 0.1)
                          : Colors.white.withValues(alpha: 0.03),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isCurrent
                            ? _accentCyan.withValues(alpha: 0.4)
                            : Colors.white10,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              prog.formattedStart(),
                              style: TextStyle(
                                color: isCurrent ? _accentCyan : Colors.white54,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                prog.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isCurrent
                                      ? Colors.white
                                      : Colors.white70,
                                  fontSize: 12.5,
                                  fontWeight: isCurrent
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (isCurrent) ...[
                          if (prog.description.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              prog.description,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.65),
                                fontSize: 11,
                              ),
                            ),
                          ],
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              value: frac,
                              minHeight: 2.5,
                              backgroundColor: Colors.white12,
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                  _accentCyan),
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildClassicChannelSummary() {
    final target = _focusedChannel ?? _previewChannel;
    if (target == null) return const SizedBox.shrink();
    return Container(
      color: _paneDark,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${target.number}  ${target.name}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Now: ${target.currentProgram} (${target.currentTimeRange})',
            style: const TextStyle(color: _accentCyan, fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Next: ${target.nextProgram}',
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
        ],
      ),
    );
  }

  /// Step 1 Drawer: Groups / Categories Drawer (`FLOX` header, `Live TV | Movies | Series`
  /// pills, `All channels`, `Favourites`, pinned & provider groups).
  Widget _buildGroupsDrawer() {
    // Clear the floating Home pill button in FloxHomeScreen when Step 1 drawer is at left: 0.
    final topHeaderInset = widget.onBackToChannels != null ? 68.0 : 16.0;
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0E1525),
        border: Border(
          right: BorderSide(color: _accentCyan.withValues(alpha: 0.25)),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.65),
            blurRadius: 24,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16, topHeaderInset, 16, 10),
            child: Row(
              children: [
                Text(
                  'FLOX',
                  style: TextStyle(
                    color: _accentCyan,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.5,
                  ),
                ),
                const Spacer(),
                Text(
                  '◀ App Rail',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: FocusTraversalGroup(
              policy: OrderedTraversalPolicy(),
              child: Row(
                children: [
                  Expanded(
                    child: FocusTraversalOrder(
                      order: const NumericFocusOrder(0),
                      child: _LiveChipPill(
                        focusNode: _drawerModeLiveFocus,
                        label: 'Live TV',
                        compact: true,
                        selected: true,
                        onKeyEvent: (_, event) {
                          if (event is! KeyDownEvent &&
                              event is! KeyRepeatEvent) {
                            return KeyEventResult.ignored;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                            _drawerModeMoviesFocus.requestFocus();
                            return KeyEventResult.handled;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                            _stepDrawerOut();
                            return KeyEventResult.handled;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                            _firstGroupDrawerFocus.requestFocus();
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        onPressed: () => setState(() => _drawerStep = 0),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: FocusTraversalOrder(
                      order: const NumericFocusOrder(1),
                      child: _LiveChipPill(
                        focusNode: _drawerModeMoviesFocus,
                        label: 'Movies',
                        compact: true,
                        selected: false,
                        onKeyEvent: (_, event) {
                          if (event is! KeyDownEvent &&
                              event is! KeyRepeatEvent) {
                            return KeyEventResult.ignored;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                            _drawerModeLiveFocus.requestFocus();
                            return KeyEventResult.handled;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                            _drawerModeSeriesFocus.requestFocus();
                            return KeyEventResult.handled;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                            _firstGroupDrawerFocus.requestFocus();
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        onPressed: () => _openVodScreen('movie'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: FocusTraversalOrder(
                      order: const NumericFocusOrder(2),
                      child: _LiveChipPill(
                        focusNode: _drawerModeSeriesFocus,
                        label: 'Series',
                        compact: true,
                        selected: false,
                        onKeyEvent: (_, event) {
                          if (event is! KeyDownEvent &&
                              event is! KeyRepeatEvent) {
                            return KeyEventResult.ignored;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                            _drawerModeMoviesFocus.requestFocus();
                            return KeyEventResult.handled;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                            _stepDrawerIn();
                            return KeyEventResult.handled;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                            _firstGroupDrawerFocus.requestFocus();
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        onPressed: () => _openVodScreen('series'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                _DrawerRowItem(
                  focusNode: _firstGroupDrawerFocus,
                  icon: Icons.live_tv,
                  label: 'All channels',
                  selected: !_favoritesOnly &&
                      !_sportsOnly &&
                      _selectedGroup == 'All',
                  onArrowUp: () => _drawerModeLiveFocus.requestFocus(),
                  onArrowLeft: _stepDrawerOut,
                  onArrowRight: _stepDrawerIn,
                  onTap: () {
                    setState(() {
                      _favoritesOnly = false;
                      _sportsOnly = false;
                      _selectedGroup = 'All';
                      _drawerStep = 0;
                    });
                    unawaited(_reloadGroupsAndChannels(resetScroll: true));
                  },
                ),
                _DrawerRowItem(
                  icon: Icons.star_outline,
                  label: 'Favourites',
                  countText: '${_favoriteIds.length}',
                  selected: _favoritesOnly,
                  onArrowLeft: _stepDrawerOut,
                  onArrowRight: _stepDrawerIn,
                  onTap: () {
                    setState(() {
                      _favoritesOnly = true;
                      _sportsOnly = false;
                      _drawerStep = 0;
                    });
                    unawaited(_reloadGroupsAndChannels(resetScroll: true));
                  },
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(8, 10, 8, 6),
                  child: Text(
                    'GROUPS (Hold OK to Pin)',
                    style: TextStyle(
                      color: Colors.white38,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.0,
                    ),
                  ),
                ),
                for (final g in _groups)
                  _DrawerRowItem(
                    icon: g.isPinned ? Icons.push_pin : Icons.folder_outlined,
                    iconColor: g.isPinned ? _accentPink : null,
                    label: g.name,
                    countText: '${g.count}',
                    selected: !_favoritesOnly &&
                        !_sportsOnly &&
                        _selectedGroup == g.name,
                    onArrowLeft: _stepDrawerOut,
                    onArrowRight: _stepDrawerIn,
                    onTap: () {
                      setState(() {
                        _favoritesOnly = false;
                        _sportsOnly = false;
                        _selectedGroup = g.name;
                        _drawerStep = 0;
                      });
                      unawaited(_reloadGroupsAndChannels(resetScroll: true));
                    },
                    onLongPress: () => _db.togglePinnedGroup(g.name, 'live'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Step 2 Drawer: Main FLOX App Rail (`Home`, `Search`, `Movies`, `Series`,
  /// `Multi-view`, `TV Catalogue`, `Playlists`, `Catch-up`, `Recordings`,
  /// `Settings`, `Reload playlist`, + active playlist footer).
  Widget _buildMainAppRailDrawer() {
    final activePlaylistName = FloxSettingsStore.iptvSources
            .where((s) => s.isEnabled)
            .map((s) => s.name)
            .firstOrNull ??
        'FLOX Playlist';

    return Focus(
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.arrowRight) {
          _stepDrawerIn();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF090E1A),
          border: Border(
            right: BorderSide(color: _accentPink.withValues(alpha: 0.35)),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                widget.onBackToChannels != null ? 68 : 16,
                16,
                12,
              ),
              child: Text(
                'FLOX',
                style: TextStyle(
                  color: _accentPink,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.6,
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                children: [
                  _DrawerRowItem(
                    focusNode: _firstAppRailFocus,
                    icon: Icons.home_outlined,
                    label: 'Home',
                    onTap: () {
                      setState(() => _drawerStep = 0);
                      if (widget.onBackToChannels != null) {
                        widget.onBackToChannels!();
                      }
                    },
                  ),
                  _DrawerRowItem(
                    icon: Icons.search,
                    label: 'Search',
                    onTap: () {
                      setState(() {
                        _drawerStep = 0;
                        _showSearchInput = true;
                      });
                    },
                  ),
                  _DrawerRowItem(
                    icon: Icons.movie_outlined,
                    label: 'Movies',
                    onTap: () => _openVodScreen('movie'),
                  ),
                  _DrawerRowItem(
                    icon: Icons.tv,
                    label: 'Series',
                    onTap: () => _openVodScreen('series'),
                  ),
                  _DrawerRowItem(
                    icon: Icons.grid_view_rounded,
                    label: 'Multi-view',
                    onTap: () {
                      setState(() => _drawerStep = 0);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('FLOX Multi-view keeps hardware decoding single-surface on Fire TV.'),
                        ),
                      );
                    },
                  ),
                  _DrawerRowItem(
                    icon: Icons.menu_book_outlined,
                    label: 'TV Catalogue',
                    onTap: () {
                      setState(() {
                        _favoritesOnly = false;
                        _sportsOnly = false;
                        _selectedGroup = 'All';
                        _drawerStep = 0;
                      });
                      unawaited(_reloadGroupsAndChannels(resetScroll: true));
                    },
                  ),
                  _DrawerRowItem(
                    icon: Icons.playlist_play,
                    label: 'Playlists',
                    onTap: () {
                      setState(() => _drawerStep = 0);
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const FloxIptvPlaylistsScreen(),
                        ),
                      );
                    },
                  ),
                  _DrawerRowItem(
                    icon: Icons.replay_circle_filled_outlined,
                    label: 'Catch-up',
                    onTap: () => setState(() => _drawerStep = 0),
                  ),
                  _DrawerRowItem(
                    icon: Icons.fiber_manual_record_outlined,
                    label: 'Recordings',
                    onTap: () => setState(() => _drawerStep = 0),
                  ),
                  _DrawerRowItem(
                    icon: Icons.settings_outlined,
                    label: 'Settings',
                    onTap: () {
                      setState(() => _drawerStep = 0);
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              const FloxSettingsScreen(initialCategoryIndex: 5),
                        ),
                      );
                    },
                  ),
                  _DrawerRowItem(
                    icon: Icons.refresh,
                    label: 'Reload playlist',
                    onTap: () {
                      setState(() => _drawerStep = 0);
                      unawaited(_db.syncConfiguredSources());
                    },
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.45),
                border: Border(
                  top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    activePlaylistName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$_totalChannels channels',
                    style: TextStyle(
                      color: _accentCyan.withValues(alpha: 0.85),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LiveChannelRow extends StatefulWidget {
  final IptvChannelEntry channel;
  final FocusNode? focusNode;
  final bool isPreviewing;
  final bool isFavorite;
  final VoidCallback onLeftArrow;
  final VoidCallback onFocusGained;
  final VoidCallback onPlayArrowTap;
  final VoidCallback onActivate;
  final VoidCallback onLongPress;

  const _LiveChannelRow({
    required this.channel,
    this.focusNode,
    required this.isPreviewing,
    required this.isFavorite,
    required this.onLeftArrow,
    required this.onFocusGained,
    required this.onPlayArrowTap,
    required this.onActivate,
    required this.onLongPress,
  });

  @override
  State<_LiveChannelRow> createState() => _LiveChannelRowState();
}

class _LiveChannelRowState extends State<_LiveChannelRow> {
  bool _focused = false;
  bool _playBtnFocused = false;

  @override
  Widget build(BuildContext context) {
    final ch = widget.channel;
    final activeHighlight = _focused || _playBtnFocused;
    final borderColor = _focused
        ? const Color(0xFFFF4D8D)
        : widget.isPreviewing
            ? const Color(0xFF00E5FF)
            : Colors.white.withValues(alpha: 0.08);

    return Row(
      children: [
        Expanded(
          child: FloxTvFocusable(
            focusNode: widget.focusNode,
            onFocusChange: (f) {
              setState(() => _focused = f);
              if (f) widget.onFocusGained();
            },
            onKeyEvent: (_, event) {
              if (event is KeyDownEvent &&
                  event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                widget.onLeftArrow();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            onTap: widget.onActivate,
            onLongPress: widget.onLongPress,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 110),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: activeHighlight
                    ? const Color(0xFF172238)
                    : widget.isPreviewing
                        ? const Color(0xFF0F1B2E)
                        : const Color(0xFF0C121E),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: borderColor,
                  width: _focused ? 2.5 : 1.2,
                ),
                boxShadow: _focused
                    ? [
                        BoxShadow(
                          color: const Color(0xFFFF4D8D).withValues(alpha: 0.35),
                          blurRadius: 12,
                        ),
                      ]
                    : const [],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 38,
                        child: Text(
                          ch.number,
                          style: TextStyle(
                            color: widget.isPreviewing
                                ? const Color(0xFF00E5FF)
                                : Colors.white54,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Container(
                        width: 30,
                        height: 22,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.07),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: ch.backdropUrl.isNotEmpty
                              ? Image.network(
                                  ch.backdropUrl,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, __, ___) => const Icon(
                                    Icons.tv,
                                    size: 14,
                                    color: Colors.white38,
                                  ),
                                )
                              : const Icon(
                                  Icons.tv,
                                  size: 14,
                                  color: Colors.white38,
                                ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          ch.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: widget.isPreviewing || _focused
                                ? FontWeight.w800
                                : FontWeight.w700,
                          ),
                        ),
                      ),
                      if (ch.sourceName.trim().isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(left: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14),
                            ),
                          ),
                          child: Text(
                            ch.sourceName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.72),
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      if (widget.isFavorite)
                        const Padding(
                          padding: EdgeInsets.only(left: 6),
                          child: Icon(
                            Icons.star,
                            size: 14,
                            color: Color(0xFFFF4D8D),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const SizedBox(width: 78),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ch.currentProgram,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.65),
                                fontSize: 11.5,
                              ),
                            ),
                            const SizedBox(height: 3),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: LinearProgressIndicator(
                                value: ch.progress.clamp(0.0, 1.0),
                                minHeight: 2.5,
                                backgroundColor: Colors.white12,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  widget.isPreviewing
                                      ? const Color(0xFF00E5FF)
                                      : const Color(0xFFFF4D8D),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        FloxTvFocusable(
          onFocusChange: (f) => setState(() => _playBtnFocused = f),
          onTap: widget.onPlayArrowTap,
          child: AnimatedScale(
            duration: const Duration(milliseconds: 110),
            scale: _playBtnFocused ? 1.05 : 1.0,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 110),
              width: 38,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _playBtnFocused
                    ? const Color(0xFF1A2639)
                    : widget.isPreviewing
                        ? const Color(0xFF172738)
                        : const Color(0xEB141923),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: _playBtnFocused
                      ? const Color(0xFF00E5FF)
                      : widget.isPreviewing
                          ? const Color(0xFF00E5FF).withValues(alpha: 0.7)
                          : Colors.white24,
                  width: _playBtnFocused ? 2.5 : 1.5,
                ),
                boxShadow: _playBtnFocused
                    ? [
                        BoxShadow(
                          color: const Color(0xFF00E5FF).withValues(alpha: 0.45),
                          blurRadius: 12,
                        ),
                      ]
                    : null,
              ),
              child: Icon(
                Icons.play_arrow_rounded,
                size: 22,
                color: _playBtnFocused || widget.isPreviewing
                    ? const Color(0xFF00E5FF)
                    : Colors.white,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LiveChipPill extends StatefulWidget {
  final FocusNode? focusNode;
  final IconData? icon;
  final String label;
  final bool selected;
  final bool compact;
  final Color accentColor;
  final KeyEventResult Function(FocusNode, KeyEvent)? onKeyEvent;
  final VoidCallback onPressed;

  const _LiveChipPill({
    this.focusNode,
    this.icon,
    required this.label,
    required this.selected,
    this.compact = false,
    this.accentColor = const Color(0xFF00E5FF),
    this.onKeyEvent,
    required this.onPressed,
  });

  @override
  State<_LiveChipPill> createState() => _LiveChipPillState();
}

class _LiveChipPillState extends State<_LiveChipPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: widget.focusNode,
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: widget.onKeyEvent,
      onTap: widget.onPressed,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 110),
        scale: _focused ? 1.05 : 1.0,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: EdgeInsets.symmetric(
            horizontal: widget.compact ? 11 : 13,
            vertical: widget.compact ? 5 : 7,
          ),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _focused
                ? const Color(0xFF1A2639)
                : widget.selected
                    ? const Color(0xFF192739)
                    : const Color(0xEB141923),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: _focused
                  ? const Color(0xFF00E5FF)
                  : widget.selected
                      ? widget.accentColor
                      : Colors.white24,
              width: _focused ? 2.5 : 1.5,
            ),
            boxShadow: _focused
                ? [
                    BoxShadow(
                      color: const Color(0xFF00E5FF).withValues(alpha: 0.45),
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (widget.icon != null) ...[
                Icon(
                  widget.icon,
                  size: widget.compact ? 14 : 16,
                  color: _focused ? const Color(0xFF00E5FF) : Colors.white,
                ),
                const SizedBox(width: 5),
              ],
              Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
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

class _DrawerRowItem extends StatefulWidget {
  final FocusNode? focusNode;
  final IconData icon;
  final Color? iconColor;
  final String label;
  final String? countText;
  final bool selected;
  final VoidCallback? onArrowUp;
  final VoidCallback? onArrowLeft;
  final VoidCallback? onArrowRight;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _DrawerRowItem({
    this.focusNode,
    required this.icon,
    this.iconColor,
    required this.label,
    this.countText,
    this.selected = false,
    this.onArrowUp,
    this.onArrowLeft,
    this.onArrowRight,
    required this.onTap,
    this.onLongPress,
  });

  @override
  State<_DrawerRowItem> createState() => _DrawerRowItemState();
}

class _DrawerRowItemState extends State<_DrawerRowItem> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: FloxTvFocusable(
        focusNode: widget.focusNode,
        onFocusChange: (f) => setState(() => _focused = f),
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
              widget.onArrowUp != null) {
            widget.onArrowUp!();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
              widget.onArrowLeft != null) {
            widget.onArrowLeft!();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowRight &&
              widget.onArrowRight != null) {
            widget.onArrowRight!();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: AnimatedScale(
          duration: const Duration(milliseconds: 100),
          scale: _focused ? 1.03 : 1.0,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: _focused
                  ? const Color(0xFF1A2639)
                  : widget.selected
                      ? const Color(0xFF192434)
                      : const Color(0xEB141923),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: _focused
                    ? const Color(0xFF00E5FF)
                    : widget.selected
                        ? const Color(0xFF00E5FF).withValues(alpha: 0.5)
                        : Colors.white24,
                width: _focused ? 2.5 : 1.5,
              ),
              boxShadow: _focused
                  ? [
                      BoxShadow(
                        color: const Color(0xFF00E5FF).withValues(alpha: 0.4),
                        blurRadius: 12,
                      ),
                    ]
                  : null,
            ),
            child: Row(
              children: [
                Icon(
                  widget.icon,
                  size: 16,
                  color: widget.iconColor ??
                      (_focused || widget.selected
                          ? const Color(0xFF00E5FF)
                          : Colors.white),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight:
                          widget.selected ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                ),
                if (widget.countText != null)
                  Text(
                    widget.countText!,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
