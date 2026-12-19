import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'addons_screen.dart';
import 'flox_typography.dart';
import 'iptv_ingestion.dart';
import 'profile_storage.dart';
import 'settings_screen.dart';
import 'tv_focus.dart';

enum FloxQrTarget {
  all,
  playlist,
  connection,
  tracker,
  addon,
  cloudstream,
}

class FloxQrImportService {
  static Future<List<String>> fetchCloudStreamPluginsFromRepo(
    String repoUrl,
  ) async {
    final discoveredPlugins = <String>[];
    try {
      final res = await FloxIptvIngestionService.resilientGet(
        repoUrl.trim(),
        timeout: const Duration(seconds: 7),
      );
      if (res.statusCode != 200) return discoveredPlugins;

      final decoded = jsonDecode(
        utf8.decode(res.bodyBytes, allowMalformed: true),
      );
      if (decoded is Map<String, dynamic>) {
        final pluginLists = (decoded['pluginLists'] as List?) ?? [];
        for (final listEntry in pluginLists.take(6)) {
          final listUrl = listEntry.toString().trim();
          if (!listUrl.startsWith('http')) continue;
          try {
            final pRes = await FloxIptvIngestionService.resilientGet(
              listUrl,
              timeout: const Duration(seconds: 7),
            );
            if (pRes.statusCode == 200) {
              final pDecoded = jsonDecode(
                utf8.decode(pRes.bodyBytes, allowMalformed: true),
              );
              if (pDecoded is List) {
                for (final p in pDecoded) {
                  if (p is Map) {
                    final pName = (p['name'] ?? p['internalName'] ?? '')
                        .toString()
                        .trim();
                    if (pName.isNotEmpty && !discoveredPlugins.contains(pName)) {
                      discoveredPlugins.add(pName);
                    }
                  }
                }
              }
            }
          } catch (_) {}
        }
      } else if (decoded is List) {
        for (final p in decoded) {
          if (p is Map) {
            final pName =
                (p['name'] ?? p['internalName'] ?? '').toString().trim();
            if (pName.isNotEmpty && !discoveredPlugins.contains(pName)) {
              discoveredPlugins.add(pName);
            }
          }
        }
      }
    } catch (_) {}
    return discoveredPlugins;
  }

  static Future<String> installCloudStreamRepoUrl(
    String rawUrl, {
    String? customName,
  }) async {
    final cleanUrl = rawUrl.trim();
    if (cleanUrl.isEmpty) return 'Empty CloudStream repository URL.';

    String repoName = customName?.trim() ?? '';
    String repoDesc = 'CloudStream plugin repository ($cleanUrl)';

    try {
      final res = await FloxIptvIngestionService.resilientGet(
        cleanUrl,
        timeout: const Duration(seconds: 7),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(
          utf8.decode(res.bodyBytes, allowMalformed: true),
        );
        if (data is Map<String, dynamic>) {
          if (repoName.isEmpty) {
            repoName = (data['name'] ?? '').toString().trim();
          }
          if (data['description'] != null) {
            repoDesc = data['description'].toString().trim();
          }
        }
      }
    } catch (_) {}

    if (repoName.isEmpty) {
      final segments = Uri.tryParse(cleanUrl)?.pathSegments ?? [];
      repoName = segments.length >= 2
          ? '${segments[0]} / ${segments[1]}'
          : (Uri.tryParse(cleanUrl)?.host ?? 'CloudStream Repo');
    }

    final plugins = await fetchCloudStreamPluginsFromRepo(cleanUrl);
    final pluginSummary = plugins.isNotEmpty
        ? ' • Plugins (${plugins.length}): ${plugins.take(6).join(', ')}'
        : '';

    AddonsRegistry.sharedCloudStreamRepos.removeWhere((r) => r.url == cleanUrl);
    AddonsRegistry.sharedCloudStreamRepos.insert(
      0,
      FloxExtensionItem(
        id: 'cs_${cleanUrl.hashCode}',
        name: repoName,
        version: 'repo.json',
        categoryLabel: plugins.isNotEmpty
            ? '${plugins.length} CloudStream Plugins'
            : 'CloudStream Plugin Repository',
        badges: const ['STREAMS', 'CS3 REPO'],
        description: '$repoDesc$pluginSummary',
        url: cleanUrl,
        sourceType: AddonSourceFilter.external,
        isInstalled: true,
        isEnabled: true,
        pluginNames: plugins,
      ),
    );

    await FloxProfileStorage.saveAddons();
    AddonsRegistry.notifyChanged();
    return plugins.isNotEmpty
        ? 'Added "$repoName" with ${plugins.length} CloudStream plugins!'
        : 'Added CloudStream repository "$repoName"!';
  }

