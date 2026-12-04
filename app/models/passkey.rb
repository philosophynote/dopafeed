class Passkey < ApplicationRecord
  # iPad は既定で Mac の User-Agent を名乗るので、iPad の行より Macintosh を後に見る
  DEVICE_NAMES = { /iPhone/ => "iPhone", /iPad/ => "iPad", /Android/ => "Android", /Macintosh/ => "Mac", /Windows/ => "Windows" }.freeze

  belongs_to :user

  validates :external_id, presence: true, uniqueness: true
  validates :public_key, :name, presence: true

  def self.device_name(user_agent)
    DEVICE_NAMES.find { |pattern, _| pattern.match?(user_agent.to_s) }&.last || "端末"
  end
end
