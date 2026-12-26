import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../app_info.dart';
import '../providers/auth_provider.dart';
import '../theme.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  @override
  void initState() {
    super.initState();
    // 画面表示後に認証を開始
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(authProvider.notifier).authenticate();
    });
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      // ロック中の画面の裏が透けないよう、不透明な背景色にする
      backgroundColor: colors.lockBackground,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // アプリアイコン
              Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  color: colors.accentContainer,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Icon(
                  Icons.photo_camera,
                  size: 48,
                  color: colors.lockIcon,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                appName,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: 48),

              // 認証中のインジケーター
              if (authState.status == AuthStatus.authenticating) ...[
                CircularProgressIndicator(
                  color: colors.accent,
                ),
                const SizedBox(height: 16),
                Text(
                  '認証中...',
                  style: TextStyle(
                    color: colors.secondaryText,
                    fontSize: 16,
                  ),
                ),
              ],

              // エラーメッセージ + リトライボタン
              if (authState.status == AuthStatus.failed) ...[
                Icon(
                  Icons.lock_outline,
                  size: 64,
                  color: colors.lockIconLight,
                ),
                const SizedBox(height: 16),
                Text(
                  authState.errorMessage ?? '認証に失敗しました',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colors.errorText,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: () {
                    ref.read(authProvider.notifier).authenticate();
                  },
                  icon: const Icon(Icons.lock_outline),
                  label: const Text('もう一度認証する'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.accent,
                    foregroundColor: colors.onAccent,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],

              // 初期状態（認証前）
              if (authState.status == AuthStatus.initial) ...[
                Icon(
                  Icons.lock_outline,
                  size: 64,
                  color: colors.lockIconLight,
                ),
                const SizedBox(height: 16),
                Text(
                  'ロックを解除してください',
                  style: TextStyle(
                    color: colors.secondaryText,
                    fontSize: 16,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
