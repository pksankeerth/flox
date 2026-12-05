import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart'
    show TargetPlatform, ValueNotifier, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'changelog_data.dart';
import 'flox_logo.dart';
import 'flox_platform_io.dart' as flox_io;
import 'flox_typography.dart';
import 'settings_screen.dart';
import 'tv_focus.dart';

class FloxOtaReleaseInfo {
  final String version;
  final int? buildNumber;
  final String apkUrl;
  final String notes;
  final bool hasNewer;

  const FloxOtaReleaseInfo({
    required this.version,
    this.buildNumber,
    required this.apkUrl,
    required this.notes,
    required this.hasNewer,
  });

  String get displayVersion =>
      buildNumber != null && buildNumber! > 0 ? '$version+$buildNumber' : version;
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
      ? 'FLOX v$version (Build $buildNumber)'
      : 'FLOX v$version';
}

class FloxVersionService {
  FloxVersionService._();
  static final FloxVersionService instance = FloxVersionService._();

  static String get _fallbackSemver {
    final latest = FloxChangelogData.releases.isNotEmpty
        ? FloxChangelogData.releases.first.version
        : 'v1.0.6';
    return latest.replaceFirst(RegExp(r'^[vV]'), '').trim();
  }

  final ValueNotifier<FloxAppVersionInfo> versionNotifier =
      ValueNotifier<FloxAppVersionInfo>(
    FloxAppVersionInfo(
      version: _fallbackSemver,
      buildNumber: '',
    ),
  );

  static const MethodChannel _nativeChannel =
      MethodChannel('com.flox.app.flox/external_player');
  static bool _startupPromptChecked = false;

  bool _loadedOnce = false;
  Future<FloxAppVersionInfo>? _inFlight;

  FloxAppVersionInfo get current => versionNotifier.value;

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

