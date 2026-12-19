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
      iphone = webauthn_client
      registered = register_passkey(iphone, owner: user)
      json_post passkey_registration_path, { credential: reauthentication_assertion(iphone, owner: user) }

      expect(response.parsed_body["excludeCredentials"]).to contain_exactly(hash_including("id" => registered.external_id))
    end

    it "パスワードが違えば challenge を出さない" do
      json_post passkey_registration_path, { password: "wrong" }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["error"]).to eq("パスワードが違います")
      expect(WebauthnChallenge.count).to eq(0)
    end

    it "確かめる要求は、IP を変えても、追加と外すを合わせて 3 分 10 回まで" do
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
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "パスワードで確かめた後、作り終える前に別の鍵が足されていたら保存しない（パスワードで足せるのは 1 本目だけ）" do
      options = registration_options
      register_passkey(webauthn_client, owner: user)

      expect {
        register(client.create(challenge: options.fetch("challenge"), user_verified: true))
      }.not_to change(Passkey, :count)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "パスワードで確かめた 1 本目の検証と保存の間に別の鍵が足されても、保存しない" do
      credential = registered_credential
      allow_any_instance_of(WebAuthn::PublicKeyCredentialWithAttestation).to receive(:verify).and_wrap_original do |original, *args, **kwargs|
        original.call(*args, **kwargs).tap { register_passkey(webauthn_client, owner: user, name: "Mac") }
      end

      register(credential)

      expect(response).to have_http_status(:unprocessable_content)
      expect(user.passkeys.pluck(:name)).to eq([ "Mac" ])
    end

    it "1 回の確認で足せるのは 1 本だけ（同じ challenge への 2 度目は通さない）" do
      options = registration_options
      register(client.create(challenge: options.fetch("challenge"), user_verified: true))

      expect {
        register(webauthn_client.create(challenge: options.fetch("challenge"), user_verified: true))
      }.not_to change(Passkey, :count)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "期限を過ぎた challenge への応答は保存しない" do
      credential = registered_credential

      travel WebauthnChallenge::TTL + 1.second do
        expect { register(credential) }.not_to change(Passkey, :count)
      end
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "別のセッションで出した challenge への応答は保存しない" do
      credential = registered_credential
      sign_in_as(user)

      expect { register(credential) }.not_to change(Passkey, :count)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "別のサイト（origin）で作られた応答は保存せず、challenge も使い切る" do
      credential = registered_credential(client: webauthn_client("https://evil.example"))

      expect { register(credential) }.not_to change(Passkey, :count)
      expect(response).to have_http_status(:unprocessable_content)
      expect(WebauthnChallenge.count).to eq(0)
    end

    it "本人確認（Face ID・パスコード）を経ていない応答は保存しない" do
      expect { register(registered_credential(user_verified: false)) }.not_to change(Passkey, :count)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "鍵の id を、公開鍵と一緒に端末が作った鍵の id とすり替えた応答は保存しない" do
      other_id = Base64.urlsafe_encode64(SecureRandom.random_bytes(16), padding: false)
      credential = registered_credential.merge("id" => other_id, "rawId" => other_id)

      expect { register(credential) }.not_to change(Passkey, :count)
      expect(response).to have_http_status(:unprocessable_content)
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
          expect(response).to have_http_status(:unprocessable_content)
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

  describe "パスワードでのログインを閉じた後（パスキーが 1 本以上）" do
    let(:iphone) { webauthn_client }
    let!(:first) { register_passkey(iphone, owner: user, name: "iPhone") }

    before { sign_in_as(user) }

    it "足すときの確認はパスワードでは通さない" do
      json_post passkey_registration_path, { password: "password" }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["error"]).to eq("Face ID で確かめられませんでした")
      expect(WebauthnChallenge.registration.count).to eq(0)
    end

    it "確認用の options は、本人確認を求め、自分の鍵だけを許す" do
      json_post passkey_reauthentication_path, {}

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["userVerification"]).to eq("required")
      expect(response.parsed_body["allowCredentials"]).to contain_exactly(hash_including("id" => first.external_id))
    end

    it "登録済みのパスキーで確かめれば、足す options を出し、新しい端末の鍵を保存できる" do
      json_post passkey_registration_path, { credential: reauthentication_assertion(iphone, owner: user) }
      expect(response).to have_http_status(:ok)

      mac = webauthn_client
      expect {
        register(mac.create(challenge: response.parsed_body.fetch("challenge"), user_verified: true))
      }.to change(user.passkeys, :count).by(1)
      expect(first.reload.last_used_at).to be_present
    end

    it "ログイン用の challenge への応答では確かめたことにしない（用途違い）" do
      json_post passkey_session_options_path, {}
      login_challenge = response.parsed_body.fetch("challenge")
      credential = iphone.get(challenge: login_challenge, user_verified: true, user_handle: Base64.urlsafe_decode64(user.webauthn_id))

      json_post passkey_registration_path, { credential: credential }

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "他の人の鍵では確かめたことにしない" do
      stranger = webauthn_client
      register_passkey(stranger, owner: create(:user))

      json_post passkey_registration_path, { credential: reauthentication_assertion(stranger, owner: user) }

      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe "外す" do
    let(:iphone) { webauthn_client }
    let!(:first) { register_passkey(iphone, owner: user, name: "iPhone") }
    let(:mac) { webauthn_client }
    let!(:second) { register_passkey(mac, owner: user, name: "Mac") }

    before { sign_in_as(user) }

    def remove(passkey, body)
      delete passkey_path(passkey), params: body.to_json, headers: { "CONTENT_TYPE" => "application/json", "ACCEPT" => "application/json" }
    end

    it "パスキーで確かめてから外す" do
      expect {
        remove(second, credential: reauthentication_assertion(iphone, owner: user))
      }.to change(Passkey, :count).by(-1)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["location"]).to eq(passkeys_path)
      get passkeys_path
      expect(response.body).to include("パスキーを外しました")
    end

    it "ログイン直後でも、確かめていない・パスワードで確かめた要求では外さない" do
      [ {}, { password: "password" } ].each do |body|
        expect { remove(second, body) }.not_to change(Passkey, :count)
        expect(response).to have_http_status(:unprocessable_content)
      end
    end

    it "鍵を指定して確かめるので、端末が user handle を返さなくても外せる（WebAuthn では省いてよい）" do
      credential = reauthentication_assertion(iphone, owner: user).tap { |c| c["response"].delete("userHandle") }

      expect { remove(second, credential: credential) }.to change(Passkey, :count).by(-1)
    end

    it "最後の 1 本は外せない（パスワードでのログインが閉じているので、外すと入れなくなる）" do
      remove(second, credential: reauthentication_assertion(iphone, owner: user))

      expect {
        remove(first, credential: reauthentication_assertion(iphone, owner: user, sign_count: 2))
      }.not_to change(Passkey, :count)
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["error"]).to eq("最後のパスキーは外せません")
    end

    it "確認の送信は 3 分 10 回まで" do
      10.times { remove(second, {}) }

      expect {
        remove(second, credential: reauthentication_assertion(iphone, owner: user))
      }.not_to change(Passkey, :count)
      expect(response).to have_http_status(:too_many_requests)
    end

    it "他のユーザーのパスキーは外せない" do
      other = create(:passkey, user: create(:user))

      remove(other, credential: reauthentication_assertion(iphone, owner: user))

      expect(response).to have_http_status(:not_found)
      expect(Passkey.exists?(other.id)).to be(true)
    end

    it "使い回した応答・本人確認を経ていない応答・ログイン用の challenge・持ち主と違う user handle では外さない" do
      replayed = reauthentication_assertion(iphone, owner: user)
      remove(second, credential: replayed)
      third = register_passkey(webauthn_client, owner: user, name: "iPad")

      [
        -> { replayed },
        -> { reauthentication_assertion(iphone, owner: user, sign_count: 2, user_verified: false) },
        lambda {
          json_post passkey_session_options_path, {}
          iphone.get(challenge: response.parsed_body.fetch("challenge"), user_verified: true, user_handle: Base64.urlsafe_decode64(user.webauthn_id), sign_count: 3)
        },
        -> { reauthentication_assertion(iphone, owner: create(:user), sign_count: 4) }
      ].each do |build|
        expect { remove(third, credential: build.call) }.not_to change(Passkey, :count)
        expect(response).to have_http_status(:unprocessable_content)
      end
    end

    it "残り 2 本へ同時に外す要求が届いても 1 本残り、パスワードでのログインは閉じたまま" do
      # 確認の challenge は発行先（Session）ごとに 1 つなので、セッションを分けてそれぞれ確かめる。
      # 消す鍵とは別の鍵で確かめ、両方の確認が通ってから外す処理へ同時に入らせる
      requests = [ [ first, mac ], [ second, iphone ] ].map do |passkey, client|
        sign_in_as(user)
        [ passkey, reauthentication_assertion(client, owner: user), cookies["session_id"] ]
      end
      barrier = Concurrent::CyclicBarrier.new(requests.size)
      allow(Passkey).to receive(:remove_keeping_one).and_wrap_original { |original, **args| barrier.wait(5) && original.call(**args) }

      threads = requests.map do |passkey, credential, session_id|
        Thread.new do
          integration = open_session
          integration.cookies["session_id"] = session_id
          integration.delete passkey_path(passkey), params: { credential: credential }.to_json,
                                                    headers: { "CONTENT_TYPE" => "application/json", "ACCEPT" => "application/json" }
          [ integration.response.status, integration.response.parsed_body["error"] ]
        end
      end

      expect(threads.map(&:value).sort_by(&:first)).to eq([ [ 200, nil ], [ 422, "最後のパスキーは外せません" ] ])
      expect(user.passkeys.count).to eq(1)
      sign_out
      expect { post session_path, params: { password: "password" } }.not_to change(Session, :count)
    end
  end
end
