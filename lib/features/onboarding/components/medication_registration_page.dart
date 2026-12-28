import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:medicalarm/entity/medicine.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/features/medicine_form/page.dart';
import 'package:medicalarm/features/onboarding/components/layout.dart';
import 'package:medicalarm/style/color.dart';
import 'package:medicalarm/utils/analytics/analytics.dart';
import 'package:medicalarm/utils/purchase/purchase.dart';

/// 登録できる飲み方の例を見せ、最初の薬の登録へ案内する。
class OnboardingMedicationRegistrationPage extends HookConsumerWidget {
  /// 回答から作った保存済みプランの時刻。この画面には出さず、登録フォームの初期値に使う。
  final List<MedicationSchedule> schedules;

  const OnboardingMedicationRegistrationPage({super.key, required this.schedules});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOpening = useState(false);
    final customerInfo = ref.watch(customerInfoProvider);

    return PopScope(
      canPop: !isOpening.value,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: OnboardingStepLayout(
          title: L.onboardingMedicationRegistrationTitle,
          subtitle: L.onboardingMedicationExampleBody,
          isBottomAttachedToContent: true,
          bottom: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              ElevatedButton.icon(
                icon: const Icon(Icons.medication_outlined),
                label: Text(L.addMedicine),
                onPressed: isOpening.value
                    ? null
                    : () async {
                        if (isOpening.value) return;
                        isOpening.value = true;
                        analytics.logEvent(name: 'onboarding_medication_add_pressed');
                        // 無料プランのスケジュール上限は通常の登録フォームと同じ条件にする。
                        await showMedicineForm(
                          context,
                          null,
                          initialSchedules:
                              schedules.take(MedicationSchedule.maxCount(hasPremiumEntitlement: customerInfo.value?.hasPremiumEntitlement)).toList(),
                        );
                        if (context.mounted) {
                          isOpening.value = false;
                          Navigator.of(context).pop();
                        }
                      },
              ),
              TextButton(
                onPressed: isOpening.value
                    ? null
                    : () {
                        analytics.logEvent(name: 'onboarding_medication_later_pressed');
                        Navigator.of(context).pop();
                      },
                child: Text(L.onboardingMedicationLater),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OnboardingMedicationExampleCard(
                icon: Icons.child_care,
                doseReceiverName: L.onboardingMedicationExampleChild,
                times: const ['8:00', '19:00'],
                dosage: L.onboardingMedicationExampleChildDosage,
              ),
              const SizedBox(height: 16),
              OnboardingMedicationExampleCard(
                icon: Icons.person_outline,
                doseReceiverName: L.onboardingCareTargetSelf,
                times: const ['20:00'],
                dosage: L.onboardingMedicationExampleSelfDosage,
              ),
              const SizedBox(height: 16),
              OnboardingMedicationExampleCard(
                icon: Icons.elderly,
                doseReceiverName: L.onboardingMedicationExampleParent,
                times: const ['8:00', '12:00', '19:00'],
                dosage: L.onboardingMedicationExampleParentDosage,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 登録できる飲み方の例 1 件を見せるカード。見本のため、押しても何も起きない。
class OnboardingMedicationExampleCard extends StatelessWidget {
  /// 飲む人を表すアイコン。
  final IconData icon;

  /// 飲む人の呼び名。
  final String doseReceiverName;

  /// 飲む時刻の表示。
  final List<String> times;

  /// 1 日に飲む回数と、1 回に飲む量。
  final String dosage;

  const OnboardingMedicationExampleCard({
    super.key,
    required this.icon,
    required this.doseReceiverName,
    required this.times,
    required this.dosage,
  });

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: OnboardingCard(
        child: Row(
          children: [
            Icon(icon, color: Theme.of(context).colorScheme.primary, size: 32),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(doseReceiverName, style: const TextStyle(fontSize: 15)),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 16,
                    children: [
                      for (final time in times) Text(time, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(dosage, style: const TextStyle(fontSize: 15)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