  static Future<String> applyPayload({
    required String rawPayload,
    FloxQrTarget fallbackTarget = FloxQrTarget.all,
  }) async {
    final trimmed = rawPayload.trim();
    if (trimmed.isEmpty) {
      return 'Empty QR / payload data.';
    }

    int playlistsAdded = 0;
    int connectionsUpdated = 0;
    int trackersUpdated = 0;
    int addonsAdded = 0;
    int csReposAdded = 0;
    String linkedEmail = '';
    FloxProfile? syncedProfile;

    Map<String, dynamic>? rootMap;
    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) {
          rootMap = decoded;
        }
      } catch (_) {}
    }

    if (rootMap != null) {
      syncedProfile =
          await FloxProfileStorage.applySyncedProfileMetadata(rootMap);
      final rawEmail = (rootMap['email'] ?? '').toString().trim();
      if (rawEmail.isNotEmpty) {
        FloxSettingsStore.linkedAccountEmail = rawEmail;
        linkedEmail = rawEmail;
      }
      final rawDevice = (rootMap['device'] ?? '').toString().trim();
      if (rawDevice.isNotEmpty) {
        FloxSettingsStore.linkedDeviceLabel = 'Fire TV ($rawDevice)';
      }

      if (rootMap['tmdbApiKey'] != null &&
          rootMap['tmdbApiKey'].toString().trim().isNotEmpty) {
        FloxSettingsStore.tmdbApiKey = rootMap['tmdbApiKey'].toString().trim();
        connectionsUpdated++;
      }

      final keys = rootMap['keys'];
      if (keys is Map) {
        final keyMap = Map<String, dynamic>.from(keys);
        void applyKey(
          List<String> aliases,
          String connId, {
          bool isTracker = false,
        }) {
          for (final alias in aliases) {
            final val = (keyMap[alias] ?? '').toString().trim();
            if (val.isNotEmpty) {
              final conn = FloxSettingsStore.connectionById(connId);
              conn.apiKey = val;
              conn.isConnected = true;
              conn.statusText = 'Connected';
              if (isTracker) {
                trackersUpdated++;
              } else {
                connectionsUpdated++;
              }
              return;
            }
          }
        }

        applyKey(const ['rd', 'real_debrid', 'realDebrid'], 'real_debrid');
        applyKey(const ['tb', 'torbox'], 'torbox');
        applyKey(const ['ad', 'alldebrid', 'allDebrid'], 'alldebrid');
        applyKey(const ['pm', 'premiumize'], 'premiumize');
        applyKey(const ['en', 'easynews'], 'easynews');
        applyKey(const ['trakt'], 'trakt', isTracker: true);
        applyKey(const ['simkl'], 'simkl', isTracker: true);
        applyKey(const ['mdblist', 'mdb'], 'mdblist', isTracker: true);

        final tmdbVal =
            (keyMap['tmdb'] ?? keyMap['tmdbApiKey'] ?? '').toString().trim();
        if (tmdbVal.isNotEmpty) {
          FloxSettingsStore.tmdbApiKey = tmdbVal;
          connectionsUpdated++;
        }
      }

      final servers = rootMap['servers'];
      if (servers is List) {
        for (final item in servers) {
          if (item is! Map) continue;
          final map = Map<String, dynamic>.from(item);
          final typeStr =
              (map['type'] ?? map['serverType'] ?? 'jellyfin')
                  .toString()
                  .trim()
                  .toLowerCase();
          final rawServerUrl = (map['serverUrl'] ??
                  map['url'] ??
                  map['host'] ??
                  map['address'] ??
                  '')
              .toString()
              .trim();
          final serverUrl = rawServerUrl.isNotEmpty
              ? FloxIptvIngestionService.normalizeServerBase(rawServerUrl)
              : '';
          final username = (map['username'] ?? map['user'] ?? '').toString().trim();
          final password = (map['password'] ?? map['pass'] ?? '').toString().trim();
          final apiKey = (map['apiKey'] ?? map['token'] ?? map['key'] ?? '')
              .toString()
              .trim();
          if (serverUrl.isEmpty && apiKey.isEmpty && username.isEmpty) continue;

          final connId = switch (typeStr) {
            'emby' => 'emby',
            'jellyfin' => 'jellyfin',
            'silo' || 'sillo' => 'sillo',
            'webdav' => 'webdav',
            _ => 'jellyfin_emby_plex',
          };
          final conn = FloxSettingsStore.connectionById(connId);
          if (serverUrl.isNotEmpty) conn.serverUrl = serverUrl;
          if (username.isNotEmpty) conn.username = username;
          if (password.isNotEmpty) conn.password = password;
          if (apiKey.isNotEmpty) conn.apiKey = apiKey;
          conn.isConnected = conn.serverUrl.isNotEmpty ||
              conn.apiKey.isNotEmpty ||
              conn.username.isNotEmpty;
          conn.statusText = conn.isConnected
              ? 'Connected (${typeStr.toUpperCase()})'
              : 'Not connected';
          connectionsUpdated++;
        }
      }

      final playlists = rootMap['playlists'];
      if (playlists is List) {
        for (final item in playlists) {
          if (item is! Map) continue;
          final map = Map<String, dynamic>.from(item);
          final rawUrlOrServer = (map['serverOrUrl'] ??
                  map['url'] ??
                  map['serverUrl'] ??
                  map['m3uUrl'] ??
                  map['playlistUrl'] ??
                  map['server'] ??
                  '')
              .toString()
              .trim();
          if (rawUrlOrServer.isEmpty) continue;
          final urlOrServer =
              FloxIptvIngestionService.normalizeServerBase(rawUrlOrServer);

          final username =
              (map['username'] ?? map['user'] ?? '').toString().trim();
          final password =
              (map['password'] ?? map['pass'] ?? '').toString().trim();
          final macAddress = (map['macAddress'] ?? map['mac'] ?? '')
              .toString()
              .trim();
          final customHeader = (map['customHeader'] ?? '').toString().trim();
          final epgUrl = (map['epgUrl'] ?? '').toString().trim();

          final typeStr =
              (map['loginType'] ?? map['type'] ?? '').toString().toLowerCase();
          final lowerUrl = urlOrServer.toLowerCase();
          IptvSourceLoginType loginType = IptvSourceLoginType.fromUrl;
          if (typeStr.contains('xtream')) {
            loginType = IptvSourceLoginType.xtreamLogin;
          } else if (typeStr.contains('stalker')) {
            loginType = IptvSourceLoginType.stalkerLogin;
          } else if (typeStr.contains('m3u8')) {
            loginType = IptvSourceLoginType.m3u8Login;
          } else if (typeStr.contains('file')) {
            loginType = IptvSourceLoginType.fromFile;
          } else if (username.isNotEmpty &&
              password.isNotEmpty &&
              !lowerUrl.contains('get.php') &&
              !lowerUrl.contains('.m3u')) {
            loginType = IptvSourceLoginType.xtreamLogin;
          }

          final sanitized = loginType == IptvSourceLoginType.xtreamLogin
              ? FloxIptvIngestionService.sanitizeXtreamInputs(
                  serverUrl: urlOrServer,
                  username: username,
                  password: password,
                )
              : (
                  serverUrl: urlOrServer,
                  username: username,
                  password: password,
                  warning: null,
                  extractedFromInput: false,
                );
          final finalServer = sanitized.serverUrl.isNotEmpty
              ? sanitized.serverUrl
              : urlOrServer;
          final finalUser = sanitized.username;
          final finalPass = sanitized.password;

          final name = (map['name'] ??
                  Uri.tryParse(finalServer)?.host ??
                  'QR Playlist ${FloxSettingsStore.iptvSources.length + 1}')
              .toString()
              .trim();

          FloxSettingsStore.iptvSources.removeWhere(
            (existing) =>
                existing.loginType == loginType &&
                existing.serverOrUrl == finalServer &&
                existing.username == finalUser &&
                existing.macAddress == macAddress,
          );

          FloxSettingsStore.iptvSources.add(
            IptvPlaylistSource(
              id: 'qr_pl_${DateTime.now().microsecondsSinceEpoch}_$playlistsAdded',
              name: name.isEmpty ? 'QR Playlist' : name,
              loginType: loginType,
              serverOrUrl: finalServer,
              username: finalUser,
              password: finalPass,
              macAddress: macAddress,
              customHeader: customHeader,
              epgUrl: epgUrl,
              isEnabled: map['isEnabled'] != false,
            ),
          );
          playlistsAdded++;
        }
        if (playlistsAdded > 0) {
          FloxSettingsStore.syncIptvConnectionSummary();
        }
      }

      void applyServiceList(dynamic rawList, bool isTracker) {
        if (rawList is! List) return;
        for (final item in rawList) {
          if (item is! Map) continue;
          final map = Map<String, dynamic>.from(item);
          final targetId =
              (map['id'] ?? map['serviceId'] ?? map['service'] ?? '')
                  .toString()
                  .trim()
                  .toLowerCase();
          if (targetId.isEmpty) continue;

          if (targetId == 'tmdb') {
            final key = (map['apiKey'] ?? '').toString().trim();
            if (key.isNotEmpty) {
              FloxSettingsStore.tmdbApiKey = key;
              connectionsUpdated++;
            }
            continue;
          }

          for (final conn in FloxSettingsStore.connections) {
            final matchesId = conn.id.toLowerCase() == targetId ||
                conn.badgeCode.toLowerCase() == targetId ||
                conn.name.toLowerCase().contains(targetId);
            if (!matchesId) continue;

            if (map['apiKey'] != null) {
              conn.apiKey = map['apiKey'].toString().trim();
            }
            if (map['serverUrl'] != null) {
              conn.serverUrl = map['serverUrl'].toString().trim();
            }
            if (map['username'] != null) {
              conn.username = map['username'].toString().trim();
            }
            if (map['password'] != null) {
              conn.password = map['password'].toString().trim();
            }
            if (map['macAddress'] != null) {
              conn.macAddress = map['macAddress'].toString().trim();
            }
            conn.isConnected = map['isConnected'] == false
                ? false
                : (conn.apiKey.isNotEmpty ||
                    conn.serverUrl.isNotEmpty ||
                    conn.username.isNotEmpty);
            conn.statusText =
                conn.isConnected ? 'Connected via Config' : 'Not connected';

            if (isTracker) {
              trackersUpdated++;
            } else {
              connectionsUpdated++;
            }
            break;
          }
        }
      }

      applyServiceList(rootMap['connections'], false);
      applyServiceList(rootMap['trackers'], true);

      final addons = rootMap['addons'];
      if (addons is List) {
        for (final item in addons) {
          final map = item is Map
              ? Map<String, dynamic>.from(item)
              : <String, dynamic>{'url': item.toString()};
          final rawAddonUrl =
              (map['url'] ?? map['manifestUrl'] ?? '').toString().trim();
          final addonUrl =
              FloxExtensionItem.normalizeAddonUrl(rawAddonUrl);
          if (addonUrl.isEmpty) continue;

          if (addonUrl.endsWith('repo.json') || addonUrl.endsWith('CS.json')) {
            await installCloudStreamRepoUrl(
              addonUrl,
              customName: map['name']?.toString(),
            );
            csReposAdded++;
            continue;
          }

          String resolvedId = (map['id'] ??
                  'qr_addon_${DateTime.now().microsecondsSinceEpoch}_$addonsAdded')
              .toString();
          String resolvedName = (map['name'] ??
                  Uri.tryParse(addonUrl)?.host ??
                  'QR Addon ${addonsAdded + 1}')
              .toString()
              .trim();
          String resolvedVersion =
              (map['version'] ?? 'v1.0.0').toString().trim();
          String resolvedDesc =
              (map['description'] ?? 'Imported via Configurator')
                  .toString()
                  .trim();
          List<String> resolvedBadges = (map['badges'] as List?)
                  ?.map((e) => e.toString())
                  .toList() ??
              ['STREAMS'];
          List<String> resolvedResources = const [];
          List<String> resolvedTypes = const [];
          List<String> resolvedIdPrefixes = const [];

          try {
            final res = await FloxIptvIngestionService.resilientGet(
              addonUrl,
              timeout: const Duration(seconds: 6),
            );
            if (res.statusCode == 200) {
              final mData = jsonDecode(
                utf8.decode(res.bodyBytes, allowMalformed: true),
              );
              if (mData is Map<String, dynamic>) {
                final meta = FloxExtensionItem.parseStremioManifestMetadata(
                  mData,
                  fallbackId: resolvedId,
                  fallbackName: resolvedName,
                  fallbackVersion: resolvedVersion,
                  fallbackDescription: resolvedDesc,
                );
                resolvedId = meta.id;
                resolvedName = meta.name;
                resolvedVersion = meta.version;
                resolvedDesc = meta.description;
                resolvedBadges = meta.badges;
                resolvedResources = meta.resources;
                resolvedTypes = meta.types;
                resolvedIdPrefixes = meta.idPrefixes;
              }
            }
          } catch (_) {}

          final parsedItem = FloxExtensionItem(
            id: resolvedId,
            name: resolvedName,
            version: resolvedVersion,
            categoryLabel:
                (map['categoryLabel'] ?? 'Movie & Series').toString().trim(),
            badges: resolvedBadges,
            description: resolvedDesc,
            url: FloxExtensionItem.normalizeAddonUrl(addonUrl),
            sourceType: AddonSourceFilter.external,
            needsDebrid: map['needsDebrid'] == true ||
                resolvedBadges.any((b) => b.contains('STREAM')),
            isInstalled: true,
            isEnabled: map['isEnabled'] != false,
            resources: resolvedResources,
            types: resolvedTypes,
            idPrefixes: resolvedIdPrefixes,
          );

          AddonsRegistry.sharedStremioAddons.removeWhere(
            (existing) => existing.url == parsedItem.url,
          );
          AddonsRegistry.sharedStremioAddons.insert(0, parsedItem);
          addonsAdded++;
        }
      }

      final csRepos = rootMap['cloudstreamRepos'] ?? rootMap['repos'];
      if (csRepos is List) {
        for (final item in csRepos) {
          final repoUrl = item is String
              ? item.trim()
              : (item is Map ? (item['url'] ?? '').toString().trim() : '');
          final repoName =
              item is Map ? item['name']?.toString().trim() : null;
          if (repoUrl.isEmpty) continue;
          await installCloudStreamRepoUrl(repoUrl, customName: repoName);
          csReposAdded++;
        }
      }
    } else {
      final effectiveTarget = fallbackTarget == FloxQrTarget.all
          ? (trimmed.endsWith('repo.json') || trimmed.endsWith('CS.json')
              ? FloxQrTarget.cloudstream
              : FloxQrTarget.addon)
          : fallbackTarget;

      if (effectiveTarget == FloxQrTarget.playlist) {
        final normalized = FloxIptvIngestionService.normalizeServerBase(trimmed);
        final host = Uri.tryParse(normalized)?.host ?? 'QR Playlist';
        final extracted =
            FloxIptvIngestionService.extractXtreamCredentials(normalized);
        FloxSettingsStore.iptvSources.add(
          IptvPlaylistSource(
            id: 'qr_pl_${DateTime.now().microsecondsSinceEpoch}',
            name: host.isEmpty ? 'QR Playlist' : host,
            loginType: trimmed.toLowerCase().contains('m3u8')
                ? IptvSourceLoginType.m3u8Login
                : IptvSourceLoginType.fromUrl,
            serverOrUrl: normalized,
            username: extracted?.username ?? '',
            password: extracted?.password ?? '',
            isEnabled: true,
          ),
        );
        FloxSettingsStore.syncIptvConnectionSummary();
        playlistsAdded = 1;
      } else if (effectiveTarget == FloxQrTarget.cloudstream ||
          trimmed.endsWith('repo.json') ||
          trimmed.endsWith('CS.json')) {
        await installCloudStreamRepoUrl(trimmed);
        csReposAdded = 1;
      } else if (effectiveTarget == FloxQrTarget.addon) {
        final cleanAddonUrl = FloxExtensionItem.normalizeAddonUrl(trimmed);
        final host = Uri.tryParse(cleanAddonUrl)?.host ?? 'QR Addon';
        String id = 'qr_addon_${DateTime.now().microsecondsSinceEpoch}';
        String name = host.isEmpty ? 'QR Addon' : host;
        String version = 'v1.0.0';
        String desc = 'Imported via Configurator URL';
        List<String> badges = ['EXTERNAL', 'STREAMS'];
        List<String> resources = const [];
        List<String> types = const [];
        List<String> idPrefixes = const [];
        try {
          final res = await FloxIptvIngestionService.resilientGet(
            cleanAddonUrl,
            timeout: const Duration(seconds: 6),
          );
          if (res.statusCode == 200) {
            final mData = jsonDecode(
              utf8.decode(res.bodyBytes, allowMalformed: true),
            );
            if (mData is Map<String, dynamic>) {
              final meta = FloxExtensionItem.parseStremioManifestMetadata(
                mData,
                fallbackId: id,
                fallbackName: name,
                fallbackVersion: version,
                fallbackDescription: desc,
              );
              id = meta.id;
              name = meta.name;
              version = meta.version;
              desc = meta.description;
              badges = meta.badges;
              resources = meta.resources;
              types = meta.types;
              idPrefixes = meta.idPrefixes;
            }
          }
        } catch (_) {}
        final item = FloxExtensionItem(
          id: id,
          name: name,
          version: version,
          categoryLabel: 'Movie & Series',
          badges: badges,
          description: desc,
          url: cleanAddonUrl,
          sourceType: AddonSourceFilter.external,
          needsDebrid: true,
          isInstalled: true,
          isEnabled: true,
          resources: resources,
          types: types,
          idPrefixes: idPrefixes,
        );
        AddonsRegistry.sharedStremioAddons
            .removeWhere((a) => a.url == cleanAddonUrl);
        AddonsRegistry.sharedStremioAddons.insert(0, item);
        addonsAdded = 1;
      } else if (effectiveTarget == FloxQrTarget.connection ||
          effectiveTarget == FloxQrTarget.tracker) {
        return 'Paste a JSON payload with "id" and "apiKey" (or "serverUrl") to update a Connection or Tracker.';
      }
    }

    if (playlistsAdded > 0) {
      FloxIptvIngestionStore.clear();
    }
    await FloxProfileStorage.saveConnections();
    await FloxProfileStorage.saveAddons();
    AddonsRegistry.notifyChanged();
    FloxSettingsStore.notifySyncChanged();

    final parts = <String>[];
    if (playlistsAdded > 0) parts.add('$playlistsAdded playlist(s)');
    if (connectionsUpdated > 0) parts.add('$connectionsUpdated connection(s)');
    if (trackersUpdated > 0) parts.add('$trackersUpdated tracker(s)');
    if (addonsAdded > 0) parts.add('$addonsAdded addon(s)');
    if (csReposAdded > 0) parts.add('$csReposAdded CloudStream repo(s)');

    if (parts.isEmpty && syncedProfile != null) {
      return 'Synced profile "${syncedProfile.name}"!';
    }
    if (parts.isEmpty && linkedEmail.isNotEmpty) {
      return 'Linked OmiaTV account ($linkedEmail)!';
    }
    if (parts.isEmpty) {
      return 'No valid playlists, connections, trackers, addons, or CloudStream repos found.';
    }
    final prefix = linkedEmail.isNotEmpty ? '[$linkedEmail] ' : '';
    final profileLabel = syncedProfile != null
        ? 'profile "${syncedProfile.name}"'
        : 'active profile';
    return '${prefix}Imported ${parts.join(', ')} for $profileLabel!';
  }

  static Future<void> showImportDialog(
    BuildContext context, {
    FloxQrTarget initialTarget = FloxQrTarget.all,
    VoidCallback? onImported,
  }) async {
    final controller = TextEditingController();
    final inputFocus = FocusNode();
    final saveFocus = FocusNode();
    FloxQrTarget selectedTarget = initialTarget;
    bool isSaving = false;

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
          child: StatefulBuilder(
            builder: (context, setDialogState) {
          return Dialog(
            backgroundColor: const Color(0xFF131824),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: Colors.white12),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.qr_code_scanner_rounded,
                          color: Color(0xFF38BDF8),
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'QR / Payload Quick Import',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.sectionHeaderSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(
                            Icons.close_rounded,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Paste JSON or URL to import Playlists, Connections, Trackers, Stremio Addons, or CloudStream Repos.',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.62),
                        fontSize: FloxTypography.bodyTitleSize,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final entry in const [
                          (FloxQrTarget.all, 'All (JSON)'),
                          (FloxQrTarget.playlist, 'Playlists'),
                          (FloxQrTarget.connection, 'Connections'),
                          (FloxQrTarget.tracker, 'Trackers'),
                          (FloxQrTarget.addon, 'Addons'),
                          (FloxQrTarget.cloudstream, 'CloudStream Repo'),
                        ])
                          ChoiceChip(
                            label: Text(entry.$2),
                            selected: selectedTarget == entry.$1,
                            selectedColor: const Color(0xFF38BDF8),
                            backgroundColor: const Color(0xFF090B10),
                            labelStyle: TextStyle(
                              color: selectedTarget == entry.$1
                                  ? Colors.black
                                  : Colors.white70,
                              fontSize: FloxTypography.subtitleSize,
                              fontWeight: FontWeight.w800,
                            ),
                            onSelected: (_) =>
                                setDialogState(() => selectedTarget = entry.$1),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    FloxTvDialogTextField(
                      controller: controller,
                      focusNode: inputFocus,
                      nextFocusNode: saveFocus,
                      maxLines: 5,
                      textInputAction: TextInputAction.done,
                      hintText:
                          'Paste QR decoded JSON or a playlist / manifest.json / repo.json URL here...',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: FloxTypography.bodyTitleSize,
                        fontFamily: 'monospace',
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text(
                            'Cancel',
                            style: TextStyle(color: Colors.white70),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Focus(
                          focusNode: saveFocus,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFF43F5E),
                              foregroundColor: Colors.white,
                            ),
                            onPressed: isSaving
                                ? null
                                : () async {
                                    setDialogState(() => isSaving = true);
                                    final status = await applyPayload(
                                      rawPayload: controller.text,
                                      fallbackTarget: selectedTarget,
                                    );
                                    if (!ctx.mounted) return;
                                    Navigator.pop(ctx);
                                    onImported?.call();
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        backgroundColor: const Color(0xFF1A2030),
                                        content: Text(status),
                                      ),
                                    );
                                  },
                            icon: isSaving
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.download_done_rounded,
                                    size: 16),
                            label: const Text(
                              'Import & Save',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
      ),
      ),
    );
    controller.dispose();
    inputFocus.dispose();
    saveFocus.dispose();
  }
}