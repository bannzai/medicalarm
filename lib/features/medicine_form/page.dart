import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:medicalarm/components/button/buttons.dart';
import 'package:medicalarm/components/error/error_alert.dart';
import 'package:medicalarm/components/fab/layout.dart';
import 'package:medicalarm/components/keyboard/toolbar.dart';
import 'package:medicalarm/components/loading/loading.dart';
import 'package:medicalarm/components/sheet/full_screen_modal_bottom_sheet.dart';
import 'package:medicalarm/entity/dose_receiver.dart';
import 'package:medicalarm/entity/medication_frequency.dart';
import 'package:medicalarm/entity/medicine.dart';
import 'package:medicalarm/features/medicine_form/components/additional_info/section.dart';
import 'package:medicalarm/features/medicine_form/components/begin/tile.dart';
import 'package:medicalarm/features/medicine_form/components/interval/tile.dart';
import 'package:medicalarm/features/medicine_form/components/medication_frequency/tile.dart';
import 'package:medicalarm/features/medicine_form/components/name_text_field.dart';
import 'package:medicalarm/features/medicine_form/components/pause/tile.dart';
import 'package:medicalarm/features/medicine_form/components/schedule/section.dart';
import 'package:medicalarm/provider/app_user.dart';
import 'package:medicalarm/provider/medicine.dart';
import 'package:medicalarm/theme/form.dart';
import 'package:medicalarm/utils/analytics/analytics.dart';
import 'package:medicalarm/utils/date_time/date_time_ext.dart';
import 'package:medicalarm/utils/local_notification/client.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/components/app_bar/horizontal_safe_area_app_bar.dart';

/// 「薬を削除」の文字を拡大する倍率の上限。
/// AppBar の見出しと同じ倍率 (Flutter の AppBar の見出しの上限 1.34) で止め、文字を拡大しても AppBar からはみ出さないようにする
const _deleteButtonMaxTextScaleFactor = 1.34;

class MedicineFormPage extends HookConsumerWidget {
  final Medicine? medicine;

  /// オンボーディングで用意した時刻。通常の新規登録では時刻を指定しないため空にする。
  final List<MedicationSchedule> initialSchedules;

  const MedicineFormPage({super.key, required this.medicine, this.initialSchedules = const []});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userID = ref.watch(appUserIDProvider);
    final name = useState(medicine?.name ?? '');
    final frequency = useState(medicine?.frequency ?? const MedicationFrequency.daily());
    final begin = useState(medicine?.beganDateTime ?? today());
    final minimumDoseIntervalHours = useState(medicine?.minimumDoseIntervalHours);
    final schedules = useState(medicine?.schedules ?? initialSchedules);
    final primaryColor = Theme.of(context).colorScheme.primary;
    final memo = useState(medicine?.memo ?? '');
    final memoImageURL = useState(medicine?.memoImageURL ?? '');
    final doseReceiver = useState<DoseReceiver>(medicine?.doseReceiver ?? DoseReceiver.firstUser(userID: userID));

    // MedicinePauseTile 等で編集中に外部から更新された pausedDateTime を保存処理に取り込むため、activeMedicinesProvider から最新の Medicine を解決する
    final currentMedicine =
        medicine == null ? null : ref.watch(activeMedicinesProvider).value?.firstWhereOrNull((m) => m.id == medicine!.id) ?? medicine;

    final medicineAdd = ref.watch(medicineAddProvider);
    final medicineUpdate = ref.watch(medicineUpdateProvider);

    final isLoading = useState(false);
    final canSubmit = name.value.isNotEmpty && schedules.value.isNotEmpty;

    final registerReminderLocalNotification = ref.watch(registerReminderLocalNotificationProvider);

    final nameFocusNode = useFocusNode();
    final memoFocusNode = useFocusNode();

    Future<void> submit() async {
      if (currentMedicine == null) {
        await medicineAdd(
          name: name.value,
          frequency: frequency.value,
          schedules: schedules.value,
          memo: memo.value,
          memoImageURL: memoImageURL.value,
          doseReceiver: doseReceiver.value,
          minimumDoseIntervalHours: minimumDoseIntervalHours.value,
          beganDateTime: begin.value,
        );
      } else {
        await medicineUpdate(
          medicineID: currentMedicine.id,
          medicine: currentMedicine,
          name: name.value,
          frequency: frequency.value,
          schedules: schedules.value,
          memo: memo.value,
          memoImageURL: memoImageURL.value,
          doseReceiver: doseReceiver.value,
          minimumDoseIntervalHours: minimumDoseIntervalHours.value,
          beganDateTime: begin.value,
        );
      }
    }

