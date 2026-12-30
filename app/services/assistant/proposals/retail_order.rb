module Assistant
  module Proposals
    # Pedido minorista (venta a un comprador particular), con todo lo que permite la carga manual
    # (Retail::SaveOrder):
    #  - productos de la tienda (variantes) con su precio vigente o un precio especial;
    #  - cajas Mix / productos personalizables con su composición de sabores, indicada por caja o
    #    repartida automáticamente por el backend (Assistant::BoxDistribution);
    #  - ítems libres (descripción + precio), envío por zona o importe, horario, email, Openpay;
    #  - precio final acordado: se reparte en los precios unitarios (Assistant::PriceAdjustment),
    #    que es el mismo mecanismo de ajuste que la carga manual.
    class RetailOrder < Base
      KINDS = { "retiro" => "pickup", "envio" => "delivery" }.freeze
      PAYMENT_METHODS = { "transferencia" => "transfer", "efectivo" => "cash_on_delivery", "openpay" => "openpay", "otro" => "other" }.freeze
      MAX_ITEMS = 40
      MAX_BOXES = 60

      private

      def kind
        "retail_order"
      end

      def validate
        buyer = Inputs.text(input["comprador_nombre"], max: 150)
        @errors << "Falta el nombre y apellido del comprador. Preguntáselo al usuario." if buyer.nil?
        phone = Inputs.text(input["comprador_telefono"], max: 40)
        email = Inputs.text(input["comprador_email"], max: 150)
        @errors << "El email del comprador no es válido." if email && !email.match?(URI::MailTo::EMAIL_REGEXP)
        delivery_date = required_date("fecha_entrega", "Fecha de entrega")
        time_note = Inputs.text(input["horario"], max: 100)
        delivery_kind = KINDS[input["tipo_entrega"].to_s]
        @errors << "Tipo de entrega inválido: usá retiro o envio." if delivery_kind.nil?
        address = Inputs.text(input["direccion"], max: 250)
        @errors << "Para un envío a domicilio falta la dirección." if delivery_kind == "delivery" && address.nil?
        zone = parse_zone(delivery_kind)
        shipping = parse_shipping(delivery_kind, zone)
        payment = input["medio_de_pago_previsto"].present? ? PAYMENT_METHODS[input["medio_de_pago_previsto"].to_s] : nil
        @errors << "Medio de pago inválido: usá transferencia, efectivo, openpay u otro." if input["medio_de_pago_previsto"].present? && payment.nil?
        notes = Inputs.text(input["notas"], max: 1000)

        items = parse_items + distributed_boxes
        @errors << "El pedido no tiene productos." if items.empty? && @errors.empty?
        @errors << "El pedido tiene demasiadas líneas (máximo #{MAX_ITEMS})." if items.size > MAX_ITEMS
        return if @errors.any?

        list_subtotal = items.sum { |item| item[:quantity] * item[:unit_price_cents] }
        agreed = agreed_subtotal(shipping)
        return if @errors.any?

        # Pesos enteros salvo que el total acordado tenga centavos (precios más legibles, total exacto).
        items = PriceAdjustment.call(items, agreed, step: (agreed % 100).zero? ? 100 : 1) if agreed
        subtotal = items.sum { |item| item[:quantity] * item[:unit_price_cents] }
        total = subtotal + shipping
        @errors << "El total supera el máximo permitido." if total > ::RetailOrder::MAX_CENTS
        return if @errors.any?

        @warnings << "La fecha de entrega ya pasó." if delivery_date < Date.current

        payload = {
          "buyer_name" => buyer, "buyer_phone" => phone, "buyer_email" => email, "delivery_date" => delivery_date.iso8601,
          "delivery_kind" => delivery_kind, "delivery_time_note" => time_note, "address" => address,
          "delivery_zone_id" => zone&.id, "shipping_cents" => shipping, "planned_payment_method" => payment, "notes" => notes,
          "list_subtotal_cents" => list_subtotal, "subtotal_cents" => subtotal, "total_cents" => total,
          "items" => items.map { |item| item.transform_keys(&:to_s) }
        }
        [payload, { "title" => "Pedido minorista para #{buyer}", "lines" => summary_lines(payload, items, delivery_date, zone) }]
      end

      def summary_lines(payload, items, delivery_date, zone)
        delivery = [Inputs.date_label(delivery_date), ::RetailOrder::DELIVERY_KIND_LABELS[payload["delivery_kind"]], payload["delivery_time_note"], zone&.name, payload["address"]].compact.join(" · ")
        box_number = 0
        lines = [
          line("Comprador", [payload["buyer_name"], payload["buyer_phone"], payload["buyer_email"]].compact.join(" · ")),
          line("Entrega", delivery)
        ]
        items.each do |item|
          lines << line("#{item[:quantity]} × #{item[:name]}", "#{Inputs.pesos(item[:unit_price_cents])} c/u = #{Inputs.pesos(item[:quantity] * item[:unit_price_cents])}")
          next unless item[:kind] == "box"

          label = case item[:quantity]
                  when 1 then "Caja #{box_number + 1}"
                  when 2 then "Cajas #{box_number + 1} y #{box_number + 2}"
                  else "Cajas #{box_number + 1} a #{box_number + item[:quantity]}"
                  end
          box_number += item[:quantity]
          lines << line(label, item[:flavors_label]).merge("sub" => true)
        end
        if payload["list_subtotal_cents"] != payload["subtotal_cents"]
          diff = payload["subtotal_cents"] - payload["list_subtotal_cents"]
          lines << line("Precio de lista", Inputs.pesos(payload["list_subtotal_cents"]))
          lines << line(diff.negative? ? "Ajuste acordado (descuento)" : "Ajuste acordado (recargo)", "#{diff.negative? ? '−' : '+'}#{Inputs.pesos(diff.abs)}")
        end
        lines << line("Envío", Inputs.pesos(payload["shipping_cents"])) if payload["shipping_cents"].positive?
        lines << line("Pago previsto", ::RetailOrder::PAYMENT_METHOD_LABELS[payload["planned_payment_method"]]) if payload["planned_payment_method"]
        lines << line("Notas", payload["notes"]) if payload["notes"]
        lines << line("Total", Inputs.pesos(payload["total_cents"]))
      end

      def parse_zone(delivery_kind)
        return nil unless delivery_kind == "delivery" && input["zona_envio_id"].present?

        zone = RetailDeliveryZone.find_by(id: Inputs.id(input["zona_envio_id"]))
        @errors << "La zona de envío no existe. Consultá las zonas con consultar_zonas_envio." if zone.nil?
        @errors << "La zona de envío \"#{zone.name}\" está desactivada." if zone && !zone.active?
        zone
      end

      # Igual que la carga manual: un importe de envío explícito manda; si no hay, el precio de la zona.
      def parse_shipping(delivery_kind, zone)
        return 0 unless delivery_kind == "delivery"

        if input["costo_envio"].present?
          cents = Inputs.non_negative_cents(input["costo_envio"])
          @errors << "El costo de envío no es un importe válido." if cents.nil?
          cents.to_i
        else
          zone&.price_cents.to_i
        end
      end

      # Total acordado: es el precio final de los productos más el envío, salvo que el usuario diga
      # que el envío va aparte. Se valida contra el envío para no dejar productos en negativo.
      def agreed_subtotal(shipping)
        return nil if input["total_acordado"].blank?

        agreed_total = Inputs.positive_cents(input["total_acordado"])
        if agreed_total.nil?
          @errors << "El total acordado no es un importe válido."
          return nil
        end
        subtotal = input["total_acordado_incluye_envio"] == false ? agreed_total : agreed_total - shipping
        @errors << "El total acordado no alcanza a cubrir el envío (#{Inputs.pesos(shipping)})." unless subtotal.positive?
        subtotal
      end

      def parse_items
        Array(input["items"]).first(MAX_ITEMS).each_with_index.filter_map do |row, index|
          row = row.to_h.stringify_keys
          label = "Ítem #{index + 1}"
          quantity = Inputs.positive_int(row["cantidad"], max: RetailOrderItem::MAX_QUANTITY)
          @errors << "#{label}: la cantidad tiene que ser un número entero mayor a cero." if quantity.nil?
          price = row["precio_unitario"].present? ? Inputs.non_negative_cents(row["precio_unitario"]) : nil
          @errors << "#{label}: el precio unitario no es un importe válido." if row["precio_unitario"].present? && price.nil?

          if row["variante_id"].present?
            variant_item(row, label, quantity, price)
          elsif row["descripcion"].present?
            manual_item(row, label, quantity, price)
          else
            @errors << "#{label}: indicá variante_id (producto de la tienda) o descripcion y precio (ítem libre)."
            nil
          end
        end
      end

      def find_variant(id, label)
        variant = RetailProductVariant.includes(:product, retail_product: [:product, :flavors]).find_by(id: Inputs.id(id))
        if variant.nil?
          @errors << "#{label}: no existe en la tienda minorista. Buscalo con buscar_productos_minoristas."
          return nil
        end
        @errors << "#{label} (#{variant.full_name}): esa presentación está deshabilitada." unless variant.active?
        variant
      end

      def variant_item(row, label, quantity, price)
        variant = find_variant(row["variante_id"], label)
        return nil if variant.nil? || quantity.nil?

        unit_price = price || variant.price_cents
        if unit_price.nil?
          @errors << "#{label} (#{variant.full_name}): no tiene precio cargado; indicá precio_unitario."
          return nil
        end

        if variant.customizable?
          flavors = Array(row["sabores"])
          if flavors.empty?
            @errors << "#{label} (#{variant.full_name}): es una caja con sabores a elegir. Indicá sabores por caja, o usá reparto_sabores para que el sistema los reparta."
            return nil
          end
          return box_item(variant, quantity, unit_price, flavor_quantities(flavors, label), label)
        end

        wholesale = variant.wholesale_product if variant.wholesale_product&.active?
        base = { quantity: quantity, unit_price_cents: unit_price, name: variant.full_name }
        wholesale ? base.merge(kind: "product", product_id: wholesale.id) : base.merge(kind: "manual", description: variant.full_name)
      end

      def manual_item(row, label, quantity, price)
        description = Inputs.text(row["descripcion"], max: 200)
        @errors << "#{label}: falta el precio unitario del ítem libre." if price.nil?
        return nil if description.nil? || quantity.nil? || price.nil?

        { kind: "manual", description: description, quantity: quantity, unit_price_cents: price, name: description }
      end

      def flavor_quantities(flavors, label)
        flavors.each_with_object({}) do |entry, hash|
          entry = entry.to_h.stringify_keys
          id = Inputs.id(entry["sabor_id"])
          quantity = Inputs.positive_int(entry["cantidad"], max: 999)
          if id.nil? || quantity.nil?
            @errors << "#{label}: cada sabor necesita sabor_id y una cantidad entera mayor a cero."
            next
          end
          hash[id] = hash.fetch(id, 0) + quantity
        end
      end

      def box_item(variant, quantity, unit_price, quantities, label)
        check = Retail::BoxComposition.validate(variant: variant, quantities: quantities)
        unless check.ok?
          @errors.concat(check.errors.map { |error| "#{label}: #{error}" })
          return nil
        end

        {
          kind: "box", variant_id: variant.id, quantity: quantity, unit_price_cents: unit_price, name: variant.full_name,
          composition: check.quantities.transform_keys(&:to_s),
          flavors_label: check.snapshot["flavors"].map { |flavor| "#{flavor['quantity']} #{flavor['name']}" }.join(", ")
        }
      end

      # Reparto automático: el usuario da las cajas y el total de cada sabor; el backend arma cada
      # caja (cajas con la misma composición se agrupan en una línea).
      def distributed_boxes
        spec = input["reparto_sabores"]
        return [] if spec.blank?

        spec = spec.to_h.stringify_keys
        label = "Reparto de sabores"
        boxes = []
        Array(spec["cajas"]).each do |entry|
          entry = entry.to_h.stringify_keys
          variant = find_variant(entry["variante_id"], label)
          count = Inputs.positive_int(entry["cantidad"], max: MAX_BOXES)
          @errors << "#{label}: indicá cuántas cajas de cada presentación." if count.nil?
          next if variant.nil? || count.nil?
          unless variant.customizable? && variant.content_units
            @errors << "#{label}: \"#{variant.full_name}\" no es una caja con sabores a elegir."
            next
          end

          price = entry["precio_unitario"].present? ? Inputs.non_negative_cents(entry["precio_unitario"]) : variant.price_cents
          @errors << "#{label}: \"#{variant.full_name}\" no tiene precio; indicá precio_unitario." if price.nil?
          count.times { boxes << [variant, price] }
        end
        return [] if @errors.any?
        if boxes.empty?
          @errors << "#{label}: faltan las cajas."
          return []
        end
        if boxes.size > MAX_BOXES
          @errors << "#{label}: son demasiadas cajas (máximo #{MAX_BOXES})."
          return []
        end
        if boxes.map { |variant, _| variant.retail_product_id }.uniq.size > 1
          @errors << "#{label}: todas las cajas del reparto tienen que ser del mismo producto (los sabores son de ese producto). Repartí por separado cada producto."
          return []
        end

        totals = flavor_quantities(Array(spec["sabores"]), label)
        return [] if @errors.any?

        result = BoxDistribution.call(boxes.map { |variant, _| variant.content_units }, totals)
        if result.error
          @errors << "#{label}: #{result.error}"
          return []
        end

        grouped = boxes.zip(result.boxes).group_by { |(variant, price), composition| [variant.id, price, composition.sort] }
        grouped.values.filter_map do |members|
          (variant, price), composition = members.first
          box_item(variant, members.size, price, composition, label)
        end
      end
    end
  end
end
