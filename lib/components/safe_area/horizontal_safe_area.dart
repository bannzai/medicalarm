import 'package:flutter/material.dart';

/// アプリのすべての画面を左右の safe area の内側に置く、MaterialApp.builder 用の包み。
///
/// iPhone Duo は右端に時刻・電波の表示の列があり、その分が右の safe area になる。画面ごとに本文を SafeArea に入れても、
/// Scaffold の背景・下のタブの帯・シートの面とその後ろの暗い覆いは列の下まで広がって表示と重なる (#676)。
/// Navigator より外側で包み、画面・シート・ダイアログと覆いをまとめて内側に収める。
/// 上下の safe area は今までどおり各画面が扱う。
class HorizontalSafeArea extends StatelessWidget {
  /// 左右の safe area の内側に置く、Navigator を含むアプリの画面。
  final Widget child;

  const HorizontalSafeArea({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      // 空いた列を、時刻・電波の表示が読める明るい画面の背景と同じ色で塗る
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(top: false, bottom: false, left: false, right: false, child: child),
    );
  }
}
