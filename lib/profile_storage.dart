import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'addons_screen.dart';
import 'flox_platform_io.dart' as flox_io;
import 'iptv_ingestion.dart';
import 'services/firebase_vault_service.dart';
import 'services/home_layout_store.dart';
import 'services/parental_control_service.dart';
import 'services/watchlist_repository.dart';
import 'settings_screen.dart';
import 'settings_theme_store.dart';

enum ProfileRole {
  admin,
  member,
  kid,
}

class FloxProfile {
  final String id;
  final String name;
  final String tag;
  final ProfileRole role;
  final String? pin;
  final String? pinSalt;
  final String? pinHash;
  final bool isDisabled;
  final bool isAdultUnlocked;
  final int color1Value;
  final int color2Value;
  final int iconCodePoint;
  final String avatarId;
  final String customAvatarPath;
  final Map<String, bool> pagesConfig;
  final Map<String, bool> abilities;
  final List<String> allowedAddonIds;
  final List<String> allowedConnectionIds;
  final String maxRating;
  final List<String> blockedGenres;
  final bool lockOnResume;
  final int autoLockMinutes;
  final String updatedAt;

  const FloxProfile({
    required this.id,
    required this.name,
    required this.tag,
    required this.role,
    this.pin,
    this.pinSalt,
    this.pinHash,
    this.isDisabled = false,
    this.isAdultUnlocked = false,
    required this.color1Value,
    required this.color2Value,
    required this.iconCodePoint,
    this.avatarId = 'fox',
    this.customAvatarPath = '',
    this.pagesConfig = const {
      'keywordSearch': true,
      'floxTv': true,
      'liveTv': true,
      'youtube': true,
    },
    this.abilities = const {
      'downloadRecord': true,
      'remote': true,
      'manageOwnSources': true,
      'cloudFiles': true,
    },
    this.allowedAddonIds = const [],
    this.allowedConnectionIds = const [],
    this.maxRating = '',
    this.blockedGenres = const [],
    this.lockOnResume = false,
    this.autoLockMinutes = 15,
    this.updatedAt = '',
  });

  bool get hasPin =>
      (pin != null && pin!.trim().isNotEmpty) ||
      ((pinHash != null && pinHash!.trim().isNotEmpty) &&
          (pinSalt != null && pinSalt!.trim().isNotEmpty));

  /// Non-Kid adult profiles without a PIN have all tiers unlocked; PIN-protected
  /// profiles require PIN unlock before accessing 17+/18+ or unrestricted content.
  bool get canAccessAdultGenres =>
      role != ProfileRole.kid && (!hasPin || isAdultUnlocked);

  FloxProfile copyWith({
    String? id,
    String? name,
    String? tag,
    ProfileRole? role,
    String? pin,
    String? pinSalt,
    String? pinHash,
    bool clearPin = false,
    bool? isDisabled,
    bool? isAdultUnlocked,
    int? color1Value,
    int? color2Value,
    int? iconCodePoint,
    String? avatarId,
    String? customAvatarPath,
    Map<String, bool>? pagesConfig,
    Map<String, bool>? abilities,
    List<String>? allowedAddonIds,
    List<String>? allowedConnectionIds,
    String? maxRating,
    List<String>? blockedGenres,
    bool? lockOnResume,
    int? autoLockMinutes,
    String? updatedAt,
  }) {
    return FloxProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      tag: tag ?? this.tag,
      role: role ?? this.role,
      pin: clearPin ? null : (pin ?? this.pin),
      pinSalt: clearPin ? null : (pinSalt ?? this.pinSalt),
      pinHash: clearPin ? null : (pinHash ?? this.pinHash),
      isDisabled: isDisabled ?? this.isDisabled,
      isAdultUnlocked: isAdultUnlocked ?? this.isAdultUnlocked,
      color1Value: color1Value ?? this.color1Value,
      color2Value: color2Value ?? this.color2Value,
      iconCodePoint: iconCodePoint ?? this.iconCodePoint,
      avatarId: avatarId ?? this.avatarId,
      customAvatarPath: customAvatarPath ?? this.customAvatarPath,
      pagesConfig: pagesConfig ?? this.pagesConfig,
      abilities: abilities ?? this.abilities,
      allowedAddonIds: allowedAddonIds ?? this.allowedAddonIds,
      allowedConnectionIds: allowedConnectionIds ?? this.allowedConnectionIds,
      maxRating: maxRating ?? this.maxRating,
      blockedGenres: blockedGenres ?? this.blockedGenres,
      lockOnResume: lockOnResume ?? this.lockOnResume,
      autoLockMinutes: autoLockMinutes ?? this.autoLockMinutes,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'tag': tag,
        'role': role.name,
        'isKids': role == ProfileRole.kid,
        'pin': pin,
        if (pinSalt != null && pinSalt!.isNotEmpty) 'pinSalt': pinSalt,
        if (pinHash != null && pinHash!.isNotEmpty) 'pinHash': pinHash,
        'isDisabled': isDisabled,
        'isAdultUnlocked': isAdultUnlocked,
        'color1Value': color1Value,
        'color2Value': color2Value,
        'iconCodePoint': iconCodePoint,
        'avatarId': avatarId,
        'customAvatarPath': customAvatarPath,
        'pagesConfig': pagesConfig,
        'abilities': abilities,
        'allowedAddonIds': allowedAddonIds,
        'allowedConnectionIds': allowedConnectionIds,
        if (maxRating.isNotEmpty) 'maxRating': maxRating,
        if (blockedGenres.isNotEmpty) 'blockedGenres': blockedGenres,
        'lockOnResume': lockOnResume,
        'autoLockMinutes': autoLockMinutes,
        if (updatedAt.isNotEmpty) 'updatedAt': updatedAt,
      };

