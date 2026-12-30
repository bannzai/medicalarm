import 'dart:async';
import 'dart:math';
import 'package:collection/collection.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:medicalarm/entity/group_member_notification_settings.dart';
import 'package:medicalarm/entity/medication_history.dart';
import 'package:medicalarm/entity/medicine.dart';
import 'package:medicalarm/entity/onboarding_medication_plan.dart';
import 'package:medicalarm/features/medications/entity/grouped.dart';
import 'package:medicalarm/provider/app_user.dart';
import 'package:medicalarm/provider/group_member_notification_settings.dart';
import 'package:medicalarm/provider/medication_history.dart';
import 'package:medicalarm/provider/medicine.dart';
import 'package:medicalarm/utils/alarm_kit_service.dart';
import 'package:medicalarm/utils/analytics/analytics.dart';
import 'package:medicalarm/utils/analytics/error.dart';
import 'package:medicalarm/utils/date_time/date_time_ext.dart';
import 'package:medicalarm/utils/riverpod/read_future.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:riverpod/riverpod.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_timezone/flutter_timezone.dart';

// Reminder Notification
const actionIdentifier = 'RECORD_PILL';
const iOSQuickRecordPillCategoryIdentifier = 'PILL_REMINDER';

// Notification ID offset
const fallbackNotificationIdentifier = 1;
const newPillSheetNotificationIdentifier = 2;
const scheduleNotificationIdentifierOffset = 100000;
const reminderNotificationIdentifierOffset = 1000000000;
const followupNotificationIdentifierOffset = 2000000000;

/// 既存の服薬通知（10 億以上）と重ならない仮設定専用の ID。
const onboardingMedicationPlanNotificationIDs = [900000001, 900000002, 900000003];

/// 服薬のリマインダーとフォローアップの Android での出し方。
/// importance は iOS の presentBanner と同じく画面の上に出す high にする (チャンネルの importance は、作成後にアプリから上げられない:
/// https://developer.android.com/develop/ui/views/notifications/channels#importance )。
/// [body] は薬ごとに 1 行あり、Android の既定の形では 1 行に切り詰められるため BigText にする
/// (https://developer.android.com/develop/ui/views/notifications/expanded#large-style )。
AndroidNotificationDetails reminderAndroidNotificationDetails({required String body}) => AndroidNotificationDetails(
      'medication_reminder',
      L.notificationTitle,
      importance: Importance.high,
      priority: Priority.high,
      styleInformation: BigTextStyleInformation(body),
    );

// NOTE: It can not be use Future.wait(processes) when register notification.
class LocalNotificationService {
  final plugin = FlutterLocalNotificationsPlugin();

  /// 薬の未登録を案内する通知だけを取り消す。
  Future<void> cancelOnboardingMedicationPlanNotifications() async {
    for (final notificationID in onboardingMedicationPlanNotificationIDs) {
      await cancelNotification(localNotificationID: notificationID);
    }
  }

