RSpec.describe "Speeches", type: :request do
  let(:speech) { { chunk_chars: 250, max_input_chars: 1000, max_audio_bytes: 16_000_000, timeout_seconds: 30, monthly_call_limit: 2, poll_interval_ms: 1000, stale_after_seconds: 300 } }
  let(:persona) { create(:persona, name: "春日部つむぎ", voice_model: "tsumugi", voice_credit: "VOICEVOX:春日部つむぎ") }
  let(:comment) { create(:article).persona_comments.create!(persona_id: persona.slug, body: "まじ神。", written_for_voice: true) }

  before { allow(Dopamine).to receive(:settings).and_return(Dopamine.settings.merge(speech: speech)) }

  def attach_speech(target = comment)
    target.speech.attach(io: StringIO.new(wav_bytes("\x01\x00")), filename: "speech.wav", content_type: "audio/wav")
  end

  def speech_jobs
    enqueued_jobs.select { |job| job["job_class"] == "Speech::SynthesizeJob" }
  end

  it "未ログインならログイン画面へ。声は頼まず、音声も渡さない" do
    attach_speech

    post persona_comment_speech_path(comment)
    expect(response).to redirect_to(new_session_path)
    get persona_comment_speech_path(comment)
    expect(response).to redirect_to(new_session_path)
    expect(speech_jobs).to be_empty
  end

  context "ログイン済み" do
    before { sign_in_as(create(:user)) }

    it "頼むと頼んだ時刻を残して Job を 1 本積み、作っている途中（202）を返す。二度押しでも 2 本目は積まない" do
      post persona_comment_speech_path(comment), as: :json

      expect(response).to have_http_status(:accepted)
      expect(response.parsed_body).to eq("state" => "generating")
      expect(comment.reload.speech_state).to eq(:generating)
      expect(speech_jobs.size).to eq(1)

      post persona_comment_speech_path(comment), as: :json
      expect(response).to have_http_status(:accepted)
      expect(speech_jobs.size).to eq(1)
    end

    it "失敗したコメントは頼み直せる" do
      comment.update!(speech_requested_at: 1.minute.ago, speech_failed_at: 30.seconds.ago, speech_error: "接続エラー")

      post persona_comment_speech_path(comment), as: :json

      expect(response).to have_http_status(:accepted)
      expect(comment.reload.speech_state).to eq(:generating)
      expect(speech_jobs.size).to eq(1)
    end

    it "音声があれば頼まずに ready を返し、取得すると WAV をそのまま返す（ブラウザに置かない）" do
      attach_speech

      post persona_comment_speech_path(comment), as: :json
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq("state" => "ready")
      expect(speech_jobs).to be_empty

      get persona_comment_speech_path(comment)
      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("audio/wav")
      expect(response.body.b).to eq(wav_bytes("\x01\x00"))
      expect(response.headers["Cache-Control"]).to include("private")
    end

    it "取得は、作っている途中なら 202、失敗なら 409 と状態を返す" do
      comment.update!(speech_requested_at: Time.current)
      get persona_comment_speech_path(comment), as: :json
      expect(response).to have_http_status(:accepted)
      expect(response.parsed_body).to eq("state" => "generating")

      comment.update!(speech_failed_at: Time.current, speech_error: "API エラー (HTTP 400)")
      get persona_comment_speech_path(comment), as: :json
      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body).to eq("state" => "failed")
    end

    it "今月の上限に達していれば頼まずに exhausted（409）。音声があるコメントは上限でも聴ける" do
      2.times { SpeechCall.create!(model: "tsumugi") }

      post persona_comment_speech_path(comment), as: :json
      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body).to eq("state" => "exhausted")
      expect(comment.reload.speech_requested_at).to be_nil
      expect(speech_jobs).to be_empty

      attach_speech
      post persona_comment_speech_path(comment), as: :json
      expect(response.parsed_body).to eq("state" => "ready")
    end

    it "本文が speech.max_input_chars を超えるコメントは 404 で、頼まない" do
      speech[:max_input_chars] = 3
      post persona_comment_speech_path(comment), as: :json
      expect(response).to have_http_status(:not_found)
      expect(speech_jobs).to be_empty
    end

    it "キューへの登録が例外で落ちても、その場で失敗にして 409" do
      allow(Speech::SynthesizeJob).to receive(:perform_later).and_raise(StandardError, "enqueue")

      post persona_comment_speech_path(comment), as: :json

      expect(response).to have_http_status(:conflict)
      expect(comment.reload.speech_error).to eq("Job を積めなかった")
    end

    it "Job を積めなければ、その場で失敗にして 409（作っている途中のまま残さない）" do
      allow(Speech::SynthesizeJob).to receive(:perform_later).and_return(false)

      post persona_comment_speech_path(comment), as: :json

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body).to eq("state" => "failed")
      expect(comment.reload).to have_attributes(speech_state: :failed, speech_error: "Job を積めなかった")
    end

    it "声の無い人物・声の決まりなしで書いたコメント・書いている途中・yml の鍵が欠けているときは 404 で、頼まない" do
      plain = create(:article).persona_comments.create!(persona_id: create(:persona).slug, body: "本文", written_for_voice: true)
      unruled = create(:article).persona_comments.create!(persona_id: persona.slug, body: "本文", written_for_voice: false)
      writing = create(:article).persona_comments.create!(persona_id: persona.slug, written_for_voice: true)

      [ plain, unruled, writing ].each do |target|
        post persona_comment_speech_path(target), as: :json
        expect(response).to have_http_status(:not_found)
      end

      %i[poll_interval_ms stale_after_seconds max_input_chars max_audio_bytes].each do |key|
        value = speech.delete(key)
        post persona_comment_speech_path(comment), as: :json
        expect(response).to have_http_status(:not_found)
        speech[key] = value
      end
      expect(speech_jobs).to be_empty
    end
  end
end
