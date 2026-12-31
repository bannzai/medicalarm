#!/bin/bash
# secret.sh が、GOOGLE_SERVICES_JSON_BASE64 の有無と中身で android/app/google-services.json をどう扱うかと、
# make secret が、渡した値を出力に出さずに ios/Firebase/GoogleService-Info.plist を書き出すかを確かめる。
# 使い方: bash scripts/test/test-secret.sh
# 終了コード: 0 = 全件成功 / 1 = 失敗あり
set -uo pipefail

target="$(cd "$(dirname "$0")/.." && pwd)/secret.sh"
failed=0

# 前回書き出した設定が残った状態から secret.sh を実行し、終了コードの成否と、実行後の設定の中身を期待値と比べる。
check() {
  local name=$1 expected_result=$2 expected_content=$3 value=$4 work_dir actual_result=success
  work_dir=$(mktemp -d)
  mkdir -p "$work_dir/lib/secret" "$work_dir/android/app"
  echo '[REVENUE_CAT_PUBLIC_API_KEY]' > "$work_dir/lib/secret/secret.dart.sample"
  printf 'previous' > "$work_dir/android/app/google-services.json"
  (cd "$work_dir" && REVENUE_CAT_PUBLIC_API_KEY=dummy GOOGLE_SERVICES_JSON_BASE64="$value" bash "$target") > /dev/null 2>&1 || actual_result=failure
  if [ "$actual_result" = "$expected_result" ] &&
    [ "$(cat "$work_dir/android/app/google-services.json")" = "$expected_content" ]; then
    echo "PASS: $name"
  else
    echo "FAIL: $name (期待 $expected_result、実際 $actual_result)"
    failed=1
  fi
}

check "値があれば、戻した中身を書き出す" success '{"dummy":true}' "$(printf '{"dummy":true}' | base64)"
check "値が空なら、前回の設定を残したまま成功する" success previous ""
check "base64 でない値なら、前回の設定を残して失敗する" failure previous '!!!'

# Makefile と secret.sh の写しで make secret を実行し、終了コードの成否・出力に渡した値が無いこと・書き出した設定の中身を確かめる。
# 本物の設定を上書きしないよう、写しは使い捨てのディレクトリに置く。
check_make_secret() {
  local name=$1 expected_result=$2 expected_content=$3 value=$4 work_dir output actual_result=success
  local revenue_cat_key=dummy-revenue-cat google_services=ZHVtbXktYW5kcm9pZA==
  work_dir=$(mktemp -d)
  mkdir -p "$work_dir/lib/secret" "$work_dir/android/app" "$work_dir/ios/Firebase" "$work_dir/scripts"
  cp "$(dirname "$target")/../Makefile" "$work_dir/Makefile"
  cp "$target" "$work_dir/scripts/secret.sh"
  echo '[REVENUE_CAT_PUBLIC_API_KEY]' > "$work_dir/lib/secret/secret.dart.sample"
  output=$(cd "$work_dir" && FILE_FIREBASE_IOS="$value" REVENUE_CAT_PUBLIC_API_KEY="$revenue_cat_key" GOOGLE_SERVICES_JSON_BASE64="$google_services" make secret 2>&1) || actual_result=failure
  if [ "$actual_result" != "$expected_result" ]; then
    echo "FAIL: $name (期待 $expected_result、実際 $actual_result)"
    failed=1
  elif grep -qF -e "$value" -e "$revenue_cat_key" -e "$google_services" <<< "$output"; then
    echo "FAIL: $name (渡した値が出力に出ている)"
    failed=1
  elif [ "$expected_result" = success ] && [ "$(cat "$work_dir/ios/Firebase/GoogleService-Info.plist")" != "$expected_content" ]; then
    echo "FAIL: $name (書き出した設定の中身が違う)"
    failed=1
  else
    echo "PASS: $name"
  fi
}

check_make_secret "make secret は、値を出力に出さずに、戻した中身を書き出す" success '<plist>dummy</plist>' "$(printf '<plist>dummy</plist>' | base64)"
check_make_secret "make secret は、base64 でない値で失敗しても、値を出力に出さない" failure "" 'dummy-broken-value!!!'

exit "$failed"