  /// 薬・用量が未確定なので通常通知だけを設定し、服用記録の操作は付けない。
  /// iOS で通知が未許可 (未決定・拒否) の間は OS へ登録せずに戻る。
  Future<void> registerOnboardingMedicationPlanNotifications({required OnboardingMedicationPlan plan}) async {
    // iOS 27 は未許可のまま登録すると UNErrorDomain 2003 (Source is not authorized) で失敗し、オンボーディングの
    // 完了が止まる。許可は後からホーム画面で求めるため、ここでは見送り、許可ダイアログの後 (app が inactive → resumed)
    // に OnboardingMedicationPlanResolver の同期で登録する。Android は実装が無く null になるので従来どおり登録する (#370)
    final permissions = await plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()?.checkPermissions();
    if (permissions != null && !permissions.isEnabled && !permissions.isProvisionalEnabled) {
      return;
    }
    final now = tz.TZDateTime.now(tz.local);
    for (final (index, schedule) in plan.schedules.indexed) {
      final scheduledDate = tz.TZDateTime(tz.local, now.year, now.month, now.day, schedule.hour, schedule.minute);
      await plugin.zonedSchedule(
        id: onboardingMedicationPlanNotificationIDs[index],
        title: L.addMedicine,
        body: L.onboardingMedicationPlanNotificationBody,
        scheduledDate: scheduledDate.isAfter(now)
            ? scheduledDate
            : tz.TZDateTime(tz.local, now.year, now.month, now.day + 1, schedule.hour, schedule.minute),
        notificationDetails: const NotificationDetails(
          iOS: DarwinNotificationDetails(
            presentAlert: false,
            presentBanner: true,
            presentList: true,
            presentSound: true,
            interruptionLevel: InterruptionLevel.active,
          ),
          android: AndroidNotificationDetails('onboarding_medication_plan', 'Medicalarm'),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time,
      );
    }
  }

  static Future<void> setupTimeZone() async {
    tz.initializeTimeZones();
    final timezoneInfo = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(timezoneInfo.identifier));
  }

  Future<void> initialize() async {
    // NOTE: iOSではやっていることが、UNUserNotificationCenter.current().requestAuthorization(options: options)である。なので何度読んでも良い
    await plugin.initialize(
      settings: const InitializationSettings(
        // 通知専用の画像を用意していないため、アプリのアイコンを使う
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          // Alertはdeprecatedなので、banner,listをtrueにしておけばよい。
          // https://developer.apple.com/documentation/usernotifications/unnotificationpresentationoptions/unnotificationpresentationoptionalert
          defaultPresentAlert: false,
          defaultPresentBadge: true,
          defaultPresentSound: true,
          defaultPresentBanner: true,
          defaultPresentList: true,
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
          requestProvisionalPermission: false,
          requestCriticalPermission: false,
        ),
      ),
    );
  }

  Future<void> requestPermission() async {
    plugin
        .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(sound: true, badge: true, alert: true, provisional: true);
  }

  /// Critical Alert を含めて通知の許可を求め、Critical Alert が許可されているかを返す。iOS 以外は null を返す。
  /// requestPermissions の戻り値は通知全体の許可を表し、通常の通知が許可済みなら Critical Alert を拒否しても true になるため、
  /// 許可を求めた後の設定から Critical Alert の許可を読む (#427)
  Future<bool?> requestPermissionWithCriticalAlert() async {
    final iOSPlugin = plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    if (iOSPlugin == null) {
      return null;
    }
    await iOSPlugin.requestPermissions(sound: true, badge: true, alert: true, provisional: true, critical: true);
    return (await iOSPlugin.checkPermissions())?.isCriticalEnabled;
  }

  // iOSでは 以下の二つを実行しているだけなので今のところエラーは発生しない
  // center.removePendingNotificationRequests(withIdentifiers: ids), center.removeDeliveredNotifications(withIdentifiers: ids)
  Future<void> cancelNotification({required int localNotificationID}) async {
    await plugin.cancel(id: localNotificationID);
  }

  /// 服薬のリマインダーとフォローアップを Android でどの正確さで予約するかを返す。
  /// Android 12・12L では利用者が「アラームとリマインダー」の許可を取り消せ、その状態で正確な予約をすると plugin が例外を投げて
  /// 通知が 1 件も登録されないため、許可が無い時は時刻がずれうる予約を返す。iOS では予約に使われない。
  Future<AndroidScheduleMode> reminderAndroidScheduleMode() async =>
      await plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.canScheduleExactNotifications() == false
          ? AndroidScheduleMode.inexactAllowWhileIdle
          : AndroidScheduleMode.exactAllowWhileIdle;

  Future<void> test() async {
    await plugin.zonedSchedule(
      id: Random().nextInt(1000000),
      title: 'test title',
      body: 'test body',
      scheduledDate: tz.TZDateTime.from(now().add(const Duration(minutes: 1)), tz.local),
      notificationDetails: NotificationDetails(
        iOS: const DarwinNotificationDetails(
          presentBadge: true,
          presentSound: true,
          interruptionLevel: InterruptionLevel.timeSensitive,
        ),
        android: reminderAndroidNotificationDetails(body: 'test body'),
      ),
      androidScheduleMode: await reminderAndroidScheduleMode(),
    );
  }

  // iOSではgetPendingNotificationRequestsWithCompletionHandlerを実行しているだけなのでおそらくエラーは発生しない
  Future<List<PendingNotificationRequest>> pendingReminderNotifications() async {
    final pendingNotifications = await plugin.pendingNotificationRequests();
    return pendingNotifications.where((element) => element.id - reminderNotificationIdentifierOffset > 0).toList();
  }
}

