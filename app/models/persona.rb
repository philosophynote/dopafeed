class Persona < ApplicationRecord
  normalizes :name, :title, :color, :description, :system_prompt, with: ->(value) { value.gsub(/\A[[:space:]]+|[[:space:]]+\z/, "") }

  # 声の欄は任意なので、空白だけの入力は「声なし」に戻す
  normalizes :voice_model, :voice_name, :voice_credit, with: ->(value) { value.strip.presence }

  attribute :color, default: "#6B7280"

  scope :ordered, -> { order(:position, :id) }
  scope :enabled, -> { where(enabled: true).ordered }

  SLUG_PREFIX = "persona-".freeze
  SLUG_LETTERS = 8

  before_validation :assign_slug, on: :create, if: -> { slug.blank? }
  # 列の既定が 0 なので、changed? では明示した 0 と渡していないのとを見分けられない
  before_create :place_last, unless: :position_came_from_user?

  validates :slug, presence: true, uniqueness: true, format: { with: /\A[a-z]+(-[a-z]+)*\z/ }
  validates :color, format: { with: /\A#\h{6}\z/ }
  validates :name, :title, :description, :system_prompt, presence: true
  # 音源の規約がクレジットの表記を求めるので、出せる表記の無い声は持たせない
  validates :voice_credit, presence: true, if: :voice_model?

  # 作った音声は人物の今のクレジットを添えて鳴らすので、別の声で作った音声を残すと鳴る声と表記が食い違う
  after_update_commit :purge_speeches, if: -> { saved_change_to_voice_model? || saved_change_to_voice_name? }

  def voiced?
    voice_model.present? && voice_credit.present?
  end

  private

  # 頼んだ印を残すと、音声だけ消えたコメントが作っている途中に見え、押せないまま stale_after_seconds を待つ
  def purge_speeches
    comments = PersonaComment.where(persona_id: slug)
    comments.update_all(speech_requested_at: nil, speech_failed_at: nil, speech_error: nil)
    comments.with_attached_speech.find_each { |comment| comment.speech.purge_later if comment.speech.attached? }
  end

  # 名前は日本語なので slug に起こせない。利用者に見せない内部の鍵なので乱数でよい
  def assign_slug
    self.slug = SLUG_PREFIX + SecureRandom.alphanumeric(SLUG_LETTERS, chars: ("a".."z").to_a)
  end

  def place_last
    self.position = (self.class.maximum(:position) || -1) + 1
  end
end
