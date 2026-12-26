import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ember/services/explore_service.dart';
import 'package:ember/ui/explore/explore_screen.dart';

void main() {
  testWidgets('ExploreScreen renders grouped moods, trending, and releases',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ExploreScreen(
          disableCache: true,
          moodsLoader: ({bool forceRefresh = false}) async =>
              const ExploreCacheResult(
            data: [
              ExploreMoodGroup(
                title: 'Moods & moments',
                items: [
                  ExploreMoodCategory(
                    title: 'Focus',
                    browseId: 'FEmusic_moods_and_genres_category',
                    params: 'p1',
                    colorValue: 0xFF7B4DFF,
                  ),
                ],
              ),
            ],
            fromCache: false,
            isStale: false,
          ),
          chartsLoader: ({bool forceRefresh = false}) async =>
              const ExploreCacheResult(
            data: ExploreChartsData(
              regionCode: 'IN',
              regionLabel: 'India',
              songs: [
                ExploreChartTrack(
                  videoId: 'v1',
                  title: 'Chart Song',
                  artist: 'Chart Artist',
                  thumbnail: '',
                ),
              ],
              videos: [],
              artists: [],
            ),
            fromCache: true,
            isStale: true,
            showingSavedFallback: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Moods & genres'), findsOneWidget);
    expect(find.text('Focus'), findsOneWidget);
    expect(find.text('Trending in India'), findsOneWidget);
    expect(find.text('Showing saved results'), findsOneWidget);
  });

  testWidgets('ExploreScreen shows clear retry state when all sections empty',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ExploreScreen(
          disableCache: true,
          moodsLoader: ({bool forceRefresh = false}) async =>
              const ExploreCacheResult(
            data: [],
            fromCache: false,
            isStale: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Could not load Explore right now'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });
}
