# Dopafeed 運用手帳（runbook）

対象: 本番（Lightsail 1 台、Kamal、SQLite + Litestream）。コマンドは nao が Mac から打つ。エージェントは打たない。

## 0. 初回デプロイの前に（一度だけ）
1. S3 バケットを作る（例: `dopafeed-litestream`、東京）。パブリックアクセスは全部ブロック（新規バケットの既定のまま）。
   バージョニングは必須ではないが、Litestream 公式はベストプラクティスとしている。有効にすると漏えいキーによる削除・上書きから
   古い版を戻せる（手順 2 のポリシーに `DeleteObjectVersion` は無い）。
   有効にするなら**ライフサイクル規則を同時に作る**。Litestream は `retention`（72h）を過ぎた WAL を `DeleteObject` で消すが、
   バージョニング下では削除マーカーが付くだけで非現行版は残り、ポリシーに `DeleteObjectVersion` が無いので Litestream 自身も
   物理削除できない。規則が無いと WAL の全履歴が永久に溜まる。規則は「非現行版を 30 日で失効」＋「期限切れ削除マーカーを削除」。
   30 日は 2-g で漏えいに気づくまでの猶予。付けないならバージョニングは切る側に倒し、その理由をここに書き残す
2. そのバケットだけに権限を持つ IAM ユーザーを作り、アクセスキーを発行する。ポリシーはリソースを 2 段に分ける（Litestream 公式 S3 ガイドの形）:
   - `arn:aws:s3:::<バケット>` に `s3:ListBucket` と `s3:GetBucketLocation`
   - `arn:aws:s3:::<バケット>/*` に `s3:GetObject` / `s3:PutObject` / `s3:DeleteObject`
   このユーザーにコンソールパスワードは作らない（CLI 専用）。2-g の `aws iam ...` はこのユーザーでは打てないので、
   Mac の AWS CLI は管理用の身元（IAM Identity Center か管理用 IAM ユーザー）で動かす
2-a. CloudTrail でこのバケットの S3 データイベントを記録しておく（2-g で「漏えいした鍵が何をしたか」を見るため）。
   **ログの保存先は Litestream バケットと別のバケット**にする（例: `dopafeed-cloudtrail`、東京、パブリックアクセス全ブロック）。
   トレイル作成時に「新しい S3 バケットを作成」を選べばよい。同じバケットに置くと、CloudTrail 自身の `PutObject` が再帰的に記録されて
   量が増え続け、漏えいした Litestream の鍵（手順 2 でそのバケット全体に Get / Delete を持つ）で監査記録を読まれ消される。
   手順 2 の IAM ユーザーにはログバケットの権限を一切付けない。
   トレイルを作り、イベントタイプで「データイベント」→ S3 を選び、対象を `dopafeed-litestream` だけに絞る。
   高度なイベントセレクターの画面なら、ログセレクターテンプレートを「カスタム」にし、`resources.ARN` が「次で始まる」`arn:aws:s3:::dopafeed-litestream/` を足す
   （「すべてのイベントをログに記録する」のままだと全バケットが対象になり、ログ用バケット自身も記録する）。readOnly では絞らない。
   「ログファイルの SSE-KMS 暗号化」は外してよい（KMS の鍵代が月 $1。外しても S3 標準の暗号化はかかる）。
   トレイルは既定で管理イベントしか記録せず、S3 の Get/Put/Delete は「イベント履歴」にも出ない。後から有効にしても過去は見えない。
   費用は 10 万イベントあたり $0.10 で、Litestream の PUT 頻度なら月 $0.1 前後 + ログ保存の S3 代
3. 実値は Rails の暗号化 credentials に入れる。平文を永続保存せず、git にも入れない。
   鍵は既にある `config/master.key`（git 外）だけで、`config/credentials.yml.enc` は暗号化されたまま git に入る。
   `credentials:edit` は復号した内容を一時ファイルに書いてエディタで開き、閉じると消す。Zed で開くときは
   `--wait` を付ける（無いと Zed が即座に戻り、編集前に Rails が一時ファイルを読んで閉じる）。
   ```sh
   EDITOR="zed --wait" bin/rails credentials:edit
   ```
   バックアップやクラウド同期をするエディタでは一時ファイルが残りうる。Zed はしないので、そのまま使ってよい。
   開いたエディタに足す:
   ```yaml
   dopafeed:
     user_email: nao@example.com
     user_password: "..."
   litestream:
     access_key_id: "AKIA..."
     secret_access_key: "..."
   anthropic:
     api_key: "sk-ant-..."     # console.anthropic.com で発行。Limits で月の上限額も決めておく
   vapid:                      # 鍵の作り方は §2-h
     public_key: "B..."
     private_key: "..."
     subject: "mailto:<自分のメール>"
   ```
   `.kamal/secrets` に 8 行足す（このファイルは git に入っているが、値は `kamal` 実行時に Mac 上で復号して取る）。
   config/deploy.yml の `env.secret` に名前があるのに 1 行でも欠けると、`kamal deploy` が `Secret '...' not found` で止まる:
   ```sh
   DOPAFEED_USER_EMAIL=$(bin/rails credentials:fetch dopafeed.user_email)
   DOPAFEED_USER_PASSWORD=$(bin/rails credentials:fetch dopafeed.user_password)
   LITESTREAM_ACCESS_KEY_ID=$(bin/rails credentials:fetch litestream.access_key_id)
   LITESTREAM_SECRET_ACCESS_KEY=$(bin/rails credentials:fetch litestream.secret_access_key)
   ANTHROPIC_API_KEY=$(bin/rails credentials:fetch anthropic.api_key)
   VAPID_PUBLIC_KEY=$(bin/rails credentials:fetch vapid.public_key)
   VAPID_PRIVATE_KEY=$(bin/rails credentials:fetch vapid.private_key)
   VAPID_SUBJECT=$(bin/rails credentials:fetch vapid.subject)
   ```
   `bin/rails credentials:fetch` は mise の Ruby が要るので、`kamal` は mise が効いているシェルで打つ。
   確認は値を端末に出さずに行う（`kamal secrets print` 単体は値をそのまま表示するので使わない）:
   ```sh
   kamal secrets print | sed -E 's/=.+/=(set)/; s/=$/=(EMPTY!)/'
   ```
   8 行と `RAILS_MASTER_KEY` が全部 `(set)` なら OK。
   `(EMPTY!)` は credentials のキー名の打ち間違い。
   別案: macOS のキーチェーン（`security add-generic-password -a dopafeed -s LITESTREAM_SECRET_ACCESS_KEY -w` で入れ、
   `.kamal/secrets` で `$(security find-generic-password -a dopafeed -s LITESTREAM_SECRET_ACCESS_KEY -w)`）。どちらも平文ファイル無し。
   DOPAFEED_USER_* は初回起動の `db:prepare` が seed でログインユーザーを 1 件作るときに読む。
   production では既定値が無いので、未設定だと `KeyError` でコンテナが上がらない（意図どおり）。
   2 回目以降の起動では seed は走らない（ユーザーが居れば触らない）
