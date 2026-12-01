import 'package:riverpod/riverpod.dart';

/// 2 つの [AsyncValue] を 1 つの [AsyncValue] にまとめる。
/// どちらかが [AsyncLoading] なら loading、どちらかが値を持たないエラーならそのエラー、両方が値を持てば両方の値を組にした data を返す。
///
/// riverpod 2 系にしか対応していない async_value_group パッケージの `AsyncValueGroup.group2` と同じ結果を返す (#447)。
AsyncValue<(T1, T2)> groupAsyncValues2<T1, T2>({required AsyncValue<T1> first, required AsyncValue<T2> second}) {
  if (first is AsyncLoading || second is AsyncLoading) {
    return const AsyncLoading();
  }
  // riverpod 3 の requireValue は値を持たないエラーを ProviderException (スタックトレースを含む文字列) に包んで投げる (riverpod 3.0.0-dev.16 の CHANGELOG の Breaking)。
  // 包んだまま RetryPage 等に表示すると、スタックトレースが画面からあふれて再試行のボタンが見えなくなるため、値を持たないエラーはそのまま返す (#622)。
  // 前の値を持つエラーは、requireValue がその値を返すため変更前と同じく値の組にする
  return switch ((first, second)) {
    (AsyncError(hasValue: false, :final error, :final stackTrace), _) ||
    (_, AsyncError(hasValue: false, :final error, :final stackTrace)) => AsyncError(error, stackTrace),
    _ => AsyncData((first.requireValue, second.requireValue)),
  };
}
