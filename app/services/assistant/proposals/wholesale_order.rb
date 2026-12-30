module Assistant
  module Proposals
    # Pedido mayorista. Arma el pedido con Orders::AdminBuilder (la misma lógica que la carga manual)
    # y corre sus validaciones SIN guardar, para mostrar el total real con los precios de lista.
    class WholesaleOrder < Base
      PAYMENT_METHODS = {
        "efectivo" => "cash_on_delivery", "cuenta_corriente" => "cash_later", "transferencia" => "bank_transfer"
      }.freeze
      MAX_ITEMS = 40

      private

      def kind
        "wholesale_order"
      end

      def validate
        customer = find_customer
        @errors << "El cliente #{customer.name} está inactivo: confirmá con el usuario o activalo desde Clientes." if customer && !customer.active?
        delivery_date = required_date("fecha_entrega", "Fecha de entrega")
        payment_method = parse_payment_method
        comment = Inputs.text(input["comentario"], max: 1000)
        items = parse_items(customer)
        return if @errors.any?

        order = Orders::AdminBuilder.call(
          attributes: { customer_id: customer.id, delivery_date: delivery_date, status: "received", payment_method_selected: payment_method, customer_comment: comment },
          items: items.map { |item| { product_id: item[:product].id, quantity: item[:quantity], unit_price_amount: item[:unit_price_amount] } },
          user: @context.user
        )
        order.valid?
        @errors.concat(order.errors.full_messages)
        return if @errors.any?

        reason = DeliveryDateValidator.reason(delivery_date)
        @warnings << "Para los clientes esa fecha no está disponible (#{reason}). Como administrador igual podés cargarlo." if reason
        @warnings << "La fecha de entrega ya pasó." if delivery_date < Date.current

        total = order.order_items.sum { |item| item.quantity.to_i * item.unit_price_cents_snapshot.to_i }
        payload = {
          "customer_id" => customer.id, "delivery_date" => delivery_date.iso8601, "payment_method_selected" => payment_method,
          "customer_comment" => comment, "total_cents" => total,
          "items" => order.order_items.map do |item|
            { "product_id" => item.product_id, "quantity" => item.quantity.to_i, "unit_price_cents" => item.unit_price_cents_snapshot.to_i, "name" => item.product.name }
          end
        }
        lines = [
          line("Cliente", customer.name),
          line("Entrega", Inputs.date_label(delivery_date)),
          *order.order_items.map { |item| line("#{item.quantity} × #{item.product.name}", "#{Inputs.pesos(item.unit_price_cents_snapshot)} c/u = #{Inputs.pesos(item.quantity.to_i * item.unit_price_cents_snapshot.to_i)}") },
          (line("Medio de pago", Order::PAYMENT_METHOD_LABELS[payment_method]) if payment_method),
          (line("Comentario", comment) if comment),
          line("Total", Inputs.pesos(total))
        ].compact
        [payload, { "title" => "Pedido mayorista para #{customer.name}", "lines" => lines }]
      end

      def parse_payment_method
        value = input["medio_de_pago"].to_s.strip
        return nil if value.empty?

        PAYMENT_METHODS.fetch(value) do
          @errors << "Medio de pago inválido: usá efectivo, cuenta_corriente o transferencia."
          nil
        end
      end

      def parse_items(customer)
        rows = Array(input["items"]).first(MAX_ITEMS + 1)
        if rows.empty?
          @errors << "El pedido no tiene productos."
          return []
        end
        @errors << "Demasiados productos en un solo pedido (máximo #{MAX_ITEMS})." if rows.size > MAX_ITEMS

        merged = {}
        rows.first(MAX_ITEMS).each_with_index do |row, index|
          row = row.to_h.stringify_keys
          label = "Producto #{index + 1}"
          product = Product.find_by(id: Inputs.id(row["producto_id"]))
          quantity = Inputs.positive_int(row["cantidad"], max: 100_000)
          if product.nil?
            @errors << "#{label}: no existe. Buscalo con buscar_productos."
            next
          end
          @errors << "#{label} (#{product.name}): está inactivo." unless product.active?
          @errors << "#{label} (#{product.name}): la cantidad tiene que ser un número entero mayor a cero." if quantity.nil?
          if customer && !product.available_to?(customer)
            @errors << "#{product.name} no está habilitado para #{customer.name}. Avisale al usuario: solo se puede cargar desde el formulario de pedidos con la excepción administrativa."
          end
          price = row["precio_unitario"].present? ? Inputs.non_negative_cents(row["precio_unitario"]) : nil
          @errors << "#{label} (#{product.name}): el precio unitario no es válido." if row["precio_unitario"].present? && price.nil?
          @errors << "#{label} (#{product.name}): el precio especial tiene que ser en pesos enteros." if price && (price % 100).nonzero?
          next if quantity.nil?

          if merged[product.id]
            merged[product.id][:quantity] += quantity
          else
            merged[product.id] = { product: product, quantity: quantity, unit_price_amount: price && price / 100 }
          end
        end
        merged.values
      end
    end
  end
end
