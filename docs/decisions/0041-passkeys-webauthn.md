# ADR 0041: パスキー（WebAuthn）でログインし、最後はパスワードでのログインを閉じる
日付: 2026-12-04 状態: 採用（#214）。ADR 0005 の「パスキーは後で」をここで改める。Session の作り方と保持期間（ADR 0005 追記）は変えない

nao の決定（2026-11-28 スレッドの決定札で「パスキーに進む」、2026-12-04 #214 の本文に実装条件を書き足し、追記の計画にスレッドで「承認」）。きっかけは nao の「自分以外にアクセスさせたくない」。本番は登録口が無く全画面がログイン必須だが、残る弱点はパスワードそのもの（多数の IP からなら IP ごとの上限を越えて試せ、漏れれば誰でも入れる）。

## 決めたこと
- **道具は `webauthn` gem（cedarcode/webauthn-ruby）だけ。** 署名の検証と challenge の作成を任せ、controller・model・画面は自前で書く。ブラウザ側は npm を足さず、`PublicKeyCredential.parseCreationOptionsFromJSON` / `parseRequestOptionsFromJSON` と `credential.toJSON()` を Stimulus から呼ぶ（iOS Safari 18.4 以降）
- **origin と RP ID は config/webauthn.yml で環境ごとに固定する。** production は `https://dopafeed.dev` / `dopafeed.dev`。`request.base_url` から作らない（production に `config.hosts` が無く、Host ヘッダーを信用できない）。spec/structure が deploy.yml の `proxy.host` と揃っているかを見る。パスキーは安全な文脈でしか動かないので、Mac の LAN IP（http）では iPhone で試せない
- **challenge は DB の `webauthn_challenges` に置き、使い切る。** 用途（`registration` / `authentication` / `reauthentication`）、発行先、期限（`WebauthnChallenge::TTL` = 5 分）を持つ。発行先はログイン済みなら Session、ログイン前は cookie session（暗号化）に入れた乱数で、空の発行先は発行も消費もしない（cookie を持たない要求どうしで challenge を共有させない）。消費は「探して `delete` が 1 行を消せたときだけ成功」とし、同時に届いた完了要求のうち通るのは 1 件だけ。同じ発行先・用途で出し直すと前の challenge は消え、期限切れの行は発行のたびに掃除する（Job を足さない）
- **user handle（`users.webauthn_id`）は 36 文字の乱数。** 認証器に残るので、メールや連番を入れない
- **登録・ログインの両方で `userVerification: required` を指定し、サーバーでも本人確認のフラグを検証する。** 方法（Face ID・パスコード）は端末に任せる。`residentKey: required`（ユーザー名を打たずに選べるパスキー）
- **パスキーの追加と削除は操作ごとに再認証する。** パスワードでのログインを閉じるまではパスワード、閉じた後は登録済みのパスキー。ログイン直後のセッションでも、再認証を通すまでは追加・削除できない。パスワードの再認証にもログインと同じ `rate_limit`（10 回 / 3 分）を掛ける
- **パスキーが 1 本以上あれば、パスワードでのログインを閉じる。** ログインの見せ方を iPhone のホーム画面アプリで確かめてから閉じる。最後の 1 本は通常の削除で消せない（残数の確認と削除を 1 文の SQL にする）。全部失ったときの復旧は docs/runbook.md の console 手順
- 秒数・回数は認証の数字なので dopamine.yml に置かず定数にする（ADR 0005 の REMEMBER_FOR・rate_limit と同じ）

## 採らなかったもの
- **`webauthn-rails` の生成物:** 0.1 系で、2 要素認証や管理画面まで生成して差分が膨らむ。一人用でパスワードを最後に閉じる形に合わない
- **challenge を Rails の session（cookie）に置く:** 同じ cookie を送り直せば使い回せ、同時に届いた要求を 1 件に絞れない
- **ログインから一定時間内なら再認証なしで追加できる案:** 盗まれた cookie がログイン直後のものなら、他人のパスキーを足せる
- **ネットワークで閉じる（Tailscale だけ・IP 制限）、Basic 認証:** 443 を閉じると Let's Encrypt の更新が止まり、iPhone は VPN が常時要る。Basic 認証は iOS のホーム画面アプリで認証の窓が繰り返し出やすい

## 失うもの
- パスワードを閉じた後に iCloud キーチェーンのパスキーを全部失うと、サーバーの console に入れる人しか戻せない
- 開発環境でパスキーを試せるのは Mac の localhost だけで、iPhone の実機確認は本番でしかできない