4. `config/deploy.yml` の `LITESTREAM_BUCKET` / `LITESTREAM_REGION` を実際の値にする
4-a. Lightsail を作る（ADR 0003: 今は $7 Micro 1 台。$5 Nano で試して 4-c で上げた）
   1. インスタンス: リージョンは東京（S3 と同じリージョンで遅延が小さい。Lightsail の転送枠は S3 向けも、IN も OUT も消費するので
      安くはならない）、Linux、ネットワークタイプは「デュアルスタック」（IPv6 専用だと静的 IPv4 が付かず、4-b の A レコードも
      Mac からの SSH も成立しない。IPv6 専用の価格表示は $2 安く出るので見間違えない）、ブループリントは「OS のみ」の Ubuntu 24.04 LTS、
      プランは General purpose の $7 Micro（1 GB / 2 vCPU / 40 GB）。$5 Nano（512 MB）は swap 頼みになった（ADR 0003 の 2026-11-07 追記）。
      自動スナップショットは付けない（DB は Litestream が S3 に複製する。プランを上げるときだけ手動で撮る）。
      Lightsail 独自の初月無料トライアルは廃止済み。2025 年 7 月 15 日以降に作った AWS アカウントならクレジット方式の
      Free Tier が充当されうるが、無料になる前提で予算を組まない。
      インスタンス名は作成後に変えられないので決めて付ける（例: `dopafeed-tokyo-1`）。
      x86 なので `builder.arch: amd64` のまま（公式に明記は無い。初回 SSH 時に `uname -m` が `x86_64` を返すのを見る）。
      SSH キーは自分の公開鍵（`~/.ssh/id_ed25519.pub` など）を「Upload key」で登録する。Kamal が Mac の ssh と同じ鍵探索で繋がり、
      AWS 生成の秘密鍵を保管しなくて済む
   2. 静的 IP を作ってアタッチする（再起動で IP が変わらないように）。`config/deploy.yml` の `servers.web` には IP でなく
      `dopafeed.dev` を書いてある（リポジトリが public。4-b の A レコードがこの IP を指していれば Kamal はそのまま繋がる）。
      アタッチ中は無料、外して 1 時間を超えると $0.005/時。1-a でサーバーを作り直すときは古い方から外してすぐ新しい方に付ける
      （2026-11-12 から `servers.web` は `DEPLOY_HOST`（Tailscale IP）を読む。§4）
   3. ファイアウォール（インスタンスの「ネットワーキング」タブ）:
      - 80 / 443 は「任意の IPv4 アドレス」で公開（443 は既定に無いので足す。送信元を Custom で聞かれたら `0.0.0.0/0`）。
        443 は Let's Encrypt の認証（kamal-proxy は 443 で受ける）と本番の https、80 は HTTP → HTTPS 転送に要る。どちらも閉じない
      - 22 は既定の「任意の IPv4 アドレス」ルールを削除し、管理用 Mac の接続元 IP だけを許可するルールを作る
        （「IP アドレスに制限」にチェック、`curl -4 https://checkip.amazonaws.com` で出た IP を入れる）。
        追加だけでは絞れない。同じポートに複数ルールがあると最も緩いものが勝つので、既定ルールは必ず消す。
        作り直すとき「Lightsail ブラウザ SSH を許可」のチェックは付けたままにする（下の退路に使う）。
        `kamal` も Mac から SSH するので、この IP 以外からはデプロイもできない。外出先から打つなら先にルールの IP を変える
      - IPv6 は既定で有効（2021 年 1 月 12 日以降に作ったインスタンスは全部）。IPv6 ファイアウォールにも 22 / 80 が
        「任意の IPv6 アドレス」で生えているので、IPv4 と同じく 22 の既定ルールを消す。残すなら Mac の IPv6 だけに絞る。
        checkip.amazonaws.com は IPv6 非対応（AAAA 無し。`curl -6` でも IPv4 が返る）なので `curl -6 https://ifconfig.co` で取る。
        IPv6 を使わないなら「ネットワーキング」タブで IPv6 自体を無効にしてもよい。80 / 443 は IPv6 も公開でよい
      - 回線が変わって 22 に入れなくなったら、Lightsail コンソールの「ブラウザベースの SSH」から入ってルールの IP を直す。
        ブラウザ SSH は SSH ルールの「Lightsail ブラウザ SSH を許可」で通していて、送信元 IP の制限は受けない。
        ただしチェックを外すか 22 のルールを全部消すと入れなくなる。その場合はコンソールでルールを作り直す
   4. SSH ユーザーは `ubuntu`（root ではない）。`config/deploy.yml` の `ssh.user: ubuntu` を有効にしておく。
      Kamal は root 以外では Docker を自動インストールしないので、先に入れる:
      ```sh
      ssh ubuntu@<静的IP>
      curl -fsSL https://get.docker.com | sudo sh && sudo usermod -aG docker ubuntu
      sudo fallocate -l 1G /swapfile && sudo chmod 600 /swapfile && sudo mkswap /swapfile && sudo swapon /swapfile
      echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
      ```
      swap は Puma + Solid Queue + Litestream + kamal-proxy が一台に同居し、deploy 中は新旧のコンテナが並ぶための保険。
      要らない常駐を止めて 60 MB ほど空ける（Nano で始めたときに入れた。今の Micro はそのスナップショットから作ったので止まっている。いずれもディスク 1 本のサーバーでは使わない。デスクトップ向けか SAN 向け）:
      ```sh
      sudo systemctl disable --now multipathd.service multipathd.socket networkd-dispatcher.service udisks2.service
      sudo systemctl mask --now packagekit.service
      sudo reboot
      ```
      入り直して `free -m` の Swap が 1023 前後、available が Nano で 200 MB 前後（2026-11-07 実測 218 MB）、Micro のアプリ無しは測っていない）、
      `systemctl is-active multipathd multipathd.socket networkd-dispatcher udisks2 packagekit` が全部 `inactive`、`docker --version` が出れば終わり。
      snapd と amazon-ssm-agent は止めない（ブラウザ SSH の退路が SSM に頼るか確かめていない）。unattended-upgrades も止めない（セキュリティ更新）
   5. レジストリは `config/deploy.yml` の `registry.server: localhost:5555` のまま（Kamal の手元レジストリ）。
      `kamal` が Mac の Docker にレジストリのコンテナを立てて push し、サーバーは SSH のポート転送越しにそこから pull する。
      外部レジストリも PAT も要らない。代わりに `kamal setup` / `kamal deploy` の間は Mac で OrbStack を起動しておく。
      イメージも Mac でビルドする（`builder.arch: amd64`）。OrbStack が無ければ `brew install --cask orbstack` で入れて一度起動し、
      `docker version` に Server が出るのを見る。サーバーでビルドする `builder.remote` は使わない（1 GB でも bundle install とアセットのビルドはメモリが足りず、512 MB では落ちる）
      （2026-11-12 から GHCR に替えた。§4）
