import 'dart:async';
import 'dart:io';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:medicalarm/components/alert/image_picker.dart';
import 'package:medicalarm/components/error/error_alert.dart';
import 'package:medicalarm/entity/dose_receiver.dart';
import 'package:medicalarm/entity/medication_frequency.dart';
import 'package:medicalarm/entity/medicine.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/features/medicine_image_import/review_sheet.dart';
import 'package:medicalarm/provider/app_user.dart';
import 'package:medicalarm/provider/current_group_id.dart';
import 'package:medicalarm/provider/medicine.dart';
import 'package:medicalarm/utils/analytics/analytics.dart';
import 'package:medicalarm/utils/billing/created_count.dart';
import 'package:medicalarm/utils/date_time/date_time_ext.dart';
import 'package:medicalarm/utils/functions/firebase_functions.dart';
import 'package:medicalarm/utils/image/image.dart';
import 'package:medicalarm/utils/local_notification/client.dart';
import 'package:medicalarm/utils/purchase/purchase.dart';
import 'package:uuid/uuid.dart';

// Functions の抽出結果 (JSON) をレビューシート用の候補に変換する。
// 通知設定はフォームの新規スケジュール (MedicineScheduleAddButton) と同じ既定値にする。
// スケジュール数はフォーム画面 (MedicineScheduleAddButton) と同じプレミアム制限 (scheduleMaxCount) を
// この時点で切り捨てる。登録時ではなく変換時に切り捨てるのは、レビューシートの表示と実際に保存される
// 内容を一致させるため (表示された服用時刻が保存時に黙って消えると飲み忘れにつながる)。
MedicineImageImportCandidate medicineImageImportCandidate({required Map<String, dynamic> generatedMedicine, required int scheduleMaxCount}) {
  final schedules = [
    for (final schedule in (generatedMedicine['schedules'] as List<dynamic>? ?? <dynamic>[]).cast<Map<String, dynamic>>())
      _newSchedule(
        hour: (schedule['hour'] as num).toInt(),
        minute: (schedule['minute'] as num).toInt(),
        quantityMemo: schedule['quantityMemo'] as String? ?? '',
      ),
  ];
  return MedicineImageImportCandidate(
    name: generatedMedicine['name'] as String? ?? '',
    // 保存には 1 件以上のスケジュールが必要 (MedicineFormPage の canSubmit と同じ制約) なため、
    // 服用時刻を読み取れなかった薬はフォームの新規スケジュールと同じ 10:00 を仮設定し、
    // 仮時刻であることをシートに表示する (isScheduleTimeFallback)。
    schedules: schedules.isEmpty ? [_newSchedule(hour: 10, minute: 0, quantityMemo: '')] : schedules.take(scheduleMaxCount).toList(),
    selected: true,
    isScheduleTimeFallback: schedules.isEmpty,
    // 上限で除外した件数はシートに表示し、服用時刻が黙って欠けないようにする
    droppedScheduleCount: schedules.length > scheduleMaxCount ? schedules.length - scheduleMaxCount : 0,
  );
}

// 既定の通知設定を持つスケジュールを作る。既定値は MedicineScheduleAddButton の新規スケジュールに合わせる。
MedicationSchedule _newSchedule({required int hour, required int minute, required String quantityMemo}) {
  return MedicationSchedule(
    id: const Uuid().v4(),
    hour: hour,
    minute: minute,
    quantityMemo: quantityMemo,
    notificationSetting: const MedicineScheduleNotificationSetting(
      isReminderEnabled: true,
      isFollowupEnabled: true,
      useCriticalAlert: false,
      criticalAlertVolume: 0.5,
    ),
    focusConnectSetting: const MedicineScheduleFocusConnectSetting(),
  );
}

