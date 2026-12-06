# 既存の記事を更新すると要約と読了を失うため、新着だけ取り込む。
# 解析失敗の移転先を保存すると、フィードを廃止してトップへ転送するサイトで元の URL を失う。
class FeedFetcher
  Result = Data.define(:status, :created, :error)

  def initialize(feed)
    @feed = feed
  end

  def call
    response = HttpGet.call(feed.url, headers: conditional_headers)
    return not_modified(response.permanent_url) if response.is_a?(Net::HTTPNotModified)

    created = import(FeedDocument.parse(response.body.to_s))
    move_to(response.permanent_url)
    feed.update!(last_fetched_at: Time.current, last_error: nil, etag: response["ETag"], last_modified: response["Last-Modified"])
    Result.new(status: :updated, created: created, error: nil)
  rescue HttpGet::Error => e
    failed(e.message)
  rescue FeedDocument::Error
    failed("フィードを解析できません")
  end

  private

  attr_reader :feed

  def conditional_headers
    {
      "Accept" => "application/rss+xml, application/atom+xml, application/xml, text/xml",
      "If-None-Match" => feed.etag,
      "If-Modified-Since" => feed.last_modified
    }.compact
  end

  # 目印を記事より先に書く。後だと、記事だけ入って目印で失敗した次の取得が初回でなくなり、過去記事が全部入る。
  def import(parsed)
    cutoff = stale_before
    stale, fresh = parsed.entries.filter_map { |entry| new_item(entry) }.partition { |item| cutoff && item[:published_at] && item[:published_at] < cutoff }
    PurgedArticle.insert_all(stale.map { |item| { feed_id: feed.id, guid: item[:guid], url: item[:url], reason: "stale", purged_at: Time.current } }) if stale.any?
    fresh.count { |item| create_article(item) }
  end

  def new_item(entry)
    title = entry.title.to_s.strip
    url = entry.url.to_s.strip
    return if title.blank? || !url.start_with?("http://", "https://")

    guid = entry.entry_id.presence || url
    return if feed.articles.exists?(guid: guid) || Article.exists?(url: url) || purged?(guid, url)

    { title: title, url: url, guid: guid, published_at: entry.published, content: entry.content.presence || entry.summary }
  end

  # 本番は queue が別 DB なので、Job を積めなければ記事も戻さないと次の取得で拾い直せない。
  # enqueue_after_transaction_commit を有効にすると、このロールバックが効かなくなる。
  def create_article(item)
    Article.transaction do
      article = feed.articles.create!(item)
      FetchArticleContentJob.perform_later(article)
    end
    true
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    false
  end

  # 登録直後だけ、既に未読として消す頃合いの過去記事を弾く（数年分を載せるフィードで一覧が埋まる）。
  # 以後の取得では弾かない。トレンドのフィードは公開から日が経った記事も新しく載せる。
  # 初回を取得時刻で見ないのは、失敗した取得でも時刻が付き、全部弾いて 0 件だった後も過去記事が入るため。
  # 鍵が無ければ弾かない。書き漏れで記事が入らなくなると、気づくまで何も届かない。
  # 過去も取り込むと選んだかは Job の引数でなく購読に持つ。登録直後の取得が失敗すると、次の定期取得がまた初回になる。
  def stale_before
    days = Dopamine.settings.dig(:retention, :unread_days)
    return if days.nil? || feed.import_past? || feed.articles.exists? || feed.purged_articles.exists?

    Time.current - days.days
  end

  def purged?(guid, url)
    feed.purged_articles.exists?(guid: guid) || PurgedArticle.exists?(url: url)
  end

  # 移転先が他の購読の URL なら直さない（同じフィードを二つ購読している。どちらを残すかは人が決める）。
  # https から http への移転も直さない（一度の応答で以後ずっと平文で取りに行くことになる）
  def move_to(url)
    return if url.nil? || url == feed.url
    return if URI(feed.url).scheme == "https" && URI(url).scheme == "http"
    return keep_url(url) if Feed.exists?(url: url)

    feed.update!(url: url)
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    feed.restore_attributes([ :url ])
    keep_url(url)
  end

  def keep_url(url)
    Rails.logger.info("[feeds] feed #{feed.id} は #{url} へ移転したが、同じ URL の購読があるので URL を直さない")
  end

  def not_modified(permanent_url)
    move_to(permanent_url)
    feed.update!(last_fetched_at: Time.current, last_error: nil)
    Result.new(status: :not_modified, created: 0, error: nil)
  end

  def failed(message)
    feed.update!(last_fetched_at: Time.current, last_error: message)
    Result.new(status: :failed, created: 0, error: message)
  end
end
