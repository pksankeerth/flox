import 'dart:convert';
import 'dart:typed_data';
import 'package:flox/flox_media_engine.dart';
import 'package:flox/player_screen.dart';
import 'package:flox/profile_storage.dart';
import 'package:flox/services/subtitle_autoselect_service.dart';
import 'package:flox/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Wave 4C mojibake & subtitle parsing', () {
    test('sanitizeFloxDisplayText cleans arrow mojibake to →', () {
      expect(
        sanitizeFloxDisplayText('120 seeders â†’ 1080p • RD+'),
        '120 seeders → 1080p • RD+',
      );
      expect(
        sanitizeFloxDisplayText("45 â†' 4K"),
        '45 → 4K',
      );
    });

    test('FloxSubtitleCueParser parses SRT/VTT and syncs lines by position', () {
      const srt = '''
1
00:00:01,000 --> 00:00:03,500
<i>Hello world</i>

2
00:00:05,000 --> 00:00:08,000
Second cue line 1
Second cue line 2
''';
      final cues = FloxSubtitleCueParser.parseSrtOrVtt(srt);
      expect(cues.length, 2);
      expect(cues[0].lines, ['Hello world']);
      expect(
        FloxSubtitleCueParser.activeLinesAt(
          cues,
          const Duration(seconds: 2),
        ),
        ['Hello world'],
      );
      expect(
        FloxSubtitleCueParser.activeLinesAt(
          cues,
          const Duration(seconds: 4),
        ),
        isEmpty,
      );
      expect(
        FloxSubtitleCueParser.activeLinesAt(
          cues,
          const Duration(seconds: 6),
        ),
        ['Second cue line 1', 'Second cue line 2'],
      );
    });

    test('Gemini AI translation preserves exact timestamps', () async {
      final mockClient = MockClient((req) async {
        expect(req.url.toString(), contains('gemini-2.5-flash:generateContent'));
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'text': 'WEBVTT\n\n00:00:01.000 --> 00:00:03.500\nGood morning!\n',
                    }
                  ],
                },
              }
            ],
          }),
          200,
        );
      });

      final source = [
        const FloxSubtitleCue(
          start: Duration(seconds: 1),
          end: Duration(seconds: 3, milliseconds: 500),
          lines: ['Buenos días!'],
        ),
      ];
      final translated =
          await FloxSubtitleAutoSelect.translateCuesToEnglishWithGemini(
        sourceCues: source,
        apiKey: 'test-gemini-key',
        client: mockClient,
      );
      expect(translated.length, 1);
      expect(translated.first.start, const Duration(seconds: 1));
      expect(
        translated.first.end,
        const Duration(seconds: 3, milliseconds: 500),
      );
      expect(translated.first.lines, ['Good morning!']);
    });

    test('Gemini AI audio-to-subtitle falls back to gemini-2.5-flash', () async {
      final calledModels = <String>[];
      final mockClient = MockClient((req) async {
        final u = req.url.toString();
        if (u.contains('stream.example.com')) {
          return http.Response.bytes(
            Uint8List.fromList([1, 2, 3, 4]),
            200,
            headers: {'content-type': 'audio/mp4'},
          );
        }
        if (u.contains('gemini-transcribe-1')) {
          calledModels.add('gemini-transcribe-1');
          return http.Response('Model unavailable', 404);
        }
        if (u.contains('gemini-2.5-flash')) {
          calledModels.add('gemini-2.5-flash');
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'text':
                            'WEBVTT\n\n00:00:00.500 --> 00:00:02.000\nWelcome back.\n',
                      }
                    ],
                  },
                }
              ],
            }),
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      final cues =
          await FloxSubtitleAutoSelect.generateAiEnglishSubtitlesFromAudio(
        streamUrl: 'https://stream.example.com/video.mp4',
        apiKey: 'test-gemini-key',
        client: mockClient,
      );
      expect(calledModels, ['gemini-transcribe-1', 'gemini-2.5-flash']);
      expect(cues.length, 1);
      expect(cues.first.lines, ['Welcome back.']);
    });

    test('Gemini API key persists in SharedPreferences & master config', () async {
      SharedPreferences.setMockInitialValues({});
      FloxSettingsStore.geminiApiKey = '';
      await FloxProfileStorage.mirrorGeminiKeyToPrefs('AIzaTestKey123');
      expect(FloxSettingsStore.geminiApiKey, 'AIzaTestKey123');

      final exported = FloxProfileStorage.exportMasterConnectionsConfig();
      expect(exported['geminiApiKey'], 'AIzaTestKey123');

      FloxSettingsStore.geminiApiKey = '';
      await FloxProfileStorage.applyMasterConnectionsConfig(
        exported,
        persist: false,
      );
      expect(FloxSettingsStore.geminiApiKey, 'AIzaTestKey123');
    });
  });

  group('Wave 4C Player UI: Subtitles modal & Series Next/Prev Ep', () {
    testWidgets(
      'Subtitles modal lists external tracks + AI options and overlay renders cues',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final player = FloxPlayerService.instance;
        player.externalSubtitles.value = const [
          FloxExternalSubtitleOption(
            id: 'os_es_1',
            label: 'Spanish • OpenSubtitles',
            language: 'es',
            url: 'https://subs.example.com/es.srt',
            source: 'OpenSubtitles',
            isEnglish: false,
          ),
        ];
        player.subtitleTracks.value = const [];
        player.activeCues.value = const [];

        await tester.pumpWidget(
          const MaterialApp(
            home: FloxPlayerScreen(
              title: 'Test Movie',
              streamUrl: '',
              mediaType: 'movie',
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        await tester.tap(find.text('Subtitles'));
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Reload Subtitles'), findsOneWidget);
        expect(find.text('Spanish • OpenSubtitles'), findsOneWidget);
        expect(find.text('Translate to English with AI'), findsOneWidget);
        expect(find.text('Generate AI English Subtitles'), findsOneWidget);

        // Apply AI cues and verify overlay renders synced caption text
        await player.applyAiGeneratedCues(
          id: 'ai_test',
          label: 'English (AI Generated)',
          cues: const [
            FloxSubtitleCue(
              start: Duration.zero,
              end: Duration(seconds: 10),
              lines: ['Synced AI Caption Line'],
            ),
          ],
        );
        player.position.value = const Duration(seconds: 2);
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Synced AI Caption Line'), findsOneWidget);
      },
    );

    testWidgets(
      'On S1E1 Prev Ep is disabled, Next Ep is enabled, and clicking Next Ep advances to S1E2',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.pumpWidget(
          const MaterialApp(
            home: FloxPlayerScreen(
              title: 'Test Show • S1E1: Episode 1',
              streamUrl: '',
              mediaType: 'series',
              seasonNumber: 1,
              episodeNumber: 1,
              episodeQueue: [
                FloxPlayerEpisodeItem(
                  historyId: 'show:1:1',
                  title: 'Test Show • S1E1: Episode 1',
                  streamUrl: '',
                  seasonNum: 1,
                  episodeNum: 1,
                ),
                FloxPlayerEpisodeItem(
                  historyId: 'show:1:2',
                  title: 'Test Show • S1E2: Episode 2',
                  streamUrl: 'https://example.com/s1e2.mp4',
                  seasonNum: 1,
                  episodeNum: 2,
                ),
              ],
              initialQueueIndex: 0,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Test Show • S1E1: Episode 1'), findsOneWidget);

        // Prev Ep should be disabled on S1E1 (tapping does not change title)
        await tester.tap(find.text('Prev Ep'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Test Show • S1E1: Episode 1'), findsOneWidget);

        // Next Ep should be enabled and advance to S1E2
        await tester.tap(find.text('Next Ep'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Test Show • S1E2: Episode 2'), findsOneWidget);
      },
    );
  });
}
