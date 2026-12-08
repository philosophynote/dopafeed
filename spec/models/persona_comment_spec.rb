RSpec.describe PersonaComment do
  let(:article) { create(:article) }

  before { create(:persona, slug: "oda-nobunaga", name: "織田信長") }

  it "同じ記事に同じ人のコメントは 1 つだけ（DB の一意制約）" do
    article.persona_comments.create!(persona_id: "oda-nobunaga", body: "一つ目")

    expect { described_class.insert_all!([ { article_id: article.id, persona_id: "oda-nobunaga", body: "二つ目" } ]) }
      .to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "人物の表に無い人と空の本文は保存しない" do
    expect(article.persona_comments.build(persona_id: "elon-musk", body: "x")).not_to be_valid
    expect(article.persona_comments.build(persona_id: "oda-nobunaga", body: " ")).not_to be_valid
  end

  it "本文の無い行は、積む前なら順番待ち、積んだら書いている途中、失敗の時刻があれば失敗、本文があれば書き上がり" do
    writing = article.persona_comments.create!(persona_id: "oda-nobunaga")
    expect(writing).to be_valid
    expect(writing.state).to eq(:waiting)

    writing.update!(queued_at: Time.current)
    expect(writing.state).to eq(:writing)

    writing.update!(failed_at: Time.current, error: "応答の形式が不正")
    expect(writing.state).to eq(:failed)

    writing.update!(body: "書けた", failed_at: nil, error: nil)
    expect(writing.state).to eq(:written)
    expect(described_class.written).to eq([ writing ])
  end

  it "記事を消すとコメントも消える" do
    article.persona_comments.create!(persona_id: "oda-nobunaga", body: "x")

    expect { article.destroy! }.to change(described_class, :count).by(-1)
  end

  it "persona_id の slug で人物を引ける。無効にした人でも引け、コメントは残る" do
    comment = article.persona_comments.create!(persona_id: "oda-nobunaga", body: "x")
    Persona.find_by!(slug: "oda-nobunaga").update!(enabled: false)

    expect(comment.reload.persona.name).to eq("織田信長")
  end

  it "yml の comments.stale_after_seconds を過ぎても、積む前の順番待ちは失敗にしない（前の人を待っているだけ）" do
    allow(Dopamine).to receive(:settings).and_return(Dopamine.settings.deep_merge(comments: { stale_after_seconds: 60 }))
    comment = article.persona_comments.create!(persona_id: "oda-nobunaga")
    comment.update_columns(updated_at: 2.hours.ago)
    expect(comment.state).to eq(:waiting)

    comment.update_columns(queued_at: 2.hours.ago)
    expect(comment.state).to eq(:failed)
  end

  describe ".next_in_line（次に書く人）" do
    before { %w[joseph-stalin mao-zedong].each { |slug| create(:persona, slug:) } }

    let!(:lineup) do
      now = Time.current
      %w[oda-nobunaga joseph-stalin mao-zedong].map { |slug| article.persona_comments.create!(persona_id: slug, shown_at: now) }
    end

    it "誰も書いていなければ、組の順番待ちのうち欄の先頭の人を積んだ印にして返す" do
      expect(described_class.next_in_line(article)).to eq(lineup.first)
      expect(lineup.map { |comment| comment.reload.state }).to eq(%i[writing waiting waiting])
    end

    it "組の誰かが書いている間は誰も返さない（同じ組で二人同時に書かない）" do
      lineup.first.update!(queued_at: Time.current)

      expect(described_class.next_in_line(article)).to be_nil
      expect(lineup.last(2).map { |comment| comment.reload.state }).to all(eq(:waiting))
    end

    it "前の人が書き上がるか失敗したら、次の順番待ちを返す" do
      lineup.first.update!(queued_at: Time.current, body: "書けた")
      expect(described_class.next_in_line(article)).to eq(lineup.second)

      lineup.second.update!(failed_at: Time.current, error: "応答の形式が不正")
      expect(described_class.next_in_line(article)).to eq(lineup.third)
      expect(described_class.next_in_line(article)).to be_nil
    end

    it "組の外で書いている途中のまま止まった行（前の組の人・外した人）は、今の組の順番を止めない" do
      stuck = article.persona_comments.create!(persona_id: create(:persona, slug: "genghis-khan").slug, queued_at: 1.day.ago, shown_at: 1.day.ago)
      expect(stuck.state).to eq(:writing)

      expect(described_class.next_in_line(article)).to eq(lineup.first)
    end

    it "押した組の中で書いている途中の人を外しても、その人が書き終わるまで次の人を積まない（戻すと二人同時に流れる）" do
      lineup.first.update!(queued_at: Time.current)
      Persona.find_by!(slug: "oda-nobunaga").update!(enabled: false)

      expect(described_class.next_in_line(article)).to be_nil

      lineup.first.update!(body: "書けた")
      expect(described_class.next_in_line(article)).to eq(lineup.second)
    end

    it "今の組に入っていない順番待ちは書かない（別の組に替えた後の前の組の人）" do
      lineup.each { |comment| comment.update!(body: "書けた") }
      left = article.persona_comments.create!(persona_id: create(:persona, slug: "genghis-khan").slug, shown_at: 1.day.ago)

      expect(described_class.next_in_line(article)).to be_nil
      expect(left.reload.state).to eq(:waiting)
    end
  end

  describe ".lineup（欄に並べる組）" do
    before { %w[joseph-stalin mao-zedong].each { |slug| create(:persona, slug:) } }

    it "最後に一緒に並べた行（shown_at が最も新しい行）を作った順に返し、外した人は除く" do
      allow(Dopamine).to receive(:settings).and_return(Dopamine.settings.deep_merge(comments: { personas_shown: 2 }))
      old = article.persona_comments.create!(persona_id: "oda-nobunaga", body: "x", shown_at: 1.hour.ago)
      now = Time.current
      first = article.persona_comments.create!(persona_id: "joseph-stalin", shown_at: now)
      second = article.persona_comments.create!(persona_id: "mao-zedong", body: "y", shown_at: now)

      expect(described_class.lineup(article)).to eq([ first, second ])
      Persona.find_by!(slug: "joseph-stalin").update!(enabled: false)
      expect(described_class.lineup(article)).to eq([ second, old ])
      expect(old.reload.shown_at).to be < now
    end

    it "組の人を外して足りなくなったら、組の外の有効な行から作った順に補う（再読込でも同じ組）" do
      create(:persona, slug: "genghis-khan")
      allow(Dopamine).to receive(:settings).and_return(Dopamine.settings.deep_merge(comments: { personas_shown: 2 }))
      extra = %w[mao-zedong genghis-khan].map { |slug| article.persona_comments.create!(persona_id: slug, body: "x") }
      now = Time.current
      kept = article.persona_comments.create!(persona_id: "oda-nobunaga", shown_at: now)
      article.persona_comments.create!(persona_id: "joseph-stalin", shown_at: now)
      Persona.find_by!(slug: "joseph-stalin").update!(enabled: false)

      expect(described_class.lineup(article)).to eq([ kept, extra.first ])
    end

    it "並べた記録が無ければ（記録を始める前の行）、yml の人数を選んで返す" do
      allow(Dopamine).to receive(:settings).and_return(Dopamine.settings.deep_merge(comments: { personas_shown: 2 }))
      %w[oda-nobunaga joseph-stalin mao-zedong].each { |slug| article.persona_comments.create!(persona_id: slug, body: "x") }

      lineup = described_class.lineup(article)
      expect(lineup.size).to eq(2)
      3.times { expect(described_class.lineup(article)).to eq(lineup) }
    end
  end
