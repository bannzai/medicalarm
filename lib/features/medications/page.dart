import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:medicalarm/utils/riverpod/async_value_group.dart';
import 'package:medicalarm/utils/riverpod/read_future.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:medicalarm/components/admob/admob.dart';
import 'package:medicalarm/components/avatar/dose_receiver_avatar.dart';
import 'package:medicalarm/components/banner/account_link_banner.dart';
import 'package:medicalarm/components/calendar/weekly/pager.dart';
import 'package:medicalarm/components/error/error_alert.dart';
import 'package:medicalarm/components/fab/layout.dart';
import 'package:medicalarm/components/loading/indicator.dart';
import 'package:medicalarm/components/retry/page.dart';
import 'package:medicalarm/entity/group_member_notification_settings.dart';
import 'package:medicalarm/entity/medication_history.dart';
import 'package:medicalarm/entity/medicine.dart';
import 'package:medicalarm/features/medications/components/add_button.dart';
import 'package:medicalarm/features/medications/components/card_layout.dart';
import 'package:medicalarm/features/medications/components/placeholder_cards.dart';
import 'package:medicalarm/features/medications/components/dose_interval_warning_dialog.dart';
import 'package:medicalarm/components/calendar/day/today_badge.dart';
import 'package:medicalarm/features/medications/components/group_chips_bar.dart';
import 'package:medicalarm/features/medications/entity/grouped.dart';
import 'package:medicalarm/features/medicine_form/components/schedule/focus_connect/section.dart';
import 'package:medicalarm/features/medicine_form/page.dart';
import 'package:medicalarm/features/medicines/page.dart';
import 'package:medicalarm/features/preium_introduction/premium_introduction_sheet.dart';
import 'package:medicalarm/provider/app_user.dart';
import 'package:medicalarm/provider/current_group_id.dart';
import 'package:medicalarm/provider/dose_receiver.dart';
import 'package:medicalarm/provider/group_member_notification_settings.dart';
import 'package:medicalarm/provider/medication_history.dart';
import 'package:medicalarm/provider/medicine.dart';
import 'package:medicalarm/provider/onboarding_medication_plan.dart';
import 'package:medicalarm/provider/store_review.dart';
import 'package:medicalarm/style/color.dart';
import 'package:medicalarm/utils/analytics/analytics.dart';
import 'package:medicalarm/utils/analytics/error.dart';
import 'package:medicalarm/utils/date_time/date_time_ext.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/utils/functions/firebase_functions.dart';
import 'package:medicalarm/utils/local_notification/client.dart';
import 'package:medicalarm/utils/member/operator_member_display_name.dart';
import 'package:medicalarm/utils/purchase/purchase.dart';
import 'package:purchases_flutter/models/customer_info_wrapper.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import 'package:medicalarm/components/app_bar/horizontal_safe_area_app_bar.dart';

class MedicationsPage extends HookConsumerWidget {
  const MedicationsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final date = useState(today());
    final medicines = ref.watch(activeMedicinesProvider);
    final medicationHistoriesAsync = ref.watch(medicationHistoriesByDateProvider(date.value.date()));
    final medicationHistories = useState(medicationHistoriesAsync.asData?.value ?? []);
    final customerInfo = ref.watch(customerInfoProvider);

    useEffect(() {
      final asyncValue = medicationHistoriesAsync.asData;
      if (asyncValue != null) {
        medicationHistories.value = asyncValue.value;
      }
      return null;
    }, [medicationHistoriesAsync.asData?.value]);

    return Retry(
      retry: () => ref.invalidate(activeMedicinesProvider),
      child: groupAsyncValues2(first: medicines, second: customerInfo).when(
        data: (data) => MedicationsPageBody(
          date: date,
          medicines: data.$1,
          medicationHistories: medicationHistories.value,
          customerInfo: data.$2,
        ),
        error: (error, stackTrace) => RetryPage(exception: error),
        loading: () => const IndicatorPage(),
      ),
    );
  }
}

class MedicationsPageBody extends HookConsumerWidget {
  final ValueNotifier<DateTime> date;
  final List<Medicine> medicines;
  final List<MedicationHistory> medicationHistories;
  final CustomerInfo customerInfo;

