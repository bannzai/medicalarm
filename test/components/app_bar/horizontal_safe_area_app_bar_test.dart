import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:medicalarm/components/app_bar/horizontal_safe_area_app_bar.dart';
import 'package:medicalarm/features/medicines/page.dart';

/// 端末の safe area を模した画面で、AppBar の帯と本文 (SafeArea の内側) の左右の端を測る (#664)。
void main() {
  const devicePixelRatio = 3.0;

  /// テストの画面の大きさ・safe area を端末に合わせ、テストの終わりに元へ戻す。
  Future<void> setUpView(WidgetTester tester, {required Size physicalSize, required FakeViewPadding padding}) async {
    tester.view.devicePixelRatio = devicePixelRatio;
    tester.view.physicalSize = physicalSize;
    tester.view.padding = padding;
    addTearDown(tester.view.reset);
  }

  group('iPhone Duo の内側 (横向き。右端にステータス表示の列がある)', () {
    // iPhone Duo の内側ディスプレイのスクリーンショットの大きさ (3x)。右端の列の幅は仮の値
    const physicalSize = Size(2853, 2007);
    const padding = FakeViewPadding(left: 0, top: 0, right: 180, bottom: 63);
    const screenWidth = 2853 / devicePixelRatio;
    const rightInset = 180 / devicePixelRatio;

    testWidgets('お薬一覧の AppBar の帯が本文と同じ右端で止まり、ステータス表示の列に重ならない', (tester) async {
      await setUpView(tester, physicalSize: physicalSize, padding: padding);
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: MedicinesPageBody(medicines: [])),
        ),
      );

      final appBarRect = tester.getRect(find.byType(AppBar));
      final bodyRect = tester.getRect(find.byType(ListView));
      expect(appBarRect.left, bodyRect.left);
      expect(appBarRect.right, bodyRect.right);
      expect(appBarRect.right, screenWidth - rightInset);
    });

    testWidgets('AppBar の中身 (見出し) は左右の safe area を二重に避けない', (tester) async {
      await setUpView(tester, physicalSize: physicalSize, padding: const FakeViewPadding(left: 180, top: 0, right: 180, bottom: 0));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: HorizontalSafeAreaAppBar(appBar: AppBar(leading: const Icon(Icons.menu))),
          ),
        ),
      );

      // 帯の左端と中身の左端が一致する (AppBar の内側の SafeArea が左の safe area をもう一度足していない)
      expect(tester.getRect(find.byType(AppBar)).left, 180 / devicePixelRatio);
      expect(tester.getTopLeft(find.byType(NavigationToolbar)).dx, tester.getRect(find.byType(AppBar)).left);
    });
  });

  group('時刻・電波の表示の色', () {
    /// 色の濃い帯の AppBar を [padding] の画面に置き、AppBar が OS に渡す時刻・電波の表示の色を返す。
    Future<SystemUiOverlayStyle> pumpDarkAppBar(WidgetTester tester, {required FakeViewPadding padding}) async {
      await setUpView(tester, physicalSize: const Size(2853, 2007), padding: padding);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: HorizontalSafeAreaAppBar(appBar: AppBar(backgroundColor: Colors.red.shade900)),
          ),
        ),
      );
      return tester
          .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
            find.descendant(of: find.byType(AppBar), matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>)),
          )
          .value;
    }

    testWidgets('iPhone Duo の内側 (上の safe area が無い): 明るい背景の上の表示が読めるよう濃い色にする', (tester) async {
      // iOS は statusBarBrightness が light の時に濃い色の表示にする
      expect((await pumpDarkAppBar(tester, padding: const FakeViewPadding(right: 180, bottom: 63))).statusBarBrightness, Brightness.light);
    });

    testWidgets('上の safe area がある (ステータスバーが帯の上にある): 今までどおり帯の色に合わせて白にする', (tester) async {
      expect((await pumpDarkAppBar(tester, padding: const FakeViewPadding(top: 1))).statusBarBrightness, Brightness.dark);
    });
  });

  group('iPhone の縦向き (左右の safe area が無い)', () {
    // 画面の小さい機種 (iPhone SE 第 3 世代) と大きい機種 (iPhone 17 Pro Max) の画面とステータスバーの高さ
    for (final MapEntry(key: name, value: (physicalSize, padding)) in const {
      'iPhone SE': (Size(750, 1334), FakeViewPadding(top: 40)),
      'iPhone 17 Pro Max': (Size(1320, 2868), FakeViewPadding(top: 186, bottom: 102)),
    }.entries) {
      testWidgets('$name: AppBar の帯は画面の幅いっぱいで、ステータスバーの下まで塗る', (tester) async {
        await setUpView(tester, physicalSize: physicalSize, padding: padding);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              appBar: HorizontalSafeAreaAppBar(appBar: AppBar(title: const Text('title'))),
            ),
          ),
        );

        final appBarRect = tester.getRect(find.byType(AppBar));
        expect(appBarRect.left, 0);
        expect(appBarRect.right, physicalSize.width / devicePixelRatio);
        expect(appBarRect.top, 0);
        expect(appBarRect.height, padding.top / devicePixelRatio + kToolbarHeight);
      });
    }
  });
}
