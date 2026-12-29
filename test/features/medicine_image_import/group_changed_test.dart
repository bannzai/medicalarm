// importMedicinesFromImage のウィジェットテスト (#733)。
// 画像からの登録の途中で表示中のグループが変わり、呼び出し元のボタンが破棄された時に、
// どちらのグループにも登録せず、中止したことを表示することを検証する。
// 実際の服薬画面は、グループの切り替えで薬の一覧を読み直す間に本文 (ボタンを含む) が作り直されるため、
// テストではグループ ID を key にしたボタンで同じ破棄の順番を作る。

import 'dart:async';
import 'dart:io';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:medicalarm/features/localization/l.dart';
import 'package:medicalarm/features/medicine_image_import/import_from_image.dart';
import 'package:medicalarm/features/resolver/database.dart';
import 'package:medicalarm/provider/app_user.dart';
import 'package:medicalarm/provider/current_group_id.dart';
import 'package:medicalarm/provider/medicine.dart';
import 'package:medicalarm/utils/local_notification/client.dart';
import 'package:medicalarm/utils/purchase/purchase.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

import '../../support/customer_info.dart';
import '../../support/local_notification.dart';
import 'group_changed_test.mocks.dart';

/// image_picker が画像の選択に使う platform channel。テストで選択の結果を返すために差し替える。
const _imagePickerChannel = MethodChannel('plugins.flutter.io/image_picker');

/// 押すと [importMedicinesFromImage] を始めるボタン。服薬画面の「薬を登録」のボタンの代わり。
class _ImportButton extends HookConsumerWidget {
  const _ImportButton({super.key, required this.firebaseFunctions});

  /// 読み取りに使う Cloud Functions。テストのモックを渡す。
  final FirebaseFunctions firebaseFunctions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isImporting = useState(false);
    return TextButton(
      onPressed: () =>
          importMedicinesFromImage(context: context, ref: ref, firebaseFunctions: firebaseFunctions, medicines: const [], isImporting: isImporting),
      child: const Text('import'),
    );
  }
}

