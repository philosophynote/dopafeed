RSpec.describe Article do
  describe ".awaiting_tags" do
    it "完読してタグの無い記事だけを返す" do
      waiting = create(:article, :read)
      tagged = create(:article, :read).tap { |article| article.tag_with!(%w[Ruby]) }
      opened = create(:article, :opened)
      unread = create(:article)

      expect(described_class.awaiting_tags).to contain_exactly(waiting)
      expect(described_class.awaiting_tags).not_to include(tagged, opened, unread)
    end
  end

  describe "#tag_with!" do
    let(:article) { create(:article, :read) }

    it "名前ごとにタグを結び付け、同じタグに当たる名前は 1 つにまとめる" do
      article.tag_with!([ "Ruby", "ruby", "Ruby on Rails", "" ])

      expect(article.tags.pluck(:name)).to contain_exactly("Ruby", "Ruby on Rails")
    end

    it "既にタグがあれば付け足さない（重なった実行で増やさない）" do
      article.tag_with!(%w[Ruby])

      article.tag_with!(%w[Go])

      expect(article.reload.tags.pluck(:name)).to eq(%w[Ruby])
    end
  end
end
