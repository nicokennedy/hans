Rails.application.routes.draw do
  devise_for :users

  mount ActionCable.server => "/cable"

  # Dominio propio de la tienda: en hanspasteleria.com.ar la raíz ES la tienda (sin redirigir) y
  # /tienda vuelve a la raíz con 301. En cualquier otro host (gestion., herokuapp.com) "/" sigue
  # siendo la portada de siempre y la tienda sigue en /tienda. El resto de las reglas por host
  # (www → apex, nada interno en el dominio público) está en HansDomains::Router.
  constraints(->(request) { HansDomains.public_store?(request) }) do
    get "/", to: "store/catalog#index", as: nil
    get "/tienda", to: redirect("/", status: 301), as: nil
  end

  root "pages#home"

  # Cambio obligatorio de la contraseña temporal (ver PasswordChangesController).
  resource :password_change, path: "cambiar-contrasena", only: [:edit, :update]

  # Tienda pública minorista (Etapa 4): catálogo, carrito y checkout por WhatsApp. Se visita sin
  # iniciar sesión; mientras esté cerrada (Tienda Minorista → Tienda online) solo la ven los
  # administradores, en vista previa. Ver Store::BaseController.
  scope "tienda", module: "store", as: "store" do
    root "catalog#index"
    get "productos/:id", to: "catalog#show", as: :product, constraints: { id: /\d+(-[a-z0-9-]*)?/ }
    resource :cart, path: "carrito", only: [:show] do
      post :add, path: "agregar"
      patch :update_item, path: "cantidad"
      delete :remove_item, path: "quitar"
      # Cajas con contenido personalizable: cambiar los sabores de una caja que ya está en el carrito.
      patch :replace_item, path: "cambiar-sabores"
    end
    resource :checkout, path: "finalizar", only: [:show, :create]
    get "pedido/:token", to: "orders#show", as: :order, constraints: { token: /[A-Za-z0-9]{32}/ }
  end

  # Portal del repartidor (Repartos y Rendiciones). Solo repartidor y admin (vista previa);
  # ver Reparto::BaseController y docs/REPARTOS_Y_RENDICIONES.md.
  scope "reparto", module: "reparto", as: "reparto" do
    root "home#show"
    # R1: prototipo navegable con datos de ejemplo. No lee ni guarda nada en la base.
    get "prototipo", to: "prototype#show", as: :prototype
    # Si el repartidor tiene varios recorridos hoy, elige cuál abrir (Reparto 1, 2...).
    resources :routes, path: "repartos", only: [:show], constraints: { id: /\d+/ } do
      get "paradas", to: "stops#index", as: :stops
      # R4: gastos pagados con el efectivo del reparto y rendición de ESTE recorrido.
      get "gastos", to: "expenses#index", as: :expenses
      get "gastos/nuevo", to: "expenses#new", as: :new_expense
      get "gastos/confirmar", to: "expenses#confirm", as: :expense_confirm
      post "gastos", to: "expenses#create"
      get "gastos/:id/corregir", to: "expenses#edit", as: :expense_correction
      get "gastos/:id/corregir/confirmar", to: "expenses#confirm_correction", as: :expense_correction_confirm
      post "gastos/:id/corregir", to: "expenses#correct"
      resources :incomes, path: "otros-ingresos", only: [:index, :new, :create, :edit, :update]
      get "rendicion", to: "settlements#show", as: :settlement
      get "rendicion/enviar", to: "settlements#confirm", as: :settlement_confirm
      post "rendicion/enviar", to: "settlements#submit"
    end
    # R4: cobro de una parada ("¿Te pagaron?") y foto del remito firmado.
    scope "paradas/:stop_id", as: "stop", constraints: { stop_id: /\d+/ } do
      get "remito", to: "photos#receipt", as: :receipt
      get "cobro", to: "collections#new", as: :collection
      post "cobro", to: "collections#create"
      get "cobro/importe", to: "collections#amount", as: :collection_amount
      get "cobro/pedidos", to: "collections#orders", as: :collection_orders
      get "cobro/confirmar", to: "collections#confirm", as: :collection_confirm
      post "cobro/no-pagaron", to: "collections#unpaid", as: :collection_unpaid
      get "foto", to: "photos#new", as: :photo
      post "foto", to: "photos#create"
      post "foto/sin-firma", to: "photos#no_signature", as: :photo_no_signature
    end
    get "cobros/:id/corregir", to: "collections#edit", as: :collection_correction
    get "cobros/:id/corregir/confirmar", to: "collections#confirm_correction", as: :collection_correction_confirm
    post "cobros/:id/corregir", to: "collections#correct"
    # R3: el recorrido del día del repartidor. Solo el repartidor dueño (ver Reparto::StopsController).
    resources :stops, path: "paradas", only: [:index, :show] do
      member do
        post :deliver, path: "entregue"
        get :not_delivered, path: "no-pude"
        post :record_not_delivered, path: "no-pude"
        post :done, path: "hecho"
        get :saved, path: "listo"
      end
    end
  end

  # R4: fotos de remitos firmados. Nunca públicas: solo administración y el repartidor del recorrido.
  get "fotos-cobros/:id", to: "delivery_photos#collection_evidence", as: :delivery_collection_evidence, constraints: { id: /\d+/ }
  get "comprobantes-ingresos/:id", to: "delivery_photos#income_evidence", as: :delivery_income_evidence, constraints: { id: /\d+/ }
  get "fotos-remitos/:id", to: "delivery_photos#show", as: :delivery_photo, constraints: { id: /\d+/ }

  resource :dashboard, only: [:show]

  resource :cart, only: [:show] do
    post :add
    patch :update_item
    delete :remove_item
    delete :clear
  end

  resources :orders, only: [:new, :create, :show, :index] do
    post :repeat, on: :member
  end

  get "/production/:id/print", to: "admin/production#public_print", as: :public_production_print

  namespace :admin do
    get 'production/index'
    root "dashboard#show"
    resources :orders, only: [:index, :show, :new, :create, :edit, :update] do
      resources :payments, only: [:create, :destroy]
      get :export, on: :collection
      get :receipts, on: :collection
    end
    resources :production, only: [:index, :show] do
      get :print, on: :member
    end
    resources :products do
      member do
        get "inline/:field", action: :edit_inline, as: :edit_inline
        patch "inline/:field", action: :update_inline, as: :update_inline
      end
      collection do
        get :import
        post :preview_import
        post :confirm_import
      end
      resources :stock_sources, only: [:create, :destroy], controller: "product_stock_sources"
      resource :product_recipe, only: [:new, :create, :edit, :update] do
        post :activate
        post :deactivate
        resources :recipe_components, only: [:create, :update, :destroy], controller: "product_recipe_components"
      end
    end
    resources :customers, only: [:index, :show, :new, :create, :edit, :update] do
      patch :toggle_active, on: :member
      # Excel de direcciones de entrega (activos e inactivos) para completar y reimportar por
      # consola (ver Customers::AddressExport y docs/CLIENTES_DIRECCIONES.md).
      get :export, on: :collection
      # Cuenta corriente: estado de cuenta, pagos globales repartidos entre pedidos y
      # saldo a favor (ver CustomerAccounts::*).
      resource :account, only: [:show], controller: "customer_accounts"
      resources :customer_payments, only: [:new, :create] do
        post :void, on: :member
      end
      resources :credit_applications, only: [:new, :create] do
        post :revert, on: :member
      end
    end
    # Administración: proveedores, compras de mercadería, gastos, pagos a proveedores y
    # cuentas corrientes (ver Finance::*). Solo admin; sin impacto en stock ni costos.
    namespace :administration do
      root "dashboard#show"
      resources :suppliers do
        patch :toggle_active, on: :member
        resource :account, only: [:show], controller: "supplier_accounts"
        resources :advance_applications, only: [:new, :create] do
          post :revert, on: :member
        end
      end
      resources :accounts, only: [:index], controller: "supplier_accounts"
      resources :purchases do
        post :void, on: :member
        get :export, on: :collection
      end
      resources :expenses do
        post :void, on: :member
        get :export, on: :collection
      end
      resources :expense_recurrences, except: [:show, :destroy] do
        post :deactivate, on: :member
        post :generate, on: :collection
      end
      resources :payments, only: [:index, :show, :new, :create] do
        post :void, on: :member
      end
      resources :expense_categories, except: [:show, :destroy] do
        patch :toggle_active, on: :member
      end
      resources :attachments, only: [:show]
    end
    # Tienda Minorista → catálogo propio (productos, categorías y fotos), independiente del
    # catálogo mayorista. Solo admin (ver Admin::RetailCatalog::BaseController).
    namespace :retail_catalog, path: "tienda-minorista" do
      root "products#index"
      resources :products, path: "productos" do
        member do
          patch :toggle_active
          post :duplicate
          patch :move_up
          patch :move_down
        end
        resources :photos, path: "fotos", only: [:create, :update, :destroy] do
          member do
            patch :make_primary
            patch :move_up
            patch :move_down
          end
        end
      end
      resources :categories, path: "categorias", except: [:show] do
        member do
          patch :toggle_active
          patch :move_up
          patch :move_down
        end
      end
      # Etapa 3: retiro por zona Plaza del Agua y envío a domicilio (independiente del mayorista).
      resource :fulfillment, path: "entregas", controller: "fulfillment", only: [:show] do
        patch :general
        patch :schedule
      end
      resources :delivery_zones, path: "entregas/zonas", except: [:index, :show] do
        member do
          patch :toggle_active
          patch :move_up
          patch :move_down
        end
      end
      resources :service_closures, path: "entregas/fechas-sin-servicio", only: [:create, :destroy]
      # Etapa 4: publicación de la tienda pública, WhatsApp de HANS y datos para transferencia.
      resource :store_settings, path: "tienda-online", only: [:show, :update] do
        patch :publish
        patch :unpublish
        # Logo del encabezado de la tienda (PNG o WebP con fondo transparente).
        patch :logo
        delete :logo, action: :remove_logo
      end
    end
    # Pedidos minoristas: ventas manuales a compradores individuales, independientes de los
    # pedidos mayoristas (ver RetailOrder / Retail::*). Solo admin.
    resources :retail_orders, except: [:destroy] do
      get :export, on: :collection
      member do
        get :status, action: :edit_status
        patch :status, action: :update_status
        post :confirm
        post :reject
      end
      resources :payments, only: [:new, :create], controller: "retail_order_payments" do
        post :void, on: :member
      end
    end
    resources :categories
    resources :raw_materials, only: [:index, :new, :create, :edit, :update]
    resources :preparations, only: [:index, :new, :create, :edit, :update] do
      resources :recipe_components, only: [:create, :update, :destroy]
    end
    # Vista administrativa sobre Product + ProductRecipe existentes — no es
    # un modelo/concepto nuevo, solo un índice más visible que "adentro de
    # cada Producto" (ver Admin::RecipesController).
    resources :recipes, only: [:index]

    # Pantalla de administración de DeliverySetting — por ahora solo expone
    # las fechas excepcionales de entrega (ver Admin::DeliverySettingsController
    # y Admin::ExceptionalDeliveryDatesController). No hay :id porque
    # DeliverySetting.current es un singleton.
    resource :delivery_settings, only: [:show]
    resources :exceptional_delivery_dates, only: [:create, :destroy]

    # Módulo Stock/Producción. StockItem no tiene rutas nested bajo
    # products/preparations a propósito: el form de alta/edición (embebido
    # en la pantalla del Product/Preparation) manda stockable_type/id como
    # campos ocultos — mismo criterio "un solo controller, tipo resuelto
    # desde el propio payload" que ya usa RecipeComponent (ver
    # RecipeComponent.resolve_component). show es el panel diario; las
    # acciones de producción/conteo son las únicas que puede usar el perfil
    # production (ver Admin::StockController/Admin::StockItemsController).
    resource :stock, only: [:show], controller: "stock" do
      get :export
    end
    resources :stock_items, only: [:show, :create, :update] do
      member do
        post :register_production
        post :register_count
        get :edit_config
        patch :update_config
      end
    end

    # Administración → Usuarios: usuarios internos (administrador, producción, repartidor). Las
    # cuentas de clientes siguen en Clientes. Solo admin (ver Users::Manage).
    resources :users, path: "usuarios", only: [:index, :show, :new, :create, :edit, :update] do
      member do
        patch :activate, path: "activar"
        patch :deactivate, path: "desactivar"
        post :reset_password, path: "restablecer-contrasena"
      end
    end

    # Repartos — MODO DEMOSTRACIÓN (R1): una portada con los dos prototipos (administración y
    # repartidor), con datos ficticios. No lee ni escribe la base. Separado del módulo real (R2).
    get "repartos/demo", to: "delivery_routes_prototype#index", as: :delivery_routes_demo
    get "repartos/prototipo", to: "delivery_routes_prototype#show", as: :delivery_routes_prototype
    # R2: recorridos reales armados con pedidos mayoristas (ver DeliveryRoutes::*). Solo admin.
    resources :delivery_routes, path: "repartos", only: [:index, :show, :create], constraints: { id: /\d+/ } do
      member do
        patch :driver, path: "repartidor"
        get :sheet, path: "hoja-de-ruta"
        get "vista-repartidor(/:stop_id)", action: :preview, as: :preview, constraints: { stop_id: /\d+/ }
        # R4: cierre de la rendición (solo admin).
        post :confirm_settlement, path: "cerrar"
      end
      # R4: historial de rendiciones y diferencias de caja.
      collection { get :settlements, path: "rendiciones" }
      resources :collections, controller: "delivery_collections", path: "cobros", only: [:show, :new, :create, :edit, :update], constraints: { id: /\d+/ }
      resources :incomes, controller: "delivery_incomes", path: "otros-ingresos", only: [:index, :new, :create, :edit, :update]
      resources :expenses, controller: "delivery_expenses", path: "gastos", only: [:new, :create, :edit, :update], constraints: { id: /\d+/ }
      resources :stops, controller: "delivery_route_stops", path: "paradas", only: [:create, :update], constraints: { id: /\d+/ } do
        collection do
          post :add_orders, path: "agregar-pedidos"
          post :group, path: "unificar"
        end
        member do
          patch :ungroup, path: "desagrupar"
          get :receipt, path: "remito"
          patch :move, path: "mover"
          patch :remove, path: "quitar"
          patch :restore, path: "volver"
          patch :transfer, path: "pasar"
        end
      end
    end

    # Asistente HANS: chat con Claude para cargar pedidos, gastos, compras y cobros. Toda operación
    # queda pendiente hasta que un administrador la confirma. Solo admin y con el feature flag
    # HANS_ASSISTANT_ENABLED (ver Assistant::Config y docs/ASISTENTE_HANS.md).
    get "asistente", to: "assistant#index", as: :assistant
    get "asistente/historial", to: "assistant#history", as: :assistant_history
    post "asistente/conversaciones", to: "assistant#create", as: :assistant_conversations
    get "asistente/conversaciones/:id", to: "assistant#show", as: :assistant_conversation, constraints: { id: /\d+/ }
    get "asistente/conversaciones/:id/estado", to: "assistant#status", as: :assistant_conversation_status, constraints: { id: /\d+/ }
    post "asistente/conversaciones/:id/mensajes", to: "assistant#message", as: :assistant_conversation_messages, constraints: { id: /\d+/ }
    post "asistente/propuestas/:id/confirmar", to: "assistant_proposals#confirm", as: :confirm_assistant_proposal, constraints: { id: /\d+/ }
    post "asistente/propuestas/:id/cancelar", to: "assistant_proposals#cancel", as: :cancel_assistant_proposal, constraints: { id: /\d+/ }

    resource :push_settings, only: [:show]
    resources :push_subscriptions, only: [:create, :destroy] do
      post :test, on: :member
    end
  end

  # https://<host>/<uuid>: lo que queda de una URL blob: temporal de un remito generado en el
  # navegador cuando se comparte, se recarga o se abre en otro dispositivo (ver
  # ExpiredFileLinksController). Solo UUID en la raíz, así no tapa ninguna otra ruta.
  get "/:link_id", to: "expired_file_links#show", as: :expired_file_link,
      constraints: { link_id: /\h{8}-\h{4}-\h{4}-\h{4}-\h{12}/ }
end
