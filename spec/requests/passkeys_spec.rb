RSpec.describe "Passkeys", type: :request do
  let!(:user) { create(:user) }
  let(:client) { webauthn_client }

  def register(credential)
    json_post passkeys_path, { credential: credential }
  end

  def registered_credential(client: self.client, user_verified: true)
    options = registration_options
    client.create(challenge: options.fetch("challenge"), user_verified: user_verified)
  end

  it "未ログインなら一覧も challenge も出さず、ログイン画面へ" do
    get passkeys_path
    expect(response).to redirect_to(new_session_path)

    json_post passkey_registration_path, { password: "password" }
    expect(response).to redirect_to(new_session_path)
    expect(WebauthnChallenge.count).to eq(0)
  end

  describe "一覧" do
    before { sign_in_as(user) }

    it "足したパスキーを端末名・追加日・最後に使った日で並べ、行の操作は ⋯ にまとめる" do
      create(:passkey, user: user, name: "iPhone", created_at: Time.zone.local(2026, 12, 5, 9), last_used_at: Time.zone.local(2026, 12, 6, 9))
      create(:passkey, user: user, name: "Mac", created_at: Time.zone.local(2026, 12, 4, 9))

      get passkeys_path

      expect(response).to have_http_status(:ok)
      rows = Nokogiri::HTML(response.body).css("[data-passkey]").map { |row| row.text.squish }
      expect(rows.first).to include("Mac", "12/4 追加", "まだ使っていません")
      expect(rows.last).to include("iPhone", "12/5 追加", "最後に使った日 12/6")
      expect(response.body).to include("「iPhone」の操作")
    end

    it "1 本も無ければ、無いことを書く" do
      get passkeys_path

      expect(response.body).to include("まだパスキーはありません")
    end
  end

  describe "追加" do
    before { sign_in_as(user) }

    it "パスワードを確かめてから、端末に作らせる options を返す。メールは渡さず、作るのは本人確認つきの選べるパスキー" do
      options = registration_options

      expect(response).to have_http_status(:ok)
      expect(options.dig("user", "id")).to eq(user.webauthn_id)
      expect(options.to_json).not_to include(user.email_address)
      expect(options["authenticatorSelection"]).to include("residentKey" => "required", "userVerification" => "required")
      expect(options.dig("rp", "id")).to eq("www.example.com")
    end

    it "登録済みのパスキーは同じ端末に作り直させない" do
      create(:passkey, user: user, external_id: "already")

      expect(registration_options["excludeCredentials"]).to contain_exactly(hash_including("id" => "already"))
    end

    it "パスワードが違えば challenge を出さない" do
      json_post passkey_registration_path, { password: "wrong" }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["error"]).to eq("パスワードが違います")
      expect(WebauthnChallenge.count).to eq(0)
    end

    it "パスワードの確認は、IP を変えても、追加と外すを合わせて 3 分 10 回まで" do
      passkey = create(:passkey, user: user)
      5.times { |i| json_post passkey_registration_path, { password: "wrong" }, env: { "REMOTE_ADDR" => "10.0.0.#{i}" } }
      5.times { |i| delete passkey_path(passkey), params: { password: "wrong" }, env: { "REMOTE_ADDR" => "10.0.1.#{i}" } }

      json_post passkey_registration_path, { password: "password" }

      expect(response).to have_http_status(:too_many_requests)
      expect(WebauthnChallenge.count).to eq(0)
    end

    it "3 分たてば、また確かめられる" do
      10.times { json_post passkey_registration_path, { password: "wrong" } }

      travel 3.minutes + 1.second do
        registration_options
        expect(response).to have_http_status(:ok)
      end
    end

    it "パスワードで確かめた challenge への応答なら保存し、端末名を付ける" do
      credential = registered_credential

      expect {
        json_post passkeys_path, { credential: credential }
      }.to change(user.passkeys, :count).by(1)

      expect(response).to have_http_status(:created)
      expect(response.parsed_body["location"]).to eq(passkeys_path)
      passkey = user.passkeys.sole
      expect(passkey.external_id).to eq(credential["id"])
      expect(passkey.name).to be_present
    end

    it "ログイン直後でも、パスワードの確認を経ていない応答は保存しない" do
      credential = client.create(challenge: SecureRandom.urlsafe_base64(32), user_verified: true)

      expect { register(credential) }.not_to change(Passkey, :count)
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "1 回の確認で足せるのは 1 本だけ（同じ challenge への 2 度目は通さない）" do
      options = registration_options
      register(client.create(challenge: options.fetch("challenge"), user_verified: true))

      expect {
        register(webauthn_client.create(challenge: options.fetch("challenge"), user_verified: true))
      }.not_to change(Passkey, :count)
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "期限を過ぎた challenge への応答は保存しない" do
      credential = registered_credential

      travel WebauthnChallenge::TTL + 1.second do
        expect { register(credential) }.not_to change(Passkey, :count)
      end
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "別のセッションで出した challenge への応答は保存しない" do
      credential = registered_credential
      sign_in_as(user)

      expect { register(credential) }.not_to change(Passkey, :count)
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "別のサイト（origin）で作られた応答は保存せず、challenge も使い切る" do
      credential = registered_credential(client: webauthn_client("https://evil.example"))

      expect { register(credential) }.not_to change(Passkey, :count)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(WebauthnChallenge.count).to eq(0)
    end

    it "本人確認（Face ID・パスコード）を経ていない応答は保存しない" do
      expect { register(registered_credential(user_verified: false)) }.not_to change(Passkey, :count)
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "鍵の id を、公開鍵と一緒に端末が作った鍵の id とすり替えた応答は保存しない" do
      other_id = Base64.urlsafe_encode64(SecureRandom.random_bytes(16), padding: false)
      credential = registered_credential.merge("id" => other_id, "rawId" => other_id)

      expect { register(credential) }.not_to change(Passkey, :count)
      expect(response).to have_http_status(:unprocessable_entity)
    end

    describe "壊れた応答" do
      encode = ->(bytes) { Base64.urlsafe_encode64(bytes, padding: false) }
      broken = {
        "解読できない clientDataJSON と attestationObject" => ->(c) { c.merge("response" => { "clientDataJSON" => "e30", "attestationObject" => "AA" }) },
        "clientDataJSON が JSON でない" => ->(c) { c["response"]["clientDataJSON"] = encode.("{not json"); c },
        "attestationObject の CBOR が壊れている" => ->(c) { c["response"]["attestationObject"] = encode.("\xff\xff\x00garbage".b); c },
        "authData が短い" => ->(c) { c["response"]["attestationObject"] = encode.(CBOR.encode({ "fmt" => "none", "attStmt" => {}, "authData" => "short" })); c },
        "type が public-key でない" => ->(c) { c.merge("type" => "foo") },
        "id と rawId が合わない" => ->(c) { c.merge("id" => "AAAA") },
        "response が文字列" => ->(c) { c.merge("response" => "zzz") }
      }

      broken.each do |name, corrupt|
        it "#{name}なら 500 にせず、保存しない" do
          credential = corrupt.call(registered_credential.deep_dup)

          expect { register(credential) }.not_to change(Passkey, :count)
          expect(response).to have_http_status(:unprocessable_entity)
        end
      end

      it "credential が object でなければ 400" do
        registration_options

        json_post passkeys_path, { credential: "zzz" }

        expect(response).to have_http_status(:bad_request)
        expect(Passkey.count).to eq(0)
      end
    end

    it "同じ challenge への完了要求が同時に届いても、保存は 1 本だけ" do
      options = registration_options
      credentials = Array.new(3) { webauthn_client.create(challenge: options.fetch("challenge"), user_verified: true) }
      cookie = cookies["session_id"]
      hold_challenge_deletion_until(credentials.size)

      threads = credentials.map do |credential|
        Thread.new do
          session = open_session
          session.cookies["session_id"] = cookie
          session.post passkeys_path, params: { credential: credential }.to_json, headers: { "CONTENT_TYPE" => "application/json", "ACCEPT" => "application/json" }
          session.response.status
        end
      end

      expect(threads.map(&:value).sort).to eq([ 201, 422, 422 ])
      expect(user.passkeys.count).to eq(1)
    end
  end

  describe "外す" do
    let!(:passkey) { create(:passkey, user: user, name: "iPhone") }

    before { sign_in_as(user) }

    it "パスワードを確かめてから外す" do
      expect {
        delete passkey_path(passkey), params: { password: "password" }
      }.to change(Passkey, :count).by(-1)

      expect(response).to redirect_to(passkeys_path)
      follow_redirect!
      expect(response.body).to include("パスキーを外しました")
    end

    it "ログイン直後でも、パスワードが無い・違うなら外さない" do
      [ nil, "wrong" ].each do |password|
        expect {
          delete passkey_path(passkey), params: { password: password }.compact
        }.not_to change(Passkey, :count)
        expect(response).to redirect_to(passkeys_path)
      end
      follow_redirect!
      expect(response.body).to include("パスワードが違います")
    end

    it "パスワードの確認は 3 分 10 回まで" do
      10.times { delete passkey_path(passkey), params: { password: "wrong" } }

      expect {
        delete passkey_path(passkey), params: { password: "password" }
      }.not_to change(Passkey, :count)
      follow_redirect!
      expect(response.body).to include("試行が多すぎます")
    end

    it "他のユーザーのパスキーは外せない" do
      other = create(:passkey, user: create(:user))

      delete passkey_path(other), params: { password: "password" }

      expect(response).to have_http_status(:not_found)
      expect(Passkey.exists?(other.id)).to be(true)
    end
  end
end
