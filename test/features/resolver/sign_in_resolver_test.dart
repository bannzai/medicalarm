import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:medicalarm/components/loading/indicator.dart';
import 'package:medicalarm/components/retry/page.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/features/resolver/auth.dart';
import 'package:medicalarm/provider/shared_preferences.dart';
import 'package:medicalarm/utils/shared_preferences/keys.dart';
import 'package:medicalarm/utils/analytics/error.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sign_in_resolver_test.mocks.dart';

/// 記録した例外を保持する ErrorLogger。テストでは Firebase を初期化しないため Crashlytics を呼ばずに差し替える。
class _RecordingErrorLogger extends ErrorLogger {
  /// recordError に渡された例外。記録した順に並ぶ。
  final List<Object?> recordedErrors = [];

  @override
  void recordError(dynamic exception, StackTrace? stack) {
    recordedErrors.add(exception);
  }
}

/// [firebaseAuth] と、[sharedPreferencesValues] を保存した SharedPreferences で SignInResolver を描画する。サインインできたら uid を表示する。
Future<void> _pumpSignInResolver(
  WidgetTester tester, {
  required FirebaseAuth firebaseAuth,
  required Map<String, Object> sharedPreferencesValues,
}) async {
  SharedPreferences.setMockInitialValues(sharedPreferencesValues);
  final sharedPreferences = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWith((ref) => sharedPreferences)],
      child: MaterialApp(
        home: SignInResolver(firebaseAuth: firebaseAuth, builder: (context, user) => Text('signed-in: ${user.uid}')),
      ),
    ),
  );
}

