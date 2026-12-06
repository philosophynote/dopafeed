RSpec.describe "FlowSwitches", type: :request do
  let(:script) { { "X-Requested-With" => "XMLHttpRequest" } }

  it "未ログインなら覚えず、ログイン画面へ" do
    patch flow_switch_path, params: { enabled: "0" }
    expect(response).to redirect_to(new_session_path)
    expect(cookies[:flow_off]).to be_blank
  end

  context "ログイン済み" do
    before do
      sign_in_as(create(:user))
      create(:article)
    end

    it "オフにすると端末の cookie に覚え、次に開いた Main はオフで描かれ、流しを始めない" do
      patch flow_switch_path, params: { enabled: "0" }, headers: script
      expect(response).to have_http_status(:no_content)
      expect(cookies[:flow_off]).to eq("1")
      expect(response.headers["Set-Cookie"]).to match(/flow_off=1;.*expires=/i)

      get root_path
      page = Capybara.string(response.body)
      expect(page).to have_css("[data-controller~='flow'][data-flow-enabled-value='false']")
      expect(page).to have_css("header button[role='switch'][aria-checked='false']", text: "自動削除")
    end

    it "オンに戻すと cookie を消し、Main はオンで描かれる" do
      patch flow_switch_path, params: { enabled: "0" }, headers: script
      patch flow_switch_path, params: { enabled: "1" }, headers: script
      expect(response).to have_http_status(:no_content)
      expect(cookies[:flow_off]).to be_blank

      get root_path
      page = Capybara.string(response.body)
      expect(page).to have_css("[data-controller~='flow'][data-flow-enabled-value='true']")
      expect(page).to have_css("header button[role='switch'][aria-checked='true']", text: "自動削除")
    end

    it "cookie が無ければオン" do
      get root_path
      expect(Capybara.string(response.body)).to have_css("header button[role='switch'][aria-checked='true']")
    end

    it "CSRF トークンの無い要求では覚えず、スイッチのフォームのトークンなら覚える" do
      ActionController::Base.allow_forgery_protection = true
      get root_path
      token = Capybara.string(response.body).find("header form[action='#{flow_switch_path}'] input[name='authenticity_token']", visible: :all)[:value]

      patch flow_switch_path, params: { enabled: "0" }, headers: script
      expect(response).to have_http_status(:unprocessable_content)
      expect(cookies[:flow_off]).to be_blank

      patch flow_switch_path, params: { enabled: "0", authenticity_token: token }, headers: script
      expect(response).to have_http_status(:no_content)
      expect(cookies[:flow_off]).to eq("1")
    ensure
      ActionController::Base.allow_forgery_protection = false
    end

    it "JS が無ければ Main へ戻る" do
      patch flow_switch_path, params: { enabled: "0" }
      expect(response).to redirect_to(root_path)
      expect(cookies[:flow_off]).to eq("1")
    end
  end
end
