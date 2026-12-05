webauthn = Rails.application.config_for(:webauthn)

WebAuthn.configure do |config|
  config.allowed_origins = [ webauthn[:origin] ]
  config.rp_id = webauthn[:rp_id]
  config.rp_name = "Dopafeed"
end
