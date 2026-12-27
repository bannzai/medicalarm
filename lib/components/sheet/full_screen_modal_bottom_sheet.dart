import 'package:flutter/material.dart';

/// 画面の上端 (ステータスバー) だけを避けて全画面に広がるモーダルボトムシートを表示する。
///
/// 左右の safe area は、アプリ全体を包む HorizontalSafeArea がシートと後ろの覆いごと避ける。
/// 上端の余白は useSafeArea と同じ高さにするため、祖先の Scaffold や SafeArea が消費した後の MediaQuery ではなく、
/// View から端末の値を直接読む。
Future<T?> showFullScreenModalBottomSheet<T>({required BuildContext context, required WidgetBuilder builder}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    useSafeArea: false,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(top: MediaQueryData.fromView(View.of(sheetContext)).padding.top),
      child: builder(sheetContext),
    ),
  );
}
