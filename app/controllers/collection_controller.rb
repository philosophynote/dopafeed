# 手に入れたカード（完読した {Reading}）の図鑑。読み取り専用で、カードを作るのは判定（{Reading#return!}）だけ。
# 一覧は 1 回で読み込み、段ごとの数もその行から数える（同じ表を何度も舐めない）。今週の 1 行は先週の行も要るので {WeeklyReport} に任せる
class CollectionController < ApplicationController
  def show
    cards = Reading.completed.includes(article: :feed).order(completed_at: :desc, id: :desc).load
    @cards_count = cards.size
    @counts = cards.map(&:tier).tally
    @tags = Tag.with_card_counts.to_a
    # 知らない・どのカードにも付いていないタグは、空の図鑑を見せるより全部を見せる
    @current_tag = @tags.find { |tag| tag.id.to_s == params[:tag].to_s }
    if @current_tag
      tagged = @current_tag.article_tags.pluck(:article_id).to_set
      cards = cards.select { |card| tagged.include?(card.article_id) }
    end
    @cards_by_day = cards.group_by { |card| ReadingDay.of(card.completed_at) }
    @streak_days = ReadingStreak.days
    @weekly = WeeklyReport.new
    @unread_count = unread_count
  end
end
