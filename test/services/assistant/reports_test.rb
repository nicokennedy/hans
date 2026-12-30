require "test_helper"
require_relative "../../support/assistant_helpers"

# Las consultas económicas del asistente coinciden EXACTAMENTE con los reportes de HANS
# (listados de pedidos, cuenta corriente, ficha del cliente y tablero de Administración).
class Assistant::ReportsTest < ActiveSupport::TestCase
  include AssistantHelpers

  DEC = Date.new(2026, 12, 1)..Date.new(2026, 12, 31)

  setup do
    setup_assistant
    travel_to Time.zone.local(2027, 1, 5, 10, 0)
    @cliente = @kersen_brown
    @nov = make_order(@cliente, 50, delivery_date: Date.new(2026, 11, 20))   # $60.000
    @dec1 = make_order(@cliente, 100, delivery_date: Date.new(2026, 12, 5))  # $120.000
    @dec2 = make_order(@cliente, 20, delivery_date: Date.new(2026, 12, 20))  # $24.000
    @canceled = make_order(@cliente, 10, delivery_date: Date.new(2026, 12, 22))
    @canceled.update!(status: "canceled")
    @other = make_order(@kersen_alem, 5, delivery_date: Date.new(2026, 12, 10))
    @dec1.payments.create!(amount_cents: 5_000_000, paid_at: Time.zone.local(2026, 12, 6, 12), payment_method: "bank_transfer")
    CustomerAccounts::RegisterPayment.call(customer: @cliente, user: @admin, amount_cents: 3_000_000, paid_on: Date.new(2026, 12, 28), payment_method: "bank_transfer",
                                           allocations: { @nov.id => 3_000_000 }, request_token: SecureRandom.uuid)
  end

  teardown { travel_back }

  def cents(text)
    CustomerAccounts::Money.parse_pesos(text.delete("$"))
  end

  test "resumen del cliente: coincide con listados, cuenta corriente y tablero" do
    data = Assistant::Reports.customer_summary(@cliente.id, from: DEC.first, to: DEC.last)
    orders = Collections::OrdersSummary.new(Order.where(customer: @cliente, delivery_date: DEC))
    account = CustomerAccounts::Summary.new(@cliente)

    assert_equal 2, data[:pedidos_del_periodo][:cantidad]
    assert_equal orders.invoiced_cents, cents(data[:pedidos_del_periodo][:total_vendido])
    assert_equal 14_400_000, orders.invoiced_cents, "sin el pedido cancelado"
    assert_equal Order.not_canceled.where(customer: @cliente, delivery_date: DEC).sum(:total_cents), cents(data[:pedidos_del_periodo][:total_vendido]), "igual que la ficha del cliente"
    assert_equal orders.pending_cents, cents(data[:pedidos_del_periodo][:pendiente_de_cobro_de_esos_pedidos])
    assert_equal account.account_balance_cents, cents(data[:cuenta_corriente_hoy][:saldo_de_cuenta])
    assert_equal account.pending_cents, cents(data[:cuenta_corriente_hoy][:deuda_total_de_pedidos])
    assert_equal 3_000_000, cents(data[:cuenta_corriente_hoy][:deuda_de_pedidos_entregados_antes_del_periodo]), "noviembre: $60.000 - $30.000"

    dashboard = Finance::PeriodResult.new(Finance::Summary.new(from: DEC.first.iso8601, to: DEC.last.iso8601))
    assert_equal dashboard.wholesale.collected_cents, cents(data[:cobros_recibidos_en_el_periodo][:total]), "único cliente con cobros: igual al tablero"
    assert_equal 8_000_000, cents(data[:cobros_recibidos_en_el_periodo][:total])
    assert_match(/no registra si un pedido está facturado/, data[:facturacion])
    assert data[:pedidos].all? { |row| row[:enlace].start_with?("/admin/orders/") }
  end

  test "por fecha de carga del pedido en lugar de entrega" do
    @dec2.update_columns(created_at: Time.zone.local(2026, 11, 30, 23, 30))
    data = Assistant::Reports.customer_summary(@cliente.id, from: DEC.first, to: DEC.last, basis: "pedido")
    assert_match(/CARGA/, data[:criterio_del_periodo])
    assert_not data[:pedidos].any? { |row| row[:numero] == @dec2.number }
  end

  test "productos vendidos: el total coincide con lo vendido y separa precios distintos" do
    special = Order.new(customer: @cliente, delivery_date: Date.new(2026, 12, 15), created_by_admin: true)
    special.order_items.build(product: @alfajor, quantity: 10, unit_price_amount: 1000)
    special.save!
    data = Assistant::Reports.products_sold(customer_id: @cliente.id, from: DEC.first, to: DEC.last)

    invoiced = Collections::OrdersSummary.new(Order.where(customer: @cliente, delivery_date: DEC)).invoiced_cents
    assert_equal invoiced, cents(data[:total])
    assert_equal [[120, "$1.200"], [10, "$1.000"]].sort, data[:productos].map { |row| [row[:cantidad], row[:precio_unitario]] }.sort
  end

  test "resumen del período: igual al tablero de Administración" do
    data = Assistant::Reports.period_summary(from: DEC.first, to: DEC.last)
    dashboard = Finance::PeriodResult.new(Finance::Summary.new(from: DEC.first.iso8601, to: DEC.last.iso8601))

    assert_equal dashboard.wholesale.invoiced_cents, cents(data[:ventas_mayoristas][:vendido])
    assert_equal dashboard.wholesale.collected_cents, cents(data[:ventas_mayoristas][:cobrado_en_el_periodo])
    assert_equal dashboard.wholesale.pending_at_close_cents, cents(data[:ventas_mayoristas][:pendiente_de_cobro_al_cierre])
    assert_equal dashboard.sales_cents, cents(data[:ventas_totales])
    assert_equal dashboard.result_cents, cents(data[:resultado])
  end

  test "períodos inválidos y cliente inexistente" do
    assert Assistant::Reports.customer_summary(999_999_999, from: DEC.first, to: DEC.last)[:error]
    assert Assistant::Reports.period_summary(from: DEC.last, to: DEC.first)[:error]
    assert Assistant::Reports.period_summary(from: nil, to: DEC.first)[:error]
  end

  test "las herramientas de reportes están disponibles para Claude" do
    text, error = Assistant::Tools.call("resumen_cliente", { "cliente_id" => @cliente.id, "desde" => "2026-12-01", "hasta" => "2026-12-31" }, context)
    assert_not error
    assert_includes text, "$144.000"
  end
end
