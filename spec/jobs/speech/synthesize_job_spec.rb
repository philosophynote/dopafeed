RSpec.describe Speech::SynthesizeJob, type: :job do
  let(:persona) { create(:persona, voice_model: "tsumugi", voice_credit: "VOICEVOX:春日部つむぎ") }
  let(:comment) { create(:article).persona_comments.create!(persona_id: persona.slug, body: "まじ神。", written_for_voice: true, speech_requested_at: Time.current) }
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

  it "作っている間にコメントが消えたら（記事の削除）、付けた音声を消して残さない" do
    allow(synthesizer).to receive(:call) do
      PersonaComment.where(id: comment.id).delete_all
      wav_bytes("\x01\x00")
    end

    perform_enqueued_jobs { described_class.perform_now(comment) }

    expect(ActiveStorage::Attachment.count).to eq(0)
    expect(ActiveStorage::Blob.count).to eq(0)
  end

  it "作っている間に人物のモデルか声が替わったら、前の声の音声は付けない（新しいクレジットで古い声を鳴らさない）" do
    allow(synthesizer).to receive(:call) do
      Persona.find(persona.id).update!(voice_name: "sexy")
      wav_bytes("\x01\x00")
    end

    perform_enqueued_jobs { described_class.perform_now(comment) }

    expect(ActiveStorage::Blob.count).to eq(0)
    expect(comment.reload).to have_attributes(speech_state: :none, speech_error: nil)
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

  it "待てば通る失敗も自動では積み直さず、理由を残して失敗にする（月の回数を守る）" do
    allow(synthesizer).to receive(:call).and_raise(Speech::Client::TransientError, "接続エラー")

    expect { described_class.perform_now(comment) }.not_to have_enqueued_job(described_class)
    expect(comment.reload).to have_attributes(speech_error: "接続エラー", speech_state: :failed)
  end

  it "429 は混雑か無償枠の使い切りとして失敗にする" do
    allow(synthesizer).to receive(:call).and_raise(Speech::Client::RateLimited, "API エラー (HTTP 429)")

    expect { described_class.perform_now(comment) }.not_to have_enqueued_job(described_class)
    expect(comment.reload).to have_attributes(speech_error: "混み合っているか、今月の無償枠を使い切った", speech_state: :failed)
  end

  it "読ませられないコメントや WAV でない応答は、理由を残して失敗にする" do
    allow(synthesizer).to receive(:call).and_raise(Speech::Synthesizer::NotSpeakable, "声の決まりなしで書いたコメント")
    described_class.perform_now(comment)
    expect(comment.reload).to have_attributes(speech_error: "声の決まりなしで書いたコメント", speech_state: :failed)

    comment.update!(speech_requested_at: Time.current)
    allow(synthesizer).to receive(:call).and_raise(Speech::Wav::Malformed, "WAV ではない")
    described_class.perform_now(comment)
    expect(comment.reload).to have_attributes(speech_error: "WAV ではない", speech_state: :failed)
  end

  it "添付の行だけ残ってファイルが無い（volume を失った）なら、外してから作り直す" do
    comment.speech.attach(io: StringIO.new(wav_bytes("\x01\x00")), filename: "speech.wav", content_type: "audio/wav")
    comment.speech.blob.service.delete(comment.speech.blob.key)
    allow(synthesizer).to receive(:call).and_return(wav_bytes("\x02\x00"))

    described_class.perform_now(comment)

    expect(comment.reload.speech.download).to eq(wav_bytes("\x02\x00"))
    expect(ActiveStorage::Blob.count).to eq(1)
  end

  it "想定外の例外はクラス名だけを残して失敗にし、上げる" do
    allow(synthesizer).to receive(:call).and_raise(ArgumentError, "SELECT secret")

    expect { described_class.perform_now(comment) }.to raise_error(ArgumentError)
    expect(comment.reload).to have_attributes(speech_error: "予期しない失敗 (ArgumentError)", speech_state: :failed)
  end
end
