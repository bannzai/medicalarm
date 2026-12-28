import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:medicalarm/entity/dose_receiver.dart';
import 'package:medicalarm/entity/medication_frequency.dart';
import 'package:medicalarm/entity/medicine.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/features/medicine_form/components/begin/tile.dart';
import 'package:medicalarm/features/medicine_form/components/interval/tile.dart';
import 'package:medicalarm/features/medicine_form/components/medication_frequency/tile.dart';
import 'package:medicalarm/features/medicine_form/components/name_text_field.dart';
import 'package:medicalarm/features/medicine_form/components/schedule/delete_button.dart';
import 'package:medicalarm/features/medicine_form/components/schedule/notification_setting_button.dart';
import 'package:medicalarm/features/medicine_form/components/schedule/section.dart';
import 'package:medicalarm/features/medicine_form/page.dart';
import 'package:medicalarm/features/resolver/database.dart';
import 'package:medicalarm/l10n/app_localizations.dart';
import 'package:medicalarm/main.dart';
import 'package:medicalarm/provider/app_user.dart';
import 'package:medicalarm/provider/medicine.dart';
import 'package:medicalarm/style/color.dart';
import 'package:medicalarm/utils/local_notification/client.dart';
import 'package:medicalarm/utils/purchase/purchase.dart';

import '../../support/customer_info.dart';

/// ローカル通知プラグインに触れないテスト用の RegisterReminderLocalNotification。
class _FakeRegisterReminderLocalNotification extends RegisterReminderLocalNotification {
  _FakeRegisterReminderLocalNotification(super.ref);

  @override
  Future<void> call() async {}
}

/// 削除を求められた薬の ID を記録するだけのテスト用 MedicineDelete。
class _FakeMedicineDelete extends MedicineDelete {
  _FakeMedicineDelete() : super(database: GroupDatabase(groupID: 'test-group'));

  /// 最後に call へ渡された薬の ID。削除されていなければ null。
  String? deletedMedicineID;

  @override
  Future<void> call({required String medicineID}) async {
    deletedMedicineID = medicineID;
  }
}

/// 画面の幅。iPhone 13 / 14 に合わせた
const _screenWidth = 390.0;

/// ステータスバーの高さ。iPhone 13 / 14 に合わせた
const _statusBarHeight = 47.0;

/// [count] 件の服用スケジュール。
List<MedicationSchedule> _schedules({required int count}) {
  return [
    for (var index = 0; index < count; index++)
      MedicationSchedule(
        id: 'schedule-$index',
        hour: 8 + index,
        minute: 0,
        quantityMemo: '',
        notificationSetting: const MedicineScheduleNotificationSetting(isReminderEnabled: true, isFollowupEnabled: false, useCriticalAlert: false),
        focusConnectSetting: null,
      ),
  ];
}

/// 登録済みの薬。
Medicine _medicine({required String name, required List<MedicationSchedule> schedules}) {
  return Medicine(
    id: 'medicine-1',
    userID: 'test-user',
    name: name,
    frequency: const MedicationFrequency.daily(),
    schedules: schedules,
    doseReceiver: const DoseReceiver(id: 'firstUser', userID: 'test-user', name: '自分'),
    memo: '',
    memoImageURL: '',
    minimumDoseIntervalHours: null,
    beganDateTime: DateTime(2026, 1, 1),
  );
}

