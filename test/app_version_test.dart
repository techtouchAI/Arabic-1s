import 'dart:io';

import 'package:bayan/core/app_info.dart';
import 'package:bayan/core/utils/arabic_text.dart';
import 'package:bayan/presentation/widgets/app_update_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// `pubspec.yaml` is the single source of truth for the version: the release
/// workflow rewrites its `version:` line and stamps the same numbers into the
/// binary with `--dart-define`. The in-code defaults of [AppInfo] must not
/// drift from it, otherwise «الإعدادات ← تحديث التطبيق» would show a number
/// that no build ever used.
void main() {
  final RegExp versionLine =
      RegExp(r'^version:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)\s*$', multiLine: true);

  test('pubspec.yaml declares a parsable X.Y.Z+B version', () {
    final String pubspec = File('pubspec.yaml').readAsStringSync();
    expect(versionLine.hasMatch(pubspec), isTrue,
        reason: 'pubspec.yaml needs a single `version: X.Y.Z+B` line');
    final RegExpMatch match = versionLine.firstMatch(pubspec)!;
    expect(int.parse(match.group(4)!), greaterThan(0),
        reason: 'the Android versionCode after "+" must never be zero');
  });

  test('AppInfo matches pubspec.yaml', () {
    final RegExpMatch match =
        versionLine.firstMatch(File('pubspec.yaml').readAsStringSync())!;
    final String base = '${match.group(1)}.${match.group(2)}.${match.group(3)}';
    final int build = int.parse(match.group(4)!);

    expect(AppInfo.version, base);
    expect(AppInfo.buildNumber, build);
    expect(AppInfo.fullVersion, '$base+$build');
    expect(AppInfo.tag, 'bayan-v$base');
  });

  test('the release links point at the public releases page', () {
    expect(AppInfo.releasesUrl,
        'https://github.com/techtouchAI/Arabic-1s/releases/latest');
    expect(AppInfo.allReleasesUrl,
        'https://github.com/techtouchAI/Arabic-1s/releases');
  });

  testWidgets('the update panel shows the installed version and both actions',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: SingleChildScrollView(child: AppUpdatePanel())),
        ),
      ),
    );

    expect(
      find.byKey(const ValueKey<String>(AppUpdatePanel.versionKey)),
      findsOneWidget,
    );
    // The version is printed with Arabic-Indic digits, like the rest of the
    // interface.
    expect(find.text(toArabicDigits(AppInfo.fullVersion)), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>(AppUpdatePanel.openReleasesKey)),
      findsOneWidget,
    );
    expect(find.text('فتح صفحة تحديث التطبيق'), findsOneWidget);
    expect(find.text('الإصدارات السابقة'), findsOneWidget);
  });

  testWidgets('the update panel fits a 320 dp phone without overflowing',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(width: 320, child: AppUpdatePanel()),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
