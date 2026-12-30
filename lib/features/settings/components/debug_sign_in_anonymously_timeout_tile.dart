import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:medicalarm/provider/shared_preferences.dart';
import 'package:medicalarm/utils/analytics/analytics.dart';
import 'package:medicalarm/utils/shared_preferences/keys.dart';

/// DEBUG ビルドの開発者メニューの行。押すと次の匿名サインインを時間切れにする予約をする (#658)。
/// 予約の後に Keychain (Firebase Auth の匿名ユーザーの保持先) を消して起動し直すと、SignInResolver の時間切れの再試行の画面が出る。
/// 差し替えるのは signInAnonymously の結果だけで、時間切れと再試行の画面は本番と同じ SignInResolver の経路を通る。予約で起こした時間切れは Crashlytics に記録しない。
class DebugSignInAnonymouslyTimeoutTile extends HookConsumerWidget {
  const DebugSignInAnonymouslyTimeoutTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sharedPreferences = ref.watch(sharedPreferencesProvider);
    // false: キーが無いのは一度も予約していないか、SignInResolver が予約を使って消した後のため
    final timeoutReserved = useState(sharedPreferences.getBool(BoolKey.debugSignInAnonymouslyTimeoutReserved) ?? false);
    return ListTile(
      title: const Text('Time out next anonymous sign-in'),
      subtitle: timeoutReserved.value ? const Text('Reserved') : null,
      onTap: () async {
        analytics.logEvent(name: 'settings_debug_sign_in_timeout_reserved');
        await sharedPreferences.setBool(BoolKey.debugSignInAnonymouslyTimeoutReserved, true);
        // 保存を待つ間に設定画面が閉じられると、この widget の state は破棄されている
        if (context.mounted) {
          timeoutReserved.value = true;
        }
      },
    );
  }
}
