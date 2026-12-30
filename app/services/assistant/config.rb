module Assistant
  # Configuración del Asistente HANS, toda por variables de entorno (sin tocar código):
  #
  #   HANS_ASSISTANT_ENABLED=true     feature flag: sin esto el asistente no aparece ni responde.
  #   ANTHROPIC_API_KEY=...           clave de la API de Anthropic (nunca se muestra ni se loguea).
  #   HANS_ASSISTANT_MODEL            modelo de Claude (por defecto claude-opus-5-5).
  #   HANS_ASSISTANT_EFFORT           low | medium | high (por defecto medium).
  #   HANS_ASSISTANT_HOURLY_LIMIT     mensajes por administrador por hora (por defecto 40).
  #   HANS_ASSISTANT_DAILY_LIMIT      mensajes por administrador por día (por defecto 200).
  #   HANS_ASSISTANT_TIMEOUT          segundos de espera de cada llamada a la API (por defecto 90).
  module Config
    DEFAULT_MODEL = "claude-opus-5-5".freeze
    EFFORTS = %w[low medium high].freeze

    MAX_MESSAGE_CHARS = 4_000
    MAX_IMAGES_PER_MESSAGE = 4
    MAX_IMAGE_BYTES = AdministrationAttachment::MAX_BYTES # 3 MB, igual que los comprobantes
    IMAGE_TYPES = %w[image/jpeg image/png image/webp].freeze
    MAX_TOOL_ROUNDS = 8 # vueltas de herramientas por respuesta, para acotar consumo
    MAX_TOKENS = 16_000
    MAX_TRANSCRIPT_MESSAGES = 80 # pasado esto se pide empezar una conversación nueva
    MAX_IMAGES_PER_CONVERSATION = 12 # todas las fotos de la charla viajan en cada llamada: se acota el costo

    # Modelos que aceptan la reintentada automática en otro modelo cuando el principal rechaza
    # (parámetro `fallbacks` de la API).
    FALLBACK_MODELS = %w[claude-fable-5-2 claude-fable-5-1 claude-opus-5-5 claude-opus-5 claude-sonnet-5-5].freeze

    module_function

    def enabled?
      ENV["HANS_ASSISTANT_ENABLED"].to_s.strip.downcase == "true" && api_key_present?
    end

    def api_key_present?
      ENV["ANTHROPIC_API_KEY"].to_s.strip.present?
    end

    def model
      ENV["HANS_ASSISTANT_MODEL"].to_s.strip.presence || DEFAULT_MODEL
    end

    def effort
      value = ENV["HANS_ASSISTANT_EFFORT"].to_s.strip.downcase
      EFFORTS.include?(value) ? value : "medium"
    end

    def hourly_limit
      positive_int("HANS_ASSISTANT_HOURLY_LIMIT", 40)
    end

    def daily_limit
      positive_int("HANS_ASSISTANT_DAILY_LIMIT", 200)
    end

    def request_timeout
      positive_int("HANS_ASSISTANT_TIMEOUT", 90)
    end

    # Tiempo máximo de una respuesta completa (varias llamadas con herramientas).
    def turn_timeout
      (request_timeout * 3).seconds
    end

    def fallbacks?
      FALLBACK_MODELS.include?(model)
    end

    def positive_int(name, default)
      value = ENV[name].to_s.strip
      value.match?(/\A\d{1,6}\z/) && value.to_i.positive? ? value.to_i : default
    end
  end
end
