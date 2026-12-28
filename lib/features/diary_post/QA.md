---
feature: diary_post
verification: mobile-mcp
last_verified_commit: 263630555ac273bca24b8c4df556f018b9a8578d
last_verified_at: 2026-10-16
---

# diary_post QA

到達手順: カレンダータブの日付タイルをタップして開く日付詳細シート（CalendarDayDetailSheet）の「日記を書く」ボタンまたは「編集」ボタンをタップすると、その日付の日記投稿画面（DiaryPostPage）がフルスクリーンダイアログで開く。

## 1. 画面表示

- [x] **日付見出し**: 画面上部のバーの中央に「日記」、その下に対象日付が `YYYY年M月D日` 形式で、どちらも本文と同じ濃い色で表示される
- [x] **メモ入力欄**: プレースホルダー「メモ」の入力欄が表示され、既存の日記があればそのメモが初期表示される
- [x] **閉じるボタン**: AppBar 左上に閉じる（×）アイコンが表示される
- [x] **保存ボタン**: AppBar 右上に「保存」ボタンが表示される

#### 動作確認
<details>
<summary>動作確認エビデンス</summary>

### **日付見出し**: 画面上部のバーの中央に「日記」、その下に対象日付が `YYYY年M月D日` 形式で、どちらも本文と同じ濃い色で表示される

<details><summary>動作確認スクショ</summary>

**確認日: 2026-12-28** (iPhone 17 Pro の iOS Simulator・日本語)
バーの中央に「日記」、その下に「2026年12月28日」がどちらも濃い色で出た。

**確認日: 2026-10-15**
カレンダーの日付詳細シートの「日記を書く」から開くと、上部に「2026年10月15日」と表示された。
<img src="https://pub-7f3469dd3e2e445b9b8ec2d1381b5ea8.r2.dev/2026/10/15/d9934582-2f31-4e27-ac53-d9a9fa430bbc-dp01-diary-post.jpg" width="320">

</details>

### **メモ入力欄**: プレースホルダー「メモ」の入力欄が表示され、既存の日記があればそのメモが初期表示される

<details><summary>動作確認スクショ</summary>

**確認日: 2026-10-15**
プレースホルダー「メモ」の入力欄が表示された。日記がある日に編集アイコンから開くと、保存済みのメモ (line one / line two) が初期表示された。
<img src="https://pub-7f3469dd3e2e445b9b8ec2d1381b5ea8.r2.dev/2026/10/15/d9934582-2f31-4e27-ac53-d9a9fa430bbc-dp01-diary-post.jpg" width="320">
<img src="https://pub-7f3469dd3e2e445b9b8ec2d1381b5ea8.r2.dev/2026/10/15/00240202-43b3-45b6-a1b1-df4c5808cc38-cal07-records-and-revert.jpg" width="320">

</details>

### **閉じるボタン**: AppBar 左上に閉じる（×）アイコンが表示される

<details><summary>動作確認スクショ</summary>

**確認日: 2026-10-15**
AppBar 左上に閉じる (×) アイコンが表示された。
<img src="https://pub-7f3469dd3e2e445b9b8ec2d1381b5ea8.r2.dev/2026/10/15/8ccd4316-8bf6-4cb5-946e-d00ce712867b-dp02-multiline-toolbar.jpg" width="320">

</details>

### **保存ボタン**: AppBar 右上に「保存」ボタンが表示される

<details><summary>動作確認スクショ</summary>

**確認日: 2026-10-15**
AppBar 右上に「保存」ボタンが表示された。
<img src="https://pub-7f3469dd3e2e445b9b8ec2d1381b5ea8.r2.dev/2026/10/15/8ccd4316-8bf6-4cb5-946e-d00ce712867b-dp02-multiline-toolbar.jpg" width="320">

</details>

</details>

---

## 2. メモの入力

- [x] **複数行入力**: メモ欄は空の時も 4 行ぶんの高さで表示され、複数行入力に対応する
- [x] **文字数上限**: メモは最大120文字まで入力でき、入力欄の下に「入力した文字数/120」が入力欄の枠と右端をそろえて表示される
- [x] **キーボードツールバー**: 入力欄フォーカス時にキーボード上部へ、キーボードを下げるアイコンのボタンと上端の区切り線を持つツールバーが表示され、タップすると保存せずにキーボードが閉じる

