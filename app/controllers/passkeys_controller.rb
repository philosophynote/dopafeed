class PasskeysController < ApplicationController
  include WebauthnCeremony

  limits_reauthentication only: :destroy

  def index
    @passkeys = Current.user.passkeys.order(:created_at)
  end

  # 検証より先に challenge を使い切る。検証に落ちた応答で同じ challenge をもう一度試させない。
  def create
    challenge, purpose = consume_registration_challenge
    return render_ceremony_error unless challenge

    credential = verified_registration(challenge)
    return render_ceremony_error unless credential
    return render_ceremony_error unless save_passkey(credential, first: purpose == :first_registration)

    flash[:notice] = "パスキーを足しました"
    render json: { location: passkeys_path }, status: :created
  rescue ActiveRecord::RecordInvalid
    render_ceremony_error
  end

  def destroy
    passkey = Current.user.passkeys.find(params[:id])
    return render_ceremony_error(reauthentication_error_for(Current.user)) unless reauthenticated?(Current.user)
    return render_ceremony_error("最後のパスキーは外せません") unless Passkey.remove_keeping_one(user: Current.user, id: passkey.id)

    flash[:notice] = "パスキーを外しました"
    render json: { location: passkeys_path }
  end

  private

  def consume_registration_challenge
    %i[registration first_registration].each do |purpose|
      challenge = WebauthnChallenge.consume(purpose: purpose, holder: webauthn_holder)
      return [ challenge, purpose ] if challenge
    end
    nil
  end

  # パスワードで確かめた後に別の鍵が足されていたら、閉じた入口で 2 本目を足すことになる。数えるのと保存を錠の中で行う
  def save_passkey(credential, first:)
    Current.user.with_lock do
      next false if first && Current.user.passkeys.exists?

      Current.user.passkeys.create!(external_id: credential.id, public_key: credential.public_key, sign_count: credential.sign_count,
                                    name: Passkey.device_name(request.user_agent))
    end
  end

  # gem は応答の id と rawId の一致しか見ず、公開鍵は署名された authenticatorData から取る。
  # 保存する id がその公開鍵の鍵のものだと確かめないと、別の鍵の id で公開鍵を登録できてしまう
  def verified_registration(challenge)
    raw = credential_params
    with_untrusted_credential do
      credential = WebAuthn::Credential.from_create(raw)
      credential.verify(challenge, user_verification: true)
      credential if credential.response.authenticator_data.credential.id == credential.raw_id
    end
  end
end
