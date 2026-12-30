import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  // #693: 日本語の画面で薬の呼び方が「お薬」と「薬」に分かれていたため、「薬」にそろえた。「お薬手帳」は手帳の名前のため残してよい
  test('日本語の表示の文に「お薬」が無い (「お薬手帳」は除く)', () {
    expect(
      (jsonDecode(File('lib/l10n/app_ja.arb').readAsStringSync()) as Map<String, dynamic>)
          .entries
          .where((entry) => !entry.key.startsWith('@') && RegExp('お(?=薬)(?!薬手帳)').hasMatch('${entry.value}')),
      isEmpty,
    );
  });

  // #701: どの薬の知らせかが分かるよう、薬の名前を入れる
  test('一時停止と再開の知らせは、すべての言語で薬の名前を差し込む', () {
    final arbFiles = Directory('lib/l10n').listSync().whereType<File>().where((file) => file.path.endsWith('.arb')).toList();
    expect(arbFiles, isNotEmpty);

    for (final file in arbFiles) {
      final messages = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      expect(messages['medicinePausedSnackbar'], contains('{medicineName}'), reason: file.path);
      expect(messages['medicineResumedSnackbar'], contains('{medicineName}'), reason: file.path);
      expect(messages['medicineStatusTaking'], isNotEmpty, reason: file.path);
      expect(messages['medicineStatusPaused'], isNotEmpty, reason: file.path);
    }
  });
}
