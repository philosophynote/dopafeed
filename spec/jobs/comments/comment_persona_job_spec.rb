RSpec.describe Comments::CommentPersonaJob, type: :job do
  let(:article) { create(:article, :awaiting_summary, :opened) }
  let(:persona) { Persona.find_by!(slug: "oda-nobunaga") }
  let(:comment) { article.persona_comments.create!(persona_id: persona.slug, queued_at: Time.current) }
  let(:commenter) { instance_double(Comments::Commenter) }
  let(:stream) { "#{article.to_gid_param}:comments" }

  before do
    seed_personas
    allow(Comments::Commenter).to receive(:new).with(article, persona).and_return(commenter)
  end

  it "claude キューに積まれる（日次上限を要約と共用する）" do
    expect(described_class.new(comment).queue_name).to eq("claude")
  end

  it "その人の分だけを書いて行に保存し、そのカードを購読している画面へ送る" do
    allow(commenter).to receive(:call).and_return("織田信長のひとこと")

    expect { described_class.perform_now(comment) }
      .to have_broadcasted_to(stream).with(a_string_including("turbo-stream", "replace", ActionView::RecordIdentifier.dom_id(comment), "織田信長のひとこと"))
    expect(comment.reload).to have_attributes(body: "織田信長のひとこと", state: :written)
  end

  it "声を持つ人物のコメントは、声の決まりを付けて書いたことを残す（声の無い人は残さない）" do
    allow(commenter).to receive(:call).and_return("織田信長のひとこと")
    described_class.perform_now(comment)
    expect(comment.reload.written_for_voice).to be(false)

    voiced = article.persona_comments.create!(persona_id: create(:persona, voice_model: "tsumugi", voice_credit: "VOICEVOX:春日部つむぎ").slug,
                                              queued_at: Time.current)
    allow(Comments::Commenter).to receive(:new).with(article, voiced.persona).and_return(commenter)
    described_class.perform_now(voiced)
    expect(voiced.reload.written_for_voice).to be(true)
  end

  it "書いている途中で人物を外しても、頼まれた分は書き上げて残す（戻したときに出せるように）" do
    comment
    persona.update!(enabled: false)
    allow(commenter).to receive(:call).and_return("織田信長のひとこと")

    expect { described_class.perform_now(comment) }
      .to have_broadcasted_to(stream).with(a_string_including("remove", ActionView::RecordIdentifier.dom_id(comment)))
    expect(comment.reload.body).to eq("織田信長のひとこと")
  end

  it "書けた分が届くたびに、そのカードへ途中の本文を送る（DB には書き上げた本文だけ残す）" do
    allow(commenter).to receive(:call) do |&on_text|
      on_text.call("織田信長の")
      expect(comment.reload.body).to be_nil
      "織田信長のひとこと"
    end

    expect { described_class.perform_now(comment) }
      .to have_broadcasted_to(stream).with(a_string_including(ActionView::RecordIdentifier.dom_id(comment, :written), "織田信長の"))
    expect(comment.reload.body).to eq("織田信長のひとこと")
  end

  it "途中の本文は、書いているカードにだけある本文の枠へ送る（遅れて届いても、書き上がったカードを途中に戻さない）" do
    allow(commenter).to receive(:call) do |&on_text|
      on_text.call("織田信長の")
      "織田信長のひとこと"
    end
    written_target = ActionView::RecordIdentifier.dom_id(comment, :written)

    expect { described_class.perform_now(comment) }
      .to have_broadcasted_to(stream).with(satisfy { |html| html.include?(%(action="update" target="#{written_target}")) && html.include?("織田信長の") && !html.include?("<li") })
    described_class.broadcast(comment)
    expect(ApplicationController.render(partial: "comments/card", locals: { comment: comment.reload })).not_to include(written_target)
  end

  it "流している途中で人物を外したら、次の断片から送らない（クエリキャッシュの古い有効を使わない）" do
    allow(commenter).to receive(:call) do |&on_text|
      on_text.call("一つ目の断片")
      Persona.connection.raw_connection.execute("UPDATE personas SET enabled = 0 WHERE slug = 'oda-nobunaga'")
      on_text.call("二つ目の断片")
      "織田信長のひとこと"
    end

    ActiveRecord::Base.cache do
      expect { described_class.perform_now(comment) }
        .not_to have_broadcasted_to(stream).with(a_string_including("二つ目の断片"))
    end
  end

  it "途中の本文を配れなくても、生成は捨てずに書き上げて保存する" do
    allow(Turbo::StreamsChannel).to receive(:broadcast_update_to).and_raise(RuntimeError, "描けない")
    allow(commenter).to receive(:call) do |&on_text|
      on_text.call("途中")
      "織田信長のひとこと"
    end

    described_class.perform_now(comment)

    expect(comment.reload.body).to eq("織田信長のひとこと")
  end

  it "流している途中で待てば通る失敗になったら、途中の本文を消したカードを送ってからやり直す" do
    allow(commenter).to receive(:call) do |&on_text|
      on_text.call("途中まで")
      raise Comments::Commenter::TransientError, "接続エラー"
    end

    expect { described_class.perform_now(comment) }
      .to have_broadcasted_to(stream).with(satisfy { |html| html.include?("書いています") && !html.include?("途中まで") })
    expect(described_class).to have_been_enqueued.with(comment)
  end

  it "外した人のカードは、途中の本文も書き上げた本文も送らずに消す知らせだけを送る" do
    comment
    persona.update!(enabled: false)
    allow(commenter).to receive(:call) do |&on_text|
      on_text.call("織田信長の")
      "織田信長のひとこと"
    end

    expect { described_class.perform_now(comment) }
      .not_to have_broadcasted_to(stream).with(a_string_including("織田信長の"))
  end

  context "欄に並んだ組（押したときに選んだ人）" do
    let(:other) { article.persona_comments.create!(persona_id: "joseph-stalin") }
    let(:box) { ActionView::RecordIdentifier.dom_id(article, :comments_box) }

    before do
      PersonaComment.where(id: [ comment.id, other.id ]).update_all(shown_at: Time.current)
      allow(commenter).to receive(:call).and_return("織田信長のひとこと")
    end

    it "まだ書いている人がいれば、そのカードだけを送り、欄（購読を含む）は送らない" do
      ActionCable.server.pubsub.clear
      expect { described_class.perform_now(comment) }
        .to have_broadcasted_to(stream).with(a_string_including(%(target="#{ActionView::RecordIdentifier.dom_id(comment)}")))
      expect(ActionCable.server.pubsub.broadcasts(stream).map { |message| ActiveSupport::JSON.decode(message) }).to all(satisfy { |html| !html.include?(box) })
    end

    it "最後の 1 人が書けても欄は送らず、そのカードを送る（購読を外すのは欄の側で、別のタブに出ている組にも効く）" do
      other.update!(body: "スターリンのひとこと")
      ActionCable.server.pubsub.clear

      expect { described_class.perform_now(comment) }
        .to have_broadcasted_to(stream).with(a_string_including(%(target="#{ActionView::RecordIdentifier.dom_id(comment)}"), "織田信長のひとこと"))
      expect(ActionCable.server.pubsub.broadcasts(stream).map { |message| ActiveSupport::JSON.decode(message) }).to all(satisfy { |html| !html.include?(box) })
    end

    it "別のタブで新しい組を出して全員書けた後でも、前の組の人が書けたらそのカードを送る" do
      later = 1.minute.from_now
      newer = %w[mao-zedong shuzo-matsuoka otto-von-bismarck].map do |slug|
        article.persona_comments.create!(persona_id: slug, body: "#{slug}のひとこと", shown_at: later)
      end

      expect { described_class.perform_now(comment) }
        .to have_broadcasted_to(stream).with(a_string_including(%(target="#{ActionView::RecordIdentifier.dom_id(comment)}"), "織田信長のひとこと"))
      expect(PersonaComment.lineup(article)).to eq(newer)
    end

    it "外した人の分は、残りの人が全員書けていても、カードを消す知らせを送る" do
      other.update!(body: "スターリンのひとこと")
      persona.update!(enabled: false)

      expect { described_class.perform_now(comment) }
        .to have_broadcasted_to(stream).with(a_string_including("remove", ActionView::RecordIdentifier.dom_id(comment)))
    end
  end

  it "書き上がっていれば呼ばずにカードだけ送る（記事 × 人物で 1 回。二度払いしない）" do
    comment.update!(body: "既にある")

    expect { described_class.perform_now(comment) }.to have_broadcasted_to(stream).with(a_string_including("既にある"))
    expect(Comments::Commenter).not_to have_received(:new)
  end

  it "本文なし・形式不正・4xx はその人の行に失敗を記録し、やり直さない。失敗のカードを送る" do
    allow(commenter).to receive(:call).and_raise(Comments::Commenter::MalformedResponse, "応答の形式が不正")

    freeze_time do
      expect { described_class.perform_now(comment) }.to have_broadcasted_to(stream).with(a_string_including("口を出せませんでした", "もう一度"))
      expect(comment.reload).to have_attributes(failed_at: Time.current, error: "応答の形式が不正", body: nil)
    end
    expect(described_class).not_to have_been_enqueued
  end

  it "1 人の失敗は他の人の本文や失敗に触らない" do
    other = article.persona_comments.create!(persona_id: "joseph-stalin")
    allow(commenter).to receive(:call).and_raise(Comments::Commenter::MalformedResponse, "応答の形式が不正")

    described_class.perform_now(comment)

    expect(other.reload).to have_attributes(body: nil, failed_at: nil, error: nil)
  end

  context "組の次の人（一人ずつ順番に書く）" do
    let(:following) { article.persona_comments.create!(persona_id: "joseph-stalin") }
    let(:last) { article.persona_comments.create!(persona_id: "mao-zedong") }

    def enqueued_comments
      enqueued_jobs.select { |job| job["job_class"] == described_class.name }
                   .map { |job| GlobalID::Locator.locate(job["arguments"].first["_aj_globalid"]) }
    end

    before do
      PersonaComment.where(id: [ comment.id, following.id, last.id ]).update_all(shown_at: Time.current)
      comment.update!(queued_at: Time.current)
    end

    it "書き上げたら、組の次の 1 人だけを積み、そのカードを「書いています」で送る" do
      allow(commenter).to receive(:call).and_return("織田信長のひとこと")

      expect { described_class.perform_now(comment) }
        .to have_broadcasted_to(stream).with(satisfy { |html| html.include?(%(target="#{ActionView::RecordIdentifier.dom_id(following)}")) && html.include?("書いています") })
      expect(enqueued_comments).to eq([ following ])
      expect([ following, last ].map { |row| row.reload.state }).to eq(%i[writing waiting])
    end

    it "順番待ちの人の Job（古い Job や重なった Job）は書かず、順番が来ていれば組の先頭の 1 人だけを積む" do
      comment.update!(body: "書けた")

      described_class.perform_now(last)

      expect(Comments::Commenter).not_to have_received(:new)
      expect(last.reload.state).to eq(:waiting)
      expect(enqueued_comments).to eq([ following ])
    end

    it "書き上げた後にカードを配れなくても、次の人を積む" do
      allow(commenter).to receive(:call).and_return("織田信長のひとこと")
      allow(Turbo::StreamsChannel).to receive(:broadcast_replace_to).and_raise(RuntimeError, "配れない")

      described_class.perform_now(comment)

      expect(comment.reload.body).to eq("織田信長のひとこと")
      expect(enqueued_comments).to eq([ following ])
    end

    it "再試行の前にカードを配れなくても、待てば通る失敗として再試行し、次の人へは進まない" do
      allow(commenter).to receive(:call).and_raise(Comments::Commenter::TransientError, "API エラー (HTTP 503)")
      allow(Turbo::StreamsChannel).to receive(:broadcast_replace_to).and_raise(RuntimeError, "配れない")

      described_class.perform_now(comment)

      expect(enqueued_comments).to eq([ comment ])
      expect(following.reload.state).to eq(:waiting)
    end

    it "書いている間、組の後ろの人は順番待ちのまま積まない" do
      allow(commenter).to receive(:call) do
        expect(enqueued_comments).to be_empty
        expect(following.reload.state).to eq(:waiting)
        "織田信長のひとこと"
      end

      described_class.perform_now(comment)
    end

    it "失敗（形式不正）でも次の人へ進む" do
      allow(commenter).to receive(:call).and_raise(Comments::Commenter::MalformedResponse, "応答の形式が不正")

      described_class.perform_now(comment)

      expect(enqueued_comments).to eq([ following ])
    end

    it "待てば通る失敗で再試行を待つ間は次へ進まず、再試行を使い切ったら進む" do
      allow(commenter).to receive(:call).and_raise(Comments::Commenter::TransientError, "API エラー (HTTP 503)")

      described_class.perform_now(comment)
      expect(enqueued_comments).to eq([ comment ])
      expect(following.reload.state).to eq(:waiting)

      clear_enqueued_jobs
      perform_enqueued_jobs(only: ->(job) { job.arguments.first == comment }) { described_class.perform_later(comment) }
      expect(comment.reload.state).to eq(:failed)
      expect(enqueued_comments).to eq([ following ])
    end

    it "今日の上限で捨てても次の人へ進む（その人も上限の表示になる）" do
      allow(commenter).to receive(:call).and_raise(Claude::Budget::Exhausted, "Claude daily call limit reached (200/200)")

      described_class.perform_now(comment)

      expect(enqueued_comments).to eq([ following ])
    end

    it "想定外の例外でも次の人へ進んでから上げ直す" do
      allow(commenter).to receive(:call).and_raise(KeyError, "key not found")

      expect { described_class.perform_now(comment) }.to raise_error(KeyError)
      expect(enqueued_comments).to eq([ following ])
    end

    it "次の人を積めなかったら、その人を失敗にしてさらに次の人を積む" do
      allow(commenter).to receive(:call).and_return("織田信長のひとこと")
      allow(described_class).to receive(:perform_later).and_wrap_original do |original, row|
        row == following ? false : original.call(row)
      end

      described_class.perform_now(comment)

      expect(following.reload).to have_attributes(state: :failed, error: "Job を積めなかった")
      expect(enqueued_comments).to eq([ last ])
    end
  end

  it "TransientError は待ってやり直し、尽きたら失敗として記録する" do
    allow(commenter).to receive(:call).and_raise(Comments::Commenter::TransientError, "API エラー (HTTP 503)")

    described_class.perform_now(comment)
    expect(described_class).to have_been_enqueued.with(comment)
    expect(comment.reload.state).to eq(:writing)

    perform_enqueued_jobs { described_class.perform_later(comment) }
    expect(commenter).to have_received(:call).at_least(3).times
    expect(comment.reload).to have_attributes(state: :failed, error: "API エラー (HTTP 503)")
  end

  it "想定外の例外（鍵の欠け・DB の混雑など）も失敗として記録してから上げ直し、書いている途中のまま残さない" do
    allow(commenter).to receive(:call).and_raise(KeyError, "key not found: \"XAI_API_KEY\"")

    expect { described_class.perform_now(comment) }.to raise_error(KeyError)
    expect(comment.reload).to have_attributes(state: :failed, error: "予期しない失敗 (KeyError)")
  end

  it "予算切れは捨て、その人の行は上限の表示にして送る（翌日に頼み直せるよう行は残す）" do
    allow(commenter).to receive(:call).and_raise(Claude::Budget::Exhausted, "Claude daily call limit reached (200/200)")
    allow(Claude::Budget).to receive(:new).and_return(instance_double(Claude::Budget, exhausted?: true))

    expect { described_class.perform_now(comment) }.to have_broadcasted_to(stream).with(a_string_including("今日はもう口を出せません"))
    expect(enqueued_jobs).to be_empty
    expect(comment.reload.state).to eq(:failed)
  end

  it "失敗の記録も、先に別の実行が書き上げていれば残さない" do
    allow(commenter).to receive(:call) do
      PersonaComment.find(comment.id).update!(body: "先の実行")
      raise Comments::Commenter::MalformedResponse, "応答の形式が不正"
    end

    described_class.perform_now(comment)

    expect(comment.reload).to have_attributes(body: "先の実行", failed_at: nil)
  end

  it "同じ行の Job は 1 本ずつ走らせ、重なった分は捨てずに待たせる（concurrency key は行の id）" do
    job = described_class.new(comment)
    expect(job).to be_concurrency_limited
    expect(job.concurrency_key).to end_with("/#{comment.id}")
    expect(described_class.concurrency_on_conflict).to eq(:block)
  end

  it "行が消えていたら（記事ごと消えたなど）捨てる" do
    comment
    article.destroy!

    expect { perform_enqueued_jobs { described_class.perform_later(comment) } }.not_to raise_error
    expect(enqueued_jobs).to be_empty
  end
end
