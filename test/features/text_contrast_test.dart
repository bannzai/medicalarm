import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:medicalarm/components/button/buttons.dart';
import 'package:medicalarm/components/calendar/day/tile.dart';
import 'package:medicalarm/components/calendar/weekly/badge.dart';
import 'package:medicalarm/entity/diary.dart';
import 'package:medicalarm/entity/dose_receiver.dart';
import 'package:medicalarm/entity/group.dart';
import 'package:medicalarm/entity/medication_frequency.dart';
import 'package:medicalarm/entity/medication_history.dart';
import 'package:medicalarm/entity/medicine.dart';
import 'package:medicalarm/features/calendar/components/day_detail_sheet.dart';
import 'package:medicalarm/features/diary_post/page.dart';
import 'package:medicalarm/features/group/group_icon.dart';
import 'package:medicalarm/features/group_list/page.dart';
import 'package:medicalarm/features/home/page.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/features/medications/components/card_layout.dart';
import 'package:medicalarm/features/medications_histories/page.dart';
import 'package:medicalarm/features/medicine_form/page.dart';
import 'package:medicalarm/features/medicines/page.dart';
import 'package:medicalarm/features/onboarding/components/layout.dart';
import 'package:medicalarm/features/onboarding/components/plan_result_step.dart';
import 'package:medicalarm/features/onboarding/page.dart';
import 'package:medicalarm/features/onboarding/steps.dart';
import 'package:medicalarm/features/resolver/database.dart';
import 'package:medicalarm/main.dart';
import 'package:medicalarm/provider/app_user.dart';
import 'package:medicalarm/provider/diary.dart';
import 'package:medicalarm/provider/medication_history.dart';
import 'package:medicalarm/provider/medicine.dart';
import 'package:medicalarm/provider/user_groups.dart';
import 'package:medicalarm/style/button.dart';
import 'package:medicalarm/style/color.dart';
import 'package:medicalarm/utils/date_time/date_time_ext.dart';
import 'package:medicalarm/utils/date_time/weekday.dart';
import 'package:medicalarm/utils/purchase/purchase.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import '../support/contrast.dart';

/// WCAG 2.1 AA の通常の文字の下限。https://www.w3.org/TR/WCAG21/#contrast-minimum
const _minimumTextContrastRatio = 4.5;

/// WCAG 2.1 AA の文字以外 (押せるアイコン) の下限。https://www.w3.org/TR/WCAG21/#non-text-contrast
const _minimumIconContrastRatio = 3.0;

/// 画面を開いている利用者の ID。
const _userID = 'test-user';

/// 08:00 に飲む予定。
const _schedule = MedicationSchedule(
  id: 'schedule-1',
  hour: 8,
  minute: 0,
  quantityMemo: '',
  notificationSetting: MedicineScheduleNotificationSetting(isReminderEnabled: true, isFollowupEnabled: false, useCriticalAlert: false),
  focusConnectSetting: null,
);

/// [_schedule] に毎日飲む薬。
final _medicine = Medicine(
  id: 'medicine-1',
  userID: _userID,
  name: 'テスト薬',
  frequency: const MedicationFrequency.daily(),
  schedules: const [_schedule],
  doseReceiver: const DoseReceiver(id: 'firstUser', userID: _userID, name: '自分'),
  memo: '',
  memoImageURL: '',
  minimumDoseIntervalHours: null,
  beganDateTime: DateTime(2026, 1, 1),
);

/// アプリと同じテーマで [home] を描く。provider は Firestore に接続しない値に差し替える。
Future<void> _pump(WidgetTester tester, {required Widget home}) async {
  // フォームの全体が 1 画面に収まる高さにする
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        userDatabaseProvider.overrideWith((ref) => UserDatabase(userID: _userID)),
        currentGroupDatabaseProvider.overrideWith((ref) => GroupDatabase(groupID: 'test-group')),
        appUserIDProvider.overrideWith((ref) => _userID),
        userGroupsProvider.overrideWith((ref) => Stream.value([])),
        activeMedicinesProvider.overrideWith((ref) => Stream.value([_medicine])),
        customerInfoProvider.overrideWith((ref) => const Stream<CustomerInfo>.empty()),
        diariesForDateTimeRangeProvider.overrideWith((ref, dateTimeRange) => Stream.value(<Diary>[])),
        medicationHistoriesByDateProvider.overrideWith((ref, date) => Stream.value(<MedicationHistory>[])),
      ],
      child: MaterialApp(theme: appThemeData(), home: home),
    ),
  );
  await tester.pumpAndSettle();
}

