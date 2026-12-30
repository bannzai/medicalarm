import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:medicalarm/entity/medicine.dart';
import 'package:medicalarm/entity/onboarding_medication_plan.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/features/medications/components/placeholder_cards.dart';
import 'package:medicalarm/features/medicine_form/page.dart';
import 'package:medicalarm/features/onboarding/components/medication_registration_page.dart';
import 'package:medicalarm/features/resolver/database.dart';
import 'package:medicalarm/provider/app_user.dart';
import 'package:medicalarm/utils/purchase/purchase.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

/// 未登録のカードと登録誘導の表示に使う保存済みプラン。
OnboardingMedicationPlan _plan() => OnboardingMedicationPlan(
      userID: 'test-user',
      groupID: 'test-group',
      doseReceiverID: 'firstUser',
      createdDateTime: DateTime(2026, 9, 8),
      schedules: [
        for (final hour in [8, 12, 19])
          MedicationSchedule(
            id: 'test-$hour',
            hour: hour,
            minute: 0,
            quantityMemo: '',
            notificationSetting: const MedicineScheduleNotificationSetting(
              isReminderEnabled: true,
              isFollowupEnabled: false,
              useCriticalAlert: false,
            ),
            focusConnectSetting: null,
          ),
      ],
    );

/// 登録誘導の画面を [schedules] の時刻・[size] の画面・[textScale] 倍の文字で開く。
Future<void> _pumpRegistrationPage(
  WidgetTester tester, {
  required List<MedicationSchedule> schedules,
  required Size size,
  required double textScale,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    // 時刻の組を変えて開き直した時に、前の画面の状態を引き継がせない
    key: UniqueKey(),
    overrides: [customerInfoProvider.overrideWith((ref) => const Stream<CustomerInfo>.empty())],
    child: MaterialApp(
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)), child: child!),
      home: OnboardingMedicationRegistrationPage(schedules: schedules),
    ),
  ));
  await tester.pumpAndSettle();
}

/// 画面に出ている例のカードの文字を、上のカードから順に返す。
List<String?> _exampleCardTexts(WidgetTester tester) => tester
    .widgetList<Text>(find.descendant(of: find.byType(OnboardingMedicationExampleCard), matching: find.byType(Text)))
    .map((text) => text.data)
    .toList();

