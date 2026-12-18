import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 左右の safe area の内側に帯を置く、Scaffold.appBar 用の AppBar。
///
/// AppBar は中身 (見出し・ボタン) を safe area の内側に置くが、帯の塗りは左右の safe area の下まで広げる。
/// 本文を SafeArea に入れた画面では、iPhone Duo の内側 (横向き) で帯だけが右端のステータス表示の列まで
/// 広がって時刻・電波の表示に重なり、本文と左右の端が揃わなかった (#664)。帯を本文と同じ左右の端で止める。
/// 上の safe area (ステータスバー) は今までどおり AppBar が帯で塗る。
class HorizontalSafeAreaAppBar extends StatelessWidget implements PreferredSizeWidget {
  /// 左右の safe area の内側に置く AppBar。
  final AppBar appBar;

  const HorizontalSafeAreaAppBar({super.key, required this.appBar});

  @override
  Size get preferredSize => appBar.preferredSize;

  @override
  Widget build(BuildContext context) {
    // 上の safe area が無い時 (iPhone Duo の内側) は、時刻・電波の表示が帯の上ではなく画面の端の列 (Scaffold の明るい背景の上) にある。
    // AppBar は帯の色に合わせた表示の色を OS に渡し、色の濃い帯では白になって明るい背景の上で読めなくなるため、
    // 明るい背景に合う濃い色にする。Flutter は表示の色を画面の上端の中央にある AppBar から決める (RenderView._updateSystemChrome)。
    // 上の safe area の有無は端末の値 (View) でも確かめる。シートや入れ子の Scaffold の中では MediaQuery.removePadding が
    // MediaQuery の viewPadding の上端も 0 にするため、MediaQuery だけで見ると縦向きの iPhone でも無いと判定してしまう。
    // MediaQuery も読むのは、View.of は端末の向き・余白が変わっても build をやり直させず、MediaQuery の viewPadding だけが
    // 変化を知らせるため (View.of のドキュメント: 返す FlutterView が別のものに替わった時だけ依存先を作り直す)。
    // 渡すのはステータスバーの項目だけにする。SystemUiOverlayStyle.dark はナビゲーションバーの色 (黒) も持ち、Android で画面の下端に
    // 別の AnnotatedRegion が無い時は上端の値がナビゲーションバーにも使われる (RenderView._updateSystemChrome)。
    // AppBar の既定の値もステータスバーの項目だけを持つ (AppBar._systemOverlayStyleForBrightness)。
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      bottom: false,
      child: MediaQuery.viewPaddingOf(context).top == 0 && View.of(context).viewPadding.top == 0
          ? Theme(
              data: theme.copyWith(appBarTheme: theme.appBarTheme.copyWith(systemOverlayStyle: SystemUiOverlayStyle(
                  statusBarBrightness: SystemUiOverlayStyle.dark.statusBarBrightness,
                  statusBarIconBrightness: SystemUiOverlayStyle.dark.statusBarIconBrightness,
                ),
              )),
              child: appBar,
            )
          : appBar,
    );
  }
}
