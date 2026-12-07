# 旧い 6 軸の列は消さない。物差しを戻すときに、前の判定をそのまま使える。
class AddRecommendationAxesToArticleJudgments < ActiveRecord::Migration[8.1]
  def change
    change_table :article_judgments, bulk: true do |t|
      t.float :closeness
      t.float :novelty
      t.float :primary_source
      t.float :usable_now
      t.float :timeliness
      t.float :spread
    end
  end
end
