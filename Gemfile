source "https://rubygems.org"

ruby "3.3.7"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 7.1.6"

# The original asset pipeline for Rails [https://github.com/rails/sprockets-rails]
gem "sprockets-rails"

# Use postgresql as the database for Active Record
gem "pg", "~> 1.1"

# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"

# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"

# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"

# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"

# Build JSON APIs with ease [https://github.com/rails/jbuilder]
gem "jbuilder"
gem "flatpickr"

# Use Redis adapter to run Action Cable in production — config/cable.yml
# already declares the redis adapter for production, but the gem itself was
# never added, so broadcasting would crash the first time it runs. Needed
# because Heroku can scale to multiple web dynos, and only Redis pub/sub lets
# a broadcast triggered on one dyno reach a websocket connection held open on
# another. Development/test keep the async/test adapters (no Redis needed).
gem "redis", ">= 4", "< 6"

# Use Kredis to get higher-level data types in Redis [https://github.com/rails/kredis]
# gem "kredis"

# Sends Web Push notifications (VAPID) — actively maintained, pure Ruby,
# no native extensions, works with Ruby 3.3 / Rails 7.1 out of the box.
gem "web-push"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
# gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false


group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ]
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"

  # Add speed badges [https://github.com/MiniProfiler/rack-mini-profiler]
  # gem "rack-mini-profiler"

  # Speed up commands on slow machines / big apps [https://github.com/rails/spring]
  # gem "spring"
end

group :test do
  # Rails 7.1 no es compatible con Minitest 6 (rails test falla en line_filtering): fijamos 5.x.
  gem "minitest", "~> 5.25"
  # Use system testing [https://guides.rubyonrails.org/testing.html#system-testing]
  gem "capybara"
  gem "selenium-webdriver"
end

gem "bootstrap", "~> 5.3"

gem "sassc-rails", "~> 2.1"

gem "devise", "~> 5.0"

gem "caxlsx", "~> 4.4"

# Fotos del catálogo minorista (Active Storage): variantes optimizadas con libvips y
# almacenamiento en Cloudflare R2 (compatible con S3). Ver docs/TIENDA_MINORISTA.md.
gem "image_processing", "~> 1.2"
gem "aws-sdk-s3", "~> 1.170", require: false

# Asistente HANS: API oficial de Anthropic (Claude). Ver app/services/assistant/.
gem "anthropic", "~> 2.25"
