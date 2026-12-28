import 'dart:async';

import 'package:medicalarm/utils/riverpod/async_value_group.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:flutter/material.dart';
import 'package:medicalarm/components/premium/premium_features.dart';
import 'package:medicalarm/components/sheet/full_screen_modal_bottom_sheet.dart';
import 'package:medicalarm/style/color.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:medicalarm/components/loading/indicator.dart';
import 'package:medicalarm/components/retry/page.dart';
import 'package:medicalarm/features/preium_introduction/components/premium_introduction_footer.dart';
import 'package:medicalarm/features/preium_introduction/components/premium_introduction_header.dart';
import 'package:medicalarm/features/preium_introduction/components/premium_user_thanks.dart';
import 'package:medicalarm/features/preium_introduction/components/purchase_buttons.dart';
import 'package:medicalarm/utils/analytics/analytics.dart';
import 'package:medicalarm/utils/analytics/error.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/utils/purchase/purchase.dart';
import 'package:medicalarm/components/app_bar/horizontal_safe_area_app_bar.dart';

class PremiumIntroductionSheet extends HookConsumerWidget {
  /// 料金プランの表示に要る値 (customerInfo・offerings) の読み込みを待つ上限。
  /// 読み込みが返らないとスピナーのまま閉じる手段も無く、オンボーディングの利用者が先へ進めなくなった (#622。E2E で 10 秒以上スピナーのまま止まった)。
  /// 回線が遅い時でも読み込みが終わる余裕を持たせつつ、利用者がスピナーを見続けて諦める前に抜け出す手段を出す長さとして 10 秒にした
  static const loadingTimeout = Duration(seconds: 10);

  const PremiumIntroductionSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customerInfo = ref.watch(customerInfoProvider);
    final offerings = ref.watch(offeringsProvider);
    final monthlyPackage = ref.watch(monthlyPackageProvider);
    final annualPackage = ref.watch(annualPackageProvider);
    // 一度 true になると再試行まで戻らない。customerInfoProvider・offeringsProvider は一度値かエラーを持つと、読み直しの間も
    // AsyncLoading 型に戻らない (riverpod 3 の invalidate の既定 asReload: false) ため、揃った後にこの値で時間切れの画面にはならない。
    // 2 つの provider に ref.watch を足す・asReload: true で invalidate する時は、開いてから 10 秒を過ぎたシートが待たずに時間切れになるため見直す
    final loadingTimedOut = useState(false);
    // 再試行のたびに待ち時間を数え直すためのトリガー
    final retryCount = useState(0);
    useEffect(() {
      // 再試行・unmount 時に cancel されるため、破棄済みの ValueNotifier へ書き込まない
      return Timer(loadingTimeout, () => loadingTimedOut.value = true).cancel;
    }, [retryCount.value]);
    final customerInfoAndOfferings = groupAsyncValues2(first: customerInfo, second: offerings);
    // 表示に要る値が揃わないまま待っても揃わない理由。開発者向けの診断なので Crashlytics にだけ記録し、利用者には閉じる・再試行できる画面を出す。null は揃ったか、まだ待つ状態
    final loadFailureCause = switch (customerInfoAndOfferings) {
      AsyncData(value: (final loadedCustomerInfo, final loadedOfferings)) when monthlyPackage == null || annualPackage == null =>
        'packages not found: monthly=${monthlyPackage != null}, annual=${annualPackage != null}, '
            'offering=${loadedCustomerInfo.currentOfferingType.identifier}, offerings=${loadedOfferings.all.keys.join(',')}',
      AsyncError(:final error) => 'load error: $error',
      AsyncLoading() when loadingTimedOut.value =>
        'loading over ${loadingTimeout.inSeconds}s: ${[
          if (customerInfo.isLoading) 'customerInfo',
          if (offerings.isLoading) 'offerings',
          // 片方が loading の間は groupAsyncValues2 が loading を返し、もう片方のエラーが記録から落ちるため加える
          if (customerInfo case AsyncError(:final error)) 'customerInfo error: $error',
          if (offerings case AsyncError(:final error)) 'offerings error: $error',
        ].join(', ')}',
      _ => null,
    };
    useEffect(() {
      if (loadFailureCause != null) {
        errorLogger.recordError(StateError(loadFailureCause), StackTrace.current);
      }
      return null;
    }, [loadFailureCause]);

    return Retry(
      retry: () {
        loadingTimedOut.value = false;
        retryCount.value++;
        ref.invalidate(customerInfoProvider);
        ref.invalidate(offeringsProvider);
      },
      child: customerInfoAndOfferings.when(
        data: (loadedCustomerInfoAndOfferings) {
          if (loadFailureCause != null) {
            return _LoadFailurePage(exception: FormatException(L.purchaseErrorProductUnavailable));
          }
          return DraggableScrollableSheet(
            initialChildSize: 1,
            minChildSize: 1,
            builder: (context, scrollController) {
              return _Body(
                customerInfo: loadedCustomerInfoAndOfferings.$1,
                offerings: loadedCustomerInfoAndOfferings.$2,
                scrollController: scrollController,
              );
            },
          );
        },
        error: (error, stackTrace) => _LoadFailurePage(exception: error),
        loading: () => loadFailureCause != null ? _LoadFailurePage(exception: FormatException(L.purchaseErrorTimeout(''))) : const IndicatorPage(),
      ),
    );
  }
}

