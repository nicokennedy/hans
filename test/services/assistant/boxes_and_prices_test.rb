require "test_helper"
require_relative "../../support/assistant_helpers"

# Cajas Mix con reparto de sabores, precio acordado y correcciones que conservan el contexto.
class Assistant::BoxesAndPricesTest < ActiveSupport::TestCase
  include AssistantHelpers

  setup do
    setup_assistant
    @mix = create_mix
    @box14 = mix_variant(@mix, 14)
    @box8 = mix_variant(@mix, 8)
    @almendra = mix_flavor(@mix, "Almendras")
    @pistacho = mix_flavor(@mix, "Pistacho")
  end

  def real_case(extra = {})
    {
      comprador_nombre: "Laura Gómez", comprador_telefono: "11 5555-0000", fecha_entrega: next_delivery_date.iso8601, tipo_entrega: "retiro",
      reparto_sabores: {
        cajas: [{ variante_id: @box14.id, cantidad: 2 }, { variante_id: @box8.id, cantidad: 1 }],
        sabores: [{ sabor_id: @almendra.id, cantidad: 24 }, { sabor_id: @pistacho.id, cantidad: 12 }]
      }
    }.merge(extra)
  end

  test "reparto del caso real: 2 cajas de 14 y 1 de 8 con 24 almendras y 12 pistacho" do
    result = Assistant::BoxDistribution.call([14, 14, 8], { "a" => 24, "p" => 12 })
    assert_equal [{ "a" => 9, "p" => 5 }, { "a" => 9, "p" => 5 }, { "a" => 6, "p" => 2 }], result.boxes
  end

  test "el reparto siempre respeta capacidades y totales" do
    100.times do
      capacities = Array.new(rand(1..6)) { [6, 8, 12, 14, 24].sample }
      total = capacities.sum
      cuts = Array.new(rand(0..2)) { rand(0..total) }.sort
      parts = ([0] + cuts + [total]).each_cons(2).map { |a, b| b - a }
      totals = parts.each_with_index.to_h { |quantity, index| ["s#{index}", quantity] }
      result = Assistant::BoxDistribution.call(capacities, totals)

      assert_nil result.error
      assert_equal capacities, result.boxes.map { |box| box.values.sum }
      totals.each { |flavor, quantity| assert_equal quantity, result.boxes.sum { |box| box.fetch(flavor, 0) } }
    end
  end

  test "reparto imposible: los sabores no suman lo que entra en las cajas" do
    result = Assistant::BoxDistribution.call([14, 8], { "a" => 10 })
    assert_match(/Tienen que coincidir/, result.error)
  end

  test "ajuste de precio: el total queda exacto, aunque haya que separar una unidad" do
    rows = [{ quantity: 2, unit_price_cents: 1_400_000 }, { quantity: 1, unit_price_cents: 800_000 }]
    adjusted = Assistant::PriceAdjustment.call(rows, 2_400_000, step: 1)
    assert_equal 2_400_000, adjusted.sum { |r| r[:quantity] * r[:unit_price_cents] }

    odd = [{ quantity: 3, unit_price_cents: 100_000 }]
    split = Assistant::PriceAdjustment.call(odd, 100_000, step: 100)
    assert_equal 100_000, split.sum { |r| r[:quantity] * r[:unit_price_cents] }
    assert split.all? { |r| (r[:unit_price_cents] % 100).zero? }, "mayorista: pesos enteros"
    assert_equal 3, split.sum { |r| r[:quantity] }
  end

  test "pedido minorista del caso real: muestra el reparto y el ajuste a $24.000 antes de confirmar" do
    before = business_snapshot
    result = propose("retail_order", real_case(total_acordado: 24_000))
    assert result.ok?, result.errors.inspect
    proposal = result.proposal

    assert_equal 3_600_000, proposal.payload["list_subtotal_cents"]
    assert_equal 2_400_000, proposal.payload["total_cents"]
    values = proposal.summary_lines.to_h { |l| [l["label"], l["value"]] }
    assert_equal "9 Almendras con dulce de leche, 5 Pistacho", values["Cajas 1 y 2"]
    assert_equal "6 Almendras con dulce de leche, 2 Pistacho", values["Caja 3"]
    assert_equal "$36.000", values["Precio de lista"]
    assert_equal "−$12.000", values["Ajuste acordado (descuento)"]
    assert_equal "$24.000", values["Total"]
    assert proposal.payload["items"].all? { |item| (item["unit_price_cents"] % 100).zero? }, "precios en pesos enteros"
    assert_equal before, business_snapshot, "la propuesta no registra nada"

    confirmed = Assistant::ConfirmProposal.call(proposal_id: proposal.id, user: @admin)
    assert confirmed.ok?, confirmed.errors.inspect
    order = RetailOrder.find(proposal.reload.result_id)
    assert_equal 2_400_000, order.total_cents
    compositions = order.retail_order_items.order(:position).map { |item| [item.quantity, item.composition["flavors"].map { |f| [f["name"], f["quantity"]] }] }
    assert_equal [[2, [["Almendras con dulce de leche", 9], ["Pistacho", 5]]], [1, [["Almendras con dulce de leche", 6], ["Pistacho", 2]]]], compositions
  end

  test "sin pedido de precio especial se usa el precio de lista" do
    proposal = propose("retail_order", real_case).proposal
    assert_equal 3_600_000, proposal.payload["total_cents"]
    assert_nil proposal.summary_lines.find { |l| l["label"].start_with?("Ajuste") }
  end

  test "caja con sabores indicados por caja; si no suman la capacidad, se rechaza" do
    ok = propose("retail_order", real_case(reparto_sabores: nil, items: [{ variante_id: @box8.id, cantidad: 1, sabores: [{ sabor_id: @almendra.id, cantidad: 8 }] }]))
    assert ok.ok?, ok.errors.inspect
    bad = propose("retail_order", real_case(reparto_sabores: nil, items: [{ variante_id: @box8.id, cantidad: 1, sabores: [{ sabor_id: @almendra.id, cantidad: 7 }] }]))
    assert_match(/exactamente 8/, bad.errors.join)
    missing = propose("retail_order", real_case(reparto_sabores: nil, items: [{ variante_id: @box8.id, cantidad: 1 }]))
    assert_match(/sabores a elegir/, missing.errors.join)
  end

  test "ítem libre, envío por zona, horario, email y Openpay" do
    zone = RetailDeliveryZone.create!(name: "Zona Norte #{rand(1_000_000)}", price_cents: 500_000, active: true, position: 1)
    result = propose("retail_order", real_case(
      reparto_sabores: nil, tipo_entrega: "envio", direccion: "Av. Siempreviva 742", zona_envio_id: zone.id, horario: "15 a 18 hs",
      comprador_email: "laura@example.com", medio_de_pago_previsto: "openpay",
      items: [{ descripcion: "Tarjeta de regalo", cantidad: 1, precio_unitario: 1500 }]
    ))
    assert result.ok?, result.errors.inspect
    assert_equal 650_000, result.proposal.payload["total_cents"]
    Assistant::ConfirmProposal.call(proposal_id: result.proposal.id, user: @admin)
    order = RetailOrder.find(result.proposal.reload.result_id)
    assert_equal [zone, "15 a 18 hs", "laura@example.com", "openpay", 650_000], [order.delivery_zone, order.delivery_time_note, order.buyer_email, order.planned_payment_method, order.total_cents]
  end

  test "corrección: cambia solo lo pedido y conserva el resto de los datos" do
    first = propose("retail_order", real_case).proposal
    second = propose("retail_order", { corrige_propuesta_id: first.id, total_acordado: 24_000 }).proposal

    assert_equal "superseded", first.reload.status
    assert_equal "Laura Gómez", second.payload["buyer_name"]
    assert_equal first.payload["delivery_date"], second.payload["delivery_date"]
    assert_equal 2_400_000, second.payload["total_cents"]

    third = propose("retail_order", { corrige_propuesta_id: second.id, mantener_precio_de_lista: true }).proposal
    assert_equal 3_600_000, third.payload["total_cents"], "volver al precio de lista"
  end

  test "pedido mayorista con precio acordado y confirmación exacta" do
    result = propose("wholesale_order", { cliente_id: @kersen_alem.id, fecha_entrega: next_delivery_date.iso8601, items: [{ producto_id: @alfajor.id, cantidad: 30 }], total_acordado: 24_000 })
    assert result.ok?, result.errors.inspect
    assert_equal 3_600_000, result.proposal.payload["list_total_cents"]
    assert_equal 2_400_000, result.proposal.payload["total_cents"]

    Assistant::ConfirmProposal.call(proposal_id: result.proposal.id, user: @admin)
    assert_equal 2_400_000, Order.find(result.proposal.reload.result_id).total_cents
  end

  test "mayorista: producto no habilitado solo con la excepción pedida expresamente" do
    @alfajor.update!(customer_visibility: "selected_customers", authorized_customer_ids: [@kersen_brown.id])
    base = { cliente_id: @kersen_alem.id, fecha_entrega: next_delivery_date.iso8601, items: [{ producto_id: @alfajor.id, cantidad: 1 }] }
    assert_not propose("wholesale_order", base).ok?

    result = propose("wholesale_order", base.merge(excepcion_producto_no_habilitado: true))
    assert result.ok?, result.errors.inspect
    assert result.proposal.summary_warnings.any? { |w| w.include?("excepción administrativa") }
    Assistant::ConfirmProposal.call(proposal_id: result.proposal.id, user: @admin)
    assert Order.find(result.proposal.reload.result_id).order_items.first.restriction_override_at
  end

  test "cobro de pedido minorista y pago a proveedor" do
    order = Retail::SaveOrder.call(order: RetailOrder.new, attributes: { buyer_name: "Ana", delivery_date: next_delivery_date.iso8601, delivery_kind: "pickup" },
                                   items: [{ "kind" => "manual", "description" => "Torta", "quantity" => "1", "unit_price" => "20.000" }], user: @admin).record
    payment = propose("retail_payment", { pedido_minorista_id: order.id, importe: 5_000, fecha: Date.current.iso8601, medio_de_pago: "transferencia" })
    assert payment.ok?, payment.errors.inspect
    assert Assistant::ConfirmProposal.call(proposal_id: payment.proposal.id, user: @admin).ok?
    assert_equal 1_500_000, order.reload.pending_balance_cents

    excess = propose("retail_payment", { pedido_minorista_id: order.id, importe: 50_000, fecha: Date.current.iso8601, medio_de_pago: "efectivo" })
    assert_match(/supera el saldo/, excess.errors.join)

    purchase = Finance::SavePurchase.call(user: @admin, purchase: nil, attributes: { supplier_id: @supplier.id, accrual_on: Date.current - 3, document_type: "factura_a" },
                                          totals: { discount_cents: 0, taxes_cents: 0, adjustments_cents: 0 },
                                          items: [{ description: "Harina", quantity: BigDecimal("1"), unit: "kg", unit_price_cents: 3_000_000 }]).record
    supplier_payment = propose("supplier_payment", { proveedor_id: @supplier.id, importe: 10_000, fecha: Date.current.iso8601, medio_de_pago: "transferencia" })
    assert supplier_payment.ok?, supplier_payment.errors.inspect
    assert Assistant::ConfirmProposal.call(proposal_id: supplier_payment.proposal.id, user: @admin).ok?
    assert_equal 2_000_000, Obligation.find(purchase.obligation.id).balance_cents
  end
end
