class PasskeyRegistrationsController < ApplicationController
  include WebauthnCeremony

  limits_reauthentication only: :create

  # 盗まれた cookie だけで他人のパスキーを足させないよう、足すたびに確かめてから challenge を出す。
  def create
    user = Current.user
    first = user.passkeys.none?
    return render_ceremony_error(reauthentication_error_for(user)) unless reauthenticated?(user)

    options = WebAuthn::Credential.options_for_create(
      user: { id: user.webauthn_id, name: "dopafeed", display_name: "Dopafeed" },
      exclude: user.passkeys.pluck(:external_id),
      authenticator_selection: { resident_key: "required", user_verification: "required" }
    )
    WebauthnChallenge.issue!(purpose: first ? :first_registration : :registration, holder: webauthn_holder, challenge: options.challenge)
    render json: options
  end
end