// 必要な状態が全て揃ったら(AsyncData)の時のみ値を返す。そうじゃない場合はnullを返す
final registerReminderLocalNotificationProvider = Provider(
  (ref) => RegisterReminderLocalNotification(ref),
  // riverpod 3 の debug ビルドは、scoped な provider を dependencies に無いまま読むと StateError にする (#447)
  dependencies: [
    activeMedicinesProvider,
    medicationHistoriesByDateProvider,
    groupMemberNotificationSettingsProvider,
    recentMedicationHistoriesFetchProvider,
    appUserIDProvider,
  ],
);

// Reminder
// 最新の状態を元に更新すれば良いので、更新処理に必要な状態はプロパティで持つ。このプロパティは通常ref.watchにより常に最新に保たれる
// また、状態をcallの引数として受け取らないことで通常はSingle Stateであるものに対して間違った値を受け取れないようにする
// 以下のように行わずに、手続的に必要な箇所でcallを呼ぶ。なぜなら不意にローカル通知の解除や登録が走ってしまうのはアンコントローラブルだから
// - 各アクションと並行して処理を行わない
// - アクションの結果を受け取ってローカル通知の登録の更新をしない
// - 変更を検知してcallを呼ぶ親Widgetを用意して、変更があれば毎回登録しなおす → クイックレコードの場合なども考慮に入れる必要がある。それらの処理でWidgetが起動しているかどうか定かでは無いのでやらない
// NOTE:
// 現状はテストケースが増えること以外は問題点では無いのでこの方式で行くが、他の方法としてiOSはNotification Service App Extensionを使用した方法がある(Silence Push Notifications)
// Doc: https://developer.apple.com/documentation/bundleresources/entitlements/com_apple_developer_usernotifications_filtering#3737535
// Androidの方では元々Kotlinの方で通知のイベントを受け取り出す内容を分けていたので多分同様のことができる(よく調べてない)
// iOSのSilence Push NotificationsやAndroidのKotlin側で受け取り出す方法を使う利点と使わない利点をメモする
// 利点:
// * その時点の状態を元に通知のコンテンツを決定する。という方式を取るためLocal Notificationのスケジュールがシンプルに「毎日 9:00に通知」となる。受け取った通知を元にSwift/Kotlinの方で出すコンテンツを分ける(非表示にもできる)
// * その時点の状態を元に通知のコンテンツを決定する。という方式を取るため、現状の「特定のLocal Notificationに対する変更があった場合にLocal Notificationを更新する」と言ったことを考えなくて良い
// * その時点の状態を元に通知のコンテンツを決定する。という方式を取るため、テストケースがシンプルになる
// 難しい点:
// * Swift/Kotlinのコードが増える。なのでライブリロードも効きづらい
// * iOSのApp Extensionでは別途申請が必要になる。これ自体も手間だが、dev版アプリの審査も通す必要があるのが(手間が2回発生するのを避けてる。やればいいだけ)
//   * Thank you for your interest in the Notification Service Extension Filtering entitlement. This entitlement is intended for certain types of apps — such as messaging apps or location sharing apps — that use notification service extensions to receive push notifications without delivering notifications to the user. If your app needs this entitlement in order to properly function on iOS 13.3 or later, provide the following information.
//   * やれば良いだけだと思ったが、App Store URL等を入力しないとダメだからdev版のアプリ通らない可能性が高い
//   * 追記: そもそもリモートの通知でしかこれは使えないかも: This entitlement allows a notification service extension to receive remote notifications without displaying the notification to the user. To apply for this entitlement, see Request Notification Service Entitlement.
class RegisterReminderLocalNotification {
  final Ref ref;

