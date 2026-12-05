# challenge を cookie に置くと、同じ cookie を送り直すだけで使い回せる。DB の行を消せた要求だけを通す。
class WebauthnChallenge < ApplicationRecord
  TTL = 5.minutes
  # 端末で鍵を選んでいる間に期限が切れないよう、ブラウザは期限より早めに取り直す
  REFRESH_AFTER = TTL - 1.minute

  # パスワードで確かめた登録（first_registration）は、鍵が 0 本の間しか保存できない。鍵で確かめた登録と混ぜない
  enum :purpose, { registration: "registration", first_registration: "first_registration",
                   authentication: "authentication", reauthentication: "reauthentication" }, validate: true

  validates :challenge, :holder, :expires_at, presence: true

  class << self
    # 使える challenge を発行先・用途ごとに 1 つに保つ。古いものを残すと、出し直す前の challenge でも通ってしまう。
    def issue!(purpose:, holder:, challenge:)
      raise ArgumentError, "発行先が空です" unless valid_holder?(holder)

      transaction do
        where(expires_at: ..Time.current).delete_all
        where(purpose: purpose, holder: holder).delete_all
        create!(purpose: purpose, holder: holder, challenge: challenge, expires_at: TTL.from_now)
      end
    end

    # 探してから消すまでの間に別の要求が消すことがあるので、消せた行数が 1 のときだけ返す（SQLite の DELETE 1 文は原子的）。
    # 外側のトランザクションが巻き戻ると消した行が戻って使い回せるので、トランザクションの中では呼ばない。
    def consume(purpose:, holder:)
      return unless valid_holder?(holder)

      row = where(purpose: purpose, holder: holder).where(expires_at: Time.current..).order(:id).last
      row.challenge if row && where(id: row.id).delete_all == 1
    end

    private

    # 空の発行先を通すと、cookie を持たない要求どうしが同じ challenge を取り合える。
    def valid_holder?(holder)
      holder.is_a?(String) && holder.present?
    end
  end
end
