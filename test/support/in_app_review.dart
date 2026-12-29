import 'package:in_app_review/in_app_review.dart';

/// 評価のダイアログを出さず、表示を求められた回数を数える [InAppReview]
class RecordingInAppReview implements InAppReview {
  /// [requestReview] が呼ばれた回数。失敗した時も数える
  int requestReviewCallCount = 0;

  /// [requestReview] が呼ばれた時に実行する処理。求められた時点の状態の確認と、求める処理の失敗の再現に使う
  Future<void> Function()? onRequestReview;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> openStoreListing({String? appStoreId, String? microsoftStoreId}) => throw UnimplementedError();

  @override
  Future<void> requestReview() async {
    requestReviewCallCount += 1;
    await onRequestReview?.call();
  }
}
