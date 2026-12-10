import 'dart:io';

import 'package:bayan/core/app_info.dart';
import 'package:bayan/presentation/widgets/app_update_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// `pubspec.yaml` is the single source of truth. The release workflow reads
/// it, and it must never drift from the fallback in [AppInfo] that a plain
/// `flutter run` shows, otherwise the number printed in the settings screen
/// would lie about the installed build.
void main() {
  test('AppInfo matches the version in pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match =
        RegExp(r'^version:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)\s*$', multiLine: true)
            .firstMatch(pubspec);
    expect(match, isNotNull, reason: 'pubspec.yaml needs a `version: X.Y.Z+B` line');
    final base = '${match!.group(1)}.${match.group(2)}.${match.group(3)}';
    final build = int.parse(match.group(4)!);

    expect(AppInfo.version, base);
    expect(AppInfo.buildNumber, build);
    expect(AppInfo.fullVersion, '$base+$build');
    expect(AppInfo.tag, 'bayan-v$base');
    // The build number is the Android versionCode: it may never be zero.
    expect(AppInfo.buildNumber, greaterThan(0));
  });

  test('the update panel prints the installed version and opens the release page',
      () async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: SingleChildScrollView(child: AppUpdatePanel())),
        ),
      ),
    );

    expect(find.byKey(const ValueKey<String>(AppUpdatePanel.versionKey)),
        findsOneWidget);
    expect(find.text(AppInfo.fullVersion), findsOneWidget);
    expect(find.text('فتح صفحة تحديث التطبيق'), findsOneWidget);
    expect(
      AppInfo.releasesUrl,
      'https://github.com/techtouchAI/Arabic-1s/releases/latest',
    );
  });

  test('the update panel fits a 320 dp phone without overflowing', () async {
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
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
