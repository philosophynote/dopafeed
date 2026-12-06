RSpec.describe AppSetting do
  it "行が無ければ判定はオンとして扱い、読むだけでは行を作らない" do
    expect(described_class).to be_judgments_enabled
    expect(described_class.count).to eq(0)
  end

  it "write! は 1 行だけを書き、何度呼んでも行は増えない" do
    described_class.write!(judgments_enabled: false)
    described_class.write!(judgments_enabled: false)

    expect(described_class.count).to eq(1)
    expect(described_class).not_to be_judgments_enabled
  end

  it "オフからオンに戻せる" do
    described_class.write!(judgments_enabled: false)
    described_class.write!(judgments_enabled: true)

    expect(described_class).to be_judgments_enabled
  end
end
