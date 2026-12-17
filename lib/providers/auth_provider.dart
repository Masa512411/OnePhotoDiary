import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/error_codes.dart' as auth_error;
import 'package:local_auth/local_auth.dart';
import 'app_lock_settings_provider.dart';

/// 認証の状態を表すenum
enum AuthStatus {
  initial,        // 初期状態（ロック中）
  authenticating, // 認証中
  authenticated,  // 認証成功
  failed,         // 認証失敗
  unsupported,    // 端末に画面ロックが未設定（保護対象なしとして通す）
  disabled,       // 設定でアプリロックがオフ（ロックせずに通す）
}

/// 認証状態を保持するクラス
class AuthState {
  final AuthStatus status;
  final String? errorMessage;

  const AuthState({
    this.status = AuthStatus.initial,
    this.errorMessage,
  });

  /// ロックが解除されているか
  bool get isUnlocked =>
      status == AuthStatus.authenticated ||
      status == AuthStatus.unsupported ||
      status == AuthStatus.disabled;

  AuthState copyWith({
    AuthStatus? status,
    String? errorMessage,
  }) {
    return AuthState(
      status: status ?? this.status,
      errorMessage: errorMessage,
    );
  }
}

/// LocalAuthenticationのProvider（テストで差し替え可能にする）
final localAuthProvider = Provider<LocalAuthentication>(
  (ref) => LocalAuthentication(),
);

/// 認証状態を管理するNotifier
class AuthNotifier extends Notifier<AuthState> {
  LocalAuthentication get _localAuth => ref.read(localAuthProvider);

  Future<bool>? _confirming;

  /// 設定変更のための本人確認中なら、その結果（確認中でなければnull）
  /// 確認中に復帰した場合は、結果が出てから再ロックを判定するために使う
  Future<bool>? get confirming => _confirming;

  @override
  AuthState build() {
    return const AuthState();
  }

  /// 端末認証（生体認証 or パスコード）を実行する
  Future<void> authenticate() async {
    // 認証ダイアログの多重表示を防ぐ（awaitより前に状態を変える）
    if (state.status == AuthStatus.authenticating) return;
    state = state.copyWith(
      status: AuthStatus.authenticating,
      errorMessage: null,
    );

    // 設定を読み込むまではロック画面のまま待つ（読み込めなければロックする）
    final settings = ref.read(appLockSettingsProvider.notifier);
    await settings.ready;
    if (!ref.read(appLockSettingsProvider).enabled) {
      state = state.copyWith(status: AuthStatus.disabled);
      return;
    }

    // 端末に画面ロックがなければ保護対象なしとして通す
    if (!await _isDeviceSupported()) {
      state = state.copyWith(status: AuthStatus.unsupported);
      return;
    }

    // 生体認証が使えない場合はパスコードにフォールバック
    try {
      final authenticated = await _localAuth.authenticate(
        localizedReason: 'アプリのロックを解除してください',
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: false,
          // trueだとiOSで設定誘導ダイアログ経由の「失敗」になり、エラーコードが取れない
          useErrorDialogs: false,
        ),
      );

      if (authenticated) {
        state = state.copyWith(status: AuthStatus.authenticated);
      } else {
        state = state.copyWith(
          status: AuthStatus.failed,
          errorMessage: '認証に失敗しました',
        );
      }
    } on PlatformException catch (e) {
      if (await _isNoScreenLockError(e)) {
        state = state.copyWith(status: AuthStatus.unsupported);
        return;
      }
      state = state.copyWith(
        status: AuthStatus.failed,
        errorMessage: '認証エラーが発生しました: ${e.message}',
      );
    }
  }

  /// 画面ロックなしで通過中に端末へ画面ロックが設定されたらロックする
  Future<void> recheckDeviceLock() async {
    if (state.status != AuthStatus.unsupported) return;
    if (await _isDeviceSupported()) lock();
  }

  /// ロック状態に戻す（バックグラウンド復帰時の再ロック用）
  /// 設定でアプリロックがオフなら何もしない
  void lock() {
    if (!state.isUnlocked) return;
    final settings = ref.read(appLockSettingsProvider.notifier);
    if (settings.isLoaded && !ref.read(appLockSettingsProvider).enabled) return;
    state = const AuthState();
  }

  /// ロック状態を変えずに端末認証を行う（設定変更の本人確認用）
  /// 認証できなかった場合・エラー・確認中の再呼び出しはfalse
  Future<bool> confirmIdentity(String reason) async {
    if (_confirming != null) return false;
    final confirming = _confirm(reason);
    _confirming = confirming;
    try {
      return await confirming;
    } finally {
      _confirming = null;
    }
  }

  Future<bool> _confirm(String reason) async {
    final bool confirmed;
    try {
      confirmed = await _localAuth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: false,
          useErrorDialogs: false,
        ),
      );
    } on PlatformException catch (e) {
      debugPrint('本人確認に失敗しました: ${e.code}');
      return false;
    }
    // 認証できたなら直前に解除したのと同じなので、認証画面による離脱では再ロックしない
    // （失敗・キャンセル時は離脱時間に応じて通常どおり再ロックする）
    if (confirmed) ref.read(relockTimerProvider).clear();
    return confirmed;
  }

  /// 端末で認証（生体認証 or パスコード）が利用可能か
  /// 判定できない場合はロックを外さないよう「利用可能」とみなす
  Future<bool> _isDeviceSupported() async {
    try {
      return await _localAuth.isDeviceSupported();
    } on PlatformException {
      return true;
    }
  }

  /// 端末に画面ロックが設定されていないことを示すエラーか
  Future<bool> _isNoScreenLockError(PlatformException e) async {
    if (e.code == auth_error.passcodeNotSet) return true;
    // iOSはシステムによるキャンセル等もNotAvailableになるため、端末の状態を再確認する
    if (e.code == auth_error.notAvailable || e.code == auth_error.notEnrolled) {
      return !await _isDeviceSupported();
    }
    return false;
  }
}

/// 認証状態のProvider
final authProvider = NotifierProvider<AuthNotifier, AuthState>(
  () => AuthNotifier(),
);

/// バックグラウンド復帰時に再ロックするかを判定するクラス
class RelockTimer {
  /// この時間以上バックグラウンドにいたら再ロックする
  /// （カメラや認証ダイアログによる短時間の離脱ではロックしないための猶予）
  static const Duration lockAfter = Duration(seconds: 60);

  final Duration _lockAfter;
  final DateTime Function() _now;
  DateTime? _backgroundedAt;

  RelockTimer({Duration? lockAfter, DateTime Function()? now})
      : _lockAfter = lockAfter ?? RelockTimer.lockAfter,
        _now = now ?? DateTime.now;

  /// バックグラウンドに入った時刻を記録（hidden→pausedの順に来るので最初の時刻を保持）
  void markBackground() {
    _backgroundedAt ??= _now();
  }

  /// バックグラウンドの記録を消す（直後の復帰では再ロックしない）
  void clear() => _backgroundedAt = null;

  /// 復帰時に呼ぶ。猶予時間を超えていればtrue
  /// [lockAfter]を渡すと、その時間を猶予時間として使う（設定画面で選んだ時間）
  bool shouldLockOnResume({Duration? lockAfter}) {
    final backgroundedAt = _backgroundedAt;
    _backgroundedAt = null;
    if (backgroundedAt == null) return false;
    return _now().difference(backgroundedAt) >= (lockAfter ?? _lockAfter);
  }
}

/// 再ロック判定のProvider（テストで時刻を差し替え可能にする）
final relockTimerProvider = Provider<RelockTimer>((ref) => RelockTimer());