#### 動作確認
<details>
<summary>動作確認エビデンス</summary>

### **複数行入力**: メモ欄は空の時も 4 行ぶんの高さで表示され、複数行入力に対応する

<details><summary>動作確認スクショ</summary>

**確認日: 2026-12-28** (iPhone 17 Pro の iOS Simulator・日本語)
空の時に 4 行ぶんの高さで出て、7 行の入力で欄が伸びた。

**確認日: 2026-10-15**
改行を含めて入力すると「line one」「line two」の 2 行で表示された。
<img src="https://pub-7f3469dd3e2e445b9b8ec2d1381b5ea8.r2.dev/2026/10/15/8ccd4316-8bf6-4cb5-946e-d00ce712867b-dp02-multiline-toolbar.jpg" width="320">

</details>

### **文字数上限**: メモは最大120文字まで入力でき、入力欄の下に「入力した文字数/120」が入力欄の枠と右端をそろえて表示される

<details><summary>動作確認スクショ</summary>

**確認日: 2026-12-28** (iPhone 17 Pro の iOS Simulator・日本語)
「テストの日記」に続けて 125 文字を入力すると 120 文字で止まり、欄の下の表示が「120/120」で、枠と右端がそろっていた。

**確認日: 2026-10-15**
入力欄の下に文字数カウンター (0 文字で「残り 120 文字」、17 文字で 17/120) が表示された。120 文字を超える入力はしていない (このため項目は ⏭️ にした)。
<img src="https://pub-7f3469dd3e2e445b9b8ec2d1381b5ea8.r2.dev/2026/10/15/d9934582-2f31-4e27-ac53-d9a9fa430bbc-dp01-diary-post.jpg" width="320">
<img src="https://pub-7f3469dd3e2e445b9b8ec2d1381b5ea8.r2.dev/2026/10/15/8ccd4316-8bf6-4cb5-946e-d00ce712867b-dp02-multiline-toolbar.jpg" width="320">

</details>

### **キーボードツールバー**: 入力欄フォーカス時にキーボード上部へ、キーボードを下げるアイコンのボタンと上端の区切り線を持つツールバーが表示され、タップすると保存せずにキーボードが閉じる

<details><summary>動作確認スクショ</summary>

**確認日: 2026-12-28** (iPhone 17 Pro の iOS Simulator・日本語)
キーボードの上に区切り線とキーボードを下げるアイコンが出て、押すとキーボードだけが閉じ、入力した文と画面が残った。

**確認日: 2026-10-15**
入力欄にフォーカスするとキーボードの上に「完了」が表示され、タップするとキーボードが閉じた。
<img src="https://pub-7f3469dd3e2e445b9b8ec2d1381b5ea8.r2.dev/2026/10/15/8ccd4316-8bf6-4cb5-946e-d00ce712867b-dp02-multiline-toolbar.jpg" width="320">

</details>

</details>

---

## 3. 保存・閉じる

- [x] **保存**: 「保存」をタップするとメモが日記として保存され、画面が閉じる
- [x] **閉じる**: 閉じる（×）アイコンをタップすると保存せずに画面が閉じる

#### 動作確認
<details>
<summary>動作確認エビデンス</summary>

### **保存**: 「保存」をタップするとメモが日記として保存され、画面が閉じる

<details><summary>動作確認スクショ</summary>

**確認日: 2026-10-15**
「保存」をタップすると画面が閉じ、日付詳細シートの日記セクションに保存したメモが表示された。
<img src="https://pub-7f3469dd3e2e445b9b8ec2d1381b5ea8.r2.dev/2026/10/15/dcdb7857-1aef-41cf-b626-dd00894149dc-cal04-diary-saved.jpg" width="320">

</details>

### **閉じる**: 閉じる（×）アイコンをタップすると保存せずに画面が閉じる

<details><summary>動作確認スクショ</summary>

**確認日: 2026-10-15**
編集で開いて「 edited」を足した後に × で閉じると、シートの日記は「line one / line two」のまま変わらなかった (保存されていない)。
<img src="https://pub-7f3469dd3e2e445b9b8ec2d1381b5ea8.r2.dev/2026/10/15/dcdb7857-1aef-41cf-b626-dd00894149dc-cal04-diary-saved.jpg" width="320">

</details>

</details>
