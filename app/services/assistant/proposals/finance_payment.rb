module Assistant
  module Proposals
    # Estado de pago de gastos y compras. Nunca se asume pagado: "pagado" requiere que el usuario
    # lo haya dicho (o que el comprobante lo muestre) y un medio de pago; si no, queda pendiente.
    module FinancePayment
      METHODS = {
        "efectivo" => "cash", "transferencia" => "bank_transfer", "debito" => "debit_card",
        "credito" => "credit_card", "cheque" => "check", "otro" => "other"
      }.freeze

      private

      def parse_payment(accrual_on)
        status = input["estado_pago"].to_s
        unless %w[pagado pendiente].include?(status)
          @errors << "Falta estado_pago (pagado o pendiente). Si el usuario no dijo si lo pagó, usá pendiente."
          return nil
        end
        return { "status" => "pendiente" } if status == "pendiente"

        method = METHODS[input["medio_de_pago"].to_s]
        @errors << "Si está pagado, indicá el medio de pago (efectivo, transferencia, debito, credito, cheque u otro). Si no se sabe, preguntá." if method.nil?
        paid_on = optional_date("fecha_pago", "Fecha de pago") || accrual_on
        @errors << "La fecha de pago no puede ser futura." if paid_on && paid_on > Date.current
        { "status" => "pagado", "payment_method" => method, "paid_on" => paid_on&.iso8601 }
      end

      def payment_line(payment)
        if payment["status"] == "pagado"
          line("Pago", "Pagado · #{OutgoingPayment::METHODS[payment['payment_method']]} · #{Inputs.date_label(Date.iso8601(payment['paid_on']))}")
        else
          line("Pago", "Pendiente de pago (queda como deuda)")
        end
      end

      def parse_document
        type = input["tipo_comprobante"].to_s.presence
        @errors << "Tipo de comprobante inválido: usá #{Obligation::DOCUMENT_TYPES.keys.join(', ')}." if type && !Obligation::DOCUMENT_TYPES.key?(type)
        [type, Inputs.text(input["numero_comprobante"], max: 60)]
      end

      def find_supplier(required:)
        id = Inputs.id(input["proveedor_id"])
        if id.nil?
          @errors << "Falta el proveedor (buscalo con buscar_proveedores)." if required
          return nil
        end
        supplier = Supplier.find_by(id: id)
        @errors << "El proveedor indicado no existe." if supplier.nil?
        @errors << "El proveedor #{supplier.name} está inactivo." if supplier && !supplier.active?
        supplier
      end
    end
  end
end
