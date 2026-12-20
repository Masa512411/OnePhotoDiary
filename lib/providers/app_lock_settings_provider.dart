import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'auth_provider.dart';

/// アプリロックの設定
class AppLockSettings {
  /// アプリロックを使うか
  final bool enabled;

  /// この時間以上バックグラウンドにいたら再ロックする
  final Duration lockAfter;

  const AppLockSettings({required this.enabled, required this.lockAfter});

  AppLockSettings copyWith({bool? enabled, Duration? lockAfter}) =>
      AppLockSettings(
        enabled: enabled ?? this.enabled,
        lockAfter: lockAfter ?? this.lockAfter,
      );

  /// 既定はロックあり・1分（設定画面を追加する前と同じ挙動）
  static const defaultSettings = AppLockSettings(
    enabled: true,
    lockAfter: RelockTimer.lockAfter,
  );

  /// 再ロックまでの時間の選択肢
  static const lockAfterOptions = [
    Duration.zero,
    Duration(minutes: 1),
    Duration(minutes: 5),
    Duration(minutes: 15),
  ];
}

/// アプリロック設定の保存先（テストで読み書きの失敗を再現できるようにする）
final appLockStorageProvider = Provider<FlutterSecureStorage>(
  (ref) => const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  ),
);

class AppLockSettingsNotifier extends Notifier<AppLockSettings> {
  static const _enabledKey = 'app_lock_enabled';
  static const _lockAfterKey = 'app_lock_after_seconds';

  FlutterSecureStorage get _storage => ref.read(appLockStorageProvider);

  final _ready = Completer<void>();

  /// 保存済みの設定の読み込みが終わったか
  bool get isLoaded => _ready.isCompleted;

  /// 保存済みの設定の読み込みを待つ（失敗した場合も完了する）
  Future<void> get ready => _ready.future;

  @override
  AppLockSettings build() {
    _load();
    return AppLockSettings.defaultSettings;
  }

  Future<void> _load() async {
    try {
      final enabledStr = await _storage.read(key: _enabledKey);
      final secondsStr = await _storage.read(key: _lockAfterKey);
      // 明示的にオフにした場合だけロックを外す
      final enabled = enabledStr != 'false';
      final seconds = int.tryParse(secondsStr ?? '');
      final lockAfter = AppLockSettings.lockAfterOptions.firstWhere(
        (d) => d.inSeconds == seconds,
        orElse: () => AppLockSettings.defaultSettings.lockAfter,
      );
      state = AppLockSettings(enabled: enabled, lockAfter: lockAfter);
    } catch (e) {
      // 読み込めない場合はロックする側に倒す（既定値のまま）
      debugPrint('アプリロック設定の読み込みに失敗しました: $e');
    } finally {
      _ready.complete();
    }
  }

  /// アプリロックのオン/オフを切り替える。変更した場合はtrue
  /// オフにするときは他人が勝手に外せないよう端末認証を求め、
  /// 認証できなかった場合は変更しない
  Future<bool> setEnabled(bool enabled) async {
    if (enabled == state.enabled) return false;
    if (!enabled &&
        !await ref
            .read(authProvider.notifier)
            .confirmIdentity('アプリロックをオフにするには認証してください')) {
      return false;
    }
    await _storage.write(key: _enabledKey, value: enabled.toString());
    state = state.copyWith(enabled: enabled);
    return true;
  }

  Future<void> setLockAfter(Duration lockAfter) async {
    await _storage.write(
      key: _lockAfterKey,
      value: lockAfter.inSeconds.toString(),
    );
    state = state.copyWith(lockAfter: lockAfter);
  }
}

final appLockSettingsProvider =
    NotifierProvider<AppLockSettingsNotifier, AppLockSettings>(
      () => AppLockSettingsNotifier(),
    );
