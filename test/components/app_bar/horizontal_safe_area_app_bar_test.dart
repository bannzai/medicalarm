import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart';
import 'package:medicalarm/components/app_bar/horizontal_safe_area_app_bar.dart';
import 'package:medicalarm/entity/dose_receiver.dart';
import 'package:medicalarm/features/dose_receiver_form/page.dart';
import 'package:medicalarm/features/medicines/page.dart';
import 'package:medicalarm/features/resolver/database.dart';
import 'package:medicalarm/provider/app_user.dart';
import 'package:medicalarm/provider/dose_receiver.dart';
import 'package:medicalarm/utils/purchase/purchase.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

/// 端末の safe area を模した画面で、AppBar の帯と本文 (SafeArea の内側) の左右の端を測る (#664)。
void main() {
  // iPhone Duo の内側ディスプレイのスクリーンショットが 3x で撮れたため、Duo の画面はこの倍率で測る
  const duoDevicePixelRatio = 3.0;
  // iPhone Duo の内側ディスプレイのスクリーンショットの大きさ (3x)。右端の列と下の余白の幅は仮の値
  const duoInnerPhysicalSize = Size(2853, 2007);
  const duoInnerPadding = FakeViewPadding(right: 180, bottom: 63);
  // 画面の小さい機種 (iPhone SE 第 3 世代、2x) と大きい機種 (iPhone 17 Pro Max、3x) の物理ピクセルの画面・倍率・ステータスバーの高さ
  const portraitDevices = {
    'iPhone SE': (Size(750, 1334), 2.0, FakeViewPadding(top: 40)),
    'iPhone 17 Pro Max': (Size(1320, 2868), 3.0, FakeViewPadding(top: 186, bottom: 102)),
  };

  /// テストの画面の大きさ (物理ピクセル)・倍率・safe area を端末に合わせ、テストの終わりに元へ戻す。
  ///
  /// SafeArea が読む padding と、HorizontalSafeAreaAppBar が上の safe area の有無を見る viewPadding の両方に [padding] を入れる。
  Future<void> setUpView(
    WidgetTester tester, {
    required Size physicalSize,
    required double devicePixelRatio,
    required FakeViewPadding padding,
  }) async {
    tester.view.devicePixelRatio = devicePixelRatio;
    tester.view.physicalSize = physicalSize;
    tester.view.padding = padding;
    tester.view.viewPadding = padding;
    addTearDown(tester.view.reset);
  }

  /// 描画した AppBar が OS に渡す時刻・電波の表示の色を返す。
  SystemUiOverlayStyle appBarOverlayStyle(WidgetTester tester) {
    return tester
        .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
          find.descendant(of: find.byType(AppBar), matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>)),
        )
        .value;
  }

  /// Firebase と課金の SDK に触れないよう、画面が読む Firestore の参照先・利用者の ID・課金の状態を差し替えた ProviderScope で [child] を包む。
  Widget providerScope({required List<Override> overrides, required Widget child}) {
    return ProviderScope(
      overrides: [
        userDatabaseProvider.overrideWith((ref) => UserDatabase(userID: 'test-user')),
        currentGroupDatabaseProvider.overrideWith((ref) => GroupDatabase(groupID: 'test-group')),
        appUserIDProvider.overrideWith((ref) => 'test-user'),
        customerInfoProvider.overrideWith((ref) => const Stream<CustomerInfo>.empty()),
        ...overrides,
      ],
      child: child,
    );
  }

  group('iPhone Duo の内側 (横向き。右端にステータス表示の列がある)', () {
    testWidgets('お薬一覧の AppBar の帯が本文と同じ右端で止まり、ステータス表示の列に重ならない', (tester) async {
      await setUpView(tester, physicalSize: duoInnerPhysicalSize, devicePixelRatio: duoDevicePixelRatio, padding: duoInnerPadding);
      await tester.pumpWidget(
        providerScope(
          overrides: [],
          child: const MaterialApp(home: MedicinesPageBody(medicines: [])),
        ),
      );

      final appBarRect = tester.getRect(find.byType(AppBar));
      final bodyRect = tester.getRect(find.byType(ListView));
      expect(appBarRect.left, bodyRect.left);
      expect(appBarRect.right, bodyRect.right);
      expect(appBarRect.right, (duoInnerPhysicalSize.width - duoInnerPadding.right) / duoDevicePixelRatio);
    });

    testWidgets('服用者の AppBar の帯が本文と同じ右端で止まり、ステータス表示の列に重ならない', (tester) async {
      await setUpView(tester, physicalSize: duoInnerPhysicalSize, devicePixelRatio: duoDevicePixelRatio, padding: duoInnerPadding);
      await tester.pumpWidget(
        providerScope(
          overrides: [
            doseReceiversProvider.overrideWith((ref) => Stream.value([const DoseReceiver(id: 'firstUser', userID: 'test-user', name: '自分')])),
          ],
          child: MaterialApp(home: DoseReceiverFormPage(doseReceiver: ValueNotifier(null))),
        ),
      );
      await tester.pump();

      final appBarRect = tester.getRect(find.byType(AppBar));
      final bodyRect = tester.getRect(find.byType(SingleChildScrollView));
      expect(appBarRect.left, bodyRect.left);
      expect(appBarRect.right, bodyRect.right);
      expect(appBarRect.right, (duoInnerPhysicalSize.width - duoInnerPadding.right) / duoDevicePixelRatio);
    });

    testWidgets('AppBar の中身 (見出し) は左右の safe area を二重に避けない', (tester) async {
      await setUpView(
        tester,
        physicalSize: duoInnerPhysicalSize,
        devicePixelRatio: duoDevicePixelRatio,
        padding: FakeViewPadding(left: duoInnerPadding.right, right: duoInnerPadding.right),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: HorizontalSafeAreaAppBar(appBar: AppBar(leading: const Icon(Icons.menu))),
          ),
        ),
      );

      // 帯の左端は左の safe area の内側で、中身の左端は帯の左端と一致する (AppBar の内側の SafeArea が左の safe area をもう一度足していない)
      expect(tester.getRect(find.byType(AppBar)).left, tester.view.padding.left / duoDevicePixelRatio);
      expect(tester.getTopLeft(find.byType(NavigationToolbar)).dx, tester.getRect(find.byType(AppBar)).left);
    });
  });

  group('時刻・電波の表示の色', () {
    /// 色の濃い帯の AppBar を [padding] の画面に置き、AppBar が OS に渡す時刻・電波の表示の色を返す。
    Future<SystemUiOverlayStyle> pumpDarkAppBar(WidgetTester tester, {required FakeViewPadding padding}) async {
      await setUpView(tester, physicalSize: duoInnerPhysicalSize, devicePixelRatio: duoDevicePixelRatio, padding: padding);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: HorizontalSafeAreaAppBar(appBar: AppBar(backgroundColor: Colors.red.shade900)),
          ),
        ),
      );
      return appBarOverlayStyle(tester);
    }

    testWidgets('iPhone Duo の内側 (上の safe area が無い): 明るい背景の上の表示が読めるよう濃い色にする', (tester) async {
      // iOS は statusBarBrightness が light の時に濃い色の表示にする
      expect((await pumpDarkAppBar(tester, padding: duoInnerPadding)).statusBarBrightness, Brightness.light);
    });

    testWidgets('上の safe area が無い時 (Android): 明るい背景の上の表示が読めるよう濃い色にする', (tester) async {
      // Android は statusBarIconBrightness が dark の時に濃い色の表示にする
      expect((await pumpDarkAppBar(tester, padding: duoInnerPadding)).statusBarIconBrightness, Brightness.dark);
    });

    testWidgets('iPhone Duo の内側 (上の safe area が無い): ナビゲーションバーの色は渡さない', (tester) async {
      // Android は画面の下端に別の指定が無い時、上端の値をナビゲーションバーにも使うため、黒く塗らないよう空のままにする
      expect((await pumpDarkAppBar(tester, padding: duoInnerPadding)).systemNavigationBarColor, isNull);
    });

    testWidgets('シートの中 (MediaQuery の上の safe area を外した所) でも、端末に上の safe area があれば白のままにする', (tester) async {
      final (physicalSize, devicePixelRatio, padding) = portraitDevices['iPhone SE']!;
      await setUpView(tester, physicalSize: physicalSize, devicePixelRatio: devicePixelRatio, padding: padding);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            // showModalBottomSheet と同じく、シートの中身の MediaQuery から上の safe area を外す
            builder: (context) => MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: Scaffold(
                appBar: HorizontalSafeAreaAppBar(appBar: AppBar(backgroundColor: Colors.red.shade900)),
              ),
            ),
          ),
        ),
      );

      expect(appBarOverlayStyle(tester).statusBarBrightness, Brightness.dark);
    });

    testWidgets('同じ画面のまま端末の余白が変わったら (Duo の内側から縦向きへ)、表示の色を選び直す', (tester) async {
      expect((await pumpDarkAppBar(tester, padding: duoInnerPadding)).statusBarBrightness, Brightness.light);

      // 画面を作り直さず、端末の余白だけを縦向きの iPhone の値に変える (回転・Duo を閉じた時と同じ)
      final (_, _, portraitPadding) = portraitDevices['iPhone SE']!;
      tester.view.padding = portraitPadding;
      tester.view.viewPadding = portraitPadding;
      await tester.pump();

      expect(appBarOverlayStyle(tester).statusBarBrightness, Brightness.dark);
    });

    testWidgets('上の safe area がある (ステータスバーが帯の上にある): 今までどおり帯の色に合わせて白にする', (tester) async {
      // 上の safe area が最も小さい 1 物理ピクセルの時も、帯の上にステータスバーがあるとみなす境界
      expect((await pumpDarkAppBar(tester, padding: const FakeViewPadding(top: 1))).statusBarBrightness, Brightness.dark);
    });
  });

  group('iPhone の縦向き (左右の safe area が無い)', () {
    for (final MapEntry(key: name, value: (physicalSize, devicePixelRatio, padding)) in portraitDevices.entries) {
      testWidgets('$name: AppBar の帯は画面の幅いっぱいで、ステータスバーの下まで塗る', (tester) async {
        await setUpView(tester, physicalSize: physicalSize, devicePixelRatio: devicePixelRatio, padding: padding);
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

      testWidgets('$name: 見出しの段の無い AppBar (toolbarHeight: 0) は、帯の高さがステータスバーの分だけになる', (tester) async {
        await setUpView(tester, physicalSize: physicalSize, devicePixelRatio: devicePixelRatio, padding: padding);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(appBar: HorizontalSafeAreaAppBar(appBar: AppBar(toolbarHeight: 0))),
          ),
        );

        // 課金の紹介のシートは見出しの段を持たない AppBar を包む。部品の高さが元の AppBar と食い違うと本文が下にずれる
        expect(tester.getRect(find.byType(AppBar)).height, padding.top / devicePixelRatio);
      });
    }
  });
}
