class CardsController < ApplicationController
  def show
    @card = Reading.completed.includes(article: %i[feed judgment tags]).find(params[:id])
    @back_tag = Tag.find_by(id: params[:tag]) if params[:tag].present?
    @unread_count = unread_count
  end
end
