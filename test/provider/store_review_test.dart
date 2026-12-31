import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicalarm/entity/medication_history.dart';
import 'package:medicalarm/features/resolver/database.dart';
import 'package:medicalarm/provider/medication_history.dart';
import 'package:medicalarm/provider/store_review.dart';
import 'package:medicalarm/utils/analytics/error.dart';
import 'package:medicalarm/utils/date_time/date_time_ext.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import '../support/error_logger.dart';
import '../support/in_app_review.dart';
import '../support/medicine.dart';
import '../support/package_info.dart';

/// テストの間の現在時刻。1 日の途中で、前後の日と月をまたがない時刻にする
final _now = DateTime(2026, 12, 29, 9, 30);

/// [recordedDateTime] に記録した take。[scheduledRecordedDate] を省くと、記録した日の予定への記録になる。
/// [userID] と [recordedByUserID] の既定値は、日数を数える対象になる本人の uid ([StoreReviewRequest.userID] に渡す値) に合わせる
MedicationHistory _buildTake({
  required DateTime recordedDateTime,
  String userID = 'user-a',
  String? recordedByUserID = 'user-a',
  DateTime? scheduledRecordedDate,
}) {
  return MedicationHistory(
    id: 'take-$userID-${recordedDateTime.toIso8601String()}',
    userID: userID,
    recordedByUserID: recordedByUserID,
    medicine: buildMedicine(),
    actionKind: MedicationHistoryActionKind.take,
    action: MedicationHistoryAction.take(
      medicationSchedule: medicationSchedule,
      scheduledRecordedDate: scheduledRecordedDate ?? recordedDateTime.date(),
    ),
    memo: '',
    recordedDateTime: recordedDateTime,
    scheduledRecordedDate: scheduledRecordedDate ?? recordedDateTime.date(),
    ttlExpiresDateTime: DateTime(2027, 12, 29),
  );
}

/// [take] を取り消した記録
MedicationHistory _buildRevert({required MedicationHistory take}) {
  return take.copyWith(
    id: '${take.id}-revert',
    actionKind: MedicationHistoryActionKind.revert,
    action: MedicationHistoryAction.revert(takeAction: take, medicationSchedule: medicationSchedule),
  );
}

/// 今日の [daysAgo] 日前に本人が記録した take
MedicationHistory _buildTakeDaysAgo(int daysAgo) => _buildTake(recordedDateTime: _now.addDays(-daysAgo));

/// [medicationHistories] のうち、求められた時刻以降に記録されたものを返す [RecentMedicationHistoriesFetch]
class _FakeRecentMedicationHistoriesFetch implements RecentMedicationHistoriesFetch {
  /// 保存されている服薬記録
  List<MedicationHistory> medicationHistories = [];

  /// [call] が投げる例外。null なら成功する
  Object? errorToThrow;

  /// [call] が呼ばれた時に実行する処理。取得を待つ間の変化の再現に使う
  void Function()? onCall;

  @override
  GroupDatabase get database => throw UnimplementedError();

  @override
  Future<List<MedicationHistory>> call({required DateTime recordedSinceDateTime}) async {
    onCall?.call();
    final errorToThrow = this.errorToThrow;
    if (errorToThrow != null) {
      throw errorToThrow;
    }
    return medicationHistories.where((history) => !history.recordedDateTime.isBefore(recordedSinceDateTime)).toList();
  }
}

/// 値の書き込みがいつも失敗する SharedPreferences の保存先
class _FailingSharedPreferencesStore extends InMemorySharedPreferencesStore {
  _FailingSharedPreferencesStore() : super.empty();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async => false;
}

/// 値を書き込む時に [onSetValue] を実行する SharedPreferences の保存先。保存を待つ間の変化の再現に使う
class _CallbackSharedPreferencesStore extends InMemorySharedPreferencesStore {
  /// 値の書き込みの途中で実行する処理
  final void Function() onSetValue;

  _CallbackSharedPreferencesStore({required this.onSetValue}) : super.empty();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    onSetValue();
    return super.setValue(valueType, key, value);
  }
}

