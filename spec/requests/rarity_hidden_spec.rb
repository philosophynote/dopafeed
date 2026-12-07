RSpec.describe "判定をオフにしている間の段", type: :request do
  include ActionView::RecordIdentifier

  let(:common) { Dopamine.base_rarity[:name] }
  let(:jackpot) { Dopamine.top_rarity[:name] }
  let(:rare) { Dopamine.rarity_names.second }
  let(:threshold) { Dopamine.settings.dig(:read, :complete_after_seconds) }
  let(:reset_hour) { Dopamine.settings.dig(:daily_goal, :reset_hour) }
  let(:noon) { Time.zone.local(2026, 11, 18, reset_hour) + 8.hours }
  let(:rarity_words) { Dopamine.rarity_names.map { |name| ApplicationController.helpers.rarity_label(name) } + [ "レコメンド度", "計算中", "計算できず" ] }

  def page
    Capybara.string(response.body.gsub(%r{</?template>}, ""))
  end

  def judged(reading)
    create(:article_judgment, article: reading.article, **scores_for(reading.tier))
    reading
  end

  def expect_no_rarity_words(node)
    rarity_words.each { |word| expect(node).to have_no_text(word) }
  end

  before do
    sign_in_as(create(:user))
    AppSetting.write!(judgments_enabled: false)
  end

  it "Main で広げた欄に段の帯を出さず、要約と「記事に遷移」は出す" do
    article = create(:article, summary: "・一\n・二\n・三")

    travel_to(noon) do
      post article_reading_path(article), params: { expand: 1 }, headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }
    end

    box = page.find("turbo-stream[action='replace'][target='#{dom_id(article, :detail)}']")
    expect(box).to have_css("##{dom_id(article.reading, :rarity)}")
    expect(box).to have_no_css("[data-tier], [data-state='pending'], turbo-cable-stream-source", visible: :all)
    expect_no_rarity_words(box)
    expect(box).to have_css("section[aria-label='要約']", text: "・一")
    expect(box).to have_link("記事に遷移")
  end

  it "判定中のまま切った行の帯を取り直しても、判定中を出さない（frame は空で返す）" do
    reading = create(:reading, :pending)

    get tier_reading_path(reading)

    frame = page.find("turbo-frame#rarity_band_reading_#{reading.id}")
    expect(frame).to have_no_css("[data-tier], [data-state]")
    expect_no_rarity_words(frame)
  end

  it "完読済みで頂点の段に決まった行の帯を取り直しても、段・コイン・効果音・区切りへの差し替えを運ばない" do
    gold = judged(create(:reading, :completed, :jackpot))

    get tier_reading_path(gold)

    frame = page.find("turbo-frame#rarity_band_reading_#{gold.id}")
    expect(frame).to have_no_css("[data-tier], .coins, [data-sfx-cue-value], turbo-stream", visible: :all)
    expect_no_rarity_words(frame)
  end

  it "宝箱の今日のカードは、頂点の段も含めて一番下の段の見た目で札を付けない" do
    goal = Dopamine.settings.dig(:daily_goal, :articles)
    (goal - 1).times { create(:reading, :completed, opened_at: noon - 1.hour) }
    create(:reading, :completed, :jackpot, opened_at: noon - 30.minutes)
    create(:daily_goal, :achieved, day: ReadingDay.of(noon))

    travel_to(noon) { get daily_goal_path }

    cards = page.find("ul.card-deck[aria-label='カードの一覧']")
    expect(cards).to have_css("li[data-tier='#{common}']", count: goal)
    expect(cards).to have_no_css("[data-rarity-label]")
    expect_no_rarity_words(cards)
  end

  it "頂点の段の記事を読み終えても、区切りは一番下の段の色で、段の名・点・レーダー・金の開封を出さない" do
    gold = judged(create(:reading, :jackpot, article: create(:article, published_at: noon - 1.hour), opened_at: noon))

    travel_to(noon + threshold) do
      post advance_reading_path(gold), headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }
    end

    section = page.find("section[aria-label='判定'][data-completed='true']")
    expect(section[:class]).to include("bg-orange-500")
    expect(section).to have_text("カードを手に入れた！")
    expect_no_rarity_words(section)
    expect(section).to have_no_text(/\d+ 点/)
    expect(page).to have_no_css("svg[role='img'], [data-radar], [role='dialog'], [data-rarity-label]")
  end

  it "図鑑は内訳を出さず、どのカードも同じ枠で札を付けない" do
    [ jackpot, rare, nil ].each_with_index do |tier, i|
      create(:reading, :completed, tier: tier, article: create(:article, title: "記事 #{i}"), opened_at: noon - (i + 1).hours)
    end

    travel_to(noon) { get collection_path }

    expect(page).to have_text("3 枚", normalize_ws: true)
    expect_no_rarity_words(page.find("[role='group'][aria-label='内訳']"))
    expect(page).to have_css("li[data-tier='#{common}'].border-gray-200", count: 3)
    expect(page).to have_no_css("[data-rarity-label], li.border-dashed")
    expect_no_rarity_words(page.find("main"))
  end

  it "拡大カードは表に段の帯と点の札を出さず、裏は 3 行要約だけ（レーダーと判定の文言を出さない）" do
    reading = judged(create(:reading, :completed, :jackpot, article: create(:article, summary: "・一行目\n・二行目\n・三行目")))

    get card_path(reading)

    foil = page.find("[data-foil-card]")
    expect(foil[:"data-foil"]).to eq("base")
    expect(foil[:"data-tier"]).to eq(common)
    expect(foil).to have_no_css("[data-rarity-band], [data-card-score], svg[role='img']")
    expect(foil.find("[data-card-back]").all("li").map(&:text)).to eq(%w[一行目 二行目 三行目])
    expect_no_rarity_words(foil)
    expect(foil).to have_no_text("点")
  end

  it "要約の無い記事の拡大カードは、裏が空にならないよう要約が無い旨を出す" do
    reading = create(:reading, :completed, :jackpot, article: create(:article, summary: nil))

    get card_path(reading)

    expect(page.find("[data-card-back]")).to have_text("この記事の 3 行要約はありません。")
  end

  it "週のレポートはカードの枚数だけを出し、段の内訳を出さない" do
    create(:reading, :jackpot, article: create(:article), opened_at: noon - 5.minutes, returned_at: noon, completed_at: noon)

    travel_to(noon) { get weekly_path }

    cards = page.find("[aria-label='カード']")
    expect(cards).to have_text("カード 1 枚", normalize_ws: true)
    expect_no_rarity_words(cards)
  end

  it "オンに戻せば、付いていた段がそのまま出る" do
    reading = create(:reading, :completed, :jackpot, article: create(:article))
    AppSetting.write!(judgments_enabled: true)

    get collection_path

    expect(page).to have_css("li[data-tier='#{jackpot}'] [data-rarity-label]", text: ApplicationController.helpers.rarity_label(jackpot))
    expect(reading.reload.tier).to eq(jackpot)
  end
end
