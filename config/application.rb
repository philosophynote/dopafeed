require_relative "boot"

require "rails/all"

Bundler.require(*Rails.groups)

module Dopafeed
  class Application < Rails::Application
    config.load_defaults 8.1

    config.autoload_lib(ignore: %w[assets tasks])

    config.time_zone = "Tokyo"

    # Active Storage の既定の経路（direct upload・Disk への PUT）は認証を通らないので出さない。音声は認証付きのコントローラから送る
    config.active_storage.draw_routes = false
  end
end
