RSpec.describe "Passkeys", :webauthn, type: :system do
  def visible_targets_are_44px
    page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll('a, button, summary, input:not([type=hidden])'))
        .filter(e => e.checkVisibility())
        .every(e => { const r = e.getBoundingClientRect(); return r.width >= 44 && r.height >= 44 })
    JS
  end

  def fits_width
    page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
  end

  it "設定から開き、パスワードを入れて「この端末で追加」で足し、⋯ からパスワードで外す。390×844 に収まる" do
    user = sign_in
    visit learning_path
    click_on "パスキー"

    expect(page).to have_css("h1", text: "パスキー")
    expect(page).to have_text("まだパスキーはありません")
    screenshot!("empty")

    fill_in "足すにはパスワード", with: "password"
    click_on "この端末で追加"

    expect(page).to have_text("パスキーを足しました")
    expect(page).to have_css("[data-passkey]", count: 1)
    expect(page).to have_text("まだ使っていません")
    expect(user.passkeys.count).to eq(1)
    expect(fits_width).to be(true)
    expect(visible_targets_are_44px).to be(true)
    screenshot!("added")

    find("summary[aria-label='「#{user.passkeys.sole.name}」の操作']").click
    fill_in "外すにはパスワード", with: "password"
    expect(fits_width).to be(true)
    expect(visible_targets_are_44px).to be(true)
    screenshot!("menu")
    click_on "外す"

    expect(page).to have_text("パスキーを外しました")
    expect(page).to have_text("まだパスキーはありません")
    expect(user.passkeys.count).to eq(0)
  end

  it "パスワードが違えば、端末に作らせずにその場で知らせる" do
    sign_in
    visit passkeys_path

    fill_in "足すにはパスワード", with: "wrong"
    click_on "この端末で追加"

    expect(page).to have_css("[role=alert]", text: "パスワードが違います")
    expect(Passkey.count).to eq(0)
    screenshot!("wrong_password")
  end
end
