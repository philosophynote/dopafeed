module SpeechHelper
  # stale_after_seconds が無いと、止まった Job の枠を画面が待ち続ける
  SPEECH_KEYS = %i[chunk_chars max_input_chars max_audio_bytes timeout_seconds monthly_call_limit poll_interval_ms stale_after_seconds].freeze

  # 鍵が揃うまでは押しても Job が失敗するだけなので、⋯ ごと出さない
  def speech_enabled?
    settings = Dopamine.settings[:speech].to_h
    SPEECH_KEYS.all? { |key| settings[key].present? }
  end

  # 規約の決まりを足さずに書いたコメントは、声を入れる前のもので読ませられない。長すぎる本文は合成側が断る
  def speakable?(comment)
    speech_enabled? && comment.written? && comment.written_for_voice? && comment.persona.voiced? &&
      comment.body.size <= Dopamine.settings.dig(:speech, :max_input_chars)
  end

  def speech_budget_exhausted?
    Speech::Budget.new.exhausted?
  end

  # 音声があれば上限でも聴けるので、上限で押せなくするのは、まだ音声の無いコメントだけ
  def speech_menu_state(comment)
    state = comment.speech_state
    return state if state.in?(%i[ready generating])

    speech_budget_exhausted? ? :exhausted : state
  end
end
