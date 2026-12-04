class PasskeySessionsController < ApplicationController
  include WebauthnCeremony

  allow_unauthenticated_access only: %i[options create]
  rate_limit to: 10, within: 3.minutes, only: :options, name: "options", with: -> { render_too_many_requests }
  rate_limit to: 10, within: 3.minutes, only: :create, name: "create", with: -> { render_too_many_requests }

  # 鍵を指定しない（allowCredentials を空にする）。ユーザー名を打たせず、端末に選べる鍵を出させる。
  def options
    options = WebAuthn::Credential.options_for_get(user_verification: "required")
    WebauthnChallenge.issue!(purpose: :authentication, holder: webauthn_holder, challenge: options.challenge)
    render json: options
  end

  def create
    challenge = WebauthnChallenge.consume(purpose: :authentication, holder: webauthn_holder)
    return render_ceremony_error unless challenge

    passkey = verify_assertion(challenge, Passkey.all, require_user_handle: true)
    return render_ceremony_error unless passkey

    session.delete(:webauthn_browser)
    start_new_session_for passkey.user
    render json: { location: after_authentication_url }
  end
end
