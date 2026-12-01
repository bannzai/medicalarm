import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart';
import 'package:medicalarm/components/loading/indicator.dart';
import 'package:medicalarm/components/premium/premium_features.dart';
import 'package:medicalarm/components/retry/page.dart';
import 'package:medicalarm/components/sheet/full_screen_modal_bottom_sheet.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/features/preium_introduction/premium_introduction_sheet.dart';
import 'package:medicalarm/utils/analytics/error.dart';
import 'package:medicalarm/utils/purchase/purchase.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

/// 受けた失敗を記録する [ErrorLogger]。Crashlytics は Firebase 未初期化のテスト環境では使えないため差し替え、原因が記録されることを確かめる
class _RecordingErrorLogger implements ErrorLogger {
  /// recordError に渡された失敗。渡された順に並ぶ
  final List<Object?> recordedErrors = [];

  @override
  void recordError(dynamic exception, StackTrace? stack) => recordedErrors.add(exception);

  @override
  void log(String message) {}
}

/// 非プレミアム (entitlements.active が空) の CustomerInfo。main.dart の emulator 用 fake と同じ形
CustomerInfo _buildFreeCustomerInfo() {
  return CustomerInfo.fromJson({
    'entitlements': {'all': <String, dynamic>{}, 'active': <String, dynamic>{}, 'verification': 'FAILED'},
    'allPurchaseDates': <String, dynamic>{},
    'activeSubscriptions': <String>[],
    'allPurchasedProductIdentifiers': <String>[],
    'nonSubscriptionTransactions': <dynamic>[],
    'firstSeen': '2026-01-01T00:00:00Z',
    'originalAppUserId': 'test_user',
    'allExpirationDates': <String, dynamic>{},
    'requestDate': '2026-01-01T00:00:00Z',
  });
}

/// テスト用の Package を組み立てる
Package _buildPackage({required PackageType packageType}) {
  return Package(
    packageType.name,
    packageType,
    StoreProduct(packageType.name, '', packageType.name, 300, '¥300', 'JPY'),
    const PresentedOfferingContext('Premium', null, null),
  );
}

/// 非プレミアムの利用者に出す Premium の offering だけを持つ Offerings を組み立てる
Offerings _buildOfferings({required List<Package> availablePackages}) {
  return Offerings({'Premium': Offering('Premium', '', const {}, availablePackages)});
}

