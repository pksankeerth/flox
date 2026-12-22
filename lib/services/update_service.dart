import 'dart:async';
import 'package:flutter/foundation.dart'
    show ChangeNotifier, TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:url_launcher/url_launcher.dart';
import '../flox_platform_io.dart' as flox_io;
import '../flox_version_service.dart';

class UpdateService extends ChangeNotifier {
  UpdateService._();
  static final UpdateService instance = UpdateService._();

  static const Duration _minAutoCheckInterval = Duration(minutes: 10);

  FloxAppVersionInfo _currentVersion = FloxVersionService.instance.current;
  FloxOtaReleaseInfo? _availableRelease;
  bool _isChecking = false;
  bool _isDownloading = false;
  double? _downloadProgress;
  String _statusMessage = '';
  bool _isDismissed = false;
  String _dismissedVersionKey = '';
  DateTime? _lastCheckedAt;
  Future<FloxOtaReleaseInfo?>? _inFlightCheck;

  FloxAppVersionInfo get currentVersion => _currentVersion;
  FloxOtaReleaseInfo? get availableRelease => _availableRelease;
  bool get isChecking => _isChecking;
  bool get isDownloading => _isDownloading;
  double? get downloadProgress => _downloadProgress;
  String get statusMessage => _statusMessage;
  bool get isDismissed => _isDismissed;
  DateTime? get lastCheckedAt => _lastCheckedAt;

  bool get hasUpdate =>
      _availableRelease != null && _availableRelease!.hasNewer;

  bool get shouldShowBanner => hasUpdate && !_isDismissed;

  String get latestVersionTag {
    final rel = _availableRelease;
    if (rel == null || rel.displayVersion.isEmpty) return '';
    return 'v${rel.displayVersion}';
  }

  String get latestApkUrl {
    final rel = _availableRelease;
    if (rel != null && rel.apkUrl.trim().isNotEmpty) {
      return FloxVersionService.normalizeReleaseAssetUrl(rel.apkUrl);
    }
    return '';
  }

  String get changelogSummary {
    final raw = _availableRelease?.notes.trim() ?? '';
    if (raw.isEmpty) {
      return 'A newer OmiaTV build ($latestVersionTag) is ready with playback, UI, and stability improvements.';
    }
    final cleaned = raw
        .replaceAll(RegExp(r'\r\n?'), '\n')
        .split('\n')
        .map((line) => line.replaceFirst(RegExp(r'^[#*\-\s]+'), '').trim())
        .where((line) => line.isNotEmpty)
        .take(2)
        .join(' • ');
    return cleaned.isNotEmpty ? cleaned : raw;
  }

  void dismissBanner() {
    _isDismissed = true;
    _isDownloading = false;
    _downloadProgress = null;
    _dismissedVersionKey = _availableRelease?.displayVersion ?? '';
    notifyListeners();
  }

  Future<FloxOtaReleaseInfo?> checkForUpdate({bool force = false}) {
    if (_inFlightCheck != null) return _inFlightCheck!;
    if (!force &&
        _lastCheckedAt != null &&
        DateTime.now().difference(_lastCheckedAt!) < _minAutoCheckInterval) {
      return Future<FloxOtaReleaseInfo?>.value(_availableRelease);
    }
    final future = _checkInternal();
    _inFlightCheck = future;
    return future;
  }

  Future<FloxOtaReleaseInfo?> _checkInternal() async {
    _isChecking = true;
    _statusMessage = 'Checking OmiaTV release channel...';
    notifyListeners();

    try {
      _currentVersion = await FloxVersionService.readRunningPlatformVersion();
      unawaited(FloxVersionService.instance.load(forceRefresh: kIsWeb));

      final release = await FloxVersionService.instance.checkForOtaUpdate();
      _lastCheckedAt = DateTime.now();
      _availableRelease = release;

      if (release == null) {
        _statusMessage =
            'You are on OmiaTV ${_currentVersion.versionTag} (no newer release found).';
      } else if (release.hasNewer) {
        if (_dismissedVersionKey != release.displayVersion) {
          _isDismissed = false;
        }
        _statusMessage = kIsWeb
            ? 'New Web version v${release.displayVersion} is ready to reload.'
            : (defaultTargetPlatform == TargetPlatform.android
                ? 'OmiaTV v${release.displayVersion} is ready to download and install.'
                : 'OmiaTV v${release.displayVersion} is available.');
      } else {
        _statusMessage =
            'OmiaTV ${_currentVersion.versionTag} is up to date (latest v${release.displayVersion}).';
      }
      return release;
    } catch (e) {
      _statusMessage = 'Update check failed: $e';
      return _availableRelease;
    } finally {
      _isChecking = false;
      _inFlightCheck = null;
      notifyListeners();
    }
  }

  Future<({bool launched, String message})> installAvailableUpdate() async {
    if (_isDownloading) {
      return (launched: false, message: 'Update is already in progress.');
    }
    var release = _availableRelease;
    if (release == null || !release.hasNewer) {
      release = await checkForUpdate(force: true);
    }
    if (release == null || !release.hasNewer) {
      final msg =
          'OmiaTV ${_currentVersion.versionTag} is already on the latest version.';
      _statusMessage = msg;
      notifyListeners();
      return (launched: false, message: msg);
    }

    if (kIsWeb) {
      return reloadWebNewVersion();
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      final canInstall = await FloxVersionService.canRequestPackageInstalls();
      if (!canInstall) {
        final openedSettings =
            await FloxVersionService.requestInstallPackagesPermission();
        final msg = openedSettings
            ? 'Enable "Install unknown apps" for OmiaTV, then tap Download & Install again.'
            : 'Enable "Install unknown apps" for OmiaTV in Fire TV / Android Settings, then tap Download & Install again.';
        _isDownloading = false;
        _downloadProgress = null;
        _statusMessage = msg;
        notifyListeners();
        return (launched: false, message: msg);
      }
    }

    _isDownloading = true;
    _downloadProgress = 0.0;
    _statusMessage = 'Downloading OmiaTV v${release.displayVersion}...';
    notifyListeners();

    try {
      final result = await FloxVersionService.downloadAndInstallPlatformUpdate(
        release: release,
        onProgress: (frac, msg) {
          _downloadProgress = frac.clamp(0.0, 1.0);
          _statusMessage = msg;
          notifyListeners();
        },
      );
      _statusMessage = result.message;
      return result;
    } catch (e) {
      final cleaned = e.toString().replaceFirst('Exception: ', '').trim();
      final msg = cleaned.isNotEmpty ? cleaned : 'Update failed: $e';
      _downloadProgress = null;
      _statusMessage = msg;
      return (launched: false, message: msg);
    } finally {
      _isDownloading = false;
      _downloadProgress = null;
      notifyListeners();
    }
  }

  Future<({bool launched, String message})> reloadWebNewVersion() async {
    if (!kIsWeb) {
      return (launched: false, message: 'Web reload is only used on Web.');
    }
    _isDownloading = true;
    _downloadProgress = null;
    _statusMessage = 'Clearing cached service-worker assets & reloading...';
    notifyListeners();

    try {
      await flox_io.clearWebCachesAndReload();
      return (
        launched: true,
        message: 'Reloading newest OmiaTV Web build...',
      );
    } catch (e) {
      _isDownloading = false;
      final msg = 'Could not reload Web build: $e';
      _statusMessage = msg;
      notifyListeners();
      return (launched: false, message: msg);
    }
  }

  Future<bool> openAndroidApkDownload() async {
    final target = latestApkUrl;
    if (target.isEmpty) return false;
    final uri = Uri.tryParse(target);
    if (uri == null) return false;
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
