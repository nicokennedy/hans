require "test_helper"
require_relative "../../support/assistant_helpers"

# Ciclo de una respuesta: Claude simulado (FakeLlm), herramientas reales, errores y límites.
class Assistant::TurnTest < ActiveSupport::TestCase
  include AssistantHelpers

  setup do
    setup_assistant
    @conversation.update!(state: "thinking")
  end

  def run_turn(message = @message)
    Assistant::Turn.call(message: message)
    @conversation.reload
  end

  test "busca el cliente, arma la propuesta y responde; nada se registra" do
    before = business_snapshot
    responses = [
      tool_use_response("buscar_clientes", { consulta: "kersen alem" }),
      lambda do |params|
        found = JSON.parse(params[:messages].last["content"].first["content"])
        customer_id = found["resultados"].first["cliente_id"]
        tool_use_response("proponer_pedido_mayorista", { cliente_id: customer_id, fecha_entrega: next_delivery_date.iso8601, items: [{ producto_id: @alfajor.id, cantidad: 20 }] })
      end,
      text_response("Te dejé la propuesta: 20 alfajores para Kersen Alem. ¿Confirmás?")
    ]

    with_fake_llm(responses) do |fake|
      run_turn
      assert_equal 3, fake.requests.size
      first = fake.requests.first
      assert_equal Assistant::Prompt::SYSTEM, first[:system]
      assert_includes first[:messages].last["content"].first["text"], "Ahora en Argentina"
    end

    assert_equal "idle", @conversation.state
    proposal = @conversation.proposals.sole
    assert proposal.pending?
    assert_equal @kersen_alem.id, proposal.payload["customer_id"]
    assert_equal "¿Confirmás?", @conversation.messages.where(role: "assistant").last.body.split(". ").last
    assert_equal before, business_snapshot
    assert @conversation.input_tokens.positive?
    assert_equal 6, @conversation.transcript.size, "usuario, 3 respuestas y 2 resultados de herramientas"
  end

  test "datos inválidos: el error vuelve a Claude como tool_result con is_error y no se guarda propuesta" do
    responses = [
      tool_use_response("proponer_gasto", { categoria_id: 999_999_999, importe: 1000, fecha: Date.current.iso8601, estado_pago: "pendiente" }),
      lambda do |params|
        result = params[:messages].last["content"].first
        assert result["is_error"]
        assert_match(/categoría/, result["content"])
        text_response("No encontré esa categoría. ¿En cuál lo cargo?")
      end
    ]
    with_fake_llm(responses) { run_turn }

    assert_equal 0, AssistantProposal.count
    assert_match(/categoría/, @conversation.messages.where(role: "assistant").last.body)
  end

  test "las fotos se guardan como referencia y viajan en base64 solo al llamar" do
    message = user_message_with_photo("cargame este ticket")
    with_fake_llm([text_response("¿De qué categoría es el gasto?")]) do |fake|
      run_turn(message)
      blocks = fake.requests.first[:messages].last["content"]
      image = blocks.find { |b| b["type"] == "image" }
      assert_equal "base64", image["source"]["type"]
      assert_equal "image/jpeg", image["source"]["media_type"]
    end
    stored = @conversation.transcript.first["content"]
    assert stored.any? { |b| b["type"] == "hans_image" }
    assert stored.none? { |b| b["type"] == "image" }, "el historial guardado no duplica la foto"
  end

  test "error de la API: mensaje amable, historial intacto y propuestas del turno anuladas" do
    transcript_before = @conversation.transcript
    responses = [
      tool_use_response("proponer_gasto", { categoria_id: @expense_category.id, importe: 1000, fecha: Date.current.iso8601, estado_pago: "pendiente" }),
      Anthropic::Errors::APIConnectionError.new(url: URI("https://api.anthropic.com/v1/messages"), request: nil)
    ]
    with_fake_llm(responses) { run_turn }

    assert_equal "error", @conversation.state
    assert_equal transcript_before, @conversation.transcript
    assert_match(/No me pude conectar/, @conversation.messages.where(role: "error").last.body)
    assert_equal ["failed"], AssistantProposal.pluck(:status)
  end

  test "rechazo del modelo (refusal): respuesta amable sin registrar nada" do
    with_fake_llm([text_response("", stop_reason: "refusal")]) { run_turn }
    assert_match(/No puedo ayudarte/, @conversation.messages.where(role: "assistant").last.body)
  end

  test "límite de vueltas de herramientas: la última llamada se hace sin herramientas" do
    loops = Array.new(Assistant::Config::MAX_TOOL_ROUNDS) { tool_use_response("listar_categorias_gasto", {}) }
    with_fake_llm(loops + [text_response("Necesito que me aclares qué querés hacer.")]) do |fake|
      run_turn
      assert_equal({ type: "none" }, fake.requests.last[:tool_choice])
      assert_nil fake.requests.first[:tool_choice]
    end
    assert_equal "idle", @conversation.state
  end

  test "las novedades de propuestas confirmadas o canceladas llegan como contexto en el mensaje siguiente" do
    proposal = propose("expense", { categoria_id: @expense_category.id, importe: 1000, fecha: Date.current.iso8601, estado_pago: "pendiente" }).proposal
    travel 1.minute do
      proposal.update!(status: "canceled", canceled_at: Time.current)
      next_message = AssistantMessage.create!(conversation: @conversation, user: @admin, role: "user", body: "otra cosa")
      with_fake_llm([text_response("Dale.")]) do |fake|
        run_turn(next_message)
        context = fake.requests.first[:messages].last["content"].first["text"]
        assert_match(/propuesta #{proposal.id}.*cancelada/, context)
      end
    end
  end

  test "las herramientas no permiten SQL ni operaciones fuera de la lista" do
    text, error = Assistant::Tools.call("ejecutar_sql", { "sql" => "DELETE FROM orders" }, context)
    assert error
    assert_match(/desconocida/, text)
    names = Assistant::Tools.definitions.map { |t| t[:name] }
    assert names.none? { |n| n =~ /borrar|eliminar|editar|sql/ }
  end
end
