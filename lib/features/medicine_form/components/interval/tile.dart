import 'package:flutter/material.dart';
import 'package:medicalarm/components/container/flat_tile.dart';
import 'package:medicalarm/components/picker/number.dart';
import 'package:medicalarm/features/localization/l.dart';

/// 値の文字の幅の上限。値を行の端に置くと値が先に幅を取るため、値の長い言語でもラベルと説明文の幅が残るようにする。
/// 幅 390 の画面で行の中身の幅は 334 で、矢印と間隔の 56 を除いた残りの半分を目安にした
const _valueMaximumWidth = 140.0;

/// 最低服用間隔(時間)の設定タイル。null は間隔設定なし (#81)
class MedicationIntervalTile extends StatelessWidget {
  final ValueNotifier<int?> minimumDoseIntervalHours;
  const MedicationIntervalTile({super.key, required this.minimumDoseIntervalHours});

  @override
  Widget build(BuildContext context) {
    final minimumDoseIntervalHoursText = Text(
      switch (minimumDoseIntervalHours.value) {
        final int hours => L.minimumDoseIntervalHoursFormat(hours),
        null => L.minimumDoseIntervalNone,
      },
      // trailing の既定の文字は title より小さいため、値を title に置く服用頻度・服用開始日の行と同じ大きさにする
      style: Theme.of(context).textTheme.titleMedium,
      textAlign: TextAlign.end,
    );
    // 値を trailing に置くと、文字を拡大した時に trailing が先に幅を取り、英語のラベルと説明文が単語の途中で折り返される。
    // 服用開始日の行 (#474) と同じく、拡大時はラベルと値を title の Wrap に並べる (#506)。
    // 服用開始日の行と違いこの行には説明文があり、trailing の値は 2 行の縦の中央に出る。
    // 常に title へ移すと既定の文字サイズでも値の位置が変わるため、既定の倍率では trailing のままにする
    final isTextEnlarged = MediaQuery.textScalerOf(context).scale(1) > 1;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12.0),
      child: FlatTile(
        child: ListTile(
          // 説明文が折り返して行が高くなっても、値と矢印を行の縦の中央に置く
          titleAlignment: isTextEnlarged ? null : ListTileTitleAlignment.center,
          // spacing は、値を trailing に置いている時のラベルとの間隔 (ListTile の horizontalTitleGap の既定 16) に揃える
          title: isTextEnlarged
              ? Wrap(alignment: WrapAlignment.spaceBetween, spacing: 16, children: [Text(L.minimumDoseInterval), minimumDoseIntervalHoursText])
              : Text(L.minimumDoseInterval),
          subtitle: Text(L.minimumDoseIntervalDescription),
          trailing: isTextEnlarged
              ? const Icon(Icons.chevron_right)
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ConstrainedBox(constraints: const BoxConstraints(maxWidth: _valueMaximumWidth), child: minimumDoseIntervalHoursText),
                    // 服用頻度・服用開始日の行の値と矢印の間隔 (ListTile の horizontalTitleGap の既定 16) に揃える
                    const SizedBox(width: 16),
                    const Icon(Icons.chevron_right),
                  ],
                ),
          onTap: () async {
            final hours = await showAppNumberPicker(context, initialNumber: minimumDoseIntervalHours.value ?? 0);
            if (hours != null) {
              // ピッカーは 0 始まりの数値のみを返すため、0 を「間隔設定なし」として扱う
              minimumDoseIntervalHours.value = hours == 0 ? null : hours;
            }
          },
        ),
      ),
    );
  }
}
