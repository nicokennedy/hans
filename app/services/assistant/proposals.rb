module Assistant
  # Construcción de propuestas: el asistente manda los datos interpretados, el backend los valida
  # contra la base REAL (clientes, productos, precios, saldos, categorías) y, si todo cierra, guarda
  # una AssistantProposal "pending" con el resumen que ve el administrador. Nada de esto toca
  # ventas, gastos, stock ni saldos: eso pasa recién al confirmar (Assistant::ConfirmProposal).
  module Proposals
    BUILDERS = {
      "wholesale_order" => "Assistant::Proposals::WholesaleOrder",
      "retail_order" => "Assistant::Proposals::RetailOrder",
      "expense" => "Assistant::Proposals::Expense",
      "purchase" => "Assistant::Proposals::Purchase",
      "customer_payment" => "Assistant::Proposals::CustomerPayment",
      "retail_payment" => "Assistant::Proposals::RetailPayment",
      "supplier_payment" => "Assistant::Proposals::SupplierPayment"
    }.freeze

    Result = Struct.new(:proposal, :errors, keyword_init: true) do
      def ok?
        errors.blank?
      end
    end

    module_function

    def build(kind, input, context)
      BUILDERS.fetch(kind).constantize.new(input, context).call
    end

    class Base
      def initialize(input, context)
        @input = (input || {}).to_h.deep_stringify_keys
        @context = context
        @errors = []
        @warnings = []
      end

      def call
        merge_with_corrected_proposal
        payload, summary = validate
        return Result.new(errors: @errors.uniq) if @errors.any?

        payload = payload.merge("_input" => @input.except("corrige_propuesta_id"))

        proposal = nil
        AssistantProposal.transaction do
          previous = superseded_proposal
          raise ActiveRecord::Rollback if @errors.any?

          previous&.update!(status: "superseded")
          proposal = AssistantProposal.create!(
            conversation: @context.conversation, user: @context.user, source_message: @context.message,
            previous_proposal: previous, kind: kind, status: "pending",
            payload: payload, summary: summary.merge("warnings" => @warnings)
          )
        end
        return Result.new(errors: @errors.uniq) if @errors.any?

        Result.new(proposal: proposal, errors: [])
      end

      private

      attr_reader :input

      def kind
        raise NotImplementedError
      end

      # Una corrección conserva todo lo que ya se había dicho: se parte de los datos de la propuesta
      # anterior y solo se reemplazan los campos que llegan ahora (una lista, como items, se
      # reemplaza entera). Así el modelo puede mandar únicamente el cambio.
      def merge_with_corrected_proposal
        id = Inputs.id(input["corrige_propuesta_id"])
        return unless id

        previous = @context.conversation.proposals.find_by(id: id)
        return unless previous&.pending? && previous.kind == kind

        base = previous.payload["_input"].is_a?(Hash) ? previous.payload["_input"] : {}
        changes = input.reject { |_, value| value.nil? || value == "" }
        @input = base.merge(changes)
        @input.delete("total_acordado") if changes["mantener_precio_de_lista"] == true
      end

      # Si el asistente indica que corrige una propuesta anterior, esa queda reemplazada (se
      # conserva en el historial). Solo se puede corregir una propuesta pendiente de la misma charla.
      def superseded_proposal
        id = Inputs.id(input["corrige_propuesta_id"])
        return nil unless id

        previous = @context.conversation.proposals.lock.find_by(id: id)
        if previous.nil? || !previous.pending?
          @errors << "La propuesta #{id} que querés corregir ya no está pendiente (fue confirmada, cancelada o reemplazada). Armá una propuesta nueva sin corrige_propuesta_id."
          return nil
        end
        previous
      end

      def required_date(key, label)
        raw = input[key]
        date = Inputs.date(raw)
        @errors << "#{label}: falta o no es una fecha concreta en formato AAAA-MM-DD. Si el usuario no la dijo o es ambigua, preguntásela." if date.nil?
        date
      end

      def optional_date(key, label)
        return nil if input[key].blank?

        date = Inputs.date(input[key])
        @errors << "#{label}: no es una fecha válida (AAAA-MM-DD)." if date.nil?
        date
      end

      def find_customer
        customer = Customer.find_by(id: Inputs.id(input["cliente_id"]))
        @errors << "No existe el cliente indicado. Buscalo con buscar_clientes y, si hay varios parecidos, preguntale al usuario cuál es." if customer.nil?
        customer
      end

      # Imágenes de ESTA conversación que el usuario envió (para adjuntar el comprobante original).
      def image_ids
        ids = Array(input["imagenes_ids"]).filter_map { |value| Inputs.id(value) }.uniq.first(Config::MAX_IMAGES_PER_MESSAGE)
        return [] if ids.empty?

        valid = AdministrationAttachment.without_data
                                        .where(id: ids, owner_type: "AssistantMessage", owner_id: @context.conversation.messages.from_users.select(:id))
                                        .pluck(:id)
        missing = ids - valid
        @errors << "Las imágenes #{missing.join(', ')} no son fotos enviadas en esta conversación." if missing.any?
        valid
      end

      def line(label, value)
        { "label" => label, "value" => value.to_s }
      end
    end
  end
end
