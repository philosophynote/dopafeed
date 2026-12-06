# Learning（Unit 未定・第二の陣。案: 12）

## 目的
設定画面。通知のオン/オフ、学習の状態（フィード重み）、Claude の利用状況、ホーム画面追加への導線、一掃とリセット。
「何が学習されているか」を見せて、ブラックボックス感を減らす。

## 要素
1. ヘッダ: 「戻る」（→ Main）、「設定」
2. 「通知（外部トリガー ・ ホーム画面に追加後に有効）」: トグル 3 つ
   - 朝のダイジェスト（今日の 3 本） 7:30
   - ストリーク消滅 3 時間前に警告
   - 激レア出現を即時通知（激レアの tier が yml に無い間はこのトグルを出さない）
   （DB: ユーザー設定。standalone でなければ無効）
3. 「学習の状態（フィード重み ・ Thompson サンプリング）」: フィードごとに「重み 1.4」「開封 48% ・ 読了 31% ・ いいね 12%」（DB: 集計）
4. 「Claude（要約 ・ レコメンド ・ 週次コメント）」: 「API キー サーバー側（Rails credentials）」「モデル claude-haiku-5-5」「今月の利用 約 ¥86 ・ 要約 212 回」（`claude.summary_model`、claude_api_calls の集計。金額は未決 1）
5. 「ホーム画面に追加 ・ 通知の許可」（→ Install）
6. ボタン「古い未読 64 本を一掃」（Swipe と同じ処理）、「学習をリセット（新鮮さを戻す）」（未決 2）
7. サインアウト（モックに無いが Unit 0 の仮 root にある。ここに置く）
8. 「効果音」トグル（#100、ADR 0022。モックに無い）。端末ごと（localStorage）で、初期値はオン。補足「消音スイッチが ON のときは鳴らない」。オンに戻すと試しに 1 回鳴る
9. 「コメントの人物」（→ Personas。#172、docs/screens/personas.md）
10. 「パスキー」（→ Passkeys。#214、docs/screens/passkeys.md）。「サインアウト」と同じ「アカウント」の枠の上に置く
11. 「レア度の判定」スイッチ（#248、ADR 0045）。補足「オフの間は AI が採点せず、段も出さない」。「コメントの人物」と「効果音」の間。値は DB（`app_settings`）で、初期値はオン。押すと `PATCH /judgment_setting` で保存し、設定画面を描き直す

## 遷移
- Main の歯車 → Learning（full page）
- Learning → Install / Personas / Passkeys / Main

## 受け入れ条件（Given-When-Then）
- Given 通知トグルを切り替えた When 保存 Then 設定が DB に残り、Job は送信前にこの設定を見る
- Given claude_api_calls が今月 212 件 When Learning を開く Then 「要約 212 回」が出る
- Given 「学習をリセット」When 確認して実行 Then フィード重みが初期値に戻り、読了・いいねの記録は消えない
- Given 初めて開いた When 「効果音」を見る Then オン。切り替えると再読込しても残り、オフならどの画面でも鳴らない（#100）
- Given 初めて開いた When 「レア度の判定」を見る Then オン。切ると再読込しても残り、オフの間は記事を開いても本文を取り込んでも判定 API を呼ばず、新しい枠は一番下の段になる（#248）
- Given 「レア度の判定」がオフ When Main の広げた欄・区切り・図鑑・拡大カード・週のレポート・宝箱を見る Then 既に付いた段も含め、段の札・枠の色・内訳・点・レーダー・頂点の段の見せ場を出さず、どのカードも一番下の段の見た目。拡大カードの裏は 3 行要約だけ（無ければその旨）。オンに戻すと元の段が出る（#248、決めること 2 = A）

## 使う設定の鍵
dopamine.yml: `claude.summary_model`, `claude.daily_call_limit`
personas.yml: なし

## 外部 API
なし

## 未決
1. 金額の見積もり方（モデル別単価を yml に持つか、回数だけ出すか）
2. 「学習をリセット」の範囲（フィード重みだけ？ 興味なし履歴も？）
3. ~~ユーザー設定の置き場所（users に列 / settings テーブル / Solid Cache は不可）~~ → **決定（#248、ADR 0045）**: 1 行だけの `app_settings` 表。Job からも読む設定はここに置く
4. 第一の陣では「サインアウト」と「ホーム画面に追加（→ Install）」への導線だけの最小版を Unit 5 で置く（main.md / install.md / login.md はこの前提で書いた）。通知トグル・学習状態・Claude 利用状況は第二の陣
    → **Unit 5 で置いた**: `/learning`（`LearningController#show`）。「ホーム画面に追加」は Install ができるまで無効のボタン → Unit 10a で `/install` へのリンクにした
