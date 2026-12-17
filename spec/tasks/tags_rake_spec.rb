require "rake"

RSpec.describe "tags の rake" do
  include_context "タグ付けが設定済み"

  before(:all) { Rails.application.load_tasks if Rake::Task.tasks.none? { |t| t.name == "tags:backfill" } }

  after { backfill.reenable }

  let(:backfill) { Rake::Task["tags:backfill"] }
  let(:tagger) { instance_double(Claude::Tagger) }

  def completed_article(title, completed_at)
    create(:article, title: title).tap do |article|
      create(:reading, :completed, article: article, opened_at: completed_at - 5.minutes)
    end
  end

  it "完読してタグの無い記事を、完読の新しい順に指定の本数だけ付け、付けたタグを 1 行ずつ出す" do
    old = completed_article("古い完読", Time.zone.local(2026, 10, 1, 9))
    newer = completed_article("新しい完読", Time.zone.local(2026, 10, 3, 9))
    allow(Claude::Tagger).to receive(:new).with(newer).and_return(tagger)
    allow(tagger).to receive(:call).and_return(%w[Ruby Go])

    expect { backfill.invoke("1") }.to output(/Ruby、Go 新しい完読/).to_stdout

    expect(newer.tags.pluck(:name)).to contain_exactly("Ruby", "Go")
    expect(old.tags).to be_empty
  end

  it "失敗は理由を出して次へ進み、予算切れは中止する" do
    first = completed_article("一本目", Time.zone.local(2026, 10, 3, 9))
    second = completed_article("二本目", Time.zone.local(2026, 10, 2, 9))
    allow(Claude::Tagger).to receive(:new).and_return(tagger)
    allow(tagger).to receive(:call).and_raise(Claude::Tagger::MalformedResponse, "応答の形式が不正")

    expect { backfill.invoke("2") }.to output(/失敗 応答の形式が不正 一本目\n失敗 応答の形式が不正 二本目/).to_stdout
    backfill.reenable

    allow(tagger).to receive(:call).and_raise(Claude::Budget::Exhausted, "Claude daily call limit reached")
    expect { backfill.invoke("2") }.to raise_error(SystemExit).and output(/中止 Claude daily call limit reached/).to_stderr
    expect([ first, second ].flat_map(&:tags)).to be_empty
  end

  it "本数が無い・0 以下なら呼ばずに止まる" do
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
