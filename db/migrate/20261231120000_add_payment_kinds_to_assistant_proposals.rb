# Asistente HANS: suma cobros de pedidos minoristas y pagos a proveedores a los tipos de propuesta.
# Solo amplía la restricción; no toca datos.
class AddPaymentKindsToAssistantProposals < ActiveRecord::Migration[7.1]
  OLD = %w[wholesale_order retail_order expense purchase customer_payment].freeze
  NEW = (OLD + %w[retail_payment supplier_payment]).freeze

  def up
    remove_check_constraint :assistant_proposals, name: "assistant_proposals_kind_valid"
    add_check_constraint :assistant_proposals, "kind IN (#{NEW.map { |k| "'#{k}'" }.join(', ')})", name: "assistant_proposals_kind_valid"
  end

  def down
    remove_check_constraint :assistant_proposals, name: "assistant_proposals_kind_valid"
    add_check_constraint :assistant_proposals, "kind IN (#{OLD.map { |k| "'#{k}'" }.join(', ')})", name: "assistant_proposals_kind_valid"
  end
end
