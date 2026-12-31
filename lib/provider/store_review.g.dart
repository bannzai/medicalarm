// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'store_review.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// ログイン中のユーザーと表示中のグループの服薬記録で判定する [StoreReviewRequest] を返す

@ProviderFor(storeReviewRequest)
final storeReviewRequestProvider = StoreReviewRequestProvider._();

/// ログイン中のユーザーと表示中のグループの服薬記録で判定する [StoreReviewRequest] を返す

final class StoreReviewRequestProvider extends $FunctionalProvider<StoreReviewRequest, StoreReviewRequest, StoreReviewRequest>
    with $Provider<StoreReviewRequest> {
  /// ログイン中のユーザーと表示中のグループの服薬記録で判定する [StoreReviewRequest] を返す
  StoreReviewRequestProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'storeReviewRequestProvider',
        isAutoDispose: true,
        dependencies: <ProviderOrFamily>[recentMedicationHistoriesFetchProvider, appUserIDProvider],
        $allTransitiveDependencies: <ProviderOrFamily>{
          StoreReviewRequestProvider.$allTransitiveDependencies0,
          StoreReviewRequestProvider.$allTransitiveDependencies1,
          StoreReviewRequestProvider.$allTransitiveDependencies2,
          StoreReviewRequestProvider.$allTransitiveDependencies3,
          StoreReviewRequestProvider.$allTransitiveDependencies4,
          StoreReviewRequestProvider.$allTransitiveDependencies5,
        },
      );

  static final $allTransitiveDependencies0 = recentMedicationHistoriesFetchProvider;
  static final $allTransitiveDependencies1 = RecentMedicationHistoriesFetchProvider.$allTransitiveDependencies0;
  static final $allTransitiveDependencies2 = appUserIDProvider;
  static final $allTransitiveDependencies3 = AppUserIDProvider.$allTransitiveDependencies0;
  static final $allTransitiveDependencies4 = AppUserIDProvider.$allTransitiveDependencies1;
  static final $allTransitiveDependencies5 = AppUserIDProvider.$allTransitiveDependencies2;

  @override
  String debugGetCreateSourceHash() => _$storeReviewRequestHash();

  @$internal
  @override
  $ProviderElement<StoreReviewRequest> $createElement($ProviderPointer pointer) => $ProviderElement(pointer);

  @override
  StoreReviewRequest create(Ref ref) {
    return storeReviewRequest(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(StoreReviewRequest value) {
    return $ProviderOverride(origin: this, providerOverride: $SyncValueProvider<StoreReviewRequest>(value));
  }
}

String _$storeReviewRequestHash() => r'fa3f5d0a82515d301330551e984071477f847883';
