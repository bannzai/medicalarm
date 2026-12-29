#!/bin/bash
set -e
set -o pipefail

cat lib/secret/secret.dart.sample | sed \
  -e "s|\[REVENUE_CAT_PUBLIC_API_KEY\]|$REVENUE_CAT_PUBLIC_API_KEY|g" \
> lib/secret/secret.dart

# Android の設定は Android をビルドする人だけが要るため、環境変数が無ければ書き出さずに続ける
if [ -n "$GOOGLE_SERVICES_JSON_BASE64" ]; then
  printf '%s' "$GOOGLE_SERVICES_JSON_BASE64" | base64 --decode > android/app/google-services.json
else
  echo "GOOGLE_SERVICES_JSON_BASE64 が無いため、android/app/google-services.json を書き出しません"
fi