4-b. ドメイン `dopafeed.dev` は Cloudflare Registrar で取り、DNS は Cloudflare に置く（Lightsail の DNS ゾーンは使わない）
   1. 取得: Cloudflare ダッシュボード → Domain Registration → Register Domains で `dopafeed.dev` を検索して購入する（2026-11-07 取得済み）。
      Cloudflare は原価販売（レジストリ + ICANN 料金に上乗せ無し）で、更新も同額。
      メール認証とカードが要る。無料プランでよい。自動更新は既定でオンなので切らない（切れるとオリジンが変わり、
      ホーム画面の PWA と Push の購読が全部無効になる）。WHOIS の個人情報は無料で非公開になる。
      新規登録から 60 日は他社へ移管できない。ネームサーバーは Cloudflare 固定で、登録中は他社 DNS に変えられない
   2. A レコード: Cloudflare の DNS → Records → Add record。Type `A`、Name `@`、IPv4 address は 4-a-2 の静的 IP、
      **Proxy status は「DNS only」（灰色の雲）**、TTL は Auto。
      Proxied（橙色の雲）にしない。kamal-proxy が Let's Encrypt の認証（443 番）と HTTP → HTTPS 転送を
      自分で行う設計（ADR 0003）で、Cloudflare が TLS を終端すると発行経路も下の確認も Cloudflare の挙動に左右される。
      CDN / WAF が欲しくなったら SSL/TLS を Full (strict) にしてから切り替える別作業（ADR を足す）。
      4-a で IPv6 を残しているなら `AAAA` も同じく DNS only で足す。消したなら足さない。IPv6 アドレスは静的 IP のように
      固定できず、インスタンスを削除すると解放される。1-a で作り直したら AAAA を書き換える。
      AAAA を足したら `curl -6 -I https://dopafeed.dev/up` が 200 を返すのを見る。Docker の公開ポートが IPv6 で待ち受けるかは
      daemon の ip6tables 設定に依存し、届かないと IPv6 優先の iPhone 回線で遅延や失敗が起きる。返らなければ AAAA を消す
   3. 反映確認: `dig +short dopafeed.dev` が静的 IP を返す（数分で反映）。Cloudflare の IP が返るなら Proxied になっている
   4. `config/deploy.yml` の `proxy:` が `ssl: true` / `host: dopafeed.dev` になっていることを確認する（既に書いてある）
   **TLS が有効で HTTP → HTTPS に転送されることを確認するまで、ログイン画面にパスワードを入力しない。**
   production.rb の `assume_ssl` は通信を暗号化しない。proxy が HTTP を通していると Rails は「HTTPS で届いた」と
   扱うため転送も起きず、送ったパスワードは平文で流れる（secure Cookie が落ちてログインが成立しないのは結果であって防御ではない）。
   確認: `curl -I http://<ドメイン>/up` が 301/308 で https へ、`curl -I https://<ドメイン>/up` が 200
5. `kamal config` で env が解決されることを確認し、`kamal build push` で Dockerfile（Litestream の COPY を含む）が通ることを確認
6. 初回は `kamal setup`（kamal-proxy の導入とデプロイをまとめて行う）、2 回目以降は `kamal deploy`。起動ログに `litestream` の `replicating to: name="s3"` が出れば複製が動いている
   `target failed to become healthy within configured timeout` で止まったら、起動が `deploy_timeout`（config/deploy.yml、120 秒）に
   間に合っていないか、`/up` が失敗している。止められたコンテナのログを時刻付きで見る（接続できなかった行だけ除き、`/up` の status は残す）:
   `ssh ubuntu@<静的IP> 'docker logs -t $(docker ps -a -q --filter label=service=dopafeed --latest) 2>&1 | grep -v "Unable to proxy request" | head -60'`。
   見分け方: `Listening on` が出ないまま止められていれば遅さ（`deploy_timeout` を延ばす）。`Listening on` の前に例外があれば起動の失敗。
   `Listening on` の後も `/up` の行が 200 以外（500・404 など）なら、起動はしていて `/up` か転送先のポートがおかしい
7. 最初のフィードを足す。購読を足す画面はまだ無いので console で入れる（取得は recurring.yml で 30 分おき。待たずに回すなら下の 2 行目）:
   ```sh
   kamal console
   ```
   ```ruby
   Feed.create!(title: "Ruby on Rails Blog", url: "https://rubyonrails.org/blog/feed.xml", site_url: "https://rubyonrails.org/blog")
   FetchAllFeedsJob.perform_later
   ```
   要約は「読む」を押した記事にだけ Job が付ける（ADR 0015。取り込んだだけでは付かない）。付いたかは console で見る（成功した呼び出しはログに出ない。`[claude]` が出るのは予算切れなどで捨てたときだけ）:
   ```ruby
   [Article.count, Article.where.not(summary: nil).count, ClaudeApiCall.where(created_at: Time.current.all_day).count]
   ```
8. メモリを見る（初回と、しばらく使った後）。値は Issue に残す（プランを上げるか、fork・YJIT を戻すかの判断材料）:
   ```sh
   ssh ubuntu@<静的IP> 'free -m; docker stats --no-stream; sudo dmesg | grep -i oom'
   ```
   Solid Queue が Puma の中で動いているかは `kamal console` で `SolidQueue::Process.pluck(:kind, :pid)`。
   pid が全部同じで `Supervisor(async)` があれば async（ADR 0003 の 2026-11-07 追記）

4-c. プランを上げる（Nano → Micro は 2026-11-07 に実施。ADR 0003 の基準に当たったら）
   **新旧 2 台のアプリを同時に動かさない。** 両方が同じ S3 のパスへ複製してバックアップが壊れ、定期ジョブと Push が二重になり、
   Claude の日次予算も DB ごとに数えるので倍使える。
   **§4.4 で 22 番を閉じた後は、下の 3・5・6 を読み替える**: 3 では 22 番を開けない（ブラウザ SSH だけ）。5 は `ssh-keygen -R <100.x>` のあと `ssh ubuntu@$DEPLOY_HOST`。
   スナップショットには Tailscale の状態も写るので、古い方を止めてから新しい方を起こせば同じ 100.x で tailnet に戻るはず（`tailscale status` で確かめる。
   戻らなければブラウザ SSH から §4.1 の 2 をやり直し、Environment の `DEPLOY_HOST` と Mac の `~/.zshrc` を新しい値にする）。6 は `servers.web` ではなく `DEPLOY_HOST` を見る
   1. `kamal app stop` で必ず止めてから、Lightsail でインスタンスの手動スナップショットを撮る（DB が静止した状態で写る。
      止めたコンテナはスナップショットから作った新しい方でも勝手には上がらない）
   2. スナップショットから新しいインスタンスを作る。プランだけ上のもの（2026-11-07 は $7 Micro）を選び、名前は新しく付ける（例: `dopafeed-tokyo-2`）
   3. **静的 IP を付け替える前に**、新しい方のファイアウォールを 4-a-3 のとおりにする（22 番が全開で上がることがある）
   4. 静的 IP（`dopafeed-ip`）を古い方から外して新しい方に付け、**古いインスタンスはすぐ Lightsail で停止する**（削除は 7 で）。
      静的 IP が同じなので A レコードも `servers.web`（`dopafeed.dev`）も書き換えない
      ただし AAAA を置いているなら、IPv6 は新しいインスタンスで変わる。5 で名前から繋ぐ前に新しい IPv6 へ書き換えるか消す
      （古いままだと ssh と Kamal が止めた古い方の IPv6 へ繋ぎに行き、IPv6 の利用者も古い方へ届く）
   5. Mac で `ssh-keygen -R dopafeed.dev` と `ssh-keygen -R <静的IP>` の両方を打ってから `ssh ubuntu@dopafeed.dev` で入る
      （作り直しでホスト鍵が変わり、そのままだと ssh も kamal も止まる。known_hosts には名前と IP の両方で載っている）
   6. `config/deploy.yml` はそのまま `kamal deploy`（async・YJIT 無しのまま上げる。2026-11-07 はこれで available 400 MB）。
      `SOLID_QUEUE_MODE` と `YJIT_ENABLED` の行を消して fork・YJIT 有効の既定に戻すかは、8 の `free -m` と `docker stats` を
      しばらく見てから別に決める（fork は Ruby プロセスが 4 本増え、deploy 中は新旧のコンテナが重なる）
   7. 1-e で複製が続いているのを確かめたら（スナップショットの時刻は引き継がれるので `wal` の時刻で見る）古いインスタンスを消す（止めていても料金がかかる）。手動スナップショットは戻り先として数日残してから消す
   volume ごと移るので Litestream からの復元は要らない

