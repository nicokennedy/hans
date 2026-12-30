require "test_helper"
require_relative "../../support/assistant_helpers"

# Propuestas del Asistente HANS: el backend valida contra la base real y NO registra nada.
class Assistant::ProposalsTest < ActiveSupport::TestCase
  include AssistantHelpers

  setup { setup_assistant }

  test "pedido mayorista: usa el precio de lista real, calcula el total y no toca ventas ni stock" do
    before = business_snapshot
    date = next_delivery_date
    result = propose("wholesale_order", { cliente_id: @kersen_alem.id, fecha_entrega: date.iso8601, items: [{ producto_id: @alfajor.id, cantidad: 20 }] })

    assert result.ok?, result.errors.inspect
    proposal = result.proposal
    assert proposal.pending?
    assert_equal 20 * 120_000, proposal.payload["total_cents"]
    assert_equal 120_000, proposal.payload["items"].first["unit_price_cents"]
    assert_includes proposal.summary_lines.map { |l| l["value"] }, "$24.000"
    assert_equal before, business_snapshot, "una propuesta pendiente no registra nada"
  end

  test "pedido mayorista: líneas repetidas del mismo producto se suman" do
    result = propose("wholesale_order", { cliente_id: @kersen_alem.id, fecha_entrega: next_delivery_date.iso8601,
                                          items: [{ producto_id: @alfajor.id, cantidad: 5 }, { producto_id: @alfajor.id, cantidad: 3 }] })
    assert result.ok?
    assert_equal [8], result.proposal.payload["items"].map { |i| i["quantity"] }
  end

  test "datos faltantes o inventados: cliente, producto y fecha se rechazan con un pedido de aclaración" do
    result = propose("wholesale_order", { cliente_id: 999_999_999, fecha_entrega: "mañana", items: [{ producto_id: 999_999_999, cantidad: 0 }] })

    assert_not result.ok?
    joined = result.errors.join(" ")
    assert_match(/No existe el cliente/, joined)
    assert_match(/Fecha de entrega/, joined)
    assert_match(/no existe/, joined)
    assert_equal 0, AssistantProposal.count
  end

  test "producto no habilitado para el cliente: no se propone (requiere la excepción del formulario)" do
    @alfajor.update!(customer_visibility: "selected_customers", authorized_customer_ids: [@kersen_brown.id])
    result = propose("wholesale_order", { cliente_id: @kersen_alem.id, fecha_entrega: next_delivery_date.iso8601, items: [{ producto_id: @alfajor.id, cantidad: 1 }] })

    assert_not result.ok?
    assert_match(/no está habilitado/, result.errors.join)
  end

  test "pedido mayorista en domingo: se propone con una advertencia (el admin puede cargarlo)" do
    sunday = Date.current.next_occurring(:sunday)
    result = propose("wholesale_order", { cliente_id: @kersen_alem.id, fecha_entrega: sunday.iso8601, items: [{ producto_id: @alfajor.id, cantidad: 1 }] })

    assert result.ok?
    assert result.proposal.summary_warnings.any? { |w| w.include?("domingos") }
  end

  test "corrección: la propuesta nueva reemplaza a la pendiente y conserva la cadena" do
    first = propose("wholesale_order", { cliente_id: @kersen_alem.id, fecha_entrega: next_delivery_date.iso8601, items: [{ producto_id: @alfajor.id, cantidad: 20 }] }).proposal
    second = propose("wholesale_order", { cliente_id: @kersen_alem.id, fecha_entrega: next_delivery_date.iso8601, items: [{ producto_id: @alfajor.id, cantidad: 30 }], corrige_propuesta_id: first.id }).proposal

    assert_equal "superseded", first.reload.status
    assert_equal first, second.previous_proposal
    assert_equal [first, second], second.correction_chain
  end

  test "no se puede corregir una propuesta que ya no está pendiente" do
    first = propose("wholesale_order", { cliente_id: @kersen_alem.id, fecha_entrega: next_delivery_date.iso8601, items: [{ producto_id: @alfajor.id, cantidad: 20 }] }).proposal
    first.update!(status: "canceled")
    result = propose("wholesale_order", { cliente_id: @kersen_alem.id, fecha_entrega: next_delivery_date.iso8601, items: [{ producto_id: @alfajor.id, cantidad: 30 }], corrige_propuesta_id: first.id })

    assert_not result.ok?
    assert_equal 1, AssistantProposal.count
  end

  test "gasto: sin información de pago queda pendiente; pagado exige medio de pago" do
    pending = propose("expense", { categoria_id: @expense_category.id, importe: 45_000, fecha: Date.current.iso8601, detalle: "Nafta", estado_pago: "pendiente" })
    assert pending.ok?
    assert_equal({ "status" => "pendiente" }, pending.proposal.payload["payment"])
    assert_equal 4_500_000, pending.proposal.payload["amount_cents"]

    missing_method = propose("expense", { categoria_id: @expense_category.id, importe: 45_000, fecha: Date.current.iso8601, estado_pago: "pagado" })
    assert_not missing_method.ok?
    assert_match(/medio de pago/, missing_method.errors.join)

    no_status = propose("expense", { categoria_id: @expense_category.id, importe: 45_000, fecha: Date.current.iso8601 })
    assert_not no_status.ok?
  end

  test "gasto: importe y categoría se validan contra datos reales; fechas futuras no" do
    result = propose("expense", { categoria_id: 999_999_999, importe: -5, fecha: (Date.current + 3).iso8601, estado_pago: "pendiente" })
    joined = result.errors.join(" ")
    assert_match(/categoría/, joined)
    assert_match(/importe/, joined)
    assert_match(/futura/, joined)
  end

  test "gasto: solo se adjuntan fotos enviadas en esta conversación" do
    message = user_message_with_photo("ticket")
    photo = message.attachments.first
    other_conversation = AssistantConversation.create!(user: @admin)
    foreign = AssistantMessage.create!(conversation: other_conversation, user: @admin, role: "user", body: "otra")
    AdministrationAttachment.build_from_upload(foreign, image_upload, user: @admin).save!
    foreign_photo = foreign.attachments.first

    ok = propose("expense", { categoria_id: @expense_category.id, importe: 1000, fecha: Date.current.iso8601, estado_pago: "pendiente", imagenes_ids: [photo.id] }, message: message)
    assert ok.ok?
    assert_equal [photo.id], ok.proposal.payload["attachment_ids"]

    bad = propose("expense", { categoria_id: @expense_category.id, importe: 1000, fecha: Date.current.iso8601, estado_pago: "pendiente", imagenes_ids: [foreign_photo.id] }, message: message)
    assert_not bad.ok?
  end

  test "compra de mercadería: ítems, total y proveedor obligatorio" do
    result = propose("purchase", { proveedor_id: @supplier.id, fecha: Date.current.iso8601, estado_pago: "pagado", medio_de_pago: "transferencia",
                                   items: [{ descripcion: "Harina 000", cantidad: "2,5", unidad: "kg", precio_unitario: 1000 }] })
    assert result.ok?, result.errors.inspect
    assert_equal 250_000, result.proposal.payload["total_cents"]

    no_supplier = propose("purchase", { fecha: Date.current.iso8601, estado_pago: "pendiente", items: [{ descripcion: "x", cantidad: "1", unidad: "kg", precio_unitario: 10 }] })
    assert_match(/proveedor/, no_supplier.errors.join)
  end

  test "cobro: muestra cómo se aplica a los pedidos más viejos y el saldo resultante" do
    old = make_order(@kersen_brown, 100, delivery_date: Date.current - 10)
    recent = make_order(@kersen_brown, 100, delivery_date: Date.current - 2)
    before = business_snapshot

    result = propose("customer_payment", { cliente_id: @kersen_brown.id, importe: 150_000, fecha: Date.current.iso8601, medio_de_pago: "transferencia" })

    assert result.ok?, result.errors.inspect
    payload = result.proposal.payload
    assert_equal({ old.id.to_s => 12_000_000, recent.id.to_s => 3_000_000 }, payload["allocations"])
    assert_equal 0, payload["credit_cents"]
    values = result.proposal.summary_lines.to_h { |l| [l["label"], l["value"]] }
    assert_equal "$240.000", values["Saldo de cuenta antes"]
    assert_equal "$90.000", values["Saldo de cuenta después"]
    assert_equal before, business_snapshot
  end

  test "cobro sin medio de pago: se pide aclaración" do
    result = propose("customer_payment", { cliente_id: @kersen_brown.id, importe: 150_000, fecha: Date.current.iso8601 })
    assert_not result.ok?
    assert_match(/medio de pago/, result.errors.join)
  end

  test "importes: '150 mil' convertido por el modelo llega como número; textos ambiguos se rechazan" do
    assert_equal 15_000_000, Assistant::Inputs.positive_cents(150_000)
    assert_equal 15_000_000, Assistant::Inputs.positive_cents("150.000")
    assert_equal 150_050, Assistant::Inputs.positive_cents("1500.50")
    assert_nil Assistant::Inputs.positive_cents("150 lucas")
    assert_nil Assistant::Inputs.positive_cents(0)
    assert_nil Assistant::Inputs.date("el viernes")
    assert_equal Date.new(2027, 1, 2), Assistant::Inputs.date("2027-01-02")
  end
end
