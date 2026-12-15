import 'dart:convert';
import 'package:http/http.dart' as http;
import '../addons_screen.dart';
import '../flox_media_engine.dart';
import '../iptv_ingestion.dart';
import '../playback_provider_service.dart';
import '../settings_screen.dart';

class FloxSubtitleCue {
  final Duration start;
  final Duration end;
  final List<String> lines;

  const FloxSubtitleCue({
    required this.start,
    required this.end,
    required this.lines,
  });

  String get text => lines.join('\n');
}

class FloxExternalSubtitleOption {
  final String id;
  final String label;
  final String language;
  final String url;
  final String source;
  final bool isEnglish;
  final bool isAiGenerated;
  final String? rawContent;

  const FloxExternalSubtitleOption({
    required this.id,
    required this.label,
    required this.language,
    required this.url,
    required this.source,
    required this.isEnglish,
    this.isAiGenerated = false,
    this.rawContent,
  });
}

class FloxSubtitleCueParser {
  FloxSubtitleCueParser._();

  static final RegExp _timeRangeRegex = RegExp(
    r'(\d{1,2}:)?(\d{2}):(\d{2})[,.](\d{1,3})\s*-->\s*(\d{1,2}:)?(\d{2}):(\d{2})[,.](\d{1,3})',
  );

  static Duration? _parseTimestampGroup(
    String? hoursGroup,
    String minsGroup,
    String secsGroup,
    String millisGroup,
  ) {
    final hours = hoursGroup != null && hoursGroup.isNotEmpty
        ? int.tryParse(hoursGroup.replaceAll(':', '')) ?? 0
        : 0;
    final mins = int.tryParse(minsGroup) ?? 0;
    final secs = int.tryParse(secsGroup) ?? 0;
    final paddedMs = millisGroup.padRight(3, '0').substring(0, 3);
    final millis = int.tryParse(paddedMs) ?? 0;
    return Duration(
      hours: hours,
      minutes: mins,
      seconds: secs,
      milliseconds: millis,
    );
  }

  static String _cleanCueLine(String raw) {
    return sanitizeFloxDisplayText(raw)
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll(RegExp(r'\{\\[^}]*\}'), '')
        .trim();
  }

  static List<FloxSubtitleCue> parseSrtOrVtt(String raw) {
    if (raw.trim().isEmpty) return const [];
    final normalized = raw
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceFirst('\uFEFF', '');
    final blocks = normalized.split(RegExp(r'\n\s*\n'));
    final cues = <FloxSubtitleCue>[];

    for (final block in blocks) {
      final rawLines = block.split('\n');
      if (rawLines.isEmpty) continue;
      final firstTrim = rawLines.first.trim();
      if (firstTrim.startsWith('WEBVTT') ||
          firstTrim.startsWith('NOTE') ||
          firstTrim.startsWith('STYLE') ||
          firstTrim.startsWith('REGION')) {
        continue;
      }

      int timeLineIdx = -1;
      RegExpMatch? match;
      for (int i = 0; i < rawLines.length; i++) {
        final m = _timeRangeRegex.firstMatch(rawLines[i]);
        if (m != null) {
          timeLineIdx = i;
          match = m;
          break;
        }
      }
      if (timeLineIdx < 0 || match == null) continue;

      final start = _parseTimestampGroup(
        match.group(1),
        match.group(2)!,
        match.group(3)!,
        match.group(4)!,
      );
      final end = _parseTimestampGroup(
        match.group(5),
        match.group(6)!,
        match.group(7)!,
        match.group(8)!,
      );
      if (start == null || end == null) continue;

      final textLines = <String>[];
      for (int i = timeLineIdx + 1; i < rawLines.length; i++) {
        final cleaned = _cleanCueLine(rawLines[i]);
        if (cleaned.isNotEmpty) textLines.add(cleaned);
      }
      if (textLines.isEmpty) continue;

      cues.add(FloxSubtitleCue(start: start, end: end, lines: textLines));
    }

    cues.sort((a, b) => a.start.compareTo(b.start));
    return cues;
  }

