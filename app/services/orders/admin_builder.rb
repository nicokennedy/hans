module Orders
  # Arma un pedido mayorista cargado por un administrador, con sus ítems, SIN guardarlo.
  # Es la lógica de alta de Admin::OrdersController#create, extraída para que la carga manual y el
  # Asistente HANS usen exactamente las mismas reglas (precio de lista por defecto, excepción
  # explícita para productos no habilitados, created_by_admin). Las validaciones del pedido
  # (Order / OrderItem) siguen corriendo al guardar.
  #
  # attributes: customer_id, delivery_date, status, payment_method_selected, customer_comment.
  # items: [{ product_id:, quantity:, unit_price_amount: (opcional, pesos enteros) }]
  # allow_restricted_exception: true solo si el administrador marcó la excepción a propósito.
  class AdminBuilder
    def self.call(**args)
      new(**args).call
    end

    def initialize(attributes:, items:, user:, allow_restricted_exception: false)
      @attributes = attributes.to_h.symbolize_keys.slice(:customer_id, :delivery_date, :status, :payment_method_selected, :customer_comment)
      @items = Array(items)
      @user = user
      @allow_restricted_exception = allow_restricted_exception
    end

    def call
      order = Order.new(@attributes.merge(created_by_admin: true))

      @items.each do |raw|
        item_params = raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw.to_h
        item_params = item_params.with_indifferent_access
        next if item_params[:product_id].blank? && item_params[:unit_price_amount].blank?

        if item_params[:product_id].blank?
          order.errors.add(:base, "Hay una fila con precio cargado pero sin producto seleccionado.")
          next
        end

        product = Product.find_by(id: item_params[:product_id])

        if product.nil?
          order.errors.add(:base, "Uno de los productos seleccionados ya no existe.")
          next
        end

        item = order.order_items.build(product: product, quantity: item_params[:quantity])
        item.unit_price_amount = item_params[:unit_price_amount] if item_params[:unit_price_amount].present?
        grant_restriction_exception(item)
      end

      order.errors.add(:base, "El pedido debe tener al menos un producto.") if order.order_items.empty?
      order
    end

    private

    # Excepción administrativa EXPLÍCITA para cargar un producto no habilitado para el cliente:
    # solo se registra en los ítems que realmente la necesitan, con quién y cuándo.
    def grant_restriction_exception(item)
      return unless @allow_restricted_exception && item.adds_unauthorized_product?

      item.restriction_override_by = @user
      item.restriction_override_at = Time.current
    end
  end
end
