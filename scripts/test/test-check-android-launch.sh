#!/bin/bash
# check-android-launch.sh の終了コードを、偽の adb で確かめる。
# 使い方: bash scripts/test/test-check-android-launch.sh
# 終了コード: 0 = 全件成功 / 1 = 失敗あり
set -uo pipefail

target="$(cd "$(dirname "$0")/.." && pwd)/check-android-launch.sh"
work_dir=$(mktemp -d)
failed=0

# 端末の代わり。WINDOW は dump が書き出す画面の中身 (空なら dump は失敗)、PID はアプリのプロセス (空なら終了済み)。
# DIES_AFTER_DUMP が空でなければ、画面を書き出した時にプロセスが終了する (died に中身がある間は終了済み)。
cat > "$work_dir/adb" <<'EOF'
#!/bin/bash
case "$*" in
  "shell pidof"*) [ -n "$PID" ] && [ ! -s "$DEVICE_DIR/died" ] && echo "$PID" ;;
  "shell uiautomator dump"*)
    printf '%s' "$DIES_AFTER_DUMP" > "$DEVICE_DIR/died"
    [ -n "$WINDOW" ] && echo "$WINDOW" > "$DEVICE_DIR/window.xml"
    ;;
  "logcat -d"*) echo "flutter : dummy-user-id FATAL EXCEPTION" ;;
  "shell cat"*) cat "$DEVICE_DIR/window.xml" ;;
  "shell rm"*) : > "$DEVICE_DIR/window.xml" ;;
esac
EOF
# 時間切れまで実際に待たないための sleep の代わり
printf '#!/bin/bash\n' > "$work_dir/sleep"
chmod +x "$work_dir/adb" "$work_dir/sleep"

# 前回の実行の画面が端末に残った状態から実行し、終了コードを期待値と比べる。
check() {
  local name=$1 expected=$2 pid=$3 window=$4 dies_after_dump=${5:-} actual
  printf '' > "$work_dir/died"
  echo '<node text="はじめる"/>' > "$work_dir/window.xml"
  DEVICE_DIR="$work_dir" PID="$pid" WINDOW="$window" DIES_AFTER_DUMP="$dies_after_dump" LAUNCH_TIMEOUT_SECONDS=2 PATH="$work_dir:$PATH" \
    bash "$target" dummy.apk "$work_dir/out" > /dev/null 2>&1
  actual=$?
  if [ "$actual" -eq "$expected" ]; then
    echo "PASS: $name"
  else
    echo "FAIL: $name (期待 $expected、実際 $actual)"
    failed=1
  fi
}

check "日本語の最初の画面が出れば成功する" 0 123 '<node text="はじめる"/>'
check "英語の最初の画面が出れば成功する" 0 123 '<node text="Get started"/>'
check "プロセスが終了していれば失敗する" 1 "" '<node text="はじめる"/>'
check "最初の画面が出た後にプロセスが終了すれば失敗する" 1 123 '<node text="はじめる"/>' yes
check "別の画面のまま時間切れになれば失敗する" 1 123 '<node text="読み込み中"/>'
check "画面を取れない時に前回の実行の画面を読まず失敗する" 1 123 ""

# 起動に失敗した時の logcat が、ファイルと標準エラーの両方に出るか (yes)、どちらにも出ないか (no) を期待値と比べる。
check_logcat() {
  local name=$1 expected=$2 omit_logcat=$3 pid=$4 actual=mixed
  printf '' > "$work_dir/died"
  DEVICE_DIR="$work_dir" PID="$pid" WINDOW="" DIES_AFTER_DUMP="" OMIT_LOGCAT="$omit_logcat" LAUNCH_TIMEOUT_SECONDS=2 PATH="$work_dir:$PATH" \
    bash "$target" dummy.apk "$work_dir/out" > "$work_dir/output.txt" 2>&1
  if grep -q dummy-user-id "$work_dir/output.txt" && grep -q dummy-user-id "$work_dir/out/logcat.txt"; then
    actual=yes
  elif ! grep -q dummy-user-id "$work_dir/output.txt" "$work_dir/out/logcat.txt"; then
    actual=no
  fi
  if [ "$actual" = "$expected" ]; then
    echo "PASS: $name"
  else
    echo "FAIL: $name (期待 $expected、実際 $actual)"
    failed=1
  fi
}

check_logcat "Firebase Emulator に接続する確認では、落ちた時の logcat を出す" yes false ""
check_logcat "Firebase Emulator に接続する確認では、時間切れの時の logcat を出す" yes false 123
check_logcat "本番に接続する確認では、落ちた時の logcat を出さない" no true ""
check_logcat "本番に接続する確認では、時間切れの時の logcat を出さない" no true 123

exit "$failed"
