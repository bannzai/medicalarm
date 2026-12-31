import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/firebase_core_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:medicalarm/utils/auth/account_link.dart';

/// GoogleService-Info.plist の CLIENT_ID の有無だけを変えられる Firebase
class _FakeFirebase extends FirebasePlatform {
  _FakeFirebase({required this.iosClientID});

  /// GoogleService-Info.plist の CLIENT_ID。null は CLIENT_ID が無い設定を表す
  final String? iosClientID;

  @override
  FirebaseAppPlatform app([String name = defaultFirebaseAppName]) => FirebaseAppPlatform(
    name,
    FirebaseOptions(apiKey: 'apiKey', appId: 'appId', messagingSenderId: 'senderId', projectId: 'projectId', iosClientId: iosClientID),
  );
}

void main() {
  final throwsClientConfigurationError = throwsA(
    isA<GoogleSignInException>().having((e) => e.code, 'code', GoogleSignInExceptionCode.clientConfigurationError),
  );

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    Firebase.delegatePackingProperty = null;
  });

  test('iOS で CLIENT_ID が無い時は、ネイティブのサインインを呼ばずに設定不足のエラーを投げる', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    Firebase.delegatePackingProperty = _FakeFirebase(iosClientID: null);

    await expectLater(GoogleAccountLink().call(), throwsClientConfigurationError);
  });

  // 以下の 2 件は、テストでは実装が登録されていない google_sign_in が投げる UnimplementedError で、サインインの呼び出しまで進んだことを確かめる
  test('iOS で CLIENT_ID がある時は、サインインの呼び出しまで進む', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    Firebase.delegatePackingProperty = _FakeFirebase(iosClientID: 'client-id');

    await expectLater(GoogleAccountLink().call(), throwsUnimplementedError);
  });

  test('Android では iOS の CLIENT_ID が無くても、サインインの呼び出しまで進む', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    Firebase.delegatePackingProperty = _FakeFirebase(iosClientID: null);

    await expectLater(GoogleAccountLink().call(), throwsUnimplementedError);
  });
}
