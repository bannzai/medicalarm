import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:medicalarm/entity/dose_receiver.dart';
import 'package:medicalarm/entity/medication_frequency.dart';
import 'package:medicalarm/entity/medicine.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/features/medicines/page.dart';
import 'package:medicalarm/features/resolver/database.dart';
import 'package:medicalarm/l10n/app_localizations.dart';
import 'package:medicalarm/main.dart';
import 'package:medicalarm/provider/medicine.dart';
import 'package:medicalarm/style/color.dart';
import 'package:medicalarm/utils/local_notification/client.dart';

import '../../support/contrast.dart';

/// 画面の大きさ。iPhone 17 の論理解像度
const _screenSize = Size(402, 874);

/// カードの幅に 1 行では入らない薬の名前。
const _longName = 'とても長い名前の薬とても長い名前の薬とても長い名前の薬とても長い名前の薬';

/// Firestore に接続せず、[displayedMedicine] に pausedDateTime を反映するだけのテスト用 MedicineSetPaused。
class _FakeMedicineSetPaused extends MedicineSetPaused {
  /// カードに出している薬。
  final ValueNotifier<Medicine> displayedMedicine;
  _FakeMedicineSetPaused({required this.displayedMedicine}) : super(database: GroupDatabase(groupID: 'test-group'));

  @override
  Future<Medicine> call({required String medicineID, required Medicine medicine, required DateTime? pausedDateTime}) async {
    return displayedMedicine.value = medicine.copyWith(pausedDateTime: pausedDateTime);
  }
}

/// ローカル通知プラグインに触れないテスト用の RegisterReminderLocalNotification。
class _FakeRegisterReminderLocalNotification extends RegisterReminderLocalNotification {
  _FakeRegisterReminderLocalNotification(super.ref);

  @override
  Future<void> call() async {}
}

/// 時刻が 2 つあり、量のメモとメモがある薬。
Medicine _medicine({required String name, required DateTime? pausedDateTime}) {
  return Medicine(
    id: 'medicine-1',
    userID: 'test-user',
    name: name,
    frequency: const MedicationFrequency.daily(),
    schedules: [
      for (final hour in [8, 20])
        MedicationSchedule(
          id: 'schedule-$hour',
          hour: hour,
          minute: 0,
          quantityMemo: '$hour 時は 2 錠',
          notificationSetting: const MedicineScheduleNotificationSetting(isReminderEnabled: true, isFollowupEnabled: false, useCriticalAlert: false),
          focusConnectSetting: null,
        ),
    ],
    doseReceiver: const DoseReceiver(id: 'firstUser', userID: 'test-user', name: '自分'),
    memo: '食後に飲む',
    memoImageURL: '',
    minimumDoseIntervalHours: null,
    beganDateTime: DateTime(2026, 1, 1),
    pausedDateTime: pausedDateTime,
  );
}

