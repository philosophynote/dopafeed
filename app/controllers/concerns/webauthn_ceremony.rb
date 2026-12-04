module WebauthnCeremony
  extend ActiveSupport::Concern

  # 盗まれた cookie から、IP を変えながら再認証を総当たりさせない。入口が複数あるので数えをユーザーで共有する
  REAUTHENTICATION_LIMIT = 10
  REAUTHENTICATION_WINDOW = 3.minutes

  class_methods do
    def limits_reauthentication(only:)
      before_action :limit_reauthentication, only: only
    end
  end

  private

  def limit_reauthentication
    count = Rails.cache.increment("passkey-reauthentication:#{Current.user.id}", 1, expires_in: REAUTHENTICATION_WINDOW)
    render_too_many_requests if count.to_i > REAUTHENTICATION_LIMIT
  end

  def render_too_many_requests
    message = "試行が多すぎます。少し待ってからもう一度"
    respond_to do |format|
      format.json { render json: { error: message }, status: :too_many_requests }
      format.any { redirect_to passkeys_path, alert: message, status: :see_other }
    end
  end

  # 壊れた応答は gem の中の base64・JSON・CBOR・bindata の解読や型の検査で、WebAuthn::Error 以外の例外になる。
  # どれも応答の誤りなので、gem を呼ぶ範囲だけで拾って拒む（自前のコードの不具合まで隠さないよう範囲を絞る）
  def with_untrusted_credential
    yield
  rescue StandardError => e
    Rails.logger.info("WebAuthn の応答を拒んだ: #{e.class}: #{e.message}")
    nil
  end

  # ログイン前は Session が無いので、cookie session（暗号化）に置いた乱数でブラウザを見分ける
  def webauthn_holder
    return "session:#{Current.session.id}" if Current.session

    "browser:#{session[:webauthn_browser] ||= SecureRandom.base58(32)}"
  end

  def credential_params
    credential = params.require(:credential)
    raise ActionController::BadRequest, "credential は object で送る" unless credential.is_a?(ActionController::Parameters)

    credential.permit(:id, :rawId, :type, :authenticatorAttachment,
      response: [ :clientDataJSON, :attestationObject, :authenticatorData, :signature, :userHandle, :publicKey, :publicKeyAlgorithm, { transports: [] } ],
      clientExtensionResults: {}).to_h
  end

  # 鍵の id だけを信じると、別の持ち主として作られた応答でも通る。端末が返す user handle とも突き合わせる。
  # 鍵を指定しない認証（ログイン）では端末は user handle を必ず返すので、無い応答は拒む。
  # 鍵を指定する認証（再認証）では仕様上 null を返してよく、持ち主は passkeys の絞り込みで確かめる
  def verify_assertion(challenge, passkeys, require_user_handle:)
    raw = credential_params
    credential, passkey = with_untrusted_credential do
      credential = WebAuthn::Credential.from_get(raw)
      passkey = passkeys.find_by(external_id: credential.id)
      next if passkey.nil?
      next if (require_user_handle || credential.user_handle) && credential.user_handle != passkey.user.webauthn_id

      credential.verify(challenge, public_key: passkey.public_key, sign_count: passkey.sign_count, user_verification: true)
      [ credential, passkey ]
    end
    return unless passkey

    passkey.update!(sign_count: credential.sign_count, last_used_at: Time.current)
    passkey
  end

  # 閉じた入口の文字列で確かめられると、盗まれた cookie とパスワードだけで鍵を足せてしまう
  def reauthenticated?(user)
    return user.authenticate(params[:password].to_s).present? unless user.passkeys.exists?
    return false unless params[:credential]

    challenge = WebauthnChallenge.consume(purpose: :reauthentication, holder: webauthn_holder)
    challenge.present? && verify_assertion(challenge, user.passkeys, require_user_handle: false).present?
  end

  def reauthentication_error_for(user)
    user.passkeys.exists? ? "Face ID で確かめられませんでした" : "パスワードが違います"
  end

  def render_ceremony_error(message = "うまくいきませんでした。もう一度試してください")
    render json: { error: message }, status: :unprocessable_entity
  end
end
