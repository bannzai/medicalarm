import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:medicalarm/components/safe_area/horizontal_safe_area.dart';
import 'package:medicalarm/components/sheet/full_screen_modal_bottom_sheet.dart';
import 'package:medicalarm/main.dart';

/// 端末の safe area を模した画面で、画面・下のタブの帯・シート・覆いが左右の safe area の内側に収まるかを測る (#676)。
void main() {
  // iPhone Duo の外側・内側の画面の大きさ (pt)
  const duoOuter = Size(466, 678);
  const duoInner = Size(951, 669);
  // 論理 1px = 物理 1px で測る。右端の列の幅は、iPhone Duo の外側の画面の実測の約 90pt を使う
  const duoPadding = FakeViewPadding(right: 90, bottom: 21);

  /// テストの画面の大きさと safe area を端末に合わせ、テストの終わりに元へ戻す。
  void setUpView(WidgetTester tester, {required Size size, required FakeViewPadding padding}) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.view.padding = padding;
    tester.view.viewPadding = padding;
    addTearDown(tester.view.reset);
  }

  /// 下のタブの帯と、全画面のシートを開くボタンを持つ画面を、アプリと同じく builder で包んで出す。
  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: appThemeData(),
        builder: (context, child) => HorizontalSafeArea(child: child!),
        home: Scaffold(
          bottomNavigationBar: const ColoredBox(key: Key('bottomBar'), color: Colors.pink, child: SizedBox(height: 50)),
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showFullScreenModalBottomSheet<void>(
                context: context,
                builder: (context) => const Scaffold(key: Key('sheet'), body: SizedBox.expand()),
              ),
              child: const Text('シートを開く'),
            ),
          ),
        ),
      ),
    );
  }

  for (final (name, size) in const [('外側', duoOuter), ('内側', duoInner)]) {
    testWidgets('iPhone Duo の$name: 画面と下のタブの帯が右端の列の手前で止まる', (tester) async {
      setUpView(tester, size: size, padding: duoPadding);
      await pumpApp(tester);

      expect(tester.getRect(find.byType(Scaffold)), Rect.fromLTRB(0, 0, size.width - duoPadding.right, size.height));
      expect(tester.getRect(find.byKey(const Key('bottomBar'))).right, size.width - duoPadding.right);
    });

    testWidgets('iPhone Duo の$name: シートと後ろの暗い覆いが右端の列の手前で止まる', (tester) async {
      setUpView(tester, size: size, padding: duoPadding);
      await pumpApp(tester);
      await tester.tap(find.text('シートを開く'));
      await tester.pumpAndSettle();

      expect(tester.getRect(find.byKey(const Key('sheet'))).right, size.width - duoPadding.right);
      expect(tester.getRect(find.byType(ModalBarrier).last).right, size.width - duoPadding.right);
    });
  }

  testWidgets('左に safe area がある時は、画面の左端がその内側で始まる', (tester) async {
    setUpView(tester, size: duoInner, padding: const FakeViewPadding(left: 90));
    await pumpApp(tester);

    expect(tester.getRect(find.byType(Scaffold)), Rect.fromLTRB(90, 0, duoInner.width, duoInner.height));
  });

  testWidgets('空いた列を画面の背景色で塗る', (tester) async {
    setUpView(tester, size: duoOuter, padding: duoPadding);
    await pumpApp(tester);

    final filled = find.descendant(of: find.byType(HorizontalSafeArea), matching: find.byType(ColoredBox)).first;
    expect(tester.getRect(filled), Offset.zero & duoOuter);
    expect(tester.widget<ColoredBox>(filled).color, appThemeData().scaffoldBackgroundColor);
  });

  testWidgets('アプリ本体の builder が、画面を左右の safe area の内側に置く', (tester) async {
    setUpView(tester, size: duoOuter, padding: duoPadding);
    await tester.pumpWidget(const ProviderScope(child: App()));

    // メンテナンスの状態を読み終わるまでの Scaffold を測る。RootPage は Firebase を読むため、その前で止める
    expect(tester.getRect(find.byType(Scaffold)), Rect.fromLTRB(0, 0, duoOuter.width - duoPadding.right, duoOuter.height));

    // 状態の読み取りの待ち (2 秒) のタイマーを、画面を外してから終わらせる
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });

  for (final (name, size, padding) in const [
    ('iPhone SE', Size(375, 667), FakeViewPadding(top: 20)),
    ('iPhone 17 Pro Max', Size(440, 956), FakeViewPadding(top: 62, bottom: 34)),
  ]) {
    testWidgets('$name の縦向き: 画面が端末の端いっぱいに広がり、上下の safe area は画面に残る', (tester) async {
      setUpView(tester, size: size, padding: padding);
      await pumpApp(tester);

      expect(tester.getRect(find.byType(Scaffold)), Offset.zero & size);
      expect(MediaQuery.paddingOf(tester.element(find.byType(Scaffold))), EdgeInsets.only(top: padding.top, bottom: padding.bottom));
    });
  }
}
