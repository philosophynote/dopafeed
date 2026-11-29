module SpeechHelper
  # 鍵が揃うまでは押しても Job が失敗するだけなので、⋯ ごと出さない
  def speech_enabled?
    settings = Dopamine.settings[:speech].to_h
    %i[chunk_chars timeout_seconds monthly_call_limit poll_interval_ms].all? { |key| settings[key].present? }
  end

  # 音源の規約の決まりを付けて書いた、声を持つ人の書き上がったコメントだけを読ませる
  def speakable?(comment)
    speech_enabled? && comment.written? && comment.written_for_voice? && comment.persona.voiced?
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
