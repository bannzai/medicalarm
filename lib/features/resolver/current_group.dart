import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:medicalarm/components/loading/indicator.dart';
import 'package:medicalarm/components/retry/page.dart';
import 'package:medicalarm/entity/group.dart';
import 'package:medicalarm/provider/app_user.dart';
import 'package:medicalarm/provider/current_group_id.dart';
import 'package:medicalarm/provider/group_create.dart';
import 'package:medicalarm/provider/user_groups.dart';
import 'package:medicalarm/utils/analytics/error.dart';
import 'package:medicalarm/utils/launch/launch_stage.dart';

/// currentGroupID が所属グループ [groups] から消えた際の付け替え先グループ ID を返す純粋関数。
///
/// 付け替え先は defaultGroupID → [groups] の先頭 → null の順。ただし defaultGroupID 自体が
/// [groups] に存在しない場合は使わない(無効な defaultGroupID を選び直して付け替えが収束しないのを避けるため)。
/// null を返した場合は選択解除(所属グループが 1 つも無い)を意味する。
String? fallbackCurrentGroupID({required List<Group> groups, required String? defaultGroupID}) {
  if (defaultGroupID != null && groups.any((group) => group.id == defaultGroupID)) {
    return defaultGroupID;
  }
  return groups.isNotEmpty ? groups.first.id : null;
}

/// currentGroupID を確定させてから子を描画する Resolver。
///
/// 親(GroupMigrationResolver)が移行を終え defaultGroupID の存在を保証済みのため、
/// ここでは currentGroupID が未設定の間だけ appUser.defaultGroupID を流し込む。
/// removeGroupMember 等で移行済みなのに defaultGroupID を失った場合は、
/// ソログループを作り直すフォールバックを持つ。
class CurrentGroupResolver extends HookConsumerWidget {
  final Widget Function(BuildContext context) builder;

  const CurrentGroupResolver({super.key, required this.builder});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentGroupID = ref.watch(currentGroupIDProvider);
    final appUser = ref.watch(appUserProvider).value;
    final defaultGroupID = appUser?.defaultGroupID;
    final migrated = appUser?.groupMigratedDateTime != null;
    final currentGroupIDNotifier = ref.watch(currentGroupIDProvider.notifier);
    final pendingJoinedGroupID = ref.watch(pendingJoinedGroupIDProvider);
    final soloGroupPrepare = ref.watch(soloGroupPrepareProvider);
    final serverAppUserFetch = ref.watch(serverAppUserFetchProvider);
    final isCreatingFallbackGroup = useState(false);
    // 作り直しの失敗を保持し、Retry から再試行できるようにする。null なら失敗していない。
    final fallbackGroupCreationError = useState<Object?>(null);
    // 再試行のトリガー。インクリメントで作り直しの useEffect を再実行させる。
    final retryCount = useState(0);
    final userGroups = ref.watch(userGroupsProvider);

    // フォールバック: 移行済みなのに defaultGroupID が null(ソログループを失った)場合はソログループを作り直す。
    useEffect(() {
      void f() async {
        if (migrated && defaultGroupID == null && !isCreatingFallbackGroup.value) {
          isCreatingFallbackGroup.value = true;
          fallbackGroupCreationError.value = null;
          try {
            // 初回起動の移行では、リスナーが groupMigratedDateTime の書き込みの確定を、createGroup がサーバーで書いた
            // defaultGroupID の受信より前に流すことがある。その値で作り直すと 2 つ目のソログループができるため、サーバーの値で判定し直す (#465)。
            // 取得に失敗した時 (オフライン等) は、サーバーの値を確かめられないまま作ると重複し得るため作り直さず、下の catch で再試行の画面を出す
            final serverAppUser = await traceLaunchStage(stage: 'CurrentGroup serverAppUserFetch', operation: serverAppUserFetch.call);
            if (serverAppUser?.groupMigratedDateTime != null && serverAppUser?.defaultGroupID == null) {
              await traceLaunchStage(stage: 'CurrentGroup soloGroupPrepare', operation: soloGroupPrepare.call);
            }
          } catch (e, st) {
            // 依存の値は失敗しても変わらず再実行されないため、Retry から再試行できるよう error を保持する (#470)。
            errorLogger.recordError(e, st);
            fallbackGroupCreationError.value = e;
          } finally {
            isCreatingFallbackGroup.value = false;
          }
        }
      }

      f();
      return null;
    }, [migrated, defaultGroupID, retryCount.value]);

