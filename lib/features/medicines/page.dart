import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:medicalarm/components/error/error_alert.dart';
import 'package:medicalarm/components/fab/layout.dart';
import 'package:medicalarm/components/loading/indicator.dart';
import 'package:medicalarm/components/retry/page.dart';
import 'package:medicalarm/entity/medicine.dart';
import 'package:medicalarm/features/medications/components/add_button.dart';
import 'package:medicalarm/features/medicine_form/page.dart';
import 'package:medicalarm/provider/medicine.dart';
import 'package:medicalarm/style/color.dart';
import 'package:medicalarm/utils/analytics/analytics.dart';
import 'package:medicalarm/utils/local_notification/client.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/components/app_bar/horizontal_safe_area_app_bar.dart';

class MedicinesPage extends HookConsumerWidget {
  const MedicinesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final medicines = ref.watch(activeMedicinesProvider);

    return Retry(
      retry: () => ref.invalidate(activeMedicinesProvider),
      child: medicines.when(
        data: (medicines) => MedicinesPageBody(medicines: medicines),
        error: (error, stackTrace) => RetryPage(exception: error),
        loading: () => const IndicatorPage(),
      ),
    );
  }
}

class MedicinesPageBody extends HookConsumerWidget {
  final List<Medicine> medicines;
  const MedicinesPageBody({super.key, required this.medicines});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: HorizontalSafeAreaAppBar(
        appBar: AppBar(
          title: Text(L.medicineList),
        ),
      ),
      body: FloatingActionButtonLayout(
        // 左右の safe area (iPhone Duo の右端のステータス表示の列) にカードの編集アイコンと Switch が重ならないよう避ける (#370)
        scaffoldBody: SafeArea(
          child: ListView(
            // 下余白は画面下部の登録のボタンの高さぶん取り、末尾のカードが FAB と
            // FloatingActionButtonLayout が本文の末尾に重ねるフェード (24) のどちらにもかからないようにする (#288)
            padding: const EdgeInsets.only(top: 16.0, bottom: medicalAddFloatingActionButtonBottomInset),
            children: medicines
                .map((medicine) => Column(
                      children: [
                        MedicinesPageSection(medicine: medicine),
                        const SizedBox(height: 10),
                      ],
                    ))
                .toList(),
          ),
        ),
        floatingActionButton: MedicalAddFloatingActionButtonChild(
          medicines: medicines,
          showsAddMedicineButton: true,
          isImporting: useState(false),
        ),
      ),
    );
  }
}

class MedicinesPageSection extends HookConsumerWidget {
  final Medicine medicine;
  const MedicinesPageSection({super.key, required this.medicine});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0),
          child: Container(
            padding: const EdgeInsetsDirectional.only(start: 10.0, top: 10.0),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.border),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.1),
                  spreadRadius: 2,
                  blurRadius: 5,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 10.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        // 右上に重ねる編集アイコン (幅 20) に、長い名前が隠れないようにする
                        padding: const EdgeInsetsDirectional.only(end: 28.0),
                        child: Text(
                          medicine.name,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: TextColor.main,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        medicine.doseReceiver.name,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      for (final schedule in medicine.schedules) ...[
                        MedicinesPageMedicationScheduleRow(schedule: schedule, isPaused: medicine.pausedDateTime != null),
                      ],
                      if (medicine.memo.isNotEmpty) ...[
                        Text(medicine.memo),
                      ],
                    ],
                  ),
                ),
                // Switch は見える部分 (オンの時のつまみ) の外側に 10 の余白を持つため、右の余白を付けずに置いて、見える右端を編集アイコンの右端にそろえる
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Flexible(
                      child: Text(
                        medicine.pausedDateTime == null ? L.medicineStatusTaking : L.medicineStatusPaused,
                        textAlign: TextAlign.end,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    Semantics(
                      identifier: 'medicine_pause_switch',
                      child: Switch(
                        value: medicine.pausedDateTime == null,
                        onChanged: (value) async {
                          analytics.logEvent(name: 'medicines_pause_switch_changed');
                          try {
                            await ref.read(medicineSetPausedProvider).call(
                                  medicineID: medicine.id,
                                  medicine: medicine,
                                  pausedDateTime: value ? null : DateTime.now(),
                                );
                            unawaited(ref.read(registerReminderLocalNotificationProvider).call());
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(value ? L.medicineResumedSnackbar(medicine.name) : L.medicinePausedSnackbar(medicine.name))),
                              );
                            }
                          } catch (e) {
                            if (context.mounted) {
                              showErrorAlert(context, e.toString());
                            }
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        PositionedDirectional(
          // アイコンのボタンの内側の余白 14 と合わせて、アイコンの右端をカードの中身の右端 (カードの外の余白 16 + 枠線 1 + 内側の余白 10) にそろえる
          end: 13,
          top: 0,
          // E2E (maestro) は、ListView の項目のノードに束ねられる tooltip の文字列ではなく、右下の Switch と同じく identifier で探す (#388)。
          // MergeSemantics で identifier を IconButton のタップ操作と同じ 1 ノードにまとめる。iOS は label・操作を持たないノードを
          // アクセシビリティ要素にせず、identifier だけのノードは XCUITest (maestro) から見えないため
          child: MergeSemantics(
            child: Semantics(
              identifier: 'medicine_edit_button',
              child: IconButton(
                padding: EdgeInsets.zero,
                tooltip: L.medicineEditTooltip,
                onPressed: () {
                  analytics.logEvent(name: 'medicines_edit_pressed');
                  showMedicineForm(context, medicine);
                },
                icon: const Icon(Icons.edit, size: 20),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class MedicinesPageMedicationScheduleRow extends StatelessWidget {
  final MedicationSchedule schedule;

  /// 服用を一時停止している薬の行か。止まっている予定だと分かるよう文字を薄くする。
  final bool isPaused;
  const MedicinesPageMedicationScheduleRow({super.key, required this.schedule, required this.isPaused});

  @override
  Widget build(BuildContext context) {
    final color = isPaused ? TextColor.gray : null;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          schedule.toTimeString(),
          style: TextStyle(fontSize: 16, color: color),
        ),
        if (schedule.quantityMemo.isNotEmpty) ...[
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              schedule.quantityMemo,
              textAlign: TextAlign.end,
              style: TextStyle(color: color),
            ),
          ),
        ],
      ],
    );
  }
}
