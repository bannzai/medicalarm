import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:medicalarm/features/localization/l.dart';

/// 日記のメモに入力できる文字数の上限。
const _memoMaxLength = 120;

class DiaryPostMemo extends HookConsumerWidget {
  final ValueNotifier<String> memo;
  final FocusNode focusNode;
  const DiaryPostMemo({super.key, required this.memo, required this.focusNode});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final memoLength = useValueListenable(memo).characters.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 200),
          // 入力済みで hintText が隠れても E2E (maestro) からタップできるよう identifier を付与する
          child: Semantics(
            identifier: 'diary_post_memo_field',
            child: TextFormField(
              decoration: InputDecoration(
                hintText: L.memo,
                border: const OutlineInputBorder(),
                // 入力欄の既定の文字数の表示は枠の右端より内側に出るため、消して下に自分で出す
                counterText: '',
              ),
              initialValue: memo.value,
              onChanged: (value) => memo.value = value,
              minLines: 4,
              maxLines: null,
              maxLength: _memoMaxLength,
              focusNode: focusNode,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '$memoLength/$_memoMaxLength',
          style: Theme.of(context).textTheme.bodySmall,
          semanticsLabel: MaterialLocalizations.of(context).remainingTextFieldCharacterCount(_memoMaxLength - memoLength),
        ),
      ],
    );
  }
}
