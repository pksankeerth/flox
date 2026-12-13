import 'dart:async';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'flox_media_engine.dart';
import 'iptv_service.dart';
import 'services/watchlist_repository.dart';
import 'settings_theme_store.dart';
import 'tv_focus.dart';

class FloxPlayerEpisodeItem {
  final String historyId;
  final String title;
  final String streamUrl;
  final int seasonNum;
  final int episodeNum;

  const FloxPlayerEpisodeItem({
    required this.historyId,
    required this.title,
    required this.streamUrl,
    this.seasonNum = 1,
    this.episodeNum = 1,
  });
}

/// Unified edge-to-edge full-screen FLOX player powered exclusively by
/// [FloxPlayerService] (`Media3 ExoPlayer` singleton on Android, HLS.js on Web,
/// `VideoPlayerController` on Windows) with seamless surface reparenting,
/// SQLite `watch_history` persistence every 10s, Audio/Subtitles/Aspect OSD,
/// and D-pad channel zapping / episode auto-advance.
class FloxPlayerScreen extends StatefulWidget {
  final String title;
  final String subtitle;
  final String streamUrl;
  final bool? isLive;
  final String mediaId;
  final String imdbId;
  final String mediaType; // 'movie' | 'series' | 'iptv'
  final List<String> sources;
  final List<String> channelQueue;
  final List<String> channelIds;
  final List<String> channelTitles;
  final List<String> channelSubtitles;
  final List<String> externalSubtitles;
  final Map<String, String> httpHeaders;
  final Map<String, String> customHeaders;
  final String? fallbackStreamUrl;
  final Map<String, String> fallbackHttpHeaders;
  final String customHeader;
  final String? guideSummary;
  final bool promoteActivePreview;
  final bool forceInternalPlayer;
  final String? returnToPreviewOwnerId;
  final bool pausePreviewOnExit;
  final ValueChanged<int>? onChannelIndexChanged;
  final Future<void> Function(int delta)? onChannelZap;

  // VOD Resume & Series Queue metadata
  final String? historyId;
  final String historyKind;
  final String historyParentId;
  final int seasonNumber;
  final int episodeNumber;
  final String posterUrl;
  final Duration? initialPosition;
  final List<FloxPlayerEpisodeItem> episodeQueue;
  final int initialQueueIndex;

  // Legacy migration placeholders kept signature-compatible (routed via FloxPlayerService)
  final Object? sharedPlayer;
  final Object? sharedVideoController;
  final String? initialBufferedUrl;
  final Future<void> Function(Future<void> Function())? sharedOpRunner;

  const FloxPlayerScreen({
    super.key,
    required this.title,
    this.subtitle = '',
    required this.streamUrl,
    this.isLive,
    this.mediaId = '',
    this.imdbId = '',
    this.mediaType = 'movie',
    this.sources = const [],
    this.channelQueue = const [],
    this.channelIds = const [],
    this.channelTitles = const [],
    this.channelSubtitles = const [],
    this.externalSubtitles = const [],
    this.httpHeaders = const {},
    this.customHeaders = const {},
    this.fallbackStreamUrl,
    this.fallbackHttpHeaders = const {},
    this.customHeader = '',
    this.guideSummary,
    this.promoteActivePreview = false,
    this.forceInternalPlayer = false,
    this.returnToPreviewOwnerId,
    this.pausePreviewOnExit = false,
    this.onChannelIndexChanged,
    this.onChannelZap,
    this.historyId,
    this.historyKind = 'vod',
    this.historyParentId = '',
    this.seasonNumber = 0,
    this.episodeNumber = 0,
    this.posterUrl = '',
    this.initialPosition,
    this.episodeQueue = const [],
    this.initialQueueIndex = 0,
    this.sharedPlayer,
    this.sharedVideoController,
    this.initialBufferedUrl,
    this.sharedOpRunner,
  });

  @override
  State<FloxPlayerScreen> createState() => _FloxPlayerScreenState();
}

class _FloxPlayerScreenState extends State<FloxPlayerScreen> {
  static const Color _accentCyan = Color(0xFF00E5FF);

  final FloxPlayerService _player = FloxPlayerService.instance;
  late final String _ownerId = 'fullscreen_${identityHashCode(this)}';

  late String _activeTitle;
  late String _activeSubtitle;
  late String _activeUrl;
  late String _activeHistoryId;
  late int _activeSeason;
  late int _activeEpisode;
  late int _channelIdx;
  late int _episodeQueueIdx;

  bool _showOsd = true;
  bool _showingModalSheet = false;
  FloxVideoAspectMode _aspectMode = FloxVideoAspectMode.fit;
  String? _selectedExternalSubUrl;
  bool _triedFallbackUrl = false;
  bool _triedHdSiblingFallback = false;
  bool _upNextTriggered = false;
  bool _exiting = false;
  String _clockText = '';
  int? _resumePromptMs;
  double _volume = 1.0;
  double _preMuteVolume = 1.0;
  bool _isMuted = false;

  Timer? _osdTimer;
  Timer? _clockTimer;
  Timer? _historyTimer;
  Timer? _upNextCountdownTimer;
  int _upNextSecondsLeft = 0;

  static const MethodChannel _systemChannel =
      MethodChannel('com.flox.app.flox/system');

  final FocusNode _rootFocus = FocusNode();
  final FocusNode _errorVlcFocusNode = FocusNode(debugLabel: 'ErrorVlcButton');
  final FocusNode _osdPlayFocusNode = FocusNode(debugLabel: 'OsdPlayButton');
  final FocusNode _osdPrevFocusNode = FocusNode(debugLabel: 'OsdPrevButton');
  final FocusNode _osdNextFocusNode = FocusNode(debugLabel: 'OsdNextButton');
  final FocusNode _osdPrevEpFocusNode = FocusNode(debugLabel: 'OsdPrevEpButton');
  final FocusNode _osdNextEpFocusNode = FocusNode(debugLabel: 'OsdNextEpButton');
  final FocusNode _osdMuteFocusNode = FocusNode(debugLabel: 'OsdMuteButton');
  final FocusNode _osdVolDownFocusNode = FocusNode(debugLabel: 'OsdVolDownButton');
  final FocusNode _osdVolUpFocusNode = FocusNode(debugLabel: 'OsdVolUpButton');
  final FocusNode _osdSourcesFocusNode = FocusNode(debugLabel: 'OsdSourcesButton');
  final FocusNode _osdWatchlistFocusNode = FocusNode(debugLabel: 'OsdWatchlistButton');
  final FocusNode _osdAudioFocusNode = FocusNode(debugLabel: 'OsdAudioButton');
  final FocusNode _osdSubFocusNode = FocusNode(debugLabel: 'OsdSubButton');
  final FocusNode _osdAspectFocusNode = FocusNode(debugLabel: 'OsdAspectButton');
  final FocusNode _osdVlcFocusNode = FocusNode(debugLabel: 'OsdVlcButton');
  final FocusNode _osdBackFocusNode = FocusNode(debugLabel: 'OsdBackButton');

  bool get _isLiveMode =>
      widget.isLive ?? (widget.mediaType.trim().toLowerCase() == 'iptv');

  bool get _isSeriesContent {
    if (_isLiveMode) return false;
    final t = widget.mediaType.trim().toLowerCase();
    return t == 'series' || t == 'tv' || widget.episodeQueue.isNotEmpty;
  }

  bool get _isFirstEpisode => _activeSeason == 1 && _activeEpisode == 1;

