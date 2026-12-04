RSpec.describe WebauthnChallenge do
  let(:binding) { "session:1" }

  def issue(purpose: :registration, binding: self.binding, challenge: SecureRandom.urlsafe_base64(32))
    WebauthnChallenge.issue!(purpose: purpose, binding: binding, challenge: challenge)
    challenge
  end

  describe ".consume" do
    it "発行した challenge を一度だけ返し、二度目は nil" do
      challenge = issue

      expect(WebauthnChallenge.consume(purpose: :registration, binding: binding)).to eq(challenge)
      expect(WebauthnChallenge.consume(purpose: :registration, binding: binding)).to be_nil
    end

    it "期限を過ぎた challenge は返さない" do
      issue

      travel WebauthnChallenge::TTL + 1.second do
        expect(WebauthnChallenge.consume(purpose: :registration, binding: binding)).to be_nil
      end
    end

    it "用途が違えば返さない（ログイン用で登録を通さない）" do
      issue(purpose: :authentication)

      expect(WebauthnChallenge.consume(purpose: :registration, binding: binding)).to be_nil
    end

    it "発行先と別のセッションには返さない" do
      issue

      expect(WebauthnChallenge.consume(purpose: :registration, binding: "session:2")).to be_nil
    end

    it "同時に消費しても成功は 1 件だけ" do
      challenge = issue
      ready = Concurrent::CountDownLatch.new(5)
      go = Concurrent::CountDownLatch.new(1)

      threads = Array.new(5) do
        Thread.new do
          ready.count_down
          go.wait
          WebauthnChallenge.consume(purpose: :registration, binding: binding)
        end
      end
      ready.wait
      go.count_down

      expect(threads.map(&:value).compact).to eq([ challenge ])
    end
  end

  describe ".issue!" do
    it "同じ発行先・用途で発行し直すと、前の challenge は使えなくなる" do
      issue(challenge: "old")
      newer = issue(challenge: "new")

      expect(WebauthnChallenge.consume(purpose: :registration, binding: binding)).to eq(newer)
      expect(WebauthnChallenge.count).to eq(0)
    end

    it "発行先・用途が違う challenge は残す" do
      issue(purpose: :authentication)
      issue(binding: "session:2")

      expect { issue }.to change(WebauthnChallenge, :count).by(1)
    end

    it "期限を過ぎた行を掃除する" do
      issue(binding: "session:2")

      travel WebauthnChallenge::TTL + 1.second do
        issue
        expect(WebauthnChallenge.count).to eq(1)
      end
    end

    it "発行先をそのまま保存しない" do
      issue(binding: "nonce:secret-value")

      expect(WebauthnChallenge.sole.binding_digest).not_to include("secret-value")
    end
  end
end
