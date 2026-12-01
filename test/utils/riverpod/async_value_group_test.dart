import 'package:flutter_test/flutter_test.dart';
import 'package:medicalarm/utils/riverpod/async_value_group.dart';
import 'package:riverpod/riverpod.dart';

void main() {
  group('groupAsyncValues2', () {
    test('両方が値を持てば両方の値を組にした data を返す', () {
      expect(groupAsyncValues2(first: const AsyncData(1), second: const AsyncData('a')), const AsyncData((1, 'a')));
    });

    test('どちらかが loading なら loading を返す (片方がエラーでも loading を優先する)', () {
      expect(groupAsyncValues2<int, String>(first: const AsyncLoading(), second: const AsyncData('a')), isA<AsyncLoading<(int, String)>>());
      expect(
        groupAsyncValues2<int, String>(first: AsyncError(Exception('first'), StackTrace.empty), second: const AsyncLoading()),
        isA<AsyncLoading<(int, String)>>(),
      );
    });

    test('1 つ目がエラーなら、そのエラーを包まずにそのまま返す', () {
      final error = Exception('first failed');
      expect(groupAsyncValues2<int, String>(first: AsyncError(error, StackTrace.empty), second: const AsyncData('a')).error, same(error));
    });

    test('2 つ目がエラーなら、そのエラーを包まずにそのまま返す', () {
      final error = Exception('second failed');
      final grouped = groupAsyncValues2<int, String>(first: const AsyncData(1), second: AsyncError(error, StackTrace.empty));
      expect(grouped.error, same(error));
      // 表示に使う文字列が、riverpod の ProviderException の説明とスタックトレースではなく元のエラーの文字列になる
      expect(grouped.error.toString(), 'Exception: second failed');
    });
  });
}
