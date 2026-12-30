# Asistente HANS: chat del administrador con Claude. Este controlador solo recibe mensajes y fotos,
# controla límites y encola la respuesta (AssistantReplyJob); la interpretación vive en
# Assistant::Turn y nada se registra sin confirmar una propuesta (Admin::AssistantProposalsController).
class Admin::AssistantController < ApplicationController
  include AssistantAccess

  before_action :set_conversation, only: [:show, :status, :message]

  HISTORY_PER_PAGE = 50

  def index
    conversation = current_user_conversations.recent_first.first
    return redirect_to admin_assistant_conversation_path(conversation) if conversation

    @conversation = nil
    @conversations = []
    render :show
  end

  def create
    conversation = AssistantConversation.create!(user: current_user)
    redirect_to admin_assistant_conversation_path(conversation)
  end

  def show
    @conversations = current_user_conversations.recent_first.limit(15).to_a
  end

  def status
    render json: thread_payload
  end

  def message
    error = message_error
    return render(json: { ok: false, error: error }, status: :unprocessable_entity) if error

    uploads = image_uploads
    message = nil
    AssistantConversation.transaction do
      @conversation.lock!
      if @conversation.busy?
        raise ActiveRecord::Rollback
      end

      message = AssistantMessage.create!(conversation: @conversation, user: current_user, role: "user", body: params[:body].to_s.strip.presence)
      uploads.each { |upload| AdministrationAttachment.build_from_upload(message, upload, user: current_user).save! }
      @conversation.update!(state: "thinking", last_activity_at: Time.current)
    end
    return render(json: { ok: false, error: "El asistente todavía está respondiendo el mensaje anterior." }, status: :conflict) unless message

    AssistantReplyJob.perform_later(message.id)
    render json: thread_payload.merge(ok: true)
  rescue ActiveRecord::RecordInvalid => e
    render json: { ok: false, error: e.record.errors.full_messages.to_sentence }, status: :unprocessable_entity
  end

  # Historial de operaciones del asistente (de todos los administradores): qué se pidió, qué se
  # propuso, correcciones, confirmación, resultado y consumo de la API.
  def history
    @status = AssistantProposal::STATUSES.include?(params[:status]) ? params[:status] : nil
    @kind = AssistantProposal::KINDS.include?(params[:kind]) ? params[:kind] : nil
    scope = AssistantProposal.includes(:user, :confirmed_by, :source_message, :previous_proposal).recent_first
    scope = scope.where(status: @status) if @status
    scope = scope.where(kind: @kind) if @kind
    @page = [params[:page].to_i, 1].max
    @proposals = scope.offset((@page - 1) * HISTORY_PER_PAGE).limit(HISTORY_PER_PAGE + 1).to_a
    @next_page = @proposals.size > HISTORY_PER_PAGE
    @proposals = @proposals.first(HISTORY_PER_PAGE)
    month = (Time.current.beginning_of_month..)
    @usage = AssistantMessage.where(role: "assistant", created_at: month)
                             .group(:model).pluck(:model, Arel.sql("COUNT(*)"), Arel.sql("SUM(input_tokens)"), Arel.sql("SUM(output_tokens)"))
    @messages_this_month = AssistantMessage.from_users.where(created_at: month).count
  end

  private

  def current_user_conversations
    AssistantConversation.where(user: current_user)
  end

  def set_conversation
    @conversation = current_user_conversations.find(params[:id])
  end

  def thread_payload
    @conversation.reload
    {
      state: @conversation.busy? ? "thinking" : @conversation.state,
      html: render_to_string(partial: "admin/assistant/thread", formats: [:html], locals: { conversation: @conversation })
    }
  end

  def message_error
    body = params[:body].to_s.strip
    images = Array(params[:images]).compact_blank

    return "Escribí un mensaje o adjuntá una foto." if body.empty? && images.empty?
    return "El mensaje es demasiado largo (máximo #{Assistant::Config::MAX_MESSAGE_CHARS} caracteres)." if body.length > Assistant::Config::MAX_MESSAGE_CHARS
    return "Podés adjuntar hasta #{Assistant::Config::MAX_IMAGES_PER_MESSAGE} fotos por mensaje." if images.size > Assistant::Config::MAX_IMAGES_PER_MESSAGE
    return "Esta conversación ya es muy larga. Empezá una nueva con el botón «Nueva conversación»." if Array(@conversation.transcript).size >= Assistant::Config::MAX_TRANSCRIPT_MESSAGES
    return "Esta conversación ya tiene muchas fotos. Empezá una nueva para seguir." if images.any? && conversation_images_count + images.size > Assistant::Config::MAX_IMAGES_PER_CONVERSATION

    images.each do |upload|
      return "Una de las fotos no es válida." unless upload.respond_to?(:read) && upload.respond_to?(:size)
      return "Cada foto puede pesar hasta 3 MB." if upload.size > Assistant::Config::MAX_IMAGE_BYTES

      head = upload.read(12).to_s
      upload.rewind
      type = AdministrationAttachment.sniff_type(head.b)
      return "Solo se aceptan fotos JPG, PNG o WEBP." unless Assistant::Config::IMAGE_TYPES.include?(type)
    end

    limit_error
  end

  def image_uploads
    Array(params[:images]).compact_blank.first(Assistant::Config::MAX_IMAGES_PER_MESSAGE)
  end

  def conversation_images_count
    AdministrationAttachment.where(owner_type: "AssistantMessage", owner_id: @conversation.messages.select(:id)).count
  end

  # Límite de consumo por administrador (mensajes por hora y por día).
  def limit_error
    sent = AssistantMessage.from_users.where(user: current_user)
    if sent.where(created_at: 1.hour.ago..).count >= Assistant::Config.hourly_limit
      "Llegaste al límite de #{Assistant::Config.hourly_limit} mensajes por hora. Probá en un rato."
    elsif sent.where(created_at: Time.current.beginning_of_day..).count >= Assistant::Config.daily_limit
      "Llegaste al límite de #{Assistant::Config.daily_limit} mensajes por día."
    end
  end
end