void main() {
  late _RecordingErrorLogger recordingErrorLogger;

  setUp(() {
    final originalErrorLogger = errorLogger;
    recordingErrorLogger = _RecordingErrorLogger();
    errorLogger = recordingErrorLogger;
    addTearDown(() => errorLogger = originalErrorLogger);
  });

  /// 開くボタンだけの画面を表示し、ボタンでプレミアム紹介シートを開く。シートを閉じた後に元の画面へ戻れることを確かめるため、シートは実際と同じ経路で開く
  Future<void> openSheet(WidgetTester tester, {required List<Override> overrides}) async {
    await tester.pumpWidget(
      ProviderScope(
        // アプリと同じく Riverpod の自動の再試行を止める (lib/main.dart の ProviderScope)。止めないとエラーの provider が再試行の間 loading のままになる
        retry: (retryCount, error) => null,
        overrides: overrides,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showFullScreenModalBottomSheet<void>(context: context, builder: (_) => const PremiumIntroductionSheet()),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    // シートが開くアニメーションを終わらせる
    await tester.pump(const Duration(seconds: 1));
  }

  group('PremiumIntroductionSheet の読み込みが終わらない時', () {
    testWidgets('customerInfo・offerings が返らないまま待つ上限を過ぎたら、閉じる・再試行できる画面を出して原因を記録する', (tester) async {
      final customerInfoController = StreamController<CustomerInfo>();
      addTearDown(customerInfoController.close);
      await openSheet(
        tester,
        overrides: [
          // 値を流さない Stream と完了しない Future で、読み込みが返らない状態を作る
          customerInfoProvider.overrideWith((ref) => customerInfoController.stream),
          offeringsProvider.overrideWith((ref) => Completer<Offerings>().future),
        ],
      );

      // 上限の直前まではスピナーのまま待つ
      await tester.pump(PremiumIntroductionSheet.loadingTimeout - const Duration(seconds: 2));
      expect(find.byType(IndicatorPage), findsOneWidget);
      expect(find.byType(RetryPage), findsNothing);

      await tester.pump(const Duration(seconds: 2));
      await tester.pump();

      expect(find.byType(IndicatorPage), findsNothing);
      expect(find.byType(RetryPage), findsOneWidget);
      expect(find.byType(CloseButton), findsOneWidget);
      expect(_recordedErrorMessages(recordingErrorLogger), [contains('customerInfo, offerings')]);
      // 利用者にはタイムアウトの文言だけを出し、待っていた provider 名 (開発者向けの診断) は出さない
      expect(find.textContaining(L.purchaseErrorTimeout('')), findsOneWidget);
      expect(find.textContaining('customerInfo'), findsNothing);

      // 閉じるとシートが消え、開く前の画面へ戻れる
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.byType(RetryPage), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('offerings だけが返らない時も、待つ上限を過ぎたら閉じる・再試行できる画面を出して offerings を原因に記録する', (tester) async {
      await openSheet(
        tester,
        overrides: [
          customerInfoProvider.overrideWith((ref) => Stream.value(_buildFreeCustomerInfo())),
          offeringsProvider.overrideWith((ref) => Completer<Offerings>().future),
        ],
      );

      await tester.pump(PremiumIntroductionSheet.loadingTimeout);
      await tester.pump();

      expect(find.byType(RetryPage), findsOneWidget);
      expect(find.byType(CloseButton), findsOneWidget);
      expect(_recordedErrorMessages(recordingErrorLogger), [allOf(contains('offerings'), isNot(contains('customerInfo')))]);
    });
    testWidgets('customerInfo だけが返らない時は、待つ上限を過ぎたら customerInfo だけを原因に記録する', (tester) async {
      await openSheet(
        tester,
        overrides: [
          customerInfoProvider.overrideWith((ref) => StreamController<CustomerInfo>().stream),
          offeringsProvider.overrideWith(
            (ref) => Future.value(
              _buildOfferings(
                availablePackages: [
                  _buildPackage(packageType: PackageType.monthly),
                  _buildPackage(packageType: PackageType.annual),
                ],
              ),
            ),
          ),
        ],
      );

      await tester.pump(PremiumIntroductionSheet.loadingTimeout);
      await tester.pump();

      expect(find.byType(RetryPage), findsOneWidget);
      expect(_recordedErrorMessages(recordingErrorLogger), [allOf(contains('customerInfo'), isNot(contains('offerings')))]);
    });

    testWidgets('offerings がエラーで customerInfo が返らない時は、待つ上限を過ぎたら offerings のエラーも原因に記録する', (tester) async {
      await openSheet(
        tester,
        overrides: [
          customerInfoProvider.overrideWith((ref) => StreamController<CustomerInfo>().stream),
          offeringsProvider.overrideWith((ref) => Future<Offerings>.error(Exception('offerings failed'))),
        ],
      );

      await tester.pump(PremiumIntroductionSheet.loadingTimeout);
      await tester.pump();

      expect(find.byType(RetryPage), findsOneWidget);
      expect(_recordedErrorMessages(recordingErrorLogger), [
        allOf(contains('customerInfo'), contains('offerings error: Exception: offerings failed')),
      ]);
    });

    testWidgets('再試行すると待ち時間を数え直し、スピナーに戻ってから上限を過ぎるとまた失敗の画面を出す', (tester) async {
      await openSheet(
        tester,
        overrides: [
          customerInfoProvider.overrideWith((ref) => StreamController<CustomerInfo>().stream),
          offeringsProvider.overrideWith((ref) => Completer<Offerings>().future),
        ],
      );
      await tester.pump(PremiumIntroductionSheet.loadingTimeout);
      await tester.pump();
      expect(find.byType(RetryPage), findsOneWidget);

      await tester.tap(find.text(L.retry));
      await tester.pump();
      // 再試行の直後は、待ち時間を数え直してスピナーに戻る
      expect(find.byType(IndicatorPage), findsOneWidget);
      expect(find.byType(RetryPage), findsNothing);

      // 数え直した上限の直前まではスピナーのまま
      await tester.pump(PremiumIntroductionSheet.loadingTimeout - const Duration(seconds: 2));
      expect(find.byType(IndicatorPage), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.byType(RetryPage), findsOneWidget);
      expect(find.byType(CloseButton), findsOneWidget);
    });

    testWidgets('再試行の直後、次の build の前に前の回のタイマーが発火しても、新しい回はスピナーのまま待つ', (tester) async {
      // 1 回目はエラーで失敗の画面を出し、再試行の後の 2 回目は返らない offerings
      var offeringsLoadCount = 0;
      await openSheet(
        tester,
        overrides: [
          customerInfoProvider.overrideWith((ref) => Stream.value(_buildFreeCustomerInfo())),
          offeringsProvider.overrideWith(
            (ref) => ++offeringsLoadCount == 1 ? Future<Offerings>.error(Exception('offerings failed')) : Completer<Offerings>().future,
          ),
        ],
      );
      await tester.pump();
      expect(find.byType(RetryPage), findsOneWidget);

      // 1 回目のタイマーが発火する直前に再試行し、次の build より先に 1 回目のタイマーを発火させる
      await tester.pump(PremiumIntroductionSheet.loadingTimeout - const Duration(seconds: 1) - const Duration(milliseconds: 1));
      await tester.tap(find.text(L.retry));
      await tester.pump(const Duration(milliseconds: 2));

      expect(find.byType(IndicatorPage), findsOneWidget);
      expect(find.byType(RetryPage), findsNothing);
    });

    testWidgets('offerings の読み込みがエラーになった時は、待たずに閉じる・再試行できる画面を出す', (tester) async {
      await openSheet(
        tester,
        overrides: [
          customerInfoProvider.overrideWith((ref) => Stream.value(_buildFreeCustomerInfo())),
          offeringsProvider.overrideWith((ref) => Future<Offerings>.error(Exception('offerings failed'))),
        ],
      );
      await tester.pump();

      expect(find.byType(IndicatorPage), findsNothing);
      expect(find.byType(RetryPage), findsOneWidget);
      expect(find.byType(CloseButton), findsOneWidget);
      expect(find.textContaining('offerings failed'), findsOneWidget);
      // エラーの文字列が画面からあふれず、再試行のボタンを押せる
      expect(find.text(L.retry).hitTestable(), findsOneWidget);
      expect(_recordedErrorMessages(recordingErrorLogger), [contains('load error: Exception: offerings failed')]);

      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
    });
  });

  group('PremiumIntroductionSheet の料金プランが揃わない時', () {
    testWidgets('読み込みは終わったが月額のプランが無い時も、待たずに閉じる・再試行できる画面を出して原因を記録する', (tester) async {
      await openSheet(
        tester,
        overrides: [
          customerInfoProvider.overrideWith((ref) => Stream.value(_buildFreeCustomerInfo())),
          offeringsProvider.overrideWith((ref) => Future.value(_buildOfferings(availablePackages: [_buildPackage(packageType: PackageType.annual)]))),
        ],
      );
      await tester.pump();

      expect(find.byType(IndicatorPage), findsNothing);
      expect(find.byType(RetryPage), findsOneWidget);
      expect(find.byType(CloseButton), findsOneWidget);
      expect(_recordedErrorMessages(recordingErrorLogger), [allOf(contains('monthly=false'), contains('annual=true'))]);
    });

    testWidgets('読み込みは終わったが年額のプランが無い時は、待たずに閉じる・再試行できる画面を出して原因を記録する', (tester) async {
      await openSheet(
        tester,
        overrides: [
          customerInfoProvider.overrideWith((ref) => Stream.value(_buildFreeCustomerInfo())),
          offeringsProvider.overrideWith(
            (ref) => Future.value(_buildOfferings(availablePackages: [_buildPackage(packageType: PackageType.monthly)])),
          ),
        ],
      );
      await tester.pump();

      expect(find.byType(IndicatorPage), findsNothing);
      expect(find.byType(RetryPage), findsOneWidget);
      expect(find.byType(CloseButton), findsOneWidget);
      expect(_recordedErrorMessages(recordingErrorLogger), [allOf(contains('monthly=true'), contains('annual=false'))]);
      expect(find.textContaining(L.purchaseErrorProductUnavailable), findsOneWidget);
    });

    testWidgets('読み込みは終わったが月額・年額のプランがどちらも無い時も、待たずに閉じる・再試行できる画面を出して原因を記録する', (tester) async {
      await openSheet(
        tester,
        overrides: [
          customerInfoProvider.overrideWith((ref) => Stream.value(_buildFreeCustomerInfo())),
          offeringsProvider.overrideWith((ref) => Future.value(_buildOfferings(availablePackages: []))),
        ],
      );
      await tester.pump();

      expect(find.byType(RetryPage), findsOneWidget);
      expect(find.byType(CloseButton), findsOneWidget);
      expect(_recordedErrorMessages(recordingErrorLogger), [allOf(contains('monthly=false'), contains('annual=false'))]);
    });

    testWidgets('月額・年額のプランが揃っていれば、プレミアム紹介を表示して何も記録しない', (tester) async {
      await openSheet(
        tester,
        overrides: [
          customerInfoProvider.overrideWith((ref) => Stream.value(_buildFreeCustomerInfo())),
          offeringsProvider.overrideWith(
            (ref) => Future.value(
              _buildOfferings(
                availablePackages: [
                  _buildPackage(packageType: PackageType.monthly),
                  _buildPackage(packageType: PackageType.annual),
                ],
              ),
            ),
          ),
        ],
      );
      await tester.pump();
      // 揃った後に待つ上限を過ぎても失敗の画面へ切り替わらない
      await tester.pump(PremiumIntroductionSheet.loadingTimeout);

      expect(find.byType(PremiumFeatures), findsOneWidget);
      expect(find.byType(RetryPage), findsNothing);
      expect(recordingErrorLogger.recordedErrors, isEmpty);
    });
  });
}

/// 記録された失敗の文字列表現。原因として何が記録されたかを比べるために使う
List<String> _recordedErrorMessages(_RecordingErrorLogger logger) => [for (final error in logger.recordedErrors) error.toString()];
