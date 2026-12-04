RSpec.describe Passkey do
  let(:user) { create(:user) }

  it "同じ credential id は二度保存できない" do
    create(:passkey, user: user, external_id: "cred-1")

    duplicate = build(:passkey, user: user, external_id: "cred-1")
    expect(duplicate).not_to be_valid
    expect { duplicate.save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "公開鍵と名前が無いと保存しない" do
    expect(build(:passkey, user: user, public_key: nil)).not_to be_valid
    expect(build(:passkey, user: user, name: "")).not_to be_valid
  end

  it "ユーザーを消すとパスキーも消える" do
    create(:passkey, user: user)

    expect { user.destroy }.to change(Passkey, :count).by(-1)
  end
end

RSpec.describe Passkey, ".device_name" do
  it "User-Agent から端末の種類を名前にする" do
    expect(Passkey.device_name("Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X) AppleWebKit/605.1.15")).to eq("iPhone")
    expect(Passkey.device_name("Mozilla/5.0 (iPad; CPU OS 18_4 like Mac OS X) AppleWebKit/605.1.15")).to eq("iPad")
    expect(Passkey.device_name("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15")).to eq("Mac")
    expect(Passkey.device_name("Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36")).to eq("Android")
    expect(Passkey.device_name("Mozilla/5.0 (Windows NT 10.0; Win64; x64)")).to eq("Windows")
  end

  it "分からない・無いときは「端末」" do
    expect(Passkey.device_name("curl/8.0")).to eq("端末")
    expect(Passkey.device_name(nil)).to eq("端末")
  end
end
