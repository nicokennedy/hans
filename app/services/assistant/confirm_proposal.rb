module Assistant
  # Ejecuta una propuesta del asistente SOLO por decisión explícita de un administrador (botón
  # "Confirmar"); el modelo de IA no puede llamar a esto. Usa los mismos servicios que la carga
  # manual, con los datos que vio el administrador en el resumen.
  #
  # Idempotencia: la propuesta se bloquea (SELECT ... FOR UPDATE) y se ejecuta en la MISMA
  # transacción que marca "confirmed". Un doble clic, un reintento o un corte de conexión esperan
  # el bloqueo y encuentran la propuesta ya confirmada: devuelven el mismo registro, nunca otro.
  # Además los servicios que lo admiten reciben la idempotency_key como request_token.
  class ConfirmProposal
    Result = Struct.new(:proposal, :errors, :duplicate, keyword_init: true) do
      def ok?
        errors.blank?
      end
    end

    class Failure < StandardError; end

    def self.call(**args)
      new(**args).call
    end

    def initialize(proposal_id:, user:)
      @proposal_id = proposal_id
      @user = user
    end

    def call
      return Result.new(errors: ["No tenés permisos para confirmar operaciones."]) unless @user&.admin?

      outcome = nil
      failure = nil
      AssistantProposal.transaction do
        proposal = AssistantProposal.lock.find(@proposal_id)

        if proposal.confirmed?
          outcome = Result.new(proposal: proposal, errors: [], duplicate: true)
          next
        end
        unless proposal.pending?
          outcome = Result.new(proposal: proposal, errors: ["Esta propuesta ya no se puede confirmar (#{proposal.status_label.downcase})."])
          next
        end

        begin
          AssistantProposal.transaction(requires_new: true) do
            type, id = execute(proposal)
            proposal.update!(status: "confirmed", confirmed_by: @user, confirmed_at: Time.current, result_type: type, result_id: id, error_message: nil)
          end
          outcome = Result.new(proposal: proposal, errors: [])
        rescue Failure, ActiveRecord::RecordInvalid => e
          failure = e.is_a?(ActiveRecord::RecordInvalid) ? e.record.errors.full_messages.join(" ") : e.message
          proposal.update!(status: "failed", error_message: failure.first(1000))
          outcome = Result.new(proposal: proposal, errors: [failure])
        end
      end
      outcome
    end

    private

    def execute(proposal)
      payload = proposal.payload
      case proposal.kind
      when "wholesale_order" then wholesale_order(payload)
      when "retail_order" then retail_order(payload, proposal)
      when "expense" then expense(payload, proposal)
      when "purchase" then purchase(payload, proposal)
      when "customer_payment" then customer_payment(payload, proposal)
      when "retail_payment" then retail_payment(payload, proposal)
      when "supplier_payment" then supplier_payment(payload, proposal)
      else raise Failure, "Tipo de operación desconocido."
      end
    end

    def wholesale_order(payload)
      order = Orders::AdminBuilder.call(
        attributes: {
          customer_id: payload["customer_id"], delivery_date: payload["delivery_date"], status: "received",
          payment_method_selected: payload["payment_method_selected"], customer_comment: payload["customer_comment"]
        },
        items: payload["items"].map { |item| { product_id: item["product_id"], quantity: item["quantity"], unit_price_amount: item["unit_price_cents"].to_i / 100 } },
        user: @user, allow_restricted_exception: payload["restricted_exception"] == true
      )
      raise Failure, order.errors.full_messages.join(" ") if order.errors.any?

      order.save!
      raise Failure, "El total calculado al registrar (#{Inputs.pesos(order.reload.total_cents)}) no coincide con el de la propuesta (#{Inputs.pesos(payload['total_cents'])}). No se registró; pedile al asistente que lo arme de nuevo." if order.reload.total_cents != payload["total_cents"]

      ["Order", order.id]
    end

    def retail_order(payload, proposal)
      items = payload["items"].map do |item|
        price = CustomerAccounts::Money.format_pesos(item["unit_price_cents"])
        case item["kind"]
        when "box"
          { "kind" => "box", "retail_product_variant_id" => item["variant_id"].to_s, "quantity" => item["quantity"].to_s, "unit_price" => price,
            "composition" => item["composition"].to_h.transform_values(&:to_s) }
        when "product"
          { "kind" => "product", "product_id" => item["product_id"].to_s, "quantity" => item["quantity"].to_s, "unit_price" => price }
        else
          { "kind" => "manual", "description" => item["description"] || item["name"], "quantity" => item["quantity"].to_s, "unit_price" => price }
        end
      end
      attributes = {
        buyer_name: payload["buyer_name"], buyer_phone: payload["buyer_phone"], buyer_email: payload["buyer_email"],
        delivery_date: payload["delivery_date"], delivery_kind: payload["delivery_kind"], delivery_time_note: payload["delivery_time_note"],
        address: payload["address"], notes: payload["notes"], planned_payment_method: payload["planned_payment_method"],
        shipping: payload["delivery_kind"] == "delivery" ? CustomerAccounts::Money.format_pesos(payload["shipping_cents"].to_i) : ""
      }
      attributes[:delivery_zone_id] = payload["delivery_zone_id"].to_s if payload["delivery_zone_id"]
      result = Retail::SaveOrder.call(order: ::RetailOrder.new, attributes: attributes, items: items, user: @user, request_token: "assistant-#{proposal.idempotency_key}")
      raise Failure, result.errors.join(" ") unless result.ok?
      raise Failure, "El total calculado al registrar (#{Inputs.pesos(result.record.total_cents)}) no coincide con el de la propuesta (#{Inputs.pesos(payload['total_cents'])}). No se registró; pedile al asistente que lo arme de nuevo." if result.record.total_cents != payload["total_cents"]

      ["RetailOrder", result.record.id]
    end

    def retail_payment(payload, proposal)
      order = ::RetailOrder.find(payload["retail_order_id"])
      result = Retail::RegisterPayment.call(
        order: order, user: @user, amount: payload["amount_cents"].to_i, paid_at: payload["paid_on"], payment_method: payload["payment_method"],
        notes: [payload["notes"], "Registrado con el Asistente HANS"].compact.join(" · "), allow_excess: payload["allow_excess"] == true,
        request_token: "assistant-#{proposal.idempotency_key}"
      )
      raise Failure, result.errors.join(" ") unless result.ok?
      raise Failure, "No se pudo registrar el cobro." unless result.record.is_a?(RetailOrderPayment)

      ["RetailOrder", order.id]
    end

    def supplier_payment(payload, proposal)
      result = Finance::RegisterPayment.call(
        supplier: Supplier.find(payload["supplier_id"]), user: @user, amount_cents: payload["amount_cents"].to_i, paid_on: Date.iso8601(payload["paid_on"]),
        payment_method: payload["payment_method"], allocations: payload["allocations"].to_h.transform_keys(&:to_i),
        reference: payload["reference"], note: [payload["note"], "Registrado con el Asistente HANS"].compact.join(" · "),
        request_token: "assistant-#{proposal.idempotency_key}"
      )
      raise Failure, result.errors.join(" ") unless result.ok?

      ["OutgoingPayment", result.payment.id]
    end

    def expense(payload, proposal)
      result = Finance::SaveExpense.call(
        user: @user,
        attributes: {
          supplier_id: payload["supplier_id"], expense_category_id: payload["expense_category_id"], amount_cents: payload["amount_cents"],
          accrual_on: Date.iso8601(payload["accrual_on"]), due_on: payload["due_on"] && Date.iso8601(payload["due_on"]),
          document_type: payload["document_type"], document_number: payload["document_number"], notes: payload["notes"]
        },
        pay_now: pay_now(payload, payload["amount_cents"], proposal)
      )
      raise Failure, result.errors.join(" ") unless result.ok?

      copy_attachments(payload, result.record)
      ["Obligation", result.record.obligation.id]
    end

    def purchase(payload, proposal)
      result = Finance::SavePurchase.call(
        user: @user,
        attributes: {
          supplier_id: payload["supplier_id"], accrual_on: Date.iso8601(payload["accrual_on"]), due_on: payload["due_on"] && Date.iso8601(payload["due_on"]),
          document_type: payload["document_type"], document_number: payload["document_number"], notes: payload["notes"]
        },
        totals: { discount_cents: payload["discount_cents"].to_i, taxes_cents: payload["taxes_cents"].to_i, adjustments_cents: 0 },
        items: payload["items"].map { |item| { description: item["description"], quantity: BigDecimal(item["quantity"]), unit: item["unit"], unit_price_cents: item["unit_price_cents"] } },
        pay_now: pay_now(payload, payload["total_cents"], proposal)
      )
      raise Failure, result.errors.join(" ") unless result.ok?

      copy_attachments(payload, result.record)
      ["Obligation", result.record.obligation.id]
    end

    def customer_payment(payload, proposal)
      customer = Customer.find_by(id: payload["customer_id"])
      raise Failure, "El cliente ya no existe." unless customer

      result = CustomerAccounts::RegisterPayment.call(
        customer: customer, user: @user, amount_cents: payload["amount_cents"], paid_on: Date.iso8601(payload["paid_on"]),
        payment_method: payload["payment_method"], allocations: payload["allocations"].to_h,
        reference: payload["reference"], note: [payload["note"], "Registrado con el Asistente HANS"].compact.join(" · "),
        request_token: "assistant-#{proposal.idempotency_key}"
      )
      unless result.ok?
        raise Failure, "#{result.errors.join(' ')} Los saldos cambiaron desde la propuesta: pedile al asistente que la arme de nuevo."
      end

      ["CustomerPayment", result.customer_payment.id]
    end

    def pay_now(payload, amount_cents, proposal)
      payment = payload["payment"] || {}
      return nil unless payment["status"] == "pagado"

      { amount_cents: amount_cents, paid_on: Date.iso8601(payment["paid_on"]), payment_method: payment["payment_method"],
        reference: "Asistente HANS", request_token: "assistant-#{proposal.idempotency_key}" }
    end

    # El comprobante original queda adjunto al gasto/compra con el mismo mecanismo de
    # Administración (una copia: la foto del chat también se conserva en el historial).
    def copy_attachments(payload, owner)
      Array(payload["attachment_ids"]).each do |id|
        source = AdministrationAttachment.find_by(id: id, owner_type: "AssistantMessage")
        next unless source

        AdministrationAttachment.create!(
          owner: owner, user: @user, data: source.data, byte_size: source.byte_size, filename: source.filename,
          content_type: source.content_type, checksum: source.checksum
        )
      end
    end
  end
end
