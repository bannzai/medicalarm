import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:medicalarm/components/safe_area/horizontal_safe_area.dart';
import 'package:medicalarm/features/root/page.dart';
import 'package:medicalarm/l10n/app_localizations.dart';
import 'package:medicalarm/provider/shared_preferences.dart';
import 'package:medicalarm/style/color.dart';
import 'package:medicalarm/utils/config/environment.dart';
import 'package:medicalarm/utils/config/remote_config.dart';
import 'package:medicalarm/utils/firebase/app_check.dart';
import 'package:medicalarm/utils/launch/launch_stage.dart';
import 'package:medicalarm/utils/local_notification/client.dart';
import 'package:medicalarm/utils/maintenance/maintenance_resolver.dart';
import 'package:medicalarm/utils/purchase/purchase.dart';
import 'package:medicalarm/utils/push_notification/fcm_notification.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

/// 起動初期化の各ステップの開始・完了・失敗を os_log へ出す。
/// runApp 前の初期化はどこで停止しても画面が LaunchImage のまま (起動白画面) になり
/// 原因箇所を外から特定できないため、ログで切り分けられるよう常設する。
Future<T> _bootStep<T>(String stepName, Future<T> future) async {
  debugPrint('[BOOT] start $stepName ${DateTime.now().toIso8601String()}');
  try {
    final result = await future;
    debugPrint('[BOOT] done $stepName ${DateTime.now().toIso8601String()}');
    return result;
  } catch (e) {
    debugPrint('[BOOT] fail $stepName: $e');
    rethrow;
  }
}

/// [details] の例外とスタックトレースを、[label] を前置して 1 行ずつ print する。
/// os_log は 1 件を 1024 バイトまでに切り詰めるため、数 KB になるスタックトレースを 1 回の print で出すと途中で切れる
/// (出典: https://developer.apple.com/forums/thread/775950 )
void _printErrorDetailsByLine({required String label, required FlutterErrorDetails details}) {
  for (final line in '${details.exceptionAsString()}\n${details.stack}'.split('\n')) {
    // ignore: avoid_print
    print('[$label] $line');
  }
}

