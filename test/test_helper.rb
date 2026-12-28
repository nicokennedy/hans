ENV["RAILS_ENV"] ||= "test"
# En macOS, pg con cifrado GSS se cuelga en los procesos hijos de los tests en paralelo
# ("Rails test worker … (starting)"). Sin GSS (no se usa en local ni en CI) corren normalmente.
ENV["PGGSSENCMODE"] ||= "disable"
require_relative "../config/environment"
require "rails/test_help"
# Con Minitest 5, Object#stub vive en minitest/mock (no se carga solo).
require "minitest/mock"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    include ActiveJob::TestHelper

    # Próximo día habitual de entrega mayorista (lunes a sábado) cuyo corte (15 h del día
    # anterior) todavía no pasó. Así los tests que crean pedidos "para mañana" no dependen del
    # día ni de la hora en que se corren.
    def next_delivery_date(from: DeliveryDateValidator.earliest_open_date)
      date = from
      date += 1 while DeliveryDateValidator.unavailable_weekdays.include?(date.wday)
      date
    end
  end
end
