import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/features/settings/settings_page.dart';

void main() {
  test('Account settings shows the version of the app', () {
    final version = RegExp(
      r'^version: ([\d.]+)',
      multiLine: true,
    ).firstMatch(File('pubspec.yaml').readAsStringSync())![1];
    expect(appVersion, version);
  });
}
