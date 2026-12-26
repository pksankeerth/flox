import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'flox_platform_io.dart' as flox_io;
import 'flox_typography.dart';
import 'iptv_ingestion.dart';
import 'iptv_service.dart';
import 'media_server_service.dart';
import 'playback_provider_service.dart';
import 'player_screen.dart';
import 'profile_storage.dart';
import 'settings_screen.dart';
import 'tv_focus.dart';

enum _MyMediaSource { all, iptvVod, emby, jellyfin, sillo, webdav }

enum _MyMediaKindFilter { all, movies, series }

enum _MyMediaSort { recentlyAdded, titleAsc, titleDesc, yearDesc, ratingDesc }

class MyMediaItem {
  final String id;
  final String title;
  final String subtitle;
  final String streamUrl;
  final String posterUrl;
  final String mediaKind; // 'movie', 'series', 'folder'
  final bool isFolder;
  final String folderPath;
  final String xtreamBaseUrl;
  final String xtreamUsername;
  final String xtreamPassword;
  final String xtreamSeriesId;
  final String customHeader;
  final String mediaSourceId;
  final String container;
  final String imdbId;
  final String serverBaseUrl;
  final String serverUserId;
  final String accessToken;
  final String sourceTag;

  const MyMediaItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.streamUrl,
    this.posterUrl = '',
    this.mediaKind = 'movie',
    this.isFolder = false,
    this.folderPath = '',
    this.xtreamBaseUrl = '',
    this.xtreamUsername = '',
    this.xtreamPassword = '',
    this.xtreamSeriesId = '',
    this.customHeader = '',
    this.mediaSourceId = '',
    this.container = '',
    this.imdbId = '',
    this.serverBaseUrl = '',
    this.serverUserId = '',
    this.accessToken = '',
    this.sourceTag = '',
  });

  int get extractedYear {
    final m = RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch('$title $subtitle');
    return int.tryParse(m?.group(1) ?? '') ?? 0;
  }

  double get extractedRating {
    final m = RegExp(r'(?:★|⭐|rating[:\s]*)(\d(?:\.\d)?)', caseSensitive: false)
        .firstMatch(subtitle);
    return double.tryParse(m?.group(1) ?? '') ?? 0.0;
  }

  String get extractedGenre {
    final parts = subtitle.split('•').map((s) => s.trim()).toList();
    for (final p in parts.skip(1)) {
      if (p.isEmpty) continue;
      if (RegExp(r'^\d{4}$').hasMatch(p)) continue;
      if (p.toLowerCase() == 'movie' || p.toLowerCase() == 'series') continue;
      return p;
    }
    return '';
  }

  Map<String, dynamic> toCacheJson() => {
        'id': id,
        'title': title,
        'subtitle': subtitle,
        'streamUrl': streamUrl,
        'posterUrl': posterUrl,
        'mediaKind': mediaKind,
        'isFolder': isFolder,
        'folderPath': folderPath,
        'mediaSourceId': mediaSourceId,
        'container': container,
        'imdbId': imdbId,
        'serverBaseUrl': serverBaseUrl,
        'serverUserId': serverUserId,
        'accessToken': accessToken,
        'sourceTag': sourceTag,
      };

  factory MyMediaItem.fromCacheJson(Map<String, dynamic> j) => MyMediaItem(
        id: (j['id'] ?? '').toString(),
        title: (j['title'] ?? '').toString(),
        subtitle: (j['subtitle'] ?? '').toString(),
        streamUrl: (j['streamUrl'] ?? '').toString(),
        posterUrl: (j['posterUrl'] ?? '').toString(),
        mediaKind: (j['mediaKind'] ?? 'movie').toString(),
        isFolder: j['isFolder'] == true,
        folderPath: (j['folderPath'] ?? '').toString(),
        mediaSourceId: (j['mediaSourceId'] ?? '').toString(),
        container: (j['container'] ?? '').toString(),
        imdbId: (j['imdbId'] ?? '').toString(),
        serverBaseUrl: (j['serverBaseUrl'] ?? '').toString(),
        serverUserId: (j['serverUserId'] ?? '').toString(),
        accessToken: (j['accessToken'] ?? '').toString(),
        sourceTag: (j['sourceTag'] ?? '').toString(),
      );
}

class FloxMyMediaScreen extends StatefulWidget {
  final void Function(String title, String streamUrl, String posterUrl)?
      onPlayStream;

  const FloxMyMediaScreen({
    super.key,
    this.onPlayStream,
  });

  @override
  State<FloxMyMediaScreen> createState() => _FloxMyMediaScreenState();
}

class _FloxMyMediaScreenState extends State<FloxMyMediaScreen> {
  static const Color _tvAccent = Color(0xFF00D4FF);
  static const Color _tvFocusFill = Color(0x2400D4FF);
  static const Color _tvBg = Color(0xFF090B10);

  _MyMediaSource _selectedSource = _MyMediaSource.all;
  _MyMediaKindFilter _selectedKind = _MyMediaKindFilter.all;
  _MyMediaSort _selectedSort = _MyMediaSort.recentlyAdded;
  String _searchQuery = '';
  String _selectedGenre = 'All';
  String _selectedYear = 'All';
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode(debugLabel: 'mymedia_search');
  bool _isLoading = false;
  String _statusMessage = '';
  String _currentSubPath = '';
  String _activeFolderTitle = '';
  final List<String> _subPathStack = [];
  final List<String> _subFolderTitleStack = [];
  List<MyMediaItem> _items = [];
  final FocusNode _firstSourceNode =
      FocusNode(debugLabel: 'mymedia_first_source');

