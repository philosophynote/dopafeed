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

    credential, passkey = verify_assertion(challenge, Passkey.all, require_user_handle: true)
    return render_ceremony_error unless passkey

    session.delete(:webauthn_browser)
    return render_ceremony_error unless start_session_with(passkey, credential)

    render json: { location: after_authentication_url }
  end

  private

  # 鍵を全部消す復旧と並ぶと、消した鍵でセッションができて残る。鍵が残っていることを確かめるのと
  # セッションを作るのを同じトランザクションにし、SQLite の書き込みの錠で復旧の前か後かに分ける
  def start_session_with(passkey, credential)
    Passkey.transaction do
      next false unless passkey.record_use(sign_count: credential.sign_count)

      start_new_session_for passkey.user
      true
    end
  end
end
