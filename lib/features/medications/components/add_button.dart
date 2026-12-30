import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:medicalarm/components/loading/loading.dart';
import 'package:medicalarm/entity/medicine.dart';
import 'package:medicalarm/features/medicine_form/page.dart';
import 'package:medicalarm/features/medicine_image_import/import_from_image.dart';
import 'package:medicalarm/features/preium_introduction/premium_introduction_sheet.dart';
import 'package:medicalarm/provider/app_user.dart';
import 'package:medicalarm/style/color.dart';
import 'package:medicalarm/utils/analytics/analytics.dart';
import 'package:medicalarm/utils/billing/created_count.dart';
import 'package:medicalarm/utils/functions/firebase_functions.dart';
import 'package:medicalarm/utils/purchase/purchase.dart';
import 'package:medicalarm/features/localization/l.dart';

/// [MedicalAddFloatingActionButtonChild] を FloatingActionButtonLayout に載せた時に、
/// スクロール内容の下端が隠れないよう各画面が確保する余白。
/// 内訳は「薬を登録」ボタン(ElevatedButton の minimumSize 48) +
/// FloatingActionButtonLayout が末尾に足す 20 + 余裕 16。
const double medicalAddFloatingActionButtonBottomInset = 84;

/// 薬を登録する方法。
enum MedicineAddMethod {
  /// 登録のフォームに手で入力する。
  form,

  /// お薬手帳・処方箋などの画像から読み取る。
  image,
}

/// 薬を登録する方法を選ぶダイアログを出し、選んだ方法を返す。選ばずに閉じた時は null を返す。
Future<MedicineAddMethod?> showMedicineAddMethodDialog(BuildContext context) async {
  return await showDialog<MedicineAddMethod>(
    context: context,
    builder: (context) => AlertDialog(
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(L.medicineAddManually),
            leading: const Icon(Icons.edit),
            onTap: () {
              analytics.logEvent(name: 'medicine_add_method_form_selected');
              Navigator.of(context).pop(MedicineAddMethod.form);
            },
          ),
          ListTile(
            title: Text(L.medicineImageImport),
            leading: const Icon(Icons.photo_camera),
            onTap: () {
              analytics.logEvent(name: 'medicine_add_method_image_selected');
              Navigator.of(context).pop(MedicineAddMethod.image);
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            analytics.logEvent(name: 'medicine_add_method_close_pressed');
            Navigator.of(context).pop();
          },
          child: Text(L.close),
        ),
      ],
    ),
  );
}

/// 薬を登録する方法を選ばせ、選んだ方法の登録を始める。登録の画面が閉じるか、画像からの登録が終わるまで待つ。
/// [initialSchedules] は手入力のフォームに初めから入れる時刻。
/// [medicines]・[isImporting] と、[context] に渡す widget の条件は [importMedicinesFromImage] と同じ。
Future<void> selectMethodAndAddMedicine({
  required BuildContext context,
  required WidgetRef ref,
  required List<Medicine> medicines,
  required List<MedicationSchedule> initialSchedules,
  required ValueNotifier<bool> isImporting,
}) async {
  final medicineAddMethod = await showMedicineAddMethodDialog(context);
  if (medicineAddMethod == null || !context.mounted) return;
  switch (medicineAddMethod) {
    case MedicineAddMethod.form:
      await showMedicineForm(context, null, initialSchedules: initialSchedules);
    case MedicineAddMethod.image:
      await importMedicinesFromImage(context: context, ref: ref, firebaseFunctions: functions, medicines: medicines, isImporting: isImporting);
  }
}

class MedicalAddFloatingActionButtonChild extends HookConsumerWidget {
  const MedicalAddFloatingActionButtonChild({super.key, required this.medicines, required this.showsAddMedicineButton, required this.isImporting});

  final List<Medicine> medicines;

  /// 「薬を登録」のボタンを出すか。同じ文言のボタンを持つ未登録の時刻のカードが本文に出ている間は false を渡す。
  final bool showsAddMedicineButton;

  /// 画像からの登録の処理中か。同じ画面のほかの登録のボタンと共有し、処理中はどのボタンからも登録を始めさせない。
  final ValueNotifier<bool> isImporting;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customerInfo = ref.watch(customerInfoProvider).asData?.value;
    final appUserID = ref.watch(appUserIDProvider);
    final createdMedicinesCount = countCreatedByUser(items: medicines, userID: appUserID, creatorUserID: (medicine) => medicine.userID);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: Column(
        children: [
          if (createdMedicinesCount >= Medicine.maxCount(hasPremiumEntitlement: customerInfo?.hasPremiumEntitlement)) ...[
            Text(
              L.medicineMaxCount(Medicine.maxCount(hasPremiumEntitlement: customerInfo?.hasPremiumEntitlement)),
              style: const TextStyle(color: TextColor.danger),
            ),
            const SizedBox(height: 4),
            if (customerInfo?.hasPremiumEntitlement == false) ...[
              TextButton(
                onPressed: () {
                  analytics.logEvent(name: 'medications_add_premium_pressed');
                  showPremiumIntroductionSheet(context);
                },
                child: Text(
                  L.increaseMedicineLimitWithPremium(Medicine.maxCount(hasPremiumEntitlement: true)),
                  style: const TextStyle(color: Colors.blue, fontWeight: FontWeight.bold, decoration: TextDecoration.underline),
                ),
              ),
            ],
          ],
          if (showsAddMedicineButton) ...[
            ElevatedButton.icon(
              onPressed: createdMedicinesCount < Medicine.maxCount(hasPremiumEntitlement: customerInfo?.hasPremiumEntitlement) && !isImporting.value
                  ? () {
                      analytics.logEvent(name: 'medications_add_pressed');
                      selectMethodAndAddMedicine(
                        context: context,
                        ref: ref,
                        medicines: medicines,
                        initialSchedules: const [],
                        isImporting: isImporting,
                      );
                    }
                  : null,
              icon: const Icon(Icons.add),
              label: Loading(isLoading: isImporting.value, child: Text(L.addMedicine)),
            ),
          ],
        ],
      ),
    );
  }
}
