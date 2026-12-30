module Assistant
  # Consultas económicas del asistente. TODOS los importes se calculan acá, con los mismos
  # servicios que usan los reportes de HANS, para que coincidan exactamente:
  #  - ventas y pendientes de pedidos: Collections::OrdersSummary (listados de pedidos), sin
  #    pedidos cancelados y, en minoristas, solo confirmados;
  #  - cuenta corriente: CustomerAccounts::Summary (pantalla Cuenta corriente);
  #  - cobrado en un período: mismo criterio que Finance::PeriodResult (pagos por fecha de pago);
  #  - resumen del período: Finance::Summary + Finance::PeriodResult (tablero de Administración).
  # Claude solo interpreta la pregunta y presenta estos resultados; no suma ni resta por su cuenta.
  module Reports
    MAX_DAYS = 800
    BASES = { "entrega" => :delivery, "pedido" => :created }.freeze
    BILLING_NOTE = "HANS no registra si un pedido está facturado. \"Total vendido\" es la suma de los pedidos (no cancelados) del período; " \
                   "no significa que estén pendientes de facturar. Lo pendiente de COBRO es otra cosa (saldo impago)."

    module_function

    def customer_summary(customer_id, from:, to:, basis: nil)
      customer = Customer.find_by(id: customer_id)
      return { error: "No existe ese cliente. Buscalo con buscar_clientes." } unless customer

      period = period_or_error(from, to)
      return period if period.is_a?(Hash)

      basis = BASES.fetch(basis.to_s, :delivery)
      orders = Order.where(customer: customer)
      in_period = filter_by(orders, basis, period)
      totals = Collections::OrdersSummary.new(in_period)
      before = Collections::OrdersSummary.new(orders.where(delivery_date: ...period.first))
      account = CustomerAccounts::Summary.new(customer)
      collected = collected_cents(customer, period)
      listed = in_period.not_canceled.order(:delivery_date, :id).limit(40).to_a

      {
        cliente: customer.name,
        periodo: period_label(period),
        criterio_del_periodo: basis == :delivery ? "pedidos por fecha de ENTREGA (igual que los listados y reportes de HANS)" : "pedidos por fecha de CARGA del pedido",
        pedidos_del_periodo: {
          cantidad: totals.orders_count,
          total_vendido: Inputs.pesos(totals.invoiced_cents),
          cobrado_de_esos_pedidos: Inputs.pesos(totals.collected_cents),
          pendiente_de_cobro_de_esos_pedidos: Inputs.pesos(totals.pending_cents),
          cancelados_excluidos: totals.canceled_count
        },
        cobros_recibidos_en_el_periodo: {
          total: Inputs.pesos(collected),
          criterio: "pagos y cobros por FECHA DE PAGO dentro del período (pueden corresponder a pedidos de otros meses)"
        },
        cuenta_corriente_hoy: {
          deuda_total_de_pedidos: Inputs.pesos(account.pending_cents),
          saldo_a_favor_sin_aplicar: Inputs.pesos(account.credit_cents),
          saldo_de_cuenta: Inputs.pesos(account.account_balance_cents),
          deuda_de_pedidos_entregados_antes_del_periodo: Inputs.pesos(before.pending_cents),
          explicacion: "saldo de cuenta = deuda de pedidos - saldo a favor (positivo: el cliente debe)"
        },
        facturacion: BILLING_NOTE,
        pedidos: listed.map { |order| Lookups.order_row(order) },
        pedidos_no_listados: [totals.orders_count - listed.size, 0].max.nonzero?,
        enlace_cuenta: Lookups.routes.admin_customer_account_path(customer),
        enlace_cliente: Lookups.routes.admin_customer_path(customer)
      }.compact
    end

    def products_sold(customer_id: nil, channel: nil, from:, to:, basis: nil)
      period = period_or_error(from, to)
      return period if period.is_a?(Hash)

      basis = BASES.fetch(basis.to_s, :delivery)
      if channel.to_s == "minorista"
        return { error: "En la tienda minorista no hay clientes con cuenta: consultá sin cliente_id." } if customer_id

        retail_products_sold(period, basis)
      else
        customer = customer_id && Customer.find_by(id: customer_id)
        return { error: "No existe ese cliente." } if customer_id && customer.nil?

        wholesale_products_sold(customer, period, basis)
      end
    end

    def wholesale_products_sold(customer, period, basis)
      orders = Order.not_canceled
      orders = orders.where(customer: customer) if customer
      orders = filter_by(orders, basis, period)
      rows = OrderItem.where(order_id: orders.select(:id))
                      .group(:product_id, :product_name_snapshot, :unit_price_cents_snapshot)
                      .order(:product_name_snapshot, :unit_price_cents_snapshot)
                      .pluck(:product_name_snapshot, :unit_price_cents_snapshot, Arel.sql("SUM(quantity)"), Arel.sql("SUM(line_revenue_cents)"))
      total = rows.sum { |row| row[3].to_i }
      {
        canal: "mayorista",
        cliente: customer&.name,
        periodo: period_label(period),
        criterio_del_periodo: basis == :delivery ? "fecha de entrega" : "fecha de carga del pedido",
        productos: rows.map do |name, unit, quantity, amount|
          { producto: name, cantidad: quantity.to_i, precio_unitario: Inputs.pesos(unit), importe: Inputs.pesos(amount) }
        end,
        total: Inputs.pesos(total),
        cantidad_de_pedidos: orders.count,
        nota: "Mismos pedidos que el total vendido de resumen_cliente (sin cancelados). Un producto aparece en varias filas si se vendió a distintos precios.",
        facturacion: BILLING_NOTE
      }.compact
    end

    def retail_products_sold(period, basis)
      orders = filter_by(::RetailOrder.committed, basis, period)
      rows = RetailOrderItem.where(retail_order_id: orders.select(:id))
                            .group(:product_name_snapshot, :variant_name_snapshot, :unit_price_cents)
                            .order(:product_name_snapshot, :variant_name_snapshot, :unit_price_cents)
                            .pluck(:product_name_snapshot, :variant_name_snapshot, :unit_price_cents, Arel.sql("SUM(quantity)"), Arel.sql("SUM(line_total_cents)"))
      total = rows.sum { |row| row[4].to_i }
      shipping = orders.sum(:shipping_cents)
      {
        canal: "minorista",
        periodo: period_label(period),
        criterio_del_periodo: basis == :delivery ? "fecha de entrega" : "fecha de carga del pedido",
        productos: rows.map do |name, variant, unit, quantity, amount|
          { producto: name, presentacion: variant.presence, cantidad: quantity.to_i, precio_unitario: Inputs.pesos(unit), importe: Inputs.pesos(amount) }.compact
        end,
        total_productos: Inputs.pesos(total),
        envios: Inputs.pesos(shipping),
        total_con_envios: Inputs.pesos(total + shipping),
        cantidad_de_pedidos: orders.count,
        nota: "Solo pedidos minoristas confirmados y no cancelados (igual que el listado de pedidos minoristas)."
      }.compact
    end

    def period_summary(from:, to:)
      period = period_or_error(from, to)
      return period if period.is_a?(Hash)

      summary = Finance::Summary.new(from: period.first.iso8601, to: period.last.iso8601)
      result = Finance::PeriodResult.new(summary)
      sales = lambda do |data|
        {
          pedidos: data.orders_count, vendido: Inputs.pesos(data.invoiced_cents), cobrado_en_el_periodo: Inputs.pesos(data.collected_cents),
          pendiente_de_cobro_al_cierre: Inputs.pesos(data.pending_at_close_cents), cancelados_excluidos: data.canceled_count
        }
      end
      {
        periodo: period_label(period),
        ventas_mayoristas: sales.call(result.wholesale),
        ventas_minoristas: sales.call(result.retail).merge(sin_confirmar_excluidos: result.retail.unconfirmed_count),
        ventas_totales: Inputs.pesos(result.sales_cents),
        compras_de_mercaderia: Inputs.pesos(result.purchases_cents),
        gastos: Inputs.pesos(result.expenses_cents),
        resultado: Inputs.pesos(result.result_cents),
        margen_sobre_ventas: result.result_margin && "#{result.result_margin.round(1).to_s.tr('.', ',')}%",
        cobrado_total: Inputs.pesos(result.collected_cents),
        pagado_a_proveedores_y_gastos: Inputs.pesos(result.paid_cents),
        caja_neta: Inputs.pesos(result.net_cash_cents),
        criterios: "Ventas por fecha de entrega; compras y gastos por fecha de compra o devengamiento; cobros y pagos por fecha de pago (igual que el tablero de Administración).",
        enlace: Lookups.routes.admin_administration_root_path(from: period.first.iso8601, to: period.last.iso8601),
        facturacion: BILLING_NOTE
      }.compact
    end

    # Cobrado de un cliente en el período: mismo criterio que Finance::PeriodResult#wholesale
    # (pagos individuales por paid_at + cobros de cuenta corriente por paid_on), solo ese cliente.
    def collected_cents(customer, period)
      range = Time.zone.local(period.first.year, period.first.month, period.first.day).beginning_of_day..Time.zone.local(period.last.year, period.last.month, period.last.day).end_of_day
      individual = Payment.active.individual.joins(:order).where(orders: { customer_id: customer.id }, paid_at: range).sum(:amount_cents)
      account = CustomerPayment.active.where(customer: customer, paid_on: period).sum(:amount_cents)
      individual + account
    end

    def filter_by(scope, basis, period)
      return scope.where(delivery_date: period) if basis == :delivery

      scope.where(created_at: period.first.in_time_zone.beginning_of_day..period.last.in_time_zone.end_of_day)
    end

    def period_or_error(from, to)
      return { error: "Indicá desde y hasta como fechas AAAA-MM-DD." } if from.nil? || to.nil?
      return { error: "La fecha desde es posterior a hasta." } if from > to
      return { error: "El período es demasiado largo (máximo #{MAX_DAYS} días)." } if (to - from).to_i > MAX_DAYS

      from..to
    end

    def period_label(period)
      "#{period.first.strftime('%d/%m/%Y')} al #{period.last.strftime('%d/%m/%Y')}"
    end
  end
end
