# challenge を cookie に置くと、同じ cookie を送り直すだけで使い回せる。DB の行を消せた要求だけを通す。
class WebauthnChallenge < ApplicationRecord
  TTL = 5.minutes

  enum :purpose, { registration: "registration", authentication: "authentication", reauthentication: "reauthentication" }, validate: true

  validates :challenge, :binding_digest, :expires_at, presence: true

  scope :issued_to, ->(purpose:, binding:) { where(purpose: purpose, binding_digest: digest_binding(binding)) }

  class << self
    # 同じ発行先と用途で出し直したら前の challenge は捨て、使えるものを常に 1 つにする。
    def issue!(purpose:, binding:, challenge:)
      transaction do
        where(expires_at: ..Time.current).delete_all
        issued_to(purpose: purpose, binding: binding).delete_all
        create!(purpose: purpose, binding_digest: digest_binding(binding), challenge: challenge, expires_at: TTL.from_now)
      end
    end

    # 探してから消すまでの間に別の要求が消すことがあるので、消せた行数が 1 のときだけ返す（SQLite の DELETE 1 文は原子的）。
    def consume(purpose:, binding:)
      row = issued_to(purpose: purpose, binding: binding).where(expires_at: Time.current..).order(:id).last
      row.challenge if row && where(id: row.id).delete_all == 1
    end

    # 発行先がログイン前の乱数のとき、DB を読めた人がそれで cookie を作れないようにする。
    def digest_binding(binding)
      OpenSSL::Digest::SHA256.hexdigest(binding)
    end
  end
end
