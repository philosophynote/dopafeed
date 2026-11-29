module Speech
  # 断られた・形が不正などは時間を置いても通らず、月の回数も限られるので、自動では再試行しない。押し直しは利用者に任せる
  class SynthesizeJob < ApplicationJob
    ATTEMPTS = 3

    queue_as :speech

    discard_on ActiveJob::DeserializationError do |job, error|
      Rails.logger.info("[speech] #{job.class.name} discarded: #{error.message}")
    end

    retry_on Client::TransientError, wait: :polynomially_longer, attempts: ATTEMPTS do |job, error|
      record_failure(job.arguments.first, error.message)
    end

    limits_concurrency key: ->(comment) { comment.id }

    def perform(comment)
      return if comment.speech.attached?

      wav = Synthesizer.new(comment).call
      comment.speech.attach(io: StringIO.new(wav), filename: "persona-comment-#{comment.id}.wav", content_type: "audio/wav", identify: false)
      comment.update!(speech_failed_at: nil, speech_error: nil)
    rescue Client::TransientError
      raise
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
