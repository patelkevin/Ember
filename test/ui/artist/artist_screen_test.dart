import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ember/ui/artist/artist_screen.dart';
import 'package:ember/ui/theme/app_m3_theme.dart';

void main() {
  test('AppM3Theme.dark matches DESIGN.md tokens', () {
    final theme = AppM3Theme.dark();
    expect(theme.colorScheme.surface, const Color(0xFF0C0D11));
    expect(theme.colorScheme.surfaceContainerLow, const Color(0xFF15171B));
    expect(theme.colorScheme.surfaceContainer, const Color(0xFF1E2025));
    expect(theme.colorScheme.surfaceContainerHigh, const Color(0xFF2B2D33));
    expect(theme.colorScheme.primary, const Color(0xFFAAC7FF));
    expect(theme.colorScheme.secondary, const Color(0xFFBEC6DC));
    expect(theme.colorScheme.secondaryContainer, const Color(0xFF3F4759));
    expect(theme.colorScheme.tertiary, const Color(0xFFDDBCE0));
    expect(theme.colorScheme.outline, const Color(0xFF8E909A));
    expect(theme.colorScheme.outlineVariant, const Color(0xFF363840));
    expect(theme.textTheme.displayMedium?.fontSize, 32);
    expect(theme.textTheme.headlineLarge?.fontSize, 28);
    expect(theme.textTheme.headlineSmall?.fontSize, 22);
    expect(theme.textTheme.titleLarge?.fontSize, 20);
    expect(theme.textTheme.bodyMedium?.fontSize, 14);
    expect(theme.textTheme.labelLarge?.fontSize, 14);
  });

  testWidgets('ArtistScreen renders hero header, actions, and song list',
      (tester) async {
    const sample = [
      MediaItem(id: 'v1', title: 'Midnight Drift', artist: 'Kaito Mori'),
      MediaItem(id: 'v2', title: 'Glass Harbor', artist: 'Kaito Mori'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppM3Theme.dark(),
        home: const ArtistScreen(
          name: 'Kaito Mori',
          subtitle: '2 songs',
          tracks: sample,
        ),
      ),
    );
    expect(find.text('Kaito Mori'), findsWidgets);
    expect(find.text('2 songs'), findsOneWidget);
    expect(find.text('Subscribe'), findsOneWidget);
    expect(find.text('Latest release'), findsOneWidget);
    expect(find.text('Midnight Drift'), findsWidgets);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -350));
    await tester.pump();
    expect(find.text('Glass Harbor'), findsOneWidget);
  });
}