  bool _handleMyMediaBack() {
    if (!mounted) return false;
    if (FloxTvBackCoordinator.tryDismissActiveTextInput(context)) {
      return true;
    }
    if (_currentSubPath.isEmpty && _subPathStack.isEmpty) return false;
    final prev = _subPathStack.isNotEmpty ? _subPathStack.removeLast() : '';
    _activeFolderTitle = _subFolderTitleStack.isNotEmpty
        ? _subFolderTitleStack.removeLast()
        : '';
    _loadContent(subPath: prev);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _firstSourceNode.canRequestFocus) {
        _firstSourceNode.requestFocus();
      }
    });
    return true;
  }

  @override
  void initState() {
    super.initState();
    FloxTvBackCoordinator.register(_handleMyMediaBack);
    FloxSettingsStore.syncRevision.addListener(_onSettingsSyncChanged);
    _pickInitialSourceAndLoad();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _firstSourceNode.canRequestFocus) {
        _firstSourceNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    FloxTvBackCoordinator.unregister(_handleMyMediaBack);
    FloxSettingsStore.syncRevision.removeListener(_onSettingsSyncChanged);
    _searchController.dispose();
    _searchFocusNode.dispose();
    _firstSourceNode.dispose();
    super.dispose();
  }

  void _onSettingsSyncChanged() {
    if (!mounted) return;
    setState(() {});
    _loadContent(subPath: _currentSubPath, forceRefresh: false);
  }

  void _pickInitialSourceAndLoad() {
    _selectedSource = _MyMediaSource.all;
    _loadContent(forceRefresh: false);
  }

  ServiceConnectionItem _resolveServerForSource(_MyMediaSource source) {
    final directId = switch (source) {
      _MyMediaSource.all => 'iptv',
      _MyMediaSource.iptvVod => 'iptv',
      _MyMediaSource.emby => 'emby',
      _MyMediaSource.jellyfin => 'jellyfin',
      _MyMediaSource.sillo => 'sillo',
      _MyMediaSource.webdav => 'webdav',
    };
    final direct = FloxSettingsStore.connectionById(directId);
    if (direct.serverUrl.trim().isNotEmpty) {
      return direct;
    }
    if (source == _MyMediaSource.emby || source == _MyMediaSource.jellyfin) {
      final shared = FloxSettingsStore.connectionById('jellyfin_emby_plex');
      if (shared.serverUrl.trim().isNotEmpty) {
        final statusLower = shared.statusText.toLowerCase();
        final explicitlyOther = (source == _MyMediaSource.emby &&
                statusLower.contains('jellyfin') &&
                !statusLower.contains('emby')) ||
            (source == _MyMediaSource.jellyfin &&
                statusLower.contains('emby') &&
                !statusLower.contains('jellyfin'));
        if (!explicitlyOther) {
          return shared;
        }
      }
    }
    return direct;
  }

  String _sourceLabel(_MyMediaSource src) => switch (src) {
        _MyMediaSource.all => 'All',
        _MyMediaSource.iptvVod => 'IPTV VOD',
        _MyMediaSource.emby => 'Emby',
        _MyMediaSource.jellyfin => 'Jellyfin',
        _MyMediaSource.sillo => 'Sillo',
        _MyMediaSource.webdav => 'WebDAV',
      };

  IconData _sourceIcon(_MyMediaSource src) => switch (src) {
        _MyMediaSource.all => Icons.grid_view_rounded,
        _MyMediaSource.iptvVod => Icons.live_tv_rounded,
        _MyMediaSource.emby => Icons.dns_rounded,
        _MyMediaSource.jellyfin => Icons.video_library_rounded,
        _MyMediaSource.sillo => Icons.storage_rounded,
        _MyMediaSource.webdav => Icons.cloud_queue_rounded,
      };

  bool _isSourceConnected(_MyMediaSource src) {
    if (src == _MyMediaSource.all) {
      return _isSourceConnected(_MyMediaSource.iptvVod) ||
          _isSourceConnected(_MyMediaSource.emby) ||
          _isSourceConnected(_MyMediaSource.jellyfin) ||
          _isSourceConnected(_MyMediaSource.sillo) ||
          _isSourceConnected(_MyMediaSource.webdav);
    }
    if (src == _MyMediaSource.iptvVod) {
      return FloxIptvIngestionService.hasConfiguredPlaylist() ||
          FloxIptvIngestionStore.entries.isNotEmpty;
    }
    final srv = _resolveServerForSource(src);
    return srv.serverUrl.trim().isNotEmpty &&
        (srv.isConnected ||
            srv.apiKey.trim().isNotEmpty ||
            srv.username.trim().isNotEmpty);
  }

  String _diskCacheFileFor(String sourceKind) =>
      'flox_mymedia_cache_${FloxProfileStorage.activeProfileId}_$sourceKind.json';

  Future<void> _saveDiskCache(String sourceKind, List<MyMediaItem> items) async {
    try {
      final payload = jsonEncode(items.map((e) => e.toCacheJson()).toList());
      await flox_io.writePersistentAppConfigFile(
        _diskCacheFileFor(sourceKind),
        payload,
      );
    } catch (_) {}
  }

  Future<List<MyMediaItem>> _readDiskCache(String sourceKind) async {
    try {
      final raw = await flox_io.readPersistentAppConfigFile(
        _diskCacheFileFor(sourceKind),
      );
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => MyMediaItem.fromCacheJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  String _cleanBaseUrl(String raw) =>
      FloxIptvIngestionService.normalizeServerBase(raw);

  Future<void> _loadContent({
    String subPath = '',
    bool forceRefresh = false,
  }) async {
    setState(() {
      _isLoading = true;
      _statusMessage = '';
      _currentSubPath = subPath;
      if (subPath.isEmpty) {
        _items = [];
      }
    });

    try {
      switch (_selectedSource) {
        case _MyMediaSource.all:
          await _loadAllCachedSources(forceRefresh: forceRefresh);
          break;
        case _MyMediaSource.iptvVod:
          await _loadIptvVodItems(forceRefresh: forceRefresh);
          break;
        case _MyMediaSource.emby:
        case _MyMediaSource.jellyfin:
          final srv = _resolveServerForSource(_selectedSource);
          final base = _cleanBaseUrl(srv.serverUrl);
          if (!_isSourceConnected(_selectedSource) || base.isEmpty) {
            setState(() => _items = []);
            break;
          }
          await _fetchJellyfinOrEmbyItems(
            srv,
            base,
            parentId: subPath,
            forceRefresh: forceRefresh,
          );
          break;
        case _MyMediaSource.sillo:
        case _MyMediaSource.webdav:
          final srv = _resolveServerForSource(_selectedSource);
          final base = _cleanBaseUrl(srv.serverUrl);
          if (!_isSourceConnected(_selectedSource) || base.isEmpty) {
            setState(() => _items = []);
            break;
          }
          await _fetchWebDavOrSilloItems(
            srv,
            base,
            subPath: subPath,
            forceRefresh: forceRefresh,
          );
          break;
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _items = [];
        _statusMessage = 'Could not load ${_sourceLabel(_selectedSource)}: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _loadAllCachedSources({bool forceRefresh = false}) async {
    final combined = <MyMediaItem>[];

    // 1. IPTV VOD (cache-first; only re-syncs if user pressed Refresh)
    if (forceRefresh && FloxIptvIngestionService.hasConfiguredPlaylist()) {
      await FloxIptvIngestionService.syncAllConfiguredProviders(force: true);
    }
    combined.addAll(
      FloxIptvIngestionStore.entries
          .where((e) => e.mediaKind == 'movie' || e.mediaKind == 'series')
          .map(
            (e) => MyMediaItem(
              id: e.id,
              title: e.name,
              subtitle:
                  '${e.mediaKind == 'series' ? 'Series' : 'Movie'} • ${e.group}',
              streamUrl: e.streamUrl,
              posterUrl: e.backdropUrl,
              mediaKind: e.mediaKind,
              isFolder: e.mediaKind == 'series',
              folderPath: e.id,
              xtreamBaseUrl: e.xtreamBaseUrl,
              xtreamUsername: e.xtreamUsername,
              xtreamPassword: e.xtreamPassword,
              xtreamSeriesId: e.xtreamSeriesId,
              customHeader: e.customHeader,
              sourceTag: 'IPTV VOD',
            ),
          ),
    );

    // 2. Emby, Jellyfin, Sillo, WebDAV (strictly from local SQLite / filesDir cache unless Refresh pressed)
    for (final entry in const [
      (_MyMediaSource.emby, 'emby', 'Emby'),
      (_MyMediaSource.jellyfin, 'jellyfin', 'Jellyfin'),
      (_MyMediaSource.sillo, 'silo', 'Sillo'),
      (_MyMediaSource.webdav, 'webdav', 'WebDAV'),
    ]) {
      if (!_isSourceConnected(entry.$1)) continue;
      if (forceRefresh) {
        final srv = _resolveServerForSource(entry.$1);
        if (entry.$1 == _MyMediaSource.emby ||
            entry.$1 == _MyMediaSource.jellyfin) {
          await FloxMediaServerService.instance.syncEmbyOrJellyfinFullLibrary(
            sourceKind: entry.$2,
            server: srv,
            sourceLabel: entry.$3,
          );
        } else {
          await FloxMediaServerService.instance.syncWebDavOrSiloFullLibrary(
            sourceKind: entry.$2,
            server: srv,
            sourceLabel: entry.$3,
          );
        }
      }
      final rows = await FloxIptvDatabase.instance.queryMyMediaItems(
        sourceKind: entry.$2,
        limit: 25000,
      );
      if (rows.isNotEmpty) {
        final mapped = rows
            .map((r) => _recordToMyMediaItem(
                  FloxMediaServerItemRecord.fromSqlRow(r),
                  sourceTag: entry.$3,
                ))
            .toList();
        combined.addAll(mapped);
        if (forceRefresh) {
          await _saveDiskCache(entry.$2, mapped);
        }
      } else {
        final diskItems = await _readDiskCache(entry.$2);
        combined.addAll(diskItems);
      }
    }

    if (!mounted) return;
    setState(() {
      _items = combined;
      if (combined.isEmpty) {
        _statusMessage =
            'No cached media items yet. Press Refresh to sync connected servers.';
      }
    });
  }

  Future<void> _loadIptvVodItems({bool forceRefresh = false}) async {
    if (forceRefresh && FloxIptvIngestionService.hasConfiguredPlaylist()) {
      await FloxIptvIngestionService.syncAllConfiguredProviders(force: true);
    }

    final vodItems = FloxIptvIngestionStore.entries
        .where((e) => e.mediaKind == 'movie' || e.mediaKind == 'series')
        .map(
          (e) => MyMediaItem(
            id: e.id,
            title: e.name,
            subtitle:
                '${e.mediaKind == 'series' ? 'Series' : 'Movie'} • ${e.group}',
            streamUrl: e.streamUrl,
            posterUrl: e.backdropUrl,
            mediaKind: e.mediaKind,
            isFolder: e.mediaKind == 'series',
            folderPath: e.id,
            xtreamBaseUrl: e.xtreamBaseUrl,
            xtreamUsername: e.xtreamUsername,
            xtreamPassword: e.xtreamPassword,
            xtreamSeriesId: e.xtreamSeriesId,
            customHeader: e.customHeader,
            sourceTag: 'IPTV VOD',
          ),
        )
        .toList();

    if (!mounted) return;
    setState(() {
      _items = vodItems;
      if (vodItems.isEmpty) {
        _statusMessage = FloxIptvIngestionStore.lastError.isNotEmpty
            ? 'IPTV VOD sync issue: ${FloxIptvIngestionStore.lastError}'
            : 'No cached IPTV VOD items yet. Press Refresh to sync your IPTV playlist.';
      }
    });
  }

  MyMediaItem _recordToMyMediaItem(
    FloxMediaServerItemRecord r, {
    String sourceTag = '',
  }) {
    return MyMediaItem(
      id: r.folderPath.isNotEmpty ? r.folderPath : r.id,
      title: r.name,
      subtitle: r.subtitle,
      streamUrl: r.streamUrl,
      posterUrl: r.posterUrl,
      mediaKind: r.mediaKind,
      isFolder: r.isFolder,
      folderPath: r.folderPath,
      mediaSourceId: r.mediaSourceId,
      container: r.container,
      imdbId: r.imdbId,
      serverBaseUrl: r.serverUrl,
      serverUserId: r.serverUserId,
      accessToken: r.accessToken,
      sourceTag: sourceTag.isNotEmpty ? sourceTag : _sourceLabel(_selectedSource),
    );
  }

  Future<void> _fetchJellyfinOrEmbyItems(
    ServiceConnectionItem server,
    String baseUrl, {
    String parentId = '',
    bool forceRefresh = false,
  }) async {
    final sourceKind =
        _selectedSource == _MyMediaSource.jellyfin ? 'jellyfin' : 'emby';
    final sourceLabel = _sourceLabel(_selectedSource);
    final svc = FloxMediaServerService.instance;

    // On-demand drill-down for Seasons / Episodes inside a Series
    if (parentId.isNotEmpty) {
      final children = await svc.fetchEmbyOrJellyfinChildren(
        sourceKind: sourceKind,
        server: server,
        baseUrl: baseUrl,
        parentId: parentId,
        sourceLabel: sourceLabel,
      );
      if (!mounted) return;
      setState(() {
        _items = children
            .map((r) => _recordToMyMediaItem(r, sourceTag: sourceLabel))
            .toList();
        if (_items.isEmpty) {
          _statusMessage = 'No episodes or folders found inside this item.';
        }
      });
      return;
    }

    // 1. Cache-first: read local SQLite or filesDir disk cache immediately
    if (!forceRefresh) {
      final cachedRows = await FloxIptvDatabase.instance.queryMyMediaItems(
        sourceKind: sourceKind,
        limit: 25000,
      );
      List<MyMediaItem> cachedItems = cachedRows
          .map((r) => _recordToMyMediaItem(
                FloxMediaServerItemRecord.fromSqlRow(r),
                sourceTag: sourceLabel,
              ))
          .toList();
      if (cachedItems.isEmpty) {
        cachedItems = await _readDiskCache(sourceKind);
      }
      if (!mounted) return;
      setState(() {
        _items = cachedItems;
        if (_items.isEmpty) {
          _statusMessage =
              'No cached $sourceLabel catalog yet. Press Refresh to sync.';
        }
      });
      return;
    }

    // 2. Explicit Refresh / initial connect: paginate all /Views and persist to SQLite + filesDir
    await svc.syncEmbyOrJellyfinFullLibrary(
      sourceKind: sourceKind,
      server: server,
      sourceLabel: sourceLabel,
      onChunkFlushed: () async {
        if (!mounted ||
            (_selectedSource != _MyMediaSource.emby &&
                _selectedSource != _MyMediaSource.jellyfin)) {
          return;
        }
        final chunkRows = await FloxIptvDatabase.instance.queryMyMediaItems(
          sourceKind: sourceKind,
          limit: 25000,
        );
        if (!mounted) return;
        setState(() {
          _items = chunkRows
              .map((r) => _recordToMyMediaItem(
                    FloxMediaServerItemRecord.fromSqlRow(r),
                    sourceTag: sourceLabel,
                  ))
              .toList();
        });
      },
    );
    final freshRows = await FloxIptvDatabase.instance.queryMyMediaItems(
      sourceKind: sourceKind,
      limit: 25000,
    );
    final freshItems = freshRows
        .map((r) => _recordToMyMediaItem(
              FloxMediaServerItemRecord.fromSqlRow(r),
              sourceTag: sourceLabel,
            ))
        .toList();
    await _saveDiskCache(sourceKind, freshItems);
    if (!mounted) return;
    setState(() {
      _items = freshItems;
      if (_items.isEmpty) {
        _statusMessage = 'No Movies or Series found on $sourceLabel.';
      }
    });
  }

  Future<void> _fetchWebDavOrSilloItems(
    ServiceConnectionItem server,
    String baseUrl, {
    String subPath = '',
    bool forceRefresh = false,
  }) async {
    final sourceKind = _selectedSource == _MyMediaSource.sillo ? 'silo' : 'webdav';
    final sourceLabel = _sourceLabel(_selectedSource);
    final svc = FloxMediaServerService.instance;

    if (subPath.isEmpty) {
      if (!forceRefresh) {
        final cachedRows = await FloxIptvDatabase.instance.queryMyMediaItems(
          sourceKind: sourceKind,
          limit: 25000,
        );
        List<MyMediaItem> cachedItems = cachedRows
            .map((r) => _recordToMyMediaItem(
                  FloxMediaServerItemRecord.fromSqlRow(r),
                  sourceTag: sourceLabel,
                ))
            .toList();
        if (cachedItems.isEmpty) {
          cachedItems = await _readDiskCache(sourceKind);
        }
        if (!mounted) return;
        setState(() {
          _items = cachedItems;
          if (_items.isEmpty) {
            _statusMessage =
                'No cached $sourceLabel catalog yet. Press Refresh to sync.';
          }
        });
        return;
      }

      await svc.syncWebDavOrSiloFullLibrary(
        sourceKind: sourceKind,
        server: server,
        sourceLabel: sourceLabel,
      );
      final freshRows = await FloxIptvDatabase.instance.queryMyMediaItems(
        sourceKind: sourceKind,
        limit: 25000,
      );
      final freshItems = freshRows
          .map((r) => _recordToMyMediaItem(
                FloxMediaServerItemRecord.fromSqlRow(r),
                sourceTag: sourceLabel,
              ))
          .toList();
      await _saveDiskCache(sourceKind, freshItems);
      if (!mounted) return;
      setState(() {
        _items = freshItems;
        if (_items.isEmpty) {
          _statusMessage = 'No media files found on $sourceLabel.';
        }
      });
      return;
    }

    final targetUrl = subPath.startsWith('http') ? subPath : '$baseUrl/$subPath';
    final headers = <String, String>{
      'Depth': '1',
      'Accept': '*/*',
      if (!kIsWeb)
        'User-Agent':
            FloxIptvIngestionService.buildRequestHeaders()['User-Agent'] ??
                FloxIptvIngestionService.defaultStreamUserAgent,
    };
    if (server.username.trim().isNotEmpty) {
      final creds = base64Encode(
        utf8.encode('${server.username.trim()}:${server.password.trim()}'),
      );
      headers['Authorization'] = 'Basic $creds';
    } else if (server.apiKey.trim().isNotEmpty) {
      headers['Authorization'] =
          'Bearer ${FloxIptvIngestionService.stripBearerPrefix(server.apiKey)}';
    }

    final req = http.Request(
      'PROPFIND',
      kIsWeb
          ? FloxIptvIngestionService.proxiedUri(targetUrl)
          : Uri.parse(targetUrl),
    );
    req.headers.addAll(headers);
    final client = FloxIptvIngestionService.createClient(
      connectionTimeout: const Duration(seconds: 10),
    );
    final http.StreamedResponse streamed;
    final String body;
    try {
      streamed = await client.send(req).timeout(const Duration(seconds: 12));
      body = await streamed.stream.bytesToString();
    } finally {
      client.close();
    }
    if (streamed.statusCode != 207 && streamed.statusCode != 200) {
      throw Exception('HTTP ${streamed.statusCode}');
    }
    final hrefMatches = RegExp(
      r'<[^:>]*:?href[^>]*>([^<]+)</[^:>]*:?href>',
      caseSensitive: false,
    ).allMatches(body);
    final parsedUri = Uri.parse(targetUrl);
    final parsed = <MyMediaItem>[];
    final seen = <String>{};
    for (final m in hrefMatches) {
      final rawHref = Uri.decodeFull((m.group(1) ?? '').trim());
      if (rawHref.isEmpty ||
          rawHref == parsedUri.path ||
          '$rawHref/' == parsedUri.path) {
        continue;
      }
      final resolved = parsedUri.resolve(rawHref).toString();
      if (!seen.add(resolved)) continue;
      final isDir = rawHref.endsWith('/');
      final segments = Uri.parse(resolved)
          .pathSegments
          .where((s) => s.isNotEmpty)
          .toList();
      final displayName = segments.isNotEmpty ? segments.last : rawHref;
      final lower = displayName.toLowerCase();
      final isVideo = lower.endsWith('.mp4') ||
          lower.endsWith('.mkv') ||
          lower.endsWith('.avi') ||
          lower.endsWith('.mov') ||
          lower.endsWith('.m3u8') ||
          lower.endsWith('.ts') ||
          lower.endsWith('.webm');
      if (!isDir && !isVideo) continue;
      final lowerPath = resolved.toLowerCase();
      final looksSeries = lowerPath.contains('/tv') ||
          lowerPath.contains('/series') ||
          lowerPath.contains('/shows') ||
          RegExp(r's\d{1,2}e\d{1,2}', caseSensitive: false).hasMatch(lower) ||
          (isDir && (lower.contains('season') || lower.contains('series')));
      final kind = looksSeries ? 'series' : 'movie';
      parsed.add(
        MyMediaItem(
          id: resolved.hashCode.toString(),
          title: displayName,
          subtitle: isDir
              ? 'Folder (${kind == 'series' ? 'Series' : 'Movies'}) • $sourceLabel'
              : '${kind == 'series' ? 'Series Episode' : 'Movie File'} • $sourceLabel',
          streamUrl: resolved,
          mediaKind: kind,
          isFolder: isDir,
          folderPath: resolved,
        ),
      );
    }
    if (!mounted) return;
    setState(() {
      _items = parsed;
      if (parsed.isEmpty) {
        _statusMessage = 'No media folders or video files found at $targetUrl';
      }
    });
  }

  Future<void> _openConnectServerDialog() async {
    _MyMediaSource selectedSource = _selectedSource == _MyMediaSource.iptvVod
        ? _MyMediaSource.emby
        : _selectedSource;
    final existing = _resolveServerForSource(selectedSource);

    final urlCtrl = TextEditingController(text: existing.serverUrl);
    final userCtrl = TextEditingController(text: existing.username);
    final passCtrl = TextEditingController(text: existing.password);
    final tokenCtrl = TextEditingController(text: existing.apiKey);

    final typeFocus = FocusNode(debugLabel: 'mm_srv_type');
    final urlFocus = FocusNode(debugLabel: 'mm_srv_url');
    final userFocus = FocusNode(debugLabel: 'mm_srv_user');
    final passFocus = FocusNode(debugLabel: 'mm_srv_pass');
    final tokenFocus = FocusNode(debugLabel: 'mm_srv_token');
    final cancelFocus = FocusNode(debugLabel: 'mm_srv_cancel');
    final saveFocus = FocusNode(debugLabel: 'mm_srv_save');

    await showFloxDialogWithFocusRestore<void>(
      context: context,
      builder: (ctx) => PopScope(
        canPop: true,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (node, event) {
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
          child: StatefulBuilder(
            builder: (context, setDlgState) => AlertDialog(
              backgroundColor: const Color(0xFF131824),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: _tvAccent),
              ),
              title: const Text(
                'Connect Personal Media Server',
                style: TextStyle(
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
                      FloxTvFocusable(
                        focusNode: typeFocus,
                        autofocus: true,
                        borderRadius: BorderRadius.circular(10),
                        onTap: () async {
                          final picked =
                              await showFloxTvPickerModal<_MyMediaSource>(
                            context: context,
                            title: 'Select Server Type',
                            currentValue: selectedSource,
                            returnFocusNode: urlFocus,
                            options: const [
                              FloxTvOption(
                                value: _MyMediaSource.emby,
                                label: 'Emby Server',
                              ),
                              FloxTvOption(
                                value: _MyMediaSource.jellyfin,
                                label: 'Jellyfin Server',
                              ),
                              FloxTvOption(
                                value: _MyMediaSource.sillo,
                                label: 'Sillo Storage',
                              ),
                              FloxTvOption(
                                value: _MyMediaSource.webdav,
                                label: 'WebDAV Storage',
                              ),
                            ],
                          );
                          if (picked != null) {
                            final nextSrv = _resolveServerForSource(picked);
                            setDlgState(() {
                              selectedSource = picked;
                              urlCtrl.text = nextSrv.serverUrl;
                              userCtrl.text = nextSrv.username;
                              passCtrl.text = nextSrv.password;
                              tokenCtrl.text = nextSrv.apiKey;
                            });
                          }
                        },
                        builder: (c, f) => Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: f ? _tvFocusFill : _tvBg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: f ? _tvAccent : Colors.white24,
                            ),
                          ),
                          child: Row(
                            children: [
                              Text(
                                'Server Type: ${_sourceLabel(selectedSource)}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: FloxTypography.bodyTitleSize,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const Spacer(),
                              const Icon(
                                Icons.keyboard_arrow_down_rounded,
                                color: Colors.white70,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      FloxTvDialogTextField(
                        controller: urlCtrl,
                        focusNode: urlFocus,
                        prevFocusNode: typeFocus,
                        nextFocusNode: userFocus,
                        labelText: 'Server Address (HTTP/HTTPS, port, sslip.io)',
                        hintText: 'https://192-168-1-50.sslip.io:8920',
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
                              nextFocusNode: tokenFocus,
                              obscureText: true,
                              labelText: 'Password',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      FloxTvDialogTextField(
                        controller: tokenCtrl,
                        focusNode: tokenFocus,
                        prevFocusNode: passFocus,
                        nextFocusNode: saveFocus,
                        textInputAction: TextInputAction.done,
                        labelText: 'API Key / Access Token (optional)',
                        hintText: 'Paste server token if required',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: FloxTypography.bodyTitleSize,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                FloxTvFocusable(
                  focusNode: cancelFocus,
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => Navigator.pop(ctx),
                  builder: (c, f) => Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: f ? _tvFocusFill : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: f ? _tvAccent : Colors.white12,
                      ),
                    ),
                    child: Text(
                      'Cancel',
                      style: TextStyle(
                        color: f ? _tvAccent : Colors.white70,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                FloxTvFocusable(
                  focusNode: saveFocus,
                  borderRadius: BorderRadius.circular(8),
                  onTap: () async {
                    final rawSrv = urlCtrl.text.trim();
                    if (rawSrv.isEmpty) return;
                    final srv =
                        FloxIptvIngestionService.normalizeServerBase(rawSrv);
                    final connId = switch (selectedSource) {
                      _MyMediaSource.emby => 'emby',
                      _MyMediaSource.jellyfin => 'jellyfin',
                      _MyMediaSource.sillo => 'sillo',
                      _ => 'webdav',
                    };
                    final conn = FloxSettingsStore.connectionById(connId);
                    conn.serverUrl = srv;
                    conn.username = userCtrl.text.trim();
                    conn.password = passCtrl.text.trim();
                    conn.apiKey = tokenCtrl.text.trim();
                    conn.isConnected = true;
                    conn.statusText =
                        'Connected (${_sourceLabel(selectedSource)})';
                    await FloxProfileStorage.saveConnections();
                    FloxSettingsStore.notifySyncChanged();
                    if (!ctx.mounted) return;
                    Navigator.pop(ctx);
                    _subPathStack.clear();
                    setState(() => _selectedSource = selectedSource);
                    _loadContent(forceRefresh: true);
                  },
                  builder: (c, f) => Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: f ? Colors.white : _tvAccent,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: f ? Colors.white : _tvAccent,
                        width: f ? 2.0 : 1.0,
                      ),
                    ),
                    child: const Text(
                      'Save & Connect',
                      style: TextStyle(
                        color: _tvBg,
                        fontWeight: FontWeight.w800,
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
    urlCtrl.dispose();
    userCtrl.dispose();
    passCtrl.dispose();
    tokenCtrl.dispose();
    typeFocus.dispose();
    urlFocus.dispose();
    userFocus.dispose();
    passFocus.dispose();
    tokenFocus.dispose();
    cancelFocus.dispose();
    saveFocus.dispose();
  }

  void _playDirectStream(
    String title,
    String streamUrl,
    String posterUrl, {
    String mediaType = 'movie',
    String? providerLabel,
    Map<String, String>? httpHeaders,
    String? fallbackStreamUrl,
    Map<String, String>? fallbackHttpHeaders,
    String imdbId = '',
    List<String> externalSubtitles = const [],
  }) {
    if (streamUrl.trim().isEmpty) return;
    if (widget.onPlayStream != null &&
        (httpHeaders == null || httpHeaders.isEmpty) &&
        providerLabel == null &&
        fallbackStreamUrl == null) {
      widget.onPlayStream!(title, streamUrl, posterUrl);
      return;
    }
    final subLabel = providerLabel != null && providerLabel.isNotEmpty
        ? '$providerLabel • Direct Stream'
        : '${_sourceLabel(_selectedSource)} • Direct Stream';
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxPlayerScreen(
          title: title,
          subtitle: subLabel,
          streamUrl: streamUrl,
          mediaId: imdbId.isNotEmpty ? imdbId : 'mymedia_${title.hashCode}',
          imdbId: imdbId,
          mediaType: mediaType,
          httpHeaders: httpHeaders ?? const {},
          fallbackStreamUrl: fallbackStreamUrl,
          fallbackHttpHeaders: fallbackHttpHeaders ?? const {},
          externalSubtitles: externalSubtitles,
        ),
      ),
    );
  }

  Map<String, String>? _authHeadersForSelectedSource() {
    if (_selectedSource == _MyMediaSource.iptvVod) return null;
    final server = _resolveServerForSource(_selectedSource);
    final ua = FloxIptvIngestionService.buildRequestHeaders()['User-Agent'] ??
        FloxIptvIngestionService.defaultStreamUserAgent;
    if (_selectedSource == _MyMediaSource.emby ||
        _selectedSource == _MyMediaSource.jellyfin) {
      final token = server.apiKey.trim();
      return {
        'User-Agent': ua,
        'X-Emby-Authorization':
            'MediaBrowser Client="FLOX", Device="FireTV", DeviceId="flox-tv", Version="1.0.0"${token.isNotEmpty ? ', Token="$token"' : ''}',
        if (token.isNotEmpty) 'X-Emby-Token': token,
        if (token.isNotEmpty) 'X-MediaBrowser-Token': token,
      };
    }
    if (server.username.trim().isNotEmpty) {
      final creds = base64Encode(
        utf8.encode('${server.username.trim()}:${server.password.trim()}'),
      );
      return {
        'User-Agent': ua,
        'Authorization': 'Basic $creds',
      };
    }
    if (server.apiKey.trim().isNotEmpty) {
      return {
        'User-Agent': ua,
        'Authorization':
            'Bearer ${FloxIptvIngestionService.stripBearerPrefix(server.apiKey)}',
      };
    }
    return {'User-Agent': ua};
  }

  Future<void> _openMoreSourcesPickerForItem({
    required String title,
    required String mediaKind,
    String posterUrl = '',
    String imdbId = '',
    int? season,
    int? episode,
  }) async {
    final chosen =
        await FloxPlaybackProviderService.showUnifiedMultiSourcePicker(
      context,
      title: title,
      mediaType: mediaKind,
      imdbId: imdbId.isNotEmpty ? imdbId : null,
      season: season,
      episode: episode,
    );
    if (chosen != null && mounted) {
      _playDirectStream(
        title,
        chosen.url,
        posterUrl,
        mediaType: mediaKind == 'series' ? 'series' : 'movie',
        providerLabel: chosen.providerLabel,
        httpHeaders: chosen.headers,
        imdbId: imdbId,
        externalSubtitles: chosen.subtitles,
      );
    }
  }

  Future<void> _showPersonalMediaItemActions(MyMediaItem item) async {
    final action = await showFloxDialogWithFocusRestore<String>(
      context: context,
      barrierDismissible: true,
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
          child: Center(
            child: Material(
              color: Colors.transparent,
              child: FocusTraversalGroup(
                policy: OrderedTraversalPolicy(),
                child: Container(
                  width: 470,
                  padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
                  decoration: BoxDecoration(
                    color: const Color(0xFF131824),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: _tvAccent.withValues(alpha: 0.45),
                      width: 1.4,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: FloxTypography.sectionHeaderSize,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${_sourceLabel(_selectedSource)} • ${item.subtitle}',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.62),
                          fontSize: FloxTypography.bodyTitleSize,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: _TvFocusButton(
                              autofocus: true,
                              primary: true,
                              icon: Icons.play_arrow_rounded,
                              label: 'Play Direct',
                              onTap: () => Navigator.pop(ctx, 'play'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _TvFocusButton(
                              icon: Icons.layers_rounded,
                              label: 'More Sources (Addons / Debrid)',
                              onTap: () => Navigator.pop(ctx, 'more'),
                            ),
                          ),
                        ],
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
    if (!mounted || action == null) return;
    if (action == 'more') {
      await _openMoreSourcesPickerForItem(
        title: item.title,
        mediaKind: item.mediaKind,
        posterUrl: item.posterUrl,
        imdbId: item.imdbId,
      );
      return;
    }
    await _playWithDirectVerificationAndDebridFallback(
      title: item.title,
      mediaKind: item.mediaKind,
      directUrl: item.streamUrl,
      posterUrl: item.posterUrl,
      item: item,
    );
  }

  Future<void> _playWithDirectVerificationAndDebridFallback({
    required String title,
    required String mediaKind,
    required String directUrl,
    String posterUrl = '',
    int? season,
    int? episode,
    MyMediaItem? item,
  }) async {
    var candidateUrl = directUrl.trim();
    String? fallbackHlsUrl;
    var sourceHeaders = _authHeadersForSelectedSource();
    final playerMediaType = mediaKind == 'series' ? 'series' : 'movie';

    if ((_selectedSource == _MyMediaSource.emby ||
            _selectedSource == _MyMediaSource.jellyfin) &&
        item != null &&
        item.id.isNotEmpty) {
      final server = _resolveServerForSource(_selectedSource);
      final effectiveBase = item.serverBaseUrl.isNotEmpty
          ? item.serverBaseUrl
          : FloxIptvIngestionService.normalizeServerBase(server.serverUrl);
      final token = item.accessToken.isNotEmpty
          ? item.accessToken
          : server.apiKey.trim();
      final pb = await FloxPlaybackProviderService.resolveEmbyJellyfinPlayback(
        serverUrl: effectiveBase,
        accessToken: token,
        itemId: item.id,
        userId: item.serverUserId,
        initialMediaSourceId: item.mediaSourceId,
        initialContainer: item.container,
      );
      if (pb.directUrl.isNotEmpty) {
        candidateUrl = pb.directUrl;
        fallbackHlsUrl = pb.hlsFallbackUrl;
        sourceHeaders = pb.headers;
      }
    }

    if (candidateUrl.isNotEmpty) {
      final verified = await FloxPlaybackProviderService.verifyDirectPlayableUrl(
        candidateUrl,
        extraHeaders: sourceHeaders,
      );
      if (!mounted) return;
      if (verified) {
        _playDirectStream(
          title,
          candidateUrl,
          posterUrl,
          mediaType: playerMediaType,
          httpHeaders: sourceHeaders,
          fallbackStreamUrl: fallbackHlsUrl,
          fallbackHttpHeaders: sourceHeaders,
          imdbId: item?.imdbId ?? '',
        );
        return;
      }
      if (fallbackHlsUrl != null && fallbackHlsUrl.isNotEmpty) {
        final hlsOk =
            await FloxPlaybackProviderService.verifyDirectPlayableUrl(
          fallbackHlsUrl,
          extraHeaders: sourceHeaders,
        );
        if (!mounted) return;
        if (hlsOk) {
          _playDirectStream(
            title,
            fallbackHlsUrl,
            posterUrl,
            mediaType: playerMediaType,
            providerLabel: '${_sourceLabel(_selectedSource)} HLS',
            httpHeaders: sourceHeaders,
            imdbId: item?.imdbId ?? '',
          );
          return;
        }
      }
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          backgroundColor: _tvFocusFill,
          duration: const Duration(seconds: 2),
          content: Text(
            'Primary stream failed on ${_sourceLabel(_selectedSource)} — opening Addons / Debrid sources.',
          ),
        ),
      );

    await _openMoreSourcesPickerForItem(
      title: title,
      mediaKind: mediaKind,
      posterUrl: posterUrl,
      imdbId: item?.imdbId ?? '',
      season: season,
      episode: episode,
    );
  }

  Future<void> _handleItemActivate(MyMediaItem item) async {
    final isIptvItem = _selectedSource == _MyMediaSource.iptvVod ||
        item.sourceTag == 'IPTV VOD' ||
        item.xtreamSeriesId.isNotEmpty;
    if (isIptvItem &&
        item.mediaKind == 'series' &&
        (item.xtreamSeriesId.isNotEmpty || item.id.contains('-series-'))) {
      await _openXtreamSeriesEpisodes(item);
      return;
    }
    if (item.isFolder && !isIptvItem) {
      _subPathStack.add(_currentSubPath);
      _subFolderTitleStack.add(_activeFolderTitle);
      _activeFolderTitle = item.title;
      await _loadContent(subPath: item.folderPath);
      if (!mounted) return;
      if (_items.isEmpty && !isIptvItem) {
        await _playWithDirectVerificationAndDebridFallback(
          title: item.title,
          mediaKind: item.mediaKind,
          directUrl: item.streamUrl,
          posterUrl: item.posterUrl,
          item: item,
        );
      }
      return;
    }
    if (!isIptvItem && !item.isFolder) {
      await _showPersonalMediaItemActions(item);
      return;
    }
    await _playWithDirectVerificationAndDebridFallback(
      title: item.title,
      mediaKind: item.mediaKind,
      directUrl: item.streamUrl,
      posterUrl: item.posterUrl,
      item: item,
    );
  }

  Future<void> _openXtreamSeriesEpisodes(MyMediaItem seriesItem) async {
    final seriesId = seriesItem.xtreamSeriesId.isNotEmpty
        ? seriesItem.xtreamSeriesId
        : seriesItem.id.split('-series-').last;

    String baseRaw = seriesItem.xtreamBaseUrl.trim();
    String user = seriesItem.xtreamUsername.trim();
    String pass = seriesItem.xtreamPassword.trim();
    String customHeader = seriesItem.customHeader;

    if (baseRaw.isEmpty || user.isEmpty) {
      for (final s in FloxSettingsStore.iptvSources) {
        if (!s.isEnabled) continue;
        if (s.loginType == IptvSourceLoginType.xtreamLogin &&
            s.serverOrUrl.trim().isNotEmpty &&
            s.username.trim().isNotEmpty) {
          baseRaw = s.serverOrUrl.trim();
          user = s.username.trim();
          pass = s.password.trim();
          customHeader = s.customHeader;
          break;
        }
        final extracted =
            FloxIptvIngestionService.extractXtreamCredentials(s.serverOrUrl);
        if (extracted != null) {
          baseRaw = extracted.baseUrl;
          user = extracted.username;
          pass = extracted.password;
          customHeader = s.customHeader;
          break;
        }
      }
    }

    if (baseRaw.isEmpty || user.isEmpty) {
      final iptvConn = FloxSettingsStore.connectionById('iptv');
      final extracted = FloxIptvIngestionService.extractXtreamCredentials(
        iptvConn.serverUrl,
      );
      if (extracted != null) {
        baseRaw = extracted.baseUrl;
        user = extracted.username;
        pass = extracted.password;
      } else {
        baseRaw = iptvConn.serverUrl.trim();
        user = iptvConn.username.trim();
        pass = iptvConn.password.trim();
      }
    }

    if (baseRaw.isEmpty || user.isEmpty || seriesId.isEmpty) {
      _playDirectStream(
        seriesItem.title,
        seriesItem.streamUrl,
        seriesItem.posterUrl,
      );
      return;
    }

    final base = FloxIptvIngestionService.normalizeServerBase(baseRaw);
    final pathUser = Uri.encodeComponent(user);
    final pathPass = Uri.encodeComponent(pass);

    final Map<String, List<FloxTvOption<String>>> episodesBySeason = {};
    try {
      final url =
          '$base/player_api.php?username=${Uri.encodeQueryComponent(user)}&password=${Uri.encodeQueryComponent(pass)}&action=get_series_info&series_id=${Uri.encodeQueryComponent(seriesId)}';
      final res = await FloxIptvIngestionService.resilientGet(
        url,
        customHeader: customHeader,
        timeout: const Duration(seconds: 20),
      );
      if (res.statusCode == 200) {
        final dec =
            jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
        if (dec is Map && dec['episodes'] is Map) {
          final epsMap = dec['episodes'] as Map;
          for (final seasonEntry in epsMap.entries) {
            final epList = seasonEntry.value;
            if (epList is! List) continue;
            final seasonKey = seasonEntry.key.toString();
            final seasonOptions = <FloxTvOption<String>>[];
            for (final ep in epList) {
              if (ep is! Map) continue;
              final eid = (ep['id'] ?? '').toString();
              if (eid.isEmpty) continue;
              final extRaw =
                  (ep['container_extension'] ?? 'mp4').toString().trim();
              final ext = extRaw.isEmpty ? 'mp4' : extRaw;
              final epNum = (ep['episode_num'] ?? '').toString();
              final epTitle = (ep['title'] ?? 'Episode $epNum').toString();
              seasonOptions.add(
                FloxTvOption(
                  value: '$base/series/$pathUser/$pathPass/$eid.$ext',
                  label: 'S${seasonKey.padLeft(2, '0')}E${epNum.padLeft(2, '0')} • $epTitle',
                ),
              );
            }
            if (seasonOptions.isNotEmpty) {
              episodesBySeason[seasonKey] = seasonOptions;
            }
          }
        }
      }
    } catch (_) {}

    if (!mounted) return;
    if (episodesBySeason.isEmpty) {
      _playDirectStream(
        seriesItem.title,
        seriesItem.streamUrl,
        seriesItem.posterUrl,
      );
      return;
    }

    final sortedSeasons = episodesBySeason.keys.toList()
      ..sort(
        (a, b) => (int.tryParse(a) ?? 999).compareTo(int.tryParse(b) ?? 999),
      );

    String selectedSeasonKey = sortedSeasons.first;
    if (sortedSeasons.length > 1) {
      final pickedSeason = await showFloxTvPickerModal<String>(
        context: context,
        title: '${seriesItem.title} • Seasons',
        currentValue: selectedSeasonKey,
        options: [
          for (final sKey in sortedSeasons)
            FloxTvOption(
              value: sKey,
              label: 'Season $sKey',
              subtitle:
                  '${episodesBySeason[sKey]!.length} episode${episodesBySeason[sKey]!.length == 1 ? '' : 's'}',
            ),
        ],
      );
      if (pickedSeason == null || !mounted) return;
      selectedSeasonKey = pickedSeason;
    }

    final episodes = episodesBySeason[selectedSeasonKey] ?? const [];
    if (episodes.isEmpty) return;

    final chosenUrl = await showFloxTvPickerModal<String>(
      context: context,
      title: '${seriesItem.title} • Season $selectedSeasonKey',
      currentValue: episodes.first.value,
      options: episodes,
    );
    if (chosenUrl != null && mounted) {
      final matched = episodes.firstWhere((e) => e.value == chosenUrl);
      final epNumMatch = RegExp(r'S(\d+)E(\d+)', caseSensitive: false)
          .firstMatch(matched.label);
      final epNum = int.tryParse(epNumMatch?.group(2) ?? '');
      final sNum = int.tryParse(selectedSeasonKey);
      await _playWithDirectVerificationAndDebridFallback(
        title: '${seriesItem.title} (${matched.label})',
        mediaKind: 'series',
        directUrl: chosenUrl,
        posterUrl: seriesItem.posterUrl,
        season: sNum,
        episode: epNum,
      );
    }
  }

  String _sortLabel(_MyMediaSort sort) => switch (sort) {
        _MyMediaSort.recentlyAdded => 'Recently Added',
        _MyMediaSort.titleAsc => 'Title A–Z',
        _MyMediaSort.titleDesc => 'Title Z–A',
        _MyMediaSort.yearDesc => 'Year (Newest)',
        _MyMediaSort.ratingDesc => 'Rating',
      };

  Future<void> _pickGenreFilter(List<String> genres) async {
    final chosen = await showFloxTvPickerModal<String>(
      context: context,
      title: 'Filter by Genre / Category',
      currentValue: _selectedGenre,
      options: [
        const FloxTvOption(value: 'All', label: 'All Genres'),
        for (final g in genres) FloxTvOption(value: g, label: g),
      ],
    );
    if (chosen != null && mounted) {
      setState(() => _selectedGenre = chosen);
    }
  }

  Future<void> _pickYearFilter(List<String> years) async {
    final chosen = await showFloxTvPickerModal<String>(
      context: context,
      title: 'Filter by Release Year',
      currentValue: _selectedYear,
      options: [
        const FloxTvOption(value: 'All', label: 'All Years'),
        for (final y in years) FloxTvOption(value: y, label: y),
      ],
    );
    if (chosen != null && mounted) {
      setState(() => _selectedYear = chosen);
    }
  }

  Future<void> _pickSortMode() async {
    final chosen = await showFloxTvPickerModal<_MyMediaSort>(
      context: context,
      title: 'Sort My Media',
      currentValue: _selectedSort,
      options: [
        for (final s in _MyMediaSort.values)
          FloxTvOption(value: s, label: _sortLabel(s)),
      ],
    );
    if (chosen != null && mounted) {
      setState(() => _selectedSort = chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final moviesCount = _items.where((i) => i.mediaKind == 'movie').length;
    final seriesCount = _items.where((i) => i.mediaKind == 'series').length;

    final availableGenres = _items
        .map((i) => i.extractedGenre)
        .where((g) => g.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    final availableYears = _items
        .map((i) => i.extractedYear)
        .where((y) => y >= 1950)
        .map((y) => '$y')
        .toSet()
        .toList()
      ..sort((a, b) => b.compareTo(a));

    final queryLower = _searchQuery.trim().toLowerCase();
    final visibleItems = _items.where((i) {
      switch (_selectedKind) {
        case _MyMediaKindFilter.all:
          break;
        case _MyMediaKindFilter.movies:
          if (i.mediaKind != 'movie') return false;
          break;
        case _MyMediaKindFilter.series:
          if (i.mediaKind != 'series') return false;
          break;
      }
      if (queryLower.isNotEmpty &&
          !i.title.toLowerCase().contains(queryLower) &&
          !i.subtitle.toLowerCase().contains(queryLower)) {
        return false;
      }
      if (_selectedGenre != 'All' &&
          i.extractedGenre.toLowerCase() != _selectedGenre.toLowerCase()) {
        return false;
      }
      if (_selectedYear != 'All' && '${i.extractedYear}' != _selectedYear) {
        return false;
      }
      return true;
    }).toList();

    switch (_selectedSort) {
      case _MyMediaSort.recentlyAdded:
        break;
      case _MyMediaSort.titleAsc:
        visibleItems.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
        break;
      case _MyMediaSort.titleDesc:
        visibleItems.sort(
          (a, b) => b.title.toLowerCase().compareTo(a.title.toLowerCase()),
        );
        break;
      case _MyMediaSort.yearDesc:
        visibleItems.sort((a, b) => b.extractedYear.compareTo(a.extractedYear));
        break;
      case _MyMediaSort.ratingDesc:
        visibleItems.sort(
          (a, b) => b.extractedRating.compareTo(a.extractedRating),
        );
        break;
    }

    final sourceConnected = _isSourceConnected(_selectedSource);

    return Focus(
      canRequestFocus: false,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            isTvBackKey(event.logicalKey) &&
            _handleMyMediaBack()) {
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Scaffold(
        backgroundColor: _tvBg,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 66, 28, 14),
            child: FocusTraversalGroup(
              policy: OrderedTraversalPolicy(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Row 1: Compact Single-Line Header Toolbar
                  Row(
                    children: [
                      const Icon(
                        Icons.video_library_rounded,
                        color: _tvAccent,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'My Media',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: FloxTypography.sectionHeaderSize,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (int i = 0;
                                  i < _MyMediaSource.values.length;
                                  i++) ...[
                                Builder(
                                  builder: (context) {
                                    final src = _MyMediaSource.values[i];
                                    final connected = _isSourceConnected(src);
                                    return _CompactMediaPill(
                                      focusNode: i == 0 ? _firstSourceNode : null,
                                      autofocus: i == 0,
                                      icon: _sourceIcon(src),
                                      label: _sourceLabel(src),
                                      selected: _selectedSource == src,
                                      dotColor: connected
                                          ? const Color(0xFF34D399)
                                          : null,
                                      onTap: () {
                                        _subPathStack.clear();
                                        setState(() {
                                          _selectedSource = src;
                                          _selectedGenre = 'All';
                                          _selectedYear = 'All';
                                        });
                                        _loadContent(forceRefresh: false);
                                      },
                                    );
                                  },
                                ),
                                const SizedBox(width: 6),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (_currentSubPath.isNotEmpty) ...[
                        _CompactMediaPill(
                          icon: Icons.arrow_upward_rounded,
                          label: 'Up',
                          onTap: () {
                            final prev = _subPathStack.isNotEmpty
                                ? _subPathStack.removeLast()
                                : '';
                            _activeFolderTitle =
                                _subFolderTitleStack.isNotEmpty
                                    ? _subFolderTitleStack.removeLast()
                                    : '';
                            _loadContent(subPath: prev);
                          },
                        ),
                        const SizedBox(width: 6),
                      ],
                      _CompactMediaPill(
                        icon: Icons.refresh_rounded,
                        label: '',
                        tooltip: 'Refresh Catalog',
                        onTap: () => _loadContent(
                          subPath: _currentSubPath,
                          forceRefresh: true,
                        ),
                      ),
                      const SizedBox(width: 6),
                      _CompactMediaPill(
                        icon: Icons.add_rounded,
                        label: 'Connect Server',
                        primary: true,
                        onTap: _openConnectServerDialog,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // Row 2: Compact Discovery / Search Filter & Sort Bar
                  Row(
                    children: [
                      SizedBox(
                        width: 210,
                        height: 34,
                        child: TextField(
                          controller: _searchController,
                          focusNode: _searchFocusNode,
                          onChanged: (v) => setState(() => _searchQuery = v),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: FloxTypography.subtitleSize,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Search library...',
                            hintStyle: const TextStyle(
                              color: Colors.white38,
                              fontSize: FloxTypography.subtitleSize,
                            ),
                            prefixIcon: const Icon(
                              Icons.search_rounded,
                              size: 16,
                              color: _tvAccent,
                            ),
                            suffixIcon: _searchQuery.isNotEmpty
                                ? IconButton(
                                    padding: EdgeInsets.zero,
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      size: 15,
                                      color: Colors.white54,
                                    ),
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() => _searchQuery = '');
                                    },
                                  )
                                : null,
                            filled: true,
                            fillColor: const Color(0xEB141923),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(9),
                              borderSide:
                                  const BorderSide(color: Colors.white24),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(9),
                              borderSide: const BorderSide(
                                color: _tvAccent,
                                width: 1.8,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              _CompactMediaPill(
                                icon: Icons.apps_rounded,
                                label: 'All (${_items.length})',
                                selected:
                                    _selectedKind == _MyMediaKindFilter.all,
                                onTap: () => setState(
                                  () => _selectedKind = _MyMediaKindFilter.all,
                                ),
                              ),
                              const SizedBox(width: 6),
                              _CompactMediaPill(
                                icon: Icons.movie_outlined,
                                label: 'Movies ($moviesCount)',
                                selected:
                                    _selectedKind == _MyMediaKindFilter.movies,
                                onTap: () => setState(
                                  () =>
                                      _selectedKind = _MyMediaKindFilter.movies,
                                ),
                              ),
                              const SizedBox(width: 6),
                              _CompactMediaPill(
                                icon: Icons.tv_rounded,
                                label: 'Series ($seriesCount)',
                                selected:
                                    _selectedKind == _MyMediaKindFilter.series,
                                onTap: () => setState(
                                  () =>
                                      _selectedKind = _MyMediaKindFilter.series,
                                ),
                              ),
                              const SizedBox(width: 8),
                              _CompactMediaPill(
                                icon: Icons.category_outlined,
                                label: _selectedGenre == 'All'
                                    ? 'Genre'
                                    : _selectedGenre,
                                selected: _selectedGenre != 'All',
                                onTap: () => _pickGenreFilter(availableGenres),
                              ),
                              const SizedBox(width: 6),
                              _CompactMediaPill(
                                icon: Icons.calendar_today_rounded,
                                label: _selectedYear == 'All'
                                    ? 'Year'
                                    : _selectedYear,
                                selected: _selectedYear != 'All',
                                onTap: () => _pickYearFilter(availableYears),
                              ),
                              const SizedBox(width: 6),
                              _CompactMediaPill(
                                icon: Icons.sort_rounded,
                                label: _sortLabel(_selectedSort),
                                selected: _selectedSort !=
                                    _MyMediaSort.recentlyAdded,
                                onTap: _pickSortMode,
                              ),
                            ],
                          ),
                        ),
                      ),
                      ValueListenableBuilder<String>(
                        valueListenable:
                            FloxMediaServerService.instance.syncProgressText,
                        builder: (context, progText, _) {
                          if (progText.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xEB141923),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFF00E5FF)
                                      .withValues(alpha: 0.45),
                                ),
                              ),
                              child: Text(
                                progText,
                                style: const TextStyle(
                                  color: Color(0xFF00E5FF),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_isLoading)
                    const LinearProgressIndicator(
                      color: _tvAccent,
                      backgroundColor: Colors.white10,
                    ),
                  Expanded(
                    child: !sourceConnected
                        ? Center(
                            child: Container(
                              constraints: const BoxConstraints(maxWidth: 460),
                              padding: const EdgeInsets.all(24),
                              decoration: BoxDecoration(
                                color: const Color(0xFF111520),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: _tvAccent.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.video_library_rounded,
                                    color: _tvAccent,
                                    size: 32,
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    'No ${_sourceLabel(_selectedSource)} connected',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: FloxTypography.sectionHeaderSize,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    _selectedSource == _MyMediaSource.iptvVod
                                        ? 'Sync an IPTV playlist in Settings or Live TV to browse Movies & Series here.'
                                        : 'Connect your ${_sourceLabel(_selectedSource)} server directly on Fire TV or via Cloud Sync.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.6),
                                      fontSize: FloxTypography.bodyTitleSize,
                                    ),
                                  ),
                                  if (_selectedSource !=
                                      _MyMediaSource.iptvVod) ...[
                                    const SizedBox(height: 16),
                                    _CompactMediaPill(
                                      icon: Icons.add_rounded,
                                      label: 'Connect Server Now',
                                      primary: true,
                                      onTap: _openConnectServerDialog,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          )
                        : visibleItems.isEmpty
                            ? Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _statusMessage.isNotEmpty
                                          ? _statusMessage
                                          : 'No matching items in ${_sourceLabel(_selectedSource)}.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Colors.white
                                            .withValues(alpha: 0.65),
                                        fontSize: FloxTypography.bodyTitleSize,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    _CompactMediaPill(
                                      icon: Icons.refresh_rounded,
                                      label: 'Refresh Catalog',
                                      primary: true,
                                      onTap: () => _loadContent(
                                        subPath: _currentSubPath,
                                        forceRefresh: true,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : GridView.builder(
                                clipBehavior: Clip.none,
                                padding: const EdgeInsets.all(6),
                                gridDelegate:
                                    const SliverGridDelegateWithMaxCrossAxisExtent(
                                  maxCrossAxisExtent: 168,
                                  childAspectRatio: 0.56,
                                  crossAxisSpacing: 14,
                                  mainAxisSpacing: 14,
                                ),
                                itemCount: visibleItems.length,
                                itemBuilder: (context, index) {
                                  final item = visibleItems[index];
                                  return _MyMediaCard(
                                    item: item,
                                    onTap: () => _handleItemActivate(item),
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
    );
  }
}

class _MyMediaCard extends StatelessWidget {
  final MyMediaItem item;
  final VoidCallback onTap;

  const _MyMediaCard({
    required this.item,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF38BDF8);
    const focusFill = Color(0xFF162032);
    final year = item.extractedYear;
    final badgeText = item.sourceTag.isNotEmpty
        ? item.sourceTag
        : (item.mediaKind == 'series' ? 'SERIES' : 'MOVIE');

    return FloxTvFocusable(
      borderRadius: BorderRadius.circular(12),
      scaleOnFocus: 1.05,
      onTap: onTap,
      builder: (context, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 70),
        decoration: BoxDecoration(
          color: focused ? focusFill : const Color(0xFF111520),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: focused ? accent : Colors.white.withValues(alpha: 0.1),
            width: focused ? 2.2 : 1.0,
          ),
          boxShadow: focused
              ? [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.35),
                    blurRadius: 14,
                  ),
                ]
              : null,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 2 / 3,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  item.posterUrl.isNotEmpty
                      ? Image.network(
                          item.posterUrl,
                          fit: BoxFit.cover,
                          alignment: Alignment.topCenter,
                          filterQuality: FilterQuality.medium,
                          errorBuilder: (context, error, stackTrace) =>
                              Container(
                            color: const Color(0xFF141A29),
                            child: Center(
                              child: Icon(
                                item.isFolder
                                    ? Icons.folder_rounded
                                    : Icons.movie_rounded,
                                color: accent,
                                size: 32,
                              ),
                            ),
                          ),
                        )
                      : Container(
                          color: const Color(0xFF141A29),
                          child: Center(
                            child: Icon(
                              item.isFolder
                                  ? Icons.folder_rounded
                                  : Icons.play_circle_outline_rounded,
                              color: accent,
                              size: 32,
                            ),
                          ),
                        ),
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xD9090B10),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        badgeText,
                        style: const TextStyle(
                          color: accent,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  if (year >= 1950)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xD9090B10),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          '$year',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: FloxTypography.subtitleSize,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactMediaPill extends StatelessWidget {
  final FocusNode? focusNode;
  final IconData icon;
  final String label;
  final String? tooltip;
  final VoidCallback onTap;
  final bool primary;
  final bool selected;
  final bool autofocus;
  final Color? dotColor;

  const _CompactMediaPill({
    this.focusNode,
    required this.icon,
    required this.label,
    this.tooltip,
    required this.onTap,
    this.primary = false,
    this.selected = false,
    this.autofocus = false,
    this.dotColor,
  });

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF38BDF8);
    const darkText = Color(0xFF0A111F);

    final pill = FloxTvFocusable(
      focusNode: focusNode,
      autofocus: autofocus,
      scaleOnFocus: 1.04,
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      builder: (context, focused) {
        final isBrightBg = primary || selected;
        final bg = primary
            ? accent
            : (selected
                ? accent
                : (focused
                    ? const Color(0xFF1A2639)
                    : const Color(0xEB141923)));
        final fg = isBrightBg ? darkText : Colors.white;
        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: label.isEmpty ? 9 : 10,
            vertical: 6,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: focused
                  ? Colors.white
                  : (isBrightBg ? accent : Colors.white24),
              width: focused ? 2.2 : 1.1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: fg),
              if (label.isNotEmpty) ...[
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    color: fg,
                    fontSize: FloxTypography.subtitleSize,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
              if (dotColor != null) ...[
                const SizedBox(width: 5),
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: isBrightBg ? darkText : dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );

    if (tooltip != null && tooltip!.isNotEmpty) {
      return Tooltip(message: tooltip!, child: pill);
    }
    return pill;
  }
}

class _TvFocusButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary;
  final bool autofocus;

  const _TvFocusButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF00E5FF);
    const focusFill = Color(0xFF1A2639);
    const bg = Color(0xFF090B10);

    return FloxTvFocusable(
      autofocus: autofocus,
      scaleOnFocus: 1.05,
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      builder: (context, focused) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: primary
                ? accent
                : (focused ? focusFill : const Color(0xEB141923)),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: focused
                  ? accent
                  : primary
                      ? accent.withValues(alpha: 0.75)
                      : Colors.white24,
              width: focused ? 2.5 : 1.5,
            ),
            boxShadow: focused
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.45),
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: primary ? bg : (focused ? accent : Colors.white),
              ),
              const SizedBox(width: 9),
              Text(
                label,
                style: TextStyle(
                  color: primary ? bg : Colors.white,
                  fontSize: FloxTypography.bodyTitleSize,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
