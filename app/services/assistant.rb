# Asistente HANS: chat con Claude para cargar pedidos, gastos, compras y cobros con confirmación
# humana obligatoria. Ver docs/ASISTENTE_HANS.md.
module Assistant
  # Cliente de la API. En los tests se reemplaza por un doble con respuestas simuladas.
  mattr_accessor :llm_client_factory, default: -> { LlmClient.new }

  def self.llm_client
    llm_client_factory.call
  end
end
