module Assistant
  module Proposals
    # Cobro de un cliente mayorista. Se reparte entre sus pedidos con saldo del más antiguo al más
    # nuevo (CustomerAccounts::Distribution, la misma sugerencia que el formulario); lo que sobra
    # queda como saldo a favor. Se registra con CustomerAccounts::RegisterPayment.
    class CustomerPayment < Base
      METHODS = { "transferencia" => "bank_transfer", "efectivo" => "cash_on_delivery" }.freeze

      private

      def kind
        "customer_payment"
      end

      def validate
        customer = find_customer
        amount = Inputs.positive_cents(input["importe"])
        @errors << "El importe falta o no es válido. Si no está claro, preguntalo." if amount.nil?
        paid_on = required_date("fecha", "Fecha del cobro")
        @errors << "La fecha del cobro no puede ser futura." if paid_on && paid_on > Date.current
        method = METHODS[input["medio_de_pago"].to_s]
        @errors << "Falta el medio de pago (transferencia o efectivo). Si el usuario no lo dijo, preguntalo." if method.nil?
        reference = Inputs.text(input["referencia"], max: 200)
        note = Inputs.text(input["nota"], max: 1000)
        return if @errors.any?

        summary = CustomerAccounts::Summary.new(customer)
        orders = CustomerAccounts::Distribution.pending_orders(customer).to_a
        distribution = CustomerAccounts::Distribution.suggest(orders, amount)
        by_id = orders.index_by(&:id)
        balance_before = summary.account_balance_cents
        balance_after = balance_before - amount

        payload = {
          "customer_id" => customer.id, "amount_cents" => amount, "paid_on" => paid_on.iso8601, "payment_method" => method,
          "reference" => reference, "note" => note,
          "allocations" => distribution.allocations.transform_keys(&:to_s), "credit_cents" => distribution.unapplied_cents
        }
        lines = [
          line("Cliente", customer.name),
          line("Importe", "#{Inputs.pesos(amount)} · #{Order::PAYMENT_METHOD_LABELS[method]}"),
          line("Fecha", Inputs.date_label(paid_on)),
          (line("Referencia", reference) if reference),
          *distribution.allocations.map do |order_id, cents|
            order = by_id[order_id]
            line("Se aplica a #{order.number} (entrega #{order.delivery_date&.strftime('%d/%m')})", "#{Inputs.pesos(cents)} de #{Inputs.pesos(order.balance_due_cents)}")
          end,
          (line("Queda como saldo a favor", Inputs.pesos(distribution.unapplied_cents)) if distribution.unapplied_cents.positive?),
          line("Saldo de cuenta antes", Inputs.pesos(balance_before)),
          line("Saldo de cuenta después", Inputs.pesos(balance_after))
        ].compact
        @warnings << "El cliente no tiene pedidos con saldo: todo el importe queda como saldo a favor." if distribution.allocations.empty?
        [payload, { "title" => "Cobro de #{customer.name}", "lines" => lines }]
      end
    end
  end
end