  static String formatTimestampVtt(Duration d) {
    final totalMs = d.inMilliseconds < 0 ? 0 : d.inMilliseconds;
    final hours = totalMs ~/ 3600000;
    final mins = (totalMs % 3600000) ~/ 60000;
    final secs = (totalMs % 60000) ~/ 1000;
    final ms = totalMs % 1000;
    return '${hours.toString().padLeft(2, '0')}:'
        '${mins.toString().padLeft(2, '0')}:'
        '${secs.toString().padLeft(2, '0')}.'
        '${ms.toString().padLeft(3, '0')}';
  }

  static String formatAsVtt(List<FloxSubtitleCue> cues) {
    final buf = StringBuffer('WEBVTT\n\n');
    for (int i = 0; i < cues.length; i++) {
      final c = cues[i];
      buf.writeln(
        '${formatTimestampVtt(c.start)} --> ${formatTimestampVtt(c.end)}',
      );
      for (final line in c.lines) {
        buf.writeln(line);
      }
      buf.writeln();
    }
    return buf.toString();
  }

  static List<String> activeLinesAt(
    List<FloxSubtitleCue> cues,
    Duration position,
  ) {
    if (cues.isEmpty) return const [];
    final out = <String>[];
    for (final c in cues) {
      if (c.start <= position && position <= c.end) {
        out.addAll(c.lines);
      } else if (c.start > position) {
        break;
      }
    }
    return out;
  }
}

/// Pure helpers + OpenSubtitles + Gemini AI subtitle lookup used by
/// [FloxPlayerService] and [FloxPlayerScreen].
class FloxSubtitleAutoSelect {
  FloxSubtitleAutoSelect._();

  static const List<String> _englishTokens = ['eng', 'en', 'english'];

  static bool isEnglishLanguage(String language, String label) {
    final lang = language.trim().toLowerCase();
    final lab = label.trim().toLowerCase();
    if (lang.isNotEmpty) {
      if (_englishTokens.contains(lang) ||
          lang.startsWith('en-') ||
          lang.startsWith('en_') ||
          lang.startsWith('eng-')) {
        return true;
      }
    }
    return lab.contains('english') ||
        RegExp(r'(^|[\s\[\(\-_.])eng?($|[\s\]\)\-_.])').hasMatch(lab);
  }

  /// Returns the English audio track to use when more than one audio track
  /// exists, or `null` if nothing needs to change.
  static FloxAudioTrack? pickEnglishAudio(List<FloxAudioTrack> tracks) {
    if (tracks.length < 2) return null;
    final english = tracks
        .where((t) => isEnglishLanguage(t.language, t.label))
        .toList(growable: false);
    if (english.isEmpty) return null;
    if (english.any((t) => t.selected)) return null; // already on English
    // Prefer the highest channel count (5.1 over stereo commentary mixes).
    english.sort((a, b) => b.channelCount.compareTo(a.channelCount));
    return english.first;
  }

  static bool _isForcedOrSdh(FloxSubtitleTrack t) {
    final s = '${t.label} ${t.id}'.toLowerCase();
    return s.contains('forced') ||
        s.contains('sdh') ||
        s.contains('commentary') ||
        s.contains('hearing');
  }

  /// Best embedded English subtitle (full dialogue preferred over forced/SDH).
  static FloxSubtitleTrack? pickEnglishSubtitle(List<FloxSubtitleTrack> tracks) {
    final english = tracks
        .where((t) => isEnglishLanguage(t.language, t.label))
        .toList(growable: false);
    if (english.isEmpty) return null;
    for (final t in english) {
      if (!_isForcedOrSdh(t)) return t;
    }
    return english.first;
  }

  static bool hasEnglishSubtitle(List<FloxSubtitleTrack> tracks) =>
      tracks.any((t) => isEnglishLanguage(t.language, t.label));

  /// Parses a Stremio `/subtitles/...json` payload to a ranked English URL.
  static String? parseBestEnglishSubtitleUrl(Map<String, dynamic> decoded) {
    final subs = decoded['subtitles'];
    if (subs is! List) return null;
    for (final s in subs) {
      if (s is! Map) continue;
      final url = (s['url'] ?? '').toString().trim();
      if (!url.startsWith('http')) continue;
      final lang = (s['lang'] ?? '').toString().toLowerCase().trim();
      final isEn = lang == 'en' ||
          lang == 'eng' ||
          lang == 'english' ||
          lang.startsWith('en-');
      if (isEn) return url;
    }
    return null;
  }

