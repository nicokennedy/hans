# Acceso al Asistente HANS: solo administradores, y solo con el feature flag encendido
# (HANS_ASSISTANT_ENABLED=true y ANTHROPIC_API_KEY cargada). Apagarlo no afecta al resto del sistema.
module AssistantAccess
  extend ActiveSupport::Concern

  included do
    before_action :authenticate_user!
    before_action :require_admin!
    before_action :require_assistant_enabled!
  end

  private

  def require_assistant_enabled!
    return if Assistant::Config.enabled?

    respond_to do |format|
      format.json { render json: { ok: false, error: "El Asistente HANS está desactivado." }, status: :not_found }
      format.any { redirect_to admin_root_path, alert: "El Asistente HANS está desactivado." }
    end
  end
end
