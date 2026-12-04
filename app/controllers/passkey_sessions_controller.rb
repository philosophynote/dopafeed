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

    credential, passkey = verified_authentication(challenge)
    return render_ceremony_error unless passkey

    passkey.update!(sign_count: credential.sign_count, last_used_at: Time.current)
    session.delete(:webauthn_browser)
    start_new_session_for passkey.user
    render json: { location: after_authentication_url }
  end

  private

  def verified_authentication(challenge)
    raw = credential_params
    with_untrusted_credential do
      credential = WebAuthn::Credential.from_get(raw)
      passkey = Passkey.find_by(external_id: credential.id)
      # 鍵の id だけを信じると、別の持ち主として作られた応答でも通る。端末が返す user handle とも突き合わせる。
      # 鍵を指定しない認証では、端末は user handle を必ず返す（WebAuthn の仕様）ので、無い応答は拒む
      next if passkey.nil? || credential.user_handle != passkey.user.webauthn_id

      credential.verify(challenge, public_key: passkey.public_key, sign_count: passkey.sign_count, user_verification: true)
      [ credential, passkey ]
    end
  end
end
