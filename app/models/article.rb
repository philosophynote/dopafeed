class Article < ApplicationRecord
  belongs_to :feed
  has_one :reading, dependent: :destroy
  has_one :judgment, class_name: "ArticleJudgment", dependent: :destroy
  has_many :persona_comments, dependent: :destroy
  has_many :article_tags, dependent: :delete_all
  has_many :tags, through: :article_tags

  ORDERS = {
    "posted_desc" => %i[posted desc],
    "posted_asc" => %i[posted asc],
    "created_desc" => %i[created desc],
    "created_asc" => %i[created asc]
  }.freeze
  DEFAULT_ORDER = "posted_desc"

  validates :title, presence: true
  # URL はリンクの href に使うので、javascript: などを通さない。
  validates :url, presence: true, uniqueness: true, format: { with: %r{\Ahttps?://\S+\z}i }

  scope :unread, -> { where(dismissed_at: nil, bookmarked_at: nil).where.not(id: Reading.completed.select(:article_id)) }
  scope :read, -> { where(id: Reading.completed.select(:article_id)) }
  scope :saved, -> { where.not(liked_at: nil).or(where.not(bookmarked_at: nil)) }
  scope :bookmarked, -> { where.not(bookmarked_at: nil).order(bookmarked_at: :desc, id: :desc) }
  scope :newest_first, -> { order(published_at: :desc, id: :desc) }
  scope :sorted_by, ->(key, direction) do
    raise ArgumentError, "unknown direction: #{direction.inspect}" unless %i[asc desc].include?(direction)

    order(sort_value(key).public_send(direction), arel_table[:id].public_send(direction))
  end
  scope :awaiting_judgment, -> { where.not(content_fetched_at: nil).where(id: Reading.select(:article_id)).where.not(id: ArticleJudgment.select(:article_id)) }
  scope :rejudgeable, -> { where.not(content_fetched_at: nil).where(id: Reading.select(:article_id)).where(id: ArticleJudgment.outdated.select(:article_id)) }
  scope :awaiting_tags, -> { where(id: Reading.completed.select(:article_id)).where.not(id: ArticleTag.select(:article_id)) }
  scope :awaiting_summary, -> { where(summary: nil, summary_failed_at: nil).where.not(content_fetched_at: nil).where(id: Reading.select(:article_id)) }

  # 公開日時の無い記事を NULL のまま並べると、SQLite では新しい順の末尾・古い順の先頭に固まる
  def self.sort_value(key)
    case key
    when :posted then Arel::Nodes::NamedFunction.new("COALESCE", [ arel_table[:published_at], arel_table[:created_at] ])
    when :created then arel_table[:created_at]
    else raise ArgumentError, "unknown sort key: #{key.inspect}"
    end
  end

  # 新しい方へ戻ると、未完で区切った記事が同じ流れに再び出てしまう。
  def self.next_unread_after(article)
    published_at = arel_table[:published_at]
    id = arel_table[:id]
    older =
      if article.published_at
        published_at.lt(article.published_at)
          .or(published_at.eq(article.published_at).and(id.lt(article.id)))
          .or(published_at.eq(nil))
      else
        published_at.eq(nil).and(id.lt(article.id))
      end
    unread.newest_first.where(older).first
  end

  def plain_content
    Loofah.fragment(content.to_s).scrub!(:prune).to_text(encode_special_chars: false)
          .lines.map(&:squish).reject(&:blank?).join("\n")
  end

  # 付いた後は足さない。重なった 2 本の Job が別々のタグを選んで、上限を超えて付くのを防ぐ。
  def tag_with!(names)
    with_lock do
      next if article_tags.exists?

      names.filter_map { |name| Tag.named(name) }.uniq.each { |tag| article_tags.create!(tag: tag) }
    end
    self
  end

  def saved?
    liked_at.present? || bookmarked_at.present?
  end

  def dismissed?
    dismissed_at.present?
  end

  # 未完の Reading を消すと、取り消したときに枠と滞在を引き継げない。
  def dismiss!(at: Time.current)
    with_lock { update!(dismissed_at: at) unless dismissed? }
    self
  end

  def undismiss!
    update!(dismissed_at: nil)
    self
  end

  def bookmarked?
    bookmarked_at.present?
  end

  # 二度目は最初の時刻を保つ。{.bookmarked} は保存した時刻の順なので、二重送信で順番を動かさない。
  def bookmark!(at: Time.current)
    with_lock { update!(bookmarked_at: at) unless bookmarked? }
    self
  end

  def unbookmark!
    update!(bookmarked_at: nil)
    self
  end
end
