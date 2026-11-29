class SpeechesController < ApplicationController
  before_action :set_comment

  def show
    if @comment.speech_available?
      # 音声は認証の内側だけで渡す。署名つきの URL は期限なく外から開ける
      response.headers["Cache-Control"] = "private, max-age=0"
      send_data @comment.speech.download, type: "audio/wav", disposition: "inline"
    else
      render_state(@comment.speech_state)
    end
  end

  def create
    return render_state(:ready) if @comment.speech_available?

    requested = @comment.with_lock do
      next :generating if @comment.speech_state == :generating
      next :exhausted if helpers.speech_budget_exhausted?

      @comment.update!(speech_requested_at: Time.current)
      :requested
    end
    return render_state(requested) unless requested == :requested

    enqueue
    render_state(@comment.speech_state)
  end

  private

  def set_comment
    @comment = PersonaComment.find(params[:persona_comment_id])
    head :not_found unless helpers.speakable?(@comment)
  end

  # 積めなかったのに作っている途中のまま残すと、走る Job が無いまま押せなくなる
  def enqueue
    return if Speech::SynthesizeJob.perform_later(@comment)

    mark_unqueued
  rescue StandardError => e
    # SolidQueue::Job::EnqueueError は perform_later が false にせず上がってくる
    Rails.logger.warn("[speech] enqueue failed for persona_comment #{@comment.id}: #{e.class.name}")
    mark_unqueued
  end

  def mark_unqueued
    @comment.update!(speech_failed_at: Time.current, speech_error: "Job を積めなかった")
  end

  def render_state(state)
    status = { ready: :ok, generating: :accepted }.fetch(state, :conflict)
    render json: { state: state }, status: status
  end
end
