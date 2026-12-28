import 'package:flutter/material.dart';
import 'package:medicalarm/style/color.dart';

ButtonStyle get filledWidthButtonStyle => ButtonStyle(
      minimumSize: WidgetStateProperty.all(const Size(double.infinity, 48.0)),
    );

ButtonStyle get capsuleTextButtonStyle => TextButton.styleFrom(
  foregroundColor: TextColor.main,
  backgroundColor: Colors.white,
  padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
  shape: const StadiumBorder(),
  elevation: 1,
);
