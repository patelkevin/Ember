import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ember/ui/settings/sound_screen.dart';

void main() {
  testWidgets('SoundScreen shows graceful fallback when effects unavailable',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SoundScreen(),
      ),
    );
    expect(
      find.text('Audio effects are not available on this device.'),
      findsOneWidget,
    );
  });
}
