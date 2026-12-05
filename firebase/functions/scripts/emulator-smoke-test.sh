#!/usr/bin/env bash
# Functions Emulator で関数のコードを読み込み、認証なしで createGroup を呼んで、ハンドラが statusCode 401 を返すことを確かめる。
# Firebase CLI の版と firebase-functions の版の組み合わせで関数が読み込めない (例: firebase-functions 7 と CLI 14.23.0 未満では、
# Emulator が削除済みの functions.config() を呼んで読み込みに失敗し、callable が応答を返さない。#648) ことを、単体テストでは見られないため検査する。
# 事前に npm run build で lib/ を作っておく。Emulator は package.json の devDependencies の firebase-tools を使う。
# 冪等: Emulator は emulators:exec の終了とともに止まり、Firestore 等へは書き込まない (認証なしの呼び出しはハンドラの先頭で 401 を返す)。
set -euo pipefail

functions_dir="$(cd "$(dirname "$0")/.." && pwd)"

if [ "${1:-}" = "--call" ]; then
  # emulators:exec は関数の読み込みを終えてから呼ぶため、応答は起動待ちを含まない。callable の初回の呼び出しの
  # ワーカー起動を待てる長さとして、QA の再現スクリプト (run-20261203-030044-16956/check-create-group.sh) と同じ 40 秒にする。
  response="$(curl --max-time 40 -sS -H 'Content-Type: application/json' --data '{"data":{}}' \
    "http://127.0.0.1:5001/demo-medicalarm/asia-northeast1/createGroup")"
  echo "createGroup の応答: ${response}"
  if ! printf '%s' "${response}" | grep -q '"statusCode":401'; then
    echo "createGroup が statusCode 401 を返さなかった" >&2
    exit 1
  fi
  exit 0
fi

cd "${functions_dir}/.."
"${functions_dir}/node_modules/.bin/firebase" emulators:exec \
  --only functions \
  --project demo-medicalarm \
  --non-interactive \
  "bash '${functions_dir}/scripts/emulator-smoke-test.sh' --call"
