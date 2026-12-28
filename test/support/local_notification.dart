import 'package:medicalarm/utils/local_notification/client.dart';

/// ローカル通知プラグインに触れないテスト用の RegisterReminderLocalNotification。
class FakeRegisterReminderLocalNotification extends RegisterReminderLocalNotification {
  FakeRegisterReminderLocalNotification(super.ref);

  @override
  Future<void> call() async {}
}
