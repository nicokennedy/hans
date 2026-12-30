module Assistant
  # Herramientas que puede usar Claude. Son las ÚNICAS vías de acceso a los datos: consultas
  # acotadas (Lookups) y propuestas (Proposals) que quedan pendientes de confirmación humana.
  # No hay SQL libre, ni borrado, ni edición de operaciones existentes, ni forma de confirmar.
  module Tools
    Context = Struct.new(:conversation, :user, :message, keyword_init: true)

    ID = { type: "integer", minimum: 1 }.freeze
    DATE = { type: "string", description: "Fecha concreta AAAA-MM-DD (calculada desde la fecha actual que recibís)." }.freeze
    AMOUNT = { type: "number", minimum: 0, description: "Importe en pesos argentinos (\"150 lucas\" = 150000)." }.freeze
    CORRECTION = { type: "integer", minimum: 1, description: "Solo si el usuario corrige una propuesta pendiente: su id. La anterior queda reemplazada." }.freeze
    IMAGES = { type: "array", items: ID, description: "Ids de las fotos de esta conversación que son el comprobante original, para adjuntarlas." }.freeze

    DEFINITIONS = [
      {
        name: "buscar_clientes",
        description: "Busca clientes mayoristas por nombre, contacto o teléfono (sin tildes ni mayúsculas). Usala siempre antes de proponer algo para un cliente.",
        input_schema: { type: "object", properties: { consulta: { type: "string" } }, required: ["consulta"], additionalProperties: false }
      },
      {
        name: "buscar_productos",
        description: "Busca productos MAYORISTAS activos con su precio de lista vigente. Si pasás cliente_id, indica si el producto está habilitado para ese cliente.",
        input_schema: { type: "object", properties: { consulta: { type: "string" }, cliente_id: ID }, required: ["consulta"], additionalProperties: false }
      },
      {
        name: "buscar_productos_minoristas",
        description: "Busca productos de la TIENDA MINORISTA (variantes con su precio vigente) para pedidos de compradores particulares.",
        input_schema: { type: "object", properties: { consulta: { type: "string" } }, required: ["consulta"], additionalProperties: false }
      },
      {
        name: "consultar_cuenta_cliente",
        description: "Saldo real de la cuenta corriente de un cliente mayorista y sus pedidos con saldo pendiente.",
        input_schema: { type: "object", properties: { cliente_id: ID }, required: ["cliente_id"], additionalProperties: false }
      },
      {
        name: "buscar_pedidos",
        description: "Consulta pedidos registrados (máximo 20, del más nuevo al más viejo).",
        input_schema: {
          type: "object",
          properties: {
            tipo: { type: "string", enum: %w[mayorista minorista] },
            cliente_id: ID,
            numero: { type: "string", description: "Número o parte del número (HANS-... o R-...)." },
            desde: DATE, hasta: DATE,
            solo_impagos: { type: "boolean" }
          },
          required: ["tipo"], additionalProperties: false
        }
      },
      {
        name: "listar_categorias_gasto",
        description: "Lista las categorías de gasto existentes (solo se pueden usar estas).",
        input_schema: { type: "object", properties: {}, additionalProperties: false }
      },
      {
        name: "buscar_proveedores",
        description: "Busca proveedores activos por nombre, CUIT, email o teléfono.",
        input_schema: { type: "object", properties: { consulta: { type: "string" } }, required: ["consulta"], additionalProperties: false }
      },
      {
        name: "consultar_fecha_entrega",
        description: "Indica si una fecha de entrega mayorista está disponible para los clientes (días sin reparto, bloqueos, horario de corte).",
        input_schema: { type: "object", properties: { fecha: DATE }, required: ["fecha"], additionalProperties: false }
      },
      {
        name: "proponer_pedido_mayorista",
        description: "Arma una PROPUESTA de pedido mayorista (no lo registra). El backend valida y calcula el total con los precios reales; el usuario la confirma con un botón.",
        input_schema: {
          type: "object",
          properties: {
            cliente_id: ID,
            fecha_entrega: DATE,
            items: {
              type: "array", minItems: 1,
              items: {
                type: "object",
                properties: {
                  producto_id: ID,
                  cantidad: { type: "integer", minimum: 1 },
                  precio_unitario: AMOUNT.merge(description: "Solo si el usuario pidió explícitamente un precio especial. Si no, se usa el de lista.")
                },
                required: %w[producto_id cantidad], additionalProperties: false
              }
            },
            medio_de_pago: { type: "string", enum: %w[efectivo cuenta_corriente transferencia] },
            comentario: { type: "string" },
            corrige_propuesta_id: CORRECTION
          },
          required: %w[cliente_id fecha_entrega items], additionalProperties: false
        }
      },
      {
        name: "proponer_pedido_minorista",
        description: "Arma una PROPUESTA de pedido minorista para un comprador particular, con productos de la tienda minorista (no lo registra).",
        input_schema: {
          type: "object",
          properties: {
            comprador_nombre: { type: "string" },
            comprador_telefono: { type: "string" },
            fecha_entrega: DATE,
            tipo_entrega: { type: "string", enum: %w[retiro envio] },
            direccion: { type: "string" },
            costo_envio: AMOUNT.merge(description: "Solo si el usuario lo indicó."),
            items: {
              type: "array", minItems: 1,
              items: {
                type: "object",
                properties: { variante_id: ID, cantidad: { type: "integer", minimum: 1 } },
                required: %w[variante_id cantidad], additionalProperties: false
              }
            },
            medio_de_pago_previsto: { type: "string", enum: %w[transferencia efectivo otro] },
            notas: { type: "string" },
            corrige_propuesta_id: CORRECTION
          },
          required: %w[comprador_nombre fecha_entrega tipo_entrega items], additionalProperties: false
        }
      },
      {
        name: "proponer_gasto",
        description: "Arma una PROPUESTA de gasto general (nafta, servicios, alquiler, etc.; no lo registra). Para mercadería con ítems usá proponer_compra.",
        input_schema: {
          type: "object",
          properties: {
            categoria_id: ID,
            proveedor_id: ID,
            importe: AMOUNT,
            fecha: DATE,
            detalle: { type: "string", description: "Concepto breve (ej. \"Nafta camioneta\")." },
            tipo_comprobante: { type: "string", enum: Obligation::DOCUMENT_TYPES.keys },
            numero_comprobante: { type: "string" },
            estado_pago: { type: "string", enum: %w[pagado pendiente], description: "pagado solo si el usuario lo dijo o el comprobante lo muestra; si no, pendiente." },
            medio_de_pago: { type: "string", enum: FinancePaymentMethods::KEYS },
            fecha_pago: DATE,
            fecha_vencimiento: DATE,
            imagenes_ids: IMAGES,
            corrige_propuesta_id: CORRECTION
          },
          required: %w[categoria_id importe fecha estado_pago], additionalProperties: false
        }
      },
      {
        name: "proponer_compra",
        description: "Arma una PROPUESTA de compra de mercadería a un proveedor, con ítems (no la registra).",
        input_schema: {
          type: "object",
          properties: {
            proveedor_id: ID,
            fecha: DATE,
            items: {
              type: "array", minItems: 1,
              items: {
                type: "object",
                properties: {
                  descripcion: { type: "string" },
                  cantidad: { type: "string", description: "Cantidad, ej. \"2\" o \"2,5\"." },
                  unidad: { type: "string", enum: PurchaseItem::UNITS },
                  precio_unitario: AMOUNT
                },
                required: %w[descripcion cantidad unidad precio_unitario], additionalProperties: false
              }
            },
            descuento: AMOUNT, impuestos: AMOUNT,
            tipo_comprobante: { type: "string", enum: Obligation::DOCUMENT_TYPES.keys },
            numero_comprobante: { type: "string" },
            notas: { type: "string" },
            estado_pago: { type: "string", enum: %w[pagado pendiente] },
            medio_de_pago: { type: "string", enum: FinancePaymentMethods::KEYS },
            fecha_pago: DATE,
            fecha_vencimiento: DATE,
            imagenes_ids: IMAGES,
            corrige_propuesta_id: CORRECTION
          },
          required: %w[proveedor_id fecha items estado_pago], additionalProperties: false
        }
      },
      {
        name: "proponer_cobro",
        description: "Arma una PROPUESTA de cobro de un cliente mayorista (no lo registra). El backend calcula cómo se aplica a sus pedidos y el saldo resultante.",
        input_schema: {
          type: "object",
          properties: {
            cliente_id: ID,
            importe: AMOUNT,
            fecha: DATE,
            medio_de_pago: { type: "string", enum: %w[transferencia efectivo] },
            referencia: { type: "string" },
            nota: { type: "string" },
            corrige_propuesta_id: CORRECTION
          },
          required: %w[cliente_id importe fecha medio_de_pago], additionalProperties: false
        }
      }
    ].freeze

    PROPOSAL_TOOLS = {
      "proponer_pedido_mayorista" => "wholesale_order",
      "proponer_pedido_minorista" => "retail_order",
      "proponer_gasto" => "expense",
      "proponer_compra" => "purchase",
      "proponer_cobro" => "customer_payment"
    }.freeze

    module_function

    def definitions
      DEFINITIONS
    end

    # Ejecuta una herramienta. Devuelve [texto_para_claude, error?]. Nunca deja escapar una
    # excepción hacia la conversación: un fallo inesperado se informa como error de la herramienta.
    def call(name, input, context)
      input = input.is_a?(Hash) ? input.deep_stringify_keys : {}
      data = dispatch(name, input, context)
      [data.to_json, data.is_a?(Hash) && data.key?(:error)]
    rescue StandardError => e
      Rails.logger.error("[Assistant] herramienta #{name} falló: #{e.class}: #{e.message}")
      [{ error: "La herramienta falló por un error interno. Decile al usuario que lo intente de nuevo o lo cargue a mano." }.to_json, true]
    end

    def dispatch(name, input, context)
      case name
      when "buscar_clientes" then Lookups.search_customers(input["consulta"])
      when "buscar_productos" then Lookups.search_products(input["consulta"], customer_id: Inputs.id(input["cliente_id"]))
      when "buscar_productos_minoristas" then Lookups.search_retail_products(input["consulta"])
      when "consultar_cuenta_cliente" then Lookups.customer_account(Inputs.id(input["cliente_id"]))
      when "buscar_pedidos"
        Lookups.search_orders(kind: input["tipo"].to_s, customer_id: Inputs.id(input["cliente_id"]), number: input["numero"],
                              from: Inputs.date(input["desde"]), to: Inputs.date(input["hasta"]), only_unpaid: input["solo_impagos"] == true)
      when "listar_categorias_gasto" then Lookups.expense_categories
      when "buscar_proveedores" then Lookups.search_suppliers(input["consulta"])
      when "consultar_fecha_entrega" then Lookups.delivery_date_info(Inputs.date(input["fecha"]))
      when *PROPOSAL_TOOLS.keys then propose(PROPOSAL_TOOLS[name], input, context)
      else { error: "Herramienta desconocida: #{name}." }
      end
    end

    def propose(kind, input, context)
      result = Proposals.build(kind, input, context)
      return { error: "No se pudo armar la propuesta.", problemas: result.errors } unless result.ok?

      proposal = result.proposal
      {
        propuesta_id: proposal.id,
        estado: "pendiente de confirmación del usuario (todavía NO está registrada)",
        resumen: proposal.summary["title"],
        detalle: proposal.summary_lines.map { |entry| "#{entry['label']}: #{entry['value']}" },
        advertencias: proposal.summary_warnings.presence,
        siguiente_paso: "El usuario ve una tarjeta con este resumen y los botones Confirmar / Modificar / Cancelar. No repitas todo el detalle: contale en una o dos líneas qué armaste y mencioná las advertencias si las hay."
      }.compact
    end
  end

end
