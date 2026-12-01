RSpec.describe Speech::Budget do
  it "既定の上限は config/dopamine.yml の speech.monthly_call_limit" do
    allow(Dopamine).to receive(:settings).and_return(Dopamine.settings.merge(speech: { monthly_call_limit: 7 }))
    expect(described_class.new.limit).to eq(7)
  end

  it "上限未満なら record! が台帳に 1 行足し、残りが減る。Claude の日次の台帳には数えない" do
    budget = described_class.new(limit: 2)

    expect { budget.record!(model: "tsumugi") }.to change(SpeechCall, :count).by(1)
    expect(ClaudeApiCall.count).to eq(0)
    expect(SpeechCall.last.model).to eq("tsumugi")
    expect(budget.remaining).to eq(1)
    expect(budget).not_to be_exhausted
  end

  it "上限ちょうどで Exhausted を投げ、行は作らない" do
    budget = described_class.new(limit: 1)
    budget.record!(model: "tsumugi")

    expect(budget).to be_exhausted
    expect { expect { budget.record!(model: "tsumugi") }.to raise_error(Speech::Budget::Exhausted) }.not_to change(SpeechCall, :count)
  end

  it "数えるのは今月（東京の暦月）の分だけで、先月の呼び出しは数えない" do
    travel_to Time.zone.local(2026, 12, 1, 0, 30) do
      SpeechCall.create!(model: "tsumugi", created_at: Time.zone.local(2026, 11, 30, 23, 59))
      expect(described_class.new(limit: 1).remaining).to eq(1)
    end
  end

  it "reserve! は本数分を一度に台帳へ書き、残りが足りなければ 1 行も書かずに Exhausted（並んだ Job が途中まで使って止まらない）" do
    budget = described_class.new(limit: 3)
    budget.record!(model: "tsumugi")

    expect { expect { budget.reserve!(model: "tsumugi", count: 3) }.to raise_error(Speech::Budget::Exhausted) }.not_to change(SpeechCall, :count)
    expect { budget.reserve!(model: "tsumugi", count: 2) }.to change(SpeechCall, :count).by(2)
  end

  it "ensure_room! は残りが足りなければ台帳を減らさず Exhausted" do
    budget = described_class.new(limit: 2)
    budget.record!(model: "tsumugi")

    expect { budget.ensure_room!(2) }.to raise_error(Speech::Budget::Exhausted)
    expect { budget.ensure_room!(1) }.not_to raise_error
  end
end