@GenerateNiceMocks([MockSpec<FirebaseAuth>(), MockSpec<UserCredential>(), MockSpec<User>()])
void main() {
  // 匿名サインインが失敗してもスピナーのまま止まらず、再試行の画面から抜けられる (#582)。
  group('SignInResolver の匿名サインインの失敗', () {
    late _RecordingErrorLogger recordingErrorLogger;

    setUp(() {
      final originalErrorLogger = errorLogger;
      recordingErrorLogger = _RecordingErrorLogger();
      errorLogger = recordingErrorLogger;
      addTearDown(() => errorLogger = originalErrorLogger);
    });

    testWidgets('signInAnonymously が例外を出したら、スピナーではなく再試行の画面を出して失敗を記録する', (tester) async {
      final firebaseAuth = MockFirebaseAuth();
      final signInException = FirebaseAuthException(code: 'network-request-failed');
      when(firebaseAuth.signInAnonymously()).thenThrow(signInException);

      await _pumpSignInResolver(tester, firebaseAuth: firebaseAuth, sharedPreferencesValues: {});
      await tester.pump();

      expect(find.byType(RetryPage), findsOneWidget);
      expect(find.byType(IndicatorPage), findsNothing);
      expect(recordingErrorLogger.recordedErrors, [signInException]);
      verify(firebaseAuth.signInAnonymously()).called(1);
    });

    testWidgets('失敗の後に再試行を押すと匿名サインインをやり直し、成功すれば先の画面を描画する', (tester) async {
      final firebaseAuth = MockFirebaseAuth();
      final user = MockUser();
      when(user.uid).thenReturn('anonymous-user');
      final userCredential = MockUserCredential();
      when(userCredential.user).thenReturn(user);
      var signInCallCount = 0;
      when(firebaseAuth.signInAnonymously()).thenAnswer((_) async {
        signInCallCount++;
        if (signInCallCount == 1) {
          throw FirebaseAuthException(code: 'network-request-failed');
        }
        return userCredential;
      });

      await _pumpSignInResolver(tester, firebaseAuth: firebaseAuth, sharedPreferencesValues: {});
      await tester.pump();
      expect(find.byType(RetryPage), findsOneWidget);

      await tester.tap(find.text(L.retry));
      await tester.pump();
      await tester.pump();

      expect(signInCallCount, 2);
      expect(find.byType(RetryPage), findsNothing);
      expect(find.text('signed-in: anonymous-user'), findsOneWidget);
    });
  });

  // 匿名サインインが例外を出さずに返らない時も、スピナーのまま止まらず再試行の画面から抜けられる (#618)。
  group('SignInResolver の匿名サインインが返らない時', () {
    late _RecordingErrorLogger recordingErrorLogger;

    setUp(() {
      final originalErrorLogger = errorLogger;
      recordingErrorLogger = _RecordingErrorLogger();
      errorLogger = recordingErrorLogger;
      addTearDown(() => errorLogger = originalErrorLogger);
    });

    testWidgets('signInAnonymously が返らなくても、時間切れの直前まではスピナーのまま何も記録しない', (tester) async {
      final firebaseAuth = MockFirebaseAuth();
      when(firebaseAuth.signInAnonymously()).thenAnswer((_) => Completer<UserCredential>().future);

      await _pumpSignInResolver(tester, firebaseAuth: firebaseAuth, sharedPreferencesValues: {});
      await tester.pump(signInAnonymouslyTimeout - const Duration(milliseconds: 1));

      expect(find.byType(IndicatorPage), findsOneWidget);
      expect(find.byType(RetryPage), findsNothing);
      expect(recordingErrorLogger.recordedErrors, isEmpty);

      // 時間切れのタイマーを発火させてから終える (残ったタイマーでテストが落ちないように)
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
    });

    testWidgets('signInAnonymously が時間切れまで返らないと、再試行の画面を出して時間切れを記録する', (tester) async {
      final firebaseAuth = MockFirebaseAuth();
      when(firebaseAuth.signInAnonymously()).thenAnswer((_) => Completer<UserCredential>().future);

      await _pumpSignInResolver(tester, firebaseAuth: firebaseAuth, sharedPreferencesValues: {});
      await tester.pump(signInAnonymouslyTimeout);
      await tester.pump();

      expect(find.byType(RetryPage), findsOneWidget);
      expect(find.byType(IndicatorPage), findsNothing);
      expect(recordingErrorLogger.recordedErrors, [isA<TimeoutException>()]);
      verify(firebaseAuth.signInAnonymously()).called(1);
    });

    testWidgets('時間切れの後に再試行を押すと匿名サインインをやり直し、成功すれば先の画面を描画する', (tester) async {
      final firebaseAuth = MockFirebaseAuth();
      final user = MockUser();
      when(user.uid).thenReturn('anonymous-user');
      final userCredential = MockUserCredential();
      when(userCredential.user).thenReturn(user);
      var signInCallCount = 0;
      when(firebaseAuth.signInAnonymously()).thenAnswer((_) {
        signInCallCount++;
        if (signInCallCount == 1) {
          return Completer<UserCredential>().future;
        }
        return Future.value(userCredential);
      });

      await _pumpSignInResolver(tester, firebaseAuth: firebaseAuth, sharedPreferencesValues: {});
      await tester.pump(signInAnonymouslyTimeout);
      await tester.pump();
      expect(find.byType(RetryPage), findsOneWidget);
      expect(signInCallCount, 1);

      await tester.tap(find.text(L.retry));
      await tester.pump();
      await tester.pump();

      expect(signInCallCount, 2);
      expect(find.byType(RetryPage), findsNothing);
      expect(find.text('signed-in: anonymous-user'), findsOneWidget);
      expect(recordingErrorLogger.recordedErrors, [isA<TimeoutException>()]);
    });

    testWidgets('返らないまま破棄された後に時間切れになっても、時間切れを記録せず例外も出ない', (tester) async {
      final firebaseAuth = MockFirebaseAuth();
      when(firebaseAuth.signInAnonymously()).thenAnswer((_) => Completer<UserCredential>().future);

      await _pumpSignInResolver(tester, firebaseAuth: firebaseAuth, sharedPreferencesValues: {});
      await tester.pumpWidget(const SizedBox());
      await tester.pump(signInAnonymouslyTimeout);
      await tester.pump();

      expect(recordingErrorLogger.recordedErrors, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });

  // サインインの成功で AuthResolver が先の画面へ切り替えると、signInAnonymously の完了前に SignInResolver が破棄される。
  // 破棄後の完了・失敗を、サインインの失敗として記録したり破棄済みの状態へ書き込んだりしない。
  group('SignInResolver が匿名サインインの完了前に破棄された時', () {
    late _RecordingErrorLogger recordingErrorLogger;

    setUp(() {
      final originalErrorLogger = errorLogger;
      recordingErrorLogger = _RecordingErrorLogger();
      errorLogger = recordingErrorLogger;
      addTearDown(() => errorLogger = originalErrorLogger);
    });

    testWidgets('破棄の後にサインインが成功しても、例外も失敗の記録も出ない', (tester) async {
      final firebaseAuth = MockFirebaseAuth();
      final user = MockUser();
      when(user.uid).thenReturn('anonymous-user');
      final userCredential = MockUserCredential();
      when(userCredential.user).thenReturn(user);
      final signInCompleter = Completer<UserCredential>();
      when(firebaseAuth.signInAnonymously()).thenAnswer((_) => signInCompleter.future);

      await _pumpSignInResolver(tester, firebaseAuth: firebaseAuth, sharedPreferencesValues: {});
      await tester.pumpWidget(const SizedBox());
      signInCompleter.complete(userCredential);
      await tester.pump();

      expect(recordingErrorLogger.recordedErrors, isEmpty);
      expect(tester.takeException(), isNull);
    });

    // 破棄の後に記録しないのは時間切れだけ (#618)。時間切れでない失敗は、破棄の後でも従来どおり記録する
    testWidgets('破棄の後にサインインが時間切れでない理由で失敗しても、破棄済みの状態へ書き込まず、失敗は記録する', (tester) async {
      final firebaseAuth = MockFirebaseAuth();
      final signInCompleter = Completer<UserCredential>();
      when(firebaseAuth.signInAnonymously()).thenAnswer((_) => signInCompleter.future);
      final signInException = FirebaseAuthException(code: 'network-request-failed');

      await _pumpSignInResolver(tester, firebaseAuth: firebaseAuth, sharedPreferencesValues: {});
      await tester.pumpWidget(const SizedBox());
      signInCompleter.completeError(signInException);
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(recordingErrorLogger.recordedErrors, [signInException]);
    });
  });

  group('SignInResolver の匿名サインインの成功', () {
    testWidgets('サインイン済みのユーザーがいれば匿名サインインをせずに先の画面を描画する', (tester) async {
      final firebaseAuth = MockFirebaseAuth();
      final user = MockUser();
      when(user.uid).thenReturn('existing-user');
      when(firebaseAuth.currentUser).thenReturn(user);

      await _pumpSignInResolver(tester, firebaseAuth: firebaseAuth, sharedPreferencesValues: {});
      await tester.pump();

      expect(find.text('signed-in: existing-user'), findsOneWidget);
      verifyNever(firebaseAuth.signInAnonymously());
    });
  });

  // E2E が起動直後の待ちで再試行の画面を押す分岐を通すため、DEBUG ビルドの開発者メニューで次の匿名サインインを時間切れにできる (#658)。
  group('開発者メニューで匿名サインインの時間切れを予約した時', () {
    late _RecordingErrorLogger recordingErrorLogger;

    setUp(() {
      final originalErrorLogger = errorLogger;
      recordingErrorLogger = _RecordingErrorLogger();
      errorLogger = recordingErrorLogger;
      addTearDown(() => errorLogger = originalErrorLogger);
    });

    testWidgets('signInAnonymously を呼ばずに時間切れの再試行の画面を出し、予約を消す', (tester) async {
      final firebaseAuth = MockFirebaseAuth();

      await _pumpSignInResolver(tester, firebaseAuth: firebaseAuth, sharedPreferencesValues: {BoolKey.debugSignInAnonymouslyTimeoutReserved: true});
      await tester.pump(signInAnonymouslyTimeout - const Duration(milliseconds: 1));
      expect(find.byType(IndicatorPage), findsOneWidget);
      expect(find.byType(RetryPage), findsNothing);

      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();

      expect(find.byType(RetryPage), findsOneWidget);
      expect(recordingErrorLogger.recordedErrors, [isA<TimeoutException>()]);
      verifyNever(firebaseAuth.signInAnonymously());
      expect((await SharedPreferences.getInstance()).getBool(BoolKey.debugSignInAnonymouslyTimeoutReserved), isNull);
    });

    testWidgets('時間切れの後に再試行を押すと本物の匿名サインインを 1 回行い、成功すれば先の画面を描画する', (tester) async {
      final firebaseAuth = MockFirebaseAuth();
      final user = MockUser();
      when(user.uid).thenReturn('anonymous-user');
      final userCredential = MockUserCredential();
      when(userCredential.user).thenReturn(user);
      when(firebaseAuth.signInAnonymously()).thenAnswer((_) => Future.value(userCredential));

      await _pumpSignInResolver(tester, firebaseAuth: firebaseAuth, sharedPreferencesValues: {BoolKey.debugSignInAnonymouslyTimeoutReserved: true});
      await tester.pump(signInAnonymouslyTimeout);
      await tester.pump();
      expect(find.byType(RetryPage), findsOneWidget);

      await tester.tap(find.text(L.retry));
      await tester.pump();
      await tester.pump();

      verify(firebaseAuth.signInAnonymously()).called(1);
      expect(find.byType(RetryPage), findsNothing);
      expect(find.text('signed-in: anonymous-user'), findsOneWidget);
    });

    testWidgets('予約が false なら本物の匿名サインインを行う', (tester) async {
      final firebaseAuth = MockFirebaseAuth();
      final user = MockUser();
      when(user.uid).thenReturn('anonymous-user');
      final userCredential = MockUserCredential();
      when(userCredential.user).thenReturn(user);
      when(firebaseAuth.signInAnonymously()).thenAnswer((_) => Future.value(userCredential));

      await _pumpSignInResolver(tester, firebaseAuth: firebaseAuth, sharedPreferencesValues: {BoolKey.debugSignInAnonymouslyTimeoutReserved: false});
      await tester.pump();
      await tester.pump();

      verify(firebaseAuth.signInAnonymously()).called(1);
      expect(find.text('signed-in: anonymous-user'), findsOneWidget);
    });
  });
}