  Future<FloxOtaReleaseInfo?> checkForOtaUpdate({
    Duration timeout = const Duration(seconds: 7),
  }) async {
    final localInfo = await load(forceRefresh: kIsWeb);
    final base = FloxSettingsStore.webConfiguratorBaseUrl.trim();
    final cleanBase =
        base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    final ts = DateTime.now().millisecondsSinceEpoch;
    final endpoints = <String>[
      if (cleanBase.isNotEmpty) '$cleanBase/api/release',
      if (cleanBase.isNotEmpty) '$cleanBase/version.json?t=$ts',
      'https://api.github.com/repos/floxtv/flox/releases/latest',
    ];

    String foundVersion = '';
    int? foundBuild;
    String foundNotes = '';
    String foundApkUrl = '';

    final client = http.Client();
    try {
      for (final endpoint in endpoints) {
        try {
          final res = await client
              .get(
                Uri.parse(endpoint),
                headers: const {
                  'Accept': 'application/json',
                  'Cache-Control': 'no-cache, no-store, must-revalidate',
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
          var rawApkUrl =
              (data['apk_url'] ?? data['apkUrl'] ?? '').toString().trim();
          if (rawApkUrl.isEmpty && data['assets'] is List) {
            for (final asset in (data['assets'] as List)) {
              if (asset is Map) {
                final dl =
                    (asset['browser_download_url'] ?? '').toString().trim();
                if (dl.toLowerCase().endsWith('.apk')) {
                  rawApkUrl = dl;
                  break;
                }
              }
            }
          }

          if (foundVersion.isEmpty && splitVer.semver.isNotEmpty) {
            foundVersion = splitVer.semver;
            foundBuild ??= parsedBuild;
          } else if (parsedBuild != null && foundBuild == null) {
            foundBuild = parsedBuild;
          }
          if (foundNotes.isEmpty && rawNotes.isNotEmpty) {
            foundNotes = rawNotes;
          }
          if (foundApkUrl.isEmpty && rawApkUrl.isNotEmpty) {
            foundApkUrl = rawApkUrl;
          }
          if (foundVersion.isNotEmpty && foundApkUrl.isNotEmpty) {
            break;
          }
        } catch (_) {}
      }
    } finally {
      client.close();
    }

    if (foundVersion.isEmpty && foundApkUrl.isEmpty) {
      return null;
    }

    final localBuildInt = int.tryParse(localInfo.buildNumber.trim());
    final hasNewer = foundVersion.isNotEmpty &&
        compareVersionAndBuild(
              foundVersion,
              localInfo.version,
              remoteBuild: foundBuild,
              localBuild: localBuildInt,
            ) >
            0;

    return FloxOtaReleaseInfo(
      version: foundVersion.isNotEmpty ? foundVersion : localInfo.version,
      buildNumber: foundBuild,
      apkUrl: foundApkUrl,
      notes: foundNotes,
      hasNewer: hasNewer,
    );
  }

  static Future<bool> downloadAndLaunchApkUpdate({
    required String apkUrl,
    required String version,
    void Function(double fraction, String status)? onProgress,
  }) async {
    if (kIsWeb || apkUrl.trim().isEmpty) return false;
    onProgress?.call(0.0, 'Downloading FLOX v$version update APK...');
    String? cacheDir;
    try {
      cacheDir = await _nativeChannel.invokeMethod<String>('getApkCacheDir');
    } catch (_) {}

    final outPath = await flox_io.downloadStreamToApkFile(
      url: apkUrl,
      version: version,
      preferredDir: cacheDir,
      onProgress: (frac) {
        onProgress?.call(
          frac,
          'Downloading FLOX v$version: ${(frac * 100).round()}%',
        );
      },
    );
    if (outPath == null || outPath.isEmpty) {
      throw Exception('APK download unsupported on this platform');
    }

    onProgress?.call(1.0, 'Launching Android package installer...');
    final launched = await _nativeChannel.invokeMethod<bool>(
      'installApk',
      {'filePath': outPath},
    );
    return launched == true;
  }

  Future<void> checkAndPromptStartupUpdate(BuildContext context) async {
    if (_startupPromptChecked ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    _startupPromptChecked = true;

    final release = await checkForOtaUpdate();
    if (release == null || !release.hasNewer || !context.mounted) {
      return;
    }

    final installed = versionNotifier.value;
    final currentTag = installed.displayVersion;
    final targetTag = release.displayVersion;
    final highlights = release.notes.isNotEmpty
        ? release.notes
        : 'A newer FLOX Fire TV release is available with playback, UI, and stability improvements.';

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) {
        bool isInstalling = false;
        double? downloadFraction;
        String statusText = release.apkUrl.isNotEmpty
            ? 'Press Install Update to download and install automatically.'
            : 'Open Settings > About to download the latest APK release.';

        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return FocusTraversalGroup(
              policy: OrderedTraversalPolicy(),
              child: Dialog(
                backgroundColor: const Color(0xFF0E1420),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(
                    color: kFloxTvAccent.withValues(alpha: 0.65),
                    width: 1.4,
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
                              decoration: BoxDecoration(
                                color: FloxBrandColors.mint.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color:
                                      FloxBrandColors.mint.withValues(alpha: 0.5),
                                ),
                              ),
                              child: const Icon(
                                Icons.system_update_rounded,
                                color: FloxBrandColors.mint,
                                size: 24,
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
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color:
                                    FloxBrandColors.softBlue.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: FloxBrandColors.softBlue
                                      .withValues(alpha: 0.5),
                                ),
                              ),
                              child: Text(
                                'v$currentTag → v$targetTag',
                                style: const TextStyle(
                                  color: FloxBrandColors.mint,
                                  fontSize: FloxTypography.badgeSize,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 190),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.04),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.white12),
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
                              minHeight: 6,
                              backgroundColor: Colors.white12,
                              color: FloxBrandColors.mint,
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
                            FloxTvFocusable(
                              borderRadius: BorderRadius.circular(10),
                              onTap: isInstalling
                                  ? null
                                  : () => Navigator.of(dialogCtx).pop(),
                              builder: (_, focused) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 11,
                                ),
                                decoration: BoxDecoration(
                                  color: focused
                                      ? Colors.white.withValues(alpha: 0.14)
                                      : Colors.white.withValues(alpha: 0.06),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: focused
                                        ? kFloxTvAccent
                                        : Colors.white24,
                                    width: focused ? 2.0 : 1.0,
                                  ),
                                ),
                                child: const Text(
                                  'Later',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: FloxTypography.bodyTitleSize,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            FloxTvFocusable(
                              autofocus: true,
                              borderRadius: BorderRadius.circular(10),
                              onTap: isInstalling
                                  ? null
                                  : () async {
                                      if (release.apkUrl.isEmpty) {
                                        Navigator.of(dialogCtx).pop();
                                        return;
                                      }
                                      setDialogState(() {
                                        isInstalling = true;
                                        downloadFraction = 0.0;
                                        statusText =
                                            'Starting FLOX v$targetTag download...';
                                      });
                                      try {
                                        final launched =
                                            await downloadAndLaunchApkUpdate(
                                          apkUrl: release.apkUrl,
                                          version: release.version,
                                          onProgress: (frac, msg) {
                                            if (!ctx.mounted) return;
                                            setDialogState(() {
                                              downloadFraction = frac;
                                              statusText = msg;
                                            });
                                          },
                                        );
                                        if (!ctx.mounted) return;
                                        if (launched) {
                                          Navigator.of(dialogCtx).pop();
                                        } else {
                                          setDialogState(() {
                                            isInstalling = false;
                                            statusText =
                                                'Could not launch Android package installer.';
                                          });
                                        }
                                      } catch (e) {
                                        if (!ctx.mounted) return;
                                        setDialogState(() {
                                          isInstalling = false;
                                          statusText =
                                              'Update download failed: $e';
                                        });
                                      }
                                    },
                              builder: (_, focused) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 11,
                                ),
                                decoration: BoxDecoration(
                                  color: focused
                                      ? FloxBrandColors.mint
                                      : FloxBrandColors.mint
                                          .withValues(alpha: 0.85),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: focused
                                        ? Colors.white
                                        : FloxBrandColors.mint,
                                    width: focused ? 2.2 : 1.0,
                                  ),
                                ),
                                child: Text(
                                  isInstalling
                                      ? 'Downloading...'
                                      : 'Install Update',
                                  style: const TextStyle(
                                    color: Color(0xFF09101A),
                                    fontSize: FloxTypography.bodyTitleSize,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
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
    String buildNumber = '';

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
