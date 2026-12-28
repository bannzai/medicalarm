import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:medicalarm/components/button/user_delete.dart';
import 'package:medicalarm/entity/dose_receiver.dart';
import 'package:medicalarm/entity/medication_frequency.dart';
import 'package:medicalarm/entity/medicine.dart';
import 'package:medicalarm/entity/onboarding_medication_plan.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/features/medications/components/add_button.dart';
import 'package:medicalarm/features/medications/components/placeholder_cards.dart';
import 'package:medicalarm/features/medications/page.dart';
import 'package:medicalarm/features/medicine_form/page.dart';
import 'package:medicalarm/features/medicine_image_import/import_button.dart';
import 'package:medicalarm/features/medicines/page.dart';
import 'package:medicalarm/features/resolver/database.dart';
import 'package:medicalarm/provider/app_user.dart';
import 'package:medicalarm/provider/current_group_id.dart';
import 'package:medicalarm/provider/dose_receiver.dart';
import 'package:medicalarm/provider/medication_history.dart';
import 'package:medicalarm/provider/medicine.dart';
import 'package:medicalarm/provider/onboarding_medication_plan.dart';
import 'package:medicalarm/provider/shared_preferences.dart';
import 'package:medicalarm/provider/user_groups.dart';
import 'package:medicalarm/utils/date_time/date_time_ext.dart';
import 'package:medicalarm/utils/local_notification/client.dart';
import 'package:medicalarm/utils/purchase/purchase.dart';
import 'package:medicalarm/utils/shared_preferences/keys.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/app_links.dart';

/// 画面が選択する日の基準。実行日で結果が変わらないように固定する。
final _fixedNow = DateTime(2026, 1, 15, 9, 30);

/// テストのユーザーの ID。
const _userID = 'test-user';

/// テストのグループの ID。
const _groupID = 'test-group';

/// ローカル通知プラグインに触れないテスト用の RegisterReminderLocalNotification。
class _FakeRegisterReminderLocalNotification extends RegisterReminderLocalNotification {
  _FakeRegisterReminderLocalNotification(super.ref);

  @override
  Future<void> call() async {}
}

/// 表示中のグループを [_groupID] に固定する。
class _FakeCurrentGroupID extends CurrentGroupID {
  @override
  String? build() => _groupID;
}

/// [hour] 時ちょうどの服用スケジュール。
MedicationSchedule _schedule({required int hour}) => MedicationSchedule(
      id: 'schedule-$hour',
      hour: hour,
      minute: 0,
      quantityMemo: '',
      notificationSetting: const MedicineScheduleNotificationSetting(isReminderEnabled: true, isFollowupEnabled: false, useCriticalAlert: false),
      focusConnectSetting: null,
    );

/// [hours] の時刻を決めて薬を登録していない利用者の保存済みプラン。
OnboardingMedicationPlan _plan({required List<int> hours, required DateTime createdDateTime}) => OnboardingMedicationPlan(
      userID: _userID,
      groupID: _groupID,
      doseReceiverID: DoseReceiver.firstUserID,
      createdDateTime: createdDateTime,
      schedules: [for (final hour in hours) _schedule(hour: hour)],
    );

/// 登録済みの薬を [count] 件返す。
List<Medicine> _medicines({required int count}) => [
      for (var index = 0; index < count; index++)
        Medicine(
          id: 'medicine-$index',
          userID: _userID,
          name: '薬$index',
          frequency: const MedicationFrequency.daily(),
          schedules: [_schedule(hour: 8)],
          doseReceiver: DoseReceiver.firstUser(userID: _userID),
          memo: '',
          memoImageURL: '',
          minimumDoseIntervalHours: null,
          beganDateTime: DateTime(2026, 1, 1),
        ),
    ];

/// プレミアム会員の CustomerInfo。無料会員の広告 (AdMob) はプラットフォームのビューでテストでは描けないため、広告が出ない状態にする。
CustomerInfo _premiumCustomerInfo() {
  const premiumEntitlement = {
    'identifier': premiumEntitlementIdentifier,
    'isActive': true,
    'willRenew': true,
    'latestPurchaseDate': '2026-01-01T00:00:00Z',
    'originalPurchaseDate': '2026-01-01T00:00:00Z',
    'productIdentifier': 'premium_monthly',
    'isSandbox': false,
    'ownershipType': 'PURCHASED',
    'store': 'APP_STORE',
    'periodType': 'NORMAL',
    'verification': 'NOT_REQUESTED',
  };
  return CustomerInfo.fromJson({
    'entitlements': {
      'all': {premiumEntitlementIdentifier: premiumEntitlement},
      'active': {premiumEntitlementIdentifier: premiumEntitlement},
      'verification': 'NOT_REQUESTED',
    },
    'allPurchaseDates': <String, dynamic>{},
    'activeSubscriptions': const ['premium_monthly'],
    'allPurchasedProductIdentifiers': const ['premium_monthly'],
    'nonSubscriptionTransactions': const <dynamic>[],
    'firstSeen': '2026-01-01T00:00:00Z',
    'originalAppUserId': _userID,
    'allExpirationDates': <String, dynamic>{},
    'requestDate': '2026-01-01T00:00:00Z',
  });
}

