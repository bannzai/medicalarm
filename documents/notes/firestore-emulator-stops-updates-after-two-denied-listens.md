---
scope: repository
recorded: 2026-12-29
recheck_after: 2027-01-28
resolved_when: "Firestore Emulator の版が上がり、issue #734 のコメントの再現スクリプトで、購読 2 本の時も更新が届くようになった時"
---

# Emulator でグループから外した後に古いグループが表示に残っても、アプリの不具合とは限らない

Firestore Emulator (v1.22.0。firebase-tools 15.27.0 が起動する版) では、1 回の書き込みで 2 本の購読が同時に権限を失うと、同じ接続のほかの購読に更新が反映されなくなることがある。メンバーを外すと、外された側の `userProfiles` と `memberNotificationSettings` の購読が同時に権限を失うため、所属グループの一覧と `users/{uid}` が古い値のまま残る。同じ端末の購読に関わる別の書き込みが 1 件あるか、アプリを再起動すると直る。

- 実測: アプリを使わず JavaScript の SDK だけで再現した。権限を失う購読が 2 本の時は 8 回中 7 回と 8 回中 8 回 (2 度の計測) で止まり、1 本と 0 本の時は 0 回だった。止まった回は、変更の後に来るはずの、全体の版を進める通知 (対象の指定が空の `read_time`) が Emulator から届いていなかった
- 手順・ログ・再現スクリプト: https://github.com/bannzai/medicalarm/issues/734
- 未確認: 本番の Firestore では測っていない

Emulator での動作確認でこの表示に当たったら、外された側の `users/{uid}` に別の書き込みを 1 件入れる。直らなければ別の原因として調べる。直った時も、遅れていた更新が届いただけの場合があるため、端末のログに 2 本の購読の権限エラー (permission-denied) が外した時刻に出ていることも確かめてから、この挙動と判断する。確定が要る時は、SDK の debug ログで `read_time` の通知が抜けていることを見る。
