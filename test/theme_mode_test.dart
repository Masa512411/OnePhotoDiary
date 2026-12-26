import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:one_photo_diary/main.dart';
import 'package:one_photo_diary/providers/auth_provider.dart';
import 'package:one_photo_diary/providers/calendar_provider.dart';
import 'package:one_photo_diary/providers/photo_provider.dart';
import 'package:one_photo_diary/providers/reminder_provider.dart';
import 'package:one_photo_diary/providers/theme_mode_provider.dart';
import 'package:one_photo_diary/screens/app_lock_gate.dart';
import 'package:one_photo_diary/screens/auth_screen.dart';
import 'package:one_photo_diary/screens/camera_screen.dart';
import 'package:one_photo_diary/screens/editor_screen.dart';
import 'package:one_photo_diary/screens/gallery_screen.dart';
import 'package:one_photo_diary/screens/home_screen.dart';
import 'package:one_photo_diary/screens/selection_screen.dart';
import 'package:one_photo_diary/screens/settings_screen.dart';
import 'package:one_photo_diary/theme.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'helpers/fake_documents.dart';
import 'helpers/fake_local_auth.dart';
import 'helpers/fake_notifications.dart';
import 'helpers/fake_secure_storage.dart';

/// ストレージ・ファイルに触れないPhotoNotifier
class _FakePhotoNotifier extends PhotoNotifier {
  _FakePhotoNotifier(this.initial);

  final List<File> initial;

  @override
  List<File> build() => initial;

  @override
  Future<void> reload() async {}
}

