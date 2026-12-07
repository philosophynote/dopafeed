# 段は 0 始まりの小数のまま保存する。整数に丸めて保存すると、境界の決め方を後で変えたときに元の値へ戻せない。
class ArticleJudgment < ApplicationRecord
  # レーダーの真上から時計回り。左右に置くと名前が図の外へはみ出すので、長い名前は上下（0 番と 3 番）に置く
  AXES = %w[closeness novelty primary_source usable_now timeliness spread].freeze
  LEVELS = 5

  belongs_to :article

  validates(*AXES, numericality: { in: 0..(LEVELS - 1) }, allow_nil: true)

  scope :judged, -> { AXES.reduce(where.not(judged_at: nil)) { |scope, axis| scope.where.not(axis => nil) } }
  # 前の物差し（独自性・深掘りなどの旧 6 軸）で判定した行。旧い列にだけ値がある
  scope :outdated, -> { where.not(judged_at: nil).where(AXES.index_with { nil }) }
  scope :failed, -> { where.not(failed_at: nil) }

  def self.max_total
    AXES.size * LEVELS
  end

  def judged?
    judged_at.present? && AXES.all? { |axis| self[axis] }
  end

  def outdated?
    judged_at.present? && AXES.none? { |axis| self[axis] }
  end

  # @return [Hash{String => Integer}, nil] 軸ごとの 1〜LEVELS の点。失敗の行は nil
  def points
    AXES.index_with { |axis| self[axis].round + 1 } if judged?
  end

  # 小数の和を丸めると、見せている 6 つの点の和と合計がずれる。
  def total
    points&.values&.sum
  end

  # @return [String] カードの枠の段の名前。判定できなかった記事は一番下の段
  def tier
    (judged? ? Dopamine.rarity_for(total) : Dopamine.base_rarity)[:name]
  end
end
