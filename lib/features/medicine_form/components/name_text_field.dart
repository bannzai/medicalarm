import 'package:flutter/material.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/style/color.dart';

class MedicineFormNameTextField extends StatelessWidget {
  const MedicineFormNameTextField({
    super.key,
    required this.name,
    required this.focusNode,
  });

  final ValueNotifier<String> name;
  final FocusNode focusNode;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 12.0, right: 12.0),
      child: TextFormField(
        focusNode: focusNode,
        maxLines: 1,
        maxLength: 50,
        initialValue: name.value,
        onChanged: (value) {
          name.value = value;
        },
        decoration: InputDecoration(
          labelText: L.medicineName,
          // 未入力の間はフォーカスしなくても入力の例が見えるように、ラベルを常に枠の上に置く
          floatingLabelBehavior: FloatingLabelBehavior.always,
          hintText: L.medicineNameExample,
          // errorText は枠と入力位置の印も赤くするため使わず、赤を案内の文だけにする
          helper: name.value.isEmpty ? Text(L.medicineNameRequired, style: const TextStyle(color: TextColor.danger, fontSize: 12)) : null,
        ),
      ),
    );
  }
}
