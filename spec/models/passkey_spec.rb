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

RSpec.describe Passkey, ".remove_keeping_one" do
  let(:user) { create(:user) }

  it "残りが 2 本以上なら外し、最後の 1 本は外さない" do
    first, second = create_list(:passkey, 2, user: user)

    expect(Passkey.remove_keeping_one(user: user, id: first.id)).to be(true)
    expect(Passkey.remove_keeping_one(user: user, id: second.id)).to be(false)
    expect(user.passkeys).to contain_exactly(second)
  end

  it "数えてから消すまでの間に、別の要求が残りのもう 1 本を外しても、1 本残る" do
    mine, sibling = create_list(:passkey, 2, user: user)
    connection = Passkey.lease_connection
    interrupted = false
    allow(connection).to receive(:delete).and_wrap_original do |original, *args, **kwargs|
      unless interrupted
        interrupted = true
        connection.execute("DELETE FROM passkeys WHERE id = #{sibling.id}")
      end
      original.call(*args, **kwargs)
    end

    expect(Passkey.remove_keeping_one(user: user, id: mine.id)).to be(false)
    expect(user.passkeys.pluck(:id)).to eq([ mine.id ])
  end

  it "他の人の鍵は外さない" do
    other = create_list(:passkey, 2, user: create(:user)).first

    expect(Passkey.remove_keeping_one(user: user, id: other.id)).to be(false)
    expect(Passkey.exists?(other.id)).to be(true)
  end
end

RSpec.describe Passkey, "#record_use" do
  let(:passkey) { create(:passkey, sign_count: 5) }

  it "使った日と署名の回数を残す" do
    expect(passkey.record_use(sign_count: 6)).to be(true)

    expect(passkey.reload.sign_count).to eq(6)
    expect(passkey.last_used_at).to be_within(1.minute).of(Time.current)
  end

  it "同じ鍵を並行して使い、後から小さい回数が届いても、保存した回数は戻さない" do
    passkey.record_use(sign_count: 7)
    passkey.record_use(sign_count: 6)

    expect(passkey.reload.sign_count).to eq(7)
  end

  it "消された鍵には書かず、false を返す" do
    Passkey.where(id: passkey.id).delete_all

    expect(passkey.record_use(sign_count: 6)).to be(false)
  end
end
