module Assistant
  # Cómo se muestra el resultado de una propuesta confirmada: etiqueta y enlace al registro creado.
  module ProposalPresenter
    module_function

    def result_record(proposal)
      return nil unless proposal.confirmed? && proposal.result_type && proposal.result_id

      case proposal.result_type
      when "Order" then Order.find_by(id: proposal.result_id)
      when "RetailOrder" then ::RetailOrder.find_by(id: proposal.result_id)
      when "Obligation" then Obligation.find_by(id: proposal.result_id)
      when "CustomerPayment" then ::CustomerPayment.find_by(id: proposal.result_id)
      when "OutgoingPayment" then ::OutgoingPayment.find_by(id: proposal.result_id)
      end
    end

    def result_label(proposal)
      record = result_record(proposal)
      case record
      when Order then "pedido de #{record.customer.name} (entrega #{record.delivery_date&.strftime('%d/%m')})"
      when ::RetailOrder then proposal.kind == "retail_payment" ? "cobro en el pedido de #{record.buyer_name}" : "pedido minorista de #{record.buyer_name}"
      when Obligation then "#{proposal.kind == 'purchase' ? 'compra' : 'gasto'} de #{Inputs.pesos(record.amount_cents)}"
      when ::CustomerPayment then "cobro en la cuenta de #{record.customer.name}"
      when ::OutgoingPayment then "pago a #{record.supplier&.name || 'proveedor'}"
      else "registro #{proposal.result_type} ##{proposal.result_id}"
      end
    end

    def result_path(proposal)
      record = result_record(proposal)
      helpers = Rails.application.routes.url_helpers
      case record
      when Order then helpers.admin_order_path(record)
      when ::RetailOrder then helpers.admin_retail_order_path(record)
      when Obligation then proposal.kind == "purchase" ? helpers.admin_administration_purchase_path(record) : helpers.admin_administration_expense_path(record)
      when ::CustomerPayment then helpers.admin_customer_account_path(record.customer)
      when ::OutgoingPayment then helpers.admin_administration_payment_path(record)
      end
    end
  end
end
