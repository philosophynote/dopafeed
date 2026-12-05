class PasskeyReauthenticationsController < ApplicationController
  include WebauthnCeremony

  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { render_too_many_requests }

  def create
    options = WebAuthn::Credential.options_for_get(allow: Current.user.passkeys.pluck(:external_id), user_verification: "required")
    WebauthnChallenge.issue!(purpose: :reauthentication, holder: webauthn_holder, challenge: options.challenge)
    render json: options
  end
end
