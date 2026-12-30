# Confirmar o cancelar una propuesta del Asistente HANS. Es la ÚNICA forma de que una operación
# propuesta se registre, y la decide siempre un administrador (nunca el modelo de IA).
class Admin::AssistantProposalsController < ApplicationController
  include AssistantAccess

  before_action :set_proposal

  def confirm
    result = Assistant::ConfirmProposal.call(proposal_id: @proposal.id, user: current_user)
    notice = if result.ok?
      result.duplicate ? "Esta operación ya estaba registrada (se evitó duplicarla)." : "Listo: #{Assistant::ProposalPresenter.result_label(result.proposal)} registrado."
    end
    respond(notice: notice, alert: (result.errors.join(" ") unless result.ok?))
  end

  def cancel
    canceled = AssistantProposal.transaction do
      proposal = AssistantProposal.lock.find(@proposal.id)
      proposal.pending? && proposal.update!(status: "canceled", canceled_at: Time.current)
    end
    respond(notice: canceled ? "Propuesta cancelada. No se registró nada." : nil, alert: canceled ? nil : "Esta propuesta ya no estaba pendiente.")
  end

  private

  # Cada administrador opera sobre las propuestas de sus propias conversaciones.
  def set_proposal
    @proposal = AssistantProposal.joins(:conversation).where(assistant_conversations: { user_id: current_user.id }).find(params[:id])
  end

  def respond(notice:, alert:)
    redirect_to admin_assistant_conversation_path(@proposal.assistant_conversation_id, anchor: "propuesta-#{@proposal.id}"), notice: notice, alert: alert
  end
end
