import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart'
    show TargetPlatform, ValueNotifier, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'changelog_data.dart';
import 'flox_logo.dart';
import 'flox_platform_io.dart' as flox_io;
import 'flox_typography.dart';
import 'settings_screen.dart';
import 'tv_focus.dart';
import 'widgets/flox_slanted_ui.dart';

class FloxOtaReleaseInfo {
  final String version;
  final int? buildNumber;
  final String apkUrl;
  final String desktopUrl;
  final String releasePageUrl;
  final String notes;
  final bool hasNewer;

  const FloxOtaReleaseInfo({
    required this.version,
    this.buildNumber,
    required this.apkUrl,
    this.desktopUrl = '',
    this.releasePageUrl = '',
    required this.notes,
    required this.hasNewer,
  });

  String get displayVersion =>
      buildNumber != null && buildNumber! > 0 ? '$version+$buildNumber' : version;
}

class AppUpdateInfo {
  final FloxOtaReleaseInfo release;
  final String version;
  final int? buildNumber;
  final String notes;
  final bool isManualCheck;
  final int checkSequence;

  const AppUpdateInfo({
    required this.release,
    required this.version,
    this.buildNumber,
    required this.notes,
    this.isManualCheck = false,
    this.checkSequence = 0,
  });

  String get displayVersion => release.displayVersion;
  String get versionTag => 'v$displayVersion';
}

class FloxAppVersionInfo {
  final String version;
  final String buildNumber;

  const FloxAppVersionInfo({
    required this.version,
    required this.buildNumber,
  });

  String get displayVersion =>
      buildNumber.isNotEmpty ? '$version+$buildNumber' : version;

  String get versionTag => 'v$displayVersion';

  String get fullLabel => buildNumber.isNotEmpty
      ? 'OmiaTV v$version (Build $buildNumber)'
      : 'OmiaTV v$version';

  String get buildStamp =>
      'Build: v$displayVersion · ${FloxVersionService.shortGitSha}';
}

class FloxVersionService {
  FloxVersionService._();
  static final FloxVersionService instance = FloxVersionService._();

  static const String appVersion = '1.10.17';
  static const String appBuildNumber = '292';
  static const String gitSha =
      String.fromEnvironment('GIT_SHA', defaultValue: 'dev');

  static String get shortGitSha {
    final trimmed = gitSha.trim();
    if (trimmed.isEmpty) return 'dev';
    return trimmed.length > 7 ? trimmed.substring(0, 7) : trimmed;
  }

  static String formatBuildStamp({
    required String version,
    String buildNumber = '',
  }) {
    final display =
        buildNumber.isNotEmpty ? '$version+$buildNumber' : version;
    return 'Build: v$display · $shortGitSha';
  }
  static const String publicReleasesRepo = 'pksankeerth/OmiaTv';
  static const String downloadShortCode = '1699207';
  static const String downloadShortUrl = 'aftv.news/1699207';
  static const String directLatestApkUrl =
      'https://github.com/$publicReleasesRepo/releases/latest/download/app-release.apk';
  static const String defaultReleaseApkUrl = directLatestApkUrl;