  static String subtitleTargetId({
    required String imdbId,
    required bool isSeries,
    int season = 0,
    int episode = 0,
  }) {
    if (!isSeries) return imdbId;
    final s = season > 0 ? season : 1;
    final e = episode > 0 ? episode : 1;
    return '$imdbId:$s:$e';
  }

  static String mimeForUrl(String url) {
    final clean = url.toLowerCase().split('?').first;
    if (clean.endsWith('.vtt')) return 'text/vtt';
    if (clean.endsWith('.ass') || clean.endsWith('.ssa')) return 'text/x-ssa';
    return 'application/x-subrip';
  }

  static String formatLanguageDisplay(String rawLang) {
    final l = rawLang.trim().toLowerCase();
    return switch (l) {
      'en' || 'eng' || 'english' => 'English',
      'es' || 'spa' || 'spanish' => 'Spanish',
      'fr' || 'fra' || 'fre' || 'french' => 'French',
      'de' || 'deu' || 'ger' || 'german' => 'German',
      'it' || 'ita' || 'italian' => 'Italian',
      'pt' || 'por' || 'portuguese' => 'Portuguese',
      'pt-br' || 'pob' => 'Portuguese (BR)',
      'hi' || 'hin' || 'hindi' => 'Hindi',
      'ja' || 'jpn' || 'japanese' => 'Japanese',
      'ko' || 'kor' || 'korean' => 'Korean',
      'ar' || 'ara' || 'arabic' => 'Arabic',
      'ru' || 'rus' || 'russian' => 'Russian',
      'zh' || 'chi' || 'zho' || 'chinese' => 'Chinese',
      'tr' || 'tur' || 'turkish' => 'Turkish',
      'nl' || 'nld' || 'dut' || 'dutch' => 'Dutch',
      'pl' || 'pol' || 'polish' => 'Polish',
      _ => rawLang.trim().isNotEmpty
          ? rawLang.trim()[0].toUpperCase() + rawLang.trim().substring(1)
          : 'Subtitle',
    };
  }

  /// Resolves an IMDb ID (`ttXXXXXXX`) from TMDB `external_ids` if [imdbId]
  /// is missing or not in `tt...` format.
  static Future<String> resolveImdbIdIfNeeded({
    required String imdbId,
    String tmdbId = '',
    required bool isSeries,
    http.Client? client,
  }) async {
    final cleanImdb = imdbId.trim();
    if (RegExp(r'^tt\d+$').hasMatch(cleanImdb)) return cleanImdb;

    var cleanTmdb = tmdbId.trim();
    if (cleanTmdb.startsWith('tmdb:')) {
      cleanTmdb = cleanTmdb.substring(5).trim();
    } else if (cleanTmdb.contains(':')) {
      cleanTmdb = cleanTmdb.split(':').first.trim();
    }
    if (!RegExp(r'^\d+$').hasMatch(cleanTmdb)) return '';

    final tmdbKey = FloxSettingsStore.tmdbApiKey.trim();
    if (tmdbKey.isEmpty) return '';

    final mediaSeg = isSeries ? 'tv' : 'movie';
    final isV4 = tmdbKey.startsWith('eyJ');
    final uri = Uri.parse(
      isV4
          ? 'https://api.themoviedb.org/3/$mediaSeg/$cleanTmdb/external_ids'
          : 'https://api.themoviedb.org/3/$mediaSeg/$cleanTmdb/external_ids?api_key=$tmdbKey',
    );
    try {
      final headers = <String, String>{
        'Accept': 'application/json',
        if (isV4) 'Authorization': 'Bearer $tmdbKey',
      };
      final res = client != null
          ? await client
              .get(uri, headers: headers)
              .timeout(const Duration(seconds: 6))
          : await FloxIptvIngestionService.resilientGet(
              uri.toString(),
              extraHeaders: headers,
              retryOnAuthFailure: false,
              timeout: const Duration(seconds: 6),
            );
      if (res.statusCode != 200) return '';
      final dec = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      if (dec is Map) {
        final resolved = (dec['imdb_id'] ?? '').toString().trim();
        if (RegExp(r'^tt\d+$').hasMatch(resolved)) return resolved;
      }
    } catch (_) {}
    return '';
  }

