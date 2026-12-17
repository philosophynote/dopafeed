module Claude
  # 付け終えた記事は呼ばない。同じ材料で呼び直しても、料金のわりにタグは変わらない。
  # 形式不正と 4xx は時間を置いても解消しないので、記事はタグ無しのまま残し、rake の backfill に拾わせる。
  class TagArticleJob < BaseJob
    discard_on ActiveJob::DeserializationError do |job, error|
      Rails.logger.info("[claude] #{job.class.name} discarded: #{error.message}")
    end

    retry_on Tagger::TransientError, wait: :polynomially_longer do |job, error|
      Rails.logger.warn("[claude] #{job.class.name} gave up: #{error.message}")
    end

    limits_concurrency key: ->(article) { article.id }

    def self.ready?
      Tagger.enabled? && Client.configured?
    end

    def self.enqueue_if_awaiting(article)
      perform_later(article) if ready? && Article.awaiting_tags.exists?(article.id)
    end

    # 失敗をそのまま上げる。backfill が理由を出せるよう、飲み込むのは perform だけにする。
    #
    # @return [Boolean] 呼んでタグを付けたか（付ける必要が無ければ false）
    def self.tag!(article)
      return false unless ready? && Article.awaiting_tags.exists?(article.id)

      article.tag_with!(Tagger.new(article).call)
      true
    end

    def perform(article)
      self.class.tag!(article)
    rescue Tagger::TransientError
      raise
    rescue Tagger::Error => e
      Rails.logger.warn("[claude] #{self.class.name} article=#{article.id}: #{e.message}")
    end
  end
end
