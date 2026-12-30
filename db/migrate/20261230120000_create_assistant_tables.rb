# Asistente HANS (v1): conversaciones con Claude, sus mensajes y las operaciones que propone.
# Migración solo aditiva: tablas nuevas, sin tocar datos ni columnas existentes.
#
# - assistant_conversations: una charla de un administrador. `transcript` guarda los mensajes tal
#   como se envían a la API de Anthropic (las imágenes, como referencia a su adjunto, nunca en base64).
# - assistant_messages: lo que se muestra en el chat y queda como registro (texto original, uso de API).
# - assistant_proposals: operaciones PENDIENTES que propone el asistente. No afectan ventas, gastos,
#   stock ni saldos hasta que un administrador las confirma; recién ahí se ejecutan con los servicios
#   de siempre y se guarda el resultado (tipo e id del registro creado).
class CreateAssistantTables < ActiveRecord::Migration[7.1]
  def change
    create_table :assistant_conversations do |t|
      t.references :user, null: false, foreign_key: true
      t.string :title, limit: 120
      # idle: esperando al usuario · thinking: el asistente está respondiendo · error: falló la última respuesta
      t.string :state, null: false, default: "idle"
      t.jsonb :transcript, null: false, default: []
      t.integer :input_tokens, null: false, default: 0
      t.integer :output_tokens, null: false, default: 0
      t.datetime :last_activity_at
      t.timestamps
    end
    add_index :assistant_conversations, [:user_id, :updated_at]
    add_check_constraint :assistant_conversations, "state IN ('idle', 'thinking', 'error')", name: "assistant_conversations_state_valid"

    create_table :assistant_messages do |t|
      t.references :assistant_conversation, null: false, foreign_key: true
      t.references :user, foreign_key: true # quien escribió (nil en los mensajes del asistente)
      t.string :role, null: false # user | assistant | error
      # Preparado para audios con transcripción (todavía no implementado): text | audio
      t.string :input_kind, null: false, default: "text"
      t.text :body
      t.string :model
      t.integer :input_tokens, null: false, default: 0
      t.integer :output_tokens, null: false, default: 0
      t.integer :duration_ms
      t.timestamps
    end
    add_check_constraint :assistant_messages, "role IN ('user', 'assistant', 'error')", name: "assistant_messages_role_valid"
    add_index :assistant_messages, [:user_id, :created_at]

    create_table :assistant_proposals do |t|
      t.references :assistant_conversation, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true # administrador de la conversación
      t.references :source_message, foreign_key: { to_table: :assistant_messages } # mensaje que la originó
      t.references :previous_proposal, foreign_key: { to_table: :assistant_proposals } # corrección de otra propuesta
      t.string :kind, null: false
      t.string :status, null: false, default: "pending"
      t.jsonb :payload, null: false, default: {} # datos validados con los que se ejecuta
      t.jsonb :summary, null: false, default: {} # resumen que vio el administrador al confirmar
      t.string :idempotency_key, null: false
      t.references :confirmed_by, foreign_key: { to_table: :users }
      t.datetime :confirmed_at
      t.datetime :canceled_at
      t.string :result_type
      t.bigint :result_id
      t.text :error_message
      t.timestamps
    end
    add_index :assistant_proposals, :idempotency_key, unique: true
    add_index :assistant_proposals, [:status, :created_at]
    add_check_constraint :assistant_proposals,
                         "kind IN ('wholesale_order', 'retail_order', 'expense', 'purchase', 'customer_payment')",
                         name: "assistant_proposals_kind_valid"
    add_check_constraint :assistant_proposals,
                         "status IN ('pending', 'confirmed', 'canceled', 'superseded', 'failed')",
                         name: "assistant_proposals_status_valid"
  end
end
