import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:medicalarm/components/error/error_alert.dart';
import 'package:medicalarm/components/loading/loading.dart';
import 'package:medicalarm/entity/dose_receiver.dart';
import 'package:medicalarm/entity/medicine.dart';
import 'package:medicalarm/entity/onboarding_medication_plan.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/features/medications/components/card_layout.dart';
import 'package:medicalarm/provider/app_user.dart';
import 'package:medicalarm/provider/current_group_id.dart';
import 'package:medicalarm/provider/dose_receiver.dart';
import 'package:medicalarm/provider/onboarding_medication_plan.dart';
import 'package:medicalarm/utils/analytics/analytics.dart';
import 'package:medicalarm/utils/date_time/date_time_ext.dart';
import 'package:medicalarm/utils/purchase/purchase.dart';

/// 薬がまだ登録されていないときだけ、作成日以降のカレンダーに表示する保存済みプランとその服用者を返す。
/// 表示するものが無ければ null。参照する provider を [ref] で watch するため build の中でだけ呼ぶ。
({OnboardingMedicationPlan plan, DoseReceiver doseReceiver})? watchMedicationPlaceholder({required WidgetRef ref, required DateTime date}) {
  final groupID = ref.watch(currentGroupIDProvider);
  if (groupID == null || ref.watch(hasRegisteredMedicinesProvider).asData?.value != false) return null;
  final plan = ref.watch(onboardingMedicationPlanStoreProvider(userID: ref.watch(appUserIDProvider), groupID: groupID));
  if (plan == null || date.date().isBefore(plan.createdDateTime.date())) return null;
  final doseReceiver = ref.watch(doseReceiversProvider).value?.firstWhereOrNull((receiver) => receiver.id == plan.doseReceiverID);
  return doseReceiver == null ? null : (plan: plan, doseReceiver: doseReceiver);
}

/// [watchMedicationPlaceholder] が返すプランの時刻ごとに、薬が未登録のカードを並べる。
class MedicationPlaceholderCards extends ConsumerWidget {
  /// カレンダーで選択している日。
  final DateTime date;

  /// 画像からの登録の処理中か。同じ画面のほかの登録のボタンと共有する。
  final ValueNotifier<bool> isImporting;

  /// カードの登録のボタンを押した時に、[initialSchedules] を初めから入れる時刻として登録を始める。
  /// コールバックにするのは、画像からの登録の途中で日付の切り替えや薬の登録によりカードや一覧の並びが変わり、
  /// この widget が作り直されても、[isImporting] を持つ画面の context で処理を最後まで続けるため。
  final Future<void> Function({required List<MedicationSchedule> initialSchedules}) onAddMedicine;

  const MedicationPlaceholderCards({super.key, required this.date, required this.isImporting, required this.onAddMedicine});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final placeholder = watchMedicationPlaceholder(ref: ref, date: date);
    if (placeholder == null) return const SizedBox.shrink();

    return Column(
      children: [
        for (final schedule in placeholder.plan.schedules) ...[
          MedicationPlaceholderTile(
            key: ValueKey(schedule.id),
            plan: placeholder.plan,
            schedule: schedule,
            doseReceiverName: placeholder.doseReceiver.name,
            isImporting: isImporting,
            onAddMedicine: onAddMedicine,
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

/// 薬の代わりに登録導線を持つカード。服薬済みとして記録できるチェック欄は持たない。
class MedicationPlaceholderTile extends HookConsumerWidget {
  /// 保存済みの未登録プラン。
  final OnboardingMedicationPlan plan;

  /// このカードに表示する時刻。
  final MedicationSchedule schedule;

  /// プランに紐づくデフォルト服用者の現在の名前。
  final String doseReceiverName;

  /// 画像からの登録の処理中か。処理中は登録のボタンを押せなくし、処理中の表示を出す。
  final ValueNotifier<bool> isImporting;

  /// 登録のボタンを押した時に、[initialSchedules] を初めから入れる時刻として登録を始める。
  /// コールバックにする理由は [MedicationPlaceholderCards.onAddMedicine] を参照。
  final Future<void> Function({required List<MedicationSchedule> initialSchedules}) onAddMedicine;

  const MedicationPlaceholderTile({
    super.key,
    required this.plan,
    required this.schedule,
    required this.doseReceiverName,
    required this.isImporting,
    required this.onAddMedicine,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOperating = useState(false);
    final customerInfo = ref.watch(customerInfoProvider);

    return MedicationCardLayout(
      time: schedule.toTimeString(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(doseReceiverName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(L.onboardingMedicationPlaceholderTitle, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(L.onboardingMedicationPlaceholderBody),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            children: [
              Semantics(
                  identifier: 'onboarding_placeholder_add_${schedule.id}',
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.add),
                    label: Loading(isLoading: isImporting.value, child: Text(L.addMedicine)),
                    onPressed: isOperating.value || isImporting.value
                        ? null
                        : () async {
                            if (isOperating.value) return;
                            isOperating.value = true;
                            analytics.logEvent(name: 'onboarding_placeholder_add_pressed');
                            await onAddMedicine(
                              initialSchedules: plan.schedules
                                  .take(MedicationSchedule.maxCount(hasPremiumEntitlement: customerInfo.value?.hasPremiumEntitlement))
                                  .toList(),
                            );
                            if (context.mounted) isOperating.value = false;
                          },
                  )),
              Semantics(
                  identifier: 'onboarding_placeholder_delete_${schedule.id}',
                  child: TextButton(
                    onPressed: isOperating.value
                        ? null
                        : () async {
                            if (isOperating.value) return;
                            isOperating.value = true;
                            analytics.logEvent(name: 'onboarding_placeholder_delete');
                            try {
                              await ref
                                  .read(onboardingMedicationPlanStoreProvider(userID: plan.userID, groupID: plan.groupID).notifier)
                                  .removeSchedule(scheduleID: schedule.id);
                            } catch (error) {
                              if (context.mounted) showErrorAlert(context, error.toString());
                            } finally {
                              if (context.mounted) isOperating.value = false;
                            }
                          },
                    child: Text(L.onboardingMedicationPlaceholderDelete),
                  )),
            ],
          ),
        ],
      ),
    );
  }
}
