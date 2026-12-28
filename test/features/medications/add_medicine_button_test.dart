import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:medicalarm/components/admob/admob.dart';
import 'package:medicalarm/components/alert/image_picker.dart';
import 'package:medicalarm/components/button/user_delete.dart';
import 'package:medicalarm/components/loading/indicator.dart';
import 'package:medicalarm/entity/dose_receiver.dart';
import 'package:medicalarm/entity/medication_frequency.dart';
import 'package:medicalarm/entity/medicine.dart';
import 'package:medicalarm/entity/onboarding_medication_plan.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/features/medications/components/add_button.dart';
import 'package:medicalarm/features/medications/components/placeholder_cards.dart';
import 'package:medicalarm/features/medications/page.dart';
import 'package:medicalarm/features/medicine_form/page.dart';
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

/// プレミアムに加入しているかが [hasPremiumEntitlement] の CustomerInfo。
CustomerInfo _customerInfo({required bool hasPremiumEntitlement}) {
  final entitlements = {
    if (hasPremiumEntitlement)
      premiumEntitlementIdentifier: {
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
      },
  };
  return CustomerInfo.fromJson({
    'entitlements': {'all': entitlements, 'active': entitlements, 'verification': 'NOT_REQUESTED'},
    'allPurchaseDates': <String, dynamic>{},
    'activeSubscriptions': [if (hasPremiumEntitlement) 'premium_monthly'],
    'allPurchasedProductIdentifiers': [if (hasPremiumEntitlement) 'premium_monthly'],
    'nonSubscriptionTransactions': const <dynamic>[],
    'firstSeen': '2026-01-01T00:00:00Z',
    'originalAppUserId': _userID,
    'allExpirationDates': <String, dynamic>{},
    'requestDate': '2026-01-01T00:00:00Z',
  });
}

/// [plan] を端末に保存し、薬を [medicines] だけ登録した状態で [screen] を表示する。
/// 広告 (AdMob) は iOS 以外では組み立ての途中で UnimplementedError になるため、既定ではプレミアム会員にして広告を出さない。
/// 表示した後に薬が登録される場面は、[activeMedicines]・[hasRegisteredMedicines] で差し替えて作る。
/// カードを出すかの判定に使う値の読み込み中・失敗は、[hasRegisteredMedicines]・[doseReceivers] で差し替えて作る。
Future<void> _pumpScreen(
  WidgetTester tester, {
  required Widget screen,
  required OnboardingMedicationPlan? plan,
  required List<Medicine> medicines,
  bool hasPremiumEntitlement = true,
  Stream<List<Medicine>>? activeMedicines,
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
      customerInfoProvider.overrideWith((ref) => Stream.value(_customerInfo(hasPremiumEntitlement: hasPremiumEntitlement))),
      activeMedicinesProvider.overrideWith((ref) => activeMedicines ?? Stream.value(medicines)),
      hasRegisteredMedicinesProvider.overrideWith((ref) => hasRegisteredMedicines ?? Stream.value(medicines.isNotEmpty)),
      doseReceiversProvider.overrideWith((ref) => doseReceivers ?? Stream.value([DoseReceiver.firstUser(userID: _userID)])),
      medicationHistoriesByDateProvider.overrideWith((ref, date) => Stream.value([])),
      registerReminderLocalNotificationProvider.overrideWith((ref) => _FakeRegisterReminderLocalNotification(ref)),
    ],
    child: MaterialApp(home: screen),
  ));
  await tester.pumpAndSettle();
}

/// [ancestorType] の中にある「お薬を登録」のボタン。
Finder _addMedicineButton({required Type ancestorType}) => find.descendant(
      of: find.byType(ancestorType),
      matching: find.widgetWithText(ElevatedButton, L.addMedicine),
    );

