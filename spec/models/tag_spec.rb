RSpec.describe Tag do
  describe ".named" do
    it "大文字・小文字と全角・半角、前後の空白の違いは同じタグとして引く" do
      tag = described_class.named("Hotwire")

      expect(described_class.named(" ｈｏｔｗｉｒｅ ")).to eq(tag)
      expect(described_class.named("HOTWIRE")).to eq(tag)
      expect(described_class.count).to eq(1)
    end

    it "既定のタグは、どう書かれても既定の表記で作る" do
      expect(described_class.named("ruby on rails").name).to eq("Ruby on Rails")
    end

    it "既定に無い名前は、空白を詰めてそのまま新しく作る" do
      expect(described_class.named(" Elixir  Phoenix ").name).to eq("Elixir Phoenix")
    end

    it "空の名前は作らない" do
      expect(described_class.named("  ")).to be_nil
      expect(described_class.count).to eq(0)
    end
  end

  describe "#category" do
    it "既定のタグは分野を返し、新しく作ったタグは nil" do
      expect(described_class.named("SQLite").category).to eq("データベース")
      expect(described_class.named("Elixir").category).to be_nil
    end
  end

  it "既定のタグは 10 分野に 5 個ずつで、名前は重ならない" do
    expect(described_class::PRESETS.size).to eq(10)
    expect(described_class::PRESETS.values).to all(have_attributes(size: 5))
    expect(described_class.preset_names.map { |name| described_class.key_for(name) }.uniq.size).to eq(50)
  end

  it "記事を消すと、その記事に付いたタグの結び付きも消え、タグは残る" do
    article = create(:article, :read)
    article.tag_with!(%w[Ruby])

    article.feed.destroy!

    expect(ArticleTag.count).to eq(0)
    expect(described_class.pluck(:name)).to eq(%w[Ruby])
  end
end
