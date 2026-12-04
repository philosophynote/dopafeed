RSpec.describe User, type: :model do
  it "email_address を小文字にし、前後の空白を除く" do
    user = User.new(email_address: " DOWNCASED@EXAMPLE.COM ")
    expect(user.email_address).to eq("downcased@example.com")
  end
end

RSpec.describe User, "の WebAuthn の user handle" do
  it "作るときに乱数で決まり、ユーザーごとに違い、メールを含まない" do
    first = create(:user, email_address: "nao@example.com")
    second = create(:user)

    expect(first.webauthn_id).to be_present
    expect(first.webauthn_id).not_to eq(second.webauthn_id)
    expect(first.webauthn_id).not_to include("nao")
  end

  it "user handle の上限 64 バイトに収まる" do
    expect(create(:user).webauthn_id.bytesize).to be <= 64
  end
end
