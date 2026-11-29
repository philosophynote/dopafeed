RSpec.describe Speech::Client do
  let(:endpoint) { "https://api.ai.sakura.ad.jp/v1/audio/speech" }
  let(:wav) { wav_bytes("\x01\x00") }

  around { |example| with_env("SAKURA_AI_TOKEN" => "uuid:secret") { example.run } }
  let(:speech) { { timeout_seconds: 30, max_audio_bytes: 1_000 } }

  before { allow(Dopamine).to receive(:settings).and_return(Dopamine.settings.merge(speech: speech)) }

  def stub_speech(status: 200, body: wav, content_type: "audio/wav")
    stub_request(:post, endpoint).with { |req| @request = req }.to_return(status: status, body: body, headers: { "Content-Type" => content_type })
  end

  it "トークンを Bearer で送り、モデル・声・文を JSON で頼んで WAV のバイト列を返す" do
    stub_speech

    expect(described_class.new.speech(model: "tsumugi", voice: "normal", input: "やっほー")).to eq(wav)
    expect(@request.headers["Authorization"]).to eq("Bearer uuid:secret")
    expect(@request.headers["Content-Type"]).to eq("application/json")
    expect(JSON.parse(@request.body)).to eq("model" => "tsumugi", "voice" => "normal", "input" => "やっほー")
  end

  it "声が空なら voice を送らない（モデルの既定の声）" do
    stub_speech
    described_class.new.speech(model: "tsumugi", voice: nil, input: "やっほー")
    expect(JSON.parse(@request.body).keys).to eq(%w[model input])
  end

  it "400 は Rejected（文が長すぎるなど、同じ要求では通らない）" do
    stub_speech(status: 400, body: { error: "fixture" }.to_json, content_type: "application/json")
    expect { described_class.new.speech(model: "tsumugi", voice: nil, input: "x") }.to raise_error(Speech::Client::Rejected, "API エラー (HTTP 400)")
  end

  it "401 は Error（待っても通らない）で、応答の文面は理由に残さない" do
    stub_speech(status: 401, body: "secret-ish detail", content_type: "text/plain")
    expect { described_class.new.speech(model: "tsumugi", voice: nil, input: "x") }
      .to raise_error(an_instance_of(Speech::Client::Error).and(having_attributes(message: "API エラー (HTTP 401)")))
  end

  it "429 は RateLimited（無償枠を使い切っても返り、待っても同じ月の内は通らない）" do
    stub_speech(status: 429, body: "", content_type: "text/plain")
    expect { described_class.new.speech(model: "tsumugi", voice: nil, input: "x") }.to raise_error(Speech::Client::RateLimited, "API エラー (HTTP 429)")
  end

  it "408・500・504 と時間切れ・接続の失敗は TransientError（待てば通る）" do
    [ 408, 500, 504 ].each do |status|
      stub_speech(status: status, body: "", content_type: "text/plain")
      expect { described_class.new.speech(model: "tsumugi", voice: nil, input: "x") }.to raise_error(Speech::Client::TransientError)
    end

    stub_request(:post, endpoint).to_timeout
    expect { described_class.new.speech(model: "tsumugi", voice: nil, input: "x") }.to raise_error(Speech::Client::TransientError, "接続エラー (タイムアウト)")
    stub_request(:post, endpoint).to_raise(Errno::ECONNREFUSED)
    expect { described_class.new.speech(model: "tsumugi", voice: nil, input: "x") }.to raise_error(Speech::Client::TransientError, "接続エラー")
  end

  it "応答が yml の speech.max_audio_bytes を超えたら読み切らずに Error（音声として保存しない）" do
    stub_speech(body: wav_bytes("\x01\x00" * 600))
    expect { described_class.new.speech(model: "tsumugi", voice: nil, input: "x") }.to raise_error(Speech::Client::Error, "応答が大きすぎる")
  end

  it "少しずつ届き続けても、要求全体が speech.timeout_seconds を超えたら打ち切って TransientError" do
    speech[:timeout_seconds] = 0.2
    stub_request(:post, endpoint).to_return do
      sleep(1)
      { status: 200, body: wav }
    end

    expect { described_class.new.speech(model: "tsumugi", voice: nil, input: "x") }.to raise_error(Speech::Client::TransientError, "接続エラー (時間切れ)")
  end

  it "待ち時間は yml の speech.timeout_seconds" do
    http = Net::HTTP.new("api.ai.sakura.ad.jp", 443)
    allow(Net::HTTP).to receive(:new).and_return(http)
    stub_speech

    described_class.new.speech(model: "tsumugi", voice: nil, input: "x")

    expect(http).to have_attributes(open_timeout: 30, read_timeout: 30, write_timeout: 30)
  end

  it "トークンが無ければ呼ばずに KeyError（設定の誤りは畳まない）" do
    with_env("SAKURA_AI_TOKEN" => nil) do
      expect { described_class.new }.to raise_error(KeyError)
    end
  end
end