void main() {
  late RecordingInAppReview inAppReview;
  late _FakeRecentMedicationHistoriesFetch recentMedicationHistoriesFetch;
  late RecordingErrorLogger recordingErrorLogger;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    fixedNowForTesting = _now;
    SharedPreferences.setMockInitialValues({});
    setAppVersion(version: '202612.29.000000');
    inAppReview = RecordingInAppReview();
    recentMedicationHistoriesFetch = _FakeRecentMedicationHistoriesFetch()
      ..medicationHistories = [_buildTakeDaysAgo(2), _buildTakeDaysAgo(1), _buildTakeDaysAgo(0)];
    final originalErrorLogger = errorLogger;
    recordingErrorLogger = RecordingErrorLogger();
    errorLogger = recordingErrorLogger;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      fixedNowForTesting = null;
      errorLogger = originalErrorLogger;
    });
  });

  /// 服薬の記録の直後の判定を 1 回行う。既定は、書き込みがすぐ終わり、チェックした行が表示されたままのリリースビルド
  Future<void> request({bool isReleaseMode = true, DateTime? checkedDateTime, bool Function()? isCheckedRowShown}) {
    return StoreReviewRequest(
      recentMedicationHistoriesFetch: recentMedicationHistoriesFetch,
      userID: 'user-a',
      isReleaseMode: isReleaseMode,
      inAppReview: inAppReview,
    ).call(checkedDateTime: checkedDateTime ?? _now, isCheckedRowShown: isCheckedRowShown ?? () => true);
  }

  group('頼む回数', () {
    test('3 日続けて本人の記録があると 1 回だけ頼み、同じバージョンの 2 回目以降は頼まない', () async {
      await request();
      expect(inAppReview.requestReviewCallCount, 1);

      await request();
      await request();
      expect(inAppReview.requestReviewCallCount, 1);
      expect(recordingErrorLogger.recordedErrors, isEmpty);
    });

    test('バージョンが変わると再び 1 回だけ頼む', () async {
      await request();
      setAppVersion(version: '202701.15.000000');
      await request();
      await request();

      expect(inAppReview.requestReviewCallCount, 2);
    });

    test('続けて記録して判定が並んで走っても 1 回だけ頼む', () async {
      await Future.wait([request(), request(), request()]);

      expect(inAppReview.requestReviewCallCount, 1);
    });
  });

  group('服薬の記録が続いている日数', () {
    test('記録が無いと頼まない', () async {
      recentMedicationHistoriesFetch.medicationHistories = [];
      await request();

      expect(inAppReview.requestReviewCallCount, 0);
    });

    test('記録が 2 日しか続いていないと頼まない', () async {
      recentMedicationHistoriesFetch.medicationHistories = [_buildTakeDaysAgo(1), _buildTakeDaysAgo(0)];
      await request();

      expect(inAppReview.requestReviewCallCount, 0);
    });

    test('3 日分の記録があっても、間の日が抜けていると頼まない', () async {
      recentMedicationHistoriesFetch.medicationHistories = [_buildTakeDaysAgo(3), _buildTakeDaysAgo(2), _buildTakeDaysAgo(0)];
      await request();

      expect(inAppReview.requestReviewCallCount, 0);
    });

    test('一昨日と昨日の記録があっても、今日の記録が無いと頼まない', () async {
      recentMedicationHistoriesFetch.medicationHistories = [_buildTakeDaysAgo(2), _buildTakeDaysAgo(1)];

      await request();

      expect(inAppReview.requestReviewCallCount, 0);
    });

    test('一昨日の 0 時ちょうどの記録は数え、その 1 秒前の記録は数えない', () async {
      final dayBeforeYesterday = DateTime(2026, 12, 27);
      recentMedicationHistoriesFetch.medicationHistories = [
        _buildTake(recordedDateTime: dayBeforeYesterday.subtract(const Duration(seconds: 1))),
        _buildTakeDaysAgo(1),
        _buildTakeDaysAgo(0),
      ];
      await request();
      expect(inAppReview.requestReviewCallCount, 0);

      recentMedicationHistoriesFetch.medicationHistories = [
        _buildTake(recordedDateTime: dayBeforeYesterday),
        _buildTakeDaysAgo(1),
        _buildTakeDaysAgo(0),
      ];
      await request();
      expect(inAppReview.requestReviewCallCount, 1);
    });

    test('取り消した記録しか無い日があると頼まない', () async {
      final revertedTake = _buildTakeDaysAgo(1);
      recentMedicationHistoriesFetch.medicationHistories = [
        _buildTakeDaysAgo(2),
        revertedTake,
        _buildRevert(take: revertedTake),
        _buildTakeDaysAgo(0),
      ];
      await request();

      expect(inAppReview.requestReviewCallCount, 0);
    });

    test('ほかのメンバーの記録しか無い日があると頼まない', () async {
      recentMedicationHistoriesFetch.medicationHistories = [
        _buildTakeDaysAgo(2),
        _buildTake(recordedDateTime: _now.addDays(-1), userID: 'user-b', recordedByUserID: 'user-b'),
        _buildTakeDaysAgo(0),
      ];
      await request();

      expect(inAppReview.requestReviewCallCount, 0);
    });

    test('作成者と記録者が違う記録は、記録者が本人なら数え、ほかのメンバーなら数えない', () async {
      recentMedicationHistoriesFetch.medicationHistories = [
        _buildTakeDaysAgo(2),
        _buildTake(recordedDateTime: _now.addDays(-1), recordedByUserID: 'user-b'),
        _buildTakeDaysAgo(0),
      ];
      await request();
      expect(inAppReview.requestReviewCallCount, 0);

      recentMedicationHistoriesFetch.medicationHistories = [
        _buildTakeDaysAgo(2),
        _buildTake(recordedDateTime: _now.addDays(-1), userID: 'user-b'),
        _buildTakeDaysAgo(0),
      ];
      await request();
      expect(inAppReview.requestReviewCallCount, 1);
    });

    test('記録者の無い旧データは、作成者が本人なら数え、ほかのメンバーなら数えない', () async {
      recentMedicationHistoriesFetch.medicationHistories = [
        _buildTakeDaysAgo(2),
        _buildTake(recordedDateTime: _now.addDays(-1), userID: 'user-b', recordedByUserID: null),
        _buildTakeDaysAgo(0),
      ];
      await request();
      expect(inAppReview.requestReviewCallCount, 0);

      recentMedicationHistoriesFetch.medicationHistories = [
        _buildTakeDaysAgo(2),
        _buildTake(recordedDateTime: _now.addDays(-1), recordedByUserID: null),
        _buildTakeDaysAgo(0),
      ];
      await request();
      expect(inAppReview.requestReviewCallCount, 1);
    });

    test('過去の日の予定を今日まとめて記録しても、記録した日は 1 日なので頼まない', () async {
      recentMedicationHistoriesFetch.medicationHistories = [
        for (var daysAgo = 0; daysAgo < 3; daysAgo++)
          _buildTake(
            recordedDateTime: _now.subtract(Duration(minutes: daysAgo)),
            scheduledRecordedDate: _now.date().addDays(-daysAgo),
          ),
      ];
      await request();

      expect(inAppReview.requestReviewCallCount, 0);
    });
  });

  group('頼まない場面', () {
    test('リリースビルドでなければ頼まない', () async {
      await request(isReleaseMode: false);

      expect(inAppReview.requestReviewCallCount, 0);
    });

    test('iOS 以外では頼まない', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await request();

      expect(inAppReview.requestReviewCallCount, 0);
    });

    test('チェックした行が隠れているか取り消されていると頼まず、次の記録で頼む', () async {
      await request(isCheckedRowShown: () => false);
      expect(inAppReview.requestReviewCallCount, 0);

      await request();
      expect(inAppReview.requestReviewCallCount, 1);
    });

    test('保存を待つ間にチェックした行が隠れたら頼まず、同じバージョンの次の記録で頼む', () async {
      var isCheckedRowShown = true;
      SharedPreferencesStorePlatform.instance = _CallbackSharedPreferencesStore(onSetValue: () => isCheckedRowShown = false);
      await request(isCheckedRowShown: () => isCheckedRowShown);
      expect(inAppReview.requestReviewCallCount, 0);

      await request();
      expect(inAppReview.requestReviewCallCount, 1);
    });

    test('服薬記録の取得を待つ間に日付が変わったら頼まない', () async {
      final checkedDateTime = DateTime(2026, 12, 29, 23, 59, 59);
      fixedNowForTesting = checkedDateTime;
      recentMedicationHistoriesFetch.onCall = () => fixedNowForTesting = DateTime(2026, 12, 30, 0, 0, 1);
      await request(checkedDateTime: checkedDateTime);

      expect(inAppReview.requestReviewCallCount, 0);
    });

    test('チェックしてから 10 秒までは頼み、過ぎていたら頼まず次の記録に回す', () async {
      await request(checkedDateTime: _now.subtract(const Duration(seconds: 10, milliseconds: 1)));
      expect(inAppReview.requestReviewCallCount, 0);

      await request(checkedDateTime: _now.subtract(const Duration(seconds: 10)));
      expect(inAppReview.requestReviewCallCount, 1);
    });
  });

  group('失敗', () {
    test('頼んだバージョンは、ダイアログを求める前に保存されている', () async {
      final savedValues = <Object?>[];
      inAppReview.onRequestReview = () async {
        savedValues.addAll((await SharedPreferencesStorePlatform.instance.getAll()).values);
      };
      await request();

      expect(savedValues, ['202612.29.000000']);
    });

    test('求める処理が例外を投げても呼び出し元へ投げず、同じバージョンではもう頼まない', () async {
      inAppReview.onRequestReview = () async => throw Exception('request review failed');
      await request();
      await request();

      expect(inAppReview.requestReviewCallCount, 1);
      expect(recordingErrorLogger.recordedErrors.map((error) => error.toString()), ['Exception: request review failed']);
    });

    test('頼んだバージョンを保存できなければ頼まない', () async {
      SharedPreferencesStorePlatform.instance = _FailingSharedPreferencesStore();
      await request();

      expect(inAppReview.requestReviewCallCount, 0);
      expect(recordingErrorLogger.recordedErrors, [isA<StateError>()]);
    });

    test('服薬記録を取得できなければ頼まず、次の記録で頼む', () async {
      recentMedicationHistoriesFetch.errorToThrow = Exception('fetch failed');
      await request();
      expect(inAppReview.requestReviewCallCount, 0);
      expect(recordingErrorLogger.recordedErrors, hasLength(1));

      recentMedicationHistoriesFetch.errorToThrow = null;
      await request();
      expect(inAppReview.requestReviewCallCount, 1);
    });
  });
}
