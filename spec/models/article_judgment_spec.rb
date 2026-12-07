RSpec.describe ArticleJudgment do
  it "0 始まりの小数の段を、四捨五入して 1〜5 の点に直す" do
    judgment = build(:article_judgment, closeness: 3.5, novelty: 3.49, primary_source: 0.0, usable_now: 4.0, timeliness: 2.5, spread: 0.4)

    expect(judgment.points).to eq("closeness" => 5, "novelty" => 4, "primary_source" => 1, "usable_now" => 5, "timeliness" => 4, "spread" => 1)
  end

  it "合計は見せる 6 つの点の和（小数の和を丸めない。レーダーの数を足すと合計になる）" do
    judgment = build(:article_judgment, **ArticleJudgment::AXES.index_with { 2.5 })

    expect(judgment.total).to eq(24)
  end

  it "満点は軸の数と段の数の積（6 軸すべて最高の点の合計）" do
    best = ArticleJudgment::AXES.index_with { ArticleJudgment::LEVELS - 1.0 }

    expect(ArticleJudgment.max_total).to eq(build(:article_judgment, **best).total)
  end

  it "tier は合計点が入る段の名前。失敗の行は一番下の段" do
    Dopamine.rarity_names.each do |name|
      expect(build(:article_judgment, **scores_for(name)).tier).to eq(name)
    end
    expect(build(:article_judgment, :failed).tier).to eq(Dopamine.base_rarity[:name])
  end

  it "失敗の行には点も合計も無い" do
    judgment = build(:article_judgment, :failed)

    expect(judgment).not_to be_judged
    expect(judgment.points).to be_nil
    expect(judgment.total).to be_nil
  end

  it "6 軸は 関心の近さ・新しい知見・一次情報か・今すぐ使えるか・今読む理由・広がり の順（レーダーの真上から時計回り。長い名前を上下に置く）" do
    expect(ArticleJudgment::AXES.map { |axis| I18n.t(axis, scope: "judgment.axes", locale: :ja) }).to eq(%w[関心の近さ 新しい知見 一次情報か 今すぐ使えるか 今読む理由 広がり])
  end

  describe "前の物差し（旧 6 軸）で判定した行" do
    let(:outdated) { create(:article_judgment, :outdated) }

    it "判定済みに数えず、点も合計も無く、段は一番下。旧い列の値は消さずに残す" do
      expect(outdated).not_to be_judged
      expect(outdated).to be_outdated
      expect(outdated.points).to be_nil
      expect(outdated.tier).to eq(Dopamine.base_rarity[:name])
      expect(outdated.reload.originality).to eq(3.2)
    end

    it "judged には入らず outdated に入る。新しい物差しの行と失敗の行は outdated に入らない" do
      judged = create(:article_judgment)
      failed = create(:article_judgment, :failed)

      expect(described_class.judged).to contain_exactly(judged)
      expect(described_class.outdated).to contain_exactly(outdated)
      expect(failed).not_to be_outdated
    end

    it "判定し直しに失敗した行は outdated に入れない（backfill が毎回同じ失敗から拾い直して進まなくなる）" do
      outdated.update!(failed_at: Time.current, error: "本文が空")

      expect(described_class.outdated).to be_empty
      expect(outdated).to be_outdated
    end
  end

  it "段の範囲（0〜4）を外れた値は保存しない" do
    expect(build(:article_judgment, novelty: 4.2)).not_to be_valid
    expect(build(:article_judgment, novelty: -0.1)).not_to be_valid
  end

  it "記事 1 本に 1 行だけ（DB の一意制約）" do
    article = create(:article)
    create(:article_judgment, article: article)

    expect { create(:article_judgment, article: article) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "記事を消すと判定も消える" do
    judgment = create(:article_judgment)

    expect { judgment.article.destroy! }.to change(described_class, :count).by(-1)
  end

  it "モデルを通さずに記事を消しても判定が消える（判定を知らない版へ戻しても、記事とフィードを消せる）" do
    judgment = create(:article_judgment)

    expect { Article.where(id: judgment.article_id).delete_all }.to change(described_class, :count).by(-1)
  end

  describe "Article.awaiting_judgment" do
    it "読むと決めた・本文取得を試し終えた・まだ判定の行が無い記事だけ" do
      target = create(:article, :awaiting_summary, :opened)
      create(:article, :awaiting_summary)
      create(:article, :opened, content_fetched_at: nil)
      create(:article_judgment, article: create(:article, :awaiting_summary, :opened))
      create(:article_judgment, :failed, article: create(:article, :awaiting_summary, :opened))

      expect(Article.awaiting_judgment).to contain_exactly(target)
    end

    it "前の物差しで判定した記事は含めない（開き直しただけで自動では判定し直さない）" do
      create(:article_judgment, :outdated, article: create(:article, :awaiting_summary, :opened))

      expect(Article.awaiting_judgment).to be_empty
    end
  end

  describe "Article.rejudgeable" do
    it "読むと決めて本文取得を試し終え、前の物差しで判定した記事だけ" do
      target = create(:article, :awaiting_summary, :opened)
      create(:article_judgment, :outdated, article: target)
      create(:article_judgment, article: create(:article, :awaiting_summary, :opened))
      create(:article_judgment, :outdated, article: create(:article, :opened, content_fetched_at: nil))
      create(:article, :awaiting_summary, :opened)

      expect(Article.rejudgeable).to contain_exactly(target)
    end
  end
end
