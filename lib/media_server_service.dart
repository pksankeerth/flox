import 'dart:collection';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'iptv_ingestion.dart';
import 'iptv_service.dart';
import 'profile_storage.dart';
import 'settings_screen.dart';

class FloxMediaServerItemRecord {
  final String id;
  final String sourceKind;
  final String serverUrl;
  final String name;
  final String subtitle;
  final String mediaKind;
  final bool isFolder;
  final String folderPath;
  final String streamUrl;
  final String posterUrl;
  final String overview;
  final String genres;
  final String year;
  final String imdbId;
  final String mediaSourceId;
  final String container;
  final String serverUserId;
  final String accessToken;

  const FloxMediaServerItemRecord({
    required this.id,
    required this.sourceKind,
    required this.serverUrl,
    required this.name,
    required this.subtitle,
    required this.mediaKind,
    required this.isFolder,
    required this.folderPath,
    required this.streamUrl,
    required this.posterUrl,
    this.overview = '',
    this.genres = '',
    this.year = '',
    this.imdbId = '',
    this.mediaSourceId = '',
    this.container = '',
    this.serverUserId = '',
    this.accessToken = '',
  });

  factory FloxMediaServerItemRecord.fromSqlRow(Map<String, Object?> r) {
    return FloxMediaServerItemRecord(
      id: (r['id'] ?? '').toString(),
      sourceKind: (r['source_kind'] ?? '').toString(),
      serverUrl: (r['server_url'] ?? '').toString(),
      name: (r['name'] ?? '').toString(),
      subtitle: (r['subtitle'] ?? '').toString(),
      mediaKind: (r['media_kind'] ?? 'movie').toString(),
      isFolder: ((r['is_folder'] as int?) ?? 0) == 1,
      folderPath: (r['folder_path'] ?? '').toString(),
      streamUrl: (r['stream_url'] ?? '').toString(),
      posterUrl: (r['poster_url'] ?? '').toString(),
      overview: (r['overview'] ?? '').toString(),
      genres: (r['genres'] ?? '').toString(),
      year: (r['year'] ?? '').toString(),
      imdbId: (r['imdb_id'] ?? '').toString(),
      mediaSourceId: (r['media_source_id'] ?? '').toString(),
      container: (r['container'] ?? '').toString(),
      serverUserId: (r['server_user_id'] ?? '').toString(),
      accessToken: (r['access_token'] ?? '').toString(),
    );
  }
}

/// Unified paginated & SQLite-cached media server sync engine for FLOX.
/// Supports Emby, Jellyfin, Silo, and WebDAV without artificial 250-item caps.
class FloxMediaServerService {
  FloxMediaServerService._();

  static final FloxMediaServerService instance = FloxMediaServerService._();

  static const int _pageSize = 500;

  final ValueNotifier<bool> isSyncing = ValueNotifier<bool>(false);
  final ValueNotifier<String> syncProgressText = ValueNotifier<String>('');
  final ValueNotifier<int> syncedCount = ValueNotifier<int>(0);
  final ValueNotifier<int> totalEstimatedCount = ValueNotifier<int>(0);

  String cleanBaseUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  Map<String, String> _buildEmbyHeaders(String token) {
    final streamUa = FloxIptvIngestionService.buildRequestHeaders()['User-Agent'] ??
        FloxIptvIngestionService.defaultStreamUserAgent;
    return <String, String>{
      if (!kIsWeb) 'User-Agent': streamUa,
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'X-Emby-Authorization':
          'MediaBrowser Client="FLOX", Device="FireTV", DeviceId="flox-tv", Version="1.0.0"${token.isNotEmpty ? ', Token="$token"' : ''}',
      if (token.isNotEmpty) 'X-Emby-Token': token,
      if (token.isNotEmpty) 'X-MediaBrowser-Token': token,
    };
  }