`LITESTREAM_BUCKET` / `LITESTREAM_REGION` が無いと server は起動しない（bin/docker-entrypoint）。バックアップ無しで静かに動くより止まるほうを選んでいる（ADR 0004）。

## 1. 復元

### 1-a. サーバーを作り直す（自動復元）
§4.4 で 22 番を閉じた後は、新しいインスタンスにはブラウザ SSH で入り、§0 4-a の 3 では 22 番を開けず、先に §4.1 の 2・3・5 をやって
Environment の `DEPLOY_HOST` と Mac の `~/.zshrc` を新しい 100.x にしてから `kamal setup` を打つ。
新しいインスタンスで §0 4-a の 1〜4 をやり直す（静的 IP は古い方から外して付け替え、Mac でホスト鍵を消す（4-c-5）。`ssh.user: ubuntu` なので Kamal は
Docker を入れてくれない。swap とファイアウォールも手で入れる）。そのうえで `kamal setup`（デプロイを含む。`kamal deploy` を
別に打つ必要は無い）。volume が空なので entrypoint の
`litestream restore -if-db-not-exists -if-replica-exists` が S3 から `storage/production.sqlite3` を戻してから Puma が上がる。
cache / queue / cable の DB は複製していない。`db:prepare` が空で作り直す（キャッシュは消え、実行待ちジョブは失われる。recurring.yml の定期ジョブは次回また積まれる）。

### 1-b. 動いているサーバーの DB を最新の複製に戻す（手動）
```sh
kamal app stop
kamal app exec "litestream restore -config config/litestream.yml -o /rails/storage/restored.sqlite3 /rails/storage/production.sqlite3"
kamal app exec "mv /rails/storage/production.sqlite3 /rails/storage/production.broken.sqlite3 && mv /rails/storage/restored.sqlite3 /rails/storage/production.sqlite3"
kamal app start
```
`kamal app stop` の後は稼働コンテナが無いので `--reuse` は使えない。`--reuse` 無しの `kamal app exec` は
同じ image・env・volume で一時コンテナを起こして実行する（entrypoint は server 以外のコマンドを素通しする）。
`-o` を付けないと「既にファイルがある」で止まる。壊れた DB は消さず `.broken` で残す。

### 1-c. 特定の時刻に戻す（誤操作の取り消し）
```sh
kamal app stop
kamal app exec "litestream restore -config config/litestream.yml -timestamp 2026-10-23T03:00:00Z -o /rails/storage/restored.sqlite3 /rails/storage/production.sqlite3"
```
続きは 1-b と同じ（mv して `kamal app start`）。戻せる範囲は `config/litestream.yml` の `retention`（72h）。UTC で指定する。

### 1-d. 復元後の確認
```sh
kamal console
```
```ruby
[Feed.count, Article.count, User.count]   # 本番の初回起動直後は [0, 0, 1]（seed は User だけ。フィード・記事は dev/test 専用）
Article.maximum(:created_at)              # 復元後は「障害前に見えていた最新記事の時刻」と突き合わせる
```
復元の合否は件数の固定値ではなく、障害前の記憶（最新記事・XP）と比べて判断する。[0, 0, 1] は「空のバックアップから復元した」のではなく「まだ何も取り込んでいない」正常な状態でもありうる。

### 1-e. 複製が生きているかの確認
```sh
kamal app exec --reuse "litestream snapshots -config config/litestream.yml /rails/storage/production.sqlite3"
kamal app exec --reuse "litestream wal -config config/litestream.yml /rails/storage/production.sqlite3 | tail"
```
snapshots が一つも無い、wal の最新が何時間も前、なら複製が止まっている。`kamal logs | grep litestream` でエラーを見る。

## 2. ジョブ失敗の見方（Solid Queue）
ジョブは Puma の中で動く（`SOLID_QUEUE_IN_PUMA=true`）。別プロセスは無い。

### 2-a. まずログ
```sh
kamal logs -f | grep -E "SolidQueue|Error|\[claude\]"
```

### 2-b. 失敗したジョブの一覧
```sh
kamal console
```
```ruby
SolidQueue::FailedExecution.includes(:job).order(created_at: :desc).limit(20).map { |f|
  [f.job.class_name, f.job.arguments, f.error["exception_class"], f.error["message"]]
}
```

### 2-c. 直して再実行 / 捨てる
```ruby
SolidQueue::FailedExecution.find(ID).retry      # もう一度積む
SolidQueue::FailedExecution.find(ID).discard    # 諦める
SolidQueue::FailedExecution.find_each(&:retry)  # 全部やり直す（原因を直してから）
```

### 2-d. 「失敗」に見えて失敗でないもの
- **Claude の予算切れ**: `Claude::BaseJob` は `Claude::Budget::Exhausted` を `discard_on` している。FailedExecution には残らず、ログに `[claude] <Job> discarded: Claude daily call limit reached (200/200)` と出る。翌日（Time.zone の暦日）に自然に戻る。上限は config/dopamine.yml の `claude.daily_call_limit`。
  ```ruby
  Claude::Budget.new.used_today   # 今日の呼び出し数
  Claude::Budget.new.remaining
  ClaudeApiCall.where(created_at: Time.current.all_day).group(:purpose).count
  ```
- **recurring.yml の定期ジョブが二重に積まれていない**: `SolidQueue::RecurringTask.all` と `SolidQueue::RecurringExecution.count` で確認

### 2-e. 積まれたまま動かない
```ruby
SolidQueue::ReadyExecution.count      # 待ち
SolidQueue::ClaimedExecution.count    # 実行中（これが減らないならワーカーが死んでいる）
SolidQueue::Process.all               # 生きているワーカー。無ければ Puma を再起動: kamal app boot
```

## 2-f. パスワードを忘れたとき
メールでのパスワードリセットは無い（本番に SMTP が無いので、Unit 15 で /passwords 一式を消した。ADR 0005 追記）。
一人用なので console で直す:
```sh
kamal console
```
```ruby
user = User.sole
user.update!(password: "新しいパスワード")
user.sessions.destroy_all   # 既存の Cookie を全部無効にする（Rails 標準のリセットも同じことをする）
```
パスワードを変えただけでは、盗まれた Cookie のセッションは生き残る。必ず `sessions.destroy_all` まで。

### パスキーが使えなくなったとき（端末をなくした・キーチェーンを消した）
パスキーが 1 本でもあるとパスワードでのログインは閉じている（ADR 0041）。鍵を全部消すとパスワードでの入口が開くので、
消すのと同時にパスワードを変え、すぐにログインしてパスキーを足し直す（足した時点で入口はまた閉じる）。
```sh
kamal console
```
```ruby
User.sole.recover_from_lost_passkeys!(password: "新しいパスワード")
# 鍵・進行中の challenge・セッション（なくした端末の Cookie を含む）を消し、パスワードを入れ替える。1 つのトランザクション
```
1. ログイン画面に「パスワード」の欄が戻ったのを確かめ、新しいパスワードでログインする
2. 設定 →「パスキー」で、手元の端末で足し直す
3. 鍵を消してから足し直すまでは、パスワードだけで入れる。途中で止めない
4. 手元の端末の設定 → パスワード（iCloud キーチェーン）に dopafeed.dev の古いパスキーが残っていれば消す。サーバーには無いので、選んでも「うまくいきませんでした」になる

