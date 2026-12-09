require_relative "boot"

require "rails/all"
require_relative "../lib/middleware/hans_domains"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module HansPortal
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 7.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w(assets tasks middleware))

    # Dominios propios: www → apex y dominio público solo con la tienda (ver lib/middleware/hans_domains.rb).
    # Va después de ActionDispatch::SSL (force_ssl), así http → https se resuelve primero.
    config.middleware.use HansDomains::Router
    config.i18n.default_locale = :es
    config.time_zone = "America/Argentina/Buenos_Aires"
    config.active_record.default_timezone = :local

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")
  end
end
