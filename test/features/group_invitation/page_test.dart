import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:medicalarm/entity/app_user.dart';
import 'package:medicalarm/entity/group.dart';
import 'package:medicalarm/features/group_invitation/page.dart';
import 'package:medicalarm/features/group_list/page.dart';
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/features/medications/components/group_chips_bar.dart';
import 'package:medicalarm/features/resolver/current_group.dart';
import 'package:medicalarm/features/resolver/database.dart';
import 'package:medicalarm/provider/app_user.dart';
import 'package:medicalarm/provider/current_group_id.dart';
import 'package:medicalarm/provider/default_group_update.dart';
import 'package:medicalarm/provider/group_invitation.dart';
import 'package:medicalarm/provider/user_groups.dart';
import 'package:medicalarm/utils/purchase/purchase.dart';

import '../../support/customer_info.dart';

/// アプリを操作する利用者の ID。
const _userID = 'test-user';

/// 参加に失敗した時の例外の文言。
const _acceptErrorMessage = 'acceptGroupInvitation failed';

/// ホームからグループ一覧を開くボタンの文言。
const _openGroupListLabel = 'グループ一覧を開く';

/// 利用者が自分で持つ「マイグループ」。
const _soloGroup = Group(id: 'solo', memberUserIDs: [_userID], name: 'マイグループ', ownerUserID: _userID);

/// 招待コードで参加する「わがや」。
const _joinedGroup = Group(id: 'joined', memberUserIDs: ['other-user', _userID], name: 'わがや', ownerUserID: 'other-user');

/// [defaultGroupID] を既定にしている移行済みの利用者。
AppUser _appUser({required String defaultGroupID}) =>
    AppUser(id: _userID, defaultGroupID: defaultGroupID, groupMigratedDateTime: DateTime(2026, 10, 30));

/// Cloud Functions と Firestore を呼ばずに、参加先の ID を返すか失敗する AcceptGroupInvitation。
class _FakeAcceptGroupInvitation extends AcceptGroupInvitation {
  /// 参加を失敗させるか。
  final bool fails;

  /// 参加の完了を待たせる時に渡す。null ならすぐ完了する。
  final Completer<void>? acceptCompleter;

  _FakeAcceptGroupInvitation({required this.fails, required this.acceptCompleter}) : super(userDatabase: UserDatabase(userID: _userID));

  @override
  Future<String> call({required String invitationCode}) async {
    await acceptCompleter?.future;
    if (fails) {
      throw Exception(_acceptErrorMessage);
    }
    return _joinedGroup.id;
  }
}

/// Firestore に書かない DefaultGroupUpdate。チップでの切り替えが既定のグループの書き込みで失敗しないようにする。
class _NoopDefaultGroupUpdate extends DefaultGroupUpdate {
  _NoopDefaultGroupUpdate() : super(userDatabase: UserDatabase(userID: _userID));

  @override
  Future<void> call({required String groupID}) async {}
}

/// 服薬画面の代わりに、表示中のグループのチップと、グループ一覧を開くボタンを描く画面。
class _Home extends StatelessWidget {
  const _Home();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          const GroupChipsBar(),
          TextButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (context) => const GroupListPage())),
            child: const Text(_openGroupListLabel),
          ),
        ],
      ),
    );
  }
}

/// ホームの側の購読に流す所属グループの一覧と利用者。
typedef _HomeStreams = ({StreamController<List<Group>> userGroups, StreamController<AppUser> appUser});

