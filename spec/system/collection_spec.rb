# 図鑑を 390×844 で開く。タブバーからの動線、3 列のグリッド、見た目の崩れ（横スクロール・タップ領域）、空状態
RSpec.describe "Collection", type: :system do
  let(:reset_hour) { Dopamine.settings.dig(:daily_goal, :reset_hour) }
  let(:gold) { Dopamine.top_rarity[:name] }
  let(:rare) { Dopamine.rarity_names.second }

  def card(title:, completed_at:, tier: Dopamine.base_rarity[:name], **attrs)
    article = create(:article, title: title, **attrs)
    create(:reading, article: article, tier: tier, opened_at: completed_at - 4.minutes, returned_at: completed_at, completed_at: completed_at)
  end

  it "タブバーの「図鑑」から開き、30 枚が日ごとに 3 列で並ぶ。金とレアは枠の色で分かり、横スクロールが無く、タップ領域は 44px 以上" do
    feeds = Array.new(3) { |i| create(:feed, title: "Feed #{i}") }
    # 今日の束に 4 枚を置くため、読書日の正午に固定する（実時刻だと reset_hour の直後に束が割れる）
    noon = Time.zone.local(2026, 11, 6, reset_hour) + 8.hours
    30.times do |i|
      tier = if i == 1 then gold elsif (i % 7).zero? then rare else Dopamine.base_rarity[:name] end
      card(title: "#{i + 1} 枚目の、390 幅の 3 列で 3 行に折り返されるくらい長い見出し", completed_at: noon - (i * 2).hours - 1.minute,
           tier: tier, feed: feeds[i % 3], image_url: i.even? ? sample_image_path : nil)
    end
    create(:article, title: "Main の未読")
    travel_to(noon) do
    sign_in

    find("nav").click_link("図鑑")

    expect(page).to have_css("h1", text: "図鑑")
    expect(page).to have_text("30 枚", normalize_ws: true)
    expect(page).to have_css("li[data-tier]", count: 30)
    expect(page).to have_css("li[data-tier='#{gold}']", count: 1)
    expect(page.first("section[data-day] h2").text).to eq("今日")
    expect(page.first("section[data-day]")).to have_css("li[data-tier]", count: 4)
    expect(find("nav").find_link("図鑑")["aria-current"]).to eq("page")
    expect(viewport_width).to eq(390)
    expect(page.evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth")).to be(true), "横スクロールが出ている"
    # 3 列: 最初の束の先頭 3 枚は同じ高さに並び、4 枚目は下の行
    tops = page.evaluate_script("Array.from(document.querySelectorAll('section[data-day] li')).slice(0, 4).map(li => Math.round(li.getBoundingClientRect().top))")
    expect(tops[0..2].uniq.size).to eq(1)
    expect(tops[3]).to be > tops[0]
    small = page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll("a, button")).filter(el => el.getClientRects().length > 0).map(el => {
        const r = el.getBoundingClientRect();
        return [el.textContent.trim() || el.getAttribute("aria-label"), Math.round(r.width), Math.round(r.height)];
      }).filter(([, w, h]) => w < 44 || h < 44)
    JS
    expect(small).to be_empty, "44px 未満のタップ領域: #{small.inspect}"
    screenshot!("cards")
    end
  end

  it "4 段と判定中のカードは枠で見分けられ、内訳に判定中の枚数が出て、横スクロールが無い" do
    noon = Time.zone.local(2026, 11, 6, reset_hour) + 8.hours
    [ *Dopamine.rarity_names, nil ].each_with_index do |tier, i|
      card(title: "#{tier || "判定中"} の記事", completed_at: noon - i.minutes, tier: tier)
    end
    travel_to(noon) do
      sign_in
      visit collection_path

      expect(find("[aria-label='内訳']")).to have_text("レコメンド度 弱 1 ・ 中 1 ・ 強 1 ・ 最強 1 ・ 計算中 1", normalize_ws: true)
      frames = page.evaluate_script("Array.from(document.querySelectorAll('li[data-tier]')).map(li => [ getComputedStyle(li).borderTopStyle, getComputedStyle(li).borderTopColor ])")
      expect(frames.map(&:first)).to eq(%w[solid solid solid solid dashed])
      expect(frames.map(&:last).uniq.size).to eq(5), "枠の色が段ごとに違わない: #{frames.inspect}"
      expect(page).to have_css("li[data-tier=''] [data-rarity-label]", text: "計算中")
      expect(page.evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth")).to be(true), "横スクロールが出ている"
      screenshot!("tiers")
    end
  end

  it "拡大したカードの箔の枠は段ごとに違う色で判定中は破線、一番下の段にも段の帯が出て 1 行に収まる" do
    readings = [ *Dopamine.rarity_names, nil ].map do |tier|
      card(title: "#{tier || "判定中"} のカード", completed_at: 1.hour.ago, tier: tier, image_url: sample_image_path).tap do |reading|
        create(:article_judgment, article: reading.article, **scores_for(tier)) if tier
      end
    end
    sign_in

    frames = readings.map do |reading|
      visit card_path(reading)
      band = find("[data-foil-card] [data-rarity-band]")
      expect(band).to have_text(reading.tier ? I18n.t("dopamine.rarities.#{reading.tier}", locale: :ja) : "計算中")
      line_height = page.evaluate_script("parseFloat(getComputedStyle(arguments[0]).lineHeight)", band.native)
      expect(page.evaluate_script("arguments[0].getBoundingClientRect().height", band.native)).to be < line_height * 2, "帯が折り返している"
      screenshot!("card-#{reading.tier || "pending"}")
      page.evaluate_script("(() => { const s = getComputedStyle(document.querySelector('[data-card-front]')); return [ s.borderTopStyle, s.borderTopColor ] })()")
    end
    expect(frames.map(&:first)).to eq(%w[solid solid solid solid dashed])
    expect(frames.map(&:last).uniq.size).to eq(5), "枠の色が段ごとに違わない: #{frames.inspect}"
  end

  it "拡大したカードの OGP 画像が読めないと、画像を外してフィードの色地に戻る" do
    reading = card(title: "画像の壊れた記事", completed_at: 1.hour.ago, tier: rare, image_url: "/no-such-image.png")
    sign_in

    visit card_path(reading)

    expect(page).to have_css("[data-foil-card] h1", text: "画像の壊れた記事")
    expect(page).to have_no_css("[data-foil-card] figure")
    background = page.evaluate_script("getComputedStyle(document.querySelector('[data-card-front]')).backgroundColor")
    expect(background).not_to eq("rgba(0, 0, 0, 0)"), "色地が無い"
  end

  def flip_settled!
    page.document.synchronize do
      raise Capybara::ExpectationNotMet, "返しの途中" unless page.evaluate_script("document.querySelector('.foil-flip-box').getAnimations().length === 0")
    end
  end

  # 面の矩形は回っても変わらないので、裏が見える仕組み（3D の箱・向こうを向いた面を隠す・裏は 180 度向こう）を直に読む
  def flip_geometry
    page.evaluate_script(<<~JS)
      (() => {
        const box = getComputedStyle(document.querySelector(".foil-flip-box"))
        const faces = [ "[data-card-front]", "[data-card-back]" ].map((selector) => getComputedStyle(document.querySelector(selector)))
        return { preserve3d: box.transformStyle === "preserve-3d", boxClips: box.overflow !== "visible", boxTurned: new DOMMatrix(box.transform).m11 < 0,
                 facesHidden: faces.every((face) => face.backfaceVisibility === "hidden"), backTurned: new DOMMatrix(faces[1].transform).m11 < 0 }
      })()
    JS
  end

  def flip_state
    page.evaluate_script(<<~JS)
      (() => {
        const card = document.querySelector("[data-foil-card]")
        return { pressed: card.querySelector("button").getAttribute("aria-pressed"), frontInert: card.querySelector("[data-card-front]").inert, backInert: card.querySelector("[data-card-back]").inert }
      })()
    JS
  end

  it "拡大したカードを押すと裏に返り、レーダーと 40 字 3 行の要約がカードからはみ出さない。もう一度押すと表、キーボードでも返り、履歴で戻ると表から始まる" do
    line = "あ" * 40
    reading = card(title: "裏返す記事", completed_at: 1.hour.ago, tier: rare, image_url: sample_image_path, summary: Array.new(3) { "・#{line}" }.join("\n"))
    create(:article_judgment, article: reading.article, **scores_for(rare))
    sign_in
    visit card_path(reading)

    expect(flip_state).to eq("pressed" => "false", "frontInert" => false, "backInert" => true)
    expect(flip_geometry).to eq("preserve3d" => true, "boxClips" => false, "boxTurned" => false, "facesHidden" => true, "backTurned" => true)
    find("[data-foil-card] button[aria-label='カードを裏返す']").click
    expect(page).to have_css("[data-foil-card].is-flipped")
    flip_settled!
    expect(flip_state).to eq("pressed" => "true", "frontInert" => true, "backInert" => false)
    expect(flip_geometry["boxTurned"]).to be(true), "返したのに箱が回っていない"
    overflow = page.evaluate_script(<<~JS)
      (() => {
        const back = document.querySelector("[data-card-back]").getBoundingClientRect()
        const svg = document.querySelector("[data-card-back] svg[role='img']")
        const chart = svg.getBoundingClientRect()
        const labels = Array.from(svg.querySelectorAll("text")).filter((t) => { const r = t.getBoundingClientRect(); return r.left < chart.left || r.right > chart.right || r.top < chart.top || r.bottom > chart.bottom }).map((t) => t.textContent.trim())
        const items = Array.from(document.querySelectorAll("[data-card-back] > :not([aria-hidden]), [data-card-back] li, [data-card-back] figcaption")).filter((el) => { const r = el.getBoundingClientRect(); return r.top < back.top || r.bottom > back.bottom || r.left < back.left || r.right > back.right }).map((el) => el.tagName + " " + el.textContent.trim().slice(0, 10))
        return { labels, items }
      })()
    JS
    expect(overflow["labels"]).to be_empty, "図の外にはみ出した軸の名前: #{overflow["labels"].inspect}"
    expect(overflow["items"]).to be_empty, "カードの裏からはみ出した図・要約・合計: #{overflow["items"].inspect}"
    expect(page.all("[data-card-back] li").map(&:text)).to eq([ line ] * 3)
    screenshot!("back")

    find("[data-foil-card] button").click
    flip_settled!
    expect(flip_state).to eq("pressed" => "false", "frontInert" => false, "backInert" => true)
    expect(flip_geometry["boxTurned"]).to be(false)

    find("[data-foil-card] button").send_keys(:enter)
    flip_settled!
    expect(flip_state["pressed"]).to eq("true")

    click_on "図鑑へ戻る"
    expect(page).to have_current_path(collection_path)
    page.go_back
    expect(page).to have_current_path(card_path(reading))
    expect(page).to have_css("[data-foil-card]:not(.is-flipped)")
    expect(flip_state).to eq("pressed" => "false", "frontInert" => false, "backInert" => true)
  end

  it "要約の行が 40 字を超えたり切れ目の無い英字が続いたりしても、拡大したカードの裏からはみ出さない" do
    lines = [ "い" * 60, "ActiveRecord::ConnectionAdapters::SQLite3Adapter::DatabaseStatementsAndMore", "う" * 45 ]
    reading = card(title: "長い要約", completed_at: 1.hour.ago, tier: rare, summary: lines.map { |line| "・#{line}" }.join("\n"))
    create(:article_judgment, article: reading.article, **scores_for(rare))
    sign_in
    visit card_path(reading)

    find("[data-foil-card] button").click
    flip_settled!
    overflow = page.evaluate_script(<<~JS)
      (() => {
        const back = document.querySelector("[data-card-back]").getBoundingClientRect()
        return Array.from(document.querySelectorAll("[data-card-back] > :not([aria-hidden]), [data-card-back] li span:last-child")).filter((el) => {
          const r = el.getBoundingClientRect()
          return r.top < back.top || r.bottom > back.bottom || r.left < back.left || r.right > back.right || el.scrollWidth > el.clientWidth + 1
        }).map((el) => el.tagName + " " + el.textContent.trim().slice(0, 10))
      })()
    JS
    expect(overflow).to be_empty, "裏からはみ出した: #{overflow.inspect}"
  end

  it "横向き（844×390）では、拡大したカードが横長になって上の段とタブバーの間に収まり、返すとレーダーと要約が横に並んではみ出さない", landscape: true do
    reading = card(title: "横向きで見る、390 幅なら 2 行に折り返されるくらいの長い見出しの記事", completed_at: 1.hour.ago, tier: rare, image_url: sample_image_path,
                   summary: [ "・#{"あ" * 40}", "・ActiveRecord::ConnectionAdapters::SQLite3Adapter::DatabaseStatements", "・#{"い" * 40}" ].join("\n"))
    create(:article_judgment, article: reading.article, **scores_for(rare))
    sign_in
    visit card_path(reading)

    page.document.synchronize do
      width = page.evaluate_script("document.documentElement.clientWidth")
      raise Capybara::ExpectationNotMet, "viewport #{width}px" unless width == SystemScreen::LANDSCAPE_SIZE[0]
    end
    box = page.evaluate_script(<<~JS)
      (() => {
        const card = document.querySelector("[data-foil-card]").getBoundingClientRect()
        const header = document.querySelector("header").getBoundingClientRect()
        const read = Array.from(document.querySelectorAll("p")).find((p) => p.textContent.includes("に読了") && p.getClientRects().length > 0).getBoundingClientRect()
        const front = document.querySelector("[data-card-front]").getBoundingClientRect()
        const inFront = Array.from(document.querySelectorAll("[data-card-front] [data-rarity-band], [data-card-front] [data-card-score], [data-card-front] h1")).every((el) => {
          const r = el.getBoundingClientRect(); return r.top >= front.top && r.bottom <= front.bottom && r.left >= front.left && r.right <= front.right
        })
        const main = getComputedStyle(document.querySelector("main"))
        const room = document.querySelector("main").clientWidth - parseFloat(main.paddingLeft) - parseFloat(main.paddingRight)
        return { width: card.width, height: card.height, room, top: card.top, bottom: card.bottom, headerBottom: header.bottom, readInHeader: read.top >= header.top && read.bottom <= header.bottom,
                 tabTop: document.querySelector("nav[aria-label='タブバー']").getBoundingClientRect().top, inFront }
      })()
    JS
    expect(box["width"]).to be_within(1).of([ box["room"], box["height"] * 2.2 ].min), "横向きのカードは本文の幅か高さの 2.2 倍の狭い方まで広がる: #{box.inspect}"
    expect(box["width"]).to be > 448, "本文の幅の上限（縦向きの max-w-md）が外れていない"
    expect(box["top"]).to be >= box["headerBottom"]
    expect(box["bottom"]).to be <= box["tabTop"], "カードがタブバーに隠れる: #{box.inspect}"
    expect(box["readInHeader"]).to be(true), "読了日は上の段に置く"
    expect(box["inFront"]).to be(true), "表の帯・札・見出しがカードからはみ出す"
    expect(page.evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth")).to be(true), "横スクロールが出ている"
    small = page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll("a, button")).filter(el => el.getClientRects().length > 0).map(el => {
        const r = el.getBoundingClientRect();
        return [el.textContent.trim() || el.getAttribute("aria-label"), Math.round(r.width), Math.round(r.height)];
      }).filter(([, w, h]) => w < 44 || h < 44)
    JS
    expect(small).to be_empty, "44px 未満のタップ領域: #{small.inspect}"
    screenshot!("front")

    find("[data-foil-card] button").click
    flip_settled!
    expect(flip_state["pressed"]).to eq("true")
    back = page.evaluate_script(<<~JS)
      (() => {
        const back = document.querySelector("[data-card-back]").getBoundingClientRect()
        const chart = document.querySelector("[data-card-back] svg[role='img']").getBoundingClientRect()
        const summary = document.querySelector("[data-card-back] section").getBoundingClientRect()
        const outside = Array.from(document.querySelectorAll("[data-card-back] > :not([aria-hidden]), [data-card-back] li span:last-child, [data-card-back] svg text")).filter((el) => {
          const r = el.getBoundingClientRect()
          return r.top < back.top || r.bottom > back.bottom || r.left < back.left || r.right > back.right || (el.tagName === "SPAN" && el.scrollWidth > el.clientWidth + 1)
        }).map((el) => el.tagName + " " + el.textContent.trim().slice(0, 10))
        const cut = Array.from(document.querySelectorAll("[data-card-back] li span:last-child")).filter((el) => /^[あい]+$/.test(el.textContent.trim()) && el.scrollHeight > el.clientHeight + 1).map((el) => el.textContent.trim().slice(0, 3))
        return { sideBySide: summary.left >= chart.right, outside, cut }
      })()
    JS
    expect(back["sideBySide"]).to be(true), "レーダーと要約が横に並んでいない"
    expect(back["outside"]).to be_empty, "裏からはみ出した: #{back["outside"].inspect}"
    expect(back["cut"]).to be_empty, "40 字の要約の行が途中で切れている: #{back["cut"].inspect}"
    screenshot!("back")
  end

  it "横向きのホーム画面アプリ（ノッチ側の安全域 47px・下 21px）でも、カードは安全域を避けてタブバーより上に収まり、40 字の要約が切れない", landscape: true do
    reading = card(title: "安全域のある横向き", completed_at: 1.hour.ago, tier: rare, image_url: sample_image_path, summary: Array.new(3) { "・#{"あ" * 40}" }.join("\n"))
    create(:article_judgment, article: reading.article, **scores_for(rare))
    sign_in
    page.driver.browser.execute_cdp("Emulation.setSafeAreaInsetsOverride", insets: { top: 0, left: 47, right: 47, bottom: 21 })
    visit card_path(reading)

    box = page.evaluate_script(<<~JS)
      (() => {
        const card = document.querySelector("[data-foil-card]").getBoundingClientRect()
        const back = document.querySelector("[data-foil-card] a, header a").getBoundingClientRect()
        return { left: card.left, right: card.right, bottom: card.bottom, backLeft: back.left, width: innerWidth, tabTop: document.querySelector("nav[aria-label='タブバー']").getBoundingClientRect().top }
      })()
    JS
    expect(box["backLeft"]).to be >= 47 - 8, "「図鑑へ戻る」がノッチ側の安全域にかかる: #{box.inspect}"
    expect(box["left"]).to be >= 47
    expect(box["right"]).to be <= box["width"] - 47
    expect(box["bottom"]).to be <= box["tabTop"], "カードがタブバーに隠れる: #{box.inspect}"

    find("[data-foil-card] button").click
    flip_settled!
    cut = page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll("[data-card-back] li span:last-child")).filter((el) => el.scrollHeight > el.clientHeight + 1).length
    JS
    expect(cut).to eq(0), "40 字の要約の行が途中で切れている"
    screenshot!("back")
  end

  it "バーが出たままの低い横向き（844×300）では、カードは縮みすぎず、縦に送ればタブバーより上で 40 字の要約を切らずに読める", landscape: :low do
    reading = card(title: "低い横向き", completed_at: 1.hour.ago, tier: rare, image_url: sample_image_path, summary: Array.new(3) { "・#{"あ" * 40}" }.join("\n"))
    create(:article_judgment, article: reading.article, **scores_for(rare))
    sign_in
    visit card_path(reading)

    page.document.synchronize do
      height = page.evaluate_script("innerHeight")
      raise Capybara::ExpectationNotMet, "viewport height #{height}px" unless height == SystemScreen::LOW_LANDSCAPE_SIZE[1]
    end
    find("[data-foil-card] button").click
    flip_settled!
    page.execute_script("window.scrollTo(0, document.documentElement.scrollHeight)")
    back = page.evaluate_script(<<~JS)
      (() => {
        const back = document.querySelector("[data-card-back]").getBoundingClientRect()
        const outside = Array.from(document.querySelectorAll("[data-card-back] > :not([aria-hidden]), [data-card-back] li span:last-child")).filter((el) => {
          const r = el.getBoundingClientRect(); return r.top < back.top || r.bottom > back.bottom
        }).map((el) => el.tagName + " " + el.textContent.trim().slice(0, 10))
        const cut = Array.from(document.querySelectorAll("[data-card-back] li span:last-child")).filter((el) => el.scrollHeight > el.clientHeight + 1).length
        return { outside, cut, bottom: back.bottom, tabTop: document.querySelector("nav[aria-label='タブバー']").getBoundingClientRect().top }
      })()
    JS
    expect(back["cut"]).to eq(0), "40 字の要約の行が途中で切れている"
    expect(back["outside"]).to be_empty, "裏からはみ出した: #{back["outside"].inspect}"
    expect(back["bottom"]).to be <= back["tabTop"], "下まで送ってもカードがタブバーに隠れる: #{back.inspect}"
    screenshot!("back")
  end

  it "動きを減らす設定では、拡大したカードを回さずに裏へ切り替える" do
    reading = card(title: "回さない記事", completed_at: 1.hour.ago, tier: rare)
    create(:article_judgment, article: reading.article, **scores_for(rare))
    sign_in
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-reduced-motion", value: "reduce" } ])
    visit card_path(reading)

    expect(page.evaluate_script("getComputedStyle(document.querySelector('.foil-flip-box')).transitionDuration")).to eq("0s")
    find("[data-foil-card] button").click
    expect(page.evaluate_script("document.querySelector('.foil-flip-box').getAnimations().length")).to eq(0)
    expect(flip_state["pressed"]).to eq("true")
  ensure
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [])
  end

  it "カードを押すと拡大したカードが横いっぱいに出てタブバーより上に収まり、横スクロール無し、タップ領域 44px 以上で、図鑑へ戻れる" do
    30.times { |i| card(title: "#{i + 1} 枚目", completed_at: Time.current - 1.minute - i.hours) }
    reading = card(title: "裏を見る、390 幅で 2 行に折り返されるくらい長い見出しの記事", completed_at: Time.current - 2.days, tier: rare, image_url: sample_image_path)
    create(:article_judgment, article: reading.article, **scores_for(rare))
    sign_in
    visit collection_path

    link = find("li[data-tier='#{rare}'] a")
    page.execute_script("arguments[0].scrollIntoView({ block: 'center' })", link)
    link.click

    expect(page).to have_current_path(card_path(reading))
    expect(page).to have_css("[data-foil-card] h1", text: "裏を見る")
    expect(page).to have_link("記事を読む")
    box = page.evaluate_script(<<~JS)
      (() => {
        const r = document.querySelector("[data-foil-card]").getBoundingClientRect()
        const read = Array.from(document.querySelectorAll("p")).find((p) => p.textContent.includes("に読了") && p.getClientRects().length > 0).getBoundingClientRect()
        return { left: r.left, right: r.right, width: r.width, height: r.height, bottom: read.bottom, tabTop: document.querySelector("nav[aria-label='タブバー']").getBoundingClientRect().top }
      })()
    JS
    expect(box["width"]).to be_within(1).of(viewport_width - 32), "カードは横いっぱい（左右の余白だけ空ける）"
    expect(box["height"]).to be_within(1).of(box["width"] * 4 / 3), "3:4"
    expect(box["bottom"]).to be <= box["tabTop"], "カードと読了日がタブバーに隠れる"
    expect(page.evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth")).to be(true), "横スクロールが出ている"
    small = page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll("a, button")).filter(el => el.getClientRects().length > 0).map(el => {
        const r = el.getBoundingClientRect();
        return [el.textContent.trim() || el.getAttribute("aria-label"), Math.round(r.width), Math.round(r.height)];
      }).filter(([, w, h]) => w < 44 || h < 44)
    JS
    expect(small).to be_empty, "44px 未満のタップ領域: #{small.inspect}"
    screenshot!("card")

    click_on "図鑑へ戻る"
    expect(page).to have_current_path(collection_path)
    expect(page).to have_css("li[data-tier='#{rare}']")
    in_view = page.evaluate_script("(() => { const r = document.querySelector(\"li[data-tier='#{rare}']\").getBoundingClientRect(); return r.top >= 0 && r.bottom <= window.innerHeight })()")
    expect(in_view).to be(true), "図鑑の先頭に戻ってしまい、見ていたカードが画面の外"
  end

  it "タグの列で絞ると、そのタグのカードだけが並び、拡大したカードの下にタグが出て、図鑑へ戻ると同じ絞り込みに戻る" do
    noon = Time.zone.local(2026, 11, 6, reset_hour) + 8.hours
    long = "Supercalifragilisticexpialidocious" * 3
    tagged = { "Rails の記事" => [ "Ruby on Rails", "Hotwire", "Go", long ], "Ruby の記事" => %w[Ruby], "AWS の記事" => %w[AWS Terraform], "SQLite の記事" => [ "SQLite", "Ruby on Rails" ] }
    readings = tagged.each_with_index.map do |(title, names), i|
      card(title: title, completed_at: noon - i.hours, image_url: i.even? ? sample_image_path : nil).tap { |reading| reading.article.tag_with!(names) }
    end
    card(title: "タグの無い記事", completed_at: noon - 5.hours)
    travel_to(noon) do
      sign_in
      visit collection_path

      chips = find("nav[aria-label='タグ']")
      expect(chips.all("a").map { |a| a.text.squish }.first(2)).to eq([ "すべて", "Ruby on Rails 2" ])
      expect(page).to have_css("li[data-tier]", count: 5)
      chips.click_link("Ruby on Rails")

      expect(page).to have_css("li[data-tier]", count: 2)
      expect(page.all("li[data-tier] h3").map(&:text)).to eq([ "Rails の記事", "SQLite の記事" ])
      expect(page).to have_text("5 枚", normalize_ws: true)
      expect(page.evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth")).to be(true), "横スクロールが出ている"
      small = page.evaluate_script(<<~JS)
        Array.from(document.querySelectorAll("nav[aria-label='タグ'] a")).map(el => {
          const r = el.getBoundingClientRect();
          return [el.textContent.trim(), Math.round(r.width), Math.round(r.height)];
        }).filter(([, w, h]) => w < 44 || h < 44)
      JS
      expect(small).to be_empty, "44px 未満のタップ領域: #{small.inspect}"
      screenshot!("tag-filter")

      find("li##{ActionView::RecordIdentifier.dom_id(readings.first, :card)} a").click
      list = find("ul[aria-label='タグ']")
      expect(list.all("a").map { |a| a.text.squish }).to eq([ "Go", "Hotwire", "Ruby on Rails", long ])
      box = page.evaluate_script(<<~JS)
        (() => ({ bottom: document.querySelector("ul[aria-label='タグ']").getBoundingClientRect().bottom,
                  tabTop: document.querySelector("nav[aria-label='タブバー']").getBoundingClientRect().top }))()
      JS
      expect(box["bottom"]).to be <= box["tabTop"], "タグがタブバーに隠れる"
      expect(page.evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth")).to be(true), "長いタグで横スクロールが出ている"
      small = page.evaluate_script(<<~JS)
        Array.from(document.querySelectorAll("ul[aria-label='タグ'] a")).map(el => {
          const r = el.getBoundingClientRect();
          return [el.textContent.trim(), Math.round(r.width), Math.round(r.height)];
        }).filter(([, w, h]) => w < 44 || h < 44)
      JS
      expect(small).to be_empty, "44px 未満のタップ領域: #{small.inspect}"
      screenshot!("card-tags")

      click_on "図鑑へ戻る"
      expect(page).to have_css("li[data-tier]", count: 2)
      expect(find("nav[aria-label='タグ'] a[aria-current='page']").text.squish).to eq("Ruby on Rails 2")

      find("nav[aria-label='タグ']").click_link("すべて")
      expect(page).to have_css("li[data-tier]", count: 5)

      visit card_path(readings.first)
      find("ul[aria-label='タグ']").click_link("Hotwire")
      expect(page).to have_css("li[data-tier]", count: 1)
      expect(find("nav[aria-label='タグ'] a[aria-current='page']").text.squish).to eq("Hotwire 1")
    end
  end

  it "横向き（844×390）でも、拡大したカードのタグは縦に送るとタブバーより上に出て、横スクロールが無い", landscape: true do
    reading = card(title: "横向きでタグを見る記事", completed_at: 1.hour.ago, image_url: sample_image_path)
    reading.article.tag_with!([ "Ruby on Rails", "Hotwire", "Go" ])
    sign_in
    visit card_path(reading)

    page.execute_script("window.scrollTo(0, document.documentElement.scrollHeight)")
    box = page.evaluate_script(<<~JS)
      (() => ({ bottom: document.querySelector("ul[aria-label='タグ']").getBoundingClientRect().bottom,
                tabTop: document.querySelector("nav[aria-label='タブバー']").getBoundingClientRect().top }))()
    JS
    expect(box["bottom"]).to be <= box["tabTop"], "縦に送ってもタグがタブバーに隠れる"
    expect(page.evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth")).to be(true), "横スクロールが出ている"
    screenshot!("card-tags-landscape")
  end

  it "0 枚なら空状態" do
    sign_in
    visit collection_path

    expect(page).to have_css("h1", text: "図鑑")
    expect(page).to have_text("まだカードはありません。")
    expect(page).to have_no_css("li[data-tier]")
    screenshot!("empty")
  end
end
