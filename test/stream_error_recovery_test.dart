import 'package:flox/flox_media_engine.dart';
import 'package:flox/player_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FloxStreamInterruptedModal', () {
    testWidgets(
      'renders Open in VLC / External (auto-focused), Retry Stream, Switch Source, and Close',
      (tester) async {
        final vlcFocusNode = FocusNode(debugLabel: 'TestVlcFocus');
        addTearDown(vlcFocusNode.dispose);

        var vlcTapped = 0;
        var retryTapped = 0;
        var switchTapped = 0;
        var closeTapped = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: FloxStreamInterruptedModal(
                errorMessage: 'Playback error (ERROR_CODE_IO_UNSPECIFIED)',
                isWeb: false,
                vlcFocusNode: vlcFocusNode,
                onOpenInVlc: () => vlcTapped++,
                onRetry: () => retryTapped++,
                onSwitchSource: () => switchTapped++,
                onClose: () => closeTapped++,
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('Stream Playback Interrupted'), findsOneWidget);
        expect(find.text('Open in VLC / External'), findsOneWidget);
        expect(find.text('Retry Stream'), findsOneWidget);
        expect(find.text('Switch Source'), findsOneWidget);
        expect(find.text('Close'), findsOneWidget);
        expect(vlcFocusNode.hasFocus, isTrue);

        await tester.tap(find.text('Open in VLC / External'));
        await tester.pump(const Duration(milliseconds: 20));
        expect(vlcTapped, 1);

        await tester.tap(find.text('Retry Stream'));
        await tester.pump(const Duration(milliseconds: 20));
        expect(retryTapped, 1);

        await tester.tap(find.text('Switch Source'));
        await tester.pump(const Duration(milliseconds: 20));
        expect(switchTapped, 1);

        await tester.tap(find.text('Close'));
        await tester.pump(const Duration(milliseconds: 20));
        expect(closeTapped, 1);
      },
    );

    testWidgets(
      'replaces misleading CORS hint on native Android while preserving on Web',
      (tester) async {
        const rawWebErr =
            'Browser playback blocked (CORS policy or unsupported TS/codec stream: 403).';

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: FloxStreamInterruptedModal(
                errorMessage: rawWebErr,
                isWeb: false,
                onOpenInVlc: () {},
                onRetry: () {},
                onSwitchSource: () {},
                onClose: () {},
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.textContaining('CORS policy'), findsNothing);
        expect(find.textContaining('Native stream playback error'), findsOneWidget);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: FloxStreamInterruptedModal(
                errorMessage: rawWebErr,
                isWeb: true,
                onOpenInVlc: () {},
                onRetry: () {},
                onSwitchSource: () {},
                onClose: () {},
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.textContaining('CORS policy'), findsOneWidget);
      },
    );
  });

  group('sanitizeFloxDisplayText', () {
    test('fixes double-encoded UTF-8 bullet, en-dash, and apostrophe mojibake', () {
      expect(
        sanitizeFloxDisplayText('S1E1 â€¢ Pilot â€“ Directorâ€™s Cut'),
        "S1E1 • Pilot – Director's Cut",
      );
      expect(
        sanitizeFloxDisplayText('Torrentio â€¢ 4K HDR â€¢ HEVC'),
        'Torrentio • 4K HDR • HEVC',
      );
      expect(
        sanitizeFloxDisplayText('S1E1 • Clean Title'),
        'S1E1 • Clean Title',
      );
    });
  });
}
