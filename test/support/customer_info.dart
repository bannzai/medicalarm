import 'package:purchases_flutter/purchases_flutter.dart';

/// 無料会員の CustomerInfo。服用スケジュールの上限が 2 つになる。
CustomerInfo freeCustomerInfo() {
  return CustomerInfo.fromJson({
    'entitlements': {'all': <String, dynamic>{}, 'active': <String, dynamic>{}, 'verification': 'NOT_REQUESTED'},
    'allPurchaseDates': <String, dynamic>{},
    'activeSubscriptions': const <String>[],
    'allPurchasedProductIdentifiers': const <String>[],
    'nonSubscriptionTransactions': const <dynamic>[],
    'firstSeen': '2026-01-01T00:00:00Z',
    'originalAppUserId': 'test-user',
    'allExpirationDates': <String, dynamic>{},
    'requestDate': '2026-01-01T00:00:00Z',
  });
}
