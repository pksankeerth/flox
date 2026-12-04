import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'flox_typography.dart';
import 'iptv_ingestion.dart';
import 'playback_provider_service.dart';
import 'player_screen.dart';
import 'profile_storage.dart';
import 'settings_screen.dart';
import 'tv_focus.dart';

enum _MyMediaSource { iptvVod, emby, jellyfin, sillo, webdav }

enum _MyMediaKindFilter { all, movies, series }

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
  });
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
  static const Color _tvAccent = Color(0xFF38BDF8);
  static const Color _tvFocusFill = Color(0xFF162032);
  static const Color _tvBg = Color(0xFF090B10);

  _MyMediaSource _selectedSource = _MyMediaSource.iptvVod;
  _MyMediaKindFilter _selectedKind = _MyMediaKindFilter.all;
  bool _isLoading = false;
  String _statusMessage = '';
  String _currentSubPath = '';
  String _activeFolderTitle = '';
  String _activeFolderKind = 'movie';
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
    _firstSourceNode.dispose();
    super.dispose();
  }

  void _onSettingsSyncChanged() {
    if (!mounted) return;
    setState(() {});
    _loadContent(subPath: _currentSubPath);
  }

  void _pickInitialSourceAndLoad() {
    if (FloxIptvIngestionService.hasConfiguredPlaylist() ||
        FloxIptvIngestionStore.entries.isNotEmpty) {
      _selectedSource = _MyMediaSource.iptvVod;
    } else if (_isSourceConnected(_MyMediaSource.emby)) {
      _selectedSource = _MyMediaSource.emby;
    } else if (_isSourceConnected(_MyMediaSource.jellyfin)) {
      _selectedSource = _MyMediaSource.jellyfin;
    } else if (_isSourceConnected(_MyMediaSource.sillo)) {
      _selectedSource = _MyMediaSource.sillo;
    } else if (_isSourceConnected(_MyMediaSource.webdav)) {
      _selectedSource = _MyMediaSource.webdav;
    }
    _loadContent();
  }

  ServiceConnectionItem _resolveServerForSource(_MyMediaSource source) {
    final directId = switch (source) {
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
        _MyMediaSource.iptvVod => 'IPTV VOD',
        _MyMediaSource.emby => 'Emby',
        _MyMediaSource.jellyfin => 'Jellyfin',
        _MyMediaSource.sillo => 'Sillo',
        _MyMediaSource.webdav => 'WebDAV',
      };

  IconData _sourceIcon(_MyMediaSource src) => switch (src) {
        _MyMediaSource.iptvVod => Icons.live_tv_rounded,
        _MyMediaSource.emby => Icons.dns_rounded,
        _MyMediaSource.jellyfin => Icons.video_library_rounded,
        _MyMediaSource.sillo => Icons.storage_rounded,
        _MyMediaSource.webdav => Icons.cloud_queue_rounded,
      };

  bool _isSourceConnected(_MyMediaSource src) {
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
    });

    try {
      switch (_selectedSource) {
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
          await _fetchJellyfinOrEmbyItems(srv, base, parentId: subPath);
          break;
        case _MyMediaSource.sillo:
        case _MyMediaSource.webdav:
          final srv = _resolveServerForSource(_selectedSource);
          final base = _cleanBaseUrl(srv.serverUrl);
          if (!_isSourceConnected(_selectedSource) || base.isEmpty) {
            setState(() => _items = []);
            break;
          }
          await _fetchWebDavOrSilloItems(srv, base, subPath: subPath);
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

  Future<void> _loadIptvVodItems({bool forceRefresh = false}) async {
    if ((forceRefresh || FloxIptvIngestionStore.entries.isEmpty) &&
        FloxIptvIngestionService.hasConfiguredPlaylist()) {
      await FloxIptvIngestionService.syncAllConfiguredProviders(
        force: forceRefresh,
      );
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
          ),
        )
        .toList();

    if (!mounted) return;
    setState(() {
      _items = vodItems;
      if (vodItems.isEmpty) {
        _statusMessage = FloxIptvIngestionStore.lastError.isNotEmpty
            ? 'IPTV VOD sync issue: ${FloxIptvIngestionStore.lastError}'
            : 'No IPTV VOD Movies or Series ingested yet. Sync an IPTV playlist with VOD support.';
      }
    });
  }

  Future<void> _fetchJellyfinOrEmbyItems(
    ServiceConnectionItem server,
    String baseUrl, {
    String parentId = '',
  }) async {
    String effectiveBase = baseUrl;
    String token = server.apiKey.trim();
    String userId = '';

    final streamUa =
        FloxIptvIngestionService.buildRequestHeaders()['User-Agent'] ??
            FloxIptvIngestionService.defaultStreamUserAgent;
    Map<String, String> buildHeaders(String activeToken) => <String, String>{
          'User-Agent': streamUa,
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'X-Emby-Authorization':
              'MediaBrowser Client="FLOX", Device="FireTV", DeviceId="flox-tv", Version="1.0.0"${activeToken.isNotEmpty ? ', Token="$activeToken"' : ''}',
          if (activeToken.isNotEmpty) 'X-Emby-Token': activeToken,
          if (activeToken.isNotEmpty) 'X-MediaBrowser-Token': activeToken,
        };

    var headers = buildHeaders(token);

    if (token.isEmpty && server.username.trim().isNotEmpty) {
      Future<http.Response> attemptAuth(String root) =>
          FloxIptvIngestionService.resilientPost(
            '$root/Users/AuthenticateByName',
            headers: headers,
            body: jsonEncode({
              'Username': server.username.trim(),
              'Pw': server.password.trim(),
            }),
            timeout: const Duration(seconds: 10),
          );

      var authRes = await attemptAuth(effectiveBase);
      if (authRes.statusCode == 404 && !effectiveBase.endsWith('/emby')) {
        final embySub = '$effectiveBase/emby';
        final retry = await attemptAuth(embySub);
        if (retry.statusCode != 404) {
          authRes = retry;
          effectiveBase = embySub;
        }
      }

      if (authRes.statusCode == 200) {
        final authData =
            jsonDecode(utf8.decode(authRes.bodyBytes, allowMalformed: true))
                as Map<String, dynamic>;
        token = (authData['AccessToken'] ?? '').toString();
        final userMap = authData['User'];
        if (userMap is Map) {
          userId = (userMap['Id'] ?? '').toString();
        }
        if (token.isNotEmpty) {
          server.apiKey = token;
          server.isConnected = true;
          headers = buildHeaders(token);
          await FloxProfileStorage.saveConnections();
        }
      } else {
        throw Exception(
          'Authentication failed (HTTP ${authRes.statusCode})',
        );
      }
    }

    if (userId.isEmpty && token.isNotEmpty) {
      Future<http.Response> attemptUsers(String root) =>
          FloxIptvIngestionService.resilientGet(
            '$root/Users?api_key=${Uri.encodeQueryComponent(token)}',
            extraHeaders: headers,
            timeout: const Duration(seconds: 9),
          );

      try {
        var usersRes = await attemptUsers(effectiveBase);
        if (usersRes.statusCode == 404 && !effectiveBase.endsWith('/emby')) {
          final embySub = '$effectiveBase/emby';
          final retry = await attemptUsers(embySub);
          if (retry.statusCode != 404) {
            usersRes = retry;
            effectiveBase = embySub;
          }
        }
        if (usersRes.statusCode == 200) {
          final users =
              jsonDecode(utf8.decode(usersRes.bodyBytes, allowMalformed: true));
          if (users is List && users.isNotEmpty) {
            Map? chosen;
            for (final u in users) {
              if (u is Map && u['Policy']?['IsDisabled'] != true) {
                chosen = u;
                break;
              }
            }
            chosen ??= users.first is Map ? users.first as Map : null;
            if (chosen != null) {
              userId = (chosen['Id'] ?? '').toString();
            }
          }
        }
      } catch (_) {}
    }

    final includeTypes = switch (_selectedKind) {
      _MyMediaKindFilter.movies => 'Movie',
      _MyMediaKindFilter.series => 'Series',
      _MyMediaKindFilter.all => 'Movie,Series',
    };

    final queryParams = <String, String>{
      if (token.isNotEmpty) 'api_key': token,
      'Recursive': parentId.isEmpty ? 'true' : 'false',
      if (parentId.isEmpty) 'IncludeItemTypes': includeTypes,
      'Fields':
          'Overview,PrimaryImageAspectRatio,MediaSources,ProductionYear,ProviderIds',
      'SortBy': 'SortName',
      'SortOrder': 'Ascending',
      'Limit': '250',
      if (parentId.isNotEmpty) 'ParentId': parentId,
    };

    final endpoint = userId.isNotEmpty
        ? '$effectiveBase/Users/$userId/Items'
        : '$effectiveBase/Items';

    final uri = Uri.parse(endpoint).replace(queryParameters: queryParams);
    final res = await FloxIptvIngestionService.resilientGet(
      uri.toString(),
      extraHeaders: headers,
      timeout: const Duration(seconds: 14),
    );

    if (res.statusCode != 200) {
      throw Exception('HTTP ${res.statusCode}');
    }

    final decoded =
        jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true))
            as Map<String, dynamic>;
    final rawItems = (decoded['Items'] as List?) ?? [];
    final parsed = <MyMediaItem>[];

    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final id = (raw['Id'] ?? '').toString();
      final name = (raw['Name'] ?? 'Untitled').toString();
      final type = (raw['Type'] ?? '').toString();
      final lowerType = type.toLowerCase();
      final isSeries = lowerType == 'series';
      final isFolder = raw['IsFolder'] == true ||
          isSeries ||
          lowerType == 'collectionfolder' ||
          lowerType == 'folder' ||
          lowerType == 'season';
      final mediaKind =
          (isSeries || lowerType == 'season' || lowerType == 'episode')
              ? 'series'
              : 'movie';

      final mediaSources = raw['MediaSources'];
      String mediaSourceId = '';
      String container = '';
      if (mediaSources is List &&
          mediaSources.isNotEmpty &&
          mediaSources.first is Map) {
        final ms0 = mediaSources.first as Map;
        mediaSourceId = (ms0['Id'] ?? '').toString();
        container = (ms0['Container'] ?? '')
            .toString()
            .split(',')
            .first
            .trim()
            .toLowerCase();
      }
      final imdbId = (raw['ProviderIds'] is Map
              ? (raw['ProviderIds']['Imdb'] ?? '')
              : '')
          .toString()
          .trim();

      final posterUrl = id.isNotEmpty
          ? '$effectiveBase/Items/$id/Images/Primary?maxWidth=420${token.isNotEmpty ? '&api_key=${Uri.encodeQueryComponent(token)}' : ''}'
          : '';
      final extPart = container.isNotEmpty ? '.$container' : '';
      final streamUrl = id.isNotEmpty
          ? '$effectiveBase/Videos/$id/stream$extPart?Static=true${mediaSourceId.isNotEmpty ? '&mediaSourceId=${Uri.encodeQueryComponent(mediaSourceId)}' : ''}&deviceId=flox-tv${token.isNotEmpty ? '&api_key=${Uri.encodeQueryComponent(token)}' : ''}'
          : '';

      final subtitlePrefix = isSeries
          ? 'Series'
          : (lowerType == 'season'
              ? 'Season'
              : (lowerType == 'episode'
                  ? 'S${raw['ParentIndexNumber'] ?? '?'}E${raw['IndexNumber'] ?? '?'}'
                  : (type.isEmpty ? 'Movie' : type)));
      final yearOrSource =
          (raw['ProductionYear'] ?? _sourceLabel(_selectedSource)).toString();

      parsed.add(
        MyMediaItem(
          id: id,
          title: name,
          subtitle: '$subtitlePrefix • $yearOrSource',
          streamUrl: streamUrl,
          posterUrl: posterUrl,
          mediaKind: mediaKind,
          isFolder: isFolder,
          folderPath: id,
          mediaSourceId: mediaSourceId,
          container: container,
          imdbId: imdbId,
          serverBaseUrl: effectiveBase,
          serverUserId: userId,
          accessToken: token,
        ),
      );
    }

    if (!mounted) return;
    setState(() {
      _items = parsed;
      if (parsed.isEmpty) {
        _statusMessage =
            'No Movies or Series found on ${_sourceLabel(_selectedSource)}.';
      }
    });
  }

  Future<void> _fetchWebDavOrSilloItems(
    ServiceConnectionItem server,
    String baseUrl, {
    String subPath = '',
  }) async {
    final targetUrl = subPath.isEmpty
        ? '$baseUrl/'
        : (subPath.startsWith('http') ? subPath : '$baseUrl/$subPath');

    final headers = <String, String>{
      'Depth': '1',
      'Accept': '*/*',
      'User-Agent': FloxIptvIngestionService.buildRequestHeaders()['User-Agent'] ??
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

    final req = http.Request('PROPFIND', Uri.parse(targetUrl));
    req.headers.addAll(headers);
    final client = FloxIptvIngestionService.createClient(
      connectionTimeout: const Duration(seconds: 10),
    );
    final http.StreamedResponse streamed;
    final String body;
    try {
      streamed = await client.send(req).timeout(const Duration(seconds: 10));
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
              ? 'Folder (${kind == 'series' ? 'Series' : 'Movies'}) • ${_sourceLabel(_selectedSource)}'
              : '${kind == 'series' ? 'Series Episode' : 'Movie File'} • ${_sourceLabel(_selectedSource)}',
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
                    _loadContent();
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
    if (_selectedSource == _MyMediaSource.iptvVod &&
        item.mediaKind == 'series' &&
        (item.xtreamSeriesId.isNotEmpty || item.id.contains('-series-'))) {
      await _openXtreamSeriesEpisodes(item);
      return;
    }
    if (item.isFolder && _selectedSource != _MyMediaSource.iptvVod) {
      _subPathStack.add(_currentSubPath);
      _subFolderTitleStack.add(_activeFolderTitle);
      _activeFolderTitle = item.title;
      _activeFolderKind = item.mediaKind;
      await _loadContent(subPath: item.folderPath);
      if (!mounted) return;
      if (_items.isEmpty && _selectedSource != _MyMediaSource.iptvVod) {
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
    if (_selectedSource != _MyMediaSource.iptvVod && !item.isFolder) {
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

  @override
  Widget build(BuildContext context) {
    final moviesCount = _items.where((i) => i.mediaKind == 'movie').length;
    final seriesCount = _items.where((i) => i.mediaKind == 'series').length;
    final visibleItems = _items.where((i) {
      switch (_selectedKind) {
        case _MyMediaKindFilter.all:
          return true;
        case _MyMediaKindFilter.movies:
          return i.mediaKind == 'movie';
        case _MyMediaKindFilter.series:
          return i.mediaKind == 'series';
      }
    }).toList();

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
          padding: const EdgeInsets.fromLTRB(36, 78, 36, 20),
          child: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.cloud_outlined,
                      color: _tvAccent,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      'My Media',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: FloxTypography.screenTitleSize,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: _tvFocusFill,
                        borderRadius: BorderRadius.circular(18),
                        border:
                            Border.all(color: _tvAccent.withValues(alpha: 0.35)),
                      ),
                      child: const Text(
                        'IPTV VOD • Emby • Jellyfin • Sillo • WebDAV',
                        style: TextStyle(
                          color: _tvAccent,
                          fontSize: FloxTypography.subtitleSize,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (_currentSubPath.isNotEmpty) ...[
                      _TvFocusButton(
                        icon: Icons.arrow_upward_rounded,
                        label: 'Back Folder',
                        onTap: () {
                          final prev = _subPathStack.isNotEmpty
                              ? _subPathStack.removeLast()
                              : '';
                          _activeFolderTitle = _subFolderTitleStack.isNotEmpty
                              ? _subFolderTitleStack.removeLast()
                              : '';
                          _loadContent(subPath: prev);
                        },
                      ),
                      const SizedBox(width: 12),
                    ],
                    if (_currentSubPath.isNotEmpty &&
                        _activeFolderTitle.isNotEmpty) ...[
                      _TvFocusButton(
                        icon: Icons.layers_rounded,
                        label: 'More Sources (Addons / Debrid)',
                        onTap: () => _openMoreSourcesPickerForItem(
                          title: _activeFolderTitle,
                          mediaKind: _activeFolderKind,
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    _TvFocusButton(
                      icon: Icons.refresh_rounded,
                      label: 'Refresh',
                      onTap: () => _loadContent(
                        subPath: _currentSubPath,
                        forceRefresh: true,
                      ),
                    ),
                    const SizedBox(width: 12),
                    _TvFocusButton(
                      icon: Icons.add_rounded,
                      label: 'Connect Server',
                      primary: true,
                      onTap: _openConnectServerDialog,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // Source Selector Row: IPTV VOD | Emby | Jellyfin | Sillo | WebDAV
                Wrap(
                  spacing: 14,
                  runSpacing: 12,
                  children: [
                    for (int i = 0; i < _MyMediaSource.values.length; i++)
                      Builder(
                        builder: (context) {
                          final src = _MyMediaSource.values[i];
                          final connected = _isSourceConnected(src);
                          return _TvFocusButton(
                            focusNode: i == 0 ? _firstSourceNode : null,
                            autofocus: i == 0,
                            icon: _sourceIcon(src),
                            label:
                                '${_sourceLabel(src)} (${connected ? 'Connected' : 'Off'})',
                            selected: _selectedSource == src,
                            onTap: () {
                              _subPathStack.clear();
                              setState(() => _selectedSource = src);
                              _loadContent();
                            },
                          );
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                // Media Type Filter Row: All | Movies | Series
                Row(
                  children: [
                    _TvFocusButton(
                      icon: Icons.apps_rounded,
                      label: 'All (${_items.length})',
                      selected: _selectedKind == _MyMediaKindFilter.all,
                      onTap: () {
                        setState(() => _selectedKind = _MyMediaKindFilter.all);
                        if ((_selectedSource == _MyMediaSource.emby ||
                                _selectedSource == _MyMediaSource.jellyfin) &&
                            _currentSubPath.isEmpty) {
                          _loadContent();
                        }
                      },
                    ),
                    const SizedBox(width: 10),
                    _TvFocusButton(
                      icon: Icons.movie_outlined,
                      label: 'Movies ($moviesCount)',
                      selected: _selectedKind == _MyMediaKindFilter.movies,
                      onTap: () {
                        setState(
                          () => _selectedKind = _MyMediaKindFilter.movies,
                        );
                        if ((_selectedSource == _MyMediaSource.emby ||
                                _selectedSource == _MyMediaSource.jellyfin) &&
                            _currentSubPath.isEmpty) {
                          _loadContent();
                        }
                      },
                    ),
                    const SizedBox(width: 10),
                    _TvFocusButton(
                      icon: Icons.live_tv_rounded,
                      label: 'Series ($seriesCount)',
                      selected: _selectedKind == _MyMediaKindFilter.series,
                      onTap: () {
                        setState(
                          () => _selectedKind = _MyMediaKindFilter.series,
                        );
                        if ((_selectedSource == _MyMediaSource.emby ||
                                _selectedSource == _MyMediaSource.jellyfin) &&
                            _currentSubPath.isEmpty) {
                          _loadContent();
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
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
                                      : 'Connect your ${_sourceLabel(_selectedSource)} server directly on Fire TV or via the FLOX mobile QR configurator.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.6),
                                    fontSize: FloxTypography.bodyTitleSize,
                                  ),
                                ),
                                if (_selectedSource !=
                                    _MyMediaSource.iptvVod) ...[
                                  const SizedBox(height: 16),
                                  _TvFocusButton(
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
                                        : 'Loading ${_sourceLabel(_selectedSource)}...',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.65),
                                      fontSize: FloxTypography.bodyTitleSize,
                                    ),
                                  ),
                                  if (_currentSubPath.isNotEmpty &&
                                      _activeFolderTitle.isNotEmpty &&
                                      _selectedSource !=
                                          _MyMediaSource.iptvVod) ...[
                                    const SizedBox(height: 14),
                                    _TvFocusButton(
                                      icon: Icons.bolt_rounded,
                                      label:
                                          'Stream "$_activeFolderTitle" via Debrid',
                                      primary: true,
                                      onTap: () =>
                                          _playWithDirectVerificationAndDebridFallback(
                                        title: _activeFolderTitle,
                                        mediaKind: _activeFolderKind,
                                        directUrl: '',
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            )
                          : GridView.builder(
                              clipBehavior: Clip.none,
                              padding: const EdgeInsets.all(6),
                              gridDelegate:
                                  const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 260,
                                mainAxisExtent: 160,
                                crossAxisSpacing: 16,
                                mainAxisSpacing: 16,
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

    return FloxTvFocusable(
      borderRadius: BorderRadius.circular(14),
      scaleOnFocus: 1.07,
      onTap: onTap,
      builder: (context, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 70),
        decoration: BoxDecoration(
          color: focused ? focusFill : const Color(0xFF111520),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: focused ? accent : Colors.white.withValues(alpha: 0.08),
            width: focused ? 2.0 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: item.posterUrl.isNotEmpty
                  ? Image.network(
                      item.posterUrl,
                      cacheWidth: 320,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => Center(
                        child: Icon(
                          item.isFolder
                              ? Icons.folder_rounded
                              : Icons.movie_rounded,
                          color: accent,
                          size: 32,
                        ),
                      ),
                    )
                  : Container(
                      width: double.infinity,
                      color: const Color(0xFF141A29),
                      child: Icon(
                        item.isFolder
                            ? Icons.folder_rounded
                            : Icons.play_circle_outline_rounded,
                        color: accent,
                        size: 32,
                      ),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: FloxTypography.bodyTitleSize,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.55),
                      fontSize: FloxTypography.subtitleSize,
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

class _TvFocusButton extends StatelessWidget {
  final FocusNode? focusNode;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary;
  final bool selected;
  final bool autofocus;

  const _TvFocusButton({
    this.focusNode,
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
    this.selected = false,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF38BDF8);
    const focusFill = Color(0xFF162032);
    const bg = Color(0xFF090B10);

    return FloxTvFocusable(
      focusNode: focusNode,
      autofocus: autofocus,
      scaleOnFocus: 1.06,
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      builder: (context, focused) {
        final isHighlighted = focused || primary || selected;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: primary
                ? accent
                : (focused || selected
                    ? focusFill
                    : const Color(0xFF111520)),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isHighlighted ? accent : Colors.white12,
              width: focused ? 2.0 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: primary ? bg : accent,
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