/// 選んだ画像を外部の AI (Cloud Functions 経由で OpenAI) に送ってよいかを確かめるダイアログを出す。
/// 「送信」を選んだ時だけ true を返し、「キャンセル」・ダイアログの外側のタップ・戻る操作では false を返す。
Future<bool> showMedicineImageImportConsentDialog(BuildContext context) async {
  return await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(L.medicineImageImportConsentTitle),
          content: Text(L.medicineImageImportConsentMessage),
          actions: [
            TextButton(
              onPressed: () {
                analytics.logEvent(name: 'image_import_consent_cancel_pressed');
                Navigator.of(context).pop(false);
              },
              child: Text(L.cancel),
            ),
            TextButton(
              onPressed: () {
                analytics.logEvent(name: 'image_import_consent_send_pressed');
                Navigator.of(context).pop(true);
              },
              child: Text(L.send),
            ),
          ],
        ),
      ) ??
      false;
}

/// 利用者が送信を許可した時だけ、[imageFile] を [firebaseFunctions] の generateMedicinesFromImage に送り、
/// 抽出結果を返す。許可されなかった時と、ダイアログを閉じた時点で画面が破棄されていた時は何も送らずに null を返す。
/// App Store Review Guidelines 5.1.2 (i) が第三者の AI への個人データの送信の前に明示的な許可を求めるため、送信の直前で確認する。
/// [firebaseFunctions] を受け取るのは、widget test でモックに差し替えて送信の有無を確かめるため。
Future<List<Map<String, dynamic>>?> generateMedicinesFromImageAfterConsent({
  required BuildContext context,
  required FirebaseFunctions firebaseFunctions,
  required File imageFile,
}) async {
  if (!await showMedicineImageImportConsentDialog(context)) {
    return null;
  }
  if (!context.mounted) {
    return null;
  }
  // base64CompressImage は元画像の形式を問わず JPEG に再エンコードするため、元ファイルの拡張子ではなく JPEG 固定で送る
  return await firebaseFunctions.generateMedicinesFromImage(mimeType: 'image/jpeg', base64Image: await base64CompressImage(imageFile));
}

