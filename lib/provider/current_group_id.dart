import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'current_group_id.g.dart';

/// 現在表示中のグループ ID。アプリ全体で 1 つだけ保持する選択状態。
///
/// 既定値(appUser.defaultGroupID)の初期化は CurrentGroupResolver が行う。
/// ここで appUserProvider を読まないのは、appUser の更新ごとに build が再実行され
/// ユーザーの手動グループ切替がリセットされるのを避けるため。
@riverpod
class CurrentGroupID extends _$CurrentGroupID {
  @override
  String? build() => null;

  /// 表示中グループを切り替える。
  void update(String groupID) => state = groupID;

  /// 表示中グループの選択を解除する。所属グループが 1 つも無い等、有効な選択先が無い場合に使う。
  void reset() => state = null;
}

/// 招待コードで参加したグループのうち、所属グループの一覧 (userGroupsProvider) にまだ届いていないものの ID。無ければ null。
///
/// CurrentGroupResolver の一覧の購読は、グループ一覧などの画面がホームを覆っている間 riverpod が一時停止し、参加先はホームに戻った後に届く。
/// その間の参加先を、メンバーから外されて一覧から消えたグループと CurrentGroupResolver が見分けるために使う (#731)。
@riverpod
class PendingJoinedGroupID extends _$PendingJoinedGroupID {
  @override
  String? build() => null;

  /// 参加したグループを、一覧に届くのを待つ対象にする。
  void update(String groupID) => state = groupID;

  /// 待つ対象を無くす。参加先が一覧に届いた時に使う。
  void reset() => state = null;
}
