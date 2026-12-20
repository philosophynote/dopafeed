RSpec.describe "Swipe", type: :system do
  let(:now) { Time.current }
  let(:dismiss_ratio) { Dopamine.settings.dig(:swipe, :dismiss_threshold_ratio) }

  it "行を左へ閾値の先まで引いて離すと、行が消えてトーストが出て未読数が減り、「元に戻す」で戻る" do
    create(:article, title: "上の記事", published_at: now - 1.hour)
    create(:article, title: "引く記事", published_at: now - 2.hours)
    sign_in
    width = card_width("引く記事")

    drag_card("引く記事", from: [ width / 2, 40 ], to: [ width / 2 - width * dismiss_ratio * 0.5, 40 ])
    expect(settled_shift("引く記事")).to eq(0)
    expect(page).to have_no_css("#toast [data-controller='toast']")
    expect(Article.find_by!(title: "引く記事")).not_to be_dismissed
    expect(Reading.count).to eq(0)

    drag_card("引く記事", from: [ width / 2, 40 ], to: [ width / 2 - width * dismiss_ratio * 1.3, 40 ], release: false)
    expect(card_shift("引く記事")).to be < 0
    expect(rail_opacity("引く記事")).to eq(1)
    expect(swipe_rail("引く記事")[:class]).to include("swipe-armed")
    expect(page.evaluate_script('JSON.parse(sessionStorage.getItem("sfx-log") || "[]")')).to eq([ "swipe" ])
    screenshot!("read-mode-delete-armed")
    drag_card("引く記事", from: [ width / 2, 40 ], to: [ width / 2 - width * dismiss_ratio * 1.5, 40 ], down: false)

    expect(page).to have_css("#toast [data-controller='toast']", text: "1 件を削除しました")
    expect(page).to have_no_css("article", text: "引く記事")
    expect(page).to have_css("[data-unread-badge]", text: "1")
    expect(Article.find_by!(title: "引く記事")).to be_dismissed
    expect(Reading.count).to eq(0)
    screenshot!("read-mode-deleted")

    find("#toast").click_on("元に戻す")
    expect(page).to have_css("article", count: 2)
    expect(all("article h2").map(&:text)).to eq(%w[上の記事 引く記事])
    expect(Article.find_by!(title: "引く記事")).not_to be_dismissed
  end

  it "トーストが出ている間は、一覧をスクロールしきると最後の行がトーストの上に出る" do
    create_list(:article, 12)
    create(:article, title: "最後の記事", published_at: Time.zone.local(2026, 9, 1))
    sign_in

    delete_row(Article.order(published_at: :desc).first.title)
    toast = find("#toast [data-controller='toast']")
    page.execute_script("window.scrollTo(0, document.documentElement.scrollHeight)")

    last_bottom = find("article", text: "最後の記事").evaluate_script("this.getBoundingClientRect().bottom")
    expect(last_bottom).to be <= toast.evaluate_script("this.getBoundingClientRect().top")
  end

  it "前の行のトーストが出ている間に次の行が送れなかったら、前の行の「元に戻す」は押せる" do
    create(:article, title: "一枚目", published_at: now - 1.hour)
    create(:article, title: "二枚目", published_at: now - 2.hours)
    calls = 0
    allow_any_instance_of(DismissalsController).to receive(:create).and_wrap_original do |original, *args|
      calls += 1
      calls == 2 ? original.receiver.head(:service_unavailable) : original.call(*args)
    end
    sign_in

    delete_row("一枚目")
    first = Article.find_by!(title: "一枚目")
    expect(page).to have_css("#toast form[action='#{article_dismissal_path(first)}']")
    delete_row("二枚目")
    page.document.synchronize { raise Capybara::ElementNotFound, "二枚目の送信が終わらない" unless calls == 2 && page.has_no_css?("form[aria-busy]", visible: :all, wait: 0) }

    find("#toast").click_on("元に戻す")
    expect(page).to have_css("article", count: 2)
    expect(page).to have_no_css("#toast [data-controller='toast']")
    expect(first.reload).not_to be_dismissed
    expect(Article.find_by!(title: "二枚目")).not_to be_dismissed
  end

  it "「元に戻す」が送れなかったらトーストが残り、もう一度押せば戻る" do
    create(:article, title: "戻す記事", published_at: now - 1.hour)
    calls = 0
    allow_any_instance_of(DismissalsController).to receive(:destroy).and_wrap_original do |original, *args|
      calls += 1
      calls == 1 ? original.receiver.head(:service_unavailable) : original.call(*args)
    end
    sign_in

    delete_row("戻す記事")
    find("#toast").click_on("元に戻す")
    expect(page).to have_css("#toast [data-controller='toast']", text: "1 件を削除しました")
    expect(page).to have_no_css("article", text: "戻す記事")
    expect(Article.find_by(title: "戻す記事")).to be_dismissed

    find("#toast").click_on("元に戻す")
    expect(page).to have_css("article", text: "戻す記事")
    expect(page).to have_no_css("#toast [data-controller='toast']")
    expect(Article.find_by(title: "戻す記事")).not_to be_dismissed
  end

  it "ブラウザが合成した click（指で押したとき）でも、「元に戻す」で行が戻る" do
    create(:article, title: "上の記事", published_at: now - 1.hour)
    create(:article, title: "戻す記事", published_at: now - 2.hours)
    sign_in

    delete_row("戻す記事")
    toast = find("#toast [data-controller='toast']", text: "1 件を削除しました")
    native_click(toast.find_button("元に戻す"))

    expect(page).to have_css("article", count: 2)
    expect(all("article h2").map(&:text)).to eq(%w[上の記事 戻す記事])
    expect(page).to have_no_css("#toast [data-controller='toast']")
    expect(Article.find_by(title: "戻す記事")).not_to be_dismissed
  end

  it "トーストは yml の toast.visible_seconds が経つと消え、消えた後も記録は残る" do
    allow(Dopamine).to receive(:settings).and_return(Dopamine.settings.deep_merge(toast: { visible_seconds: 1 }))
    create(:article, title: "消す記事", published_at: now - 1.hour)
    sign_in

    delete_row("消す記事")
    expect(page).to have_css("#toast [data-controller='toast']", text: "1 件を削除しました")

    expect(page).to have_no_css("#toast [data-controller='toast']", wait: 5)
    expect(page).to have_no_css("article", text: "消す記事")
    expect(Article.find_by(title: "消す記事")).to be_dismissed
  end

  it "閾値に届かずに離すと戻り、縦の動きと左端からの触りは拾わない" do
    create(:article, title: "戻る記事", published_at: now - 1.hour)
    sign_in
    width = card_width("戻る記事")

    drag_card("戻る記事", from: [ width / 2, 40 ], to: [ width / 2 + width * dismiss_ratio * 0.5, 40 ], slow: true)
    expect(page).to have_css("article", text: "戻る記事")
    expect(settled_shift("戻る記事")).to eq(0)
    expect(rail_opacity("戻る記事", "saveRail")).to eq(0)

    read_button = find("article", text: "戻る記事").find_button("読む")
    drag_card("戻る記事", from: [ width / 2, 40 ], to: [ width / 2 + width * dismiss_ratio * 0.6, 40 ], on: read_button, release: false, slow: true)
    expect(card_shift("戻る記事")).to be > 0
    read_button.execute_script(<<~JS)
      const rect = this.getBoundingClientRect()
      this.dispatchEvent(new PointerEvent("pointerup", { bubbles: true, pointerId: 7, pointerType: "touch", isPrimary: true, clientX: rect.left + 40, clientY: rect.top + 40 }))
    JS
    expect(settled_shift("戻る記事")).to eq(0)
    page.execute_script("window.__submits = 0; document.addEventListener('turbo:submit-start', () => window.__submits++)")
    read_button.execute_script("this.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, detail: 1 }))")
    expect(page).to have_no_link("記事に遷移")
    expect(Article.find_by(title: "戻る記事").reading).to be_nil

    drag_card("戻る記事", from: [ width / 2, 20 ], to: [ width / 2 + 30, 160 ])
    expect(settled_shift("戻る記事")).to eq(0)

    # 画面の左端（iOS の「戻る」の帯）から始まった触りは拾わない。カードの左端は画面から 16px なので x = -10 が画面の 6px
    drag_card("戻る記事", from: [ -10, 40 ], to: [ -10 + width * dismiss_ratio * 1.5, 40 ])
    expect(settled_shift("戻る記事")).to eq(0)

    expect(page).to have_css("article", count: 1)
    expect(Article.find_by(title: "戻る記事")).not_to be_bookmarked
  end

  context "yml に swipe.flick_velocity・swipe.flick_window_ms・swipe.flick_min_px がある" do
    let(:flick_velocity) { 0.5 }
    let(:flick_min_px) { 30 }

    before do
      allow(Dopamine).to receive(:settings).and_return(
        Dopamine.settings.deep_merge(swipe: { flick_velocity: flick_velocity, flick_window_ms: 100, flick_min_px: flick_min_px })
      )
    end

    it "速く払えば閾値の手前で離しても流れて消える。ゆっくり引く・止めてから離す・払って戻す・少し滑らせる・取り上げられると戻る" do
      create(:article, title: "払う記事", published_at: now - 1.hour)
      create(:article, title: "迷う記事", published_at: now - 2.hours)
      sign_in
      width = card_width("迷う記事")
      short = width * dismiss_ratio * 0.6
      # ゆっくり引く手の速さが閾値を下回り、払う手（30ms）が上回っていなければ、この spec は払いと区別できない
      expect(short / SystemSwipe::SLOW_DRAG_MS).to be < flick_velocity
      expect(short / 100.0).to be > flick_velocity

      drag_card("迷う記事", from: [ width / 2, 40 ], to: [ width / 2 + short, 40 ], slow: true)
      expect(settled_shift("迷う記事")).to eq(0)
      # 同じ向きでも遅ければ戻る（離す直前の 100ms に動きが 2 つ以上ある）
      drag_card("迷う記事", from: [ width / 2, 40 ], to: [ width / 2 + short, 40 ], steps: 12, slow: true)
      expect(settled_shift("迷う記事")).to eq(0)

      # 速く引いてから止めて離す（離す前の 0.3 秒は動いていない）
      drag_card("迷う記事", from: [ width / 2, 40 ], to: [ width / 2 + short, 40 ], release: false, ms: 30, steps: 3)
      sleep 0.3
      drag_card("迷う記事", from: [ width / 2, 40 ], to: [ width / 2, 40 ], steps: 0, down: false)
      expect(settled_shift("迷う記事")).to eq(0)

      # 右へゆっくり引いてから、左へ速く戻しながら離す（払った向きと引いた向きが逆）
      drag_card("迷う記事", from: [ width / 2, 40 ], to: [ width / 2 + short, 40 ], release: false, slow: true)
      drag_card("迷う記事", from: [ width / 2, 40 ], to: [ width / 2 - short / 2, 40 ], down: false, ms: 30, steps: 3)
      expect(settled_shift("迷う記事")).to eq(0)

      # 右へ速く払ってから、離す直前に少し左へ戻す（直前の 100ms の平均はまだ右向き）
      page.evaluate_async_script(<<~JS, find("article", text: "迷う記事").native, width / 2, short)
        const [card, x, short, done] = arguments
        const rect = card.getBoundingClientRect()
        const fire = (type, dx) => card.dispatchEvent(new PointerEvent(type, {
          bubbles: true, cancelable: true, pointerId: 7, pointerType: "touch", isPrimary: true, button: type === "pointermove" ? -1 : 0, buttons: 1,
          clientX: rect.left + x + dx, clientY: rect.top + 40
        }))
        fire("pointerdown", 0)
        setTimeout(() => fire("pointermove", short / 2), 10)
        setTimeout(() => fire("pointermove", short), 20)
        setTimeout(() => fire("pointermove", short - 10), 30)
        setTimeout(() => { fire("pointerup", short - 10); done() }, 35)
      JS
      expect(settled_shift("迷う記事")).to eq(0)

      # 横と決まる幅は越えたが flick_min_px に届かない速い滑り（タップのつもりの指）
      drag_card("迷う記事", from: [ width / 2, 40 ], to: [ width / 2 + (flick_min_px - 8), 40 ], ms: 20, steps: 2)
      expect(settled_shift("迷う記事")).to eq(0)

      # 速く払っている途中で取り上げられたら、閾値の手前なので戻る（取り上げでは払いを見ない）
      drag_card("迷う記事", from: [ width / 2, 40 ], to: [ width / 2 + short, 40 ], release: :cancel, ms: 30, steps: 3)
      expect(settled_shift("迷う記事")).to eq(0)
      expect(Article.find_by(title: "迷う記事")).not_to be_bookmarked

      drag_card("払う記事", from: [ width / 2, 40 ], to: [ width / 2 + short, 40 ], ms: 30, steps: 3)
      expect(page).to have_css("#toast [data-controller='toast']", text: "1 件を保存しました")
      expect(page).to have_no_css("article", text: "払う記事")
      expect(Article.find_by(title: "払う記事")).to be_bookmarked
      expect(page).to have_css("article", count: 1)
    end
  end

  it "yml に swipe.flick_velocity か swipe.flick_window_ms が無ければ、速く払っても閾値の手前では戻る" do
    allow(Dopamine).to receive(:settings).and_return(Dopamine.settings.deep_merge(swipe: { flick_velocity: 0.5, flick_window_ms: nil }))
    create(:article, title: "戻る記事", published_at: now - 1.hour)
    sign_in
    width = card_width("戻る記事")

    drag_card("戻る記事", from: [ width / 2, 40 ], to: [ width / 2 + width * dismiss_ratio * 0.6, 40 ], ms: 30, steps: 3)

    expect(settled_shift("戻る記事")).to eq(0)
    expect(Article.find_by(title: "戻る記事")).not_to be_bookmarked
  end

  it "引いている途中で指を取り上げられても（pointercancel）、閾値を越えていれば流れて消え、手前なら戻る。縦に動いた指の取り上げは何もしない" do
    create(:article, title: "取り上げられた記事", published_at: now - 1.hour)
    create(:article, title: "引きかけの記事", published_at: now - 2.hours)
    sign_in
    width = card_width("引きかけの記事")

    drag_card("引きかけの記事", from: [ width / 2, 20 ], to: [ width / 2 + 30, 160 ], release: :cancel)
    expect(settled_shift("引きかけの記事")).to eq(0)
    drag_card("引きかけの記事", from: [ width / 2, 40 ], to: [ width / 2 + width * dismiss_ratio * 0.5, 40 ], release: :cancel, slow: true)
    expect(settled_shift("引きかけの記事")).to eq(0)
    expect(Article.find_by(title: "引きかけの記事")).not_to be_bookmarked

    drag_card("取り上げられた記事", from: [ width / 2, 40 ], to: [ width / 2 + width * dismiss_ratio * 1.3, 40 ], release: :cancel, slow: true)
    expect(page).to have_css("#toast [data-controller='toast']", text: "1 件を保存しました")
    expect(page).to have_no_css("article", text: "取り上げられた記事")
    expect(Article.find_by(title: "取り上げられた記事")).to be_bookmarked
  end

  it "続けざまに 2 本消しても両方消える（送信は 1 本ずつ）。トーストは後のものに置き換わって 1 枚だけ" do
    create(:article, title: "一枚目", published_at: now - 1.hour)
    create(:article, title: "二枚目", published_at: now - 2.hours)
    sign_in

    delete_row("一枚目")
    delete_row("二枚目")

    # 残るトーストは 1 枚で、「元に戻す」は後に消した行を戻す。二枚目の応答が届いた印なので、記録を見る前に待つ
    second = Article.find_by!(title: "二枚目")
    expect(page).to have_css("#toast form[action='#{article_dismissal_path(second)}']", count: 1)
    expect(page).to have_css("#toast [data-controller='toast']", text: "1 件を削除しました", count: 1)
    expect(page).to have_no_css("article")
    expect(page).to have_no_css("[data-unread-badge]")
    expect(Article.where.not(dismissed_at: nil).count).to eq(2)
    expect(page).to have_text("全部読んだ。")
  end

  it "前の行の取り消しを、次に消した行の応答待ちの間に押しても、次の行の送信は止まらない（送らずに次のトーストへ置き換わる）" do
    create(:article, title: "一枚目", published_at: now - 1.hour)
    create(:article, title: "二枚目", published_at: now - 2.hours)
    allow_any_instance_of(DismissalsController).to receive(:create).and_wrap_original do |original, *args|
      sleep 1
      original.call(*args)
    end
    sign_in

    delete_row("一枚目")
    first = Article.find_by!(title: "一枚目")
    expect(page).to have_css("#toast form[action='#{article_dismissal_path(first)}']")
    page.execute_script("window.__starts = 0; document.addEventListener('turbo:submit-start', () => window.__starts++)")
    delete_row("二枚目")
    # 二枚目の送信が始まってから押す（始まる前に押せば、列の先に並ぶ一枚目の取り消しが先に届くのが正しい）
    page.document.synchronize { raise Capybara::ElementNotFound, "二枚目の送信が始まらない" unless page.evaluate_script("window.__starts") >= 1 }
    # 応答が描かれる時刻は submit-end より後で決まらない（CI では取り消しの順番が先に来た）。描くのを遅らせて、その遅い側を毎回通す
    page.execute_script(<<~JS)
      document.addEventListener("turbo:before-stream-render", (event) => {
        const render = event.detail.render
        event.detail.render = (stream) => new Promise((resolve) => setTimeout(() => resolve(render(stream)), 300))
      })
    JS
    find("#toast").click_on("元に戻す")

    second = Article.find_by!(title: "二枚目")
    expect(page).to have_css("#toast form[action='#{article_dismissal_path(second)}']")
    expect(page).to have_no_css("article")
    expect(second.reload).to be_dismissed
    expect(first.reload).to be_dismissed
  end

  it "二枚目の送信が一枚目のトーストより先に始まっても、一枚目の取り消しを二枚目の応答待ちに押せば送らない" do
    create(:article, title: "一枚目", published_at: now - 1.hour)
    create(:article, title: "二枚目", published_at: now - 2.hours)
    calls = 0
    allow_any_instance_of(DismissalsController).to receive(:create).and_wrap_original do |original, *args|
      calls += 1
      sleep 1.5 if calls == 2
      original.call(*args)
    end
    sign_in
    # 応答を描くのを遅らせ、一枚目のトーストが出る前に二枚目の送信を始めさせる
    page.execute_script(<<~JS)
      document.addEventListener("turbo:before-stream-render", (event) => {
        const render = event.detail.render
        event.detail.render = (stream) => new Promise((resolve) => setTimeout(() => resolve(render(stream)), 500))
      })
    JS

    delete_row("一枚目")
    delete_row("二枚目")
    first = Article.find_by!(title: "一枚目")
    find("#toast form[action='#{article_dismissal_path(first)}']").click_on("元に戻す")

    second = Article.find_by!(title: "二枚目")
    expect(page).to have_css("#toast form[action='#{article_dismissal_path(second)}']")
    expect(page).to have_no_css("article")
    expect(second.reload).to be_dismissed
    expect(first.reload).to be_dismissed
  end

  it "「元に戻す」の応答を待つ間に画面を離れて戻っても、次の削除は待たされずに送れる" do
    allow(Dopamine).to receive(:settings).and_return(Dopamine.settings.deep_merge(swipe: { submit_timeout_seconds: 30 }))
    create(:article, title: "消した記事", published_at: now - 1.hour)
    create(:article, title: "次の記事", published_at: now - 2.hours)
    sign_in

    delete_row("消した記事")
    toast = find("#toast [data-controller='toast']", text: "1 件を削除しました")
    # POST（取り消しの DELETE も form は POST）だけ応答も中断も返さない fetch にして、取り消しを送信中のまま設定へ移る
    page.execute_script(<<~JS)
      window.__fetch = window.fetch
      window.fetch = (url, options) => (options?.method || "GET").toUpperCase() === "POST" ? new Promise(() => {}) : window.__fetch(url, options)
    JS
    toast.click_on("元に戻す")
    expect(page).to have_css("#toast form[aria-busy='true']", visible: :all)
    open_settings_from_main
    expect(page).to have_css("h1", text: "設定")
    click_on "戻る"
    expect(page).to have_css("article", text: "次の記事")

    page.execute_script("window.fetch = window.__fetch")
    delete_row("次の記事")
    # 列が取り消しの待ちの上限（30 秒）まで止まっていれば、ここで待ちきれない
    expect(page).to have_text("1 件を削除しました", wait: 5)
    expect(Article.find_by(title: "次の記事")).to be_dismissed
  end

  it "流れ出した行をもう一度引いても送信は 1 本" do
    create(:article, title: "二度引く記事", published_at: now - 1.hour)
    create(:article, title: "残る記事", published_at: now - 2.hours)
    sign_in
    # 応答の描画を遅らせ、流れ出した行がまだ画面にある間にもう一度引く
    page.execute_script(<<~JS)
      window.__starts = 0
      document.addEventListener("turbo:submit-start", () => window.__starts++)
      document.addEventListener("turbo:before-stream-render", (event) => {
        const render = event.detail.render
        event.detail.render = (stream) => new Promise((resolve) => setTimeout(() => resolve(render(stream)), 500))
      })
    JS

    delete_row("二度引く記事")
    delete_row("二度引く記事")

    expect(page).to have_css("#toast [data-controller='toast'][data-toast-swipe-value='1']")
    expect(page).to have_css("article", count: 1)
    expect(page.evaluate_script("window.__starts")).to eq(1)
  end

  it "保存の応答が待ちの上限を越えて戻った行は、先の送信が届くまで逆へ払い直せない。届けば保存だけが入る" do
    allow(Dopamine).to receive(:settings).and_return(Dopamine.settings.deep_merge(swipe: { submit_timeout_seconds: 1 }))
    create(:article, title: "一本目", published_at: now - 1.hour)
    create(:article, title: "二本目", published_at: now - 2.hours)
    sign_in
    page.execute_script(<<~JS)
      const original = window.fetch
      window.fetch = (url, options) => (options?.method || "GET").toUpperCase() === "POST"
        ? new Promise((resolve) => setTimeout(() => resolve(original(url, options)), 2500))
        : original(url, options)
    JS

    save_row("一本目")
    expect(page).to have_css("article", text: "一本目", wait: 2)
    expect(page).to have_no_css("li.swipe-active")
    width = card_width("一本目")
    drag_card("一本目", from: [ width * 0.8, 40 ], to: [ width * 0.8 - width * dismiss_ratio * 1.3, 40 ], release: false)
    expect(card_shift("一本目")).to eq(0)
    drag_card("一本目", from: [ width * 0.8, 40 ], to: [ width * 0.8 - width * dismiss_ratio * 1.4, 40 ], down: false)

    expect(page).to have_no_css("article", text: "一本目", wait: 5)
    expect(Article.find_by!(title: "一本目")).to be_bookmarked
    expect(Article.find_by!(title: "一本目")).not_to be_dismissed
  end

  it "送れなかったら行が戻り、もう一度払える" do
    create(:article, title: "圏外の記事", published_at: now - 1.hour)
    sign_in

    page.execute_script(<<~JS)
      window.__fetch = window.fetch
      window.fetch = () => Promise.reject(new TypeError("offline"))
      window.__ends = 0
      document.addEventListener("turbo:submit-end", () => window.__ends++)
    JS
    delete_row("圏外の記事")
    page.document.synchronize { raise Capybara::ElementNotFound, "送信が終わらない" unless page.evaluate_script("window.__ends") >= 1 }
    expect(page).to have_css("article", text: "圏外の記事")
    expect(page).to have_no_css("li.swipe-active")
    expect(Article.find_by(title: "圏外の記事")).not_to be_dismissed

    page.execute_script("window.fetch = window.__fetch")
    delete_row("圏外の記事")
    expect(page).to have_text("1 件を削除しました")
    expect(Article.find_by(title: "圏外の記事")).to be_dismissed
  end

  it "削除の応答を待つ間に画面を離れて戻っても、次の削除は送れる" do
    create(:article, title: "待たせる記事", published_at: now - 1.hour)
    create(:article, title: "次の記事", published_at: now - 2.hours)
    sign_in

    # POST だけ応答も中断も返さない fetch にして、送信中のまま Turbo で設定へ移る（画面の移動は GET なので通す）
    page.execute_script(<<~JS)
      window.__fetch = window.fetch
      window.fetch = (url, options) => (options?.method || "GET").toUpperCase() === "POST" ? new Promise(() => {}) : window.__fetch(url, options)
    JS
    delete_row("待たせる記事")
    # 送信が始まる（Turbo が form に aria-busy を付ける）のを待ってから離れる
    expect(page).to have_css("form[aria-busy='true']", visible: :all)
    open_settings_from_main
    expect(page).to have_css("h1", text: "設定")
    click_on "戻る"
    expect(page).to have_css("article", text: "次の記事")

    page.execute_script("window.fetch = window.__fetch")
    delete_row("次の記事")
    expect(page).to have_text("1 件を削除しました")
    expect(Article.find_by(title: "次の記事")).to be_dismissed
  end

  it "引いて戻した直後の click は送らず、次に触れて離せば 1 本だけ送って行を広げる" do
    create(:article, title: "迷う記事", published_at: now - 1.hour)
    sign_in
    width = card_width("迷う記事")
    read_button = find("article", text: "迷う記事").find_button("読む")

    drag_card("迷う記事", from: [ width / 2, 40 ], to: [ width / 2 + width * dismiss_ratio * 0.5, 40 ], on: read_button, slow: true)
    expect(settled_shift("迷う記事")).to eq(0)
    page.execute_script("window.__submits = 0; document.addEventListener('turbo:submit-start', () => window.__submits++)")
    click = "this.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, detail: 1 }))"
    read_button.execute_script(click)

    read_button.execute_script("this.dispatchEvent(new PointerEvent('pointerdown', { bubbles: true, pointerId: 8, isPrimary: true, button: 0, clientX: 200, clientY: 10 }))")
    read_button.execute_script(click)
    expect(page).to have_link("記事に遷移")
    expect(page.evaluate_script("window.__submits")).to eq(1)
  end

  it "続けて 2 回押しても送信は 1 本。送れなかったらもう一度押して広げられる" do
    article = create(:article, title: "押す記事", published_at: now - 1.hour)
    sign_in
    read_button = find("article", text: "押す記事").find_button("読む")

    page.execute_script("window.__fetch = window.fetch; window.fetch = () => Promise.reject(new TypeError('offline'))")
    read_button.execute_script("this.click()")
    expect(page).to have_no_css("form[aria-busy='true']", visible: :all)
    expect(article.reload.reading).to be_nil

    page.execute_script(<<~JS)
      window.fetch = window.__fetch
      window.__submits = 0
      document.addEventListener("turbo:submit-start", () => window.__submits++)
    JS
    read_button.execute_script("this.click(); this.click()")
    expect(page).to have_link("記事に遷移", count: 1)
    expect(page.evaluate_script("window.__submits")).to eq(1)
    expect(article.reload.reading).to be_present
  end

  it "「読む」の応答が来ないまま待ちの上限を過ぎたら送信を止め、押し直して読める" do
    short = Dopamine.settings.deep_dup
    short[:swipe][:submit_timeout_seconds] = 1
    allow(Dopamine).to receive(:settings).and_return(short)
    article = create(:article, title: "待つ記事", published_at: now - 1.hour)
    sign_in
    read_button = find("article", text: "待つ記事").find_button("読む")

    # POST だけ応答を返さず、中断されたら AbortError で終わる fetch（圏外で返事が来ない状態）
    page.execute_script(<<~JS)
      window.__fetch = window.fetch
      window.fetch = (url, options) => (options?.method || "GET").toUpperCase() === "POST"
        ? new Promise((_, reject) => options.signal.addEventListener("abort", () => reject(new DOMException("aborted", "AbortError"))))
        : window.__fetch(url, options)
    JS
    read_button.execute_script("this.click()")
    expect(page).to have_css("button[data-swipe-target='read'][disabled]", visible: :all)
    expect(page).to have_no_css("button[data-swipe-target='read'][disabled]", visible: :all, wait: 5)

    page.execute_script("window.fetch = window.__fetch")
    read_button.execute_script("this.click()")
    expect(page).to have_link("記事に遷移")
    expect(article.reload.reading).to be_present
  end

  it "広がった行も見出しの上から右へ引けて、動くのは行だけ。広げた欄は動かず、離すと行ごと消える" do
    create(:article, title: "広げた記事", summary: "・広げた要約", published_at: now - 1.hour)
    sign_in
    find("article", text: "広げた記事").find_button("読む").execute_script("this.click()")
    expect(page).to have_link("記事に遷移")
    width = card_width("広げた記事")
    detail_left = page.evaluate_script("document.querySelector('[data-swipe-target=detail]').getBoundingClientRect().left")
    rail_height = find("article", text: "広げた記事").evaluate_script("this.parentElement.querySelector('[data-swipe-target=saveRail]').getBoundingClientRect().height")

    drag_card("広げた記事", from: [ width / 2, 30 ], to: [ width / 2 + width * dismiss_ratio * 0.6, 30 ], release: false, slow: true)
    expect(card_shift("広げた記事")).to be > 0
    expect(page.evaluate_script("document.querySelector('[data-swipe-target=detail]').getBoundingClientRect().left")).to eq(detail_left)
    expect(rail_height).to be <= find("article", text: "広げた記事").evaluate_script("this.getBoundingClientRect().height")
    page.execute_script(<<~JS)
      const card = document.querySelector("article")
      const rect = card.getBoundingClientRect()
      card.dispatchEvent(new PointerEvent("pointerup", { bubbles: true, pointerId: 7, pointerType: "touch", isPrimary: true, clientX: rect.left + 10, clientY: rect.top + 30 }))
    JS
    expect(settled_shift("広げた記事")).to eq(0)

    drag_card("広げた記事", from: [ width / 2, 30 ], to: [ width / 2 + width * dismiss_ratio * 1.5, 30 ])
    expect(page).to have_text("1 件を保存しました")
    expect(page).to have_no_link("記事に遷移")
  end
end
