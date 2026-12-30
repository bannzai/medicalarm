import 'package:flutter/material.dart';
import 'package:medicalarm/style/color.dart';

/// 必須の欄が未入力の間、その欄の近くに出す赤い案内の文。
class MedicineFormRequiredMessage extends StatelessWidget {
  const MedicineFormRequiredMessage({super.key, required this.message});

  /// 何を入力・追加すればよいかの案内の文。翻訳済みの文字列を渡す。
  final String message;

  @override
  Widget build(BuildContext context) {
    // 入力欄の下に並ぶ文字数の表示 (InputDecoration の counter の既定) と同じ bodySmall にそろえる
    return Text(message, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: TextColor.danger));
  }
}
