import 'dart:async';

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

    test('両方がエラーなら、1 つ目のエラーを包まずに返す', () {
      final firstError = Exception('first failed');
      expect(
        groupAsyncValues2<int, String>(
          first: AsyncError(firstError, StackTrace.empty),
          second: AsyncError(Exception('second failed'), StackTrace.empty),
        ).error,
        same(firstError),
      );
    });

    test('前の値を持ったままのエラー (値を流した後にエラーを流した Stream) は、変更前と同じく前の値の組にする', () async {
      final numberStreamController = StreamController<int>();
      addTearDown(numberStreamController.close);
      final numberProvider = StreamProvider<int>((ref) => numberStreamController.stream);
      // アプリと同じく自動の再試行を止める (lib/main.dart の ProviderScope)
      final container = ProviderContainer(retry: (retryCount, error) => null);
      addTearDown(container.dispose);
      container.listen(numberProvider, (previous, next) {});
      numberStreamController.add(1);
      await Future<void>.delayed(Duration.zero);
      numberStreamController.addError(Exception('stream failed'));
      await Future<void>.delayed(Duration.zero);

      expect(container.read(numberProvider), isA<AsyncError<int>>().having((numberValue) => numberValue.hasValue, 'hasValue', isTrue));
      expect(groupAsyncValues2(first: container.read(numberProvider), second: const AsyncData('a')), const AsyncData((1, 'a')));
    });
  });
}
