module Comments
  # 予算切れの扱いと claude キューは要約と共用する（日次上限は AI の呼び出し全体で一つ）。
  # 本文なし・形式不正・4xx は時間を置いても解消しないため、自動では再試行しない。押し直しは利用者に任せる。
  class CommentPersonaJob < Claude::BaseJob
    discard_on ActiveJob::DeserializationError do |job, error|
      Rails.logger.info("[comments] #{job.class.name} discarded: #{error.message}")
    end

    retry_on Commenter::TransientError, wait: :polynomially_longer do |job, error|
      record_failure(job.arguments.first, error.message)
    end

    limits_concurrency key: ->(comment) { comment.id }

    def perform(comment)
      # 押し直しで積まれた分も、待っている側が出来上がりを受け取れるよう知らせてから終わる
      return self.class.settle(comment) unless comment.unfinished?

      # 誰が書くかは next_in_line の錠の中で決める。古い Job や重なった Job が順番待ちの人を書くと、二人同時に流れる
      return self.class.start_next(comment.article) if comment.waiting?

      persona = comment.persona
      # 声の決まりは書いた時の人物で付くので、書く前に同じ人物から読んで残す
      written_for_voice = persona.voiced?
      body = Commenter.new(comment.article, persona).call { |written| self.class.broadcast_written(comment, written) }
      comment.update!(body:, written_for_voice:, failed_at: nil, error: nil)
      self.class.settle(comment)
    rescue Commenter::TransientError
      # やり直しは頭から書き直すので、待つ間に途中の本文を出したままにしない。
      # 配れずに上げると TransientError でなくなり、再試行も失敗の記録もされずに書いている途中で残る
      self.class.safe_broadcast(comment)
      raise
    rescue Commenter::Error => e
      self.class.record_failure(comment, e.message)
    rescue Claude::Budget::Exhausted
      # 捨てるのは親の discard_on。枠を消すと、翌日に同じ人を頼み直す手段が無くなる
      self.class.record_failure(comment, "今日の上限")
      raise
    rescue StandardError => e
      # 設定の誤りは畳まずに上げるが、記録しないと書いている途中のまま残り、押し直す手段が無くなる。
      # 例外の文面は SQL や要求を含みうるので、クラス名だけを残す
      self.class.record_failure(comment, "予期しない失敗 (#{e.class.name.demodulize})")
      raise
    end

    def self.record_failure(comment, message)
      comment.with_lock do
        comment.update!(failed_at: Time.current, error: message) unless comment.written?
      end
      settle(comment)
    end

    # 再試行を待つ間は呼ばない。次の人を積むと、再試行と次の人が並んで流れる
    def self.settle(comment)
      safe_broadcast(comment)
      start_next(comment.article)
    end

    # @return [PersonaComment, nil] 書き始めた人
    def self.start_next(article)
      while (comment = PersonaComment.next_in_line(article))
        # 積んだ後に送ると、先に走り終えた Job のカードを後から届いた「書いています」が上書きしうる
        safe_broadcast(comment)
        return comment if enqueue(comment)

        # 積めなかったのに書いている途中のまま残すと、押し直せず、後ろの人にも順番が来ない
        comment.update!(failed_at: Time.current, error: "Job を積めなかった")
        safe_broadcast(comment)
      end
    end

    def self.enqueue(comment)
      perform_later(comment)
    rescue StandardError => e
      # SolidQueue::Job::EnqueueError は ActiveJob::EnqueueError ではないので perform_later が false にせず上がってくる。
      # 上げると、積めなかった人が書いている途中のまま残り、後ろの人も順番が来ない
      Rails.logger.warn("[comments] enqueue failed for persona_comment #{comment.id}: #{e.class.name}")
      false
    end
    private_class_method :enqueue

    # カードの知らせは欄を早く替えるためのもの。配れずに上げると、積んだ人や失敗にした人の後ろが進まない
    def self.safe_broadcast(comment)
      broadcast(comment)
    rescue StandardError => e
      Rails.logger.warn("[comments] card broadcast failed for persona_comment #{comment.id}: #{e.class.name}")
    end

    # 途中の本文は飾りなので、配れなくても払った生成を捨てずに書き続ける
    def self.broadcast_written(comment, written)
      # 外した人の途中の本文を欄に出さない。Job は 1 つの実行の中でクエリキャッシュを持つので、配るたびに引き直す
      return unless Persona.uncached { Persona.exists?(slug: comment.persona_id, enabled: true) }

      Turbo::StreamsChannel.broadcast_update_to(comment.article, :comments, target: ActionView::RecordIdentifier.dom_id(comment, :written),
                                                                           html: ApplicationController.helpers.comment_lines(written))
    rescue StandardError => e
      Rails.logger.warn("[comments] #{name} partial broadcast failed: #{e.class.name}")
    end

    # 組が書き上がったかは欄の側で見る。別のタブには別の組が出ていて、ここからはどの組が出ているか分からない
    def self.broadcast(comment)
      comment.reload
      target = ActionView::RecordIdentifier.dom_id(comment)
      if comment.persona.enabled?
        Turbo::StreamsChannel.broadcast_replace_to(comment.article, :comments, target:, partial: "comments/card", locals: { comment: })
      else
        # 本文は戻したときに出せるよう残すが、外した人のカードは欄に出さない
        Turbo::StreamsChannel.broadcast_remove_to(comment.article, :comments, target:)
      end
    end
  end
end
