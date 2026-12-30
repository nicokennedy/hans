module Assistant
  module Proposals
    # Pago a un proveedor: se imputa a sus compras y gastos pendientes del más antiguo al más nuevo
    # (Finance::Distribution, la misma sugerencia que el formulario); lo que sobra queda como
    # anticipo. Se registra con Finance::RegisterPayment.
    class SupplierPayment < Base
      include FinancePayment

      private

      def kind
        "supplier_payment"
      end

      def validate
        supplier = find_supplier(required: true)
        amount = Inputs.positive_cents(input["importe"])
        @errors << "El importe falta o no es válido." if amount.nil?
        paid_on = required_date("fecha", "Fecha del pago")
        @errors << "La fecha del pago no puede ser futura." if paid_on && paid_on > Date.current
        method = METHODS[input["medio_de_pago"].to_s]
        @errors << "Falta el medio de pago (#{METHODS.keys.join(', ')}). Si el usuario no lo dijo, preguntalo." if method.nil?
        reference = Inputs.text(input["referencia"], max: 200)
        note = Inputs.text(input["nota"], max: 1000)
        return if @errors.any?

        obligations = Finance::Distribution.pending_obligations(supplier).to_a
        distribution = Finance::Distribution.suggest(obligations, amount)
        by_id = obligations.index_by(&:id)
        debt_before = obligations.sum(&:balance_cents)
        advance = amount - distribution.allocations.values.sum

        payload = {
          "supplier_id" => supplier.id, "amount_cents" => amount, "paid_on" => paid_on.iso8601, "payment_method" => method,
          "reference" => reference, "note" => note, "allocations" => distribution.allocations.transform_keys(&:to_s)
        }
        lines = [
          line("Proveedor", supplier.name),
          line("Importe", "#{Inputs.pesos(amount)} · #{OutgoingPayment::METHODS[method]}"),
          line("Fecha", Inputs.date_label(paid_on)),
          (line("Referencia", reference) if reference),
          *distribution.allocations.map do |id, cents|
            obligation = by_id[id]
            line("#{obligation.source_type == 'Purchase' ? 'Compra' : 'Gasto'} del #{obligation.accrual_on&.strftime('%d/%m')}", "#{Inputs.pesos(cents)} de #{Inputs.pesos(obligation.balance_cents)}")
          end,
          (line("Queda como anticipo", Inputs.pesos(advance)) if advance.positive?),
          line("Deuda con el proveedor antes", Inputs.pesos(debt_before)),
          line("Deuda después", Inputs.pesos([debt_before - distribution.allocations.values.sum, 0].max))
        ].compact
        @warnings << "No hay compras ni gastos pendientes con este proveedor: todo queda como anticipo." if distribution.allocations.empty?
        [payload, { "title" => "Pago a #{supplier.name}", "lines" => lines }]
      end
    end
  end
end
