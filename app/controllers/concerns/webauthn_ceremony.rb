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

  def render_ceremony_error(message = "うまくいきませんでした。もう一度試してください")
    render json: { error: message }, status: :unprocessable_entity
  end
end