/// お薬手帳・処方箋などの画像から薬を読み取って登録する。
/// 画像選択 → Functions で AI 抽出 → レビューシートで取捨選択 → 選択分を登録、まで行う。
/// [medicines] は表示中の薬一覧で、登録数のプレミアム制限 (Medicine.maxCount) の残り枠計算に使う。
/// 画像を選んでから終わるまで [isImporting] を true にする。
/// [context] の widget が途中で破棄されると登録せずに打ち切るため、処理の間も画面に残り続ける widget のものを渡す。
/// 途中で表示中のグループが変わった時は、[context] の widget が破棄されていても中止したことを表示する。
/// [firebaseFunctions] を受け取るのは、widget test でモックに差し替えて読み取りの途中の状態を作るため。
Future<void> importMedicinesFromImage({
  required BuildContext context,
  required WidgetRef ref,
  required FirebaseFunctions firebaseFunctions,
  required List<Medicine> medicines,
  required ValueNotifier<bool> isImporting,
}) async {
  // provider の値を最初の await より前に確保するのは、await 後の ref 参照が unmount 時に例外になるため。
  // unmount 時やグループ切替時は登録前に中止する (下の各ガードを参照)。
  final customerInfo = ref.read(customerInfoProvider).asData?.value;
  final appUserID = ref.read(appUserIDProvider);
  final medicineAdd = ref.read(medicineAddProvider);
  final registerReminderLocalNotification = ref.read(registerReminderLocalNotificationProvider);
  final medicineMaxCount = Medicine.maxCount(hasPremiumEntitlement: customerInfo?.hasPremiumEntitlement);
  final scheduleMaxCount = MedicationSchedule.maxCount(hasPremiumEntitlement: customerInfo?.hasPremiumEntitlement);
  // グループを切り替えると服薬画面が作り直され、[context] と [ref] の widget が破棄される (#733)。
  // 破棄の後もグループの変化を確かめて中止を知らせるため、画面より外側にある ProviderContainer とルートの Navigator を確保する
  final providerContainer = ProviderScope.containerOf(context, listen: false);
  final rootNavigator = Navigator.of(context, rootNavigator: true);

  final photo = await showImagePickerDialog(context);
  if (photo == null) {
    return;
  }
  // ピッカー表示中に画面遷移で widget が dispose されると、呼び出し元の useState の ValueNotifier への
  // 書き込みが used-after-dispose になるため、try に入る前にここでも打ち切る
  if (!context.mounted) {
    return;
  }
  // インポート開始時点のグループ。処理中にグループが切り替わった場合は登録を中止し、旧グループへの書き込みを防ぐ
  final importGroupID = medicineAdd.database.groupID;
  isImporting.value = true;
  try {
    final generatedMedicines = await generateMedicinesFromImageAfterConsent(
      context: context,
      firebaseFunctions: firebaseFunctions,
      imageFile: File(photo.path),
    );
    if (generatedMedicines == null) {
      return;
    }
    if (providerContainer.read(currentGroupIDProvider) != importGroupID) {
      showMedicineImageImportGroupChangedError(rootNavigator: rootNavigator);
      return;
    }
    if (!context.mounted) {
      return;
    }
    final selectedCandidates = await showMedicineImageImportReviewSheet(
      context: context,
      candidates: [
        for (final generatedMedicine in generatedMedicines)
          medicineImageImportCandidate(generatedMedicine: generatedMedicine, scheduleMaxCount: scheduleMaxCount),
      ],
      maxSelectableCount: medicineMaxCount - countCreatedByUser(items: medicines, userID: appUserID, creatorUserID: (medicine) => medicine.userID),
    );
    if (selectedCandidates == null || selectedCandidates.isEmpty) {
      return;
    }
    if (providerContainer.read(currentGroupIDProvider) != importGroupID) {
      showMedicineImageImportGroupChangedError(rootNavigator: rootNavigator);
      return;
    }
    // unmount 時は保存直前の残り枠の再計算に使う ref を読めないため、登録自体を中止する
    if (!context.mounted) {
      return;
    }
    // AI 抽出・レビュー中に通常のフォームから薬が追加されていると、開始時に計算した残り枠が
    // 古くなり Medicine.maxCount を超えて保存できてしまうため、保存直前に最新の一覧で再計算する
    if (countCreatedByUser(
              items: ref.read(activeMedicinesProvider).value ?? medicines,
              userID: appUserID,
              creatorUserID: (medicine) => medicine.userID,
            ) +
            selectedCandidates.length >
        medicineMaxCount) {
      showErrorAlert(context, L.medicineMaxCount(medicineMaxCount));
      return;
    }
    // 複数件の登録は WriteBatch で原子的に行う (途中失敗による部分保存と、再実行時の重複登録を防ぐ)
    await medicineAdd.callAll(
      medicineInputs: [
        for (final candidate in selectedCandidates)
          (
            name: candidate.name,
            frequency: const MedicationFrequency.daily(),
            schedules: candidate.schedules,
            doseReceiver: DoseReceiver.firstUser(userID: appUserID),
            memo: '',
            memoImageURL: '',
            // 最低服用間隔は画像から抽出しないため未設定。登録後にフォームで設定できる
            minimumDoseIntervalHours: null,
            beganDateTime: today(),
          ),
      ],
    );
    unawaited(registerReminderLocalNotification());
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(L.medicineImageImportCompletedSnackbar(selectedCandidates.length))));
    }
  } catch (e) {
    if (context.mounted) {
      showErrorAlert(context, e.toString());
    }
  } finally {
    // 画像圧縮・AI 呼び出し中に画面遷移で widget が dispose された後に
    // useState の ValueNotifier へ書き込むと used-after-dispose になるためガードする
    if (context.mounted) {
      isImporting.value = false;
    }
  }
}

/// 読み取りの途中で表示中のグループが変わり、登録を中止したことを [rootNavigator] の上に表示する。
/// [rootNavigator] は服薬画面より外側にあり、グループの切り替えで画面が作り直されても破棄されない。
void showMedicineImageImportGroupChangedError({required NavigatorState rootNavigator}) {
  if (!rootNavigator.mounted) {
    return;
  }
  showErrorAlert(rootNavigator.context, L.medicineImageImportGroupChangedError);
}
