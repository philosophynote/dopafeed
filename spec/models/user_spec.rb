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

  it "base64url として読むと 64 バイト以内で、読み戻すと同じ値になる（ブラウザが返す userHandle と照合できる）" do
    id = create(:user).webauthn_id
    bytes = Base64.urlsafe_decode64(id)

    expect(bytes.bytesize).to be <= 64
    expect(Base64.urlsafe_encode64(bytes, padding: false)).to eq(id)
  end
end

RSpec.describe User, "#recover_from_lost_passkeys!" do
  let(:user) { create(:user) }

  it "鍵・進行中の challenge・セッションを全部消し、新しいパスワードで入れるようにする" do
    create_list(:passkey, 2, user: user)
    user.sessions.create!
    WebauthnChallenge.issue!(purpose: :authentication, holder: "browser:x", challenge: "c")

    user.recover_from_lost_passkeys!(password: "new-password")

    expect(user.passkeys).to be_empty
    expect(user.sessions).to be_empty
    expect(WebauthnChallenge.count).to eq(0)
    expect(user.reload.authenticate("new-password")).to be_truthy
  end

  it "新しいパスワードが空なら、何も消さない（空のままでは has_secure_password が古いパスワードを残す）" do
    create(:passkey, user: user)

    expect { user.recover_from_lost_passkeys!(password: " ") }.to raise_error(ArgumentError)
    expect(user.passkeys.count).to eq(1)
  end
end
