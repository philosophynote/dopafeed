source "https://rubygems.org"

gem "rails", "~> 8.1.4"
gem "propshaft"
gem "sqlite3", ">= 2.1"
gem "puma", ">= 5.0"
gem "importmap-rails"
gem "turbo-rails"
gem "stimulus-rails"
gem "tailwindcss-rails"
gem "jbuilder"

gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

gem "solid_cache"
gem "solid_queue"
gem "solid_cable"

gem "bootsnap", require: false

gem "kamal", require: false

gem "thruster", require: false

gem "image_processing", "~> 2.2"

gem "feedjira"
gem "ruby-readability"
gem "guess_html_encoding"

gem "ruby_llm", "~> 2.2"

gem "web-push"
gem "webauthn", "~> 3.5"

gem "octokit"
gem "faraday-retry"

group :development, :test do
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  gem "bundler-audit", require: false

  gem "brakeman", require: false

  gem "rubocop-rails-omakase", require: false

  gem "rspec-rails"
  gem "factory_bot_rails"
end

group :development do
  gem "web-console"

  gem "erb_lint", require: false

  gem "lefthook", require: false
end

group :test do
  gem "capybara"
  gem "selenium-webdriver"

  gem "vcr"
  gem "webmock"
end
