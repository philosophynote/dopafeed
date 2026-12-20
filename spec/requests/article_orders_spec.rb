RSpec.describe "ArticleOrders", type: :request do
  def page = Capybara.string(response.body)
  def titles = page.all("article h2").map(&:text)

  it "未ログインなら覚えず、ログイン画面へ" do
    patch article_order_path, params: { order: "posted_asc" }
    expect(response).to redirect_to(new_session_path)
    expect(cookies[:article_order]).to be_blank
  end

  context "ログイン済み" do
    let(:zenn) { create(:feed, title: "Zenn") }

    before do
      sign_in_as(create(:user))
      create(:article, title: "公開 12/1・取り込み 12/4", published_at: Time.zone.local(2026, 12, 1, 9), created_at: Time.zone.local(2026, 12, 4, 9))
      create(:article, title: "公開なし・取り込み 12/2", published_at: nil, created_at: Time.zone.local(2026, 12, 2, 9))
      create(:article, title: "公開 12/3・取り込み 12/3", published_at: Time.zone.local(2026, 12, 3, 9), created_at: Time.zone.local(2026, 12, 3, 9))
    end

    it "cookie が無ければ投稿日の新しい順で、⋯ の「投稿日 新しい順」に印が付く" do
      get root_path

      expect(titles).to eq([ "公開 12/3・取り込み 12/3", "公開なし・取り込み 12/2", "公開 12/1・取り込み 12/4" ])
      expect(page).to have_css("header details form[action='#{article_order_path}'] button[aria-pressed='true']", count: 1, visible: :all)
      expect(page.find("header details button[aria-pressed='true']", visible: :all)).to have_text("投稿日 新しい順", normalize_ws: true)
    end

    {
      "posted_asc" => [ "公開 12/1・取り込み 12/4", "公開なし・取り込み 12/2", "公開 12/3・取り込み 12/3" ],
      "created_desc" => [ "公開 12/1・取り込み 12/4", "公開 12/3・取り込み 12/3", "公開なし・取り込み 12/2" ],
      "created_asc" => [ "公開なし・取り込み 12/2", "公開 12/3・取り込み 12/3", "公開 12/1・取り込み 12/4" ]
    }.each do |order, expected|
      it "#{order} を選ぶと端末の cookie に覚えて Main へ戻り、次に開いた Main もその順" do
        patch article_order_path, params: { order: order }

        expect(response).to redirect_to(root_path)
        expect(cookies[:article_order]).to eq(order)
        expect(response.headers["Set-Cookie"]).to match(/article_order=#{order};.*expires=.*httponly/i)
        get root_path
        expect(titles).to eq(expected)
        expect(page.find("header details button[aria-pressed='true']", visible: :all)["value"]).to eq(order)
      end
    end

    it "投稿日 新しい順に戻すと cookie を消す" do
      patch article_order_path, params: { order: "created_asc" }
      patch article_order_path, params: { order: "posted_desc" }

      expect(cookies[:article_order]).to be_blank
      get root_path
      expect(titles.first).to eq("公開 12/3・取り込み 12/3")
    end

    it "知らない値は既定の投稿日 新しい順として扱う" do
      patch article_order_path, params: { order: "title_asc" }
      expect(cookies[:article_order]).to be_blank

      cookies[:article_order] = "title_asc"
      get root_path
      expect(titles.first).to eq("公開 12/3・取り込み 12/3")
    end

    it "フィードで絞っていれば、絞ったまま戻る（配列は捨てる）" do
      create(:article, feed: zenn, title: "Zenn の記事")

      patch article_order_path, params: { order: "posted_asc", feed: zenn.id.to_s }
      expect(response).to redirect_to(root_path(feed: zenn.id))

      patch article_order_path, params: { order: "posted_asc", feed: [ zenn.id.to_s ] }
      expect(response).to redirect_to(root_path)
    end

    it "絞った Main の ⋯ のフォームは今のフィードを送り、履歴を積まない" do
      create(:article, feed: zenn, title: "Zenn の記事")

      get root_path(feed: zenn.id)

      forms = page.all("header details form[action='#{article_order_path}']", visible: :all)
      expect(forms.size).to eq(4)
      expect(forms).to all(have_css("input[name='feed'][value='#{zenn.id}']", visible: :all))
      expect(forms.map { |form| form["data-turbo-action"] }.uniq).to eq([ "replace" ])
    end

    it "CSRF トークンの無い要求では覚えない" do
      ActionController::Base.allow_forgery_protection = true

      patch article_order_path, params: { order: "posted_asc" }

      expect(response).to have_http_status(:unprocessable_content)
      expect(cookies[:article_order]).to be_blank
    ensure
      ActionController::Base.allow_forgery_protection = false
    end
  end
end
