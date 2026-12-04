module WebauthnCeremony
  extend ActiveSupport::Concern

  # 壊れた応答は gem の中で base64・CBOR の解読に失敗し、WebAuthn::Error 以外でも落ちる
  MALFORMED_CREDENTIAL = [ WebAuthn::Error, ArgumentError, TypeError, KeyError, NoMethodError, EOFError ].freeze

  private

  def webauthn_holder
    "session:#{Current.session.id}"
  end

  def credential_params
    params.require(:credential).permit(:id, :rawId, :type, :authenticatorAttachment,
      response: [ :clientDataJSON, :attestationObject, :authenticatorData, :signature, :userHandle, :publicKey, :publicKeyAlgorithm, { transports: [] } ],
      clientExtensionResults: {}).to_h
  end

  def render_ceremony_error(message = "うまくいきませんでした。もう一度試してください")
    render json: { error: message }, status: :unprocessable_entity
  end
end