    return DraggableScrollableSheet(
        initialChildSize: 1.0,
        maxChildSize: 1.0,
        builder: (context, scrollController) {
          return GestureDetector(
            onTap: () {
              FocusScope.of(context).unfocus();
            },
            child: FormTheme(
              // showModalBottomSheet 内では ScaffoldMessenger.of がルート側に解決され、
              // 全画面モーダルの背後に SnackBar が表示されて見えないため、モーダル内に ScaffoldMessenger を持つ
              child: ScaffoldMessenger(
                child: Scaffold(
                  appBar: HorizontalSafeAreaAppBar(
                    appBar: AppBar(
                      // 「薬を削除」の文字のボタンが幅を取り、見出しの長い言語では見出しが途中で切れるため、入る大きさまで縮める
                      title: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(L.medicineRegistration, style: TextStyle(color: primaryColor)),
                      ),
                      actions: [
                        if (medicine case final medicine?)
                          MediaQuery.withClampedTextScaling(
                            maxScaleFactor: _deleteButtonMaxTextScaleFactor,
                            child: TextButton(
                              // 2 行に折り返した文字が AppBar の高さ 56 に収まるよう、上下の余白を無くす。左右は本文の欄の左右の余白と同じ 12 にして、文字の右端を欄の右端にそろえる
                              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12)),
                              onPressed: () async {
                                analytics.logEvent(name: 'medicine_form_delete_pressed');
                                try {
                                  unawaited(ref.read(registerReminderLocalNotificationProvider).call());
                                  await ref.read(medicineDeleteProvider).call(medicineID: medicine.id);
                                  if (context.mounted) {
                                    Navigator.of(context).pop();
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    showErrorAlert(context, e.toString());
                                  }
                                }
                              },
                              // テーマの 16 では長い言語で見出しがほとんど残らないため、Material のボタンの文字の既定 (labelLarge) の 14 にする
                              child: ConstrainedBox(
                                // 訳の長い言語 (フランス語の「Supprimer le médicament」等) では折り返し、戻るボタンを除いた幅の半分ほどを見出しに残す
                                constraints: const BoxConstraints(maxWidth: 120),
                                // 1 つの単語が長い言語 (ウェールズ語の「meddyginiaeth」等) で文字を拡大しても、途中で切らずに入る大きさまで縮める
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: ConstrainedBox(
                                    // 折り返す幅を文字と同じ倍率で広げ、拡大しても折り返す位置を変えない
                                    constraints: BoxConstraints(
                                      maxWidth: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: _deleteButtonMaxTextScaleFactor).scale(120),
                                    ),
                                    child: Text(
                                      L.deleteMedicine,
                                      textAlign: TextAlign.center,
                                      textWidthBasis: TextWidthBasis.longestLine,
                                      style: const TextStyle(fontSize: 14),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  body: FloatingActionButtonLayout(
                    scaffoldBody: SafeArea(
                      child: Stack(
                        children: [
                          Column(
                            children: [
                              Expanded(
                                child: SingleChildScrollView(
                                  padding: const EdgeInsets.only(bottom: 60.0),
                                  child: Column(
                                    children: [
                                      Padding(
                                        // 名前の欄のラベルは枠の上端から上に半分はみ出すため、文字を拡大しても AppBar に隠れないよう上の余白も広げる
                                        padding: EdgeInsets.only(top: 8.0 + MediaQuery.textScalerOf(context).scale(8), bottom: 16.0),
                                        child: Column(
                                          children: [
                                            MedicineFormNameTextField(name: name, focusNode: nameFocusNode),
                                            const SizedBox(height: 6),
                                            MedicationFrequencyTile(frequency: frequency),
                                            const SizedBox(height: 6),
                                            MedicationBeginTile(begin: begin),
                                            const SizedBox(height: 6),
                                            MedicationIntervalTile(minimumDoseIntervalHours: minimumDoseIntervalHours),
                                            if (currentMedicine != null) ...[
                                              const SizedBox(height: 6),
                                              MedicinePauseTile(medicine: currentMedicine),
                                            ],
                                          ],
                                        ),
                                      ),
                                      const Divider(color: Colors.black, height: 1),
                                      MedicineScheduleSection(schedules: schedules, medicine: currentMedicine),
                                      const Divider(color: Colors.black, height: 1),
                                      MedicineAdditionalInfoSection(
                                        memo: memo,
                                        memoImageURL: memoImageURL,
                                        doseReceiver: doseReceiver,
                                        memoFocusNode: memoFocusNode,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (nameFocusNode.hasFocus || memoFocusNode.hasFocus) ...[
                                KeyboardToolbar(
                                  doneButton: AlertButton(
                                    text: L.completed,
                                    onPressed: () async {
                                      analytics.logEvent(name: 'medicine_form_done_button_pressed');
                                      nameFocusNode.unfocus();
                                      memoFocusNode.unfocus();
                                    },
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    floatingActionButton: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: ElevatedButton.icon(
                        onPressed: canSubmit
                            ? () async {
                                analytics.logEvent(name: 'medicine_form_save_pressed');
                                try {
                                  if (isLoading.value) {
                                    return;
                                  }
                                  isLoading.value = true;

                                  await submit();
                                  unawaited(registerReminderLocalNotification());

                                  if (context.mounted) {
                                    Navigator.pop(context, true);
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    showErrorAlert(context, e.toString());
                                  }
                                } finally {
                                  isLoading.value = false;
                                }
                              }
                            : null,
                        label: Loading(
                          isLoading: isLoading.value,
                          child: Text(L.save),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        });
  }
}

/// フォームを開き、保存した場合だけ true を返す。通常の登録では初期時刻を用意しない。
Future<bool?> showMedicineForm(BuildContext context, Medicine? medicine, {List<MedicationSchedule> initialSchedules = const []}) {
  return showFullScreenModalBottomSheet<bool>(
    context: context,
    paintsStatusBar: true,
    builder: (context) => MedicineFormPage(medicine: medicine, initialSchedules: initialSchedules),
  );
}
