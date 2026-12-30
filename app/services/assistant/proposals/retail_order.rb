module Assistant
  module Proposals
    # Pedido minorista (venta a un comprador particular). Los productos salen del catálogo de la
    # tienda minorista con su precio vigente; se guarda con Retail::SaveOrder igual que la carga
    # manual (producto mayorista vinculado = ítem de catálogo; si no tiene, ítem manual con el
    # nombre de la tienda). Las cajas con sabores a elegir se cargan desde el formulario.
    class RetailOrder < Base
      KINDS = { "retiro" => "pickup", "envio" => "delivery" }.freeze
      PAYMENT_METHODS = { "transferencia" => "transfer", "efectivo" => "cash_on_delivery", "otro" => "other" }.freeze
      MAX_ITEMS = 30

      private

      def kind
        "retail_order"
      end

      def validate
        buyer = Inputs.text(input["comprador_nombre"], max: 150)
        @errors << "Falta el nombre del comprador. Preguntáselo al usuario." if buyer.nil?
        phone = Inputs.text(input["comprador_telefono"], max: 40)
        delivery_date = required_date("fecha_entrega", "Fecha de entrega")
        delivery_kind = KINDS[input["tipo_entrega"].to_s]
        @errors << "Tipo de entrega inválido: usá retiro o envio." if delivery_kind.nil?
        address = Inputs.text(input["direccion"], max: 250)
        @errors << "Para un envío a domicilio falta la dirección." if delivery_kind == "delivery" && address.nil?
        shipping = input["costo_envio"].present? ? Inputs.non_negative_cents(input["costo_envio"]) : 0
        @errors << "El costo de envío no es un importe válido." if shipping.nil?
        payment = input["medio_de_pago_previsto"].present? ? PAYMENT_METHODS[input["medio_de_pago_previsto"].to_s] : nil
        @errors << "Medio de pago inválido: usá transferencia, efectivo u otro." if input["medio_de_pago_previsto"].present? && payment.nil?
        notes = Inputs.text(input["notas"], max: 1000)
        items = parse_items
        return if @errors.any?

        subtotal = items.sum { |item| item[:quantity] * item[:unit_price_cents] }
        total = subtotal + shipping.to_i
        @warnings << "La fecha de entrega ya pasó." if delivery_date < Date.current

        payload = {
          "buyer_name" => buyer, "buyer_phone" => phone, "delivery_date" => delivery_date.iso8601, "delivery_kind" => delivery_kind,
          "address" => address, "shipping_cents" => shipping.to_i, "planned_payment_method" => payment, "notes" => notes,
          "total_cents" => total,
          "items" => items.map { |item| item.transform_keys(&:to_s) }
        }
        lines = [
          line("Comprador", [buyer, phone].compact.join(" · ")),
          line("Entrega", "#{Inputs.date_label(delivery_date)} · #{::RetailOrder::DELIVERY_KIND_LABELS[delivery_kind]}#{" · #{address}" if address}"),
          *items.map { |item| line("#{item[:quantity]} × #{item[:name]}", "#{Inputs.pesos(item[:unit_price_cents])} c/u = #{Inputs.pesos(item[:quantity] * item[:unit_price_cents])}") },
          (line("Envío", Inputs.pesos(shipping)) if shipping.to_i.positive?),
          (line("Pago previsto", ::RetailOrder::PAYMENT_METHOD_LABELS[payment]) if payment),
          (line("Notas", notes) if notes),
          line("Total", Inputs.pesos(total))
        ].compact
        [payload, { "title" => "Pedido minorista para #{buyer}", "lines" => lines }]
      end

      def parse_items
        rows = Array(input["items"]).first(MAX_ITEMS)
        if rows.empty?
          @errors << "El pedido no tiene productos."
          return []
        end

        rows.each_with_index.filter_map do |row, index|
          row = row.to_h.stringify_keys
          label = "Producto #{index + 1}"
          variant = RetailProductVariant.includes(:product, retail_product: :product).find_by(id: Inputs.id(row["variante_id"]))
          quantity = Inputs.positive_int(row["cantidad"], max: RetailOrderItem::MAX_QUANTITY)
          if variant.nil?
            @errors << "#{label}: no existe en la tienda minorista. Buscalo con buscar_productos_minoristas."
            next
          end
          @errors << "#{label} (#{variant.full_name}): está deshabilitado en la tienda." unless variant.active?
          @errors << "#{label} (#{variant.full_name}): es una caja con sabores a elegir; cargala desde Pedidos Minoristas." if variant.customizable?
          @errors << "#{label} (#{variant.full_name}): no tiene precio cargado en la tienda." if variant.price_cents.nil?
          @errors << "#{label} (#{variant.full_name}): la cantidad tiene que ser un número entero mayor a cero." if quantity.nil?
          next if quantity.nil? || variant.price_cents.nil?

          wholesale = variant.wholesale_product if variant.wholesale_product&.active?
          { variant_id: variant.id, product_id: wholesale&.id, name: variant.full_name, quantity: quantity, unit_price_cents: variant.price_cents }
        end
      end
    end
  end
end