  bool get _canPrevEpisode =>
      _isSeriesContent &&
      !_isFirstEpisode &&
      widget.episodeQueue.isNotEmpty &&
      _episodeQueueIdx > 0;

  bool get _canNextEpisode =>
      _isSeriesContent &&
      widget.episodeQueue.isNotEmpty &&
      _episodeQueueIdx + 1 < widget.episodeQueue.length;

  String get _watchlistId {
    final parent = widget.historyParentId.trim();
    if (parent.isNotEmpty) return parent;
    final media = widget.mediaId.trim().split(':').first.trim();
    if (media.isNotEmpty) return media;
    return widget.imdbId.trim();
  }

  String get _watchlistMediaType => _isSeriesContent ? 'series' : 'movie';

  Map<String, String> get _mergedHeaders => {
        ...widget.httpHeaders,
        ...widget.customHeaders,
      };

  @override
  void initState() {
    super.initState();
    _activeTitle = sanitizeFloxDisplayText(widget.title);
    _activeSubtitle = sanitizeFloxDisplayText(widget.subtitle);
    _activeUrl = widget.streamUrl;
    _activeHistoryId = widget.historyId?.trim().isNotEmpty == true
        ? widget.historyId!.trim()
        : (widget.mediaId.trim().isNotEmpty
            ? widget.mediaId.trim()
            : 'vod_${widget.streamUrl.hashCode}');
    _activeSeason = widget.seasonNumber;
    _activeEpisode = widget.episodeNumber;
    _episodeQueueIdx = widget.initialQueueIndex;
    _channelIdx = widget.channelQueue.indexOf(widget.streamUrl);
    if (_channelIdx < 0) _channelIdx = 0;

    _aspectMode = switch (FloxExtendedSettingsStore.defaultAspectRatio.toLowerCase()) {
      'fill' => FloxVideoAspectMode.fill,
      'zoom' => FloxVideoAspectMode.zoom,
      _ => FloxVideoAspectMode.fit,
    };

    _updateClock();
    _clockTimer = Timer.periodic(const Duration(seconds: 20), (_) => _updateClock());
    if (!_isLiveMode) {
      _historyTimer =
          Timer.periodic(const Duration(seconds: 10), (_) => _persistWatchProgress());
    }

    _player.isCompleted.addListener(_onPlayerCompleted);
    _player.errorMessage.addListener(_onPlayerError);
    if (!FloxWatchlistRepository.instance.isLoaded) {
      unawaited(FloxWatchlistRepository.instance.load());
    }
    _scheduleOsdHide();
    _bootPlayback();
  }

  @override
  void dispose() {
    _osdTimer?.cancel();
    _clockTimer?.cancel();
    _historyTimer?.cancel();
    _upNextCountdownTimer?.cancel();
    _player.isCompleted.removeListener(_onPlayerCompleted);
    _player.errorMessage.removeListener(_onPlayerError);
    _rootFocus.dispose();
    _errorVlcFocusNode.dispose();
    _osdPlayFocusNode.dispose();
    _osdPrevFocusNode.dispose();
    _osdNextFocusNode.dispose();
    _osdPrevEpFocusNode.dispose();
    _osdNextEpFocusNode.dispose();
    _osdMuteFocusNode.dispose();
    _osdVolDownFocusNode.dispose();
    _osdVolUpFocusNode.dispose();
    _osdSourcesFocusNode.dispose();
    _osdWatchlistFocusNode.dispose();
    _osdAudioFocusNode.dispose();
    _osdSubFocusNode.dispose();
    _osdAspectFocusNode.dispose();
    _osdVlcFocusNode.dispose();
    _osdBackFocusNode.dispose();
    super.dispose();
  }

  void _updateClock() {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    if (mounted) {
      setState(() => _clockText = '$hh:$mm');
    }
  }

