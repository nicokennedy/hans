# Mensaje visible del Asistente HANS (lo que escribió el administrador o lo que respondió Claude).
# Las fotos que adjunta el administrador se guardan como AdministrationAttachment (mismo mecanismo
# que los comprobantes de Administración: en la base, nunca en el disco efímero de Heroku).
class AssistantMessage < ApplicationRecord
  include HasAdministrationAttachments

  ROLES = %w[user assistant error].freeze
  INPUT_KINDS = %w[text audio].freeze # audio: preparado para una transcripción futura, no implementado

  belongs_to :conversation, class_name: "AssistantConversation", foreign_key: :assistant_conversation_id, inverse_of: :messages, touch: true
  belongs_to :user, optional: true

  validates :role, inclusion: { in: ROLES }
  validates :input_kind, inclusion: { in: INPUT_KINDS }
  validates :body, length: { maximum: Assistant::Config::MAX_MESSAGE_CHARS }

  scope :from_users, -> { where(role: "user") }

  def user?
    role == "user"
  end

  def assistant?
    role == "assistant"
  end

  def error?
    role == "error"
  end
end
