RSpec.describe ReadingsHelper do
  let(:names) { Dopamine.rarity_names }

  describe "#judgment_note" do
    def reading(tier:, judged_as: nil)
      create(:reading, tier: tier).tap do |reading|
        create(:article_judgment, article: reading.article, **scores_for(judged_as)) if judged_as
      end
    end

    it "計算中なら「計算中」。届いた判定は点を添えない（帯に合計点を出すと記事を採点して見せることになる）" do
      expect(helper.judgment_note(reading(tier: nil))).to eq("計算中")
      expect(helper.judgment_note(reading(tier: names.second, judged_as: names.second))).to be_nil
      expect(helper.judgment_note(reading(tier: names.first, judged_as: names.second))).to be_nil
    end

    it "前の物差しで判定した記事が一番下の段に決まった行は「計算できず」と言わない（計算はした）" do
      reading = reading(tier: names.first)
      create(:article_judgment, :outdated, article: reading.article)

      expect(helper.judgment_note(reading)).to be_nil
    end

    it "判定の無い・失敗した記事が一番下の段に決まった行は「計算できず」" do
      failed = reading(tier: names.first)
      create(:article_judgment, :failed, article: failed.article)

      expect(helper.judgment_note(reading(tier: names.first))).to eq("計算できず")
      expect(helper.judgment_note(failed)).to eq("計算できず")
    end
  end

  it "段の表示名は下から 弱・中・強・最強" do
    expect(names.map { |name| helper.rarity_label(name) }).to eq(%w[弱 中 強 最強])
  end

  it "カードの名前はレコメンド度の段を添え、計算中は段を付けない" do
    expect(helper.card_name(names.last)).to eq("レコメンド度 最強のカード")
    expect(helper.card_name(nil)).to eq("カード")
  end

  it "頂点の段の見せ場は「レコメンド度 最強！」（特大の文字で 390 幅の欄に 1 行で収まる長さ）" do
    expect(helper.highlight_label(:jackpot, nil)).to eq("レコメンド度 最強！")
  end

  describe "#radar_caption" do
    def reading(tier:, judged_as:)
      create(:reading, :completed, tier: tier).tap { |reading| create(:article_judgment, article: reading.article, **scores_for(judged_as)) }
    end

    it "6 項目の合計を満点と並べ、枠と判定の段が食い違えば付け直した時のレコメンド度を添える" do
      total = Dopamine.rarity(names.second)[:min_total]

      expect(helper.radar_caption(reading(tier: names.second, judged_as: names.second))).to eq("6 項目で #{total} / #{ArticleJudgment.max_total}")
      expect(helper.radar_caption(reading(tier: names.first, judged_as: names.second))).to eq("6 項目で #{total} / #{ArticleJudgment.max_total} ・ 付け直すとレコメンド度 中")
    end
  end

  it "yml に無い名前の枠は、一番下の段の色で描く（落ちない）" do
    helper.extend(CollectionHelper)

    expect(helper.rarity_tone("common", base: "bg-gray-200")).to eq("bg-gray-200")
    expect(helper.rarity_frame("common")).to eq(helper.rarity_frame(names.first))
    expect(helper.rarity_cue("common")).to be_nil
  end
end
