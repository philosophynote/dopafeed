RSpec.describe "PasskeySessions", type: :request do
  let!(:user) { create(:user) }
  let(:client) { webauthn_client }
  let!(:passkey) { register_passkey(client, owner: user) }

  def login_options
    json_post passkey_session_options_path, {}
    response.parsed_body
  end

  def assertion(challenge: login_options.fetch("challenge"), client: self.client, user_verified: true, user_handle: user.webauthn_id, sign_count: 1)
    client.get(challenge: challenge, user_verified: user_verified, user_handle: Base64.urlsafe_decode64(user_handle), sign_count: sign_count)
  end

  def log_in(credential)
    json_post passkey_session_path, { credential: credential }
  end

  it "options は未ログインでも出し、本人確認を求め、どの鍵かは端末に選ばせる" do
    options = login_options

    expect(response).to have_http_status(:ok)
    expect(options["challenge"]).to be_present
    expect(options["userVerification"]).to eq("required")
    expect(options["allowCredentials"]).to be_blank
    expect(options["rpId"]).to eq("www.example.com")
  end

  it "options は 3 分 10 回まで" do
    10.times { login_options }
    json_post passkey_session_options_path, {}

    expect(response).to have_http_status(:too_many_requests)
  end

  it "登録済みの鍵の正しい応答でログインし、Session ができ、最後に使った日と署名の回数を残す" do
    credential = assertion

    expect { log_in(credential) }.to change(Session, :count).by(1)

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["location"]).to eq(root_url)
    expect(cookies[:session_id]).to be_present
    expect(passkey.reload.last_used_at).to be_within(1.minute).of(Time.current)
    expect(passkey.sign_count).to eq(1)
    get root_path
    expect(response).to have_http_status(:ok)
  end

  it "署名の回数を数えない鍵（いつも 0 を返す。iCloud キーチェーンなど）でも、続けて入れる" do
    2.times do
      expect { log_in(assertion(sign_count: 0)) }.to change(Session, :count).by(1)
      expect(response).to have_http_status(:ok)
    end
    expect(passkey.reload.sign_count).to eq(0)
  end

  it "検証の後、セッションを作る前に鍵を全部消す復旧が入っても、消した鍵でのセッションは残さない" do
    credential = assertion
    allow_any_instance_of(WebAuthn::PublicKeyCredentialWithAssertion).to receive(:verify).and_wrap_original do |original, *args, **kwargs|
      original.call(*args, **kwargs).tap { user.recover_from_lost_passkeys!(password: "new-password") }
    end

    expect { log_in(credential) }.not_to change(Session, :count)
    expect(response).to have_http_status(:unprocessable_content)
  end

  it "ログイン前に開こうとした画面へ戻す" do
    get learning_path
    log_in(assertion)

    expect(response.parsed_body["location"]).to eq(learning_url)
  end

  it "同じ応答をもう一度送っても入れない（challenge は使い切り）" do
    credential = assertion
    log_in(credential)
    sign_out

    expect { log_in(credential) }.not_to change(Session, :count)
    expect(response).to have_http_status(:unprocessable_content)
  end

  it "期限を過ぎた challenge への応答では入れない" do
    credential = assertion

    travel WebauthnChallenge::TTL + 1.second do
      expect { log_in(credential) }.not_to change(Session, :count)
    end
    expect(response).to have_http_status(:unprocessable_content)
  end

  it "別のブラウザで出した challenge への応答では入れない" do
    credential = assertion
    reset!

    expect { log_in(credential) }.not_to change(Session, :count)
    expect(response).to have_http_status(:unprocessable_content)
  end

  it "登録の challenge では入れない（用途違い）" do
    sign_in_as(user)
    json_post passkey_registration_path, { credential: reauthentication_assertion(client, owner: user) }
    registration = response.parsed_body
    sign_out

    expect { log_in(assertion(challenge: registration.fetch("challenge"))) }.not_to change(Session, :count)
    expect(response).to have_http_status(:unprocessable_content)
  end

  it "知らない鍵・別のサイトの鍵・本人確認を経ていない応答・持ち主と違う user handle・user handle の無い応答では入れず、challenge も使い切る" do
    stranger = webauthn_client
    stranger.create(challenge: SecureRandom.urlsafe_base64(32), user_verified: true)
    evil = webauthn_client("https://evil.example")
    evil_passkey = register_passkey(evil, owner: user)
    other_user = create(:user)

    [
      -> { assertion(client: stranger) },
      -> { assertion(client: evil) },
      -> { assertion(user_verified: false) },
      -> { assertion(user_handle: other_user.webauthn_id) },
      -> { assertion.tap { |credential| credential["response"].delete("userHandle") } }
    ].each do |build|
      credential = build.call

      expect { log_in(credential) }.not_to change(Session, :count)
      expect(response).to have_http_status(:unprocessable_content)
      expect(WebauthnChallenge.count).to eq(0)
    end
    expect(evil_passkey.reload.last_used_at).to be_nil
  end

  describe "壊れた応答" do
    encode = ->(bytes) { Base64.urlsafe_encode64(bytes, padding: false) }
    broken = {
      "解読できない authenticatorData と signature" => ->(c) { c.merge("response" => c["response"].merge("clientDataJSON" => "e30", "authenticatorData" => "AA", "signature" => "AA")) },
      "clientDataJSON が JSON でない" => ->(c) { c["response"]["clientDataJSON"] = encode.("{not json"); c },
      "authenticatorData が短い" => ->(c) { c["response"]["authenticatorData"] = encode.("short"); c },
      "type が public-key でない" => ->(c) { c.merge("type" => "foo") },
      "id と rawId が合わない" => ->(c) { c.merge("rawId" => "AAAA") },
      "response が文字列" => ->(c) { c.merge("response" => "zzz") }
    }

    broken.each do |name, corrupt|
      it "#{name}なら 500 にせず、入れない" do
        credential = corrupt.call(assertion.deep_dup)

        expect { log_in(credential) }.not_to change(Session, :count)
        expect(response).to have_http_status(:unprocessable_content)
      end
    end
  end

  it "同じ challenge への応答が同時に届いても、ログインは 1 回だけ" do
    challenge = login_options.fetch("challenge")
    credentials = Array.new(3) { |i| assertion(challenge: challenge, sign_count: i + 1) }
    cookie = cookies["_dopafeed_session"]
    hold_challenge_deletion_until(credentials.size)

    threads = credentials.map do |credential|
      Thread.new do
        session = open_session
        session.cookies["_dopafeed_session"] = cookie
        session.post passkey_session_path, params: { credential: credential }.to_json, headers: { "CONTENT_TYPE" => "application/json", "ACCEPT" => "application/json" }
        session.response.status
      end
    end
    expect(threads.map(&:value).sort).to eq([ 200, 422, 422 ])
    expect(Session.count).to eq(1)
  end

  it "ログインの送信は 3 分 10 回まで" do
    credential = assertion
    10.times { log_in({ "id" => "x" }) }

    expect { log_in(credential) }.not_to change(Session, :count)
    expect(response).to have_http_status(:too_many_requests)
  end
end
