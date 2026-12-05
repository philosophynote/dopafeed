# WebAuthn は RP ID に IP アドレスを使えない。Capybara の既定の 127.0.0.1 ではなく localhost で開き、
# 検証側の origin と RP ID もその port に合わせる。
module SystemWebauthn
  def use_virtual_authenticator
    @webauthn_saved = [ Capybara.app_host, WebAuthn.configuration.allowed_origins, WebAuthn.configuration.rp_id ]
    visit "/up"
    origin = "http://localhost:#{Capybara.current_session.server.port}"
    Capybara.app_host = origin
    WebAuthn.configuration.allowed_origins = [ origin ]
    WebAuthn.configuration.rp_id = "localhost"
    visit "/up"
    add_authenticator
  end

  # 登録済みの鍵がある認証器では excludeCredentials で作れない。別の端末に持ち替えたことにする
  def switch_to_another_device
    @authenticator.remove!
    add_authenticator
  end

  def add_authenticator
    @authenticator = page.driver.browser.add_virtual_authenticator(
      Selenium::WebDriver::VirtualAuthenticatorOptions.new(protocol: :ctap2, transport: :internal, resident_key: true, user_verification: true, user_consenting: true, user_verified: true)
    )
  end

  def restore_webauthn_host
    Capybara.app_host, WebAuthn.configuration.allowed_origins, WebAuthn.configuration.rp_id = @webauthn_saved if @webauthn_saved
  end
end

RSpec.configure do |config|
  config.include SystemWebauthn, type: :system
  config.before(:each, :webauthn) { use_virtual_authenticator }
  config.after(:each, :webauthn) { restore_webauthn_host }
end
