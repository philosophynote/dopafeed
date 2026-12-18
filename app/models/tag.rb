# 既定のタグは表に持たずここに置き、付いた時に行を作る。表に先に入れると、schema から作る test の DB に入れる手当てが要る。
class Tag < ApplicationRecord
  PRESETS = {
    "プログラミング言語" => %w[Ruby TypeScript JavaScript Python Go],
    "Webフレームワーク" => [ "Ruby on Rails", "React", "Vue.js", "Next.js", "Hotwire" ],
    "フロントエンド" => %w[CSS Webパフォーマンス アクセシビリティ デザインシステム PWA],
    "バックエンド" => %w[API設計 認証・認可 バックグラウンドジョブ キャッシュ リアルタイム通信],
    "データベース" => %w[SQL PostgreSQL MySQL SQLite データモデリング],
    "クラウド・インフラ" => %w[AWS Cloudflare Docker Kubernetes Terraform],
    "運用・デリバリー" => %w[CI/CD GitHub\ Actions デプロイ オブザーバビリティ 障害対応],
    "設計・品質" => %w[アーキテクチャ リファクタリング テスト コードレビュー セキュリティ],
    "AI・データ活用" => %w[LLM AIエージェント RAG プロンプト設計 データエンジニアリング],
    "開発環境・チーム" => %w[Git CLI OSS 開発者体験 技術的負債]
  }.freeze

  has_many :article_tags, dependent: :delete_all
  has_many :articles, through: :article_tags

  validates :name, :key, presence: true

  before_validation { self.key = self.class.key_for(name) }

  scope :created_by_ai, -> { where.not(key: preset_names.map { |name| key_for(name) }) }

  def self.with_card_counts
    joins(:article_tags).where(article_tags: { article_id: Reading.completed.select(:article_id) })
      .group(:id).select("tags.*, COUNT(*) AS cards_count").order(Arel.sql("COUNT(*) DESC"), :name)
  end

  def self.preset_names
    PRESETS.values.flatten
  end

  def self.key_for(name)
    clean(name).downcase
  end

  def self.clean(name)
    name.to_s.unicode_normalize(:nfkc).squish
  end

  # 一意の索引に当たったら引き直す。同じ新しいタグを 2 本の Job が同時に作ることがある。
  def self.named(name)
    name = clean(name)
    return nil if name.blank?

    key = key_for(name)
    find_by(key: key) || create_or_find_by!(key: key) { |tag| tag.name = preset_names.find { |preset| key_for(preset) == key } || name }
  end

  def category
    PRESETS.find { |_, names| names.any? { |preset| self.class.key_for(preset) == key } }&.first
  end
end
