import 'package:flutter_test/flutter_test.dart';
import 'package:ember/controllers/font_controller.dart';
import 'package:ember/ui/theme/app_m3_theme.dart';

void main() {
  test('AppFont is locked to Google Sans only', () {
    expect(AppFont.values, [AppFont.googleSans]);
    expect(AppFont.fromId(null), AppFont.googleSans);
    expect(AppFont.fromId(''), AppFont.googleSans);
    expect(AppFont.fromId('roboto'), AppFont.googleSans);
    expect(AppFont.fromId('unknown_font'), AppFont.googleSans);
  });

  test('AppM3Theme applies Google Sans fontFamily cleanly', () {
    final theme = AppM3Theme.dark();
    expect(theme.textTheme.bodyMedium?.fontFamily, 'Google Sans');
  });
}