/// 登録のボタンを押して、手入力と画像の 2 つの選択肢を出す。
Future<void> _openAddMethodDialog(WidgetTester tester, {required Finder button}) async {
  await tester.tap(button);
  await tester.pumpAndSettle();
  expect(find.widgetWithText(ListTile, L.medicineAddManually), findsOneWidget);
  expect(find.widgetWithText(ListTile, L.medicineImageImport), findsOneWidget);
}

/// 選択肢から画像を選び、画像の選択を終えて、AI への送信の確認が出ている状態 (読み取りの処理中) にする。
/// 端末の写真の選択画面はテストでは開けないため、写真を選んだ結果を直接返す。
Future<void> _startImageImport(WidgetTester tester, {required Finder button}) async {
  await _openAddMethodDialog(tester, button: button);
  await tester.tap(find.text(L.medicineImageImport));
  await tester.pumpAndSettle();
  Navigator.of(tester.element(find.byType(ImagePickerDialog))).pop(XFile('test.jpg'));
  // 処理中の表示は動き続け、pumpAndSettle では終わらないため、ダイアログの開閉 (150ms) が終わる時間だけ進める
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(find.text(L.medicineImageImportConsentTitle), findsOneWidget);
}

/// 登録のボタンがすべて、処理中の表示を出して押せなくなっていることを確かめる。
void _expectImporting(WidgetTester tester, {required Finder buttons, required int count}) {
  expect(buttons, findsNWidgets(count));
  expect(tester.widgetList<ElevatedButton>(buttons).map((button) => button.onPressed), everyElement(isNull));
  expect(find.descendant(of: buttons, matching: find.byType(Indicator)), findsNWidgets(count));
}