  /// Queries OpenSubtitles (`opensubtitles-v3.strem.io` + installed Stremio
  /// subtitle addons) and returns all discovered external tracks ranked with
  /// English first.
  static Future<List<FloxExternalSubtitleOption>> fetchExternalSubtitles({
    required String imdbId,
    String tmdbId = '',
    required bool isSeries,
    int season = 0,
    int episode = 0,
    http.Client? client,
  }) async {
    final resolvedImdb = await resolveImdbIdIfNeeded(
      imdbId: imdbId,
      tmdbId: tmdbId,
      isSeries: isSeries,
      client: client,
    );
    if (!RegExp(r'^tt\d+$').hasMatch(resolvedImdb)) return const [];

    final type = isSeries ? 'series' : 'movie';
    final targetId = subtitleTargetId(
      imdbId: resolvedImdb,
      isSeries: isSeries,
      season: season,
      episode: episode,
    );

    final endpoints = <({String url, String source})>[];
    final seenUrls = <String>{};
    try {
      for (final addon in AddonsRegistry.sharedStremioAddons) {
        if (!addon.isInstalled || !addon.isEnabled) continue;
        final u = FloxPlaybackProviderService.buildStremioResourceUrl(
          addon.url,
          resource: 'subtitles',
          mediaType: type,
          targetId: targetId,
        );
        if (u.isNotEmpty && seenUrls.add(u)) {
          final src = addon.name.trim().isNotEmpty
              ? addon.name.trim()
              : (addon.url.toLowerCase().contains('opensubtitles')
                  ? 'OpenSubtitles'
                  : 'Stremio');
          endpoints.add((url: u, source: src));
        }
      }
    } catch (_) {}

    final official =
        'https://opensubtitles-v3.strem.io/subtitles/$type/$targetId.json';
    if (seenUrls.add(official)) {
      endpoints.add((url: official, source: 'OpenSubtitles'));
    }

    final results = <FloxExternalSubtitleOption>[];
    final seenSubUrls = <String>{};

    await Future.wait(
      endpoints.take(5).map((ep) async {
        try {
          final res = client != null
              ? await client
                  .get(Uri.parse(ep.url))
                  .timeout(const Duration(seconds: 7))
              : await FloxIptvIngestionService.resilientGet(
                  ep.url,
                  retryOnAuthFailure: false,
                  timeout: const Duration(seconds: 7),
                );
          if (res.statusCode != 200) return;
          final dec =
              jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
          if (dec is! Map<String, dynamic>) return;
          final subs = dec['subtitles'];
          if (subs is! List) return;
          int idx = 0;
          for (final s in subs) {
            if (s is! Map) continue;
            final url = (s['url'] ?? '').toString().trim();
            if (!url.startsWith('http') || !seenSubUrls.add(url)) continue;
            idx++;
            final rawLang = (s['lang'] ?? 'sub').toString().trim();
            final langDisplay = formatLanguageDisplay(rawLang);
            final isEn = isEnglishLanguage(rawLang, langDisplay);
            final subTitle = (s['title'] ?? s['name'] ?? '').toString().trim();
            final sourceLabel = ep.source;
            final label = subTitle.isNotEmpty
                ? '$langDisplay • $subTitle ($sourceLabel)'
                : '$langDisplay • $sourceLabel';
            results.add(
              FloxExternalSubtitleOption(
                id: '${ep.source}_${rawLang}_$idx',
                label: sanitizeFloxDisplayText(label),
                language: rawLang,
                url: url,
                source: sourceLabel,
                isEnglish: isEn,
              ),
            );
          }
        } catch (_) {}
      }),
    );

    results.sort((a, b) {
      if (a.isEnglish != b.isEnglish) return a.isEnglish ? -1 : 1;
      return a.label.compareTo(b.label);
    });
    return results;
  }

