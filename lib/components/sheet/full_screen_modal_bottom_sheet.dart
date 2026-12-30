import 'package:flutter/material.dart';

/// 画面の上端 (ステータスバー) だけを避けて全画面に広がるモーダルボトムシートを表示する。
///
/// [paintsStatusBar] が true の時は上端を空けず、ステータスバーの高さを MediaQuery の上端の余白として中身に渡す。
/// 中身の AppBar がステータスバーの部分まで自分の背景の色で塗り、時刻・電波の表示の色もその背景に合わせる。
///
/// 左右の safe area は、アプリ全体を包む HorizontalSafeArea がシートと後ろの覆いごと避ける。
/// 上端の余白は useSafeArea と同じ高さにするため、祖先の Scaffold や SafeArea が消費した後の MediaQuery ではなく、
/// View から端末の値を直接読む。
Future<T?> showFullScreenModalBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  // 中身が AppBar で始まらないシートはステータスバーの部分を塗れず、上端の余白を自分で避けることもないため、既定では空ける
  bool paintsStatusBar = false,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    useSafeArea: false,
    builder: (sheetContext) {
      final statusBarHeight = MediaQueryData.fromView(View.of(sheetContext)).padding.top;
      if (!paintsStatusBar) {
        return Padding(padding: EdgeInsets.only(top: statusBarHeight), child: builder(sheetContext));
      }
      final mediaQuery = MediaQuery.of(sheetContext);
      return MediaQuery(
        data: mediaQuery.copyWith(
          padding: mediaQuery.padding.copyWith(top: statusBarHeight),
          viewPadding: mediaQuery.viewPadding.copyWith(top: statusBarHeight),
        ),
        child: builder(sheetContext),
      );
    },
  );
}