  factory FloxProfile.fromJson(Map<String, dynamic> json) {
    final roleName = (json['role'] ?? (json['isKids'] == true ? 'kid' : 'member'))
        .toString();
    final role = ProfileRole.values.firstWhere(
      (r) => r.name == roleName,
      orElse: () =>
          json['isKids'] == true ? ProfileRole.kid : ProfileRole.member,
    );
    return FloxProfile(
      id: (json['id'] ?? 'admin').toString(),
      name: (json['name'] ?? 'Profile').toString(),
      tag: (json['tag'] ?? 'Member').toString(),
      role: role,
      pin: json['pin'] as String?,
      pinSalt: json['pinSalt'] as String?,
      pinHash: json['pinHash'] as String?,
      isDisabled: json['isDisabled'] == true,
      isAdultUnlocked: json['isAdultUnlocked'] == true,
      color1Value: (json['color1Value'] as int?) ?? 0xFFF43F5E,
      color2Value: (json['color2Value'] as int?) ?? 0xFFFB7185,
      iconCodePoint:
          (json['iconCodePoint'] as int?) ?? Icons.person_rounded.codePoint,
      avatarId: (json['avatarId'] ?? 'fox').toString(),
      customAvatarPath: (json['customAvatarPath'] ?? '').toString(),
      pagesConfig: (json['pagesConfig'] is Map)
          ? (json['pagesConfig'] as Map)
              .map((k, v) => MapEntry(k.toString(), v == true))
          : {
              'keywordSearch': true,
              'floxTv': true,
              'liveTv': true,
              'youtube': role != ProfileRole.kid,
            },
      abilities: (json['abilities'] is Map)
          ? (json['abilities'] as Map)
              .map((k, v) => MapEntry(k.toString(), v == true))
          : {
              'downloadRecord': role != ProfileRole.kid,
              'remote': true,
              'manageOwnSources': role == ProfileRole.admin,
              'cloudFiles': role != ProfileRole.kid,
            },
      allowedAddonIds: (json['allowedAddonIds'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      allowedConnectionIds: (json['allowedConnectionIds'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      maxRating: (json['maxRating'] ?? '').toString().trim().toUpperCase(),
      blockedGenres: (json['blockedGenres'] as List?)
              ?.map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList() ??
          const [],
      lockOnResume: json['lockOnResume'] == true,
      autoLockMinutes: (json['autoLockMinutes'] as int?) ?? 15,
      updatedAt: (json['updatedAt'] ?? '').toString(),
    );
  }
}

class FloxProfileStorage {
  static String activeProfileId = 'admin';
  static List<FloxProfile> cachedProfiles = [];
  static final ValueNotifier<FloxProfile?> activeProfileNotifier =
      ValueNotifier<FloxProfile?>(null);
  static final ValueNotifier<List<FloxProfile>> profilesListNotifier =
      ValueNotifier<List<FloxProfile>>([]);

  static void _emitActiveProfile({bool forceNotify = false}) {
    for (final p in cachedProfiles) {
      if (p.id == activeProfileId) {
        activeProfileNotifier.value = forceNotify ? p.copyWith() : p;
        ParentalControlService.instance.syncFromProfile(p);
        return;
      }
    }
    if (cachedProfiles.isNotEmpty) {
      final first = cachedProfiles.first;
      activeProfileNotifier.value = forceNotify ? first.copyWith() : first;
      ParentalControlService.instance.syncFromProfile(first);
    } else {
      ParentalControlService.instance.syncFromProfile(null);
    }
  }

  static const String _profilesListKey = 'flox_profiles_list_v2';
  static const String _profileOrderKey = 'flox_profile_order_v1';
  static const String _lastProfileIdKey = 'flox_last_active_profile_id_v2';
  static const String _deletedProfilesKey = 'flox_deleted_profiles_v1';

  static String get _connectionsKey => 'flox_${activeProfileId}_connections';
  static String get _persistentConfigFileName =>
      'flox_config_$activeProfileId.json';
  static String get _addonsKey => 'flox_${activeProfileId}_addons';
  static String get _enginesKey => 'flox_${activeProfileId}_torrent_engines';
  static String get _reposKey => 'flox_${activeProfileId}_cs_repos';
  static String get _playerModeKey => 'flox_${activeProfileId}_player_mode';
  static String get _extendedKey => 'flox_${activeProfileId}_extended_settings';

  static List<FloxProfile> defaultProfiles() => [
        FloxProfile(
          id: 'admin',
          name: 'Admin',
          tag: 'Admin • Parental Safe',
          role: ProfileRole.admin,
          isAdultUnlocked: false,
          color1Value: 0xFFF43F5E,
          color2Value: 0xFFFB7185,
          iconCodePoint: Icons.admin_panel_settings_rounded.codePoint,
        ),
        FloxProfile(
          id: 'kids',
          name: 'Kids',
          tag: 'Kid • PG & Family',
          role: ProfileRole.kid,
          color1Value: 0xFF34D399,
          color2Value: 0xFF10B981,
          iconCodePoint: Icons.child_care_rounded.codePoint,
        ),
      ];

  static Future<List<FloxProfile>> loadProfiles({
    bool allowEmpty = false,
    bool forceReload = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (forceReload) {
      await prefs.reload().timeout(const Duration(seconds: 2));
    }
    final raw = prefs.getString(_profilesListKey);
    if (raw == null || raw.isEmpty) {
      final defaults = defaultProfiles();
      cachedProfiles = defaults;
      await saveProfiles(defaults, triggerCloudSync: false);
      return defaults;
    }

    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      final parsed = decoded
          .map((e) => FloxProfile.fromJson(e as Map<String, dynamic>))
          .toList();
      if (parsed.isEmpty) {
        if (allowEmpty) {
          cachedProfiles = [];
          profilesListNotifier.value = [];
          return [];
        }
        final defaults = defaultProfiles();
        cachedProfiles = defaults;
        await saveProfiles(defaults, triggerCloudSync: false);
        return defaults;
      }
      final savedOrder = prefs.getStringList(_profileOrderKey);
      if (savedOrder != null && savedOrder.isNotEmpty) {
        final byId = {for (final p in parsed) p.id: p};
        final ordered = <FloxProfile>[];
        for (final id in savedOrder) {
          final match = byId.remove(id);
          if (match != null) ordered.add(match);
        }
        ordered.addAll(byId.values);
        cachedProfiles = ordered;
        return ordered;
      }
      cachedProfiles = parsed;
      return parsed;
    } catch (_) {
      final defaults = defaultProfiles();
      cachedProfiles = defaults;
      return defaults;
    }
  }

  static Future<void> saveProfiles(
    List<FloxProfile> profiles, {
    bool triggerCloudSync = true,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final stamped = profiles
        .map((p) => (triggerCloudSync || p.updatedAt.isEmpty)
            ? p.copyWith(updatedAt: nowIso)
            : p)
        .toList();
    cachedProfiles = List<FloxProfile>.from(stamped);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _profilesListKey,
      jsonEncode(stamped.map((p) => p.toJson()).toList()),
    );
    await prefs.setStringList(
      _profileOrderKey,
      stamped.map((p) => p.id).toList(),
    );
    profilesListNotifier.value = List<FloxProfile>.from(stamped);
    _emitActiveProfile();
    if (triggerCloudSync) {
      FloxFirebaseVaultService.instance.scheduleBackgroundPush();
    }
  }

  static Future<FloxProfile?> getActiveProfile() async {
    final list =
        cachedProfiles.isNotEmpty ? cachedProfiles : await loadProfiles();
    final prefs = await SharedPreferences.getInstance();
    final savedId = prefs.getString(_lastProfileIdKey) ?? activeProfileId;
    for (final p in list) {
      if (p.id == savedId) {
        activeProfileNotifier.value = p;
        return p;
      }
    }
    final fallback = list.isNotEmpty ? list.first : null;
    if (fallback != null) {
      activeProfileNotifier.value = fallback;
    }
    return fallback;
  }

  static void setActiveProfileInMemory(
    FloxProfile profile, {
    bool allowAdult = false,
  }) {
    final normalizedId = profile.id.toLowerCase().replaceAll(' ', '_');
    activeProfileId = normalizedId;
    if (cachedProfiles.isNotEmpty) {
      cachedProfiles = cachedProfiles
          .map(
            (p) => p.id == profile.id
                ? p.copyWith(isAdultUnlocked: allowAdult)
                : (p.isAdultUnlocked ? p.copyWith(isAdultUnlocked: false) : p),
          )
          .toList();
    }
    final active = profile.copyWith(isAdultUnlocked: allowAdult);
    activeProfileNotifier.value = active;
    ParentalControlService.instance.syncFromProfile(active);
    ParentalControlService.instance.setAdultUnlocked(allowAdult);
  }

  static Future<void> setAdultUnlocked(String profileId, bool unlocked) async {
    final list =
        cachedProfiles.isNotEmpty ? cachedProfiles : await loadProfiles();
    final updated = list
        .map((p) => p.id == profileId ? p.copyWith(isAdultUnlocked: unlocked) : p)
        .toList();
    await saveProfiles(updated);
  }

  static bool verifyProfilePin(FloxProfile profile, String enteredPin) {
    final clean = enteredPin.trim();
    if (clean.isEmpty) return false;
    final raw = (profile.pin ?? '').trim();
    if (raw.isNotEmpty && clean == raw) return true;
    final hash = (profile.pinHash ?? '').trim();
    final salt = (profile.pinSalt ?? '').trim();
    if (hash.isNotEmpty && salt.isNotEmpty) {
      return computeSaltedPinHash(clean, salt) == hash;
    }
    return false;
  }

  static Future<void> setProfileMaxRating(
    String profileId,
    String maxRating,
  ) async {
    final list =
        cachedProfiles.isNotEmpty ? cachedProfiles : await loadProfiles();
    final normalized = maxRating.trim().toUpperCase();
    final updated = list
        .map((p) => p.id == profileId ? p.copyWith(maxRating: normalized) : p)
        .toList();
    await saveProfiles(updated);
  }

  static Future<void> loadForProfile(
    String profileId, {
    bool forceReload = false,
  }) async {
    final normalizedId = profileId.toLowerCase().replaceAll(' ', '_');
    final prefs = await SharedPreferences.getInstance();
    if (forceReload) {
      try {
        await prefs.reload().timeout(const Duration(seconds: 2));
      } catch (_) {}
    }

    // Immediately reset adult unlock state when switching profiles so the
    // newly selected profile starts locked unless explicitly PIN-verified.
    if (cachedProfiles.any((p) => p.isAdultUnlocked)) {
      final resetList = cachedProfiles
          .map((p) => p.isAdultUnlocked ? p.copyWith(isAdultUnlocked: false) : p)
          .toList();
      await saveProfiles(resetList, triggerCloudSync: false);
    }

    activeProfileId = normalizedId;
    await prefs.setString(_lastProfileIdKey, activeProfileId);
    _emitActiveProfile();

    // 1. Restore saved Default Player Mode
    final savedPlayerIdx = prefs.getInt(_playerModeKey);
    if (savedPlayerIdx != null &&
        savedPlayerIdx >= 0 &&
        savedPlayerIdx < DefaultPlayerMode.values.length) {
      FloxSettingsStore.defaultPlayer =
          DefaultPlayerMode.values[savedPlayerIdx];
    } else {
      FloxSettingsStore.defaultPlayer = DefaultPlayerMode.floxBuiltIn;
    }

    // 2. Reset all connections first, then restore saved ones + IPTV sources
    for (final conn in FloxSettingsStore.connections) {
      conn.apiKey = '';
      conn.serverUrl = '';
      conn.username = '';
      conn.password = '';
      conn.macAddress = '';
      conn.isConnected = false;
      conn.statusText = 'Not connected';
    }
    FloxSettingsStore.iptvSources.clear();
    FloxIptvIngestionStore.clear();
    FloxSettingsStore.tmdbApiKey = '';
    FloxSettingsStore.geminiApiKey = '';
    FloxSettingsStore.linkedAccountEmail = '';
    FloxSettingsStore.linkedDeviceLabel = 'Fire TV (AFTKA)';
    FloxSettingsStore.lastSyncedAt = '';
    FloxSettingsStore.lastSyncUpdatedAt = '';
    FloxSettingsStore.webCorsProxyUrl = '';

    var rawConnJson = '';
    try {
      rawConnJson = prefs.getString(_connectionsKey) ?? '';
    } on PlatformException catch (e) {
      debugPrint('Keystore/Prefs read warning for $_connectionsKey: $e');
    } catch (e) {
      debugPrint('Prefs read warning for $_connectionsKey: $e');
    }
    if (rawConnJson.isEmpty) {
      final diskBackup =
          await flox_io.readPersistentAppConfigFile(_persistentConfigFileName);
      if (diskBackup != null && diskBackup.isNotEmpty) {
        rawConnJson = diskBackup;
        try {
          await prefs.setString(_connectionsKey, diskBackup);
        } catch (_) {}
      }
    }
    if (rawConnJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawConnJson) as Map<String, dynamic>;
        await applyMasterConnectionsConfig(
          decoded,
          persist: false,
          hydrateIptvCache: true,
          profileIdForCache: normalizedId,
        );
      } catch (_) {}
    }

    // 3. Restore saved Addons, Torrent Engines, and CloudStream Repos
    List<FloxExtensionItem>? _decodeAddonList(String? raw) {
      if (raw == null || raw.isEmpty) return null;
      try {
        final list = jsonDecode(raw) as List<dynamic>;
        return list
            .map((e) => FloxExtensionItem.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {
        return null;
      }
    }

    AddonsRegistry.resetToDefaults();

    final restoredAddons = _decodeAddonList(prefs.getString(_addonsKey));
    if (restoredAddons != null && restoredAddons.isNotEmpty) {
      AddonsRegistry.mergeRestoredList(
        AddonsRegistry.sharedStremioAddons,
        AddonsRegistry.defaultStremioAddons(),
        restoredAddons,
      );
    }

    final restoredEngines = _decodeAddonList(prefs.getString(_enginesKey));
    if (restoredEngines != null && restoredEngines.isNotEmpty) {
      AddonsRegistry.mergeRestoredList(
        AddonsRegistry.sharedTorrentEngines,
        AddonsRegistry.defaultTorrentEngines(),
        restoredEngines,
      );
    }

    final restoredRepos = _decodeAddonList(prefs.getString(_reposKey));
    if (restoredRepos != null && restoredRepos.isNotEmpty) {
      AddonsRegistry.mergeRestoredList(
        AddonsRegistry.sharedCloudStreamRepos,
        AddonsRegistry.defaultCloudStreamRepos(),
        restoredRepos,
      );
    }

    AddonsRegistry.notifyChanged();
    unawaited(AddonsRegistry.refreshInstalledAndExternalAddons());

    final rawExtended = _safePrefsGetString(prefs, _extendedKey);
    if (rawExtended != null && rawExtended.isNotEmpty) {
      try {
        final decodedExt = jsonDecode(rawExtended);
        if (decodedExt is Map<String, dynamic>) {
          FloxExtendedSettingsStore.loadFromJson(decodedExt);
        }
      } catch (_) {}
    } else {
      FloxExtendedSettingsStore.resetAppearanceEverything();
      FloxExtendedSettingsStore.restoreMetadataDefaults();
    }

    // 4. Restore watchlist quickly (bounded) and check external backup non-blocking
    // so profile selection never hangs waiting on Android storage/SAF I/O.
    try {
      await FloxWatchlistRepository.instance
          .load(prefs: prefs)
          .timeout(const Duration(seconds: 3));
    } catch (e) {
      debugPrint('Watchlist load skipped/timed out: $e');
    }
    if (!hasAnyConfiguredConnection()) {
      unawaited(
        tryRestoreFromExternalBackup(persist: true)
            .timeout(const Duration(seconds: 3), onTimeout: () => false)
            .catchError((Object e) {
          debugPrint('Background backup restore skipped: $e');
          return false;
        }),
      );
    }
  }

  static String? _safePrefsGetString(SharedPreferences prefs, String key) {
    try {
      return prefs.getString(key);
    } on PlatformException catch (e) {
      debugPrint('Keystore/Prefs read warning ($key): $e');
      return null;
    } catch (e) {
      debugPrint('Prefs read warning ($key): $e');
      return null;
    }
  }

  static bool hasAnyConfiguredConnection() {
    if (normalizeTmdbCredential(FloxSettingsStore.tmdbApiKey).isNotEmpty ||
        normalizeGeminiCredential(FloxSettingsStore.geminiApiKey).isNotEmpty) {
      return true;
    }
    if (FloxSettingsStore.iptvSources.isNotEmpty) return true;
    for (final conn in FloxSettingsStore.connections) {
      if (conn.isConnected ||
          conn.apiKey.trim().isNotEmpty ||
          conn.serverUrl.trim().isNotEmpty) {
        return true;
      }
    }
    return false;
  }

  static Future<bool> tryRestoreFromExternalBackup({
    bool persist = true,
  }) async {
    try {
      final raw = await flox_io.readExternalConnectionsBackup();
      if (raw == null || raw.trim().isEmpty) return false;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return false;
      final count = await restoreConnectionsFromBackupMap(
        Map<String, dynamic>.from(decoded),
        persist: persist,
      );
      return count > 0 || hasAnyConfiguredConnection();
    } catch (e) {
      debugPrint('External backup restore warning: $e');
      return false;
    }
  }

  static const List<String> _tmdbPrefsKeys = [
    'tmdb_api_key',
    'tmdbApiKey',
    'settings_tmdb_api_key',
  ];

  static const List<String> _geminiPrefsKeys = [
    'gemini_api_key',
    'geminiApiKey',
    'settings_gemini_api_key',
  ];

  static String normalizeGeminiCredential(String raw) {
    return raw.trim().replaceAll(RegExp(r'[\r\n\t ]+'), '').trim();
  }

  static String extractGeminiKeyFromMap(Map<String, dynamic> map) {
    final candidates = <Object?>[
      map['_gemini_api_key'],
      map['geminiApiKey'],
      map['gemini_api_key'],
      map['settings_gemini_api_key'],
      if (map['metadata'] is Map) ...[
        (map['metadata'] as Map)['geminiApiKey'],
        (map['metadata'] as Map)['gemini_api_key'],
      ],
    ];
    for (final c in candidates) {
      if (c == null) continue;
      final clean = normalizeGeminiCredential(c.toString());
      if (clean.isNotEmpty) return clean;
    }
    return '';
  }

  static Future<String> hydrateGeminiApiKeyFromPrefs({
    SharedPreferences? prefs,
  }) async {
    final current = normalizeGeminiCredential(FloxSettingsStore.geminiApiKey);
    if (current.isNotEmpty) {
      FloxSettingsStore.geminiApiKey = current;
      return current;
    }
    try {
      final p = prefs ?? await SharedPreferences.getInstance();
      for (final k in _geminiPrefsKeys) {
        final raw = p.getString(k);
        if (raw != null && raw.trim().isNotEmpty) {
          final clean = normalizeGeminiCredential(raw);
          if (clean.isNotEmpty) {
            FloxSettingsStore.geminiApiKey = clean;
            await mirrorGeminiKeyToPrefs(clean, prefs: p);
            return clean;
          }
        }
      }
      final connRaw = p.getString(_connectionsKey);
      if (connRaw != null && connRaw.isNotEmpty) {
        final dec = jsonDecode(connRaw);
        if (dec is Map) {
          final found = extractGeminiKeyFromMap(Map<String, dynamic>.from(dec));
          if (found.isNotEmpty) {
            FloxSettingsStore.geminiApiKey = found;
            await mirrorGeminiKeyToPrefs(found, prefs: p);
            return found;
          }
        }
      }
    } catch (_) {}
    return '';
  }

  static Future<void> mirrorGeminiKeyToPrefs(
    String rawKey, {
    SharedPreferences? prefs,
  }) async {
    final clean = normalizeGeminiCredential(rawKey);
    FloxSettingsStore.geminiApiKey = clean;
    try {
      final p = prefs ?? await SharedPreferences.getInstance();
      for (final k in _geminiPrefsKeys) {
        if (clean.isNotEmpty) {
          await p.setString(k, clean);
        } else {
          await p.remove(k);
        }
      }
    } catch (_) {}
  }

  /// Trims whitespace/newlines and optional leading `Bearer ` from a saved TMDB
  /// v3 API key or v4 JWT bearer token.
  static String normalizeTmdbCredential(String raw) {
    var v = raw.trim();
    if (v.toLowerCase().startsWith('bearer ')) {
      v = v.substring(7).trim();
    }
    return v.replaceAll(RegExp(r'[\r\n\t ]+'), '').trim();
  }

  /// Extracts a TMDB API key / v4 token from any supported map layout
  /// (`_tmdb_api_key`, `tmdbApiKey`, `tmdb_api_key`, or `metadata.tmdbApiKey`).
  static String extractTmdbKeyFromMap(Map<String, dynamic> map) {
    final candidates = <Object?>[
      map['_tmdb_api_key'],
      map['tmdbApiKey'],
      map['tmdb_api_key'],
      map['settings_tmdb_api_key'],
      if (map['metadata'] is Map) ...[
        (map['metadata'] as Map)['tmdbApiKey'],
        (map['metadata'] as Map)['tmdb_api_key'],
      ],
    ];
    for (final c in candidates) {
      if (c == null) continue;
      final clean = normalizeTmdbCredential(c.toString());
      if (clean.isNotEmpty) return clean;
    }
    return '';
  }

  /// Resolves the active TMDB key across in-memory `FloxSettingsStore`,
  /// `SharedPreferences` (`tmdb_api_key`, `tmdbApiKey`, `settings_tmdb_api_key`),
  /// and persisted profile connections JSON, synchronizing it into memory.
  static Future<String> hydrateTmdbApiKeyFromPrefs({
    SharedPreferences? prefs,
  }) async {
    final current = normalizeTmdbCredential(FloxSettingsStore.tmdbApiKey);
    if (current.isNotEmpty) {
      FloxSettingsStore.tmdbApiKey = current;
      return current;
    }
    try {
      final p = prefs ?? await SharedPreferences.getInstance();
      for (final k in _tmdbPrefsKeys) {
        final raw = p.getString(k);
        if (raw != null && raw.trim().isNotEmpty) {
          final clean = normalizeTmdbCredential(raw);
          if (clean.isNotEmpty) {
            FloxSettingsStore.tmdbApiKey = clean;
            await mirrorTmdbKeyToPrefs(clean, prefs: p);
            return clean;
          }
        }
      }
      // Also scan profile connection blobs in SharedPreferences if present
      final connRaw = p.getString(_connectionsKey);
      if (connRaw != null && connRaw.isNotEmpty) {
        final dec = jsonDecode(connRaw);
        if (dec is Map) {
          final found = extractTmdbKeyFromMap(Map<String, dynamic>.from(dec));
          if (found.isNotEmpty) {
            FloxSettingsStore.tmdbApiKey = found;
            await mirrorTmdbKeyToPrefs(found, prefs: p);
            return found;
          }
        }
      }
    } catch (_) {}
    return '';
  }

  static Future<void> mirrorTmdbKeyToPrefs(
    String rawKey, {
    SharedPreferences? prefs,
  }) async {
    final clean = normalizeTmdbCredential(rawKey);
    FloxSettingsStore.tmdbApiKey = clean;
    try {
      final p = prefs ?? await SharedPreferences.getInstance();
      for (final k in _tmdbPrefsKeys) {
        if (clean.isNotEmpty) {
          await p.setString(k, clean);
        } else {
          await p.remove(k);
        }
      }
    } catch (_) {}
  }

  static Map<String, dynamic> exportMasterConnectionsConfig({
    bool omitEmpty = false,
  }) {
    final Map<String, dynamic> out = {
      '_schema': 'flox_connections_v1',
      '_exported_at': DateTime.now().toUtc().toIso8601String(),
      '_profile_id': activeProfileId,
    };
    for (final conn in FloxSettingsStore.connections) {
      final hasApiKey = conn.apiKey.trim().isNotEmpty;
      final hasServerUrl = conn.serverUrl.trim().isNotEmpty;
      final hasUsername = conn.username.trim().isNotEmpty;
      final hasPassword = conn.password.trim().isNotEmpty;
      final hasMac = conn.macAddress.trim().isNotEmpty;
      final hasData = conn.isConnected ||
          hasApiKey ||
          hasServerUrl ||
          hasUsername ||
          hasPassword ||
          hasMac;
      if (omitEmpty && !hasData) continue;
      if (omitEmpty) {
        out[conn.id] = {
          if (hasApiKey) 'apiKey': conn.apiKey,
          if (hasServerUrl) 'serverUrl': conn.serverUrl,
          if (hasUsername) 'username': conn.username,
          if (hasPassword) 'password': conn.password,
          if (hasMac) 'macAddress': conn.macAddress,
          if (conn.isConnected) 'isConnected': true,
          if (conn.statusText.trim().isNotEmpty &&
              conn.statusText.trim() != 'Not connected')
            'statusText': conn.statusText,
        };
      } else {
        out[conn.id] = {
          'apiKey': conn.apiKey,
          'serverUrl': conn.serverUrl,
          'username': conn.username,
          'password': conn.password,
          'macAddress': conn.macAddress,
          'isConnected': conn.isConnected,
          'statusText': conn.statusText,
        };
      }
    }
    if (!omitEmpty || FloxSettingsStore.iptvSources.isNotEmpty) {
      out['_iptv_sources'] =
          FloxSettingsStore.iptvSources.map((s) => s.toJson()).toList();
    }
    final cleanTmdb = normalizeTmdbCredential(FloxSettingsStore.tmdbApiKey);
    final cleanGemini =
        normalizeGeminiCredential(FloxSettingsStore.geminiApiKey);
    if (!omitEmpty || cleanTmdb.isNotEmpty) {
      out['_tmdb_api_key'] = cleanTmdb;
      out['tmdbApiKey'] = cleanTmdb;
    }
    if (!omitEmpty || cleanGemini.isNotEmpty) {
      out['_gemini_api_key'] = cleanGemini;
      out['geminiApiKey'] = cleanGemini;
    }
    if (!omitEmpty || cleanTmdb.isNotEmpty || cleanGemini.isNotEmpty) {
      out['metadata'] = <String, dynamic>{
        if (!omitEmpty || cleanTmdb.isNotEmpty) 'tmdbApiKey': cleanTmdb,
        if (!omitEmpty || cleanGemini.isNotEmpty) 'geminiApiKey': cleanGemini,
      };
    }
    if (!omitEmpty || FloxSettingsStore.linkedAccountEmail.trim().isNotEmpty) {
      out['_linked_account_email'] = FloxSettingsStore.linkedAccountEmail;
    }
    if (!omitEmpty || FloxSettingsStore.linkedDeviceLabel.trim().isNotEmpty) {
      out['_linked_device_label'] = FloxSettingsStore.linkedDeviceLabel;
    }
    if (!omitEmpty || FloxSettingsStore.lastSyncedAt.trim().isNotEmpty) {
      out['_last_synced_at'] = FloxSettingsStore.lastSyncedAt;
    }
    if (!omitEmpty || FloxSettingsStore.lastSyncUpdatedAt.trim().isNotEmpty) {
      out['_last_sync_updated_at'] = FloxSettingsStore.lastSyncUpdatedAt;
    }
    if (!omitEmpty || FloxSettingsStore.webCorsProxyUrl.trim().isNotEmpty) {
      out['_web_cors_proxy_url'] = FloxSettingsStore.webCorsProxyUrl.trim();
    }
    return out;
  }

  static Future<int> applyMasterConnectionsConfig(
    Map<String, dynamic> decoded, {
    bool persist = true,
    bool hydrateIptvCache = false,
    String? profileIdForCache,
  }) async {
    int updatedCount = 0;
    final Map<String, dynamic> connSource =
        decoded['connections'] is Map
            ? Map<String, dynamic>.from(decoded['connections'] as Map)
            : decoded;

    for (final conn in FloxSettingsStore.connections) {
      if (connSource.containsKey(conn.id) && connSource[conn.id] is Map) {
        final map = Map<String, dynamic>.from(connSource[conn.id] as Map);
        final nextApiKey = (map['apiKey'] ?? '').toString().trim();
        final nextServerUrl = (map['serverUrl'] ?? '').toString().trim();
        final nextUsername = (map['username'] ?? '').toString().trim();
        final nextPassword = (map['password'] ?? '').toString().trim();
        final nextMac = (map['macAddress'] ?? '').toString().trim();
        final nextStatus = (map['statusText'] ?? '').toString().trim();
        final nextConnected = map['isConnected'] == true;

        // Non-destructive merge: never overwrite populated local credentials
        // with null/empty cloud values.
        if (nextApiKey.isNotEmpty) conn.apiKey = nextApiKey;
        if (nextServerUrl.isNotEmpty) conn.serverUrl = nextServerUrl;
        if (nextUsername.isNotEmpty) conn.username = nextUsername;
        if (nextPassword.isNotEmpty) conn.password = nextPassword;
        if (nextMac.isNotEmpty) conn.macAddress = nextMac;
        if (nextConnected) {
          conn.isConnected = true;
        } else if (conn.apiKey.trim().isEmpty &&
            conn.serverUrl.trim().isEmpty &&
            conn.username.trim().isEmpty) {
          conn.isConnected = false;
        }
        if (nextStatus.isNotEmpty &&
            (nextStatus != 'Not connected' || !conn.isConnected)) {
          conn.statusText = nextStatus;
        }
        if (conn.isConnected ||
            conn.apiKey.trim().isNotEmpty ||
            conn.serverUrl.trim().isNotEmpty) {
          updatedCount++;
        }
      }
    }

    if (decoded['_iptv_sources'] is List &&
        (decoded['_iptv_sources'] as List).isNotEmpty) {
      final incomingSources = <IptvPlaylistSource>[];
      for (final rawSrc in (decoded['_iptv_sources'] as List)) {
        if (rawSrc is Map) {
          incomingSources.add(
            IptvPlaylistSource.fromJson(Map<String, dynamic>.from(rawSrc)),
          );
        }
      }
      if (incomingSources.isNotEmpty) {
        final merged = List<IptvPlaylistSource>.from(FloxSettingsStore.iptvSources);
        for (final inc in incomingSources) {
          final incUrl = inc.serverOrUrl.trim().toLowerCase();
          final incUser = inc.username.trim().toLowerCase();
          final existingIdx = merged.indexWhere((s) =>
              s.id == inc.id ||
              (incUrl.isNotEmpty &&
                  s.serverOrUrl.trim().toLowerCase() == incUrl &&
                  s.username.trim().toLowerCase() == incUser));
          if (existingIdx >= 0) {
            final existing = merged[existingIdx];
            // Preserve local loaded counts/timestamps if incoming cloud source
            // omits them or carries zeros so Cloud Sync never resets counts to 0.
            merged[existingIdx] = IptvPlaylistSource(
              id: inc.id.isNotEmpty ? inc.id : existing.id,
              loginType: inc.loginType,
              name: inc.name.isNotEmpty ? inc.name : existing.name,
              serverOrUrl: inc.serverOrUrl.isNotEmpty
                  ? inc.serverOrUrl
                  : existing.serverOrUrl,
              username: inc.username.isNotEmpty
                  ? inc.username
                  : existing.username,
              password: inc.password.isNotEmpty
                  ? inc.password
                  : existing.password,
              macAddress: inc.macAddress.isNotEmpty
                  ? inc.macAddress
                  : existing.macAddress,
              customHeader: inc.customHeader.isNotEmpty
                  ? inc.customHeader
                  : existing.customHeader,
              epgUrl: inc.epgUrl.isNotEmpty ? inc.epgUrl : existing.epgUrl,
              isEnabled: inc.isEnabled,
              expirationDate: inc.expirationDate != 'N/A' &&
                      inc.expirationDate.isNotEmpty
                  ? inc.expirationDate
                  : existing.expirationDate,
              scopeLabel: inc.scopeLabel.isNotEmpty
                  ? inc.scopeLabel
                  : existing.scopeLabel,
              lastUpdatedAt: inc.lastUpdatedAt.isNotEmpty
                  ? inc.lastUpdatedAt
                  : existing.lastUpdatedAt,
              movieCount: inc.movieCount > 0
                  ? inc.movieCount
                  : existing.movieCount,
              seriesCount: inc.seriesCount > 0
                  ? inc.seriesCount
                  : existing.seriesCount,
              tvCount: inc.tvCount > 0 ? inc.tvCount : existing.tvCount,
              programCount: inc.programCount > 0
                  ? inc.programCount
                  : existing.programCount,
              lastLatencyMs: inc.lastLatencyMs > 0
                  ? inc.lastLatencyMs
                  : existing.lastLatencyMs,
              serverStatus: inc.serverStatus != 'Standby' &&
                      inc.serverStatus.isNotEmpty
                  ? inc.serverStatus
                  : existing.serverStatus,
              lastError: inc.lastError,
              initialSyncCompleted:
                  inc.initialSyncCompleted || existing.initialSyncCompleted,
              lastFullSyncAt: inc.lastFullSyncAt.isNotEmpty
                  ? inc.lastFullSyncAt
                  : existing.lastFullSyncAt,
            );
          } else {
            merged.add(inc);
          }
        }
        FloxSettingsStore.iptvSources
          ..clear()
          ..addAll(merged);
        FloxSettingsStore.syncIptvConnectionSummary();
        FloxIptvIngestionStore.hydrateFromSources(
          FloxSettingsStore.iptvSources,
        );
        if (hydrateIptvCache) {
          unawaited(
            FloxIptvIngestionStore.loadCachedIntoStoreIfNeeded(
              profileIdForCache ?? activeProfileId,
            ),
          );
        }
      }
    }

    final iptvConn = FloxSettingsStore.connectionById('iptv');
    if (FloxSettingsStore.iptvSources.isEmpty &&
        iptvConn.serverUrl.trim().isNotEmpty) {
      final hasCreds = iptvConn.username.trim().isNotEmpty &&
          iptvConn.password.trim().isNotEmpty;
      FloxSettingsStore.iptvSources.add(
        IptvPlaylistSource(
          id: 'iptv_restored_${DateTime.now().millisecondsSinceEpoch}',
          loginType: hasCreds
              ? IptvSourceLoginType.xtreamLogin
              : IptvSourceLoginType.fromUrl,
          name: Uri.tryParse(iptvConn.serverUrl.trim())?.host.isNotEmpty == true
              ? Uri.parse(iptvConn.serverUrl.trim()).host
              : 'IPTV Playlist',
          serverOrUrl: iptvConn.serverUrl.trim(),
          username: iptvConn.username.trim(),
          password: iptvConn.password.trim(),
          macAddress: iptvConn.macAddress.trim(),
          isEnabled: true,
        ),
      );
      FloxSettingsStore.syncIptvConnectionSummary();
      FloxIptvIngestionStore.hydrateFromSources(
        FloxSettingsStore.iptvSources,
      );
      if (hydrateIptvCache) {
        unawaited(
          FloxIptvIngestionStore.loadCachedIntoStoreIfNeeded(
            profileIdForCache ?? activeProfileId,
          ),
        );
      }
    }

    final extractedTmdb = extractTmdbKeyFromMap(decoded);
    if (extractedTmdb.isNotEmpty) {
      FloxSettingsStore.tmdbApiKey = extractedTmdb;
    }
    final extractedGemini = extractGeminiKeyFromMap(decoded);
    if (extractedGemini.isNotEmpty) {
      FloxSettingsStore.geminiApiKey = extractedGemini;
    }
    final savedEmail = (decoded['_linked_account_email'] ?? '').toString().trim();
    if (savedEmail.isNotEmpty) {
      FloxSettingsStore.linkedAccountEmail = savedEmail;
    }
    final savedLabel = (decoded['_linked_device_label'] ?? '').toString().trim();
    if (savedLabel.isNotEmpty) {
      FloxSettingsStore.linkedDeviceLabel = savedLabel;
    }
    final savedSyncedAt = (decoded['_last_synced_at'] ?? '').toString().trim();
    if (savedSyncedAt.isNotEmpty) {
      FloxSettingsStore.lastSyncedAt = savedSyncedAt;
    }
    final savedSyncUpdatedAt =
        (decoded['_last_sync_updated_at'] ?? '').toString().trim();
    if (savedSyncUpdatedAt.isNotEmpty) {
      FloxSettingsStore.lastSyncUpdatedAt = savedSyncUpdatedAt;
    }
    final savedCorsProxy =
        (decoded['_web_cors_proxy_url'] ?? '').toString().trim();
    if (savedCorsProxy.isNotEmpty) {
      FloxSettingsStore.webCorsProxyUrl = savedCorsProxy;
    }

    if (persist) {
      await saveConnections();
      FloxSettingsStore.notifySyncChanged();
    }
    return updatedCount;
  }

  static Map<String, dynamic> buildConnectionsBackupSnapshot() {
    final snapshot = exportMasterConnectionsConfig();
    snapshot['_schema'] = 'flox_connections_backup_v1';
    snapshot['_stremio_addons'] =
        AddonsRegistry.sharedStremioAddons.map((a) => a.toJson()).toList();
    snapshot['_torrent_engines'] =
        AddonsRegistry.sharedTorrentEngines.map((a) => a.toJson()).toList();
    snapshot['_cs_repos'] =
        AddonsRegistry.sharedCloudStreamRepos.map((a) => a.toJson()).toList();
    snapshot['_extended_settings'] = FloxExtendedSettingsStore.toJson();
    snapshot['_home_layout'] = FloxHomeLayoutStore.instance.toJson();
    snapshot['_default_player_mode'] = FloxSettingsStore.defaultPlayer.index;
    snapshot['_watchlist'] = FloxWatchlistRepository.instance.toJsonList();
    return snapshot;
  }

  static Future<void> writeConnectionsBackupSnapshot() async {
    try {
      final snapshot = buildConnectionsBackupSnapshot();
      await flox_io.writeExternalConnectionsBackup(
        const JsonEncoder.withIndent('  ').convert(snapshot),
      );
    } catch (e) {
      debugPrint('writeConnectionsBackupSnapshot warning: $e');
    }
  }

  static Future<int> restoreConnectionsFromBackupMap(
    Map<String, dynamic> decoded, {
    bool persist = true,
  }) async {
    final count = await applyMasterConnectionsConfig(
      decoded,
      persist: false,
      hydrateIptvCache: true,
    );

    List<FloxExtensionItem>? decodeAddonList(Object? raw) {
      if (raw is! List) return null;
      try {
        return raw
            .whereType<Map>()
            .map((e) => FloxExtensionItem.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      } catch (_) {
        return null;
      }
    }

    final restoredAddons = decodeAddonList(decoded['_stremio_addons']);
    if (restoredAddons != null && restoredAddons.isNotEmpty) {
      AddonsRegistry.mergeRestoredList(
        AddonsRegistry.sharedStremioAddons,
        AddonsRegistry.defaultStremioAddons(),
        restoredAddons,
      );
    }
    final restoredEngines = decodeAddonList(decoded['_torrent_engines']);
    if (restoredEngines != null && restoredEngines.isNotEmpty) {
      AddonsRegistry.mergeRestoredList(
        AddonsRegistry.sharedTorrentEngines,
        AddonsRegistry.defaultTorrentEngines(),
        restoredEngines,
      );
    }
    final restoredRepos = decodeAddonList(decoded['_cs_repos']);
    if (restoredRepos != null && restoredRepos.isNotEmpty) {
      AddonsRegistry.mergeRestoredList(
        AddonsRegistry.sharedCloudStreamRepos,
        AddonsRegistry.defaultCloudStreamRepos(),
        restoredRepos,
      );
    }
    if (restoredAddons != null ||
        restoredEngines != null ||
        restoredRepos != null) {
      AddonsRegistry.notifyChanged();
    }

    if (decoded['_extended_settings'] is Map) {
      FloxExtendedSettingsStore.loadFromJson(
        Map<String, dynamic>.from(decoded['_extended_settings'] as Map),
      );
    }
    if (decoded['_home_layout'] is Map) {
      await FloxHomeLayoutStore.instance.loadFromJson(
        Map<String, dynamic>.from(decoded['_home_layout'] as Map),
      );
    }
    if (decoded['_watchlist'] is List) {
      await FloxWatchlistRepository.instance.mergeFromJsonList(
        decoded['_watchlist'] as List,
        persist: persist,
      );
    }
    final playerIdx = decoded['_default_player_mode'];
    if (playerIdx is int &&
        playerIdx >= 0 &&
        playerIdx < DefaultPlayerMode.values.length) {
      FloxSettingsStore.defaultPlayer = DefaultPlayerMode.values[playerIdx];
    }

    if (persist) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await mirrorTmdbKeyToPrefs(FloxSettingsStore.tmdbApiKey, prefs: prefs);
        await mirrorGeminiKeyToPrefs(
          FloxSettingsStore.geminiApiKey,
          prefs: prefs,
        );
        final out = exportMasterConnectionsConfig();
        await prefs.setString(_connectionsKey, jsonEncode(out));
        await flox_io.writePersistentAppConfigFile(
          _persistentConfigFileName,
          const JsonEncoder.withIndent('  ').convert(out),
        );
        await prefs.setString(
          _addonsKey,
          jsonEncode(
            AddonsRegistry.sharedStremioAddons.map((a) => a.toJson()).toList(),
          ),
        );
        await prefs.setString(
          _enginesKey,
          jsonEncode(
            AddonsRegistry.sharedTorrentEngines.map((a) => a.toJson()).toList(),
          ),
        );
        await prefs.setString(
          _reposKey,
          jsonEncode(
            AddonsRegistry.sharedCloudStreamRepos.map((a) => a.toJson()).toList(),
          ),
        );
        await prefs.setString(
          _extendedKey,
          jsonEncode(FloxExtendedSettingsStore.toJson()),
        );
        await prefs.setInt(
          _playerModeKey,
          FloxSettingsStore.defaultPlayer.index,
        );
      } on PlatformException catch (e) {
        debugPrint('Keystore/Prefs persist warning during restore: $e');
      } catch (e) {
        debugPrint('Prefs persist warning during restore: $e');
      }
      FloxSettingsStore.notifySyncChanged();
    }
    return count;
  }

  static Future<void> saveConnections() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await mirrorTmdbKeyToPrefs(FloxSettingsStore.tmdbApiKey, prefs: prefs);
      await mirrorGeminiKeyToPrefs(
        FloxSettingsStore.geminiApiKey,
        prefs: prefs,
      );
      final out = exportMasterConnectionsConfig();
      final encoded = jsonEncode(out);
      await prefs.setString(_connectionsKey, encoded);
      await flox_io.writePersistentAppConfigFile(
        _persistentConfigFileName,
        const JsonEncoder.withIndent('  ').convert(out),
      );
    } on PlatformException catch (e) {
      debugPrint('Keystore/Prefs write warning in saveConnections: $e');
    } catch (e) {
      debugPrint('saveConnections prefs warning: $e');
    }
    await writeConnectionsBackupSnapshot();
    FloxFirebaseVaultService.instance.scheduleBackgroundPush();
  }

  static Future<void> saveAddons() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _addonsKey,
        jsonEncode(
          AddonsRegistry.sharedStremioAddons.map((a) => a.toJson()).toList(),
        ),
      );
      await prefs.setString(
        _enginesKey,
        jsonEncode(
          AddonsRegistry.sharedTorrentEngines.map((a) => a.toJson()).toList(),
        ),
      );
      await prefs.setString(
        _reposKey,
        jsonEncode(
          AddonsRegistry.sharedCloudStreamRepos.map((a) => a.toJson()).toList(),
        ),
      );
    } on PlatformException catch (e) {
      debugPrint('Keystore/Prefs write warning in saveAddons: $e');
    } catch (e) {
      debugPrint('saveAddons prefs warning: $e');
    }
    await writeConnectionsBackupSnapshot();
  }

  static Future<void> savePlayerMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_playerModeKey, FloxSettingsStore.defaultPlayer.index);
    } on PlatformException catch (e) {
      debugPrint('Keystore/Prefs write warning in savePlayerMode: $e');
    } catch (e) {
      debugPrint('savePlayerMode prefs warning: $e');
    }
    await writeConnectionsBackupSnapshot();
  }

  static Future<void> saveExtendedSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _extendedKey,
        jsonEncode(FloxExtendedSettingsStore.toJson()),
      );
    } on PlatformException catch (e) {
      debugPrint('Keystore/Prefs write warning in saveExtendedSettings: $e');
    } catch (e) {
      debugPrint('saveExtendedSettings prefs warning: $e');
    }
    await writeConnectionsBackupSnapshot();
    FloxFirebaseVaultService.instance.scheduleBackgroundPush();
  }

  /// Reloads saved Connections (RD, TB, AD, Emby, Jellyfin, Silo, WebDAV, TMDB)
  /// and installed/enabled Addons fresh from [SharedPreferences] without clearing
  /// already-hydrated IPTV playlists or UI state.
  static Future<void> reloadConnectionsAndAddonsOnly() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();

    final savedActive = prefs.getString(_lastProfileIdKey);
    if (savedActive != null && savedActive.trim().isNotEmpty) {
      activeProfileId = savedActive.trim().toLowerCase().replaceAll(' ', '_');
    }

    var rawConnJson = prefs.getString(_connectionsKey);
    if (rawConnJson == null || rawConnJson.isEmpty) {
      final diskBackup =
          await flox_io.readPersistentAppConfigFile(_persistentConfigFileName);
      if (diskBackup != null && diskBackup.isNotEmpty) {
        rawConnJson = diskBackup;
        await prefs.setString(_connectionsKey, diskBackup);
      }
    }
    if (rawConnJson != null && rawConnJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawConnJson) as Map<String, dynamic>;
        for (final conn in FloxSettingsStore.connections) {
          if (decoded.containsKey(conn.id) && decoded[conn.id] is Map) {
            final map = decoded[conn.id] as Map<String, dynamic>;
            conn.apiKey = (map['apiKey'] ?? '').toString();
            conn.serverUrl = (map['serverUrl'] ?? '').toString();
            conn.username = (map['username'] ?? '').toString();
            conn.password = (map['password'] ?? '').toString();
            conn.macAddress = (map['macAddress'] ?? '').toString();
            conn.isConnected = map['isConnected'] == true;
            conn.statusText = (map['statusText'] ?? 'Not connected').toString();
          }
        }
        final savedTmdb = extractTmdbKeyFromMap(decoded);
        if (savedTmdb.isNotEmpty) {
          FloxSettingsStore.tmdbApiKey = savedTmdb;
        }
        final savedGemini = extractGeminiKeyFromMap(decoded);
        if (savedGemini.isNotEmpty) {
          FloxSettingsStore.geminiApiKey = savedGemini;
        }
      } catch (_) {}
    }

    if (normalizeTmdbCredential(FloxSettingsStore.tmdbApiKey).isEmpty) {
      await hydrateTmdbApiKeyFromPrefs(prefs: prefs);
    } else {
      await mirrorTmdbKeyToPrefs(
        FloxSettingsStore.tmdbApiKey,
        prefs: prefs,
      );
    }
    if (normalizeGeminiCredential(FloxSettingsStore.geminiApiKey).isEmpty) {
      await hydrateGeminiApiKeyFromPrefs(prefs: prefs);
    } else {
      await mirrorGeminiKeyToPrefs(
        FloxSettingsStore.geminiApiKey,
        prefs: prefs,
      );
    }

    if (!hasAnyConfiguredConnection()) {
      await tryRestoreFromExternalBackup(persist: true);
    }

    List<FloxExtensionItem>? decodeList(String? raw) {
      if (raw == null || raw.isEmpty) return null;
      try {
        final list = jsonDecode(raw) as List<dynamic>;
        return list
            .map((e) => FloxExtensionItem.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {
        return null;
      }
    }

    final restoredAddons = decodeList(prefs.getString(_addonsKey));
    if (restoredAddons != null && restoredAddons.isNotEmpty) {
      AddonsRegistry.mergeRestoredList(
        AddonsRegistry.sharedStremioAddons,
        AddonsRegistry.defaultStremioAddons(),
        restoredAddons,
      );
    }

    final restoredEngines = decodeList(prefs.getString(_enginesKey));
    if (restoredEngines != null && restoredEngines.isNotEmpty) {
      AddonsRegistry.mergeRestoredList(
        AddonsRegistry.sharedTorrentEngines,
        AddonsRegistry.defaultTorrentEngines(),
        restoredEngines,
      );
    }

    final restoredRepos = decodeList(prefs.getString(_reposKey));
    if (restoredRepos != null && restoredRepos.isNotEmpty) {
      AddonsRegistry.mergeRestoredList(
        AddonsRegistry.sharedCloudStreamRepos,
        AddonsRegistry.defaultCloudStreamRepos(),
        restoredRepos,
      );
    }
  }

  static Map<String, dynamic> buildSyncProfileMetadata(FloxProfile profile) => {
        'id': profile.id,
        'name': profile.name,
        'avatarId': profile.avatarId,
        'color1Value': profile.color1Value,
        'color2Value': profile.color2Value,
        'iconCodePoint': profile.iconCodePoint,
        'role': profile.role.name,
        'tag': profile.tag,
      };

  static int? _parseColorInt(dynamic raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    final s = (raw ?? '').toString().trim();
    if (s.isEmpty) return null;
    if (s.startsWith('#')) {
      final hex = s.substring(1);
      final normalized = hex.length == 6 ? 'FF$hex' : hex;
      return int.tryParse(normalized, radix: 16);
    }
    if (s.startsWith('0x') || s.startsWith('0X')) {
      return int.tryParse(s.substring(2), radix: 16);
    }
    return int.tryParse(s);
  }

  /// Applies incoming sender profile metadata from a QR / Link to TV payload.
  /// - If a local profile with the same name already exists, switches to it
  ///   so incoming connections/settings merge into that profile.
  /// - If the receiver only has default profiles (e.g. default `Admin`), renames
  ///   the default `Admin` profile to the incoming name and activates it.
  /// - Otherwise creates a new profile with the incoming name/avatar/colors and
  ///   activates it.
  static Future<FloxProfile?> applySyncedProfileMetadata(
    Map<String, dynamic> rootMap,
  ) async {
    final rawProfile = rootMap['profile'] ??
        rootMap['activeProfile'] ??
        rootMap['senderProfile'];
    final profileMap = rawProfile is Map
        ? Map<String, dynamic>.from(rawProfile)
        : const <String, dynamic>{};

    final incomingName = (profileMap['name'] ??
            rootMap['profileName'] ??
            rootMap['profile_name'] ??
            '')
        .toString()
        .trim();
    if (incomingName.isEmpty) return null;

    final incomingIdRaw = (profileMap['id'] ??
            rootMap['profileId'] ??
            rootMap['profile_id'] ??
            '')
        .toString()
        .trim();
    final incomingAvatarId = (profileMap['avatarId'] ??
            profileMap['avatar'] ??
            rootMap['avatarId'] ??
            '')
        .toString()
        .trim();
    final incomingColor1 = _parseColorInt(
      profileMap['color1Value'] ??
          profileMap['color1'] ??
          rootMap['color1Value'],
    );
    final incomingColor2 = _parseColorInt(
      profileMap['color2Value'] ??
          profileMap['color2'] ??
          rootMap['color2Value'],
    );
    final incomingIconCode = _parseColorInt(
      profileMap['iconCodePoint'] ?? rootMap['iconCodePoint'],
    );

    final profiles = List<FloxProfile>.from(await loadProfiles());
    final lowerName = incomingName.toLowerCase();

    // 1. Existing local profile with matching name -> switch & merge
    final matchIdx =
        profiles.indexWhere((p) => p.name.trim().toLowerCase() == lowerName);
    if (matchIdx >= 0) {
      final existing = profiles[matchIdx];
      final updated = existing.copyWith(
        avatarId: incomingAvatarId.isNotEmpty ? incomingAvatarId : null,
        color1Value: incomingColor1,
        color2Value: incomingColor2,
        iconCodePoint: incomingIconCode,
      );
      profiles[matchIdx] = updated;
      await saveProfiles(profiles);
      if (activeProfileId != updated.id) {
        await loadForProfile(updated.id);
      } else {
        activeProfileNotifier.value = updated;
      }
      return updated;
    }

    // 2. Receiver only has default profiles (Admin, or default Admin + Kids)
    final hasOnlyDefaultProfiles = profiles.isNotEmpty &&
        profiles.every((p) =>
            (p.id == 'admin' && p.name.trim().toLowerCase() == 'admin') ||
            (p.id == 'kids' && p.name.trim().toLowerCase() == 'kids'));
    final defaultAdminIdx = profiles.indexWhere(
      (p) => p.id == 'admin' && p.name.trim().toLowerCase() == 'admin',
    );
    if (hasOnlyDefaultProfiles && defaultAdminIdx >= 0) {
      final adminProfile = profiles[defaultAdminIdx];
      final renamed = adminProfile.copyWith(
        name: incomingName,
        avatarId: incomingAvatarId.isNotEmpty ? incomingAvatarId : null,
        color1Value: incomingColor1,
        color2Value: incomingColor2,
        iconCodePoint: incomingIconCode,
      );
      profiles[defaultAdminIdx] = renamed;
      await saveProfiles(profiles);
      if (activeProfileId != renamed.id) {
        await loadForProfile(renamed.id);
      } else {
        activeProfileNotifier.value = renamed;
      }
      return renamed;
    }

    // 3. Create a new profile with the incoming name/avatar/colors and activate it
    var candidateId = (incomingIdRaw.isNotEmpty ? incomingIdRaw : incomingName)
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (candidateId.isEmpty) {
      candidateId = 'profile_${DateTime.now().millisecondsSinceEpoch}';
    }
    if (profiles.any((p) => p.id == candidateId)) {
      candidateId = '${candidateId}_${DateTime.now().millisecondsSinceEpoch}';
    }

    final created = FloxProfile(
      id: candidateId,
      name: incomingName,
      tag: (profileMap['tag'] ?? 'Member').toString().trim().isNotEmpty
          ? (profileMap['tag'] ?? 'Member').toString().trim()
          : 'Member',
      role: ProfileRole.admin,
      isAdultUnlocked: false,
      color1Value: incomingColor1 ?? 0xFFF43F5E,
      color2Value: incomingColor2 ?? 0xFFFB7185,
      iconCodePoint: incomingIconCode ?? Icons.person_rounded.codePoint,
      avatarId: incomingAvatarId.isNotEmpty ? incomingAvatarId : 'fox',
    );
    profiles.add(created);
    await saveProfiles(profiles);
    await loadForProfile(created.id);
    return created;
  }

  /// Generates a deterministic-fallback or per-profile salt for PIN hashing.
  static String generatePinSalt(String profileId) {
    final cleanId = profileId.trim().isEmpty ? 'profile' : profileId.trim();
    return 'flox_${cleanId}_v1';
  }

  /// Computes a salted FNV-1a 64-bit hex digest for PIN lock metadata in cloud sync.
  static String computeSaltedPinHash(String pin, String salt) {
    final bytes = utf8.encode('$salt:${pin.trim()}');
    var hash = BigInt.parse('cbf29ce484222325', radix: 16);
    final fnvPrime = BigInt.parse('100000001b3', radix: 16);
    final mask64 = BigInt.parse('ffffffffffffffff', radix: 16);
    for (final b in bytes) {
      hash = hash ^ BigInt.from(b);
      hash = (hash * fnvPrime) & mask64;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }

  /// Returns true if the local device only has untouched default profiles
  /// (e.g. `[Admin, Kids]` or `[PK, Kids]` with no PINs and no configured connections).
  static bool hasOnlyUntouchedDefaultProfiles(List<FloxProfile> profiles) {
    if (profiles.isEmpty) return true;
    if (hasAnyConfiguredConnection()) return false;
    if (profiles.length > 2) return false;
    return profiles.every((p) {
      if (p.hasPin) return false;
      final lowerId = p.id.trim().toLowerCase();
      final lowerName = p.name.trim().toLowerCase();
      return (lowerId == 'admin' || lowerId == 'pk' || lowerId == 'kids') &&
          (lowerName == 'admin' || lowerName == 'pk' || lowerName == 'kids');
    });
  }

  /// Serializes a full [FloxProfile] entry for `users/{uid}/apps/flox` cloud sync,
  /// including `isKids` and salted/hashed PIN lock metadata.
  static Map<String, dynamic> buildCloudProfileEntry(FloxProfile profile) {
    final rawPin = (profile.pin ?? '').trim();
    final hasPin = rawPin.isNotEmpty;
    final salt = hasPin
        ? ((profile.pinSalt ?? '').trim().isNotEmpty
            ? profile.pinSalt!.trim()
            : generatePinSalt(profile.id))
        : '';
    final hash = hasPin
        ? ((profile.pinHash ?? '').trim().isNotEmpty
            ? profile.pinHash!.trim()
            : computeSaltedPinHash(rawPin, salt))
        : '';

    return {
      ...profile.toJson(),
      'isAdultUnlocked': false,
      'isKids': profile.role == ProfileRole.kid,
      'hasPin': hasPin,
      if (hasPin) ...{
        'pin': rawPin,
        'pinSalt': salt,
        'pinHash': hash,
      },
    };
  }

  /// Loads deleted profile tombstones (`profileId -> deletedAtIso`).
  static Future<Map<String, String>> loadDeletedProfileTombstones() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = _safePrefsGetString(prefs, _deletedProfilesKey);
    if (raw == null || raw.trim().isEmpty) return <String, String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return {
          for (final entry in decoded.entries)
            if (entry.key.toString().trim().isNotEmpty &&
                entry.value.toString().trim().isNotEmpty)
              entry.key.toString().trim(): entry.value.toString().trim(),
        };
      }
    } catch (_) {}
    return <String, String>{};
  }

  static Future<void> _saveDeletedProfileTombstones(
    Map<String, String> tombstones,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_deletedProfilesKey, jsonEncode(tombstones));
  }

  /// Merges remote tombstone entries into local storage, keeping the newest
  /// deletion timestamp per profile ID.
  static Future<Map<String, String>> mergeDeletedProfileTombstones(
    dynamic rawTombstones,
  ) async {
    final current = await loadDeletedProfileTombstones();
    if (rawTombstones is Map) {
      for (final entry in rawTombstones.entries) {
        final id = entry.key.toString().trim();
        final iso = entry.value.toString().trim();
        if (id.isEmpty || iso.isEmpty) continue;
        final existingTime = DateTime.tryParse(current[id] ?? '')?.toUtc();
        final incomingTime = DateTime.tryParse(iso)?.toUtc();
        if (existingTime == null ||
            (incomingTime != null && incomingTime.isAfter(existingTime))) {
          current[id] = iso;
        }
      }
      await _saveDeletedProfileTombstones(current);
    }
    return current;
  }

  /// Removes profile-scoped local preference keys for [profileId] without
  /// touching global app settings or other profiles.
  static Future<void> clearProfileLocalPrefs(String profileId) async {
    final trimmed = profileId.trim();
    if (trimmed.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final prefix = 'flox_${trimmed}_';
    final keysToRemove = prefs
        .getKeys()
        .where(
          (k) =>
              k.startsWith(prefix) &&
              k != _profilesListKey &&
              k != _profileOrderKey &&
              k != _lastProfileIdKey &&
              k != _deletedProfilesKey,
        )
        .toList();
    for (final k in keysToRemove) {
      await prefs.remove(k);
    }
  }

  /// Deletes any profile locally (including Admin or the last remaining
  /// profile), clears its local scoped preferences, records a deletion
  /// tombstone so Cloud Vault sync does not resurrect it across devices,
  /// switches active profile cleanly if needed, and schedules a cloud push.
  static Future<bool> deleteProfile(String profileId) async {
    final normalizedTarget = profileId.trim().toLowerCase();
    final profiles = List<FloxProfile>.from(
      await loadProfiles(allowEmpty: true),
    );
    var targetIdx = profiles.indexWhere((p) => p.id == profileId);
    if (targetIdx < 0 && normalizedTarget.isNotEmpty) {
      targetIdx = profiles.indexWhere(
        (p) => p.id.trim().toLowerCase() == normalizedTarget,
      );
    }
    if (targetIdx < 0) return false;

    final removed = profiles.removeAt(targetIdx);
    final removedId = removed.id;
    await clearProfileLocalPrefs(removedId);
    if (removedId != profileId) {
      await clearProfileLocalPrefs(profileId);
    }
    final tombstones = await loadDeletedProfileTombstones();
    final deletedAtIso = DateTime.now().toUtc().toIso8601String();
    tombstones[removedId] = deletedAtIso;
    if (removedId.trim().toLowerCase() != removedId) {
      tombstones[removedId.trim().toLowerCase()] = deletedAtIso;
    }
    await _saveDeletedProfileTombstones(tombstones);

    final prefs = await SharedPreferences.getInstance();
    if (profiles.isEmpty) {
      activeProfileId = '';
      await prefs.remove(_lastProfileIdKey);
      cachedProfiles = [];
      await prefs.setString(_profilesListKey, '[]');
      await prefs.setStringList(_profileOrderKey, const []);
      profilesListNotifier.value = [];
      activeProfileNotifier.value = null;
      ParentalControlService.instance.syncFromProfile(null);
      FloxFirebaseVaultService.instance.scheduleBackgroundPush();
      return true;
    }

    if (activeProfileId == removedId ||
        activeProfileId.trim().toLowerCase() == normalizedTarget) {
      final fallback = profiles.firstWhere(
        (p) => p.role == ProfileRole.admin,
        orElse: () => profiles.first,
      );
      activeProfileId = fallback.id;
      await prefs.setString(_lastProfileIdKey, activeProfileId);
    }

    await saveProfiles(profiles, triggerCloudSync: true);
    return true;
  }

  static bool _isProfileTombstoned(
    FloxProfile profile,
    Map<String, String> tombstones,
  ) {
    final deletedIso =
        tombstones[profile.id] ?? tombstones[profile.id.trim().toLowerCase()];
    if (deletedIso == null || deletedIso.isEmpty) return false;
    final deletedAt = DateTime.tryParse(deletedIso)?.toUtc();
    if (deletedAt == null) return true;
    final updatedAt = DateTime.tryParse(profile.updatedAt)?.toUtc();
    if (updatedAt == null) return true;
    return !updatedAt.isAfter(deletedAt);
  }

  /// Merges remote `apps/flox` profiles into local storage by ID/name without
  /// dropping PIN-protected profiles (e.g. `Kam`) or resurrecting tombstoned
  /// deleted profiles.
  static Future<FloxProfile?> mergeRemoteProfiles(
    List<dynamic> remoteList, {
    String? activeProfileIdHint,
    dynamic remoteDeletedTombstones,
  }) async {
    final tombstones =
        await mergeDeletedProfileTombstones(remoteDeletedTombstones);

    final parsedRemote = <FloxProfile>[];
    for (final raw in remoteList) {
      if (raw is! Map) continue;
      try {
        final map = Map<String, dynamic>.from(raw);
        var p = FloxProfile.fromJson(map);
        if (_isProfileTombstoned(p, tombstones)) continue;
        if (p.pin != null &&
            p.pin!.trim().isNotEmpty &&
            (p.pinHash == null || p.pinHash!.isEmpty)) {
          final salt = (p.pinSalt != null && p.pinSalt!.isNotEmpty)
              ? p.pinSalt!
              : generatePinSalt(p.id);
          p = p.copyWith(
            pinSalt: salt,
            pinHash: computeSaltedPinHash(p.pin!, salt),
            isAdultUnlocked: false,
          );
        } else {
          p = p.copyWith(isAdultUnlocked: false);
        }
        parsedRemote.add(p);
      } catch (_) {}
    }

    final localProfiles =
        List<FloxProfile>.from(await loadProfiles(allowEmpty: true));
    // Apply tombstones to local profiles as well so deleted profiles never
    // reappear during background Cloud Vault merges.
    final filteredLocal = <FloxProfile>[];
    for (final p in localProfiles) {
      if (!_isProfileTombstoned(p, tombstones)) {
        filteredLocal.add(p);
      }
    }

    if (parsedRemote.isEmpty) {
      if (filteredLocal.length != localProfiles.length) {
        await saveProfiles(filteredLocal, triggerCloudSync: false);
      }
      return activeProfileNotifier.value;
    }

    final List<FloxProfile> merged;
    if (hasOnlyUntouchedDefaultProfiles(filteredLocal)) {
      merged = parsedRemote;
    } else {
      merged = List<FloxProfile>.from(filteredLocal);
      for (final remote in parsedRemote) {
        final remoteLowerName = remote.name.trim().toLowerCase();
        var idx = merged.indexWhere((l) => l.id == remote.id);
        if (idx < 0 && remoteLowerName.isNotEmpty) {
          idx = merged.indexWhere(
            (l) => l.name.trim().toLowerCase() == remoteLowerName,
          );
        }
        if (idx >= 0) {
          final local = merged[idx];
          final remoteTime = DateTime.tryParse(remote.updatedAt)?.toUtc();
          final localTime = DateTime.tryParse(local.updatedAt)?.toUtc();
          final keepLocal = localTime != null &&
              (remoteTime == null || localTime.isAfter(remoteTime));
          if (keepLocal) {
            merged[idx] = local.copyWith(
              pin: (!local.hasPin && remote.hasPin) ? remote.pin : local.pin,
              pinSalt: (!local.hasPin && remote.hasPin)
                  ? remote.pinSalt
                  : local.pinSalt,
              pinHash: (!local.hasPin && remote.hasPin)
                  ? remote.pinHash
                  : local.pinHash,
              isAdultUnlocked: false,
            );
          } else {
            merged[idx] = local.copyWith(
              name: remote.name.trim().isNotEmpty ? remote.name : local.name,
              tag: remote.tag.trim().isNotEmpty ? remote.tag : local.tag,
              role: remote.role,
              pin: remote.hasPin ? remote.pin : local.pin,
              pinSalt: remote.hasPin ? remote.pinSalt : local.pinSalt,
              pinHash: remote.hasPin ? remote.pinHash : local.pinHash,
              isDisabled: remote.isDisabled,
              isAdultUnlocked: false,
              color1Value: remote.color1Value,
              color2Value: remote.color2Value,
              iconCodePoint: remote.iconCodePoint,
              avatarId: remote.avatarId.trim().isNotEmpty
                  ? remote.avatarId
                  : local.avatarId,
              customAvatarPath: remote.customAvatarPath.trim().isNotEmpty
                  ? remote.customAvatarPath
                  : local.customAvatarPath,
              pagesConfig: remote.pagesConfig.isNotEmpty
                  ? remote.pagesConfig
                  : local.pagesConfig,
              abilities: remote.abilities.isNotEmpty
                  ? remote.abilities
                  : local.abilities,
              allowedAddonIds: remote.allowedAddonIds.isNotEmpty
                  ? remote.allowedAddonIds
                  : local.allowedAddonIds,
              allowedConnectionIds: remote.allowedConnectionIds.isNotEmpty
                  ? remote.allowedConnectionIds
                  : local.allowedConnectionIds,
              lockOnResume: remote.lockOnResume,
              autoLockMinutes: remote.autoLockMinutes,
              updatedAt: remote.updatedAt.isNotEmpty
                  ? remote.updatedAt
                  : local.updatedAt,
            );
          }
        } else {
          merged.add(remote);
        }
      }
    }

    final prefs = await SharedPreferences.getInstance();
    final hint = (activeProfileIdHint ?? '').trim();
    if (hint.isNotEmpty && merged.any((p) => p.id == hint)) {
      activeProfileId = hint;
      await prefs.setString(_lastProfileIdKey, activeProfileId);
    } else if (!merged.any((p) => p.id == activeProfileId) &&
        merged.isNotEmpty) {
      activeProfileId = merged.first.id;
      await prefs.setString(_lastProfileIdKey, activeProfileId);
    }

    await saveProfiles(merged, triggerCloudSync: false);
    return activeProfileNotifier.value;
  }

  /// Reloads `SharedPreferences` from disk and refreshes in-memory profile state,
  /// `activeProfileNotifier`, `profilesListNotifier`, and `ParentalControlService`.
  static Future<void> reloadFromDisk() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final profiles = await loadProfiles();
    final savedId = prefs.getString(_lastProfileIdKey) ?? activeProfileId;
    if (profiles.any((p) => p.id == savedId)) {
      activeProfileId = savedId;
    } else if (profiles.isNotEmpty) {
      activeProfileId = profiles.first.id;
    }
    profilesListNotifier.value = List<FloxProfile>.from(profiles);
    _emitActiveProfile(forceNotify: true);
  }
}