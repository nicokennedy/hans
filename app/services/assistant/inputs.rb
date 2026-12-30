module Assistant
  # Lectura estricta de lo que manda Claude en las herramientas. Nada se adivina: un dato que no
  # se puede leer sin ambigüedad devuelve un error para que el asistente se lo pregunte al usuario.
  module Inputs
    MAX_CENTS = 2_000_000_000

    module_function

    # Importe en pesos (número o texto) -> centavos enteros. nil si no es un importe válido.
    def cents(value)
      case value
      when Integer
        value * 100
      when Float
        return nil unless value.finite?

        (BigDecimal(value.to_s) * 100).round(0, half: :up).to_i
      when String
        text = value.strip
        return nil if text.empty?

        if text.match?(/\A\d+(\.\d{1,2})?\z/) && !text.match?(/\A\d{1,3}\.\d{3}\z/)
          (BigDecimal(text) * 100).round(0, half: :up).to_i
        else
          CustomerAccounts::Money.parse_pesos(text)
        end
      end
    rescue ArgumentError
      nil
    end

    def positive_cents(value)
      result = cents(value)
      result if result && result.positive? && result <= MAX_CENTS
    end

    def non_negative_cents(value)
      result = cents(value)
      result if result && result >= 0 && result <= MAX_CENTS
    end

    # Fecha ISO (AAAA-MM-DD). Claude convierte "mañana", "el viernes", etc. con la fecha actual
    # que recibe en cada mensaje; acá solo se acepta una fecha concreta.
    def date(value)
      text = value.to_s.strip
      return nil unless text.match?(/\A\d{4}-\d{2}-\d{2}\z/)

      Date.iso8601(text)
    rescue ArgumentError
      nil
    end

    def id(value)
      text = value.to_s.strip
      text.match?(/\A\d{1,18}\z/) ? text.to_i : nil
    end

    def positive_int(value, max: 100_000)
      number = value.is_a?(Integer) ? value : (value.to_s.strip.match?(/\A\d{1,9}\z/) ? value.to_s.to_i : nil)
      number if number&.positive? && number <= max
    end

    def text(value, max:)
      value.to_s.squish.first(max).presence
    end

    def pesos(cents)
      "$#{CustomerAccounts::Money.format_pesos(cents)}"
    end

    def date_label(date)
      return "" unless date

      I18n.l(date, format: "%A %d/%m/%Y").sub(/\A\p{Ll}/, &:upcase)
    end
  end
end