/// 薬を登録する入口が 1 つのボタンにまとまり、押した後に手入力か画像かを選べることを検証する。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupFirebaseCoreMocks();
  // 画像の読み取りが参照する Cloud Functions のインスタンスを作れるようにする
  setUpAll(Firebase.initializeApp);
  setUp(() {
    fixedNowForTesting = _fixedNow;
    mockAppLinksEventChannel();
  });
  tearDown(() => fixedNowForTesting = null);

  testWidgets('未登録の時刻のカードが出ている間は、登録のボタンはカードの中だけに出て、画面の下には何も出ない', (tester) async {
    await _pumpScreen(
      tester,
      screen: const MedicationsPage(),
      plan: _plan(hours: [8, 12, 19], createdDateTime: _fixedNow),
      medicines: [],
    );

    expect(_addMedicineButton(ancestorType: MedicationPlaceholderTile), findsNWidgets(3));
    expect(_addMedicineButton(ancestorType: MedicalAddFloatingActionButtonChild), findsNothing);
    expect(find.text(L.medicineImageImport), findsNothing);
  });

  testWidgets('カードのお薬を登録から手入力を選ぶと、決めてある時刻をすべて初めから入れた登録画面が開く', (tester) async {
    await _pumpScreen(
      tester,
      screen: const MedicationsPage(),
      plan: _plan(hours: [8, 12, 19], createdDateTime: _fixedNow),
      medicines: [],
    );

    await _openAddMethodDialog(tester, button: _addMedicineButton(ancestorType: MedicationPlaceholderTile).at(1));
    await tester.tap(find.text(L.medicineAddManually));
    await tester.pumpAndSettle();

    expect(tester.widget<MedicineFormPage>(find.byType(MedicineFormPage)).initialSchedules.map((schedule) => schedule.hour), [8, 12, 19]);
  });

  testWidgets('時刻を決めていない時は、画面の下にお薬を登録だけが出て、手入力を選ぶと時刻の入っていない登録画面が開く', (tester) async {
    await _pumpScreen(tester, screen: const MedicationsPage(), plan: null, medicines: []);

    expect(find.byType(MedicationPlaceholderTile), findsNothing);
    expect(find.text(L.medicineImageImport), findsNothing);
    await _openAddMethodDialog(tester, button: _addMedicineButton(ancestorType: MedicalAddFloatingActionButtonChild));
    await tester.tap(find.text(L.medicineAddManually));
    await tester.pumpAndSettle();

    expect(tester.widget<MedicineFormPage>(find.byType(MedicineFormPage)).initialSchedules, isEmpty);
  });

  testWidgets('薬を登録した後は、保存済みの時刻が残っていても画面の下にお薬を登録だけが出る', (tester) async {
    await _pumpScreen(
      tester,
      screen: const MedicationsPage(),
      plan: _plan(hours: [8], createdDateTime: _fixedNow),
      medicines: _medicines(count: 1),
    );

    expect(find.byType(MedicationPlaceholderTile), findsNothing);
    expect(tester.widget<ElevatedButton>(_addMedicineButton(ancestorType: MedicalAddFloatingActionButtonChild)).onPressed, isNotNull);
    expect(find.text(L.medicineImageImport), findsNothing);
  });

  testWidgets('時刻を決めた日より前の日ではカードが出ないため、画面の下にお薬を登録が出る', (tester) async {
    await _pumpScreen(
      tester,
      screen: const MedicationsPage(),
      plan: _plan(hours: [8], createdDateTime: _fixedNow.add(const Duration(days: 1))),
      medicines: [],
    );

    expect(find.byType(MedicationPlaceholderTile), findsNothing);
    expect(_addMedicineButton(ancestorType: MedicalAddFloatingActionButtonChild), findsOneWidget);
  });

  testWidgets('最後のカードを削除すると、画面の下のお薬を登録が戻る', (tester) async {
    await _pumpScreen(
      tester,
      screen: const MedicationsPage(),
      plan: _plan(hours: [8], createdDateTime: _fixedNow),
      medicines: [],
    );
    expect(_addMedicineButton(ancestorType: MedicalAddFloatingActionButtonChild), findsNothing);

    await tester.tap(find.widgetWithText(TextButton, L.onboardingMedicationPlaceholderDelete));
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
    testWidgets('$descriptionはカードが出ないため、画面の下にお薬を登録が出る', (tester) async {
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

  testWidgets('登録数が上限の時は、上限の文言が出てお薬を登録は押せず、選択肢も出ない', (tester) async {
    await _pumpScreen(
      tester,
      screen: const MedicationsPage(),
      plan: null,
      medicines: _medicines(count: Medicine.maxCount(hasPremiumEntitlement: true)),
    );

    expect(find.text(L.medicineMaxCount(Medicine.maxCount(hasPremiumEntitlement: true))), findsOneWidget);
    expect(tester.widget<ElevatedButton>(_addMedicineButton(ancestorType: MedicalAddFloatingActionButtonChild)).onPressed, isNull);
    await tester.tap(_addMedicineButton(ancestorType: MedicalAddFloatingActionButtonChild));
    await tester.pumpAndSettle();
    expect(find.text(L.medicineAddManually), findsNothing);
    expect(find.text(L.medicineImageImport), findsNothing);
  });

  testWidgets('お薬の一覧では、未登録の時刻が残っていてもお薬を登録が出る', (tester) async {
    await _pumpScreen(
      tester,
      screen: const MedicinesPage(),
      plan: _plan(hours: [8], createdDateTime: _fixedNow),
      medicines: [],
    );

    expect(_addMedicineButton(ancestorType: MedicalAddFloatingActionButtonChild), findsOneWidget);
    expect(find.text(L.medicineImageImport), findsNothing);
  });

  testWidgets('画像を選ぶと、画像を選ぶ手順が始まり、登録画面は開かない', (tester) async {
    await _pumpScreen(tester, screen: const MedicinesPage(), plan: null, medicines: []);

    await _openAddMethodDialog(tester, button: _addMedicineButton(ancestorType: MedicalAddFloatingActionButtonChild));
    await tester.tap(find.text(L.medicineImageImport));
    await tester.pumpAndSettle();

    expect(find.byType(ImagePickerDialog), findsOneWidget);
    expect(find.byType(MedicineFormPage), findsNothing);
  });

  testWidgets('選択肢を閉じると、何も始まらずにもう 1 回押せる', (tester) async {
    await _pumpScreen(
      tester,
      screen: const MedicationsPage(),
      plan: _plan(hours: [8], createdDateTime: _fixedNow),
      medicines: [],
    );

    await _openAddMethodDialog(tester, button: _addMedicineButton(ancestorType: MedicationPlaceholderTile));
    await tester.tap(find.text(L.close));
    await tester.pumpAndSettle();

    expect(find.byType(MedicineFormPage), findsNothing);
    expect(find.byType(ImagePickerDialog), findsNothing);
    await _openAddMethodDialog(tester, button: _addMedicineButton(ancestorType: MedicationPlaceholderTile));
  });

  testWidgets('カードのボタンは、選択肢を開いている間は押せず、閉じると押せる', (tester) async {
    await _pumpScreen(
      tester,
      screen: const MedicationsPage(),
      plan: _plan(hours: [8], createdDateTime: _fixedNow),
      medicines: [],
    );
    final button = _addMedicineButton(ancestorType: MedicationPlaceholderTile);

    await _openAddMethodDialog(tester, button: button);
    expect(tester.widget<ElevatedButton>(button).onPressed, isNull);
    // 画像の読み取りは始まっていないため、処理中の表示は出ない
    expect(find.byType(Indicator), findsNothing);

    await tester.tap(find.text(L.close));
    await tester.pumpAndSettle();
    expect(tester.widget<ElevatedButton>(button).onPressed, isNotNull);
  });

  for (final methodText in [L.medicineAddManually, L.medicineImageImport]) {
    testWidgets('選択肢を開いている間に元の画面が無くなった時は、$methodTextを選んでも何も始まらない', (tester) async {
      final isScreenVisible = ValueNotifier(true);
      addTearDown(isScreenVisible.dispose);
      await _pumpScreen(
        tester,
        screen: ValueListenableBuilder(
          valueListenable: isScreenVisible,
          builder: (context, value, _) => value ? const MedicinesPage() : const SizedBox.shrink(),
        ),
        plan: null,
        medicines: [],
      );
      await _openAddMethodDialog(tester, button: _addMedicineButton(ancestorType: MedicalAddFloatingActionButtonChild));

      isScreenVisible.value = false;
      await tester.pumpAndSettle();
      expect(find.byType(MedicinesPage), findsNothing);
      await tester.tap(find.text(methodText));
      await tester.pumpAndSettle();

      expect(find.text(methodText), findsNothing);
      expect(find.byType(MedicineFormPage), findsNothing);
      expect(find.byType(ImagePickerDialog), findsNothing);
    });
  }

  for (final (description, screen) in <(String, Widget)>[('服薬のタブ', const MedicationsPage()), ('お薬の一覧', const MedicinesPage())]) {
    testWidgets('$descriptionの画面の下のボタンは、画像の読み取り中は処理中の表示になって押せず、終わると押せる', (tester) async {
      await _pumpScreen(tester, screen: screen, plan: null, medicines: []);
      final button = _addMedicineButton(ancestorType: MedicalAddFloatingActionButtonChild);

      await _startImageImport(tester, button: button);
      _expectImporting(tester, buttons: button, count: 1);

      await tester.tap(find.text(L.cancel));
      await tester.pumpAndSettle();
      expect(tester.widget<ElevatedButton>(button).onPressed, isNotNull);
      expect(find.byType(Indicator), findsNothing);
    });
  }

  testWidgets('カードから画像の読み取りを始めると、すべてのカードのボタンが処理中の表示になって押せず、終わると押せる', (tester) async {
    await _pumpScreen(
      tester,
      screen: const MedicationsPage(),
      plan: _plan(hours: [8, 12], createdDateTime: _fixedNow),
      medicines: [],
    );
    final buttons = _addMedicineButton(ancestorType: MedicationPlaceholderTile);

    await _startImageImport(tester, button: buttons.first);
    _expectImporting(tester, buttons: buttons, count: 2);

    await tester.tap(find.text(L.cancel));
    await tester.pumpAndSettle();
    expect(tester.widgetList<ElevatedButton>(buttons).map((button) => button.onPressed), everyElement(isNotNull));
    expect(find.byType(Indicator), findsNothing);
  });

  testWidgets('カードから始めた画像の読み取り中に薬が登録されてカードが消えても、終わると画面の下のボタンを押せる', (tester) async {
    final activeMedicines = StreamController<List<Medicine>>();
    addTearDown(activeMedicines.close);
    final hasRegisteredMedicines = StreamController<bool>();
    addTearDown(hasRegisteredMedicines.close);
    activeMedicines.add([]);
    hasRegisteredMedicines.add(false);
    // 未加入の利用者では、カードが消えると一覧の先頭に広告が入り、カードの一覧の位置がずれる
    await _pumpScreen(
      tester,
      screen: const MedicationsPage(),
      plan: _plan(hours: [8], createdDateTime: _fixedNow),
      medicines: [],
      hasPremiumEntitlement: false,
      activeMedicines: activeMedicines.stream,
      hasRegisteredMedicines: hasRegisteredMedicines.stream,
    );
    await _startImageImport(tester, button: _addMedicineButton(ancestorType: MedicationPlaceholderTile));

    activeMedicines.add(_medicines(count: 1));
    hasRegisteredMedicines.add(true);
    await tester.pump();
    await tester.pump();
    // 広告の中身は iOS 以外では UnimplementedError になる
    expect(tester.takeException(), isA<UnimplementedError>());
    final button = _addMedicineButton(ancestorType: MedicalAddFloatingActionButtonChild);
    _expectImporting(tester, buttons: button, count: 1);

    await tester.tap(find.text(L.cancel));
    await tester.pumpAndSettle();
    expect(tester.widget<ElevatedButton>(button).onPressed, isNotNull);
  });

  testWidgets('プレミアムに未加入でも、未登録の時刻のカードが出ている間は広告を出さない', (tester) async {
    await _pumpScreen(
      tester,
      screen: const MedicationsPage(),
      plan: _plan(hours: [8], createdDateTime: _fixedNow),
      medicines: [],
      hasPremiumEntitlement: false,
    );

    expect(find.byType(MedicationPlaceholderTile), findsOneWidget);
    expect(find.byType(AdMob), findsNothing);
  });

  for (final (description, hasRegisteredMedicines, doseReceivers) in <(String, Stream<bool>?, Stream<List<DoseReceiver>>?)>[
    ('登録済みの薬があるか', Stream.fromFuture(Completer<bool>().future), null),
    ('服用者', null, Stream.fromFuture(Completer<List<DoseReceiver>>().future)),
  ]) {
    testWidgets('プレミアムに未加入でも、$descriptionの読み込みが終わるまでは広告を出さない', (tester) async {
      await _pumpScreen(
        tester,
        screen: const MedicationsPage(),
        plan: _plan(hours: [8], createdDateTime: _fixedNow),
        medicines: [],
        hasPremiumEntitlement: false,
        hasRegisteredMedicines: hasRegisteredMedicines,
        doseReceivers: doseReceivers,
      );

      expect(find.byType(MedicationsPageBody), findsOneWidget);
      expect(find.byType(AdMob), findsNothing);
    });
  }

  testWidgets('プレミアムに未加入で薬を登録した後は、広告を出す', (tester) async {
    await _pumpScreen(
      tester,
      screen: const MedicationsPage(),
      plan: _plan(hours: [8], createdDateTime: _fixedNow),
      medicines: _medicines(count: 1),
      hasPremiumEntitlement: false,
    );

    // 広告の中身は iOS 以外では UnimplementedError になる。ここで確かめるのは広告の部品が置かれていること
    expect(tester.takeException(), isA<UnimplementedError>());
    expect(find.byType(AdMob), findsOneWidget);
  });
}