## 2-g. AWS アクセスキーの交換・漏えい対応
対象は Litestream 用 IAM ユーザー（§0 手順 2）の鍵。IAM ユーザーは鍵を同時に 2 本持てるので、通常の交換は複製を止めずにできる。
漏えい時は順番が逆で、止めるのが先、復旧が後。

### 通常の交換（年に一度程度）
1. 新キーを発行する。IAM コンソールの「セキュリティ認証情報」→「アクセスキーを作成」。旧キーは Active のまま
   ```sh
   aws iam create-access-key --user-name <IAMユーザー>    # CLI なら
   ```
2. credentials を新キーに書き換えてデプロイする。環境変数はコンテナ起動時に渡るので、コンテナを作り直さないと効かない。
   `kamal deploy` を使うのは、通常のデプロイと同じ経路（ビルド・push・起動）で動作確認を兼ねるため
   ```sh
   EDITOR="zed --wait" bin/rails credentials:edit         # litestream.access_key_id / secret_access_key
   kamal secrets print | sed -E 's/=.+/=(set)/; s/=$/=(EMPTY!)/'
   git add config/credentials.yml.enc && git commit -m "credentials: Litestream の鍵を交換"   # 暗号化済み。コミットしてよい
   kamal deploy
   ```
3. S3 複製が新キーで動いていることを確認する（1-e）。起動ログに `replicating to: name="s3"` が出て、
   `litestream snapshots` の最新時刻が今になっていればよい。記事を 1 件読むなど書き込みを起こし、`wal` が増えるのも見る
4. 旧キーを無効化し、数日置いてから削除する。無効化の前に旧キーの最終使用が切替前で止まっているのを見れば、複製を止めずに判定できる
   （最終使用の反映には遅れがあるので、切替直後の値は信用しない）。無効化で 1-e が赤くなったら旧キーがまだどこかで使われている。Active に戻して調べる
   ```sh
   aws iam get-access-key-last-used --access-key-id <旧AKIA>
   aws iam update-access-key --user-name <IAMユーザー> --access-key-id <旧AKIA> --status Inactive
   aws iam delete-access-key --user-name <IAMユーザー> --access-key-id <旧AKIA>   # 数日後
   ```

### 漏えいしたとき（疑いだけでも）
1. **旧キーを即 Inactive にする**（上の `update-access-key`、またはコンソール）。削除ではなく無効化。削除は不可逆で誤報だったときに
   戻せない（監査の面では差が無い。削除しても CloudTrail の記録には鍵 ID が残る）。この時点で S3 複製は止まるので、以降は急ぐ。
   AWS が先に検知していると IAM ユーザーに `AWSCompromisedKeyQuarantineV3` が付き、メールとサポートケースが来る。このポリシーは外さず
   ケースの指示に従う。同じユーザーでの鍵の作成・更新も拒否されるので、復旧は下の手順 2 で作り直す新ユーザーで行う
2. **一時認証情報を封じる。ユーザーはまだ消さない**。`sts:GetSessionToken` は権限不要で呼べ、漏えいキーから最大 36 時間有効な
   一時認証情報を同じ権限で取られている可能性がある。鍵を Inactive にしても削除しても、発行済みの一時認証情報は無効にならない。
   封じ方は旧ユーザーに `Deny *` のインラインポリシーを付ける。一時認証情報の権限はリクエストごとに再評価されるので、付けた時点で効く。
   ```sh
   aws iam put-user-policy --user-name <IAMユーザー> --policy-name deny-all-after-leak \
     --policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Deny","Action":"*","Resource":"*"}]}'
   ```
   ここでユーザーを削除してしまうと、手順 3 で見る「最終使用」と `list-access-keys` の証拠が消える。削除は手順 5 で。
   復旧用には**新しい IAM ユーザー**を作り、§0 手順 2 のポリシーを付けて新キーを発行する（旧ユーザーは Deny が付いたまま証拠保全）
3. 被害を見る。IAM コンソールの「最終使用」（反映に遅れあり）と、§0 2-a で記録している S3 データイベントを Athena で（2-a はトレイルだけで CloudTrail Lake のイベントデータストアは作っていない）
   旧 AKIA について検索する。CloudTrail の「イベント履歴」には S3 の読み書きは出ない。出るのは管理イベントだけなので、そこでは
   旧 AKIA で `GetSessionToken` が成功していないか、許可外の API で AccessDenied が出ていないかを見る。
   権限はバケット 1 つの Get/Put/Delete/List なので、起きうるのは複製の読み出し・削除・**上書き（改ざん）** まで。
   `aws s3 ls s3://<バケット>/production.sqlite3/ --recursive --region ap-northeast-1`（管理用の身元で打つ。旧キーは Inactive）で、
   スナップショットと WAL が残っているか、LastModified が疑い時刻以降に不自然に動いていないか、サイズが異常でないかを見る。
   消されていたか書き換えの疑いがあるなら **S3 からは復元しない**。サーバー上の `storage/production.sqlite3` が唯一の正。
   `kamal app exec --reuse "sqlite3 /rails/storage/production.sqlite3 '.backup /rails/storage/emergency.sqlite3'"` で退避してから先へ進む。
   あわせて IAM のユーザー一覧に不審なユーザーや鍵が増えていないか、`aws iam list-access-keys --user-name <IAMユーザー>` で
   鍵が 2 本になっていないかも見る。これらの出力は手順 5 で旧ユーザーを消す前にファイルに残す:
   ```sh
   aws iam get-access-key-last-used --access-key-id <旧AKIA> > leak-<日付>-last-used.json
   aws iam list-access-keys --user-name <IAMユーザー> > leak-<日付>-keys.json
   ```
4. 新ユーザーの鍵で通常の交換の 2〜3 を行い複製を復旧する。複製が止まっている間の書き込みは S3 に無い。
   改ざんの疑いがあったなら、復旧前に S3 の `production.sqlite3/` 配下を消して空から複製し直す（1-a の自動復元が汚染データを拾わないように）
5. 証拠を取り終えたら旧ユーザーを鍵ごと削除する（`Deny *` を付けたまま 36 時間置く必要は無い。ユーザーが消えれば一時認証情報の認証も失敗する）。
   Inactive の鍵も Deny 付きのユーザーも残さない
6. 漏えい経路を塞ぐ。git の履歴に入っていたら `git log -p -S <AKIA>` で場所を特定し、履歴からも消して force push する
   （ローカルは `credentials:edit` の一時ファイルか `.kamal/secrets` の書き間違いが典型）。読まれたのが S3 の中身なら、
   そこには記事と読書ログしか無いが、`production.sqlite3` には `users.password_digest` と `sessions` が入っている。
   2-f の手順でパスワードを変え、セッションを全部破棄する

## 2-h. Web Push の VAPID 鍵（ADR 0013）

通知（Install 画面の「通知を許可する」）に要る。無くても起動はするが、Install が「サーバーに通知の鍵がありません」を出し、購読を受け付けない。

