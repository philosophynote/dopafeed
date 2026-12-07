RSpec.describe "効果音", type: :system do
  let(:threshold) { Dopamine.settings.dig(:read, :complete_after_seconds) }
  let(:goal_articles) { Dopamine.settings.dig(:daily_goal, :articles) }
  let(:common) { Dopamine.rarity_names.first }
  let(:rare) { Dopamine.rarity_names.second }
  let(:jackpot) { Dopamine.top_rarity[:name] }

  # test 環境の sfx は音を出さず、鳴らした音の名前をタブの sessionStorage に記録する（画面を移っても残る）
  def sfx_log
    page.evaluate_script('JSON.parse(sessionStorage.getItem("sfx-log") || "[]")')
  end

  def wait_for_sfx(count, within: Capybara.default_max_wait_time)
    Timeout.timeout(within) { sleep 0.05 until sfx_log.size >= count }
    sfx_log
  rescue Timeout::Error
    sfx_log
  end

  def sound_switch
    find("button[role='switch']", text: "効果音")
  end

  it "設定画面の「効果音」は初めはオンで、切り替えると再読込しても残り、オンに戻したときだけ試しに 1 回鳴る" do
    sign_in
    visit learning_path

    expect(sound_switch["aria-checked"]).to eq("true")
    sound_switch.click
    expect(sound_switch["aria-checked"]).to eq("false")

    visit learning_path
    expect(sound_switch["aria-checked"]).to eq("false")
    expect(sound_switch.evaluate_script("this.getBoundingClientRect().height")).to be >= 44
    screenshot!("off")

    sound_switch.click
    expect(sound_switch["aria-checked"]).to eq("true")
    expect(sfx_log).to eq([ "tap" ])
    screenshot!("on")
  end

  it "Main で行を広げ、判定が届いて帯が止まると、タップの音とレアの音が 1 回ずつ鳴る。ノーマルで止まった帯は鳴らない" do
    rare_article = create(:article, title: "レアの記事", published_at: 1.hour.ago)
    common_article = create(:article, title: "通常の記事", published_at: 2.hours.ago)
    judgment_pending
    sign_in

    expand("レアの記事")
    judgment_arrives(rare_article, rare)
    expect(wait_for_sfx(2)).to eq(%w[tap rare])

    expand("通常の記事")
    judgment_arrives(common_article, common)
    expect(page).to have_css("[data-tier='#{common}'] .reel-inner", text: "弱")
    sleep 0.3
    expect(sfx_log).to eq(%w[tap rare tap])
  end

  it "再読込してから同じ行を広げ直しても、枠の決まった帯の音は鳴り直さない" do
    article = create(:article, title: "レアの記事")
    judgment_pending
    sign_in

    expand("レアの記事")
    judgment_arrives(article, rare)
    expect(wait_for_sfx(2)).to eq(%w[tap rare])

    page.refresh
    expand("レアの記事")
    sleep 0.3
    expect(sfx_log).to eq(%w[tap rare tap])
  end

  it "別の行を広げて畳まれた行に判定が届いても、その帯の音は鳴らない" do
    first = create(:article, title: "先に押す記事", published_at: 1.hour.ago)
    create(:article, title: "後に押す記事", published_at: 2.hours.ago)
    judgment_pending
    sign_in

    expand("先に押す記事")
    expand("後に押す記事")
    judgment_arrives(first, rare)

    expect(page).to have_css("#rarity_reading_#{first.reading.id} [data-state='ready']", visible: :all)
    sleep Dopamine.settings.dig(:cards, :reveal_duration_ms) / 1000.0 + 0.3
    expect(sfx_log).to eq(%w[tap tap])
  end

  it "動きを減らす設定でも、Saved から開いた Reader の帯は、判定が届くと 1 回鳴る" do
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-reduced-motion", value: "reduce" } ])
    article = create(:article, title: "レアの記事")
    judgment_pending
    sign_in

    read_from_saved(article)
    judgment_arrives(article, rare)
    expect(wait_for_sfx(2)).to eq(%w[tap rare])
  ensure
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [])
  end

  it "動きを減らす設定では、Main で広げた欄の帯が止まって見えるのと同時に鳴る" do
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-reduced-motion", value: "reduce" } ])
    article = create(:article, title: "レアの記事")
    judgment_pending
    sign_in

    expand("レアの記事")
    page.execute_script(<<~JS)
      const watch = () => {
        if (!window.__settledAt && document.querySelector("[data-state='ready']")) window.__settledAt = performance.now()
        if (!window.__soundAt && (sessionStorage.getItem("sfx-log") || "").includes("rare")) window.__soundAt = performance.now()
        if (!window.__soundAt) setTimeout(watch, 10)
      }
      watch()
    JS
    judgment_arrives(article, rare)
    expect(wait_for_sfx(2)).to eq(%w[tap rare])
    elapsed = page.evaluate_script("window.__soundAt - window.__settledAt")
    expect(elapsed).to be < Dopamine.settings.dig(:cards, :reveal_duration_ms) * 0.7
  ensure
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [])
  end

  it "一覧で未完なら煙、完読なら段に応じた音（今日の 1 枚目は見せ場の音）が鳴り、Turbo の履歴で戻っても再読込しても鳴り直さない" do
    allow(Reading).to receive(:tier_at_open).and_return(common)
    create(:article, title: "読む記事", summary: "・要約")
    sign_in

    expand("読む記事")
    read_in_list("読む記事", dwell: 1)
    expect(page).to have_css("section[aria-label='判定']", text: "カードにならなかった")
    expect(wait_for_sfx(2)).to eq(%w[tap puff])

    read_in_list("読む記事", dwell: threshold + 5)
    expect(page).to have_css("section[aria-label='判定']", text: "を手に入れた！")
    expect(wait_for_sfx(3)).to eq(%w[tap puff highlight])

    # visit だとブラウザの遷移になり、Turbo のスナップショットを通らない
    find("a[aria-label='設定']").click
    expect(page).to have_css("button[role='switch']", text: "効果音")
    page.go_back
    expect(page).to have_css("section[aria-label='判定']", text: "を手に入れた！")
    sleep 0.3
    expect(sfx_log).to eq(%w[tap puff highlight])

    page.refresh
    expect(page).to have_css("article", text: "読む記事", count: 0)
    sleep 0.3
    expect(sfx_log).to eq(%w[tap puff highlight])
  end

  it "Main の欄で SS レアカードを手に入れると、全画面は出ないが欄の中でファンファーレが鳴る" do
    article = create(:article, title: "金の記事", summary: "・要約")
    judgment_pending
    sign_in

    expand("金の記事")
    judgment_arrives(article, jackpot)
    expect(wait_for_sfx(2)).to eq(%w[tap gold]) # 帯のリールが止まった瞬間
    read_in_list("金の記事", dwell: threshold + 5)
    expect(page).to have_css("section[aria-label='判定']", text: "レコメンド度 最強のカードを手に入れた！")
    expect(wait_for_sfx(3)).to eq(%w[tap gold fanfare])
  end

  it "Saved から読むと、判定が届いて Reader の帯のリールがレアで止まった瞬間にだけ鳴り、ノーマルでは鳴らない" do
    rare_article = create(:article, title: "レアの記事", published_at: 1.hour.ago)
    common_article = create(:article, title: "通常の記事", published_at: 2.hours.ago)
    judgment_pending
    sign_in
    read_from_saved(rare_article)
    judgment_arrives(rare_article, rare)
    expect(wait_for_sfx(2)).to eq(%w[tap rare])

    click_on "閉じる"
    expect(page).to have_current_path(root_path)
    page.go_back
    expect(page).to have_css("[data-tier='#{rare}']", text: "レコメンド度 中 ・ 完読でカード")
    sleep 0.3
    expect(sfx_log).to eq(%w[tap rare]), "履歴で戻った Reader の帯は鳴り直さない"
    expect(page.evaluate_script("document.getAnimations().filter((a) => a.playState === 'running').length")).to eq(0), "履歴で戻った Reader の帯は回り直さない"

    read_from_saved(common_article)
    judgment_arrives(common_article, common)
    expect(page).to have_css("[data-tier='#{common}'] .reel-inner", text: "弱")
    sleep 0.3
    expect(sfx_log).to eq(%w[tap rare tap])
  end

  it "スワイプが閾値を越えた瞬間に 1 回だけ鳴り、同じ指で閾値の手前へ戻して越え直しても鳴り直さない" do
    create(:article, title: "払う記事")
    sign_in
    width = card_width("払う記事")

    # 続けて動かすときの座標は、動いた後のカードの左端が基準（system_swipe.rb）
    drag_card("払う記事", from: [ 20, 30 ], to: [ width - 20, 30 ], steps: 8, release: false)
    drag_card("払う記事", from: [ 20, 30 ], to: [ 70 - width, 30 ], steps: 4, release: false, down: false)
    expect(card_shift("払う記事")).to be < width * 0.2
    drag_card("払う記事", from: [ 20, 30 ], to: [ width - 10, 30 ], steps: 4, release: false, down: false)
    expect(sfx_log).to eq([ "swipe" ])
  end

  it "Saved から読んだ記事に頂点の判定が届くと、Reader の帯が止まった瞬間に金の音が鳴る。完読すると全画面の開封のファンファーレだけが鳴る" do
    article = create(:article, title: "金の記事", url: "#{Capybara.current_session.server.base_url}/up?gold", summary: "・要約")
    article.bookmark!
    judgment_pending
    sign_in
    visit saved_path

    within("article", text: "金の記事") { click_on "読む" }
    expect(page).to have_current_path(read_article_path(article))
    judgment_arrives(article, jackpot)
    expect(wait_for_sfx(2)).to eq(%w[tap gold])

    page.execute_script(<<~JS)
      document.addEventListener("click", (event) => { if (event.target.closest("a[target=_blank]")) event.preventDefault() }, true)
    JS
    reading = article.reload.reading
    since = reading.opened_at
    click_on "記事を開く"
    Timeout.timeout(Capybara.default_max_wait_time) { sleep 0.05 until reading.reload.opened_at > since }
    reading.update_columns(opened_at: Time.current - threshold - 5)
    click_on "読み終えた"

    expect(page).to have_css("[role='dialog'][aria-label='レコメンド度 最強のカードの開封']")
    expect(wait_for_sfx(3)).to eq(%w[tap gold fanfare])
  end

  it "宝箱の音は、ゴールを達成した日に宝箱を初めて開いたときだけ鳴る。2 度目からは鳴らない" do
    (goal_articles - 1).times { create(:reading, :completed, opened_at: Time.current - 1.hour) }
    sign_in
    visit daily_goal_path
    expect(page).to have_text("あと 1 本で宝箱")
    sleep 0.3
    expect(sfx_log).to be_empty

    create(:reading, :completed, opened_at: Time.current - 1.hour)
    create(:daily_goal, :achieved, day: ReadingDay.of)
    visit daily_goal_path
    expect(page).to have_text("読み切った！")
    # ファンファーレは蓋・カード・行の後なので、既定の待ち時間より遅れて鳴る
    expect(wait_for_sfx(2, within: 5)).to eq(%w[chest fanfare])

    page.refresh
    expect(page).to have_text("読み切った！")
    sleep 0.3
    expect(sfx_log).to eq(%w[chest fanfare])
  end

  it "効果音を切ると、どこでも鳴らない" do
    article = create(:article, title: "レアの記事")
    judgment_pending
    sign_in
    visit learning_path
    sound_switch.click
    visit root_path

    expand("レアの記事")
    judgment_arrives(article, rare)
    expect(page).to have_css("[data-tier='#{rare}'] .reel-inner")
    sleep Dopamine.settings.dig(:cards, :reveal_duration_ms) / 1000.0 + 0.3
    expect(sfx_log).to be_empty
  end
end
