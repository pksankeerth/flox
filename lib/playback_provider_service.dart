import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'addons_screen.dart';
import 'flox_qr_import.dart';
import 'flox_typography.dart';
import 'iptv_ingestion.dart';
import 'profile_storage.dart';
import 'settings_screen.dart';
import 'settings_theme_store.dart';
import 'tv_focus.dart';

class FloxResolvedPlayback {
  final String url;
  final String providerId;
  final String providerLabel;
  final String title;
  final Map<String, String> headers;
  final List<String> subtitles;

  const FloxResolvedPlayback({
    required this.url,
    required this.providerId,
    required this.providerLabel,
    required this.title,
    this.headers = const {},
    this.subtitles = const [],
  });
}

class FloxEmbyJellyfinResolvedPlayback {
  final String directUrl;
  final String hlsFallbackUrl;
  final String mediaSourceId;
  final String container;
  final Map<String, String> headers;

  const FloxEmbyJellyfinResolvedPlayback({
    required this.directUrl,
    required this.hlsFallbackUrl,
    required this.mediaSourceId,
    required this.container,
    required this.headers,
  });
}

class FloxUnifiedStreamCandidate {
  final String providerName;
  final String addonName;
  final String title;
  final String description;
  final String url;
  final String infoHash;
  final int? fileIdx;
  final List<String> sources;
  final List<String> qualityBadges;
  final Map<String, String> httpHeaders;
  final bool notWebReady;
  final List<String> subtitles;
  final String fileSizeLabel;
  final String sourceCategory;
  final int score;

  const FloxUnifiedStreamCandidate({
    required this.providerName,
    required this.addonName,
    required this.title,
    required this.description,
    required this.url,
    this.infoHash = '',
    this.fileIdx,
    this.sources = const [],
    this.qualityBadges = const [],
    this.httpHeaders = const {},
    this.notWebReady = false,
    this.subtitles = const [],
    this.fileSizeLabel = '',
    this.sourceCategory = '',
    this.score = 0,
  });

  bool get needsDebridResolution =>
      infoHash.isNotEmpty || url.toLowerCase().startsWith('magnet:');
}

class FloxPlaybackProviderService {
  static const Color _bg = Color(0xFF090B10);
  static const Color _surface = Color(0xFF131824);
  static const Color _focusFill = Color(0xFF162032);
  static const Color _accent = Color(0xFF38BDF8);
  static const Color _crimson = Color(0xFFF43F5E);

  /// Fast check verifying that a direct server/IPTV URL is reachable and
  /// actually resolves to media rather than an empty/HTML error or dummy sample.
  static Future<bool> verifyDirectPlayableUrl(
    String rawUrl, {
    Map<String, String>? extraHeaders,
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty ||
        trimmed.startsWith('magnet:') ||
        !trimmed.startsWith('http') ||
        trimmed.contains('ForBiggerBlazes.mp4')) {
      return false;
    }

    final authPrep = kIsWeb
        ? (
            url: trimmed,
            headers: <String, String>{
              ...FloxIptvIngestionService.buildRequestHeaders(),
              ...?extraHeaders,
            },
          )
        : FloxIptvIngestionService.extractUrlAuthAndHeaders(
            trimmed,
            baseHeaders: extraHeaders,
            useStreamHeaders: true,
          );
    final uri = Uri.tryParse(authPrep.url);
    if (uri == null || uri.host.isEmpty) return false;

    try {
      final headRes = await FloxIptvIngestionService.resilientSend(
        method: 'HEAD',
        rawUrl: authPrep.url,
        extraHeaders: authPrep.headers,
        useStreamHeaders: true,
        timeout: timeout,
      );
      if (headRes.statusCode >= 200 && headRes.statusCode < 400) {
        final ct = (headRes.headers['content-type'] ?? '').toLowerCase();
        if (ct.contains('text/html') && !trimmed.toLowerCase().contains('.m3u8')) {
          return false;
        }
        return true;
      }
      if (headRes.statusCode == 405 ||
          headRes.statusCode == 403 ||
          headRes.statusCode == 401 ||
          headRes.statusCode == 501) {
        final req = http.Request('GET', uri);
        req.headers.addAll(authPrep.headers);
        req.headers['Range'] = 'bytes=0-1023';
        final client =
            FloxIptvIngestionService.createClient(connectionTimeout: timeout);
        try {
          final streamed = await client.send(req).timeout(timeout);
          final code = streamed.statusCode;
          final ct = (streamed.headers['content-type'] ?? '').toLowerCase();
          await streamed.stream.drain<void>();
          if (code >= 200 && code < 400) {
            if (ct.contains('text/html') &&
                !trimmed.toLowerCase().contains('.m3u8')) {
              return false;
            }
            return true;
          }
        } finally {
          client.close();
        }
      }
    } catch (_) {}

    return false;
  }

