module Assistant
  module Proposals
    # Gasto general (nafta, servicios, alquiler…). Se guarda con Finance::SaveExpense, igual que la
    # carga manual, con el comprobante original adjunto si el usuario mandó la foto.
    class Expense < Base
      include FinancePayment

      private

      def kind
        "expense"
      end

      def validate
        category = ExpenseCategory.find_by(id: Inputs.id(input["categoria_id"]))
        @errors << "Falta la categoría o no existe. Usá listar_categorias_gasto y elegí una existente; si ninguna encaja, preguntale al usuario." if category.nil?
        @errors << "La categoría #{category.name} está inactiva." if category && !category.active?
        supplier = find_supplier(required: false)
        amount = Inputs.positive_cents(input["importe"])
        @errors << "El importe falta o no es válido. Si no está claro, preguntalo." if amount.nil?
        accrual_on = required_date("fecha", "Fecha del gasto")
        @errors << "La fecha del gasto no puede ser futura." if accrual_on && accrual_on > Date.current
        due_on = optional_date("fecha_vencimiento", "Fecha de vencimiento")
        detail = Inputs.text(input["detalle"], max: 500)
        document_type, document_number = parse_document
        payment = parse_payment(accrual_on)
        images = image_ids
        return if @errors.any?

        payload = {
          "expense_category_id" => category.id, "supplier_id" => supplier&.id, "amount_cents" => amount,
          "accrual_on" => accrual_on.iso8601, "due_on" => due_on&.iso8601, "notes" => detail,
          "document_type" => document_type, "document_number" => document_number,
          "payment" => payment, "attachment_ids" => images
        }
        lines = [
          line("Fecha", Inputs.date_label(accrual_on)),
          line("Categoría", category.name),
          (line("Proveedor", supplier.name) if supplier),
          (line("Detalle", detail) if detail),
          (line("Comprobante", [Obligation::DOCUMENT_TYPES[document_type], document_number].compact.join(" ")) if document_type || document_number),
          line("Importe", Inputs.pesos(amount)),
          payment_line(payment),
          (line("Comprobante adjunto", "#{images.size} foto(s)") if images.any?)
        ].compact
        [payload, { "title" => "Gasto: #{detail || category.name}", "lines" => lines }]
      end
    end
  end
end
