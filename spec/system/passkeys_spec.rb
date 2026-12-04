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

  def add_first_passkey
    fill_in "足すにはパスワード", with: "password"
    click_on "この端末で追加"
    expect(page).to have_text("パスキーを足しました")
  end

  def open_menu_of(passkey)
    find("#passkey_#{passkey.id} summary[aria-label='「#{passkey.name}」の操作']").click
  end

  it "設定から開き、パスワードを入れて「この端末で追加」で足す。最後の 1 本は ⋯ から外せない。390×844 に収まる" do
    user = sign_in
    visit learning_path
    click_on "パスキー"

    expect(page).to have_css("h1", text: "パスキー")
    expect(page).to have_text("まだパスキーはありません")
    expect(page).to have_text("1 本足すと、パスワードでのログインを閉じます")
    screenshot!("empty")

    add_first_passkey

    expect(page).to have_css("[data-passkey]", count: 1)
    expect(page).to have_text("まだ使っていません")
    expect(page).to have_no_field("足すにはパスワード")
    expect(page).to have_button("Face ID で確かめて追加")
    expect(user.passkeys.count).to eq(1)
    expect(fits_width).to be(true)
    expect(visible_targets_are_44px).to be(true)
    screenshot!("added")

    open_menu_of(user.passkeys.sole)

    expect(page).to have_text("最後の 1 本は外せません")
    expect(page).to have_no_button("Face ID で確かめて外す")
    expect(fits_width).to be(true)
    screenshot!("menu_last")
  end

  it "2 本目は今ある鍵で確かめてからもう一度押して作り、⋯ の「Face ID で確かめて外す」で外す" do
    user = sign_in
    visit passkeys_path
    add_first_passkey

    click_on "Face ID で確かめて追加"
    expect(page).to have_button("この端末で作る")
    switch_to_another_device
    click_on "この端末で作る"

    expect(page).to have_text("パスキーを足しました")
    expect(page).to have_css("[data-passkey]", count: 2)
    expect(user.passkeys.count).to eq(2)

    second = user.passkeys.order(:created_at).last
    open_menu_of(second)
    expect(fits_width).to be(true)
    expect(visible_targets_are_44px).to be(true)
    screenshot!("menu")
    click_on "Face ID で確かめて外す"

    expect(page).to have_text("パスキーを外しました")
    expect(page).to have_css("[data-passkey]", count: 1)
    expect(user.passkeys.pluck(:id)).not_to include(second.id)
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
