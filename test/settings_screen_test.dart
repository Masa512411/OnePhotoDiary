import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_photo_diary/providers/app_lock_settings_provider.dart';
import 'package:one_photo_diary/providers/auth_provider.dart';
import 'package:one_photo_diary/providers/reminder_provider.dart';
import 'package:one_photo_diary/providers/theme_mode_provider.dart';
import 'package:one_photo_diary/screens/settings_screen.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'helpers/fake_documents.dart';
import 'helpers/fake_local_auth.dart';
import 'helpers/fake_notifications.dart';

void main() {
  /// launcherに渡されたURLの記録
  late List<Uri> launched;
  late FakeLocalAuthentication auth;
  late ProviderContainer container;

  Future<void> pumpSettings(
    WidgetTester tester, [
    Future<bool> Function(Uri)? launcher,
  ]) async {
    container = ProviderContainer(
      overrides: [
        notificationServiceProvider.overrideWithValue(
          FakeNotificationService(),
        ),
        localAuthProvider.overrideWithValue(auth),
        urlLauncherProvider.overrideWithValue(
          launcher ??
              (url) async {
                launched.add(url);
                return true;
              },
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// 項目が画面内に入るまでスクロールしてタップする
  Future<void> tapTile(WidgetTester tester, String text) async {
    final tile = find.text(text);
    await tester.scrollUntilVisible(tile, 100);
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
  }

  Future<void> tapPrivacyPolicy(WidgetTester tester) =>
      tapTile(tester, 'プライバシーポリシー');

  Future<Map<String, String>> stored() =>
      const FlutterSecureStorage().readAll();

  final lockSwitch = find.widgetWithText(SwitchListTile, 'アプリロックを使う');

  setUp(() {
    setUpFakeDocumentsDirectory();
    FlutterSecureStorage.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'しおり日記',
      packageName: 'io.github.masa512411.shiori',
      version: '1.2.3',
      buildNumber: '45',
      buildSignature: '',
    );
    launched = [];
    auth = FakeLocalAuthentication();
  });

  group('テーマ', () {
    testWidgets('既定は「端末の設定に合わせる」で、選んだテーマを保存する', (tester) async {
      await pumpSettings(tester);
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, 'テーマ'),
          matching: find.text('端末の設定に合わせる'),
        ),
        findsOneWidget,
      );

      await tapTile(tester, 'テーマ');
      await tester.tap(find.text('ダーク'));
      await tester.pumpAndSettle();

      expect(container.read(themeModeProvider), ThemeMode.dark);
      expect((await stored())['theme_mode'], 'dark');
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, 'テーマ'),
          matching: find.text('ダーク'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('同じテーマを選んだ場合は保存し直さない', (tester) async {
      await pumpSettings(tester);

      await tapTile(tester, 'テーマ');
      await tester.tap(find.text('端末の設定に合わせる').last);
      await tester.pumpAndSettle();

      expect(container.read(themeModeProvider), ThemeMode.system);
      expect(await stored(), isNot(contains('theme_mode')));
    });
  });

  group('アプリロック', () {
    testWidgets('既定はオン・1分で表示する', (tester) async {
      await pumpSettings(tester);

      expect(tester.widget<SwitchListTile>(lockSwitch).value, isTrue);
      expect(find.text('1分'), findsOneWidget);
    });

    testWidgets('オフにすると端末認証を求め、成功したら保存する', (tester) async {
      await pumpSettings(tester);

      await tapTile(tester, 'アプリロックを使う');

      expect(auth.authenticateCalls, 1);
      expect(tester.widget<SwitchListTile>(lockSwitch).value, isFalse);
      expect((await stored())['app_lock_enabled'], 'false');
      // オフの間は再ロックまでの時間を変えられない
      expect(
        tester.widget<ListTile>(
          find.widgetWithText(ListTile, '再ロックまでの時間'),
        ).enabled,
        isFalse,
      );
    });

    testWidgets('認証に失敗したらオンのままにしてメッセージを表示する', (tester) async {
      auth.authResult = false;
      await pumpSettings(tester);

      await tapTile(tester, 'アプリロックを使う');

      expect(auth.authenticateCalls, 1);
      expect(tester.widget<SwitchListTile>(lockSwitch).value, isTrue);
      expect(find.text('認証できなかったため、アプリロックはオンのままです'), findsOneWidget);
      expect(await stored(), isNot(contains('app_lock_enabled')));
    });

    testWidgets('本人確認中はスイッチを無効にし、誤ったメッセージを出さない', (tester) async {
      auth.pendingAuth = Completer<bool>();
      await pumpSettings(tester);

      await tapTile(tester, 'アプリロックを使う');
      expect(tester.widget<SwitchListTile>(lockSwitch).onChanged, isNull);
      // 無効中の再タップは本人確認を重ねない
      await tester.tap(lockSwitch);
      await tester.pumpAndSettle();
      expect(auth.authenticateCalls, 1);
      expect(find.text('認証できなかったため、アプリロックはオンのままです'), findsNothing);

      auth.pendingAuth!.complete(true);
      await tester.pumpAndSettle();

      expect(tester.widget<SwitchListTile>(lockSwitch).value, isFalse);
      expect(tester.widget<SwitchListTile>(lockSwitch).onChanged, isNotNull);
      expect(find.text('認証できなかったため、アプリロックはオンのままです'), findsNothing);
    });

    testWidgets('オンに戻すときは認証しない', (tester) async {
      FlutterSecureStorage.setMockInitialValues({'app_lock_enabled': 'false'});
      await pumpSettings(tester);
      expect(tester.widget<SwitchListTile>(lockSwitch).value, isFalse);

      await tapTile(tester, 'アプリロックを使う');

      expect(auth.authenticateCalls, 0);
      expect(tester.widget<SwitchListTile>(lockSwitch).value, isTrue);
    });

    testWidgets('端末に画面ロックがなければ変更できず、理由を表示する', (tester) async {
      auth = FakeLocalAuthentication(deviceSupported: [false]);
      await pumpSettings(tester);
      await container.read(authProvider.notifier).authenticate();
      await tester.pumpAndSettle();

      expect(find.text('端末に画面ロックが設定されていないため利用できません'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(lockSwitch).onChanged, isNull);
      expect(
        tester.widget<ListTile>(
          find.widgetWithText(ListTile, '再ロックまでの時間'),
        ).enabled,
        isFalse,
      );
    });

    testWidgets('再ロックまでの時間を選んで保存する', (tester) async {
      await pumpSettings(tester);

      await tapTile(tester, '再ロックまでの時間');
      expect(find.text('30秒'), findsOneWidget);
      expect(find.text('15分'), findsOneWidget);
      expect(find.text('すぐ'), findsNothing);
      await tester.tap(find.text('5分'));
      await tester.pumpAndSettle();

      expect(find.text('5分'), findsOneWidget);
      expect(
        container.read(appLockSettingsProvider).lockAfter,
        const Duration(minutes: 5),
      );
      expect((await stored())['app_lock_after_seconds'], '300');
    });
  });

  group('このアプリについて', () {
    testWidgets('バージョンを表示する', (tester) async {
      await pumpSettings(tester);

      final version = find.text('1.2.3+45');
      await tester.scrollUntilVisible(version, 100);
      expect(version, findsOneWidget);
    });

    testWidgets('オープンソースライセンスをタップするとライセンス画面を開く', (tester) async {
      await pumpSettings(tester);

      await tapTile(tester, 'オープンソースライセンス');

      final page = tester.widget<LicensePage>(find.byType(LicensePage));
      expect(page.applicationName, 'しおり日記');
      expect(page.applicationVersion, '1.2.3+45');
    });

    testWidgets('お問い合わせをタップするとGitHub Issuesを開く', (tester) async {
      await pumpSettings(tester);

      await tapTile(tester, 'お問い合わせ');

      expect(launched, [
        Uri.parse('https://github.com/Masa512411/OnePhotoDiary/issues'),
      ]);
      expect(find.text('お問い合わせページを開けませんでした'), findsNothing);
    });

    testWidgets('お問い合わせページを開けなければメッセージを表示する', (tester) async {
      await pumpSettings(tester, (url) async => false);

      await tapTile(tester, 'お問い合わせ');

      expect(find.text('お問い合わせページを開けませんでした'), findsOneWidget);
    });
  });

  testWidgets('プライバシーポリシーをタップすると公開URLを開く', (tester) async {
    await pumpSettings(tester, (url) async {
      launched.add(url);
      return true;
    });

    await tapPrivacyPolicy(tester);

    expect(launched, [
      Uri.parse(
        'https://github.com/Masa512411/OnePhotoDiary/blob/main/docs/privacy_policy.md',
      ),
    ]);
    expect(find.text('プライバシーポリシーを開けませんでした'), findsNothing);
  });

  testWidgets('開けなかった場合はメッセージを表示する', (tester) async {
    await pumpSettings(tester, (url) async {
      launched.add(url);
      return false;
    });

    await tapPrivacyPolicy(tester);

    expect(launched, hasLength(1));
    expect(find.text('プライバシーポリシーを開けませんでした'), findsOneWidget);
  });

  testWidgets('launcherが例外を投げた場合もメッセージを表示する', (tester) async {
    await pumpSettings(tester, (url) async {
      launched.add(url);
      throw Exception('ブラウザがありません');
    });

    await tapPrivacyPolicy(tester);

    expect(launched, hasLength(1));
    expect(find.text('プライバシーポリシーを開けませんでした'), findsOneWidget);
  });
}
