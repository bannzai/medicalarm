import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:medicalarm/utils/platform/environment.dart';
import 'package:medicalarm/secret/secret.dart';
import 'package:medicalarm/utils/analytics/analytics.dart';
import 'package:medicalarm/utils/analytics/error.dart';
import 'package:medicalarm/utils/launch/launch_stage.dart';
import 'package:medicalarm/utils/purchase/error.dart';
import 'package:riverpod/riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:medicalarm/features/localization/l.dart';

part 'purchase.g.dart';

const promotionProductIdentifierPrefix = 'rc_promo_Premium';
const premiumEntitlementIdentifier = 'Premium';

enum OfferingType { discounted, premium }

extension OfferingTypeFunction on OfferingType {
  String get identifier {
    switch (this) {
      case OfferingType.discounted:
        return 'Discounted';

      case OfferingType.premium:
        return 'Premium';
    }
  }
}

@Riverpod(dependencies: [])
Stream<CustomerInfo> customerInfo(Ref ref) {
  final StreamController<CustomerInfo> stream = StreamController<CustomerInfo>();
  void listener(CustomerInfo customerInfo) {
    stream.sink.add(customerInfo);
  }

  Purchases.addCustomerInfoUpdateListener(listener);

  ref.onDispose(() {
    Purchases.removeCustomerInfoUpdateListener(listener);
    stream.close();
  });
  return stream.stream;
}

extension CustomerInfoExtension on CustomerInfo {
// rc_promo_Premium `のみ` が含まれている場合は値を返す
  DateTime? get promotionExpirationDate {
    final premiumEntitlement = entitlements.active[premiumEntitlementIdentifier];
    final expirationDate = premiumEntitlement?.expirationDate;
    if (premiumEntitlement == null || expirationDate == null) {
      return null;
    }
    if (!premiumEntitlement.productIdentifier.startsWith(promotionProductIdentifierPrefix)) {
      return null;
    }

    if (activeSubscriptions.isEmpty) {
      return null;
    }
    if (activeSubscriptions.any((element) => !element.startsWith(promotionProductIdentifierPrefix))) {
      return null;
    }
    return DateTime.parse(expirationDate);
  }

// プロモーション期間中はfalse
  bool get isPremium {
    if (isInPromotion) {
      return false;
    }
    return entitlements.active.containsKey(premiumEntitlementIdentifier);
  }

  bool get hasPremiumEntitlement {
    return isPremium || isInPromotion;
  }

  bool get isInPromotion {
    return promotionExpirationDate?.isAfter(DateTime.now()) ?? false;
  }

  DateTime? get discountDeadlineDate {
    return null;
    // return promotionExpirationDate?.add(const Duration(days: 3));
  }

  bool get isInDiscountDuration {
    return false;
    // if (discountDeadlineDate == null) {
    //   return false;
    // }
    // return discountDeadlineDate!.isAfter(DateTime.now());
  }

  OfferingType get currentOfferingType {
    if (isInDiscountDuration) {
      return OfferingType.discounted;
    } else {
      return OfferingType.premium;
    }
  }
}

@Riverpod()
Future<Offerings> offerings(Ref ref) {
  return Purchases.getOfferings();
}

@Riverpod(dependencies: [customerInfo])
List<Package> currentOfferingPackages(Ref ref) {
  final offerings = ref.watch(offeringsProvider).asData?.value;
  final customerInfo = ref.watch(customerInfoProvider).asData?.value;
  if (offerings == null || customerInfo == null) {
    return [];
  }

  final offering = offerings.all[customerInfo.currentOfferingType.identifier];
  if (offering != null) {
    return offering.availablePackages;
  }
  return [];
}

@Riverpod(dependencies: [currentOfferingPackages])
Package? weeklyPackage(Ref ref) {
  final currentOfferingPackages = ref.watch(currentOfferingPackagesProvider);
  return currentOfferingPackages.firstWhereOrNull((element) => element.packageType == PackageType.weekly);
}

@Riverpod(dependencies: [currentOfferingPackages])
Package? monthlyPackage(Ref ref) {
  final currentOfferingPackages = ref.watch(currentOfferingPackagesProvider);
  return currentOfferingPackages.firstWhereOrNull((element) => element.packageType == PackageType.monthly);
}

@Riverpod(dependencies: [currentOfferingPackages])
Package? sixMonthPackage(Ref ref) {
  final currentOfferingPackages = ref.watch(currentOfferingPackagesProvider);
  return currentOfferingPackages.firstWhereOrNull((element) => element.packageType == PackageType.sixMonth);
}

