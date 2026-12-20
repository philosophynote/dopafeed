RSpec.describe "Main", type: :request do
  let(:goal_articles) { Dopamine.settings.dig(:daily_goal, :articles) }
  let(:reset_hour) { Dopamine.settings.dig(:daily_goal, :reset_hour) }
  # reset_hour から十分離れた「今日」の昼。境界の揺れをテストから外す
  let(:noon) { Time.zone.local(2026, 10, 20, reset_hour) + 8.hours }

  def page
    Capybara.string(response.body)
  end

  it "未ログインなら root はログイン画面へ" do
    get root_path
    expect(response).to redirect_to(new_session_path)
  end

  context "ログイン済み" do
    before { sign_in_as(create(:user)) }

    it "未読記事が published_at の新しい順に並ぶ" do
      create(:article, title: "古い", published_at: Time.zone.local(2026, 10, 1, 9))
      create(:article, title: "新しい", published_at: Time.zone.local(2026, 10, 3, 9))
      create(:article, title: "中くらい", published_at: Time.zone.local(2026, 10, 2, 9))

      get root_path

      expect(response).to have_http_status(:ok)
      expect(page.all("article h2").map(&:text)).to eq(%w[新しい 中くらい 古い])
    end

    it "行に見出し・フィード名・相対時刻（日本語）が出て、行全体が「読む」の POST。要約と文字ボタンは出さない" do
      feed = create(:feed, title: "Ruby Weekly")
      article = create(:article, feed: feed, title: "記事 A", summary: "・一\n・二\n・三", url: "https://example.com/a", published_at: noon - 3.hours)

      travel_to(noon) { get root_path }

      card = page.find("article")
      expect(card).to have_css("h2", text: "記事 A")
      expect(card).to have_text("Ruby Weekly")
      expect(card).to have_text("約3時間前")
      expect(card).to have_no_text("・一")
      expect(card.find("form[action='#{article_reading_path(article)}']")).to have_button("「記事 A」を読む")
    end

    it "行の「読む」は行の下を広げる POST（expand）で、広げる先の欄は空で隠してある" do
      article = create(:article, title: "広げる記事")

      get root_path

      form = page.find("article form[action='#{article_reading_path(article)}']")
      expect(form).to have_css("input[type='hidden'][name='expand'][value='1']", visible: :all)
      button = form.find_button("「広げる記事」を読む")
      expect(button["aria-expanded"]).to eq("false")
      expect(button["aria-controls"]).to eq(ActionView::RecordIdentifier.dom_id(article, :detail))
      box = page.find("li##{ActionView::RecordIdentifier.dom_id(article)} > ##{ActionView::RecordIdentifier.dom_id(article, :detail)}[hidden]", visible: :all)
      expect(box).to have_no_css("*", visible: :all)
    end

    it "興味なしにした記事は行にも未読数にも出ない。削除は見えるボタンにせず、左スワイプが送る form と背景だけ置く" do
      article = create(:article, title: "残る記事")
      create(:article, :dismissed, title: "興味なしの記事")

      get root_path

      expect(page).to have_css("article h2", text: "残る記事")
      expect(page).to have_no_text("興味なしの記事")
      expect(page.find("nav[aria-label='タブバー']")).to have_css("[data-unread-badge]", text: "1")
      expect(page.find("article")).to have_css("form[hidden][data-swipe-target='form'][action='#{article_dismissal_path(article)}']", visible: :all)
      expect(page.find("li", text: "残る記事")).to have_css("[data-swipe-target='rail']", visible: :all)
      expect(page).to have_no_button("削除", exact: true)
    end

    it "保存した記事は行にも未読数にも出ない。「保存」は見えるボタンにせず、スワイプが送る form だけ置く" do
      article = create(:article, title: "残る記事")
      create(:article, :bookmarked, title: "保存した記事")

      get root_path

      expect(page).to have_css("article h2", text: "残る記事")
      expect(page).to have_no_text("保存した記事")
      expect(page.find("nav[aria-label='タブバー']")).to have_css("[data-unread-badge]", text: "1")
      expect(page.find("article")).to have_no_button("保存")
      expect(page.find("article")).to have_css("form[hidden][action='#{article_bookmark_path(article)}'][data-swipe-target='saveForm']", visible: :all)
    end

    it "published_at が無い記事は相対時刻を出さない" do
      create(:article, title: "日付なし", published_at: nil)

      get root_path

      card = page.find("article")
      expect(card).to have_css("h2", text: "日付なし")
      expect(card).to have_no_css("time")
    end

    it "要約が無い記事は見出しだけで、要約欄が無い" do
      create(:article, :unsummarized, title: "要約前")

      get root_path

      card = page.find("article")
      expect(card).to have_css("h2", text: "要約前")
      expect(card).to have_no_css("p.line-clamp-2")
    end

    it "完読した記事はカードに出ず、開いただけの記事は出る" do
      create(:article, :read, title: "読んだ")
      create(:article, :opened, title: "開いただけ")

      get root_path

      expect(page).to have_no_css("article h2", text: "読んだ")
      expect(page).to have_css("article h2", text: "開いただけ")
    end

    it "今日 3 本読了なら「今日のゴール 3 / N」でドットが 3 個塗られる" do
      travel_to noon do
        3.times { create(:reading, :completed, opened_at: noon - 1.hour) }
        create(:reading, :completed, opened_at: noon - 2.days)

        get root_path

        expect(page).to have_text("今日のゴール 3 / #{goal_articles}")
        expect(page).to have_css(".goal-dot", count: goal_articles)
        expect(page).to have_css(".goal-dot[data-filled=true]", count: 3)
      end
    end

    it "今日 0 本なら「今日のゴール 0 / N」で全ドットが灰色" do
      travel_to noon do
        get root_path

        expect(page).to have_text("今日のゴール 0 / #{goal_articles}")
        expect(page).to have_no_css(".goal-dot[data-filled=true]")
      end
    end

    it "ストリーク・図鑑の枚数が出て、未読数と読了累計はステータスに出さない（未読はタブバーのバッジ）" do
      travel_to noon do
        3.times { |i| create(:reading, :completed, opened_at: noon - (i + 1).days) }
        2.times { create(:article) }

        get root_path

        expect(page).to have_text("3日連続")
        expect(page).to have_text("図鑑 3 枚", normalize_ws: true)
        expect(page).to have_no_text("XP")
        expect(page).to have_no_text("読了")
        expect(page).to have_no_css("#unread-count")
        expect(page.find("section[aria-label='今日の進み']")).to have_no_text("未読")
        expect(page.find("nav[aria-label='タブバー']")).to have_css("[data-unread-badge]", text: "2")
      end
    end

    it "未読が 48 本ならタブバーのフィードに「48」バッジ" do
      48.times { create(:article) }

      get root_path

      expect(page.find("nav[aria-label='タブバー']")).to have_css("[data-unread-badge]", text: "48")
    end

    it "一覧の下に「残り n 件を片付ける」があり、並べた未読の id をすべて送る" do
      shown = create_list(:article, 2)
      create(:article, :dismissed)

      get root_path

      form = page.find("form.sweep[action='/sweep'][method='post']")
      expect(form).to have_button("残り 2 件を片付ける")
      expect(form.all("input[name='article_ids[]']", visible: :all).map(&:value)).to match_array(shown.map { |article| article.id.to_s })
      expect(Time.zone.iso8601(form.find("input[name='rendered_at']", visible: :all).value)).to be_within(1.minute).of(Time.current)
    end

    describe "フィードの切り替え" do
      let!(:zenn) { create(:feed, title: "Zenn") }
      let!(:qiita) { create(:feed, title: "Qiita") }

      before do
        create_list(:article, 2, feed: zenn)
        create(:article, feed: qiita)
        create(:article, :dismissed, feed: create(:feed, title: "片付いた"))
      end

      def chips
        page.find("nav[aria-label='フィード']").all("a").map { |a| a.text.squish }
      end

      it "未読のあるフィードを未読の多い順に並べ、「すべて」が今の場所" do
        get root_path

        expect(chips).to eq([ "すべて 3", "Zenn 2", "Qiita 1" ])
        expect(page.find("nav[aria-label='フィード'] a[aria-current='page']")).to have_text("すべて")
        expect(page.find("nav[aria-label='フィード']")).to have_link("Zenn", href: root_path(feed: zenn.id))
        expect(page).to have_css("article", count: 3)
      end

      it "フィードで絞ると、そのフィードの未読だけを並べ、一覧の下は「<名前> の残り n 件を片付ける」でその id だけを送る。バッジは全体の未読数" do
        get root_path(feed: zenn.id)

        expect(page.find("nav[aria-label='フィード'] a[aria-current='page']")).to have_text("Zenn")
        expect(page.all("article").size).to eq(2)
        form = page.find("form.sweep[action='/sweep']")
        expect(form).to have_button("Zenn の残り 2 件を片付ける")
        expect(form.all("input[name='article_ids[]']", visible: :all).map(&:value)).to match_array(zenn.articles.ids.map(&:to_s))
        expect(page.find("nav[aria-label='タブバー']")).to have_css("[data-unread-badge]", text: "3")
      end

      it "未読の無い・無いフィードで絞ると、そのフィードは片付いたという空状態と「すべて」への道を出す" do
        get root_path(feed: Feed.find_by!(title: "片付いた").id)

        expect(page).to have_no_css("article")
        expect(page).to have_text("「片付いた」は全部片付いた。")
        expect(page).to have_link("すべてを見る", href: root_path)
        expect(page.find("nav[aria-label='フィード'] a[aria-current='page']", visible: :all)).to be_present

        get root_path(feed: 0)

        expect(page).to have_no_css("article")
        expect(page).to have_link("すべてを見る", href: root_path)
      end

      it "feed に配列を渡されたら、どのフィードにも絞らず空にする（表示と片付ける範囲を食い違わせない）" do
        get root_path, params: { feed: [ zenn.id, qiita.id ] }

        expect(page).to have_no_css("article")
        expect(page).to have_no_css("form[action='/sweep']")
        expect(page).to have_link("すべてを見る", href: root_path)
      end

      it "切り替えは履歴に積まない" do
        get root_path

        expect(page.all("nav[aria-label='フィード'] a").map { |a| a["data-turbo-action"] }.uniq).to eq([ "replace" ])
      end

      it "絞っていると、一覧の末尾に今のフィードを除いて未読の一番多いフィードを「次は <名前> n 件を流す」で出す" do
        create_list(:article, 3, feed: create(:feed, title: "Note"))

        get root_path(feed: qiita.id)

        expect(page.find(".flow-spacer")).to have_link("次は Note 3 件を流す", href: root_path(feed: Feed.find_by!(title: "Note").id), normalize_ws: true)
        expect(page.find(".flow-spacer")).to have_button("先頭に戻る")
      end

      it "「すべて」のときと、ほかに未読のあるフィードが無いときは「次は」を出さない" do
        get root_path

        expect(page.find(".flow-spacer")).to have_button("先頭に戻る")
        expect(page.find(".flow-spacer")).to have_no_link(text: /次は/)

        qiita.articles.each(&:dismiss!)
        get root_path(feed: zenn.id)

        expect(page.find(".flow-spacer")).to have_no_link(text: /次は/)
      end

      it "未読のあるフィードが 1 つだけなら切り替えを出さない" do
        qiita.articles.each(&:dismiss!)

        get root_path

        expect(page).to have_no_css("nav[aria-label='フィード']")
      end
    end

    it "未読が 0 本ならバッジが出ず「全部読んだ」の空状態" do
      create(:article, :read)

      get root_path

      expect(page).to have_no_button("片付ける")

      expect(page.find("nav[aria-label='タブバー']")).to have_no_css("[data-unread-badge]")
      expect(page).to have_text("全部読んだ。")
      expect(page).to have_text("次の記事が届くまで、今日はここまで。")
      expect(page).to have_no_css("article")
    end

    it "購読・保存・図鑑のタブは有効で、フィードが現在地。無効なタブは無い" do
      get root_path

      nav = page.find("nav[aria-label='タブバー']")
      expect(nav).to have_css("[aria-current=page]", text: "フィード")
      expect(nav).to have_link("購読", href: feeds_path)
      expect(nav).to have_link("保存", href: saved_path)
      expect(nav).to have_link("図鑑", href: collection_path)
      expect(nav).to have_no_text("レポート")
      expect(nav).to have_no_css("[aria-disabled=true]")
    end

    it "ステータスは 1 本のリンクで、行ごと DailyGoal へ（ストリーク・ゴール・図鑑の枚数を含む）" do
      get root_path

      link = page.find("section[aria-label='今日の進み'] a[href='#{daily_goal_path}']")
      expect(link).to have_text(/0日連続.*今日のゴール 0 \/ #{goal_articles}.*図鑑 0 枚/m, normalize_ws: true)
    end

    it "図鑑の枚数は完読の数だけで、宝箱の達成は数えない" do
      travel_to noon do
        create(:reading, :completed, opened_at: noon - 1.hour)
        create(:reading, opened_at: noon - 10.minutes, returned_at: noon - 9.minutes)
        create(:daily_goal, :achieved, day: ReadingDay.of(noon) - 1)

        get root_path

        expect(page).to have_text("図鑑 1 枚", normalize_ws: true)
      end
    end

    it "ヘッダの ⋯ の中から Learning へ（歯車は置かない）" do
      get root_path

      expect(page).to have_css("header details summary[aria-label='並び順と設定']")
      expect(page.find("header details", visible: :all)).to have_link("設定", href: learning_path, visible: :all)
      expect(page).to have_no_css("header > div > a[href='#{learning_path}']")
    end
  end
end