@GenerateNiceMocks([MockSpec<FirebaseFunctions>(), MockSpec<HttpsCallable>(), MockSpec<HttpsCallableResult<dynamic>>(), MockSpec<MedicineAdd>()])
void main() {
  late MockFirebaseFunctions firebaseFunctions;
  late MockHttpsCallable httpsCallable;
  late MockHttpsCallableResult httpsCallableResult;
  late MockMedicineAdd medicineAdd;
  late Directory temporaryDirectory;
  late Completer<HttpsCallableResult<dynamic>> readCompleter;
  late bool isReadStarted;
  late ProviderContainer container;

  setUp(() {
    firebaseFunctions = MockFirebaseFunctions();
    httpsCallable = MockHttpsCallable();
    httpsCallableResult = MockHttpsCallableResult();
    medicineAdd = MockMedicineAdd();
    readCompleter = Completer();
    isReadStarted = false;
    when(firebaseFunctions.httpsCallable(any)).thenReturn(httpsCallable);
    // 読み取り (generateMedicinesFromImage) は readCompleter を完了するまで終わらない
    when(httpsCallable.call(any)).thenAnswer((_) {
      isReadStarted = true;
      return readCompleter.future;
    });
    // 型は実機の cloud_functions が返す Map<Object?, Object?> に合わせる (consent_test と同じ)
    when(httpsCallableResult.data).thenAnswer(
      (_) => <Object?, Object?>{
        'result': 'OK',
        'data': <Object?, Object?>{
          'medicines': <Object?>[
            <Object?, Object?>{'name': 'ロキソニン', 'schedules': <Object?>[]},
          ],
        },
      },
    );
    when(medicineAdd.database).thenReturn(GroupDatabase(groupID: 'group-a'));

    temporaryDirectory = Directory.systemTemp.createTempSync('group_changed_test');
    // base64CompressImage が実際にデコードできる画像を、画像の選択の結果として返す
    final imageFile = File('${temporaryDirectory.path}/image.png')..writeAsBytesSync(img.encodePng(img.Image(width: 4, height: 4)));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_imagePickerChannel, (call) async => imageFile.path);

    container = ProviderContainer(
      overrides: [
        customerInfoProvider.overrideWith((ref) => Stream.value(freeCustomerInfo())),
        appUserIDProvider.overrideWithValue('test-user'),
        medicineAddProvider.overrideWithValue(medicineAdd),
        registerReminderLocalNotificationProvider.overrideWith((ref) => FakeRegisterReminderLocalNotification(ref)),
      ],
    );
    container.read(currentGroupIDProvider.notifier).update('group-a');
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_imagePickerChannel, null);
    container.dispose();
    temporaryDirectory.deleteSync(recursive: true);
  });

  /// 表示中のグループ ID を key にしたボタンを pump する。グループが変わるとボタンは破棄され、別のボタンに作り直される。
  Future<void> pumpPage(WidgetTester tester) async {
    // customerInfoProvider の Stream の値を、最初の ref.read より前に届けておく
    container.listen(customerInfoProvider, (_, __) {});
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => _ImportButton(key: ValueKey(ref.watch(currentGroupIDProvider)), firebaseFunctions: firebaseFunctions),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// [condition] が true になるまで待つ。
  /// base64CompressImage のファイル読み込みは実際の I/O のため、実時間を進める runAsync と fake async を進める pump を交互に行う。
  /// 満たされない不具合でテストが止まらないよう、待つのは最大 5 秒 (10ms × 500 回) にする
  Future<void> pumpUntil({required WidgetTester tester, required bool Function() condition}) async {
    for (var i = 0; i < 500 && !condition(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  /// ボタンを押し、画像を選び、送信を許可して、読み取りが始まるまで進める。
  Future<void> startReading(WidgetTester tester) async {
    await tester.tap(find.text('import'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(L.photoLibrary));
    await tester.pumpAndSettle();
    await tester.tap(find.text(L.send));
    await pumpUntil(tester: tester, condition: () => isReadStarted);
    expect(isReadStarted, isTrue);
  }

  /// 表示中のグループを切り替え、呼び出し元のボタンが破棄されたことを確かめる。
  Future<void> switchGroup(WidgetTester tester) async {
    final buttonElement = tester.element(find.byType(_ImportButton));
    container.read(currentGroupIDProvider.notifier).update('group-b');
    await tester.pump();
    expect(buttonElement.mounted, isFalse);
  }

  testWidgets('読み取り中にグループを切り替えると、登録せずに中止したことを表示する', (tester) async {
    await pumpPage(tester);
    await startReading(tester);

    await switchGroup(tester);
    readCompleter.complete(httpsCallableResult);
    await pumpUntil(tester: tester, condition: () => find.text(L.medicineImageImportGroupChangedError).evaluate().isNotEmpty);

    expect(find.text(L.medicineImageImportGroupChangedError), findsOneWidget);
    expect(find.text(L.medicineImageImportReviewTitle), findsNothing);
    verifyNever(medicineAdd.callAll(medicineInputs: anyNamed('medicineInputs')));
  });

  testWidgets('候補の確認中にグループを切り替えて登録を押すと、登録せずに中止したことを表示する', (tester) async {
    await pumpPage(tester);
    await startReading(tester);
    readCompleter.complete(httpsCallableResult);
    await pumpUntil(tester: tester, condition: () => find.text(L.medicineImageImportReviewTitle).evaluate().isNotEmpty);
    expect(find.text(L.medicineImageImportReviewTitle), findsOneWidget);

    await switchGroup(tester);
    await tester.tap(find.text(L.medicineImageImportAddCount(1)));
    await pumpUntil(tester: tester, condition: () => find.text(L.medicineImageImportGroupChangedError).evaluate().isNotEmpty);

    expect(find.text(L.medicineImageImportGroupChangedError), findsOneWidget);
    verifyNever(medicineAdd.callAll(medicineInputs: anyNamed('medicineInputs')));
  });
}
