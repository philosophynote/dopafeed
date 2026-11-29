RSpec.describe Speech::SynthesizeJob, type: :job do
  let(:persona) { create(:persona, voice_model: "tsumugi", voice_credit: "VOICEVOX:春日部つむぎ") }
  let(:comment) { create(:article).persona_comments.create!(persona_id: persona.slug, body: "まじ神。", speech_requested_at: Time.current) }
  let(:synthesizer) { instance_double(Speech::Synthesizer) }

  before { allow(Speech::Synthesizer).to receive(:new).with(comment).and_return(synthesizer) }

  it "作った WAV をコメントの音声として保存し、前の失敗を消す" do
    comment.update!(speech_failed_at: 1.hour.ago, speech_error: "接続エラー")
    allow(synthesizer).to receive(:call).and_return(wav_bytes("\x01\x00"))

    described_class.perform_now(comment)

    comment.reload
    expect(comment.speech.download).to eq(wav_bytes("\x01\x00"))
    expect(comment.speech.content_type).to eq("audio/wav")
    expect(comment).to have_attributes(speech_failed_at: nil, speech_error: nil, speech_state: :ready)
  end

  it "もう音声があれば作らない（同じコメントで月の回数を二度使わない）" do
    comment.speech.attach(io: StringIO.new(wav_bytes("\x01\x00")), filename: "speech.wav", content_type: "audio/wav")
    allow(synthesizer).to receive(:call)

    described_class.perform_now(comment)

    expect(synthesizer).not_to have_received(:call)
  end

  it "断られた・形が不正などの失敗は理由を残して失敗にし、再試行しない" do
    allow(synthesizer).to receive(:call).and_raise(Speech::Client::Rejected, "API エラー (HTTP 400)")

    described_class.perform_now(comment)

    expect(comment.reload).to have_attributes(speech_error: "API エラー (HTTP 400)", speech_state: :failed)
    expect(comment.speech).not_to be_attached
  end

  it "月の上限に達したら「今月の上限」で失敗にし、積み直さない" do
    allow(synthesizer).to receive(:call).and_raise(Speech::Budget::Exhausted)

    expect { described_class.perform_now(comment) }.not_to have_enqueued_job(described_class)
    expect(comment.reload).to have_attributes(speech_error: "今月の上限", speech_state: :failed)
  end

  it "待てば通る失敗は積み直し、その間は作っている途中のまま" do
    allow(synthesizer).to receive(:call).and_raise(Speech::Client::TransientError, "接続エラー")

    expect { described_class.perform_now(comment) }.to have_enqueued_job(described_class)
    expect(comment.reload.speech_state).to eq(:generating)
  end

  it "待てば通る失敗が続いて回数を使い切ったら、理由を残して失敗にする" do
    allow(synthesizer).to receive(:call).and_raise(Speech::Client::TransientError, "接続エラー")

    perform_enqueued_jobs { described_class.perform_later(comment) }

    expect(synthesizer).to have_received(:call).exactly(described_class::ATTEMPTS).times
    expect(comment.reload).to have_attributes(speech_error: "接続エラー", speech_state: :failed)
  end

  it "想定外の例外はクラス名だけを残して失敗にし、上げる" do
    allow(synthesizer).to receive(:call).and_raise(ArgumentError, "SELECT secret")

    expect { described_class.perform_now(comment) }.to raise_error(ArgumentError)
    expect(comment.reload).to have_attributes(speech_error: "予期しない失敗 (ArgumentError)", speech_state: :failed)
  end
end
