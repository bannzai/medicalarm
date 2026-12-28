import 'package:flutter/material.dart';
import 'package:medicalarm/style/color.dart';

ButtonStyle get filledWidthButtonStyle => ButtonStyle(
      minimumSize: WidgetStateProperty.all(const Size(double.infinity, 48.0)),
    );

/// 画面の背景の上に浮かせて置く、白いカプセル型の追加・取り込みボタンの見た目。文字とアイコンは白の上で読める [TextColor.main] で描く。
ButtonStyle get capsuleTextButtonStyle => TextButton.styleFrom(
  foregroundColor: TextColor.main,
  backgroundColor: Colors.white,
  padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
  shape: const StadiumBorder(),
  elevation: 1,
);
