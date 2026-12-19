RSpec.describe Claude::TagArticleJob, type: :job do
  include_context "タグ付けが設定済み"

  let(:article) { create(:article, :read) }
  let(:tagger) { instance_double(Claude::Tagger, call: [ "Hotwire", "Ruby on Rails" ]) }

  before { allow(Claude::Tagger).to receive(:new).with(article).and_return(tagger) }

  it "claude キューに積まれる" do
    expect(described_class.new(article).queue_name).to eq("claude")
  end

  describe ".enqueue_if_awaiting" do
    it "完読してタグの無い記事だけ積む" do
      expect { described_class.enqueue_if_awaiting(article) }.to have_enqueued_job(described_class).with(article)

      opened = create(:article, :opened)
      expect { described_class.enqueue_if_awaiting(opened) }.not_to have_enqueued_job(described_class)
    end

    it "yml に tags が無い・API キーが無い箱では積まない" do
      with_env("ANTHROPIC_API_KEY" => nil) do
        expect { described_class.enqueue_if_awaiting(article) }.not_to have_enqueued_job(described_class)
      end

      allow(Dopamine).to receive(:settings).and_return(Dopamine.settings.except(:tags))
      expect { described_class.enqueue_if_awaiting(article) }.not_to have_enqueued_job(described_class)
    end
  end

  it "AI が選んだタグを記事に付ける" do
    described_class.perform_now(article)

    expect(article.tags.pluck(:name)).to contain_exactly("Hotwire", "Ruby on Rails")
  end

  it "レコメンド度の判定をオフにしていても付ける（タグは採点ではない）" do
    AppSetting.write!(judgments_enabled: false)

    described_class.perform_now(article)

    expect(article.tags.pluck(:name)).to contain_exactly("Hotwire", "Ruby on Rails")
  end

  it "積まれた後に yml から tags が消えていたら呼ばない" do
    allow(Dopamine).to receive(:settings).and_return(Dopamine.settings.except(:tags))

    described_class.perform_now(article)

    expect(Claude::Tagger).not_to have_received(:new)
  end

  it "タグの付いた記事は呼ばない（重複した Job で二度払いしない）" do
    article.tag_with!(%w[Ruby])

    described_class.perform_now(article)

    expect(Claude::Tagger).not_to have_received(:new)
  end

  it "形式不正などの失敗はタグを付けずに終え、ログに理由を残す" do
    allow(tagger).to receive(:call).and_raise(Claude::Tagger::MalformedResponse, "応答の形式が不正")
    allow(Rails.logger).to receive(:warn)

    described_class.perform_now(article)

    expect(article.tags).to be_empty
    expect(Rails.logger).to have_received(:warn).with(/応答の形式が不正/)
  end

  it "一時的な失敗は再試行に回す" do
    allow(tagger).to receive(:call).and_raise(Claude::Tagger::TransientError, "API エラー (HTTP 429)")

    expect { described_class.perform_now(article) }.to have_enqueued_job(described_class).with(article)
  end
end
