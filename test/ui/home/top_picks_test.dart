import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ember/services/mixes_service.dart';
import 'package:ember/services/yt_music_service.dart';
import 'package:ember/ui/app_theme.dart';
import 'package:ember/ui/home/home_screen.dart';
import 'package:ember/ui/theme/app_m3_theme.dart';

void main() {
  const sampleMix = Mix(
    id: 'local_1',
    title: 'Discovery Mix',
    image: '',
    trackCount: 12,
    tracks: [],
  );

  const sampleYtShelf = YtHomeShelf(
    title: 'Featured playlists',
    kind: YtHomeShelfKind.cards,
    cards: [
      YtHomeCard(
        kind: YtHomeCardKind.playlist,
        id: 'VL_top_1',
        title: 'LoFi Chill',
        subtitle: 'Playlist • 2026',
        thumbnail: '',
      ),
    ],
  );

  testWidgets('Top Picks for You shows with YouTube Music feed',
      (tester) async {
    final items = buildTopPicksItems([sampleYtShelf], [sampleMix]);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppM3Theme.dark(),
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: TopPicksCarousel(items: items)),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Top Picks for You'), findsOneWidget);
    expect(find.text('LoFi Chill'), findsOneWidget);
    expect(find.text('Playlist • 2026'), findsOneWidget);
  });

  testWidgets('Top Picks for You shows local mixes when feed is absent',
      (tester) async {
    final items = buildTopPicksItems(const [], [sampleMix]);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppM3Theme.dark(),
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: TopPicksCarousel(items: items)),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Top Picks for You'), findsOneWidget);
    expect(find.text('Discovery Mix'), findsOneWidget);
    expect(find.text('Mix · 12 songs'), findsOneWidget);
  });

  test('app theme uses purple seed in Phase 1 (legacy AppColors untouched)', () {
    expect(AppM3Theme.seedColor, const Color(0xFF415F91));
    expect(AppColors.accent, const Color(0xFFFF6B5E));
  });
}
