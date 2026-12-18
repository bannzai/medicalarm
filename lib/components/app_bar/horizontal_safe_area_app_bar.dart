import 'package:flutter/material.dart';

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
    return SafeArea(top: false, bottom: false, child: appBar);
  }
}