/// 「マイグループ」だけに所属する利用者のホームを描画する。
///
/// アプリと同じく、ホームは内側の ProviderScope、後から開くグループ一覧は外側の ProviderScope の provider を購読する。
/// グループ一覧がホームを覆っている間、ホームの ref.watch は riverpod が一時停止し、その間に届いた値は戻った後に build に渡る。
/// 参加に成功する場合を確かめるテストが大半のため、[acceptFails] の既定は成功 (false) にする。
Future<_HomeStreams> _pumpHome(WidgetTester tester, {bool acceptFails = false, Completer<void>? acceptCompleter}) async {
  final streams = (userGroups: StreamController<List<Group>>(), appUser: StreamController<AppUser>());
  addTearDown(() {
    // 購読が一時停止したまま終わると close の Future が完了しないため待たない
    unawaited(streams.userGroups.close());
    unawaited(streams.appUser.close());
  });
  streams.userGroups.add([_soloGroup]);
  streams.appUser.add(_appUser(defaultGroupID: _soloGroup.id));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appUserIDProvider.overrideWithValue(_userID),
        customerInfoProvider.overrideWith((ref) => Stream.value(freeCustomerInfo())),
        acceptGroupInvitationProvider.overrideWithValue(_FakeAcceptGroupInvitation(fails: acceptFails, acceptCompleter: acceptCompleter)),
        userGroupsProvider.overrideWith((ref) => Stream.value([_soloGroup])),
        appUserProvider.overrideWith((ref) => Stream.value(_appUser(defaultGroupID: _soloGroup.id))),
      ],
      child: MaterialApp(
        home: ProviderScope(
          overrides: [
            userDatabaseProvider.overrideWith((ref) => UserDatabase(userID: _userID)),
            defaultGroupUpdateProvider.overrideWithValue(_NoopDefaultGroupUpdate()),
            userGroupsProvider.overrideWith((ref) => streams.userGroups.stream),
            appUserProvider.overrideWith((ref) => streams.appUser.stream),
          ],
          child: CurrentGroupResolver(builder: (context) => const _Home()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(_currentGroupID(tester), _soloGroup.id);
  return streams;
}

/// 表示中のグループの ID。
String? _currentGroupID(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp)), listen: false).read(currentGroupIDProvider);

/// ホームからグループ一覧を開き、招待コードを入力する。参加のボタンは押さない。
Future<void> _enterInvitationCode(WidgetTester tester) async {
  await tester.tap(find.text(_openGroupListLabel));
  await tester.pumpAndSettle();
  await tester.tap(find.text(L.joinWithInvitationCode));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextFormField), 'ABCDEFGH');
  await tester.pumpAndSettle();
}

/// ホームからグループ一覧を開き、招待コードを入力して参加のボタンを押す。
Future<void> _submitInvitationCode(WidgetTester tester) async {
  await _enterInvitationCode(tester);
  await tester.tap(find.widgetWithText(ElevatedButton, L.join));
  await tester.pumpAndSettle();
}

/// 名前が [name] のグループのチップが選ばれているか。
bool _isChipSelected(WidgetTester tester, {required String name}) => tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, name)).selected;

