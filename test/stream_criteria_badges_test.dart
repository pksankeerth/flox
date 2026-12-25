import 'package:flox/details_screen.dart';
import 'package:flox/playback_provider_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Stream Resolution, EN Audio & EN Subtitles detection', () {
    test('detects resolution accurately without mistaking SDH for SD', () {
      expect(
        FloxPlaybackProviderService.detectResolutionBadge(
          'Movie.2024.2160p.WEB-DL.DDP5.1',
        ).label,
        '4K',
      );
      expect(
        FloxPlaybackProviderService.detectResolutionBadge(
          'Movie.2024.1080p.BluRay',
        ).label,
        '1080p',
      );
      expect(
        FloxPlaybackProviderService.detectResolutionBadge(
          'Movie.2024.720p.WEBRip',
        ).label,
        '720p',
      );
      expect(
        FloxPlaybackProviderService.detectResolutionBadge(
          'Movie.2024.480p.WEB-DL',
        ).label,
        'SD',
      );
      expect(
        FloxPlaybackProviderService.detectResolutionBadge(
          'Movie.2024.WEB-DL.H265.SDH',
        ).label,
        'Res: Unknown',
      );
    });

    test('detects EN Audio, foreign audio, and unknown without sub false positives', () {
      expect(
        FloxPlaybackProviderService.detectAudioBadge('Movie.2024.4K.ENG.mkv')
            .label,
        'EN Audio',
      );
      expect(
        FloxPlaybackProviderService.detectAudioBadge('Movie.2024.4K.English')
            .label,
        'EN Audio',
      );
      expect(
        FloxPlaybackProviderService.detectAudioBadge('Movie.2024.4K.Dual.Audio')
            .label,
        'EN Audio',
      );
      expect(
        FloxPlaybackProviderService.detectAudioBadge('Movie.2024.4K.Multi')
            .label,
        'EN Audio',
      );
      expect(
        FloxPlaybackProviderService.detectAudioBadge('Movie.2024.4K.EN+').label,
        'EN Audio',
      );
      expect(
        FloxPlaybackProviderService.detectAudioBadge('Movie.2024.4K.EN.Audio')
            .label,
        'EN Audio',
      );
      expect(
        FloxPlaybackProviderService.detectAudioBadge(
          'Parasite.2019.1080p.Korean.EN.Sub.mkv',
        ).label,
        'KO Audio',
      );
      expect(
        FloxPlaybackProviderService.detectAudioBadge(
          'RRR.2022.2160p.Hindi.MultiSub.mkv',
        ).label,
        'HI Audio',
      );
      expect(
        FloxPlaybackProviderService.detectAudioBadge(
          'Movie.2024.2160p.WEB-DL.H265',
        ).label,
        'Audio: Unknown',
      );
    });

    test('detects EN Sub / ESub / CC / No EN Sub / Sub: Unknown strictly', () {
      expect(
        FloxPlaybackProviderService.detectSubtitleBadge('Movie.4K.ESub').label,
        'ESub',
      );
      expect(
        FloxPlaybackProviderService.detectSubtitleBadge('Movie.4K.ENG SUB')
            .label,
        'EN Sub',
      );
      expect(
        FloxPlaybackProviderService.detectSubtitleBadge('Movie.4K.en.sub')
            .label,
        'EN Sub',
      );
      expect(
        FloxPlaybackProviderService.detectSubtitleBadge('Movie.4K.sub.eng')
            .label,
        'EN Sub',
      );
      expect(
        FloxPlaybackProviderService.detectSubtitleBadge('Movie.4K.Subs: Eng')
            .label,
        'EN Sub',
      );
      expect(
        FloxPlaybackProviderService.detectSubtitleBadge(
          'Movie.4K.Subs: Spa, Eng',
        ).label,
        'EN Sub',
      );
      expect(
        FloxPlaybackProviderService.detectSubtitleBadge('Movie.4K.Multi.Sub')
            .label,
        'EN Sub',
      );
      expect(
        FloxPlaybackProviderService.detectSubtitleBadge('Movie.4K.CC').label,
        'CC',
      );
      expect(
        FloxPlaybackProviderService.detectSubtitleBadge('Movie.4K.SDH').label,
        'CC',
      );
      expect(
        FloxPlaybackProviderService.detectSubtitleBadge(
          'Movie.4K.WEB-DL',
          subtitles: const ['eng'],
        ).label,
        'EN Sub',
      );
      expect(
        FloxPlaybackProviderService.detectSubtitleBadge(
          'Movie.4K.WEB-DL',
          subtitles: const ['spa', 'fra'],
        ).label,
        'No EN Sub',
      );
      expect(
        FloxPlaybackProviderService.detectSubtitleBadge('Movie.4K.VOSTFR')
            .label,
        'No EN Sub',
      );
      expect(
        FloxPlaybackProviderService.detectSubtitleBadge('Movie.4K.No.EN.Sub')
            .label,
        'No EN Sub',
      );
      expect(
        FloxPlaybackProviderService.detectSubtitleBadge(
          'Movie.2024.2160p.WEB-DL.H265',
        ).label,
        'Sub: Unknown',
      );
    });

    test('extractInlineSubtitleLanguages reads lang from maps and strings', () {
      expect(
        FloxPlaybackProviderService.extractInlineSubtitleLanguages([
          {'id': '1', 'url': 'https://x/en.srt', 'lang': 'eng'},
          {'id': '2', 'url': 'https://x/es.srt', 'lang': 'spa'},
          'en',
        ]),
        ['eng', 'spa', 'en'],
      );
      expect(
        FloxPlaybackProviderService.extractInlineSubtitleLanguages(null),
        isEmpty,
      );
    });

    test('ranking prioritizes 4K+EN+ENSub > 4K+EN > 1080p+EN+ENSub and uses filename + inlineSubtitles', () {
      final list = <FloxUnifiedStreamCandidate>[
        const FloxUnifiedStreamCandidate(
          providerName: 'RD',
          addonName: 'RD+',
          title: 'Movie.2024.1080p.WEB-DL.ENG.ESub',
          description: '',
          url: 'https://example.com/1080p-en-sub.mkv',
          sourceCategory: 'RD',
          isCachedDebrid: true,
        ),
        const FloxUnifiedStreamCandidate(
          providerName: 'RD',
          addonName: 'RD+',
          title: 'Movie.2024.2160p.WEB-DL.ENG',
          description: '',
          url: 'https://example.com/4k-en.mkv',
          sourceCategory: 'RD',
          isCachedDebrid: true,
          subtitles: ['eng: https://opensubs.example/en.srt'],
        ),
        const FloxUnifiedStreamCandidate(
          providerName: 'RD',
          addonName: 'RD+',
          title: 'Movie.2024.Direct',
          description: '',
          filename: 'Movie.2024.2160p.BluRay.EN.Audio.mkv',
          inlineSubtitles: ['eng'],
          url: 'https://example.com/4k-en-inline-sub.mkv',
          sourceCategory: 'RD',
          isCachedDebrid: true,
        ),
      ];

      FloxPlaybackProviderService.sortUnifiedStreamCandidates(list);
      expect(list[0].url, 'https://example.com/4k-en-inline-sub.mkv');
      expect(list[1].url, 'https://example.com/4k-en.mkv');
      expect(list[2].url, 'https://example.com/1080p-en-sub.mkv');

      // Ensure external OpenSubtitles URLs in `subtitles` do NOT confirm inline EN Sub.
      final mappedSecond = ResolvedStreamOption.fromUnifiedCandidate(list[1]);
      expect(mappedSecond.subtitleBadge.label, 'Sub: Unknown');
      expect(mappedSecond.conciseMatchBadges, containsAll(['4K', 'EN Audio', 'Sub: Unknown', 'RD+']));

      final mappedFirst = ResolvedStreamOption.fromUnifiedCandidate(list[0]);
      expect(mappedFirst.resolutionBadge.label, '4K');
      expect(mappedFirst.audioBadge.label, 'EN Audio');
      expect(mappedFirst.subtitleBadge.label, 'EN Sub');
    });
  });
}
