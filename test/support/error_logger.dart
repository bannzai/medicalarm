import 'package:medicalarm/utils/analytics/error.dart';

/// 受けた失敗を送信せずに記録する [ErrorLogger]
class RecordingErrorLogger implements ErrorLogger {
  /// [recordError] に渡された例外。記録された順に並ぶ
  final recordedErrors = <Object?>[];

  @override
  void recordError(dynamic exception, StackTrace? stack) => recordedErrors.add(exception);

  @override
  void log(String message) {}
}
