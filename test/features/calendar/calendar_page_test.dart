import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:medicalarm/components/calendar/const.dart';
import 'package:medicalarm/components/calendar/monthly/calendar.dart';
import 'package:medicalarm/components/calendar/monthly/pager.dart';
import 'package:medicalarm/components/calendar/weekly/badge.dart';
import 'package:medicalarm/entity/diary.dart';
import 'package:medicalarm/entity/medication_history.dart';
import 'package:medicalarm/features/calendar/components/day_detail_sheet.dart';
import 'package:medicalarm/features/calendar/page.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/features/medications_histories/page.dart';
import 'package:medicalarm/l10n/app_localizations.dart';
import 'package:medicalarm/main.dart';
import 'package:medicalarm/provider/diary.dart';
import 'package:medicalarm/provider/medication_history.dart';
import 'package:medicalarm/style/color.dart';
import 'package:medicalarm/utils/date_time/date_time_ext.dart';
import 'package:medicalarm/utils/purchase/purchase.dart';

import '../../support/contrast.dart';
import '../../support/customer_info.dart';
import '../../support/screen_size.dart';

/// 今日が [today] のカレンダーのタブを描く。[diaries] はどの期間にも返す日記で、null なら読み込み中のままにする。
Future<void> _pumpCalendarPage(
  WidgetTester tester, {
  required String locale,
  required double textScaleFactor,
  required DateTime today,
  required List<Diary>? diaries,
}) async {
  L = lookupAppLocalizations(Locale(locale));
  fixedNowForTesting = today;
  tester.view.physicalSize = iPhone17ScreenSize;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScaleFactor;
  addTearDown(() {
    L = lookupAppLocalizations(const Locale('ja'));
    fixedNowForTesting = null;
    tester.view.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        diariesForDateTimeRangeProvider.overrideWith((ref, dateTimeRange) => diaries == null ? const Stream.empty() : Stream.value(diaries)),
        medicationHistoriesByDateProvider.overrideWith((ref, date) => Stream.value(<MedicationHistory>[])),
        customerInfoProvider.overrideWith((ref) => Stream.value(freeCustomerInfo())),
      ],
      child: MaterialApp(theme: appThemeData(), home: const CalendarPage()),
    ),
  );
  // 読み込み中の表示は動き続けるため、pumpAndSettle では待てない
  await tester.pump();
  await tester.pump();
}

/// 5 週の月 (2026 年 12 月。火曜始まり・木曜終わり) の日。
final _december28 = DateTime(2026, 12, 28, 9);

/// 12 月 28 日の詳細のシートを開く。
Future<void> _openDayDetailSheet(WidgetTester tester) async {
  await tester.ensureVisible(find.text('28'));
  await tester.tap(find.text('28'));
  await tester.pumpAndSettle();
}

/// 詳細のシートの面。
final _sheetFinder = find.descendant(of: find.byType(CalendarDayDetailSheet), matching: find.byType(Scaffold));

/// 押せる範囲ではなく、[buttonFinder] のボタンの枠や塗りを描く面の矩形。
Rect _buttonSurfaceRect(WidgetTester tester, {required Finder buttonFinder}) {
  return tester.getRect(find.descendant(of: buttonFinder, matching: find.byType(Material)).first);
}

/// 日記がある日に出る「編集」のボタン。TextButton.icon は内部の派生クラスを返し得るため、型の一致ではなく is で探す。
final _editButtonFinder = find.descendant(of: _sheetFinder, matching: find.byWidgetPredicate((widget) => widget is TextButton));

/// 日記が無い日に出る「日記を書く」のボタン。探し方の理由は [_editButtonFinder] と同じ。
final _writeButtonFinder = find.descendant(of: _sheetFinder, matching: find.byWidgetPredicate((widget) => widget is OutlinedButton));

