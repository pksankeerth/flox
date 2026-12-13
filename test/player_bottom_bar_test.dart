import 'package:flox/player_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _TestHarness extends StatefulWidget {
  final bool isLiveMode;
  final bool isSeriesContent;
  final bool canPrevEpisode;
  final bool canNextEpisode;
  final bool inWatchlist;
  final VoidCallback? onPrevEpisode;
  final VoidCallback? onNextEpisode;

  const _TestHarness({
    this.isLiveMode = false,
    this.isSeriesContent = false,
    this.canPrevEpisode = false,
    this.canNextEpisode = false,
    this.inWatchlist = false,
    this.onPrevEpisode,
    this.onNextEpisode,
  });

  @override
  State<_TestHarness> createState() => _TestHarnessState();
}

class _TestHarnessState extends State<_TestHarness> {
  final playFocusNode = FocusNode(debugLabel: 'Play');
  final prevFocusNode = FocusNode(debugLabel: 'Prev');
  final nextFocusNode = FocusNode(debugLabel: 'Next');
  final prevEpFocusNode = FocusNode(debugLabel: 'PrevEp');
  final nextEpFocusNode = FocusNode(debugLabel: 'NextEp');
  final muteFocusNode = FocusNode(debugLabel: 'Mute');
  final volDownFocusNode = FocusNode(debugLabel: 'VolDown');
  final volUpFocusNode = FocusNode(debugLabel: 'VolUp');
  final sourcesFocusNode = FocusNode(debugLabel: 'Sources');
  final watchlistFocusNode = FocusNode(debugLabel: 'Watchlist');
  final audioFocusNode = FocusNode(debugLabel: 'Audio');
  final subFocusNode = FocusNode(debugLabel: 'Sub');
  final aspectFocusNode = FocusNode(debugLabel: 'Aspect');
  final vlcFocusNode = FocusNode(debugLabel: 'Vlc');
  final backFocusNode = FocusNode(debugLabel: 'Back');

  @override
  void dispose() {
    playFocusNode.dispose();
    prevFocusNode.dispose();
    nextFocusNode.dispose();
    prevEpFocusNode.dispose();
    nextEpFocusNode.dispose();
    muteFocusNode.dispose();
    volDownFocusNode.dispose();
    volUpFocusNode.dispose();
    sourcesFocusNode.dispose();
    watchlistFocusNode.dispose();
    audioFocusNode.dispose();
    subFocusNode.dispose();
    aspectFocusNode.dispose();
    vlcFocusNode.dispose();
    backFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            Focus(
              focusNode: backFocusNode,
              child: const Text('Back'),
            ),
            FloxPlayerBottomControlBar(
              isLiveMode: widget.isLiveMode,
              showLiveZap: widget.isLiveMode,
              isSeriesContent: widget.isSeriesContent,
              canPrevEpisode: widget.canPrevEpisode,
              canNextEpisode: widget.canNextEpisode,
              isPlaying: false,
              isMuted: false,
              showWatchlist: true,
              inWatchlist: widget.inWatchlist,
              aspectLabel: 'Fit',
              playFocusNode: playFocusNode,
              prevFocusNode: prevFocusNode,
              nextFocusNode: nextFocusNode,
              prevEpFocusNode: prevEpFocusNode,
              nextEpFocusNode: nextEpFocusNode,
              muteFocusNode: muteFocusNode,
              volDownFocusNode: volDownFocusNode,
              volUpFocusNode: volUpFocusNode,
              sourcesFocusNode: sourcesFocusNode,
              watchlistFocusNode: watchlistFocusNode,
              audioFocusNode: audioFocusNode,
              subFocusNode: subFocusNode,
              aspectFocusNode: aspectFocusNode,
              vlcFocusNode: vlcFocusNode,
              backFocusNode: backFocusNode,
              onInteraction: () {},
              onPlayPause: () {},
              onPrevChannel: () {},
              onNextChannel: () {},
              onSeekBackward: () {},
              onSeekForward: () {},
              onPrevEpisode: widget.onPrevEpisode ?? () {},
              onNextEpisode: widget.onNextEpisode ?? () {},
              onToggleMute: () {},
              onVolumeDown: () {},
              onVolumeUp: () {},
              onOpenSources: () {},
              onToggleWatchlist: () {},
              onOpenAudio: () {},
              onOpenSubtitles: () {},
              onCycleAspect: () {},
              onOpenInVlc: () {},
            ),
          ],
        ),
      ),
    );
  }
}

