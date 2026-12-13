import 'dart:convert';
import '../addons_screen.dart';
import '../flox_media_engine.dart';
import '../iptv_ingestion.dart';
import '../playback_provider_service.dart';

/// Pure helpers + OpenSubtitles lookup used by [FloxPlayerService] to
/// auto-select English audio / subtitles right after tracks are announced.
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

  /// Queries configured OpenSubtitles Stremio addons (and the official
  /// OpenSubtitles v3 endpoint as a fallback) for the top English subtitle.
  static Future<String?> fetchTopEnglishSubtitleUrl({
    required String imdbId,
    required bool isSeries,
    int season = 0,
    int episode = 0,
  }) async {
    if (!RegExp(r'^tt\d+$').hasMatch(imdbId.trim())) return null;
    final type = isSeries ? 'series' : 'movie';
    final targetId = subtitleTargetId(
      imdbId: imdbId.trim(),
      isSeries: isSeries,
      season: season,
      episode: episode,
    );

    final endpoints = <String>[];
    try {
      for (final addon in AddonsRegistry.sharedStremioAddons) {
        if (!addon.isInstalled || !addon.isEnabled) continue;
        if (!addon.url.toLowerCase().contains('opensubtitles')) continue;
        final u = FloxPlaybackProviderService.buildStremioResourceUrl(
          addon.url,
          resource: 'subtitles',
          mediaType: type,
          targetId: targetId,
        );
        if (u.isNotEmpty && !endpoints.contains(u)) endpoints.add(u);
      }
    } catch (_) {}
    final official =
        'https://opensubtitles-v3.strem.io/subtitles/$type/$targetId.json';
    if (!endpoints.contains(official)) endpoints.add(official);

    for (final ep in endpoints.take(3)) {
      try {
        final res = await FloxIptvIngestionService.resilientGet(
          ep,
          retryOnAuthFailure: false,
          timeout: const Duration(seconds: 7),
        );
        if (res.statusCode != 200) continue;
        final dec = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
        if (dec is! Map<String, dynamic>) continue;
        final url = parseBestEnglishSubtitleUrl(dec);
        if (url != null) return url;
      } catch (_) {}
    }
    return null;
  }
}