  const MedicationsPageBody({
    super.key,
    required this.date,
    required this.medicines,
    required this.medicationHistories,
    required this.customerInfo,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = useState(todayCalendarPageIndex);
    final isImporting = useState(false);
    final showsPlaceholder = watchMedicationPlaceholder(ref: ref, date: date.value) != null;
    final pageController = usePageController(initialPage: page.value);
    pageController.addListener(() {
      final pageControllerPage = pageController.page;
      if (pageControllerPage != null) {
        page.value = pageControllerPage.toInt();
      }
    });

    return Scaffold(
      appBar: HorizontalSafeAreaAppBar(
        appBar: AppBar(
          title: Column(
            children: [
              Text(L.medicine, style: const TextStyle(fontSize: 20)),
              Text(_displayMonth(page.value), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
          actions: [
            IconButton(
              tooltip: L.medicineEditTooltip,
              onPressed: () {
                analytics.logEvent(name: 'medications_edit_list_pressed');
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => const MedicinesPage()),
                );
              },
              icon: const Icon(Icons.edit),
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
                  const GroupChipsBar(),
                  const AccountLinkBanner(),
                  WeeklyCalendarPager(date: date, pageController: pageController),
                  const Divider(
                    height: 1,
                    color: Colors.black,
                  ),
                  TodayBadge(date: date),
                  Expanded(
                    child: SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 20.0, bottom: medicalAddFloatingActionButtonBottomInset),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            if (!customerInfo.hasPremiumEntitlement &&
                                !showsPlaceholder &&
                                ref.watch(hasRegisteredMedicinesProvider) is! AsyncLoading &&
                                ref.watch(doseReceiversProvider) is! AsyncLoading) ...[
                              const AdMob(),
                            ],
                            if (customerInfo.isInPromotion) ...[
                              GestureDetector(
                                onTap: () {
                                  analytics.logEvent(name: 'medications_promo_banner_tapped');
                                  showPremiumIntroductionSheet(context);
                                },
                                child: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                                  // 文言は白のため primaryFilled を塗る (#287)。alpha を残すと背景の白と混ざって
                                  // 実効色が明るくなりコントラスト比 4.5:1 に届かないため、不透明にする
                                  color: AppColors.primaryFilled,
                                  child: Text(
                                    L.currentlyInPremiumTrial,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      decoration: TextDecoration.underline,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 20),
                            ],
                            MedicationPlaceholderCards(
                              date: date.value,
                              isImporting: isImporting,
                              onAddMedicine: ({required initialSchedules}) => selectMethodAndAddMedicine(
                                context: context,
                                ref: ref,
                                medicines: medicines,
                                initialSchedules: initialSchedules,
                                isImporting: isImporting,
                              ),
                            ),
                            for (final tileValue in medicationGroups(
                              medicines: medicines,
                              medicationHistories: medicationHistories,
                              date: date.value,
                            )) ...[
                              MedicationGroupTile(
                                key: ValueKey(tileValue.id),
                                tileValue: tileValue,
                              ),
                              const SizedBox(height: 10),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        floatingActionButton: MedicalAddFloatingActionButtonChild(
          medicines: medicines,
          showsAddMedicineButton: !showsPlaceholder,
          isImporting: isImporting,
        ),
      ),
    );
  }
}

class MedicationGroupTile extends StatelessWidget {
  final MedicationGroup tileValue;
  const MedicationGroupTile({super.key, required this.tileValue});

  @override
  Widget build(BuildContext context) {
    return MedicationCardLayout(
      time: tileValue.scheduleTime.toTimeString(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              DoseReceiverAvatar(doseReceiver: tileValue.doseReceiver, size: 32),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tileValue.doseReceiver.name,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final scheduleRow in tileValue.scheduleRows) MedicineTileScheduleRow(key: ValueKey(scheduleRow.id), scheduleRow: scheduleRow),
        ],
      ),
    );
  }
}

/// 新しい記録を追記する take のうち、まだ行の snapshot に反映されていないもの。
/// [medicationHistoryID] は書き込み前に採番した書き込み先の ID で、行に届いた記録が自分の take かの照合に使う。
/// [write] は書き込んだ記録で完了する (書き込みに失敗した時は null)
typedef _AppendingMedicationHistoryTake = ({String medicationHistoryID, Completer<MedicationHistory?> write});

class MedicineTileScheduleRow extends HookConsumerWidget {
  final MedicationGroupScheduleRow scheduleRow;
  const MedicineTileScheduleRow({
    super.key,
    required this.scheduleRow,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDisabled = scheduleRow.isDisabled;
    final isChecked = useState(scheduleRow.medicationHistory != null);
    // アンチェックで発行した revert がまだ行の snapshot に反映されていない間 true。
    // この間のチェックし直しを「既存 take への上書き」ではなく「新しい take の追記」として扱うために保持する。
    // 既存 take は revert に打ち消されたままなので、上書きしてもチェック済みには戻らない
    final hasPendingRevert = useRef(false);
    // 最後にチェックした新しい記録の take。take の開始から、その記録が
    // 行の snapshot に反映されるかアンチェックされるまで非 null で、この間はチェック済みとして表示する。
    // 行に反映される前のアンチェックが、取消対象を行に残っている取消済みの古い take ではなくこの take から引き継ぐために保持する
    final pendingTake = useRef<_AppendingMedicationHistoryTake?>(null);
    // 行に反映される前にアンチェックされ、取消対象として完了を待っている take。待っている間に記録が行へ反映された時に
    // 書き込みの完了を待たずに取消へ進めることと、その記録を未チェックとして表示するために保持する。
    // チェックとアンチェックを書き込みの完了前に繰り返すと複数の take が同時に取消を待つため、すべて保持する
    final revertingTakes = useRef(<_AppendingMedicationHistoryTake>[]);
    // チェックボックスの操作(チェック・アンチェック)の世代。操作のたびに進める。
    // 待機明けの古い間隔チェック(takeWithIntervalCheck)の継続が最新の操作を追い越して記録しないよう、待機の前に取った世代と照合する (#81)
    final checkboxOperationGeneration = useRef(0);
    // アプリが最後に前面から外れた時刻。チェックした後に一度でも前面から外れたら、戻った後に評価を頼まないように照合する (#723)
    final appLeftForegroundDateTime = useRef<DateTime?>(null);
    useOnAppLifecycleStateChange((previous, current) {
      if (current != AppLifecycleState.resumed) {
        appLeftForegroundDateTime.value = DateTime.now();
      }
    });
    // 最後に始めた取消の結果。取消の書き込みの完了で、取消対象の take が有効な記録として残ったら false、残らなかったら true で完了する。
    // 取消の書き込み中のチェックし直しは結果を待ってから受け付ける。取消が失敗すると元の take が有効なまま残るため、
    // 待たずに新しい take を追記すると記録が重複する (#443)。ローカルの snapshot は書き込みの Future より先に届くため
    // (latency compensation。https://firebase.google.com/docs/firestore/query-data/listen )、
    // snapshot で下りる hasPendingRevert ではなく書き込みの完了で判定する
    final latestRevertResult = useRef<Completer<bool>?>(null);
    // 取消の結果を待っているチェックし直しがある間 true。待っている間に取消の snapshot が行に届いても、チェック済みのまま表示するために保持する
    final isRecheckWaitingRevert = useRef(false);
    // 最新のビルドの行。take・取消の書き込み中に行が更新されてから書き込みが失敗した時に、操作を始めた時点の古い行ではなく
    // 今の行で表示を実状態へ戻すために、ビルドのたびに更新する (#483)
    final latestScheduleRow = useRef(scheduleRow);
    latestScheduleRow.value = scheduleRow;
    // 服薬の記録で開いた Focus の解除の戻りを、この行が開いたものだけ受け取るために渡す値
    final focusConnectAuthCode = useMemoized(() => const Uuid().v4());
    // この行が最後に解除を頼んだ Focus の連携の ID。戻りを待つ間に別の連携へ替わっていたら、その新しい連携の ID を消さないために持つ
    final launchedFocusConnectScheduleID = useRef<String?>(null);
    // Focus の側で連携が消えていた戻りを受けたら、次の服薬の記録で Focus を開かないよう、記録の時に読む有効設定から ID を消す。
    // 購読は 1 回だけ張り、行を閉じる時に解除する
    useEffect(() {
      return AppLinks().uriLinkStream.listen((uri) async {
        switch (focusConnectScheduleReturnAction(uri: uri, authCode: focusConnectAuthCode)) {
          case FocusConnectScheduleReturnClear():
            // await をまたいで ref を触るとウィジェット破棄後アクセスで例外になるため、ref 依存値は await の前に読み出す
            final memberSettingsUpdate = ref.read(groupMemberNotificationSettingsUpdateProvider);
            final currentUserID = ref.read(appUserIDProvider);
            try {
              final memberSettings = await readFutureKeepingAliveFromWidget(ref: ref, provider: groupMemberNotificationSettingsProvider.future);
              // 設定の読み出しを待つ間に行が更新されても、古い通知設定を個別設定として書かないよう、待った後の行を使う
              final currentScheduleRow = latestScheduleRow.value;
              final effectiveSetting = resolveEffectiveNotificationSetting(
                medicine: currentScheduleRow.medicine,
                schedule: currentScheduleRow.medicationSchedule,
                memberSettings: memberSettings,
                currentUserID: currentUserID,
              );
              // 戻りを待つ間に連携が作り直されていたら、見つからなかったのは古い連携なので、今の連携の ID は消さない
              if (effectiveSetting.focusConnectScheduleID != launchedFocusConnectScheduleID.value) {
                return;
              }
              await memberSettingsUpdate.call(
                current: memberSettings,
                medicineID: currentScheduleRow.medicine.id,
                scheduleID: currentScheduleRow.medicationSchedule.id,
                setting: effectiveSetting.copyWith(focusConnectScheduleID: null),
              );
            } catch (e, st) {
              errorLogger.recordError(e, st);
            }
          case FocusConnectScheduleReturnSave() || FocusConnectScheduleReturnKeep():
            break;
        }
      }).cancel;
    }, []);
    final medicationHistoryTake = ref.watch(medicationHistoryTakeProvider);
    final medicationHistoryRevert = ref.watch(medicationHistoryRevertProvider);
    final recentMedicationHistoriesFetch = ref.watch(recentMedicationHistoriesFetchProvider);
    final registerReminderLocalNotification = ref.watch(registerReminderLocalNotificationProvider);
    final storeReviewRequest = ref.watch(storeReviewRequestProvider);
    // 他メンバーが記録した行に「誰が記録したか」を添えるための表示名。自分の記録・不明の場合は null
    final recorderName = scheduleRow.medicationHistory == null ? null : operatorMemberDisplayName(ref: ref, history: scheduleRow.medicationHistory!);

    // 行キーが安定化され snapshot 更新で widget が再生成されなくなったため、他メンバーの操作による
    // 記録の増減をローカルの isChecked へ反映する
    useEffect(() {
      final medicationHistory = scheduleRow.medicationHistory;
      // 取消を待っている take の記録が行に反映された場合は、取消がまだ行に未反映なので未チェックとして扱い続ける
      final isRevertingTakeShown =
          medicationHistory != null && revertingTakes.value.any((revertingTake) => revertingTake.medicationHistoryID == medicationHistory.id);
      // 行の記録が入れ替わった = 自分の revert 発行前後の snapshot 遅延は解消済み。
      // ただし表示されたのが取消を待っている take なら、その取消はまだ行に未反映
      hasPendingRevert.value = isRevertingTakeShown;
      // take の記録が行に反映されたら、以降のアンチェックは行の記録をそのまま取消対象にできるので下ろす。
      // Firestore の set の Future はサーバーの応答まで完了せずオフラインでは待ち続けるため、反映された記録を take の結果として渡す。
      // 遅れて届いた古い take や他メンバーの記録と取り違えないよう、書き込み先の ID が一致する記録だけを対象にする
      if (medicationHistory != null) {
        for (final appendingTake in [?pendingTake.value, ...revertingTakes.value]) {
          if (appendingTake.medicationHistoryID == medicationHistory.id && !appendingTake.write.isCompleted) {
            appendingTake.write.complete(medicationHistory);
          }
        }
        if (pendingTake.value?.medicationHistoryID == medicationHistory.id) {
          pendingTake.value = null;
        }
        revertingTakes.value.removeWhere((revertingTake) => revertingTake.medicationHistoryID == medicationHistory.id);
      }
      // 行に反映される前の take はチェック済みのまま表示する。取消済みの古い take の snapshot が遅れて届いて未チェックに
      // 戻すと、チェックし直しで take が重複し、後のアンチェックで片方しか取り消せない
      isChecked.value = pendingTake.value != null || isRecheckWaitingRevert.value || (medicationHistory != null && !isRevertingTakeShown);
      return null;
    }, [scheduleRow.medicationHistory?.id]);

    /// 服薬記録(take)を書き込む。
    /// [medicationHistory] が null なら、書き込み先の ID を事前に採番した新しい take を追記し、行に反映されるまで [pendingTake] に登録する。
    /// 非 null なら、その既存記録へ同じ ID で書き直す。
    /// 書き込みの前の memberSettings の取得か書き込みに失敗した時はエラーを表示し、この take が最新の操作なら表示を実状態へ戻す。
    /// Focus 連携の起動の失敗は呼び出し元へ投げる。
    /// [checkedDateTime] はユーザーがチェックした時刻で、新しい take の服用時刻にする (取消の結果を待った後でも、待ち明けの時刻にしない)
    Future<void> take({required MedicationHistory? medicationHistory, required DateTime checkedDateTime}) async {
      // 評価の判定を待つ間に取り消してチェックし直された時、前の回の判定が後の回のチェックを見て頼まないように照合する
      final operationGeneration = checkboxOperationGeneration.value;
      // 最初の await より前に登録する。memberSettings の取得待ちの間のアンチェックも、この take の結果を取消対象にするため。
      // 既存記録の再書き込みは書き込み先が行に表示中の記録と同じで、アンチェックは行の記録を取り消せばよいため登録しない
      final takeWrite = Completer<MedicationHistory?>();
      final newMedicationHistoryID = medicationHistory == null ? medicationHistoryTake.newMedicationHistoryID() : null;
      if (newMedicationHistoryID != null) {
        pendingTake.value = (medicationHistoryID: newMedicationHistoryID, write: takeWrite);
      }
      try {
        // 記録の書き込みで snapshot が更新されると、この widget は再ビルドされる。
        // await をまたいで ref を触るとウィジェット破棄後アクセスで例外になるため、ref 依存値は await の前に読み出す。
        final groupID = ref.read(currentGroupIDProvider);
        final currentUserID = ref.read(appUserIDProvider);
        final GroupMemberNotificationSettings? memberSettings;
        final MedicationHistory newMedicationHistory;
        try {
          // memberSettings は take 内の AlarmKit 判定と Focus 連携の解決で共用するため、write より前に読み出して解決する。
          // 取得の失敗も記録が作られていない点で書き込みの失敗と同じなので、同じ catch で表示を戻す (#525)
          memberSettings = await readFutureKeepingAliveFromWidget(ref: ref, provider: groupMemberNotificationSettingsProvider.future);
          newMedicationHistory = await medicationHistoryTake.call(
            medicationHistory: medicationHistory,
            newMedicationHistoryID: newMedicationHistoryID,
            scheduledRecordedDate: scheduleRow.date,
            recordedDateTime: medicationHistory?.recordedDateTime ?? checkedDateTime,
            medicine: scheduleRow.medicine,
            medicationSchedule: scheduleRow.medicationSchedule,
            memberSettings: memberSettings,
          );
        } catch (e, st) {
          // 記録が作られていないのにチェック済み表示のままだと飲み忘れを誘発するため、表示を実状態へ戻す。
          // 既にアンチェックされた take や、後から別の take が始まっている場合は、表示が後の操作のものなので戻さない
          errorLogger.recordError(e, st);
          final isLatestTake = newMedicationHistoryID == null ? pendingTake.value == null : pendingTake.value?.write == takeWrite;
          if (isLatestTake) {
            pendingTake.value = null;
          }
          if (context.mounted) {
            if (isLatestTake) {
              isChecked.value = !hasPendingRevert.value && latestScheduleRow.value.medicationHistory != null;
            }
            showErrorAlert(context, e.toString());
          }
          return;
        }
        if (!takeWrite.isCompleted) {
          takeWrite.complete(newMedicationHistory);
        }
        unawaited(registerReminderLocalNotification.call());

        // 同じグループの他メンバーへ服薬記録を push 通知する。失敗しても記録は成功扱いにするため unawaited + catch。
        // ソログループなど送信対象が 0 件の場合はサーバー側でスキップされる。
        if (groupID != null) {
          unawaited(
            functions
                .sendMedicationRecordNotification(
              groupID: groupID,
              medicineID: scheduleRow.medicine.id,
              medicationHistoryID: newMedicationHistory.id,
            )
                .catchError((Object e, StackTrace st) {
              errorLogger.recordError(e, st);
            }),
          );
        }

        // Focus 連携は端末個人の設定のため、テンプレート直読みではなく有効設定の解決経由で取得する
        final focusConnectScheduleID = resolveEffectiveNotificationSetting(
          medicine: scheduleRow.medicine,
          schedule: scheduleRow.medicationSchedule,
          memberSettings: memberSettings,
          currentUserID: currentUserID,
        ).focusConnectScheduleID;
        if (focusConnectScheduleID != null) {
          launchedFocusConnectScheduleID.value = focusConnectScheduleID;
          await launchUrl(focusConnectScheduleUnlockURL(focusConnectScheduleID: focusConnectScheduleID, authCode: focusConnectAuthCode));
        } else {
          // Focus を開く時は画面が切り替わるため頼まず、次の記録に回す
          unawaited(
            storeReviewRequest.call(
              checkedDateTime: checkedDateTime,
              isCheckedRowShown: () =>
                  context.mounted &&
                  isChecked.value &&
                  checkboxOperationGeneration.value == operationGeneration &&
                  // 画面の情報を取れない時は表示中と確かめられないため、頼まない側にする
                  (ModalRoute.of(context)?.isCurrent ?? false) &&
                  // ホームのタブを切り替えると、TabBarView の横スクロールが終わるまでこの行は破棄されない
                  !(Scrollable.maybeOf(context, axis: Axis.horizontal)?.position.isScrollingNotifier.value ?? false) &&
                  // 取消や服用間隔の取得を待ってから記録する時があるため、記録の開始ではなくチェックした時刻から見る
                  (appLeftForegroundDateTime.value?.isBefore(checkedDateTime) ?? true) &&
                  WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
            ),
          );
        }
      } finally {
        // memberSettings の取得や書き込みに失敗して記録が無い時も、待っているアンチェックを止めない。
        // 成功した take は、行に記録が反映されるまで(useEffect が下ろすまで)取消対象として残す
        if (!takeWrite.isCompleted) {
          takeWrite.complete(null);
          if (pendingTake.value?.write == takeWrite) {
            pendingTake.value = null;
          }
        }
      }
    }

    /// 最低服用間隔([Medicine.minimumDoseIntervalHours])が空いていない場合に注意ダイアログを挟んでから記録する (#81)。
    /// 記録は無効化せず、続行するかどうかはユーザーに委ねる。
    /// [medicationHistory] は take と同じ意味で、null なら新しい take の追記、非 null なら既存記録の再書き込み。
    /// [checkedDateTime] はユーザーがチェックした時刻で、服用間隔の判定と新しい take の服用時刻に使う
    Future<void> takeWithIntervalCheck({required MedicationHistory? medicationHistory, required DateTime checkedDateTime}) async {
      final minimumDoseIntervalHours = scheduleRow.medicine.minimumDoseIntervalHours;
      // 服用間隔の警告は新規の服用記録にだけ出す。既存記録の再書き込み(取消競合からの復元)は服用の追加ではないため対象外
      if (minimumDoseIntervalHours == null || medicationHistory != null) {
        return take(medicationHistory: medicationHistory, checkedDateTime: checkedDateTime);
      }
      final operationGeneration = checkboxOperationGeneration.value;
      /// フェッチ・ダイアログの待機中にアンチェックや新しいチェック操作が行われた場合、この継続が
      /// 最新のユーザー操作を追い越して記録しないよう、待機明けごとに意図を確認して破棄する
      bool isStale() => checkboxOperationGeneration.value != operationGeneration || !isChecked.value;
      final DateTime? latestTakeRecordedDateTime;
      try {
        latestTakeRecordedDateTime = latestEffectiveTakeRecordedDateTime(
          medicationHistories: await recentMedicationHistoriesFetch.call(
            recordedSinceDateTime: checkedDateTime.subtract(Duration(hours: minimumDoseIntervalHours)),
          ),
          medicineID: scheduleRow.medicine.id,
        );
      } catch (e, st) {
        // 間隔チェックは補助機能。取得に失敗しても記録自体は止めない
        errorLogger.recordError(e, st);
        if (context.mounted && !isStale()) {
          await take(medicationHistory: medicationHistory, checkedDateTime: checkedDateTime);
        }
        return;
      }
      if (!context.mounted || isStale()) {
        return;
      }
      if (latestTakeRecordedDateTime == null || !checkedDateTime.isBefore(latestTakeRecordedDateTime.add(Duration(hours: minimumDoseIntervalHours)))) {
        return take(medicationHistory: medicationHistory, checkedDateTime: checkedDateTime);
      }
      final shouldTake = await showDoseIntervalWarningDialog(
        context,
        minimumDoseIntervalHours: minimumDoseIntervalHours,
        latestTakeRecordedDateTime: latestTakeRecordedDateTime,
      );
      if (!context.mounted || isStale()) {
        return;
      }
      if (shouldTake == true) {
        return take(medicationHistory: medicationHistory, checkedDateTime: checkedDateTime);
      }
      // キャンセル(ダイアログ外タップで閉じた場合を含む)は記録しない。チェック表示を実状態へ戻す
      isChecked.value = false;
    }

    /// 取消(revert)を書き込み、取消対象の take が取り消せたか、もともと取消対象が無かったら true、
    /// 取消の書き込みに失敗して take が有効な記録として残ったら false を返す。
    /// [revertTargetPendingTake] は行に反映される前に取り消す take。行の記録を取り消す時は null
    Future<bool> revertMedicationHistory({required _AppendingMedicationHistoryTake? revertTargetPendingTake}) async {
      final MedicationHistory? medicationHistory;
      if (revertTargetPendingTake != null) {
        // take の記録が行に反映される前のアンチェック。行に残っているのは記録なしか取消済みの古い take なので、
        // take の完了を待ってその結果を取り消す。古い take を取り消すと、後から完了した take でチェック済みに戻ってしまう。
        // 待っている間のチェックし直しが古い take への上書きにならないよう、待つ前に立てる
        hasPendingRevert.value = true;
        // アンチェックされたのでチェック済みの表示対象から外し、取消対象として完了を待つ。
        // 待っている間に行へ記録が反映された時は useEffect が完了させる
        pendingTake.value = null;
        revertingTakes.value.add(revertTargetPendingTake);
        medicationHistory = await revertTargetPendingTake.write.future;
        // 書き込めた take は、記録が行に反映されるまで(useEffect が下ろすまで)未チェックとして表示するために残す
        if (medicationHistory == null) {
          revertingTakes.value.remove(revertTargetPendingTake);
        }
      } else {
        medicationHistory = scheduleRow.medicationHistory;
      }
      if (medicationHistory == null) {
        // 他メンバーの取消が先行して未チェック扱いになっている場合と、待った take が失敗した場合。
        // 取消対象が無いので表示の同期だけに留める
        return true;
      }

      // await より前に立てる。書き込み完了を待ってから立てると、書き込み中のチェックし直しが
      // 「既存 take への上書き」と誤解釈され、後から完了した revert に打ち消されてしまう。
      // take を待った場合も、待っている間に行へ記録が反映されると useEffect が下ろすため立て直す
      hasPendingRevert.value = true;

      try {
        await medicationHistoryRevert.call(takeMedicationHistory: medicationHistory);
      } catch (e, st) {
        // 取消が書けていないのに未チェック表示のままだと二重服用を誘発するため、表示を実状態へ戻す。
        // 取り消せなかった take は有効な記録として残るので、後から別の取消を始めていても実状態はチェック済み。
        // 古い取消の失敗で戻さないと、行の記録が入れ替わるまで未チェック表示が残り、次のチェックで有効な take が重複する (#479)
        errorLogger.recordError(e, st);
        hasPendingRevert.value = false;
        // 取り消せなかった take は有効な記録として残るため、取消待ちから外す。残すと行に届いた時に未チェックと表示される (#483)。
        // remove が true = まだ行に反映されていない (反映されると useEffect が外す)。その take は反映されるまでチェック済みとして表示し、
        // 次のアンチェックの取消対象にする。後から始めたチェックの take が行に未反映なら、そちらを取消対象に残す
        if (revertTargetPendingTake != null && revertingTakes.value.remove(revertTargetPendingTake) && pendingTake.value == null) {
          pendingTake.value = revertTargetPendingTake;
        }
        if (context.mounted) {
          // 取消の結果を待つチェックし直しがあれば、取消の snapshot で行の記録が消えていても、取り消せなかった take が残るのでチェック済み
          isChecked.value = pendingTake.value != null || isRecheckWaitingRevert.value || latestScheduleRow.value.medicationHistory != null;
          showErrorAlert(context, e.toString());
        }
        return false;
      }
      unawaited(registerReminderLocalNotification.call());

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(L.medicationHistoryDeletedSnackbar)),
        );
      }
      return true;
    }

    /// アンチェック操作。take ドキュメントは削除せず、取消(revert)アクションを即時追記する論理削除 (#253)。
    /// 誤タップでも他メンバーの記録は失われず、チェックし直せば新しい take の追記でチェック済みへ戻せる
    Future<void> revert() async {
      // 行に反映される前に取り消す take。取消に失敗した時に取消待ちから外し、チェック済みの表示対象へ戻すために保持する
      final revertTargetPendingTake = pendingTake.value;
      if (revertTargetPendingTake == null && (hasPendingRevert.value || scheduleRow.medicationHistory == null)) {
        // 自分の取消が行に未反映で表示中の take は取消済みか、行に取消対象の記録が無い。もう一度取り消すと取消の記録が重複する。
        // 取消の snapshot が行に届いた後 (hasPendingRevert は下りている) の、取消の結果を待つチェックし直しを取りやめるアンチェックも後者に当たる。
        // 書き込み中の取消の結果は latestRevertResult に残し、チェックし直しが待てるようにする
        return;
      }
      // 最初の await より前に登録する。直後のチェックし直しも、この取消の結果を待つため
      final revertResult = Completer<bool>();
      latestRevertResult.value = revertResult;
      try {
        revertResult.complete(await revertMedicationHistory(revertTargetPendingTake: revertTargetPendingTake));
      } finally {
        // 呼び出し元へ投げる例外で完了しないまま終わると、待っているチェックし直しが止まる。
        // 取消が書けたかを判定できないため、元の take が残ったとして新しい take を追記しない
        if (!revertResult.isCompleted) {
          revertResult.complete(false);
        }
      }
    }

    /// チェックし直し。取消の書き込み中なら結果を待ち、取り消せた時だけ新しい take を追記する (#443)。
    /// 取消が失敗した時は元の take が有効な記録として残るため追記せず、表示は取消の失敗の処理がチェック済みへ戻す
    Future<void> recheck() async {
      // 取消の結果を待った後に記録しても、服用時刻は待ち明けではなくチェックした時刻にする
      final checkedDateTime = DateTime.now();
      final revertResult = latestRevertResult.value;
      if (revertResult == null || revertResult.isCompleted) {
        // 自分の revert が snapshot に未反映の間のチェックし直しは、revert に打ち消された
        // 既存 take へ上書きしても戻らないため、新しい take の追記として記録する
        return takeWithIntervalCheck(
          medicationHistory: hasPendingRevert.value ? null : scheduleRow.medicationHistory,
          checkedDateTime: checkedDateTime,
        );
      }
      final operationGeneration = checkboxOperationGeneration.value;
      isRecheckWaitingRevert.value = true;
      final isReverted = await revertResult.future;
      // 待っている間にアンチェック・チェックし直しが行われていたら、この継続は最新の操作ではないので何もしない
      if (checkboxOperationGeneration.value != operationGeneration) {
        return;
      }
      isRecheckWaitingRevert.value = false;
      if (!isReverted) {
        return;
      }
      // 待っている間に他メンバーの take が行に届いていたら、同じ予定の有効な記録があるので追記しない (追記すると記録が重複する)。
      // hasPendingRevert が立っている間に表示中の記録は自分の取消済みの take なので、他メンバーの記録として扱わない
      if (latestScheduleRow.value.medicationHistory != null && !hasPendingRevert.value) {
        return;
      }
      // 待っている間に日付の切り替え等で行が破棄されたら書かない。作り直された行は待ち状態を引き継がず、
      // 取消の snapshot で未チェックと表示されるため、そこでのチェックと重複する。戻った行の表示と記録は一致し、ユーザーはチェックし直せる
      if (context.mounted) {
        await takeWithIntervalCheck(medicationHistory: null, checkedDateTime: checkedDateTime);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              // Apple HIG の最小タップターゲット 44pt。行の高さごと確保することで、
              // 隣接行のチェックボックスとタップ領域が重ならないよう分離する (#253)
              width: 44,
              height: 44,
              child: Checkbox(
                value: isDisabled ? false : isChecked.value,
                onChanged: isDisabled
                    ? null
                    : (value) {
                        analytics.logEvent(name: 'medications_check_changed');
                        final newValue = value ?? false;
                        if (newValue == isChecked.value) {
                          return;
                        }
                        isChecked.value = newValue;
                        checkboxOperationGeneration.value += 1;
                        // 取消の結果を待っているチェックし直しは、次の操作で取りやめる
                        isRecheckWaitingRevert.value = false;
                        if (newValue) {
                          unawaited(recheck());
                        } else {
                          unawaited(revert());
                        }
                      },
              ),
            ),
            const SizedBox(width: 8),
            // 記録者表示が加わって横幅が不足した時に、薬名を省略して行あふれを防ぐ。
            // Spacer を並べると flex の取り合いで薬名が余白より先に省略されるため、Expanded が余白ごと引き受け、
            // Align でタップ領域と表示をテキスト幅に保つ
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: GestureDetector(
                  child: Text(
                    scheduleRow.medicine.name,
                    style: const TextStyle(fontSize: 16),
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () {
                    analytics.logEvent(name: 'medications_medicine_name_tapped');
                    showMedicineForm(context, scheduleRow.medicine);
                  },
                ),
              ),
            ),
            // 同名・同時刻で並ぶ行を見分けるための識別情報として、チェック済みの行に記録時刻を表示する (#253)。
            // 他メンバーの記録には記録者も併記して「誰が記録したか」を判別できるようにする (#277)
            if (isChecked.value && scheduleRow.medicationHistory != null) ...[
              // 記録者名が長い場合もラベル単体で行幅を超えないよう、画面幅の半分を上限に省略表示する。
              // Flexible にすると Expanded の薬名と flex 領域を等分してしまい、ラベルが短くても薬名が半分幅で省略される
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width / 2),
                child: Text(
                  recorderName == null
                      ? L.medicationTakenAtLabel(DateFormat.Hm().format(scheduleRow.medicationHistory!.recordedDateTime))
                      : '${L.medicationTakenAtLabel(DateFormat.Hm().format(scheduleRow.medicationHistory!.recordedDateTime))}'
                          ' · ${L.recordedByMember(recorderName)}',
                  style: const TextStyle(fontSize: 12, color: TextColor.gray),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
            ],
            if (scheduleRow.quantityMemo.isNotEmpty) ...[
              Text(scheduleRow.quantityMemo),
            ],
          ],
        ),
      ],
    );
  }
}

String _displayMonth(int page) {
  String format(DateTime date) {
    return DateFormat(DateFormat.NUM_MONTH_DAY).format(date);
  }

  final first = _dateTimeRange(page).start;
  final last = _dateTimeRange(page).end;
  return '${format(first)} - ${format(last)}';
}

DateTimeRange _dateTimeRange(int page) {
  final first = weekcalendarDataSource[page].first;
  final last = weekcalendarDataSource[page].last;
  return DateTimeRange(start: first, end: last);
}
