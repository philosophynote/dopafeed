RSpec.shared_context "タグ付けが設定済み" do
  let(:max_per_card) { 3 }

  before { allow(Dopamine).to receive(:settings).and_return(Dopamine.settings.merge(tags: { max_per_card: max_per_card })) }

  around { |example| with_env("ANTHROPIC_API_KEY" => "test-key") { example.run } }
end
