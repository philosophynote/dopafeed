RSpec.describe "Passkey login", :webauthn, type: :system do
  def add_passkey
    visit passkeys_path
    fill_in "足すにはパスワード", with: "password"
    click_on "この端末で追加"
    expect(page).to have_text("パスキーを足しました")
  end

  # Chrome の仮想認証器は、キーチェーンの候補（conditional）を出すとすぐ鍵を選んでしまう。ボタンを確かめる例では候補を出させない
  def without_keychain_suggestions
    page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: "PublicKeyCredential.isConditionalMediationAvailable = async () => false")
  end

  def sign_out
    visit learning_path
    click_on "サインアウト"
  end

  def height_of(selector)
    page.evaluate_script("document.querySelector(#{selector.to_json}).getBoundingClientRect().height")
  end

  it "足したパスキーで「パスキーでログイン」を押すと、パスワードを打たずに Main へ進み、最後に使った日が付く。390×844 に収まる" do
    user = sign_in
    add_passkey
    without_keychain_suggestions
    sign_out

    expect(page).to have_current_path(new_session_path)
    expect(page).to have_button("パスキーでログイン")
    expect(page).to have_field("キーチェーンから選ぶ")
    expect(page).to have_no_field("パスワード")
    expect(page).to have_text("パスワードでのログインは閉じています")
    expect(height_of("[data-passkey-login-target=button]")).to be >= 44
    expect(height_of("#passkey_username")).to be >= 44
    expect(page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")).to be(true)
    screenshot!("login")

    click_on "パスキーでログイン"

    expect(page).to have_current_path(root_path)
    expect(Session.count).to eq(1)
    expect(user.passkeys.sole.last_used_at).to be_present
  end

  it "キーチェーンの候補からも入れる（仮想認証器が候補の鍵を選ぶ）" do
    sign_in
    add_passkey
    sign_out

    expect(page).to have_current_path(root_path)
    expect(Session.count).to eq(1)
  end

  it "ログイン前に開こうとした画面へ戻る" do
    sign_in
    add_passkey
    without_keychain_suggestions
    sign_out

    visit weekly_path
    expect(page).to have_current_path(new_session_path)
    click_on "パスキーでログイン"

    expect(page).to have_current_path(weekly_path)
  end

  it "開いたときに options を取れなくても、ボタンを押せば取り直して入れる" do
    sign_in
    add_passkey
    without_keychain_suggestions
    page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: <<~JS)
      const originalFetch = window.fetch
      let failed = false
      window.fetch = (url, init) => {
        if (!failed && String(url).includes("options")) { failed = true; return Promise.reject(new TypeError("Load failed")) }
        return originalFetch(url, init)
      }
    JS
    sign_out
    expect(page).to have_current_path(new_session_path)

    click_on "パスキーでログイン"

    expect(page).to have_current_path(root_path)
    expect(Session.count).to eq(1)
  end

  it "ログイン画面を開いたまま challenge の期限を過ぎても、ボタンを押せば取り直して入れる" do
    sign_in
    add_passkey
    without_keychain_suggestions
    sign_out
    expect(page).to have_current_path(new_session_path)

    travel WebauthnChallenge::TTL + 1.minute do
      page.execute_script(<<~JS, (WebauthnChallenge::TTL + 1.minute).in_milliseconds)
        const realNow = Date.now
        const shift = arguments[0]
        Date.now = () => realNow() + shift
      JS
      click_on "パスキーでログイン"

      expect(page).to have_current_path(root_path)
    end
    expect(Session.count).to eq(1)
  end

  it "この端末に鍵が無ければ入れず、その場で知らせる" do
    create(:user)
    visit new_session_path

    click_on "パスキーでログイン"

    expect(page).to have_css("[role=alert]", text: /取りやめました|うまくいきませんでした/)
    expect(page).to have_current_path(new_session_path)
    expect(Session.count).to eq(0)
  end
end
