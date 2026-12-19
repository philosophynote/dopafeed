require "rake"

RSpec.describe "tags の rake" do
  include_context "タグ付けが設定済み"

  before(:all) { Rails.application.load_tasks if Rake::Task.tasks.none? { |t| t.name == "tags:backfill" } }

  after { backfill.reenable }

  let(:backfill) { Rake::Task["tags:backfill"] }

  def completed_article(title, completed_at)
    create(:article, title: title).tap do |article|
      create(:reading, :completed, article: article, opened_at: completed_at - 5.minutes)
    end
  end

  it "完読してタグの無い記事を、完読の新しい順に指定の本数だけ Job に積み（重なり止めを通す）、積んだ本数を出す。直には呼ばない" do
    old = completed_article("古い完読", Time.zone.local(2026, 10, 1, 9))
    newer = completed_article("新しい完読", Time.zone.local(2026, 10, 3, 9))
    completed_article("付いた完読", Time.zone.local(2026, 10, 4, 9)).tag_with!(%w[Ruby])
    allow(Claude::Tagger).to receive(:new)

    expect { backfill.invoke("1") }.to have_enqueued_job(Claude::TagArticleJob).exactly(:once).with(newer)
      .and output(/積んだ 1 本/).to_stdout

    expect(Claude::Tagger).not_to have_received(:new)
    expect(old.tags).to be_empty
  end

  it "本数が無い・0 以下なら積まずに止まる" do
    expect { backfill.invoke }.to raise_error(SystemExit).and output(/本数を 1 以上の整数で/).to_stderr
    backfill.reenable
    expect { backfill.invoke("0") }.to raise_error(SystemExit).and output(/本数を 1 以上の整数で/).to_stderr
  end

  it "API キーが無ければ止まる" do
    with_env("ANTHROPIC_API_KEY" => nil) do
      expect { backfill.invoke("1") }.to raise_error(SystemExit).and output(/ANTHROPIC_API_KEY/).to_stderr
    end
  end

  it "yml の tags が無ければ止まる" do
    allow(Dopamine).to receive(:settings).and_return(Dopamine.settings.except(:tags))

    expect { backfill.invoke("1") }.to raise_error(SystemExit).and output(/tags\.max_per_card/).to_stderr
  end
end
