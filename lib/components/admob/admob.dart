import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:medicalarm/components/admob/admob_banner.dart';
import 'package:medicalarm/components/admob/admob_native_advanced.dart';
import 'package:medicalarm/utils/native/method_channel.dart';

class AdMob extends StatelessWidget {
  const AdMob({super.key});

  @override
  Widget build(BuildContext context) {
    // 広告の枠は iOS 用しか AdMob に作っていないため、iOS 以外では枠も出さない (#716)
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      return const SizedBox.shrink();
    }
    // 何度呼んでも冪等なので、WidgetsBinding.instance.addPostFrameCallback で処理してしまう
    WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
      if (Platform.isIOS) {
        requestAppTrackingTransparency();
      }
    });
    // iPhone mini, iPhone SEサイズだとNativeAdvanceの広告の高さだと画面占領が目立つので高さで広告を分岐する
    // SE(2nd)もminiも将来的にサポート対象外(どちらも生産終了)しているので、この分岐は将来的には不要になる
    // miniは確認した限りでは90pxの高さでもさほど問題はなかったが、ついでなのでminiも含めて分岐してしまう。Androidの小さい端末もこのコードでカバーできるだろうと目論んでいる
    // mini: 812, SE(2nd): 667
    if (MediaQuery.of(context).size.height <= 812) {
      return const AdMobBanner();
    } else {
      return const AdMobNativeAdvance();
    }
  }
}