void main() async {
  runZonedGuarded(() async {
    // 起動の段階の経過時間の起点にする (#516)
    recordLaunchStageOnce(stage: 'main');
    WidgetsFlutterBinding.ensureInitialized();
    debugPrint('[BOOT] ensureInitialized done');

    Intl.defaultLocale = 'ja';

    await (
      // Android では広告を出さず、AdMob のアプリ ID を持たない (#716)
      Platform.isIOS ? _bootStep('MobileAds.initialize', MobileAds.instance.initialize()) : Future<void>.value(),
      // emulator 接続時は GoogleService-Info.plist のプロジェクトに触れないよう demo プロジェクト ID で初期化する。
      // demo-* プレフィックスは Firebase Emulator の完全オフラインモードで、非エミュレート API への到達を Emulator 側が遮断する。
      _bootStep(
        'Firebase.initializeApp',
        const bool.fromEnvironment('USE_FIREBASE_EMULATOR')
            ? Firebase.initializeApp(
                options: const FirebaseOptions(
                  // FIRInstallations が API キーの形式(AIza 開頭 39 文字)を検証しクラッシュするため、形式だけ満たすダミー値にする
                  apiKey: 'AIzaSyDUMMYKEYFORDEMOEMULATOR0123456789',
                  appId: '1:123456789012:ios:1234567890abcdef',
                  messagingSenderId: '123456789012',
                  projectId: 'demo-medicalarm',
                ),
              )
            : Firebase.initializeApp(),
      ),
    ).wait;
    debugPrint('[BOOT] firebase+ads wait done');

    // オフラインの demo プロジェクトでは端末認証サービスへ接続しない。
    if (!const bool.fromEnvironment('USE_FIREBASE_EMULATOR')) {
      await activateFirebaseAppCheck(isDebugMode: kDebugMode);
    }

    // ローカルの Firebase Emulator に接続する開発用ゲート。
    // `--dart-define=USE_FIREBASE_EMULATOR=true` を付けたビルドのみ有効で、デフォルト(未指定)では ios/Firebase/GoogleService-Info.plist のプロジェクトに接続する。
    // Cloud Functions は instanceFor(region:) が (app, region) 単位でインスタンスをキャッシュするため、
    // ここで接続したインスタンスは utils/functions/firebase_functions.dart のグローバル functions と同一で、そちらにも効く。
    if (const bool.fromEnvironment('USE_FIREBASE_EMULATOR')) {
      await FirebaseAuth.instance.useAuthEmulator('localhost', 9099);
      FirebaseFirestore.instance.useFirestoreEmulator('localhost', 8080);
      FirebaseFunctions.instanceFor(region: 'asia-northeast1').useFunctionsEmulator('localhost', 5001);
    }
    FirebaseAuth.instance.setSettings(userAccessGroup: 'TQPN82UBBY.com.bannzai.medicalarm');

    // google_sign_in v7 は利用前に一度だけ initialize() が必要。
    // GoogleService-Info.plist の CLIENT_ID / GIDClientID 未設定の環境でもアプリ起動を妨げないよう握りつぶす
    // (Google リンク実行時に authenticate() 側で改めてエラー表示される)。
    try {
      await GoogleSignIn.instance.initialize();
    } catch (e) {
      debugPrint('GoogleSignIn.initialize failed: $e');
    }

    // フォアグラウンドでの FCM 受信(服薬記録 push 等)を SnackBar 表示するハンドラを起動する
    fcmNotificationHandler.initialize();

    // ignore: prefer_typing_uninitialized_variables
    final (_, sharedPreferences, _) = await (
      _bootStep('setupTimeZone', LocalNotificationService.setupTimeZone()),
      _bootStep('SharedPreferences.getInstance', SharedPreferences.getInstance()),
      _bootStep('setupRemoteConfig', setupRemoteConfig()),
    ).wait;
    debugPrint('[BOOT] triple wait done');

    // AppLocalizationsの初期化を待つ
    WidgetsBinding.instance.addPostFrameCallback((timeStamp) async {
      await localNotificationService.initialize();
    });

    // MEMO: FirebaseCrashlytics#recordFlutterError called dumpErrorToConsole in function.
    FlutterError.onError = (details) {
      // nightly E2E で赤画面 (ErrorWidget) が出た時、FlutterError.presentError の出力が simulator のログ (os_log) に残らず
      // Dart のスタックトレースを取れなかった (#387)。同じログに debugPrint の行は残っており、欠けた原因は特定できていない。
      // presentError とは別の経路の print でも最初の例外とスタックトレースを出す。debug に限定する理由は zone error と同じ
      if (kDebugMode) {
        _printErrorDetailsByLine(label: 'FlutterError', details: details);
      }
      FirebaseCrashlytics.instance.recordFlutterError(details);
    };
    // build 中の例外は onError の後に赤画面を作るため通常は上と重複して出る。onError の差し替えや
    // onError 自体の失敗で上の出力が欠けても例外を残せるよう、赤画面を作る時にも出す (#387)
    final errorWidgetBuilder = ErrorWidget.builder;
    ErrorWidget.builder = (details) {
      if (kDebugMode) {
        _printErrorDetailsByLine(label: 'ErrorWidget', details: details);
      }
      return errorWidgetBuilder(details);
    };

    runApp(ProviderScope(
      // riverpod 3 は失敗した provider を既定で自動再試行し、その間は loading 扱いになる。
      // riverpod 2 と同じく失敗をすぐ RetryPage 等で見せ、再試行は利用者の操作に任せるため無効にする (#447)
      retry: (retryCount, error) => null,
      overrides: [
        sharedPreferencesProvider.overrideWith((ref) => sharedPreferences),
        // emulator 環境では RevenueCat の実キー(lib/secret/secret.dart)が無くても動かせるよう、
        // customerInfo に無課金状態の fake を流す。実キー無しだと customerInfo が永遠に emit されず
        // MedicationsPage(groupAsyncValues2 で customerInfo を待つ)が表示できないため。
        // RevenueCat の SDK を使わないビルド (debug。#597) も SDK から customerInfo が届かないため、同じ fake を流す。
        if (!isPurchaseSDKEnabled || const bool.fromEnvironment('USE_FIREBASE_EMULATOR'))
          customerInfoProvider.overrideWith(
            (ref) => Stream.value(CustomerInfo.fromJson({
              'entitlements': {'all': <String, dynamic>{}, 'active': <String, dynamic>{}, 'verification': 'FAILED'},
              'allPurchaseDates': <String, dynamic>{},
              'activeSubscriptions': <String>[],
              'allPurchasedProductIdentifiers': <String>[],
              'nonSubscriptionTransactions': <dynamic>[],
              'firstSeen': '2026-01-01T00:00:00Z',
              'originalAppUserId': 'emulator_user',
              'allExpirationDates': <String, dynamic>{},
              'requestDate': '2026-01-01T00:00:00Z',
            })),
          ),
        // RevenueCat の SDK を使わないビルドでは料金プランを取得できない。プレミアム紹介シートは読み込みの失敗の画面 (閉じる・再試行) を出す (#597)
        if (!isPurchaseSDKEnabled)
          offeringsProvider.overrideWith((ref) => Future<Offerings>.error(StateError('debug ビルドは RevenueCat に接続しないため料金プランを表示できません'))),
      ],
      child: const App(),
    ));
    debugPrint('[BOOT] runApp called');
    recordLaunchStageOnce(stage: 'runApp');
  }, (error, stack) {
    // release ビルドで error・stack をコンソールへ出すと機微情報が端末ログに残り得るため debug に限定する。
    // release の記録は従来どおり Crashlytics が担う
    if (kDebugMode) {
      debugPrint('[BOOT] zone error: $error\n$stack');
    }
    FirebaseCrashlytics.instance.recordError(error, stack);
  });
}

