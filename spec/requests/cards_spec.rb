RSpec.describe "Cards", type: :request do
  let(:names) { Dopamine.rarity_names }
  let(:rare) { Dopamine.rarity(names.second) }

  def page
    Capybara.string(response.body)
  end

  def helper
    Object.new.extend(RadarChartHelper)
  end

  def card(tier:, judged_as: nil, **attrs)
    create(:reading, :completed, tier: tier, article: create(:article, **attrs)).tap do |reading|
      create(:article_judgment, article: reading.article, **scores_for(judged_as)) if judged_as
    end
  end

  it "未ログインならログイン画面へ" do
    get card_path(card(tier: names.first))
    expect(response).to redirect_to(new_session_path)
  end

  context "ログイン済み" do
    before { sign_in_as(create(:user)) }

    it "上の段に「図鑑へ戻る」と「記事を読む」、カードの表に段の帯・合計点・見出し・フィード名、裏に 6 軸のレーダーと 3 行要約、下に読了日が出る" do
      reading = card(tier: rare[:name], judged_as: rare[:name], title: "裏を見る記事", url: "https://example.com/back",
                     summary: "・一行目の主張\n・二行目の根拠\n\n・三行目の得るもの\n")

      get card_path(reading)

      expect(response).to have_http_status(:ok)
      header = page.find("header")
      expect(header).to have_link("図鑑へ戻る", href: collection_path(anchor: "card_reading_#{reading.id}")), "見ていたカードの位置へ戻す"
      link = header.find_link("記事を読む", href: "https://example.com/back")
      expect(link[:target]).to eq("_blank")
      expect(link[:rel]).to include("noopener")
      expect(page).to have_no_link("記事を開く")

      foil = page.find("[data-foil-card]")
      expect(foil[:"data-tier"]).to eq(rare[:name])
      expect(foil[:"data-foil"]).to eq("rare")
      expect(foil).to have_no_css("a"), "カードの面はリンクにしない（記事は上のボタンで開き、面を押すと裏返る）"
      expect(foil[:"data-controller"]).to eq("card-flip")
      expect(foil).to have_css("button[aria-label='カードを裏返す'][aria-pressed='false']")
      front = foil.find("[data-card-front]")
      back = foil.find("[data-card-back]")
      expect(front[:inert]).to be_nil
      expect(back[:inert]).not_to be_nil, "裏は返すまで読み上げとフォーカスから外す"
      expect(front.find("[data-rarity-band]")).to have_text("レコメンド度 中", normalize_ws: true)
      expect(front.find("[data-card-score]")).to have_text("6 項目で #{rare[:min_total]} / #{ArticleJudgment.max_total}", normalize_ws: true)
      expect(front).to have_css("h1", text: "裏を見る記事")
      expect(front).to have_text(reading.article.feed.title)
      expect(page).to have_text("10月6日（火）に読了")
      expect(page).to have_no_text("レコメンド度 中のカード", normalize_ws: true), "段と点はカードの帯と札が見せる"

      points = reading.article.judgment.points
      label = ArticleJudgment::AXES.map { |axis| "#{I18n.t(axis, scope: "judgment.axes", locale: :ja)} #{points[axis]}" }.join("、")
      expect(page).to have_css("svg[role='img']", count: 1)
      chart = back.find("svg[role='img'][aria-label='#{label}']")
      expect(chart.all("[data-radar-grid]").size).to eq(ArticleJudgment::LEVELS)
      expect(points.values.uniq.size).to be > 1, "軸ごとに違う点でないと、図と点の対応を確かめられない"
      expect(chart.find("polygon[data-radar-area]")[:points]).to eq(helper.radar_polygon(points.values)), "塗りは軸の順どおりの点"
      expect(chart.find("polygon[data-radar-area]")[:class]).to include("foil-radar-area"), "裏のレーダーは段の箔の色で塗る"
      expect(chart.all("circle").map { |dot| [ dot[:cx].to_f, dot[:cy].to_f ] }).to eq(helper.radar_vertices(points.values))
      expect(chart.all("text").map { |text| text.text(normalize_ws: true) }).to eq(points.map { |axis, point| "#{I18n.t(axis, scope: "judgment.axes", locale: :ja)} #{point}" })
      expect(back).to have_css("figcaption", text: "6 項目で #{rare[:min_total]} / #{ArticleJudgment.max_total}")
      expect(back.find("h2")).to have_text("3行要約")
      expect(back.all("li").map(&:text)).to eq(%w[一行目の主張 二行目の根拠 三行目の得るもの]), "行頭の「・」と空行は外す"
      expect(page.find("nav").find_link("図鑑")["aria-current"]).to eq("page")
    end

    it "OGP 画像のある記事は画像を背景に敷き、無い記事はフィードの色地になる" do
      get card_path(card(tier: rare[:name], image_url: "https://example.com/og.png"))
      image = page.find("[data-foil-card] img")
      expect(image[:src]).to eq("https://example.com/og.png")
      expect(image[:referrerpolicy]).to eq("no-referrer")

      plain = card(tier: rare[:name], image_url: nil)
      get card_path(plain)
      foil = page.find("[data-foil-card]")
      expect(foil).to have_no_css("img")
      expect(foil.find("[data-card-front]")[:class].split).to include(Object.new.extend(CollectionHelper).feed_tone(plain.article.feed)), "地の色が無いと白い文字が灰の地に乗って読めない"
    end

    it "一番下の段のカードにも段の帯を出す" do
      get card_path(card(tier: names.first, judged_as: names.first))

      expect(page.find("[data-foil-card] [data-rarity-band]")).to have_text("弱")
      expect(page.find("[data-foil-card]")[:"data-foil"]).to eq("base")
      expect(page).to have_css("[data-card-score]")
    end

    it "判定できなかった記事のカードは、点の札と図を出さずに理由を出す。判定中のカードは帯が「計算中」で、届くのを待つと出す" do
      get card_path(card(tier: names.first))
      expect(page.find("[data-rarity-band]")).to have_text("弱")
      expect(page).to have_no_css("[data-card-score]")
      expect(page).to have_no_css("svg[role='img']")
      expect(page.find("[data-card-back]")).to have_text("この記事はレコメンド度を計算できなかったので、点はありません。")

      get card_path(card(tier: nil))
      expect(page.find("[data-foil-card]")[:"data-foil"]).to eq("pending")
      expect(page.find("[data-rarity-band]")).to have_text("計算中")
      expect(page).to have_no_css("[data-card-score]")
      expect(page).to have_no_css("svg[role='img']")
      expect(page.find("[data-card-back]")).to have_text("計算が終わると、6 項目の点がここに出ます。")
    end

    it "枠と判定の段が食い違うカードは点の札を出さず（「24 / 30 弱」を見せない）、図に付け直した時の段を添える" do
      get card_path(card(tier: names.first, judged_as: rare[:name]))

      expect(page.find("[data-rarity-band]")).to have_text("弱")
      expect(page).to have_no_css("[data-card-score]")
      expect(page).to have_no_text("計算できず")
      expect(page.find("[data-card-back]")).to have_css("figcaption", text: "6 項目で #{rare[:min_total]} / #{ArticleJudgment.max_total} ・ 付け直すとレコメンド度 中")
    end

    it "前の物差しで判定したカードは、段の帯を残し、点の札と図の代わりに前の物差しで決まった旨を出す（計算できなかったとは言わない）" do
      reading = card(tier: rare[:name])
      create(:article_judgment, :outdated, article: reading.article)

      get card_path(reading)

      expect(page.find("[data-rarity-band]")).to have_text("中")
      expect(page).to have_no_css("[data-card-score], svg[role='img']")
      expect(page.find("[data-card-back]")).to have_text("前の物差しで決まったカードなので、6 項目の点はありません。")
      expect(page).to have_no_text("計算できなかった")
    end

    it "要約が無い（まだ・失敗した）記事のカードの裏には、要約の箱を出さない" do
      get card_path(card(tier: rare[:name], judged_as: rare[:name], summary: nil))

      expect(page.find("[data-card-back]")).to have_css("svg[role='img']")
      expect(page.find("[data-card-back]")).to have_no_text("3行要約")
    end

    it "完読していない行（カードになっていない）は 404" do
      get card_path(create(:reading))
      expect(response).to have_http_status(:not_found)
    end

    it "付いたタグを読了の日の下に並べ、押すとそのタグで絞った図鑑へ。タグが無ければ並びごと出さない" do
      reading = card(tier: names.first)
      reading.article.tag_with!([ "Hotwire", "Ruby on Rails" ])

      get card_path(reading)

      list = page.find("ul[aria-label='タグ']")
      expect(list.all("a").map { |a| a.text.squish }).to contain_exactly("Hotwire", "Ruby on Rails")
      expect(list.find_link("Hotwire")[:href]).to eq(collection_path(tag: Tag.find_by!(name: "Hotwire").id))

      get card_path(card(tier: names.first))
      expect(page).to have_no_css("ul[aria-label='タグ']")
    end

    it "タグ名は HTML として描かない" do
      reading = card(tier: names.first)
      reading.article.tag_with!([ "<img src=x onerror=alert(1)>" ])

      get card_path(reading)

      expect(response.body).not_to include("<img src=x")
      expect(page.find("ul[aria-label='タグ']")).to have_link("<img src=x onerror=alert(1)>")
    end

    it "タグで絞った図鑑から開いたカードは、「図鑑へ戻る」が同じタグの図鑑のそのカードの位置へ戻る。知らないタグなら絞らない" do
      reading = card(tier: names.first)
      tag = Tag.named("Go")

      get card_path(reading, tag: tag.id)
      expect(page.find_link("図鑑へ戻る")[:href]).to eq(collection_path(tag: tag.id, anchor: "card_reading_#{reading.id}"))

      get card_path(reading, tag: "x")
      expect(page.find_link("図鑑へ戻る")[:href]).to eq(collection_path(anchor: "card_reading_#{reading.id}"))
    end
  end
end
