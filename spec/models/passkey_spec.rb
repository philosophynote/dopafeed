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