  RegisterReminderLocalNotification(this.ref);

  static const int registerDays = 5;

  // UseCase:
  // - 薬を追加
  // - 薬を編集
  // - 薬を削除
  // - 服用記録
  // - 服用キャンセル
  // - TODO: クイックレコード
  // - TODO: 通知の文言を変えた時
  // NOTE: 本日分の服用記録がある場合は、本日分の通知はスケジュールしないようになっている
  // 5日間分の通知をスケジュールする
  // 64個までのリミットがあるため
  //   * `There is a limit imposed by iOS where it will only keep 64 notifications that will fire the soonest.`
  //   * ref: https://pub.dev/packages/flutter_local_notifications#-caveats-and-limitations
  Future<void> call() async {
    analytics.debug(name: 'call_register_reminder_notification');
    final cancelReminderLocalNotification = CancelReminderLocalNotification();
    // エンティティの変更があった場合にref.readで最新の状態を取得するために、Future.microtaskで更新を待ってから処理を始める
    // hour,minute を基準にIDを決定しているので、時間変更や番号変更時にそれまで登録されていたIDを特定するのが不可能なので全てキャンセルする
    await (Future.microtask(() => null), cancelReminderLocalNotification()).wait;
    analytics.debug(name: 'cancel_reminder_notification');

    final (medicines, medicationHistories, memberNotificationSettings) = await (
      readFutureKeepingAlive(ref: ref, provider: activeMedicinesProvider.future),
      readFutureKeepingAlive(ref: ref, provider: medicationHistoriesByDateProvider(today()).future),
      readFutureKeepingAlive(ref: ref, provider: groupMemberNotificationSettingsProvider.future),
    ).wait;

    // 通知文面の間隔警告(#81)は日付をまたいだ直近の服用も対象にするため、当日分(medicationHistories)とは別に
    // recordedDateTime 基準で取得する。間隔設定のある薬が無ければ読まない
    final longestMinimumDoseIntervalHours = medicines.map((medicine) => medicine.minimumDoseIntervalHours).nonNulls.maxOrNull;
    List<MedicationHistory> recentMedicationHistories = [];
    if (longestMinimumDoseIntervalHours != null) {
      try {
        recentMedicationHistories = await ref
            .read(recentMedicationHistoriesFetchProvider)
            .call(recordedSinceDateTime: DateTime.now().subtract(Duration(hours: longestMinimumDoseIntervalHours)));
      } catch (e, st) {
        // 間隔警告は補助機能。取得に失敗しても通知の再登録自体は止めない(キャンセル済みの通知が消えたままになるのを防ぐ)
        errorLogger.recordError(e, st);
      }
    }

    await run(
      medicines: medicines,
      medicationHistories: medicationHistories,
      recentMedicationHistories: recentMedicationHistories,
      memberNotificationSettings: memberNotificationSettings,
      currentUserID: ref.read(appUserIDProvider),
      loopCount: 0,
    );
  }

