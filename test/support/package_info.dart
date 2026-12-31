import 'package:package_info_plus/package_info_plus.dart';

/// 端末に入っているアプリのバージョンを [version] にする
void setAppVersion({required String version}) {
  PackageInfo.setMockInitialValues(appName: 'medicalarm', packageName: 'medicalarm', version: version, buildNumber: '1', buildSignature: '');
}
