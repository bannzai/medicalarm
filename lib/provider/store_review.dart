import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:medicalarm/entity/medication_history.dart';
import 'package:medicalarm/provider/app_user.dart';
import 'package:medicalarm/provider/medication_history.dart';
import 'package:medicalarm/utils/analytics/error.dart';
import 'package:medicalarm/utils/date_time/date_time_ext.dart';
import 'package:medicalarm/utils/shared_preferences/keys.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'store_review.g.dart';

/// 評価を頼むまでに、服薬の記録が今日を含めて続いている必要がある日数。
/// 3 日は実測の根拠が無い仮の値。始めたばかりの人に頼まず、毎日飲む人なら 1 週間以内に届く長さとして選んだ (#723)
const _requiredConsecutiveRecordedDays = 3;

/// 利用者が服薬をチェックしてから、評価を頼んでよい時間の上限。
/// オフラインの書き込みは通信が戻るまで完了せず、次にアプリを開いた時に完了すると、開いただけで頼むことになるため打ち切る。
/// 10 秒は Firestore の SDK が接続できない時にオフラインと見なすまでの時間に合わせた
/// (https://github.com/firebase/firebase-ios-sdk/blob/main/Firestore/core/src/remote/online_state_tracker.cc の kOnlineStateTimeout)
const _storeReviewRequestTimeLimit = Duration(seconds: 10);

/// 服薬の記録が続いている人に、App Store の評価を頼む iOS 標準のダイアログの表示を、アプリの同じバージョンにつき 1 回だけ求める (#723)
class StoreReviewRequest {
  /// 服薬の記録が続いているかの判定に使う、直近の服薬記録の取得
  final RecentMedicationHistoriesFetch recentMedicationHistoriesFetch;

  /// 記録した本人(自分)の uid。ほかのメンバーの記録を日数に数えないために使う
  final String userID;

  /// リリースビルドか。開発時は評価のダイアログを求めると画面が固まるため、false の時は何もしない
  final bool isReleaseMode;

  /// 評価のダイアログの表示を OS に求める窓口
  final InAppReview inAppReview;

  StoreReviewRequest({required this.recentMedicationHistoriesFetch, required this.userID, required this.isReleaseMode, required this.inAppReview});

  /// 服薬の記録の書き込みが成功した直後に呼ぶ。条件を満たさない時は何もしない。失敗は記録するだけで、呼び出し元へ投げない。
  /// 頼んだバージョンを保存できない時は、記録のたびに頼み直すのを避けるため頼まない。求める処理が失敗した時も、同じバージョンではもう頼まない。
  /// [checkedDateTime] は利用者が服薬をチェックした時刻。
  /// [isCheckedRowShown] は、チェックしてからアプリが前面にあり続け、チェックした行が、取り消されずチェック済みのまま、別の画面・ダイアログ・タブに切り替わらずに表示されているかを返す。
  /// 判定の待ち時間の間に変わるため、値ではなく関数で受け取って求める直前に確かめる
  Future<void> call({required DateTime checkedDateTime, required bool Function() isCheckedRowShown}) async {
    if (!isReleaseMode || defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    try {
      final appVersion = (await PackageInfo.fromPlatform()).version;
      final sharedPreferences = await SharedPreferences.getInstance();

      /// このバージョンで既に頼んだか。判定の途中で変わるため、呼ぶたびに保存した値を読む
      bool isRequested() => sharedPreferences.getString(StringKey.storeReviewRequestedVersion) == appVersion;
      if (isRequested()) {
        return;
      }

      final firstRequiredDate = today().addDays(1 - _requiredConsecutiveRecordedDays);
      final takeMedicationHistories = effectiveTakeMedicationHistories(
        await recentMedicationHistoriesFetch.call(recordedSinceDateTime: firstRequiredDate),
      ).where((history) => (history.recordedByUserID ?? history.userID) == userID);
      for (var offset = 0; offset < _requiredConsecutiveRecordedDays; offset++) {
        if (!takeMedicationHistories.any((history) => isSameDay(history.recordedDateTime, firstRequiredDate.addDays(offset)))) {
          return;
        }
      }

      // 続けて記録した時は複数の判定が並んで走る。取得を待つ間に別の判定が頼んでいたら、ここで止める。
      // 取得を待つ間に日付が変わった時は、確かめた 3 日に今日が含まれないため、次の記録に回す
      if (isRequested() ||
          !isSameDay(today(), firstRequiredDate.addDays(_requiredConsecutiveRecordedDays - 1)) ||
          !isCheckedRowShown() ||
          now().difference(checkedDateTime) > _storeReviewRequestTimeLimit) {
        return;
      }
      if (!await sharedPreferences.setString(StringKey.storeReviewRequestedVersion, appVersion)) {
        throw StateError('ストアの評価を頼んだバージョンを保存できませんでした');
      }
      // 保存を待つ間に行が隠れた時は求めず、次の記録で頼めるように保存した値を消す
      if (!isCheckedRowShown()) {
        await sharedPreferences.remove(StringKey.storeReviewRequestedVersion);
        return;
      }
      await inAppReview.requestReview();
    } catch (e, st) {
      errorLogger.recordError(e, st);
    }
  }
}

/// ログイン中のユーザーと表示中のグループの服薬記録で判定する [StoreReviewRequest] を返す
@Riverpod(dependencies: [recentMedicationHistoriesFetch, appUserID])
StoreReviewRequest storeReviewRequest(Ref ref) {
  return StoreReviewRequest(
    recentMedicationHistoriesFetch: ref.watch(recentMedicationHistoriesFetchProvider),
    userID: ref.watch(appUserIDProvider),
    isReleaseMode: kReleaseMode,
    inAppReview: InAppReview.instance,
  );
}
