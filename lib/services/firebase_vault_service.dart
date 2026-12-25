import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier, debugPrint;
import 'package:http/http.dart' as http;
import '../addons_screen.dart';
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
        ).timeout(const Duration(seconds: 4));
      }
      _isInitialized = Firebase.apps.isNotEmpty;
      if (_isInitialized) {
        final user = currentUser;
        _statusMessage = user != null
            ? 'Signed in as ${user.email ?? user.uid}'
            : 'Firebase ready • Sign in to sync across devices';
        if (user != null && _pulledUid == null) {
          unawaited(
            pullFromCloud()
                .timeout(const Duration(seconds: 5))
                .catchError((Object e) {
              debugPrint('Background cloud pull skipped: $e');
              return const FirebaseVaultResult(
                ok: false,
                message: 'Cloud pull timed out',
              );
            }),
          );
        }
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

  final Map<String, ({String code, DateTime expiresAt})> _pendingOtps = {};

  static const String _smtpOtpRelayUrl =
      'https://flox-smtp-relay.workers.dev/send-otp';

  Future<FirebaseVaultResult> sendSignUpOtp({required String email}) async {
    final cleanEmail = email.trim().toLowerCase();
    if (!cleanEmail.contains('@') || !cleanEmail.contains('.')) {
      return const FirebaseVaultResult(
        ok: false,
        message: 'Enter a valid email address first.',
      );
    }
    final rng = Random.secure();
    final code = (100000 + rng.nextInt(900000)).toString();
    _pendingOtps[cleanEmail] = (
      code: code,
      expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 10)),
    );

    _isBusy = true;
    _statusMessage = 'Sending verification OTP to $cleanEmail...';
    notifyListeners();
    try {
      final res = await http
          .post(
            Uri.parse(_smtpOtpRelayUrl),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'to': cleanEmail,
              'email': cleanEmail,
              'otp': code,
              'app': 'FLOX',
              'subject': 'OmiaTV Cloud Vault Verification Code: $code',
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        _statusMessage = 'OTP sent to $cleanEmail. Enter the 6-digit code.';
        return FirebaseVaultResult(ok: true, message: _statusMessage);
      }
      _statusMessage =
          'SMTP relay unavailable (${res.statusCode}). You can still verify via Firebase email link on Create Account.';
      return FirebaseVaultResult(ok: true, message: _statusMessage);
    } catch (_) {
      _statusMessage =
          'OTP relay unreachable. Enter OTP if received, or leave blank to verify via Firebase email.';
      return FirebaseVaultResult(ok: true, message: _statusMessage);
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<FirebaseVaultResult> verifyOtpAndSignUp({
    required String email,
    required String password,
    required String otpCode,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final cleanOtp = otpCode.trim();
    final pending = _pendingOtps[cleanEmail];
    if (pending != null && cleanOtp.isNotEmpty) {
      if (DateTime.now().toUtc().isAfter(pending.expiresAt)) {
        _pendingOtps.remove(cleanEmail);
        return const FirebaseVaultResult(
          ok: false,
          message: 'OTP expired. Request a new verification code.',
        );
      }
      if (cleanOtp != pending.code) {
        return const FirebaseVaultResult(
          ok: false,
          message: 'Invalid 6-digit OTP code. Please check and try again.',
        );
      }
      _pendingOtps.remove(cleanEmail);
    }

    final res = await signUp(email: cleanEmail, password: password);
    if (res.ok && cleanOtp.isEmpty) {
      try {
        await currentUser?.sendEmailVerification();
      } catch (_) {}
    }
    return res;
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
    FloxSettingsStore.linkedAccountEmail = '';
    FloxSettingsStore.lastSyncedAt = '';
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

      if ((appData['profiles'] is List &&
              (appData['profiles'] as List).isNotEmpty) ||
          appData['deletedProfiles'] is Map) {
        final mergedActive = await FloxProfileStorage.mergeRemoteProfiles(
          (appData['profiles'] as List?) ?? const [],
          activeProfileIdHint: appData['activeProfileId']?.toString(),
          remoteDeletedTombstones: appData['deletedProfiles'],
        );
        if (mergedActive != null) {
          syncedProfileName = mergedActive.name;
          mergedProfilesFromAppDoc = true;
        }
      }

      if (appData['_stremio_addons'] is List &&
          (appData['_stremio_addons'] as List).isNotEmpty) {
        try {
          final restoredAddons = (appData['_stremio_addons'] as List)
              .whereType<Map>()
              .map((e) => FloxExtensionItem.fromJson(Map<String, dynamic>.from(e)))
              .toList();
          if (restoredAddons.isNotEmpty) {
            AddonsRegistry.mergeRestoredList(
              AddonsRegistry.sharedStremioAddons,
              AddonsRegistry.defaultStremioAddons(),
              restoredAddons,
            );
            AddonsRegistry.notifyChanged();
            await FloxProfileStorage.saveAddons();
          }
        } catch (_) {}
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
      // Non-destructive guard: if this session hasn't pulled yet, merge any
      // existing remote profiles, tombstones, and connections first so a fresh
      // Web session never drops Kam or overwrites populated cloud configs.
      if (_pulledUid != user.uid) {
        try {
          final appSnap = await _getDocServerFirst(_floxAppDoc(user.uid));
          final appData = appSnap.exists ? appSnap.data() : null;
          if (appData != null &&
              ((appData['profiles'] is List &&
                      (appData['profiles'] as List).isNotEmpty) ||
                  appData['deletedProfiles'] is Map)) {
            await FloxProfileStorage.mergeRemoteProfiles(
              (appData['profiles'] as List?) ?? const [],
              activeProfileIdHint: appData['activeProfileId']?.toString(),
              remoteDeletedTombstones: appData['deletedProfiles'],
            );
          }
          final sharedSnap =
              await _getDocServerFirst(_sharedConnectionsDoc(user.uid));
          final sharedData = sharedSnap.exists ? sharedSnap.data() : null;
          if (sharedData != null && sharedData.isNotEmpty) {
            await FloxProfileStorage.applyMasterConnectionsConfig(
              sharedData,
              persist: true,
              hydrateIptvCache: true,
            );
          }
        } catch (_) {}
      }
      final profiles = await FloxProfileStorage.loadProfiles(allowEmpty: true);
      final tombstones = await FloxProfileStorage.loadDeletedProfileTombstones();
      final activeProfile = await FloxProfileStorage.getActiveProfile();
      final masterConnections =
          FloxProfileStorage.exportMasterConnectionsConfig(omitEmpty: true);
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

      final watchlist = FloxWatchlistRepository.instance.toJsonList();
      final stremioAddons =
          AddonsRegistry.sharedStremioAddons.map((a) => a.toJson()).toList();
      final appPayload = <String, dynamic>{
        'appId': 'flox',
        'activeProfileId':
            activeProfile?.id ?? FloxProfileStorage.activeProfileId,
        if (profiles.isNotEmpty || tombstones.isNotEmpty)
          'profiles':
              profiles.map(FloxProfileStorage.buildCloudProfileEntry).toList(),
        if (tombstones.isNotEmpty) 'deletedProfiles': tombstones,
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
        if (stremioAddons.isNotEmpty) '_stremio_addons': stremioAddons,
        if (watchlist.isNotEmpty) 'watchlist': watchlist,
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
      FloxSettingsStore.notifySyncChanged();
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
