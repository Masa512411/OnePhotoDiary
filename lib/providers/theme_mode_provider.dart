import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const _themeModeKey = 'theme_mode';

const _defaultThemeStorage = FlutterSecureStorage(
  aOptions: AndroidOptions(encryptedSharedPreferences: true),
);

/// テーマ設定の保存に使うストレージ（テストで差し替えられるようProviderにしている）
final themeModeStorageProvider = Provider<FlutterSecureStorage>(
  (ref) => _defaultThemeStorage,
);

/// 起動時のテーマ設定
/// 初回フレームから保存済みのテーマで表示するため、main で [loadSavedThemeMode] の結果で上書きする
final initialThemeModeProvider = Provider<ThemeMode>(
  (ref) => ThemeMode.system,
);

/// 前回選んだテーマ設定を読み込む（読み込み失敗や不明な値は「端末の設定に合わせる」として扱う）
Future<ThemeMode> loadSavedThemeMode([
  FlutterSecureStorage storage = _defaultThemeStorage,
]) async {
  try {
    final value = await storage.read(key: _themeModeKey);
    return ThemeMode.values.firstWhere(
      (mode) => mode.name == value,
      orElse: () => ThemeMode.system,
    );
  } catch (e) {
    debugPrint('テーマ設定の読み込みに失敗しました: $e');
    return ThemeMode.system;
  }
}

/// テーマ設定（端末の設定に合わせる / ライト / ダーク）を管理するNotifier
class ThemeModeNotifier extends Notifier<ThemeMode> {
  FlutterSecureStorage get _storage => ref.read(themeModeStorageProvider);

  /// 保存を直列に実行するためのキュー（素早く切り替えても最後の値が残る）
  Future<void> _saveQueue = Future.value();

  @override
  ThemeMode build() => ref.read(initialThemeModeProvider);

  /// テーマ設定を変更し、次回起動時のために保存する
  /// 保存に失敗しても表示は切り替える（次回起動時は前の設定に戻る）
  Future<void> setThemeMode(ThemeMode mode) {
    state = mode;
    return _saveQueue = _saveQueue.then((_) => _save(mode));
  }

  Future<void> _save(ThemeMode mode) async {
    try {
      await _storage.write(key: _themeModeKey, value: mode.name);
    } catch (e) {
      debugPrint('テーマ設定の保存に失敗しました: $e');
    }
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  () => ThemeModeNotifier(),
);

/// 設定画面に表示するテーマ設定の名前
String themeModeLabel(ThemeMode mode) => switch (mode) {
  ThemeMode.system => '端末の設定に合わせる',
  ThemeMode.light => 'ライト',
  ThemeMode.dark => 'ダーク',
};