/// [medicine] のカードを、実際の画面と同じく ListView の中に描く。
Future<void> _pumpCard(WidgetTester tester, {required Medicine medicine, required String locale, required double textScaleFactor}) async {
  L = lookupAppLocalizations(Locale(locale));
  tester.view.physicalSize = _screenSize;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScaleFactor;
  final displayedMedicine = ValueNotifier(medicine);
  addTearDown(() {
    L = lookupAppLocalizations(const Locale('ja'));
    tester.view.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    displayedMedicine.dispose();
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        medicineSetPausedProvider.overrideWith((ref) => _FakeMedicineSetPaused(displayedMedicine: displayedMedicine)),
        registerReminderLocalNotificationProvider.overrideWith((ref) => _FakeRegisterReminderLocalNotification(ref)),
      ],
      child: MaterialApp(
        theme: appThemeData(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: RepaintBoundary(
              child: ValueListenableBuilder(
                valueListenable: displayedMedicine,
                builder: (context, medicine, _) => MedicinesPageSection(medicine: medicine),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// オンのスイッチのつまみ ([AppColors.secondary] の不透明な丸) を実際に描いた画素のうち、最も右の位置。
Future<double> _paintedThumbRight(WidgetTester tester) async {
  final boundaryFinder = find.ancestor(of: find.byType(MedicinesPageSection), matching: find.byType(RepaintBoundary)).first;
  final boundary = tester.renderObject<RenderRepaintBoundary>(boundaryFinder);
  final (width, bytes) = (await tester.runAsync(() async {
    final image = await boundary.toImage();
    return (image.width, (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!);
  }))!;
  final origin = tester.getTopLeft(boundaryFinder);
  final y = (tester.getCenter(find.byType(Switch)).dy - origin.dy).floor();
  final thumbColor = AppColors.secondary.toARGB32();
  final thumbPixels = [
    for (var x = 0; x < width; x++)
      // rawRgba は R・G・B・A の順に並ぶ
      if (bytes.getUint32((y * width + x) * 4) == ((thumbColor << 8) & 0xFFFFFF00 | 0xFF)) x,
  ];
  expect(thumbPixels, isNotEmpty, reason: 'スイッチのつまみが描かれていない');
  return origin.dx + thumbPixels.last + 1;
}

// #701
void main() {
  testWidgets('スイッチを切り替えると、横の文字と知らせが切り替わり、知らせに薬の名前が入る', (tester) async {
    await _pumpCard(tester, medicine: _medicine(name: 'テスト薬', pausedDateTime: null), locale: 'ja', textScaleFactor: 1);
    expect(find.text('服用中'), findsOneWidget);
    expect(find.text('一時停止中'), findsNothing);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('服用中'), findsNothing);
    expect(find.text('一時停止中'), findsOneWidget);
    expect(find.text('「テスト薬」の服用を一時停止しました。再開するまで通知は届きません'), findsOneWidget);
    // 知らせが自動で閉じるまで進める
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('服用中'), findsOneWidget);
    expect(find.text('「テスト薬」の服用を再開しました'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('一時停止中は時刻と量のメモだけが薄い色になる', (tester) async {
    await _pumpCard(tester, medicine: _medicine(name: 'テスト薬', pausedDateTime: null), locale: 'ja', textScaleFactor: 1);
    final takingColors = {
      for (final text in ['08:00', '8 時は 2 錠', 'テスト薬', '自分']) text: paintedColor(tester, finder: find.text(text))
    };
    expect(takingColors['08:00'], isNot(TextColor.gray));
    expect(takingColors['8 時は 2 錠'], isNot(TextColor.gray));

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(paintedColor(tester, finder: find.text('08:00')), TextColor.gray);
    expect(paintedColor(tester, finder: find.text('8 時は 2 錠')), TextColor.gray);
    expect(paintedColor(tester, finder: find.text('テスト薬')), takingColors['テスト薬']);
    expect(paintedColor(tester, finder: find.text('自分')), takingColors['自分']);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('鉛筆のアイコンの右端とスイッチの見える右端がそろい、状態の文字とスイッチの縦の中心がそろう', (tester) async {
    await _pumpCard(tester, medicine: _medicine(name: 'テスト薬', pausedDateTime: null), locale: 'ja', textScaleFactor: 1);

    // 丸の縁はぼかして描かれるため、1 画素の差まで許す
    expect(await _paintedThumbRight(tester), moreOrLessEquals(tester.getRect(find.byIcon(Icons.edit)).right, epsilon: 1));
    expect(tester.getCenter(find.text('服用中')).dy, moreOrLessEquals(tester.getCenter(find.byType(Switch)).dy, epsilon: 0.5));
  });

  testWidgets('スイッチと鉛筆のボタンは identifier で見つかり、押せる範囲が縦横 48 以上ある', (tester) async {
    final semanticsHandle = tester.ensureSemantics();
    await _pumpCard(tester, medicine: _medicine(name: 'テスト薬', pausedDateTime: null), locale: 'ja', textScaleFactor: 1);

    expect(find.bySemanticsIdentifier('medicine_pause_switch'), findsOneWidget);
    expect(find.bySemanticsIdentifier('medicine_edit_button'), findsOneWidget);
    for (final button in [find.byType(Switch), find.byType(IconButton)]) {
      expect(tester.getSize(button).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
    }
    semanticsHandle.dispose();
  });

  for (final locale in ['ja', 'en']) {
    for (final textScaleFactor in [1.0, 3.0]) {
      for (final pausedDateTime in [null, DateTime(2026, 12, 28)]) {
        testWidgets('$locale・文字の倍率 $textScaleFactor・${pausedDateTime == null ? '服用中' : '一時停止中'}: 状態の文字・スイッチ・鉛筆がほかの文字に重ならない', (tester) async {
          await _pumpCard(tester,
              medicine: _medicine(name: _longName, pausedDateTime: pausedDateTime), locale: locale, textScaleFactor: textScaleFactor);

          expect(tester.takeException(), isNull);
          final statusRect = tester.getRect(find.text(pausedDateTime == null ? L.medicineStatusTaking : L.medicineStatusPaused));
          final switchRect = tester.getRect(find.byType(Switch));
          expect(statusRect.overlaps(switchRect), isFalse);
          for (final text in [_longName, '自分', '08:00', '8 時は 2 錠', '20:00', '20 時は 2 錠', '食後に飲む']) {
            final textRect = tester.getRect(find.text(text));
            expect(textRect.overlaps(statusRect), isFalse, reason: '$text と状態の文字が重なっている');
            expect(textRect.overlaps(switchRect), isFalse, reason: '$text とスイッチが重なっている');
            expect(textRect.overlaps(tester.getRect(find.byIcon(Icons.edit))), isFalse, reason: '$text と鉛筆が重なっている');
          }
        });
      }
    }
  }
}
