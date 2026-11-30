# Custom Product Page (CPP) 設計 plan

`cpp/config.json` の設計根拠を記録する。config.json が SSOT で、本ドキュメントは「なぜその設計にしたか」だけを持つ。

- App: Medicalarm (com.bannzai.medicalarm) / App ID: 6740401642
- 作成: 2026-10 (castle issue https://github.com/bannzai/castle/issues/1503 「各リポジトリの対応」)
- 適用は `appstore-custom-product-page` skill の `cpp_apply_config.sh --config cpp/config.json`

## 共通方針

- 目的はオーガニック検索流入の拡大。CPP に検索キーワードを割り当て、キーワードごとに検索結果の Creative Asset (search results) と製品ページの header を出し分ける (2026-10-06 の App Store Connect のアップデートで可能になった。出典: `~/.claude/skills/appstore-cpp-planner/references/cpp-planning-guide.md` の Creative Asset の段落)
- 既定の製品ページの訴求 (飲み忘れ防止・絶対に気づく通知) は `appstore/creative-assets/default/` の画像で表す。CPP は既定ページと訴求が明確に分かれる 1 軸だけ作る
- スクリーンショットは新規に作らず、CPP の作成時に公開中だったバージョン (202605.02.205812) を雛形 (`cpp_create.sh --template-version`) に複製する。CPP 固有の差分は promotionalText・keywords・Creative Asset
- キーワードは公開中バージョンの Keywords の語句だけ割り当てられる。アプリの新バージョンが承認されると割り当てがリセットされるため、承認後に `cpp_apply_config.sh` を再実行して config.json から復元する (出典: `~/.claude/skills/appstore-custom-product-page/references/api_endpoints.md` の「Search Keywords」。config.json の語句が公開中バージョンの Keywords に含まれることは下の「ASC の状態」で確かめた)
- 対象 locale は ja と en-US (2026-10-07 の設計時に、公開中バージョンで Keywords が入っていたのがこの 2 locale。2026-12-01 の時点ではほかの locale にも Keywords が入っているが、CPP の localization はこの 2 locale のまま)

## CPP 一覧

### 1. family-care-202610 (家族・介護の服薬管理軸)

- 対象オーディエンス: 子ども・親・介護している家族の薬を代わりに管理する人
- 流入元: 「介護」「持病」「糖尿病」「高血圧」「薬管理」などの検索 (ja)、"caregiver" "diabetes" "prescription" (en-US)
- 仮説: 既定ページは「自分の飲み忘れ防止」が主語だが、このキーワード群で探す人は「他人の薬を管理する」場面にいる。複数人管理という Medicalarm の設計前提 (fastlane の説明文) を前面に出すと一致する
- Creative Asset: `appstore/creative-assets/family/` (大小 2 つのピルケースと目覚まし時計。文字なし)
- スクリーンショット: 既定ページの複製

## ASC の状態 (2026-12-01 に App Store Connect API の読み取りで確認)

- CPP `family-care-202610` (ID `b878a617-53e0-4c1e-b56d-1cdc74b0ff6d`) は作成済みで、版 1 が `PREPARE_FOR_SUBMISSION` (`cpp_list.sh`・`cpp_get.sh`)。2026-10-07 の時点では Apple 側の一時障害 `ENTITY_ERROR.RELATIONSHIP.REQUIRED` で作成できなかった
- ja・en-US の localization に config.json の promotionalText が入り、iPhone 6.5 インチのスクリーンショットが 3 枚ずつある (`cpp_get.sh`)
- config.json の keywords は、ja の 7 語・en-US の 3 語とも CPP の localization に割り当て済み (`GET /v1/appCustomProductPageLocalizations/{id}/searchKeywords`)。どの語も公開中バージョン (202611.06.094750、`READY_FOR_SALE`) の同じ locale の Keywords に含まれる (`GET /v1/appStoreVersions/{id}/appStoreVersionLocalizations`)
- header と search results の画像は、ja・en-US の localization に 1 枚ずつ、計 4 件が配置済みで、画像の ID は `appstore/creative-assets/README.md` の family の行と一致する (`GET /v1/appCustomProductPageLocalizations/{id}/placements?include=image`)
- config.json の構造の検査 (`cpp_config_check.sh cpp/config.json`) は NG 0・WARN 2 (WARN は 2 locale の `screenshot_dir` が未指定であること。スクリーンショットは既定ページの複製で、パイプラインで生成しないため指定しない)
- 割り当てのリセットは確かめられていない。CPP の作成と config.json の適用がいつ行われたかの記録がこのリポジトリに無いため、公開中バージョン 202611.06.094750 の承認より前に割り当てた語が残っているのか、承認の後に適用されたのかは分からない
- 審査への提出はしていない

## 次工程

1. owner の確認後に `cpp_submit.sh b878a617-53e0-4c1e-b56d-1cdc74b0ff6d` で提出する (提出の可否は https://github.com/bannzai/castle/issues/1503 で決める)
2. アプリの新バージョンを審査に出す前に、config.json の keywords がその新バージョンの同じ locale の Keywords に残っていることを確かめる (残っていない語は割り当てられないため、Keywords に戻すか config.json から外す)。承認されるたびに `cpp_apply_config.sh --config cpp/config.json` を再実行し、keywords の割り当てを復元する
3. CPP の承認後、App Analytics で CPP ごとの impressions / CVR を計測する (各 CPP の指標は、その CPP 経由の初回ダウンロードが 5 件以上集まってから表示される。出典: `~/.claude/skills/appstore-cpp-planner/references/cpp-planning-guide.md`)
