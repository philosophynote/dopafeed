# DB に持たないのは、読む端末ごとに使い分けたいから
class ArticleOrdersController < ApplicationController
  def update
    if Article::ORDERS.key?(params[:order]) && params[:order] != Article::DEFAULT_ORDER
      cookies.permanent[:article_order] = { value: params[:order], httponly: true, same_site: :lax }
    else
      cookies.delete(:article_order)
    end
    redirect_to root_path(feed: (params[:feed].presence if params[:feed].is_a?(String)))
  end
end
