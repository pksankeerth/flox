import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier, debugPrint;
import '../firebase_options.dart';
import '../profile_storage.dart';
import '../settings_screen.dart';
import '../settings_theme_store.dart';
import 'home_layout_store.dart';
import 'parental_control_service.dart';
import 'watchlist_repository.dart';

class FirebaseVaultResult {
  final bool ok;
  final String message;

  const FirebaseVaultResult({required this.ok, required this.message});
}

/// Shared Firebase Auth + Firestore Vault across FLOX, OmniStreamTV, and FluxHub.
///
/// Firestore schema:
/// - `users/{uid}/shared_connections/default`:
///     Debrid API keys, IPTV M3U/Xtream credentials, Emby/Jellyfin/Sillo/WebDAV
///     server definitions, and active user profile metadata.
/// - `users/{uid}/apps/flox`:
///     FLOX-specific UI layout and playback preferences.
class FloxFirebaseVaultService extends ChangeNotifier {
  FloxFirebaseVaultService._();
  static final FloxFirebaseVaultService instance = FloxFirebaseVaultService._();

  bool _isInitialized = false;
  bool _isBusy = false;
  bool _suppressAutoPush = false;
  String? _pulledUid;
  String _statusMessage = 'Offline / Local-only mode';
  String _lastSyncedAt = '';
  Timer? _pushDebounce;

  bool get isAvailable => _isInitialized;
  bool get isBusy => _isBusy;
  String get statusMessage => _statusMessage;
  String get lastSyncedAt => _lastSyncedAt;

  User? get currentUser {
    if (!_isInitialized) return null;
    try {
      return FirebaseAuth.instance.currentUser;
    } catch (_) {
      return null;
    }
  }

  bool get isSignedIn => currentUser != null;
  String get signedInEmail => currentUser?.email?.trim() ?? '';

