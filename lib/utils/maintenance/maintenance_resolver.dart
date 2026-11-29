import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'maintenance_state.dart';

/// アプリの一番上に置き、起動時に 1 回だけ状態を読んで、メンテナンス中ならメンテナンス中の画面だけを、
/// そうでなければ本来の画面 ([child]) を出す。前面に戻った時と時間の経過では読み直さないため、
/// 開いたままのアプリは起動し直すまで切り替わらない (service-maintenance-setup skill の SKILL.md「読む間隔と待つ上限」)。
/// `MaterialApp(builder: (context, child) => MaintenanceResolver(stateURL: ..., defaultMessage: ..., onOpenURL: ..., child: child!))`
/// の形で置く
class MaintenanceResolver extends StatefulWidget {
  /// 読む先と、状態に無い時の文、ボタンの開き方、本来の画面から作る
  const MaintenanceResolver({
    super.key,
    required this.stateURL,
    required this.defaultMessage,
    required this.onOpenURL,
    required this.child,
    this.client,
  });

  /// `<状態を返す Worker の URL>/<サービス名>`
  final Uri stateURL;

  /// 状態の message が null の時に出す、このサービスの既定の文
  final String defaultMessage;

  /// ボタンが押された時に URL を開く処理 (url_launcher の `launchUrl` 等)
  final void Function(Uri url) onOpenURL;

  /// メンテナンス中でない時に出す本来の画面。メンテナンス中と、状態を読み終わるまでの間は作らない
  final Widget child;

  /// 状態の取得に使う HTTP のクライアント。テストで差し替える
  final http.Client? client;

  /// 起動時に読んだ状態を持つ State を作る
  @override
  State<MaintenanceResolver> createState() => _MaintenanceResolverState();
}

/// [MaintenanceResolver] が起動時に読んだ状態を持つ
class _MaintenanceResolverState extends State<MaintenanceResolver> {
  /// 起動時に読んだ状態。読み終わるまでは null (読めなかった時はメンテナンス中でない状態が入る)
  MaintenanceState? _maintenanceState;

  /// 状態の読み取りを 1 回だけ始める
  @override
  void initState() {
    super.initState();
    _read();
  }

  /// 状態を 1 回読み、画面に反映する
  Future<void> _read() async {
    final maintenanceState = await fetchMaintenanceState(widget.stateURL, client: widget.client);
    if (!mounted) return;
    setState(() => _maintenanceState = maintenanceState);
  }

  /// 読み終わるまではアプリの背景の色だけ、メンテナンス中はメンテナンス中の画面だけ、それ以外は本来の画面を出す
  @override
  Widget build(BuildContext context) {
    final maintenanceState = _maintenanceState;
    // 読み終わるまでは、アプリの背景の色だけを出す。
    // 本来の画面を先に出すと、メンテナンス中の時に本来の画面が一瞬見えて処理も始まる。
    // 読み込み中の表示 (ぐるぐる) は、応答が 0.07〜0.22 秒で返る通常の起動で一瞬だけ出て消えるため出さない (SKILL.md「読む間隔と待つ上限」)
    // Scaffold にするのは、MaterialApp.scaffoldMessengerKey から出す通知の SnackBar の表示先が要るため。
    // 本来の画面を作らない間は、配下に Scaffold が無いと showSnackBar が assertion で落ちる (#613)
    if (maintenanceState == null) return const Scaffold();
    if (!maintenanceState.maintenance) return widget.child;
    return MaintenanceScreen(
      message: maintenanceState.message ?? widget.defaultMessage,
      button: maintenanceState.button,
      onOpenURL: widget.onOpenURL,
    );
  }
}

/// メンテナンス中の画面。[button] が null の時はボタンを出さない
class MaintenanceScreen extends StatelessWidget {
  /// 出す文と、ボタン、ボタンの開き方から作る
  const MaintenanceScreen({super.key, required this.message, required this.button, required this.onOpenURL});

  /// 利用者に見せる文
  final String message;

  /// 画面に出すボタン。null ならボタンを出さない
  final MaintenanceButton? button;

  /// ボタンが押された時に URL を開く処理
  final void Function(Uri url) onOpenURL;

  /// 文と、button があればボタンを画面の中央に並べる
  @override
  Widget build(BuildContext context) {
    final button = this.button;
    // Material でなく Scaffold にするのは、本来の画面を作らない間も、MaterialApp.scaffoldMessengerKey から出す通知の SnackBar の表示先が要るため (#613)
    return Scaffold(
      body: SafeArea(
        child: Center(
          // 運営者が設定する文には長さの上限が無いため、長い文でも末尾とボタンまで届くようにスクロールさせる
          child: SingleChildScrollView(
            // 余白 (24) は組み込むプロダクトのデザインに合わせて直す前提の仮の値で、Material の画面の端の余白として一般的な 24 にした
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(message, textAlign: TextAlign.center),
                if (button != null) ...[
                  // 文とボタンの間も、画面の端の余白と同じ 24 にそろえた仮の値
                  const SizedBox(height: 24),
                  ElevatedButton(onPressed: () => onOpenURL(button.url), child: Text(button.label)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
