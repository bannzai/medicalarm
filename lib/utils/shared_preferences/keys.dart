extension BoolKey on String {
  /// DEBUG ビルドの開発者メニューで、次の匿名サインインを返らないものに差し替えて時間切れにする予約 (#658)。
  /// E2E (maestro/flows/sign_in_retry.yaml) が、起動直後の待ちで再試行の画面を押す分岐を通すために使う。
  static const String debugSignInAnonymouslyTimeoutReserved = 'debugSignInAnonymouslyTimeoutReserved';
}

extension StringKey on String {
  static const String lastSignInFirebaseAuthUserID = 'lastSignInFirebaseAuthUserID';

  /// ユーザー・グループごとの仮設定を保存するキーの接頭辞。
  static const String onboardingMedicationPlan = 'onboardingMedicationPlan';

  /// ストアの評価を最後に頼んだアプリのバージョン (#723)。
  /// 同じバージョンで 2 回以上頼まないために使用。
  static const String storeReviewRequestedVersion = 'storeReviewRequestedVersion';
}

extension ReleaseNoteKey on String {}

extension IntKey on String {}

extension DoubleKey on String {
  /// 起動時の機能要望ダイアログを最後に表示した時刻（epoch 秒）。
  /// 30日以内の再表示を抑止するために使用。
  static const String featureRequestPromptLastShownEpochSeconds = 'featureRequestPromptLastShownEpochSeconds';
}
