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
      end
    end

    def result_label(proposal)
      record = result_record(proposal)
      case record
      when Order then "pedido #{record.number}"
      when ::RetailOrder then "pedido minorista #{record.number}"
      when Obligation then proposal.kind == "purchase" ? "compra ##{record.id}" : "gasto ##{record.id}"
      when ::CustomerPayment then "cobro ##{record.id} en la cuenta de #{record.customer.name}"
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
      end
    end
  end
end
