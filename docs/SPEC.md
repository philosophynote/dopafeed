# Dopafeed SPEC（製品の芯）

> 画面モック（https://claude.ai/artifact/UF3JSQDBeEUGhESB3JvWyx）の設計メモから写し取り済み（Unit 1）。
> ここは「なぜ」と「全体」。個々の画面は docs/screens/（索引: docs/screens/README.md）に。

## 目的
一人用。SNS の中毒性（可変報酬・社会的報酬・FOMO）を技術記事読みに向け、読む習慣を作る。

## 7 つの報酬要素 × 画面
鍵の無い数字（7:30、1 日 2 件、3 時間前、3 本、0〜3 枚）はモック由来の提案で、config/dopamine.yml に入るまで確定ではない（docs/plans/unit-1.md「yml との差」）。

| 要素 | 画面 | 仕組み |
|---|---|---|
| 可変報酬 | 広げた欄と Reader の帯 / Collection | カードの枠のレコメンド度は、記事の中身の見立てで決まる（弱 / 中 / 強 / 最強。記事の出来の格付けではなく、nao へのおすすめの強さ。#255。6 軸の合計点の下限は dopamine.yml `cards.rarities`。ADR 0024・0026）。開いた時点では分からず、判定が届くまで帯のリールが回り、届くと止まる。完読するとその記事がカードになって図鑑（Collection）に残る。数字の XP は無い。出る頻度は記事しだいで、約束できる確率は無い。Roulette のモーダルと Jackpot の全画面の予告は撤去した（ADR 0026）。段 4 では知識ガチャ（0〜3 枚）、コメントが付くか分からない、も同じ要素 |
| 報酬距離 | Reader / Main の区切り・Main のコンボ表示 | 読了の直後にカードを開封する（めくり。金は全画面）。効果音・CSS アニメーションを同じ瞬間に。コンボは「n 本連続」の数だけで倍率は無く、演出の強さに効く。タップから結果までを短く保つ |
| 無限供給 | Main / Swipe / Reader の「次の 1 本」 | 新着 + 発掘 1 本として見せ、元の記事から戻ると判定の区切りを挟んで次の 1 本を継ぎ足す（読み終えることが次の「開く」）。古い未読は一掃して「もう一度読む」として再提示 |
| 止まり所 | DailyGoal | 1 日 5 本（`daily_goal.articles`）で宝箱が開き、今日手に入れた 5 枚とストリーク確定を見せて、満足して閉じられる。翌日 reset_hour（午前 4 時）でリセット。SNS と逆を行く |
| 社会的報酬 | Comments / Weekly | 役割を持った AI から 3 人（`comments.personas_shown`）が記事の解説をコメント（#248、ADR 0045）（人物は personas の表。設定から出す・外す）。はてブ数。週次レポートで過去の自分と比べ、画像で共有 |
| FOMO | ForYou / Push（Install） / Main の今日限定 | 今日限定カード（残り時間つき）、ストリーク消滅 3 時間前の警告、未読一掃。Claude が朝 7:30 に理由付きで 3 本選ぶ |
| 外部トリガー | Install（通知・バッジ） | Web Push の朝ダイジェスト（7:30）とストリーク警告（reset_hour の 3 時間前）、1 日最大 2 件。アイコンのバッジに未読数（Badging API）。ホーム画面に追加した後だけ有効 |
| 個人最適化（8 つ目） | ForYou / Learning / Similar | フィード重みを Thompson サンプリングで学習（開封・読了・いいね・興味なし。ADR 未）。Claude には未読のタイトルと興味プロファイルだけを渡す。保存記事との内容類似は別軸（sqlite-vec か TF-IDF。ADR 未） |

## iOS PWA の制約と代替策
- 振動（ハプティクス）不可 → 効果音と CSS アニメーションを同じタイミングで鳴らす
- ホーム画面ウィジェット不可 → アイコンのバッジ（Badging API）に未読数、Web Push で朝のダイジェスト（web-push gem は Unit 0 で導入済み。鍵の管理と送信 Job は Unit 10 で ADR）
- Web Push とバッジは「ホーム画面に追加」した後だけ有効（iOS 16.4+）→ Install 画面で手順 3 段を出し、standalone で開いたときだけ「通知を許可する」を有効にする。Safari のタブのままでは出さない
- バッジは OS が永続化しない（再起動で消える）→ service worker の push / activate で setAppBadge を再実行する
- 記事は元サイトの見た目のまま、アプリ内ブラウザ（standalone でアプリの外の URL を開くと出るシート）で開く。本文はアプリ内に描かない（Reader、ADR 0010・0011）→ 読了判定は「記事を開く」を押した時刻とアプリに戻った時刻の差（`read.complete_after_seconds`）。戻りの合図（visibilitychange / focus）が来ない端末のために「読み終えた」の手押しを残す。戻ると次の未読が下に継ぎ足される
- バックグラウンド取得は iOS の制約を受けない → Solid Queue の定期ジョブがサーバーで RSS を取る。Claude の要約は「読む」を押した記事（Main では行を広げた記事。ADR 0019）だけ、その場で Job が作る（読まない記事に払わない。ADR 0015）。記事の中身の採点（6 軸。ADR 0024）も同じ契機で Job が作る
- Claude の API キーは Rails credentials に置き、画面には出さない。呼び出しは必ず Job 経由（AGENTS.md）

## 分担
iPhone で読む。Mac で検証・執筆する。
- iPhone: 読む → 発見 → Seed 化、1 文で答えるクエスト、予想を書く
- Mac: 検証（Claude Code）、結果を書く、執筆（Obsidian）、Polish、Zenn へ公開
- 受け渡しは GitHub 上の article-vault。Rails が GitHub API でネタを Markdown としてコミットし、Mac は git pull で受け取る（段 4）
- 読む側（興奮）と書く側（静か）でトーンを分ける。書く側にルーレットは出さない

## 画面の段
1. コアループ: Main, Swipe, Reader（ReadDone を畳んだ。Roulette と Jackpot は ADR 0026 で撤去）, DailyGoal, Collection（図鑑。ADR 0020）, Comments
2. 個人最適化: ForYou, Learning, Weekly, Install, Similar
3. 管理: AddFeed, Saved, Feeds, Login
4. アウトプット（第一の陣の対象外）: NetaBox, Quest, Garden, Gacha, Hypothesis, Suggest
