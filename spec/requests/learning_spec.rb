RSpec.describe "Learning", type: :request do
  it "未ログインならログイン画面へ" do
    get learning_path
    expect(response).to redirect_to(new_session_path)
  end

  it "設定の見出し・サインアウト・ホーム画面に追加（Install へ）・Main への戻りが出る" do
    sign_in_as(create(:user))

    get learning_path

    page = Capybara.string(response.body)
    expect(response).to have_http_status(:ok)
    expect(page).to have_css("h1", text: "設定")
    expect(page).to have_button("サインアウト")
    expect(page).to have_link("ホーム画面に追加", href: install_path)
    expect(page).to have_link("戻る", href: root_path)
  end

  it "レコメンド度のスイッチは、オンなら押されていて、押すと切る値を送る" do
    sign_in_as(create(:user))

    get learning_path

    switch = Capybara.string(response.body).find("button[role=switch]", text: "レコメンド度")
    expect(switch["aria-checked"]).to eq("true")
    expect(switch).to have_text("オフの間は AI が見立てず、レコメンド度も出さない")
    form = switch.ancestor("form")
    expect(form["action"]).to eq(judgment_setting_path)
    expect(form).to have_field("enabled", type: :hidden, with: "false")
  end

  it "判定をオフにしていれば、スイッチは押されておらず、押すと入れる値を送る" do
    sign_in_as(create(:user))
    AppSetting.write!(judgments_enabled: false)

    get learning_path

    switch = Capybara.string(response.body).find("button[role=switch]", text: "レコメンド度")
    expect(switch["aria-checked"]).to eq("false")
    expect(switch.ancestor("form")).to have_field("enabled", type: :hidden, with: "true")
  end
end
