module Assistant
  # Reparte sabores entre cajas Mix respetando la capacidad de cada caja y el total pedido de cada
  # sabor. Cada caja recibe sabores en proporción al total (redondeo por mayor resto) y después se
  # corrigen las diferencias de totales con el menor apartamiento posible, prefiriendo tocar las
  # últimas cajas para que las cajas iguales queden con la misma composición.
  #
  #   2 cajas de 14 + 1 de 8, con 24 almendras y 12 pistacho
  #   => [9 almendras + 5 pistacho], [9 + 5], [6 + 2]
  module BoxDistribution
    Result = Struct.new(:boxes, :error, keyword_init: true)

    module_function

    # capacities: [14, 14, 8]; totals: { flavor_id => cantidad }
    # => Result(boxes: [{ flavor_id => cantidad }, ...]) en el mismo orden que capacities.
    def call(capacities, totals)
      totals = totals.select { |_, quantity| quantity.to_i.positive? }.transform_values(&:to_i)
      capacity_total = capacities.sum
      flavor_total = totals.values.sum
      return Result.new(error: "No hay cajas para repartir.") if capacities.empty?
      return Result.new(error: "No hay sabores para repartir.") if totals.empty?
      if capacity_total != flavor_total
        return Result.new(error: "Las cajas suman #{capacity_total} unidades y los sabores pedidos suman #{flavor_total}. Tienen que coincidir.")
      end

      flavors = totals.keys
      targets = capacities.map { |capacity| flavors.to_h { |flavor| [flavor, Rational(totals[flavor] * capacity, flavor_total)] } }
      boxes = targets.zip(capacities).map { |target, capacity| round_row(target, capacity) }

      loop do
        sums = flavors.to_h { |flavor| [flavor, boxes.sum { |box| box[flavor] }] }
        over = flavors.find { |flavor| sums[flavor] > totals[flavor] }
        break unless over

        under = flavors.find { |flavor| sums[flavor] < totals[flavor] }
        best = nil
        best_gain = nil
        boxes.each_index do |index|
          next unless boxes[index][over].positive?

          gain = (boxes[index][over] - targets[index][over]) + (targets[index][under] - boxes[index][under])
          if best_gain.nil? || gain >= best_gain
            best = index
            best_gain = gain
          end
        end
        boxes[best][over] -= 1
        boxes[best][under] += 1
      end

      Result.new(boxes: boxes.map { |box| box.reject { |_, quantity| quantity.zero? } })
    end

    def round_row(target, capacity)
      row = target.transform_values(&:floor)
      missing = capacity - row.values.sum
      target.sort_by { |flavor, value| [-(value - value.floor), flavor.to_s] }.first(missing).each { |flavor, _| row[flavor] += 1 }
      row
    end
  end
end