/// プレミアム紹介シートの表示に要る値を読み込めない時の画面。再試行に加えて、シートを閉じて開く前の画面へ戻れる
class _LoadFailurePage extends StatelessWidget {
  /// 利用者に見せる失敗の内容
  final Object exception;

  const _LoadFailurePage({required this.exception});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        RetryPage(exception: exception),
        const SafeArea(child: CloseButton()),
      ],
    );
  }
}

class _Body extends HookConsumerWidget {
  final CustomerInfo customerInfo;
  final Offerings offerings;
  final ScrollController scrollController;

  const _Body({required this.customerInfo, required this.offerings, required this.scrollController});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offeringType = customerInfo.currentOfferingType;
    final monthlyPackage = ref.watch(monthlyPackageProvider);
    final annualPackage = ref.watch(annualPackageProvider);
    final isLoading = useState(false);

    if (monthlyPackage == null || annualPackage == null) {
      return const IndicatorPage();
    }
    if (isLoading.value) {
      const IndicatorPage();
    }

    return Scaffold(
      appBar: HorizontalSafeAreaAppBar(
        appBar: AppBar(
          leading: const SizedBox.shrink(),
          // 直下のヘッダーと同じ塗り面。白の CloseButton とヘッダー文言が載るため primaryFilled を使う (#287)
          backgroundColor: AppColors.primaryFilled,
          toolbarHeight: 0,
          elevation: 1,
        ),
      ),
      body: SafeArea(
        child: Container(
          color: Colors.white,
          child: Column(
            children: [
              Container(
                // ヘッダー文言と CloseButton が白のため primaryFilled を塗る (#287)
                color: AppColors.primaryFilled,
                child: const Stack(
                  children: [
                    SizedBox(width: double.infinity, child: PremiumIntroductionHeader()),
                    Positioned(left: 0, top: 0, child: CloseButton(color: Colors.white)),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 100, top: 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (customerInfo.isPremium) ...[const SizedBox(height: 32), const Center(child: PremiumUserThanksRow())],
                      if (!customerInfo.isPremium) ...[
                        const PremiumFeatures(),
                        const SizedBox(height: 12),
                        PurchaseButtons(
                          offeringType: offeringType,
                          monthlyPackage: monthlyPackage,
                          annualPackage: annualPackage,
                          isLoading: isLoading,
                        ),
                      ],
                      const SizedBox(height: 24),
                      PremiumIntroductionFotter(isLoading: isLoading),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showPremiumIntroductionSheet(BuildContext context) async {
  analytics.setCurrentScreen(screenName: 'PremiumIntroductionSheet');

  await showFullScreenModalBottomSheet(context: context, builder: (_) => const PremiumIntroductionSheet());
}
