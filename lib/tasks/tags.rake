namespace :tags do
  # 本数に既定値を置くと、引数を忘れただけで完読の全件ぶん API 料金が掛かる。
  # 直に呼ぶと Job の重なり止めを通らず、完読で積まれた同じ記事の Job と二重に払う。積むだけにして、結果は Job に任せる。
  desc "完読してタグの無い記事を、完読の新しい順に指定の本数だけ AI のタグ付けに積む（例: bin/rails 'tags:backfill[20]'）"
  task :backfill, [ :limit ] => :environment do |_, args|
    # SQLite は LIMIT に負の数を渡すと全件を返す。
    limit = Integer(args[:limit].presence || 0, exception: false)
    abort "本数を 1 以上の整数で指定せよ: bin/rails 'tags:backfill[20]'" unless limit&.positive?
    abort "config/dopamine.yml の tags.max_per_card と ANTHROPIC_API_KEY が要る" unless Claude::TagArticleJob.ready?

    articles = Article.awaiting_tags.joins(:reading).order("readings.completed_at DESC").limit(limit).to_a
    articles.each { |article| Claude::TagArticleJob.perform_later(article) }
    puts "積んだ #{articles.size} 本。付いたタグは bin/rails runner 'Tag.joins(:article_tags).group(:name).count.sort_by { -_2 }.each { puts _1.join(\" \") }'、失敗はログの [claude] Claude::TagArticleJob"
  end
end
