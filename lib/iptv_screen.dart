import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'flox_media_engine.dart';
import 'flox_multiview_screen.dart';
import 'iptv_ingestion.dart';
import 'iptv_service.dart';
import 'player_screen.dart';
import 'profile_storage.dart';
import 'services/flox_nav_shell.dart';
import 'settings_screen.dart';
import 'settings_theme_store.dart';
import 'tv_focus.dart';
import 'vod_screen.dart';
import 'widgets/flox_channel_action_row.dart';
import 'widgets/flox_search_bar.dart';
import 'widgets/live_clock_widget.dart';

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

  static const List<String> cricketTokens = [
    'cricket',
    'willow',
    'fox cricket',
    'sky cricket',
    'star sports',
    'sony sports',
    'tnt',
    'espn+',
    'fancode',
    'ipl',
    'icc',
  ];

  static bool matchesCricketChannel(IptvChannelEntry ch) {
    final combined = '${ch.name} ${ch.group}'.toLowerCase();
    for (final token in cricketTokens) {
      if (combined.contains(token)) return true;
    }
    return false;
  }

  static bool matchesSportsChannel(IptvChannelEntry ch) {
    final cls = computeSportsClassification(ch.name, ch.group);
    return cls.sportsTags.contains('SPORTS') || matchesCricketChannel(ch);
  }

  static List<IptvChannelEntry> filterSportsChannels(
    List<IptvChannelEntry> input, {
    String region = 'All Regions',
    String sport = 'All Sports',
  }) {
    final regionCode = switch (region) {
      'All Regions' || 'All Countries' => '',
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
      final isCricket = matchesCricketChannel(ch);
      if (!cls.sportsTags.contains('SPORTS') && !isCricket) return false;
      if (regionCode.isNotEmpty && cls.regionTag != regionCode) return false;
      if (leagueToken.isNotEmpty) {
        if (leagueToken == 'CRICKET') {
          return isCricket || cls.sportsTags.contains('CRICKET');
        }
        if (!cls.sportsTags.contains(leagueToken)) {
          return false;
        }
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

class _FloxIptvScreenState extends State<FloxIptvScreen>
    with RouteAware, WidgetsBindingObserver {
  static const Color _bgDark = Color(0xFF070B12);
  static const Color _paneDark = Color(0xFF0C121E);
  static const Color _accentCyan = Color(0xFF00E5FF);
  static const Color _accentPink = Color(0xFFFF4D8D);
  static const String _previewOwnerId = 'flox_iptv_live_preview';
  static const String _prefLastChannelIdKey = 'flox_iptv_last_channel_id';

  final FloxPlayerService _player = FloxPlayerService.instance;
  final FloxIptvDatabase _db = FloxIptvDatabase.instance;
  ModalRoute<void>? _subscribedRoute;

  late int _activeTab; // 0 = Live TV, 1 = Sports Hub
  int _drawerStep = 0; // 0 = Closed, 1 = Groups Drawer, 2 = Main App Rail

  // Filter state
  String _selectedProvider = 'All';
  String _selectedCountry = 'All Countries';
  String _selectedGroup = 'All';
  bool _favoritesOnly = false;
  bool _sportsOnly = false;
  String _sportsLeague = 'All Sports';
  String _searchQuery = '';
  DateTime? _lastFullscreenReturnedAt;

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
  bool _isFullscreenPushed = false;
  bool _previewClosing = false;
  bool _previewMuted = false;
  bool _isExiting = false;
  bool _appInBackground = false;
  bool _initialFocusRequested = false;
  Set<String> _suppressedLogoUrls = const {};

  final ScrollController _channelScroll = ScrollController();
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _menuButtonFocus = FocusNode(debugLabel: 'flox_live_menu_btn');
  final FocusNode _searchFocusNode = FocusNode(debugLabel: 'flox_live_search');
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
  final FocusNode _syncFocusNode = FocusNode(debugLabel: 'flox_live_sync');
  final FocusNode _multiviewFocusNode =
      FocusNode(debugLabel: 'flox_live_multiview');
  final FocusNode _sportsChipFocus =
      FocusNode(debugLabel: 'flox_live_sports_chip');
  final FocusNode _previewMuteFocus =
      FocusNode(debugLabel: 'flox_preview_mute');
  final FocusNode _previewCcFocus = FocusNode(debugLabel: 'flox_preview_cc');
  final FocusNode _previewFavFocus = FocusNode(debugLabel: 'flox_preview_fav');
  final FocusNode _previewFullscreenFocus =
      FocusNode(debugLabel: 'flox_preview_fullscreen');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _activeTab = widget.initialTabIndex == 1 ? 1 : 0;
    if (_activeTab == 1) {
      _sportsOnly = true;
    }
    _channelScroll.addListener(_onChannelListScroll);
    _db.revision.addListener(_onDbUpdated);
    _db.isSyncing.addListener(_onSyncStateChanged);
    FloxExtendedSettingsStore.revision.addListener(_onSettingsChanged);
    _bootstrapData();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null && route != _subscribedRoute) {
      if (_subscribedRoute != null) {
        floxRouteObserver.unsubscribe(this);
      }
      _subscribedRoute = route;
      floxRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didPushNext() {
    if (!_isFullscreenPushed) {
      unawaited(_stopAndBlankPlayback());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final bg = state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden;
    if (bg != _appInBackground && mounted) {
      setState(() => _appInBackground = bg);
    } else {
      _appInBackground = bg;
    }
  }

  Future<void> _stopAndBlankPlayback() async {
    _player.cancelPendingOpens();
    if (mounted) {
      setState(() {
        _previewClosing = true;
        _previewChannel = null;
        _isFullscreenPushed = false;
      });
    } else {
      _previewClosing = true;
      _previewChannel = null;
      _isFullscreenPushed = false;
    }
    await _player.safeStopAndRelease();
    if (mounted) {
      setState(() => _previewClosing = false);
    } else {
      _previewClosing = false;
    }
  }

  Future<void> _handleBackExit() async {
    if (_isExiting) return;
    if (_lastFullscreenReturnedAt != null &&
        DateTime.now().difference(_lastFullscreenReturnedAt!) <
            const Duration(milliseconds: 450)) {
      return;
    }
    _isExiting = true;
    unawaited(FloxPlayerService.recordExitBreadcrumb('iptv_back'));
    _lastFullscreenReturnedAt = DateTime.now();
    await _stopAndBlankPlayback();
    unawaited(FloxPlayerService.recordExitBreadcrumb('iptv_back_done'));
    if (!mounted) return;
    if (widget.onBackToChannels != null) {
      widget.onBackToChannels!();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_subscribedRoute != null) {
      floxRouteObserver.unsubscribe(this);
      _subscribedRoute = null;
    }
    _channelScroll.dispose();
    _searchCtrl.dispose();
    _menuButtonFocus.dispose();
    _searchFocusNode.dispose();
    _firstChannelFocus.dispose();
    _firstGroupDrawerFocus.dispose();
    _drawerModeLiveFocus.dispose();
    _drawerModeMoviesFocus.dispose();
    _drawerModeSeriesFocus.dispose();
    _firstAppRailFocus.dispose();
    _syncFocusNode.dispose();
    _multiviewFocusNode.dispose();
    _sportsChipFocus.dispose();
    _previewMuteFocus.dispose();
    _previewCcFocus.dispose();
    _previewFavFocus.dispose();
    _previewFullscreenFocus.dispose();
    _db.revision.removeListener(_onDbUpdated);
    _db.isSyncing.removeListener(_onSyncStateChanged);
    FloxExtendedSettingsStore.revision.removeListener(_onSettingsChanged);
    _player.cancelPendingOpens();
    _previewClosing = true;
    _previewChannel = null;
    if (_player.isSessionActive) {
      unawaited(_player.safeStopAndRelease());
    }
    super.dispose();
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
    final isCricketQuery = _sportsOnly && _sportsLeague == 'Cricket';
    final effectiveRegion =
        _selectedCountry == 'All Countries' ? 'All Regions' : _selectedCountry;
    final results = await Future.wait([
      _db.queryLiveGroups(providerName: _selectedProvider),
      _db.getFavoriteIds('live'),
      _db.queryLiveChannels(
        group: _selectedGroup,
        providerName: _selectedProvider,
        country: _selectedCountry,
        favoritesOnly: _favoritesOnly,
        sportsOnly: _sportsOnly,
        sportsRegion: effectiveRegion,
        sportsLeague: isCricketQuery ? 'All Sports' : _sportsLeague,
        search: _searchQuery,
        limit: isCricketQuery ? 500 : 120,
        offset: 0,
      ),
      _db.queryLiveProviders(),
    ]);
    if (!mounted) return;
    final grp = results[0] as List<FloxGroupCount>;
    final favs = results[1] as Set<String>;
    final page = results[2] as ({List<IptvChannelEntry> channels, int total});
    final provs = results[3] as List<({String providerName, int count})>;
    final filteredChannels = isCricketQuery
        ? page.channels
            .where((ch) => FloxIptvSportsFilter.matchesCricketChannel(ch))
            .toList()
        : page.channels;
    final filteredTotal = isCricketQuery ? filteredChannels.length : page.total;

    setState(() {
      _providers = provs;
      if (_selectedProvider != 'All' &&
          !provs.any((p) => p.providerName == _selectedProvider)) {
        _selectedProvider = 'All';
      }
      _groups = grp;
      _favoriteIds = favs;
      _channels = filteredChannels;
      _totalChannels = filteredTotal;
      _suppressedLogoUrls = _IptvChannelLogoHelper.computeSuppressedLogoUrls(_channels);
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
    if (!_initialFocusRequested && _channels.isNotEmpty && _drawerStep == 0) {
      _initialFocusRequested = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _drawerStep == 0 &&
            _firstChannelFocus.context != null &&
            _firstChannelFocus.canRequestFocus) {
          _firstChannelFocus.requestFocus();
        }
      });
    }
  }

  Future<void> _loadMoreChannels() async {
    if (_loadingMore || _channels.length >= _totalChannels) return;
    setState(() => _loadingMore = true);
    final isCricketQuery = _sportsOnly && _sportsLeague == 'Cricket';
    final effectiveRegion =
        _selectedCountry == 'All Countries' ? 'All Regions' : _selectedCountry;
    final page = await _db.queryLiveChannels(
      group: _selectedGroup,
      providerName: _selectedProvider,
      country: _selectedCountry,
      favoritesOnly: _favoritesOnly,
      sportsOnly: _sportsOnly,
      sportsRegion: effectiveRegion,
      sportsLeague: isCricketQuery ? 'All Sports' : _sportsLeague,
      search: _searchQuery,
      limit: isCricketQuery ? 500 : 120,
      offset: _channels.length,
    );
    if (!mounted) return;
    final nextChannels = isCricketQuery
        ? page.channels
            .where((ch) => FloxIptvSportsFilter.matchesCricketChannel(ch))
            .toList()
        : page.channels;
    setState(() {
      _channels = [..._channels, ...nextChannels];
      _totalChannels = isCricketQuery ? _channels.length : page.total;
      _suppressedLogoUrls = _IptvChannelLogoHelper.computeSuppressedLogoUrls(_channels);
      _loadingMore = false;
    });
  }

  Future<void> _playChannelInPreview(IptvChannelEntry ch) async {
    unawaited(FloxPlayerService.recordExitBreadcrumb('iptv_channel_switch'));
    setState(() {
      _previewClosing = true;
      _previewChannel = ch;
      _focusedChannel = ch;
    });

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
    await _player.safeStopAndRelease();
    if (!mounted || _isExiting) return;
    setState(() => _previewClosing = false);
    await _player.openStream(
      rawUrl: ch.streamUrl,
      ownerId: _previewOwnerId,
      channelId: ch.id,
      isLive: true,
      headers: headers,
      customHeader: ch.customHeader,
      autoPlay: true,
      initialVolume: _previewMuted ? 0.0 : 1.0,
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
    if (_isExiting) return;
    unawaited(FloxPlayerService.recordExitBreadcrumb('iptv_fullscreen_push'));
    setState(() => _previewClosing = true);
    await _player.safeStopAndRelease();
    if (!mounted) return;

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
          promoteActivePreview: false,
          onChannelIndexChanged: (nextIdx) {
            if (nextIdx >= 0 && nextIdx < _channels.length && mounted) {
              final switched = _channels[nextIdx];
              setState(() {
                _previewChannel = switched;
                _focusedChannel = switched;
              });
            }
          },
        ),
      ),
    );
    _lastFullscreenReturnedAt = DateTime.now();
    await _stopAndBlankPlayback();
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }

  Future<void> _openMultiview() async {
    if (_isExiting) return;
    final initialCh =
        _previewChannel ?? _focusedChannel ?? _channels.firstOrNull;
    setState(() => _previewClosing = true);
    await _player.safeStopAndRelease();
    if (!mounted) return;

    _isFullscreenPushed = true;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxMultiviewScreen(
          initialPrimary: initialCh,
          availableChannels: _channels,
          sourceLabel: 'OmiaTV LIVE',
        ),
      ),
    );
    _isFullscreenPushed = false;
    _lastFullscreenReturnedAt = DateTime.now();
    await _stopAndBlankPlayback();
    if (mounted &&
        _multiviewFocusNode.context != null &&
        _multiviewFocusNode.canRequestFocus) {
      _multiviewFocusNode.requestFocus();
    }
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

  Future<void> _toggleChannelFavorite(IptvChannelEntry ch) async {
    await _db.toggleFavorite(
      itemId: ch.id,
      kind: 'live',
      name: ch.name,
      groupName: ch.group,
      logo: ch.backdropUrl,
    );
    await _reloadGroupsAndChannels(resetScroll: false);
  }

  bool _focusNodeSafe(FocusNode node) {
    if (mounted && node.context != null && node.canRequestFocus) {
      node.requestFocus();
      return true;
    }
    return false;
  }

  void _deferFocus(FocusNode node) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusNodeSafe(node);
    });
  }

  void _stepDrawerOut() {
    setState(() {
      _drawerStep = (_drawerStep + 1).clamp(0, 2);
    });
    if (_drawerStep == 1) {
      _deferFocus(_firstGroupDrawerFocus);
    } else if (_drawerStep == 2) {
      _deferFocus(_firstAppRailFocus);
    }
  }

  void _stepDrawerIn() {
    if (_drawerStep <= 0) return;
    setState(() {
      _drawerStep = (_drawerStep - 1).clamp(0, 2);
    });
    if (_drawerStep == 1) {
      _deferFocus(_firstGroupDrawerFocus);
    } else if (_drawerStep == 0) {
      _deferFocus(_firstChannelFocus);
    }
  }

  void _closeDrawerToChannels() {
    if (_drawerStep == 0) return;
    setState(() => _drawerStep = 0);
    _deferFocus(_firstChannelFocus);
  }

  void _openVodScreen(String kind) {
    setState(() => _drawerStep = 0);
    Navigator.of(context)
        .push(
          MaterialPageRoute(builder: (_) => FloxVodScreen(initialKind: kind)),
        )
        .then((_) => _deferFocus(_firstChannelFocus));
  }

  String get _activeCategoryHeading {
    if (_favoritesOnly) return 'Favorites';
    if (_sportsOnly) {
      final parts = ['Sports'];
      if (_selectedCountry != 'All Countries') parts.add(_selectedCountry);
      if (_sportsLeague != 'All Sports') parts.add(_sportsLeague);
      return parts.join(' • ');
    }
    final grp = _selectedGroup == 'All' ? 'All channels' : _selectedGroup;
    if (_selectedCountry != 'All Countries') {
      return '$grp • $_selectedCountry';
    }
    return grp;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          unawaited(_stopAndBlankPlayback());
          return;
        }
        if (_drawerStep > 0) {
          _closeDrawerToChannels();
          return;
        }
        unawaited(_handleBackExit());
      },
      child: Scaffold(
      backgroundColor: _bgDark,
      body: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (_drawerStep > 0) {
              _closeDrawerToChannels();
            } else {
              unawaited(_handleBackExit());
            }
          },
          const SingleActivator(LogicalKeyboardKey.goBack): () {
            if (_drawerStep > 0) {
              _closeDrawerToChannels();
            } else {
              unawaited(_handleBackExit());
            }
          },
        },
        child: SafeArea(
          child: Stack(
            children: [
              // Main Live TV Canvas (excluded from focus traversal while drawer is open)
              ExcludeFocus(
                excluding: _drawerStep > 0,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildTopBarAndSportsFilters(),
                    Expanded(
                      child: _buildTwoFrameLiveLayout(),
                    ),
                  ],
                ),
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

  Future<void> _openCountryPicker() async {
    const countries = <String>[
      'All Countries',
      'US',
      'UK',
      'India',
      'CA',
      'AU',
      'Global',
    ];
    final options = [
      for (final c in countries)
        FloxTvOption<String>(
          value: c,
          label: c,
          subtitle: c == 'All Countries'
              ? 'Show channels from every country/region'
              : 'Filter Live TV channels to $c',
        ),
    ];
    final chosen = await showFloxTvPickerModal<String>(
      context: context,
      title: 'Select Country / Region',
      currentValue: _selectedCountry,
      options: options,
    );
    if (chosen != null && chosen != _selectedCountry && mounted) {
      setState(() => _selectedCountry = chosen);
      await _reloadGroupsAndChannels(resetScroll: true);
    }
  }

  Future<void> _openGroupPicker() async {
    final options = <FloxTvOption<String>>[
      FloxTvOption<String>(
        value: 'All',
        label: 'All Categories / Groups',
        subtitle: 'Show all live channels in the selected provider & country',
      ),
      for (final g in _groups)
        FloxTvOption<String>(
          value: g.name,
          label: '${g.name} (${g.count})',
          subtitle: 'Filter Live TV to ${g.name}',
        ),
    ];
    final chosen = await showFloxTvPickerModal<String>(
      context: context,
      title: 'Select Category / Group',
      currentValue: _selectedGroup,
      options: options,
    );
    if (chosen != null && mounted) {
      setState(() {
        _favoritesOnly = false;
        _sportsOnly = false;
        _selectedGroup = chosen;
      });
      await _reloadGroupsAndChannels(resetScroll: true);
    }
  }

  Widget _buildTopBarAndSportsFilters() {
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
        ? 'Provider: All ($allProviderTotal)'
        : '$_selectedProvider ($activeProviderCount)';
    final groupPillLabel = _selectedGroup == 'All'
        ? 'Category: All'
        : _selectedGroup;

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
          // Header strip: Brand + Active Category Count + FloxSearchBar + Sync + Clock
          Row(
            children: [
              // Clear outer FloxHomeScreen Menu pill when embedded; show Menu only in standalone mode
              if (widget.onBackToChannels != null)
                const SizedBox(width: 124)
              else ...[
                _LiveChipPill(
                  focusNode: _menuButtonFocus,
                  icon: Icons.menu,
                  label: 'Menu',
                  selected: _drawerStep > 0,
                  onPressed: _stepDrawerOut,
                ),
                const SizedBox(width: 10),
              ],
              Text(
                'OmiaTV LIVE',
                style: TextStyle(
                  color: _accentCyan,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.4,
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
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              FloxSearchBar(
                width: 220,
                height: 36,
                controller: _searchCtrl,
                focusNode: _searchFocusNode,
                hintText: 'Filter live channels...',
                accentColor: _accentCyan,
                onChanged: (v) {
                  _searchQuery = v.trim();
                  unawaited(_reloadGroupsAndChannels(resetScroll: true));
                },
                onSubmitted: (v) {
                  _searchQuery = v.trim();
                  unawaited(_reloadGroupsAndChannels(resetScroll: true));
                },
                onClear: () {
                  _searchQuery = '';
                  unawaited(_reloadGroupsAndChannels(resetScroll: true));
                },
              ),
              const SizedBox(width: 8),
              _LiveChipPill(
                focusNode: _multiviewFocusNode,
                icon: Icons.view_column_rounded,
                label: 'Multiview',
                selected: false,
                accentColor: _accentCyan,
                onPressed: _openMultiview,
              ),
              const SizedBox(width: 8),
              ValueListenableBuilder<bool>(
                valueListenable: _db.isSyncing,
                builder: (context, syncing, _) => _LiveChipPill(
                  focusNode: _syncFocusNode,
                  icon: syncing ? Icons.sync : Icons.refresh,
                  label: syncing ? 'Syncing...' : 'Sync',
                  selected: syncing,
                  onPressed: syncing
                      ? () => _db.cancelActiveSync()
                      : () => _db.syncActivePlaylistToSqlite(force: true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Live Filter Bar: Provider, Country, Category/Group, All, Favorites, Sports
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _LiveChipPill(
                  icon: Icons.dns_outlined,
                  label: providerPillLabel,
                  selected: _selectedProvider != 'All',
                  onPressed: _openProviderPicker,
                ),
                const SizedBox(width: 8),
                _LiveChipPill(
                  icon: Icons.public,
                  label: _selectedCountry == 'All Countries'
                      ? 'Country: All'
                      : 'Country: $_selectedCountry',
                  selected: _selectedCountry != 'All Countries',
                  onPressed: _openCountryPicker,
                ),
                const SizedBox(width: 8),
                _LiveChipPill(
                  icon: Icons.category_outlined,
                  label: groupPillLabel,
                  selected: !_favoritesOnly &&
                      !_sportsOnly &&
                      _selectedGroup != 'All',
                  onPressed: _openGroupPicker,
                ),
                const SizedBox(width: 8),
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
                      _favoritesOnly = !_favoritesOnly;
                      if (_favoritesOnly) {
                        _sportsOnly = false;
                        _selectedGroup = 'Favorites';
                      } else {
                        _selectedGroup = 'All';
                      }
                    });
                    unawaited(_reloadGroupsAndChannels(resetScroll: true));
                  },
                ),
                const SizedBox(width: 8),
                _LiveChipPill(
                  focusNode: _sportsChipFocus,
                  icon: Icons.sports_football,
                  label: 'Sports',
                  selected: _sportsOnly,
                  accentColor: _accentPink,
                  onPressed: () {
                    setState(() {
                      _sportsOnly = !_sportsOnly;
                      if (_sportsOnly) {
                        _favoritesOnly = false;
                        _selectedGroup = 'Sports';
                      } else {
                        _selectedGroup = 'All';
                      }
                    });
                    unawaited(_reloadGroupsAndChannels(resetScroll: true));
                  },
                ),
              ],
            ),
          ),

          // Multi-level Cascading Sports Filter (`Region` -> `Sport/League`)
          if (_sportsOnly) ...[
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final reg in FloxIptvSportsFilter.regionOptions) ...[
                    Builder(
                      builder: (_) {
                        final isAllChip = reg == 'All Regions';
                        final mappedCountry = isAllChip ? 'All Countries' : reg;
                        return _LiveChipPill(
                          label: isAllChip ? 'All' : reg,
                          compact: true,
                          selected: _selectedCountry == mappedCountry,
                          onPressed: () {
                            setState(() => _selectedCountry = mappedCountry);
                            unawaited(_reloadGroupsAndChannels(resetScroll: true));
                          },
                        );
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

  /// Live-Only 2-Frame Layout:
  /// Left Frame (42%): Full-height Live Channel List
  /// Right Frame (58%): Full-height Live Stream Preview / Player
  Widget _buildTwoFrameLiveLayout() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 42,
          child: _buildChannelListPane(),
        ),
        Container(width: 1, color: Colors.white.withValues(alpha: 0.08)),
        Expanded(
          flex: 58,
          child: _buildPreviewPane(),
        ),
      ],
    );
  }

  Widget _buildNonBlockingSyncBanner(IptvIngestionProgress progress, bool dbSyncing) {
    final active = progress.isUpdating || dbSyncing;
    if (!active) return const SizedBox.shrink();
    final stage = progress.phaseLabel.isNotEmpty && progress.phaseLabel != 'Idle'
        ? progress.phaseLabel
        : (_db.syncStatus.value.isNotEmpty ? _db.syncStatus.value : 'Syncing...');
    final meta = progress.etaLabel.isNotEmpty ? ' • ${progress.etaLabel}' : '';
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 8, 10, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: _paneDark,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _accentCyan.withValues(alpha: 0.35)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: _accentCyan,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$stage$meta',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _LiveChipPill(
                icon: Icons.stop_rounded,
                label: 'Stop update',
                compact: true,
                accentColor: _accentPink,
                selected: true,
                onPressed: () {
                  FloxIptvIngestionStore.requestStopUpdate();
                },
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              minHeight: 3,
              value: progress.fraction,
              color: _accentCyan,
              backgroundColor: Colors.white12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChannelListPane() {
    return ValueListenableBuilder<bool>(
      valueListenable: _db.isSyncing,
      builder: (context, syncing, _) {
        return ValueListenableBuilder<IptvIngestionProgress>(
          valueListenable: FloxIptvIngestionStore.progressNotifier,
          builder: (context, progress, _) {
            final banner = _buildNonBlockingSyncBanner(progress, syncing);

            if (_loadingChannels && _channels.isEmpty) {
              return Column(
                children: [
                  banner,
                  const Expanded(
                    child: Center(
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: _accentCyan,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }

            if (_channels.isEmpty) {
              final totalLoadedChannels =
                  _providers.fold<int>(0, (sum, p) => sum + p.count);
              return Column(
                children: [
                  banner,
                  Expanded(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.live_tv_outlined,
                                size: 46, color: Colors.white24),
                            const SizedBox(height: 12),
                            Text(
                              syncing
                                  ? 'Indexing playlist in background...'
                                  : 'No channels found in $_activeCategoryHeading',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (!syncing) ...[
                              const SizedBox(height: 12),
                              if (totalLoadedChannels > 0)
                                _LiveChipPill(
                                  icon: Icons.filter_alt_off_rounded,
                                  label: 'Clear Filters',
                                  selected: true,
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() {
                                      _selectedProvider = 'All';
                                      _selectedCountry = 'All Countries';
                                      _selectedGroup = 'All';
                                      _favoritesOnly = false;
                                      _sportsOnly = false;
                                      _sportsLeague = 'All Sports';
                                      _searchQuery = '';
                                    });
                                    unawaited(
                                      _reloadGroupsAndChannels(
                                        resetScroll: true,
                                      ),
                                    );
                                  },
                                )
                              else
                                _LiveChipPill(
                                  icon: Icons.refresh,
                                  label: 'Sync IPTV Playlist',
                                  selected: true,
                                  onPressed: () =>
                                      _db.syncActivePlaylistToSqlite(
                                    force: true,
                                  ),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }

            return Column(
              children: [
                banner,
                Expanded(
                  child: ListView.separated(
                    controller: _channelScroll,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
            final resolvedLogo =
                _IptvChannelLogoHelper.resolveLogoUrl(ch, _suppressedLogoUrls);
            return _LiveChannelRow(
              key: ValueKey('ch_row_${ch.id}'),
              channel: ch,
              resolvedLogoUrl: resolvedLogo,
              focusNode: idx == 0 ? _firstChannelFocus : null,
              isPreviewing: _previewChannel != null &&
                  (_previewChannel!.id == ch.id ||
                      (_previewChannel!.streamUrl.isNotEmpty &&
                          _previewChannel!.streamUrl == ch.streamUrl)),
              isFavorite: _favoriteIds.contains(ch.id),
              onLeftArrow: _stepDrawerOut,
              onFocusGained: () {
                if (_focusedChannel?.id != ch.id) {
                  setState(() => _focusedChannel = ch);
                }
              },
              onToggleFavorite: () => _toggleChannelFavorite(ch),
              onPlayArrowTap: () => _playChannelInPreview(ch),
              onFullscreenTap: () => _expandToFullscreen(ch),
              onRightArrowToPreview: () => _focusNodeSafe(_previewMuteFocus),
              onActivate: () => _onChannelActivated(ch),
                    onLongPress: () => _showChannelContextMenu(ch),
                  );
                },
              ),
            ),
          ],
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
                        final isPreviewActive = !_isExiting &&
                            !_previewClosing &&
                            !_appInBackground &&
                            _previewChannel != null &&
                            ownerId == _previewOwnerId &&
                            activeUrl.trim().isNotEmpty;
                        if (!isPreviewActive) {
                          return const ColoredBox(color: Colors.black);
                        }
                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            _player.buildVideoSurface(
                              aspectMode: FloxVideoAspectMode.fit,
                              surfaceKey: ValueKey(
                                'iptv_preview_${_player.currentGeneration}_${_previewChannel!.id}_${_previewChannel!.streamUrl}',
                              ),
                            ),
                            ListenableBuilder(
                              listenable: Listenable.merge([
                                _player.firstFrameRendered,
                                _player.errorMessage,
                              ]),
                              builder: (context, _) {
                                final ready =
                                    _player.firstFrameRendered.value &&
                                        _player.errorMessage.value == null;
                                if (ready) return const SizedBox.shrink();
                                return const ColoredBox(color: Colors.black);
                              },
                            ),
                          ],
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

              // Live Subtitle Cues Overlay in Preview Pane
              if (_previewChannel != null)
                ValueListenableBuilder<List<String>>(
                  valueListenable: _player.activeCues,
                  builder: (context, lines, _) {
                    if (lines.isEmpty) return const SizedBox.shrink();
                    return Positioned(
                      left: 16,
                      right: 16,
                      bottom: 14,
                      child: IgnorePointer(
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              lines.join('\n'),
                              textAlign: TextAlign.center,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),

              // Top overlay bar: Channel name/provider (left), Live Clock (center), Actions (right)
              if (_previewChannel != null)
                Positioned(
                  top: 10,
                  left: 12,
                  right: 12,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: _FloxMarqueeText(
                              text: _previewChannel!.sourceName.trim().isNotEmpty
                                  ? '${_previewChannel!.number}  ${_previewChannel!.name}  •  ${_previewChannel!.sourceName}'
                                  : '${_previewChannel!.number}  ${_previewChannel!.name}',
                              active: true,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      IgnorePointer(
                        child: LiveClockWidget(
                          compact: true,
                          backgroundColor: Colors.black.withValues(alpha: 0.48),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: _RowActionIconButton(
                              focusNode: _previewMuteFocus,
                              icon: _previewMuted
                                  ? Icons.volume_off_rounded
                                  : Icons.volume_up_rounded,
                              iconColor:
                                  _previewMuted ? _accentPink : Colors.white,
                              active: !_previewMuted,
                              accentColor: _accentCyan,
                              size: 32,
                              tooltip: _previewMuted
                                  ? 'Unmute preview audio'
                                  : 'Mute preview audio',
                              onKeyEvent: (_, event) {
                                if (event is! KeyDownEvent) {
                                  return KeyEventResult.ignored;
                                }
                                if (event.logicalKey ==
                                    LogicalKeyboardKey.arrowLeft) {
                                  _focusNodeSafe(_firstChannelFocus);
                                  return KeyEventResult.handled;
                                }
                                if (event.logicalKey ==
                                    LogicalKeyboardKey.arrowRight) {
                                  _focusNodeSafe(_previewCcFocus);
                                  return KeyEventResult.handled;
                                }
                                if (event.logicalKey ==
                                    LogicalKeyboardKey.arrowUp) {
                                  if (!_focusNodeSafe(_searchFocusNode)) {
                                    _focusNodeSafe(_sportsChipFocus);
                                  }
                                  return KeyEventResult.handled;
                                }
                                if (event.logicalKey ==
                                    LogicalKeyboardKey.arrowDown) {
                                  _focusNodeSafe(_firstChannelFocus);
                                  return KeyEventResult.handled;
                                }
                                return KeyEventResult.ignored;
                              },
                              onTap: () {
                                final nextMuted = !_previewMuted;
                                setState(() => _previewMuted = nextMuted);
                                unawaited(
                                  _player.setVolume(nextMuted ? 0.0 : 1.0),
                                );
                              },
                            ),
                          ),
                          ValueListenableBuilder<List<FloxSubtitleTrack>>(
                            valueListenable: _player.subtitleTracks,
                            builder: (context, tracks, _) {
                              final hasTracks = tracks.isNotEmpty;
                              final active =
                                  hasTracks && tracks.any((t) => t.selected);
                              return Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: _RowActionIconButton(
                                  focusNode: _previewCcFocus,
                                  icon: active
                                      ? Icons.closed_caption_rounded
                                      : Icons.closed_caption_off_rounded,
                                  iconColor: !hasTracks
                                      ? Colors.white54
                                      : active
                                          ? _accentCyan
                                          : Colors.white,
                                  active: active,
                                  accentColor: _accentCyan,
                                  size: 32,
                                  tooltip: !hasTracks
                                      ? 'Subtitles unavailable'
                                      : active
                                          ? 'Subtitles On (tap to turn off)'
                                          : 'Subtitles Off (tap to enable)',
                                  onKeyEvent: (_, event) {
                                    if (event is! KeyDownEvent) {
                                      return KeyEventResult.ignored;
                                    }
                                    if (event.logicalKey ==
                                        LogicalKeyboardKey.arrowLeft) {
                                      _focusNodeSafe(_previewMuteFocus);
                                      return KeyEventResult.handled;
                                    }
                                    if (event.logicalKey ==
                                        LogicalKeyboardKey.arrowRight) {
                                      _focusNodeSafe(_previewFavFocus);
                                      return KeyEventResult.handled;
                                    }
                                    if (event.logicalKey ==
                                        LogicalKeyboardKey.arrowUp) {
                                      if (!_focusNodeSafe(_searchFocusNode)) {
                                        _focusNodeSafe(_sportsChipFocus);
                                      }
                                      return KeyEventResult.handled;
                                    }
                                    if (event.logicalKey ==
                                        LogicalKeyboardKey.arrowDown) {
                                      _focusNodeSafe(_firstChannelFocus);
                                      return KeyEventResult.handled;
                                    }
                                    return KeyEventResult.ignored;
                                  },
                                  onTap: () {
                                    if (!hasTracks) {
                                      if (mounted) {
                                        ScaffoldMessenger.of(context)
                                          ..hideCurrentSnackBar()
                                          ..showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                  'No subtitle tracks available'),
                                              duration: Duration(seconds: 2),
                                            ),
                                          );
                                      }
                                      return;
                                    }
                                    _player.toggleEmbeddedSubtitles();
                                  },
                                ),
                              );
                            },
                          ),
                          _RowActionIconButton(
                            focusNode: _previewFavFocus,
                            icon: _favoriteIds.contains(_previewChannel!.id)
                                ? Icons.star_rounded
                                : Icons.star_outline_rounded,
                            iconColor: _favoriteIds.contains(_previewChannel!.id)
                                ? _accentPink
                                : Colors.white,
                            active: _favoriteIds.contains(_previewChannel!.id),
                            accentColor: _accentPink,
                            size: 32,
                            tooltip: 'Toggle Favorite',
                            onKeyEvent: (_, event) {
                              if (event is! KeyDownEvent) {
                                return KeyEventResult.ignored;
                              }
                              if (event.logicalKey ==
                                  LogicalKeyboardKey.arrowLeft) {
                                _focusNodeSafe(_previewCcFocus);
                                return KeyEventResult.handled;
                              }
                              if (event.logicalKey ==
                                  LogicalKeyboardKey.arrowRight) {
                                _focusNodeSafe(_previewFullscreenFocus);
                                return KeyEventResult.handled;
                              }
                              if (event.logicalKey ==
                                  LogicalKeyboardKey.arrowUp) {
                                if (!_focusNodeSafe(_searchFocusNode)) {
                                  _focusNodeSafe(_sportsChipFocus);
                                }
                                return KeyEventResult.handled;
                              }
                              if (event.logicalKey ==
                                  LogicalKeyboardKey.arrowDown) {
                                _focusNodeSafe(_firstChannelFocus);
                                return KeyEventResult.handled;
                              }
                              return KeyEventResult.ignored;
                            },
                            onTap: () =>
                                _toggleChannelFavorite(_previewChannel!),
                          ),
                          const SizedBox(width: 6),
                          _RowActionIconButton(
                            focusNode: _previewFullscreenFocus,
                            icon: Icons.fullscreen_rounded,
                            iconColor: Colors.white,
                            active: false,
                            accentColor: _accentCyan,
                            size: 32,
                            tooltip: 'Fullscreen',
                            onKeyEvent: (_, event) {
                              if (event is! KeyDownEvent) {
                                return KeyEventResult.ignored;
                              }
                              if (event.logicalKey ==
                                  LogicalKeyboardKey.arrowLeft) {
                                _focusNodeSafe(_previewFavFocus);
                                return KeyEventResult.handled;
                              }
                              if (event.logicalKey ==
                                  LogicalKeyboardKey.arrowUp) {
                                if (!_focusNodeSafe(_syncFocusNode)) {
                                  _focusNodeSafe(_searchFocusNode);
                                }
                                return KeyEventResult.handled;
                              }
                              if (event.logicalKey ==
                                  LogicalKeyboardKey.arrowDown) {
                                _focusNodeSafe(_firstChannelFocus);
                                return KeyEventResult.handled;
                              }
                              return KeyEventResult.ignored;
                            },
                            onTap: () =>
                                _expandToFullscreen(_previewChannel!),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

              // Bottom-Left live resolution badge (nudged above subtitles when active)
              if (_previewChannel != null)
                ValueListenableBuilder<List<String>>(
                  valueListenable: _player.activeCues,
                  builder: (context, cues, _) => Positioned(
                    bottom: cues.isNotEmpty ? 54 : 10,
                    left: 10,
                  child: IgnorePointer(
                    child: ListenableBuilder(
                      listenable: Listenable.merge([
                        _player.videoSize,
                        _player.activeChannelId,
                        _player.isPlaying,
                      ]),
                      builder: (context, _) {
                        final isCurrent =
                            _player.activeChannelId.value == _previewChannel!.id;
                        final badge = _IptvChannelLogoHelper
                            .formatResolutionBadge(
                          _player.videoSize.value,
                          _previewChannel!.name,
                          hasDecodedDimensions: isCurrent,
                        );
                        if (badge.isEmpty) return const SizedBox.shrink();
                        return Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: _accentCyan.withValues(alpha: 0.55),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: _accentCyan,
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: _accentCyan.withValues(alpha: 0.7),
                                      blurRadius: 4,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                badge,
                                style: TextStyle(
                                  color: _accentCyan,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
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

  /// Step 1 Drawer: Groups / Categories Drawer (`FLOX` header, `Live TV | Movies | Series`
  /// pills, `All channels`, `Favourites`, pinned & provider groups).
  Widget _buildGroupsDrawer() {
    // Clear the floating Home pill button in FloxHomeScreen when Step 1 drawer is at left: 0.
    final topHeaderInset = widget.onBackToChannels != null ? 68.0 : 16.0;
    KeyEventResult handleModeTabKey(
      KeyEvent event, {
      VoidCallback? onLeft,
      VoidCallback? onRight,
    }) {
      if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
        return KeyEventResult.ignored;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowLeft && onLeft != null) {
        onLeft();
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowRight && onRight != null) {
        onRight();
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        _deferFocus(_firstGroupDrawerFocus);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        if (widget.onBackToChannels == null && _menuButtonFocus.canRequestFocus) {
          setState(() => _drawerStep = 0);
          _deferFocus(_menuButtonFocus);
        }
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    return FocusScope(
      autofocus: true,
      child: Container(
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
                    'OmiaTV',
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
                          onKeyEvent: (_, event) => handleModeTabKey(
                            event,
                            onLeft: _stepDrawerOut,
                            onRight: () => _deferFocus(_drawerModeMoviesFocus),
                          ),
                          onPressed: _closeDrawerToChannels,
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
                          onKeyEvent: (_, event) => handleModeTabKey(
                            event,
                            onLeft: () => _deferFocus(_drawerModeLiveFocus),
                            onRight: () => _deferFocus(_drawerModeSeriesFocus),
                          ),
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
                          onKeyEvent: (_, event) => handleModeTabKey(
                            event,
                            onLeft: () => _deferFocus(_drawerModeMoviesFocus),
                            onRight: _closeDrawerToChannels,
                          ),
                          onPressed: () => _openVodScreen('series'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            // Keep All channels & Favourites pinned above the scrollable group list
            // so _firstGroupDrawerFocus is never unmounted when scrolling groups.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _DrawerRowItem(
                    focusNode: _firstGroupDrawerFocus,
                    icon: Icons.live_tv,
                    label: 'All channels',
                    selected: !_favoritesOnly &&
                        !_sportsOnly &&
                        _selectedGroup == 'All',
                    onArrowUp: () => _deferFocus(_drawerModeLiveFocus),
                    onArrowLeft: _stepDrawerOut,
                    onArrowRight: _closeDrawerToChannels,
                    onTap: () {
                      setState(() {
                        _favoritesOnly = false;
                        _sportsOnly = false;
                        _selectedGroup = 'All';
                        _drawerStep = 0;
                      });
                      _deferFocus(_firstChannelFocus);
                      unawaited(_reloadGroupsAndChannels(resetScroll: true));
                    },
                  ),
                  _DrawerRowItem(
                    icon: Icons.star_outline,
                    label: 'Favourites',
                    countText: '${_favoriteIds.length}',
                    selected: _favoritesOnly,
                    onArrowLeft: _stepDrawerOut,
                    onArrowRight: _closeDrawerToChannels,
                    onTap: () {
                      setState(() {
                        _favoritesOnly = true;
                        _sportsOnly = false;
                        _drawerStep = 0;
                      });
                      _deferFocus(_firstChannelFocus);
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
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                itemCount: _groups.length,
                itemBuilder: (context, index) {
                  final g = _groups[index];
                  return _DrawerRowItem(
                    icon: g.isPinned ? Icons.push_pin : Icons.folder_outlined,
                    iconColor: g.isPinned ? _accentPink : null,
                    label: g.name,
                    countText: '${g.count}',
                    selected: !_favoritesOnly &&
                        !_sportsOnly &&
                        _selectedGroup == g.name,
                    onArrowLeft: _stepDrawerOut,
                    onArrowRight: _closeDrawerToChannels,
                    onTap: () {
                      setState(() {
                        _favoritesOnly = false;
                        _sportsOnly = false;
                        _selectedGroup = g.name;
                        _drawerStep = 0;
                      });
                      _deferFocus(_firstChannelFocus);
                      unawaited(_reloadGroupsAndChannels(resetScroll: true));
                    },
                    onLongPress: () => _db.togglePinnedGroup(g.name, 'live'),
                  );
                },
              ),
            ),
          ],
        ),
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
        'OmiaTV Playlist';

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
                'OmiaTV',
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
                      setState(() => _drawerStep = 0);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted && _searchFocusNode.canRequestFocus) {
                          _searchFocusNode.requestFocus();
                        }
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
                          content: Text('OmiaTV Multi-view keeps hardware decoding single-surface on Fire TV.'),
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
  final String resolvedLogoUrl;
  final FocusNode? focusNode;
  final bool isPreviewing;
  final bool isFavorite;
  final VoidCallback onLeftArrow;
  final VoidCallback onFocusGained;
  final VoidCallback onToggleFavorite;
  final VoidCallback onPlayArrowTap;
  final VoidCallback onFullscreenTap;
  final VoidCallback? onRightArrowToPreview;
  final VoidCallback onActivate;
  final VoidCallback onLongPress;

  const _LiveChannelRow({
    super.key,
    required this.channel,
    required this.resolvedLogoUrl,
    this.focusNode,
    required this.isPreviewing,
    required this.isFavorite,
    required this.onLeftArrow,
    required this.onFocusGained,
    required this.onToggleFavorite,
    required this.onPlayArrowTap,
    required this.onFullscreenTap,
    this.onRightArrowToPreview,
    required this.onActivate,
    required this.onLongPress,
  });

  @override
  State<_LiveChannelRow> createState() => _LiveChannelRowState();
}

class _LiveChannelRowState extends State<_LiveChannelRow> {
  bool _focused = false;
  FocusNode? _internalCardFocus;
  final FocusNode _favBtnFocus = FocusNode(debugLabel: 'ch_fav_btn');

  FocusNode get _effectiveCardFocus =>
      widget.focusNode ?? (_internalCardFocus ??= FocusNode());

  @override
  void dispose() {
    _internalCardFocus?.dispose();
    _favBtnFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ch = widget.channel;
    final logoUrl = widget.resolvedLogoUrl;
    final borderColor = _focused
        ? const Color(0xFFFF4D8D)
        : widget.isPreviewing
            ? const Color(0xFF00E5FF)
            : Colors.white.withValues(alpha: 0.08);

    return Row(
      children: [
        Expanded(
          child: FloxTvFocusable(
            focusNode: _effectiveCardFocus,
            onFocusChange: (f) {
              setState(() => _focused = f);
              if (f) widget.onFocusGained();
            },
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent) return KeyEventResult.ignored;
              if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                widget.onLeftArrow();
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                if (mounted &&
                    _favBtnFocus.context != null &&
                    _favBtnFocus.canRequestFocus) {
                  _favBtnFocus.requestFocus();
                  return KeyEventResult.handled;
                }
              }
              return KeyEventResult.ignored;
            },
            onTap: widget.onActivate,
            onLongPress: widget.onLongPress,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 110),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              decoration: BoxDecoration(
                color: _focused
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
                        width: 32,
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
                        width: 32,
                        height: 24,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.07),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: logoUrl.isNotEmpty
                              ? Image.network(
                                  logoUrl,
                                  key: ValueKey('${ch.id}|$logoUrl'),
                                  gaplessPlayback: false,
                                  cacheWidth: 72,
                                  cacheHeight: 54,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, __, ___) =>
                                      _ChannelInitialsBadge(name: ch.name),
                                )
                              : _ChannelInitialsBadge(name: ch.name),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _FloxMarqueeText(
                          text: ch.name,
                          active: _focused,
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
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      const SizedBox(width: 72),
                      Expanded(
                        child: Text(
                          ch.group.trim().isNotEmpty ? ch.group : 'Live TV',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: widget.isPreviewing
                                ? const Color(0xFF00E5FF).withValues(alpha: 0.85)
                                : Colors.white.withValues(alpha: 0.58),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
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
        FloxChannelActionRow(
          isFavorite: widget.isFavorite,
          isPlaying: widget.isPreviewing,
          favoriteFocusNode: _favBtnFocus,
          onToggleFavorite: widget.onToggleFavorite,
          onPlayTap: widget.onPlayArrowTap,
          onFullscreenTap: widget.onFullscreenTap,
          onArrowRightFromLast: widget.onRightArrowToPreview,
          onArrowLeftFromFirst: () {
            if (mounted &&
                _effectiveCardFocus.context != null &&
                _effectiveCardFocus.canRequestFocus) {
              _effectiveCardFocus.requestFocus();
            }
          },
        ),
      ],
    );
  }
}

class _RowActionIconButton extends StatefulWidget {
  final FocusNode? focusNode;
  final IconData icon;
  final Color iconColor;
  final bool active;
  final Color accentColor;
  final double? size;
  final String tooltip;
  final KeyEventResult Function(FocusNode, KeyEvent)? onKeyEvent;
  final VoidCallback onTap;

  const _RowActionIconButton({
    this.focusNode,
    required this.icon,
    required this.iconColor,
    required this.active,
    required this.accentColor,
    this.size,
    required this.tooltip,
    this.onKeyEvent,
    required this.onTap,
  });

  @override
  State<_RowActionIconButton> createState() => _RowActionIconButtonState();
}

class _RowActionIconButtonState extends State<_RowActionIconButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final w = widget.size ?? 34;
    final h = widget.size ?? 44;
    return Tooltip(
      message: widget.tooltip,
      child: FloxTvFocusable(
        focusNode: widget.focusNode,
        onKeyEvent: widget.onKeyEvent,
        onFocusChange: (f) => setState(() => _focused = f),
        onTap: widget.onTap,
        child: AnimatedScale(
          duration: const Duration(milliseconds: 100),
          scale: _focused ? 1.06 : 1.0,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            width: w,
            height: h,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _focused
                  ? const Color(0xFF1A2639)
                  : widget.active
                      ? widget.accentColor.withValues(alpha: 0.16)
                      : const Color(0xEB141923),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: _focused
                    ? widget.accentColor
                    : widget.active
                        ? widget.accentColor.withValues(alpha: 0.65)
                        : Colors.white24,
                width: _focused ? 2.2 : 1.3,
              ),
              boxShadow: _focused
                  ? [
                      BoxShadow(
                        color: widget.accentColor.withValues(alpha: 0.4),
                        blurRadius: 10,
                      ),
                    ]
                  : null,
            ),
            child: Icon(
              widget.icon,
              size: w <= 34 ? 19 : 21,
              color: _focused ? widget.accentColor : widget.iconColor,
            ),
          ),
        ),
      ),
    );
  }
}

class _ChannelInitialsBadge extends StatelessWidget {
  final String name;
  const _ChannelInitialsBadge({required this.name});

  @override
  Widget build(BuildContext context) {
    final initials = _IptvChannelLogoHelper.computeInitials(name);
    final bg = _IptvChannelLogoHelper.badgeColor(name);
    return Container(
      alignment: Alignment.center,
      color: bg,
      child: Text(
        initials,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

class _IptvChannelLogoHelper {
  static final RegExp _sports18TitleRx =
      RegExp(r'\bsports?\s*18\b', caseSensitive: false);
  static final RegExp _sports18UrlRx =
      RegExp(r'sports?[-_]?18', caseSensitive: false);
  static final RegExp _prefixRx = RegExp(
    r'^(?:HINDI|TAMIL|TELUGU|MALAYALAM|KANNADA|PUNJABI|BENGALI|MARATHI|GUJARATI|URDU|ENGLISH|IN|US|UK|CA|AU)\s*[-:|]\s*',
    caseSensitive: false,
  );
  static final RegExp _suffixRx = RegExp(
    r'\b(?:HD|FHD|UHD|SD|4K|HEVC|VIP|BACKUP)\b',
    caseSensitive: false,
  );
  static final RegExp _res4kRx =
      RegExp(r'\b(4k|uhd|2160p?)\b', caseSensitive: false);
  static final RegExp _res1080Rx =
      RegExp(r'\b(fhd|1080p?)\b', caseSensitive: false);
  static final RegExp _res720Rx =
      RegExp(r'\b(hd|720p?)\b', caseSensitive: false);
  static final RegExp _resSdRx =
      RegExp(r'\b(sd|480p?|576p?)\b', caseSensitive: false);

  static const List<Color> _palette = [
    Color(0xFF1B3B5A),
    Color(0xFF2B2E58),
    Color(0xFF1B4D4A),
    Color(0xFF4A2545),
    Color(0xFF243B55),
    Color(0xFF3B3054),
  ];

  static Set<String> computeSuppressedLogoUrls(List<IptvChannelEntry> channels) {
    final urlToNames = <String, Set<String>>{};
    for (final ch in channels) {
      final url = ch.backdropUrl.trim();
      if (url.isEmpty) continue;
      final cleanName = ch.name
          .replaceAll(_prefixRx, '')
          .replaceAll(_suffixRx, '')
          .trim()
          .toLowerCase();
      urlToNames.putIfAbsent(url, () => <String>{}).add(cleanName);
    }
    return {
      for (final entry in urlToNames.entries)
        if (entry.value.length >= 4) entry.key,
    };
  }

  static String resolveLogoUrl(
    IptvChannelEntry ch,
    Set<String> suppressedUrls,
  ) {
    final url = ch.backdropUrl.trim();
    if (url.isEmpty) return '';
    final isSports18Title = _sports18TitleRx.hasMatch(ch.name);
    if (_sports18UrlRx.hasMatch(url) && !isSports18Title) {
      return '';
    }
    if (suppressedUrls.contains(url) && !isSports18Title) {
      return '';
    }
    return url;
  }

  static String computeInitials(String name) {
    var cleaned = name.replaceAll(_prefixRx, '').replaceAll(_suffixRx, '').trim();
    if (cleaned.isEmpty) cleaned = name.trim();
    final parts = cleaned
        .split(RegExp(r'[\s\-_|:]+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'TV';
    if (parts.length == 1) {
      final word = parts.first.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
      if (word.isEmpty) return 'TV';
      return word.substring(0, word.length >= 2 ? 2 : 1).toUpperCase();
    }
    final first = parts[0].replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    final second = parts[1].replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    final c1 = first.isNotEmpty ? first[0] : '';
    final c2 = second.isNotEmpty ? second[0] : '';
    final combined = '$c1$c2'.toUpperCase();
    return combined.isNotEmpty ? combined : 'TV';
  }

  static Color badgeColor(String name) {
    final idx = name.hashCode.abs() % _palette.length;
    return _palette[idx];
  }

  static String formatResolutionBadge(
    Size sz,
    String channelName, {
    required bool hasDecodedDimensions,
  }) {
    if (hasDecodedDimensions && sz.width > 32 && sz.height > 32) {
      final w = sz.width.round();
      final h = sz.height.round();
      final tag = (h >= 2160 || w >= 3840)
          ? '4K'
          : (h >= 1440 || w >= 2560)
              ? '1440p'
              : (h >= 1080 || w >= 1920)
                  ? '1080p'
                  : (h >= 720 || w >= 1280)
                      ? '720p'
                      : (h >= 576)
                          ? '576p'
                          : (h >= 480)
                              ? '480p'
                              : 'SD';
      return '$tag • $w×$h';
    }
    if (_res4kRx.hasMatch(channelName)) return '4K';
    if (_res1080Rx.hasMatch(channelName)) return '1080p';
    if (_res720Rx.hasMatch(channelName)) return '720p';
    if (_resSdRx.hasMatch(channelName)) return 'SD';
    return '';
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

/// Lightweight, zero-dependency horizontal marquee for single-line channel titles.
/// Renders static ellipsis text when [active] is false so unfocused rows incur
/// zero scroll controllers or animation overhead.
class _FloxMarqueeText extends StatefulWidget {
  final String text;
  final TextStyle style;
  final bool active;

  const _FloxMarqueeText({
    required this.text,
    required this.style,
    required this.active,
  });

  @override
  State<_FloxMarqueeText> createState() => _FloxMarqueeTextState();
}

class _FloxMarqueeTextState extends State<_FloxMarqueeText> {
  ScrollController? _scrollCtrl;
  int _runGeneration = 0;

  @override
  void initState() {
    super.initState();
    if (widget.active) {
      _scrollCtrl = ScrollController();
      _scheduleLoop();
    }
  }

  @override
  void didUpdateWidget(covariant _FloxMarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active || widget.text != oldWidget.text) {
      _runGeneration++;
      if (widget.active) {
        _scrollCtrl ??= ScrollController();
        if (_scrollCtrl!.hasClients) {
          _scrollCtrl!.jumpTo(0);
        }
        _scheduleLoop();
      } else {
        _scrollCtrl?.dispose();
        _scrollCtrl = null;
      }
    }
  }

  void _scheduleLoop() {
    final gen = ++_runGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_runMarqueeLoop(gen));
    });
  }

  Future<void> _runMarqueeLoop(int gen) async {
    while (mounted && widget.active && gen == _runGeneration) {
      final ctrl = _scrollCtrl;
      if (ctrl == null || !ctrl.hasClients) return;
      final maxExtent = ctrl.position.maxScrollExtent;
      if (maxExtent <= 4.0) return;

      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (!mounted || !widget.active || gen != _runGeneration) return;
      if (!ctrl.hasClients) return;

      final ms = (maxExtent * 24).clamp(1200, 6500).toInt();
      try {
        await ctrl.animateTo(
          maxExtent,
          duration: Duration(milliseconds: ms),
          curve: Curves.linear,
        );
      } catch (_) {
        return;
      }

      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (!mounted || !widget.active || gen != _runGeneration) return;
      if (!ctrl.hasClients) return;

      try {
        await ctrl.animateTo(
          0.0,
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOut,
        );
      } catch (_) {
        return;
      }
    }
  }

  @override
  void dispose() {
    _runGeneration++;
    _scrollCtrl?.dispose();
    _scrollCtrl = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active || _scrollCtrl == null) {
      return Text(
        widget.text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: widget.style,
      );
    }
    return SingleChildScrollView(
      controller: _scrollCtrl,
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      child: Text(
        widget.text,
        maxLines: 1,
        softWrap: false,
        style: widget.style,
      ),
    );
  }
}
