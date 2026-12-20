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
  /// カメラ・ファイル選択・共有などからの復帰で毎回ロックされないよう、0秒（すぐ）は設けない
  static const lockAfterOptions = [
    Duration(seconds: 30),
    Duration(minutes: 1),
    Duration(minutes: 5),
    Duration(minutes: 15),
  ];
}

/// アプリロックのオン/オフを切り替えた結果
enum AppLockToggleResult {
  changed, // 切り替えた
  unchanged, // すでにその状態だった
  busy, // 本人確認中のため無視した
  notConfirmed, // 本人確認できなかったため変更しなかった
}

/// アプリロック設定の保存先（テストで読み書きの失敗を再現できるようにする）
final appLockStorageProvider = Provider<FlutterSecureStorage>(
  (ref) => const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  ),
);

class AppLockSettingsNotifier extends Notifier<AppLockSettings> {
  static const enabledKey = 'app_lock_enabled';
  static const lockAfterKey = 'app_lock_after_seconds';

  /// 保存に使うキー（再インストール時に既定へ戻すために公開する）
  static const storageKeys = [enabledKey, lockAfterKey];

  FlutterSecureStorage get _storage => ref.read(appLockStorageProvider);

  /// 再ビルドのたびに作り直す（読み込みごとに完了を知らせる）
  late Completer<void> _ready;

  /// 保存済みの設定の読み込みを待つ（失敗した場合も完了する）
  Future<void> get ready => _ready.future;

  @override
  AppLockSettings build() {
    final ready = Completer<void>();
    _ready = ready;
    _load(ready);
    return AppLockSettings.defaultSettings;
  }

  Future<void> _load(Completer<void> ready) async {
    try {
      final [enabledStr, secondsStr] = await Future.wait([
        _storage.read(key: enabledKey),
        _storage.read(key: lockAfterKey),
      ]);
      // 読み込み中に再ビルドされていたら、新しい読み込みに任せる
      if (!identical(_ready, ready)) return;
      // 明示的にオフにした場合だけロックを外す
      final enabled = enabledStr != 'false';
      state = AppLockSettings(
        enabled: enabled,
        lockAfter: _parseLockAfter(secondsStr),
      );
    } catch (e) {
      // 読み込めない場合はロックする側に倒す（既定値のまま）
      debugPrint('アプリロック設定の読み込みに失敗しました: $e');
    } finally {
      ready.complete();
    }
  }

  static Duration _parseLockAfter(String? secondsStr) {
    final seconds = int.tryParse(secondsStr ?? '');
    // 以前の「すぐ」（0秒）は最も短い選択肢として扱う
    if (seconds == 0) return AppLockSettings.lockAfterOptions.first;
    return AppLockSettings.lockAfterOptions.firstWhere(
      (d) => d.inSeconds == seconds,
      orElse: () => AppLockSettings.defaultSettings.lockAfter,
    );
  }

  /// アプリロックのオン/オフを切り替える
  /// オフにするときは他人が勝手に外せないよう端末認証を求め、
  /// 認証できなかった場合は変更しない
  Future<AppLockToggleResult> setEnabled(bool enabled) async {
    if (enabled == state.enabled) return AppLockToggleResult.unchanged;
    if (!enabled) {
      final auth = ref.read(authProvider.notifier);
      // 連続タップなどで本人確認が重なった場合は、先の確認の結果に任せる
      if (auth.confirming != null) return AppLockToggleResult.busy;
      if (!await auth.confirmIdentity('アプリロックをオフにするには認証してください')) {
        return AppLockToggleResult.notConfirmed;
      }
    }
    await _storage.write(key: enabledKey, value: enabled.toString());
    state = state.copyWith(enabled: enabled);
    return AppLockToggleResult.changed;
  }

  Future<void> setLockAfter(Duration lockAfter) async {
    await _storage.write(
      key: lockAfterKey,
      value: lockAfter.inSeconds.toString(),
    );
    state = state.copyWith(lockAfter: lockAfter);
  }
}

final appLockSettingsProvider =
    NotifierProvider<AppLockSettingsNotifier, AppLockSettings>(
      () => AppLockSettingsNotifier(),
    );