  void _scheduleOsdHide() {
    _osdTimer?.cancel();
    if (_showingModalSheet) return;
    _osdTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && !_showingModalSheet && _player.errorMessage.value == null) {
        setState(() => _showOsd = false);
        if (_rootFocus.canRequestFocus) {
          _rootFocus.requestFocus();
        }
      }
    });
  }

  void _revealOsd({bool requestControlsFocus = false}) {
    final wasHidden = !_showOsd;
    if (!_showOsd && mounted) {
      setState(() => _showOsd = true);
    }
    if (wasHidden || requestControlsFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_showOsd) return;
        if (_osdPlayFocusNode.canRequestFocus) {
          _osdPlayFocusNode.requestFocus();
        }
      });
    }
    _scheduleOsdHide();
  }

  Future<void> _bootPlayback() async {
    Duration? startPos = widget.initialPosition;

    if (!_isLiveMode && (startPos == null || startPos <= Duration.zero)) {
      final hist = await FloxIptvDatabase.instance.getWatchHistory(_activeHistoryId);
      if (hist != null && !hist.watched && hist.positionMs > 10000) {
        if (mounted) {
          setState(() => _resumePromptMs = hist.positionMs);
        }
      }
    }

    if (widget.promoteActivePreview &&
        _player.canPromoteActiveStream(url: _activeUrl)) {
      _player.transferOwnership(_ownerId);
      await _player.play();
      await _player.refreshTracks();
      return;
    }

    await _player.openStream(
      rawUrl: _activeUrl,
      ownerId: _ownerId,
      channelId: _channelIdx < widget.channelIds.length
          ? widget.channelIds[_channelIdx]
          : '',
      isLive: _isLiveMode,
      headers: _mergedHeaders,
      customHeader: widget.customHeader,
      startPosition: startPos,
      autoPlay: true,
      imdbId: widget.imdbId,
      isSeriesContent: widget.mediaType.trim().toLowerCase() == 'series',
      season: _activeSeason,
      episode: _activeEpisode,
    );
  }

  Future<void> _persistWatchProgress({bool forceWatched = false}) async {
    if (_isLiveMode || _activeHistoryId.isEmpty) return;
    final posMs = _player.position.value.inMilliseconds;
    final durMs = _player.duration.value.inMilliseconds;
    if (posMs <= 2000 && !forceWatched) return;

    await FloxIptvDatabase.instance.upsertWatchHistory(
      itemId: _activeHistoryId,
      kind: widget.historyKind.isNotEmpty
          ? widget.historyKind
          : (widget.mediaType == 'series' ? 'vod_series' : 'vod_movie'),
      title: _activeTitle,
      subtitle: _activeSubtitle,
      poster: widget.posterUrl,
      streamUrl: _activeUrl,
      parentId: widget.historyParentId,
      seasonNum: _activeSeason,
      episodeNum: _activeEpisode,
      positionMs: forceWatched && durMs > 0 ? durMs : posMs,
      durationMs: durMs,
      watched: forceWatched || (durMs > 0 && (posMs / durMs) >= 0.92),
    );
  }

  void _onPlayerCompleted() {
    if (!_player.isCompleted.value || _isLiveMode || _upNextTriggered) return;
    _upNextTriggered = true;
    unawaited(_persistWatchProgress(forceWatched: true));

    if (_episodeQueueIdx + 1 < widget.episodeQueue.length) {
      setState(() {
        _upNextSecondsLeft = 5;
        _showOsd = true;
      });
      _upNextCountdownTimer?.cancel();
      _upNextCountdownTimer =
          Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        if (_upNextSecondsLeft <= 1) {
          timer.cancel();
          _playNextInQueue();
        } else {
          setState(() => _upNextSecondsLeft--);
        }
      });
    }
  }

  void _onPlayerError() {
    final err = _player.errorMessage.value;
    if (err == null) return;
    if (!_triedFallbackUrl &&
        widget.fallbackStreamUrl != null &&
        widget.fallbackStreamUrl!.trim().isNotEmpty &&
        widget.fallbackStreamUrl!.trim() != _activeUrl) {
      _triedFallbackUrl = true;
      _activeUrl = widget.fallbackStreamUrl!.trim();
      unawaited(
        _player.openStream(
          rawUrl: _activeUrl,
          ownerId: _ownerId,
          isLive: _isLiveMode,
          headers: widget.fallbackHttpHeaders.isNotEmpty
              ? widget.fallbackHttpHeaders
              : _mergedHeaders,
          customHeader: widget.customHeader,
        ),
      );
      return;
    }

    // Web-only RAW / 50FPS fragParsingError recovery -> auto-switch to sibling FHD/HD channel
    if (kIsWeb && _isLiveMode && !_triedHdSiblingFallback) {
      final errLow = err.toLowerCase();
      final titleLow = _activeTitle.toLowerCase();
      final isFragOrCodecErr = errLow.contains('fragparsingerror') ||
          errLow.contains('bufferaddcodecerror') ||
          errLow.contains('media_element_error') ||
          titleLow.contains('raw') ||
          titleLow.contains('50fps');
      if (isFragOrCodecErr) {
        _triedHdSiblingFallback = true;
        final currentChId = _channelIdx < widget.channelIds.length
            ? widget.channelIds[_channelIdx]
            : widget.mediaId;
        unawaited(() async {
          final sibling = await FloxIptvDatabase.instance.findSiblingHdFallback(
            channelId: currentChId,
            channelName: _activeTitle,
            groupName: _activeSubtitle,
          );
          if (!mounted || sibling == null) return;
          _player.errorMessage.value = null;
          setState(() {
            _activeTitle = sibling.name;
            _activeSubtitle = sibling.group;
            _activeUrl = sibling.streamUrl;
          });
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            unawaited(
              _player.openStream(
                rawUrl: sibling.streamUrl,
                ownerId: _ownerId,
                channelId: sibling.id,
                isLive: true,
                headers: _mergedHeaders,
                customHeader: sibling.customHeader,
              ),
            );
          });
        }());
        return;
      }
    }

    if (mounted) {
      setState(() => _showOsd = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _player.errorMessage.value == null) return;
        if (_errorVlcFocusNode.canRequestFocus) {
          _errorVlcFocusNode.requestFocus();
        }
      });
    }
  }

  Future<void> _playPrevInQueue() async {
    _upNextCountdownTimer?.cancel();
    if (!_canPrevEpisode) return;
    final prevIdx = _episodeQueueIdx - 1;
    final ep = widget.episodeQueue[prevIdx];
    setState(() {
      _upNextTriggered = false;
      _upNextSecondsLeft = 0;
      _episodeQueueIdx = prevIdx;
      _activeTitle = ep.title;
      _activeUrl = ep.streamUrl;
      _activeHistoryId = ep.historyId;
      _activeSeason = ep.seasonNum;
      _activeEpisode = ep.episodeNum;
      _triedFallbackUrl = false;
      _resumePromptMs = null;
    });
    _scheduleOsdHide();
    await _player.openStream(
      rawUrl: ep.streamUrl,
      ownerId: _ownerId,
      isLive: false,
      headers: _mergedHeaders,
      customHeader: widget.customHeader,
      imdbId: widget.imdbId,
      isSeriesContent: true,
      season: ep.seasonNum,
      episode: ep.episodeNum,
    );
  }

  Future<void> _playNextInQueue() async {
    _upNextCountdownTimer?.cancel();
    if (_episodeQueueIdx + 1 >= widget.episodeQueue.length) return;
    final nextIdx = _episodeQueueIdx + 1;
    final ep = widget.episodeQueue[nextIdx];
    setState(() {
      _upNextTriggered = false;
      _upNextSecondsLeft = 0;
      _episodeQueueIdx = nextIdx;
      _activeTitle = ep.title;
      _activeUrl = ep.streamUrl;
      _activeHistoryId = ep.historyId;
      _activeSeason = ep.seasonNum;
      _activeEpisode = ep.episodeNum;
      _triedFallbackUrl = false;
      _resumePromptMs = null;
    });
    await _player.openStream(
      rawUrl: ep.streamUrl,
      ownerId: _ownerId,
      isLive: false,
      headers: _mergedHeaders,
      customHeader: widget.customHeader,
      imdbId: widget.imdbId,
      isSeriesContent: true,
      season: ep.seasonNum,
      episode: ep.episodeNum,
    );
  }

  Future<void> _zapChannel(int delta) async {
    _player.errorMessage.value = null;
    _player.isBuffering.value = true;
    if (widget.onChannelZap != null) {
      _revealOsd(requestControlsFocus: true);
      await widget.onChannelZap!(delta);
      return;
    }
    if (widget.channelQueue.isEmpty) return;
    final nextIdx =
        (_channelIdx + delta + widget.channelQueue.length) %
            widget.channelQueue.length;
    setState(() {
      _channelIdx = nextIdx;
      _activeUrl = widget.channelQueue[nextIdx];
      _activeTitle = nextIdx < widget.channelTitles.length
          ? widget.channelTitles[nextIdx]
          : _activeTitle;
      _activeSubtitle = nextIdx < widget.channelSubtitles.length
          ? widget.channelSubtitles[nextIdx]
          : _activeSubtitle;
      _triedFallbackUrl = false;
      _triedHdSiblingFallback = false;
    });
    widget.onChannelIndexChanged?.call(nextIdx);
    _revealOsd(requestControlsFocus: true);
    if (kIsWeb) {
      await _player.stop(ifOwnerId: _ownerId);
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(
          _player.openStream(
            rawUrl: _activeUrl,
            ownerId: _ownerId,
            channelId: nextIdx < widget.channelIds.length
                ? widget.channelIds[nextIdx]
                : '',
            isLive: true,
            headers: _mergedHeaders,
            customHeader: widget.customHeader,
          ),
        );
      });
      return;
    }
    await _player.openStream(
      rawUrl: _activeUrl,
      ownerId: _ownerId,
      channelId:
          nextIdx < widget.channelIds.length ? widget.channelIds[nextIdx] : '',
      isLive: true,
      headers: _mergedHeaders,
      customHeader: widget.customHeader,
    );
  }

  Future<void> _exitPlayer() async {
    if (_exiting) return;
    _exiting = true;
    _upNextCountdownTimer?.cancel();
    await _persistWatchProgress();

    if (widget.returnToPreviewOwnerId != null) {
      _player.transferOwnership(widget.returnToPreviewOwnerId!);
      if (widget.pausePreviewOnExit) {
        await _player.pause(ifOwnerId: widget.returnToPreviewOwnerId);
      }
    } else {
      await _player.stop(ifOwnerId: _ownerId);
    }

    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _openAudioTrackPicker() async {
    await _player.refreshTracks();
    if (!mounted) return;
    setState(() => _showingModalSheet = true);
    final tracks = _player.audioTracks.value;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF101726),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: _accentCyan.withValues(alpha: 0.45)),
        ),
        title: const Text(
          'Audio Track',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
        ),
        content: SizedBox(
          width: 360,
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: const Text('Auto (HDMI Passthrough / PCM)',
                    style: TextStyle(color: Colors.white)),
                trailing: tracks.every((t) => !t.selected)
                    ? const Icon(Icons.check, color: _accentCyan)
                    : null,
                onTap: () async {
                  Navigator.pop(ctx);
                  await _player.selectAudioTrack(-1, 0);
                },
              ),
              for (final t in tracks)
                ListTile(
                  title: Text(t.displayLabel,
                      style: const TextStyle(color: Colors.white)),
                  trailing: t.selected
                      ? const Icon(Icons.check, color: _accentCyan)
                      : null,
                  onTap: () async {
                    Navigator.pop(ctx);
                    await _player.selectAudioTrackByUser(t.groupIndex, t.trackIndex);
                  },
                ),
            ],
          ),
        ),
      ),
    );
    if (mounted) {
      setState(() => _showingModalSheet = false);
      _scheduleOsdHide();
    }
  }

  Future<void> _openSubtitlePicker() async {
    await _player.refreshTracks();
    if (!mounted) return;
    setState(() => _showingModalSheet = true);
    final embedded = _player.subtitleTracks.value;
    final external = widget.externalSubtitles;

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF101726),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: _accentCyan.withValues(alpha: 0.45)),
        ),
        title: const Text(
          'Subtitles',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
        ),
        content: SizedBox(
          width: 380,
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: const Text('Off', style: TextStyle(color: Colors.white)),
                trailing: (_selectedExternalSubUrl == null &&
                        embedded.every((t) => !t.selected))
                    ? const Icon(Icons.check, color: _accentCyan)
                    : null,
                onTap: () async {
                  Navigator.pop(ctx);
                  _selectedExternalSubUrl = null;
                  await _player.selectSubtitleTrack(-1, 0);
                },
              ),
              for (final t in embedded)
                ListTile(
                  title: Text(t.displayLabel,
                      style: const TextStyle(color: Colors.white)),
                  trailing: t.selected
                      ? const Icon(Icons.check, color: _accentCyan)
                      : null,
                  onTap: () async {
                    Navigator.pop(ctx);
                    await _player.selectSubtitleTrack(t.groupIndex, t.trackIndex);
                  },
                ),
              for (final rawExt in external)
                Builder(
                  builder: (_) {
                    final sep = rawExt.indexOf('|');
                    final label =
                        sep > 0 ? rawExt.substring(0, sep).trim() : 'External Subtitle';
                    final url = sep > 0 ? rawExt.substring(sep + 1).trim() : rawExt;
                    return ListTile(
                      title: Text(label, style: const TextStyle(color: Colors.white)),
                      subtitle: const Text('External (OpenSubtitles)',
                          style: TextStyle(color: Colors.white54, fontSize: 11)),
                      trailing: _selectedExternalSubUrl == url
                          ? const Icon(Icons.check, color: _accentCyan)
                          : null,
                      onTap: () async {
                        Navigator.pop(ctx);
                        _selectedExternalSubUrl = url;
                        await _player.setExternalSubtitle(url: url, label: label);
                      },
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
    if (mounted) {
      setState(() => _showingModalSheet = false);
      _scheduleOsdHide();
    }
  }

  void _cycleAspectMode() {
    setState(() {
      _aspectMode = switch (_aspectMode) {
        FloxVideoAspectMode.fit => FloxVideoAspectMode.fill,
        FloxVideoAspectMode.fill => FloxVideoAspectMode.zoom,
        FloxVideoAspectMode.zoom => FloxVideoAspectMode.fit,
      };
    });
    _scheduleOsdHide();
  }

  Future<void> _toggleMute() async {
    if (_isMuted || _volume <= 0.0) {
      final restored = _preMuteVolume > 0.05 ? _preMuteVolume : 1.0;
      setState(() {
        _isMuted = false;
        _volume = restored;
      });
      await _player.setVolume(restored);
    } else {
      setState(() {
        _preMuteVolume = _volume > 0.05 ? _volume : 1.0;
        _isMuted = true;
        _volume = 0.0;
      });
      await _player.setVolume(0.0);
    }
    _scheduleOsdHide();
  }

  Future<void> _adjustVolume(double delta) async {
    final next = (_volume + delta).clamp(0.0, 1.0);
    setState(() {
      _volume = next;
      _isMuted = next <= 0.001;
      if (next > 0.05) {
        _preMuteVolume = next;
      }
    });
    await _player.setVolume(next);
    _scheduleOsdHide();
  }

  List<String> _collectResolvedSources() {
    final seen = <String>{};
    final out = <String>[];
    void addCandidate(String? raw) {
      final u = (raw ?? '').trim();
      if (u.isEmpty || seen.contains(u)) return;
      seen.add(u);
      out.add(u);
    }

    addCandidate(_activeUrl);
    addCandidate(widget.streamUrl);
    addCandidate(widget.fallbackStreamUrl);
    for (final s in widget.sources) {
      addCandidate(s);
    }
    return out;
  }

  String _classifySourceLabel(String url, int index) {
    final lower = url.toLowerCase();
    final provider = lower.contains('real-debrid') || lower.contains('rd.')
        ? 'RD+'
        : lower.contains('torbox') || lower.contains('tb.')
            ? 'TB+'
            : _isLiveMode
                ? 'IPTV'
                : 'Addon';
    final quality = lower.contains('2160') || lower.contains('4k')
        ? ' • 4K'
        : lower.contains('1080')
            ? ' • 1080p'
            : lower.contains('720')
                ? ' • 720p'
                : '';
    final host = Uri.tryParse(url)?.host ?? '';
    final hostSuffix = host.isNotEmpty ? ' ($host)' : '';
    return 'Source ${index + 1} • $provider$quality$hostSuffix';
  }

  Future<void> _openSourcesPicker() async {
    final candidates = _collectResolvedSources();
    if (!mounted) return;
    setState(() => _showingModalSheet = true);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF101726),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: _accentCyan.withValues(alpha: 0.45)),
        ),
        title: const Text(
          'Select Stream Source',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
        ),
        content: SizedBox(
          width: 440,
          child: candidates.isEmpty
              ? const Text(
                  'No alternate streams available for this title.',
                  style: TextStyle(color: Colors.white70),
                )
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: candidates.length,
                  itemBuilder: (_, idx) {
                    final url = candidates[idx];
                    final isCurrent = url == _activeUrl;
                    return ListTile(
                      title: Text(
                        _classifySourceLabel(url, idx),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        url,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 11,
                        ),
                      ),
                      trailing: isCurrent
                          ? const Icon(Icons.check, color: _accentCyan)
                          : null,
                      onTap: () async {
                        Navigator.pop(ctx);
                        if (isCurrent) return;
                        final resumePos =
                            _isLiveMode ? null : _player.position.value;
                        setState(() {
                          _activeUrl = url;
                          _triedFallbackUrl = false;
                        });
                        await _player.openStream(
                          rawUrl: url,
                          ownerId: _ownerId,
                          isLive: _isLiveMode,
                          headers: _mergedHeaders,
                          customHeader: widget.customHeader,
                          imdbId: widget.imdbId,
                          isSeriesContent: _isSeriesContent,
                          season: _activeSeason,
                          episode: _activeEpisode,
                          startPosition: resumePos,
                        );
                      },
                    );
                  },
                ),
        ),
      ),
    );
    if (mounted) {
      setState(() => _showingModalSheet = false);
      _scheduleOsdHide();
    }
  }

  Future<void> _toggleWatchlist() async {
    final id = _watchlistId;
    if (id.isEmpty) return;
    final repo = FloxWatchlistRepository.instance;
    final type = _watchlistMediaType;
    if (repo.contains(id, type)) {
      await repo.removeItem(id, type);
    } else {
      await repo.addItem(
        FloxWatchlistItem(
          tmdbId: id,
          mediaType: type,
          title: _activeTitle,
          posterPath: widget.posterUrl,
          releaseYear: '',
          addedAt: DateTime.now().toUtc(),
        ),
      );
    }
    _scheduleOsdHide();
  }

  Future<void> _openInVlc() async {
    final url = _activeUrl.trim();
    if (url.isEmpty) return;
    await _player.pause(ifOwnerId: _ownerId);

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final ok = await _systemChannel.invokeMethod<bool>('openExternalPlayer', {
          'url': url,
          'title': _activeTitle,
          'headers': _mergedHeaders,
        });
        if (ok == true) {
          _scheduleOsdHide();
          return;
        }
      } catch (_) {}
    }

    final parsed = Uri.tryParse(url);
    final scheme = (parsed?.scheme ?? 'https').isNotEmpty ? parsed!.scheme : 'https';
    final withoutScheme = url.replaceFirst(RegExp(r'^https?://'), '');
    final encodedTitle = Uri.encodeComponent(_activeTitle);

    final candidates = <Uri>[
      if (kIsWeb) ...[
        Uri.parse('vlc://$url'),
        Uri.parse(
          'intent://$withoutScheme#Intent;action=android.intent.action.VIEW;scheme=$scheme;type=video/*;S.title=$encodedTitle;end',
        ),
        if (parsed != null) parsed,
      ] else ...[
        Uri.parse('vlc://$url'),
        Uri.parse(
          'intent://$withoutScheme#Intent;action=android.intent.action.VIEW;scheme=$scheme;type=video/*;S.title=$encodedTitle;end',
        ),
        if (parsed != null) parsed,
      ],
    ];

    var launched = false;
    for (final uri in candidates) {
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) {
          launched = true;
          break;
        }
      } catch (_) {}
    }

    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No external player (VLC) found for this stream.'),
          duration: Duration(seconds: 3),
        ),
      );
    }
    _scheduleOsdHide();
  }

  String _formatDuration(Duration d) {
    final total = d.inSeconds;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _exitPlayer();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: MouseRegion(
          onHover: (_) => _revealOsd(),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (_showOsd) {
                setState(() => _showOsd = false);
              } else {
                _revealOsd();
              }
            },
            child: Focus(
              focusNode: _rootFocus,
              autofocus: true,
              onKeyEvent: (node, event) {
                if (event is! KeyDownEvent) return KeyEventResult.ignored;
                final key = event.logicalKey;
                if (isTvBackKey(key)) {
                  if (_showOsd && _player.errorMessage.value == null) {
                    setState(() => _showOsd = false);
                    if (_rootFocus.canRequestFocus) {
                      _rootFocus.requestFocus();
                    }
                  } else {
                    _exitPlayer();
                  }
                  return KeyEventResult.handled;
                }
                if (key == LogicalKeyboardKey.arrowDown) {
                  if (!_showOsd) {
                    if (_isLiveMode &&
                        FloxExtendedSettingsStore.iptvChannelZappingMode
                            .contains('Up / Down')) {
                      _zapChannel(1);
                    } else {
                      _revealOsd(requestControlsFocus: true);
                    }
                    return KeyEventResult.handled;
                  } else if (_rootFocus.hasPrimaryFocus) {
                    _revealOsd(requestControlsFocus: true);
                    return KeyEventResult.handled;
                  }
                }
                if (key == LogicalKeyboardKey.arrowUp && !_showOsd) {
                  if (_isLiveMode &&
                      FloxExtendedSettingsStore.iptvChannelZappingMode
                          .contains('Up / Down')) {
                    final dir = FloxExtendedSettingsStore.iptvUpArrowDirection
                            .toLowerCase()
                            .contains('prev')
                        ? -1
                        : 1;
                    _zapChannel(dir);
                    return KeyEventResult.handled;
                  }
                  _revealOsd(requestControlsFocus: true);
                  return KeyEventResult.handled;
                }
                if (isTvSelectKey(key) && !_showOsd) {
                  _revealOsd(requestControlsFocus: true);
                  return KeyEventResult.handled;
                }
                if (!_isLiveMode && !_showOsd) {
                  if (key == LogicalKeyboardKey.arrowRight) {
                    _revealOsd();
                    _player.seekTo(
                        _player.position.value + const Duration(seconds: 10));
                    return KeyEventResult.handled;
                  }
                  if (key == LogicalKeyboardKey.arrowLeft) {
                    _revealOsd();
                    _player.seekTo(
                        _player.position.value - const Duration(seconds: 10));
                    return KeyEventResult.handled;
                  }
                }
                if (key == LogicalKeyboardKey.mediaPlayPause ||
                    key == LogicalKeyboardKey.space) {
                  if (_player.isPlaying.value) {
                    _player.pause();
                  } else {
                    _player.play();
                  }
                  _revealOsd();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Edge-to-edge Video Surface (never traps D-pad focus)
                  ExcludeFocus(
                    child: Focus(
                      canRequestFocus: false,
                      descendantsAreFocusable: false,
                      child: _player.buildVideoSurface(aspectMode: _aspectMode),
                    ),
                  ),

                  // Subtitle Cues Overlay
                  ValueListenableBuilder<String?>(
                    valueListenable: _player.toastMessage,
                    builder: (context, msg, _) {
                      if (msg == null || msg.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      return Positioned(
                        top: 18,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 8),
                              decoration: BoxDecoration(
                                color: const Color(0xEB141923),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: _accentCyan, width: 1.2),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.subtitles_rounded,
                                      size: 16, color: _accentCyan),
                                  const SizedBox(width: 8),
                                  Text(
                                    msg,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),

                  // Subtitle Cues Overlay
                  ValueListenableBuilder<List<String>>(
                    valueListenable: _player.activeCues,
                    builder: (context, lines, _) {
                      if (lines.isEmpty) return const SizedBox.shrink();
                      return Positioned(
                        left: 48,
                        right: 48,
                        bottom: _showOsd ? 132 : 34,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              lines.join('\n'),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: FloxExtendedSettingsStore.subtitleFontSize,
                                fontWeight: FloxExtendedSettingsStore.subtitleBold
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),

                  // Subtle top-right HH:mm Clock Badge (always cleanly visible)
                  Positioned(
                    top: 18,
                    right: 22,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        _clockText,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.85),
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),

                  // Buffering / Reconnecting indicator
                  ValueListenableBuilder<bool>(
                    valueListenable: _player.isBuffering,
                    builder: (context, buffering, _) {
                      return ValueListenableBuilder<String?>(
                        valueListenable: _player.reconnectingStatus,
                        builder: (context, reconnectMsg, __) {
                          if (!buffering && reconnectMsg == null) {
                            return const SizedBox.shrink();
                          }
                          return Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 18, vertical: 12),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      color: _accentCyan,
                                    ),
                                  ),
                                  if (reconnectMsg != null) ...[
                                    const SizedBox(width: 12),
                                    Text(
                                      reconnectMsg,
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),

                  // Resume Prompt Toast
                  if (_resumePromptMs != null)
                    Positioned(
                      left: 28,
                      bottom: _showOsd ? 136 : 36,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF111827).withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: _accentCyan.withValues(alpha: 0.6)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Resume from ${_formatDuration(Duration(milliseconds: _resumePromptMs!))}?',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 12),
                            _OsdChipButton(
                              label: 'Resume',
                              highlight: true,
                              onPressed: () {
                                final target =
                                    Duration(milliseconds: _resumePromptMs!);
                                setState(() => _resumePromptMs = null);
                                _player.seekTo(target);
                              },
                            ),
                            const SizedBox(width: 8),
                            _OsdChipButton(
                              label: 'Dismiss',
                              onPressed: () =>
                                  setState(() => _resumePromptMs = null),
                            ),
                          ],
                        ),
                      ),
                    ),

                  // Auto-Next Episode Countdown Banner
                  if (_upNextSecondsLeft > 0 &&
                      _episodeQueueIdx + 1 < widget.episodeQueue.length)
                    Positioned(
                      right: 28,
                      bottom: 136,
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF101828).withValues(alpha: 0.95),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: _accentCyan, width: 1.5),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Next Episode in ${_upNextSecondsLeft}s',
                                  style: const TextStyle(
                                    color: _accentCyan,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  widget.episodeQueue[_episodeQueueIdx + 1].title,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(width: 14),
                            _OsdChipButton(
                              label: 'Play Now',
                              highlight: true,
                              onPressed: _playNextInQueue,
                            ),
                            const SizedBox(width: 8),
                            _OsdChipButton(
                              label: 'Cancel',
                              onPressed: () {
                                _upNextCountdownTimer?.cancel();
                                setState(() => _upNextSecondsLeft = 0);
                              },
                            ),
                          ],
                        ),
                      ),
                    ),

                  // Non-crashing Error Retry Banner
                  ValueListenableBuilder<String?>(
                    valueListenable: _player.errorMessage,
                    builder: (context, err, _) {
                      if (err == null) return const SizedBox.shrink();
                      return FloxStreamInterruptedModal(
                        errorMessage: err,
                        vlcFocusNode: _errorVlcFocusNode,
                        onOpenInVlc: _openInVlc,
                        onSwitchSource: _openSourcesPicker,
                        onRetry: () {
                          _player.errorMessage.value = null;
                          _player.isBuffering.value = true;
                          if (kIsWeb) {
                            unawaited(() async {
                              await _player.stop(ifOwnerId: _ownerId);
                              if (!mounted) return;
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (!mounted) return;
                                unawaited(
                                  _player.openStream(
                                    rawUrl: _activeUrl,
                                    ownerId: _ownerId,
                                    isLive: _isLiveMode,
                                    headers: _mergedHeaders,
                                    customHeader: widget.customHeader,
                                  ),
                                );
                              });
                            }());
                            return;
                          }
                          unawaited(
                            _player.openStream(
                              rawUrl: _activeUrl,
                              ownerId: _ownerId,
                              isLive: _isLiveMode,
                              headers: _mergedHeaders,
                              customHeader: widget.customHeader,
                            ),
                          );
                        },
                        onClose: _exitPlayer,
                      );
                    },
                  ),

                  // D-pad OSD Controls Overlay
                  if (_showOsd) _buildOsdOverlay(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOsdOverlay() {
    final aspectLabel = switch (_aspectMode) {
      FloxVideoAspectMode.fit => 'Fit',
      FloxVideoAspectMode.fill => 'Fill',
      FloxVideoAspectMode.zoom => 'Zoom',
    };

    return Positioned.fill(
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Top Header Bar
            Container(
              padding: const EdgeInsets.fromLTRB(26, 20, 90, 24),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.black.withValues(alpha: 0.8), Colors.transparent],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
              child: Row(
                children: [
                  FocusTraversalOrder(
                    order: const NumericFocusOrder(0),
                    child: _OsdChipButton(
                      focusNode: _osdBackFocusNode,
                      icon: Icons.arrow_back,
                      label: 'Back',
                      onKeyEvent: (_, event) {
                        if (event is! KeyDownEvent) return KeyEventResult.ignored;
                        _scheduleOsdHide();
                        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                          _osdPlayFocusNode.requestFocus();
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      onPressed: _exitPlayer,
                    ),
                  ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _activeTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      if (_activeSubtitle.isNotEmpty)
                        Text(
                          _activeSubtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12.5,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Bottom Control Bar
          Container(
            padding: const EdgeInsets.fromLTRB(26, 24, 26, 22),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Colors.transparent, Colors.black.withValues(alpha: 0.88)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!_isLiveMode)
                  ValueListenableBuilder<Duration>(
                    valueListenable: _player.position,
                    builder: (context, pos, _) {
                      return ValueListenableBuilder<Duration>(
                        valueListenable: _player.duration,
                        builder: (context, dur, __) {
                          final maxMs =
                              dur.inMilliseconds > 0 ? dur.inMilliseconds : 1;
                          final curMs = pos.inMilliseconds.clamp(0, maxMs);
                          return Row(
                            children: [
                              Text(
                                _formatDuration(pos),
                                style: const TextStyle(
                                    color: Colors.white70, fontSize: 12),
                              ),
                              Expanded(
                                child: Slider(
                                  value: curMs.toDouble(),
                                  max: maxMs.toDouble(),
                                  activeColor: _accentCyan,
                                  inactiveColor: Colors.white24,
                                  onChanged: (v) {
                                    _player.seekTo(
                                        Duration(milliseconds: v.round()));
                                    _scheduleOsdHide();
                                  },
                                ),
                              ),
                              Text(
                                _formatDuration(dur),
                                style: const TextStyle(
                                    color: Colors.white70, fontSize: 12),
                              ),
                            ],
                          );
                        },
                      );
                    },
                  ),
                const SizedBox(height: 6),
                ValueListenableBuilder<bool>(
                  valueListenable: _player.isPlaying,
                  builder: (context, playing, _) => ListenableBuilder(
                    listenable: FloxWatchlistRepository.instance,
                    builder: (context, _) {
                      final showWatchlist =
                          !_isLiveMode && _watchlistId.isNotEmpty;
                      final inWatchlist = showWatchlist &&
                          FloxWatchlistRepository.instance
                              .contains(_watchlistId, _watchlistMediaType);
                      return FloxPlayerBottomControlBar(
                        isLiveMode: _isLiveMode,
                        showLiveZap: _isLiveMode &&
                            (widget.channelQueue.length > 1 ||
                                widget.onChannelZap != null),
                        isSeriesContent: _isSeriesContent,
                        canPrevEpisode: _canPrevEpisode,
                        canNextEpisode: _canNextEpisode,
                        isPlaying: playing,
                        isMuted: _isMuted,
                        showWatchlist: showWatchlist,
                        inWatchlist: inWatchlist,
                        aspectLabel: aspectLabel,
                        playFocusNode: _osdPlayFocusNode,
                        prevFocusNode: _osdPrevFocusNode,
                        nextFocusNode: _osdNextFocusNode,
                        prevEpFocusNode: _osdPrevEpFocusNode,
                        nextEpFocusNode: _osdNextEpFocusNode,
                        muteFocusNode: _osdMuteFocusNode,
                        volDownFocusNode: _osdVolDownFocusNode,
                        volUpFocusNode: _osdVolUpFocusNode,
                        sourcesFocusNode: _osdSourcesFocusNode,
                        watchlistFocusNode: _osdWatchlistFocusNode,
                        audioFocusNode: _osdAudioFocusNode,
                        subFocusNode: _osdSubFocusNode,
                        aspectFocusNode: _osdAspectFocusNode,
                        vlcFocusNode: _osdVlcFocusNode,
                        backFocusNode: _osdBackFocusNode,
                        onInteraction: _scheduleOsdHide,
                        onPlayPause: () {
                          if (playing) {
                            _player.pause();
                          } else {
                            _player.play();
                          }
                          _scheduleOsdHide();
                        },
                        onPrevChannel: () => _zapChannel(-1),
                        onNextChannel: () => _zapChannel(1),
                        onSeekBackward: () {
                          _player.seekTo(_player.position.value -
                              const Duration(seconds: 10));
                          _scheduleOsdHide();
                        },
                        onSeekForward: () {
                          _player.seekTo(_player.position.value +
                              const Duration(seconds: 10));
                          _scheduleOsdHide();
                        },
                        onPrevEpisode: _playPrevInQueue,
                        onNextEpisode: _playNextInQueue,
                        onToggleMute: _toggleMute,
                        onVolumeDown: () => _adjustVolume(-0.1),
                        onVolumeUp: () => _adjustVolume(0.1),
                        onOpenSources: _openSourcesPicker,
                        onToggleWatchlist: _toggleWatchlist,
                        onOpenAudio: _openAudioTrackPicker,
                        onOpenSubtitles: _openSubtitlePicker,
                        onCycleAspect: _cycleAspectMode,
                        onOpenInVlc: _openInVlc,
                      );
                    },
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

class FloxPlayerBottomControlBar extends StatelessWidget {
  final bool isLiveMode;
  final bool showLiveZap;
  final bool isSeriesContent;
  final bool canPrevEpisode;
  final bool canNextEpisode;
  final bool isPlaying;
  final bool isMuted;
  final bool showWatchlist;
  final bool inWatchlist;
  final String aspectLabel;

  final FocusNode playFocusNode;
  final FocusNode prevFocusNode;
  final FocusNode nextFocusNode;
  final FocusNode prevEpFocusNode;
  final FocusNode nextEpFocusNode;
  final FocusNode muteFocusNode;
  final FocusNode volDownFocusNode;
  final FocusNode volUpFocusNode;
  final FocusNode sourcesFocusNode;
  final FocusNode watchlistFocusNode;
  final FocusNode audioFocusNode;
  final FocusNode subFocusNode;
  final FocusNode aspectFocusNode;
  final FocusNode vlcFocusNode;
  final FocusNode backFocusNode;

  final VoidCallback onInteraction;
  final VoidCallback onPlayPause;
  final VoidCallback onPrevChannel;
  final VoidCallback onNextChannel;
  final VoidCallback onSeekBackward;
  final VoidCallback onSeekForward;
  final VoidCallback onPrevEpisode;
  final VoidCallback onNextEpisode;
  final VoidCallback onToggleMute;
  final VoidCallback onVolumeDown;
  final VoidCallback onVolumeUp;
  final VoidCallback onOpenSources;
  final VoidCallback onToggleWatchlist;
  final VoidCallback onOpenAudio;
  final VoidCallback onOpenSubtitles;
  final VoidCallback onCycleAspect;
  final VoidCallback onOpenInVlc;

  const FloxPlayerBottomControlBar({
    super.key,
    required this.isLiveMode,
    required this.showLiveZap,
    required this.isSeriesContent,
    required this.canPrevEpisode,
    required this.canNextEpisode,
    required this.isPlaying,
    required this.isMuted,
    required this.showWatchlist,
    required this.inWatchlist,
    required this.aspectLabel,
    required this.playFocusNode,
    required this.prevFocusNode,
    required this.nextFocusNode,
    required this.prevEpFocusNode,
    required this.nextEpFocusNode,
    required this.muteFocusNode,
    required this.volDownFocusNode,
    required this.volUpFocusNode,
    required this.sourcesFocusNode,
    required this.watchlistFocusNode,
    required this.audioFocusNode,
    required this.subFocusNode,
    required this.aspectFocusNode,
    required this.vlcFocusNode,
    required this.backFocusNode,
    required this.onInteraction,
    required this.onPlayPause,
    required this.onPrevChannel,
    required this.onNextChannel,
    required this.onSeekBackward,
    required this.onSeekForward,
    required this.onPrevEpisode,
    required this.onNextEpisode,
    required this.onToggleMute,
    required this.onVolumeDown,
    required this.onVolumeUp,
    required this.onOpenSources,
    required this.onToggleWatchlist,
    required this.onOpenAudio,
    required this.onOpenSubtitles,
    required this.onCycleAspect,
    required this.onOpenInVlc,
  });

  @override
  Widget build(BuildContext context) {
    final showVodSeek = !isLiveMode;
    final showSeriesEp = isSeriesContent;

    final deckOrder = <FocusNode>[
      playFocusNode,
      if (showLiveZap || showVodSeek) prevFocusNode,
      if (showLiveZap || showVodSeek) nextFocusNode,
      if (showSeriesEp) prevEpFocusNode,
      if (showSeriesEp) nextEpFocusNode,
      muteFocusNode,
      volDownFocusNode,
      volUpFocusNode,
      sourcesFocusNode,
      if (showWatchlist) watchlistFocusNode,
      audioFocusNode,
      subFocusNode,
      aspectFocusNode,
      vlcFocusNode,
    ];

    KeyEventResult handleDeckKey(FocusNode node, KeyEvent event) {
      if (event is! KeyDownEvent) return KeyEventResult.ignored;
      onInteraction();
      final idx = deckOrder.indexOf(node);
      if (idx < 0) return KeyEventResult.ignored;
      final key = event.logicalKey;
      if (key == LogicalKeyboardKey.arrowRight) {
        if (idx + 1 < deckOrder.length && deckOrder[idx + 1].canRequestFocus) {
          deckOrder[idx + 1].requestFocus();
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowLeft) {
        if (idx - 1 >= 0 && deckOrder[idx - 1].canRequestFocus) {
          deckOrder[idx - 1].requestFocus();
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowUp) {
        if (backFocusNode.canRequestFocus) {
          backFocusNode.requestFocus();
        }
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    int orderCounter = 1;
    Widget wrapOrder(Widget child) => FocusTraversalOrder(
          order: NumericFocusOrder((orderCounter++).toDouble()),
          child: child,
        );

    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            wrapOrder(
              _OsdChipButton(
                focusNode: playFocusNode,
                autofocus: true,
                icon: isPlaying ? Icons.pause : Icons.play_arrow,
                label: isPlaying ? 'Pause' : 'Play',
                highlight: true,
                onKeyEvent: (n, ev) => handleDeckKey(n, ev),
                onPressed: onPlayPause,
              ),
            ),
            if (showLiveZap) ...[
              wrapOrder(
                _OsdChipButton(
                  focusNode: prevFocusNode,
                  icon: Icons.skip_previous,
                  label: 'Prev Ch',
                  onKeyEvent: (n, ev) => handleDeckKey(n, ev),
                  onPressed: onPrevChannel,
                ),
              ),
              wrapOrder(
                _OsdChipButton(
                  focusNode: nextFocusNode,
                  icon: Icons.skip_next,
                  label: 'Next Ch',
                  onKeyEvent: (n, ev) => handleDeckKey(n, ev),
                  onPressed: onNextChannel,
                ),
              ),
            ] else if (showVodSeek) ...[
              wrapOrder(
                _OsdChipButton(
                  focusNode: prevFocusNode,
                  icon: Icons.replay_10,
                  label: '-10s',
                  onKeyEvent: (n, ev) => handleDeckKey(n, ev),
                  onPressed: onSeekBackward,
                ),
              ),
              wrapOrder(
                _OsdChipButton(
                  focusNode: nextFocusNode,
                  icon: Icons.forward_10,
                  label: '+10s',
                  onKeyEvent: (n, ev) => handleDeckKey(n, ev),
                  onPressed: onSeekForward,
                ),
              ),
            ],
            if (showSeriesEp) ...[
              wrapOrder(
                _OsdChipButton(
                  focusNode: prevEpFocusNode,
                  icon: Icons.skip_previous_rounded,
                  label: 'Prev Ep',
                  enabled: canPrevEpisode,
                  onKeyEvent: (n, ev) => handleDeckKey(n, ev),
                  onPressed: onPrevEpisode,
                ),
              ),
              wrapOrder(
                _OsdChipButton(
                  focusNode: nextEpFocusNode,
                  icon: Icons.skip_next_rounded,
                  label: 'Next Ep',
                  enabled: canNextEpisode,
                  onKeyEvent: (n, ev) => handleDeckKey(n, ev),
                  onPressed: onNextEpisode,
                ),
              ),
            ],
            wrapOrder(
              _OsdChipButton(
                focusNode: muteFocusNode,
                icon: isMuted ? Icons.volume_off : Icons.volume_up,
                label: isMuted ? 'Unmute' : 'Mute',
                highlight: isMuted,
                onKeyEvent: (n, ev) => handleDeckKey(n, ev),
                onPressed: onToggleMute,
              ),
            ),
            wrapOrder(
              _OsdChipButton(
                focusNode: volDownFocusNode,
                icon: Icons.volume_down,
                label: 'Vol -',
                onKeyEvent: (n, ev) => handleDeckKey(n, ev),
                onPressed: onVolumeDown,
              ),
            ),
            wrapOrder(
              _OsdChipButton(
                focusNode: volUpFocusNode,
                icon: Icons.volume_up_rounded,
                label: 'Vol +',
                onKeyEvent: (n, ev) => handleDeckKey(n, ev),
                onPressed: onVolumeUp,
              ),
            ),
            wrapOrder(
              _OsdChipButton(
                focusNode: sourcesFocusNode,
                icon: Icons.dns_outlined,
                label: 'Sources',
                onKeyEvent: (n, ev) => handleDeckKey(n, ev),
                onPressed: onOpenSources,
              ),
            ),
            if (showWatchlist)
              wrapOrder(
                _OsdChipButton(
                  focusNode: watchlistFocusNode,
                  icon: inWatchlist
                      ? Icons.bookmark_added
                      : Icons.bookmark_add_outlined,
                  label: inWatchlist ? 'In Watchlist' : '+ Watchlist',
                  highlight: inWatchlist,
                  onKeyEvent: (n, ev) => handleDeckKey(n, ev),
                  onPressed: onToggleWatchlist,
                ),
              ),
            wrapOrder(
              _OsdChipButton(
                focusNode: audioFocusNode,
                icon: Icons.audiotrack,
                label: 'Audio',
                onKeyEvent: (n, ev) => handleDeckKey(n, ev),
                onPressed: onOpenAudio,
              ),
            ),
            wrapOrder(
              _OsdChipButton(
                focusNode: subFocusNode,
                icon: Icons.subtitles,
                label: 'Subtitles',
                onKeyEvent: (n, ev) => handleDeckKey(n, ev),
                onPressed: onOpenSubtitles,
              ),
            ),
            wrapOrder(
              _OsdChipButton(
                focusNode: aspectFocusNode,
                icon: Icons.aspect_ratio,
                label: 'Aspect: $aspectLabel',
                onKeyEvent: (n, ev) => handleDeckKey(n, ev),
                onPressed: onCycleAspect,
              ),
            ),
            wrapOrder(
              _OsdChipButton(
                focusNode: vlcFocusNode,
                icon: Icons.open_in_new,
                label: 'Open in VLC',
                highlight: true,
                onKeyEvent: (n, ev) => handleDeckKey(n, ev),
                onPressed: onOpenInVlc,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OsdChipButton extends StatefulWidget {
  final FocusNode? focusNode;
  final bool autofocus;
  final IconData? icon;
  final String label;
  final bool highlight;
  final bool enabled;
  final KeyEventResult Function(FocusNode, KeyEvent)? onKeyEvent;
  final VoidCallback onPressed;

  const _OsdChipButton({
    this.focusNode,
    this.autofocus = false,
    this.icon,
    required this.label,
    this.highlight = false,
    this.enabled = true,
    this.onKeyEvent,
    required this.onPressed,
  });

  @override
  State<_OsdChipButton> createState() => _OsdChipButtonState();
}

class _OsdChipButtonState extends State<_OsdChipButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: widget.enabled ? 1.0 : 0.42,
      child: FloxTvFocusable(
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        onFocusChange: (f) => setState(() => _focused = f),
        onKeyEvent: widget.onKeyEvent,
        onTap: widget.enabled ? widget.onPressed : () {},
        child: AnimatedScale(
        duration: const Duration(milliseconds: 110),
        scale: _focused ? 1.05 : 1.0,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: _focused
                ? const Color(0xFF1A2639)
                : widget.highlight
                    ? const Color(0xFF192434)
                    : const Color(0xEB141923),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _focused ? const Color(0xFF00E5FF) : Colors.white24,
              width: _focused ? 2.5 : 1.5,
            ),
            boxShadow: _focused
                ? [
                    BoxShadow(
                      color: const Color(0xFF00E5FF).withValues(alpha: 0.45),
                      blurRadius: 14,
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(
                  widget.icon,
                  size: 17,
                  color: _focused ? const Color(0xFF00E5FF) : Colors.white,
                ),
                const SizedBox(width: 6),
              ],
              Text(
                widget.label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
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

/// Actionable error recovery modal shown when stream playback fails or stalls.
class FloxStreamInterruptedModal extends StatelessWidget {
  final String errorMessage;
  final bool isWeb;
  final FocusNode? vlcFocusNode;
  final VoidCallback onOpenInVlc;
  final VoidCallback onRetry;
  final VoidCallback onSwitchSource;
  final VoidCallback onClose;

  const FloxStreamInterruptedModal({
    super.key,
    required this.errorMessage,
    this.isWeb = kIsWeb,
    this.vlcFocusNode,
    required this.onOpenInVlc,
    required this.onRetry,
    required this.onSwitchSource,
    required this.onClose,
  });

  static String formatErrorDetails(String raw, {bool isWeb = kIsWeb}) {
    final cleaned = sanitizeFloxDisplayText(raw).trim();
    if (!isWeb) {
      final low = cleaned.toLowerCase();
      if (low.contains('browser playback blocked') || low.contains('cors policy')) {
        return 'Native stream playback error: unsupported codec, expired link, or server timeout. Try Open in VLC / External or Switch Source.';
      }
    }
    return cleaned.isEmpty
        ? 'Stream playback error. Try Open in VLC / External or Switch Source.'
        : cleaned;
  }

  @override
  Widget build(BuildContext context) {
    final displayError = formatErrorDetails(errorMessage, isWeb: isWeb);
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 580),
        margin: const EdgeInsets.symmetric(horizontal: 20),
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: const Color(0xFF111827).withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.redAccent, width: 1.5),
        ),
        child: FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Stream Playback Interrupted',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                displayError,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                runSpacing: 10,
                children: [
                  _OsdChipButton(
                    focusNode: vlcFocusNode,
                    autofocus: true,
                    icon: Icons.open_in_new_rounded,
                    label: 'Open in VLC / External',
                    highlight: true,
                    onPressed: onOpenInVlc,
                  ),
                  _OsdChipButton(
                    icon: Icons.refresh_rounded,
                    label: 'Retry Stream',
                    onPressed: onRetry,
                  ),
                  _OsdChipButton(
                    icon: Icons.swap_horiz_rounded,
                    label: 'Switch Source',
                    onPressed: onSwitchSource,
                  ),
                  _OsdChipButton(
                    icon: Icons.close_rounded,
                    label: 'Close',
                    onPressed: onClose,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
