import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:medicalarm/components/keyboard/toolbar.dart';
import 'package:medicalarm/entity/diary.dart';
import 'package:medicalarm/features/diary_post/page.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/features/resolver/database.dart';
import 'package:medicalarm/l10n/app_localizations.dart';
import 'package:medicalarm/main.dart';
import 'package:medicalarm/provider/diary.dart';
import 'package:medicalarm/style/color.dart';

import '../../support/contrast.dart';

/// 画面の大きさ。iPhone 17 の論理解像度
const _screenSize = Size(402, 874);

/// 日記を書く日。
final _diaryDate = DateTime(2026, 12, 28);

/// Firestore に接続せず、保存を求められた回数だけを記録するテスト用の DiaryPost。
class _FakeDiaryPost extends DiaryPost {
  _FakeDiaryPost() : super(database: GroupDatabase(groupID: 'test-group'), userID: 'test-user');

  /// call が呼ばれた回数。
  int callCount = 0;

  @override
  Future<Diary> call({required Diary? diary, required String memo, required DateTime diaryDate}) async {
    callCount++;
    return Diary(id: 'diary-1', userID: userID, memo: memo, diaryDate: diaryDate);
  }
}

/// 日記の入力の画面を描き、保存の回数を確かめるための DiaryPost を返す。
Future<_FakeDiaryPost> _pumpDiaryPostPage(WidgetTester tester, {required String locale, required double textScaleFactor}) async {
  L = lookupAppLocalizations(Locale(locale));
  tester.view.physicalSize = _screenSize;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScaleFactor;
  addTearDown(() {
    L = lookupAppLocalizations(const Locale('ja'));
    tester.view.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });
  final diaryPost = _FakeDiaryPost();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [diaryPostProvider.overrideWith((ref) => diaryPost)],
      child: MaterialApp(theme: appThemeData(), home: DiaryPostPage(diaryDate: _diaryDate, diary: null)),
    ),
  );
  await tester.pumpAndSettle();
  return diaryPost;
}

/// 入力欄に打った文字の色。
Color? _inputTextColor(WidgetTester tester) => tester.widget<EditableText>(find.byType(EditableText)).style.color;

// #700
void main() {
  testWidgets('上部のバーの中央に見出し「日記」が出て、見出しと日付は入力欄の文字と同じ色になる', (tester) async {
    await _pumpDiaryPostPage(tester, locale: 'ja', textScaleFactor: 1);
    final title = find.descendant(of: find.byType(AppBar), matching: find.text('日記'));
    final date = find.text(DateFormat(DateFormat.YEAR_MONTH_DAY).format(_diaryDate));

    expect(tester.getCenter(title).dx, moreOrLessEquals(_screenSize.width / 2, epsilon: 1));
    expect(paintedColor(tester, finder: title), _inputTextColor(tester));
    expect(paintedColor(tester, finder: date), _inputTextColor(tester));
    expect(paintedColor(tester, finder: date), isNot(TextColor.main));
  });

  testWidgets('入力欄は空の時に 4 行ぶんの高さで、120 文字を入れても 200 を超えず中で読み進められる', (tester) async {
    await _pumpDiaryPostPage(tester, locale: 'ja', textScaleFactor: 1);
    final renderEditable = tester.state<EditableTextState>(find.byType(EditableText)).renderEditable;
    expect(renderEditable.size.height, moreOrLessEquals(renderEditable.preferredLineHeight * 4, epsilon: 1));

    // 改行も 1 文字に数えるため、120 文字で 60 行になる
    await tester.enterText(find.byType(TextField), 'あ\n' * 60);
    await tester.pumpAndSettle();

    expect(tester.getSize(find.byType(TextField)).height, lessThanOrEqualTo(200));
    expect(
      tester.state<ScrollableState>(find.descendant(of: find.byType(TextField), matching: find.byType(Scrollable))).position.maxScrollExtent,
      greaterThan(0),
    );
    expect(find.text('120/120'), findsOneWidget);
  });

  testWidgets('キーボードを下げるボタンは、フォーカスを外すだけで日記を保存しない', (tester) async {
    final diaryPost = await _pumpDiaryPostPage(tester, locale: 'ja', textScaleFactor: 1);
    expect(find.byType(KeyboardToolbar), findsNothing);

    // 文字を入れなくても、欄を押しただけで出る
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(find.text('完了'), findsNothing);
    expect(tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus, isTrue);

    await tester.tap(find.byTooltip('キーボードを閉じる'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus, isFalse);
    expect(find.byType(KeyboardToolbar), findsNothing);
    expect(diaryPost.callCount, 0);
  });

  for (final locale in ['ja', 'en']) {
    for (final textScaleFactor in [1.0, 3.0]) {
      testWidgets('$locale・文字の倍率 $textScaleFactor: キーボードを下げるアイコンと文字数の右端が、入力欄の枠の右端にそろう', (tester) async {
        await _pumpDiaryPostPage(tester, locale: locale, textScaleFactor: textScaleFactor);
        await tester.tap(find.byType(TextField));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(tester.getRect(find.byType(TextField)).right, moreOrLessEquals(_screenSize.width - 16, epsilon: 0.01));
        expect(tester.getRect(find.byIcon(Icons.keyboard_hide)).right, moreOrLessEquals(_screenSize.width - 16, epsilon: 0.01));
        expect(tester.getRect(find.text('0/120')).right, moreOrLessEquals(_screenSize.width - 16, epsilon: 0.01));
      });
    }
  }
}
