import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:medicalarm/components/loading/indicator.dart';
import 'package:medicalarm/components/sheet/full_screen_modal_bottom_sheet.dart';
import 'package:medicalarm/entity/medication_history.dart';
import 'package:medicalarm/features/diary_post/page.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/features/medications_histories/page.dart';
import 'package:medicalarm/features/preium_introduction/premium_introduction_sheet.dart';
import 'package:medicalarm/provider/diary.dart';
import 'package:medicalarm/provider/medication_history.dart';
import 'package:medicalarm/style/color.dart';
import 'package:medicalarm/theme/form.dart';
import 'package:medicalarm/utils/analytics/analytics.dart';
import 'package:medicalarm/utils/date_time/date_time_ext.dart';
import 'package:medicalarm/utils/purchase/purchase.dart';
import 'package:medicalarm/components/app_bar/horizontal_safe_area_app_bar.dart';

/// カレンダーの日付タップで開く、その日の服薬記録の振り返りと日記の閲覧・投稿をまとめたシート (#62)
class CalendarDayDetailSheet extends HookConsumerWidget {
  final DateTime date;

  const CalendarDayDetailSheet({super.key, required this.date});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // DiaryPostPage で保存して戻った直後の内容をシートに反映するため、タップ時点の値を引き回さず provider を watch する
    final diariesAsync = ref.watch(diariesForDateTimeRangeProvider(
        dateTimeRange: DateTimeRange(start: date.date(), end: date.date().add(const Duration(days: 1)).subtract(const Duration(seconds: 1)))));
    final diary = diariesAsync.value?.firstWhereOrNull((diary) => isSameDay(diary.diaryDate, date));
    final medicationHistories = ref.watch(medicationHistoriesByDateProvider(date));
    final customerInfo = ref.watch(customerInfoProvider).asData?.value;
    final primaryColor = Theme.of(context).colorScheme.primary;

