module Claude
  class Tagger
    class Error < StandardError; end
    class MalformedResponse < Error; end
    class TransientError < Error; end

    PURPOSE = "tags".freeze
    TRANSIENT_STATUSES = [ 408, 429 ].freeze
    PROMPTS = Rails.root.join("app/services/claude/prompts")
    BULLET = /\A[・\-*•]\s*/

    def self.max_per_card
      Dopamine.settings.dig(:tags, :max_per_card)
    end

    def self.enabled?
      max_per_card.to_i.positive?
    end

    def initialize(article, budget: Budget.new, client: nil)
      @article = article
      @budget = budget
      @client = client
    end

    # @return [Array<String>] 選んだタグの名前。既定の表記に揃えるのは {Tag.named}
    def call
      client # API キーの無い箱で台帳だけ減っていかないよう、記録の前に作る
      budget.record!(purpose: PURPOSE, model: model)
      parse(request)
    end

    private

    attr_reader :article, :budget

    def client
      @client ||= Client.build
    end

    def request
      client.chat(model: model, provider: Client::PROVIDER, assume_model_exists: true)
            .with_instructions(PROMPTS.join("tags_system.txt").read.strip)
            .with_max_output_tokens(Dopamine.settings.dig(:claude, :summary_max_tokens))
            .with_thinking(false)
            .ask_later(user_prompt)
            .generate
    rescue RubyLLM::Error => e
      raise classify(e)
    rescue StandardError => e
      raise Error, "応答の形式が不正 (#{e.class.name.demodulize})"
    end

    # 応答の文面は要求を引用しうるので、失敗の理由には状態だけを残す。
    def classify(error)
      status = error.response&.status
      return TransientError.new(error.try(:timeout?) ? "接続エラー (タイムアウト)" : "接続エラー") if status.nil?
      return Error.new("応答の形式が不正 (HTTP #{status})") if status < 400

      (status >= 500 || TRANSIENT_STATUSES.include?(status) ? TransientError : Error).new("API エラー (HTTP #{status})")
    end

    # 上限を超えた分は捨てる。全体を形式不正にすると、選び過ぎただけの記事にタグが 1 つも付かない。
    # 数える前に同じタグに当たる名前をまとめる。後でまとめると「Ruby」「ruby」で枠を使い、付く数が減る。
    def parse(message)
      raise MalformedResponse, "応答の形式が不正 (max_tokens で切れた)" if message.finish_reason == :max_tokens

      names = message.content.to_s.lines.map { |line| line.strip.sub(BULLET, "") }.reject(&:blank?).uniq { |name| Tag.key_for(name) }
      raise MalformedResponse, "応答の形式が不正 (タグが無い)" if names.empty?

      names.first(self.class.max_per_card)
    end

    # 記事とタグの文字列はタグで囲んで渡すので、中の < > を実体にして境界を偽装できなくする
    def user_prompt
      ERB.new(PROMPTS.join("tags.erb").read, trim_mode: "-").result_with_hash(
        title: escape(article.title), feed: escape(article.feed.title), body: escape(body),
        presets: Tag::PRESETS, extra: extra_tags.map { |name| escape(name) },
        max: self.class.max_per_card
      )
    end

    # 記事に付いていないタグは渡さない。フィードと一緒に記事が消えた後も、そのタグが後の記事の入力に居続けないようにする。
    def extra_tags
      Tag.created_by_ai.joins(:article_tags).group(:id).order(Arel.sql("COUNT(*) DESC"), :name).pluck(:name)
    end

    # 3 行で分野は読め、本文より入力の費用が小さい。
    def body
      article.summary.presence || article.plain_content.first(Dopamine.settings.dig(:claude, :summary_input_chars))
    end

    def escape(string)
      string.to_s.gsub("<", "&lt;").gsub(">", "&gt;")
    end

    def model
      Dopamine.settings.dig(:claude, :summary_model)
    end
  end
end
