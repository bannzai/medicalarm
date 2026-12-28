import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:medicalarm/components/loading/indicator.dart';
import 'package:medicalarm/components/retry/page.dart';
import 'package:medicalarm/provider/app_user.dart';
import 'package:medicalarm/provider/onboarding_medication_plan.dart';
import 'package:medicalarm/provider/shared_preferences.dart';
import 'package:medicalarm/utils/analytics/error.dart';
import 'package:medicalarm/utils/launch/launch_stage.dart';
import 'package:medicalarm/utils/shared_preferences/keys.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'auth.g.dart';

@Riverpod(keepAlive: true, dependencies: [])
Stream<User?> firebaseUserChanges(Ref ref) {
  String? previousUserID;
  var receivedUser = false;
  // 認証境界では古いアカウントの通知を解除してから新しいユーザーを公開する。
  return FirebaseAuth.instance.userChanges().asyncMap((user) async {
    if (!receivedUser || previousUserID != user?.uid) {
      try {
        await traceLaunchStage(stage: 'cancelOnboardingMedicationPlanNotifications', operation: cancelOnboardingMedicationPlanNotifications);
      } catch (error, stackTrace) {
        // 補助通知の失敗で認証を止めない。初期化後とアプリ復帰時の同期でも解除を再試行する。
        errorLogger.recordError(error, stackTrace);
      }
    }
    previousUserID = user?.uid;
    receivedUser = true;
    return user;
  });
}

class AuthResolver extends HookConsumerWidget {
  final Widget Function(BuildContext, User) builder;

  const AuthResolver({super.key, required this.builder});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final firebaseUserChanges = ref.watch(firebaseUserChangesProvider);

    return Retry(
      retry: () => ref.invalidate(firebaseUserChangesProvider),
      child: () {
        return firebaseUserChanges.when(
          data: (user) {
            debugPrint('user.uid: ${user?.uid}');
            if (user == null) {
              return SignInResolver(firebaseAuth: FirebaseAuth.instance, builder: (context, user) => builder(context, user));
            } else {
              return ProviderScope(overrides: [appUserIDProvider.overrideWithValue(user.uid)], child: builder(context, user));
            }
          },
          error: (e, st) => RetryPage(exception: e),
          loading: () => const IndicatorPage(),
        );
      }(),
    );
  }
}

/// 匿名サインインを諦めて再試行の画面を出すまでの時間。
///
/// 匿名サインインが例外を出さずに返らないまま止まることがある (#618。CI の E2E で起動から 240 秒たっても返らなかった)。
/// 30 秒は、E2E の起動直後の 240 秒の待ち (maestro/flows/helpers/wait_for_launch_screen.yaml) の中で時間切れの再試行の画面が出て、E2E が「再試行」を押せる長さとして選んだ。
/// 通常の匿名サインインにかかる時間は計っていない (未確認)。
const Duration signInAnonymouslyTimeout = Duration(seconds: 30);

/// サインインしていない時に匿名サインインし、サインインしたユーザーで [builder] を描画する。
/// 匿名サインインが失敗した時と、[signInAnonymouslyTimeout] たっても返らない時は再試行の画面を出し、
/// 再試行の操作でサインインをやり直す (#582・#618)。
class SignInResolver extends HookConsumerWidget {
  /// 匿名サインインに使う FirebaseAuth。widget test でモックに差し替えて、失敗と再試行を確かめるために受け取る。
  final FirebaseAuth firebaseAuth;
  final Widget Function(BuildContext, User) builder;

  const SignInResolver({super.key, required this.firebaseAuth, required this.builder});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sharedPreferences = ref.watch(sharedPreferencesProvider);
    final user = useState(firebaseAuth.currentUser);
    final userValue = user.value;
    // 直近の匿名サインインの失敗。null の間はサインインを試み、失敗中は再試行の操作を待つ。
    final signInError = useState<Object?>(null);
    final signInErrorValue = signInError.value;

    useEffect(() {
      void f() async {
        if (userValue == null && signInErrorValue == null) {
          // DEBUG ビルドの開発者メニューで予約された時だけ、返らない匿名サインインに差し替えて時間切れと再試行の画面を作る (#658)。
          // 予約は 1 回で消し、再試行では本物の匿名サインインを行う。キーが無いのは予約していない時なので false にする
          final timeoutReserved = kDebugMode && (sharedPreferences.getBool(BoolKey.debugSignInAnonymouslyTimeoutReserved) ?? false);
          try {
            if (timeoutReserved) {
              await sharedPreferences.remove(BoolKey.debugSignInAnonymouslyTimeoutReserved);
            }
            // 時間切れの後に遅れて返った結果はこの widget では使わない (画面を二重に切り替えないため)。遅れて成功した時の画面の切り替えは AuthResolver の userChanges に任せる
            final credential = await traceLaunchStage(
              stage: 'signInAnonymously',
              operation: () =>
                  (timeoutReserved ? Completer<UserCredential>().future : firebaseAuth.signInAnonymously()).timeout(signInAnonymouslyTimeout),
            );
            // サインインの成功で AuthResolver が先の画面へ切り替えると、完了前にこの widget が破棄され state も破棄される
            if (context.mounted) {
              user.value = credential.user;
            }
          } catch (error, stackTrace) {
            // 先の画面へ切り替わって破棄された後の時間切れは、利用者が止まった記録ではないため記録しない
            if (error is TimeoutException && !context.mounted) {
              return;
            }
            // 予約で起こした時間切れは、実際の匿名サインインの失敗ではないため記録しない (nightly E2E のたびに Crashlytics へ届くのを防ぐ)
            if (!timeoutReserved) {
              errorLogger.recordError(error, stackTrace);
            }
            if (context.mounted) {
              signInError.value = error;
            }
          }
        }
      }

      f();
      return null;
    }, [user.value, signInError.value]);

    if (userValue != null) {
      debugPrint('userValue: ${userValue.uid}');
      return ProviderScope(overrides: [appUserIDProvider.overrideWithValue(userValue.uid)], child: builder(context, userValue));
    }
    if (signInErrorValue != null) {
      return Retry(
        retry: () => signInError.value = null,
        child: RetryPage(exception: signInErrorValue),
      );
    }
    return const IndicatorPage();
  }
}
