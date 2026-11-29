require "capybara/selenium/driver"

# Capybara 3.40.0 の ChromeDriver#reset! は Storage.clearDataForOrigin に origin "*" を渡し、
# Chrome 158 からは「* is not a valid URL」で拒まれて全ての system の例が後始末で落ちる。
# options の clear_local_storage / clear_session_storage を変えてもこの呼び出しは省けないため、origin をテストのサーバーに差し替える。
# storageTypes の local_storage は sessionStorage も消すので、cookie だけを消す代わりの手では例をまたいで sessionStorage が残る。
# Capybara を上げたら、"*" を送らなくなったかを確かめてこのファイルを外す。
module ChromeSessionReset
  private

  def execute_cdp(cmd, params = {})
    return super unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

    super(cmd, params.merge(origin: Capybara.current_session.server.base_url))
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeSessionReset)
