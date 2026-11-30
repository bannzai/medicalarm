# Medicalarm の App Store Creative Asset (header / search results)

castle issue https://github.com/bannzai/castle/issues/1503 の「各リポジトリの対応」で 2026-10-07 に作成した。App Store Connect の Asset Library に入れた画像の生成元 (プロンプト) と、どこに配置したかを記録する。入稿済みの画像の実体は ASC の Asset Library (App ID 6740401642) にあり、リポジトリには生成元とプレビューだけを置く。

## 方針

- 画像内に文字を入れない (Apple は画像内テキストを対応する全言語でローカライズするよう求めるため。出典: `~/.claude/skills/appstore-header-creative/references/asset-spec.md` の「テキストは対応する全言語にローカライズする」)
- 1 つの訴求 (1 つのアイデア) を、中央に小さく置いた 1 組のモチーフで表す (Apple の header の指針「単一の明確なアイデアに絞る」「視覚的に混雑させない」)
- 16:9 で 4K 生成した 1 枚から、header (21:9、3840x1646) と search results (3:2、3840x2560) を中央クロップで作る。被写体は両方の Art Safe Area の共通部分 (幅・高さの中央 40% 程度) に収める
- 避ける見た目は `~/.claude/documents/guides/visual-patterns-to-avoid.md` の「画像」の項目 (グラデーション・ツヤのある 3D・ネオン・金属・パステル・人物・既定の記号の寄せ集め)。背景の淡いピンク `#FCECEA` だけは例外で、アプリの背景色 (`lib/style/color.dart` の `AppColors.background`) に合わせている

## 画像と配置

| 訴求 (ディレクトリ) | 用途 | header の IMAGE_ID | search results の IMAGE_ID | 配置先 |
|---|---|---|---|---|
| default | 既定の製品ページ | 2b000019-1c25-8dea-802b-b211151fb62b | 46800019-1c25-8dea-802b-518f3a37503f | 未配置 (配置先が承認済みのため、画像の承認後に配置する) |
| family | CPP family-care-202610 | 7e000019-1c25-8dea-802a-71f6f4f62421 | 0c800019-1c25-8dea-803b-491c846303f9 | 配置 4 件 (ja・en-US のローカライズ x header・search results。2026-12-01 に ASC API の読み取りで確認。CPP の状態は `cpp/plan.md` の「ASC の状態」) |

## 再生成と検証の手順

```sh
# 1. 生成 (gemini-image-generator skill。16:9 / 4K)
bash ~/.claude/skills/gemini-image-generator/scripts/generate_image.sh --prompt "$(cat appstore/creative-assets/<concept>/prompt.txt)" --output tmp/<concept>-16x9.png --aspect-ratio 16:9 --image-size 4K
# 2. 中央クロップ (appstore-header-creative skill)
bash ~/.claude/skills/appstore-header-creative/scripts/normalize_asset.sh tmp/<concept>-16x9.png tmp/<concept>-header.png --type header
bash ~/.claude/skills/appstore-header-creative/scripts/normalize_asset.sh tmp/<concept>-16x9.png tmp/<concept>-search.png --type search-results
# 3. 入稿前の検証 (フォーマット・サイズを判定する。Art Safe Area の座標は [INFO] の行に出るだけで、被写体が収まるかは判定しない)
bash ~/.claude/skills/appstore-header-creative/scripts/check_header_asset.sh tmp/<concept>-header.png --type header
bash ~/.claude/skills/appstore-header-creative/scripts/check_header_asset.sh tmp/<concept>-search.png --type search-results
# 4. Asset Library へのアップロードと配置 (appstore-custom-product-page skill)
#    --target は CPP のローカライズなら cpp、既定の製品ページのローカライズなら version。header と search results をそれぞれ行う
ASC_APP_ID=6740401642 bash ~/.claude/skills/appstore-custom-product-page/scripts/asset_library_upload_image.sh tmp/<concept>-header.png --reference-name "<app>-<concept>-<yyyymm>-header"
ASC_APP_ID=6740401642 bash ~/.claude/skills/appstore-custom-product-page/scripts/asset_library_upload_image.sh tmp/<concept>-search.png --reference-name "<app>-<concept>-<yyyymm>-search"
ASC_APP_ID=6740401642 bash ~/.claude/skills/appstore-custom-product-page/scripts/asset_library_set_placement.sh --target cpp --localization <LOCALIZATION_ID> --type header --image <header の IMAGE_ID>
ASC_APP_ID=6740401642 bash ~/.claude/skills/appstore-custom-product-page/scripts/asset_library_set_placement.sh --target cpp --localization <LOCALIZATION_ID> --type search-results --image <search results の IMAGE_ID>
```

2026-10-07 の検証結果: 上の全画像で `check_header_asset.sh` が header / search results ともに `[OK] フォーマット: png`・`[OK] サイズ` の 2 件 OK、WARN 0、NG 0。

2026-12-01 に、リポジトリの preview.jpg (16:9) で被写体の外接矩形を測り、中央クロップ後の位置を Art Safe Area (`check_header_asset.sh` の値) と比べた。背景との色の差が大きい画素を被写体とした計測で、入稿した画像そのものは測っていない。

| 訴求 | 種別 | 被写体の位置 (横 / 縦) | Art Safe Area (横 / 縦) | 収まるか |
|---|---|---|---|---|
| default | header | 32.8%〜73.6% / 28.7%〜72.4% | 28.6%〜71.4% / 30.0%〜70.1% | 収まらない (右に 2.2 ポイント、上下に 1〜2 ポイントはみ出す) |
| default | search results | 29.5%〜78.3% / 33.6%〜67.2% | 21.8%〜78.2% / 29.9%〜70.1% | 右端が 0.1 ポイントはみ出す |
| family | header | 28.9%〜70.9% / 25.3%〜76.5% | 28.6%〜71.4% / 30.0%〜70.1% | 収まらない (上に 4.7 ポイント、下に 6.4 ポイントはみ出す) |
| family | search results | 24.7%〜75.0% / 31.0%〜70.4% | 21.8%〜78.2% / 29.9%〜70.1% | 下端が 0.3 ポイントはみ出す |

方針の「共通部分に収める」を、今の画像は header で満たしていない。作成時 (2026-10-07) は目視だけで収まると判断していた。画像を作り直すかは、審査への提出の前に決める ( https://github.com/bannzai/castle/issues/1503 )。

## 配置先の親の状態と提出の経路

公開前のバージョン (PREPARE_FOR_SUBMISSION) と新しい CPP バージョンには今すぐ配置でき、その提出に含まれる。公開中のバージョン・承認済みの CPP バージョンには、画像が APPROVED になるまで配置できない (ASC API が 409 `ENTITY_ERROR.RELATIONSHIP.INVALID` を返す。2026-10-07 実測)。その場合は `cpp_submit.sh --image <IMAGE_ID>` で画像を単体提出し、承認後に配置する。経路の表は `~/.claude/skills/appstore-header-creative/references/asset-spec.md`。
