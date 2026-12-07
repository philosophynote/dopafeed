# 旧い 6 軸の列は消さない。消すと前の物差しの点が失われ、物差しを戻すときに判定し直す費用が掛かる。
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
