module Assistant
  module Proposals
    # Cobro de un pedido minorista: mismo servicio que el botón "Registrar pago" del pedido
    # (Retail::RegisterPayment). Un importe mayor al saldo solo se acepta si el usuario lo confirma.
    class RetailPayment < Base
      METHODS = Proposals::RetailOrder::PAYMENT_METHODS

      private

      def kind
        "retail_payment"
      end

      def validate
        order = ::RetailOrder.find_by(id: Inputs.id(input["pedido_minorista_id"]))
        @errors << "No existe el pedido minorista indicado. Buscalo con buscar_pedidos (tipo minorista)." if order.nil?
        @errors << "El pedido está cancelado: no admite pagos." if order&.canceled?
        amount = Inputs.positive_cents(input["importe"])
        @errors << "El importe falta o no es válido." if amount.nil?
        paid_on = required_date("fecha", "Fecha del cobro")
        @errors << "La fecha del cobro no puede ser futura." if paid_on && paid_on > Date.current
        method = METHODS[input["medio_de_pago"].to_s]
        @errors << "Falta el medio de pago (transferencia, efectivo, openpay u otro). Si el usuario no lo dijo, preguntalo." if method.nil?
        notes = Inputs.text(input["nota"], max: 500)
        return if @errors.any?

        pending = order.pending_balance_cents
        excess = amount > pending
        if excess && input["confirma_excedente"] != true
          @errors << "El importe (#{Inputs.pesos(amount)}) supera el saldo pendiente del pedido (#{Inputs.pesos(pending)}). Preguntale al usuario si es correcto; si lo confirma, mandá confirma_excedente: true."
          return
        end

        payload = {
          "retail_order_id" => order.id, "amount_cents" => amount, "paid_on" => paid_on.iso8601, "payment_method" => method,
          "notes" => notes, "allow_excess" => excess
        }
        lines = [
          line("Pedido", "#{order.buyer_name} · entrega #{order.delivery_date&.strftime('%d/%m')}"),
          line("Total del pedido", Inputs.pesos(order.total_cents)),
          line("Importe", "#{Inputs.pesos(amount)} · #{::RetailOrder::PAYMENT_METHOD_LABELS[method]}"),
          line("Fecha", Inputs.date_label(paid_on)),
          (line("Nota", notes) if notes),
          line("Saldo antes", Inputs.pesos(pending)),
          line("Saldo después", Inputs.pesos([pending - amount, 0].max))
        ].compact
        @warnings << "Queda un excedente de #{Inputs.pesos(amount - pending)} sobre el saldo del pedido." if excess
        [payload, { "title" => "Cobro del pedido de #{order.buyer_name}", "lines" => lines }]
      end
    end
  end
end
