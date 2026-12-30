# Datos y dobles de los tests del Asistente HANS. Nunca se llama a la API real de Anthropic:
# FakeLlm devuelve respuestas simuladas (mismo formato JSON que la API) y guarda los pedidos.
module AssistantHelpers
  FILES = Rails.root.join("test/fixtures/files/retail_catalog")

  class FakeLlm
    attr_reader :requests

    # responses: lista de Hash (respuesta de la API) o de Proc (recibe el pedido y devuelve la respuesta)
    # o de excepciones a lanzar.
    def initialize(responses)
      @responses = responses.dup
      @requests = []
    end

    def create(**params)
      @requests << params.deep_dup
      response = @responses.shift || raise("FakeLlm: no quedan respuestas simuladas")
      raise response if response.is_a?(Exception)

      response.respond_to?(:call) ? response.call(params) : response
    end
  end

  def setup_assistant
    n = rand(1_000_000)
    @admin = User.create!(email: "assistant-admin-#{n}@example.com", password: "password123", role: "admin")
    @category = Category.create!(name: "Alfajores #{n}", position: 1, active: true)
    @alfajor = Product.create!(name: "Alfajor de almendras #{n}", category: @category, price_cents: 120_000, cost_cents: 40_000, active: true, position: 1)
    @kersen_alem = Customer.create!(name: "Kersen Alem #{n}", active: true)
    @kersen_brown = Customer.create!(name: "Kersen Brown #{n}", active: true)
    @expense_category = ExpenseCategory.create!(name: "Combustible #{n}")
    @supplier = Supplier.create!(name: "Molino Sur #{n}")
    @conversation = AssistantConversation.create!(user: @admin)
    @message = AssistantMessage.create!(conversation: @conversation, user: @admin, role: "user", body: "mensaje de prueba")
  end

  def context(message: @message)
    Assistant::Tools::Context.new(conversation: @conversation, user: @admin, message: message)
  end

  def propose(kind, input, message: @message)
    Assistant::Proposals.build(kind, input, context(message: message))
  end

  def enable_assistant(&block)
    previous = ENV.to_h.slice("HANS_ASSISTANT_ENABLED", "ANTHROPIC_API_KEY")
    ENV["HANS_ASSISTANT_ENABLED"] = "true"
    ENV["ANTHROPIC_API_KEY"] = "test-key-no-real"
    block.call
  ensure
    %w[HANS_ASSISTANT_ENABLED ANTHROPIC_API_KEY].each { |key| previous.key?(key) ? ENV[key] = previous[key] : ENV.delete(key) }
  end

  def with_fake_llm(responses)
    fake = FakeLlm.new(responses)
    original = Assistant.llm_client_factory
    Assistant.llm_client_factory = -> { fake }
    yield fake
  ensure
    Assistant.llm_client_factory = original
  end

  # Respuestas simuladas con el formato de la API de Anthropic.
  def tool_use_response(name, input, id: "toolu_#{SecureRandom.hex(6)}", text: nil)
    content = []
    content << { "type" => "text", "text" => text } if text
    content << { "type" => "tool_use", "id" => id, "name" => name, "input" => input.deep_stringify_keys }
    { "content" => content, "stop_reason" => "tool_use", "usage" => { "input_tokens" => 1000, "output_tokens" => 80 } }
  end

  def text_response(text, stop_reason: "end_turn")
    { "content" => [{ "type" => "text", "text" => text }], "stop_reason" => stop_reason, "usage" => { "input_tokens" => 1200, "output_tokens" => 40 } }
  end

  def image_upload(name = "pixel.jpg")
    Rack::Test::UploadedFile.new(FILES.join(name), Marcel::MimeType.for(name: name))
  end

  def user_message_with_photo(body)
    message = AssistantMessage.create!(conversation: @conversation, user: @admin, role: "user", body: body)
    AdministrationAttachment.build_from_upload(message, image_upload, user: @admin).save!
    message
  end

  # Un día hábil de entrega dentro de unos días (nunca domingo).
  def next_delivery_date
    date = Date.current + 3
    date += 1 while date.sunday?
    date
  end

  def make_order(customer, quantity, delivery_date: Date.current - 5)
    order = Order.new(customer: customer, delivery_date: delivery_date, created_by_admin: true)
    order.order_items.build(product: @alfajor, quantity: quantity)
    order.save!
    order.reload
  end

  # Caja Mix como la del caso real: Caja x 14 ($14.000) y Caja x 8 ($8.000), con sabores.
  def create_mix(published: true)
    category = RetailCategory.create!(name: "Cajitas #{rand(1_000_000)}", active: true)
    RetailProduct.create!(
      name: "Mix de alfajores #{rand(1_000_000)}", retail_category: category, active: published, customizable_content: true,
      variants_attributes: [
        { name: "Caja x 14", position: 1, price: "14.000", content_units: 14 },
        { name: "Caja x 8", position: 2, price: "8.000", content_units: 8 }
      ],
      flavors_attributes: [{ name: "Almendras con dulce de leche", position: 1 }, { name: "Pistacho", position: 2 }, { name: "Maicena", position: 3 }]
    ).reload
  end

  def mix_variant(mix, units)
    mix.variants.find { |variant| variant.content_units == units }
  end

  def mix_flavor(mix, name)
    mix.flavors.find { |flavor| flavor.name.start_with?(name) }
  end

  # Huella de lo que una propuesta pendiente NO debe tocar.
  def business_snapshot
    [Order.count, OrderItem.count, RetailOrder.count, Expense.count, Purchase.count, Obligation.count, OutgoingPayment.count,
     CustomerPayment.count, Payment.count, StockMovement.count]
  end
end