  /// Resolves an IMDb ID (`tt...`) from an ID, TMDB external_ids, or Cinemeta.
  static Future<String?> resolveImdbId({
    String mediaId = '',
    required String title,
    required String mediaType,
  }) async {
    final normalizedType =
        mediaType.toLowerCase().contains('series') ||
                mediaType.toLowerCase() == 'tv'
            ? 'series'
            : 'movie';
    final rawId = mediaId.trim();
    if (rawId.startsWith('tt')) {
      return rawId.split(':').first;
    }

    final cleanNumeric = rawId
        .replaceFirst(RegExp(r'^tmdb:?', caseSensitive: false), '')
        .trim();
    final tmdbKey = FloxSettingsStore.tmdbApiKey.trim();
    final tmdbType = normalizedType == 'series' ? 'tv' : 'movie';

    if (RegExp(r'^\d+$').hasMatch(cleanNumeric) && tmdbKey.isNotEmpty) {
      try {
        final tmdbReq = FloxIptvIngestionService.buildTmdbRequest(
          '/3/$tmdbType/$cleanNumeric/external_ids',
          apiKeyOrToken: tmdbKey,
        );
        final res = await FloxIptvIngestionService.resilientGet(
          tmdbReq.uri.toString(),
          extraHeaders: tmdbReq.headers,
          timeout: const Duration(seconds: 6),
        );
        if (res.statusCode == 200) {
          final data =
              jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
          if (data is Map) {
            final imdb = (data['imdb_id'] ?? '').toString().trim();
            if (imdb.startsWith('tt')) return imdb;
          }
        }
      } catch (_) {}
    }

    final cleanTitle = title
        .replaceAll(RegExp(r'\.(mkv|mp4|avi|mov|webm|m3u8|ts)$', caseSensitive: false), '')
        .replaceAll(RegExp(r'[\._]+'), ' ')
        .replaceAll(RegExp(r'\b(2160p|1080p|720p|480p|x264|x265|hevc|bluray|webrip|web-dl)\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleanTitle.isNotEmpty) {
      try {
        final searchUri = Uri.https(
          'v3-cinemeta.strem.io',
          '/catalog/$normalizedType/search=${Uri.encodeComponent(cleanTitle)}.json',
        );
        final res = await FloxIptvIngestionService.resilientGet(
          searchUri.toString(),
          timeout: const Duration(seconds: 6),
        );
        if (res.statusCode == 200) {
          final dec =
              jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
          final metas = (dec is Map ? dec['metas'] as List? : null) ?? const [];
          final normTitle = cleanTitle.toLowerCase();
          String? bestTt;
          for (final m in metas) {
            if (m is! Map) continue;
            final mid = (m['id'] ?? '').toString().trim();
            if (!mid.startsWith('tt')) continue;
            final mName = (m['name'] ?? '').toString().toLowerCase().trim();
            if (mName == normTitle) return mid;
            bestTt ??= mid;
          }
          if (bestTt != null) return bestTt;
        }
      } catch (_) {}
    }
    return null;
  }

  /// Displays the exact `Choose provider` modal (`Real-Debrid`, `TorBox`,
  /// `Remember my choice`), or returns the remembered provider immediately when configured.
  static Future<String?> showChooseProviderModal(
    BuildContext context, {
    bool forcePrompt = false,
  }) async {
    final rdConn = FloxSettingsStore.connectionById('real_debrid');
    final tbConn = FloxSettingsStore.connectionById('torbox');
    final adConn = FloxSettingsStore.connectionById('alldebrid');
    final rdReady = rdConn.apiKey.trim().isNotEmpty;
    final tbReady = tbConn.apiKey.trim().isNotEmpty;
    final adReady = adConn.apiKey.trim().isNotEmpty;

    final saved = FloxExtendedSettingsStore.preferredDebridProvider.trim();
    if (!forcePrompt && saved.isNotEmpty) {
      if (saved == 'real_debrid' && rdReady) return 'real_debrid';
      if (saved == 'torbox' && tbReady) return 'torbox';
      if (saved == 'alldebrid' && adReady) return 'alldebrid';
      if (saved == 'both' && (rdReady || tbReady || adReady)) return 'both';
    }

    bool rememberChoice = saved.isNotEmpty;
    final rdFocus = FocusNode(debugLabel: 'choose_provider_rd');
    final tbFocus = FocusNode(debugLabel: 'choose_provider_tb');
    final adFocus = FocusNode(debugLabel: 'choose_provider_ad');
    final bothFocus = FocusNode(debugLabel: 'choose_provider_both');
    final rememberFocus = FocusNode(debugLabel: 'choose_provider_remember');

    final chosen = await showFloxDialogWithFocusRestore<String>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => PopScope(
        canPop: true,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
              Navigator.pop(ctx);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: StatefulBuilder(
            builder: (context, setDlgState) => Dialog(
              backgroundColor: _surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: const BorderSide(color: Colors.white12),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: FocusTraversalGroup(
                    policy: OrderedTraversalPolicy(),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Choose provider',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: FloxTypography.screenTitleSize,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Where should we add this torrent?',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontSize: FloxTypography.bodyTitleSize,
                          ),
                        ),
                        const SizedBox(height: 16),
                        _ProviderChoiceRow(
                          focusNode: rdFocus,
                          autofocus: saved != 'torbox' &&
                              saved != 'alldebrid' &&
                              saved != 'both',
                          label: 'Real-Debrid',
                          badgeText: rdReady ? 'Active' : 'Connect key',
                          isActive: rdReady,
                          onTap: () => Navigator.pop(ctx, 'real_debrid'),
                        ),
                        const SizedBox(height: 10),
                        _ProviderChoiceRow(
                          focusNode: tbFocus,
                          autofocus: saved == 'torbox',
                          label: 'TorBox',
                          badgeText: tbReady ? 'Active' : 'Connect key',
                          isActive: tbReady,
                          onTap: () => Navigator.pop(ctx, 'torbox'),
                        ),
                        const SizedBox(height: 10),
                        _ProviderChoiceRow(
                          focusNode: adFocus,
                          autofocus: saved == 'alldebrid',
                          label: 'AllDebrid',
                          badgeText: adReady ? 'Active' : 'Connect key',
                          isActive: adReady,
                          onTap: () => Navigator.pop(ctx, 'alldebrid'),
                        ),
                        const SizedBox(height: 10),
                        _ProviderChoiceRow(
                          focusNode: bothFocus,
                          autofocus: saved == 'both',
                          label: 'All Active (Select All)',
                          badgeText: (rdReady || tbReady || adReady)
                              ? 'Multi-Debrid'
                              : 'Connect keys',
                          isActive: rdReady || tbReady || adReady,
                          onTap: () => Navigator.pop(ctx, 'both'),
                        ),
                        const SizedBox(height: 14),
                        FloxTvFocusable(
                          focusNode: rememberFocus,
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => setDlgState(
                            () => rememberChoice = !rememberChoice,
                          ),
                          builder: (_, focused) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: focused ? _focusFill : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: focused ? _accent : Colors.transparent,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  rememberChoice
                                      ? Icons.check_box_rounded
                                      : Icons.check_box_outline_blank_rounded,
                                  size: 20,
                                  color: rememberChoice
                                      ? _accent
                                      : Colors.white54,
                                ),
                                const SizedBox(width: 10),
                                const Expanded(
                                  child: Text(
                                    'Remember my choice',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: FloxTypography.bodyTitleSize,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    rdFocus.dispose();
    tbFocus.dispose();
    adFocus.dispose();
    bothFocus.dispose();
    rememberFocus.dispose();

    if (chosen == null || !context.mounted) return null;

    if (rememberChoice) {
      FloxExtendedSettingsStore.preferredDebridProvider = chosen;
      FloxExtendedSettingsStore.notifyChanged();
      await FloxProfileStorage.saveExtendedSettings();
      if (!context.mounted) return null;
    }

    if (chosen == 'both') {
      final hasAny =
          FloxSettingsStore.connectionById('real_debrid').apiKey.trim().isNotEmpty ||
              FloxSettingsStore.connectionById('torbox').apiKey.trim().isNotEmpty ||
              FloxSettingsStore.connectionById('alldebrid').apiKey.trim().isNotEmpty;
      if (!hasAny) {
        final savedKey = await _promptQuickDebridKeyDialog(
          context,
          providerId: 'real_debrid',
        );
        if (savedKey == null || savedKey.trim().isEmpty) {
          return null;
        }
      }
      return 'both';
    }

    final targetConn = FloxSettingsStore.connectionById(chosen);
    if (targetConn.apiKey.trim().isEmpty) {
      final savedKey = await _promptQuickDebridKeyDialog(
        context,
        providerId: chosen,
      );
      if (savedKey == null || savedKey.trim().isEmpty) {
        return null;
      }
    }

    return chosen;
  }

  static Future<String?> _promptQuickDebridKeyDialog(
    BuildContext context, {
    required String providerId,
  }) async {
    final label = switch (providerId) {
      'torbox' => 'TorBox',
      'alldebrid' => 'AllDebrid',
      _ => 'Real-Debrid',
    };
    final ctrl = TextEditingController();
    final keyFocus = FocusNode();
    final saveFocus = FocusNode();
    final result = await showFloxDialogWithFocusRestore<String>(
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
          child: AlertDialog(
            backgroundColor: _surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: _accent),
            ),
            title: Text(
              'Connect $label API Key',
              style: const TextStyle(
                color: Colors.white,
                fontSize: FloxTypography.sectionHeaderSize,
                fontWeight: FontWeight.w800,
              ),
            ),
            content: SizedBox(
              width: 420,
              child: FloxTvDialogTextField(
                controller: ctrl,
                focusNode: keyFocus,
                nextFocusNode: saveFocus,
                autofocus: true,
                textInputAction: TextInputAction.done,
                labelText: '$label API Key',
                hintText: 'Paste your $label API token',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.bodyTitleSize,
                  fontFamily: 'monospace',
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text(
                  'Cancel',
                  style: TextStyle(color: Colors.white70),
                ),
              ),
              Focus(
                focusNode: saveFocus,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _accent,
                    foregroundColor: _bg,
                  ),
                  onPressed: () async {
                    final token = ctrl.text.trim();
                    if (token.isEmpty) return;
                    final conn = FloxSettingsStore.connectionById(providerId);
                    conn.apiKey = token;
                    conn.isConnected = true;
                    conn.statusText = 'Connected ($label Active)';
                    await FloxProfileStorage.saveConnections();
                    FloxSettingsStore.notifySyncChanged();
                    if (ctx.mounted) Navigator.pop(ctx, token);
                  },
                  child: const Text(
                    'Save & Continue',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    ctrl.dispose();
    keyFocus.dispose();
    saveFocus.dispose();
    return result;
  }

  /// Resolves a magnet or infoHash specifically via the chosen Debrid provider.
  static Future<String?> resolveMagnetViaProvider({
    required String providerId,
    required String magnetOrHash,
    int? fileIdx,
  }) async {
    final trimmed = magnetOrHash.trim();
    if (trimmed.isEmpty) return null;
    final magnetUri =
        trimmed.startsWith('magnet:') ? trimmed : 'magnet:?xt=urn:btih:$trimmed';

    if (providerId == 'real_debrid') {
      final rdKey = FloxIptvIngestionService.stripBearerPrefix(
        FloxSettingsStore.connectionById('real_debrid').apiKey,
      );
      if (rdKey.isEmpty) return null;
      final headers = {
        'Authorization': 'Bearer $rdKey',
        'User-Agent': FloxIptvIngestionService.defaultBrowserUserAgent,
      };
      final client = FloxIptvIngestionService.createClient(
        connectionTimeout: const Duration(seconds: 12),
      );
      try {
        final addRes = await client
            .post(
              Uri.parse('https://api.real-debrid.com/rest/1.0/torrents/addMagnet'),
              headers: headers,
              body: {'magnet': magnetUri},
            )
            .timeout(const Duration(seconds: 12));
        if (addRes.statusCode != 200 && addRes.statusCode != 201) return null;
        final addJson = jsonDecode(addRes.body);
        final torrentId =
            (addJson is Map ? addJson['id'] : null)?.toString() ?? '';
        if (torrentId.isEmpty) return null;

        await client
            .post(
              Uri.parse(
                'https://api.real-debrid.com/rest/1.0/torrents/selectFiles/$torrentId',
              ),
              headers: headers,
              body: {'files': fileIdx != null ? '${fileIdx + 1}' : 'all'},
            )
            .timeout(const Duration(seconds: 10));

        List<dynamic> links = const [];
        for (int attempt = 0; attempt < 8; attempt++) {
          final infoRes = await client
              .get(
                Uri.parse(
                  'https://api.real-debrid.com/rest/1.0/torrents/info/$torrentId',
                ),
                headers: headers,
              )
              .timeout(const Duration(seconds: 10));
          if (infoRes.statusCode == 200) {
            final infoJson = jsonDecode(infoRes.body);
            if (infoJson is Map &&
                infoJson['links'] is List &&
                (infoJson['links'] as List).isNotEmpty) {
              links = infoJson['links'] as List;
              break;
            }
          }
          await Future.delayed(const Duration(milliseconds: 700));
        }
        if (links.isEmpty) return null;

        final unrestrictRes = await client
            .post(
              Uri.parse('https://api.real-debrid.com/rest/1.0/unrestrict/link'),
              headers: headers,
              body: {'link': links.first.toString()},
            )
            .timeout(const Duration(seconds: 12));
        if (unrestrictRes.statusCode == 200) {
          final uJson = jsonDecode(unrestrictRes.body);
          final dl = (uJson is Map ? uJson['download'] : null)?.toString() ?? '';
          if (dl.startsWith('http')) return dl;
        }
        return null;
      } finally {
        client.close();
      }
    }

    if (providerId == 'torbox') {
      final tbKey = FloxIptvIngestionService.stripBearerPrefix(
        FloxSettingsStore.connectionById('torbox').apiKey,
      );
      if (tbKey.isEmpty) return null;
      final tbHeaders = {
        'Authorization': 'Bearer $tbKey',
        'User-Agent': FloxIptvIngestionService.defaultBrowserUserAgent,
      };
      final client = FloxIptvIngestionService.createClient(
        connectionTimeout: const Duration(seconds: 12),
      );
      try {
        final createReq = http.MultipartRequest(
          'POST',
          Uri.parse('https://api.torbox.app/v1/api/torrents/createtorrent'),
        );
        createReq.headers.addAll(tbHeaders);
        createReq.fields['magnet'] = magnetUri;
        final createStreamed =
            await client.send(createReq).timeout(const Duration(seconds: 12));
        final createBody = await createStreamed.stream.bytesToString();
        if (createStreamed.statusCode != 200 &&
            createStreamed.statusCode != 201) {
          return null;
        }
        final cJson = jsonDecode(createBody);
        final data = cJson is Map ? cJson['data'] : null;
        final torrentId =
            (data is Map ? data['torrent_id'] : null)?.toString() ?? '';
        if (torrentId.isEmpty) return null;

        String? fileId = fileIdx?.toString();
        for (int attempt = 0; attempt < 6 && fileId == null; attempt++) {
          final listRes = await client
              .get(
                Uri.parse(
                  'https://api.torbox.app/v1/api/torrents/mylist?id=$torrentId',
                ),
                headers: tbHeaders,
              )
              .timeout(const Duration(seconds: 10));
          if (listRes.statusCode == 200) {
            final lJson = jsonDecode(listRes.body);
            final tData = lJson is Map ? lJson['data'] : null;
            final files =
                (tData is Map ? tData['files'] as List? : null) ?? const [];
            if (files.isNotEmpty) {
              Map? best;
              num bestSize = -1;
              for (final f in files) {
                if (f is! Map) continue;
                final n = (f['short_name'] ?? f['name'] ?? '')
                    .toString()
                    .toLowerCase();
                final sz = (f['size'] is num) ? f['size'] as num : 0;
                if ((n.endsWith('.mkv') ||
                        n.endsWith('.mp4') ||
                        n.endsWith('.avi') ||
                        n.endsWith('.mov')) &&
                    sz >= bestSize) {
                  best = f;
                  bestSize = sz;
                }
              }
              best ??= files.first is Map ? files.first as Map : null;
              fileId = best?['id']?.toString();
            }
          }
          if (fileId == null) {
            await Future.delayed(const Duration(milliseconds: 650));
          }
        }
        if (fileId == null) return null;

        final dlRes = await client
            .get(
              Uri.parse(
                'https://api.torbox.app/v1/api/torrents/requestdl?token=${Uri.encodeQueryComponent(tbKey)}&torrent_id=$torrentId&file_id=$fileId&zip_link=false',
              ),
              headers: tbHeaders,
            )
            .timeout(const Duration(seconds: 12));
        if (dlRes.statusCode == 200) {
          final dlJson = jsonDecode(dlRes.body);
          final dl = (dlJson is Map ? dlJson['data'] : null)?.toString() ?? '';
          if (dl.startsWith('http')) return dl;
        }
          return null;
        } finally {
          client.close();
        }
      }

      if (providerId == 'alldebrid') {
        final adKey = FloxIptvIngestionService.stripBearerPrefix(
          FloxSettingsStore.connectionById('alldebrid').apiKey,
        );
        if (adKey.isEmpty) return null;
        final client = FloxIptvIngestionService.createClient(
          connectionTimeout: const Duration(seconds: 12),
        );
        try {
          final uploadRes = await client
              .post(
                Uri.parse(
                  'https://api.alldebrid.com/v4/magnet/upload?agent=FLOX&apikey=${Uri.encodeQueryComponent(adKey)}',
                ),
                headers: const {
                  'User-Agent': FloxIptvIngestionService.defaultBrowserUserAgent,
                },
                body: {'magnets[]': magnetUri},
              )
              .timeout(const Duration(seconds: 10));
          if (uploadRes.statusCode != 200) return null;
          final upJson = jsonDecode(uploadRes.body);
          final magnets = (upJson is Map && upJson['data'] is Map)
              ? (upJson['data']['magnets'] as List? ?? const [])
              : const [];
          if (magnets.isEmpty || magnets.first is! Map) return null;
          final magnetId = (magnets.first['id'] ?? '').toString().trim();
          if (magnetId.isEmpty) return null;

          List<dynamic> rawLinks = const [];
          for (int attempt = 0; attempt < 8; attempt++) {
            final stRes = await client
                .get(
                  Uri.parse(
                    'https://api.alldebrid.com/v4/magnet/status?agent=FLOX&apikey=${Uri.encodeQueryComponent(adKey)}&id=${Uri.encodeQueryComponent(magnetId)}',
                  ),
                  headers: const {
                    'User-Agent':
                        FloxIptvIngestionService.defaultBrowserUserAgent,
                  },
                )
                .timeout(const Duration(seconds: 8));
            if (stRes.statusCode == 200) {
              final stJson = jsonDecode(stRes.body);
              final mag = (stJson is Map && stJson['data'] is Map)
                  ? stJson['data']['magnets']
                  : null;
              final links =
                  (mag is Map ? mag['links'] as List? : null) ?? const [];
              if (links.isNotEmpty) {
                rawLinks = links;
                break;
              }
            }
            await Future.delayed(const Duration(milliseconds: 650));
          }
          if (rawLinks.isEmpty) return null;

          String? chosenLink;
          num bestSize = -1;
          if (fileIdx != null && fileIdx >= 0 && fileIdx < rawLinks.length) {
            final cand = rawLinks[fileIdx];
            if (cand is Map) {
              chosenLink = (cand['link'] ?? '').toString().trim();
            }
          }
          if (chosenLink == null || chosenLink.isEmpty) {
            for (final l in rawLinks) {
              if (l is! Map) continue;
              final fn = (l['filename'] ?? '').toString().toLowerCase();
              final sz = (l['size'] is num) ? l['size'] as num : 0;
              final u = (l['link'] ?? '').toString().trim();
              if (u.isEmpty) continue;
              if ((fn.endsWith('.mkv') ||
                      fn.endsWith('.mp4') ||
                      fn.endsWith('.avi') ||
                      fn.endsWith('.mov')) &&
                  sz >= bestSize) {
                chosenLink = u;
                bestSize = sz;
              }
            }
            chosenLink ??= (rawLinks.first is Map
                    ? (rawLinks.first['link'] ?? '')
                    : '')
                .toString()
                .trim();
          }
          if (chosenLink.isEmpty) return null;

          final unlockRes = await client
              .get(
                Uri.parse(
                  'https://api.alldebrid.com/v4/link/unlock?agent=FLOX&apikey=${Uri.encodeQueryComponent(adKey)}&link=${Uri.encodeQueryComponent(chosenLink)}',
                ),
                headers: const {
                  'User-Agent': FloxIptvIngestionService.defaultBrowserUserAgent,
                },
              )
              .timeout(const Duration(seconds: 10));
          if (unlockRes.statusCode == 200) {
            final ulJson = jsonDecode(unlockRes.body);
            final dl = (ulJson is Map && ulJson['data'] is Map
                    ? ulJson['data']['link']
                    : '')
                .toString()
                .trim();
            if (dl.startsWith('http')) return dl;
          }
          return null;
        } finally {
          client.close();
        }
      }

      return null;
  }

  /// Opens `Choose provider`, resolves IMDb ID + streams for the title, and
  /// returns a ready HTTP URL for immediate FLOX Player playback.
  static Future<FloxResolvedPlayback?> discoverAndResolveDebridStream(
    BuildContext context, {
    required String title,
    required String mediaType,
    String mediaId = '',
    String? imdbId,
    int? season,
    int? episode,
    String? initialMagnetOrHash,
    int? initialFileIdx,
    bool forcePrompt = false,
  }) async {
    final chosenProvider = await showChooseProviderModal(
      context,
      forcePrompt: forcePrompt,
    );
    if (chosenProvider == null || !context.mounted) return null;

    final rdKey = FloxSettingsStore.connectionById('real_debrid').apiKey.trim();
    final tbKey = FloxSettingsStore.connectionById('torbox').apiKey.trim();
    final adKey = FloxSettingsStore.connectionById('alldebrid').apiKey.trim();
    final List<String> activeProviders = chosenProvider == 'both'
        ? [
            if (rdKey.isNotEmpty) 'real_debrid',
            if (tbKey.isNotEmpty) 'torbox',
            if (adKey.isNotEmpty) 'alldebrid',
          ]
        : [chosenProvider];
    if (activeProviders.isEmpty) {
      activeProviders.add(chosenProvider == 'torbox'
          ? 'torbox'
          : (chosenProvider == 'alldebrid' ? 'alldebrid' : 'real_debrid'));
    }

    var resolvedProviderId = activeProviders.first;
    var providerLabel = switch (chosenProvider) {
      'both' => 'RD / TB / AD',
      'torbox' => 'TorBox',
      'alldebrid' => 'AllDebrid',
      _ => 'Real-Debrid',
    };
    final apiKey = FloxSettingsStore.connectionById(resolvedProviderId).apiKey.trim();

    var dialogOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Dialog(
        backgroundColor: _surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Colors.white12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: _crimson,
                ),
              ),
              const SizedBox(width: 16),
              Flexible(
                child: Text(
                  'Resolving stream via $providerLabel...',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    String? finalUrl;
    String? err;
    try {
      if (initialMagnetOrHash != null &&
          initialMagnetOrHash.trim().isNotEmpty) {
        if (activeProviders.length > 1) {
          final resolvedList = await Future.wait(
            activeProviders.map((pid) async {
              final url = await resolveMagnetViaProvider(
                providerId: pid,
                magnetOrHash: initialMagnetOrHash,
                fileIdx: initialFileIdx,
              );
              return (pid: pid, url: url);
            }),
          );
          for (final item in resolvedList) {
            if (item.url != null && item.url!.startsWith('http')) {
              finalUrl = item.url;
              resolvedProviderId = item.pid;
              providerLabel = switch (item.pid) {
                'torbox' => 'TorBox',
                'alldebrid' => 'AllDebrid',
                _ => 'Real-Debrid',
              };
              break;
            }
          }
        } else {
          finalUrl = await resolveMagnetViaProvider(
            providerId: resolvedProviderId,
            magnetOrHash: initialMagnetOrHash,
            fileIdx: initialFileIdx,
          );
        }
      }

      if (finalUrl == null) {
        final normalizedType =
            mediaType.toLowerCase().contains('series') ||
                    mediaType.toLowerCase() == 'tv'
                ? 'series'
                : 'movie';
        final effectiveImdb = (imdbId != null && imdbId.startsWith('tt'))
            ? imdbId
            : await resolveImdbId(
                mediaId: mediaId,
                title: title,
                mediaType: normalizedType,
              );

        final List<String> directUrls = [];
        final List<({String hash, int? fileIdx})> magnetCandidates = [];

        if (effectiveImdb != null && effectiveImdb.startsWith('tt')) {
          final targetId = normalizedType == 'series'
              ? '$effectiveImdb:${season ?? 1}:${episode ?? 1}'
              : effectiveImdb;
          final endpoints = <String>[
            for (final pid in activeProviders)
              if (FloxSettingsStore.connectionById(pid).apiKey.trim().isNotEmpty)
                'https://torrentio.strem.fun/${pid == 'torbox' ? 'torbox' : (pid == 'alldebrid' ? 'alldebrid' : 'realdebrid')}=${FloxSettingsStore.connectionById(pid).apiKey.trim()}/stream/$normalizedType/$targetId.json',
            if (apiKey.isEmpty)
              'https://torrentio.strem.fun/stream/$normalizedType/$targetId.json',
          ];
          for (final addon in AddonsRegistry.sharedStremioAddons) {
            final u = addon.url.trim();
            if (!addon.isEnabled || !u.startsWith('http') || !addon.providesStreams) {
              continue;
            }
            final uri = Uri.tryParse(u);
            if (uri == null) continue;
            var bp = uri.path;
            if (bp.endsWith('/manifest.json')) {
              bp = bp.substring(0, bp.length - '/manifest.json'.length);
            } else if (bp.endsWith('/')) {
              bp = bp.substring(0, bp.length - 1);
            }
            endpoints.add(
              uri.replace(path: '$bp/stream/$normalizedType/$targetId.json').toString(),
            );
          }

          for (final ep in endpoints.take(5)) {
            try {
              final res = await FloxIptvIngestionService.resilientGet(
                ep,
                timeout: const Duration(seconds: 8),
              );
              if (res.statusCode != 200) continue;
              final dec =
                  jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
              final streams = (dec is Map ? dec['streams'] as List? : null) ??
                  const [];
              for (final st in streams) {
                if (st is! Map) continue;
                final sUrl = (st['url'] ?? '').toString().trim();
                final sHash = (st['infoHash'] ?? '').toString().trim();
                final fIdx = st['fileIdx'] is int ? st['fileIdx'] as int : null;
                if (sUrl.startsWith('http')) {
                  directUrls.add(sUrl);
                } else if (sHash.isNotEmpty) {
                  magnetCandidates.add((hash: sHash, fileIdx: fIdx));
                }
              }
              if (directUrls.isNotEmpty) break;
            } catch (_) {}
          }
        }

        if (directUrls.isNotEmpty) {
          finalUrl = directUrls.first;
        } else {
          if (magnetCandidates.isEmpty) {
            final queryTitle = title
                .replaceAll(
                  RegExp(r'\.(mkv|mp4|avi|mov|webm)$', caseSensitive: false),
                  '',
                )
                .replaceAll('.', ' ')
                .trim();
            final searchQuery = normalizedType == 'series' &&
                    season != null &&
                    episode != null
                ? '$queryTitle S${season.toString().padLeft(2, '0')}E${episode.toString().padLeft(2, '0')}'
                : queryTitle;
            try {
              final res = await FloxIptvIngestionService.resilientPost(
                'https://api.knaben.org/v1',
                headers: const {
                  'Content-Type': 'application/json',
                  'Accept': 'application/json',
                },
                body: jsonEncode({
                  'search_type': '100%',
                  'search_field': 'title',
                  'query': searchQuery,
                  'order_by': 'seeders',
                  'order_direction': 'desc',
                  'from': 0,
                  'size': 8,
                }),
                timeout: const Duration(seconds: 8),
              );
              if (res.statusCode == 200) {
                final dec =
                    jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
                final hits =
                    (dec is Map ? dec['hits'] as List? : null) ?? const [];
                for (final h in hits.take(4)) {
                  if (h is Map) {
                    final ih = (h['hash'] ?? h['infoHash'] ?? '')
                        .toString()
                        .trim();
                    if (ih.isNotEmpty) {
                      magnetCandidates.add((hash: ih, fileIdx: null));
                    }
                  }
                }
              }
            } catch (_) {}
          }

          for (final cand in magnetCandidates.take(3)) {
            if (activeProviders.length > 1) {
              final hits = await Future.wait(
                activeProviders.map((pid) async {
                  final url = await resolveMagnetViaProvider(
                    providerId: pid,
                    magnetOrHash: cand.hash,
                    fileIdx: cand.fileIdx,
                  );
                  return (pid: pid, url: url);
                }),
              );
              for (final hit in hits) {
                if (hit.url != null && hit.url!.startsWith('http')) {
                  finalUrl = hit.url;
                  resolvedProviderId = hit.pid;
                  providerLabel = switch (hit.pid) {
                    'torbox' => 'TorBox',
                    'alldebrid' => 'AllDebrid',
                    _ => 'Real-Debrid',
                  };
                  break;
                }
              }
            } else {
              final resolved = await resolveMagnetViaProvider(
                providerId: resolvedProviderId,
                magnetOrHash: cand.hash,
                fileIdx: cand.fileIdx,
              );
              if (resolved != null && resolved.startsWith('http')) {
                finalUrl = resolved;
              }
            }
            if (finalUrl != null) break;
          }
        }
      }
    } catch (e) {
      err = '$providerLabel resolution failed: $e';
    } finally {
      if (dialogOpen && context.mounted) {
        Navigator.of(context, rootNavigator: true).maybePop();
        dialogOpen = false;
      }
    }

    if (finalUrl != null && finalUrl.startsWith('http')) {
      final streamUa =
          FloxIptvIngestionService.buildRequestHeaders()['User-Agent'] ??
              FloxIptvIngestionService.defaultStreamUserAgent;
      return FloxResolvedPlayback(
        url: finalUrl,
        providerId: resolvedProviderId,
        providerLabel: providerLabel,
        title: title,
        headers: {'User-Agent': streamUa},
      );
    }

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF7F1D1D),
          content: Text(
            err ??
                'No cached streams returned from $providerLabel for "$title". Try switching providers in Settings.',
          ),
        ),
      );
    }
    return null;
  }

  /// Queries Emby/Jellyfin `/Items/{itemId}/PlaybackInfo` to resolve
  /// `MediaSourceId` and container, returning both a true Direct-Play URL
  /// (`stream.<container>?Static=true&mediaSourceId=...&deviceId=...&api_key=...`)
  /// and an automatic HLS (`master.m3u8`) transcode fallback URL.
  static Future<FloxEmbyJellyfinResolvedPlayback> resolveEmbyJellyfinPlayback({
    required String serverUrl,
    required String accessToken,
    required String itemId,
    String userId = '',
    String initialMediaSourceId = '',
    String initialContainer = '',
  }) async {
    final base = FloxIptvIngestionService.normalizeServerBase(serverUrl);
    final token = accessToken.trim();
    final cleanItemId = itemId.trim();
    const deviceId = 'flox-tv';
    final streamUa =
        FloxIptvIngestionService.buildRequestHeaders()['User-Agent'] ??
            FloxIptvIngestionService.defaultStreamUserAgent;

    final headers = <String, String>{
      'User-Agent': streamUa,
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'X-Emby-Authorization':
          'MediaBrowser Client="FLOX", Device="FireTV", DeviceId="$deviceId", Version="1.0.0"${token.isNotEmpty ? ', Token="$token"' : ''}',
      if (token.isNotEmpty) 'X-Emby-Token': token,
      if (token.isNotEmpty) 'X-MediaBrowser-Token': token,
    };

    String msId = initialMediaSourceId.trim();
    String container = initialContainer
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]'), '');
    String transcodingPath = '';

    if (base.isNotEmpty && cleanItemId.isNotEmpty) {
      final infoEndpoint =
          '$base/Items/${Uri.encodeComponent(cleanItemId)}/PlaybackInfo';
      final infoUri = Uri.parse(infoEndpoint).replace(
        queryParameters: {
          if (userId.trim().isNotEmpty) 'UserId': userId.trim(),
          'DeviceId': deviceId,
          if (token.isNotEmpty) 'api_key': token,
        },
      );
      try {
        var res = await FloxIptvIngestionService.resilientPost(
          infoUri.toString(),
          headers: headers,
          body: jsonEncode({
            if (userId.trim().isNotEmpty) 'UserId': userId.trim(),
            'DeviceId': deviceId,
            'AutoOpenLiveStream': true,
          }),
          timeout: const Duration(seconds: 6),
        );
        if (res.statusCode != 200) {
          res = await FloxIptvIngestionService.resilientGet(
            infoUri.toString(),
            extraHeaders: headers,
            timeout: const Duration(seconds: 6),
          );
        }
        if (res.statusCode == 200) {
          final dec = jsonDecode(
            utf8.decode(res.bodyBytes, allowMalformed: true),
          );
          final sources = (dec is Map ? dec['MediaSources'] as List? : null) ??
              const [];
          Map? chosen;
          for (final s in sources) {
            if (s is! Map) continue;
            if (msId.isNotEmpty && (s['Id'] ?? '').toString() == msId) {
              chosen = s;
              break;
            }
            chosen ??= s;
          }
          if (chosen != null) {
            final resolvedId = (chosen['Id'] ?? '').toString().trim();
            if (resolvedId.isNotEmpty) msId = resolvedId;

            final rawContainer = (chosen['Container'] ?? '').toString().trim();
            if (rawContainer.isNotEmpty) {
              container = rawContainer
                  .split(',')
                  .first
                  .trim()
                  .toLowerCase()
                  .replaceAll(RegExp(r'[^a-z0-9]'), '');
            } else {
              final rawPath = (chosen['Path'] ?? '').toString().trim();
              final dotIdx = rawPath.lastIndexOf('.');
              if (dotIdx > 0 && dotIdx < rawPath.length - 1) {
                final ext = rawPath
                    .substring(dotIdx + 1)
                    .toLowerCase()
                    .replaceAll(RegExp(r'[^a-z0-9]'), '');
                if (ext.isNotEmpty && ext.length <= 5) {
                  container = ext;
                }
              }
            }
            transcodingPath =
                (chosen['TranscodingUrl'] ?? '').toString().trim();
          }
        }
      } catch (_) {}
    }

    if (msId.isEmpty) msId = cleanItemId;
    if (container.isEmpty) container = 'mkv';

    final tokenQ = token.isNotEmpty
        ? '&api_key=${Uri.encodeQueryComponent(token)}'
        : '';
    final msQ = msId.isNotEmpty
        ? '&mediaSourceId=${Uri.encodeQueryComponent(msId)}'
        : '';

    final directUrl =
        '$base/Videos/${Uri.encodeComponent(cleanItemId)}/stream.$container?Static=true$msQ&deviceId=$deviceId$tokenQ';

    String hlsFallbackUrl =
        '$base/Videos/${Uri.encodeComponent(cleanItemId)}/master.m3u8?MediaSourceId=${Uri.encodeQueryComponent(msId)}&DeviceId=$deviceId$tokenQ';
    if (transcodingPath.startsWith('/')) {
      final cand = '$base$transcodingPath';
      if (token.isNotEmpty && !cand.contains('api_key=')) {
        hlsFallbackUrl =
            cand.contains('?') ? '$cand$tokenQ' : '$cand?api_key=${Uri.encodeQueryComponent(token)}';
      } else {
        hlsFallbackUrl = cand;
      }
    }

    final playbackHeaders = <String, String>{
      'User-Agent': streamUa,
      'X-Emby-Authorization': headers['X-Emby-Authorization']!,
      if (token.isNotEmpty) 'X-Emby-Token': token,
      if (token.isNotEmpty) 'X-MediaBrowser-Token': token,
    };

    return FloxEmbyJellyfinResolvedPlayback(
      directUrl: directUrl,
      hlsFallbackUrl: hlsFallbackUrl,
      mediaSourceId: msId,
      container: container,
      headers: playbackHeaders,
    );
  }

  static int scoreStreamCandidate(
    String combinedText, {
    required bool isDirect,
    bool notWebReady = false,
  }) {
    final upper = combinedText.toUpperCase();
    int score = 0;
    if (upper.contains('2160P') || upper.contains('4K') || upper.contains('UHD')) {
      score += 4000;
    } else if (upper.contains('1080P') || upper.contains('FHD')) {
      score += 3000;
    } else if (upper.contains('720P') || upper.contains('HD')) {
      score += 2000;
    } else if (upper.contains('480P') || upper.contains('SD')) {
      score += 1000;
    }
    if (upper.contains('RD+') ||
        upper.contains('TB+') ||
        upper.contains('AD+') ||
        upper.contains('CACHED') ||
        upper.contains('INSTANT')) {
      score += 400;
    }
    if (isDirect) score += 250;
    if (upper.contains('DV') || upper.contains('DOLBY VISION')) score += 120;
    if (upper.contains('HDR')) score += 80;
    if (upper.contains('HEVC') || upper.contains('X265')) score += 40;
    if (kIsWeb && notWebReady) score -= 50;
    return score;
  }

  static String formatFileSizeBytes(dynamic bytesRaw) {
    final b = double.tryParse(bytesRaw?.toString() ?? '') ?? 0;
    if (b <= 0) return '';
    final gb = b / (1024 * 1024 * 1024);
    if (gb >= 1.0) return '${gb.toStringAsFixed(2)} GB';
    final mb = b / (1024 * 1024);
    return '${mb.toStringAsFixed(0)} MB';
  }

  static String extractFileSizeLabel(String text) {
    final m = RegExp(
      r'\b(\d+(?:\.\d+)?\s*(?:GB|GiB|MB|MiB|TB))\b',
      caseSensitive: false,
    ).firstMatch(text);
    return (m?.group(1) ?? '').replaceAll(RegExp(r'\s+'), ' ').toUpperCase();
  }

  static List<String> extractQualityBadges(
    String combinedText, {
    String? extraBadge,
  }) {
    final badges = <String>[];
    final upper = combinedText.toUpperCase();
    if (extraBadge != null && extraBadge.isNotEmpty) badges.add(extraBadge);
    if (upper.contains('RD+') || upper.contains('REALDEBRID')) {
      badges.add('[RD+]');
    }
    if (upper.contains('TB+') || upper.contains('TORBOX')) {
      badges.add('[TB+]');
    }
    if (upper.contains('AD+') || upper.contains('ALLDEBRID')) {
      badges.add('[AD+]');
    }
    if (upper.contains('2160P') || upper.contains('4K')) {
      badges.add('4K');
    } else if (upper.contains('1080P')) {
      badges.add('1080p');
    } else if (upper.contains('720P')) {
      badges.add('720p');
    }
    if (upper.contains('HDR')) badges.add('HDR');
    if (upper.contains('DV') || upper.contains('DOLBY VISION')) {
      badges.add('DV');
    }
    if (upper.contains('ATMOS')) badges.add('ATMOS');
    if (upper.contains('HEVC') || upper.contains('X265')) {
      badges.add('HEVC');
    }
    return badges.isEmpty ? ['DIRECT'] : badges.toSet().toList();
  }

  static bool _matchesMediaNameAndEpisode(
    String candidateName, {
    required String title,
    required String mediaType,
    int? season,
    int? episode,
  }) {
    final normTitle = title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (normTitle.length < 3) return false;
    final normCand =
        candidateName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (!normCand.contains(normTitle)) return false;
    if (mediaType == 'series' && season != null && episode != null) {
      final s2 = season.toString().padLeft(2, '0');
      final e2 = episode.toString().padLeft(2, '0');
      final hasAnyEpTag =
          RegExp(r's\d{1,2}e\d{1,2}|\d{1,2}x\d{1,2}', caseSensitive: false)
              .hasMatch(candidateName);
      if (hasAnyEpTag) {
        final matchesExact = RegExp(
          '(s0*$season\\s*e0*$episode|s${s2}e$e2|\\b${season}x$e2\\b|\\b${season}x$episode\\b)',
          caseSensitive: false,
        ).hasMatch(candidateName);
        if (!matchesExact) return false;
      }
    }
    return true;
  }

  /// Queries configured Real-Debrid [RD], TorBox [TB], and AllDebrid [AD]
  /// cloud accounts in parallel (8s timeout per provider) for matching items.
  static Future<List<FloxUnifiedStreamCandidate>> resolveDebridCloudStreams({
    required String title,
    required String mediaType,
    int? season,
    int? episode,
  }) async {
    final normType = mediaType.toLowerCase().contains('series') ||
            mediaType.toLowerCase() == 'tv'
        ? 'series'
        : 'movie';
    final rdKey = FloxIptvIngestionService.stripBearerPrefix(
      FloxSettingsStore.connectionById('real_debrid').apiKey,
    );
    final tbKey = FloxIptvIngestionService.stripBearerPrefix(
      FloxSettingsStore.connectionById('torbox').apiKey,
    );
    final adKey = FloxIptvIngestionService.stripBearerPrefix(
      FloxSettingsStore.connectionById('alldebrid').apiKey,
    );

    final out = <FloxUnifiedStreamCandidate>[];
    final tasks = <Future<void>>[];

    if (rdKey.isNotEmpty) {
      tasks.add(() async {
        final headers = {
          'Authorization': 'Bearer $rdKey',
          'User-Agent': FloxIptvIngestionService.defaultBrowserUserAgent,
        };
        try {
          final dlRes = await FloxIptvIngestionService.resilientGet(
            'https://api.real-debrid.com/rest/1.0/downloads?limit=50',
            extraHeaders: headers,
            timeout: const Duration(seconds: 8),
          );
          if (dlRes.statusCode == 200) {
            final dec = jsonDecode(
              utf8.decode(dlRes.bodyBytes, allowMalformed: true),
            );
            if (dec is List) {
              for (final d in dec) {
                if (d is! Map) continue;
                final fn = (d['filename'] ?? '').toString().trim();
                final dl = (d['download'] ?? '').toString().trim();
                if (fn.isEmpty || !dl.startsWith('http')) continue;
                if (!_matchesMediaNameAndEpisode(
                  fn,
                  title: title,
                  mediaType: normType,
                  season: season,
                  episode: episode,
                )) {
                  continue;
                }
                final sizeStr = formatFileSizeBytes(d['filesize']);
                out.add(
                  FloxUnifiedStreamCandidate(
                    providerName: 'RD Cloud',
                    addonName: 'Real-Debrid Cloud',
                    title: fn,
                    description:
                        'Real-Debrid Cloud Download${sizeStr.isNotEmpty ? ' • $sizeStr' : ''}',
                    url: dl,
                    qualityBadges: extractQualityBadges(
                      fn,
                      extraBadge: '[RD+]',
                    ),
                    fileSizeLabel: sizeStr,
                    sourceCategory: 'RD',
                    httpHeaders: {
                      'User-Agent':
                          FloxIptvIngestionService.defaultStreamUserAgent,
                    },
                    score: scoreStreamCandidate('RD+ $fn', isDirect: true),
                  ),
                );
              }
            }
          }
          final tRes = await FloxIptvIngestionService.resilientGet(
            'https://api.real-debrid.com/rest/1.0/torrents?limit=50',
            extraHeaders: headers,
            timeout: const Duration(seconds: 8),
          );
          if (tRes.statusCode == 200) {
            final dec = jsonDecode(
              utf8.decode(tRes.bodyBytes, allowMalformed: true),
            );
            if (dec is List) {
              for (final t in dec) {
                if (t is! Map) continue;
                final status = (t['status'] ?? '').toString().toLowerCase();
                if (status != 'downloaded') continue;
                final fn = (t['filename'] ?? '').toString().trim();
                final ih = (t['hash'] ?? '').toString().trim();
                if (fn.isEmpty || ih.isEmpty) continue;
                if (!_matchesMediaNameAndEpisode(
                  fn,
                  title: title,
                  mediaType: normType,
                  season: season,
                  episode: episode,
                )) {
                  continue;
                }
                final sizeStr = formatFileSizeBytes(t['bytes']);
                out.add(
                  FloxUnifiedStreamCandidate(
                    providerName: 'RD Cloud',
                    addonName: 'Real-Debrid Torrent',
                    title: fn,
                    description:
                        'Real-Debrid Cached Cloud${sizeStr.isNotEmpty ? ' • $sizeStr' : ''}',
                    url: 'magnet:?xt=urn:btih:$ih',
                    infoHash: ih,
                    qualityBadges: extractQualityBadges(
                      fn,
                      extraBadge: '[RD+]',
                    ),
                    fileSizeLabel: sizeStr,
                    sourceCategory: 'RD',
                    score: scoreStreamCandidate('RD+ $fn', isDirect: true),
                  ),
                );
              }
            }
          }
        } catch (_) {}
      }());
    }

    if (tbKey.isNotEmpty) {
      tasks.add(() async {
        final headers = {
          'Authorization': 'Bearer $tbKey',
          'User-Agent': FloxIptvIngestionService.defaultBrowserUserAgent,
        };
        try {
          final res = await FloxIptvIngestionService.resilientGet(
            'https://api.torbox.app/v1/api/torrents/mylist',
            extraHeaders: headers,
            timeout: const Duration(seconds: 8),
          );
          if (res.statusCode == 200) {
            final dec = jsonDecode(
              utf8.decode(res.bodyBytes, allowMalformed: true),
            );
            final list =
                (dec is Map ? dec['data'] as List? : null) ?? const [];
            for (final t in list) {
              if (t is! Map) continue;
              final name = (t['name'] ?? '').toString().trim();
              final ih = (t['hash'] ?? '').toString().trim();
              final torrentId = (t['id'] ?? '').toString().trim();
              final files = (t['files'] as List?) ?? const [];
              final firstMatchName = files
                      .whereType<Map>()
                      .map((f) => (f['short_name'] ?? f['name'] ?? '').toString())
                      .firstWhere(
                        (f) => _matchesMediaNameAndEpisode(
                          '$name $f',
                          title: title,
                          mediaType: normType,
                          season: season,
                          episode: episode,
                        ),
                        orElse: () => '',
                      );
              final matchedName = firstMatchName.isNotEmpty
                  ? firstMatchName
                  : (_matchesMediaNameAndEpisode(
                        name,
                        title: title,
                        mediaType: normType,
                        season: season,
                        episode: episode,
                      )
                      ? name
                      : '');
              if (matchedName.isEmpty) continue;
              String directUrl = '';
              String fileId = '';
              for (final f in files.whereType<Map>()) {
                final fn = (f['short_name'] ?? f['name'] ?? '').toString();
                if (fn == firstMatchName ||
                    fn.toLowerCase().endsWith('.mkv') ||
                    fn.toLowerCase().endsWith('.mp4')) {
                  fileId = (f['id'] ?? '').toString();
                  if (fn == firstMatchName) break;
                }
              }
              if (torrentId.isNotEmpty && fileId.isNotEmpty) {
                try {
                  final dlRes = await FloxIptvIngestionService.resilientGet(
                    'https://api.torbox.app/v1/api/torrents/requestdl?token=${Uri.encodeQueryComponent(tbKey)}&torrent_id=$torrentId&file_id=$fileId&zip_link=false',
                    extraHeaders: headers,
                    timeout: const Duration(seconds: 5),
                  );
                  if (dlRes.statusCode == 200) {
                    final dlJson = jsonDecode(dlRes.body);
                    final link =
                        (dlJson is Map ? dlJson['data'] : '').toString().trim();
                    if (link.startsWith('http')) directUrl = link;
                  }
                } catch (_) {}
              }
              if (directUrl.isEmpty && ih.isEmpty) continue;
              final sizeStr = formatFileSizeBytes(t['size']);
              out.add(
                FloxUnifiedStreamCandidate(
                  providerName: 'TB Cloud',
                  addonName: 'TorBox Cloud',
                  title: matchedName,
                  description:
                      'TorBox Cloud${sizeStr.isNotEmpty ? ' • $sizeStr' : ''}',
                  url: directUrl.isNotEmpty
                      ? directUrl
                      : 'magnet:?xt=urn:btih:$ih',
                  infoHash: ih,
                  qualityBadges: extractQualityBadges(
                    matchedName,
                    extraBadge: '[TB+]',
                  ),
                  fileSizeLabel: sizeStr,
                  sourceCategory: 'TB',
                  score: scoreStreamCandidate(
                    'TB+ $matchedName',
                    isDirect: directUrl.isNotEmpty,
                  ),
                ),
              );
            }
          }
        } catch (_) {}
      }());
    }

    if (adKey.isNotEmpty) {
      tasks.add(() async {
        try {
          final magRes = await FloxIptvIngestionService.resilientGet(
            'https://api.alldebrid.com/v4/magnet/status?agent=FLOX&apikey=${Uri.encodeQueryComponent(adKey)}',
            timeout: const Duration(seconds: 8),
          );
          if (magRes.statusCode == 200) {
            final dec = jsonDecode(
              utf8.decode(magRes.bodyBytes, allowMalformed: true),
            );
            final magnets = (dec is Map && dec['data'] is Map)
                ? (dec['data']['magnets'] as List? ?? const [])
                : const [];
            for (final m in magnets) {
              if (m is! Map) continue;
              final statusCode = m['statusCode'];
              if (statusCode != null && statusCode != 4) continue;
              final fn = (m['filename'] ?? '').toString().trim();
              final ih = (m['hash'] ?? '').toString().trim();
              if (fn.isEmpty) continue;
              if (!_matchesMediaNameAndEpisode(
                fn,
                title: title,
                mediaType: normType,
                season: season,
                episode: episode,
              )) {
                continue;
              }
              String unlockedUrl = '';
              final links = (m['links'] as List?) ?? const [];
              if (links.isNotEmpty && links.first is Map) {
                final rawLink =
                    (links.first['link'] ?? '').toString().trim();
                if (rawLink.isNotEmpty) {
                  try {
                    final ulRes = await FloxIptvIngestionService.resilientGet(
                      'https://api.alldebrid.com/v4/link/unlock?agent=FLOX&apikey=${Uri.encodeQueryComponent(adKey)}&link=${Uri.encodeQueryComponent(rawLink)}',
                      timeout: const Duration(seconds: 5),
                    );
                    if (ulRes.statusCode == 200) {
                      final ulJson = jsonDecode(ulRes.body);
                      final dl = (ulJson is Map && ulJson['data'] is Map
                              ? ulJson['data']['link']
                              : '')
                          .toString()
                          .trim();
                      if (dl.startsWith('http')) unlockedUrl = dl;
                    }
                  } catch (_) {}
                }
              }
              if (unlockedUrl.isEmpty && ih.isEmpty) continue;
              final sizeStr = formatFileSizeBytes(m['size']);
              out.add(
                FloxUnifiedStreamCandidate(
                  providerName: 'AD Cloud',
                  addonName: 'AllDebrid Cloud',
                  title: fn,
                  description:
                      'AllDebrid Cloud${sizeStr.isNotEmpty ? ' • $sizeStr' : ''}',
                  url: unlockedUrl.isNotEmpty
                      ? unlockedUrl
                      : 'magnet:?xt=urn:btih:$ih',
                  infoHash: ih,
                  qualityBadges: extractQualityBadges(
                    fn,
                    extraBadge: '[AD+]',
                  ),
                  fileSizeLabel: sizeStr,
                  sourceCategory: 'AD',
                  score: scoreStreamCandidate(
                    'AD+ $fn',
                    isDirect: unlockedUrl.isNotEmpty,
                  ),
                ),
              );
            }
          }
        } catch (_) {}
      }());
    }

    if (FloxIptvIngestionStore.entries.isNotEmpty) {
      final normTarget =
          title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (normTarget.length >= 3) {
        for (final entry in FloxIptvIngestionStore.entries) {
          final mk = entry.mediaKind.toLowerCase();
          if (mk != 'movie' && mk != 'vod' && mk != 'series') continue;
          if (normType == 'movie' && mk == 'series') continue;
          if (entry.streamUrl.trim().isEmpty) continue;
          final normName =
              entry.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
          final isMatch = normName == normTarget ||
              normName.contains(normTarget) ||
              (normName.length >= 4 && normTarget.contains(normName));
          if (!isMatch) continue;
          if (normType == 'series' &&
              season != null &&
              episode != null &&
              !_matchesMediaNameAndEpisode(
                entry.name,
                title: title,
                mediaType: normType,
                season: season,
                episode: episode,
              )) {
            continue;
          }
          final iptvHeaders = FloxIptvIngestionService.buildRequestHeaders(
            customHeader: entry.customHeader,
          );
          final label = entry.sourceName.isNotEmpty
              ? entry.sourceName
              : 'IPTV VOD';
          out.add(
            FloxUnifiedStreamCandidate(
              providerName: label,
              addonName: label,
              title: entry.name,
              description:
                  '$label • ${entry.group.isNotEmpty ? entry.group : 'VOD Library'}',
              url: entry.streamUrl,
              qualityBadges: [
                '[IPTV VOD]',
                ...extractQualityBadges(entry.name),
              ],
              sourceCategory: 'Emby / Media',
              httpHeaders: iptvHeaders,
              score: scoreStreamCandidate(
                'IPTV VOD ${entry.name} 1080p',
                isDirect: true,
              ),
            ),
          );
        }
      }
    }

    try {
      await Future.wait(tasks).timeout(const Duration(seconds: 8));
    } catch (_) {}
    return out;
  }

  /// Queries all configured Emby, Jellyfin, Silo/Sillo, and WebDAV connections
  /// in parallel (8s timeout per server) for matching direct-play streams.
  static Future<List<FloxUnifiedStreamCandidate>>
      resolvePersonalMediaServerStreams({
    required String title,
    required String mediaType,
    String? imdbId,
    String? tmdbId,
    int? season,
    int? episode,
  }) async {
    final normType = mediaType.toLowerCase().contains('series') ||
            mediaType.toLowerCase() == 'tv'
        ? 'series'
        : 'movie';
    final out = <FloxUnifiedStreamCandidate>[];
    final tasks = <Future<void>>[];

    for (final serverId in const ['emby', 'jellyfin', 'jellyfin_emby_plex']) {
      final srv = FloxSettingsStore.connectionById(serverId);
      if (srv.serverUrl.trim().isEmpty ||
          (!srv.isConnected &&
              srv.apiKey.trim().isEmpty &&
              srv.username.trim().isEmpty)) {
        continue;
      }
      tasks.add(() async {
        final client = FloxIptvIngestionService.createClient(
          connectionTimeout: const Duration(seconds: 8),
        );
        try {
          final base =
              FloxIptvIngestionService.normalizeServerBase(srv.serverUrl);
          var token = srv.apiKey.trim();
          String userId = '';
          final streamUa =
              FloxIptvIngestionService.buildRequestHeaders()['User-Agent'] ??
                  FloxIptvIngestionService.defaultStreamUserAgent;
          final headers = <String, String>{
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'User-Agent': streamUa,
            'X-Emby-Authorization':
                'MediaBrowser Client="FLOX", Device="FireTV", DeviceId="flox-tv", Version="1.0.3"${token.isNotEmpty ? ', Token="$token"' : ''}',
            if (token.isNotEmpty) 'X-Emby-Token': token,
            if (token.isNotEmpty) 'X-MediaBrowser-Token': token,
          };

          if (token.isEmpty && srv.username.trim().isNotEmpty) {
            final authRes = await client
                .post(
                  Uri.parse('$base/Users/AuthenticateByName'),
                  headers: headers,
                  body: jsonEncode({
                    'Username': srv.username.trim(),
                    'Pw': srv.password.trim(),
                  }),
                )
                .timeout(const Duration(seconds: 6));
            if (authRes.statusCode == 200) {
              final ad = jsonDecode(authRes.body);
              if (ad is Map) {
                token = (ad['AccessToken'] ?? '').toString();
                userId = (ad['User']?['Id'] ?? '').toString();
                if (token.isNotEmpty) {
                  headers['X-Emby-Token'] = token;
                  headers['X-MediaBrowser-Token'] = token;
                  headers['X-Emby-Authorization'] =
                      'MediaBrowser Client="FLOX", Device="FireTV", DeviceId="flox-tv", Version="1.0.3", Token="$token"';
                }
              }
            }
          }
          if (userId.isEmpty && token.isNotEmpty) {
            final uRes = await client
                .get(
                  Uri.parse(
                    '$base/Users?api_key=${Uri.encodeQueryComponent(token)}',
                  ),
                  headers: headers,
                )
                .timeout(const Duration(seconds: 5));
            if (uRes.statusCode == 200) {
              final users = jsonDecode(uRes.body);
              if (users is List && users.isNotEmpty && users.first is Map) {
                userId = (users.first['Id'] ?? '').toString();
              }
            }
          }

          final endpoint =
              userId.isNotEmpty ? '$base/Users/$userId/Items' : '$base/Items';
          final uri = Uri.parse(endpoint).replace(
            queryParameters: {
              if (token.isNotEmpty) 'api_key': token,
              'SearchTerm': title,
              'Recursive': 'true',
              'IncludeItemTypes': 'Movie,Episode',
              'Fields': 'MediaSources,ProviderIds,SeriesName',
              'Limit': '15',
            },
          );
          final res = await client
              .get(uri, headers: headers)
              .timeout(const Duration(seconds: 8));
          if (res.statusCode == 200) {
            final dec = jsonDecode(
              utf8.decode(res.bodyBytes, allowMalformed: true),
            );
            final items = (dec is Map ? dec['Items'] as List? : null) ?? const [];
            final normTargetTitle =
                title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
            final cleanTmdb = (tmdbId ?? '')
                .replaceFirst(RegExp(r'^tmdb:?', caseSensitive: false), '')
                .trim();

            for (final raw in items) {
              if (raw is! Map) continue;
              final itemImdb = (raw['ProviderIds']?['Imdb'] ?? '').toString();
              final itemTmdb = (raw['ProviderIds']?['Tmdb'] ?? '').toString();
              final itemName = (raw['Name'] ?? '').toString();
              final seriesName = (raw['SeriesName'] ?? '').toString();
              final normItem = (normType == 'series' && seriesName.isNotEmpty
                      ? seriesName
                      : itemName)
                  .toLowerCase()
                  .replaceAll(RegExp(r'[^a-z0-9]'), '');
              final matchesImdb = imdbId != null &&
                  imdbId.isNotEmpty &&
                  itemImdb.toLowerCase() == imdbId.toLowerCase();
              final matchesTmdb = cleanTmdb.isNotEmpty &&
                  RegExp(r'^\d+$').hasMatch(cleanTmdb) &&
                  itemTmdb == cleanTmdb;
              final matchesTitle = normItem == normTargetTitle ||
                  (normTargetTitle.length >= 4 &&
                      normItem.contains(normTargetTitle));
              if (!matchesImdb && !matchesTmdb && !matchesTitle) continue;
              if (normType == 'series' &&
                  season != null &&
                  episode != null) {
                final sIdx = raw['ParentIndexNumber'];
                final eIdx = raw['IndexNumber'];
                if (sIdx != null &&
                    eIdx != null &&
                    (sIdx != season || eIdx != episode)) {
                  continue;
                }
              }
              final id = (raw['Id'] ?? '').toString();
              if (id.isEmpty) continue;
              final msList = raw['MediaSources'] as List?;
              final msMap = (msList != null &&
                      msList.isNotEmpty &&
                      msList.first is Map)
                  ? (msList.first as Map)
                  : const <String, dynamic>{};
              final msId = (msMap['Id'] ?? '').toString();
              final containerHint = (msMap['Container'] ?? '').toString();
              final sizeStr = formatFileSizeBytes(msMap['Size']);
              final pb = await resolveEmbyJellyfinPlayback(
                serverUrl: base,
                accessToken: token,
                itemId: id,
                userId: userId,
                initialMediaSourceId: msId,
                initialContainer: containerHint,
              );
              final label = serverId == 'emby'
                  ? 'Emby'
                  : (serverId == 'jellyfin' ? 'Jellyfin' : srv.name);
              final badge = serverId == 'emby' ? '[EMBY]' : '[JELLYFIN]';
              out.add(
                FloxUnifiedStreamCandidate(
                  providerName: label,
                  addonName: label,
                  title: seriesName.isNotEmpty
                      ? '$seriesName • $itemName'
                      : itemName,
                  description:
                      '$label Direct Play (${pb.container.toUpperCase()})${sizeStr.isNotEmpty ? ' • $sizeStr' : ''}',
                  url: pb.directUrl,
                  qualityBadges: [
                    badge,
                    ...extractQualityBadges('$itemName ${pb.container}'),
                  ],
                  fileSizeLabel: sizeStr,
                  sourceCategory: 'Emby / Media',
                  httpHeaders: pb.headers,
                  score: scoreStreamCandidate('$badge $itemName 1080p', isDirect: true),
                ),
              );
            }
          }
        } catch (_) {
        } finally {
          client.close();
        }
      }());
    }

    for (final davId in const ['sillo', 'silo', 'webdav']) {
      final srv = FloxSettingsStore.connectionById(davId);
      if (srv.serverUrl.trim().isEmpty ||
          (!srv.isConnected &&
              srv.apiKey.trim().isEmpty &&
              srv.username.trim().isEmpty)) {
        continue;
      }
      tasks.add(() async {
        final client = FloxIptvIngestionService.createClient(
          connectionTimeout: const Duration(seconds: 8),
        );
        try {
          final base =
              FloxIptvIngestionService.normalizeServerBase(srv.serverUrl);
          final streamUa =
              FloxIptvIngestionService.buildRequestHeaders()['User-Agent'] ??
                  FloxIptvIngestionService.defaultStreamUserAgent;
          final davHeaders = <String, String>{'User-Agent': streamUa};
          if (srv.username.trim().isNotEmpty) {
            davHeaders['Authorization'] =
                'Basic ${base64Encode(utf8.encode('${srv.username.trim()}:${srv.password.trim()}'))}';
          } else if (srv.apiKey.trim().isNotEmpty) {
            davHeaders['Authorization'] =
                'Bearer ${FloxIptvIngestionService.stripBearerPrefix(srv.apiKey)}';
          }
          final req = http.Request('PROPFIND', Uri.parse('$base/'));
          req.headers['Depth'] = '2';
          req.headers.addAll(davHeaders);
          final streamed =
              await client.send(req).timeout(const Duration(seconds: 8));
          final body = await streamed.stream.bytesToString();
          if (streamed.statusCode == 207 || streamed.statusCode == 200) {
            final hrefs = RegExp(
              r'<[^:>]*:?href[^>]*>([^<]+)</[^:>]*:?href>',
              caseSensitive: false,
            ).allMatches(body);
            for (final m in hrefs) {
              final rawHref = Uri.decodeFull((m.group(1) ?? '').trim());
              final lower = rawHref.toLowerCase();
              if (!(lower.endsWith('.mp4') ||
                  lower.endsWith('.mkv') ||
                  lower.endsWith('.avi') ||
                  lower.endsWith('.mov'))) {
                continue;
              }
              if (!_matchesMediaNameAndEpisode(
                rawHref,
                title: title,
                mediaType: normType,
                season: season,
                episode: episode,
              )) {
                continue;
              }
              final resolved = Uri.parse('$base/').resolve(rawHref).toString();
              final label = davId == 'webdav' ? 'WebDAV' : 'Silo';
              final badge = davId == 'webdav' ? '[WEBDAV]' : '[SILO]';
              final fileName =
                  rawHref.split('/').where((s) => s.isNotEmpty).last;
              out.add(
                FloxUnifiedStreamCandidate(
                  providerName: label,
                  addonName: label,
                  title: fileName,
                  description: '$label Storage ($base)',
                  url: resolved,
                  qualityBadges: [badge, ...extractQualityBadges(fileName)],
                  fileSizeLabel: extractFileSizeLabel(fileName),
                  sourceCategory: 'Emby / Media',
                  httpHeaders: davHeaders,
                  score: scoreStreamCandidate('$badge $fileName', isDirect: true),
                ),
              );
            }
          }
        } catch (_) {
        } finally {
          client.close();
        }
      }());
    }

    if (FloxIptvIngestionStore.entries.isNotEmpty) {
      final normTarget =
          title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (normTarget.length >= 3) {
        for (final entry in FloxIptvIngestionStore.entries) {
          final mk = entry.mediaKind.toLowerCase();
          if (mk != 'movie' && mk != 'vod' && mk != 'series') continue;
          if (normType == 'movie' && mk == 'series') continue;
          if (entry.streamUrl.trim().isEmpty) continue;
          final normName =
              entry.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
          final isMatch = normName == normTarget ||
              normName.contains(normTarget) ||
              (normName.length >= 4 && normTarget.contains(normName));
          if (!isMatch) continue;
          if (normType == 'series' &&
              season != null &&
              episode != null &&
              !_matchesMediaNameAndEpisode(
                entry.name,
                title: title,
                mediaType: normType,
                season: season,
                episode: episode,
              )) {
            continue;
          }
          final iptvHeaders = FloxIptvIngestionService.buildRequestHeaders(
            customHeader: entry.customHeader,
          );
          final label = entry.sourceName.isNotEmpty
              ? entry.sourceName
              : 'IPTV VOD';
          out.add(
            FloxUnifiedStreamCandidate(
              providerName: label,
              addonName: label,
              title: entry.name,
              description:
                  '$label • ${entry.group.isNotEmpty ? entry.group : 'VOD Library'}',
              url: entry.streamUrl,
              qualityBadges: [
                '[IPTV VOD]',
                ...extractQualityBadges(entry.name),
              ],
              sourceCategory: 'Emby / Media',
              httpHeaders: iptvHeaders,
              score: scoreStreamCandidate(
                'IPTV VOD ${entry.name} 1080p',
                isDirect: true,
              ),
            ),
          );
        }
      }
    }

    try {
      await Future.wait(tasks).timeout(const Duration(seconds: 8));
    } catch (_) {}
    return out;
  }

  static String _substituteTemplate(
    String template, {
    required String query,
    required String mediaType,
    String? imdbId,
    int? season,
    int? episode,
  }) {
    final encodedQ = Uri.encodeQueryComponent(query);
    return template
        .replaceAll('{query}', encodedQ)
        .replaceAll('{title}', encodedQ)
        .replaceAll('{imdb}', Uri.encodeComponent(imdbId ?? ''))
        .replaceAll('{imdbId}', Uri.encodeComponent(imdbId ?? ''))
        .replaceAll('{type}', Uri.encodeComponent(mediaType))
        .replaceAll('{season}', '${season ?? 1}')
        .replaceAll('{episode}', '${episode ?? 1}');
  }

  /// Safely parses a CloudStream `repo.json` -> `pluginLists` (`plugins.json`)
  /// and runs JSON/HTTP search & link-extractor definitions in Dart (strictly
  /// never loading `.cs3` Android DEX bytecode).
  static Future<List<FloxUnifiedStreamCandidate>> resolveCloudStreamRepoStreams({
    required FloxExtensionItem repo,
    required String title,
    required String mediaType,
    String? imdbId,
    int? season,
    int? episode,
  }) async {
    final out = <FloxUnifiedStreamCandidate>[];
    final seenUrls = <String>{};
    final repoUrl = FloxExtensionItem.normalizeAddonUrl(repo.url);
    if (!repoUrl.startsWith('http')) return out;

    final normalizedType =
        mediaType.toLowerCase().contains('series') ? 'series' : 'movie';
    final streamTargetId = (imdbId != null && imdbId.isNotEmpty)
        ? (normalizedType == 'series'
            ? '$imdbId:${season ?? 1}:${episode ?? 1}'
            : imdbId)
        : null;

    void addCandidate({
      required String addonName,
      required String streamTitle,
      required String desc,
      required String url,
      Map<String, String> headers = const {},
    }) {
      final clean = url.trim();
      if (!clean.startsWith('http') ||
          clean.toLowerCase().endsWith('.cs3') ||
          !seenUrls.add(clean)) {
        return;
      }
      final combined = '$addonName $streamTitle $desc';
      out.add(
        FloxUnifiedStreamCandidate(
          providerName: 'CloudStream • ${repo.name}',
          addonName: addonName,
          title: streamTitle.isNotEmpty ? streamTitle : title,
          description: desc.isNotEmpty ? desc : 'CloudStream HTTP/JSON extractor',
          url: clean,
          qualityBadges: extractQualityBadges(
            combined,
            extraBadge: 'CLOUDSTREAM',
          ),
          httpHeaders: headers,
          score: scoreStreamCandidate(combined, isDirect: true),
        ),
      );
    }

    try {
      final res = await FloxIptvIngestionService.resilientGet(
        repoUrl,
        timeout: const Duration(seconds: 8),
      );
      if (res.statusCode != 200) return out;
      final dec = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      final lists = (dec is Map ? dec['pluginLists'] as List? : null) ??
          (dec is List ? [repoUrl] : const []);

      for (final lUrl in lists.take(3)) {
        final sUrl = lUrl.toString().trim();
        if (!sUrl.startsWith('http')) continue;
        try {
          final pRes = await FloxIptvIngestionService.resilientGet(
            sUrl,
            timeout: const Duration(seconds: 7),
          );
          if (pRes.statusCode != 200) continue;
          final pDec =
              jsonDecode(utf8.decode(pRes.bodyBytes, allowMalformed: true));
          if (pDec is! List) continue;

          for (final plugin in pDec.take(12)) {
            if (plugin is! Map) continue;
            final pluginName =
                (plugin['name'] ?? plugin['internalName'] ?? repo.name)
                    .toString()
                    .trim();

            // 1. Stremio manifest bridges embedded in CloudStream plugin entries
            final stremioManifest =
                (plugin['stremioUrl'] ?? plugin['manifestUrl'] ?? '')
                    .toString()
                    .trim();
            if (stremioManifest.isNotEmpty && streamTargetId != null) {
              final uri = Uri.tryParse(
                FloxExtensionItem.normalizeAddonUrl(stremioManifest),
              );
              if (uri != null) {
                var bp = uri.path;
                if (bp.endsWith('/manifest.json')) {
                  bp = bp.substring(0, bp.length - '/manifest.json'.length);
                } else if (bp.endsWith('/')) {
                  bp = bp.substring(0, bp.length - 1);
                }
                final ep = uri
                    .replace(
                      path: '$bp/stream/$normalizedType/$streamTargetId.json',
                    )
                    .toString();
                try {
                  final sr = await FloxIptvIngestionService.resilientGet(
                    ep,
                    timeout: const Duration(seconds: 7),
                  );
                  if (sr.statusCode == 200) {
                    final sd = jsonDecode(
                      utf8.decode(sr.bodyBytes, allowMalformed: true),
                    );
                    final arr =
                        (sd is Map ? sd['streams'] as List? : null) ?? const [];
                    for (final st in arr) {
                      if (st is! Map) continue;
                      addCandidate(
                        addonName: pluginName,
                        streamTitle: (st['title'] ?? title).toString(),
                        desc: (st['description'] ?? 'CloudStream plugin stream')
                            .toString(),
                        url: (st['url'] ?? '').toString(),
                      );
                    }
                  }
                } catch (_) {}
              }
            }

            // 2. JSON/HTTP search + link-extractor endpoints declared in Dart-safe JSON fields
            final searchTmpl = (plugin['searchUrl'] ??
                    plugin['apiSearchUrl'] ??
                    plugin['streamUrl'] ??
                    plugin['streamsUrl'] ??
                    plugin['endpoint'] ??
                    '')
                .toString()
                .trim();
            if (!searchTmpl.startsWith('http') ||
                searchTmpl.toLowerCase().endsWith('.cs3')) {
              continue;
            }
            final reqUrl = _substituteTemplate(
              searchTmpl,
              query: title,
              mediaType: normalizedType,
              imdbId: imdbId,
              season: season,
              episode: episode,
            );
            try {
              final er = await FloxIptvIngestionService.resilientGet(
                reqUrl,
                timeout: const Duration(seconds: 7),
              );
              if (er.statusCode != 200) continue;
              final rawBody = utf8.decode(er.bodyBytes, allowMalformed: true);
              try {
                final jsonOut = jsonDecode(rawBody);
                void inspectNode(dynamic node) {
                  if (node is Map) {
                    final directU = (node['url'] ??
                            node['streamUrl'] ??
                            node['file'] ??
                            node['src'] ??
                            node['link'] ??
                            '')
                        .toString()
                        .trim();
                    if (directU.startsWith('http') &&
                        (directU.contains('.m3u8') ||
                            directU.contains('.mp4') ||
                            directU.contains('.mkv'))) {
                      final h = <String, String>{};
                      if (node['headers'] is Map) {
                        for (final e in (node['headers'] as Map).entries) {
                          h[e.key.toString()] = e.value.toString();
                        }
                      }
                      addCandidate(
                        addonName: pluginName,
                        streamTitle: (node['title'] ??
                                node['label'] ??
                                node['quality'] ??
                                title)
                            .toString(),
                        desc: (node['description'] ??
                                node['server'] ??
                                pluginName)
                            .toString(),
                        url: directU,
                        headers: h,
                      );
                    }
                    for (final v in node.values) {
                      if (v is List || v is Map) inspectNode(v);
                    }
                  } else if (node is List) {
                    for (final v in node.take(15)) {
                      inspectNode(v);
                    }
                  }
                }

                inspectNode(jsonOut);
              } catch (_) {
                // Safe regex extractor fallback over HTTP response text for direct media URLs
                final mediaMatches = RegExp(
                  r'''https?://[^\s"'<>]+?\.(?:m3u8|mp4|mkv)(?:\?[^\s"'<>]*)?''',
                  caseSensitive: false,
                ).allMatches(rawBody);
                for (final m in mediaMatches.take(8)) {
                  final foundUrl = m.group(0) ?? '';
                  addCandidate(
                    addonName: pluginName,
                    streamTitle: title,
                    desc: 'Extracted from $pluginName',
                    url: foundUrl,
                  );
                }
              }
            } catch (_) {}
          }
        } catch (_) {}
      }
    } catch (_) {}

    return out;
  }

  /// Queries all enabled Stremio addons (`manifest.json` `types` / `idPrefixes`),
  /// CloudStream repos, and active Debrid configuration in parallel, sorting
  /// merged stream candidates by resolution and direct-play readiness.
  static Future<List<FloxUnifiedStreamCandidate>> discoverUnifiedMultiSourceStreams({
    required String title,
    required String mediaType,
    String mediaId = '',
    String? imdbId,
    int? season,
    int? episode,
    void Function(List<FloxUnifiedStreamCandidate> partial)? onProgress,
  }) async {
    await FloxProfileStorage.reloadConnectionsAndAddonsOnly();
    final normalizedType =
        mediaType.toLowerCase().contains('series') ? 'series' : 'movie';
    final resolvedImdb = (imdbId != null && imdbId.trim().startsWith('tt'))
        ? imdbId.trim()
        : await resolveImdbId(
            mediaId: mediaId,
            title: title,
            mediaType: normalizedType,
          );
    final streamTargetId = resolvedImdb != null
        ? (normalizedType == 'series'
            ? '$resolvedImdb:${season ?? 1}:${episode ?? 1}'
            : resolvedImdb)
        : null;

    final rdKey = FloxSettingsStore.connectionById('real_debrid').apiKey.trim();
    final tbKey = FloxSettingsStore.connectionById('torbox').apiKey.trim();
    final adKey = FloxSettingsStore.connectionById('alldebrid').apiKey.trim();

    final stremioEndpoints =
        <({String name, String url, String sourceCategory, String badge})>[];
    final subtitleUrls = <String>[];
    final seenUrls = <String>{};

    if (streamTargetId != null) {
      for (final conn in FloxSettingsStore.connections) {
        if (conn.apiKey.trim().isEmpty) continue;
        if (conn.id != 'real_debrid' &&
            conn.id != 'torbox' &&
            conn.id != 'alldebrid') {
          continue;
        }
        final paramName = conn.id == 'real_debrid'
            ? 'realdebrid'
            : (conn.id == 'torbox' ? 'torbox' : 'alldebrid');
        final cat = conn.id == 'real_debrid'
            ? 'RD'
            : (conn.id == 'torbox' ? 'TB' : 'AD');
        final torrentioUrl =
            'https://torrentio.strem.fun/$paramName=${conn.apiKey.trim()}/stream/$normalizedType/$streamTargetId.json';
        if (seenUrls.add(torrentioUrl)) {
          stremioEndpoints.add((
            name: 'Torrentio (${conn.badgeCode})',
            url: torrentioUrl,
            sourceCategory: cat,
            badge: '[${conn.badgeCode}+]',
          ));
        }
      }

      for (final addon in [
        ...AddonsRegistry.sharedStremioAddons,
        ...AddonsRegistry.sharedTorrentEngines,
      ]) {
        if (!addon.isEnabled) continue;
        final rawUrl = addon.needsDebrid
            ? injectDebridTokenIntoAddonUrl(addon.url)
            : FloxExtensionItem.normalizeAddonUrl(addon.url);
        if (!rawUrl.startsWith('http') ||
            rawUrl.endsWith('repo.json') ||
            rawUrl.endsWith('CS.json')) {
          continue;
        }
        final isStremioEndpoint = rawUrl.contains('manifest.json') ||
            AddonsRegistry.sharedStremioAddons.contains(addon);
        if (!isStremioEndpoint) continue;
        if (!addon.providesStreams ||
            !addon.supportsStreamQuery(normalizedType, streamTargetId)) {
          continue;
        }
        final uri = Uri.tryParse(rawUrl);
        if (uri == null) continue;
        var basePath = uri.path;
        if (basePath.endsWith('/manifest.json')) {
          basePath =
              basePath.substring(0, basePath.length - '/manifest.json'.length);
        } else if (basePath.endsWith('/')) {
          basePath = basePath.substring(0, basePath.length - 1);
        }
        final ep = uri
            .replace(path: '$basePath/stream/$normalizedType/$streamTargetId.json')
            .toString();
        final isTorrentOrExt =
            addon.sourceType == AddonSourceFilter.external ||
                AddonsRegistry.sharedTorrentEngines.contains(addon);
        final cat = isTorrentOrExt ? 'Torrent / External' : 'Stremio';
        final badge = addon.sourceType == AddonSourceFilter.external
            ? '[EXTERNAL]'
            : (AddonsRegistry.sharedTorrentEngines.contains(addon)
                ? '[TORRENT]'
                : '[STREMIO]');
        if (seenUrls.add(ep)) {
          stremioEndpoints.add((
            name: addon.name,
            url: ep,
            sourceCategory: cat,
            badge: badge,
          ));
        }
        if (addon.providesSubtitles) {
          subtitleUrls.add(
            uri
                .replace(
                  path:
                      '$basePath/subtitles/$normalizedType/$streamTargetId.json',
                )
                .toString(),
          );
        }
      }
    }

    final results = <FloxUnifiedStreamCandidate>[];
    final seenStreamKeys = <String>{};
    final collectedSubs = <String>[];

    void addAllAndNotify(Iterable<FloxUnifiedStreamCandidate> items) {
      bool changed = false;
      for (final c in items) {
        final k = c.infoHash.isNotEmpty
            ? 'ih:${c.infoHash.toLowerCase()}:${c.fileIdx ?? 0}:${c.providerName}'
            : 'url:${c.url}';
        if (seenStreamKeys.add(k)) {
          results.add(c);
          changed = true;
        }
      }
      if (changed) {
        results.sort((a, b) => b.score.compareTo(a.score));
        onProgress?.call(List<FloxUnifiedStreamCandidate>.from(results));
      }
    }

    final tasks = <Future<void>>[];

    tasks.add(() async {
      final serverItems = await resolvePersonalMediaServerStreams(
        title: title,
        mediaType: normalizedType,
        imdbId: resolvedImdb,
        tmdbId: mediaId,
        season: season,
        episode: episode,
      );
      addAllAndNotify(serverItems);
    }());

    tasks.add(() async {
      final cloudItems = await resolveDebridCloudStreams(
        title: title,
        mediaType: normalizedType,
        season: season,
        episode: episode,
      );
      addAllAndNotify(cloudItems);
    }());

    // Subtitles fetch (when IMDb ID is known)
    if (streamTargetId != null) {
      tasks.add(() async {
        final subEndpoints = <String>[
          ...subtitleUrls.take(2),
          'https://opensubtitles-v3.strem.io/subtitles/$normalizedType/$streamTargetId.json',
        ];
        for (final ep in subEndpoints.take(3)) {
          try {
            final res = await FloxIptvIngestionService.resilientGet(
              ep,
              timeout: const Duration(seconds: 5),
            );
            if (res.statusCode != 200) continue;
            final dec = jsonDecode(
              utf8.decode(res.bodyBytes, allowMalformed: true),
            );
            final subs = (dec is Map ? dec['subtitles'] as List? : null) ??
                const [];
            for (final s in subs.take(8)) {
              if (s is! Map) continue;
              final url = (s['url'] ?? '').toString().trim();
              if (!url.startsWith('http')) continue;
              final lang = (s['lang'] ?? 'sub').toString().trim();
              final entry = '$lang: $url';
              if (!collectedSubs.contains(entry)) collectedSubs.add(entry);
            }
          } catch (_) {}
        }
      }());
    }

    // Parallel Stremio, Torrent & External manifest addons (8s per-provider timeout)
    for (final ep in stremioEndpoints) {
      tasks.add(() async {
        try {
          final res = await FloxIptvIngestionService.resilientGet(
            ep.url,
            timeout: const Duration(seconds: 8),
          );
          if (res.statusCode != 200) return;
          final decoded = jsonDecode(
            utf8.decode(res.bodyBytes, allowMalformed: true),
          );
          final List rawStreams = decoded is Map
              ? ((decoded['streams'] as List?) ?? const [])
              : (decoded is List ? decoded : const []);
          final batch = <FloxUnifiedStreamCandidate>[];
          for (final s in rawStreams) {
            if (s is! Map) continue;
            var directUrl =
                (s['url'] ?? s['externalUrl'] ?? s['streamUrl'] ?? '')
                    .toString()
                    .trim();
            final infoHash = (s['infoHash'] ?? '').toString().trim();
            final fileIdx = s['fileIdx'] is int
                ? s['fileIdx'] as int
                : int.tryParse((s['fileIdx'] ?? '').toString());
            final trackers = (s['sources'] as List?)
                    ?.map((e) => e.toString())
                    .toList() ??
                const <String>[];
            if (directUrl.isEmpty && s['ytId'] != null) {
              directUrl = 'https://www.youtube.com/watch?v=${s['ytId']}';
            }
            if (directUrl.isEmpty && infoHash.isEmpty) continue;

            final rawName = (s['name'] ?? s['provider'] ?? ep.name).toString();
            final rawTitle = (s['title'] ??
                    s['description'] ??
                    s['label'] ??
                    'Direct Stream')
                .toString();
            final extraBadge = (directUrl.isEmpty && infoHash.isNotEmpty)
                ? (rdKey.isNotEmpty
                    ? 'RD RESOLVE'
                    : (tbKey.isNotEmpty
                        ? 'TB RESOLVE'
                        : (adKey.isNotEmpty ? 'AD RESOLVE' : 'TORRENT')))
                : null;
            final headers = <String, String>{};
            bool notWebReady = false;
            final bHints = s['behaviorHints'];
            if (bHints is Map) {
              notWebReady = bHints['notWebReady'] == true;
              final pHeaders = bHints['proxyHeaders'];
              if (pHeaders is Map && pHeaders['request'] is Map) {
                for (final e in (pHeaders['request'] as Map).entries) {
                  final k = e.key.toString().trim();
                  final v = e.value.toString().trim();
                  if (k.isNotEmpty && v.isNotEmpty) headers[k] = v;
                }
              }
            }
            final combined = '$rawName $rawTitle';
            final sizeLabel = extractFileSizeLabel(rawTitle);
            batch.add(
              FloxUnifiedStreamCandidate(
                providerName: ep.name,
                addonName: rawName.replaceAll('\n', ' '),
                title: rawTitle.split('\n').first,
                description: rawTitle,
                url: directUrl.isNotEmpty
                    ? directUrl
                    : 'magnet:?xt=urn:btih:$infoHash',
                infoHash: infoHash,
                fileIdx: fileIdx,
                sources: trackers,
                qualityBadges: [
                  ep.badge,
                  ...extractQualityBadges(combined, extraBadge: extraBadge),
                ],
                fileSizeLabel: sizeLabel,
                sourceCategory: ep.sourceCategory,
                httpHeaders: headers,
                notWebReady: notWebReady,
                score: scoreStreamCandidate(
                  combined,
                  isDirect: directUrl.startsWith('http'),
                  notWebReady: notWebReady,
                ),
              ),
            );
          }
          addAllAndNotify(batch);
        } catch (_) {}
      }());
    }

    // Parallel CloudStream repos (8s per-provider timeout)
    for (final repo in AddonsRegistry.sharedCloudStreamRepos
        .where((r) => r.isEnabled && r.url.startsWith('http'))) {
      tasks.add(() async {
        try {
          final found = await resolveCloudStreamRepoStreams(
            repo: repo,
            title: title,
            mediaType: normalizedType,
            imdbId: resolvedImdb,
            season: season,
            episode: episode,
          ).timeout(const Duration(seconds: 8));
          addAllAndNotify(
            found.map(
              (c) => FloxUnifiedStreamCandidate(
                providerName: c.providerName,
                addonName: c.addonName,
                title: c.title,
                description: c.description,
                url: c.url,
                infoHash: c.infoHash,
                fileIdx: c.fileIdx,
                sources: c.sources,
                qualityBadges: ['[CLOUDSTREAM]', ...c.qualityBadges].toSet().toList(),
                fileSizeLabel: c.fileSizeLabel.isNotEmpty
                    ? c.fileSizeLabel
                    : extractFileSizeLabel(c.description),
                sourceCategory: 'CloudStream',
                httpHeaders: c.httpHeaders,
                notWebReady: c.notWebReady,
                score: c.score,
              ),
            ),
          );
        } catch (_) {}
      }());
    }

    try {
      await Future.wait(tasks).timeout(const Duration(seconds: 10));
    } catch (_) {}

    if (collectedSubs.isNotEmpty && results.isNotEmpty) {
      return results
          .map(
            (c) => FloxUnifiedStreamCandidate(
              providerName: c.providerName,
              addonName: c.addonName,
              title: c.title,
              description: c.description,
              url: c.url,
              infoHash: c.infoHash,
              fileIdx: c.fileIdx,
              sources: c.sources,
              qualityBadges: c.qualityBadges,
              httpHeaders: c.httpHeaders,
              notWebReady: c.notWebReady,
              subtitles: collectedSubs,
              score: c.score,
            ),
          )
          .toList();
    }
    return results;
  }

  /// Displays FLOX's unified glassmorphic TV multi-source stream picker combining
  /// enabled Stremio addons, CloudStream repos, and Real-Debrid / TorBox links.
  static Future<FloxResolvedPlayback?> showUnifiedMultiSourcePicker(
    BuildContext context, {
    required String title,
    required String mediaType,
    String? imdbId,
    int? season,
    int? episode,
  }) async {
    final streamsNotifier = ValueNotifier<List<FloxUnifiedStreamCandidate>>(
      const [],
    );
    final loadingNotifier = ValueNotifier<bool>(true);
    bool disposed = false;

    unawaited(
      discoverUnifiedMultiSourceStreams(
        title: title,
        mediaType: mediaType,
        imdbId: imdbId,
        season: season,
        episode: episode,
        onProgress: (partial) {
          if (!disposed) streamsNotifier.value = partial;
        },
      ).then((finalList) {
        if (!disposed) {
          streamsNotifier.value = finalList;
          loadingNotifier.value = false;
        }
      }).catchError((_) {
        if (!disposed) loadingNotifier.value = false;
      }),
    );

    final picked = await showFloxDialogWithFocusRestore<FloxUnifiedStreamCandidate>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => PopScope(
        canPop: true,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
              Navigator.pop(ctx);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Center(
            child: Material(
              color: Colors.transparent,
              child: FocusTraversalGroup(
                policy: OrderedTraversalPolicy(),
                child: Container(
                  width: 580,
                  constraints: const BoxConstraints(maxHeight: 540),
                  padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
                  decoration: BoxDecoration(
                    color: _surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: _accent.withValues(alpha: 0.45),
                      width: 1.4,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0xD0000000),
                        blurRadius: 34,
                        spreadRadius: 6,
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: _accent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.layers_rounded,
                              color: _accent,
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'More Sources (Addons / Debrid)',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: FloxTypography.sectionHeaderSize,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  '$title • Stremio, CloudStream & Debrid',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.62),
                                    fontSize: FloxTypography.subtitleSize,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          ValueListenableBuilder<bool>(
                            valueListenable: loadingNotifier,
                            builder: (_, loading, _) => loading
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: _accent,
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Flexible(
                        child: ValueListenableBuilder<List<FloxUnifiedStreamCandidate>>(
                          valueListenable: streamsNotifier,
                          builder: (ctx2, list, _) {
                            final isLoading = loadingNotifier.value;
                            if (list.isEmpty) {
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 28),
                                child: Center(
                                  child: isLoading
                                      ? const Text(
                                          'Querying Stremio addons, CloudStream repos & Debrid...',
                                          style: TextStyle(
                                            color: Colors.white70,
                                            fontSize: FloxTypography.bodyTitleSize,
                                          ),
                                        )
                                      : Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Text(
                                              'No addon or CloudStream streams found.',
                                              style: TextStyle(
                                                color: Colors.white70,
                                                fontSize:
                                                    FloxTypography.bodyTitleSize,
                                              ),
                                            ),
                                            const SizedBox(height: 12),
                                            ElevatedButton.icon(
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: _accent,
                                                foregroundColor: _bg,
                                              ),
                                              onPressed: () => Navigator.pop(
                                                ctx,
                                                FloxUnifiedStreamCandidate(
                                                  providerName: 'Debrid Fallback',
                                                  addonName: 'Debrid Discovery',
                                                  title: 'Search Debrid (RD / TB+)',
                                                  description:
                                                      'Choose Real-Debrid or TorBox',
                                                  url: '__debrid_fallback__',
                                                ),
                                              ),
                                              icon: const Icon(Icons.bolt_rounded),
                                              label: const Text(
                                                'Choose Debrid Provider',
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                ),
                              );
                            }
                            return ListView.separated(
                              shrinkWrap: true,
                              itemCount: list.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (_, idx) {
                                final item = list[idx];
                                return _ProviderChoiceRow(
                                  autofocus: idx == 0,
                                  label: item.title,
                                  badgeText:
                                      '${item.providerName} • ${item.qualityBadges.take(2).join(' ')}',
                                  isActive: !item.needsDebridResolution,
                                  onTap: () => Navigator.pop(ctx, item),
                                );
                              },
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    disposed = true;
    streamsNotifier.dispose();
    loadingNotifier.dispose();

    if (picked == null || !context.mounted) return null;
    if (picked.url == '__debrid_fallback__' || picked.needsDebridResolution) {
      final hashOrMagnet = picked.url == '__debrid_fallback__'
          ? null
          : (picked.url.startsWith('magnet:') ? picked.url : picked.infoHash);
      final resolved = await discoverAndResolveDebridStream(
        context,
        title: title,
        mediaType: mediaType,
        imdbId: imdbId,
        season: season,
        episode: episode,
        initialMagnetOrHash: hashOrMagnet,
        initialFileIdx: picked.fileIdx,
      );
      if (resolved == null) return null;
      return FloxResolvedPlayback(
        url: resolved.url,
        providerId: resolved.providerId,
        providerLabel: '${picked.providerName} (${resolved.providerLabel})',
        title: picked.title,
        headers: {...picked.httpHeaders, ...resolved.headers},
        subtitles: picked.subtitles,
      );
    }

    final streamUa =
        FloxIptvIngestionService.buildRequestHeaders()['User-Agent'] ??
            FloxIptvIngestionService.defaultStreamUserAgent;
    return FloxResolvedPlayback(
      url: picked.url,
      providerId: picked.providerName.toLowerCase(),
      providerLabel: picked.providerName,
      title: picked.title,
      headers: {'User-Agent': streamUa, ...picked.httpHeaders},
      subtitles: picked.subtitles,
    );
  }

  static const Duration _communityCacheTtl = Duration(hours: 6);

  static String _communityCacheKey(FloxAddonManageCategory category) =>
      'flox_community_catalog_v1_${category.name}';

  static List<FloxExtensionItem> curatedExternalCommunityAddons() => [
        FloxExtensionItem(
          id: 'ext-aiostreams-elfhosted',
          name: 'AIOStreams | ElfHosted',
          version: 'v2.14.0',
          categoryLabel: 'External Aggregator • Debrid & Usenet',
          badges: ['STREAMS', 'DEBRID'],
          description:
              'All-in-one external aggregator unifying Debrid, Usenet, and codec filters.',
          url: 'https://aiostreams.elfhosted.com/manifest.json',
          sourceType: AddonSourceFilter.external,
          needsDebrid: true,
          resources: ['stream'],
          types: ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'ext-stremthru-elfhosted',
          name: 'StremThru Store | ElfHosted',
          version: 'v0.75.0',
          categoryLabel: 'External Debrid & WebDAV Bridge',
          badges: ['STREAMS', 'CATALOG', 'DEBRID'],
          description:
              'External Debrid cloud & WebDAV media resolver for Real-Debrid & TorBox.',
          url: 'https://stremthru.elfhosted.com/stremio/store/manifest.json',
          sourceType: AddonSourceFilter.external,
          needsDebrid: true,
          resources: ['catalog', 'stream'],
          types: ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'ext-peerflix-rd',
          name: 'Peerflix | Debrid Resolver',
          version: 'v1.1.0',
          categoryLabel: 'External P2P & Debrid Streams',
          badges: ['STREAMS', 'DEBRID'],
          description:
              'External multi-language torrent & cached Debrid resolver.',
          url: 'https://peerflix-addon.onrender.com/manifest.json',
          sourceType: AddonSourceFilter.external,
          needsDebrid: true,
          resources: ['stream'],
          types: ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'ext-mediafusion-external',
          name: 'MediaFusion | External Debrid',
          version: 'v4.3.0',
          categoryLabel: 'External Sports, Regional & 4K Debrid',
          badges: ['STREAMS', 'CATALOG', 'DEBRID'],
          description:
              'External universal sports, regional cinema, and Debrid cache resolver.',
          url: 'https://mediafusion.elfhosted.com/manifest.json',
          sourceType: AddonSourceFilter.external,
          needsDebrid: true,
          resources: ['catalog', 'stream'],
          types: ['movie', 'series', 'tv'],
        ),
        FloxExtensionItem(
          id: 'ext-usenetstreamer',
          name: 'UsenetStreamer | External NZB',
          version: 'v1.2.0',
          categoryLabel: 'External Usenet & TorBox',
          badges: ['STREAMS', 'DEBRID'],
          description:
              'External Usenet/NZB resolver compatible with TorBox Pro & Easynews.',
          url: 'https://usenetstreamer.elfhosted.com/manifest.json',
          sourceType: AddonSourceFilter.external,
          needsDebrid: true,
          resources: ['stream'],
          types: ['movie', 'series'],
        ),
        FloxExtensionItem(
          id: 'ext-nuvio-streams',
          name: 'Nuvio Streams | ElfHosted',
          version: 'v1.0.0',
          categoryLabel: 'External HTTP & HLS Streams',
          badges: ['STREAMS'],
          description:
              'External direct HTTP/HLS stream provider without torrent requirements.',
          url: 'https://nuviostreams.hayd.uk/manifest.json',
          sourceType: AddonSourceFilter.external,
          resources: ['stream'],
          types: ['movie', 'series'],
        ),
      ];

  /// Attaches the user's configured Real-Debrid / TorBox / AllDebrid / Premiumize
  /// token to compatible Debrid Stremio manifest URLs when present.
  static String injectDebridTokenIntoAddonUrl(String rawUrl) {
    final normalized = FloxExtensionItem.normalizeAddonUrl(rawUrl).trim();
    final activeDebrid = FloxSettingsStore.activeDebrid;
    if (activeDebrid == null || activeDebrid.apiKey.trim().isEmpty) {
      return normalized;
    }
    final key = Uri.encodeComponent(activeDebrid.apiKey.trim());
    final paramName = switch (activeDebrid.id) {
      'real_debrid' => 'realdebrid',
      'torbox' => 'torbox',
      'alldebrid' => 'alldebrid',
      _ => 'premiumize',
    };
    final lower = normalized.toLowerCase();
    if (lower.contains('torrentio.strem.fun/manifest.json')) {
      return normalized.replaceFirst(
        '/manifest.json',
        '/$paramName=$key/manifest.json',
      );
    }
    if (lower.contains('knightcrawler.elfhosted.com/manifest.json')) {
      return normalized.replaceFirst(
        '/manifest.json',
        '/$paramName=$key/manifest.json',
      );
    }
    return normalized;
  }

  static List<FloxExtensionItem> _targetListForCategory(
    FloxAddonManageCategory category,
  ) {
    return switch (category) {
      FloxAddonManageCategory.stremioAddons => AddonsRegistry.sharedStremioAddons,
      FloxAddonManageCategory.external => AddonsRegistry.sharedStremioAddons,
      FloxAddonManageCategory.cloudStreamRepos =>
        AddonsRegistry.sharedCloudStreamRepos,
      FloxAddonManageCategory.torrent => AddonsRegistry.sharedTorrentEngines,
    };
  }

  static String _canonicalAddonUrlKey(String url) {
    var clean = FloxExtensionItem.normalizeAddonUrl(url).trim().toLowerCase();
    while (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    return clean;
  }

  static void _mergeDiscoveredIntoRegistry(
    FloxAddonManageCategory category,
    List<FloxExtensionItem> items,
  ) {
    final target = _targetListForCategory(category);
    final existingUrls = target.map((e) => _canonicalAddonUrlKey(e.url)).toSet();
    final existingIds = target.map((e) => e.id.toLowerCase()).toSet();

    for (final item in items) {
      final key = _canonicalAddonUrlKey(item.url);
      if (key.isEmpty) continue;
      if (existingUrls.contains(key)) {
        final idx = target.indexWhere((e) => _canonicalAddonUrlKey(e.url) == key);
        if (idx >= 0) {
          final current = target[idx];
          if (item.version.isNotEmpty && current.version != item.version) {
            current.version = item.version;
          }
          if (item.description.isNotEmpty && current.description.isEmpty) {
            current.description = item.description;
          }
          if (current.resources.isEmpty && item.resources.isNotEmpty) {
            current.resources = List<String>.from(item.resources);
          }
          if (current.types.isEmpty && item.types.isNotEmpty) {
            current.types = List<String>.from(item.types);
          }
        }
        continue;
      }
      if (existingIds.contains(item.id.toLowerCase())) continue;
      target.add(item);
      existingUrls.add(key);
      existingIds.add(item.id.toLowerCase());
    }
    AddonsRegistry.notifyChanged();
  }

  /// Auto-fetches and locally caches live community catalogs for [category].
  /// Returns curated/cached items immediately when offline or unreachable.
  static Future<List<FloxExtensionItem>> fetchCommunityCatalogForCategory(
    FloxAddonManageCategory category, {
    bool forceRefresh = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final cacheKey = _communityCacheKey(category);
    final tsKey = '${cacheKey}_ts';

    if (!forceRefresh) {
      final cachedRaw = prefs.getString(cacheKey);
      final cachedTs = prefs.getInt(tsKey) ?? 0;
      final age = DateTime.now().millisecondsSinceEpoch - cachedTs;
      if (cachedRaw != null &&
          cachedRaw.isNotEmpty &&
          age < _communityCacheTtl.inMilliseconds) {
        try {
          final decoded = jsonDecode(cachedRaw);
          if (decoded is List) {
            final parsed = decoded
                .whereType<Map>()
                .map(
                  (e) => FloxExtensionItem.fromJson(
                    Map<String, dynamic>.from(e),
                  ),
                )
                .toList();
            if (parsed.isNotEmpty) {
              _mergeDiscoveredIntoRegistry(category, parsed);
              return parsed;
            }
          }
        } catch (_) {}
      }
    }

    final discovered = <FloxExtensionItem>[];
    final seenUrls = <String>{};

    void addCandidate(FloxExtensionItem item) {
      final key = _canonicalAddonUrlKey(item.url);
      if (key.isEmpty || !seenUrls.add(key)) return;
      discovered.add(item);
    }

    if (category == FloxAddonManageCategory.stremioAddons) {
      for (final def in AddonsRegistry.defaultStremioAddons()) {
        addCandidate(def);
      }
      final catalogEndpoints = <String>[
        'https://raw.githubusercontent.com/Stremio-Community/stremio-addons-list/main/catalog.json',
        'https://stremio-addons.net/api/addon_catalog',
      ];
      for (final endpoint in catalogEndpoints) {
        try {
          final res = await FloxIptvIngestionService.resilientGet(
            endpoint,
            timeout: const Duration(seconds: 7),
          );
          if (res.statusCode != 200) continue;
          final decoded = jsonDecode(
            utf8.decode(res.bodyBytes, allowMalformed: true),
          );
          final list = decoded is List
              ? decoded
              : (decoded is Map
                  ? ((decoded['addons'] ?? decoded['data'] ?? decoded['items'])
                          as List? ??
                      const [])
                  : const []);
          for (final raw in list) {
            if (raw is! Map) continue;
            final rawMap = Map<String, dynamic>.from(raw);
            final manifest = rawMap['manifest'] is Map
                ? Map<String, dynamic>.from(rawMap['manifest'] as Map)
                : rawMap;
            final transportUrl = FloxExtensionItem.normalizeAddonUrl(
              (rawMap['transportUrl'] ??
                      rawMap['manifestUrl'] ??
                      rawMap['url'] ??
                      '')
                  .toString(),
            );
            if (!transportUrl.startsWith('http')) continue;
            final meta = FloxExtensionItem.parseStremioManifestMetadata(
              manifest,
              fallbackId: 'stremio_${transportUrl.hashCode.abs()}',
              fallbackName: 'Community Stremio Addon',
              fallbackDescription: 'Community Stremio addon ($transportUrl)',
            );
            final lowerDesc = meta.description.toLowerCase();
            final needsDebrid = lowerDesc.contains('debrid') ||
                lowerDesc.contains('torrent') ||
                meta.badges.contains('STREAMS');
            addCandidate(
              FloxExtensionItem(
                id: meta.id,
                name: meta.name,
                version: meta.version,
                categoryLabel: meta.types.isNotEmpty
                    ? meta.types.take(3).map((t) => t.toUpperCase()).join(' • ')
                    : 'Stremio Community',
                badges: meta.badges,
                description: meta.description,
                url: transportUrl,
                sourceType: AddonSourceFilter.community,
                needsDebrid: needsDebrid,
                resources: meta.resources,
                types: meta.types,
                idPrefixes: meta.idPrefixes,
                isInstalled: false,
                isEnabled: false,
              ),
            );
          }
          if (discovered.length > AddonsRegistry.defaultStremioAddons().length) {
            break;
          }
        } catch (_) {}
      }
    } else if (category == FloxAddonManageCategory.cloudStreamRepos) {
      for (final def in AddonsRegistry.defaultCloudStreamRepos()) {
        addCandidate(def);
      }
      const repoEndpoints = <String>[
        'https://raw.githubusercontent.com/recloudstream/cs-repos/master/repos-db.json',
      ];
      for (final endpoint in repoEndpoints) {
        try {
          final res = await FloxIptvIngestionService.resilientGet(
            endpoint,
            timeout: const Duration(seconds: 7),
          );
          if (res.statusCode != 200) continue;
          final decoded = jsonDecode(
            utf8.decode(res.bodyBytes, allowMalformed: true),
          );
          if (decoded is List) {
            for (final entry in decoded) {
              final repoUrl = entry is String
                  ? entry.trim()
                  : (entry is Map ? (entry['url'] ?? '').toString().trim() : '');
              if (!repoUrl.startsWith('http')) continue;
              final parsed = Uri.tryParse(repoUrl);
              final segs = parsed?.pathSegments ?? const <String>[];
              final label = segs.length >= 2
                  ? '${segs[0]} / ${segs[1]}'
                  : (parsed?.host ?? 'CloudStream Repo');
              final nameFromMap = entry is Map
                  ? (entry['name'] ?? '').toString().trim()
                  : '';
              final descFromMap = entry is Map
                  ? (entry['description'] ?? '').toString().trim()
                  : '';
              addCandidate(
                FloxExtensionItem(
                  id: 'cs_${repoUrl.hashCode.abs()}',
                  name: nameFromMap.isNotEmpty ? nameFromMap : label,
                  version: 'v1.0.0',
                  categoryLabel: 'CloudStream Community Repo',
                  badges: const ['CATALOG', 'STREAMS'],
                  description: descFromMap.isNotEmpty
                      ? descFromMap
                      : 'CloudStream repository directory ($repoUrl)',
                  url: repoUrl,
                  sourceType: AddonSourceFilter.community,
                  resources: const ['catalog', 'stream'],
                  types: const ['movie', 'series'],
                  isInstalled: false,
                  isEnabled: false,
                ),
              );
            }
          }
        } catch (_) {}
      }
    } else if (category == FloxAddonManageCategory.torrent) {
      for (final def in AddonsRegistry.defaultTorrentEngines()) {
        addCandidate(def);
      }
      // Refresh live manifest metadata for torrent Stremio endpoints in parallel.
      await Future.wait(
        discovered
            .where((e) => e.url.contains('manifest.json'))
            .map((engine) async {
          try {
            final res = await FloxIptvIngestionService.resilientGet(
              engine.url,
              timeout: const Duration(seconds: 5),
            );
            if (res.statusCode != 200) return;
            final dec = jsonDecode(
              utf8.decode(res.bodyBytes, allowMalformed: true),
            );
            if (dec is Map<String, dynamic>) {
              final meta = FloxExtensionItem.parseStremioManifestMetadata(
                dec,
                fallbackId: engine.id,
                fallbackName: engine.name,
                fallbackVersion: engine.version,
                fallbackDescription: engine.description,
              );
              engine.version = meta.version;
              if (meta.description.isNotEmpty) {
                engine.description = meta.description;
              }
              engine.resources = meta.resources;
              engine.types = meta.types;
              engine.idPrefixes = meta.idPrefixes;
            }
          } catch (_) {}
        }),
      );
    } else {
      for (final ext in curatedExternalCommunityAddons()) {
        addCandidate(ext);
      }
      await Future.wait(
        discovered
            .where((e) => e.url.contains('manifest.json'))
            .map((ext) async {
          try {
            final res = await FloxIptvIngestionService.resilientGet(
              ext.url,
              timeout: const Duration(seconds: 5),
            );
            if (res.statusCode != 200) return;
            final dec = jsonDecode(
              utf8.decode(res.bodyBytes, allowMalformed: true),
            );
            if (dec is Map<String, dynamic>) {
              final meta = FloxExtensionItem.parseStremioManifestMetadata(
                dec,
                fallbackId: ext.id,
                fallbackName: ext.name,
                fallbackVersion: ext.version,
                fallbackDescription: ext.description,
              );
              ext.version = meta.version;
              if (meta.description.isNotEmpty) {
                ext.description = meta.description;
              }
              ext.resources = meta.resources;
              ext.types = meta.types;
              ext.idPrefixes = meta.idPrefixes;
            }
          } catch (_) {}
        }),
      );
    }

    _mergeDiscoveredIntoRegistry(category, discovered);
    try {
      await prefs.setString(
        cacheKey,
        jsonEncode(discovered.map((e) => e.toJson()).toList()),
      );
      await prefs.setInt(tsKey, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}

    return discovered;
  }

  /// Fetches live manifest/repo metadata for [item], auto-attaches active Debrid
  /// credentials when compatible, marks it installed+enabled, and persists it.
  static Future<FloxExtensionItem> installAddonWithManifestFetch(
    FloxExtensionItem item, {
    FloxAddonManageCategory? category,
    bool saveImmediately = true,
  }) async {
    final normalizedUrl = item.needsDebrid
        ? injectDebridTokenIntoAddonUrl(item.url)
        : FloxExtensionItem.normalizeAddonUrl(item.url);

    String nextVersion = item.version;
    String nextDesc = item.description;
    List<String> nextBadges = List<String>.from(item.badges);
    List<String> nextResources = List<String>.from(item.resources);
    List<String> nextTypes = List<String>.from(item.types);
    List<String> nextPrefixes = List<String>.from(item.idPrefixes);
    List<String> nextPlugins = List<String>.from(item.pluginNames);

    if (normalizedUrl.startsWith('http')) {
      final lower = normalizedUrl.toLowerCase();
      if (lower.endsWith('repo.json') || lower.endsWith('cs.json')) {
        try {
          final plugins =
              await FloxQrImportService.fetchCloudStreamPluginsFromRepo(
            normalizedUrl,
          ).timeout(const Duration(seconds: 7));
          if (plugins.isNotEmpty) {
            nextPlugins = plugins;
            if (nextDesc.trim().isEmpty ||
                nextDesc.contains('CloudStream repository directory')) {
              nextDesc =
                  '${plugins.length} plugins: ${plugins.take(4).join(', ')}';
            }
          }
        } catch (_) {}
      } else if (lower.contains('manifest.json')) {
        try {
          final res = await FloxIptvIngestionService.resilientGet(
            normalizedUrl,
            timeout: const Duration(seconds: 7),
          );
          if (res.statusCode == 200) {
            final decoded = jsonDecode(
              utf8.decode(res.bodyBytes, allowMalformed: true),
            );
            if (decoded is Map<String, dynamic>) {
              final meta = FloxExtensionItem.parseStremioManifestMetadata(
                decoded,
                fallbackId: item.id,
                fallbackName: item.name,
                fallbackVersion: item.version,
                fallbackDescription: item.description,
              );
              nextVersion = meta.version;
              if (meta.description.isNotEmpty) nextDesc = meta.description;
              if (meta.badges.isNotEmpty) nextBadges = meta.badges;
              if (meta.resources.isNotEmpty) nextResources = meta.resources;
              if (meta.types.isNotEmpty) nextTypes = meta.types;
              if (meta.idPrefixes.isNotEmpty) nextPrefixes = meta.idPrefixes;
            }
          }
        } catch (_) {}
      }
    }

    final updated = FloxExtensionItem(
      id: item.id,
      name: item.name,
      version: nextVersion,
      categoryLabel: item.categoryLabel,
      badges: nextBadges,
      description: nextDesc,
      url: normalizedUrl,
      sourceType: category == FloxAddonManageCategory.external
          ? AddonSourceFilter.external
          : item.sourceType,
      needsDebrid: item.needsDebrid,
      isInstalled: true,
      isEnabled: true,
      pluginNames: nextPlugins,
      resources: nextResources,
      types: nextTypes,
      idPrefixes: nextPrefixes,
    );

    final targetList = category != null
        ? _targetListForCategory(category)
        : (AddonsRegistry.sharedCloudStreamRepos.contains(item)
            ? AddonsRegistry.sharedCloudStreamRepos
            : (AddonsRegistry.sharedTorrentEngines.contains(item)
                ? AddonsRegistry.sharedTorrentEngines
                : AddonsRegistry.sharedStremioAddons));
    final idx = targetList.indexWhere(
      (e) =>
          identical(e, item) ||
          e.id == item.id ||
          _canonicalAddonUrlKey(e.url) == _canonicalAddonUrlKey(item.url),
    );
    if (idx >= 0) {
      targetList[idx] = updated;
    } else {
      targetList.add(updated);
    }

    AddonsRegistry.notifyChanged();
    if (saveImmediately) {
      await FloxProfileStorage.saveAddons();
    }
    return updated;
  }

  /// Installs and enables all [items] in parallel chunks while reporting progress.
  static Future<int> batchInstallAddons(
    List<FloxExtensionItem> items, {
    FloxAddonManageCategory? category,
    void Function(int completed, int total)? onProgress,
  }) async {
    if (items.isEmpty) return 0;
    final total = items.length;
    int completed = 0;
    const chunkSize = 5;
    for (int i = 0; i < items.length; i += chunkSize) {
      final chunk = items.sublist(
        i,
        (i + chunkSize) > items.length ? items.length : (i + chunkSize),
      );
      await Future.wait(
        chunk.map((item) async {
          try {
            await installAddonWithManifestFetch(
              item,
              category: category,
              saveImmediately: false,
            );
          } catch (_) {
            item.isInstalled = true;
            item.isEnabled = true;
          } finally {
            completed++;
            onProgress?.call(completed, total);
          }
        }),
      );
    }
    await FloxProfileStorage.saveAddons();
    AddonsRegistry.notifyChanged();
    return completed;
  }

  /// Exports all installed & configured addons cleanly as formatted JSON.
  static String exportAddonsBackupJson() {
    final payload = {
      'app': 'FLOX',
      'schemaVersion': 2,
      'exportedAt': DateTime.now().toIso8601String(),
      'metaCoreProvider': FloxExtendedSettingsStore.metaCoreProvider,
      'stremioAddons': AddonsRegistry.sharedStremioAddons
          .where((a) => a.isInstalled || a.sourceType == AddonSourceFilter.external)
          .map((a) => a.toJson())
          .toList(),
      'torrentEngines': AddonsRegistry.sharedTorrentEngines
          .where((a) => a.isInstalled)
          .map((a) => a.toJson())
          .toList(),
      'cloudStreamRepos': AddonsRegistry.sharedCloudStreamRepos
          .where((a) => a.isInstalled)
          .map((a) => a.toJson())
          .toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Imports addons from a FLOX JSON backup (or raw Stremio catalog/array) and saves them.
  static Future<int> importAddonsBackupJson(String rawJson) async {
    final decoded = jsonDecode(rawJson.trim());
    int imported = 0;

    void mergeItems(
      List<FloxExtensionItem> target,
      List<dynamic> list, {
      AddonSourceFilter? overrideSource,
    }) {
      final seenUrls = target.map((e) => _canonicalAddonUrlKey(e.url)).toSet();
      final seenIds = target.map((e) => e.id.toLowerCase()).toSet();
      for (final raw in list) {
        if (raw is! Map) continue;
        final map = Map<String, dynamic>.from(raw);
        final item = map.containsKey('manifest') || map.containsKey('transportUrl')
            ? () {
                final manifest = map['manifest'] is Map
                    ? Map<String, dynamic>.from(map['manifest'] as Map)
                    : map;
                final transportUrl = FloxExtensionItem.normalizeAddonUrl(
                  (map['transportUrl'] ?? map['url'] ?? '').toString(),
                );
                final meta = FloxExtensionItem.parseStremioManifestMetadata(
                  manifest,
                  fallbackId: 'imp_${transportUrl.hashCode.abs()}',
                  fallbackName: 'Imported Addon',
                );
                return FloxExtensionItem(
                  id: meta.id,
                  name: meta.name,
                  version: meta.version,
                  categoryLabel: 'Imported',
                  badges: meta.badges,
                  description: meta.description,
                  url: transportUrl,
                  sourceType: overrideSource ?? AddonSourceFilter.external,
                  needsDebrid: meta.badges.contains('STREAMS'),
                  isInstalled: true,
                  isEnabled: true,
                  resources: meta.resources,
                  types: meta.types,
                  idPrefixes: meta.idPrefixes,
                );
              }()
            : FloxExtensionItem.fromJson(map);

        item.isInstalled = true;
        final urlKey = _canonicalAddonUrlKey(item.url);
        if (urlKey.isEmpty) continue;
        final existingIdx = target.indexWhere(
          (e) =>
              _canonicalAddonUrlKey(e.url) == urlKey ||
              (item.id.isNotEmpty && seenIds.contains(item.id.toLowerCase()) && e.id == item.id),
        );
        if (existingIdx >= 0) {
          target[existingIdx].isInstalled = true;
          target[existingIdx].isEnabled = item.isEnabled;
          imported++;
        } else if (seenUrls.add(urlKey)) {
          target.add(item);
          seenIds.add(item.id.toLowerCase());
          imported++;
        }
      }
    }

    if (decoded is Map) {
      final metaProv = (decoded['metaCoreProvider'] ?? '').toString().trim();
      if (metaProv.isNotEmpty) {
        FloxExtendedSettingsStore.metaCoreProvider = metaProv;
        await FloxProfileStorage.saveExtendedSettings();
      }
      if (decoded['stremioAddons'] is List) {
        mergeItems(
          AddonsRegistry.sharedStremioAddons,
          decoded['stremioAddons'] as List,
        );
      }
      if (decoded['torrentEngines'] is List) {
        mergeItems(
          AddonsRegistry.sharedTorrentEngines,
          decoded['torrentEngines'] as List,
        );
      }
      if (decoded['cloudStreamRepos'] is List) {
        mergeItems(
          AddonsRegistry.sharedCloudStreamRepos,
          decoded['cloudStreamRepos'] as List,
        );
      }
      if (decoded['addons'] is List) {
        mergeItems(
          AddonsRegistry.sharedStremioAddons,
          decoded['addons'] as List,
          overrideSource: AddonSourceFilter.community,
        );
      }
    } else if (decoded is List) {
      mergeItems(
        AddonsRegistry.sharedStremioAddons,
        decoded,
        overrideSource: AddonSourceFilter.community,
      );
    }

    if (imported > 0) {
      AddonsRegistry.notifyChanged();
      await FloxProfileStorage.saveAddons();
    }
    return imported;
  }
}

enum FloxAddonManageCategory {
  stremioAddons,
  cloudStreamRepos,
  torrent,
  external,
}

class _ProviderChoiceRow extends StatelessWidget {
  final FocusNode? focusNode;
  final bool autofocus;
  final String label;
  final String badgeText;
  final bool isActive;
  final VoidCallback onTap;

  const _ProviderChoiceRow({
    this.focusNode,
    required this.autofocus,
    required this.label,
    required this.badgeText,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: focusNode,
      autofocus: autofocus,
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      builder: (_, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          color: focused
              ? FloxPlaybackProviderService._focusFill
              : const Color(0xFF1A2030),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: focused
                ? FloxPlaybackProviderService._accent
                : Colors.white12,
            width: focused ? 2.0 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.bodyTitleSize,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: isActive
                    ? const Color(0xFF34D399).withValues(alpha: 0.14)
                    : Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                badgeText,
                style: TextStyle(
                  color: isActive ? const Color(0xFF34D399) : Colors.white54,
                  fontSize: FloxTypography.badgeSize,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: focused
                  ? FloxPlaybackProviderService._accent
                  : Colors.white54,
            ),
          ],
        ),
      ),
    );
  }
}
