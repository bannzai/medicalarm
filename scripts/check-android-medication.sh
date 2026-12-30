#!/bin/bash
# Android のエミュレータで、起動・薬の登録・一覧・服薬の記録・履歴と、登録した時刻の通知・端末の再起動後の通知を確かめる (#716)。
# 前提: 作り捨てのエミュレータが 1 台だけ起動していて (言語・時刻・タイムゾーンを変え、再起動もする)、google_apis のイメージで adb root を使える。
#   APK は --dart-define=USE_FIREBASE_EMULATOR=true でビルドし、Firebase Emulator が動いている。
# 使い方: check-android-medication.sh <APK> <スクリーンショットと logcat の出力先>
# 終了コード: 0 = 全部を確かめた / 0 以外 = 途中の画面か通知が出なかった
set -euo pipefail

output_dir=$2
scripts_dir=$(cd "$(dirname "$0")" && pwd)

mkdir -p "$output_dir"

# 端末の logcat を $output_dir に書き出す。失敗しても終了コードを変えない。
save_logcat() {
  adb logcat -d > "$output_dir/medication-logcat.txt" || true
}
trap save_logcat EXIT

# adbd を root で動かし直す。端末の時刻とタイムゾーンの変更に要る
restart_adb_as_root() {
  adb root
  # adbd が止まる前の接続を wait-for-device が見ないための待ち
  sleep 4
  adb wait-for-device
}

# 端末の起動が終わるまで待つ。終わらない時は、呼び出し元の CI の時間切れで止まる。
wait_for_boot() {
  until [ "$(adb shell getprop sys.boot_completed | tr -d '\r')" = 1 ]; do
    # 起動は数十秒かかるため、adb を連続で呼ばない程度の短さで足りる
    sleep 2
  done
}

# 端末のタイムゾーンを日本時間にする。
set_timezone_to_tokyo() {
  adb shell setprop persist.sys.timezone Asia/Tokyo
  adb shell service call alarm 3 s16 Asia/Tokyo
}

# 端末の時刻を、端末の今日の $1 (HHMM.SS) にする。
set_time_today() {
  adb shell date "$(adb shell date +%m%d | tr -d '\r')${1%.*}$(adb shell date +%Y | tr -d '\r').${1#*.}"
}

# 服薬の通知が日本時間の $2 (HHMM) に出たことを確かめ、通知の一覧を $1.png に撮る。
check_notification() {
  local posted_at
  adb shell dumpsys notification --noredact > "$output_dir/$1.txt"
  adb shell cmd statusbar expand-notifications
  # 一覧が開く動きの待ち
  sleep 2
  adb exec-out screencap -p > "$output_dir/$1.png"
  adb shell cmd statusbar collapse
  # アプリの通知 1 件分の項目が入る行数だけを読み、題が合う通知の、出た時刻 (ミリ秒) を取り出す
  posted_at=$(grep -A 40 "NotificationRecord.*com.bannzai.medicalarm" "$output_dir/$1.txt" |
    awk -F '[=/]' '/ when=/ { posted_at = $2 } /android.title=.*薬の時間です/ { print posted_at; exit }' || true)
  if [ -z "$posted_at" ]; then
    echo "服薬の通知が出ていません ($1)" >&2
    exit 1
  fi
  if [ "$(TZ=Asia/Tokyo date -d "@$((posted_at / 1000))" +%H%M)" != "$2" ]; then
    echo "服薬の通知が、登録した時刻 $2 ではなく $(TZ=Asia/Tokyo date -d "@$((posted_at / 1000))" +%H:%M:%S) に出ています ($1)" >&2
    exit 1
  fi
}

restart_adb_as_root
adb shell "setprop persist.sys.locale ja-JP; stop; start"
# 画面側の再起動が始まる前の boot_completed を読まないための待ち
sleep 25
wait_for_boot
set_timezone_to_tokyo
adb shell settings put global auto_time 0
# アプリは登録した時に過ぎている時刻の通知を予約しないため、19:00 より前にしてから登録する
set_time_today 1200.00
# 確認の途中で画面が消えない長さ (30 分)
adb shell settings put system screen_off_timeout 1800000

bash "$scripts_dir/check-android-launch.sh" "$1" "$output_dir"

python3 "$scripts_dir/android_ui.py" "$output_dir" \
  tap:はじめる tap:たまにある 'tap:^自分' tap:2回 'tap:1〜2種類' tap:プランを始める 'tap:^閉じる$' \
  see:最初の薬を登録 'tap:^薬を登録$' 'tap:^EDIT$' text:TestMed see:TestMed shot:form 'tap:^完了$' see:TestMed 'tap:^保存$' \
  'see:タブ: 1/4' see:TestMed shot:record tap:薬を編集 see:薬一覧 see:TestMed shot:list back
# 08:00 の薬のチェックボックス。文字を持たず探せないため、既定の画面 (320x640) の座標で押す
adb shell input tap 49 327
python3 "$scripts_dir/android_ui.py" "$output_dir" see:服用済 shot:checked 'tap:タブ: 2/4' see:服薬履歴 see:TestMed shot:history

adb shell input keyevent 3
set_time_today 1859.50
# 画面の上に出る表示は数秒で消えるため、19:00 をまたぐ間、続けて撮る
for index in $(seq -w 1 16); do
  # 数秒で消える表示を撮り逃さない間隔
  sleep 1
  adb exec-out screencap -p > "$output_dir/heads-up-$index.png"
done
check_notification notification 1900

# アプリを開かずに、再起動の後も予約が残ることを確かめる
adb reboot
# 再起動が始まる前の接続を wait-for-device が見ないための待ち
sleep 10
adb wait-for-device
wait_for_boot
# 起動完了の知らせがアプリに届き、予約し直すまでの余裕
sleep 30
restart_adb_as_root
# 再起動でタイムゾーンと時刻が元に戻るため、登録した時のタイムゾーンで 08:00 の直前にする
set_timezone_to_tokyo
adb shell date "$(date -d "$(adb shell date +%Y-%m-%d | tr -d '\r') tomorrow" +%m%d0759%Y).50"
# 08:00 までの 10 秒に、通知が出るまでの余裕を足す
sleep 30
check_notification notification-after-reboot 0800
echo "薬の登録・記録と、登録した時刻・再起動後の通知を確かめました"