  /// Initializes Firebase safely without crashing offline/local builds when
  /// DefaultFirebaseOptions / google-services.json is not yet configured.
  Future<bool> initSafely() async {
    if (_isInitialized) return true;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        ).timeout(const Duration(seconds: 6));
      }
      _isInitialized = Firebase.apps.isNotEmpty;
      if (_isInitialized) {
        final user = currentUser;
        _statusMessage = user != null
            ? 'Signed in as ${user.email ?? user.uid}'
            : 'Firebase ready • Sign in to sync across devices';
      }
      notifyListeners();
      return _isInitialized;
    } catch (e) {
      _isInitialized = false;
      _statusMessage =
          'Firebase not configured on this build (running in local filesDir mode).';
      debugPrint('FloxFirebaseVaultService.initSafely fallback: $e');
      notifyListeners();
      return false;
    }
  }

  DocumentReference<Map<String, dynamic>> _sharedConnectionsDoc(String uid) =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('shared_connections')
          .doc('default');

  DocumentReference<Map<String, dynamic>> _floxAppDoc(String uid) =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('apps')
          .doc('flox');

  /// Reads a Firestore document from the server first (`Source.server`),
  /// falling back to local cache only if offline / server unreachable.
  Future<DocumentSnapshot<Map<String, dynamic>>> _getDocServerFirst(
    DocumentReference<Map<String, dynamic>> doc,
  ) async {
    try {
      return await doc
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      debugPrint('FloxFirebaseVaultService server fetch fallback (${doc.path}): $e');
      return await doc.get().timeout(const Duration(seconds: 15));
    }
  }

  DateTime? _parseTimestamp(dynamic raw) {
    if (raw is Timestamp) return raw.toDate().toUtc();
    if (raw is DateTime) return raw.toUtc();
    if (raw is String && raw.trim().isNotEmpty) {
      return DateTime.tryParse(raw.trim())?.toUtc();
    }
    return null;
  }

  DateTime? _latestRemoteTimestamp(
    Map<String, dynamic>? appData,
    Map<String, dynamic>? sharedData,
  ) {
    final candidates = <DateTime?>[
      _parseTimestamp(appData?['updatedAtClient']),
      _parseTimestamp(appData?['profilesUpdatedAt']),
      _parseTimestamp(appData?['updatedAtServer']),
      _parseTimestamp(sharedData?['updatedAtServer']),
    ].whereType<DateTime>().toList();
    if (candidates.isEmpty) return null;
    candidates.sort();
    return candidates.last;
  }

  bool _isRemoteNewer(
    Map<String, dynamic>? appData,
    Map<String, dynamic>? sharedData,
  ) {
    final remoteTime = _latestRemoteTimestamp(appData, sharedData);
    if (remoteTime == null) return false;
    final localRaw = FloxSettingsStore.lastSyncUpdatedAt.trim().isNotEmpty
        ? FloxSettingsStore.lastSyncUpdatedAt
        : FloxSettingsStore.lastSyncedAt;
    final localTime = _parseTimestamp(localRaw);
    if (localTime == null) return true;
    return remoteTime.isAfter(localTime);
  }

  Future<FirebaseVaultResult> signIn({
    required String email,
    required String password,
  }) async {
    if (!_isInitialized && !await initSafely()) {
      return const FirebaseVaultResult(
        ok: false,
        message:
            'Firebase is not configured yet in this build. Local filesDir storage remains active.',
      );
    }
    final cleanEmail = email.trim();
    if (cleanEmail.isEmpty || password.isEmpty) {
      return const FirebaseVaultResult(
        ok: false,
        message: 'Enter both Email and Password.',
      );
    }

    _isBusy = true;
    _suppressAutoPush = true;
    _pushDebounce?.cancel();
    _statusMessage = 'Signing in to Shared Cloud Vault...';
    notifyListeners();
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );
      FloxSettingsStore.linkedAccountEmail = cleanEmail;
      final user = currentUser;
      if (user == null) {
        return FirebaseVaultResult(
          ok: true,
          message: 'Signed in as $cleanEmail (local config kept).',
        );
      }

      // Pull-before-push protection: fetch apps/flox and shared_connections/default
      // from Firestore server first so a fresh Web session never overwrites Fire TV data.
      final sharedSnap = await _getDocServerFirst(_sharedConnectionsDoc(user.uid));
      final appSnap = await _getDocServerFirst(_floxAppDoc(user.uid));
      final sharedData =
          sharedSnap.exists ? sharedSnap.data() : null;
      final appData = appSnap.exists ? appSnap.data() : null;
      final hasRemoteData = sharedData != null || appData != null;

      final localProfiles = await FloxProfileStorage.loadProfiles();
      final untouchedLocal =
          FloxProfileStorage.hasOnlyUntouchedDefaultProfiles(localProfiles);
      final remoteNewer = _isRemoteNewer(appData, sharedData);

      FirebaseVaultResult pullRes;
      if (hasRemoteData &&
          (remoteNewer ||
              untouchedLocal ||
              !FloxProfileStorage.hasAnyConfiguredConnection())) {
        pullRes = await _applyPulledSnapshots(
          uid: user.uid,
          sharedSnap: sharedSnap,
          appSnap: appSnap,
        );
      } else {
        _pulledUid = user.uid;
        pullRes = FirebaseVaultResult(
          ok: true,
          message: hasRemoteData
              ? 'Local configuration is newer than Cloud Vault.'
              : 'No remote backup yet • local config active.',
        );
      }

      return FirebaseVaultResult(
        ok: true,
        message: pullRes.ok
            ? 'Signed in as $cleanEmail • ${pullRes.message}'
            : 'Signed in as $cleanEmail (local config kept).',
      );
    } on FirebaseAuthException catch (e) {
      final msg = e.message ?? e.code;
      _statusMessage = 'Sign-in failed: $msg';
      return FirebaseVaultResult(ok: false, message: _statusMessage);
    } catch (e) {
      _statusMessage = 'Sign-in error: $e';
      return FirebaseVaultResult(ok: false, message: _statusMessage);
    } finally {
      _suppressAutoPush = false;
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<FirebaseVaultResult> signUp({
    required String email,
    required String password,
  }) async {
    if (!_isInitialized && !await initSafely()) {
      return const FirebaseVaultResult(
        ok: false,
        message:
            'Firebase is not configured yet in this build. Local filesDir storage remains active.',
      );
    }
    final cleanEmail = email.trim();
    if (cleanEmail.isEmpty || password.length < 6) {
      return const FirebaseVaultResult(
        ok: false,
        message: 'Enter a valid Email and a Password of at least 6 characters.',
      );
    }

    _isBusy = true;
    _statusMessage = 'Creating Shared Cloud Vault account...';
    notifyListeners();
    try {
      await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );
      FloxSettingsStore.linkedAccountEmail = cleanEmail;
      _pulledUid = currentUser?.uid;
      final pushRes = await pushToCloud();
      return FirebaseVaultResult(
        ok: true,
        message: pushRes.ok
            ? 'Account created ($cleanEmail) & backed up to Cloud Vault!'
            : 'Account created ($cleanEmail).',
      );
    } on FirebaseAuthException catch (e) {
      final msg = e.message ?? e.code;
      _statusMessage = 'Sign-up failed: $msg';
      return FirebaseVaultResult(ok: false, message: _statusMessage);
    } catch (e) {
      _statusMessage = 'Sign-up error: $e';
      return FirebaseVaultResult(ok: false, message: _statusMessage);
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    if (!_isInitialized) return;
    _pushDebounce?.cancel();
    _pulledUid = null;
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}
    _statusMessage = 'Signed out • Local filesDir config preserved.';
    notifyListeners();
  }

  /// Pulls `users/{uid}/shared_connections/default` and `users/{uid}/apps/flox`
  /// from Firestore server first, merges profiles (including PIN locks) and
  /// connections into local storage, reloads SharedPreferences, and notifies UI.
  Future<FirebaseVaultResult> pullFromCloud() async {
    final user = currentUser;
    if (user == null) {
      return const FirebaseVaultResult(
        ok: false,
        message: 'Sign in first to pull from Cloud Vault.',
      );
    }

    _suppressAutoPush = true;
    _pushDebounce?.cancel();
    try {
      final sharedSnap = await _getDocServerFirst(_sharedConnectionsDoc(user.uid));
      final appSnap = await _getDocServerFirst(_floxAppDoc(user.uid));
      return await _applyPulledSnapshots(
        uid: user.uid,
        sharedSnap: sharedSnap,
        appSnap: appSnap,
      );
    } catch (e) {
      _statusMessage = 'Cloud pull error: $e';
      notifyListeners();
      return FirebaseVaultResult(ok: false, message: _statusMessage);
    } finally {
      _suppressAutoPush = false;
    }
  }

  Future<FirebaseVaultResult> _applyPulledSnapshots({
    required String uid,
    required DocumentSnapshot<Map<String, dynamic>> sharedSnap,
    required DocumentSnapshot<Map<String, dynamic>> appSnap,
  }) async {
    int updatedServices = 0;
    String? syncedProfileName;
    bool mergedProfilesFromAppDoc = false;

    if (appSnap.exists && appSnap.data() != null) {
      final appData = Map<String, dynamic>.from(appSnap.data()!);

      if (appData['profiles'] is List && (appData['profiles'] as List).isNotEmpty) {
        final mergedActive = await FloxProfileStorage.mergeRemoteProfiles(
          appData['profiles'] as List,
          activeProfileIdHint: appData['activeProfileId']?.toString(),
        );
        if (mergedActive != null) {
          syncedProfileName = mergedActive.name;
          mergedProfilesFromAppDoc = true;
        }
      }

      if (appData['parentalControl'] is Map) {
        final pc = Map<String, dynamic>.from(appData['parentalControl'] as Map);
        if (pc['metaIncludeAdult'] is bool) {
          FloxExtendedSettingsStore.metaIncludeAdult =
              pc['metaIncludeAdult'] == true;
        }
        if (pc['iptvParentalUnlocked'] is bool) {
          FloxExtendedSettingsStore.iptvParentalUnlocked =
              pc['iptvParentalUnlocked'] == true;
        }
      }

      if (appData['extendedSettings'] is Map) {
        FloxExtendedSettingsStore.loadFromJson(
          Map<String, dynamic>.from(appData['extendedSettings'] as Map),
        );
        await FloxProfileStorage.saveExtendedSettings();
      }
      final playerModeIdx = appData['defaultPlayerModeIndex'];
      if (playerModeIdx is int &&
          playerModeIdx >= 0 &&
          playerModeIdx < DefaultPlayerMode.values.length) {
        FloxSettingsStore.defaultPlayer =
            DefaultPlayerMode.values[playerModeIdx];
        await FloxProfileStorage.savePlayerMode();
      }
      await FloxHomeLayoutStore.instance.loadFromJson(appData);
      if (appData['watchlist'] is List) {
        await FloxWatchlistRepository.instance.mergeFromJsonList(
          appData['watchlist'] as List,
          persist: true,
        );
      }
    }

    if (sharedSnap.exists && sharedSnap.data() != null) {
      final sharedData = Map<String, dynamic>.from(sharedSnap.data()!);
      if (!mergedProfilesFromAppDoc) {
        final syncedProfile =
            await FloxProfileStorage.applySyncedProfileMetadata(sharedData);
        syncedProfileName = syncedProfile?.name ?? syncedProfileName;
      }
      updatedServices = await FloxProfileStorage.applyMasterConnectionsConfig(
        sharedData,
        persist: true,
        hydrateIptvCache: true,
      );
    }

    // Reload SharedPreferences from disk and notify activeProfileNotifier,
    // profilesListNotifier, and ParentalControlService immediately.
    await FloxProfileStorage.reloadFromDisk();

    final nowIso = DateTime.now().toUtc().toIso8601String();
    _lastSyncedAt = nowIso;
    FloxSettingsStore.lastSyncUpdatedAt = nowIso;
    _pulledUid = uid;
    FloxSettingsStore.notifySyncChanged();
    final profileNote =
        syncedProfileName != null ? ' • Profile: $syncedProfileName' : '';
    _statusMessage =
        'Synced $updatedServices service(s)$profileNote from Cloud Vault.';
    notifyListeners();
    return FirebaseVaultResult(ok: true, message: _statusMessage);
  }

  /// Pushes shared connections + active profile metadata to
  /// `users/{uid}/shared_connections/default` and full FLOX profiles (with
  /// `isKids` & salted/hashed PIN lock metadata) + UI/playback preferences
  /// to `users/{uid}/apps/flox`.
  Future<FirebaseVaultResult> pushToCloud() async {
    final user = currentUser;
    if (user == null) {
      return const FirebaseVaultResult(
        ok: false,
        message: 'Sign in first to push to Cloud Vault.',
      );
    }

    try {
      final profiles = await FloxProfileStorage.loadProfiles();
      final activeProfile = await FloxProfileStorage.getActiveProfile();
      final masterConnections =
          FloxProfileStorage.exportMasterConnectionsConfig();
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final sharedPayload = <String, dynamic>{
        ...masterConnections,
        'schemaVersion': 1,
        'compatibleApps': const ['flox', 'omnistreamtv', 'fluxhub'],
        'updatedByApp': 'flox',
        'updatedAtServer': FieldValue.serverTimestamp(),
        if (activeProfile != null) ...{
          'profile': FloxProfileStorage.buildSyncProfileMetadata(activeProfile),
          'profileName': activeProfile.name,
          'profileId': activeProfile.id,
        },
      };

      final appPayload = <String, dynamic>{
        'appId': 'flox',
        'activeProfileId':
            activeProfile?.id ?? FloxProfileStorage.activeProfileId,
        'profiles':
            profiles.map(FloxProfileStorage.buildCloudProfileEntry).toList(),
        'profilesUpdatedAt': nowIso,
        'parentalControl': {
          'isAdultUnlocked': ParentalControlService.instance.isAdultUnlocked,
          'metaIncludeAdult': FloxExtendedSettingsStore.metaIncludeAdult,
          'iptvParentalUnlocked':
              FloxExtendedSettingsStore.iptvParentalUnlocked,
          'activeProfileHasPin': activeProfile?.hasPin ?? false,
          'activeProfileIsKids': activeProfile?.role == ProfileRole.kid,
        },
        'defaultPlayerModeIndex': FloxSettingsStore.defaultPlayer.index,
        'hardwareDecoding': FloxSettingsStore.hardwareDecoding,
        'extendedSettings': FloxExtendedSettingsStore.toJson(),
        ...FloxHomeLayoutStore.instance.toJson(),
        'watchlist': FloxWatchlistRepository.instance.toJsonList(),
        'updatedAtClient': nowIso,
        'updatedAtServer': FieldValue.serverTimestamp(),
      };

      await _sharedConnectionsDoc(user.uid)
          .set(sharedPayload, SetOptions(merge: true))
          .timeout(const Duration(seconds: 15));
      await _floxAppDoc(user.uid)
          .set(appPayload, SetOptions(merge: true))
          .timeout(const Duration(seconds: 15));

      _lastSyncedAt = nowIso;
      FloxSettingsStore.lastSyncUpdatedAt = nowIso;
      _pulledUid = user.uid;
      _statusMessage = 'Backed up to Shared Cloud Vault (${user.email ?? ''}).';
      notifyListeners();
      return FirebaseVaultResult(ok: true, message: _statusMessage);
    } catch (e) {
      _statusMessage = 'Cloud push error: $e';
      notifyListeners();
      return FirebaseVaultResult(ok: false, message: _statusMessage);
    }
  }

  /// Debounced background cloud push triggered whenever connections, profile,
  /// or FLOX settings change while signed in (only after initial pull check).
  void scheduleBackgroundPush() {
    if (_suppressAutoPush || !isSignedIn || _pulledUid != currentUser?.uid) {
      return;
    }
    _pushDebounce?.cancel();
    _pushDebounce = Timer(const Duration(milliseconds: 1200), () {
      if (!_suppressAutoPush && isSignedIn && _pulledUid == currentUser?.uid) {
        unawaited(pushToCloud());
      }
    });
  }
}
