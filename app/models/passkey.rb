class Passkey < ApplicationRecord
  DEVICE_NAMES = { /iPhone/ => "iPhone", /iPad/ => "iPad", /Android/ => "Android", /Macintosh/ => "Mac", /Windows/ => "Windows" }.freeze

  belongs_to :user

  validates :external_id, presence: true, uniqueness: true
  validates :public_key, :name, presence: true

  # 数えてから消すまでの間に別の削除が入ると 0 本になる。数えるのと消すのを 1 文にし、SQLite の書き込みの錠で直列にする
  def self.remove_keeping_one(user:, id:)
    user.with_lock do
      where(id: id, user_id: user.id)
        .where("(SELECT COUNT(*) FROM passkeys AS siblings WHERE siblings.user_id = ?) > 1", user.id)
        .delete_all == 1
    end
  end

  # 読んでから書くと、同じ鍵の並行したログインで小さい回数が後に書かれて戻る。比べるのと書くのを 1 文にする
  def record_use(sign_count:)
    self.class.where(id: id).update_all([ "sign_count = MAX(sign_count, ?), last_used_at = ?", Integer(sign_count), Time.current ]) == 1
  end

  def self.device_name(user_agent)
    DEVICE_NAMES.find { |pattern, _| pattern.match?(user_agent.to_s) }&.last || "端末"
  end
end