void main() {
  // 参加した直後の服薬画面が参加先のグループを表示する (#731)。
  group('招待コードでの参加', () {
    testWidgets('グループ一覧がホームを覆っている間に届いた参加先が、ホームに戻った後で一覧に加わっても、参加先を表示する', (tester) async {
      final streams = await _pumpHome(tester);
      await _submitInvitationCode(tester);
      streams.appUser.add(_appUser(defaultGroupID: _joinedGroup.id));
      streams.userGroups.add([_soloGroup, _joinedGroup]);
      await tester.pumpAndSettle();

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(_currentGroupID(tester), _joinedGroup.id);
      expect(_isChipSelected(tester, name: _joinedGroup.name!), isTrue);
      expect(_isChipSelected(tester, name: _soloGroup.name!), isFalse);
    });

    testWidgets('ホームに戻った後に、参加先を含まない一覧が先に届いても、参加先を表示したまま待つ', (tester) async {
      final streams = await _pumpHome(tester);
      await _submitInvitationCode(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(_currentGroupID(tester), _joinedGroup.id);

      streams.userGroups.add([_soloGroup]);
      await tester.pumpAndSettle();
      streams.appUser.add(_appUser(defaultGroupID: _joinedGroup.id));
      await tester.pumpAndSettle();
      expect(_currentGroupID(tester), _joinedGroup.id);

      streams.userGroups.add([_soloGroup, _joinedGroup]);
      await tester.pumpAndSettle();
      expect(_isChipSelected(tester, name: _joinedGroup.name!), isTrue);
    });

    // 開いたままの薬のフォームは表示中のグループに保存するため、途中で切り替わると薬が参加先に入る。
    testWidgets('参加の完了を待つ間に招待コードの画面を閉じたら、表示中のグループを変えない', (tester) async {
      final acceptCompleter = Completer<void>();
      final streams = await _pumpHome(tester, acceptCompleter: acceptCompleter);
      await _enterInvitationCode(tester);
      await tester.tap(find.widgetWithText(ElevatedButton, L.join));
      await tester.pump();
      Navigator.pop(tester.element(find.byType(GroupInvitationPage)));
      await tester.pumpAndSettle();
      expect(find.byType(GroupInvitationPage), findsNothing);

      acceptCompleter.complete();
      streams.userGroups.add([_soloGroup, _joinedGroup]);
      await tester.pumpAndSettle();
      expect(_currentGroupID(tester), _soloGroup.id);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(_isChipSelected(tester, name: _soloGroup.name!), isTrue);
    });

    testWidgets('参加に失敗したら、表示中のグループを変えない', (tester) async {
      await _pumpHome(tester, acceptFails: true);
      await _submitInvitationCode(tester);

      expect(find.textContaining(_acceptErrorMessage), findsOneWidget);
      expect(_currentGroupID(tester), _soloGroup.id);
    });
  });

  // メンバーから外された利用者の表示は、自分のグループへ自動で戻る。
  group('メンバーから外された時', () {
    testWidgets('参加先が一覧に届いた後に外されたら、自分のグループへ戻る', (tester) async {
      final streams = await _pumpHome(tester);
      await _submitInvitationCode(tester);
      await tester.pageBack();
      streams.userGroups.add([_soloGroup, _joinedGroup]);
      await tester.pumpAndSettle();

      streams.userGroups.add([_soloGroup]);
      await tester.pumpAndSettle();

      expect(_currentGroupID(tester), _soloGroup.id);
    });

    testWidgets('グループ一覧がホームを覆っている間に、参加先が一覧に届いてから外されたら、ホームに戻った時に自分のグループへ戻る', (tester) async {
      final streams = await _pumpHome(tester);
      await _submitInvitationCode(tester);
      streams.userGroups.add([_soloGroup, _joinedGroup]);
      streams.userGroups.add([_soloGroup]);
      await tester.pumpAndSettle();

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(_currentGroupID(tester), _soloGroup.id);
    });

    testWidgets('参加の完了より先に参加先が一覧に届いていて、ホームに戻る前に外されたら、ホームに戻った時に自分のグループへ戻る', (tester) async {
      final streams = await _pumpHome(tester);
      streams.userGroups.add([_soloGroup, _joinedGroup]);
      await tester.pumpAndSettle();
      await _submitInvitationCode(tester);
      streams.userGroups.add([_soloGroup]);
      await tester.pumpAndSettle();

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(_currentGroupID(tester), _soloGroup.id);
    });

    testWidgets('参加先が一覧に一度も届かないまま外されたら、既定のグループの変化で自分のグループへ戻る', (tester) async {
      final streams = await _pumpHome(tester);
      await _submitInvitationCode(tester);
      streams.appUser.add(_appUser(defaultGroupID: _joinedGroup.id));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(_currentGroupID(tester), _joinedGroup.id);

      // removeGroupMember は、外したグループが既定だった利用者の既定を、残りのグループに書き換える
      streams.appUser.add(_appUser(defaultGroupID: _soloGroup.id));
      await tester.pumpAndSettle();

      expect(_currentGroupID(tester), _soloGroup.id);
    });

    testWidgets('この起動で参加したのではないグループから外されたら、自分のグループへ戻る', (tester) async {
      final streams = await _pumpHome(tester);
      streams.userGroups.add([_soloGroup, _joinedGroup]);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, _joinedGroup.name!));
      await tester.pumpAndSettle();
      expect(_currentGroupID(tester), _joinedGroup.id);

      streams.userGroups.add([_soloGroup]);
      await tester.pumpAndSettle();

      expect(_currentGroupID(tester), _soloGroup.id);
    });
  });
}
