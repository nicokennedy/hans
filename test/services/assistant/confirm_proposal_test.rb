require "test_helper"
require_relative "../../support/assistant_helpers"

# Confirmación de propuestas: usa los servicios de siempre, solo admin, y es idempotente.
class Assistant::ConfirmProposalTest < ActiveSupport::TestCase
  include AssistantHelpers

  setup { setup_assistant }

  def confirm(proposal, user: @admin)
    Assistant::ConfirmProposal.call(proposal_id: proposal.id, user: user)
  end

  test "pedido mayorista: al confirmar se crea con la misma lógica que la carga manual" do
    proposal = propose("wholesale_order", { cliente_id: @kersen_alem.id, fecha_entrega: next_delivery_date.iso8601, medio_de_pago: "transferencia",
                                            items: [{ producto_id: @alfajor.id, cantidad: 20 }] }).proposal
    result = confirm(proposal)

    assert result.ok?, result.errors.inspect
    order = Order.find(proposal.reload.result_id)
    assert_equal "Order", proposal.result_type
    assert_equal @kersen_alem, order.customer
    assert order.created_by_admin
    assert_equal "bank_transfer", order.payment_method_selected
    assert_equal 2_400_000, order.total_cents
    assert_equal @admin, proposal.confirmed_by
  end

  test "doble confirmación (doble clic o reintento) no duplica: devuelve el mismo registro" do
    proposal = propose("customer_payment", { cliente_id: @kersen_brown.id, importe: 1000, fecha: Date.current.iso8601, medio_de_pago: "efectivo" }).proposal

    first = confirm(proposal)
    assert_difference -> { CustomerPayment.count }, 0 do
      second = confirm(proposal)
      assert second.ok?
      assert second.duplicate
      assert_equal first.proposal.result_id, second.proposal.result_id
    end
    assert_equal 1, CustomerPayment.where(customer: @kersen_brown).count
  end

  test "propuestas canceladas o reemplazadas no se pueden confirmar" do
    proposal = propose("expense", { categoria_id: @expense_category.id, importe: 1000, fecha: Date.current.iso8601, estado_pago: "pendiente" }).proposal
    proposal.update!(status: "canceled", canceled_at: Time.current)
    before = business_snapshot

    result = confirm(proposal)
    assert_not result.ok?
    assert_equal before, business_snapshot
  end

  test "solo un administrador puede confirmar" do
    proposal = propose("expense", { categoria_id: @expense_category.id, importe: 1000, fecha: Date.current.iso8601, estado_pago: "pendiente" }).proposal
    cook = User.create!(email: "assistant-cook-#{rand(1_000_000)}@example.com", password: "password123", role: "production")

    result = confirm(proposal, user: cook)
    assert_not result.ok?
    assert proposal.reload.pending?
  end

  test "gasto pagado con foto: crea la obligación, el pago y adjunta el comprobante original" do
    message = user_message_with_photo("ticket nafta")
    photo = message.attachments.first
    proposal = propose("expense", { categoria_id: @expense_category.id, importe: 45_000, fecha: Date.current.iso8601, detalle: "Nafta",
                                    estado_pago: "pagado", medio_de_pago: "efectivo", imagenes_ids: [photo.id] }, message: message).proposal
    result = confirm(proposal)

    assert result.ok?, result.errors.inspect
    obligation = Obligation.find(proposal.reload.result_id)
    assert_equal 0, obligation.balance_cents
    assert_equal 4_500_000, obligation.amount_cents
    copied = obligation.source.attachments
    assert_equal 1, copied.size
    assert_equal AdministrationAttachment.find(photo.id).data, AdministrationAttachment.find(copied.first.id).data
  end

  test "gasto sin información de pago: queda pendiente de pago (nunca se asume pagado)" do
    proposal = propose("expense", { categoria_id: @expense_category.id, importe: 30_000, fecha: Date.current.iso8601, estado_pago: "pendiente" }).proposal
    confirm(proposal)
    assert_equal 3_000_000, Obligation.find(proposal.reload.result_id).balance_cents
    assert_equal 0, OutgoingPayment.count
  end

  test "compra de mercadería confirmada" do
    proposal = propose("purchase", { proveedor_id: @supplier.id, fecha: Date.current.iso8601, estado_pago: "pendiente",
                                     items: [{ descripcion: "Harina 000", cantidad: "25", unidad: "kg", precio_unitario: 900 }] }).proposal
    result = confirm(proposal)
    assert result.ok?, result.errors.inspect
    assert_equal 2_250_000, Obligation.find(proposal.reload.result_id).amount_cents
  end

  test "cobro: se aplica según la distribución mostrada y baja el saldo" do
    order = make_order(@kersen_brown, 100)
    proposal = propose("customer_payment", { cliente_id: @kersen_brown.id, importe: 50_000, fecha: Date.current.iso8601, medio_de_pago: "transferencia" }).proposal
    result = confirm(proposal)

    assert result.ok?, result.errors.inspect
    assert_equal 7_000_000, order.reload.balance_due_cents
    payment = CustomerPayment.find(proposal.reload.result_id)
    assert_equal "bank_transfer", payment.payment_method
  end

  test "pedido minorista confirmado" do
    retail_product = RetailProduct.create!(name: "Box cookies #{rand(1_000_000)}", retail_category: RetailCategory.create!(name: "Cookies #{rand(1_000_000)}"), price: "4.500")
    variant = retail_product.variants.first
    proposal = propose("retail_order", { comprador_nombre: "María Pérez", comprador_telefono: "11 5555-1234", fecha_entrega: next_delivery_date.iso8601, tipo_entrega: "retiro",
                                         medio_de_pago_previsto: "transferencia", items: [{ variante_id: variant.id, cantidad: 2 }] }).proposal
    assert proposal, "debería armarse la propuesta"
    result = confirm(proposal)

    assert result.ok?, result.errors.inspect
    order = RetailOrder.find(proposal.reload.result_id)
    assert_equal "María Pérez", order.buyer_name
    assert_equal 900_000, order.total_cents
  end
end