    return DraggableScrollableSheet(
      // 記録の量によらずどの日も半分の高さで開き、後ろのカレンダーを見せたままにする。続きは上に引いて広げる (#697)
      initialChildSize: 0.5,
      minChildSize: 0.5,
      builder: (context, scrollController) {
        return ClipRRect(
          // ほかの下から出るシート (テキストの編集) と同じ角の丸み
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          child: FormTheme(
            child: Scaffold(
              appBar: HorizontalSafeAreaAppBar(
                appBar: AppBar(
                  leading: CloseButton(
                    onPressed: () {
                      analytics.logEvent(name: 'calendar_day_close_pressed');
                      Navigator.of(context).pop();
                    },
                  ),
                  title: Text(DateFormat(DateFormat.YEAR_MONTH_DAY).format(date), style: const TextStyle(color: TextColor.main)),
                ),
              ),
              body: SafeArea(
                child: SingleChildScrollView(
                  controller: scrollController,
                  padding: const EdgeInsets.symmetric(vertical: 16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        // 右は編集のボタンの内側の余白 8 と合わせて、ボタンの中身の右端を見出しの左の余白と同じ 16 にする
                        padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
                        child: SizedBox(
                          width: double.infinity,
                          // 訳が長い言語や文字を拡大した時に 1 行に入らなければ、ボタンを見出しの下の行に送る
                          child: OverflowBar(
                            alignment: diary != null ? MainAxisAlignment.spaceBetween : MainAxisAlignment.start,
                            overflowAlignment: OverflowBarAlignment.end,
                            children: [
                              Text(L.diary, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: TextColor.main)),
                              if (diary != null)
                                TextButton.icon(
                                  style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
                                  onPressed: () {
                                    analytics.logEvent(name: 'calendar_day_edit_diary_button_pressed');
                                    Navigator.of(context).push(DiaryPostPageRoute.route(date, diary));
                                  },
                                  icon: const Icon(Icons.edit, size: 20),
                                  label: Text(L.edit),
                                ),
                            ],
                          ),
                        ),
                      ),
                      // 日記が無いと取得完了後に確定するまで「日記を書く」を出さない。
                      // ロード中に出すと、既存日記がある日にタップされた場合に別ドキュメントが重複作成されてしまう
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16.0),
                        child: diariesAsync.when(
                          data: (diaries) {
                            final loadedDiary = diaries.firstWhereOrNull((diary) => isSameDay(diary.diaryDate, date));
                            if (loadedDiary == null) {
                              return OutlinedButton.icon(
                                onPressed: () {
                                  analytics.logEvent(name: 'calendar_day_write_diary_button_pressed');
                                  Navigator.of(context).push(DiaryPostPageRoute.route(date, null));
                                },
                                icon: const Icon(Icons.add),
                                label: Text(L.writeDiary, style: const TextStyle(fontWeight: FontWeight.bold)),
                              );
                            }
                            return Text(loadedDiary.memo);
                          },
                          error: (error, _) => Text(error.toString()),
                          loading: () => const SizedBox(width: double.infinity, height: 48, child: Indicator()),
                        ),
                      ),
                      const SizedBox(height: 16),
                      // テーマの dividerColor (黒) を避け、カレンダーの罫線と揃えた薄い色にする
                      const Divider(height: 1, color: AppColors.border),
                      const SizedBox(height: 16),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16.0),
                        child: Text(L.medicationHistory, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: TextColor.main)),
                      ),
                      const SizedBox(height: 8),
                      // 課金状態が未解決(customerInfo が null)の間は過去日の服薬記録を描画しない(フェイルクローズ)。
                      // 描画すると、課金状態の解決が遅い・失敗した場合にプレミアム制限を迂回して過去の記録を閲覧できてしまう
                      if (date.isBefore(today()) && customerInfo == null) ...[
                        const SizedBox(width: double.infinity, height: 120, child: Indicator()),
                      ] else if (customerInfo?.hasPremiumEntitlement == false && date.isBefore(today())) ...[
                        // 履歴画面(medications_histories)と同じ条件で過去日の服薬記録の閲覧をプレミアム加入者に限定する。
                        // 履歴画面の黒ぼかしは背後に記録カードがある前提の表現で、このシートでは暗い帯に見えるだけのため、
                        // 記録は描画せず、既存のプレミアム訴求(PremiumFeatures の白カード + 服用者フォームの青下線リンク)に
                        // 合わせた明るいカードに置き換えている
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16.0),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(vertical: 16.0, horizontal: 10.0),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Column(
                              children: [
                                Icon(Icons.lock_outline, size: 32, color: primaryColor),
                                const SizedBox(height: 8),
                                TextButton(
                                  onPressed: () {
                                    showPremiumIntroductionSheet(context);
                                  },
                                  child: Text(
                                    L.premiumRequired,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.blue,
                                      fontWeight: FontWeight.bold,
                                      decoration: TextDecoration.underline,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ] else ...[
                        medicationHistories.when(
                          data: (histories) {
                            if (histories.isEmpty) {
                              return ConstrainedBox(
                                // ローディング表示(Indicator)と高さを揃え、状態遷移時のレイアウトのガタつきを防ぐ。文字を拡大した時は文に合わせて伸ばす
                                constraints: const BoxConstraints(minWidth: double.infinity, minHeight: 120),
                                child: const MedicationHistoryEmpty(),
                              );
                            }
                            return Column(
                              children: [
                                for (final history in histories) ...[
                                  // 履歴画面と同様に、取消(revert)の記録も服薬記録と同じ一覧に行として表示する (#253)
                                  if (history.action is RevertMedicationHistoryAction) ...[
                                    MedicationHistoryRevertTile(history: history),
                                  ] else ...[
                                    MedicationHistoryTile(history: history),
                                  ],
                                  const SizedBox(height: 10),
                                ],
                              ],
                            );
                          },
                          error: (error, _) => Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16.0),
                            child: Text(error.toString()),
                          ),
                          loading: () => const SizedBox(width: double.infinity, height: 120, child: Indicator()),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// [CalendarDayDetailSheet] をモーダルボトムシートとして表示する
void showCalendarDayDetailSheet(BuildContext context, {required DateTime date}) {
  showFullScreenModalBottomSheet(
    context: context,
    builder: (context) => CalendarDayDetailSheet(date: date),
  );
}
