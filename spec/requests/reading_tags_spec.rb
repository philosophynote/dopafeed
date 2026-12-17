RSpec.describe "読み終えた記事のタグ付け", type: :request do
  include_context "タグ付けが設定済み"

  let(:threshold) { Dopamine.settings.dig(:read, :complete_after_seconds) }
  let(:noon) { Time.zone.local(2026, 10, 20, 12) }
  let(:article) { create(:article, published_at: noon) }
  let!(:reading) { create(:reading, article: article, opened_at: noon) }

  before { sign_in_as(create(:user)) }

  it "リーダーで完読したらタグ付けを積む" do
    expect { travel_to(noon + threshold) { post advance_reading_path(reading) } }
      .to have_enqueued_job(Claude::TagArticleJob).with(article)
  end

  it "一覧の広げた欄で完読してもタグ付けを積む" do
    expect { travel_to(noon + threshold) { post advance_reading_path(reading, from: "main") } }
      .to have_enqueued_job(Claude::TagArticleJob).with(article)
  end

  it "完読に届かずに読み終えたら積まない" do
    expect { travel_to(noon + threshold - 1) { post advance_reading_path(reading) } }
      .not_to have_enqueued_job(Claude::TagArticleJob)
  end

  it "二度目の読み終えたでは積み直さない" do
    travel_to(noon + threshold) { post advance_reading_path(reading) }

    expect { travel_to(noon + threshold * 2) { post advance_reading_path(reading) } }
      .not_to have_enqueued_job(Claude::TagArticleJob)
  end
end
