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
end

RSpec.configure do |config|
  config.include WebauthnHelper, type: :request
end
