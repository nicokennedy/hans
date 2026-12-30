# Asistente HANS: una conversación de un administrador con Claude (ver app/services/assistant/).
# `transcript` es el historial en el formato de la API de Anthropic; las imágenes quedan como
# { "type" => "hans_image", "attachment_id" => N } y se convierten a base64 solo al enviar.
class AssistantConversation < ApplicationRecord
  STATES = %w[idle thinking error].freeze

  belongs_to :user
  has_many :messages, -> { order(:created_at, :id) }, class_name: "AssistantMessage", dependent: :destroy
  has_many :proposals, -> { order(:created_at, :id) }, class_name: "AssistantProposal", dependent: :destroy

  validates :state, inclusion: { in: STATES }

  scope :recent_first, -> { order(updated_at: :desc, id: :desc) }

  def thinking?
    state == "thinking"
  end

  # Una respuesta que quedó colgada (el proceso se reinició a mitad de camino) no bloquea la
  # conversación para siempre: pasado el timeout se puede volver a escribir.
  def busy?
    thinking? && updated_at > Assistant::Config.turn_timeout.ago
  end

  def pending_proposal
    proposals.where(status: "pending").order(:id).last
  end

  def display_title
    title.presence || "Conversación del #{I18n.l(created_at.in_time_zone.to_date, format: '%d/%m')}"
  end
end
