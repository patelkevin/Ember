// controllers/font_controller.dart
//
// Locked to a single app typeface: Google Sans (uses device Google Sans when
// available, otherwise falls back cleanly to the platform sans-serif).

import 'package:flutter/material.dart';
import 'package:get/get.dart';

enum AppFont {
  googleSans(
    id: 'google_sans',
    label: 'Google Sans',
    subtitle: 'Default app typeface',
  );

  final String id;
  final String label;
  final String subtitle;

  const AppFont({
    required this.id,
    required this.label,
    required this.subtitle,
  });

  static AppFont fromId(String? raw) => AppFont.googleSans;

  TextTheme applyTextTheme(TextTheme base) =>
      base.apply(fontFamily: 'Google Sans');

  TextStyle previewStyle(TextStyle? base) =>
      (base ?? const TextStyle(fontSize: 16))
          .copyWith(fontFamily: 'Google Sans');
}

class FontController extends GetxController {
  static const String prefsKey = 'appFont';

  final Rx<AppFont> font = AppFont.googleSans.obs;

  void setFont(AppFont next) {
    // Locked to Google Sans only.
    font.value = AppFont.googleSans;
  }
}