  // TODO: badgeNumber 対応。Pilllを参考に
  static Future<void> run({
    required List<Medicine> medicines,
    required List<MedicationHistory> medicationHistories,
    // 間隔警告(#81)の判定専用。当日分に限らず、最低服用間隔の範囲内に記録された服薬記録を渡す
    required List<MedicationHistory> recentMedicationHistories,
    // 自分のメンバー個別通知設定。未作成なら null。有効設定の解決に使う
    required GroupMemberNotificationSettings? memberNotificationSettings,
    // 有効設定の解決で作成者判定に使う自分の uid
    required String currentUserID,
    // NOTE: [LocalNotificationReminder] 例えば frequency が cycleで、consecutiveDaysよりも後ろで、restDaysの期間にいる場合の再評価が必要になる
    // ループをいっぱい回してfuturesが空にならない場合までを採用する。上限をloopCount==10としている
    required int loopCount,
  }) async {
    if (loopCount > 10) {
      return;
    }

    final androidScheduleMode = await localNotificationService.reminderAndroidScheduleMode();
    final List<Future<void>> futures = [];
    final tzNow = tz.TZDateTime.now(tz.local);

    // 最低服用間隔が設定された薬で、通知が鳴る時点でも前回の服用から間隔が空いていない場合に付ける注意文 (#81)。
    // 通知は無効化せず、文面への注意の追記だけを行う
    String doseIntervalWarningLineOf({required MedicationGroupScheduleRow scheduleRow, required DateTime fireDateTime}) {
      final minimumDoseIntervalHours = scheduleRow.medicine.minimumDoseIntervalHours;
      if (minimumDoseIntervalHours == null) {
        return '';
      }
      final latestTakeRecordedDateTime = latestEffectiveTakeRecordedDateTime(
        medicationHistories: recentMedicationHistories,
        medicineID: scheduleRow.medicine.id,
      );
      if (latestTakeRecordedDateTime == null || !fireDateTime.isBefore(latestTakeRecordedDateTime.add(Duration(hours: minimumDoseIntervalHours)))) {
        return '';
      }
      return '${L.doseIntervalNotificationWarning(minimumDoseIntervalHours)}\n';
    }

    final offset = loopCount * registerDays;
    var badgeNumber = 0;
    for (final dayOffset in List.generate(offset, (index) => index)) {
      final date = tzNow.date().addDays(dayOffset);
      final groupedValues = medicationGroups(
        medicines: medicines,
        medicationHistories: medicationHistories,
        date: date,
      );

      // 通知 id は日付と時刻から決まるため、服用者ごとのグループを別々に予約すると同じ時刻の通知が後から予約した方に上書きされる (#428)。
      for (final (scheduleTimeIndex, MapEntry(key: scheduleTime, value: scheduleRows)) in groupBy(
        groupedValues.where((group) => group.scheduleRows.any((row) => row.medicationHistory == null)),
        (group) => group.scheduleTime,
      ).map((scheduleTime, groups) => MapEntry(scheduleTime, groups.expand((group) => group.scheduleRows).toList())).entries.indexed) {
        analytics.debug(name: 'run_register_reminder_notification', parameters: {
          'scheduleTimeIndex': scheduleTimeIndex,
          'scheduleTime': scheduleTime.toTimeString(),
        });

        // 本日服用予定だった、過去のスケジュールはスキップする
        final isPast = scheduleTime.hour < tzNow.hour || (scheduleTime.hour == tzNow.hour && scheduleTime.minute < tzNow.minute);
        if (dayOffset == 0 && isPast) {
          analytics.debug(name: 'rrrn_skip_past_schedule', parameters: {
            'dayOffset': dayOffset,
            'scheduleTimeHour': scheduleTime.hour,
            'scheduleTimeMinute': scheduleTime.minute,
            'tzNowHour': tzNow.hour,
            'tzNowMinute': tzNow.minute,
          });
          continue;
        }

        final reminderDateTime = date.add(Duration(hours: scheduleTime.hour)).add(Duration(minutes: scheduleTime.minute));
        if (reminderDateTime.isBefore(tzNow)) {
          analytics.debug(name: 'rrrn_is_before_now', parameters: {
            'dayOffset': dayOffset,
            'tzNow': tzNow,
            'reminderDateTime': reminderDateTime,
            'scheduleHour': scheduleTime.hour,
            'scheduleMinute': scheduleTime.minute,
          });
          continue;
        }

        // continue群が抜けてからインクリメント
        badgeNumber += 1;

        // メンバー個別設定 → テンプレートの順で、自分(currentUserID)にとって有効な通知設定を解決する
        MemberScheduleNotificationSetting effectiveSettingOf(MedicationGroupScheduleRow row) => resolveEffectiveNotificationSetting(
              medicine: row.medicine,
              schedule: row.medicationSchedule,
              memberSettings: memberNotificationSettings,
              currentUserID: currentUserID,
            );

        // 通知をまとめて送るので、スケジュールの中にcriticalAlertを使うものが一つでもある場合はcriticalAlertを使う
        final useCriticalAlert = scheduleRows.any((row) => effectiveSettingOf(row).useCriticalAlert);
        final largestCriticalAlertVolume = scheduleRows.map((row) => effectiveSettingOf(row).criticalAlertVolume).max;

        // 通知をまとめて送るので、スケジュールの中にAlarmKitを使うものが一つでもある場合はAlarmKitを使う
        final useAlarmKit = scheduleRows.any((row) => effectiveSettingOf(row).useAlarmKit);

        final reminderEnabledScheduleRows = scheduleRows.where((row) => effectiveSettingOf(row).isReminderEnabled);
        if (reminderEnabledScheduleRows.isNotEmpty) {
          var message = '';
          for (final scheduleRow in reminderEnabledScheduleRows) {
            message += '${scheduleRow.medicine.doseReceiver.name} ${scheduleRow.medicine.name} ${scheduleRow.quantityMemo}\n';
            message += doseIntervalWarningLineOf(scheduleRow: scheduleRow, fireDateTime: reminderDateTime);
          }
          final notificationID = _calcLocalNotificationID(
            isReminder: true,
            month: date.month,
            day: date.day,
            hour: scheduleTime.hour,
            minute: scheduleTime.minute,
          );

          futures.add(
            Future(() async {
              try {
                // Local Notificationを登録
                await localNotificationService.plugin.zonedSchedule(
                  id: notificationID,
                  title: L.notificationTitle,
                  body: message,
                  scheduledDate: reminderDateTime,
                  notificationDetails: NotificationDetails(
                    iOS: DarwinNotificationDetails(
                      presentBadge: true,
                      presentSound: true,
                      // Alertはdeprecatedなので、banner,listをtrueにしておけばよい。
                      // https://developer.apple.com/documentation/usernotifications/unnotificationpresentationoptions/unnotificationpresentationoptionalert
                      presentAlert: false,
                      presentBanner: true,
                      presentList: true,
                      interruptionLevel: useCriticalAlert ? InterruptionLevel.critical : InterruptionLevel.timeSensitive,
                      criticalSoundVolume: useCriticalAlert ? largestCriticalAlertVolume : null,
                      badgeNumber: badgeNumber,
                    ),
                    android: reminderAndroidNotificationDetails(body: message),
                  ),
                  androidScheduleMode: androidScheduleMode,
                );

                // AlarmKitが有効な場合は並行してAlarmKitアラームも登録
                if (useAlarmKit) {
                  try {
                    await AlarmKitService.scheduleMedicationReminder(
                      localNotificationID: notificationID.toString(),
                      title: message.trim(),
                      reminderDateTime: reminderDateTime,
                    );
                    analytics.debug(name: 'rrrn_alarm_kit_reminder_registered', parameters: {
                      'notificationID': notificationID,
                      'message': message,
                      'reminderDateTime': reminderDateTime,
                    });
                  } catch (e, st) {
                    // AlarmKit登録に失敗してもLocal Notificationは継続
                    errorLogger.recordError(e, st);
                    analytics.debug(name: 'rrrn_alarm_kit_reminder_failed', parameters: {
                      'notificationID': notificationID,
                      'error': e.toString(),
                    });
                  }
                }

                analytics.debug(name: 'rrrn_reminder', parameters: {
                  'dayOffset': dayOffset,
                  'message': message,
                  'reminderDateTime': reminderDateTime,
                  'notificationID': notificationID,
                  'scheduleTimeHour': scheduleTime.hour,
                  'scheduleTimeMinute': scheduleTime.minute,
                  'useAlarmKit': useAlarmKit,
                });
              } catch (e, st) {
                // NOTE: エラーが発生しても他の通知のスケジュールを続ける
                errorLogger.recordError(e, st);

                analytics.debug(name: 'rrrn_e_reminder', parameters: {
                  'dayOffset': dayOffset,
                  'message': message,
                  'reminderDateTime': reminderDateTime,
                  'notificationID': notificationID,
                  'scheduleTimeHour': scheduleTime.hour,
                  'scheduleTimeMinute': scheduleTime.minute,
                });
              }
            }),
          );
        }

        final followUpEnabledScheduleRows = scheduleRows.where((row) => effectiveSettingOf(row).isFollowupEnabled);
        if (followUpEnabledScheduleRows.isNotEmpty) {
          final followupDateTime = reminderDateTime.add(const Duration(minutes: 30));
          var message = '';
          for (final scheduleRow in followUpEnabledScheduleRows) {
            message += '${scheduleRow.medicine.doseReceiver.name} ${scheduleRow.medicine.name} ${scheduleRow.quantityMemo}\n';
            message += doseIntervalWarningLineOf(scheduleRow: scheduleRow, fireDateTime: followupDateTime);
          }
          final notificationID = _calcLocalNotificationID(
            isReminder: false,
            month: date.month,
            day: date.day,
            hour: scheduleTime.hour,
            minute: scheduleTime.minute,
          );

          futures.add(
            Future(() async {
              try {
                // Local Notificationを登録
                await localNotificationService.plugin.zonedSchedule(
                  id: notificationID,
                  title: L.notificationFollowupTitle,
                  body: message,
                  scheduledDate: followupDateTime,
                  notificationDetails: NotificationDetails(
                    iOS: DarwinNotificationDetails(
                      presentBadge: true,
                      presentSound: true,
                      // Alertはdeprecatedなので、banner,listをtrueにしておけばよい。
                      // https://developer.apple.com/documentation/usernotifications/unnotificationpresentationoptions/unnotificationpresentationoptionalert
                      presentAlert: false,
                      presentBanner: true,
                      presentList: true,
                      interruptionLevel: useCriticalAlert ? InterruptionLevel.critical : InterruptionLevel.timeSensitive,
                      criticalSoundVolume: useCriticalAlert ? largestCriticalAlertVolume : null,
                      badgeNumber: badgeNumber,
                    ),
                    android: reminderAndroidNotificationDetails(body: message),
                  ),
                  androidScheduleMode: androidScheduleMode,
                );

                // AlarmKitが有効な場合は並行してAlarmKitアラームも登録
                if (useAlarmKit) {
                  try {
                    await AlarmKitService.scheduleMedicationReminder(
                      localNotificationID: notificationID.toString(),
                      title: message.trim(),
                      reminderDateTime: followupDateTime,
                    );
                    analytics.debug(name: 'rrrn_alarm_kit_followup_registered', parameters: {
                      'notificationID': notificationID,
                      'message': message,
                      'followupDateTime': followupDateTime,
                    });
                  } catch (e, st) {
                    // AlarmKit登録に失敗してもLocal Notificationは継続
                    errorLogger.recordError(e, st);
                    analytics.debug(name: 'rrrn_alarm_kit_followup_failed', parameters: {
                      'notificationID': notificationID,
                      'error': e.toString(),
                    });
                  }
                }

                analytics.debug(name: 'rrrn_followup', parameters: {
                  'dayOffset': dayOffset,
                  'message': message,
                  'reminderDateTime': reminderDateTime,
                  'notificationID': notificationID,
                  'scheduleTimeHour': scheduleTime.hour,
                  'scheduleTimeMinute': scheduleTime.minute,
                  'useAlarmKit': useAlarmKit,
                });
              } catch (e, st) {
                // NOTE: エラーが発生しても他の通知のスケジュールを続ける
                errorLogger.recordError(e, st);

                analytics.debug(name: 'rrrn_e_followup', parameters: {
                  'dayOffset': dayOffset,
                  'message': message,
                  'reminderDateTime': reminderDateTime,
                  'notificationID': notificationID,
                  'scheduleTimeHour': scheduleTime.hour,
                  'scheduleTimeMinute': scheduleTime.minute,
                });
              }
            }),
          );
        }
      }
    }

    if (futures.isEmpty) {
      // NOTE: [LocalNotificationReminder] 例えば frequency が cycleで、consecutiveDaysよりも後ろで、restDaysの期間にいる場合の再評価が必要になる
      run(
        medicines: medicines,
        medicationHistories: medicationHistories,
        recentMedicationHistories: recentMedicationHistories,
        memberNotificationSettings: memberNotificationSettings,
        currentUserID: currentUserID,
        loopCount: loopCount + 1,
      );
      return;
    }
    analytics.debug(name: 'rrrn_e_before_run', parameters: {
      'notificationCount': futures.length,
    });

    await Future.wait(futures);

    analytics.debug(name: 'rrrn_e_end_run', parameters: {
      'notificationCount': futures.length,
    });
  }

