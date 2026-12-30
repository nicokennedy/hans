require "test_helper"
require_relative "../../support/assistant_helpers"

# Pantallas del Asistente HANS: acceso, envío de mensajes y fotos, límites, confirmar/cancelar.
class Admin::AssistantTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include ActiveJob::TestHelper
  include AssistantHelpers

  setup do
    setup_assistant
    sign_in @admin
  end

  test "con el asistente desactivado no hay menú ni pantallas (el resto sigue igual)" do
    ENV.delete("HANS_ASSISTANT_ENABLED")
    get admin_root_path
    assert_select "a[href=?]", admin_assistant_path, count: 0

    get admin_assistant_path
    assert_redirected_to admin_root_path
    post admin_assistant_conversation_messages_path(@conversation), params: { body: "hola" }, as: :json
    assert_response :not_found
  end

  test "solo administradores: production, clientes y visitantes no entran" do
    enable_assistant do
      cook = User.create!(email: "assistant-cook-#{rand(1_000_000)}@example.com", password: "password123", role: "production")
      proposal = propose("expense", { categoria_id: @expense_category.id, importe: 1000, fecha: Date.current.iso8601, estado_pago: "pendiente" }).proposal
      sign_out :user
      sign_in cook

      get admin_assistant_path
      assert_response :redirect
      post admin_confirm_assistant_proposal_path(proposal)
      assert_response :redirect
      assert proposal.reload.pending?

      sign_out :user
      get admin_assistant_path
      assert_redirected_to new_user_session_path
    end
  end

  test "con el asistente activo: menú, chat con accesos rápidos y cámara" do
    enable_assistant do
      get admin_root_path
      assert_select "a[href=?]", admin_assistant_path, text: "Asistente HANS"

      get admin_assistant_conversation_path(@conversation)
      assert_response :success
      %w[Nuevo\ pedido Registrar\ gasto Registrar\ cobro Consultar\ saldo].each { |label| assert_select "button.assistant-chip", text: /#{label}/ }
      assert_select "input[type=file][capture=environment][accept='image/*']"
      assert_select "input[type=file][multiple]"
    end
  end

  test "enviar texto y foto: guarda el mensaje, la foto y encola la respuesta" do
    enable_assistant do
      assert_enqueued_with(job: AssistantReplyJob) do
        post admin_assistant_conversation_messages_path(@conversation), params: { body: "Cargame este ticket", images: [image_upload] }
      end
      assert_response :success
      body = JSON.parse(response.body)
      assert body["ok"]
      assert_equal "thinking", body["state"]
      message = @conversation.messages.order(:id).last
      assert_equal "Cargame este ticket", message.body
      assert_equal 1, message.attachments.size
    end
  end

  test "la respuesta en segundo plano aparece al consultar el estado" do
    enable_assistant do
      with_fake_llm([text_response("¡Hola! ¿Qué necesitás?")]) do
        perform_enqueued_jobs do
          post admin_assistant_conversation_messages_path(@conversation), params: { body: "hola" }
        end
      end
      get admin_assistant_conversation_status_path(@conversation)
      payload = JSON.parse(response.body)
      assert_equal "idle", payload["state"]
      assert_includes payload["html"], "¿Qué necesitás?"
    end
  end

  test "fotos inválidas: tipo, cantidad y tamaño" do
    enable_assistant do
      post admin_assistant_conversation_messages_path(@conversation), params: { body: "x", images: [image_upload("not_an_image.jpg")] }
      assert_response :unprocessable_entity
      assert_match(/JPG, PNG o WEBP/, JSON.parse(response.body)["error"])

      post admin_assistant_conversation_messages_path(@conversation), params: { body: "x", images: [image_upload("document.pdf")] }
      assert_response :unprocessable_entity

      post admin_assistant_conversation_messages_path(@conversation), params: { images: Array.new(5) { image_upload } }
      assert_response :unprocessable_entity
      assert_match(/hasta 4 fotos/, JSON.parse(response.body)["error"])

      big = Tempfile.new(["grande", ".jpg"])
      big.binmode
      big.write("\xFF\xD8\xFF\xE0".b + ("\0".b * (3.megabytes + 1)))
      big.rewind
      post admin_assistant_conversation_messages_path(@conversation), params: { images: [Rack::Test::UploadedFile.new(big.path, "image/jpeg")] }
      assert_response :unprocessable_entity
      assert_match(/3 MB/, JSON.parse(response.body)["error"])

      post admin_assistant_conversation_messages_path(@conversation), params: { body: "" }
      assert_response :unprocessable_entity
    end
  end

  test "mientras responde no acepta otro mensaje (evita duplicados)" do
    enable_assistant do
      @conversation.update!(state: "thinking")
      post admin_assistant_conversation_messages_path(@conversation), params: { body: "otra vez" }
      assert_response :conflict
    end
  end

  test "límite de mensajes por hora" do
    enable_assistant do
      ENV["HANS_ASSISTANT_HOURLY_LIMIT"] = "2"
      AssistantMessage.create!(conversation: @conversation, user: @admin, role: "user", body: "uno")
      post admin_assistant_conversation_messages_path(@conversation), params: { body: "tres" }
      assert_response :unprocessable_entity
      assert_match(/límite/, JSON.parse(response.body)["error"])
    ensure
      ENV.delete("HANS_ASSISTANT_HOURLY_LIMIT")
    end
  end

  test "no se puede ver ni escribir en la conversación de otro administrador" do
    enable_assistant do
      other = User.create!(email: "assistant-other-#{rand(1_000_000)}@example.com", password: "password123", role: "admin")
      sign_out :user
      sign_in other
      get admin_assistant_conversation_path(@conversation)
      assert_response :not_found
    end
  end

  test "confirmar desde la tarjeta: registra una sola vez aunque se envíe dos veces" do
    enable_assistant do
      proposal = propose("customer_payment", { cliente_id: @kersen_brown.id, importe: 1000, fecha: Date.current.iso8601, medio_de_pago: "efectivo" }).proposal
      get admin_assistant_conversation_path(@conversation)
      assert_select "#propuesta-#{proposal.id} button", text: "Confirmar"

      assert_difference -> { CustomerPayment.count }, 1 do
        2.times { post admin_confirm_assistant_proposal_path(proposal) }
      end
      follow_redirect!
      assert_match(/ya estaba registrada/, flash[:notice])
      assert_select "#propuesta-#{proposal.id} .assistant-proposal-result", text: /Registrado/
    end
  end

  test "cancelar una propuesta no registra nada" do
    enable_assistant do
      proposal = propose("expense", { categoria_id: @expense_category.id, importe: 1000, fecha: Date.current.iso8601, estado_pago: "pendiente" }).proposal
      before = business_snapshot
      post admin_cancel_assistant_proposal_path(proposal)
      assert_equal "canceled", proposal.reload.status
      assert_equal before, business_snapshot
      post admin_confirm_assistant_proposal_path(proposal)
      assert_equal "canceled", proposal.reload.status
    end
  end

  test "historial: muestra usuario, mensaje original, estado y resultado" do
    enable_assistant do
      proposal = propose("customer_payment", { cliente_id: @kersen_brown.id, importe: 1000, fecha: Date.current.iso8601, medio_de_pago: "efectivo" }).proposal
      Assistant::ConfirmProposal.call(proposal_id: proposal.id, user: @admin)
      get admin_assistant_history_path
      assert_response :success
      assert_includes response.body, "mensaje de prueba"
      assert_includes response.body, "Confirmada por"
      assert_select "a[href=?]", admin_customer_account_path(@kersen_brown)
    end
  end

  test "las respuestas se ven con formato (tablas, negritas, enlaces) y sin HTML ajeno" do
    enable_assistant do
      AssistantMessage.create!(conversation: @conversation, role: "assistant",
                               body: "**Saldo: $240.000**\n\n| Pedido | Saldo |\n|---|---:|\n| [26/12](/admin/orders/1) | $240.000 |\n\n<script>alert(1)</script>")
      get admin_assistant_conversation_path(@conversation)
      assert_select ".assistant-markdown strong", text: "Saldo: $240.000"
      assert_select ".assistant-markdown table.assistant-table td.num", text: "$240.000"
      assert_select ".assistant-markdown a[href='/admin/orders/1']"
      assert_select ".assistant-markdown script", count: 0
    end
  end

  test "encabezado compacto, accesos rápidos con íconos y la aclaración de confirmación" do
    enable_assistant do
      get admin_assistant_conversation_path(@conversation)
      assert_select ".assistant-chip svg", 4
      assert_select ".assistant-head-btn", minimum: 2
      assert_select ".assistant-footnote", text: /Nada se registra hasta que tocás Confirmar/
      assert_no_match(/[\u{1F300}-\u{1FAFF}]/, css_select(".assistant-page").to_s, "sin emojis")
    end
  end
end
