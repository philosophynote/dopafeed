require "webauthn/fake_client"

module WebauthnHelper
  def webauthn_client(origin = Rails.application.config_for(:webauthn)[:origin])
    WebAuthn::FakeClient.new(origin)
  end

  def json_post(path, body, env: {})
    post path, params: body.to_json, headers: { "CONTENT_TYPE" => "application/json", "ACCEPT" => "application/json" }, env: env
  end

  def registration_options(password: "password")
    json_post passkey_registration_path, { password: password }
    response.parsed_body
  end

  # 登録の画面を通さず、認証器が作った鍵をそのまま保存する（登録の検証は passkeys_spec が見る）
  def register_passkey(client, owner:, name: "iPhone")
    created = WebAuthn::Credential.from_create(client.create(challenge: SecureRandom.urlsafe_base64(32), user_verified: true))
    owner.passkeys.create!(external_id: created.id, public_key: created.public_key, sign_count: created.sign_count, name: name)
  end

  def reauthentication_assertion(client, owner:, sign_count: 1, user_verified: true)
    json_post passkey_reauthentication_path, {}
    client.get(challenge: response.parsed_body.fetch("challenge"), user_verified: user_verified,
               user_handle: Base64.urlsafe_decode64(owner.webauthn_id), sign_count: sign_count)
  end
end

RSpec.configure do |config|
  config.include WebauthnHelper, type: :request
end