/// UI の飲み方の例・後回し導線・未登録と実薬の区別を検証する。
void main() {
  testWidgets('登録誘導は狭い画面と大きな文字でも例のカードと登録・後回しボタンを表示できる', (tester) async {
    await _pumpRegistrationPage(tester, schedules: _plan().schedules, size: const Size(320, 568), textScale: 2);
    expect(find.text(L.addMedicine).hitTestable(), findsOneWidget);
    expect(find.text(L.onboardingMedicationLater).hitTestable(), findsOneWidget);
    for (final dosage in [
      L.onboardingMedicationExampleChildDosage,
      L.onboardingMedicationExampleSelfDosage,
      L.onboardingMedicationExampleParentDosage,
    ]) {
      await tester.ensureVisible(find.text(dosage));
      await tester.pumpAndSettle();
      expect(find.text(dosage).hitTestable(), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('登録誘導は誰が・何時に・1日に何回・どれだけ飲むかの例をカードで並べ、例だと伝える', (tester) async {
    await _pumpRegistrationPage(tester, schedules: _plan().schedules, size: const Size(390, 844), textScale: 1);
    expect(find.text('登録できる飲み方の例です'), findsOneWidget);
    expect(find.byType(OnboardingMedicationExampleCard), findsNWidgets(3));
    expect(_exampleCardTexts(tester), [
      ...['子供', '8:00', '19:00', '1日2回、1回に1錠'],
      ...['自分', '20:00', '1日1回、1回に3錠'],
      ...['親', '8:00', '12:00', '19:00', '1日3回、1回に粉薬1包'],
    ]);
  });

  testWidgets('登録誘導は回答から作った時刻とその案内文を出さず、時刻の組が変わっても同じ例を出す', (tester) async {
    await _pumpRegistrationPage(tester, schedules: _plan().schedules.take(2).toList(), size: const Size(390, 844), textScale: 1);
    expect(find.text(L.onboardingMedicationPlaceholderBody), findsNothing);
    expect(find.text('08:00'), findsNothing);
    expect(find.text('12:00'), findsOneWidget, reason: '例のカード (親) の 12:00 だけが出る');
    final exampleCardTexts = _exampleCardTexts(tester);

    await _pumpRegistrationPage(tester, schedules: _plan().schedules.skip(2).toList(), size: const Size(390, 844), textScale: 1);
    expect(_exampleCardTexts(tester), exampleCardTexts);
  });

  testWidgets('例のカードを押しても登録フォームは開かず画面も閉じない', (tester) async {
    await _pumpRegistrationPage(tester, schedules: _plan().schedules, size: const Size(390, 844), textScale: 1);
    await tester.tap(find.byType(OnboardingMedicationExampleCard).first);
    await tester.pumpAndSettle();
    expect(find.byType(MedicineFormPage), findsNothing);
    expect(find.byType(OnboardingMedicationRegistrationPage), findsOneWidget);
  });

  // 高さに余りのある大きい端末 (iPhone 17 Pro Max・iPad Pro 13 インチ) の論理サイズ
  for (final size in const [Size(440, 956), Size(1032, 1376)]) {
    testWidgets('登録誘導は大きい画面 ($size) でも見出しを上端から始め、例のカードのすぐ下に登録ボタンを置く', (tester) async {
      await _pumpRegistrationPage(tester, schedules: _plan().schedules, size: size, textScale: 1);
      // オンボーディングのほかの画面と同じ、本文の上の余白 24 の位置
      expect(tester.getTopLeft(find.text(L.onboardingMedicationRegistrationTitle)).dy, 24);
      expect(
        tester.getTopLeft(find.byIcon(Icons.medication_outlined)).dy - tester.getBottomLeft(find.byType(OnboardingMedicationExampleCard).last).dy,
        // カード同士の間隔 16 と画面の余白 24 を足した程度までを、大きな空きに当たらない距離とする (ボタンの内側の余白を含む)
        inInclusiveRange(0, 56),
      );
    });
  }

  testWidgets('あとでを選ぶと登録フォームを開かず元の画面へ進む', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [customerInfoProvider.overrideWith((ref) => const Stream<CustomerInfo>.empty())],
      child: MaterialApp(
        home: Scaffold(body: Builder(builder: (context) {
          return TextButton(
            onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(
              builder: (context) => OnboardingMedicationRegistrationPage(schedules: _plan().schedules),
            )),
            child: const Text('登録案内を開く'),
          );
        })),
      ),
    ));
    await tester.tap(find.text('登録案内を開く'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(L.onboardingMedicationLater));
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingMedicationRegistrationPage), findsNothing);
    expect(find.text('登録案内を開く'), findsOneWidget);
  });

  testWidgets('課金情報が未取得でも無料上限内の時刻を引き継いで登録フォームを開ける', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        customerInfoProvider.overrideWith((ref) => const Stream<CustomerInfo>.empty()),
        userDatabaseProvider.overrideWith((ref) => UserDatabase(userID: 'test-user')),
        currentGroupDatabaseProvider.overrideWith((ref) => GroupDatabase(groupID: 'test-group')),
        appUserIDProvider.overrideWith((ref) => 'test-user'),
      ],
      child: MaterialApp(home: Scaffold(body: Builder(builder: (context) {
        return TextButton(
          onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(
            builder: (context) => OnboardingMedicationRegistrationPage(schedules: _plan().schedules),
          )),
          child: const Text('登録案内を開く'),
        );
      }))),
    ));
    await tester.tap(find.text('登録案内を開く'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(L.addMedicine));
    await tester.pumpAndSettle();
    expect(tester.widget<MedicineFormPage>(find.byType(MedicineFormPage)).initialSchedules.map((schedule) => schedule.hour), [8, 12]);
    expect(find.text('08:00'), findsWidgets);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingMedicationRegistrationPage), findsNothing);
    expect(find.text('登録案内を開く'), findsOneWidget);
  });

  testWidgets('仮カードは時刻と服用者と登録案内を表示し服薬チェック欄を持たない', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final isImporting = ValueNotifier(false);
    addTearDown(isImporting.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [customerInfoProvider.overrideWith((ref) => const Stream<CustomerInfo>.empty())],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)), child: child!),
        home: Scaffold(
            body: SingleChildScrollView(
                child: MedicationPlaceholderTile(
          plan: _plan(),
          schedule: _plan().schedules.first,
          doseReceiverName: '自分',
          isImporting: isImporting,
          onAddMedicine: ({required initialSchedules}) async {},
        ))),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('08:00'), findsOneWidget);
    expect(find.text('自分'), findsOneWidget);
    expect(find.text(L.onboardingMedicationPlaceholderTitle), findsOneWidget);
    expect(find.text(L.onboardingMedicationPlaceholderDelete), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