/// [plan] を端末に保存し、薬を [medicines] だけ登録した状態で [screen] を表示する。
/// カードを出すかの判定に使う値の読み込み中・失敗は、[hasRegisteredMedicines]・[doseReceivers] で差し替えて作る。
Future<void> _pumpScreen(
  WidgetTester tester, {
  required Widget screen,
  required OnboardingMedicationPlan? plan,
  required List<Medicine> medicines,
  Stream<bool>? hasRegisteredMedicines,
  Stream<List<DoseReceiver>>? doseReceivers,
}) async {
  // カード 3 枚と下部のボタンがスクロールせずに収まる大きさ
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({
    if (plan != null)
      '${StringKey.onboardingMedicationPlan}:${jsonEncode([_userID, _groupID])}': jsonEncode(plan.toJson()),
  });
  await tester.pumpWidget(ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(await SharedPreferences.getInstance()),
      userDatabaseProvider.overrideWith((ref) => UserDatabase(userID: _userID)),
      currentGroupDatabaseProvider.overrideWith((ref) => GroupDatabase(groupID: _groupID)),
      currentGroupIDProvider.overrideWith(_FakeCurrentGroupID.new),
      appUserIDProvider.overrideWith((ref) => _userID),
      userGroupsProvider.overrideWith((ref) => Stream.value([])),
      isAppleLinkedProvider.overrideWith((ref) => false),
      isGoogleLinkedProvider.overrideWith((ref) => false),
      customerInfoProvider.overrideWith((ref) => Stream.value(_premiumCustomerInfo())),
      activeMedicinesProvider.overrideWith((ref) => Stream.value(medicines)),
      hasRegisteredMedicinesProvider.overrideWith((ref) => hasRegisteredMedicines ?? Stream.value(medicines.isNotEmpty)),
      doseReceiversProvider.overrideWith((ref) => doseReceivers ?? Stream.value([DoseReceiver.firstUser(userID: _userID)])),
      medicationHistoriesByDateProvider.overrideWith((ref, date) => Stream.value([])),
      registerReminderLocalNotificationProvider.overrideWith((ref) => _FakeRegisterReminderLocalNotification(ref)),
    ],
    child: MaterialApp(home: screen),
  ));
  await tester.pumpAndSettle();
}

/// [ancestorType] の中にある「お薬を追加」のボタン。
Finder _addMedicineButton({required Type ancestorType}) => find.descendant(
      of: find.byType(ancestorType),
      matching: find.widgetWithText(ElevatedButton, L.addMedicine),
    );

/// 画面の下の「画像から登録」のボタンが出ていて、押せるかどうかが [enabled] と一致することを確かめる。
void _expectImageImportButton(WidgetTester tester, {required bool enabled}) {
  expect(
    tester.widget<TextButton>(find.descendant(of: find.byType(MedicineImageImportButton), matching: find.byType(TextButton))).onPressed,
    enabled ? isNotNull : isNull,
  );
}

