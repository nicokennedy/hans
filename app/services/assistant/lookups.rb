module Assistant
  # Herramientas de SOLO LECTURA del asistente. Devuelven únicamente los datos necesarios para la
  # operación (nunca emails de acceso, costos internos ni datos de otros módulos) y con límites de
  # resultados. Ninguna escribe en la base.
  module Lookups
    MAX_RESULTS = 10

    module_function

    def search_customers(query)
      text = query.to_s.squish.first(Customer::SEARCH_MAX_LENGTH)
      return { error: "Indicá un nombre para buscar el cliente." } if text.blank?

      customers = Customer.search(text).order(active: :desc, name: :asc).limit(MAX_RESULTS).to_a
      {
        consulta: text,
        resultados: customers.map do |customer|
          { cliente_id: customer.id, nombre: customer.name, activo: customer.active?, contacto: customer.contact_name.presence, enlace: routes.admin_customer_path(customer) }.compact
        end,
        nota: customers.empty? ? "No hay clientes con ese nombre. No lo inventes: pedile al usuario que lo aclare." : nil
      }.compact
    end

    # Productos mayoristas activos. Coincidencia por todas las palabras, sin tildes ni mayúsculas.
    def search_products(query, customer_id: nil)
      terms = Customer.normalize_search(query).split.uniq.first(6)
      return { error: "Indicá qué producto buscar." } if terms.empty?

      customer = customer_id.present? ? Customer.find_by(id: customer_id) : nil
      scope = Product.active.includes(:category)
      terms.each do |term|
        scope = scope.where("#{folded('products.name')} LIKE ?", "%#{Product.sanitize_sql_like(term)}%")
      end
      products = scope.order(:name).limit(15).to_a

      {
        consulta: query.to_s.squish,
        resultados: products.map do |product|
          row = { producto_id: product.id, nombre: product.name, categoria: product.category&.name, precio_unitario: Inputs.pesos(product.price_cents) }
          row[:habilitado_para_el_cliente] = product.available_to?(customer) if customer
          row
        end,
        nota: products.empty? ? "No hay productos activos con ese nombre. Probá con otra palabra o preguntale al usuario." : nil
      }.compact
    end

    # Catálogo de la tienda minorista: variantes con su precio vigente.
    def search_retail_products(query)
      terms = Customer.normalize_search(query).split.uniq.first(6)
      return { error: "Indicá qué producto buscar." } if terms.empty?

      scope = RetailProductVariant.joins(:retail_product).includes(:product, retail_product: [:product, :flavors])
      terms.each do |term|
        pattern = "%#{RetailProduct.sanitize_sql_like(term)}%"
        scope = scope.where("#{folded('retail_products.name')} LIKE :p OR #{folded('retail_product_variants.name')} LIKE :p", p: pattern)
      end
      variants = scope.where(active: true).order("retail_products.name", :position).limit(15).to_a

      {
        consulta: query.to_s.squish,
        resultados: variants.map do |variant|
          {
            variante_id: variant.id,
            nombre: variant.full_name,
            precio_unitario: variant.price_cents ? Inputs.pesos(variant.price_cents) : "sin precio cargado",
            caja_con_sabores_a_elegir: variant.customizable? || nil,
            capacidad_de_la_caja: (variant.content_units if variant.customizable?),
            sabores_disponibles: (variant.retail_product.active_flavors.map { |flavor| { sabor_id: flavor.id, nombre: flavor.name } } if variant.customizable?),
            stock: (variant.stock_quantity unless variant.stock_quantity.nil?),
            publicado_en_la_tienda: (false unless variant.retail_product.active?)
          }.compact
        end,
        nota: variants.empty? ? "No hay productos de la tienda con ese nombre." : nil
      }.compact
    end

    def customer_account(customer_id)
      customer = Customer.find_by(id: customer_id)
      return { error: "No existe ese cliente." } unless customer

      summary = CustomerAccounts::Summary.new(customer)
      pending = CustomerAccounts::Distribution.pending_orders(customer).limit(20).to_a
      {
        cliente: customer.name,
        saldo_pendiente_de_pedidos: Inputs.pesos(summary.pending_cents),
        saldo_a_favor_disponible: Inputs.pesos(summary.credit_cents),
        saldo_de_cuenta_corriente: Inputs.pesos(summary.account_balance_cents),
        explicacion: "saldo de cuenta corriente = pendiente de pedidos - saldo a favor (positivo: el cliente debe)",
        enlace_cuenta: routes.admin_customer_account_path(customer),
        pedidos_con_saldo: pending.map { |order| order_row(order) }
      }
    end

    def search_orders(kind:, customer_id: nil, number: nil, from: nil, to: nil, only_unpaid: false)
      if kind == "minorista"
        scope = RetailOrder.all
        scope = scope.where(id: number.to_s.delete("^0-9").to_i) if number.present?
        scope = scope.where("retail_orders.total_cents > retail_orders.amount_paid_cents").not_canceled if only_unpaid
      else
        scope = Order.includes(:customer)
        scope = scope.where(customer_id: customer_id) if customer_id
        scope = scope.where("orders.number ILIKE ?", "%#{Order.sanitize_sql_like(number.to_s.strip)}%") if number.present?
        scope = scope.not_canceled.where("orders.total_cents > orders.amount_paid_cents") if only_unpaid
      end
      scope = scope.where(delivery_date: from..) if from
      scope = scope.where(delivery_date: ..to) if to
      orders = scope.order(delivery_date: :desc, id: :desc).limit(20).to_a

      { resultados: orders.map { |order| order.is_a?(RetailOrder) ? retail_order_row(order) : order_row(order, with_customer: true) } }
    end

    def expense_categories
      { categorias: ExpenseCategory.active.ordered.map { |category| { categoria_id: category.id, nombre: category.name } } }
    end

    def search_suppliers(query)
      suppliers = Supplier.active.search(query.to_s.squish.first(100)).ordered.limit(MAX_RESULTS).to_a
      {
        resultados: suppliers.map { |supplier| { proveedor_id: supplier.id, nombre: supplier.name } },
        nota: suppliers.empty? ? "No hay proveedores activos con ese nombre. Se puede registrar el gasto sin proveedor; una compra de mercadería sí lo necesita." : nil
      }.compact
    end

    # Información para el administrador: él puede cargar pedidos en cualquier fecha.
    def delivery_date_info(date)
      return { error: "La fecha tiene que tener el formato AAAA-MM-DD." } unless date

      reason = DeliveryDateValidator.reason(date)
      { fecha: Inputs.date_label(date), disponible_para_clientes: reason.nil?, motivo: reason }.compact
    end

    def order_row(order, with_customer: false)
      row = {
        numero: order.number, fecha_entrega: order.delivery_date&.iso8601, estado: order.status_label,
        total: Inputs.pesos(order.total_cents), pagado: Inputs.pesos(order.amount_paid_cents),
        saldo: Inputs.pesos(order.balance_due_cents), estado_de_pago: order.payment_status_label
      }
      row[:cliente] = order.customer&.name if with_customer
      row[:enlace] = routes.admin_order_path(order)
      row
    end

    def delivery_zones
      zones = RetailDeliveryZone.active.ordered.to_a
      {
        zonas: zones.map { |zone| { zona_envio_id: zone.id, nombre: zone.name, cobertura: zone.coverage.presence, precio: zone.price_cents ? Inputs.pesos(zone.price_cents) : "a convenir" }.compact },
        nota: zones.empty? ? "No hay zonas de envío cargadas: usá costo_envio con el importe que diga el usuario." : nil
      }.compact
    end

    def routes
      Rails.application.routes.url_helpers
    end

    def retail_order_row(order)
      {
        numero: order.number, comprador: order.buyer_name, fecha_entrega: order.delivery_date&.iso8601, estado: order.status_label,
        total: Inputs.pesos(order.total_cents), pagado: Inputs.pesos(order.amount_paid_cents), saldo: Inputs.pesos(order.balance_cents),
        pedido_minorista_id: order.id, enlace: routes.admin_retail_order_path(order)
      }
    end

    def folded(column)
      accented = Customer::ACCENTED
      plain = Customer::UNACCENTED
      "lower(translate(COALESCE(#{column}, ''), '#{accented}', '#{plain}'))"
    end
  end
end
