import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// アプリ全体の色の元になる色（ライト・ダークで共通）
const appSeedColor = Colors.blueGrey;

/// ライト・ダークのテーマを作る（同じ元の色から明るさだけを変える）
ThemeData buildAppTheme(Brightness brightness) {
  final colorScheme = ColorScheme.fromSeed(
    seedColor: appSeedColor,
    brightness: brightness,
  );
  return ThemeData(
    colorScheme: colorScheme,
    useMaterial3: true,
    appBarTheme: AppBarTheme(
      // 画面の背景と同じ色にして、AppBarを目立たせない
      backgroundColor: Colors.transparent,
      foregroundColor: colorScheme.onSurface,
      elevation: 0,
      // 背景が透明だとAppBarはステータスバーの文字色を背景色から推定できないため明示する
      systemOverlayStyle: systemOverlayStyleFor(brightness),
    ),
  );
}

/// テーマの明るさに合わせたステータスバー・ナビゲーションバーの表示
/// （ダークでは明るいアイコン、ライトでは暗いアイコン）
SystemUiOverlayStyle systemOverlayStyleFor(Brightness brightness) {
  final base = brightness == Brightness.dark
      ? SystemUiOverlayStyle.light
      : SystemUiOverlayStyle.dark;
  return base.copyWith(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: brightness == Brightness.dark
        ? Brightness.light
        : Brightness.dark,
  );
}

/// 画面で使う色のうち、ColorSchemeの役割にそのまま当てはまらないもの
///
/// ライトではダークモード対応前の見た目（blueGrey）を保ち、
/// ダークでは元の色から作られた ColorScheme の色を使う
extension AppColors on ColorScheme {
  bool get _isLight => brightness == Brightness.light;

  /// ボタン・選択中の日・記録済みマークなどの強調色
  Color get accent => _isLight ? Colors.blueGrey : primary;

  /// [accent] の上に置く文字・アイコンの色
  Color get onAccent => _isLight ? Colors.white : onPrimary;

  /// 強調色を薄くした背景（未選択の写真の案内など）
  Color get accentContainer =>
      _isLight ? Colors.blueGrey.shade50 : primaryContainer;

  /// [accentContainer] の上に置く文字・アイコンの色
  Color get onAccentContainer =>
      _isLight ? Colors.blueGrey : onPrimaryContainer;

  /// [accentContainer] の枠線
  Color get accentBorder =>
      _isLight ? Colors.blueGrey.shade200 : primary.withValues(alpha: 0.45);

  /// スイッチがオンのときのつまみの色
  /// （ダークではトラックと同系色になって見えなくなるため、既定の色に任せる）
  Color? get switchThumb => _isLight ? Colors.blueGrey : null;

  /// ロック画面・アプリ切り替え時の目隠しの背景
  /// （ロックの裏の画面が透けないよう、必ず不透明にする）
  Color get lockBackground =>
      (_isLight ? Colors.white : surface).withValues(alpha: 1);

  /// ロック画面のアプリアイコンの色
  Color get lockIcon => _isLight ? Colors.blueGrey.shade400 : primary;

  /// ロック画面の鍵アイコンの色
  Color get lockIconLight => _isLight ? Colors.blueGrey.shade300 : primary;

  /// エラーの文字色（ライトではダークモード対応前の redAccent を保つ）
  Color get errorText => _isLight ? Colors.redAccent : error;

  /// 本文より控えめな文字（日付の見出しなど。ライトでは black54 相当）
  Color get secondaryText => onSurface.withValues(alpha: 0.54);

  /// 補足説明などさらに控えめな文字（ライトでは black45 相当）
  Color get hintText => onSurface.withValues(alpha: 0.45);

  /// 記録がないときなどの大きな飾りアイコン
  Color get placeholderIcon => onSurface.withValues(alpha: 0.2);

  /// 枠線のない入力欄の背景
  Color get inputFill => _isLight ? Colors.grey.shade100 : surfaceContainerHigh;

  /// 写真を読み込めなかったときの背景
  Color get photoPlaceholder => surfaceContainerHighest;

  /// 写真を読み込めなかったときのアイコン
  Color get photoPlaceholderIcon => onSurface.withValues(alpha: 0.3);
}