  /// Queries configured OpenSubtitles Stremio addons (and the official
  /// OpenSubtitles v3 endpoint as a fallback) for the top English subtitle.
  static Future<String?> fetchTopEnglishSubtitleUrl({
    required String imdbId,
    required bool isSeries,
    int season = 0,
    int episode = 0,
  }) async {
    final all = await fetchExternalSubtitles(
      imdbId: imdbId,
      isSeries: isSeries,
      season: season,
      episode: episode,
    );
    for (final s in all) {
      if (s.isEnglish) return s.url;
    }
    return null;
  }

  static Future<String?> downloadSubtitleText(
    String url, {
    http.Client? client,
  }) async {
    final clean = url.trim();
    if (!clean.startsWith('http')) return null;
    try {
      final res = client != null
          ? await client
              .get(Uri.parse(clean))
              .timeout(const Duration(seconds: 10))
          : await FloxIptvIngestionService.resilientGet(
              clean,
              retryOnAuthFailure: false,
              timeout: const Duration(seconds: 10),
            );
      if (res.statusCode != 200) return null;
      return utf8.decode(res.bodyBytes, allowMalformed: true);
    } catch (_) {
      return null;
    }
  }

  static String _extractGeminiText(Map<String, dynamic> decoded) {
    final candidates = decoded['candidates'];
    if (candidates is! List || candidates.isEmpty) return '';
    final first = candidates.first;
    if (first is! Map) return '';
    final content = first['content'];
    if (content is! Map) return '';
    final parts = content['parts'];
    if (parts is! List) return '';
    final buf = StringBuffer();
    for (final p in parts) {
      if (p is Map && p['text'] != null) {
        buf.write(p['text'].toString());
      }
    }
    return buf
        .toString()
        .replaceAll(RegExp(r'^```(?:vtt|srt|webvtt)?\s*', multiLine: true), '')
        .replaceAll(RegExp(r'^```\s*$', multiLine: true), '')
        .trim();
  }

  /// Optional server-side Cloudflare Worker / Firebase relay URL for zero-prompt
  /// AI subtitle generation and translation (injected at build time via
  /// `--dart-define=FLOX_AI_SUBTITLE_RELAY_URL=...`).
  static const String serverAiRelayUrl = String.fromEnvironment(
    'FLOX_AI_SUBTITLE_RELAY_URL',
    defaultValue: '',
  );

  /// Translates non-English subtitle cues to English via the server-side AI
  /// relay (or direct Gemini API when configured) while preserving exact timestamps.
  static Future<List<FloxSubtitleCue>> translateCuesToEnglishWithGemini({
    required List<FloxSubtitleCue> sourceCues,
    String apiKey = '',
    String relayUrl = serverAiRelayUrl,
    http.Client? client,
  }) async {
    final cleanKey = apiKey.trim();
    final cleanRelay = relayUrl.trim();
    if (sourceCues.isEmpty) return const [];
    if (cleanKey.isEmpty && cleanRelay.isEmpty) {
      throw Exception('AI subtitle translation service is currently unavailable.');
    }

    final httpClient = client ?? http.Client();
    final shouldClose = client == null;
    final translated = <FloxSubtitleCue>[];

    try {
      const batchSize = 80;
      for (int i = 0; i < sourceCues.length; i += batchSize) {
        final chunk = sourceCues.sublist(
          i,
          (i + batchSize) > sourceCues.length ? sourceCues.length : i + batchSize,
        );
        final vttChunk = FloxSubtitleCueParser.formatAsVtt(chunk);
        final uri = cleanRelay.isNotEmpty
            ? Uri.parse(cleanRelay)
            : Uri.parse(
                'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent?key=$cleanKey',
              );
        final body = jsonEncode({
          'contents': [
            {
              'parts': [
                {
                  'text':
                      'Translate the dialogue lines in this WebVTT subtitle file into natural English. '
                      'Keep the WEBVTT header and EVERY timestamp line (HH:MM:SS.mmm --> HH:MM:SS.mmm) '
                      '100% identical. Output ONLY valid WebVTT with no markdown fences.\n\n$vttChunk',
                },
              ],
            },
          ],
          'generationConfig': {
            'temperature': 0.2,
          },
        });
        final res = await httpClient
            .post(
              uri,
              headers: const {'Content-Type': 'application/json'},
              body: body,
            )
            .timeout(const Duration(seconds: 35));
        if (res.statusCode != 200) {
          throw Exception('Gemini translation failed (HTTP ${res.statusCode})');
        }
        final dec = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
        if (dec is! Map<String, dynamic>) {
          throw Exception('Invalid Gemini translation response');
        }
        final outText = _extractGeminiText(dec);
        final parsed = FloxSubtitleCueParser.parseSrtOrVtt(outText);
        if (parsed.isNotEmpty) {
          translated.addAll(parsed);
        } else {
          translated.addAll(chunk);
        }
      }
    } finally {
      if (shouldClose) httpClient.close();
    }
    return translated;
  }