### 作る（一度だけ）
鍵は手順 0-3 と同じく credentials に入れ、`.kamal/secrets` では復号して取る（秘密鍵を平文のファイルや git に残さない）。
```sh
bin/rails runner 'k = WebPush.generate_key; puts "  public_key: #{k.public_key}", "  private_key: #{k.private_key}"'
```
出た 2 行を `EDITOR="zed --wait" bin/rails credentials:edit` で開いた中に `vapid:` の下に貼り、`subject` を足す:
```yaml
vapid:
  public_key: "B..."
  private_key: "..."
  subject: "mailto:<自分のメール>"
```
`.kamal/secrets` に 3 行足す（config/deploy.yml の env.secret に名前は入っている。**無いと `kamal deploy` が `Secret 'VAPID_PUBLIC_KEY' not found` で止まる**ので、deploy.yml にこの 3 行が入った版を出す前に済ませる）:
```sh
VAPID_PUBLIC_KEY=$(bin/rails credentials:fetch vapid.public_key)
VAPID_PRIVATE_KEY=$(bin/rails credentials:fetch vapid.private_key)
VAPID_SUBJECT=$(bin/rails credentials:fetch vapid.subject)
```
確認は 0-3 と同じ `kamal secrets print | sed ...` で 3 行が `(set)`。手元で試すなら、サーバーを起動するシェルで `export VAPID_PUBLIC_KEY=... VAPID_PRIVATE_KEY=... VAPID_SUBJECT=...`（Rails は `.env` を読まない）。無いままでも動き、Install が「鍵が無い」を出すだけ。

### 通知が来ないとき
送るのは `Push::DispatchJob`（recurring.yml、10 分おき）。`kamal logs` で `[push]` を探す: `discarded` は購読を消した（410 / 404 / 内部アドレス / 壊れた鍵。iPhone の Install で許可し直す）、`failed` は残して次の回に送り直す（401 / 403・5xx・429・413・接続エラー）。`WebPush::Unauthorized` が続くなら鍵の交換後に行を消していないか、`VAPID_SUBJECT` が Push サービスに蹴られている。`VAPID 鍵が読めません` / `subject が mailto: か https: ではありません` は ENV の不備で、購読は消していない（2-h の作り方で入れ直す）。印は `bin/rails runner 'puts PushSubscription.pluck(:id, :digest_sent_on, :streak_warning_sent_on).inspect'`。ダイジェストは 24 時間以内に届いた未読が無い朝は出ず、警告は今日 1 本でも読んでいれば出ない（仕様）。

### 交換する（漏えいしたとき）
鍵を変えると既存の購読は全部送れなくなる。credentials の `vapid:` を作り直して deploy したあと `bin/rails runner 'PushSubscription.delete_all'` で行を消し、iPhone の Install を開いて「通知を許可する」を押し直す（Install は古い鍵の購読を見つけると解除してボタンを有効に戻す。iOS 側の許可は残っているのでダイアログは出ず、購読だけ作り直される）。

## 2-i. 判定の API キー（ADR 0024）

記事の中身の採点（TypeSafe の Jev）に要る。`config/dopamine.yml` に `judgment` の節が無い間は、鍵があっても判定は積まれない。

TypeSafe で作った鍵を `EDITOR="zed --wait" bin/rails credentials:edit` で `typesafe:` の下に `api_key: "..."` として入れ、`.kamal/secrets` に 1 行足す。自動デプロイは main の `.kamal/secrets` と `config/credentials.yml.enc` を読むので、**config/deploy.yml の env.secret にこの名前が入る PR のブランチに、この 1 行と鍵を入れた credentials をコミットしてからマージする**（手元の編集だけでは足りない。無いまま main に入ると、自動デプロイが `Secret 'TYPESAFE_API_KEY' not found` で止まる。手順は 4 の `KAMAL_REGISTRY_PASSWORD` と同じ）:
```sh
TYPESAFE_API_KEY=$(bin/rails credentials:fetch typesafe.api_key)
```
手元で試すなら、打つシェルで `export TYPESAFE_API_KEY=$(bin/rails credentials:fetch typesafe.api_key)`（Rails は credentials を環境変数に移さない）。yml の `judgment.model` に書ける名前は `curl -s -H "Authorization: Bearer $TYPESAFE_API_KEY" https://api.typesafe.ai/v1/models` の `name`。

確かめるのは `bin/rails 'judgments:backfill[3]'`（完読した未判定の記事を新しい順に 3 本採点し、点を出す。本番ではコンテナの中で打つ）と `bin/rails judgments:status`（合計点ごとの本数と実費）。失敗の理由は `ArticleJudgment.failed.pluck(:article_id, :error)`。やり直すにはその行を消して記事を開き直す。4xx で拒まれた要求（鍵の誤り・残高切れ・yml のモデル名の誤り・要求の形）と予算切れは行を残さず、`kamal logs` の `[judgments]` に出る（直せば、開き直した記事から判定される。手元なら `log/development.log`）。`judgments:backfill` はこれらの理由を画面に出して止まり、一時的な失敗（接続エラー・タイムアウト・429・5xx）は理由を出して次の記事へ進む（どちらも行を残さないので、打ち直せばまた試す）。

カードの枠は判定が届いた時に決まり、以後は動かない（ADR 0026）。過去のカードの枠を今の境界（yml `cards.rarities` の `min_total`）で付け直すのは `bin/rails judgments:regrade`。引数なしは下見で、動くカードを 1 行ずつ出すだけ。書き換えるのは `bin/rails 'judgments:regrade[apply]'`（書き換えた枠は元に戻せない。戻すなら §1-c の時刻指定の復元）。判定の無い・失敗した記事のカードは動かさない。抽選の時代のカードは、migration が common をノーマル、jackpot を SS レアに読み替えているので、`judgments:backfill` で採点してから `judgments:regrade` を打つと、中身の点の枠に替わる（金だったカードが下がることがある）。境界を変えたときも、`judgments:status` で分布を見てから打つ。

判定の物差しを 6 軸の関心と使い道に改めた後（ADR 0047）: 前の物差しで判定した記事は `judgments:status` の「前の物差し N」に数えられ、カードの裏に点が出ない。付け直すかどうかは nao が決める。付け直すなら `judgments:backfill[N]`（前の物差しの記事も、未判定と並べて完読の新しい順に拾う。1 本ごとに Jev を 1 回呼ぶ）→ `judgments:status` で分布を見る → `judgments:regrade`（下見）→ `[apply]`。判定し直した行も旧い 6 列の点は残る（判定の時刻・モデル・費用は新しい判定で上書き）。判定し直しに失敗した記事は理由を残して前の物差しのままになり、次の backfill では拾わない（直らない失敗に払い続けない。やり直すなら `failed_at` と `error` を空にする）。

図鑑に「判定中」のカードが残り続けるとき（Job が例外で終わった、プロセスごと止められた、本文の取得が済んでいない）: 完読前の記事は開き直せば判定を積み直す。完読済みのカードは `judgments:backfill` が拾う（完読した未判定の記事を採点し、枠も書く）。backfill が鍵・残高・上限で止まったときと一時的な失敗のときは、枠を判定中のまま残す（ここで一番下の段に決めると、直して打ち直しても枠が動かないため）。直して打ち直せば決まる。本文の取得が済んでいない記事（`Article.where(content_fetched_at: nil)`）は backfill の対象にならないので、先に `FetchArticleContentJob.perform_now(article)` を打つ。