    // currentGroupID が未設定の時だけ defaultGroupID で初期化する。手動切替後(非null)は上書きしない。
    // build 中の state 変更を避けるため postFrame で反映する。
    useEffect(() {
      if (currentGroupID == null && defaultGroupID != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          currentGroupIDNotifier.update(defaultGroupID);
        });
      }
      return null;
    }, [currentGroupID, defaultGroupID]);

    // 参加先が所属グループの一覧に届いたら待つのをやめる。以後に一覧から消えた時は、メンバーから外されたものとして下の付け替えの対象になる。
    void stopWaitingIfJoinedGroupArrived() {
      if (ref.read(userGroupsProvider).value?.any((group) => group.id == ref.read(pendingJoinedGroupIDProvider)) ?? false) {
        ref.read(pendingJoinedGroupIDProvider.notifier).reset();
      }
    }

    // グループ一覧などの画面がホームを覆っている間、ref.watch の購読は riverpod が一時停止し、途中で届いた一覧は build に渡らない。
    // その間に参加先が届いてから外されることがあるため、一時停止しない ref.listen で見る。一覧は参加の完了より先に届くこともあるので、両方の変化で確かめる。
    ref.listen(userGroupsProvider, (previous, next) => stopWaitingIfJoinedGroupArrived());
    ref.listen(pendingJoinedGroupIDProvider, (previous, next) => stopWaitingIfJoinedGroupArrived());
    // 参加先が一覧に一度も届かないまま外された時も待つのをやめる。既定のグループは、参加した時に参加先になり、外された時に removeGroupMember が別のグループへ書き換える。
    ref.listen(appUserProvider, (previous, next) {
      final previousDefaultGroupID = previous?.value?.defaultGroupID;
      if (previousDefaultGroupID != null &&
          previousDefaultGroupID == ref.read(pendingJoinedGroupIDProvider) &&
          previousDefaultGroupID != next.value?.defaultGroupID) {
        ref.read(pendingJoinedGroupIDProvider.notifier).reset();
      }
    });

    // メンバー削除等で currentGroupID が所属グループから消えた場合、そのグループの provider は
    // permission-denied のまま復帰しない。userGroups がロード済みで currentGroupID が
    // 所属グループに存在しなければ、有効なグループ(defaultGroupID→先頭→null)へ付け替える。
    useEffect(() {
      final groups = userGroups.value;
      // ロード前(AsyncLoading)は判定材料が無いため何もしない(誤リセット防止)。
      if (groups == null || currentGroupID == null || groups.any((group) => group.id == currentGroupID)) {
        return null;
      }
      // 招待コードで参加した直後は、所属グループの一覧に参加先がまだ届いていないだけで、外されたわけではない (#731)。
      if (currentGroupID == pendingJoinedGroupID) {
        return null;
      }
      final fallbackGroupID = fallbackCurrentGroupID(groups: groups, defaultGroupID: defaultGroupID);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (fallbackGroupID != null) {
          currentGroupIDNotifier.update(fallbackGroupID);
        } else {
          currentGroupIDNotifier.reset();
        }
      });
      return null;
    }, [currentGroupID, userGroups, defaultGroupID, pendingJoinedGroupID]);

    final error = fallbackGroupCreationError.value;
    if (currentGroupID == null && defaultGroupID == null && !isCreatingFallbackGroup.value && error != null) {
      return Retry(
        retry: () => retryCount.value++,
        child: RetryPage(exception: error),
      );
    }
    if (currentGroupID == null) {
      return const IndicatorPage();
    }
    return builder(context);
  }
}
