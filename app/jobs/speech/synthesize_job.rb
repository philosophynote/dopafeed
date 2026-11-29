module Speech
  # 月の回数が限られるので、待てば通る失敗でも自動では頼み直さない。押し直しは利用者に任せる
  class SynthesizeJob < ApplicationJob
    queue_as :speech

    discard_on ActiveJob::DeserializationError do |job, error|
      Rails.logger.info("[speech] #{job.class.name} discarded: #{error.message}")
    end

    limits_concurrency key: ->(comment) { comment.id }

    def perform(comment)
      return if comment.speech_available?

      # volume を失って DB だけ戻すと、添付の行が残りファイルが無い。外してから作り直す
      comment.speech.purge if comment.speech.attached?
      wav = Synthesizer.new(comment).call
      comment.speech.attach(io: StringIO.new(wav), filename: "persona-comment-#{comment.id}.wav", content_type: "audio/wav", identify: false)
      comment.update!(speech_failed_at: nil, speech_error: nil)
    rescue Client::RateLimited
      self.class.record_failure(comment, "混み合っているか、今月の無償枠を使い切った")
    rescue Client::Error, Synthesizer::NotSpeakable, Wav::Malformed => e
      self.class.record_failure(comment, e.message)
    rescue Budget::Exhausted
      self.class.record_failure(comment, "今月の上限")
    rescue StandardError => e
      # 例外の文面は SQL や要求を含みうるので、クラス名だけを残す
      self.class.record_failure(comment, "予期しない失敗 (#{e.class.name.demodulize})")
      raise
    end

    def self.record_failure(comment, message)
      comment.update!(speech_failed_at: Time.current, speech_error: message)
    end
  end
end
