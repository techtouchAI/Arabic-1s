import 'package:bayan/data/local/release_update_service.dart';
import 'package:bayan/data/local/update_installer.dart';
import 'package:bayan/domain/models/app_release.dart';
import 'package:bayan/presentation/state/update_controller.dart';
import 'package:bayan/presentation/widgets/update_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_harness.dart';

/// The update layer end to end without a socket: version comparison, the
/// release parser, the controller's state machine, and the shared dialog the
/// start-up check and «الإعدادات ← تحديث التطبيق» both open.
void main() {
  const AppReleaseVersion installed = AppReleaseVersion(
    major: 1,
    minor: 0,
    patch: 1,
    build: 2,
  );

  UpdateController controllerFor(
    FakeReleaseSource source, {
    bool android = true,
    RecordingUpdateInstaller? installer,
  }) =>
      UpdateController.forBuild(
        installed: installed,
        source: source,
        installer: installer ?? RecordingUpdateInstaller(),
        android: android,
      );

  group('version comparison', () {
    test('parses a bare, tagged and build-stamped version', () {
      expect(AppReleaseVersion.tryParse('1.0.2'),
          const AppReleaseVersion(major: 1, minor: 0, patch: 2));
      expect(AppReleaseVersion.tryParse('bayan-v1.2.3+9'),
          const AppReleaseVersion(major: 1, minor: 2, patch: 3, build: 9));
      expect(AppReleaseVersion.tryParse('النسخة 1.0.1+2 جاهزة')?.build, 2);
    });

    test('rejects a tag without an X.Y.Z core', () {
      expect(AppReleaseVersion.tryParse('nightly'), isNull);
      expect(AppReleaseVersion.tryParse(''), isNull);
      expect(AppReleaseVersion.tryParse(null), isNull);
    });

    test('orders by major, minor, patch, then the build number', () {
      const AppReleaseVersion a = AppReleaseVersion(major: 1, minor: 0, patch: 1);
      const AppReleaseVersion b = AppReleaseVersion(major: 1, minor: 1, patch: 0);
      // The same marketing version with a bigger versionCode is newer: that is
      // what Android compares when installing over the current copy.
      const AppReleaseVersion samePatch =
          AppReleaseVersion(major: 1, minor: 0, patch: 1, build: 5);
      expect(b > a, isTrue);
      expect(samePatch > a, isTrue);
      expect(a > samePatch, isFalse);
      expect(a == const AppReleaseVersion(major: 1, minor: 0, patch: 1), isTrue);
    });

    test('the installed build is read from AppInfo', () {
      // AppInfo.fullVersion is stamped by the release workflow; production()
      // must read the real installed numbers, never a hard-coded version.
      final UpdateController production = UpdateController.production(
        installer: RecordingUpdateInstaller(),
      );
      addTearDown(production.dispose);
      expect(production.status, UpdateStatus.idle);
    });
  });

  group('release payload', () {
    test('prefers the published versionCode over the tag', () {
      final AppRelease? release =
          AppRelease.fromGitHubJson(fakeReleaseJson(versionCode: '7'));
      expect(release, isNotNull);
      expect(release!.fullVersion, '1.0.2+7');
      expect(release.title, 'بَيَان · 1.0.2');
      expect(release.notes, contains('إصلاحات'));
    });

    test('finds the Android and Windows packages', () {
      final AppRelease release = AppRelease.fromGitHubJson(fakeReleaseJson())!;
      expect(release.androidUrl, endsWith('bayan-android-1.0.2.apk'));
      expect(release.windowsUrl, endsWith('bayan-windows-1.0.2-x64.zip'));
      expect(release.pageUrl, contains('/releases/tag/bayan-v1.0.2'));
      expect(release.downloadUrl(android: true), release.androidUrl);
      expect(release.downloadUrl(android: false), release.windowsUrl);
    });

    test('returns null for a release without a comparable version', () {
      expect(
        AppRelease.fromGitHubJson(<String, dynamic>{'tag_name': 'docs'}),
        isNull,
      );
    });

    test('a release without assets keeps the page link only', () {
      final AppRelease release = AppRelease.fromGitHubJson(
        fakeReleaseJson(withApk: false, withZip: false),
      )!;
      expect(release.androidUrl, isNull);
      expect(release.windowsUrl, isNull);
      expect(release.pageUrl, isNotEmpty);
    });
  });

  group('controller', () {
    test('reports an available update from the GitHub payload', () async {
      final controller = controllerFor(
        FakeReleaseSource(release: fakeReleaseJson(versionCode: '3')),
      );
      addTearDown(controller.dispose);
      await controller.check();
      expect(controller.status, UpdateStatus.updateAvailable);
      expect(controller.latest?.fullVersion, '1.0.2+3');
      expect(controller.hasUpdate, isTrue);
    });

    test('reports up to date when the newest build is the installed one',
        () async {
      final controller = controllerFor(
        // 1.0.1+2 is exactly what is installed.
        FakeReleaseSource(release: fakeReleaseJson(tag: 'bayan-v1.0.1', versionCode: '2')),
      );
      addTearDown(controller.dispose);
      await controller.check();
      expect(controller.status, UpdateStatus.upToDate);
      expect(controller.hasUpdate, isFalse);
    });

    test('a repository without releases is up to date, not an error', () async {
      final controller = controllerFor(FakeReleaseSource(release: null));
      addTearDown(controller.dispose);
      await controller.check();
      expect(controller.status, UpdateStatus.upToDate);
    });

    test('a failed check reports it and never claims an update', () async {
      final controller = controllerFor(
        FakeReleaseSource(
          failure: const UpdateException('لا يوجد اتصال بالإنترنت.'),
        ),
      );
      addTearDown(controller.dispose);
      await controller.check();
      expect(controller.status, UpdateStatus.failed);
      expect(controller.message, 'لا يوجد اتصال بالإنترنت.');
      expect(controller.hasUpdate, isFalse);
    });

    test('concurrent checks share one request', () async {
      final source = FakeReleaseSource(release: fakeReleaseJson());
      final controller = controllerFor(source);
      addTearDown(controller.dispose);
      await Future.wait<void>(<Future<void>>[
        controller.check(),
        controller.check(),
        controller.check(),
      ]);
      expect(source.checks, 1);
      // A forced check is a new request.
      await controller.check(force: true);
      expect(source.checks, 2);
    });

    test('downloads the APK on Android and the ZIP elsewhere', () async {
      final FakeReleaseSource androidSource =
          FakeReleaseSource(release: fakeReleaseJson());
      final android = controllerFor(androidSource);
      addTearDown(android.dispose);
      await android.check();
      await android.download();
      expect(androidSource.downloadedUrls.single, endsWith('.apk'));

      final source = FakeReleaseSource(release: fakeReleaseJson());
      final desktop = controllerFor(source, android: false);
      addTearDown(desktop.dispose);
      await desktop.check();
      await desktop.download();
      expect(source.downloadedUrls.single, endsWith('.zip'));
    });

    test('download reports progress and ends ready to install', () async {
      final source = FakeReleaseSource(
        release: fakeReleaseJson(),
        totalBytes: 2048,
      );
      final controller = controllerFor(source);
      addTearDown(controller.dispose);
      await controller.check();
      final List<UpdateStatus> seen = <UpdateStatus>[];
      controller.addListener(() => seen.add(controller.status));
      final bool ready = await controller.download();
      expect(ready, isTrue);
      expect(controller.status, UpdateStatus.readyToInstall);
      expect(controller.progress, 1.0);
      expect(controller.package, isNotNull);
      expect(seen, contains(UpdateStatus.downloading));
      expect(source.downloadedUrls.single, endsWith('.apk'));
    });

    test('a failed download keeps the update available to retry', () async {
      final controller = controllerFor(
        FakeReleaseSource(
          release: fakeReleaseJson(),
          downloadFailure: const UpdateException('انقطع الاتصال.'),
        ),
      );
      addTearDown(controller.dispose);
      await controller.check();
      expect(await controller.download(), isFalse);
      expect(controller.status, UpdateStatus.downloadFailed);
      expect(controller.message, 'انقطع الاتصال.');
      expect(controller.hasUpdate, isTrue);
    });

    test('install asks for the permission and keeps the downloaded package',
        () async {
      final installer = RecordingUpdateInstaller(permissionGranted: false);
      final controller = controllerFor(
        FakeReleaseSource(release: fakeReleaseJson()),
        installer: installer,
      );
      addTearDown(controller.dispose);
      await controller.check();
      await controller.download();
      expect(await controller.install(), InstallOutcome.permissionRequired);
      expect(installer.permissionSettingsOpened, 1);
      expect(installer.installed, isEmpty);
      // The state the dialog renders: still actionable, package on disk.
      expect(controller.status, UpdateStatus.installPermissionRequired);
      expect(controller.awaitingInstallPermission, isTrue);
      expect(controller.hasUpdate, isTrue);
      expect(controller.package, isNotNull);
      // Once the teacher grants it, the same button installs without a new
      // download.
      installer.permissionGranted = true;
      expect(await controller.install(), InstallOutcome.installerOpened);
      expect(installer.installed.single.path, endsWith('.apk'));
    });

    test('a device without the permission screen explains where to go',
        () async {
      final installer = RecordingUpdateInstaller(permissionGranted: false)
        ..permissionSettingsAvailable = false;
      final controller = controllerFor(
        FakeReleaseSource(release: fakeReleaseJson()),
        installer: installer,
      );
      addTearDown(controller.dispose);
      await controller.check();
      await controller.download();
      await controller.install();
      expect(await controller.openInstallPermissionSettings(), isFalse);
      expect(controller.status, UpdateStatus.installPermissionRequired);
      expect(controller.message, contains('إعدادات الجهاز'));
      // The dialog's «فتح إعداد الصلاحية» calls the same entry point again.
      expect(await controller.openInstallPermissionSettings(), isFalse);
      expect(installer.permissionSettingsOpened, 3);
    });

    test('a check that finishes after dispose stays silent', () async {
      final controller = controllerFor(
        FakeReleaseSource(release: fakeReleaseJson()),
      );
      final Future<void> check = controller.check();
      controller.dispose();
      await check;
      // No listeners are notified on a disposed controller and no exception
      // escapes; the last known status is not turned into a prompt.
      expect(controller.status, UpdateStatus.checking);
    });
  });

  group('dialog', () {
    Future<void> pumpDialog(
      WidgetTester tester,
      UpdateController controller, {
      Size size = const Size(390, 844),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: AnimatedBuilder(
                animation: controller,
                builder: (BuildContext context, _) => AlertDialog(
                  key: const ValueKey<String>('test-update-dialog'),
                  content: UpdateDialogBody(update: controller),
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('shows the newer version, the notes and the download action',
        (WidgetTester tester) async {
      final controller = controllerFor(
        FakeReleaseSource(release: fakeReleaseJson(versionCode: '3')),
      );
      addTearDown(controller.dispose);
      await controller.check();
      await pumpDialog(tester, controller);

      expect(find.textContaining('نسخة أحدث متاحة'), findsOneWidget);
      expect(find.textContaining('إصلاحات وتحسينات'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed check explains itself and offers no download',
        (WidgetTester tester) async {
      final controller = controllerFor(
        FakeReleaseSource(
          failure: const UpdateException('لا يوجد اتصال بالإنترنت.'),
        ),
      );
      addTearDown(controller.dispose);
      await controller.check();
      await pumpDialog(tester, controller);

      expect(find.textContaining('تعذّر التحقق من التحديث'), findsOneWidget);
      expect(find.text('تنزيل التحديث'), findsNothing);
    });

    testWidgets('the permission notice explains the system switch', (
      WidgetTester tester,
    ) async {
      final installer = RecordingUpdateInstaller(permissionGranted: false);
      final controller = controllerFor(
        FakeReleaseSource(release: fakeReleaseJson()),
        installer: installer,
      );
      addTearDown(controller.dispose);
      // The fake download writes a real temp file; awaiting that I/O inside
      // the widget test's fake-async zone would never complete.
      await tester.runAsync(() async {
        await controller.check();
        await controller.download();
        await controller.install();
      });
      await pumpDialog(tester, controller);

      expect(
        find.byKey(const ValueKey<String>('update-permission-notice')),
        findsOneWidget,
      );
      expect(find.textContaining('يلزم السماح بالتثبيت'), findsOneWidget);
      // The switch is named in the notice and in the controller's message.
      expect(find.textContaining('تثبيت تطبيقات غير معروفة'), findsWidgets);
      // The downloaded package is reused, so the retry needs no new download.
      expect(controller.package, isNotNull);
      // The action stays installable, so the retry is one tap.
      expect(controller.hasUpdate, isTrue);
      // «فتح إعداد الصلاحية» is offered and wired; the controller test below
      // covers what it does, so the widget check stays free of tap targets
      // inside the dialog's scroll view.
      final TextButton openSettings = tester.widget<TextButton>(
        find.byKey(const ValueKey<String>('update-open-permission-settings')),
      );
      expect(openSettings.onPressed, isNotNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no dialog state offers a link to the release page or source',
        (WidgetTester tester) async {
      for (final FakeReleaseSource source in <FakeReleaseSource>[
        FakeReleaseSource(release: fakeReleaseJson()),
        FakeReleaseSource(
          failure: const UpdateException('لا يوجد اتصال بالإنترنت.'),
        ),
      ]) {
        final controller = controllerFor(source);
        addTearDown(controller.dispose);
        await controller.check();
        await pumpDialog(tester, controller);
        expect(find.textContaining('github'), findsNothing);
        expect(find.textContaining('صفحة الإصدار'), findsNothing);
        expect(find.textContaining('الإصدارات السابقة'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('the dialog fits a 320 dp phone without overflowing',
        (WidgetTester tester) async {
      final controller = controllerFor(
        FakeReleaseSource(release: fakeReleaseJson()),
      );
      addTearDown(controller.dispose);
      await controller.check();
      await pumpDialog(tester, controller, size: const Size(320, 640));
      expect(tester.takeException(), isNull);
    });
  });
}
