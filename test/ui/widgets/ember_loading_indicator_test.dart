import 'package:ember/ui/theme/app_m3_theme.dart';
import 'package:ember/ui/widgets/ember_loading_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('EmberLoadingIndicator', () {
    testWidgets('renders contained and uncontained variants with semantics',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppM3Theme.dark(),
          home: const Scaffold(
            body: Column(
              children: [
                EmberLoadingIndicator(size: 32, semanticLabel: 'Inline load'),
                EmberLoadingIndicator(
                  size: 44,
                  contained: true,
                  semanticLabel: 'Contained load',
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(EmberLoadingIndicator), findsNWidgets(2));
      expect(find.bySemanticsLabel('Inline load'), findsOneWidget);
      expect(find.bySemanticsLabel('Contained load'), findsOneWidget);
      expect(find.byType(CustomPaint), findsWidgets);

      // Advance a few frames to ensure morph animation runs without error.
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 600));

      // Dispose cleanly with zero active ticker errors.
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pumpAndSettle();
    });

    testWidgets('stops animating and stays visible when animations are disabled',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppM3Theme.dark(),
          home: const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: Center(
                child: EmberLoadingIndicator(
                  size: 44,
                  contained: true,
                  semanticLabel: 'Reduced load',
                ),
              ),
            ),
          ),
        ),
      );

      // pumpAndSettle completes immediately because no repeating ticker runs.
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Reduced load'), findsOneWidget);
      final size = tester.getSize(find.byType(EmberLoadingIndicator));
      expect(size.width, 44);
      expect(size.height, 44);
    });
  });

  group('EmberRefreshIndicator', () {
    testWidgets('mounts no loading indicator or ticker while idle',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppM3Theme.dark(),
          home: Scaffold(
            body: EmberRefreshIndicator(
              onRefresh: () async {},
              child: ListView(
                children: const [
                  SizedBox(height: 800, child: Text('Content')),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('Content'), findsOneWidget);
      expect(find.byType(EmberLoadingIndicator), findsNothing);
    });
  });
}
