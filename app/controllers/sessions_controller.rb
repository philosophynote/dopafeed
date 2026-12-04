class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[ new create ]
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_session_path, alert: "試行が多すぎます。少し待ってからもう一度" }

  def new
    @password_login_open = password_login_open?
  end

  def create
    unless password_login_open?
      return redirect_to(new_session_path, alert: "パスワードでのログインは閉じています。パスキーでログインしてください")
    end

    if user = authenticate(params[:password].to_s)
      start_new_session_for user
      redirect_to after_authentication_url
    else
      redirect_to new_session_path, alert: "パスワードが違います"
    end
  end

  def destroy
    terminate_session
    redirect_to new_session_path, status: :see_other
  end

  private

  # 鍵を 1 本でも足したら、推測できる文字列での入口を閉じる（ADR 0041）
  def password_login_open?
    !Passkey.exists?
  end

  # メールは送られてこないので、唯一のユーザーのメールで照合する（ADR 0005）。
  # 人数の不整合で 500 にすると復旧の手がかりも消えるため、認証失敗として扱う。
  def authenticate(password)
    User.authenticate_by(email_address: User.sole.email_address, password: password)
  rescue ActiveRecord::RecordNotFound, ActiveRecord::SoleRecordExceeded
    nil
  end
end
