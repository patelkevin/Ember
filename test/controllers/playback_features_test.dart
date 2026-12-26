import 'package:flutter_test/flutter_test.dart';
import 'package:ember/controllers/player_controller.dart';

void main() {
  group('PlayerController.sleepFadeVolume', () {
    test('stays at 1.0 before the 30-second fade window', () {
      expect(
        PlayerController.sleepFadeVolume(
          remaining: const Duration(seconds: 60),
        ),
        1.0,
      );
      expect(
        PlayerController.sleepFadeVolume(
          remaining: const Duration(seconds: 30),
        ),
        1.0,
      );
    });

    test('ramps linearly to 0.0 during the last 30 seconds', () {
      expect(
        PlayerController.sleepFadeVolume(
          remaining: const Duration(seconds: 15),
        ),
        closeTo(0.5, 0.001),
      );
      expect(
        PlayerController.sleepFadeVolume(
          remaining: const Duration(seconds: 6),
        ),
        closeTo(0.2, 0.001),
      );
    });

    test('clamps to 0.0 at or past zero', () {
      expect(
        PlayerController.sleepFadeVolume(remaining: Duration.zero),
        0.0,
      );
      expect(
        PlayerController.sleepFadeVolume(
          remaining: const Duration(seconds: -5),
        ),
        0.0,
      );
    });
  });

  group('PlayerController.speedSteps', () {
    test('covers 0.5x to 2.0x in ascending order including 1.0x', () {
      const steps = PlayerController.speedSteps;
      expect(steps.first, 0.5);
      expect(steps.last, 2.0);
      expect(steps, contains(1.0));
      for (var i = 1; i < steps.length; i++) {
        expect(steps[i], greaterThan(steps[i - 1]));
      }
    });
  });
}
