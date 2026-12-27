import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ember/controllers/player_controller.dart';
import 'package:ember/ui/now_playing/now_playing_screen.dart';
import 'package:ember/ui/theme/app_m3_theme.dart';
import 'package:ember/ui/widgets/ember_loading_indicator.dart';

void main() {
  group('NowPlayingPlayButton', () {
    testWidgets('morphs shape and icon across playing, paused, loading, pressed',
        (tester) async {
      var tapped = 0;

      Widget wrap(PlayButtonState state) => MaterialApp(
            theme: AppM3Theme.dark(),
            home: Scaffold(
              body: Center(
                child: NowPlayingPlayButton(
                  state: state,
                  onTap: () => tapped++,
                ),
              ),
            ),
          );

      await tester.pumpWidget(wrap(PlayButtonState.paused));
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
      var container = tester.widget<AnimatedContainer>(
        find.byType(AnimatedContainer),
      );
      expect(
        (container.decoration as BoxDecoration).borderRadius,
        BorderRadius.circular(18),
      );

      // Press down morphs radius to 14.
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(NowPlayingPlayButton)),
      );
      await tester.pump();
      container = tester.widget<AnimatedContainer>(
        find.byType(AnimatedContainer),
      );
      expect(
        (container.decoration as BoxDecoration).borderRadius,
        BorderRadius.circular(14),
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tapped, 1);

      // Playing state uses full pill (radius 32) and pause icon.
      await tester.pumpWidget(wrap(PlayButtonState.playing));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
      container = tester.widget<AnimatedContainer>(
        find.byType(AnimatedContainer),
      );
      expect(
        (container.decoration as BoxDecoration).borderRadius,
        BorderRadius.circular(32),
      );

      // Loading state shows spinner and does not fire onTap.
      await tester.pumpWidget(wrap(PlayButtonState.loading));
      await tester.pump();
      expect(find.byType(EmberLoadingIndicator), findsOneWidget);
      await tester.tap(find.byType(NowPlayingPlayButton));
      expect(tapped, 1);
    });
  });

  group('WavySeekBar', () {
    testWidgets('is disabled when total is zero', (tester) async {
      Duration? seeked;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppM3Theme.dark(),
          home: Scaffold(
            body: SizedBox(
              width: 300,
              child: WavySeekBar(
                current: Duration.zero,
                total: Duration.zero,
                isPlaying: false,
                onSeek: (d) => seeked = d,
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byType(GestureDetector));
      await tester.pump();
      expect(seeked, isNull);
    });

    testWidgets('seeks by tap and holds position without jumping back',
        (tester) async {
      Duration? seeked;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppM3Theme.dark(),
          home: Scaffold(
            body: SizedBox(
              width: 300,
              child: WavySeekBar(
                current: const Duration(seconds: 10),
                total: const Duration(seconds: 200),
                isPlaying: false,
                onSeek: (d) => seeked = d,
              ),
            ),
          ),
        ),
      );

      final box = tester.getRect(find.byType(GestureDetector));
      await tester.tapAt(box.center);
      await tester.pump();

      expect(seeked, isNotNull);
      expect(seeked!.inSeconds, closeTo(100, 3));
      // Displayed elapsed time stays at ~1:40 instead of snapping back to 0:10.
      expect(find.text('0:10'), findsNothing);
    });

    testWidgets('seeks by horizontal drag', (tester) async {
      Duration? seeked;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppM3Theme.dark(),
          home: Scaffold(
            body: SizedBox(
              width: 300,
              child: WavySeekBar(
                current: const Duration(seconds: 20),
                total: const Duration(seconds: 100),
                isPlaying: true,
                onSeek: (d) => seeked = d,
              ),
            ),
          ),
        ),
      );

      await tester.drag(
        find.byType(GestureDetector),
        const Offset(100, 0),
      );
      await tester.pump();

      expect(seeked, isNotNull);
      expect(seeked!.inSeconds, greaterThan(50));
    });
  });
}