/// 未登録の時刻のカードと画面の下とで、「お薬を追加」のボタンが重ねて出ないことを検証する。
void main() {
  setUp(() {
    fixedNowForTesting = _fixedNow;
    mockAppLinksEventChannel();
  });
  tearDown(() => fixedNowForTesting = null);

  testWidgets('未登録の時刻のカードが出ている間は、お薬を追加はカードの中だけに出て画像から登録は残る', (tester) async {
    await _pumpScreen(
      tester,
      screen: const MedicationsPage(),
      plan: _plan(hours: [8, 12, 19], createdDateTime: _fixedNow),
      medicines: [],
    );

    expect(_addMedicineButton(ancestorType: MedicationPlaceholderTile), findsNWidgets(3));
    expect(_addMedicineButton(ancestorType: MedicalAddFloatingActionButtonChild), findsNothing);
    _expectImageImportButton(tester, enabled: true);
  });

  testWidgets('カードのお薬を追加を押すと、決めてある時刻をすべて初めから入れた登録画面が開く', (tester) async {
    await _pumpScreen(
      tester,
      screen: const MedicationsPage(),
      plan: _plan(hours: [8, 12, 19], createdDateTime: _fixedNow),
      medicines: [],
    );

    await tester.tap(_addMedicineButton(ancestorType: MedicationPlaceholderTile).at(1));
    await tester.pumpAndSettle();

    expect(tester.widget<MedicineFormPage>(find.byType(MedicineFormPage)).initialSchedules.map((schedule) => schedule.hour), [8, 12, 19]);
  });

  testWidgets('時刻を決めていない時は、画面の下にお薬を追加と画像から登録が出て、時刻の入っていない登録画面が開く', (tester) async {
    await _pumpScreen(tester, screen: const MedicationsPage(), plan: null, medicines: []);

    expect(find.byType(MedicationPlaceholderTile), findsNothing);
    _expectImageImportButton(tester, enabled: true);
    await tester.tap(_addMedicineButton(ancestorType: MedicalAddFloatingActionButtonChild));
    await tester.pumpAndSettle();

    expect(tester.widget<MedicineFormPage>(find.byType(MedicineFormPage)).initialSchedules, isEmpty);
  });

  testWidgets('薬を登録した後は、保存済みの時刻が残っていても画面の下にお薬を追加と画像から登録が出る', (tester) async {
    await _pumpScreen(
      tester,
      screen: const MedicationsPage(),
      plan: _plan(hours: [8], createdDateTime: _fixedNow),
      medicines: _medicines(count: 1),
    );

    expect(find.byType(MedicationPlaceholderTile), findsNothing);
    expect(tester.widget<ElevatedButton>(_addMedicineButton(ancestorType: MedicalAddFloatingActionButtonChild)).onPressed, isNotNull);
    _expectImageImportButton(tester, enabled: true);
  });

  testWidgets('時刻を決めた日より前の日ではカードが出ないため、画面の下にお薬を追加が出る', (tester) async {
    await _pumpScreen(
      tester,
      screen: const MedicationsPage(),
      plan: _plan(hours: [8], createdDateTime: _fixedNow.add(const Duration(days: 1))),
      medicines: [],
    );

    expect(find.byType(MedicationPlaceholderTile), findsNothing);
    expect(_addMedicineButton(ancestorType: MedicalAddFloatingActionButtonChild), findsOneWidget);
  });

  testWidgets('最後のカードを削除すると、画面の下のお薬を追加が戻る', (tester) async {
    await _pumpScreen(
      tester,
      screen: const MedicationsPage(),
      plan: _plan(hours: [8], createdDateTime: _fixedNow),
      medicines: [],
    );
    expect(_addMedicineButton(ancestorType: MedicalAddFloatingActionButtonChild), findsNothing);

    await tester.tap(find.widgetWithText(TextButton, L.delete));
    await tester.pumpAndSettle();

    expect(find.byType(MedicationPlaceholderTile), findsNothing);
    expect(_addMedicineButton(ancestorType: MedicalAddFloatingActionButtonChild), findsOneWidget);
  });

  for (final (description, hasRegisteredMedicines, doseReceivers) in <(String, Stream<bool>?, Stream<List<DoseReceiver>>?)>[
    ('登録済みの薬があるかを読み込んでいる間', Stream.fromFuture(Completer<bool>().future), null),
    ('登録済みの薬があるかの読み込みに失敗した時', Stream.error(Exception('読み込みの失敗')), null),
    ('服用者を読み込んでいる間', null, Stream.fromFuture(Completer<List<DoseReceiver>>().future)),
    ('服用者の読み込みに失敗した時', null, Stream.error(Exception('読み込みの失敗'))),
    ('保存済みの時刻の服用者が見つからない時', null, Stream.value([])),
  ]) {
    testWidgets('$descriptionはカードが出ないため、画面の下にお薬を追加が出る', (tester) async {
      await _pumpScreen(
        tester,
        screen: const MedicationsPage(),
        plan: _plan(hours: [8], createdDateTime: _fixedNow),
        medicines: [],
        hasRegisteredMedicines: hasRegisteredMedicines,
        doseReceivers: doseReceivers,
      );

      expect(find.byType(MedicationPlaceholderTile), findsNothing);
      expect(_addMedicineButton(ancestorType: MedicalAddFloatingActionButtonChild), findsOneWidget);
    });
  }

  testWidgets('登録数が上限の時は、上限の文言が出てお薬を追加と画像から登録は押せない', (tester) async {
    await _pumpScreen(
      tester,
      screen: const MedicationsPage(),
      plan: null,
      medicines: _medicines(count: Medicine.maxCount(hasPremiumEntitlement: true)),
    );

    expect(find.text(L.medicineMaxCount(Medicine.maxCount(hasPremiumEntitlement: true))), findsOneWidget);
    expect(tester.widget<ElevatedButton>(_addMedicineButton(ancestorType: MedicalAddFloatingActionButtonChild)).onPressed, isNull);
    _expectImageImportButton(tester, enabled: false);
  });

  testWidgets('お薬の一覧では、未登録の時刻が残っていてもお薬を追加が出る', (tester) async {
    await _pumpScreen(
      tester,
      screen: const MedicinesPage(),
      plan: _plan(hours: [8], createdDateTime: _fixedNow),
      medicines: [],
    );

    expect(_addMedicineButton(ancestorType: MedicalAddFloatingActionButtonChild), findsOneWidget);
    _expectImageImportButton(tester, enabled: true);
  });
}