/// アプリ全体のテーマを返す。snapshot テストがアプリと同じテーマで画面を描くために [App] の外に置く。
ThemeData appThemeData() {
  final colorScheme = ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    primary: AppColors.primary,
    // Material 2 (useMaterial3: false) では Switch/Checkbox/Radio のアクティブ色の既定値が
    // colorScheme.secondary のため、ここに設定するだけで選択系コントロールがアクセントカラーになる
    secondary: AppColors.secondary,
  );

  return ThemeData(
    colorScheme: colorScheme,
    dividerColor: Colors.black,
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.formBackground,
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: AppColors.primary,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      enabledBorder: OutlineInputBorder(
        borderSide: const BorderSide(color: AppColors.border),
        borderRadius: BorderRadius.circular(8),
      ),
      focusedBorder: const OutlineInputBorder(
        borderSide: BorderSide(color: AppColors.primary),
      ),
      // 未指定だと validator のエラー表示中だけ Flutter 既定の下線の枠になり、他の入力欄の角丸の枠とそろわない。
      // 色はエラー文と同じ colorScheme.error にする
      errorBorder: OutlineInputBorder(
        borderSide: BorderSide(color: colorScheme.error),
        borderRadius: BorderRadius.circular(8),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderSide: BorderSide(color: colorScheme.error),
        borderRadius: BorderRadius.circular(8),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 20.0),
      // Flutter の既定では、入力中の欄の上に浮くラベルの文字が colorScheme.primary になり、コントラスト比 4.5:1 に届かない (#695)。
      // 空の TextStyle を返した状態 (無効・エラー・入力中でない) は Flutter の既定の色になる
      // (既定の style に merge される: https://github.com/flutter/flutter/blob/master/packages/flutter/lib/src/material/input_decorator.dart の _getFloatingLabelStyle)
      floatingLabelStyle: WidgetStateTextStyle.resolveWith(
        (states) => states.contains(WidgetState.focused) && !states.contains(WidgetState.error) ? const TextStyle(color: TextColor.main) : const TextStyle(),
      ),
    ),
    datePickerTheme: DatePickerThemeData(
      // Flutter の既定では、選んでいない今日の日付の文字が colorScheme.primary になり、コントラスト比 4.5:1 に届かない (#695)。
      // null を返した状態 (選択中・選べない日) は Flutter の既定の色になる
      // (null なら defaults を読む: https://github.com/flutter/flutter/blob/master/packages/flutter/lib/src/material/calendar_date_picker.dart の _DayState)
      todayForegroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) || states.contains(WidgetState.disabled) ? null : TextColor.main,
      ),
    ),
    appBarTheme: const AppBarTheme(
      // 白文字・白アイコンを載せる塗り面のため、primary ではなくコントラスト比を満たす primaryFilled を使う (#287)
      backgroundColor: AppColors.primaryFilled,
      // M2 の既定前景は colorScheme.onPrimary で、seed 由来の値が白から外れると 4.5:1 を割り込むため白に固定する
      foregroundColor: Colors.white,
      elevation: 1,
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: TextColor.main,
        textStyle: const TextStyle(fontSize: 16.0, fontWeight: FontWeight.bold),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        // ラベルは白のため、コントラスト比 4.5:1 を満たす primaryFilled を背景にする (#287)
        backgroundColor: AppColors.primaryFilled,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
        minimumSize: const Size(double.infinity, 48.0),
        textStyle: const TextStyle(fontSize: 16.0, fontWeight: FontWeight.bold),
        disabledBackgroundColor: AppColors.disabled,
      ),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      // M2 の FAB 既定背景は colorScheme.secondary にフォールバックするため、
      // 作成系の主要アクション(グループ作成 FAB 等)がアクセントカラーにならないようブランド色に固定する。
      // アイコン・ラベルは白のため、コントラスト比 4.5:1 を満たす primaryFilled を使う (#287)
      backgroundColor: AppColors.primaryFilled,
      foregroundColor: Colors.white,
      extendedTextStyle: TextStyle(fontSize: 16.0, fontWeight: FontWeight.bold),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        // 未指定だと文字が Flutter の既定の colorScheme.primary になり、背景とのコントラスト比 4.5:1 に届かない (#695)
        foregroundColor: TextColor.main,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
        side: const BorderSide(),
      ),
    ),
    sliderTheme: const SliderThemeData(
      thumbColor: AppColors.primary,
      overlayColor: AppColors.primary,
      thumbShape: RoundSliderThumbShape(enabledThumbRadius: 10),
    ),
    useMaterial3: false,
  );
}

class App extends StatelessWidget {
  const App({super.key});

  // This widget is the root of your application.
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      scaffoldMessengerKey: scaffoldMessengerKey,
      theme: appThemeData(),
      home: const RootPage(),
      // メンテナンス中は通常の画面の代わりにメンテナンス中の画面を出す。
      // L は RootPage の AppLocalizationResolver が設定するため、その外側のここでは AppLocalizations.of で端末の言語の文を引く
      builder: (context, child) => HorizontalSafeArea(
        child: MaintenanceResolver(
          stateURL: Uri.parse(Environment.maintenanceStateURL),
          defaultMessage: AppLocalizations.of(context)!.maintenanceDefaultMessage,
          onOpenURL: (url) => launchUrl(url, mode: LaunchMode.externalApplication),
          child: child!,
        ),
      ),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    );
  }
}
