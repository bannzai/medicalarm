#!/bin/bash
# Android のエミュレータに APK を入れて開き、最初の画面 (オンボーディングの「はじめる」) が出ることを確かめる。
# ビルドの成功だけでは、起動した直後に落ちる不具合 (#716) に気づけないため。
# 前提: エミュレータが 1 台だけ起動している。APK を --dart-define=USE_FIREBASE_EMULATOR=true でビルドした時は、Firebase Emulator が動いている。
# 使い方: check-android-launch.sh <APK> <スクリーンショットと logcat の出力先>
# 環境変数 OMIT_LOGCAT=true の時は、logcat をファイルにも標準エラーにも出さない (logcat.txt は空になる)。
# 終了コード: 0 = 最初の画面が出た / 1 = 落ちた、または開始から 180 秒以内に出なかった
set -euo pipefail

output_dir=$2
package=com.bannzai.medicalarm

mkdir -p "$output_dir"

# 端末の logcat を標準出力に出す。リポジトリが公開で CI のログと artifact を誰でも読めるため、
# 本番の利用者の ID が入りうる、本番の Firebase に接続する確認では OMIT_LOGCAT=true を渡して何も出さない。
read_logcat() {
  if [ "${OMIT_LOGCAT:-}" != true ]; then
    adb logcat -d
  fi
}

# 終了した時点の logcat と画面を $output_dir に書き出す。採取に失敗しても終了コードを変えない。
save_state() {
  read_logcat > "$output_dir/logcat.txt" || true
  adb exec-out screencap -p > "$output_dir/screen.png" || true
}
trap save_state EXIT

adb install -r "$1"
# 前回の実行のデータが残ると最初の画面が変わるため消す
adb shell pm clear "$package"
adb logcat -c
adb shell am start -W -n "$package/.MainActivity"

# SECONDS は本スクリプトの開始からの秒数。180 秒は、APK のインストールと、遅い CI のエミュレータの初回起動を待つための余裕
# (#709 の手元の確認では 12 秒以内に出た)。LAUNCH_TIMEOUT_SECONDS はテストが時間切れを待たずに確かめるために使う
while [ "$SECONDS" -lt "${LAUNCH_TIMEOUT_SECONDS:-180}" ]; do
  if ! adb shell pidof "$package" > /dev/null; then
    echo "アプリのプロセスが終了しました" >&2
    # 例外の文言と呼び出し元が入る行数
    read_logcat | grep -A 15 "FATAL EXCEPTION" >&2 || true
    exit 1
  fi
  # 画面が動いている間の dump は失敗するため、次の回で取り直す。失敗した回に前の画面を読まないよう、先に消す
  adb shell rm -f /sdcard/window.xml
  adb shell uiautomator dump /sdcard/window.xml > /dev/null 2>&1 || true
  if adb shell cat /sdcard/window.xml 2> /dev/null | grep -qE "はじめる|Get started"; then
    # 画面を読んだ後に落ちていることがあるため、成功にする前にもう 1 度確かめる
    if ! adb shell pidof "$package" > /dev/null; then
      echo "最初の画面が出た後に、アプリのプロセスが終了しました" >&2
      exit 1
    fi
    echo "最初の画面が出ました"
    exit 0
  fi
  # dump が 1 回数秒かかるため、間隔は adb を連続で呼ばない程度の短さで足りる
  sleep 2
done

echo "時間内に最初の画面が出ませんでした" >&2
# 全文は logcat.txt に残すため、CI のログには止まった直前の Dart の出力だけを出す。40 行は例外 1 件の stack trace が収まる行数
read_logcat | grep -E "flutter *:" | tail -40 >&2 || true
exit 1
