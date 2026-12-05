RSpec.describe "Milestones in read mode", type: :system do
  let(:now) { Time.current }
  let(:small) { Dopamine.settings.dig(:delete_mode, :combo_small_every) }
  let(:large) { Dopamine.settings.dig(:delete_mode, :combo_large_every) }

  before do
    12.times { |i| create(:article, title: "記事#{format("%02d", i + 1)}", published_at: now - (i + 1).hours) }
  end

  def sfx_log
    page.evaluate_script('JSON.parse(sessionStorage.getItem("sfx-log") || "[]")')
  end

  def cheer
    find("[data-milestone-target='cheer']", visible: :all)
  end

  def burst
    find("[data-milestone-target='burst']", visible: :all)
  end

  def title(n) = format("記事%02d", n)

  def with_milestones(small:, large:)
    settings = Dopamine.settings.deep_merge(delete_mode: { combo_small_every: small, combo_large_every: large })
    allow(Dopamine).to receive(:settings).and_return(settings)
  end

  def wait_for_flow
    expect(page).to have_css("[data-flow-mode]")
    page.evaluate_async_script("requestAnimationFrame(() => requestAnimationFrame(arguments[0]))")
  end

  def scroll_past(title)
    page.execute_script(<<~JS, title)
      const row = [...document.querySelectorAll(".swipe-list > li")].find((li) => li.textContent.includes(arguments[0]))
      window.scrollTo(0, window.scrollY + row.getBoundingClientRect().bottom + 1)
    JS
  end

  # 前の行の応答（跡への差し替え）を待ってから次を払う。最後の行は待たない。節目の文字は 1 秒ほどで消えるので、離した直後に確かめる
  def delete_rows(*numbers) = swipe_rows(numbers) { |n| delete_row(title(n)) }
  def save_rows(*numbers) = swipe_rows(numbers) { |n| save_row(title(n)) }

  def swipe_rows(numbers)
    numbers.each_with_index do |n, i|
      yield n
      wait_until_swiped(n) if i < numbers.size - 1
    end
  end

  def wait_until_swiped(*numbers)
    numbers.each { |n| expect(page).to have_css("li#article_#{Article.find_by!(title: title(n)).id}[hidden]", visible: :all) }
  end

  it "読むモードで払った数が yml の節目（5 で Good!、10 で Great!）に届くと、画面に文字が弾んで消え、Great! では火花が散る。一覧の位置は動かない" do
    expect([ small, large ]).to eq([ 5, 10 ])
    sign_in
    list_top = find("section[aria-label='記事']").evaluate_script("this.getBoundingClientRect().top")

    delete_rows(*1..4)
    wait_until_swiped(4)
    expect(cheer.text(:all)).to eq("")
    expect(sfx_log).not_to include("combo_nice")

    delete_rows(5)
    expect(cheer).to have_text("Good!")
    wait_until_swiped(5)
    expect(cheer[:class]).to include("is-good")
    expect(sfx_log.last(2)).to eq(%w[swipe combo_nice])
    expect(cheer.evaluate_script("getComputedStyle(this.parentElement).pointerEvents")).to eq("none")
    screenshot!("good")
    expect(cheer).to have_text("", exact: true, wait: 3)

    delete_rows(*6..9)
    wait_until_swiped(9)
    expect(sfx_log.count("combo_nice")).to eq(1)
    delete_rows(10)
    expect(cheer).to have_text("Great!")
    expect(cheer[:class]).to include("is-great")
    expect(page).to have_css("[data-milestone-target='burst'].is-bursting span", visible: :all, minimum: 1)
    expect(sfx_log.last(2)).to eq(%w[swipe combo_great])
    expect(sfx_log.count("combo_nice")).to eq(1)
    expect(page.evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth")).to be(true), "火花で横スクロールが出ている"
    expect(find("section[aria-label='記事']").evaluate_script("this.getBoundingClientRect().top")).to eq(list_top)
    screenshot!("great")

    wait_until_swiped(10)
    delete_rows(11)
    wait_until_swiped(11)
    expect(cheer).to have_text("", exact: true, wait: 3)
    expect(Article.where.not(dismissed_at: nil).pluck(:title)).to match_array((1..11).map { |n| title(n) })
  end

  it "保存すると Fantastic! が出る。節目と重なれば Great! ＞ Fantastic! ＞ Good! の 1 つだけ。保存を戻して同じ記事を保存し直しても出し直さない" do
    with_milestones(small: 2, large: 4)
    sign_in

    save_rows(1)
    expect(cheer).to have_text("Fantastic!")
    expect(cheer[:class]).to include("is-fantastic")
    expect(sfx_log.last).to eq("fantastic")
    screenshot!("fantastic")

    delete_rows(2)
    expect(cheer).to have_text("Good!")

    save_rows(3)
    expect(cheer).to have_text("Fantastic!")
    expect(sfx_log.count("combo_nice")).to eq(1)

    save_rows(4)
    expect(cheer).to have_text("Great!")
    expect(sfx_log.count("fantastic")).to eq(2)

    undo(article_bookmark_path(Article.find_by!(title: title(4))))
    expect(page).to have_css("article", text: title(4))
    save_rows(4)
    expect(sfx_log.count("fantastic")).to eq(2)
    expect(sfx_log.count("combo_great")).to eq(1)

    save_rows(5)
    expect(cheer).to have_text("Fantastic!")
    expect(sfx_log.count("fantastic")).to eq(3)
  end

  it "流れ切って消えた行も 1 本ずつ数え、払いと合わせて節目を越えれば一度だけ出す" do
    with_milestones(small: 3, large: 0)
    sign_in
    wait_for_flow

    delete_rows(1)
    scroll_past(title(3))
    expect(page).to have_css("li[data-flowed='sent']", count: 2)
    expect(cheer).to have_text("Good!")
    expect(sfx_log.count("combo_nice")).to eq(1)
  end

  it "流しをトーストで戻すと引き、戻して届き直しても節目は出し直さない" do
    with_milestones(small: 3, large: 0)
    sign_in
    wait_for_flow

    scroll_past(title(3))
    expect(page).to have_css("#toast [data-controller='toast']", text: "3 件を流しました")
    expect(cheer).to have_text("Good!")

    find("#toast").click_on("元に戻す")
    expect(page).to have_no_css("li[data-flowed]", visible: :all)
    scroll_past(title(6))
    expect(page).to have_css("#toast [data-controller='toast']", text: "3 件を流しました")
    expect(sfx_log.count("combo_nice")).to eq(1)

    scroll_past(title(9))
    expect(page).to have_css("li[data-flowed='sent']", count: 6)
    expect(cheer).to have_text("Good!")
    expect(sfx_log.count("combo_nice")).to eq(2)
  end

  it "元に戻して節目の手前に下がってから届き直しても、同じ節目は出し直さない" do
    with_milestones(small: 2, large: 0)
    sign_in

    delete_rows(1, 2)
    expect(cheer).to have_text("Good!")
    undo(article_dismissal_path(Article.find_by!(title: title(2))))
    expect(page).to have_css("article", text: title(2))
    delete_rows(3)
    delete_rows(4)
    expect(sfx_log.count("combo_nice")).to eq(1)
    delete_rows(5)
    expect(cheer).to have_text("Good!")
  end

  it "送れなかった払いは数えない" do
    with_milestones(small: 3, large: 0)
    sign_in
    delete_rows(1)
    wait_until_swiped(1)
    # 圏外で送れなかったときと同じく、次の払いの POST だけを失敗させる
    page.execute_script(<<~JS)
      const original = window.fetch
      window.fetch = (url, options) => (options?.method || "GET").toUpperCase() === "POST" && !window.__failed
        ? (window.__failed = true, Promise.reject(new TypeError("Failed to fetch")))
        : original(url, options)
      window.__ended = 0
      document.addEventListener("turbo:submit-end", () => window.__ended++)
    JS

    delete_row(title(2))
    page.document.synchronize { raise Capybara::ExpectationNotMet, "送信が終わらない" unless page.evaluate_script("window.__ended") == 1 }
    expect(page).to have_css("article", text: title(2))
    expect(page).to have_no_css("li.swipe-active")

    delete_rows(3)
    expect(sfx_log).not_to include("combo_nice")
    delete_rows(4)
    expect(cheer).to have_text("Good!")
  end

  it "小さい節目に届いた払いが保存なら、Good! ではなく Fantastic! だけが出る" do
    with_milestones(small: 2, large: 0)
    sign_in

    delete_rows(1)
    save_rows(2)
    expect(cheer).to have_text("Fantastic!")
    expect(sfx_log.last).to eq("fantastic")
    expect(sfx_log).not_to include("combo_nice")
  end

  it "節目の文字は、すぐ次に節目でない払いをしても消えずに残る" do
    with_milestones(small: 2, large: 0)
    sign_in

    delete_rows(1, 2)
    expect(cheer).to have_text("Good!")
    wait_until_swiped(2)
    delete_rows(3)
    expect(cheer).to have_text("Good!")
  end

  it "薄い行をタップして 1 本戻すと引く" do
    with_milestones(small: 2, large: 0)
    sign_in
    wait_for_flow

    scroll_past(title(1))
    expect(page).to have_css("li[data-flowed='sent']", count: 1)
    page.execute_script("window.scrollTo(0, 0)")
    find("li[data-flowed]", text: title(1)).click_on("タップで戻す")
    expect(page).to have_no_css("li[data-flowed]", visible: :all)
    expect(Article.find_by!(title: title(1))).not_to be_dismissed

    scroll_past(title(2))
    expect(page).to have_css("li[data-flowed='sent']", count: 1)
    expect(sfx_log).not_to include("combo_nice")
    scroll_past(title(3))
    expect(page).to have_css("li[data-flowed='sent']", count: 2)
    expect(cheer).to have_text("Good!")
  end

  it "待ちの上限を越えて失敗に見えた払いも、後から成功が届けば数え直す。押していない瞬間なので演出は出さない" do
    settings = Dopamine.settings.deep_merge(delete_mode: { combo_small_every: 1, combo_large_every: 0 }, swipe: { submit_timeout_seconds: 1 })
    allow(Dopamine).to receive(:settings).and_return(settings)
    sign_in
    page.execute_script(<<~JS)
      const original = window.fetch
      window.fetch = (url, options) => (options?.method || "GET").toUpperCase() === "POST" && !window.__delayed
        ? (window.__delayed = true, new Promise((resolve) => setTimeout(() => resolve(original(url, options)), 2500)))
        : original(url, options)
    JS

    delete_rows(1)
    expect(cheer).to have_text("Good!")
    expect(page).to have_css("article", text: title(1), wait: 2)
    using_wait_time(5) { wait_until_swiped(1) }
    expect(cheer.text(:all)).to eq("")
    expect(sfx_log.count("combo_nice")).to eq(1)

    delete_rows(2)
    expect(cheer).to have_text("Good!")
    expect(sfx_log.count("combo_nice")).to eq(2)
  end

  it "保存タブへ移って戻る・再読込すると 0 から数える" do
    with_milestones(small: 2, large: 0)
    sign_in

    delete_rows(1)
    wait_until_swiped(1)
    find("nav[aria-label='タブバー']").click_on("保存")
    expect(page).to have_current_path(saved_path)
    page.go_back
    expect(page).to have_css("article", text: title(2))
    delete_rows(2)
    expect(cheer.text(:all)).to eq("")
    wait_until_swiped(2)

    page.refresh
    expect(page).to have_css("article", text: title(3))
    delete_rows(3)
    expect(cheer.text(:all)).to eq("")
    expect(sfx_log).not_to include("combo_nice")
  end

  it "「残り n 件を片付ける」は数えない" do
    with_milestones(small: 1, large: 0)
    sign_in

    # 押す前にボタンまでスクロールすると、上の行が流れてしまう
    find("button", text: "残り 12 件を片付ける").execute_script("this.click()")
    expect(page).to have_css("#toast [data-controller='toast']", text: "12 件を片付けました")
    expect(cheer.text(:all)).to eq("")
    expect(sfx_log).not_to include("combo_nice")
  end

  it "処理モードの払いはコンボの帯だけが数え、この演出は出ない" do
    with_milestones(small: 2, large: 4)
    sign_in
    enter_process_mode

    delete_rows(1, 2)
    expect(find("[data-process-mode-target='cheer']", visible: :all)).to have_text("NICE!")
    expect(cheer.text(:all)).to eq("")
  end

  it "動きを減らす設定では、文字と音は出るが動かず、その場で薄れて消える。火花は散らない" do
    with_milestones(small: 2, large: 4)
    sign_in
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-reduced-motion", value: "reduce" } ])

    delete_rows(1, 2)
    expect(cheer).to have_text("Good!")
    expect(sfx_log).to include("combo_nice")
    expect(cheer.evaluate_script("getComputedStyle(this).animationName")).to eq("milestone-fade")

    delete_rows(3, 4)
    expect(cheer).to have_text("Great!")
    expect(sfx_log).to include("combo_great")
    expect(cheer.evaluate_script("getComputedStyle(this).animationName")).to eq("milestone-fade")
    expect(burst[:class]).not_to include("is-bursting")
  ensure
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [])
  end

  it "yml に節目の鍵が無ければ Good! と Great! は出ないが、保存の Fantastic! は出る" do
    settings = Dopamine.settings.deep_dup
    settings.delete(:delete_mode)
    allow(Dopamine).to receive(:settings).and_return(settings)
    sign_in

    delete_rows(*1..10)
    expect(sfx_log).not_to include("combo_nice", "combo_great")
    save_rows(11)
    expect(cheer).to have_text("Fantastic!")
  end
end
