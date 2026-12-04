RSpec.describe "config/webauthn.yml" do
  let(:production) { Rails.application.config_for(:webauthn, env: "production") }
  let(:host) { YAML.load_file(Rails.root.join("config/deploy.yml")).dig("proxy", "host") }

  it "本番の origin と RP ID は deploy.yml の proxy.host（https）に揃う" do
    expect(production[:origin]).to eq("https://#{host}")
    expect(production[:rp_id]).to eq(host)
  end

  it "WebAuthn の検証はこの環境の origin と RP ID だけを受ける" do
    current = Rails.application.config_for(:webauthn)

    expect(WebAuthn.configuration.allowed_origins).to eq([ current[:origin] ])
    expect(WebAuthn.configuration.rp_id).to eq(current[:rp_id])
  end
end
