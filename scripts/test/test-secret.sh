#!/bin/bash
# secret.sh が、GOOGLE_SERVICES_JSON_BASE64 の有無と中身で android/app/google-services.json をどう扱うかを確かめる。
# 使い方: bash scripts/test/test-secret.sh
# 終了コード: 0 = 全件成功 / 1 = 失敗あり
set -uo pipefail

target="$(cd "$(dirname "$0")/.." && pwd)/secret.sh"
failed=0

# 前回書き出した設定が残った状態から secret.sh を実行し、終了コードの成否と、実行後の設定の中身を期待値と比べる。
# 期待する中身が - の時は、中身を比べない。
check() {
  local name=$1 expected_result=$2 expected_content=$3 value=$4 work_dir actual_result=success
  work_dir=$(mktemp -d)
  mkdir -p "$work_dir/lib/secret" "$work_dir/android/app"
  echo '[REVENUE_CAT_PUBLIC_API_KEY]' > "$work_dir/lib/secret/secret.dart.sample"
  printf 'previous' > "$work_dir/android/app/google-services.json"
  (cd "$work_dir" && REVENUE_CAT_PUBLIC_API_KEY=dummy GOOGLE_SERVICES_JSON_BASE64="$value" bash "$target") > /dev/null 2>&1 || actual_result=failure
  if [ "$actual_result" = "$expected_result" ] &&
    { [ "$expected_content" = "-" ] || [ "$(cat "$work_dir/android/app/google-services.json")" = "$expected_content" ]; }; then
    echo "PASS: $name"
  else
    echo "FAIL: $name (期待 $expected_result、実際 $actual_result)"
    failed=1
  fi
}

check "値があれば、戻した中身を書き出す" success '{"dummy":true}' "$(printf '{"dummy":true}' | base64)"
check "値が空なら、前回の設定を残したまま成功する" success previous ""
check "base64 でない値なら失敗する" failure - '!!!'

exit "$failed"
