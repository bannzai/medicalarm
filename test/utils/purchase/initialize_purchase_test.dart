import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicalarm/utils/purchase/purchase.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // purchases_flutter がネイティブの SDK を呼ぶ MethodChannel の名前 (purchases_flutter の lib/purchases_flutter.dart の _channel)
  const purchasesChannel = MethodChannel('purchases_flutter');

  // RevenueCat の SDK を呼んだ記録。SDK を初期化すると RevenueCat に顧客が作られ、ダッシュボードの新規顧客数に入る (#597)
  late List<MethodCall> purchasesMethodCalls;

  // ネイティブの SDK の代わりに返す値を決める処理。テストごとに差し替える
  late Future<Object?> Function(MethodCall methodCall) purchasesNativeResponse;

  setUp(() {
    purchasesMethodCalls = [];
    purchasesNativeResponse = (methodCall) async => null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(purchasesChannel, (methodCall) {
      purchasesMethodCalls.add(methodCall);
      return purchasesNativeResponse(methodCall);
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(purchasesChannel, null);
  });

  group('#isPurchaseSDKEnabled', () {
    test('debug ビルド (flutter test は debug で動く) は RevenueCat の SDK を使わない', () {
      expect(kDebugMode, isTrue);
      expect(isPurchaseSDKEnabled, isFalse);
    });
  });

  group('#initializePurchase', () {
    test('debug ビルドでは RevenueCat の SDK を 1 度も呼ばない (初期化・ログイン・ログレベルの設定を含む)', () async {
      await initializePurchase('test_user_id');
      // await しない呼び出し (configure・logIn) が遅れて届いても拾えるよう、溜まった非同期の処理を流してから確かめる
      await Future<void>.delayed(Duration.zero);

      expect(purchasesMethodCalls, isEmpty);
    });
  });

  group('#reconfigurePurchase', () {
    test('SDK を使わない時は RevenueCat の SDK を呼ばずに終わる', () async {
      await reconfigurePurchase(appUserID: 'test_user_id', isSDKEnabled: false);

      expect(purchasesMethodCalls, isEmpty);
    });

    test('SDK を使う時は、渡した appUserID の顧客で SDK を初期化する', () async {
      await reconfigurePurchase(appUserID: 'test_user_id', isSDKEnabled: true);

      expect(
        purchasesMethodCalls.where((methodCall) => methodCall.arguments is Map && (methodCall.arguments as Map)['appUserId'] == 'test_user_id'),
        hasLength(1),
      );
    });
  });

  group('#currentCustomerInfoOrNull', () {
    test('SDK を使わない時は RevenueCat の SDK を呼ばずに null を返す', () async {
      expect(await currentCustomerInfoOrNull(isSDKEnabled: false), isNull);
      expect(purchasesMethodCalls, isEmpty);
    });

    test('SDK を使う時は、SDK が返した CustomerInfo を返す', () async {
      purchasesNativeResponse = (methodCall) async => <String, dynamic>{
            'entitlements': {'all': <String, dynamic>{}, 'active': <String, dynamic>{}, 'verification': 'NOT_REQUESTED'},
            'allPurchaseDates': <String, dynamic>{},
            'activeSubscriptions': <String>[],
            'allPurchasedProductIdentifiers': <String>[],
            'nonSubscriptionTransactions': <dynamic>[],
            'firstSeen': '2026-01-01T00:00:00Z',
            'originalAppUserId': 'test_user_id',
            'allExpirationDates': <String, dynamic>{},
            'requestDate': '2026-01-01T00:00:00Z',
          };

      expect((await currentCustomerInfoOrNull(isSDKEnabled: true))?.originalAppUserId, 'test_user_id');
      expect(purchasesMethodCalls.map((methodCall) => methodCall.method), ['getCustomerInfo']);
    });

    test('SDK を使う時に SDK の読み取りが失敗したら null を返す', () async {
      purchasesNativeResponse = (methodCall) async => throw PlatformException(code: '10', message: 'network error');

      expect(await currentCustomerInfoOrNull(isSDKEnabled: true), isNull);
      expect(purchasesMethodCalls.map((methodCall) => methodCall.method), ['getCustomerInfo']);
    });
  });
}
