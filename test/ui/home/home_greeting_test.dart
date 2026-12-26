import 'package:flutter_test/flutter_test.dart';
import 'package:ember/ui/home/home_screen.dart';

void main() {
  group('greetingForTime boundaries', () {
    test('5:00 - 11:59 returns Good morning', () {
      expect(greetingForTime(DateTime(2026, 12, 16, 5, 0)), 'Good morning');
      expect(greetingForTime(DateTime(2026, 12, 16, 11, 59)), 'Good morning');
    });

    test('12:00 - 16:59 returns Good afternoon', () {
      expect(greetingForTime(DateTime(2026, 12, 16, 12, 0)), 'Good afternoon');
      expect(
          greetingForTime(DateTime(2026, 12, 16, 16, 59)), 'Good afternoon');
    });

    test('17:00 - 20:59 returns Good evening', () {
      expect(greetingForTime(DateTime(2026, 12, 16, 17, 0)), 'Good evening');
      expect(greetingForTime(DateTime(2026, 12, 16, 20, 59)), 'Good evening');
    });

    test('21:00 - 4:59 returns Good night', () {
      expect(greetingForTime(DateTime(2026, 12, 16, 21, 0)), 'Good night');
      expect(greetingForTime(DateTime(2026, 12, 16, 23, 59)), 'Good night');
      expect(greetingForTime(DateTime(2026, 12, 16, 0, 0)), 'Good night');
      expect(greetingForTime(DateTime(2026, 12, 16, 4, 59)), 'Good night');
    });
  });
}