end

RSpec.describe PersonaComment, "#speech_state" do
  let(:comment) { create(:article).persona_comments.create!(persona_id: create(:persona).slug, body: "本文") }

  it "頼む前は none、頼んだら generating、失敗なら failed、音声があれば ready" do
    expect(comment.speech_state).to eq(:none)

    comment.update!(speech_requested_at: Time.current)
    expect(comment.speech_state).to eq(:generating)

    comment.update!(speech_failed_at: Time.current, speech_error: "接続エラー")
    expect(comment.speech_state).to eq(:failed)

    comment.speech.attach(io: StringIO.new(wav_bytes("\x01\x00")), filename: "speech.wav", content_type: "audio/wav")
    expect(comment.speech_state).to eq(:ready)
  end

  it "失敗を記録した時刻が頼んだ時刻と同じなら failed（同じ押下の失敗）" do
    at = Time.current
    comment.update!(speech_requested_at: at, speech_failed_at: at)
    expect(comment.speech_state).to eq(:failed)
  end

  it "作っている途中が yml の speech.stale_after_seconds より古ければ failed（押し直せる）。鍵が無ければ generating のまま" do
    settings = Dopamine.settings
    comment.update!(speech_requested_at: 11.minutes.ago)
    allow(Dopamine).to receive(:settings).and_return(settings.merge(speech: settings[:speech].except(:stale_after_seconds)))
    expect(comment.speech_state).to eq(:generating)

    allow(Dopamine).to receive(:settings).and_return(settings.merge(speech: settings[:speech].merge(stale_after_seconds: 600)))
    expect(comment.speech_state).to eq(:failed)
    comment.update!(speech_requested_at: 9.minutes.ago)
    expect(comment.speech_state).to eq(:generating)
  end

  it "添付の行が残ってファイルが無いなら、頼む前と同じ none（押して作り直せる）" do
    comment.update!(speech_requested_at: 1.minute.ago)
    comment.speech.attach(io: StringIO.new(wav_bytes("\x01\x00")), filename: "speech.wav", content_type: "audio/wav")
    comment.speech.blob.service.delete(comment.speech.blob.key)

    expect(comment.speech_state).to eq(:none)
  end

  it "頼み直したら（失敗より後に頼んだら）generating に戻る" do
    comment.update!(speech_failed_at: 1.minute.ago, speech_requested_at: Time.current)
    expect(comment.speech_state).to eq(:generating)
  end

  it "記事を消すと音声も消す（ファイルを残さない）" do
    comment.speech.attach(io: StringIO.new(wav_bytes("\x01\x00")), filename: "speech.wav", content_type: "audio/wav")

    expect { perform_enqueued_jobs { comment.article.destroy! } }.to change(ActiveStorage::Blob, :count).by(-1)
    expect(ActiveStorage::Attachment.count).to eq(0)
  end
end
