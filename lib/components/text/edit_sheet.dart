import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:medicalarm/components/sheet/full_screen_modal_bottom_sheet.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/utils/analytics/analytics.dart';

class TextEditSheet extends HookWidget {
  final String text;
  final FormFieldValidator<String>? validator;

  const TextEditSheet({super.key, required this.text, this.validator});

  @override
  Widget build(BuildContext context) {
    final text = useState(this.text);
    final focusNode = useFocusNode();

    WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
      focusNode.requestFocus();
    });

    return DraggableScrollableSheet(
      maxChildSize: 1,
      initialChildSize: 0.7,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.only(topLeft: Radius.circular(16), topRight: Radius.circular(16)),
          ),
          // 入力欄と保存ボタンを左右の safe area の内側に置く (他のシートの Scaffold / SafeArea と同じ役割。
          // 上下は従来どおりシート自身が余白を持つ)。シートの面は、アプリ全体を包む HorizontalSafeArea が内側に収める
          child: SafeArea(
            top: false,
            bottom: false,
            child: Stack(
              children: [
                SingleChildScrollView(
                  controller: scrollController,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 20, top: 40, left: 16, right: 16),
                    child: TextFormField(
                      focusNode: focusNode,
                      initialValue: text.value,
                      validator: validator,
                      minLines: 1,
                      maxLines: 10,
                      decoration: const InputDecoration(
                        border: UnderlineInputBorder(),
                        enabledBorder: UnderlineInputBorder(),
                        focusedBorder: UnderlineInputBorder(),
                      ),
                      onChanged: (value) {
                        text.value = value;
                      },
                    ),
                  ),
                ),
                Positioned(
                  top: 10,
                  right: 10,
                  child: TextButton(
                    onPressed: () {
                      analytics.logEvent(name: 'text_edit_sheet_save_pressed');
                      Navigator.of(context).pop(text.value);
                    },
                    child: Text(L.save),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

Future<String?> showTextEditSheet(BuildContext context, {required String text, FormFieldValidator<String>? validator}) async {
  return await showFullScreenModalBottomSheet<String?>(
    context: context,
    builder: (context) => TextEditSheet(text: text, validator: validator),
  );
}