  /// Normalizes literal `+` inside a GitHub Releases `/download/vX.Y.Z+N/`
  /// path segment to `%2B` so URLs match GitHub's published asset URLs.
  static String normalizeReleaseAssetUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    return trimmed.replaceAllMapped(
      RegExp(r'(/releases/(?:download|tag)/[^/]+)'),
      (m) => m.group(1)!.replaceAll('+', '%2B'),
    );
  }

  static String get _fallbackSemver {
    final latest = FloxChangelogData.releases.isNotEmpty
        ? FloxChangelogData.releases.first.version
        : 'v$appVersion';
    return latest.replaceFirst(RegExp(r'^[vV]'), '').trim();
  }

  final ValueNotifier<FloxAppVersionInfo> versionNotifier =
      ValueNotifier<FloxAppVersionInfo>(
    FloxAppVersionInfo(
      version: _fallbackSemver,
      buildNumber: appBuildNumber,
    ),
  );

  static const MethodChannel _nativeChannel =
      MethodChannel('com.flox.app.flox/system');
  static bool _startupPromptChecked = false;
  static const Duration _periodicCheckInterval = Duration(minutes: 20);
  static const Duration _resumeThrottleInterval = Duration(minutes: 2);
  static const Duration _updateModalCooldown = Duration(hours: 24);
  static const String _kSkippedUpdateVersionKey =
      'omiatv_skipped_update_version';
  static const String _kSnoozedUpdateUntilKey =
      'omiatv_update_modal_snooze_until_ms';

  final ValueNotifier<AppUpdateInfo?> availableUpdateNotifier =
      ValueNotifier<AppUpdateInfo?>(null);
  final ValueNotifier<String> skippedUpdateVersionNotifier =
      ValueNotifier<String>('');
  final Set<String> _notifiedToastVersions = <String>{};
  int _snoozedUntilMs = 0;
  bool _updatePrefsLoaded = false;
  Timer? _periodicUpdateTimer;
  _VersionLifecycleObserver? _lifecycleObserver;
  DateTime? _lastBackgroundCheckAt;
  Future<AppUpdateInfo?>? _inFlightBackgroundCheck;
  int _updateCheckSeq = 0;

  bool _loadedOnce = false;
  Future<FloxAppVersionInfo>? _inFlight;

  FloxAppVersionInfo get current => versionNotifier.value;

  void startPeriodicUpdateChecks() {
    if (_periodicUpdateTimer == null) {
      _periodicUpdateTimer = Timer.periodic(
        _periodicCheckInterval,
        (_) => unawaited(checkForBackgroundUpdate()),
      );
    }
    if (_lifecycleObserver == null) {
      _lifecycleObserver = _VersionLifecycleObserver(
        onResumed: () {
          final last = _lastBackgroundCheckAt;
          if (last == null ||
              DateTime.now().difference(last) >= _resumeThrottleInterval) {
            unawaited(checkForBackgroundUpdate());
          }
        },
      );
      WidgetsBinding.instance.addObserver(_lifecycleObserver!);
    }
  }

  void stopPeriodicUpdateChecks() {
    _periodicUpdateTimer?.cancel();
    _periodicUpdateTimer = null;
    if (_lifecycleObserver != null) {
      WidgetsBinding.instance.removeObserver(_lifecycleObserver!);
      _lifecycleObserver = null;
    }
  }

  Future<void> _ensureUpdatePrefsLoaded() async {
    if (_updatePrefsLoaded) return;
    _updatePrefsLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      skippedUpdateVersionNotifier.value =
          prefs.getString(_kSkippedUpdateVersionKey) ?? '';
      _snoozedUntilMs = prefs.getInt(_kSnoozedUpdateUntilKey) ?? 0;
    } catch (_) {}
  }

  bool isVersionSkipped(String displayVersion) {
    final target = displayVersion.trim();
    if (target.isEmpty) return false;
    return skippedUpdateVersionNotifier.value.trim() == target;
  }

  bool isUpdateModalSnoozed() {
    if (_snoozedUntilMs <= 0) return false;
    return DateTime.now().millisecondsSinceEpoch < _snoozedUntilMs;
  }

  Future<void> skipUpdateVersion(String displayVersion) async {
    final target = displayVersion.trim();
    if (target.isEmpty) return;
    skippedUpdateVersionNotifier.value = target;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kSkippedUpdateVersionKey, target);
    } catch (_) {}
  }

  Future<void> snoozeUpdatePrompt({
    Duration duration = _updateModalCooldown,
  }) async {
    final untilMs =
        DateTime.now().add(duration).millisecondsSinceEpoch;
    _snoozedUntilMs = untilMs;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kSnoozedUpdateUntilKey, untilMs);
    } catch (_) {}
  }

  bool shouldShowUpdateToast(AppUpdateInfo info) {
    final key = info.displayVersion;
    if (key.isEmpty) return false;
    if (!info.isManualCheck && _notifiedToastVersions.contains(key)) {
      return false;
    }
    return true;
  }

  void markUpdateToastShown(String displayVersion) {
    if (displayVersion.isNotEmpty) {
      _notifiedToastVersions.add(displayVersion);
    }
  }

  AppUpdateInfo? _syncAvailableUpdate(
    FloxOtaReleaseInfo? release, {
    bool manual = false,
  }) {
    if (release == null || !release.hasNewer) {
      availableUpdateNotifier.value = null;
      return null;
    }
    if (manual) {
      _notifiedToastVersions.remove(release.displayVersion);
    }
    final info = AppUpdateInfo(
      release: release,
      version: release.version,
      buildNumber: release.buildNumber,
      notes: release.notes,
      isManualCheck: manual,
      checkSequence: ++_updateCheckSeq,
    );
    availableUpdateNotifier.value = info;
    return info;
  }

  Future<AppUpdateInfo?> checkForBackgroundUpdate({bool manual = false}) {
    if (_inFlightBackgroundCheck != null) return _inFlightBackgroundCheck!;
    final future = () async {
      try {
        await _ensureUpdatePrefsLoaded();
        final release = await checkForOtaUpdate(manual: manual);
        _lastBackgroundCheckAt = DateTime.now();
        return _syncAvailableUpdate(release, manual: manual);
      } catch (_) {
        return availableUpdateNotifier.value;
      } finally {
        _inFlightBackgroundCheck = null;
      }
    }();
    _inFlightBackgroundCheck = future;
    return future;
  }

  static ({String semver, int? build}) _splitVersionParts(String raw) {
    final cleaned = raw.replaceFirst(RegExp(r'^[vV]'), '').trim();
    final plusIdx = cleaned.indexOf('+');
    if (plusIdx > 0) {
      final semver = cleaned.substring(0, plusIdx).trim();
      final buildStr =
          cleaned.substring(plusIdx + 1).replaceAll(RegExp(r'[^0-9]'), '');
      return (semver: semver, build: int.tryParse(buildStr));
    }
    return (semver: cleaned, build: null);
  }

  static int compareVersionAndBuild(
    String remoteVersion,
    String localVersion, {
    int? remoteBuild,
    int? localBuild,
  }) {
    final rSplit = _splitVersionParts(remoteVersion);
    final lSplit = _splitVersionParts(localVersion);

    List<int> parseParts(String s) => s
        .split('.')
        .map((p) => int.tryParse(p.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();

    final pa = parseParts(rSplit.semver);
    final pb = parseParts(lSplit.semver);
    for (int i = 0; i < 3; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }

    final effRemoteBuild = remoteBuild ?? rSplit.build;
    final effLocalBuild = localBuild ?? lSplit.build;
    if (effRemoteBuild != null && effLocalBuild != null) {
      return effRemoteBuild.compareTo(effLocalBuild);
    }
    return 0;
  }

  static Future<FloxAppVersionInfo> readRunningPlatformVersion() async {
    String version = _fallbackSemver;
    String buildNumber = appBuildNumber;
    try {
      final info = await PackageInfo.fromPlatform();
      final pkgVer = info.version.trim();
      final pkgBuild = info.buildNumber.trim();
      if (pkgVer.isNotEmpty) version = pkgVer;
      if (pkgBuild.isNotEmpty) buildNumber = pkgBuild;
    } catch (_) {}
    return FloxAppVersionInfo(version: version, buildNumber: buildNumber);
  }

  Future<FloxOtaReleaseInfo?> checkForOtaUpdate({
    Duration timeout = const Duration(seconds: 7),
    bool manual = false,
  }) async {
    final runningInfo = await readRunningPlatformVersion();
    unawaited(load(forceRefresh: kIsWeb));
    final base = FloxSettingsStore.webConfiguratorBaseUrl.trim();
    final cleanBase =
        base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    final ts = DateTime.now().millisecondsSinceEpoch;
    final localBuildInt = int.tryParse(runningInfo.buildNumber.trim());

    final client = http.Client();
    try {
      // 1. Primary source: GitHub Releases API `releases/latest`.
      //    Always pick the exact published `.apk` asset `browser_download_url`
      //    so tag mismatches or `+` / `%2B` encoding never cause a 404.
      try {
        final ghUri = Uri.parse(
          'https://api.github.com/repos/$publicReleasesRepo/releases/latest?t=$ts',
        );
        final res = await client
            .get(
              ghUri,
              headers: const {
                'Accept': 'application/vnd.github+json',
                'User-Agent': 'OmiaTV-Updater/1.0',
                'Cache-Control': 'no-cache, no-store, must-revalidate',
                'Pragma': 'no-cache',
              },
            )
            .timeout(timeout);
        if (res.statusCode == 200 && res.body.trim().isNotEmpty) {
          final data = jsonDecode(res.body);
          if (data is Map<String, dynamic>) {
            final rawVer = (data['tag_name'] ?? data['name'] ?? '')
                .toString()
                .replaceFirst(RegExp(r'^[vV]'), '')
                .trim();
            final splitVer = _splitVersionParts(rawVer);
            final foundBuild = splitVer.build;
            final rawNotes = (data['body'] ?? '').toString().trim();
            final rawHtmlUrl = (data['html_url'] ?? '').toString().trim();
            String foundApkUrl = '';
            String foundDesktopUrl = '';

            if (data['assets'] is List) {
              for (final asset in (data['assets'] as List)) {
                if (asset is! Map) continue;
                final dl =
                    (asset['browser_download_url'] ?? '').toString().trim();
                final lower = dl.toLowerCase();
                if (foundApkUrl.isEmpty && lower.endsWith('.apk')) {
                  foundApkUrl = dl;
                } else if (foundDesktopUrl.isEmpty &&
                    (lower.endsWith('.exe') ||
                        lower.endsWith('.msix') ||
                        lower.endsWith('.msi') ||
                        (lower.endsWith('.zip') && lower.contains('win')))) {
                  foundDesktopUrl = dl;
                }
              }
            }

            if (splitVer.semver.isNotEmpty) {
              final hasNewer = compareVersionAndBuild(
                    splitVer.semver,
                    runningInfo.version,
                    remoteBuild: foundBuild,
                    localBuild: localBuildInt,
                  ) >
                  0;
              final release = FloxOtaReleaseInfo(
                version: splitVer.semver,
                buildNumber: foundBuild,
                apkUrl: foundApkUrl,
                desktopUrl: foundDesktopUrl,
                releasePageUrl: rawHtmlUrl.startsWith('http')
                    ? rawHtmlUrl
                    : 'https://github.com/$publicReleasesRepo/releases/latest',
                notes: rawNotes,
                hasNewer: hasNewer,
              );
              _lastBackgroundCheckAt = DateTime.now();
              _syncAvailableUpdate(release, manual: manual);
              return release;
            }
          }
        }
      } catch (_) {
        // Fall through to version.json fallback only when GitHub API fails.
      }

      // 2. Fallback: version.json endpoints (only when GitHub Releases API fails).
      final fallbackEndpoints = <String>[
        if (kIsWeb) ...[
          'https://raw.githubusercontent.com/$publicReleasesRepo/main/version.json?t=$ts',
          Uri.base.resolve('version.json').replace(
            queryParameters: {'t': '$ts'},
          ).toString(),
        ] else ...[
          'https://raw.githubusercontent.com/$publicReleasesRepo/main/version.json?t=$ts',
          if (cleanBase.isNotEmpty) '$cleanBase/version.json?t=$ts',
          if (cleanBase.isNotEmpty) '$cleanBase/api/release?t=$ts',
        ],
      ];

      String foundVersion = '';
      int? foundBuild;
      String foundNotes = '';
      String foundApkUrl = '';
      String foundDesktopUrl = '';
      String foundReleasePageUrl = cleanBase.isNotEmpty
          ? cleanBase
          : 'https://github.com/$publicReleasesRepo/releases/latest';

      for (final endpoint in fallbackEndpoints) {
        try {
          final res = await client
              .get(
                Uri.parse(endpoint),
                headers: const {
                  'Accept': 'application/json',
                  'Cache-Control': 'no-cache, no-store, must-revalidate',
                  'Pragma': 'no-cache',
                },
              )
              .timeout(timeout);
          if (res.statusCode != 200 || res.body.trim().isEmpty) continue;
          final data = jsonDecode(res.body);
          if (data is! Map<String, dynamic>) continue;

          final rawVer = (data['version'] ?? data['tag_name'] ?? '')
              .toString()
              .replaceFirst(RegExp(r'^[vV]'), '')
              .trim();
          final splitVer = _splitVersionParts(rawVer);
          final parsedBuild = int.tryParse(
                (data['build_number'] ?? data['buildNumber'] ?? '').toString(),
              ) ??
              splitVer.build;
          final rawNotes =
              (data['notes'] ?? data['body'] ?? '').toString().trim();
          final rawApkUrl = normalizeReleaseAssetUrl(
            (data['apk_url'] ??
                    data['apkUrl'] ??
                    data['downloadUrl'] ??
                    '')
                .toString(),
          );
          final rawDesktopUrl = normalizeReleaseAssetUrl(
            (data['windows_url'] ??
                    data['desktop_url'] ??
                    data['windowsUrl'] ??
                    data['desktopUrl'] ??
                    '')
                .toString(),
          );
          final rawHtmlUrl =
              (data['html_url'] ?? data['release_url'] ?? '').toString().trim();
          if (rawHtmlUrl.startsWith('http')) {
            foundReleasePageUrl = rawHtmlUrl;
          }

          final isCandidateNewer = splitVer.semver.isNotEmpty &&
              (foundVersion.isEmpty ||
                  compareVersionAndBuild(
                        splitVer.semver,
                        foundVersion,
                        remoteBuild: parsedBuild,
                        localBuild: foundBuild,
                      ) >
                      0);
          if (isCandidateNewer) {
            foundVersion = splitVer.semver;
            foundBuild = parsedBuild;
            if (rawNotes.isNotEmpty) foundNotes = rawNotes;
            if (rawApkUrl.isNotEmpty) foundApkUrl = rawApkUrl;
            if (rawDesktopUrl.isNotEmpty) foundDesktopUrl = rawDesktopUrl;
          } else {
            if (parsedBuild != null && foundBuild == null) {
              foundBuild = parsedBuild;
            }
            if (foundNotes.isEmpty && rawNotes.isNotEmpty) {
              foundNotes = rawNotes;
            }
            if (foundApkUrl.isEmpty && rawApkUrl.isNotEmpty) {
              foundApkUrl = rawApkUrl;
            }
            if (foundDesktopUrl.isEmpty && rawDesktopUrl.isNotEmpty) {
              foundDesktopUrl = rawDesktopUrl;
            }
          }
        } catch (_) {}
      }

      if (foundVersion.isEmpty &&
          foundApkUrl.isEmpty &&
          foundDesktopUrl.isEmpty) {
        return null;
      }

      final hasNewer = foundVersion.isNotEmpty &&
          compareVersionAndBuild(
                foundVersion,
                runningInfo.version,
                remoteBuild: foundBuild,
                localBuild: localBuildInt,
              ) >
              0;

      final effectiveVersion =
          foundVersion.isNotEmpty ? foundVersion : runningInfo.version;

      final release = FloxOtaReleaseInfo(
        version: effectiveVersion,
        buildNumber: foundBuild,
        apkUrl: foundApkUrl,
        desktopUrl: foundDesktopUrl,
        releasePageUrl: foundReleasePageUrl,
        notes: foundNotes,
        hasNewer: hasNewer,
      );
      _lastBackgroundCheckAt = DateTime.now();
      _syncAvailableUpdate(release, manual: manual);
      return release;
    } finally {
      client.close();
    }
  }

  static Future<bool> canRequestPackageInstalls() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    try {
      final allowed =
          await _nativeChannel.invokeMethod<bool>('canRequestPackageInstalls');
      return allowed ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<bool> requestInstallPackagesPermission() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      final opened = await _nativeChannel
          .invokeMethod<bool>('requestInstallPackagesPermission');
      return opened ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> downloadAndLaunchApkUpdate({
    required String apkUrl,
    required String version,
    void Function(double fraction, String status)? onProgress,
  }) async {
    if (kIsWeb || apkUrl.trim().isEmpty) return false;
    onProgress?.call(0.0, 'Downloading OmiaTV v$version update APK...');
    String? cacheDir;
    try {
      cacheDir = await _nativeChannel.invokeMethod<String>('getApkCacheDir');
    } catch (_) {}

    final normalizedUrl = normalizeReleaseAssetUrl(apkUrl);
    final outPath = await flox_io.downloadStreamToApkFile(
      url: normalizedUrl,
      version: version,
      preferredDir: cacheDir,
      onProgress: (frac) {
        onProgress?.call(
          frac,
          'Downloading OmiaTV v$version: ${(frac * 100).round()}%',
        );
      },
    );
    if (outPath == null || outPath.isEmpty) {
      throw Exception('APK download unsupported on this platform');
    }

    if (!await canRequestPackageInstalls()) {
      final openedSettings = await requestInstallPackagesPermission();
      throw Exception(
        openedSettings
            ? 'Enable "Install unknown apps" for OmiaTV, then tap Download & Install again.'
            : 'Enable "Install unknown apps" for OmiaTV in Device Settings > My Fire TV > Developer Options, then retry.',
      );
    }

    onProgress?.call(1.0, 'Launching Android package installer...');
    final launched = await _nativeChannel.invokeMethod<bool>(
      'installApk',
      {'filePath': outPath},
    );
    return launched == true;
  }

  static Future<({bool launched, String message})> downloadAndInstallPlatformUpdate({
    required FloxOtaReleaseInfo release,
    void Function(double fraction, String status)? onProgress,
  }) async {
    if (kIsWeb) {
      onProgress?.call(0.5, 'Clearing stale Web cache & service workers...');
      await flox_io.clearWebCachesAndReload();
      return (
        launched: true,
        message: 'Reloading newest OmiaTV Web build...',
      );
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      if (release.apkUrl.trim().isEmpty) {
        return (
          launched: false,
          message:
              'Release APK is still building — try again in 2 minutes.',
        );
      }
      try {
        final launched = await downloadAndLaunchApkUpdate(
          apkUrl: release.apkUrl,
          version: release.version,
          onProgress: onProgress,
        );
        return (
          launched: launched,
          message: launched
              ? 'Android package installer launched for v${release.version}.'
              : 'Could not launch Android package installer.',
        );
      } catch (e) {
        final errStr = e.toString().replaceFirst('Exception: ', '').trim();
        if (errStr.contains('404')) {
          return (
            launched: false,
            message:
                'Release APK is still building — try again in 2 minutes.',
          );
        }
        rethrow;
      }
    }

    // Windows / Desktop: download installer/archive to Downloads & launch, or open release URL.
    if (release.desktopUrl.trim().isNotEmpty) {
      final parsed = Uri.tryParse(release.desktopUrl.trim());
      final fileName = (parsed != null && parsed.pathSegments.isNotEmpty)
          ? parsed.pathSegments.last
          : 'OmiaTV-${release.version}-setup.exe';
      onProgress?.call(0.0, 'Downloading $fileName to Downloads...');
      final savedPath = await flox_io.downloadDesktopReleaseToDownloads(
        url: release.desktopUrl,
        fileName: fileName,
        onProgress: (frac) {
          onProgress?.call(
            frac,
            'Downloading OmiaTV v${release.version}: ${(frac * 100).round()}%',
          );
        },
      );
      if (savedPath != null && savedPath.isNotEmpty) {
        onProgress?.call(1.0, 'Launching installer ($fileName)...');
        final launched = await flox_io.launchLocalInstallerFile(savedPath);
        return (
          launched: launched,
          message: launched
              ? 'Downloaded & launched $savedPath'
              : 'Saved to $savedPath — open to install v${release.version}.',
        );
      }
    }

    if (release.releasePageUrl.trim().isNotEmpty) {
      final opened = await launchUrl(
        Uri.parse(release.releasePageUrl.trim()),
        mode: LaunchMode.externalApplication,
      );
      return (
        launched: opened,
        message: opened
            ? 'Opened OmiaTV v${release.version} download page.'
            : 'Could not open release page.',
      );
    }

    return (
      launched: false,
      message: 'No Desktop installer package found for v${release.version}.',
    );
  }

  Future<void> checkAndPromptStartupUpdate(BuildContext context) async {
    if (_startupPromptChecked) {
      return;
    }
    _startupPromptChecked = true;

    await _ensureUpdatePrefsLoaded();
    final release = await checkForOtaUpdate();
    if (release == null || !release.hasNewer || !context.mounted) {
      return;
    }
    _syncAvailableUpdate(release);
    if (isVersionSkipped(release.displayVersion) || isUpdateModalSnoozed()) {
      return;
    }
    await showUpdateModal(context, release: release);
  }

  Future<void> showUpdateModal(
    BuildContext context, {
    FloxOtaReleaseInfo? release,
  }) async {
    final running = await readRunningPlatformVersion();
    final effectiveRelease =
        release ?? availableUpdateNotifier.value?.release ?? await checkForOtaUpdate();
    if (effectiveRelease == null ||
        !effectiveRelease.hasNewer ||
        !context.mounted) {
      return;
    }

    final currentTag = running.displayVersion;
    final targetTag = effectiveRelease.displayVersion;
    final highlights = effectiveRelease.notes.isNotEmpty
        ? effectiveRelease.notes
        : 'A newer OmiaTV release (v$targetTag) is available with playback, UI, and stability improvements.';
    final actionButtonLabel = kIsWeb ? 'Update Now' : 'Download & Install';
    final initialStatus = kIsWeb
        ? 'Click Update Now to clear cached assets and load v$targetTag.'
        : (defaultTargetPlatform == TargetPlatform.android
            ? (effectiveRelease.apkUrl.isNotEmpty
                ? 'Press Download & Install to update OmiaTV automatically.'
                : 'Open release page to download OmiaTV v$targetTag.')
            : (effectiveRelease.desktopUrl.isNotEmpty
                ? 'Press Download & Install to save to Downloads and run the installer.'
                : 'Press Download & Install to open the v$targetTag release download.'));

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) {
        bool isInstalling = false;
        double? downloadFraction;
        String statusText = initialStatus;

        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return Focus(
              canRequestFocus: false,
              onKeyEvent: (_, event) {
                if (event is KeyDownEvent &&
                    isTvBackKey(event.logicalKey) &&
                    !isInstalling) {
                  Navigator.of(dialogCtx).pop();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: FocusTraversalGroup(
                policy: OrderedTraversalPolicy(),
                child: Dialog(
                  backgroundColor: kFloxGlassSurface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: BorderSide(
                      color: kFloxTvAccent.withValues(alpha: 0.45),
                      width: 1.2,
                    ),
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 540),
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: ShapeDecoration(
                                  color: kFloxTvAccent.withValues(alpha: 0.14),
                                  shape: FloxSlantedRoundedBorder(
                                    radius: 11,
                                    slant: kFloxSlantFactor,
                                    side: BorderSide(
                                      color:
                                          kFloxTvAccent.withValues(alpha: 0.55),
                                    ),
                                  ),
                                ),
                                child: const Icon(
                                  Icons.system_update_rounded,
                                  color: kFloxTvAccent,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(width: 12),
                              const Expanded(
                                child: Text(
                                  'Update Available',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: FloxTypography.sectionHeaderSize,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 5,
                                ),
                                decoration: const ShapeDecoration(
                                  color: kFloxTvAccent,
                                  shape: FloxSlantedRoundedBorder(
                                    radius: 11,
                                    slant: kFloxSlantFactor,
                                  ),
                                ),
                                child: Text(
                                  'v$currentTag → v$targetTag',
                                  style: const TextStyle(
                                    color: kFloxTvInvertedText,
                                    fontSize: FloxTypography.badgeSize,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 160),
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: kFloxGlassSurfaceSubtle,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: kFloxHairlineBorder),
                              ),
                              child: SingleChildScrollView(
                                child: Text(
                                  highlights,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.85),
                                    fontSize: FloxTypography.subtitleSize,
                                    height: 1.45,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          if (isInstalling && downloadFraction != null) ...[
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: downloadFraction,
                                minHeight: 5,
                                backgroundColor: Colors.white12,
                                color: kFloxTvAccent,
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                          Text(
                            statusText,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.72),
                              fontSize: FloxTypography.subtitleSize,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 20),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              FloxSlantedPill(
                                label: 'Skip',
                                fontSize: 13,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 11,
                                ),
                                inactiveColor: kFloxGlassSurfaceSubtle,
                                onTap: isInstalling
                                    ? null
                                    : () {
                                        unawaited(
                                            skipUpdateVersion(targetTag));
                                        Navigator.of(dialogCtx).pop();
                                      },
                              ),
                              const SizedBox(width: 10),
                              FloxSlantedPill(
                                label: 'Later',
                                fontSize: 13,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 11,
                                ),
                                inactiveColor: kFloxGlassSurfaceSubtle,
                                onTap: isInstalling
                                    ? null
                                    : () {
                                        unawaited(snoozeUpdatePrompt());
                                        Navigator.of(dialogCtx).pop();
                                      },
                              ),
                              const SizedBox(width: 12),
                              FloxSlantedPill(
                                autofocus: true,
                                isSelected: true,
                                label: isInstalling
                                    ? (kIsWeb
                                        ? 'Updating...'
                                        : 'Downloading...')
                                    : actionButtonLabel,
                                fontSize: 13,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 11,
                                ),
                                onTap: isInstalling
                                    ? null
                                    : () async {
                                        setDialogState(() {
                                          isInstalling = true;
                                          downloadFraction = kIsWeb ? null : 0.0;
                                          statusText = kIsWeb
                                              ? 'Refreshing OmiaTV Web to v$targetTag...'
                                              : 'Starting OmiaTV v$targetTag update...';
                                        });
                                        try {
                                          final result =
                                              await downloadAndInstallPlatformUpdate(
                                            release: effectiveRelease,
                                            onProgress: (frac, msg) {
                                              if (!ctx.mounted) return;
                                              setDialogState(() {
                                                downloadFraction = frac;
                                                statusText = msg;
                                              });
                                            },
                                          );
                                          if (!ctx.mounted) return;
                                          if (result.launched) {
                                            Navigator.of(dialogCtx).pop();
                                          } else {
                                            setDialogState(() {
                                              isInstalling = false;
                                              statusText = result.message;
                                            });
                                          }
                                        } catch (e) {
                                          if (!ctx.mounted) return;
                                          setDialogState(() {
                                            isInstalling = false;
                                            statusText =
                                                'Update could not complete: $e';
                                          });
                                        }
                                      },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<FloxAppVersionInfo> load({bool forceRefresh = false}) {
    if (_loadedOnce && !forceRefresh) {
      return Future<FloxAppVersionInfo>.value(versionNotifier.value);
    }
    if (!forceRefresh && _inFlight != null) {
      return _inFlight!;
    }
    final future = _fetchInternal();
    _inFlight = future;
    return future;
  }

  Future<FloxAppVersionInfo> _fetchInternal() async {
    String version = _fallbackSemver;
    String buildNumber = appBuildNumber;

    try {
      final info = await PackageInfo.fromPlatform();
      final pkgVer = info.version.trim();
      final pkgBuild = info.buildNumber.trim();
      if (pkgVer.isNotEmpty) version = pkgVer;
      if (pkgBuild.isNotEmpty) buildNumber = pkgBuild;
    } catch (_) {}

    if (kIsWeb) {
      try {
        final ts = DateTime.now().millisecondsSinceEpoch;
        final uri = Uri.base.resolve('version.json').replace(
          queryParameters: {'t': '$ts'},
        );
        final res = await http
            .get(
              uri,
              headers: const {
                'Cache-Control': 'no-cache, no-store, must-revalidate',
                'Pragma': 'no-cache',
              },
            )
            .timeout(const Duration(seconds: 4));
        if (res.statusCode == 200 && res.body.trim().isNotEmpty) {
          final decoded = jsonDecode(res.body);
          if (decoded is Map) {
            final webVer = (decoded['version'] ?? '').toString().trim();
            final webBuild = (decoded['build_number'] ?? '').toString().trim();
            if (webVer.isNotEmpty) version = webVer;
            if (webBuild.isNotEmpty) buildNumber = webBuild;
          }
        }
      } catch (_) {}
    }

    final resolved = FloxAppVersionInfo(
      version: version,
      buildNumber: buildNumber,
    );
    versionNotifier.value = resolved;
    _loadedOnce = true;
    _inFlight = null;
    return resolved;
  }

  static Future<void> showChangelogModal(BuildContext context) async {
    unawaited(instance.load(forceRefresh: kIsWeb));
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF111520),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: FloxBrandColors.mint.withValues(alpha: 0.45),
          ),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640, maxHeight: 540),
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: ValueListenableBuilder<FloxAppVersionInfo>(
              valueListenable: instance.versionNotifier,
              builder: (context, info, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const FloxBrandLogo(
                        iconSize: 24,
                        fontSize: FloxTypography.sectionHeaderSize,
                        letterSpacing: 1.8,
                      ),
                      const SizedBox(width: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: FloxBrandColors.mint.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: FloxBrandColors.mint.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Text(
                          info.fullLabel,
                          style: const TextStyle(
                            color: FloxBrandColors.mint,
                            fontSize: FloxTypography.subtitleSize,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded, color: Colors.white70),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Expanded(
                    child: Scrollbar(
                      child: ListView.separated(
                        itemCount: FloxChangelogData.releases.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (_, idx) {
                          final rel = FloxChangelogData.releases[idx];
                          final isCurrent =
                              rel.version.replaceFirst('v', '') == info.version;
                          return Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: isCurrent
                                  ? FloxBrandColors.softBlue
                                      .withValues(alpha: 0.10)
                                  : Colors.white.withValues(alpha: 0.03),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isCurrent
                                    ? FloxBrandColors.mint
                                        .withValues(alpha: 0.45)
                                    : Colors.white10,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isCurrent
                                            ? FloxBrandColors.mint
                                                .withValues(alpha: 0.18)
                                            : Colors.white10,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        rel.version,
                                        style: TextStyle(
                                          color: isCurrent
                                              ? FloxBrandColors.mint
                                              : Colors.white70,
                                          fontSize: FloxTypography.badgeSize,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        rel.title,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize:
                                              FloxTypography.bodyTitleSize,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                for (final bullet in rel.changes)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Text(
                                      '• $bullet',
                                      style: TextStyle(
                                        color: Colors.white
                                            .withValues(alpha: 0.78),
                                        fontSize: FloxTypography.subtitleSize,
                                        height: 1.4,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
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

class _VersionLifecycleObserver with WidgetsBindingObserver {
  final VoidCallback onResumed;

  _VersionLifecycleObserver({required this.onResumed});

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      onResumed();
    }
  }
}