/// [finder] の文字の、描いた色と背景の色の比が [_minimumTextContrastRatio] 以上であることを確かめる。
void _expectReadableText(WidgetTester tester, Finder finder) {
  expect(paintedContrastRatio(tester, finder: finder), greaterThanOrEqualTo(_minimumTextContrastRatio), reason: '$finder');
}

/// [finder] の押せるアイコンの、描いた色と背景の色の比が [_minimumIconContrastRatio] 以上であることを確かめる。
void _expectVisibleIcon(WidgetTester tester, Finder finder) {
  expect(paintedContrastRatio(tester, finder: finder), greaterThanOrEqualTo(_minimumIconContrastRatio), reason: '$finder');
}

// #695: 明るい背景に AppColors.primary (#EE817B) の文字を載せるとコントラスト比が 2.27〜2.60:1 になり読みにくい。
// 文字の色と背景の色は、定数ではなく実際に描いた widget から取り、色の指定がどこで変わっても検出できるようにする。
void main() {
  testWidgets('下のタブの選択中の文字とアイコン', (tester) async {
    final tabController = TabController(length: 4, vsync: tester);
    addTearDown(tabController.dispose);
    await _pump(
      tester,
      // HomePage と同じ背景の上に置く
      home: Scaffold(
        backgroundColor: AppColors.background,
        body: HomePageTabBar(tabController: tabController),
      ),
    );

    _expectReadableText(tester, find.text(L.medication));
    _expectReadableText(tester, find.byIcon(Icons.timer_outlined));
  });

  for (final (name, background) in [
    ('白', Colors.white),
    ('AppColors.background', AppColors.background),
    ('AppColors.formBackground', AppColors.formBackground),
  ]) {
    testWidgets('文字だけのボタン・枠線のボタン・白いカプセルのボタン (背景は $name)', (tester) async {
      await _pump(
        tester,
        home: Scaffold(
          backgroundColor: background,
          body: Column(
            children: [
              TextButton(onPressed: () {}, child: const Text('文字だけ')),
              OutlinedButton(onPressed: () {}, child: const Text('枠線')),
              TextButton.icon(onPressed: () {}, style: capsuleTextButtonStyle, icon: const Icon(Icons.image), label: const Text('カプセル')),
            ],
          ),
        ),
      );

      _expectReadableText(tester, find.text('文字だけ'));
      _expectReadableText(tester, find.text('枠線'));
      _expectReadableText(tester, find.text('カプセル'));
      _expectVisibleIcon(tester, find.byIcon(Icons.image));
    });
  }

  testWidgets('服薬のタブのカードの時刻', (tester) async {
    await _pump(
      tester,
      home: const Scaffold(
        body: MedicationCardLayout(time: '08:00', child: SizedBox.shrink()),
      ),
    );

    _expectReadableText(tester, find.text('08:00'));
  });

  testWidgets('お薬一覧のカードの薬の名前', (tester) async {
    await _pump(
      tester,
      home: Scaffold(
        body: ListView(children: [MedicinesPageSection(medicine: _medicine)]),
      ),
    );

    _expectReadableText(tester, find.text(_medicine.name));
  });

  testWidgets('履歴のカードの薬の名前・予定の時刻・記録の時刻', (tester) async {
    await _pump(
      tester,
      home: Scaffold(
        body: MedicationHistoryTile(
          history: MedicationHistory(
            id: 'history-1',
            userID: _userID,
            recordedByUserID: _userID,
            medicine: _medicine,
            actionKind: MedicationHistoryActionKind.take,
            action: MedicationHistoryAction.take(medicationSchedule: _schedule, scheduledRecordedDate: DateTime(2026, 1, 15)),
            memo: '',
            recordedDateTime: DateTime(2026, 1, 15, 8, 5),
            scheduledRecordedDate: DateTime(2026, 1, 15),
            ttlExpiresDateTime: DateTime(2027, 1, 15),
          ),
        ),
      ),
    );

    _expectReadableText(tester, find.text(_medicine.name));
    _expectReadableText(tester, find.textContaining('08:00'));
    _expectReadableText(tester, find.textContaining('08:05'));
  });

  testWidgets('カレンダーの日の詳細のシートの日付・見出し・「日記を書く」', (tester) async {
    final date = today();
    await _pump(tester, home: CalendarDayDetailSheet(date: date));

    _expectReadableText(tester, find.text(DateFormat(DateFormat.YEAR_MONTH_DAY).format(date)));
    _expectReadableText(tester, find.text(L.diary));
    _expectReadableText(tester, find.text(L.medicationHistory));
    _expectReadableText(tester, find.text(L.writeDiary));
  });

  testWidgets('日記の入力の画面の日付と「保存」', (tester) async {
    await _pump(tester, home: DiaryPostPage(diaryDate: DateTime(2026, 1, 15), diary: null));

    _expectReadableText(tester, find.text(DateFormat(DateFormat.YEAR_MONTH_DAY).format(DateTime(2026, 1, 15))));
    _expectReadableText(tester, find.descendant(of: find.byType(AlertButton), matching: find.text(L.save)));
  });

  testWidgets('薬の登録のフォームの上部のバーの見出しとアイコン', (tester) async {
    await _pump(tester, home: MedicineFormPage(medicine: _medicine));

    _expectReadableText(tester, find.descendant(of: find.byType(AppBar), matching: find.text(L.medicineRegistration)));
    _expectVisibleIcon(tester, find.descendant(of: find.byType(AppBar), matching: find.byIcon(Icons.delete)));
  });

  testWidgets('初回の案内の画面の見出し', (tester) async {
    await _pump(
      tester,
      // OnboardingPage と同じ背景の上に置く
      home: const Scaffold(
        backgroundColor: AppColors.background,
        body: OnboardingStepLayout(title: '見出し', subtitle: null, bottom: null, child: SizedBox.shrink()),
      ),
    );

    _expectReadableText(tester, find.text('見出し'));
  });

  testWidgets('初回の案内の質問の画面の戻るボタンと選択肢の矢印', (tester) async {
    await _pump(tester, home: OnboardingPage(isShortForm: true, onPlanStartPressed: ({required dailyDoseCount}) {}));
    await tester.tap(find.text(L.onboardingStart));
    await tester.pumpAndSettle();

    _expectVisibleIcon(tester, find.byIcon(Icons.arrow_back));
    _expectVisibleIcon(tester, find.byIcon(Icons.chevron_right).first);
  });

  testWidgets('初回の案内の結果の画面の、薄いピンクの面に載るプレミアムの見出し', (tester) async {
    await _pump(
      tester,
      home: Scaffold(
        backgroundColor: AppColors.background,
        body: OnboardingPlanResultStep(
          careTarget: OnboardingCareTarget.selfAndFamily,
          dailyDoseCount: OnboardingDailyDoseCount.threeOrMore,
          medicineCount: OnboardingMedicineCount.sixOrMore,
          goal: null,
          onPlanStartPressed: () {},
        ),
      ),
    );

    _expectReadableText(tester, find.text(L.onboardingPremiumRecommendedTitle));
  });

  testWidgets('グループの一覧の、薄いピンクの面に載る札と行の先頭のアイコン', (tester) async {
    await _pump(
      tester,
      home: const Scaffold(
        body: GroupListTile(
          group: Group(id: 'group-1', memberUserIDs: [_userID], name: '家族', ownerUserID: _userID),
          isDefault: true,
        ),
      ),
    );

    _expectReadableText(tester, find.text(L.defaultGroupBadge));
    _expectVisibleIcon(tester, find.byIcon(groupIconData('home')));
  });

  for (final weekday in [Weekday.Saturday, Weekday.Sunday]) {
    testWidgets('カレンダーの ${weekday.name} の曜日の文字と日付の数字', (tester) async {
      await _pump(
        tester,
        // カレンダーと同じ白い背景の上に置く
        home: Scaffold(
          backgroundColor: Colors.white,
          body: Column(
            children: [
              WeekdayBadge(weekday: weekday),
              Row(
                children: [CalendarDayTile(date: DateTime(2026, 1, 17), weekday: weekday, diary: null, onTap: (_) {}, selected: false)],
              ),
            ],
          ),
        ),
      );

      _expectReadableText(tester, find.text(weekday.weekdayShortString()));
      _expectReadableText(tester, find.text('17'));
    });
  }

  testWidgets('入力中の欄の上に浮くラベル', (tester) async {
    await _pump(
      tester,
      home: const Scaffold(
        body: TextField(autofocus: true, decoration: InputDecoration(labelText: 'ラベル')),
      ),
    );

    _expectReadableText(tester, find.text('ラベル'));
  });

  testWidgets('日付を選ぶダイアログの、選んでいない今日の日付', (tester) async {
    await _pump(
      tester,
      home: DatePickerDialog(
        initialDate: DateTime(2026, 1, 10),
        firstDate: DateTime(2026, 1, 1),
        lastDate: DateTime(2026, 1, 31),
        currentDate: DateTime(2026, 1, 15),
      ),
    );

    _expectReadableText(tester, find.text('15'));
  });
}
