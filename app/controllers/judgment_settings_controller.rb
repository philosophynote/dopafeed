class JudgmentSettingsController < ApplicationController
  def update
    AppSetting.write!(judgments_enabled: params.expect(:enabled))
    redirect_to learning_path, status: :see_other
  end

  private

  def authentication_return_url
    learning_url
  end
end
