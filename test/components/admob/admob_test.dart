import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicalarm/components/admob/admob.dart';
import 'package:medicalarm/components/admob/admob_banner.dart';
import 'package:medicalarm/components/admob/admob_native_advanced.dart';

/// Android に広告の枠を出さず、iOS の出方を変えないことを検証する (#716)。
void main() {
  /// 高さ [height] の画面で AdMob が選ぶ Widget を返す。
  /// 広告の Widget は iOS の実機・Simulator の外で mount すると例外になるため、build の結果だけを見る。
  Future<Widget> buildAdMob(WidgetTester tester, {required double height}) async {
    late Widget built;
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(size: Size(400, height)),
        child: Builder(
          builder: (context) {
            built = const AdMob().build(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    return built;
  }

  testWidgets('Android では広告を読み込まず、枠の大きさも 0 になる', (tester) async {
    await tester.pumpWidget(const Center(child: AdMob()));

    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(AdMob)), Size.zero);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('iOS の高さ 812 を超える画面ではネイティブ広告を出す', (tester) async {
    expect(await buildAdMob(tester, height: 813), isA<AdMobNativeAdvance>());
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS の高さ 812 以下の画面ではバナー広告を出す', (tester) async {
    expect(await buildAdMob(tester, height: 812), isA<AdMobBanner>());
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