void main() {
  testWidgets('Prev Ep / Next Ep render exclusively for series content',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const _TestHarness(
        isLiveMode: false,
        isSeriesContent: false,
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Prev Ep'), findsNothing);
    expect(find.text('Next Ep'), findsNothing);
    expect(find.text('Play'), findsOneWidget);
    expect(find.text('-10s'), findsOneWidget);
    expect(find.text('+10s'), findsOneWidget);
    expect(find.text('Mute'), findsOneWidget);
    expect(find.text('Vol -'), findsOneWidget);
    expect(find.text('Vol +'), findsOneWidget);
    expect(find.text('Sources'), findsOneWidget);
    expect(find.text('+ Watchlist'), findsOneWidget);
    expect(find.text('Audio'), findsOneWidget);
    expect(find.text('Subtitles'), findsOneWidget);
    expect(find.text('Aspect: Fit'), findsOneWidget);
    expect(find.text('Open in VLC'), findsOneWidget);

    await tester.pumpWidget(
      const _TestHarness(
        isLiveMode: false,
        isSeriesContent: true,
        canPrevEpisode: false,
        canNextEpisode: true,
        inWatchlist: true,
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Prev Ep'), findsOneWidget);
    expect(find.text('Next Ep'), findsOneWidget);
    expect(find.text('In Watchlist'), findsOneWidget);
  });

  testWidgets('Disabled Prev Ep / Next Ep ignore taps while enabled ones fire',
      (WidgetTester tester) async {
    var prevCount = 0;
    var nextCount = 0;

    await tester.pumpWidget(
      _TestHarness(
        isSeriesContent: true,
        canPrevEpisode: false,
        canNextEpisode: false,
        onPrevEpisode: () => prevCount++,
        onNextEpisode: () => nextCount++,
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Prev Ep'));
    await tester.tap(find.text('Next Ep'));
    await tester.pump();
    expect(prevCount, 0);
    expect(nextCount, 0);

    await tester.pumpWidget(
      _TestHarness(
        isSeriesContent: true,
        canPrevEpisode: true,
        canNextEpisode: true,
        onPrevEpisode: () => prevCount++,
        onNextEpisode: () => nextCount++,
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Prev Ep'));
    await tester.tap(find.text('Next Ep'));
    await tester.pump();
    expect(prevCount, 1);
    expect(nextCount, 1);
  });

  testWidgets('D-pad arrow keys traverse all bottom bar buttons and back up',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      const _TestHarness(
        isSeriesContent: true,
        canPrevEpisode: true,
        canNextEpisode: true,
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    final state = tester.state<_TestHarnessState>(find.byType(_TestHarness));
    expect(state.playFocusNode.hasFocus, isTrue);

    final expectedOrder = <FocusNode>[
      state.playFocusNode,
      state.prevFocusNode,
      state.nextFocusNode,
      state.prevEpFocusNode,
      state.nextEpFocusNode,
      state.muteFocusNode,
      state.volDownFocusNode,
      state.volUpFocusNode,
      state.sourcesFocusNode,
      state.watchlistFocusNode,
      state.audioFocusNode,
      state.subFocusNode,
      state.aspectFocusNode,
      state.vlcFocusNode,
    ];

    for (var i = 1; i < expectedOrder.length; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(
        expectedOrder[i].hasFocus,
        isTrue,
        reason: 'Expected ${expectedOrder[i].debugLabel} to have focus at step $i',
      );
    }

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(state.aspectFocusNode.hasFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(state.backFocusNode.hasFocus, isTrue);
  });
}