  Future<({String effectiveBase, String token, String userId, Map<String, String> headers})>
      _authenticateEmbyOrJellyfin(
    ServiceConnectionItem server,
    String baseUrl,
  ) async {
    var effectiveBase = cleanBaseUrl(baseUrl);
    var token = server.apiKey.trim();
    var userId = '';
    var headers = _buildEmbyHeaders(token);

    if (token.isEmpty && server.username.trim().isNotEmpty) {
      Future<http.Response> attemptAuth(String root) =>
          FloxIptvIngestionService.resilientPost(
            '$root/Users/AuthenticateByName',
            headers: headers,
            body: jsonEncode({
              'Username': server.username.trim(),
              'Pw': server.password.trim(),
            }),
            timeout: const Duration(seconds: 12),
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
          headers = _buildEmbyHeaders(token);
          await FloxProfileStorage.saveConnections();
        }
      } else {
        throw Exception('Authentication failed (HTTP ${authRes.statusCode})');
      }
    }

    if (userId.isEmpty && token.isNotEmpty) {
      Future<http.Response> attemptUsers(String root) =>
          FloxIptvIngestionService.resilientGet(
            '$root/Users?api_key=${Uri.encodeQueryComponent(token)}',
            extraHeaders: headers,
            timeout: const Duration(seconds: 10),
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
            final wantedUser = server.username.trim().toLowerCase();
            if (wantedUser.isNotEmpty) {
              for (final u in users) {
                if (u is Map &&
                    (u['Name'] ?? '').toString().trim().toLowerCase() ==
                        wantedUser) {
                  chosen = u;
                  break;
                }
              }
            }
            for (final u in users) {
              if (chosen == null && u is Map && u['Policy']?['IsDisabled'] != true) {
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

    return (
      effectiveBase: effectiveBase,
      token: token,
      userId: userId,
      headers: headers,
    );
  }

  /// Syncs the ENTIRE Emby or Jellyfin library across ALL `/Users/{userId}/Views`
  /// using `StartIndex={offset}&Limit=500` until `offset >= TotalRecordCount`,
  /// parses in a background isolate (`compute()`), and writes to SQLite.
  Future<int> syncEmbyOrJellyfinFullLibrary({
    required String sourceKind,
    required ServiceConnectionItem server,
    required String sourceLabel,
    Future<void> Function()? onChunkFlushed,
  }) async {
    final rawBase = cleanBaseUrl(server.serverUrl);
    if (rawBase.isEmpty) return 0;

    isSyncing.value = true;
    syncedCount.value = 0;
    totalEstimatedCount.value = 0;
    syncProgressText.value = 'Connecting to $sourceLabel...';

    try {
      final auth = await _authenticateEmbyOrJellyfin(server, rawBase);
      final effectiveBase = auth.effectiveBase;
      final token = auth.token;
      final userId = auth.userId;
      final headers = auth.headers;

      // 1. Discover ALL library views so no movies/series are skipped!
      final viewIds = <String>[];
      if (userId.isNotEmpty) {
        try {
          final viewsUri = Uri.parse('$effectiveBase/Users/$userId/Views')
              .replace(queryParameters: {
            if (token.isNotEmpty) 'api_key': token,
          });
          final viewsRes = await FloxIptvIngestionService.resilientGet(
            viewsUri.toString(),
            extraHeaders: headers,
            timeout: const Duration(seconds: 15),
          );
          if (viewsRes.statusCode == 200) {
            final vJson = jsonDecode(
              utf8.decode(viewsRes.bodyBytes, allowMalformed: true),
            );
            if (vJson is Map && vJson['Items'] is List) {
              for (final v in (vJson['Items'] as List)) {
                if (v is! Map) continue;
                final vid = (v['Id'] ?? '').toString().trim();
                final colType =
                    (v['CollectionType'] ?? '').toString().trim().toLowerCase();
                if (vid.isEmpty) continue;
                if (colType == 'music' ||
                    colType == 'books' ||
                    colType == 'photos' ||
                    colType == 'playlists') {
                  continue;
                }
                if (!viewIds.contains(vid)) {
                  viewIds.add(vid);
                }
              }
            }
          }
        } catch (e) {
          debugPrint('[FloxMediaServer] /Views discovery warning: $e');
        }
      }

      // Fallback root pass if no views returned
      final targetParents = viewIds.isNotEmpty ? viewIds : <String>[''];
      final seenIds = <String>{};
      final pendingFlush = <Map<String, Object?>>[];
      bool flushedInitial = false;
      int totalInserted = 0;
      int runningExpectedTotal = 0;

      for (int vIdx = 0; vIdx < targetParents.length; vIdx++) {
        final viewId = targetParents[vIdx];
        int offset = 0;
        int viewTotal = 0;

        while (true) {
          final queryParams = <String, String>{
            if (token.isNotEmpty) 'api_key': token,
            if (viewId.isNotEmpty) 'ParentId': viewId,
            'Recursive': 'true',
            'IncludeItemTypes': 'Movie,Series',
            'Fields': 'Overview,Genres,ProviderIds,MediaSources,ProductionYear',
            'SortBy': 'SortName',
            'SortOrder': 'Ascending',
            'StartIndex': '$offset',
            'Limit': '$_pageSize',
          };
          final endpoint = userId.isNotEmpty
              ? '$effectiveBase/Users/$userId/Items'
              : '$effectiveBase/Items';
          final uri = Uri.parse(endpoint).replace(queryParameters: queryParams);

          final res = await FloxIptvIngestionService.resilientGet(
            uri.toString(),
            extraHeaders: headers,
            timeout: const Duration(seconds: 30),
          );
          if (res.statusCode != 200) {
            if (offset == 0 && targetParents.length == 1) {
              throw Exception('HTTP ${res.statusCode}');
            }
            break;
          }

          final parsed = await compute(
            _parseEmbyPageToSqlRowsIsolate,
            <String, Object>{
              'bytes': res.bodyBytes,
              'sourceKind': sourceKind,
              'effectiveBase': effectiveBase,
              'userId': userId,
              'token': token,
              'sourceLabel': sourceLabel,
              'startSortIndex': totalInserted + pendingFlush.length,
            },
          );

          if (offset == 0 && parsed.totalRecordCount > 0) {
            viewTotal = parsed.totalRecordCount;
            runningExpectedTotal += viewTotal;
            totalEstimatedCount.value = runningExpectedTotal;
          }

          if (parsed.rows.isEmpty) break;

          for (final row in parsed.rows) {
            final rowId = (row['id'] ?? '').toString();
            if (rowId.isEmpty || !seenIds.add(rowId)) continue;
            pendingFlush.add(row);
          }

          final currentTotal = totalInserted + pendingFlush.length;
          syncedCount.value = currentTotal;
          final displayTotal = runningExpectedTotal > currentTotal
              ? runningExpectedTotal
              : currentTotal;
          syncProgressText.value =
              'Synced $currentTotal / $displayTotal items';

          if (!flushedInitial && pendingFlush.isNotEmpty) {
            await FloxIptvDatabase.instance.replaceMyMediaItems(
              sourceKind,
              List<Map<String, Object?>>.from(pendingFlush),
              appendOnly: false,
            );
            totalInserted += pendingFlush.length;
            pendingFlush.clear();
            flushedInitial = true;
            if (onChunkFlushed != null) await onChunkFlushed();
          } else if (pendingFlush.length >= 2500) {
            await FloxIptvDatabase.instance.replaceMyMediaItems(
              sourceKind,
              List<Map<String, Object?>>.from(pendingFlush),
              appendOnly: true,
            );
            totalInserted += pendingFlush.length;
            pendingFlush.clear();
            if (onChunkFlushed != null) await onChunkFlushed();
          }

          offset += parsed.rawCount > 0 ? parsed.rawCount : _pageSize;
          if (viewTotal > 0 && offset >= viewTotal) break;
          if (parsed.rawCount < _pageSize) break;
        }
      }

      if (pendingFlush.isNotEmpty || !flushedInitial) {
        await FloxIptvDatabase.instance.replaceMyMediaItems(
          sourceKind,
          List<Map<String, Object?>>.from(pendingFlush),
          appendOnly: flushedInitial,
        );
        totalInserted += pendingFlush.length;
        pendingFlush.clear();
        if (onChunkFlushed != null) await onChunkFlushed();
      }
      syncedCount.value = totalInserted;
      totalEstimatedCount.value = totalInserted;
      syncProgressText.value = 'Synced $totalInserted / $totalInserted items';
      return totalInserted;
    } finally {
      isSyncing.value = false;
    }
  }

  /// On-demand folder/season/episode fetch for Emby / Jellyfin so clicking any
  /// Series loads its seasons & episodes cleanly without bloating initial sync.
  Future<List<FloxMediaServerItemRecord>> fetchEmbyOrJellyfinChildren({
    required String sourceKind,
    required ServiceConnectionItem server,
    required String baseUrl,
    required String parentId,
    required String sourceLabel,
  }) async {
    final auth = await _authenticateEmbyOrJellyfin(server, baseUrl);
    final effectiveBase = auth.effectiveBase;
    final token = auth.token;
    final userId = auth.userId;
    final headers = auth.headers;

    final out = <FloxMediaServerItemRecord>[];
    int offset = 0;
    int total = 0;

    while (true) {
      final endpoint = userId.isNotEmpty
          ? '$effectiveBase/Users/$userId/Items'
          : '$effectiveBase/Items';
      final uri = Uri.parse(endpoint).replace(queryParameters: {
        if (token.isNotEmpty) 'api_key': token,
        'ParentId': parentId,
        'Recursive': 'false',
        'Fields': 'Overview,Genres,ProviderIds,MediaSources,ProductionYear',
        'SortBy': 'IndexNumber,SortName',
        'SortOrder': 'Ascending',
        'StartIndex': '$offset',
        'Limit': '$_pageSize',
      });
      final res = await FloxIptvIngestionService.resilientGet(
        uri.toString(),
        extraHeaders: headers,
        timeout: const Duration(seconds: 25),
      );
      if (res.statusCode != 200) {
        if (offset == 0) throw Exception('HTTP ${res.statusCode}');
        break;
      }
      final parsed = await compute(
        _parseEmbyPageToSqlRowsIsolate,
        <String, Object>{
          'bytes': res.bodyBytes,
          'sourceKind': sourceKind,
          'effectiveBase': effectiveBase,
          'userId': userId,
          'token': token,
          'sourceLabel': sourceLabel,
          'startSortIndex': out.length,
        },
      );
      if (offset == 0) total = parsed.totalRecordCount;
      if (parsed.rows.isEmpty) break;
      for (final row in parsed.rows) {
        out.add(FloxMediaServerItemRecord.fromSqlRow(row));
      }
      offset += parsed.rawCount > 0 ? parsed.rawCount : _pageSize;
      if (total > 0 && offset >= total) break;
      if (parsed.rawCount < _pageSize) break;
    }
    return out;
  }

  /// Live server-side search against connected Emby or Jellyfin servers
  /// (`/Users/{userId}/Items?Recursive=true&SearchTerm=$query`).
  Future<List<FloxMediaServerItemRecord>> searchEmbyOrJellyfinLive({
    required String sourceKind,
    required ServiceConnectionItem server,
    required String query,
    required String sourceLabel,
    int limit = 40,
  }) async {
    final cleanQ = query.trim();
    final rawBase = cleanBaseUrl(server.serverUrl);
    if (cleanQ.isEmpty || rawBase.isEmpty) return const [];
    try {
      final auth = await _authenticateEmbyOrJellyfin(server, rawBase);
      final endpoint = auth.userId.isNotEmpty
          ? '${auth.effectiveBase}/Users/${auth.userId}/Items'
          : '${auth.effectiveBase}/Items';
      final uri = Uri.parse(endpoint).replace(queryParameters: {
        if (auth.token.isNotEmpty) 'api_key': auth.token,
        'Recursive': 'true',
        'IncludeItemTypes': 'Movie,Series',
        'SearchTerm': cleanQ,
        'Fields': 'Overview,Genres,ProviderIds,MediaSources,ProductionYear',
        'Limit': '$limit',
      });
      final res = await FloxIptvIngestionService.resilientGet(
        uri.toString(),
        extraHeaders: auth.headers,
        timeout: const Duration(seconds: 10),
      );
      if (res.statusCode != 200) return const [];
      final parsed = await compute(
        _parseEmbyPageToSqlRowsIsolate,
        <String, Object>{
          'bytes': res.bodyBytes,
          'sourceKind': sourceKind,
          'effectiveBase': auth.effectiveBase,
          'userId': auth.userId,
          'token': auth.token,
          'sourceLabel': sourceLabel,
          'startSortIndex': 0,
        },
      );
      return parsed.rows.map(FloxMediaServerItemRecord.fromSqlRow).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Syncs the ENTIRE Silo or WebDAV library via recursive BFS directory traversal
  /// (`PROPFIND` `Depth: 1` queue per subfolder, plus paginated Silo JSON when
  /// supported) and writes all indexed items to SQLite `my_media_items`.
  Future<int> syncWebDavOrSiloFullLibrary({
    required String sourceKind,
    required ServiceConnectionItem server,
    required String sourceLabel,
  }) async {
    final baseUrl = cleanBaseUrl(server.serverUrl);
    if (baseUrl.isEmpty) return 0;

    isSyncing.value = true;
    syncedCount.value = 0;
    totalEstimatedCount.value = 0;
    syncProgressText.value = 'Connecting to $sourceLabel...';

    try {
      final authHeaders = <String, String>{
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
        authHeaders['Authorization'] = 'Basic $creds';
      } else if (server.apiKey.trim().isNotEmpty) {
        authHeaders['Authorization'] =
            'Bearer ${FloxIptvIngestionService.stripBearerPrefix(server.apiKey)}';
      }

      // For Silo: attempt JSON paginated catalog endpoint first if available.
      if (sourceKind == 'silo') {
        final siloJsonRows = await _trySyncSiloJsonApi(
          baseUrl: baseUrl,
          sourceLabel: sourceLabel,
          headers: authHeaders,
        );
        if (siloJsonRows != null) {
          await FloxIptvDatabase.instance
              .replaceMyMediaItems(sourceKind, siloJsonRows);
          syncedCount.value = siloJsonRows.length;
          totalEstimatedCount.value = siloJsonRows.length;
          syncProgressText.value =
              'Synced ${siloJsonRows.length} / ${siloJsonRows.length} items';
          return siloJsonRows.length;
        }
      }

      // Recursive BFS WebDAV PROPFIND traversal queue
      final rootDir = '$baseUrl/';
      final queue = Queue<String>()..add(rootDir);
      final visitedDirs = <String>{rootDir};
      final seenUrls = <String>{};
      final collectedRows = <Map<String, Object?>>[];
      const maxDirs = 600;
      int dirsScanned = 0;

      final client = FloxIptvIngestionService.createClient(
        connectionTimeout: const Duration(seconds: 12),
      );
      try {
        while (queue.isNotEmpty && dirsScanned < maxDirs) {
          final dirUrl = queue.removeFirst();
          dirsScanned++;

          String body = '';
          int statusCode = 0;
          try {
            final req = http.Request(
              'PROPFIND',
              kIsWeb
                  ? FloxIptvIngestionService.proxiedUri(dirUrl)
                  : Uri.parse(dirUrl),
            );
            req.headers.addAll({...authHeaders, 'Depth': '1'});
            final streamed =
                await client.send(req).timeout(const Duration(seconds: 15));
            statusCode = streamed.statusCode;
            body = await streamed.stream.bytesToString();
          } catch (_) {
            // Fallback GET directory listing (autoindex / Silo HTML)
            try {
              final res = await FloxIptvIngestionService.resilientGet(
                dirUrl,
                extraHeaders: authHeaders,
                timeout: const Duration(seconds: 12),
              );
              statusCode = res.statusCode;
              body = utf8.decode(res.bodyBytes, allowMalformed: true);
            } catch (_) {
              continue;
            }
          }

          if (statusCode != 207 && statusCode != 200) {
            if (dirsScanned == 1) {
              throw Exception('HTTP $statusCode');
            }
            continue;
          }

          final parsed = await compute(
            _parseWebDavDirIsolate,
            <String, Object>{
              'body': body,
              'dirUrl': dirUrl,
              'sourceKind': sourceKind,
              'sourceLabel': sourceLabel,
              'startSortIndex': collectedRows.length,
            },
          );

          for (final subDir in parsed.subDirs) {
            if (visitedDirs.add(subDir) &&
                visitedDirs.length + queue.length < maxDirs) {
              queue.add(subDir);
            }
          }

          for (final row in parsed.videoRows) {
            final key = (row['stream_url'] ?? '').toString();
            if (key.isEmpty || !seenUrls.add(key)) continue;
            collectedRows.add(row);
          }

          syncedCount.value = collectedRows.length;
          totalEstimatedCount.value = collectedRows.length;
          syncProgressText.value =
              'Synced ${collectedRows.length} items (scanned $dirsScanned folders)';
        }
      } finally {
        client.close();
      }

      await FloxIptvDatabase.instance
          .replaceMyMediaItems(sourceKind, collectedRows);
      syncedCount.value = collectedRows.length;
      totalEstimatedCount.value = collectedRows.length;
      syncProgressText.value =
          'Synced ${collectedRows.length} / ${collectedRows.length} items';
      return collectedRows.length;
    } finally {
      isSyncing.value = false;
    }
  }

  Future<List<Map<String, Object?>>?> _trySyncSiloJsonApi({
    required String baseUrl,
    required String sourceLabel,
    required Map<String, String> headers,
  }) async {
    final candidates = [
      '$baseUrl/api/items',
      '$baseUrl/api/media',
      '$baseUrl/items.json',
    ];
    for (final ep in candidates) {
      try {
        final collected = <Map<String, Object?>>[];
        int offset = 0;
        int total = 0;
        while (true) {
          final uri = Uri.parse(ep).replace(queryParameters: {
            'offset': '$offset',
            'limit': '$_pageSize',
          });
          final res = await FloxIptvIngestionService.resilientGet(
            uri.toString(),
            extraHeaders: {...headers, 'Accept': 'application/json'},
            timeout: const Duration(seconds: 12),
          );
          if (res.statusCode != 200) break;
          final ctype = (res.headers['content-type'] ?? '').toLowerCase();
          final text = utf8.decode(res.bodyBytes, allowMalformed: true).trim();
          if (!ctype.contains('json') &&
              !text.startsWith('{') &&
              !text.startsWith('[')) {
            break;
          }
          final decoded = jsonDecode(text);
          List rawList = const [];
          if (decoded is List) {
            rawList = decoded;
          } else if (decoded is Map) {
            total = int.tryParse(
                  (decoded['total'] ??
                          decoded['TotalRecordCount'] ??
                          decoded['totalCount'] ??
                          0)
                      .toString(),
                ) ??
                0;
            final inner = decoded['items'] ?? decoded['Items'] ?? decoded['data'];
            if (inner is List) rawList = inner;
          }
          if (rawList.isEmpty) break;
          for (final item in rawList) {
            if (item is! Map) continue;
            final name = (item['name'] ?? item['title'] ?? 'Media').toString();
            final rawUrl =
                (item['streamUrl'] ?? item['url'] ?? item['path'] ?? '')
                    .toString();
            if (rawUrl.isEmpty) continue;
            final resolvedUrl = rawUrl.startsWith('http')
                ? rawUrl
                : Uri.parse(baseUrl).resolve(rawUrl).toString();
            final lower = resolvedUrl.toLowerCase();
            final looksSeries = lower.contains('/tv') ||
                lower.contains('/series') ||
                RegExp(r's\d{1,2}e\d{1,2}', caseSensitive: false).hasMatch(lower);
            final kind = looksSeries ? 'series' : 'movie';
            final poster = (item['poster'] ?? item['posterUrl'] ?? '').toString();
            collected.add({
              'id': 'silo_${resolvedUrl.hashCode}',
              'source_kind': 'silo',
              'server_url': baseUrl,
              'name': name,
              'name_lower': name.toLowerCase(),
              'subtitle':
                  '${kind == 'series' ? 'Series' : 'Movie'} • $sourceLabel',
              'media_kind': kind,
              'is_folder': 0,
              'folder_path': '',
              'stream_url': resolvedUrl,
              'poster_url': poster,
              'backdrop_url': '',
              'overview': (item['overview'] ?? '').toString(),
              'genres': '',
              'year': (item['year'] ?? '').toString(),
              'imdb_id': (item['imdbId'] ?? '').toString(),
              'media_source_id': '',
              'container': '',
              'server_user_id': '',
              'access_token': '',
              'sort_index': collected.length,
            });
          }
          syncedCount.value = collected.length;
          totalEstimatedCount.value = total > collected.length ? total : collected.length;
          syncProgressText.value =
              'Synced ${collected.length} / ${totalEstimatedCount.value} items';
          offset += rawList.length;
          if (total > 0 && offset >= total) break;
          if (rawList.length < _pageSize) break;
        }
        if (collected.isNotEmpty) return collected;
      } catch (_) {}
    }
    return null;
  }
}

({int totalRecordCount, int rawCount, List<Map<String, Object?>> rows})
    _parseEmbyPageToSqlRowsIsolate(Map<String, Object> args) {
  final bytes = args['bytes'] as Uint8List;
  final sourceKind = args['sourceKind'] as String;
  final effectiveBase = args['effectiveBase'] as String;
  final userId = args['userId'] as String;
  final token = args['token'] as String;
  final sourceLabel = args['sourceLabel'] as String;
  final startSortIndex = args['startSortIndex'] as int;

  final decoded = jsonDecode(utf8.decode(bytes, allowMalformed: true));
  if (decoded is! Map) {
    return (totalRecordCount: 0, rawCount: 0, rows: const []);
  }
  final totalRecordCount =
      int.tryParse((decoded['TotalRecordCount'] ?? 0).toString()) ?? 0;
  final rawItems = (decoded['Items'] as List?) ?? const [];
  final rows = <Map<String, Object?>>[];

  for (int i = 0; i < rawItems.length; i++) {
    final raw = rawItems[i];
    if (raw is! Map) continue;
    final id = (raw['Id'] ?? '').toString().trim();
    if (id.isEmpty) continue;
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

    final posterUrl =
        '$effectiveBase/Items/$id/Images/Primary?maxWidth=420${token.isNotEmpty ? '&api_key=${Uri.encodeQueryComponent(token)}' : ''}';
    final extPart = container.isNotEmpty ? '.$container' : '';
    final streamUrl =
        '$effectiveBase/Videos/$id/stream$extPart?Static=true${mediaSourceId.isNotEmpty ? '&mediaSourceId=${Uri.encodeQueryComponent(mediaSourceId)}' : ''}&deviceId=flox-tv${token.isNotEmpty ? '&api_key=${Uri.encodeQueryComponent(token)}' : ''}';

    final subtitlePrefix = isSeries
        ? 'Series'
        : (lowerType == 'season'
            ? 'Season'
            : (lowerType == 'episode'
                ? 'S${raw['ParentIndexNumber'] ?? '?'}E${raw['IndexNumber'] ?? '?'}'
                : (type.isEmpty ? 'Movie' : type)));
    final year = (raw['ProductionYear'] ?? '').toString();
    final yearOrSource = year.isNotEmpty ? year : sourceLabel;
    final genresList = raw['Genres'] is List
        ? (raw['Genres'] as List).map((e) => e.toString()).join(', ')
        : '';

    rows.add({
      'id': '${sourceKind}_$id',
      'source_kind': sourceKind,
      'server_url': effectiveBase,
      'name': name,
      'name_lower': name.toLowerCase(),
      'subtitle': '$subtitlePrefix • $yearOrSource',
      'media_kind': mediaKind,
      'is_folder': isFolder ? 1 : 0,
      'folder_path': id,
      'stream_url': streamUrl,
      'poster_url': posterUrl,
      'backdrop_url': '',
      'overview': (raw['Overview'] ?? '').toString(),
      'genres': genresList,
      'year': year,
      'imdb_id': imdbId,
      'media_source_id': mediaSourceId,
      'container': container,
      'server_user_id': userId,
      'access_token': token,
      'sort_index': startSortIndex + i,
    });
  }

  return (
    totalRecordCount: totalRecordCount,
    rawCount: rawItems.length,
    rows: rows,
  );
}

({List<String> subDirs, List<Map<String, Object?>> videoRows})
    _parseWebDavDirIsolate(Map<String, Object> args) {
  final body = args['body'] as String;
  final dirUrl = args['dirUrl'] as String;
  final sourceKind = args['sourceKind'] as String;
  final sourceLabel = args['sourceLabel'] as String;
  final startSortIndex = args['startSortIndex'] as int;

  final parsedDir = Uri.parse(dirUrl);
  final subDirs = <String>[];
  final videoRows = <Map<String, Object?>>[];
  final seen = <String>{};

  final hrefRegex = RegExp(
    r'<[^:>]*:?href[^>]*>([^<]+)</[^:>]*:?href>',
    caseSensitive: false,
  );
  final htmlAnchorRegex = RegExp(
    r'href="([^"]+)"',
    caseSensitive: false,
  );
  final matches = hrefRegex.allMatches(body).toList();
  final iterable = matches.isNotEmpty
      ? matches.map((m) => (m.group(1) ?? '').trim())
      : htmlAnchorRegex.allMatches(body).map((m) => (m.group(1) ?? '').trim());

  int idx = 0;
  for (final raw in iterable) {
    if (raw.isEmpty || raw == '../' || raw == '..' || raw == '.') continue;
    final decodedHref = Uri.decodeFull(raw);
    if (decodedHref == parsedDir.path ||
        '$decodedHref/' == parsedDir.path ||
        decodedHref.startsWith('?')) {
      continue;
    }

    final resolvedUri = parsedDir.resolve(raw);
    final resolved = resolvedUri.toString();
    if (!resolved.startsWith(dirUrl.substring(0, dirUrl.indexOf('/', 8) + 1)) &&
        resolvedUri.host != parsedDir.host) {
      continue;
    }
    if (resolved == dirUrl || !seen.add(resolved)) continue;

    final isDir = raw.endsWith('/') ||
        (resolvedUri.path.endsWith('/') &&
            !resolvedUri.pathSegments.last.contains('.'));
    if (isDir) {
      final normDir = resolved.endsWith('/') ? resolved : '$resolved/';
      if (normDir != dirUrl) subDirs.add(normDir);
      continue;
    }

    final segments =
        resolvedUri.pathSegments.where((s) => s.isNotEmpty).toList();
    final displayName = segments.isNotEmpty ? segments.last : decodedHref;
    final lower = displayName.toLowerCase();
    final isVideo = lower.endsWith('.mp4') ||
        lower.endsWith('.mkv') ||
        lower.endsWith('.avi') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.m3u8') ||
        lower.endsWith('.ts') ||
        lower.endsWith('.webm');
    if (!isVideo) continue;

    final lowerPath = resolved.toLowerCase();
    final looksSeries = lowerPath.contains('/tv') ||
        lowerPath.contains('/series') ||
        lowerPath.contains('/shows') ||
        RegExp(r's\d{1,2}e\d{1,2}', caseSensitive: false).hasMatch(lower);
    final kind = looksSeries ? 'series' : 'movie';

    videoRows.add({
      'id': '${sourceKind}_${resolved.hashCode}',
      'source_kind': sourceKind,
      'server_url': dirUrl,
      'name': displayName,
      'name_lower': displayName.toLowerCase(),
      'subtitle':
          '${kind == 'series' ? 'Series Episode' : 'Movie File'} • $sourceLabel',
      'media_kind': kind,
      'is_folder': 0,
      'folder_path': dirUrl,
      'stream_url': resolved,
      'poster_url': '',
      'backdrop_url': '',
      'overview': '',
      'genres': '',
      'year': '',
      'imdb_id': '',
      'media_source_id': '',
      'container': '',
      'server_user_id': '',
      'access_token': '',
      'sort_index': startSortIndex + idx,
    });
    idx++;
  }

  return (subDirs: subDirs, videoRows: videoRows);
}