/// WCAGのコントラスト比
double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final (hi, lo) = la > lb ? (la, lb) : (lb, la);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  setUpAll(() => initializeDateFormatting('ja_JP'));

  setUp(() {
    setUpFakeDocumentsDirectory();
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('テーマ設定の保存', () {
    test('既定は「端末の設定に合わせる」', () async {
      expect(await loadSavedThemeMode(), ThemeMode.system);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(themeModeProvider), ThemeMode.system);
    });

    test('選んだテーマを保存し、次回起動時に読み込める', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container
          .read(themeModeProvider.notifier)
          .setThemeMode(ThemeMode.dark);
      expect(container.read(themeModeProvider), ThemeMode.dark);
      expect(await loadSavedThemeMode(), ThemeMode.dark);

      // 起動時は main で読み込んだ値で初期化する
      final restarted = ProviderContainer(
        overrides: [
          initialThemeModeProvider.overrideWithValue(
            await loadSavedThemeMode(),
          ),
        ],
      );
      addTearDown(restarted.dispose);
      expect(restarted.read(themeModeProvider), ThemeMode.dark);
    });

    test('不明な値や読み込みの失敗は「端末の設定に合わせる」として扱う', () async {
      FlutterSecureStorage.setMockInitialValues({'theme_mode': 'sepia'});
      expect(await loadSavedThemeMode(), ThemeMode.system);

      FlutterSecureStorage.setMockInitialValues({'theme_mode': 'light'});
      expect(await loadSavedThemeMode(), ThemeMode.light);
      final failing = FakeSecureStorage()..failRead('theme_mode');
      expect(await loadSavedThemeMode(failing), ThemeMode.system);
    });

    test('素早く切り替えても最後に選んだテーマが保存される', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(themeModeProvider.notifier);
      notifier.setThemeMode(ThemeMode.dark);
      notifier.setThemeMode(ThemeMode.light);
      await notifier.setThemeMode(ThemeMode.system);
      expect(container.read(themeModeProvider), ThemeMode.system);
      expect(await loadSavedThemeMode(), ThemeMode.system);
    });

    test('保存に失敗しても表示は切り替わる', () async {
      final storage = FakeSecureStorage()..writeFailures.add('theme_mode');
      final container = ProviderContainer(
        overrides: [themeModeStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(container.dispose);
      await container
          .read(themeModeProvider.notifier)
          .setThemeMode(ThemeMode.dark);
      expect(container.read(themeModeProvider), ThemeMode.dark);
      expect(await loadSavedThemeMode(), ThemeMode.system);
    });
  });

  group('アプリへの反映', () {
    late ProviderContainer container;

    Future<void> pumpApp(WidgetTester tester, ThemeMode initial) async {
      container = ProviderContainer(
        overrides: [
          initialThemeModeProvider.overrideWithValue(initial),
          localAuthProvider.overrideWithValue(
            // 認証の結果を返さず、ロック画面のままにする
            FakeLocalAuthentication()..pendingAuth = Completer<bool>(),
          ),
          notificationServiceProvider.overrideWithValue(
            FakeNotificationService(),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: const MyApp()),
      );
      await tester.pump();
    }

    MaterialApp materialApp(WidgetTester tester) =>
        tester.widget<MaterialApp>(find.byType(MaterialApp));

    Brightness brightnessOf(WidgetTester tester) =>
        Theme.of(tester.element(find.byType(AppLockGate))).brightness;

    testWidgets('保存済みのテーマで起動し、変更するとすぐ反映される', (tester) async {
      await pumpApp(tester, ThemeMode.dark);
      expect(materialApp(tester).themeMode, ThemeMode.dark);
      expect(materialApp(tester).darkTheme?.brightness, Brightness.dark);
      expect(brightnessOf(tester), Brightness.dark);

      await container
          .read(themeModeProvider.notifier)
          .setThemeMode(ThemeMode.light);
      // 認証中のインジケーターが動き続けるので、テーマの切り替えアニメーション分だけ進める
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(materialApp(tester).themeMode, ThemeMode.light);
      expect(brightnessOf(tester), Brightness.light);
    });

    testWidgets('「端末の設定に合わせる」では端末のダークモードに従う', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await pumpApp(tester, ThemeMode.system);
      expect(materialApp(tester).themeMode, ThemeMode.system);
      expect(brightnessOf(tester), Brightness.dark);
    });

    testWidgets('ステータスバー・ナビゲーションバーのアイコンをテーマに合わせる', (tester) async {
      await pumpApp(tester, ThemeMode.dark);
      final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
        find.byType(AnnotatedRegion<SystemUiOverlayStyle>).first,
      );
      expect(region.value.statusBarIconBrightness, Brightness.light);
      expect(region.value.systemNavigationBarIconBrightness, Brightness.light);
      expect(
        buildAppTheme(Brightness.dark).appBarTheme.systemOverlayStyle
            ?.statusBarIconBrightness,
        Brightness.light,
      );
      expect(
        buildAppTheme(Brightness.light).appBarTheme.systemOverlayStyle
            ?.statusBarIconBrightness,
        Brightness.dark,
      );
    });
  });

  group('ダークテーマでの表示', () {
    final darkTheme = buildAppTheme(Brightness.dark);
    final surface = darkTheme.colorScheme.surface;

    Future<void> pumpDark(
      WidgetTester tester,
      Widget home, {
      List<Override> overrides = const [],
    }) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides,
          child: MaterialApp(
            theme: buildAppTheme(Brightness.light),
            darkTheme: darkTheme,
            themeMode: ThemeMode.dark,
            home: home,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    /// 実際に描画される文字色が背景と見分けられるか
    void expectReadable(WidgetTester tester, String text, {double min = 3}) {
      final rich = tester.widget<RichText>(
        find.descendant(of: find.text(text), matching: find.byType(RichText)),
      );
      final color = rich.text.style?.color;
      expect(color, isNotNull, reason: text);
      // 半透明の文字は背景に重ねた色で比べる
      final shown = Color.alphaBlend(color!, surface);
      expect(
        _contrast(shown, surface),
        greaterThanOrEqualTo(min),
        reason: '「$text」の文字色が背景と見分けにくい',
      );
    }

    testWidgets('ホーム（記録あり）', (tester) async {
      final now = DateTime(2026, 12, 17, 9);
      const dateKey = '2026-12-17';
      FlutterSecureStorage.setMockInitialValues({
        'diary_dates': jsonEncode([dateKey]),
        'diary_$dateKey': jsonEncode({
          'photo': 'a.jpg',
          'caption': '今日の一言',
          'date': dateKey,
        }),
      });
      await pumpDark(
        tester,
        const HomeScreen(),
        overrides: [calendarClockProvider.overrideWithValue(() => now)],
      );
      expect(tester.takeException(), isNull);
      expectReadable(tester, '今日の一言', min: 7);
      expectReadable(tester, '2026年12月17日 (木)');
      // カレンダーの日付（平日・週末）・曜日
      expectReadable(tester, '16');
      expectReadable(tester, '13');
      expectReadable(tester, '月');
      expectReadable(tester, '週表示');
    });

    testWidgets('ホーム（記録なし・未選択の写真あり）', (tester) async {
      await pumpDark(
        tester,
        const HomeScreen(),
        overrides: [
          pendingPhotosProvider.overrideWith(
            () => _FakePhotoNotifier([File('missing.jpg')]),
          ),
        ],
      );
      expect(tester.takeException(), isNull);
      expectReadable(tester, 'この日の記録はありません');
      expectReadable(
        tester,
        '今日の写真が未選択です\nタップして「今日の一枚」を選びましょう',
        min: 4.5,
      );
    });

    testWidgets('設定', (tester) async {
      PackageInfo.setMockInitialValues(
        appName: 'しおり日記',
        packageName: 'io.github.masa512411.shiori',
        version: '1.2.3',
        buildNumber: '45',
        buildSignature: '',
      );
      await pumpDark(
        tester,
        const SettingsScreen(),
        overrides: [
          notificationServiceProvider.overrideWithValue(
            FakeNotificationService(),
          ),
          localAuthProvider.overrideWithValue(FakeLocalAuthentication()),
        ],
      );
      expect(tester.takeException(), isNull);
      expectReadable(tester, 'リマインダー');
      expectReadable(tester, 'その日にすでに記録済みの場合、通知はスキップされます。');
      expectReadable(tester, 'テーマ', min: 7);
    });

    testWidgets('ギャラリー（記録なし）', (tester) async {
      await pumpDark(tester, const GalleryScreen());
      expect(tester.takeException(), isNull);
      expectReadable(tester, 'まだ記録がありません');
    });

    testWidgets('撮影', (tester) async {
      await pumpDark(
        tester,
        const CameraScreen(),
        overrides: [
          pendingPhotosProvider.overrideWith(
            () => _FakePhotoNotifier([File('missing.jpg')]),
          ),
        ],
      );
      expect(tester.takeException(), isNull);
      expectReadable(tester, '枚撮影済み');
      expectReadable(tester, '今日の一枚を選ぶ');
    });

    testWidgets('写真の選択', (tester) async {
      await pumpDark(
        tester,
        SelectionScreen(photos: [File('missing.jpg')]),
      );
      expect(tester.takeException(), isNull);
      expectReadable(tester, '今日撮った写真から、一番残したいものを選んでください。');
    });

    testWidgets('編集', (tester) async {
      await pumpDark(
        tester,
        EditorScreen(selectedPhoto: File('missing.jpg'), date: '2026-12-01'),
      );
      expect(tester.takeException(), isNull);
      expectReadable(tester, 'この日の一言');
      expectReadable(tester, '2026年12月01日 (火)');
    });

    testWidgets('ロック画面は背景が不透明で、文字が読める', (tester) async {
      await pumpDark(
        tester,
        const AuthScreen(),
        overrides: [
          localAuthProvider.overrideWithValue(
            FakeLocalAuthentication(authResult: false),
          ),
        ],
      );
      expect(tester.takeException(), isNull);
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor?.a, 1.0);
      expect(
        scaffold.backgroundColor?.computeLuminance(),
        lessThan(0.1),
        reason: 'ダークではロック画面も暗い背景にする',
      );
      expectReadable(tester, 'しおり日記', min: 7);
    });
  });
}
