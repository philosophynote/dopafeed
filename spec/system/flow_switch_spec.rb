RSpec.describe "FlowSwitch", type: :system do
  let(:now) { Time.current }

  def create_articles(count, feed: nil)
    (1..count).map { |n| create(:article, title: "記事 #{n}", published_at: now - n.hours, **{ feed: }.compact) }
  end

  def wait_for_flow
    expect(page).to have_css("[data-flow-mode]")
    page.evaluate_async_script("requestAnimationFrame(() => requestAnimationFrame(arguments[0]))")
  end

  # 流しは止まった合図の 2 フレーム後に締めて送る。それより十分に待ってから「何も起きていない」を確かめる
  def wait_for_settle
    page.evaluate_async_script("requestAnimationFrame(() => requestAnimationFrame(() => setTimeout(arguments[0], 500)))")
  end

  def scroll_past(title)
    page.execute_script(<<~JS, title)
      const row = [...document.querySelectorAll(".swipe-list > li")].find((li) => li.textContent.includes(arguments[0]))
      window.scrollTo(0, window.scrollY + row.getBoundingClientRect().bottom + 1)
    JS
  end

  # 画面の外にあるヘッダへ Selenium の click を送ると、先頭へスクロールしてから押すことになる
  def toggle_switch = switch.execute_script("this.click()")
  def switch = find("header button[role='switch']")
  def flow_off_cookie
    page.driver.browser.manage.cookie_named("flow_off")[:value]
  rescue Selenium::WebDriver::Error::NoSuchCookieError
    nil
  end

  # 覚える要求は fetch で応答を待たずに送るので、cookie が書き換わるまで待ってから開き直す
  def wait_for_cookie(value)
    Timeout.timeout(Capybara.default_max_wait_time) { sleep 0.05 until flow_off_cookie == value }
  end

  def flowed_titles = all("li[data-flowed] article h2", visible: :all).map { |h2| h2.text(:all) }
  def dismissed_titles = Article.where.not(dismissed_at: nil).order(published_at: :desc).pluck(:title)

  it "初めはオンで流れる。スイッチを押すとオフになり、上へ流れ切っても消えず、末尾の余白も出ない。ヘッダは 1 行に収まる" do
    create_articles(20)
    sign_in
    header = find("header")
    expect(switch).to have_text("自動削除")
    expect(switch["aria-checked"]).to eq("true")
    expect(header.evaluate_script("this.scrollWidth <= this.clientWidth")).to be(true)
    expect(header.evaluate_script("this.getBoundingClientRect().height")).to be <= 48
    expect(switch.evaluate_script("this.getBoundingClientRect().height")).to be >= 44
    expect(page.evaluate_script("document.documentElement.scrollWidth")).to eq(SystemScreen::SCREEN_SIZE[0])
    wait_for_flow
    screenshot!("on")

    switch.click
    expect(switch["aria-checked"]).to eq("false")
    expect(page).to have_no_css("[data-flow-mode]")
    expect(page).to have_no_css(".flow-spacer")
    # つまみの色は transition で移るので、移り終えてから撮る
    page.evaluate_async_script("setTimeout(arguments[0], 400)")
    screenshot!("off")

    scroll_past("記事 3")
    wait_for_settle
    expect(page).to have_no_css("li[data-flowed]", visible: :all)
    expect(dismissed_titles).to be_empty
    expect(page).to have_css("[data-unread-badge]", text: "20")
  end

  it "流した後にオフにしても、流した行は消えたまま薄く残り、タップで戻せる" do
    create_articles(20)
    sign_in
    wait_for_flow
    scroll_past("記事 3")
    expect(page).to have_css("#toast [data-controller='toast']", text: "3 件を流しました")

    toggle_switch
    expect(switch["aria-checked"]).to eq("false")
    expect(flowed_titles).to eq([ "記事 1", "記事 2", "記事 3" ])
    expect(dismissed_titles).to eq([ "記事 1", "記事 2", "記事 3" ])

    page.execute_script("window.scrollTo(0, 0)")
    find("li[data-flowed]", text: "記事 1").click_on("タップで戻す")
    expect(page).to have_no_css("li[data-flowed]", text: "記事 1")
    expect(dismissed_titles).to eq([ "記事 2", "記事 3" ])
  end

  it "まだ送っていない流れた行は、オフにしたときに送り切る" do
    create_articles(20)
    sign_in
    wait_for_flow
    # 止まった合図を握りつぶし、流れた行を送らずに溜めておく
    page.execute_script("window.addEventListener('scrollend', (event) => event.stopImmediatePropagation(), { capture: true })")
    scroll_past("記事 2")
    expect(page).to have_css("li[data-flowed]", count: 2, visible: :all)
    expect(dismissed_titles).to be_empty

    toggle_switch
    expect(page).to have_css("#toast [data-controller='toast']", text: "2 件を流しました")
    expect(dismissed_titles).to eq([ "記事 1", "記事 2" ])

    save_row("記事 3")
    expect(find("[data-milestone-target='cheer']", visible: :all)).to have_text("Fantastic!")
    expect(page).to have_css("li#article_#{Article.find_by!(title: "記事 3").id}[hidden]", visible: :all)
    expect(Article.find_by!(title: "記事 3").bookmarked_at).to be_present
    expect(page).to have_css("#toast [data-controller='toast']", text: "元に戻す")
  end

  it "オフで開いた Main でオンに戻すと、開き直してもオンのまま流れる" do
    create_articles(20)
    sign_in
    switch.click
    wait_for_cookie("1")
    visit root_path
    expect(switch["aria-checked"]).to eq("false")

    switch.click
    expect(switch["aria-checked"]).to eq("true")
    wait_for_cookie(nil)
    visit root_path
    expect(switch["aria-checked"]).to eq("true")
    wait_for_flow
    scroll_past("記事 2")
    expect(page).to have_css("#toast [data-controller='toast']", text: "2 件を流しました")
  end

  it "覚えられなかったときは、スイッチを押す前に戻して流し続ける" do
    create_articles(20)
    sign_in
    wait_for_flow
    page.execute_script("window.fetch = () => Promise.reject(new TypeError('offline'))")

    switch.click
    expect(page).to have_css("header button[role='switch'][aria-checked='true']")
    expect(page).to have_css("[data-flow-mode]")
    expect(flow_off_cookie).to be_nil
  end

  it "続けて押して 2 回とも覚えられなかったときは、最後に覚えられた状態（オン）に戻す" do
    create_articles(20)
    sign_in
    wait_for_flow
    page.execute_script(<<~JS)
      window.fetch = () => new Promise((_, reject) => setTimeout(() => reject(new TypeError("offline")), 300))
    JS

    switch.click
    switch.click
    expect(page).to have_css("header button[role='switch'][aria-checked='true']")
    page.evaluate_async_script("setTimeout(arguments[0], 900)")
    expect(switch["aria-checked"]).to eq("true")
    expect(page).to have_css("[data-flow-mode]")
    expect(flow_off_cookie).to be_nil
  end

  it "覚え終える前にチップで移っても、移った先はオフで描かれる" do
    zenn = create(:feed, title: "Zenn")
    qiita = create(:feed, title: "Qiita")
    create_articles(12, feed: zenn)
    create(:article, feed: qiita, title: "Qiita 1", published_at: now)
    sign_in
    page.execute_script(<<~JS)
      const original = window.fetch
      window.fetch = (resource, ...rest) => String(resource).includes("flow_switch")
        ? new Promise((resolve) => setTimeout(() => resolve(original(resource, ...rest)), 800))
        : original(resource, ...rest)
    JS

    switch.click
    find("nav.feed-filter").click_on("Zenn")
    expect(page).to have_css("nav.feed-filter [aria-current='page']", text: "Zenn")
    expect(switch["aria-checked"]).to eq("false")
    expect(page).to have_no_css("[data-flow-mode]")
  end

  it "オンのときに開いた Main へ、オフにした後で戻っても、オフのまま流れない" do
    zenn = create(:feed, title: "Zenn")
    qiita = create(:feed, title: "Qiita")
    create_articles(12, feed: zenn)
    create(:article, feed: qiita, title: "Qiita 1", published_at: now)
    sign_in
    visit root_path(feed: zenn.id)
    wait_for_flow
    find("nav", text: "保存").click_on("保存")
    expect(page).to have_current_path(saved_path)
    find("nav", text: "フィード").click_on("フィード")
    expect(page).to have_current_path(root_path)

    switch.click
    wait_for_cookie("1")
    page.go_back
    expect(page).to have_current_path(saved_path)
    page.go_back
    expect(page).to have_current_path(root_path(feed: zenn.id))
    expect(page).to have_no_css("html[data-turbo-preview]")
    expect(switch["aria-checked"]).to eq("false")
    expect(page).to have_no_css("[data-flow-mode]")
  end

  it "オフは端末に覚えられ、再読込・チップの切り替えでもオフのまま流れない" do
    zenn = create(:feed, title: "Zenn")
    qiita = create(:feed, title: "Qiita")
    create_articles(12, feed: zenn)
    create(:article, feed: qiita, title: "Qiita 1", published_at: now)
    sign_in
    switch.click
    expect(switch["aria-checked"]).to eq("false")
    wait_for_cookie("1")

    visit root_path
    expect(switch["aria-checked"]).to eq("false")
    expect(page).to have_no_css("[data-flow-mode]")

    find("nav", text: "保存").click_on("保存")
    expect(page).to have_current_path(saved_path)
    page.go_back
    expect(page).to have_current_path(root_path)
    expect(switch["aria-checked"]).to eq("false")
    expect(page).to have_no_css("[data-flow-mode]")

    visit root_path(feed: zenn.id)
    expect(switch["aria-checked"]).to eq("false")
    expect(page).to have_no_css("[data-flow-mode]")
    scroll_past("記事 3")
    wait_for_settle
    expect(dismissed_titles).to be_empty
  end

  it "オフでも左右の払い・トースト・節目の Good! はこれまでどおり" do
    settings = Dopamine.settings.deep_merge(milestones: { small_every: 2, large_every: 0 })
    allow(Dopamine).to receive(:settings).and_return(settings)
    create_articles(6)
    sign_in
    switch.click
    expect(switch["aria-checked"]).to eq("false")

    delete_row("記事 1")
    expect(page).to have_css("li#article_#{Article.find_by!(title: "記事 1").id}[hidden]", visible: :all)
    expect(page).to have_css("#toast [data-controller='toast']", text: "元に戻す")
    delete_row("記事 2")
    expect(find("[data-milestone-target='cheer']", visible: :all)).to have_text("Good!")
    expect(page).to have_css("li#article_#{Article.find_by!(title: "記事 2").id}[hidden]", visible: :all)
    expect(dismissed_titles).to eq([ "記事 1", "記事 2" ])
  end

  it "オンに戻すと、戻した後に一度画面に入ってから上へ流れ切った行だけが流れる" do
    create_articles(20)
    sign_in
    switch.click
    scroll_past("記事 3")
    wait_for_settle

    toggle_switch
    expect(switch["aria-checked"]).to eq("true")
    wait_for_flow
    wait_for_settle
    expect(page).to have_no_css("li[data-flowed]", visible: :all)

    scroll_past("記事 5")
    expect(page).to have_css("#toast [data-controller='toast']", text: "2 件を流しました")
    expect(dismissed_titles).to eq([ "記事 4", "記事 5" ])
  end

  it "Tab で届いたスイッチは Space で切り替わる" do
    create_articles(3)
    sign_in
    find("body").send_keys(:tab)
    expect(page.evaluate_script("document.activeElement.getAttribute('role')")).to eq("switch")

    switch.send_keys(:space)
    expect(switch["aria-checked"]).to eq("false")
    switch.send_keys(:space)
    expect(switch["aria-checked"]).to eq("true")
    wait_for_cookie(nil)
  end
end
