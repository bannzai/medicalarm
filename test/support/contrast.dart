import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// WCAG 2.1 の相対輝度。https://www.w3.org/TR/WCAG21/#dfn-relative-luminance
double _relativeLuminance({required Color color}) {
  double channel({required double value}) {
    // sRGB の 8bit 値を 0..1 に正規化した上で線形化する
    return value <= 0.03928 ? value / 12.92 : math.pow((value + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * channel(value: color.r) + 0.7152 * channel(value: color.g) + 0.0722 * channel(value: color.b);
}

/// WCAG 2.1 のコントラスト比。https://www.w3.org/TR/WCAG21/#dfn-contrast-ratio
double contrastRatio({required Color foreground, required Color background}) {
  final foregroundLuminance = _relativeLuminance(color: foreground);
  final backgroundLuminance = _relativeLuminance(color: background);
  return (math.max(foregroundLuminance, backgroundLuminance) + 0.05) / (math.min(foregroundLuminance, backgroundLuminance) + 0.05);
}

/// [element] の widget が子の後ろに塗る色。塗らない widget は null。
Color? _filledColor({required Element element}) {
  final widget = element.widget;
  if (widget is Material && widget.type != MaterialType.transparency) {
    return widget.color ?? (widget.type == MaterialType.canvas ? Theme.of(element).canvasColor : null);
  }
  if (widget is ColoredBox) {
    return widget.color;
  }
  if (widget is DecoratedBox && widget.position == DecorationPosition.background) {
    return switch (widget.decoration) {
      BoxDecoration(:final color) => color,
      ShapeDecoration(:final color) => color,
      _ => null,
    };
  }
  return null;
}

/// [finder] の文字 (Text) かアイコン (Icon) を実際に描いた色を返す。
Color paintedColor(WidgetTester tester, {required Finder finder}) {
  return tester.renderObject<RenderParagraph>(find.descendant(of: finder, matching: find.byType(RichText))).text.style!.color!;
}

/// [finder] の文字 (Text) かアイコン (Icon) の実際に描いた色と、その後ろに実際に塗られた色のコントラスト比を返す。
/// 半透明の色は、不透明な色に当たるまで後ろの色を重ねて求める。
double paintedContrastRatio(WidgetTester tester, {required Finder finder}) {
  final filledColors = <Color>[];
  tester.element(find.descendant(of: finder, matching: find.byType(RichText))).visitAncestorElements((ancestor) {
    final color = _filledColor(element: ancestor);
    if (color != null) {
      filledColors.add(color);
    }
    return color == null || color.a < 1;
  });
  expect(filledColors.lastOrNull?.a, 1, reason: '$finder の後ろに不透明な背景が無い');

  final background = filledColors.reversed.reduce((back, front) => Color.alphaBlend(front, back));
  return contrastRatio(
    foreground: Color.alphaBlend(paintedColor(tester, finder: finder), background),
    background: background,
  );
}
