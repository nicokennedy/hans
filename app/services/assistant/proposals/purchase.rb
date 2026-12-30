module Assistant
  module Proposals
    # Compra de mercadería a un proveedor, con ítems. Se guarda con Finance::SavePurchase (no toca
    # stock ni costos, igual que la carga manual).
    class Purchase < Base
      include FinancePayment
      MAX_ITEMS = 40

      private

      def kind
        "purchase"
      end

      def validate
        supplier = find_supplier(required: true)
        accrual_on = required_date("fecha", "Fecha de la compra")
        @errors << "La fecha de la compra no puede ser futura." if accrual_on && accrual_on > Date.current
        due_on = optional_date("fecha_vencimiento", "Fecha de vencimiento")
        discount = input["descuento"].present? ? Inputs.non_negative_cents(input["descuento"]) : 0
        taxes = input["impuestos"].present? ? Inputs.non_negative_cents(input["impuestos"]) : 0
        @errors << "El descuento no es un importe válido." if discount.nil?
        @errors << "Los impuestos no son un importe válido." if taxes.nil?
        document_type, document_number = parse_document
        notes = Inputs.text(input["notas"], max: 500)
        items = parse_items
        payment = parse_payment(accrual_on)
        images = image_ids
        return if @errors.any?

        subtotal = items.sum { |item| Finance::Money.line_subtotal_cents(BigDecimal(item["quantity"]), item["unit_price_cents"]) }
        total = subtotal - discount + taxes
        @errors << "El total de la compra tiene que ser mayor a cero." unless total.positive?
        return if @errors.any?

        payload = {
          "supplier_id" => supplier.id, "accrual_on" => accrual_on.iso8601, "due_on" => due_on&.iso8601,
          "document_type" => document_type, "document_number" => document_number, "notes" => notes,
          "discount_cents" => discount, "taxes_cents" => taxes, "items" => items, "total_cents" => total,
          "payment" => payment, "attachment_ids" => images
        }
        lines = [
          line("Proveedor", supplier.name),
          line("Fecha", Inputs.date_label(accrual_on)),
          *items.map do |item|
            quantity = Finance::Money.format_quantity(BigDecimal(item["quantity"]))
            line("#{quantity} #{PurchaseItem.unit_label(item['unit'])} · #{item['description']}", "#{Inputs.pesos(item['unit_price_cents'])} c/u")
          end,
          (line("Descuento", "-#{Inputs.pesos(discount)}") if discount.positive?),
          (line("Impuestos", Inputs.pesos(taxes)) if taxes.positive?),
          (line("Comprobante", [Obligation::DOCUMENT_TYPES[document_type], document_number].compact.join(" ")) if document_type || document_number),
          line("Total", Inputs.pesos(total)),
          payment_line(payment),
          (line("Comprobante adjunto", "#{images.size} foto(s)") if images.any?)
        ].compact
        [payload, { "title" => "Compra a #{supplier.name}", "lines" => lines }]
      end

      def parse_items
        rows = Array(input["items"]).first(MAX_ITEMS)
        if rows.empty?
          @errors << "La compra no tiene ítems."
          return []
        end

        rows.each_with_index.filter_map do |row, index|
          row = row.to_h.stringify_keys
          label = "Ítem #{index + 1}"
          description = Inputs.text(row["descripcion"], max: 200)
          quantity = Finance::Money.parse_quantity(row["cantidad"].to_s)
          unit = row["unidad"].to_s
          price = Inputs.non_negative_cents(row["precio_unitario"])
          @errors << "#{label}: falta la descripción." if description.nil?
          @errors << "#{label}: la cantidad no es válida." if quantity.nil? || !quantity.positive?
          @errors << "#{label}: unidad inválida; usá una de #{PurchaseItem::UNITS.join(', ')}." unless PurchaseItem::UNITS.include?(unit)
          @errors << "#{label}: el precio unitario no es válido." if price.nil?
          next if description.nil? || quantity.nil? || price.nil? || !PurchaseItem::UNITS.include?(unit)

          { "description" => description, "quantity" => quantity.to_s("F"), "unit" => unit, "unit_price_cents" => price }
        end
      end
    end
  end
end
