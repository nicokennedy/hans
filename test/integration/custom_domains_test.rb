require "test_helper"
require_relative "../support/retail_helpers"
require_relative "../support/retail_catalog_helpers"

# Dominios propios (lib/middleware/hans_domains.rb, config/routes.rb):
#   hanspasteleria.com.ar          → la tienda en la raíz; nada interno.
#   www.hanspasteleria.com.ar      → 301 al dominio principal.
#   gestion.hanspasteleria.com.ar  → sistema interno, igual que la URL de Heroku.
#   hans-8b4032ed3135.herokuapp.com → sin cambios.
class CustomDomainsTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include RetailHelpers
  include RetailCatalogHelpers

  STORE = "hanspasteleria.com.ar".freeze
  WWW = "www.hanspasteleria.com.ar".freeze
  GESTION = "gestion.hanspasteleria.com.ar".freeze
  HEROKU = "hans-8b4032ed3135.herokuapp.com".freeze

  setup do
    Retail::StoreThrottle.reset!
    setup_retail
    RetailFulfillmentSetting.current
    @setting = RetailStoreSetting.current
    @setting.update!(published: true, published_at: Time.current)
    @tortas = catalog_category("Tortas", active: true)
    @torta = catalog_product("Torta de chocolate", category: @tortas, price: "20.000", active: true)
    RetailCatalog::PhotoUpload.add(product: @torta, files: [image_upload("pixel.png")])
    @admin = User.create!(email: "dominios-admin@example.com", password: "password123", role: "admin")
    @driver = User.create!(email: "dominios-driver@example.com", password: "password123", role: "driver")
    https!
  end

  # --- www ---

  test "www redirige con 301 al dominio principal, conservando ruta y parámetros" do
    host! WWW
    get "/"
    assert_response :moved_permanently
    assert_equal "https://#{STORE}/", response.location

    get "/tienda/productos/#{@torta.id}?utm_source=ig"
    assert_response :moved_permanently
    assert_equal "https://#{STORE}/tienda/productos/#{@torta.id}?utm_source=ig", response.location

    post "/tienda/carrito/agregar"
    assert_response :moved_permanently
  end

  # --- Dominio público: la tienda ---

  test "la raíz del dominio público muestra la tienda, sin redirigir" do
    host! STORE
    get "/"
    assert_response :success
    assert_select "header.store-header"
    assert_match "Torta de chocolate", response.body
    assert_no_match "Ingresar a la tienda", response.body # la portada del portal mayorista no aparece
    # Los enlaces internos de la tienda vuelven a "/", no a /tienda.
    assert_select "a#store-brand[href=?]", "/"
  end

  test "/tienda en el dominio público vuelve a la raíz con 301" do
    host! STORE
    get "/tienda"
    assert_response :moved_permanently
    assert_equal "https://#{STORE}/", response.location
  end

  test "producto, carrito y checkout funcionan en el dominio público" do
    host! STORE
    get store_product_path(id: @torta.id)
    assert_response :success
    assert_select "a[href=?]", "/#productos"

    post add_store_cart_path, params: { product_id: @torta.id, quantity: 1 }
    assert_redirected_to "https://#{STORE}/tienda/carrito"
    follow_redirect!
    assert_response :success
    assert_match "Torta de chocolate", response.body

    get store_checkout_path
    assert_response :success
  end

  test "las fotos (Active Storage) se sirven en el dominio público" do
    host! STORE
    get "/"
    src = css_select(".store-card img").first&.attr("src")
    assert src&.start_with?("/rails/active_storage/"), "esperaba una foto servida por Active Storage: #{src.inspect}"
    get src
    assert_not_equal GESTION, URI(response.location.to_s).host if response.redirect?
    assert_includes [200, 302], response.status
  end

  test "el dominio público no expone el admin, el login, el portal ni /reparto: los manda a gestión" do
    host! STORE
    ["/admin", "/admin/orders", "/users/sign_in", "/reparto", "/dashboard", "/orders", "/cart",
     "/admin/tienda-minorista/tienda-online", "/production/2026-12-09/print", "/cable"].each do |path|
      get path
      assert_response :found, path
      assert_equal "https://#{GESTION}#{path}", response.location, path
    end
  end

  test "aunque haya una sesión de admin, el dominio público no muestra el admin" do
    sign_in @admin
    host! STORE
    get "/admin"
    assert_response :found
    assert_equal "https://#{GESTION}/admin", response.location
  end

  test "el dominio público rechaza envíos a rutas internas (no hay login ni formularios internos)" do
    host! STORE
    post "/users/sign_in", params: { user: { email: @admin.email, password: "password123" } }
    assert_response :not_found
    delete "/users/sign_out"
    assert_response :not_found
    patch "/admin/tienda-minorista/tienda-online/publish"
    assert_response :not_found
  end

  test "rutas parecidas a /tienda no se cuelan en el dominio público" do
    host! STORE
    get "/tiendas"
    assert_response :found
    assert_equal "https://#{GESTION}/tiendas", response.location
  end

  # --- Gestión ---

  test "gestion. muestra la portada interna y pide login en el admin" do
    host! GESTION
    get "/"
    assert_response :success
    assert_select "a.btn-hans[href=?]", new_user_session_path

    get "/admin"
    assert_redirected_to "https://#{GESTION}/users/sign_in"
  end

  test "gestion. inicia sesión y entra al admin y al portal de repartidores" do
    host! GESTION
    post user_session_path, params: { user: { email: @admin.email, password: "password123" } }
    assert_redirected_to "https://#{GESTION}/admin"
    get "/admin"
    assert_response :success
    sign_out @admin

    sign_in @driver
    get "/"
    assert_redirected_to "https://#{GESTION}/reparto"
    get "/reparto"
    assert_response :success
  end

  test "gestion. sigue sirviendo /tienda (vista previa del admin) con enlaces a /tienda" do
    host! GESTION
    get "/tienda"
    assert_response :success
    assert_select "a#store-brand[href=?]", store_root_path
  end

  # --- URL de Heroku: sin cambios ---

  test "la URL de Heroku sigue igual: portada, tienda en /tienda, login y reparto" do
    host! HEROKU
    get "/"
    assert_response :success
    assert_select "a.btn-hans[href=?]", new_user_session_path

    get "/tienda"
    assert_response :success
    assert_select "a#store-brand[href=?]", store_root_path

    get "/users/sign_in"
    assert_response :success

    sign_in @driver
    get "/reparto"
    assert_response :success
  end

  # --- Administración ---

  test "Tienda online muestra la dirección pública cuando el dominio está configurado" do
    sign_in @admin
    host! GESTION
    Rails.configuration.x.public_store_url = "https://#{STORE}/"
    @setting.update!(published: true)
    get admin_retail_catalog_store_settings_path
    assert_response :success
    assert_select "code#store-url", "https://#{STORE}/"
    assert_select "a#store-open-link[href=?]", "https://#{STORE}/"
  ensure
    Rails.configuration.x.public_store_url = nil
  end

  test "sin dominio configurado, Tienda online muestra la URL del host actual" do
    sign_in @admin
    host! HEROKU
    get admin_retail_catalog_store_settings_path
    assert_response :success
    assert_select "code#store-url", "https://#{HEROKU}/tienda"
  end
end
