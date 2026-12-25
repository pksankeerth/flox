import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../flox_platform_io.dart' as flox_io;
import '../profile_storage.dart';
import '../settings_screen.dart';

class WebDavSyncConfig {
  final String fileUrl;
  final String username;
  final String password;
  final String lastSyncedAt;

  const WebDavSyncConfig({
    this.fileUrl = '',
    this.username = '',
    this.password = '',
    this.lastSyncedAt = '',
  });

  bool get isConfigured => fileUrl.trim().isNotEmpty;

  WebDavSyncConfig copyWith({
    String? fileUrl,
    String? username,
    String? password,
    String? lastSyncedAt,
  }) {
    return WebDavSyncConfig(
      fileUrl: fileUrl ?? this.fileUrl,
      username: username ?? this.username,
      password: password ?? this.password,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'fileUrl': fileUrl.trim(),
        'username': username.trim(),
        'password': password,
        'lastSyncedAt': lastSyncedAt.trim(),
      };

  factory WebDavSyncConfig.fromJson(Map<String, dynamic> json) {
    return WebDavSyncConfig(
      fileUrl: (json['fileUrl'] ?? '').toString().trim(),
      username: (json['username'] ?? '').toString().trim(),
      password: (json['password'] ?? '').toString(),
      lastSyncedAt: (json['lastSyncedAt'] ?? '').toString().trim(),
    );
  }
}

class WebDavSyncResult {
  final bool ok;
  final String message;
  final int statusCode;

  const WebDavSyncResult({
    required this.ok,
    required this.message,
    this.statusCode = 0,
  });
}

class WebDavSyncManager {
  WebDavSyncManager._();
  static final WebDavSyncManager instance = WebDavSyncManager._();

  static const String _prefsKey = 'flox_webdav_sync_creds_v1';
  static const String _diskFileName = 'flox_webdav_sync_creds.json';

  static String buildBasicAuthHeader(String username, String password) {
    final token = base64Encode(utf8.encode('${username.trim()}:$password'));
    return 'Basic $token';
  }

  static Uri _resolveRequestUri(String rawFileUrl) {
    final clean = rawFileUrl.trim();
    if (kIsWeb) {
      final proxy = FloxSettingsStore.webCorsProxyUrl.trim();
      if (proxy.isNotEmpty) {
        final sep = proxy.contains('?') ? '&' : '?';
        return Uri.parse('$proxy${sep}url=${Uri.encodeComponent(clean)}');
      }
    }
    return Uri.parse(clean);
  }

  static bool isValidConnectionsConfigJson(dynamic decoded) {
    if (decoded is! Map) return false;
    final map = Map<String, dynamic>.from(decoded);
    if (map['_schema'] == 'flox_connections_v1') return true;
    if (map['connections'] is Map) return true;
    if (map['_iptv_sources'] is List) return true;
    for (final conn in FloxSettingsStore.connections) {
      if (map.containsKey(conn.id) && map[conn.id] is Map) {
        return true;
      }
    }
    return false;
  }

