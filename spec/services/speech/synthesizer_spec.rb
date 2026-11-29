RSpec.describe Speech::Synthesizer do
  let(:persona) { create(:persona, voice_model: "tsumugi", voice_name: "normal", voice_credit: "VOICEVOX:春日部つむぎ") }
  let(:comment) { create(:article).persona_comments.create!(persona_id: persona.slug, body: body, written_for_voice: true) }
  let(:body) { "まじ神。SQLite いける。" }
  let(:client) { instance_double(Speech::Client) }
  let(:budget) { Speech::Budget.new(limit: 5) }

  let(:speech) { { chunk_chars: 8, max_input_chars: 40 } }

  before { allow(Dopamine).to receive(:settings).and_return(Dopamine.settings.merge(speech: speech)) }

  def synthesize
    described_class.new(comment, budget: budget, client: client).call
  end

  it "本文を人物のモデルと声で 1 回だけ頼んで WAV を返し、月の台帳に人物のモデルで 1 行書く" do
    allow(client).to receive(:speech).with(model: "tsumugi", voice: "normal", input: body).and_return(wav_bytes("\x01\x00"))

    expect { expect(synthesize).to eq(wav_bytes("\x01\x00")) }.to change(SpeechCall, :count).by(1)
    expect(SpeechCall.last.model).to eq("tsumugi")
  end

  it "長すぎて断られたら、文の切れ目で yml の chunk_chars 字以下に割って頼み直し、1 本の WAV につなぐ" do
    allow(client).to receive(:speech).with(hash_including(input: body)).and_raise(Speech::Client::Rejected, "API エラー (HTTP 400)")
    allow(client).to receive(:speech).with(hash_including(input: "まじ神。")).and_return(wav_bytes("\x01\x00"))
    allow(client).to receive(:speech).with(hash_including(input: "SQLite い")).and_return(wav_bytes("\x02\x00"))
    allow(client).to receive(:speech).with(hash_including(input: "ける。")).and_return(wav_bytes("\x03\x00"))

    expect { expect(synthesize).to eq(wav_bytes("\x01\x00\x02\x00\x03\x00")) }.to change(SpeechCall, :count).by(4)
    expect(comment.reload).to be_speech_chunked
  end

  it "前に全文で断られたコメントは、全文を頼まずに割った分から頼む（押し直しで回数を無駄にしない）" do
    comment.update!(speech_chunked: true)
    allow(client).to receive(:speech).and_return(wav_bytes("\x01\x00"))

    expect { synthesize }.to change(SpeechCall, :count).by(3)
    expect(client).not_to have_received(:speech).with(hash_including(input: body))
  end

  it "割った分は送る前に本数分を台帳に取り、途中で失敗したらそこで止めて上げる（残りは頼まない）" do
    comment.update!(speech_chunked: true)
    allow(client).to receive(:speech).with(hash_including(input: "まじ神。")).and_raise(Speech::Client::TransientError, "接続エラー")
    allow(client).to receive(:speech).with(hash_including(input: "SQLite い"))

    expect { synthesize }.to raise_error(Speech::Client::TransientError)
    expect(client).not_to have_received(:speech).with(hash_including(input: "SQLite い"))
    expect(SpeechCall.count).to eq(3)
  end

  it "割っても月の残りが足りなければ、割った分は頼まずに Exhausted" do
    budget = Speech::Budget.new(limit: 2)
    allow(client).to receive(:speech).and_raise(Speech::Client::Rejected, "API エラー (HTTP 400)")

    expect { described_class.new(comment, budget: budget, client: client).call }.to raise_error(Speech::Budget::Exhausted)
    expect(client).to have_received(:speech).once
  end

  it "chunk_chars 以下の文が断られたら、割らずにそのまま Rejected を上げる" do
    comment.update!(body: "まじ神。")
    allow(client).to receive(:speech).and_raise(Speech::Client::Rejected, "API エラー (HTTP 400)")

    expect { synthesize }.to raise_error(Speech::Client::Rejected)
    expect(client).to have_received(:speech).once
  end

  it "月の上限に達していれば呼ばずに Exhausted" do
    budget = Speech::Budget.new(limit: 0)
    allow(client).to receive(:speech)

    expect { described_class.new(comment, budget: budget, client: client).call }.to raise_error(Speech::Budget::Exhausted)
    expect(client).not_to have_received(:speech)
  end

  it "声の決まりなしで書いたコメント（声を入れる前に書いたもの）は、呼ばず台帳も減らさずに NotSpeakable" do
    comment.update!(written_for_voice: false)
    allow(client).to receive(:speech)

    expect { synthesize }.to raise_error(Speech::Synthesizer::NotSpeakable)
    expect(client).not_to have_received(:speech)
    expect(SpeechCall.count).to eq(0)
  end

  it "声を持たない人物や、まだ書き上がっていないコメントは、呼ばず台帳も減らさずに NotSpeakable" do
    allow(client).to receive(:speech)
    persona.update!(voice_model: nil)
    expect { synthesize }.to raise_error(Speech::Synthesizer::NotSpeakable)

    persona.update!(voice_model: "tsumugi")
    comment.update!(body: nil)
    expect { synthesize }.to raise_error(Speech::Synthesizer::NotSpeakable)
    expect(client).not_to have_received(:speech)
    expect(SpeechCall.count).to eq(0)
  end

  it "本文が yml の speech.max_input_chars を超えるなら、呼ばず台帳も減らさずに NotSpeakable（割る本数と Job の長さを抑える）" do
    comment.update!(body: "あ" * 41)
    allow(client).to receive(:speech)

    expect { synthesize }.to raise_error(Speech::Synthesizer::NotSpeakable, "本文が長すぎる")
    expect(client).not_to have_received(:speech)
    expect(SpeechCall.count).to eq(0)
  end

  it "yml の speech.chunk_chars が無ければ呼ばずに KeyError（台帳も減らさない）" do
    allow(Dopamine).to receive(:settings).and_return(Dopamine.settings.merge(speech: {}))
    allow(client).to receive(:speech)

    expect { synthesize }.to raise_error(KeyError)
    expect(SpeechCall.count).to eq(0)
  end
end