// #697
void main() {
  group('カレンダーのタブ', () {
    for (final (today, weekCount, lastDay, nextMonthDayCount) in [
      (DateTime(2026, 2, 10, 9), 4, 28, 0),
      (_december28, 5, 31, 2),
      (DateTime(2026, 8, 10, 9), 6, 31, 5),
    ]) {
      testWidgets('$weekCount 週の月は、最後の週の下に罫線が無く、翌月の日付が $nextMonthDayCount 日ぶん出る', (tester) async {
        await _pumpCalendarPage(tester, locale: 'ja', textScaleFactor: 1, today: today, diaries: const []);
        final lastDayText = find.text('$lastDay').last;

        // 曜日の下と、週と週の間
        final dividers = find.descendant(of: find.byType(MonthCalendarPager), matching: find.byType(Divider));
        expect(dividers, findsNWidgets(weekCount));
        for (var index = 0; index < weekCount; index++) {
          expect(tester.getRect(dividers.at(index)).bottom, lessThanOrEqualTo(tester.getRect(lastDayText).top));
        }
        // カレンダーは最後の週で終わる
        expect(
          tester.getRect(find.byType(MonthCalendarPager)).bottom,
          lessThanOrEqualTo(tester.getRect(lastDayText).top + CalendarConst.monthlyTileHeight),
        );
        for (var day = 1; day <= nextMonthDayCount; day++) {
          expect(tester.getCenter(find.text('$day').last).dy, tester.getCenter(lastDayText).dy);
        }
        expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor, Colors.white);
      });
    }

    testWidgets('日記の読み込み中も、6 週の月と同じ高さを空けておく', (tester) async {
      await _pumpCalendarPage(tester, locale: 'ja', textScaleFactor: 1, today: _december28, diaries: null);

      expect(find.byType(WeekdayBadge), findsNothing);
      expect(tester.getSize(find.byType(MonthCalendar)).height, CalendarConst.monthlyCalendarHeight);
    });

    testWidgets('曜日の文字は 12 以上の太字', (tester) async {
      await _pumpCalendarPage(tester, locale: 'ja', textScaleFactor: 1, today: _december28, diaries: const []);
      final texts = tester.widgetList<Text>(find.descendant(of: find.byType(WeekdayBadge), matching: find.byType(Text)));

      expect(texts, hasLength(7));
      for (final text in texts) {
        expect(text.style?.fontSize, greaterThanOrEqualTo(12));
        expect(text.style?.fontWeight?.value, greaterThanOrEqualTo(FontWeight.w700.value));
      }
    });

    for (final textScaleFactor in [1.0, 3.0]) {
      testWidgets('文字の倍率 $textScaleFactor でも、曜日の文字は折り返さず、マスの幅に収まる', (tester) async {
        await _pumpCalendarPage(tester, locale: 'en', textScaleFactor: textScaleFactor, today: _december28, diaries: const []);

        expect(tester.takeException(), isNull);
        final weekdayTexts = find.descendant(of: find.byType(WeekdayBadge), matching: find.byType(Text));
        expect(weekdayTexts, findsNWidgets(7));
        for (var index = 0; index < 7; index++) {
          expect(tester.getRect(weekdayTexts.at(index)).width, lessThanOrEqualTo(iPhone17ScreenSize.width / 7 + 0.01));
        }
        // getSize は縮める前の大きさ。折り返すと、縮めなくてもマスの幅に入る
        expect(
          [for (var index = 0; index < 7; index++) tester.getSize(weekdayTexts.at(index)).width],
          textScaleFactor == 1 ? everyElement(lessThanOrEqualTo(iPhone17ScreenSize.width / 7)) : contains(greaterThan(iPhone17ScreenSize.width / 7)),
        );
      });
    }

    testWidgets('最後の週に翌月の 1 日と 2 日が薄い日付で出て、押してもシートが開かない', (tester) async {
      await _pumpCalendarPage(tester, locale: 'ja', textScaleFactor: 1, today: _december28, diaries: const []);

      for (final day in ['1', '2']) {
        // 1 つ目が当月、2 つ目が翌月の日付
        expect(find.text(day), findsNWidgets(2));
        expect(tester.getCenter(find.text(day).last).dy, tester.getCenter(find.text('31')).dy);
        expect(paintedColor(tester, finder: find.text(day).last), isNot(paintedColor(tester, finder: find.text('31'))));
        await tester.tap(find.text(day).last);
        await tester.pumpAndSettle();
        expect(find.byType(CalendarDayDetailSheet), findsNothing);
      }
      // 前月の日付 (11 月 29 日・30 日) は今までどおり最初の週に出る
      expect(tester.getCenter(find.text('30').first).dy, tester.getCenter(find.text('1').first).dy);

      await tester.tap(find.text('31'));
      await tester.pumpAndSettle();
      expect(find.byType(CalendarDayDetailSheet), findsOneWidget);
    });

    testWidgets('上部のバーは白い背景に読める赤の見出しで、選択中の日の丸の色は変わらない', (tester) async {
      await _pumpCalendarPage(tester, locale: 'ja', textScaleFactor: 1, today: _december28, diaries: const []);
      final title = find.descendant(of: find.byType(AppBar), matching: find.text(L.calendar));

      expect(tester.widget<AppBar>(find.byType(AppBar)).backgroundColor, Colors.white);
      expect(paintedColor(tester, finder: title), TextColor.main);
      expect(paintedContrastRatio(tester, finder: title), greaterThanOrEqualTo(4.5));
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Container && widget.decoration == const BoxDecoration(color: AppColors.primaryFilled, shape: BoxShape.circle),
        ),
        findsOneWidget,
      );
    });
  });

  group('日の詳細のシート', () {
    testWidgets('画面の半分の高さで開き、上に引くと 8 割以上まで広がる', (tester) async {
      await _pumpCalendarPage(tester, locale: 'ja', textScaleFactor: 1, today: _december28, diaries: const []);
      await _openDayDetailSheet(tester);

      expect(tester.getSize(_sheetFinder).height, moreOrLessEquals(iPhone17ScreenSize.height * 0.5, epsilon: 1));

      await tester.drag(find.descendant(of: _sheetFinder, matching: find.text(L.medicationHistory)), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(tester.getSize(_sheetFinder).height, greaterThanOrEqualTo(iPhone17ScreenSize.height * 0.8));
    });

    testWidgets('上の左右の角が丸く、左上の「×」で閉じる', (tester) async {
      await _pumpCalendarPage(tester, locale: 'ja', textScaleFactor: 1, today: _december28, diaries: const []);
      await _openDayDetailSheet(tester);

      final borderRadius =
          tester.widget<ClipRRect>(find.ancestor(of: _sheetFinder, matching: find.byType(ClipRRect)).first).borderRadius.resolve(TextDirection.ltr);
      expect(borderRadius.topLeft.x, greaterThan(0));
      expect(borderRadius.topRight.x, greaterThan(0));

      await tester.tap(find.descendant(of: _sheetFinder, matching: find.byIcon(Icons.close)));
      await tester.pumpAndSettle();
      expect(find.byType(CalendarDayDetailSheet), findsNothing);
    });

    for (final locale in ['ja', 'en']) {
      for (final textScaleFactor in [1.0, 3.0]) {
        testWidgets('$locale・文字の倍率 $textScaleFactor: 日記が無い日は、見出しと左端がそろった枠線のボタンと、記録が無い文が出る', (tester) async {
          await _pumpCalendarPage(tester, locale: locale, textScaleFactor: textScaleFactor, today: _december28, diaries: const []);
          await _openDayDetailSheet(tester);

          expect(tester.takeException(), isNull);
          expect(find.descendant(of: _writeButtonFinder, matching: find.text(L.writeDiary)), findsOneWidget);
          expect(
            _buttonSurfaceRect(tester, buttonFinder: _writeButtonFinder).left,
            moreOrLessEquals(tester.getRect(find.text(L.diary)).left, epsilon: 0.01),
          );
          expect(_editButtonFinder, findsNothing);
          final emptyText = find.text(locale == 'ja' ? 'この日の服薬の記録はありません' : 'There are no medication records for this day');
          expect(emptyText, findsOneWidget);
          final emptyRect = tester.getRect(find.byType(MedicationHistoryEmpty));
          // 読み込み中の表示と同じ高さ 120 を空け、文がそれに入らない時だけ伸びる。日本語の文は倍率 3.0 でも 2 行で、120 に入る
          expect(emptyRect.height, locale == 'en' && textScaleFactor == 3 ? greaterThan(120) : 120);
          // 高さを制限されて切れた文は描画の例外を出さないため、折り返した全部の行の高さと比べる
          final emptyParagraph = tester.renderObject<RenderParagraph>(emptyText);
          expect(emptyParagraph.size.height, greaterThanOrEqualTo(emptyParagraph.getMaxIntrinsicHeight(emptyParagraph.constraints.maxWidth) - 0.01));
          expect(tester.getRect(emptyText).top, greaterThanOrEqualTo(emptyRect.top));
          expect(tester.getRect(emptyText).bottom, lessThanOrEqualTo(emptyRect.bottom));
        });

        testWidgets('$locale・文字の倍率 $textScaleFactor: 日記がある日は、中身の右端が画面の右端から 16 の「編集」のボタンが出る', (tester) async {
          await _pumpCalendarPage(
            tester,
            locale: locale,
            textScaleFactor: textScaleFactor,
            today: _december28,
            diaries: [Diary(id: 'diary-1', userID: 'user-a', memo: '体調メモ', diaryDate: DateTime(2026, 12, 28))],
          );
          await _openDayDetailSheet(tester);

          expect(tester.takeException(), isNull);
          expect(_writeButtonFinder, findsNothing);
          expect(find.descendant(of: _editButtonFinder, matching: find.byIcon(Icons.edit)), findsOneWidget);
          final label = find.descendant(of: _editButtonFinder, matching: find.text(L.edit));
          expect(tester.getRect(label).right, moreOrLessEquals(iPhone17ScreenSize.width - 16, epsilon: 0.01));
          expect(paintedColor(tester, finder: label), TextColor.main);
          expect(tester.getSize(_editButtonFinder).width, greaterThanOrEqualTo(48));
          expect(tester.getSize(_editButtonFinder).height, greaterThanOrEqualTo(48));
          if (textScaleFactor == 1) {
            // 見出しと同じ行に出る
            expect(tester.getCenter(label).dy, moreOrLessEquals(tester.getCenter(find.text(L.diary)).dy, epsilon: 1));
          }
        });
      }
    }
  });
}
