# Respuesta del Asistente HANS en segundo plano (la llamada a Claude puede tardar más que el
# timeout de 30 s del router de Heroku). El chat consulta el estado de la conversación.
class AssistantReplyJob < ApplicationJob
  queue_as :default
  discard_on ActiveRecord::RecordNotFound

  def perform(message_id)
    message = AssistantMessage.find(message_id)
    Assistant::Turn.call(message: message)
  end
end
