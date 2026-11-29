RSpec.describe "コメントの読み上げ", type: :system do
  let(:comments) { { personas_shown: 3, model: "grok-4.3", max_tokens: 4000, timeout_seconds: 60, stream_interval_ms: 250 } }
  let(:speech) { { chunk_chars: 250, timeout_seconds: 30, monthly_call_limit: 50, poll_interval_ms: 200 } }
  let(:article) { create(:article, :awaiting_summary, summary: "・要約", title: "読み上げられる記事") }
  let(:tsumugi) do
    create(:persona, name: "春日部つむぎ", title: "配信いじりで技術に目覚めたギャル", color: "#FF9914",
                     voice_model: "tsumugi", voice_name: "normal", voice_credit: "VOICEVOX:春日部つむぎ")
  end
  let(:other) { create(:persona, name: "織田信長", title: "戦国大名") }
  let!(:voiced) { article.persona_comments.create!(persona_id: tsumugi.slug, body: "これまじ神。SQLite で本番いけるの熱い。", written_for_voice: true, shown_at: Time.current) }
  let!(:plain) { article.persona_comments.create!(persona_id: other.slug, body: "鉄砲を使わぬ者は滅びる。", shown_at: voiced.shown_at) }

  before do
    allow(Dopamine).to receive(:settings).and_return(Dopamine.settings.merge(comments: comments, speech: speech))
    allow(Speech::Synthesizer).to receive(:new) { instance_double(Speech::Synthesizer, call: wav_bytes("\x01\x00" * 2400)) }
  end

  def sfx_log
    page.evaluate_script('JSON.parse(sessionStorage.getItem("sfx-log") || "[]")')
  end

  def card(comment)
    find("[data-persona-id='#{comment.persona_id}']")
  end

  it "声を持つ人のカードにだけ ⋯ が出て、「読み上げる」で声を作り、出来たらそのまま鳴る。クレジットは項目と再生中のカードに出て、「止める」で止まる" do
    sign_in
    expand("読み上げられる記事")
    expect(card(voiced)).to have_css("summary[aria-label='春日部つむぎのコメントの操作']")
    expect(card(plain)).to have_no_css("summary")
    expect(card(voiced)).to have_no_text("VOICEVOX:春日部つむぎ")
    screenshot!("menu-closed")

    card(voiced).find("summary").click
    expect(card(voiced)).to have_button("読み上げる", text: "VOICEVOX:春日部つむぎ")
    expect(page.evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth")).to be(true), "横スクロールが出ている"
    screenshot!("menu-open")

    card(voiced).click_button("読み上げる")
    expect(card(voiced)).to have_css("[role=status]", text: "声を作っています…")
    expect(voiced.reload.speech_state).to eq(:generating)
    screenshot!("generating")

    Speech::SynthesizeJob.perform_now(voiced)
    expect(card(voiced)).to have_css("[role=status]", text: "再生中 · VOICEVOX:春日部つむぎ")
    expect(sfx_log).to include("speech")
    screenshot!("playing")

    card(voiced).find("summary").click
    card(voiced).click_button("止める")
    expect(card(voiced)).to have_no_css("[role=status]", text: "再生中")
    expect(sfx_log).to include("speech-stop")
  end

  it "音声があればすぐ鳴り、声を作り直さない" do
    voiced.speech.attach(io: StringIO.new(wav_bytes("\x01\x00")), filename: "speech.wav", content_type: "audio/wav")
    sign_in
    expand("読み上げられる記事")

    card(voiced).find("summary").click
    card(voiced).click_button("読み上げる")

    expect(card(voiced)).to have_css("[role=status]", text: "再生中 · VOICEVOX:春日部つむぎ")
    expect(sfx_log).to include("speech")
    expect(Speech::Synthesizer).not_to have_received(:new)
  end

  it "作れなかったら「声を作れませんでした」と出し、⋯ の項目は「声を作り直す」になる" do
    allow(Speech::Synthesizer).to receive(:new) { instance_double(Speech::Synthesizer).tap { |s| allow(s).to receive(:call).and_raise(Speech::Client::Error, "API エラー (HTTP 401)") } }
    sign_in
    expand("読み上げられる記事")

    card(voiced).find("summary").click
    card(voiced).click_button("読み上げる")
    expect(card(voiced)).to have_css("[role=status]", text: "声を作っています…")
    Speech::SynthesizeJob.perform_now(voiced)

    expect(card(voiced)).to have_css("[role=status]", text: "声を作れませんでした")
    card(voiced).find("summary").click
    expect(card(voiced)).to have_button("声を作り直す")
    screenshot!("failed")
  end

  it "今月の上限に達していれば、項目は「今月はもう読み上げられません」で押せない" do
    speech[:monthly_call_limit] = 0
    sign_in
    expand("読み上げられる記事")

    card(voiced).find("summary").click
    expect(card(voiced)).to have_button("今月はもう読み上げられません", disabled: true)
  end
end
