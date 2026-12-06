RSpec.describe "レア度の判定のスイッチ", type: :system do
  def judgment_switch
    find("button[role='switch']", text: "レア度の判定")
  end

  it "設定画面のスイッチは初めはオンで、切ると再読込してもオフのまま残り、入れ直せる" do
    sign_in
    visit learning_path

    expect(judgment_switch["aria-checked"]).to eq("true")
    expect(judgment_switch.evaluate_script("this.getBoundingClientRect().height")).to be >= 44
    expect(judgment_switch.evaluate_script("this.getBoundingClientRect().right")).to be <= viewport_width
    screenshot!("on")

    judgment_switch.click
    expect(page).to have_css("button[role='switch'][aria-checked='false']", text: "レア度の判定")
    expect(AppSetting).not_to be_judgments_enabled

    visit learning_path
    expect(judgment_switch["aria-checked"]).to eq("false")
    # つまみは transition で動くので、動き終えてから撮る
    sleep 0.4
    screenshot!("off")

    judgment_switch.click
    expect(page).to have_css("button[role='switch'][aria-checked='true']", text: "レア度の判定")
    expect(AppSetting).to be_judgments_enabled
  end
end