枠の名前を 4 段に替えた版（ADR 0026）を配った直後は、入れ替わりの数十秒に古い版が古い名前（common / jackpot）で行を作ることがある。その行は開けず、読了もできない。配った後に 1 回確かめる:
```sh
bin/rails runner 'p Reading.where.not(tier: [ nil, *Dopamine.rarity_names ]).pluck(:id, :tier)'
```
空でなければ読み替える: `bin/rails runner 'Reading.where(tier: "common").update_all(tier: "normal"); Reading.where(tier: "jackpot").update_all(tier: "ss_rare")'`。

## 2-j. 古い記事の自動削除（ADR 0027）

毎時 42 分に `PurgeArticlesJob` が、削除済みの記事（削除から `retention.dismissed_days` 日）と未読の記事（取得から `retention.unread_days` 日）を消す。保存した記事、完読した記事（カード）、前の読書日から開いた・戻った記事は消さない。消した記事は `purged_articles` に目印が残り、フィードに載っていても取り直さない。

- 手で回す: `bin/rails articles:purge`（本番はコンテナの中で。消した本数を出す）
- 何本消したか: `kamal logs` の `[retention]`、または `bin/rails runner 'p PurgedArticle.group(:reason).count'`
- 止める: `config/dopamine.yml` の `retention` の鍵を消してデプロイする（鍵の無い区分は消さない）
- 誤って消えた: 1-c の時刻指定の復元（72 時間まで）。目印だけ消しても記事は戻らない（次の取得で、まだフィードに載っている項目だけが新着として入り直す）

## 2-k. 読み上げのトークン（さくらの AI Engine、ADR 0038）

声を持つ人物（personas の `voice_model` と `voice_credit` を入れた人）のコメントを読み上げるのに要る。`config/dopamine.yml` に `speech` の節（`chunk_chars`・`timeout_seconds`・`monthly_call_limit`）が無い間は、トークンがあっても声は作らない。

1. さくらのクラウドのコントロールパネルで AI Engine を始め、プランを選ぶ（電話認証とクレジットカードの登録が要る）
2. 「利用可能なモデル」で使う声（春日部つむぎなど）の利用規約に同意し、`model` と `voice` の値を控える（人物の欄に入れる）
3. 「アカウントトークン」で発行する（`<UUID>:<シークレット>`。再表示できない）。`EDITOR="zed --wait" bin/rails credentials:edit` で `sakura_ai:` の下に `token: "..."` として入れ、`.kamal/secrets` に 1 行足す。2-i と同じく、**config/deploy.yml の env.secret にこの名前が入る PR のブランチに、この 1 行と鍵を入れた credentials をコミットしてからマージする**（無いまま main に入ると、自動デプロイが `Secret 'SAKURA_AI_TOKEN' not found` で止まる）:
```sh
SAKURA_AI_TOKEN=$(bin/rails credentials:fetch sakura_ai.token)
```

今月の回数は `bin/rails runner 'puts SpeechCall.where(created_at: Time.current.all_month).count'`、さくら側の数はコントロールパネルの「利用量」。失敗の理由は `PersonaComment.where.not(speech_error: nil).pluck(:id, :speech_error)`。`混み合っているか、今月の無償枠を使い切った` は 429（無償枠を超えるとさくらが返す）。声の決まりを付ける前に書いたコメント（`written_for_voice` が false）は読み上げない。

## 2-l. カードのタグ（ADR 0049）

完読した記事に Claude がタグを付ける。`config/dopamine.yml` に `tags.max_per_card` が無い間は付けない（鍵は `ANTHROPIC_API_KEY` を要約と共用）。呼び出しは `claude_api_calls` に `purpose: "tags"` で残り、日次の上限を要約・週報と分け合う。

- 入れる前に読んだカード、失敗したカード（ログの `[claude] Claude::TagArticleJob`）はタグ無しのまま残る。`bin/rails 'tags:backfill[20]'`（完読してタグの無い記事を新しい順に 20 本。本番ではコンテナの中で打つ）で Job に積む（Solid Queue が順に付ける。日次の上限に当たった分は捨てられ、次に打てばまた積む）。結果は下の「付いたタグを見る」とログで見る
- 付いたタグを見る: `bin/rails runner 'Tag.joins(:article_tags).group(:name).count.sort_by { -_2 }.each { puts _1.join(" ") }'`
- 既定のタグ（50 個）は `Tag::PRESETS`。増やす・減らすのは PR で

## 3. よく使う
```sh
kamal logs            # tail
kamal console         # rails console（alias）
kamal shell           # bash
kamal dbc             # sqlite3 の対話
```

## 4. 自動デプロイ（GitHub Actions、ADR 0021）
main に push（PR のマージ）すると、Actions の Deploy が CI を通してから `kamal deploy` を打つ。runner は Tailscale で tailnet に入り、サーバーの 22 番へ繋ぐ。
イメージは GHCR（`ghcr.io/philosophynote/dopafeed`）。ワークフローは `.github/workflows/{ci,deploy,rollback}.yml`（GitHub App に workflows 権限が無いので nao が置く）。

### 4.1 下準備（一度だけ。2026-11-12 に済んだもの）
0. Mac に Tailscale を入れ、同じ口座でログインする（5 と §4.2 で tailnet 越しに入るため）
1. Tailscale の Access controls（JSON editor）を次にする。既定の全許可と `ssh` の段は消す:
   ```json
   {
     "tagOwners": {"tag:prod": ["autogroup:admin"], "tag:ci": ["autogroup:admin"]},
     "grants": [
       {"src": ["autogroup:member"], "dst": ["tag:prod"], "ip": ["tcp:22"]},
       {"src": ["tag:ci"],           "dst": ["tag:prod"], "ip": ["tcp:22"]}
     ]
   }
   ```
2. サーバーに入れる。`--ssh` は付けない（Tailscale SSH は使わない）:
   ```sh
   curl -fsSL https://tailscale.com/install.sh | sh
   tailscale version                      # 1.104.4 以上
   sudo tailscale up --advertise-tags=tag:prod --hostname=dopafeed-tokyo-2
   sudo tailscale set --auto-update
   tailscale ip -4                        # これが DEPLOY_HOST
   tailscale debug prefs | grep RunSSH    # false
   ```
   管理画面の Machines で `dopafeed-tokyo-2` が `tag:prod`・Expiry disabled になっていることを見る
3. sshd: `PasswordAuthentication no`（Lightsail の既定）、`PermitRootLogin no`（`/etc/ssh/sshd_config.d/10-no-root.conf`）。`sudo sshd -T | grep -E '^(passwordauthentication|permitrootlogin)'` で両方 `no`
4. Tailscale の Settings で GitHub Actions 用の federated identity を作る。Subject `repo:philosophynote@78991083/dopafeed@1429876541:environment:production`（2026 年夏より後に作ったリポジトリは、名前の後ろに持ち主とリポジトリの番号が付く形で GitHub が身分証を出す。番号は `curl -s https://api.github.com/repos/philosophynote/dopafeed` の `owner.id` と `id`。名前だけの形では Cannot validate subject で弾かれる）、scope は `auth_keys` の書き込み、tag は `tag:ci`。Client ID と Audience が出る
5. デプロイ専用の鍵（Mac で）。個人の鍵は流用しない:
   ```sh
   ssh-keygen -t ed25519 -f ~/.ssh/dopafeed_deploy -N "" -C github-actions-deploy
   ssh ubuntu@<2 で出た 100.x> 'cat >> ~/.ssh/authorized_keys' < ~/.ssh/dopafeed_deploy.pub
   ```
