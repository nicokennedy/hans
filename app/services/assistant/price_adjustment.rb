module Assistant
  # Lleva un pedido a un total acordado usando el mismo mecanismo que la carga manual: el precio
  # unitario de cada línea. El total acordado se reparte en proporción al precio de lista; si el
  # redondeo deja una diferencia, una unidad de alguna línea se separa en su propia línea con el
  # ajuste, así el total final es EXACTO (nunca aproximado).
  #
  # step: 100 para mayoristas (precios en pesos enteros), 1 para minoristas (admite centavos).
  module PriceAdjustment
    module_function

    # rows: [{ quantity:, unit_price_cents:, ... }] => filas nuevas (con las mismas claves extra).
    def call(rows, agreed_cents, step: 1)
      list_total = rows.sum { |row| row[:quantity] * row[:unit_price_cents] }
      return rows if agreed_cents == list_total
      raise ArgumentError, "agreed_cents must be a multiple of #{step}" unless (agreed_cents % step).zero?

      adjusted = rows.map do |row|
        line_target = list_total.zero? ? Rational(agreed_cents, rows.sum { |r| r[:quantity] }) * row[:quantity] : Rational(row[:quantity] * row[:unit_price_cents] * agreed_cents, list_total)
        unit = (line_target / row[:quantity] / step).floor * step
        row.merge(unit_price_cents: unit)
      end

      remainder = agreed_cents - adjusted.sum { |row| row[:quantity] * row[:unit_price_cents] }
      adjusted.each do |row|
        bump = (remainder / (row[:quantity] * step)) * step
        next if bump.zero?

        row[:unit_price_cents] += bump
        remainder -= bump * row[:quantity]
      end
      return adjusted if remainder.zero?

      # Diferencia menor que una unidad de cualquier línea: va en una unidad separada.
      index = adjusted.index { |row| row[:quantity] == 1 } || 0
      row = adjusted[index]
      if row[:quantity] == 1
        row[:unit_price_cents] += remainder
        return adjusted
      end

      single = row.merge(quantity: 1, unit_price_cents: row[:unit_price_cents] + remainder)
      adjusted[index] = row.merge(quantity: row[:quantity] - 1)
      adjusted.insert(index + 1, single)
      adjusted
    end
  end
end
