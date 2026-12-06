# DB に持たないのは、読む端末ごとに使い分けたいから
class FlowSwitchesController < ApplicationController
  def update
    if params[:enabled] == "0"
      cookies.permanent[:flow_off] = { value: "1", httponly: true, same_site: :lax }
    else
      cookies.delete(:flow_off)
    end
    request.xhr? ? head(:no_content) : redirect_to(root_path)
  end
end