/// 薬の登録のフォームをシートで開く。[medicine] が null の時は新しい登録になる。
Future<_FakeMedicineDelete> _openMedicineForm(
  WidgetTester tester, {
  required Medicine? medicine,
  List<MedicationSchedule> initialSchedules = const [],
  // iPhone 13 / 14 の高さ。スクロールの要否に関係しないテストでも利用者の画面と同じ大きさで描く
  double height = 844,
  // 端末の文字サイズの既定 (拡大なし)
  double textScaleFactor = 1.0,
}) async {
  tester.platformDispatcher.textScaleFactorTestValue = textScaleFactor;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  tester.view.physicalSize = Size(_screenWidth, height);
  tester.view.devicePixelRatio = 1.0;
  tester.view.padding = const FakeViewPadding(top: _statusBarHeight, bottom: 34);
  tester.view.viewPadding = const FakeViewPadding(top: _statusBarHeight, bottom: 34);
  addTearDown(tester.view.reset);

  final medicineDelete = _FakeMedicineDelete();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        userDatabaseProvider.overrideWith((ref) => UserDatabase(userID: 'test-user')),
        currentGroupDatabaseProvider.overrideWith((ref) => GroupDatabase(groupID: 'test-group')),
        appUserIDProvider.overrideWith((ref) => 'test-user'),
        activeMedicinesProvider.overrideWith((ref) => Stream.value([if (medicine != null) medicine])),
        customerInfoProvider.overrideWith((ref) => Stream.value(freeCustomerInfo())),
        medicineDeleteProvider.overrideWith((ref) => medicineDelete),
        registerReminderLocalNotificationProvider.overrideWith((ref) => _FakeRegisterReminderLocalNotification(ref)),
      ],
      child: MaterialApp(
        // 文字の大きさと背景の色を実際のアプリと同じ条件で確かめる
        theme: appThemeData(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showMedicineForm(context, medicine, initialSchedules: initialSchedules),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return medicineDelete;
}

/// 赤 (TextColor.danger) で表示されている文の一覧。
List<String?> _dangerTexts(WidgetTester tester) {
  return tester.widgetList<Text>(find.byType(Text)).where((text) => text.style?.color == TextColor.danger).map((text) => text.data).toList();
}

/// 保存のボタン。
Finder _saveButton() => find.ancestor(of: find.text(L.save), matching: find.bySubtype<ElevatedButton>());

/// 保存のボタンが押せるか。
bool _isSaveEnabled(WidgetTester tester) => tester.widget<ElevatedButton>(_saveButton()).enabled;

/// [text] を描く文字の大きさ。
double? _renderedFontSize(WidgetTester tester, {required String text}) {
  return tester.widget<RichText>(find.descendant(of: find.text(text), matching: find.byType(RichText))).text.style?.fontSize;
}

/// 画面の横の中央・上端から [y] の点に最も手前で塗られている Material の色。
Color? _materialColorAt(WidgetTester tester, {required double y}) {
  return tester
      .widgetList<Material>(find.byType(Material))
      .where(
        (material) => material.type != MaterialType.transparency && tester.getRect(find.byWidget(material)).contains(Offset(_screenWidth / 2, y)),
      )
      .last
      .color;
}

// 薬の登録のフォームの、未入力・上限の案内と、見た目のそろえ方を検証する。
// https://github.com/bannzai/medicalarm/issues/694
void main() {
  group('未入力の案内', () {
    testWidgets('名前だけが空の時は、名前の欄のすぐ下にだけ赤い文が出る', (tester) async {
      await _openMedicineForm(tester, medicine: null, initialSchedules: _schedules(count: 1));

      expect(_dangerTexts(tester), ['薬の名前を入力してください']);
      expect(find.descendant(of: find.byType(MedicineFormNameTextField), matching: find.text('薬の名前を入力してください')), findsOneWidget);
      expect(find.text('名前と服用スケジュールを入力してください'), findsNothing);
      expect(find.text(L.medicationScheduleExample), findsNothing);
      expect(_isSaveEnabled(tester), isFalse);
    });

    testWidgets('服用スケジュールだけが 0 行の時は、服用スケジュールの区画にだけ赤い文と例が出る', (tester) async {
      await _openMedicineForm(
        tester,
        medicine: _medicine(name: 'テスト薬', schedules: const []),
      );

      expect(_dangerTexts(tester), ['服用スケジュールを1つ以上追加してください']);
      final section = find.byType(MedicineScheduleSection);
      expect(find.descendant(of: section, matching: find.text('服用スケジュールを1つ以上追加してください')), findsOneWidget);
      expect(find.descendant(of: section, matching: find.text(L.medicationScheduleExample)), findsOneWidget);
      expect(_isSaveEnabled(tester), isFalse);
    });

    testWidgets('どちらも空の新しい登録では、それぞれの欄に赤い文と入力の例が出る', (tester) async {
      await _openMedicineForm(tester, medicine: null);

      expect(_dangerTexts(tester), ['薬の名前を入力してください', '服用スケジュールを1つ以上追加してください']);
      expect(find.text(L.medicineNameExample), findsOneWidget);
      expect(find.text(L.medicationScheduleExample), findsOneWidget);
    });

    testWidgets('両方が入っている時は赤い文が無く、保存のボタンが押せる', (tester) async {
      await _openMedicineForm(
        tester,
        medicine: _medicine(name: 'テスト薬', schedules: _schedules(count: 1)),
      );

      expect(_dangerTexts(tester), isEmpty);
      expect(_isSaveEnabled(tester), isTrue);
    });

    testWidgets('名前を入力すると赤い文が消え、消すとまた出る', (tester) async {
      await _openMedicineForm(tester, medicine: null, initialSchedules: _schedules(count: 1));
      final nameField = find.descendant(of: find.byType(MedicineFormNameTextField), matching: find.byType(TextFormField));

      await tester.enterText(nameField, 'テスト薬');
      await tester.pumpAndSettle();
      expect(_dangerTexts(tester), isEmpty);
      expect(_isSaveEnabled(tester), isTrue);

      await tester.enterText(nameField, '');
      await tester.pumpAndSettle();
      expect(_dangerTexts(tester), ['薬の名前を入力してください']);
      expect(_isSaveEnabled(tester), isFalse);
    });
  });

  testWidgets('服用スケジュールが上限に達した時の案内は赤ではなく補足の色で出る', (tester) async {
    await _openMedicineForm(
      tester,
      medicine: _medicine(name: 'テスト薬', schedules: _schedules(count: 2)),
    );

    expect(tester.widget<Text>(find.text(L.medicationScheduleLimit(2))).style?.color, TextColor.gray);
    expect(_dangerTexts(tester), isEmpty);
  });

  testWidgets('一番下までスクロールすると、服用スケジュールを追加のボタンは固定の領域に隠れない', (tester) async {
    // 服用スケジュールの区画より下までスクロールが要る、背の低い画面 (iPhone SE) で確かめる
    await _openMedicineForm(tester, medicine: null, height: 667);
    final scrollView = find.descendant(of: find.byType(MedicineFormPage), matching: find.byType(SingleChildScrollView)).first;
    final position = tester.state<ScrollableState>(find.descendant(of: scrollView, matching: find.byType(Scrollable)).first).position;
    expect(position.maxScrollExtent, greaterThan(0));

    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();

    // 保存のボタンの上の余白 12 も固定の領域に含まれる
    expect(
      tester.getBottomLeft(find.ancestor(of: find.text(L.addMedicationSchedule), matching: find.bySubtype<TextButton>())).dy,
      lessThan(tester.getTopLeft(_saveButton()).dy - 12),
    );
    // 末尾のメモの欄も固定の領域の上端より上で終わる
    expect(tester.getBottomLeft(scrollView).dy, lessThanOrEqualTo(tester.getTopLeft(_saveButton()).dy - 12));
  });

  testWidgets('文字を最大まで拡大しても、名前の欄のラベルは見出しの帯に隠れない', (tester) async {
    // iOS のアクセシビリティの最大の文字サイズの倍率
    await _openMedicineForm(tester, medicine: null, textScaleFactor: 3.12);

    expect(tester.getTopLeft(find.text(L.medicineName)).dy, greaterThanOrEqualTo(tester.getBottomLeft(find.byType(AppBar)).dy));
  });

  testWidgets('服用スケジュールの行の 2 つのアイコンのボタンに tooltip がある', (tester) async {
    await _openMedicineForm(
      tester,
      medicine: _medicine(name: 'テスト薬', schedules: _schedules(count: 1)),
    );

    expect(find.descendant(of: find.byType(MedicineScheduleNotificationSettingButton), matching: find.byTooltip('通知設定')), findsOneWidget);
    expect(find.descendant(of: find.byType(MedicineScheduleNotificationSettingButton), matching: find.byIcon(Icons.notifications)), findsOneWidget);
    expect(find.descendant(of: find.byType(MedicineScheduleDeleteButton), matching: find.byTooltip('服用スケジュールを削除')), findsOneWidget);
  });

  testWidgets('編集では見出しの右の「薬を削除」の文字のボタンで薬を削除できる', (tester) async {
    final medicineDelete = await _openMedicineForm(
      tester,
      medicine: _medicine(name: 'テスト薬', schedules: _schedules(count: 1)),
    );
    final deleteButton = find.descendant(of: find.byType(AppBar), matching: find.widgetWithText(TextButton, '薬を削除'));
    expect(deleteButton, findsOneWidget);
    expect(find.descendant(of: find.byType(AppBar), matching: find.byIcon(Icons.delete)), findsNothing);

    await tester.tap(deleteButton);
    await tester.pumpAndSettle();

    expect(medicineDelete.deletedMedicineID, 'medicine-1');
    expect(find.byType(MedicineFormPage), findsNothing);
  });

  // 「薬を削除」の訳が長いフランス語で確かめる。1 行のままだと、見出しが読めない大きさまで縮む
  testWidgets('「薬を削除」の訳が長い言語でも、ボタンは折り返して見出しの幅が残る', (tester) async {
    L = lookupAppLocalizations(const Locale('fr'));
    addTearDown(() => L = lookupAppLocalizations(const Locale('ja')));
    await _openMedicineForm(
      tester,
      medicine: _medicine(name: 'テスト薬', schedules: _schedules(count: 1)),
    );

    expect(tester.takeException(), isNull);
    // 文字の上限 120 と左右の余白 12 ずつ
    expect(tester.getSize(find.widgetWithText(TextButton, L.deleteMedicine)).width, lessThanOrEqualTo(144));
    expect(tester.getRect(find.text(L.deleteMedicine)).height, lessThanOrEqualTo(kToolbarHeight));
    // 画面の幅 390 から、戻るボタン 56・削除のボタン 144・見出しの左右の余白 32 を引いた幅
    expect(tester.getSize(find.ancestor(of: find.text(L.medicineRegistration), matching: find.byType(FittedBox))).width, greaterThanOrEqualTo(150));
  });

  // 1 つの単語が最も長いウェールズ語で確かめる。行数を限ると、入らない文字が何の印も無く消える
  testWidgets('1 つの単語が長い言語で文字を最大まで拡大しても、「薬を削除」の文字は消えずに枠に収まる', (tester) async {
    L = lookupAppLocalizations(const Locale('cy'));
    addTearDown(() => L = lookupAppLocalizations(const Locale('ja')));
    await _openMedicineForm(
      tester,
      medicine: _medicine(name: 'テスト薬', schedules: _schedules(count: 1)),
      textScaleFactor: 3.12,
    );

    expect(tester.takeException(), isNull);
    final label = find.text(L.deleteMedicine);
    expect(tester.renderObject<RenderParagraph>(find.descendant(of: label, matching: find.byType(RichText))).didExceedMaxLines, isFalse);
    expect(tester.getRect(label).width, lessThanOrEqualTo(120.5));
    expect(tester.getRect(label).height, lessThanOrEqualTo(kToolbarHeight + 0.5));
  });

  testWidgets('新しい登録では消す薬が無いため「薬を削除」を出さない', (tester) async {
    await _openMedicineForm(tester, medicine: null);

    expect(find.text('薬の登録'), findsOneWidget);
    expect(find.text('薬を削除'), findsNothing);
  });

  testWidgets('服用の頻度・服用開始日・服用の間隔の値は、右端・文字の大きさ・矢印との間隔・縦の中央がそろう', (tester) async {
    await _openMedicineForm(
      tester,
      medicine: _medicine(name: 'テスト薬', schedules: _schedules(count: 1)),
    );

    final rows = [
      (tile: find.byType(MedicationFrequencyTile), value: const MedicationFrequency.daily().displayName),
      (tile: find.byType(MedicationBeginTile), value: '2026/01/01'),
      (tile: find.byType(MedicationIntervalTile), value: L.minimumDoseIntervalNone),
    ];
    final right = tester.getTopRight(find.text(rows.first.value)).dx;
    final fontSize = _renderedFontSize(tester, text: rows.first.value);
    for (final row in rows) {
      final valueRect = tester.getRect(find.text(row.value));
      final chevronRect = tester.getRect(find.descendant(of: row.tile, matching: find.byIcon(Icons.chevron_right)));
      expect(valueRect.right, moreOrLessEquals(right, epsilon: 0.5), reason: row.value);
      expect(_renderedFontSize(tester, text: row.value), fontSize, reason: row.value);
      expect(chevronRect.left - valueRect.right, moreOrLessEquals(16, epsilon: 0.5), reason: row.value);
      expect(valueRect.center.dy, moreOrLessEquals(chevronRect.center.dy, epsilon: 1), reason: row.value);
      expect(valueRect.center.dy, moreOrLessEquals(tester.getRect(row.tile).center.dy, epsilon: 1), reason: row.value);
    }
  });

  testWidgets('ステータスバーの高さの部分が見出しと同じ背景の色で塗られる', (tester) async {
    await _openMedicineForm(tester, medicine: null);

    expect(tester.getRect(find.byType(AppBar)).top, 0);
    expect(_materialColorAt(tester, y: _statusBarHeight / 2), Colors.white);
    expect(_materialColorAt(tester, y: _statusBarHeight + 10), Colors.white);
    // 見出しの文字はステータスバーに重ならない
    expect(tester.getRect(find.text('薬の登録')).top, greaterThanOrEqualTo(_statusBarHeight));
  });
}
