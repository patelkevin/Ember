import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'package:ember/controllers/player_controller.dart';
import 'package:ember/ui/shell/floating_nav_bar.dart';
import 'package:ember/ui/widgets/mini_player.dart';

class _FakePlayerController extends GetxController
    implements PlayerController {
  @override
  final currentSong = Rxn<MediaItem>();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    Get.testMode = true;
    Get.put<PlayerController>(_FakePlayerController());
  });

  tearDown(Get.reset);

  testWidgets(
      'ScreenWithMiniPlayer clears viewPadding.bottom + kDockInset even when padding.bottom is 0',
      (tester) async {
    const viewBottom = 28.0;
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(400, 800),
            padding: EdgeInsets.zero,
            viewPadding: EdgeInsets.only(bottom: viewBottom),
          ),
          child: Scaffold(
            body: ScreenWithMiniPlayer(
              reserveSpace: true,
              child: SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final miniPlayerPadding = tester.widget<Padding>(
      find
          .ancestor(
            of: find.byType(MiniPlayer),
            matching: find.byType(Padding),
          )
          .first,
    );
    expect(
      miniPlayerPadding.padding,
      const EdgeInsets.only(bottom: viewBottom + kDockInset),
    );
  });
}
