require "base64"

module Assistant
  # Una respuesta del asistente a un mensaje del administrador: llama a Claude, ejecuta las
  # herramientas que pide (consultas o propuestas) y repite hasta que responde con texto, con un
  # máximo de vueltas. Corre en segundo plano (AssistantReplyJob) para no cortar por el timeout
  # de 30 s del router de Heroku; el chat consulta el estado hasta que termina.
  #
  # El historial (transcript) solo se AGREGA, nunca se reescribe: así la API puede reutilizar el
  # caché y validar el razonamiento de vueltas anteriores. Si algo falla, el historial queda como
  # estaba antes del mensaje y se muestra un error amable.
  class Turn
    def self.call(**args)
      new(**args).call
    end

    def initialize(message:)
      @message = message
      @conversation = message.conversation
      @user = message.user
    end

    def call
      transcript = Array(@conversation.transcript).deep_dup
      transcript << user_entry
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      usage = { input: 0, output: 0 }
      client = Assistant.llm_client
      context = Tools::Context.new(conversation: @conversation, user: @user, message: @message)
      final_text = nil

      (Config::MAX_TOOL_ROUNDS + 2).times do |round|
        tool_choice = round >= Config::MAX_TOOL_ROUNDS ? { type: "none" } : nil
        response = client.create(system: Prompt::SYSTEM, messages: with_images(transcript), tools: Tools.definitions, tool_choice: tool_choice)
        add_usage(usage, response["usage"])
        content = Array(response["content"])
        transcript << { "role" => "assistant", "content" => content }

        case response["stop_reason"]
        when "tool_use"
          transcript << { "role" => "user", "content" => tool_results(content, context) }
          next
        when "pause_turn"
          next
        when "refusal"
          final_text = "No puedo ayudarte con eso. Probá reformularlo o cargalo desde la pantalla correspondiente."
        when "max_tokens"
          final_text = text_of(content).presence || "La respuesta quedó cortada. ¿Me lo pedís de nuevo, más corto?"
        else
          final_text = text_of(content)
        end
        break
      end

      final_text = "No llegué a terminar la respuesta. ¿Me lo repetís con menos pasos?" if final_text.nil?
      finish(transcript, final_text.presence || "Listo.", usage, started)
    rescue Anthropic::Errors::Error, StandardError => e
      fail_turn(e)
    end

    private

    def user_entry
      content = [{ "type" => "text", "text" => context_text }]
      @message.attachments.each do |attachment|
        content << { "type" => "text", "text" => "[Foto adjunta, id=#{attachment.id}]" }
        content << { "type" => "hans_image", "attachment_id" => attachment.id }
      end
      content << { "type" => "text", "text" => @message.body.presence || "(El usuario envió solo la foto, sin texto.)" }
      { "role" => "user", "content" => content }
    end

    # Fecha y hora actuales (Argentina) y lo que pasó con las propuestas desde el último mensaje.
    def context_text
      now = Time.current
      lines = ["[Contexto del sistema] Ahora en Argentina: #{Inputs.date_label(now.to_date)} #{now.strftime('%H:%M')} (#{now.to_date.iso8601})."]
      previous = @conversation.messages.from_users.where.not(id: @message.id).maximum(:created_at)
      if previous
        @conversation.proposals.where.not(status: %w[pending superseded]).where("updated_at > ?", previous).find_each do |proposal|
          lines << "Novedad: la propuesta #{proposal.id} (#{proposal.summary['title']}) quedó #{proposal.status_label.downcase}#{" — #{ProposalPresenter.result_label(proposal)}" if proposal.confirmed?}#{" — motivo: #{proposal.error_message}" if proposal.status == 'failed'}."
        end
      end
      lines.join("\n")
    end

    def tool_results(content, context)
      content.select { |block| block["type"] == "tool_use" }.map do |block|
        text, error = Tools.call(block["name"], block["input"], context)
        { "type" => "tool_result", "tool_use_id" => block["id"], "content" => text, "is_error" => error }
      end
    end

    # Las fotos se guardan en la base (AdministrationAttachment) y se envían en base64 solo al
    # momento de la llamada; el historial guardado conserva únicamente la referencia.
    def with_images(transcript)
      ids = transcript.flat_map { |entry| Array(entry["content"]).filter_map { |block| block["attachment_id"] if block.is_a?(Hash) && block["type"] == "hans_image" } }
      images = ids.empty? ? {} : AdministrationAttachment.where(id: ids).pluck(:id, :content_type, :data).to_h { |id, type, data| [id, [type, data]] }

      transcript.map do |entry|
        content = entry["content"]
        next entry unless content.is_a?(Array)

        entry.merge("content" => content.map do |block|
          next block unless block.is_a?(Hash) && block["type"] == "hans_image"

          type, data = images[block["attachment_id"]]
          if data
            { "type" => "image", "source" => { "type" => "base64", "media_type" => type, "data" => Base64.strict_encode64(data) } }
          else
            { "type" => "text", "text" => "[La foto #{block['attachment_id']} ya no está disponible.]" }
          end
        end)
      end
    end

    def text_of(content)
      content.select { |block| block["type"] == "text" }.map { |block| block["text"].to_s }.join("\n\n").strip
    end

    def add_usage(usage, data)
      return unless data.is_a?(Hash)

      usage[:input] += data["input_tokens"].to_i + data["cache_creation_input_tokens"].to_i + data["cache_read_input_tokens"].to_i
      usage[:output] += data["output_tokens"].to_i
    end

    def finish(transcript, text, usage, started)
      duration = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
      AssistantConversation.transaction do
        AssistantMessage.create!(
          conversation: @conversation, role: "assistant", body: text.first(Config::MAX_MESSAGE_CHARS), model: Config.model,
          input_tokens: usage[:input], output_tokens: usage[:output], duration_ms: duration
        )
        @conversation.update!(
          transcript: transcript, state: "idle", last_activity_at: Time.current,
          input_tokens: @conversation.input_tokens + usage[:input], output_tokens: @conversation.output_tokens + usage[:output],
          title: @conversation.title.presence || @message.body.to_s.squish.first(80).presence || "Foto"
        )
      end
    end

    def fail_turn(error)
      Rails.logger.error("[Assistant] la respuesta falló (conversación #{@conversation.id}): #{error.class}")
      @conversation.proposals.where(source_message: @message, status: "pending").find_each do |proposal|
        proposal.update!(status: "failed", error_message: "La respuesta del asistente se interrumpió antes de terminar.")
      end
      AssistantMessage.create!(conversation: @conversation, role: "error", body: friendly_error(error))
      @conversation.update!(state: "error", last_activity_at: Time.current)
    end

    def friendly_error(error)
      case error
      when Anthropic::Errors::AuthenticationError, Anthropic::Errors::PermissionDeniedError
        "El asistente no está bien configurado (la clave de la API no es válida). Avisale a quien administra el sistema."
      when Anthropic::Errors::RateLimitError, Anthropic::Errors::OverloadedError
        "El servicio de IA está con mucha demanda. Probá de nuevo en un minuto."
      when Anthropic::Errors::APIConnectionError
        "No me pude conectar con el servicio de IA (se demoró demasiado o se cortó). Probá de nuevo."
      when Anthropic::Errors::BadRequestError
        "No pude procesar ese mensaje (quizás la foto es muy grande o no se puede leer). Probá con otra foto o con texto."
      else
        "Algo falló al responder. No se registró nada; probá de nuevo."
      end
    end
  end
end
