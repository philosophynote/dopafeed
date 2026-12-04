class PasskeyRegistrationsController < ApplicationController
  include WebauthnCeremony

  rate_limit to: 10, within: 3.minutes, only: :create,
    with: -> { render json: { error: "試行が多すぎます。少し待ってからもう一度" }, status: :too_many_requests }

  # 盗まれた cookie だけで他人のパスキーを足させないよう、足すたびにパスワードを確かめてから challenge を出す。
  def create
    user = Current.user
    return render_ceremony_error("パスワードが違います") unless user.authenticate(params[:password].to_s)

    options = WebAuthn::Credential.options_for_create(
      user: { id: user.webauthn_id, name: "dopafeed", display_name: "Dopafeed" },
      exclude: user.passkeys.pluck(:external_id),
      authenticator_selection: { resident_key: "required", user_verification: "required" }
    )
    WebauthnChallenge.issue!(purpose: :registration, holder: webauthn_holder, challenge: options.challenge)
    render json: options
  end
end
