module CommentsHelper
  # 文末の後に絵文字や記号・空白が続くときは、それだけが一行にならないよう、文の書き出しになる文字が続くときだけ区切る
  SENTENCE_START = /[\p{L}\p{N}「『（(【]/
  # 半角の ! ? は英語の名前や式にも現れるので、かな・漢字か括弧が続くときだけ文末とみなす
  JAPANESE_START = /[\p{Hiragana}\p{Katakana}\p{Han}「『（【]/
  SENTENCE_BREAK = /(?<=[。！？])[[:space:]]*(?=#{SENTENCE_START})|(?<=[!?])[[:space:]]*(?=#{JAPANESE_START})/

  # white-space: pre-line に任せず文末で区切るのは、モデルが改行を出さなくても、保存済みの本文でも一文ずつ読めるようにするため
  def comment_lines(body)
    lines = body.to_s.split(/\R/).flat_map { |line| line.split(SENTENCE_BREAK) }.map { |line| line.gsub(/\A[[:space:]]+|[[:space:]]+\z/, "") }.reject(&:empty?)
    safe_join(lines.map { |line| tag.span(line, class: "block") })
  end

  # 鍵が揃うまで、または有効な人物がいない間は、押しても Job が失敗するだけなので、入口ごと出さない。
  def comments_enabled?
    settings = Dopamine.settings[:comments].to_h
    %i[personas_shown model max_tokens timeout_seconds stream_interval_ms].all? { |key| settings[key].present? } && Persona.enabled.exists?
  end

  def comments_lineup
    enabled = Persona.enabled.count
    shown = Dopamine.settings.dig(:comments, :personas_shown)
    return "#{enabled} 人全員が現れます" if enabled <= shown

    "#{enabled} 人の中から #{shown} 人がランダムに現れます"
  end

  def comments_budget_exhausted?
    Claude::Budget.new.exhausted?
  end

  def comments_budget_remaining
    Claude::Budget.new.remaining
  end

  def comments_state(article)
    return :ready if article.persona_comments.by_enabled_personas.exists?
    return :exhausted if comments_budget_exhausted?

    :closed
  end

  # 押しても上限で作れず、組み替える作り済みの人もいないなら、押させずに上限を出す。
  # 押した応答だけで決めると、JS が無いときの戻り先や読み直しでまたボタンが出る
  def comments_next_exhausted?(article, shown)
    return false if comments_budget_remaining.positive?

    unasked = Persona.enabled.where.not(slug: article.persona_comments.select(:persona_id)).exists?
    unasked && (article.persona_comments.by_enabled_personas.pluck(:persona_id) - shown.map(&:persona_id)).empty?
  end

  def comments_box_state(shown)
    return :writing if shown.any?(&:unfinished?)
    return :failed if shown.any?(&:failed?)

    :ready
  end
end
