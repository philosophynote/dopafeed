RSpec.describe "レコメンド度のスイッチ", type: :system do
  def judgment_switch
    find("button[role='switch']", text: "レコメンド度")
  end

  it "設定画面のスイッチは初めはオンで、切ると再読込してもオフのまま残り、入れ直せる" do
    sign_in
    visit learning_path

    expect(judgment_switch["aria-checked"]).to eq("true")
    expect(judgment_switch.evaluate_script("this.getBoundingClientRect().height")).to be >= 44
    expect(judgment_switch.evaluate_script("this.getBoundingClientRect().right")).to be <= viewport_width
    screenshot!("on")

    judgment_switch.click
    expect(page).to have_css("button[role='switch'][aria-checked='false']", text: "レコメンド度")
    expect(AppSetting).not_to be_judgments_enabled

    visit learning_path
    expect(judgment_switch["aria-checked"]).to eq("false")
    screenshot!("off")

    judgment_switch.click
    expect(page).to have_css("button[role='switch'][aria-checked='true']", text: "レコメンド度")
    expect(AppSetting).to be_judgments_enabled
  end

  it "切っている間は、Main で広げた欄に段の帯が無く、要約がすぐ上に来る" do
    create(:article, title: "広げる記事", summary: "・一行目\n・二行目\n・三行目")
    AppSetting.write!(judgments_enabled: false)

    sign_in
    expand("広げる記事")

    row = find("li[id^='article_']", text: "広げる記事")
    expect(row).to have_no_css("[data-tier], [data-state='pending']")
    expect(row).to have_css("section[aria-label='要約']", text: "一行目")
    screenshot!("main_expanded")
  end

  it "切っている間は、図鑑のカードに札も色の枠も無く、拡大カードの裏は 3 行要約だけ" do
    gold = create(:reading, :completed, :jackpot, article: create(:article, title: "頂点だった記事", image_url: sample_image_path, summary: "・一行目\n・二行目\n・三行目"))
    create(:article_judgment, article: gold.article, **scores_for(gold.tier))
    create(:reading, :completed, :rare, article: create(:article, title: "二段目だった記事"))
    AppSetting.write!(judgments_enabled: false)

    sign_in
    visit collection_path

    expect(page).to have_css("li[data-tier]", count: 2)
    expect(page).to have_no_css("[data-rarity-label]")
    expect(page).to have_no_text("レコメンド度")
    screenshot!("collection")

    find("li##{ActionView::RecordIdentifier.dom_id(gold, :card)} a").click
    expect(page).to have_css("[data-foil-card][data-foil='base']")
    expect(page).to have_no_css("[data-rarity-band], [data-card-score]")
    screenshot!("card")

    find("[data-foil-card] button[aria-label='カードを裏返す']").click
    expect(page).to have_css("[data-foil-card].is-flipped")
    page.document.synchronize { raise Capybara::ExpectationNotMet unless page.evaluate_script("document.querySelector('.foil-flip-box').getAnimations().length === 0") }
    expect(page).to have_no_css("svg[role='img']")
    expect(find("[data-card-back]")).to have_text("一行目")
    screenshot!("card_back")
  end
end
