class PasskeysController < ApplicationController
  include WebauthnCeremony

  rate_limit to: 10, within: 3.minutes, only: :destroy,
    with: -> { redirect_to passkeys_path, alert: "試行が多すぎます。少し待ってからもう一度", status: :see_other }

  def index
    @passkeys = Current.user.passkeys.order(:created_at)
  end

  # 検証より先に challenge を使い切る。検証に落ちた応答で同じ challenge をもう一度試させない。
  def create
    challenge = WebauthnChallenge.consume(purpose: :registration, holder: webauthn_holder)
    return render_ceremony_error unless challenge

    credential = verified_registration(challenge)
    return render_ceremony_error unless credential

    Current.user.passkeys.create!(external_id: credential.id, public_key: credential.public_key, sign_count: credential.sign_count,
                                  name: Passkey.device_name(request.user_agent))
    flash[:notice] = "パスキーを足しました"
    render json: { location: passkeys_path }, status: :created
  rescue ActiveRecord::RecordInvalid
    render_ceremony_error
  end

  def destroy
    passkey = Current.user.passkeys.find(params[:id])
    return redirect_to(passkeys_path, alert: "パスワードが違います", status: :see_other) unless Current.user.authenticate(params[:password].to_s)

    passkey.destroy!
    redirect_to passkeys_path, notice: "パスキーを外しました", status: :see_other
  end

  private

  def verified_registration(challenge)
    WebAuthn::Credential.from_create(credential_params).tap { |credential| credential.verify(challenge, user_verification: true) }
  rescue *MALFORMED_CREDENTIAL
    nil
  end
end
