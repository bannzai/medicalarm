import 'package:flutter/material.dart';
import 'package:medicalarm/style/color.dart';

class FormTheme extends StatelessWidget {
  final Widget child;
  const FormTheme({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(
        appBarTheme: AppBarTheme(
          backgroundColor: Colors.white,
          iconTheme: const IconThemeData(color: TextColor.main),
          elevation: 1,
        ),
      ),
      child: child,
    );
  }
}