6. GitHub のリポジトリ Settings → Environments で `production` を作り、Deployment branches を `main` だけにする。
   Secrets: `RAILS_MASTER_KEY`・`SSH_PRIVATE_KEY`（`~/.ssh/dopafeed_deploy` の中身）・`TS_OAUTH_CLIENT_ID`。Variables: `TS_AUDIENCE`・`DEPLOY_HOST`。
   Repository secrets には置かない（Environment の「main だけ」が掛からない）

### 4.2 Mac から打てるようにする（一度だけ）
1. Mac の Tailscale は、`kamal` と `ssh` を使う間「接続」にしておく
2. GHCR 用の PAT を作る（GitHub → Settings → Developer settings → Personal access tokens (classic)）。scope は `write:packages` だけ
   （`repo` に勝手に印が付いていたら外す。付いたまま漏れると main へ push でき、そのまま自動デプロイに乗る）。有効期限を付ける。キーチェーンに入れる:
   ```sh
   security add-generic-password -a "$USER" -s dopafeed-ghcr -w    # PAT を貼る
   ```
3. `~/.zshrc` に足す。PAT は `export` しない（そのシェルから起こす全部のプロセス、Claude Code のシェルにも渡ってしまう）。`kamal` を打つ時だけ渡す:
   ```sh
   export DEPLOY_HOST=<サーバーの 100.x>
   kamal() { KAMAL_REGISTRY_PASSWORD="$(security find-generic-password -s dopafeed-ghcr -w)" command kamal "$@"; }
   ```
4. `DEPLOY_HOST` が無いまま `kamal` を打つと `key not found: "DEPLOY_HOST"` で止まる。新しい端末を開き直すか `source ~/.zshrc`
5. Mac から deploy すると、Kamal はサーバーで `docker login` するので PAT がサーバーの `~/.docker/config.json` に残る（Actions から deploy した後は期限切れの GITHUB_TOKEN に置き換わる）。
   PAT を捨てる時は GitHub で Revoke する

### 4.3 初回（ワークフローを置くとき）
1. GHCR に `dopafeed` のパッケージがまだ無いことを https://github.com/philosophynote?tab=packages で見る。
   既にあれば、パッケージの設定の Manage Actions access で `dopafeed` リポジトリに Write を足しておく（無いと Actions の push が 403 で落ちる）
2. ADR 0021 の PR のブランチに、GitHub の Web 画面で次を入れる（中身は PR 本文）。**`.kamal/secrets` の 1 行が無いままマージすると、最初の自動デプロイが `Secret 'KAMAL_REGISTRY_PASSWORD' not found` で落ちる**（Kamal は secrets を `.kamal/secrets` からしか引かず、環境変数を直接は見ない）
   - `.kamal/secrets` の末尾に `KAMAL_REGISTRY_PASSWORD=$KAMAL_REGISTRY_PASSWORD`（既存の 9 行は消さない）
   - `.github/workflows/ci.yml` の `on:` の `push: main` を `workflow_call:` に替える
   - `.github/workflows/deploy.yml`・`rollback.yml` を足す
3. PR をマージする。Actions の Deploy が CI → deploy の順に走る（ビルドのキャッシュ無しで 5〜10 分）
4. 緑になったら `curl -sI https://dopafeed.dev/up` が 200、iPhone で新しい版を見る
5. GHCR のパッケージを public にする: https://github.com/users/philosophynote/packages/container/dopafeed/settings → Change visibility → Public
6. ロールバックは、GHCR から配った版が二つ揃ってから試す（次のマージの後）。Kamal の rollback は古いコンテナが残っていても、今の `image`（GHCR）の名前で `docker run` し直すので、
   GHCR に切り替える前の版（`localhost:5555` から作ったもの）へは戻れない。Mac で `kamal app containers` を打って一つ前の版（40 桁の SHA）を見て、
   Actions → Rollback → Run workflow にその SHA。戻ったら Deploy を Run workflow で最新に戻す
7. Mac から `kamal deploy` が Tailscale 経由で通ることを確かめる（4.2 のあと）

### 4.4 22 番を閉じる（4.3 の 3〜7 が全部通ってから）
1. Lightsail コンソール → dopafeed-tokyo-2 → ネットワーキング。IPv4 の SSH の規則から Mac の IP を外す。
   「Lightsail ブラウザ SSH を許可」だけ残せるなら残す（Tailscale が落ちた時の退路）。IP が一つも無いと保存できないなら規則ごと消す
2. IPv6 の SSH の規則も消す。80 / 443 は IPv4・IPv6 とも残す。CLI の `put-instance-public-ports` は使わない（全規則の置き換えになり 80 / 443 も消える）
3. Mac で `nc -vz -w 5 <静的IP> 22` がタイムアウトし、`ssh ubuntu@$DEPLOY_HOST` は入れる。Actions の Deploy を Run workflow で一度走らせて緑
4. 退路: Tailscale が落ちて入れないときは、規則を消していればコンソールで SSH の規則を作り直してブラウザ SSH から入る

### 4.5 日々の運用
- 止める: Actions → Deploy → 右上の「…」→ Disable workflow。無効にしても、待っている・走っている run は止まらないので、Deploy と Rollback の一覧で
  「Queued」「In progress」の run を開いて Cancel workflow を押す。走っている途中で取り消したら、下の「失敗した」のロックの確認へ進む。Mac の `kamal deploy` は使える
- 続けてマージした: Deploy と Rollback は同じ順番待ちを使い、待ちは最新の一つしか残らない（古い待ちは取り消される）。
  CI が後から終わった古い commit は、main の先端でなければ配らずに緑で終わる（「Check that this is still the tip of main」の行に出る）。手動の Run workflow でも同じ
- 失敗した: Actions のログを見る。CI が赤なら deploy は走らない。Kamal は例外で抜けるとき自分のロックを外す。
  ジョブを途中で取り消した・タイムアウトしたときだけロックが残るので、`kamal lock status` を見て Actions のもの（`Locked by:` が空か runner）なら `kamal lock release`
- 戻す: Actions の Rollback（4.3 の 6）か、Mac の `kamal rollback <SHA>`。DB の migration は戻らないので、壊す migration を含む版の後は戻せないことがある。判定の物差しを改めた版（#255、ADR 0047）より前へ戻すと、新しい物差しで判定した行（旧い 6 列が空）で図鑑・カード・区切りが 500 になる。戻すなら先にその行の扱い（旧い列が空の行を消す、または前の版を直す）を決める
  - 枠の名前を 4 段に替えた版（ADR 0026、migration `20261118000000`）より前へ戻すときは、**先に今の版のコンテナで** `bin/rails db:migrate:down VERSION=20261118000000` を打ってから戻す。古いイメージにはこの migration のファイルが無く、戻した後では打てない。打つと S レアはレアに、判定中は通常になる
- 鍵が漏れた疑い: `~/.ssh/authorized_keys` から `github-actions-deploy` の行を消し、4.1 の 5 と Secrets を作り直す。Tailscale の federated identity は管理画面で消して作り直す
- サーバーを作り直したとき（§1-a・§0 4-c）: 新しいサーバーで 4.1 の 2・3・5 をやり直す。Tailscale IP が変わるので、Environment の `DEPLOY_HOST` と Mac の `~/.zshrc` を直す。管理画面から古いマシンを消す
