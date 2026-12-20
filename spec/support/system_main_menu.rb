module SystemMainMenu
  def open_settings_from_main
    find("header summary[aria-label='並び順と設定']").click
    find("header details").click_on("設定")
  end
end
RSpec.configure { |config| config.include SystemMainMenu, type: :system }
