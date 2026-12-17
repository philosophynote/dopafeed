namespace :tags do
  # 本数に既定値を置くと、引数を忘れただけで完読の全件ぶん API 料金が掛かる。
  desc "完読してタグの無い記事に、完読の新しい順に指定の本数だけ AI でタグを付ける（例: bin/rails 'tags:backfill[20]'）"
  task :backfill, [ :limit ] => :environment do |_, args|
    # SQLite は LIMIT に負の数を渡すと全件を返す。
    limit = Integer(args[:limit].presence || 0, exception: false)
    abort "本数を 1 以上の整数で指定せよ: bin/rails 'tags:backfill[20]'" unless limit&.positive?
    abort "config/dopamine.yml の tags.max_per_card と ANTHROPIC_API_KEY が要る" unless Claude::TagArticleJob.ready?

    articles = Article.awaiting_tags.joins(:reading).order("readings.completed_at DESC").limit(limit)
    articles.each do |article|
      # 再試行の予約は、キューが async の環境ではプロセスと一緒に消える。失敗は理由を出して次へ進み、打ち直しに任せる。
      next puts "飛ばした（別の実行が先に付けた） #{article.title}" unless Claude::TagArticleJob.tag!(article)

      puts "#{article.tags.reload.pluck(:name).join("、")} #{article.title}"
    rescue Claude::Tagger::Error => e
      puts "失敗 #{e.message} #{article.title}"
    rescue Claude::Budget::Exhausted => e
      # 上限は日をまたぐまで解けず、残りも同じ理由で落ちる。
      abort "中止 #{e.message}（日次の上限。明日打ち直せ）"
    end
  end
end
