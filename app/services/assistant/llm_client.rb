require "anthropic"

module Assistant
  # Única puerta hacia la API de Anthropic. Recibe los parámetros del pedido y devuelve la respuesta
  # como Hash JSON (claves string), el mismo formato que se guarda en el historial. En los tests se
  # reemplaza por un doble (Assistant.llm_client = ...), así nunca se llama a la API real.
  #
  # La clave sale de ANTHROPIC_API_KEY (el SDK la lee del entorno); nunca se loguea ni se muestra.
  class LlmClient
    FALLBACK_BETA = "server-side-fallback-2026-07-01".freeze

    def initialize
      @client = Anthropic::Client.new(timeout: Config.request_timeout, max_retries: 2)
    end

    def create(system:, messages:, tools:, tool_choice: nil)
      params = {
        model: Config.model,
        max_tokens: Config::MAX_TOKENS,
        system_: system,
        messages: deep_symbolize(messages),
        tools: tools,
        output_config: { effort: Config.effort },
        # Prompt caching automático: el sistema, las herramientas y el historial se reutilizan
        # entre llamadas de la misma conversación (más barato y más rápido).
        cache_control: { type: "ephemeral" }
      }
      params[:tool_choice] = tool_choice if tool_choice

      # Siempre por el endpoint beta, así el historial tiene el mismo formato aunque se cambie de
      # modelo. Con los modelos que lo admiten, si el principal rechaza la respuesta la API
      # reintenta sola en otro modelo (fallbacks).
      if Config.fallbacks?
        params[:fallbacks] = :default
        params[:betas] = [FALLBACK_BETA]
      end
      JSON.parse(@client.beta.messages.create(**params).to_json)
    end

    private

    def deep_symbolize(value)
      case value
      when Array then value.map { |item| deep_symbolize(item) }
      when Hash then value.each_with_object({}) { |(key, item), hash| hash[key.to_sym] = deep_symbolize(item) }
      else value
      end
    end
  end
end
