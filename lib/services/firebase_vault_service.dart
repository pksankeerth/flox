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
    _statusMessage = 'Signing in to Shared Cloud Vault...';
    notifyListeners();
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );
      FloxSettingsStore.linkedAccountEmail = cleanEmail;
      final pullRes = await pullFromCloud();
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
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}
    _statusMessage = 'Signed out • Local filesDir config preserved.';
    notifyListeners();
  }

  /// Pulls `users/{uid}/shared_connections/default` and `users/{uid}/apps/flox`,
  /// merges them into local `filesDir` storage, and refreshes active profile &
  /// connections immediately.
  Future<FirebaseVaultResult> pullFromCloud() async {
    final user = currentUser;
    if (user == null) {
      return const FirebaseVaultResult(
        ok: false,
        message: 'Sign in first to pull from Cloud Vault.',
      );
    }

    _suppressAutoPush = true;
    try {
      final sharedSnap = await _sharedConnectionsDoc(user.uid)
          .get()
          .timeout(const Duration(seconds: 15));
      final appSnap = await _floxAppDoc(user.uid)
          .get()
          .timeout(const Duration(seconds: 15));

      int updatedServices = 0;
      String? syncedProfileName;

      if (sharedSnap.exists && sharedSnap.data() != null) {
        final sharedData = Map<String, dynamic>.from(sharedSnap.data()!);
        final syncedProfile =
            await FloxProfileStorage.applySyncedProfileMetadata(sharedData);
        syncedProfileName = syncedProfile?.name;
        updatedServices = await FloxProfileStorage.applyMasterConnectionsConfig(
          sharedData,
          persist: true,
          hydrateIptvCache: true,
        );
      }

      if (appSnap.exists && appSnap.data() != null) {
        final appData = Map<String, dynamic>.from(appSnap.data()!);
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

      _lastSyncedAt = DateTime.now().toIso8601String();
      FloxSettingsStore.notifySyncChanged();
      final profileNote =
          syncedProfileName != null ? ' • Profile: $syncedProfileName' : '';
      _statusMessage =
          'Synced $updatedServices service(s)$profileNote from Cloud Vault.';
      notifyListeners();
      return FirebaseVaultResult(ok: true, message: _statusMessage);
    } catch (e) {
      _statusMessage = 'Cloud pull error: $e';
      notifyListeners();
      return FirebaseVaultResult(ok: false, message: _statusMessage);
    } finally {
      _suppressAutoPush = false;
    }
  }

  /// Pushes shared connections + active profile metadata to
  /// `users/{uid}/shared_connections/default` and FLOX UI/playback preferences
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
      final activeProfile = await FloxProfileStorage.getActiveProfile();
      final masterConnections =
          FloxProfileStorage.exportMasterConnectionsConfig();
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
        'defaultPlayerModeIndex': FloxSettingsStore.defaultPlayer.index,
        'hardwareDecoding': FloxSettingsStore.hardwareDecoding,
        'extendedSettings': FloxExtendedSettingsStore.toJson(),
        ...FloxHomeLayoutStore.instance.toJson(),
        'watchlist': FloxWatchlistRepository.instance.toJsonList(),
        'updatedAtServer': FieldValue.serverTimestamp(),
      };

      await _sharedConnectionsDoc(user.uid)
          .set(sharedPayload, SetOptions(merge: true))
          .timeout(const Duration(seconds: 15));
      await _floxAppDoc(user.uid)
          .set(appPayload, SetOptions(merge: true))
          .timeout(const Duration(seconds: 15));

      _lastSyncedAt = DateTime.now().toIso8601String();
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
  /// or FLOX settings change while signed in.
  void scheduleBackgroundPush() {
    if (_suppressAutoPush || !isSignedIn) return;
    _pushDebounce?.cancel();
    _pushDebounce = Timer(const Duration(milliseconds: 1200), () {
      if (!_suppressAutoPush && isSignedIn) {
        unawaited(pushToCloud());
      }
    });
  }
}
