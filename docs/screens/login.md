# Login（Unit 15。パスキーは #214）

## 目的
自分専用だが公開 URL なのでログインが要る。ユーザーは 1 人。ログイン状態は長く保持し、普段この画面は出ない。

## 要素
1. 「DopaFeed」ロゴ、「自分専用。公開 URL なのでログインが要ります」（固定）
2. パスキーの枠（#214、ADR 0041）
   - ボタン「パスキーでログイン」（主ボタン、高さ 44px 以上）。押すと端末が Face ID・パスコードで鍵を選ばせる
   - 「キーチェーンから選ぶ」の入力欄（見える欄、`autocomplete="username webauthn"`、name 無しで送らない、placeholder「ここを押してパスキーを選ぶ」）。**iPhone では、この欄を押すとキーボードの上（QuickType）にキーチェーンのパスキーの候補が出て、選ぶと Face ID の後に入れる**（conditional mediation。キーチェーンのパスワード用の隠し欄は押せないので、別に見える欄を置く。実機の結果でこの書き方を直す）
   - 失敗の知らせ（赤）: 取りやめ「取りやめました」、サーバーが拒んだとき「うまくいきませんでした。もう一度試してください」、上限「試行が多すぎます。少し待ってからもう一度」、回線が切れた「通信できませんでした。もう一度試してください」。開いたときの準備に落ちていても、ボタンを押せば取り直す
   - パスキーに対応しないブラウザ（`PublicKeyCredential.parseRequestOptionsFromJSON` が無い）では枠ごと出さない
3. パスワードの枠（下の入力とボタン）は、パスキーが 1 本も無いときだけ出す。1 本以上あれば枠の代わりに「パスワードでのログインは閉じています」（ADR 0041）
   - 「パスワード」入力（type=password、高さ 44px 以上、自動大文字化・自動修正・スペルチェックを切る）。メール欄は無い（決まったこと 2）
   - ボタン「パスワードでログイン」（→ 元の画面か Main。パスキーの主ボタンと見分けるため白地に橙の枠）
4. 注記「ユーザーは 1 人だけ。ログイン状態は最後に開いてから 1 年保つので、普段この画面は出ません」（年数は `Session::REMEMBER_FOR` から）

## 遷移
- 未認証で任意の画面 → /session/new（Authentication concern の require_authentication）
- Login → 元の画面（after_authentication_url。無ければ root = Main）。パスキーでもパスワードでも同じ
- Main の設定（Learning の最小版）→ サインアウト → Login
- 「パスワードを忘れた」は無い。docs/runbook.md 2-f の console 手順で直す（決まったこと 4）。パスキーを全部失ったときも 2-f（鍵を消すとパスワードの入口が開く）

## 受け入れ条件（Given-When-Then）
- Given 未ログイン When / を開く Then /session/new が 390 幅で出る
- Given 正しい password When ログイン Then Main に進み、Session レコードが 1 件できる
- Given ログイン前に開こうとした画面 When ログイン Then その画面に戻る
- Given 誤ったパスワード When ログイン Then /session/new に戻り「パスワードが違います」が出る
- Given User が 0 件 When ログイン Then 500 にならず、誤りと同じに戻る
- Given ログイン済み When ブラウザを閉じて再訪 Then Login を経ずに Main が出る（cookie の期限は最後に使ってから 1 年）
- Given 最後に使ってから 1 年を過ぎた Session When 再訪 Then cookie が残っていても /session/new へ
- Given 最後に使ってから 1 日を過ぎた Session When 再訪 Then Session の updated_at を触り、cookie を 1 年の期限で出し直す（1 日以内なら書き込まない）
- Given ログイン済み When サインアウト Then Session が消え、/ は /session/new へ
- Given 3 分以内に POST /session を 10 回（成否を問わない）When 11 回目 Then /session/new に「試行が多すぎます。少し待ってからもう一度」付きで戻る
- Given 390 幅 When Login を開く Then 入力とボタンが 44px 以上で、自動大文字化・自動修正が切れている
- Given 誰でも When /passwords/new を開く Then 404
- Given パスキーを足した When ログイン画面で「パスキーでログイン」を押し Face ID を通す Then パスワードを打たずに Main（か元の画面）へ進み、Session が 1 件でき、そのパスキーの「最後に使った日」が付く（#214）
- Given パスキーを足した iPhone のホーム画面アプリ When 「キーチェーンから選ぶ」の欄を押し、キーボードの上の候補からパスキーを選ぶ Then Face ID の後に Main へ進む（実機で確かめる。system spec は仮想認証器で代わりに通す）
- Given ログイン画面を開いた When options を求める Then 鍵を指定しない（allowCredentials 空）・本人確認 required の options が返る。3 分 10 回まで
- Given 同じ応答の再送、期限切れ・別のブラウザ・登録用の challenge、知らない鍵、別の origin の応答、本人確認を経ていない応答、鍵の持ち主と違う user handle・user handle の無い応答、壊れた応答 When 送る Then 入れない（422、500 にしない）
- Given 同じ challenge への応答が同時に 3 本 When 届く Then ログインは 1 回だけ
- Given 署名の回数をいつも 0 で返す鍵（iCloud キーチェーン） When 続けてログイン Then 毎回入れる。回数を返す鍵を並行して使っても、保存した回数は小さい値に戻らない
- Given ログイン画面を開いて 4 分以上たった（ホーム画面アプリを後ろに回して戻った） When 「パスキーでログイン」か候補を使う Then options を取り直してから使い、最初の 1 回で入れる（画面に戻ったときに候補も張り直す）
- Given この端末に鍵が無い When 「パスキーでログイン」 Then その場で知らせ、ログイン画面に留まる
- Given パスキーが 1 本以上 When ログイン画面を開く Then パスワードの欄とボタンは出ず「パスワードでのログインは閉じています」。正しいパスワードを POST /session に送っても Session はできず「パスワードでのログインは閉じています。パスキーでログインしてください」
- Given パスワードを照合している間 When 1 本目の鍵が足された Then セッションを作らない（閉じているかの確認とセッションの作成は同じトランザクション）
- Given パスキーの検証が通った後 When セッションを作る前に runbook 2-f の復旧で鍵が消えた Then セッションを作らない（鍵が残っているかの確認とセッションの作成は同じトランザクション）
- Given パスキーを全部消した（runbook 2-f） When ログイン画面を開く Then パスワードの欄が戻り、パスワードで入れる

## 使う設定の鍵
dopamine.yml: なし（保持期間は認証の数字なので Session::REMEMBER_FOR。ADR 0005 追記）
personas.yml: なし

## 外部 API
なし

## 決まったこと（2026-11-07 nao 承認、#67。ADR 0005 に追記）
1. パスキー（WebAuthn）は第一の陣では入れない。ボタンも置かない
2. メール欄は出さない。サーバーが `User.sole` のメールで照合する。キーチェーン用に `autocomplete="username"` の隠し欄（固定の「dopafeed」）
3. 保持は「最後に使ってから 1 年」。生成物の permanent cookie（20 年）と期限の無い Session 行をやめる
4. 文言は日本語。メールでのパスワードリセットは消す（本番に SMTP が無い）
5. rate_limit のテストのため、test 環境の cache_store を memory_store にし、例ごとに Rails.cache を空にする