  // reminder time id is 10{groupIndex:2}{hour:2}{minute:2}{pillNumberInPillSheet:2}
  // for example return value 1002223014 means,  `10` is prefix, gropuIndex: `02` is third pillSheet,`22` is hour, `30` is minute, `14` is pill number into pill sheet
  // (n)000000000 = reminderNotificationIdentifierOffset. isReminder is 1000000000, isFollowup is 2000000000
  //     10000000 = month
  //       100000 = day
  //         1000 = scheduleTime.hour
  //           10 = scheduleTime.minute
  static int _calcLocalNotificationID({
    required bool isReminder,
    required int month,
    required int day,
    required int hour,
    required int minute,
  }) {
    final offset = isReminder ? reminderNotificationIdentifierOffset : followupNotificationIdentifierOffset;
    return offset + month * (10000000 ~/ 10) + day * (100000 ~/ 10) + hour * (1000 ~/ 10) + minute;
  }
}

final cancelReminderLocalNotificationProvider = Provider((ref) => CancelReminderLocalNotification());

class CancelReminderLocalNotification {
  // Usecase
  // - 退会
  // これら以外はRegisterReminderLocalNotificationで登録し直す。なおRegisterReminderLocalNotification の内部でこの関数を読んでいる
  Future<void> call() async {
    final pendingNotifications = await localNotificationService.pendingReminderNotifications();
    analytics.debug(name: 'cancel_reminder_local_notification', parameters: {
      'length': pendingNotifications.length,
      'ids': pendingNotifications.map((e) => e.id).toList().toString(),
    });

    // Local Notificationをキャンセル
    await Future.wait(pendingNotifications.map((p) => localNotificationService.cancelNotification(localNotificationID: p.id)));

    // AlarmKitアラームもキャンセル（常に実行、iOS 26未満では何もしない）
    try {
      await AlarmKitService.cancelAllMedicationReminders();
      analytics.debug(name: 'cancel_alarm_kit_reminders_success');
    } catch (e, st) {
      // AlarmKitキャンセルに失敗してもLocal Notificationのキャンセルは成功しているので継続
      errorLogger.recordError(e, st);
      analytics.debug(name: 'cancel_alarm_kit_reminders_failed', parameters: {
        'error': e.toString(),
      });
    }
  }
}

var localNotificationService = LocalNotificationService();
