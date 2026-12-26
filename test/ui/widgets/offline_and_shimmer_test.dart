import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ember/ui/widgets/offline_banner.dart';
import 'package:ember/ui/widgets/shimmer_placeholder.dart';

void main() {
  group('FriendlyPlaybackError.classify', () {
    test('detects LOGIN_REQUIRED and flags needsSignIn', () {
      final err = FriendlyPlaybackError.classify('route failed: LOGIN_REQUIRED');
      expect(err.needsSignIn, isTrue);
      expect(err.isOffline, isFalse);
      expect(err.message.toLowerCase(), contains('sign in'));
    });

    test('detects offline / DNS errors', () {
      final err = FriendlyPlaybackError.classify('SocketException: DNS lookup');
      expect(err.isOffline, isTrue);
      expect(err.needsSignIn, isFalse);
      expect(err.message.toLowerCase(), contains('no internet'));
    });

    test('falls back to temporarily unavailable message', () {
      final err = FriendlyPlaybackError.classify('HTTP 503 upstream failure');
      expect(err.isOffline, isFalse);
      expect(err.needsSignIn, isFalse);
      expect(err.message.toLowerCase(), contains('temporarily unavailable'));
    });
  });

  testWidgets('OfflineBanner renders message and triggers action', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OfflineBanner(
            message: 'No internet connection.',
            actionLabel: 'Downloads',
            onAction: () => tapped = true,
          ),
        ),
      ),
    );
    expect(find.text('No internet connection.'), findsOneWidget);
    await tester.tap(find.text('Downloads'));
    expect(tapped, isTrue);
  });

  testWidgets('ShimmerBox respects reduced motion (disableAnimations)', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: ShimmerBox(width: 120, height: 20),
          ),
        ),
      ),
    );
    expect(find.byType(ShimmerBox), findsOneWidget);
    // Should settle cleanly with zero looping animation ticks.
    await tester.pumpAndSettle();
  });
}
