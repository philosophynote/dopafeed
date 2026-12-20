RSpec.describe "ArticleOrder", type: :system do
  let(:qiita) { create(:feed, title: "Qiita") }
  let(:zenn) { create(:feed, title: "Zenn") }

  def titles = all(".swipe-list > li article h2").map(&:text)
  def menu = find("header details")
  def open_menu = find("header summary[aria-label='並び順と設定']").click
  def choose_order(value)
    open_menu
    find("header details button[value='#{value}']").click
  end
  def pressed = find("header details button[aria-pressed='true']", visible: :all)

  def wait_for_flow
    expect(page).to have_css("[data-flow-mode]")
    page.evaluate_async_script("requestAnimationFrame(() => requestAnimationFrame(arguments[0]))")
  end

  before do
    create(:article, feed: qiita, title: "公開 12/1・取り込み 12/4", published_at: Time.zone.local(2026, 12, 1, 9), created_at: Time.zone.local(2026, 12, 4, 9))
    create(:article, feed: zenn, title: "公開なし・取り込み 12/2", published_at: nil, created_at: Time.zone.local(2026, 12, 2, 9))
    create(:article, feed: qiita, title: "公開 12/3・取り込み 12/3", published_at: Time.zone.local(2026, 12, 3, 9), created_at: Time.zone.local(2026, 12, 3, 9))
  end

  it "⋯ を開くと投稿日・取り込みの新しい順・古い順と設定が出て、選ぶと履歴を積まずに並び直す。ヘッダは 1 行に収まる" do
    sign_in
    header = find("header")
    expect(header.evaluate_script("this.scrollWidth <= this.clientWidth")).to be(true)
    expect(header.evaluate_script("this.getBoundingClientRect().height")).to be <= 48
    expect(page.evaluate_script("document.documentElement.scrollWidth")).to eq(SystemScreen::SCREEN_SIZE[0])
    expect(titles).to eq([ "公開 12/3・取り込み 12/3", "公開なし・取り込み 12/2", "公開 12/1・取り込み 12/4" ])
    expect(page).to have_no_css("header details button", visible: true)

    open_menu
    expect(menu).to have_css("button", count: 4)
    expect(menu).to have_link("設定")
    expect(pressed).to have_text("投稿日 新しい順", normalize_ws: true)
    expect(menu.find("div").evaluate_script("this.getBoundingClientRect().right")).to be <= SystemScreen::SCREEN_SIZE[0]
    screenshot!("menu")

    history = page.evaluate_script("history.length")
    menu.find("button[value='created_desc']").click
    expect(page).to have_css(".swipe-list > li:first-child", text: "公開 12/1・取り込み 12/4")
    expect(titles).to eq([ "公開 12/1・取り込み 12/4", "公開 12/3・取り込み 12/3", "公開なし・取り込み 12/2" ])
    expect(page.evaluate_script("history.length")).to eq(history)
    expect(page).to have_no_css("header details[open]")

    open_menu
    expect(pressed["value"]).to eq("created_desc")
    screenshot!("created-desc")
  end

  it "選んだ順は開き直しても、フィードで絞っても残り、絞った中で選び直しても絞ったまま" do
    sign_in
    choose_order("posted_asc")
    expect(page).to have_css(".swipe-list > li:first-child", text: "公開 12/1・取り込み 12/4")

    visit root_path
    expect(titles).to eq([ "公開 12/1・取り込み 12/4", "公開なし・取り込み 12/2", "公開 12/3・取り込み 12/3" ])

    find("nav[aria-label='フィード']").click_on("Qiita")
    expect(page).to have_current_path(root_path(feed: qiita.id))
    expect(titles).to eq([ "公開 12/1・取り込み 12/4", "公開 12/3・取り込み 12/3" ])

    choose_order("created_asc")
    expect(page).to have_css(".swipe-list > li:first-child", text: "公開 12/3・取り込み 12/3")
    expect(page).to have_current_path(root_path(feed: qiita.id))
    expect(titles).to eq([ "公開 12/3・取り込み 12/3", "公開 12/1・取り込み 12/4" ])
  end

  it "⋯ の「設定」で Learning へ。Esc と外の押下で閉じる" do
    sign_in
    open_menu
    find("header summary").send_keys(:escape)
    expect(page).to have_no_css("header details[open]")

    open_menu
    native_click(find("header h1"))
    expect(page).to have_no_css("header details[open]")

    open_menu
    menu.click_on("設定")
    expect(page).to have_css("h1", text: "設定")
  end

  it "別の URL の Main を履歴に残したまま順を変えても、戻った先は選んだ順で描かれる" do
    sign_in
    visit root_path(feed: qiita.id)
    expect(titles).to eq([ "公開 12/3・取り込み 12/3", "公開 12/1・取り込み 12/4" ])
    find("nav", text: "保存").click_on("保存")
    expect(page).to have_current_path(saved_path)
    find("nav", text: "フィード").click_on("フィード")
    expect(page).to have_current_path(root_path)

    choose_order("posted_asc")
    expect(page).to have_css(".swipe-list > li:first-child", text: "公開 12/1・取り込み 12/4")
    page.go_back
    expect(page).to have_current_path(saved_path)
    page.go_back
    expect(page).to have_current_path(root_path(feed: qiita.id))
    expect(page).to have_no_css("html[data-turbo-preview]")
    expect(page).to have_css(".swipe-list > li:first-child", text: "公開 12/1・取り込み 12/4")
    expect(page).to have_css(".swipe-list > li:last-child", text: "公開 12/3・取り込み 12/3")
    expect(page).to have_css("header details button[aria-pressed='true'][value='posted_asc']", visible: :all)
  end

  it "自動削除をオフにして覚え終える前に並び順を選んでも、並べ直した Main はオフで描かれる" do
    sign_in
    page.execute_script(<<~JS)
      const original = window.fetch
      window.fetch = (resource, ...rest) => String(resource).includes("flow_switch")
        ? new Promise((resolve) => setTimeout(() => resolve(original(resource, ...rest)), 800))
        : original(resource, ...rest)
    JS

    find("header button[role='switch']").click
    choose_order("posted_asc")
    expect(page).to have_css(".swipe-list > li:first-child", text: "公開 12/1・取り込み 12/4")
    expect(find("header button[role='switch']")["aria-checked"]).to eq("false")
    expect(page).to have_css("[data-controller~='flow'][data-flow-enabled-value='false']")
    expect(page).to have_no_css("[data-flow-mode]")
  end

  it "古い順でも、画面の上へ流れ切った行から消える（古い記事から流れる）" do
    (1..20).each { |n| create(:article, title: "流す #{n}", published_at: Time.zone.local(2026, 11, 1) + n.hours) }
    sign_in
    choose_order("posted_asc")
    expect(page).to have_css(".swipe-list > li:first-child", text: "流す 1")
    wait_for_flow

    page.execute_script(<<~JS)
      const row = [...document.querySelectorAll(".swipe-list > li")].find((li) => li.textContent.includes("流す 2"))
      window.scrollTo(0, window.scrollY + row.getBoundingClientRect().bottom + 1)
    JS
    expect(page).to have_css("#toast [data-controller='toast']", text: "2 件を流しました")
    expect(Article.where.not(dismissed_at: nil).order(:published_at).pluck(:title)).to eq([ "流す 1", "流す 2" ])
  end
end
