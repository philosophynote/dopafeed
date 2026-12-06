RSpec.describe "JudgmentSettings", type: :request do
  it "未ログインならログイン画面へ送り、設定を変えない" do
    patch judgment_setting_path, params: { enabled: false }

    expect(response).to redirect_to(new_session_path)
    expect(AppSetting).to be_judgments_enabled
  end

  it "切ると判定がオフになり、設定画面へ戻る" do
    sign_in_as(create(:user))

    patch judgment_setting_path, params: { enabled: false }

    expect(response).to redirect_to(learning_path)
    expect(response).to have_http_status(:see_other)
    expect(AppSetting).not_to be_judgments_enabled
  end

  it "入れ直すとオンに戻る" do
    sign_in_as(create(:user))
    AppSetting.write!(judgments_enabled: false)

    patch judgment_setting_path, params: { enabled: true }

    expect(AppSetting).to be_judgments_enabled
  end

  it "enabled が無ければ 400 で、設定を変えない" do
    sign_in_as(create(:user))

    patch judgment_setting_path

    expect(response).to have_http_status(:bad_request)
    expect(AppSetting).to be_judgments_enabled
  end
end
