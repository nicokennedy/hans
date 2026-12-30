# Operación que propone el Asistente HANS y que todavía NO se registró. Mientras está "pending" no
# afecta ventas, gastos, stock, saldos ni reportes: es solo un registro de lo que se interpretó.
# Se ejecuta únicamente cuando un administrador la confirma (Assistant::ConfirmProposal), que usa
# los mismos servicios que la carga manual y guarda el registro creado (result_type / result_id).
#
# Historial: cada corrección crea una propuesta nueva con previous_proposal apuntando a la anterior
# (que queda "superseded"), así se conserva qué se propuso, qué se corrigió y qué se confirmó.
class AssistantProposal < ApplicationRecord
  KINDS = %w[wholesale_order retail_order expense purchase customer_payment retail_payment supplier_payment].freeze
  STATUSES = %w[pending confirmed canceled superseded failed].freeze

  KIND_LABELS = {
    "wholesale_order" => "Pedido mayorista",
    "retail_order" => "Pedido minorista",
    "expense" => "Gasto",
    "purchase" => "Compra de mercadería",
    "customer_payment" => "Cobro de cliente",
    "retail_payment" => "Cobro de pedido minorista",
    "supplier_payment" => "Pago a proveedor"
  }.freeze

  STATUS_LABELS = {
    "pending" => "Pendiente de confirmación",
    "confirmed" => "Registrada",
    "canceled" => "Cancelada",
    "superseded" => "Reemplazada por una corrección",
    "failed" => "No se pudo registrar"
  }.freeze

  belongs_to :conversation, class_name: "AssistantConversation", foreign_key: :assistant_conversation_id, inverse_of: :proposals
  belongs_to :user
  belongs_to :source_message, class_name: "AssistantMessage", optional: true
  belongs_to :previous_proposal, class_name: "AssistantProposal", optional: true
  belongs_to :confirmed_by, class_name: "User", optional: true

  validates :kind, inclusion: { in: KINDS }
  validates :status, inclusion: { in: STATUSES }
  validates :idempotency_key, presence: true, uniqueness: true

  before_validation { self.idempotency_key ||= SecureRandom.uuid }

  scope :pending, -> { where(status: "pending") }
  scope :recent_first, -> { order(created_at: :desc, id: :desc) }

  def pending?
    status == "pending"
  end

  def confirmed?
    status == "confirmed"
  end

  def kind_label
    KIND_LABELS[kind] || kind
  end

  def status_label
    STATUS_LABELS[status] || status
  end

  def summary_lines
    Array(summary["lines"])
  end

  def summary_warnings
    Array(summary["warnings"])
  end

  # Cadena de correcciones, de la primera propuesta a esta.
  def correction_chain
    chain = [self]
    chain.unshift(chain.first.previous_proposal) while chain.first.previous_proposal && chain.size < 50
    chain
  end
end