  Future<WebDavSyncConfig> loadConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      var raw = prefs.getString(_prefsKey);
      if (raw == null || raw.trim().isEmpty) {
        final disk = await flox_io.readPersistentAppConfigFile(_diskFileName);
        if (disk != null && disk.trim().isNotEmpty) {
          raw = disk;
          await prefs.setString(_prefsKey, disk);
        }
      }
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return WebDavSyncConfig.fromJson(Map<String, dynamic>.from(decoded));
        }
      }
    } catch (_) {}
    return const WebDavSyncConfig();
  }

  Future<void> saveConfig(WebDavSyncConfig config) async {
    final encoded = const JsonEncoder.withIndent('  ').convert(config.toJson());
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, encoded);
    } catch (_) {}
    await flox_io.writePersistentAppConfigFile(_diskFileName, encoded);
  }

  Future<WebDavSyncResult> pullConfig({
    required String fileUrl,
    required String username,
    required String password,
    http.Client? client,
  }) async {
    final cleanUrl = fileUrl.trim();
    if (cleanUrl.isEmpty ||
        (!cleanUrl.startsWith('http://') && !cleanUrl.startsWith('https://'))) {
      return const WebDavSyncResult(
        ok: false,
        message: 'Enter a valid WebDAV file URL (https://.../flox_config.json).',
      );
    }

    final ownedClient = client == null;
    final httpClient = client ?? flox_io.createFloxHttpClient();
    try {
      final headers = <String, String>{
        'Accept': 'application/json',
        'Cache-Control': 'no-cache, no-store, must-revalidate',
      };
      if (username.trim().isNotEmpty || password.isNotEmpty) {
        headers['Authorization'] = buildBasicAuthHeader(username, password);
      }

      final res = await httpClient
          .get(_resolveRequestUri(cleanUrl), headers: headers)
          .timeout(const Duration(seconds: 20));

      if (res.statusCode == 401 || res.statusCode == 403) {
        return WebDavSyncResult(
          ok: false,
          statusCode: res.statusCode,
          message:
              'WebDAV authentication failed (HTTP ${res.statusCode}). Check Username & App Password.',
        );
      }
      if (res.statusCode == 404) {
        return const WebDavSyncResult(
          ok: false,
          statusCode: 404,
          message:
              'Config file not found on WebDAV server (HTTP 404). Backup from a configured device first.',
        );
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return WebDavSyncResult(
          ok: false,
          statusCode: res.statusCode,
          message: 'WebDAV pull failed (HTTP ${res.statusCode}).',
        );
      }

      final bodyText = utf8.decode(res.bodyBytes, allowMalformed: true).trim();
      if (bodyText.isEmpty) {
        return const WebDavSyncResult(
          ok: false,
          statusCode: 200,
          message: 'Remote flox_config.json is empty.',
        );
      }

      dynamic decoded;
      try {
        decoded = jsonDecode(bodyText);
      } catch (_) {
        return const WebDavSyncResult(
          ok: false,
          statusCode: 200,
          message: 'Remote file is not valid JSON.',
        );
      }

      if (!isValidConnectionsConfigJson(decoded)) {
        return const WebDavSyncResult(
          ok: false,
          statusCode: 200,
          message: 'Invalid OmiaTV connections config structure.',
        );
      }

      final configMap = Map<String, dynamic>.from(decoded as Map);
      final updatedCount = await FloxProfileStorage.applyMasterConnectionsConfig(
        configMap,
        persist: true,
        hydrateIptvCache: true,
      );

      final nowIso = DateTime.now().toIso8601String();
      await saveConfig(
        WebDavSyncConfig(
          fileUrl: cleanUrl,
          username: username.trim(),
          password: password,
          lastSyncedAt: nowIso,
        ),
      );
      FloxSettingsStore.notifySyncChanged();

      return WebDavSyncResult(
        ok: true,
        statusCode: res.statusCode,
        message:
            'Pulled WebDAV config ($updatedCount service(s), ${FloxSettingsStore.iptvSources.length} IPTV playlist(s)).',
      );
    } catch (e) {
      return WebDavSyncResult(
        ok: false,
        message: 'WebDAV pull error: $e',
      );
    } finally {
      if (ownedClient) httpClient.close();
    }
  }

  Future<WebDavSyncResult> pushConfig({
    required String fileUrl,
    required String username,
    required String password,
    http.Client? client,
  }) async {
    final cleanUrl = fileUrl.trim();
    if (cleanUrl.isEmpty ||
        (!cleanUrl.startsWith('http://') && !cleanUrl.startsWith('https://'))) {
      return const WebDavSyncResult(
        ok: false,
        message: 'Enter a valid WebDAV file URL (https://.../flox_config.json).',
      );
    }

    final ownedClient = client == null;
    final httpClient = client ?? flox_io.createFloxHttpClient();
    try {
      await FloxProfileStorage.saveConnections();
      final masterMap = FloxProfileStorage.exportMasterConnectionsConfig();
      final formattedJson =
          const JsonEncoder.withIndent('  ').convert(masterMap);

      final headers = <String, String>{
        'Content-Type': 'application/json; charset=utf-8',
      };
      if (username.trim().isNotEmpty || password.isNotEmpty) {
        headers['Authorization'] = buildBasicAuthHeader(username, password);
      }

      final res = await httpClient
          .put(
            _resolveRequestUri(cleanUrl),
            headers: headers,
            body: utf8.encode(formattedJson),
          )
          .timeout(const Duration(seconds: 20));

      if (res.statusCode == 401 || res.statusCode == 403) {
        return WebDavSyncResult(
          ok: false,
          statusCode: res.statusCode,
          message:
              'WebDAV authentication failed (HTTP ${res.statusCode}). Check Username & App Password.',
        );
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return WebDavSyncResult(
          ok: false,
          statusCode: res.statusCode,
          message: 'WebDAV backup failed (HTTP ${res.statusCode}).',
        );
      }

      final nowIso = DateTime.now().toIso8601String();
      await saveConfig(
        WebDavSyncConfig(
          fileUrl: cleanUrl,
          username: username.trim(),
          password: password,
          lastSyncedAt: nowIso,
        ),
      );

      final connectedCount =
          FloxSettingsStore.connections.where((c) => c.isConnected).length;
      return WebDavSyncResult(
        ok: true,
        statusCode: res.statusCode,
        message:
            'Backed up $connectedCount connected service(s) & ${FloxSettingsStore.iptvSources.length} IPTV playlist(s) to WebDAV!',
      );
    } catch (e) {
      return WebDavSyncResult(
        ok: false,
        message: 'WebDAV push error: $e',
      );
    } finally {
      if (ownedClient) httpClient.close();
    }
  }
}
