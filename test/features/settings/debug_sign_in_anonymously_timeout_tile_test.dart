import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:medicalarm/features/settings/components/debug_sign_in_anonymously_timeout_tile.dart';
import 'package:medicalarm/provider/shared_preferences.dart';
import 'package:medicalarm/utils/shared_preferences/keys.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// [sharedPreferencesValues] を保存した SharedPreferences で DebugSignInAnonymouslyTimeoutTile を描画し、その SharedPreferences を返す。
Future<SharedPreferences> _pumpTile(WidgetTester tester, {required Map<String, Object> sharedPreferencesValues}) async {
  SharedPreferences.setMockInitialValues(sharedPreferencesValues);
  final sharedPreferences = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWith((ref) => sharedPreferences)],
      child: const MaterialApp(home: Scaffold(body: DebugSignInAnonymouslyTimeoutTile())),
    ),
  );
  return sharedPreferences;
}

void main() {
  // E2E (maestro/flows/sign_in_retry.yaml) は「Reserved」が出たことで予約を確かめてから起動し直す (#658)。
  group('DebugSignInAnonymouslyTimeoutTile', () {
    testWidgets('押すと次の匿名サインインの時間切れを予約し、予約済みと表示する', (tester) async {
      final sharedPreferences = await _pumpTile(tester, sharedPreferencesValues: {});
      expect(find.text('Reserved'), findsNothing);

      await tester.tap(find.text('Time out next anonymous sign-in'));
      await tester.pump();

      expect(sharedPreferences.getBool(BoolKey.debugSignInAnonymouslyTimeoutReserved), isTrue);
      expect(find.text('Reserved'), findsOneWidget);
    });

    testWidgets('予約した後に開き直すと、押さなくても予約済みと表示する', (tester) async {
      await _pumpTile(tester, sharedPreferencesValues: {BoolKey.debugSignInAnonymouslyTimeoutReserved: true});

      expect(find.text('Reserved'), findsOneWidget);
    });
  });
}