@Riverpod(dependencies: [currentOfferingPackages])
Package? annualPackage(Ref ref) {
  final currentOfferingPackages = ref.watch(currentOfferingPackagesProvider);
  return currentOfferingPackages.firstWhereOrNull((element) => element.packageType == PackageType.annual);
}

@Riverpod(dependencies: [])
Package? monthlyPremiumPackage(Ref ref) {
  const premiumPackageOfferingType = OfferingType.premium;
  final offering = ref.watch(offeringsProvider).value?.all[premiumPackageOfferingType.identifier];
  if (offering == null) {
    return null;
  }
  return offering.availablePackages.firstWhereOrNull((element) => element.packageType == PackageType.monthly);
}

/// RevenueCat の SDK を使うビルドか。
/// debug ビルドは自動テスト (E2E) と動作確認で起動され、SDK を初期化するたびに RevenueCat に顧客が作られてダッシュボードの新規顧客数に入るため、SDK を使わない (#597)。
/// SDK は初期化 (configure) の後にしか呼べない (https://www.revenuecat.com/docs/getting-started/configuring-sdk ) ため、SDK を呼ぶ箇所はこの値で分ける
const isPurchaseSDKEnabled = !kDebugMode;

/// RevenueCat の SDK を [uid] の顧客で初期化する。[isPurchaseSDKEnabled] が false のビルドでは SDK を呼ばない
Future<void> initializePurchase(String uid) async {
  if (!isPurchaseSDKEnabled) {
    return;
  }
  await Purchases.setLogLevel(Environment.isDevelopment ? LogLevel.debug : LogLevel.info);
  // 起動の時間を変えないよう await しないまま、SDK の呼び出しごとに完了・失敗を起動の段階として記録する (#516)
  traceLaunchStage(
    stage: 'Purchases.configure',
    operation: () => Purchases.configure(PurchasesConfiguration(Secret.revenueCatPublicAPIKey)..appUserID = uid),
  );
  traceLaunchStage(stage: 'Purchases.logIn', operation: () => Purchases.logIn(uid));
}

/// RevenueCat の SDK を [appUserID] の顧客で初期化し直し、SDK が持つ CustomerInfo のキャッシュを捨てさせる。
/// [isSDKEnabled] (呼び出し元は [isPurchaseSDKEnabled] を渡す) が false の時は SDK を呼ばない
Future<void> reconfigurePurchase({required String appUserID, required bool isSDKEnabled}) async {
  if (!isSDKEnabled) {
    return;
  }
  await Purchases.configure(PurchasesConfiguration(Secret.revenueCatPublicAPIKey)..appUserID = appUserID);
}

/// RevenueCat の SDK から今の CustomerInfo を読む。
/// [isSDKEnabled] (呼び出し元は [isPurchaseSDKEnabled] を渡す) が false の時と、SDK が読めなかった時は null を返す
Future<CustomerInfo?> currentCustomerInfoOrNull({required bool isSDKEnabled}) async {
  if (!isSDKEnabled) {
    return null;
  }
  try {
    return await Purchases.getCustomerInfo();
  } catch (_) {
    return null;
  }
}

final purchaseProvider = Provider((ref) => Purchase());

class Purchase {
  /// Return true indicates end of regularllly pattern.
  /// Return false indicates not regulally pattern.
  /// Return value is used to display the completion page
  Future<bool> call(Package package) async {
    try {
      final purchaserInfo = await Purchases.purchase(PurchaseParams.package(package));
      final premiumEntitlement = purchaserInfo.customerInfo.entitlements.all[premiumEntitlementIdentifier];
      if (premiumEntitlement == null) {
        throw AssertionError('unexpected premium entitlements is not exists');
      }
      if (!premiumEntitlement.isActive) {
        throw FormatException(L.purchaseErrorActivationPending);
      }
      // 購入完了とトライアル開始 (period_type = trial) を区別して計測する。ペイウォール表示 → トライアル開始率の算出に使う
      analytics.logEvent(
        name: 'purchase_completed',
        parameters: {'product_identifier': premiumEntitlement.productIdentifier, 'period_type': premiumEntitlement.periodType.name},
      );
      return true;
    } on PlatformException catch (exception, stack) {
      analytics.logEvent(
          name: 'catched_purchase_exception',
          parameters: {'code': exception.code, 'details': exception.details.toString(), 'message': exception.message ?? ''});
      final newException = mapToDisplayedException(exception);
      if (newException == null) {
        return Future.value(false);
      }
      errorLogger.recordError(exception, stack);
      throw newException;
    } catch (exception, stack) {
      analytics.logEvent(name: 'catched_purchase_anonymous', parameters: {
        'exception_type': exception.runtimeType.toString(),
      });
      errorLogger.recordError(exception, stack);
      rethrow;
    }
  }
}
