import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_photo_diary/providers/app_lock_settings_provider.dart';
import 'package:one_photo_diary/providers/auth_provider.dart';

import 'helpers/fake_local_auth.dart';
import 'helpers/fake_secure_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeLocalAuthentication fake;
  late FakeSecureStorage storage;

  /// 設定を読み込み終えたコンテナを作る
  Future<ProviderContainer> createContainer() async {
    final c = ProviderContainer(
      overrides: [
        localAuthProvider.overrideWithValue(fake),
        appLockStorageProvider.overrideWithValue(storage),
      ],
    );
    addTearDown(c.dispose);
    c.read(appLockSettingsProvider);
    await c.read(appLockSettingsProvider.notifier).ready;
    return c;
  }

  Future<Map<String, String>> stored() =>
      const FlutterSecureStorage().readAll();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    fake = FakeLocalAuthentication();
    storage = FakeSecureStorage();
  });

  group('読み込み', () {
    test('未保存なら既定はオン・1分', () async {
      final c = await createContainer();

      final settings = c.read(appLockSettingsProvider);
      expect(settings.enabled, isTrue);
      expect(settings.lockAfter, const Duration(minutes: 1));
      expect(RelockTimer.lockAfter, const Duration(minutes: 1));
    });

    test('保存済みの設定を読み込む', () async {
      FlutterSecureStorage.setMockInitialValues({
        'app_lock_enabled': 'false',
        'app_lock_after_seconds': '900',
      });
      final c = await createContainer();

      final settings = c.read(appLockSettingsProvider);
      expect(settings.enabled, isFalse);
      expect(settings.lockAfter, const Duration(minutes: 15));
    });

    test('以前の「すぐ」（0秒）は30秒として読み込む', () async {
      FlutterSecureStorage.setMockInitialValues({
        'app_lock_after_seconds': '0',
      });
      final c = await createContainer();

      expect(
        c.read(appLockSettingsProvider).lockAfter,
        const Duration(seconds: 30),
      );
    });

    test('再ビルドしても例外にならず、保存済みの設定を読み直す', () async {
      final c = await createContainer();
      await const FlutterSecureStorage().write(
        key: 'app_lock_enabled',
        value: 'false',
      );

      c.invalidate(appLockSettingsProvider);
      c.read(appLockSettingsProvider);
      await c.notifier.ready;

      expect(c.read(appLockSettingsProvider).enabled, isFalse);
    });

    test('読み込み中に再ビルドしたら、古い読み込みの結果で上書きしない', () async {
      FlutterSecureStorage.setMockInitialValues({'app_lock_enabled': 'false'});
      final gated = _HeldSecureStorage()..hold = Completer<void>();
      final release = gated.hold!;
      final c = ProviderContainer(
        overrides: [
          localAuthProvider.overrideWithValue(fake),
          appLockStorageProvider.overrideWithValue(gated),
        ],
      );
      addTearDown(c.dispose);
      // 古い読み込みは「オフ」を読んだところで止めておく
      c.read(appLockSettingsProvider);
      final oldReady = c.notifier.ready;
      await pumpEventQueue();

      // その間にオンへ変わり、再ビルドされた読み込みが先に終わる
      gated.hold = null;
      await const FlutterSecureStorage().write(
        key: 'app_lock_enabled',
        value: 'true',
      );
      c.invalidate(appLockSettingsProvider);
      c.read(appLockSettingsProvider);
      await c.notifier.ready;
      expect(c.read(appLockSettingsProvider).enabled, isTrue);

      release.complete();
      await oldReady;

      expect(c.read(appLockSettingsProvider).enabled, isTrue);
    });

    test('選択肢にない時間は既定の1分にする', () async {
      FlutterSecureStorage.setMockInitialValues({
        'app_lock_after_seconds': '42',
      });
      final c = await createContainer();

      expect(
        c.read(appLockSettingsProvider).lockAfter,
        const Duration(minutes: 1),
      );
    });

    test('読み込みに失敗したらオフが保存されていてもオンにする', () async {
      FlutterSecureStorage.setMockInitialValues({'app_lock_enabled': 'false'});
      storage.failRead('app_lock_enabled');
      final c = await createContainer();

      expect(c.read(appLockSettingsProvider).enabled, isTrue);
    });
  });

  group('setEnabled', () {
    test('オフにするには認証が必要で、成功したら保存する', () async {
      final c = await createContainer();

      final changed = await c.notifier.setEnabled(false);

      expect(changed, AppLockToggleResult.changed);
      expect(fake.authenticateCalls, 1);
      expect(c.read(appLockSettingsProvider).enabled, isFalse);
      expect((await stored())['app_lock_enabled'], 'false');
      // 本人確認はロック状態を変えない
      expect(c.read(authProvider).status, AuthStatus.initial);
    });

    test('認証に失敗したら変更しない', () async {
      fake.authResult = false;
      final c = await createContainer();

      final changed = await c.notifier.setEnabled(false);

      expect(changed, AppLockToggleResult.notConfirmed);
      expect(c.read(appLockSettingsProvider).enabled, isTrue);
      expect(await stored(), isNot(contains('app_lock_enabled')));
    });

    test('認証がエラー・キャンセルなら変更しない', () async {
      fake.authError = PlatformException(code: 'UserCancel');
      final c = await createContainer();

      final changed = await c.notifier.setEnabled(false);

      expect(changed, AppLockToggleResult.notConfirmed);
      expect(c.read(appLockSettingsProvider).enabled, isTrue);
      expect(await stored(), isNot(contains('app_lock_enabled')));
    });

    test('本人確認中に再度オフにしようとしても無視し、確認も重ねない', () async {
      final c = await createContainer();
      fake.pendingAuth = Completer<bool>();

      final first = c.notifier.setEnabled(false);
      final second = await c.notifier.setEnabled(false);
      fake.pendingAuth!.complete(true);

      expect(second, AppLockToggleResult.busy);
      expect(await first, AppLockToggleResult.changed);
      expect(fake.authenticateCalls, 1);
      expect(c.read(appLockSettingsProvider).enabled, isFalse);
    });

    test('オンにするのは認証不要', () async {
      FlutterSecureStorage.setMockInitialValues({'app_lock_enabled': 'false'});
      final c = await createContainer();

      final changed = await c.notifier.setEnabled(true);

      expect(changed, AppLockToggleResult.changed);
      expect(fake.authenticateCalls, 0);
      expect(c.read(appLockSettingsProvider).enabled, isTrue);
      expect((await stored())['app_lock_enabled'], 'true');
    });

    test('保存に失敗したら変更しない', () async {
      storage.writeFailures.add('app_lock_enabled');
      final c = await createContainer();

      await expectLater(c.notifier.setEnabled(false), throwsException);

      expect(c.read(appLockSettingsProvider).enabled, isTrue);
    });
  });

  test('setLockAfterで時間を保存する', () async {
    final c = await createContainer();

    await c.notifier.setLockAfter(const Duration(minutes: 5));

    expect(
      c.read(appLockSettingsProvider).lockAfter,
      const Duration(minutes: 5),
    );
    expect((await stored())['app_lock_after_seconds'], '300');
  });

  group('AuthNotifier', () {
    test('オフなら認証せずにdisabledになる', () async {
      FlutterSecureStorage.setMockInitialValues({'app_lock_enabled': 'false'});
      final c = await createContainer();

      await c.read(authProvider.notifier).authenticate();

      expect(fake.authenticateCalls, 0);
      expect(c.read(authProvider).status, AuthStatus.disabled);
      expect(c.read(authProvider).isUnlocked, isTrue);
    });

    test('オフならlockしても解除されたまま', () async {
      FlutterSecureStorage.setMockInitialValues({'app_lock_enabled': 'false'});
      final c = await createContainer();
      await c.read(authProvider.notifier).authenticate();

      c.read(authProvider.notifier).lock();

      expect(c.read(authProvider).status, AuthStatus.disabled);
    });

    test('解除中にオフにしたらlockしても解除されたまま', () async {
      final c = await createContainer();
      await c.read(authProvider.notifier).authenticate();
      await c.notifier.setEnabled(false);

      c.read(authProvider.notifier).lock();

      expect(c.read(authProvider).status, AuthStatus.authenticated);
    });

    test('設定の読み込み前に認証を始めても、読み込みを待ってから判定する', () async {
      FlutterSecureStorage.setMockInitialValues({'app_lock_enabled': 'false'});
      final c = ProviderContainer(
        overrides: [
          localAuthProvider.overrideWithValue(fake),
          appLockStorageProvider.overrideWithValue(storage),
        ],
      );
      addTearDown(c.dispose);

      await c.read(authProvider.notifier).authenticate();

      expect(fake.authenticateCalls, 0);
      expect(c.read(authProvider).status, AuthStatus.disabled);
    });
  });
}

extension on ProviderContainer {
  AppLockSettingsNotifier get notifier =>
      read(appLockSettingsProvider.notifier);
}

/// 読み込んだ値を返すのを[hold]が完了するまで待たせるFlutterSecureStorage
class _HeldSecureStorage extends FakeSecureStorage {
  Completer<void>? hold;

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    final waitFor = hold;
    final value = await super.read(key: key);
    if (waitFor != null) await waitFor.future;
    return value;
  }
}
