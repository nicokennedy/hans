# Dominios propios de HANS (ver docs/DOMINIOS.md).
#
#   hanspasteleria.com.ar          → tienda minorista pública (la raíz muestra la tienda).
#   www.hanspasteleria.com.ar      → 301 al dominio principal.
#   gestion.hanspasteleria.com.ar  → sistema interno (admin, mayoristas, producción, /reparto).
#
# Cualquier otro host (hans-8b4032ed3135.herokuapp.com, localhost) sigue funcionando exactamente
# igual que antes: todas las rutas, sin redirecciones nuevas.
#
# Los nombres se pueden cambiar con PUBLIC_STORE_HOST y MANAGEMENT_HOST (sin el esquema).
#
# Este archivo se carga desde config/application.rb (el middleware se registra antes de que
# arranque el autoloader), por eso lib/middleware está en el `ignore` de autoload_lib.
module HansDomains
  DEFAULT_STORE_HOST = "hanspasteleria.com.ar".freeze
  DEFAULT_MANAGEMENT_HOST = "gestion.hanspasteleria.com.ar".freeze

  module_function

  def store_host
    ENV.fetch("PUBLIC_STORE_HOST", DEFAULT_STORE_HOST).to_s.downcase
  end

  def www_store_host
    "www.#{store_host}"
  end

  def management_host
    ENV.fetch("MANAGEMENT_HOST", DEFAULT_MANAGEMENT_HOST).to_s.downcase
  end

  def store_url
    "https://#{store_host}/"
  end

  def public_store?(request)
    request.host.to_s.downcase == store_host
  end

  # Rutas que el dominio público SÍ sirve: la tienda, sus fotos (Active Storage, proxy hacia R2)
  # y los assets. Todo lo demás (admin, login, portal mayorista, /reparto, /cable...) vive en
  # gestion.hanspasteleria.com.ar.
  PUBLIC_STORE_PATHS = %r{\A/(?:tienda(?:/.*)?|rails/active_storage/.*|assets/.*)?\z}

  # Middleware: redirección de www y cierre del dominio público. No toca ningún otro host.
  class Router
    def initialize(app)
      @app = app
    end

    def call(env)
      request = Rack::Request.new(env)
      host = request.host.to_s.downcase

      if host == HansDomains.www_store_host
        redirect("https://#{HansDomains.store_host}#{request.fullpath}", 301)
      elsif host == HansDomains.store_host && !request.path.match?(PUBLIC_STORE_PATHS)
        if request.get? || request.head?
          # Un enlace viejo o un repartidor que escribió hanspasteleria.com.ar/reparto: lo mandamos
          # al sistema de gestión, donde está su sesión. 302 para no quedar grabado en el navegador.
          redirect("https://#{HansDomains.management_host}#{request.fullpath}", 302)
        else
          [404, { "content-type" => "text/plain; charset=utf-8" }, ["Not Found"]]
        end
      else
        @app.call(env)
      end
    end

    private

    def redirect(location, status)
      escaped = Rack::Utils.escape_html(location)
      [status, { "location" => location, "content-type" => "text/html; charset=utf-8" }, ["<a href=\"#{escaped}\">#{escaped}</a>"]]
    end
  end
end
