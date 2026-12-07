RSpec.describe CollectionHelper do
  let(:names) { Dopamine.rarity_names }

  describe "#foil_tone" do
    it "段の並びで箔の色を決める。一番下は base、頂点は top、間の段は下から rare・s-rare" do
      expect(names.map { |name| helper.foil_tone(name) }).to eq(%w[base rare s-rare top])
    end

    it "判定中は pending、古い版が書いた yml に無い名前は一番下と同じ" do
      expect(helper.foil_tone(nil)).to eq("pending")
      expect(helper.foil_tone("common")).to eq("base")
    end
  end

  describe "#foil_score" do
    def reading(tier:, judged_as: nil)
      create(:reading, :completed, tier: tier).tap do |reading|
        create(:article_judgment, article: reading.article, **scores_for(judged_as)) if judged_as
      end
    end

    it "枠と判定の段が同じなら合計点" do
      expect(helper.foil_score(reading(tier: names.second, judged_as: names.second))).to eq(Dopamine.rarity(names.second)[:min_total])
    end

    it "判定中・判定できず・枠と判定の段が食い違うカードには点を出さない" do
      failed = reading(tier: names.first)
      create(:article_judgment, :failed, article: failed.article)

      expect(helper.foil_score(reading(tier: nil, judged_as: names.second))).to be_nil
      expect(helper.foil_score(reading(tier: names.first))).to be_nil
      expect(helper.foil_score(failed)).to be_nil
      expect(helper.foil_score(reading(tier: names.first, judged_as: names.second))).to be_nil
    end
  end

  describe "#rarity_breakdown" do
    it "レコメンド度の段ごとの枚数を下から並べ、計算中はあるときだけ足す" do
      expect(helper.rarity_breakdown({ names.first => 3, names.last => 1 })).to eq("レコメンド度 弱 3 ・ 中 0 ・ 強 0 ・ 最強 1")
      expect(helper.rarity_breakdown({ nil => 1 })).to eq("レコメンド度 弱 0 ・ 中 0 ・ 強 0 ・ 最強 0 ・ 計算中 1")
    end
  end

  describe "#card_summary_lines" do
    it "要約の各行から行頭の「・」と前後の空白を外し、空行を捨てる" do
      article = build(:article, summary: "・一行目\n ・ 二行目 \n\n三行目\n")

      expect(helper.card_summary_lines(article)).to eq(%w[一行目 二行目 三行目])
    end

    it "要約が無ければ空" do
      expect(helper.card_summary_lines(build(:article, summary: nil))).to eq([])
    end
  end
end
