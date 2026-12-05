class Passkey < ApplicationRecord
  DEVICE_NAMES = { /iPhone/ => "iPhone", /iPad/ => "iPad", /Android/ => "Android", /Macintosh/ => "Mac", /Windows/ => "Windows" }.freeze

  belongs_to :user

  validates :external_id, presence: true, uniqueness: true
  validates :public_key, :name, presence: true

  # 読んでから書くと、同じ鍵の並行したログインで小さい回数が後に書かれて戻る。比べるのと書くのを 1 文にする
  def record_use(sign_count:)
    self.class.where(id: id).update_all([ "sign_count = MAX(sign_count, ?), last_used_at = ?", Integer(sign_count), Time.current ]) == 1
  end

  def self.device_name(user_agent)
    DEVICE_NAMES.find { |pattern, _| pattern.match?(user_agent.to_s) }&.last || "端末"
  end
end