  /// Transcribes stream audio via the server-side AI relay (or Gemini when
  /// configured) into timestamped `.vtt` cues without prompting for an API key.
  static Future<List<FloxSubtitleCue>> generateAiEnglishSubtitlesFromAudio({
    required String streamUrl,
    String apiKey = '',
    String relayUrl = serverAiRelayUrl,
    Map<String, String> headers = const {},
    http.Client? client,
  }) async {
    final cleanKey = apiKey.trim();
    final cleanRelay = relayUrl.trim();
    if (cleanKey.isEmpty && cleanRelay.isEmpty) {
      throw Exception('AI subtitle generation service is currently unavailable.');
    }
    final cleanStream = streamUrl.trim();
    if (!cleanStream.startsWith('http')) {
      throw Exception('Stream URL is not valid for AI transcription');
    }

    final httpClient = client ?? http.Client();
    final shouldClose = client == null;
    try {
      final mediaRes = await httpClient
          .get(
            Uri.parse(cleanStream),
            headers: {
              ...headers,
              'Range': 'bytes=0-4194303',
            },
          )
          .timeout(const Duration(seconds: 25));
      if (mediaRes.statusCode < 200 || mediaRes.statusCode >= 300) {
        throw Exception(
          'Unable to fetch stream audio sample (HTTP ${mediaRes.statusCode})',
        );
      }
      final bytes = mediaRes.bodyBytes;
      if (bytes.isEmpty) {
        throw Exception('Stream audio sample was empty');
      }

      final contentType =
          (mediaRes.headers['content-type'] ?? '').toLowerCase().split(';').first;
      final mimeType = (contentType.startsWith('audio/') ||
              contentType.startsWith('video/'))
          ? contentType
          : 'audio/mp4';
      final b64 = base64Encode(bytes);

      Future<List<FloxSubtitleCue>> callModel(String model, String prompt) async {
        final uri = cleanRelay.isNotEmpty
            ? Uri.parse(cleanRelay)
            : Uri.parse(
                'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$cleanKey',
              );
        final res = await httpClient
            .post(
              uri,
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'contents': [
                  {
                    'parts': [
                      {
                        'inlineData': {
                          'mimeType': mimeType,
                          'data': b64,
                        },
                      },
                      {'text': prompt},
                    ],
                  },
                ],
                'generationConfig': {
                  'temperature': 0.1,
                },
              }),
            )
            .timeout(const Duration(seconds: 45));
        if (res.statusCode != 200) {
          throw Exception('$model failed (HTTP ${res.statusCode})');
        }
        final dec = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
        if (dec is! Map<String, dynamic>) return const [];
        final text = _extractGeminiText(dec);
        return FloxSubtitleCueParser.parseSrtOrVtt(text);
      }

      const transcribePrompt =
          'Transcribe the spoken dialogue in English with word-level timestamps '
          'and format the output as valid WebVTT (WEBVTT header followed by '
          'HH:MM:SS.mmm --> HH:MM:SS.mmm cue blocks). Output ONLY WebVTT.';

      try {
        final primary = await callModel('gemini-transcribe-1', transcribePrompt);
        if (primary.isNotEmpty) return primary;
      } catch (_) {
        // Fall back to gemini-2.5-flash audio input below.
      }

      final fallback = await callModel(
        'gemini-2.5-flash',
        'Listen to the audio and generate accurate English subtitles in WebVTT '
        'format (WEBVTT header and HH:MM:SS.mmm --> HH:MM:SS.mmm cues). '
        'Output ONLY valid WebVTT with no markdown fences.',
      );
      return fallback;
    } finally {
      if (shouldClose) httpClient.close();
    }
  }
}
