import 'package:flutter/material.dart';

// Ref: https://saruwakakun.com/design/gallery/palette
abstract class AppColors {
  static const Color primary = Color(0xFFEE817B);
  // 白文字を載せる塗り面のためのブランド色 (#287)。primary(#EE817B) は白とのコントラスト比 2.60:1 で
  // WCAG AA の通常文字 4.5:1 に届かないため、白文字が載る面だけこの色に差し替える。
  // primary と同じ色相のまま彩度を落として暗くしたコーラルで、白とのコントラスト比 4.88:1。
  // primary は飾りのアイコン・枠線・進み具合の表示等のアクセントとアプリアイコンとの整合のため据え置く。文字と押せるアイコンには TextColor.main を使う (#695)
  // 用途: 白文字を載せるブランド面(AppBar・ElevatedButton・FAB・カレンダーの選択円・バナー等)
  static const Color primaryFilled = Color(0xFFBA4F49);
  // 画面がピンク一色になるのを避けるためのアクセントカラー (#265)。上記パレットにはピンク系以外の
  // 同伴色がないため独自選定。高彩度の補色ティール案(#009688)は目に強すぎるため不採用となり、
  // 低彩度4候補(グレー/ブルーグレー/スチールブルー/くすみティール)の実機比較でユーザーが Material Blue Grey 600 を選択した。
  // 白とのコントラスト比約5.4:1 で、選択状態インジケーターの 3:1 (WCAG 1.4.11) と小サイズ見出しの 4.5:1 (WCAG AA) をともに満たす
  // 用途: セクション見出しと選択系コントロール(Switch/Checkbox/Radio)。ブランド面(AppBar・主ボタン)は primary を維持する
  static const Color secondary = Color(0xFF546E7A);
  static const Color background = Color(0xFFFCECEA);
  static const Color formBackground = Color(0xFFF5F5F5);
  static const Color border = Color(0xFFE0E0E0);
  static const Color disabled = Color(0xFFE0E0E0);

  // 土日の文字の色。以前の #E17F7F・#7FB9E1 は白とのコントラスト比が 2.78:1・2.11:1 で読みにくかったため、
  // 同じ色相のまま WCAG AA の通常文字 4.5:1 を満たすまで暗くした (#695)。白とのコントラスト比は 5.45:1・5.44:1
  static const Color sunday = Color(0xFFB34545);
  static const Color saturday = Color(0xFF2F6F9A);
  static const Color weekday = Color(0xFF7E7E7E);
}

abstract class TextColor {
  // 明るい背景に載せる文字と押せるアイコンのためのブランド色 (#695)。AppColors.primary(#EE817B) は白とのコントラスト比 2.60:1、
  // AppColors.primaryFilled(#BA4F49) は AppColors.background の上で 4.26:1 と、どちらも WCAG AA の通常文字 4.5:1 に届かない。
  // primary と同じ色相のまま、白 5.94:1・AppColors.formBackground 5.45:1・AppColors.background 5.18:1 に加え、
  // AppColors.background に primary を 12% 重ねた面 (アプリの中で文字を載せる最も濃い面) でも 4.71:1 になる暗さにした
  static const Color main = Color(0xFFA8433D);
  static const Color gray = Color(0xFF928484);
  static const Color black = Colors.black;
  static const Color white = Colors.white;
  static const Color link = Colors.blueAccent;
  static const Color danger = Color(0xFFB00020);
  static const Color discount = Color(0xFFB00020);

  static Color highEmphasis(Color color) => color.withValues(alpha: 0.87);
  static Color mediumEmphasis(Color color) => color.withValues(alpha: 0.6);
  static Color disabled(Color color) => color.withValues(alpha: 0.37);
}
