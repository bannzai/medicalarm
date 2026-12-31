import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicalarm/features/group/invitation_code_dialog.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// 招待コードの有効期限が、端末のタイムゾーンの時刻で表示されることを検証する (#754)。
///
/// DateTime.toLocal はテストを動かすマシンのタイムゾーンに従い、UTC の CI では変換の有無が表示に出ない。
/// TZDateTime.toLocal は setLocalLocation で決めたタイムゾーンに従うため、どのマシンでも端末が日本の時を再現できる。
void main() {
  setUp(() {
    tz_data.initializeTimeZones();
    final previousLocation = tz.local;
    addTearDown(() => tz.setLocalLocation(previousLocation));
    tz.setLocalLocation(tz.getLocation('Asia/Tokyo'));
  });

  testWidgets('端末のタイムゾーンが日本の時、UTC の期限を日本時間で表示する', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showInvitationCodeDialog(context, invitationCode: 'ABCDEFGH', expiresDateTime: tz.TZDateTime.utc(2027, 1, 6, 23, 6)),
            child: const Text('ダイアログを開く'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ダイアログを開く'));
    await tester.pumpAndSettle();

    expect(find.textContaining('2027/01/07 08:06'), findsOneWidget);
  });
}
