import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicalarm/utils/purchase/purchase.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // purchases_flutter がネイティブの SDK を呼ぶ MethodChannel の名前 (purchases_flutter の lib/purchases_flutter.dart の _channel)
  const purchasesChannel = MethodChannel('purchases_flutter');

  group('#initializePurchase', () {
    // RevenueCat の SDK を呼んだ記録。SDK を初期化すると RevenueCat に顧客が作られ、ダッシュボードの新規顧客数に入る (#597)
    late List<MethodCall> purchasesMethodCalls;

    setUp(() {
      purchasesMethodCalls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(purchasesChannel, (methodCall) async {
        purchasesMethodCalls.add(methodCall);
        return null;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(purchasesChannel, null);
    });

    test('debug ビルド (flutter test は debug で動く) は RevenueCat の SDK を使わない', () {
      expect(kDebugMode, isTrue);
      expect(isPurchaseSDKEnabled, isFalse);
    });

    test('debug ビルドでは RevenueCat の SDK を 1 度も呼ばない (初期化・ログイン・ログレベルの設定を含む)', () async {
      await initializePurchase('test_user_id');
      // await しない呼び出し (configure・logIn) が遅れて届いても拾えるよう、溜まった非同期の処理を流してから確かめる
      await Future<void>.delayed(Duration.zero);

      expect(purchasesMethodCalls, isEmpty);
    });
  });

  group('#reconfigurePurchase', () {
    test('debug ビルドでは RevenueCat の SDK を呼ばずに終わる', () async {
      final purchasesMethodCalls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(purchasesChannel, (methodCall) async {
        purchasesMethodCalls.add(methodCall);
        return null;
      });
      addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(purchasesChannel, null));

      await reconfigurePurchase(appUserID: 'test_user_id');

      expect(purchasesMethodCalls, isEmpty);
    });
  });

  group('#currentCustomerInfoOrNull', () {
    test('debug ビルドでは RevenueCat の SDK を呼ばずに null を返す', () async {
      final purchasesMethodCalls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(purchasesChannel, (methodCall) async {
        purchasesMethodCalls.add(methodCall);
        return null;
      });
      addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(purchasesChannel, null));

      expect(await currentCustomerInfoOrNull(), isNull);
      expect(purchasesMethodCalls, isEmpty);
    });
  });
}
