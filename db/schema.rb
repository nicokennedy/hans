# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[7.1].define(version: 2026_12_31_120000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_stat_statements"
  enable_extension "plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "administration_attachments", force: :cascade do |t|
    t.string "owner_type", null: false
    t.bigint "owner_id", null: false
    t.string "filename", null: false
    t.string "content_type", null: false
    t.integer "byte_size", null: false
    t.string "checksum", null: false
    t.binary "data", null: false
    t.bigint "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["owner_type", "owner_id"], name: "index_administration_attachments_on_owner_type_and_owner_id"
    t.index ["user_id"], name: "index_administration_attachments_on_user_id"
  end

  create_table "assistant_conversations", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "title", limit: 120
    t.string "state", default: "idle", null: false
    t.jsonb "transcript", default: [], null: false
    t.integer "input_tokens", default: 0, null: false
    t.integer "output_tokens", default: 0, null: false
    t.datetime "last_activity_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "updated_at"], name: "index_assistant_conversations_on_user_id_and_updated_at"
    t.index ["user_id"], name: "index_assistant_conversations_on_user_id"
    t.check_constraint "state::text = ANY (ARRAY['idle'::character varying, 'thinking'::character varying, 'error'::character varying]::text[])", name: "assistant_conversations_state_valid"
  end

  create_table "assistant_messages", force: :cascade do |t|
    t.bigint "assistant_conversation_id", null: false
    t.bigint "user_id"
    t.string "role", null: false
    t.string "input_kind", default: "text", null: false
    t.text "body"
    t.string "model"
    t.integer "input_tokens", default: 0, null: false
    t.integer "output_tokens", default: 0, null: false
    t.integer "duration_ms"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["assistant_conversation_id"], name: "index_assistant_messages_on_assistant_conversation_id"
    t.index ["user_id", "created_at"], name: "index_assistant_messages_on_user_id_and_created_at"
    t.index ["user_id"], name: "index_assistant_messages_on_user_id"
    t.check_constraint "role::text = ANY (ARRAY['user'::character varying, 'assistant'::character varying, 'error'::character varying]::text[])", name: "assistant_messages_role_valid"
  end

  create_table "assistant_proposals", force: :cascade do |t|
    t.bigint "assistant_conversation_id", null: false
    t.bigint "user_id", null: false
    t.bigint "source_message_id"
    t.bigint "previous_proposal_id"
    t.string "kind", null: false
    t.string "status", default: "pending", null: false
    t.jsonb "payload", default: {}, null: false
    t.jsonb "summary", default: {}, null: false
    t.string "idempotency_key", null: false
    t.bigint "confirmed_by_id"
    t.datetime "confirmed_at"
    t.datetime "canceled_at"
    t.string "result_type"
    t.bigint "result_id"
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["assistant_conversation_id"], name: "index_assistant_proposals_on_assistant_conversation_id"
    t.index ["confirmed_by_id"], name: "index_assistant_proposals_on_confirmed_by_id"
    t.index ["idempotency_key"], name: "index_assistant_proposals_on_idempotency_key", unique: true
    t.index ["previous_proposal_id"], name: "index_assistant_proposals_on_previous_proposal_id"
    t.index ["source_message_id"], name: "index_assistant_proposals_on_source_message_id"
    t.index ["status", "created_at"], name: "index_assistant_proposals_on_status_and_created_at"
    t.index ["user_id"], name: "index_assistant_proposals_on_user_id"
    t.check_constraint "kind::text = ANY (ARRAY['wholesale_order'::character varying, 'retail_order'::character varying, 'expense'::character varying, 'purchase'::character varying, 'customer_payment'::character varying, 'retail_payment'::character varying, 'supplier_payment'::character varying]::text[])", name: "assistant_proposals_kind_valid"
    t.check_constraint "status::text = ANY (ARRAY['pending'::character varying, 'confirmed'::character varying, 'canceled'::character varying, 'superseded'::character varying, 'failed'::character varying]::text[])", name: "assistant_proposals_status_valid"
  end

  create_table "blocked_dates", force: :cascade do |t|
    t.date "date"
    t.string "reason"
    t.boolean "active"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "categories", force: :cascade do |t|
    t.string "name"
    t.integer "position"
    t.boolean "active"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "customer_payments", force: :cascade do |t|
    t.bigint "customer_id", null: false
    t.integer "amount_cents", null: false
    t.date "paid_on", null: false
    t.string "payment_method", null: false
    t.string "reference"
    t.text "note"
    t.bigint "user_id", null: false
    t.datetime "voided_at"
    t.bigint "voided_by_id"
    t.text "void_reason"
    t.string "request_token"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["customer_id", "paid_on"], name: "index_customer_payments_on_customer_id_and_paid_on"
    t.index ["customer_id"], name: "index_customer_payments_on_customer_id"
    t.index ["request_token"], name: "index_customer_payments_on_request_token", unique: true
    t.index ["user_id"], name: "index_customer_payments_on_user_id"
    t.index ["voided_by_id"], name: "index_customer_payments_on_voided_by_id"
  end

  create_table "customers", force: :cascade do |t|
    t.string "name"
    t.string "contact_name"
    t.string "email"
    t.string "phone"
    t.string "address"
    t.string "payment_terms"
    t.text "internal_notes"
    t.boolean "active"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "address_unit"
    t.string "city"
    t.string "province"
    t.string "postal_code"
    t.text "delivery_instructions"
  end

  create_table "delivery_collections", force: :cascade do |t|
    t.bigint "delivery_route_id", null: false
    t.bigint "delivery_stop_id", null: false
    t.bigint "customer_id", null: false
    t.bigint "customer_payment_id", null: false
    t.integer "amount_cents", null: false
    t.integer "credit_cents", default: 0, null: false
    t.string "mode", null: false
    t.jsonb "allocations", default: {}, null: false
    t.string "request_token", null: false
    t.bigint "created_by_id", null: false
    t.bigint "replaces_id"
    t.datetime "voided_at"
    t.bigint "voided_by_id"
    t.text "void_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_delivery_collections_on_created_by_id"
    t.index ["customer_id"], name: "index_delivery_collections_on_customer_id"
    t.index ["customer_payment_id"], name: "index_delivery_collections_on_customer_payment_id", unique: true
    t.index ["delivery_route_id"], name: "index_delivery_collections_on_delivery_route_id"
    t.index ["delivery_stop_id"], name: "index_delivery_collections_on_delivery_stop_id"
    t.index ["replaces_id"], name: "index_delivery_collections_on_replaces_id"
    t.index ["request_token"], name: "index_delivery_collections_on_request_token", unique: true
    t.index ["voided_by_id"], name: "index_delivery_collections_on_voided_by_id"
    t.check_constraint "amount_cents > 0 AND credit_cents >= 0 AND credit_cents <= amount_cents", name: "delivery_collections_amounts_valid"
    t.check_constraint "mode::text = ANY (ARRAY['allocated'::character varying::text, 'unidentified'::character varying::text])", name: "delivery_collections_mode_valid"
    t.check_constraint "voided_at IS NULL OR void_reason IS NOT NULL", name: "delivery_collections_void_has_reason"
  end

  create_table "delivery_events", force: :cascade do |t|
    t.bigint "delivery_route_id", null: false
    t.bigint "delivery_stop_id"
    t.bigint "user_id", null: false
    t.string "event_type", null: false
    t.jsonb "data", default: {}, null: false
    t.text "reason"
    t.datetime "created_at", null: false
    t.index ["delivery_route_id"], name: "index_delivery_events_on_delivery_route_id"
    t.index ["delivery_stop_id"], name: "index_delivery_events_on_delivery_stop_id"
    t.index ["user_id"], name: "index_delivery_events_on_user_id"
  end

  create_table "delivery_expenses", force: :cascade do |t|
    t.bigint "delivery_route_id", null: false
    t.string "concept", null: false
    t.integer "amount_cents", null: false
    t.datetime "spent_at", null: false
    t.text "notes"
    t.boolean "admin_exception", default: false, null: false
    t.text "exception_reason"
    t.string "request_token", null: false
    t.bigint "created_by_id", null: false
    t.bigint "replaces_id"
    t.datetime "voided_at"
    t.bigint "voided_by_id"
    t.text "void_reason"
    t.bigint "expense_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_delivery_expenses_on_created_by_id"
    t.index ["delivery_route_id"], name: "index_delivery_expenses_on_delivery_route_id"
    t.index ["expense_id"], name: "index_delivery_expenses_on_expense_id", unique: true
    t.index ["replaces_id"], name: "index_delivery_expenses_on_replaces_id"
    t.index ["request_token"], name: "index_delivery_expenses_on_request_token", unique: true
    t.index ["voided_by_id"], name: "index_delivery_expenses_on_voided_by_id"
    t.check_constraint "NOT admin_exception OR exception_reason IS NOT NULL", name: "delivery_expenses_exception_has_reason"
    t.check_constraint "amount_cents > 0", name: "delivery_expenses_amount_positive"
    t.check_constraint "voided_at IS NULL OR void_reason IS NOT NULL", name: "delivery_expenses_void_has_reason"
  end

  create_table "delivery_incomes", force: :cascade do |t|
    t.bigint "delivery_route_id", null: false
    t.bigint "created_by_id", null: false
    t.bigint "voided_by_id"
    t.bigint "replaces_id"
    t.string "kind", null: false
    t.string "description", null: false
    t.bigint "amount_cents", null: false
    t.string "request_token", null: false
    t.datetime "voided_at"
    t.string "void_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_delivery_incomes_on_created_by_id"
    t.index ["delivery_route_id", "request_token"], name: "index_delivery_incomes_on_delivery_route_id_and_request_token", unique: true
    t.index ["delivery_route_id"], name: "index_delivery_incomes_on_delivery_route_id"
    t.index ["replaces_id"], name: "index_delivery_incomes_on_replaces_id", unique: true
    t.index ["voided_by_id"], name: "index_delivery_incomes_on_voided_by_id"
    t.check_constraint "amount_cents > 0", name: "delivery_income_positive_amount"
  end

  create_table "delivery_photos", force: :cascade do |t|
    t.bigint "delivery_route_id", null: false
    t.bigint "delivery_stop_id", null: false
    t.string "kind", default: "signed_receipt", null: false
    t.string "request_token", null: false
    t.bigint "taken_by_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["delivery_route_id"], name: "index_delivery_photos_on_delivery_route_id"
    t.index ["delivery_stop_id"], name: "index_delivery_photos_on_delivery_stop_id"
    t.index ["request_token"], name: "index_delivery_photos_on_request_token", unique: true
    t.index ["taken_by_id"], name: "index_delivery_photos_on_taken_by_id"
  end

  create_table "delivery_routes", force: :cascade do |t|
    t.date "date", null: false
    t.bigint "driver_id"
    t.string "status", default: "draft", null: false
    t.bigint "created_by_id", null: false
    t.text "notes"
    t.integer "lock_version", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "creation_token"
    t.datetime "submitted_at"
    t.bigint "submitted_by_id"
    t.datetime "confirmed_at"
    t.bigint "confirmed_by_id"
    t.integer "collected_cents"
    t.integer "expenses_cents"
    t.integer "expected_cash_cents"
    t.integer "counted_cash_cents"
    t.integer "difference_cents"
    t.integer "unresolved_cents"
    t.text "confirmation_note"
    t.bigint "other_income_cents", default: 0, null: false
    t.index ["confirmed_by_id"], name: "index_delivery_routes_on_confirmed_by_id"
    t.index ["created_by_id"], name: "index_delivery_routes_on_created_by_id"
    t.index ["creation_token"], name: "index_delivery_routes_on_creation_token", unique: true, where: "(creation_token IS NOT NULL)"
    t.index ["date", "driver_id"], name: "index_delivery_routes_on_date_and_driver"
    t.index ["date"], name: "index_delivery_routes_on_date_without_driver", unique: true, where: "(driver_id IS NULL)"
    t.index ["driver_id"], name: "index_delivery_routes_on_driver_id"
    t.index ["submitted_by_id"], name: "index_delivery_routes_on_submitted_by_id"
    t.check_constraint "status::text = ANY (ARRAY['draft'::character varying::text, 'in_progress'::character varying::text, 'submitted'::character varying::text, 'confirmed'::character varying::text])", name: "delivery_routes_status_valid"
  end

  create_table "delivery_settings", force: :cascade do |t|
    t.integer "cutoff_hour"
    t.jsonb "unavailable_weekdays"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "exceptional_available_dates", default: [], null: false
  end

  create_table "delivery_stops", force: :cascade do |t|
    t.bigint "delivery_route_id", null: false
    t.integer "position", null: false
    t.string "kind", null: false
    t.bigint "order_id"
    t.bigint "customer_id"
    t.string "title"
    t.string "address"
    t.text "notes"
    t.datetime "removed_at"
    t.bigint "removed_by_id"
    t.string "removal_kind"
    t.text "removal_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "delivery_status", default: "pending", null: false
    t.datetime "delivery_recorded_at"
    t.bigint "delivery_recorded_by_id"
    t.string "not_delivered_reason"
    t.string "payment_report"
    t.datetime "payment_reported_at"
    t.string "receipt_exception"
    t.datetime "receipt_exception_at"
    t.bigint "receipt_exception_by_id"
    t.bigint "group_leader_id"
    t.index ["customer_id"], name: "index_delivery_stops_on_customer_id"
    t.index ["delivery_recorded_by_id"], name: "index_delivery_stops_on_delivery_recorded_by_id"
    t.index ["delivery_route_id", "position"], name: "index_delivery_stops_on_delivery_route_id_and_position"
    t.index ["delivery_route_id"], name: "index_delivery_stops_on_delivery_route_id"
    t.index ["group_leader_id"], name: "index_delivery_stops_on_group_leader_id"
    t.index ["order_id"], name: "index_delivery_stops_on_active_order", unique: true, where: "((order_id IS NOT NULL) AND (removed_at IS NULL))"
    t.index ["order_id"], name: "index_delivery_stops_on_order_id"
    t.index ["receipt_exception_by_id"], name: "index_delivery_stops_on_receipt_exception_by_id"
    t.index ["removed_by_id"], name: "index_delivery_stops_on_removed_by_id"
    t.check_constraint "(kind::text = 'order'::text) = (order_id IS NOT NULL)", name: "delivery_stops_order_matches_kind"
    t.check_constraint "delivery_status::text <> 'not_delivered'::text OR not_delivered_reason IS NOT NULL", name: "delivery_stops_not_delivered_has_reason"
    t.check_constraint "delivery_status::text = ANY (ARRAY['pending'::character varying::text, 'delivered'::character varying::text, 'not_delivered'::character varying::text, 'done'::character varying::text])", name: "delivery_stops_delivery_status_valid"
    t.check_constraint "kind::text = 'order'::text OR title IS NOT NULL", name: "delivery_stops_manual_has_title"
    t.check_constraint "kind::text = ANY (ARRAY['order'::character varying::text, 'supplies_pickup'::character varying::text, 'purchase'::character varying::text, 'errand'::character varying::text, 'other'::character varying::text])", name: "delivery_stops_kind_valid"
    t.check_constraint "removed_at IS NULL OR removal_kind IS NOT NULL", name: "delivery_stops_removed_has_kind"
  end

  create_table "expense_categories", force: :cascade do |t|
    t.string "name", null: false
    t.boolean "active", default: true, null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_expense_categories_on_lower_name", unique: true
  end

  create_table "expense_recurrences", force: :cascade do |t|
    t.bigint "supplier_id"
    t.bigint "expense_category_id", null: false
    t.bigint "amount_cents", null: false
    t.text "notes"
    t.string "document_type"
    t.string "frequency", null: false
    t.date "starts_on", null: false
    t.date "ends_on"
    t.integer "max_occurrences"
    t.integer "due_days", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.bigint "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expense_category_id"], name: "index_expense_recurrences_on_expense_category_id"
    t.index ["supplier_id"], name: "index_expense_recurrences_on_supplier_id"
    t.index ["user_id"], name: "index_expense_recurrences_on_user_id"
    t.check_constraint "amount_cents > 0", name: "expense_recurrences_amount_positive"
  end

  create_table "expenses", force: :cascade do |t|
    t.bigint "expense_category_id", null: false
    t.bigint "expense_recurrence_id"
    t.date "occurrence_on"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expense_category_id"], name: "index_expenses_on_expense_category_id"
    t.index ["expense_recurrence_id", "occurrence_on"], name: "index_expenses_on_recurrence_occurrence", unique: true, where: "(expense_recurrence_id IS NOT NULL)"
    t.index ["expense_recurrence_id"], name: "index_expenses_on_expense_recurrence_id"
  end

  create_table "obligations", force: :cascade do |t|
    t.bigint "supplier_id"
    t.string "source_type", null: false
    t.bigint "source_id", null: false
    t.bigint "amount_cents", null: false
    t.date "accrual_on", null: false
    t.date "due_on"
    t.string "document_type"
    t.string "document_number"
    t.text "notes"
    t.bigint "user_id"
    t.datetime "voided_at"
    t.bigint "voided_by_id"
    t.text "void_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["accrual_on"], name: "index_obligations_on_accrual_on"
    t.index ["due_on"], name: "index_obligations_on_due_on"
    t.index ["source_type", "source_id"], name: "index_obligations_on_source_type_and_source_id", unique: true
    t.index ["supplier_id"], name: "index_obligations_on_supplier_id"
    t.index ["user_id"], name: "index_obligations_on_user_id"
    t.index ["voided_by_id"], name: "index_obligations_on_voided_by_id"
    t.check_constraint "amount_cents > 0", name: "obligations_amount_positive"
  end

  create_table "order_events", force: :cascade do |t|
    t.bigint "order_id", null: false
    t.bigint "user_id", null: false
    t.string "event_type"
    t.string "field_name"
    t.text "old_value"
    t.text "new_value"
    t.text "reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["order_id"], name: "index_order_events_on_order_id"
    t.index ["user_id"], name: "index_order_events_on_user_id"
  end

  create_table "order_items", force: :cascade do |t|
    t.bigint "order_id", null: false
    t.bigint "product_id", null: false
    t.string "product_name_snapshot"
    t.string "category_name_snapshot"
    t.integer "quantity"
    t.integer "unit_price_cents_snapshot"
    t.integer "unit_cost_cents_snapshot"
    t.integer "line_revenue_cents"
    t.integer "line_cost_cents"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "restriction_override_by_id"
    t.datetime "restriction_override_at"
    t.index ["order_id"], name: "index_order_items_on_order_id"
    t.index ["product_id"], name: "index_order_items_on_product_id"
    t.index ["restriction_override_by_id"], name: "index_order_items_on_restriction_override_by_id"
  end

  create_table "orders", force: :cascade do |t|
    t.string "number"
    t.bigint "customer_id", null: false
    t.date "delivery_date"
    t.string "status"
    t.string "payment_method_selected"
    t.string "payment_status"
    t.integer "amount_paid_cents"
    t.datetime "paid_at"
    t.text "customer_comment"
    t.text "internal_note"
    t.integer "total_cents"
    t.boolean "created_by_admin"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["customer_id"], name: "index_orders_on_customer_id"
  end

  create_table "outgoing_payment_applications", force: :cascade do |t|
    t.bigint "outgoing_payment_id", null: false
    t.bigint "obligation_id", null: false
    t.bigint "amount_cents", null: false
    t.string "kind", null: false
    t.bigint "user_id"
    t.datetime "voided_at"
    t.text "void_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["obligation_id"], name: "index_outgoing_payment_applications_on_obligation_id"
    t.index ["outgoing_payment_id"], name: "index_outgoing_payment_applications_on_outgoing_payment_id"
    t.index ["user_id"], name: "index_outgoing_payment_applications_on_user_id"
    t.check_constraint "amount_cents > 0", name: "outgoing_payment_applications_amount_positive"
  end

  create_table "outgoing_payments", force: :cascade do |t|
    t.bigint "supplier_id"
    t.bigint "amount_cents", null: false
    t.date "paid_on", null: false
    t.string "payment_method", null: false
    t.string "reference"
    t.text "note"
    t.bigint "user_id", null: false
    t.datetime "voided_at"
    t.bigint "voided_by_id"
    t.text "void_reason"
    t.string "request_token"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["paid_on"], name: "index_outgoing_payments_on_paid_on"
    t.index ["request_token"], name: "index_outgoing_payments_on_request_token", unique: true
    t.index ["supplier_id"], name: "index_outgoing_payments_on_supplier_id"
    t.index ["user_id"], name: "index_outgoing_payments_on_user_id"
    t.index ["voided_by_id"], name: "index_outgoing_payments_on_voided_by_id"
    t.check_constraint "amount_cents > 0", name: "outgoing_payments_amount_positive"
  end

  create_table "payments", force: :cascade do |t|
    t.bigint "order_id", null: false
    t.integer "amount_cents", null: false
    t.datetime "paid_at", null: false
    t.string "payment_method", null: false
    t.text "note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "customer_payment_id"
    t.string "application_kind"
    t.bigint "user_id"
    t.datetime "voided_at"
    t.text "void_reason"
    t.index ["customer_payment_id"], name: "index_payments_on_customer_payment_id"
    t.index ["order_id"], name: "index_payments_on_order_id"
    t.index ["paid_at"], name: "index_payments_on_paid_at"
    t.index ["user_id"], name: "index_payments_on_user_id"
    t.index ["voided_at"], name: "index_payments_on_voided_at"
  end

  create_table "preparations", force: :cascade do |t|
    t.string "name", null: false
    t.decimal "yield_quantity", precision: 12, scale: 3, null: false
    t.string "yield_unit", null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "stock_only", default: false, null: false
    t.index ["name"], name: "index_preparations_on_name"
  end

  create_table "product_customer_accesses", force: :cascade do |t|
    t.bigint "product_id", null: false
    t.bigint "customer_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["customer_id"], name: "index_product_customer_accesses_on_customer_id"
    t.index ["product_id", "customer_id"], name: "index_product_customer_accesses_unique", unique: true
    t.index ["product_id"], name: "index_product_customer_accesses_on_product_id"
  end

  create_table "product_recipes", force: :cascade do |t|
    t.bigint "product_id", null: false
    t.decimal "yield_quantity", precision: 12, scale: 3, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["product_id"], name: "index_product_recipes_on_product_id", unique: true
  end

  create_table "product_stock_sources", force: :cascade do |t|
    t.bigint "product_id", null: false
    t.bigint "preparation_id", null: false
    t.decimal "quantity", precision: 12, scale: 3, default: "1.0", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["preparation_id"], name: "index_product_stock_sources_on_preparation_id"
    t.index ["product_id", "preparation_id"], name: "index_product_stock_sources_on_product_id_and_preparation_id", unique: true
    t.index ["product_id"], name: "index_product_stock_sources_on_product_id"
  end

  create_table "products", force: :cascade do |t|
    t.string "name"
    t.text "description"
    t.integer "price_cents"
    t.integer "cost_cents"
    t.bigint "category_id", null: false
    t.boolean "active"
    t.integer "position"
    t.string "unit"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "internal_category"
    t.string "public_category"
    t.string "cost_source", default: "manual", null: false
    t.boolean "sell_without_stock", default: true, null: false
    t.string "customer_visibility", default: "all", null: false
    t.index ["category_id"], name: "index_products_on_category_id"
    t.index ["customer_visibility"], name: "index_products_on_customer_visibility"
  end

  create_table "purchase_items", force: :cascade do |t|
    t.bigint "purchase_id", null: false
    t.integer "position", default: 0, null: false
    t.string "description", null: false
    t.decimal "quantity", precision: 14, scale: 3, null: false
    t.string "unit", null: false
    t.bigint "unit_price_cents", null: false
    t.bigint "subtotal_cents", null: false
    t.bigint "raw_material_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["purchase_id"], name: "index_purchase_items_on_purchase_id"
    t.index ["raw_material_id"], name: "index_purchase_items_on_raw_material_id"
    t.check_constraint "quantity > 0::numeric AND unit_price_cents >= 0", name: "purchase_items_positive"
  end

  create_table "purchases", force: :cascade do |t|
    t.bigint "subtotal_cents", default: 0, null: false
    t.bigint "discount_cents", default: 0, null: false
    t.bigint "taxes_cents", default: 0, null: false
    t.bigint "adjustments_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.check_constraint "discount_cents >= 0 AND taxes_cents >= 0", name: "purchases_adjustments_non_negative"
  end

  create_table "push_subscriptions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "endpoint", null: false
    t.string "p256dh_key", null: false
    t.string "auth_key", null: false
    t.string "device_label"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["endpoint"], name: "index_push_subscriptions_on_endpoint", unique: true
    t.index ["user_id"], name: "index_push_subscriptions_on_user_id"
  end

  create_table "raw_material_cost_changes", force: :cascade do |t|
    t.bigint "raw_material_id", null: false
    t.integer "previous_purchase_price_cents", null: false
    t.integer "new_purchase_price_cents", null: false
    t.decimal "previous_purchase_quantity", precision: 12, scale: 3, null: false
    t.decimal "new_purchase_quantity", precision: 12, scale: 3, null: false
    t.string "previous_purchase_unit", null: false
    t.string "new_purchase_unit", null: false
    t.string "previous_base_unit", null: false
    t.string "new_base_unit", null: false
    t.integer "previous_unit_cost_cents", null: false
    t.integer "new_unit_cost_cents", null: false
    t.bigint "changed_by_user_id"
    t.text "note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["raw_material_id"], name: "index_raw_material_cost_changes_on_raw_material_id"
  end

  create_table "raw_materials", force: :cascade do |t|
    t.string "name", null: false
    t.string "category"
    t.string "brand"
    t.string "supplier"
    t.integer "purchase_price_cents", null: false
    t.decimal "purchase_quantity", precision: 12, scale: 3, null: false
    t.string "purchase_unit", null: false
    t.string "base_unit", null: false
    t.integer "unit_cost_cents", null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_raw_materials_on_name"
  end

  create_table "recipe_components", force: :cascade do |t|
    t.string "owner_type", null: false
    t.bigint "owner_id", null: false
    t.string "component_type", null: false
    t.bigint "component_id", null: false
    t.decimal "quantity", precision: 12, scale: 3, null: false
    t.string "unit", null: false
    t.integer "position"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["component_type", "component_id"], name: "index_recipe_components_on_component"
    t.index ["owner_type", "owner_id"], name: "index_recipe_components_on_owner"
  end

  create_table "retail_categories", force: :cascade do |t|
    t.string "name", null: false
    t.boolean "active", default: true, null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_retail_categories_on_lower_name", unique: true
  end

  create_table "retail_delivery_zones", force: :cascade do |t|
    t.string "name", null: false
    t.text "coverage"
    t.bigint "price_cents", null: false
    t.boolean "active", default: true, null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_retail_delivery_zones_on_lower_name", unique: true
    t.check_constraint "price_cents >= 0", name: "retail_delivery_zones_price_non_negative"
  end

  create_table "retail_fulfillment_settings", force: :cascade do |t|
    t.integer "min_lead_days", default: 2, null: false
    t.text "pickup_point_details"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.check_constraint "min_lead_days >= 0 AND min_lead_days <= 30", name: "retail_fulfillment_lead_days_range"
  end

  create_table "retail_order_confirmation_changes", force: :cascade do |t|
    t.bigint "retail_order_id", null: false
    t.string "from_status", null: false
    t.string "to_status", null: false
    t.bigint "user_id"
    t.text "note"
    t.datetime "created_at", null: false
    t.index ["retail_order_id"], name: "index_retail_order_confirmation_changes_on_retail_order_id"
    t.index ["user_id"], name: "index_retail_order_confirmation_changes_on_user_id"
  end

  create_table "retail_order_items", force: :cascade do |t|
    t.bigint "retail_order_id", null: false
    t.bigint "product_id"
    t.string "description"
    t.string "product_name_snapshot", null: false
    t.integer "quantity", null: false
    t.integer "unit_price_cents", null: false
    t.integer "line_total_cents", null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "retail_product_id"
    t.bigint "retail_product_variant_id"
    t.string "variant_name_snapshot"
    t.integer "online_stock_reserved", default: 0, null: false
    t.jsonb "composition"
    t.index ["product_id"], name: "index_retail_order_items_on_product_id"
    t.index ["retail_order_id"], name: "index_retail_order_items_on_retail_order_id"
    t.index ["retail_product_id"], name: "index_retail_order_items_on_retail_product_id"
    t.index ["retail_product_variant_id"], name: "index_retail_order_items_on_retail_product_variant_id"
    t.check_constraint "online_stock_reserved >= 0", name: "retail_order_items_reserved_non_negative"
  end

  create_table "retail_order_payments", force: :cascade do |t|
    t.bigint "retail_order_id", null: false
    t.date "paid_at", null: false
    t.integer "amount_cents", null: false
    t.string "payment_method", null: false
    t.text "notes"
    t.bigint "user_id"
    t.boolean "excess_confirmed", default: false, null: false
    t.string "request_token"
    t.datetime "voided_at"
    t.bigint "voided_by_id"
    t.text "void_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["request_token"], name: "index_retail_order_payments_on_request_token", unique: true, where: "(request_token IS NOT NULL)"
    t.index ["retail_order_id"], name: "index_retail_order_payments_on_retail_order_id"
    t.index ["user_id"], name: "index_retail_order_payments_on_user_id"
    t.index ["voided_by_id"], name: "index_retail_order_payments_on_voided_by_id"
  end

  create_table "retail_order_status_changes", force: :cascade do |t|
    t.bigint "retail_order_id", null: false
    t.string "from_status"
    t.string "to_status", null: false
    t.bigint "user_id"
    t.text "note"
    t.datetime "created_at", null: false
    t.index ["retail_order_id"], name: "index_retail_order_status_changes_on_retail_order_id"
    t.index ["user_id"], name: "index_retail_order_status_changes_on_user_id"
  end

  create_table "retail_orders", force: :cascade do |t|
    t.string "buyer_name", null: false
    t.string "buyer_phone"
    t.date "delivery_date", null: false
    t.string "delivery_kind", default: "pickup", null: false
    t.string "delivery_time_note"
    t.string "address"
    t.text "notes"
    t.string "planned_payment_method"
    t.integer "shipping_cents", default: 0, null: false
    t.integer "subtotal_cents", default: 0, null: false
    t.integer "total_cents", default: 0, null: false
    t.integer "amount_paid_cents", default: 0, null: false
    t.string "status", default: "pending", null: false
    t.string "payment_status", default: "pending", null: false
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "source", default: "manual", null: false
    t.string "confirmation_status", default: "confirmed", null: false
    t.datetime "confirmed_at"
    t.bigint "confirmed_by_id"
    t.datetime "rejected_at"
    t.bigint "rejected_by_id"
    t.text "rejection_reason"
    t.string "request_token"
    t.string "public_token"
    t.bigint "delivery_zone_id"
    t.string "delivery_zone_name"
    t.string "delivery_window_label"
    t.string "buyer_email"
    t.index ["confirmation_status"], name: "index_retail_orders_on_confirmation_status"
    t.index ["confirmed_by_id"], name: "index_retail_orders_on_confirmed_by_id"
    t.index ["created_by_id"], name: "index_retail_orders_on_created_by_id"
    t.index ["delivery_date"], name: "index_retail_orders_on_delivery_date"
    t.index ["delivery_zone_id"], name: "index_retail_orders_on_delivery_zone_id"
    t.index ["payment_status"], name: "index_retail_orders_on_payment_status"
    t.index ["public_token"], name: "index_retail_orders_on_public_token", unique: true, where: "(public_token IS NOT NULL)"
    t.index ["rejected_by_id"], name: "index_retail_orders_on_rejected_by_id"
    t.index ["request_token"], name: "index_retail_orders_on_request_token", unique: true, where: "(request_token IS NOT NULL)"
    t.index ["source"], name: "index_retail_orders_on_source"
    t.index ["status"], name: "index_retail_orders_on_status"
    t.check_constraint "confirmation_status::text <> 'confirmed'::text OR confirmed_at IS NOT NULL", name: "retail_orders_confirmed_has_date"
    t.check_constraint "confirmation_status::text <> 'rejected'::text OR rejected_at IS NOT NULL AND rejection_reason IS NOT NULL", name: "retail_orders_rejected_has_reason"
    t.check_constraint "confirmation_status::text = ANY (ARRAY['awaiting'::character varying::text, 'confirmed'::character varying::text, 'rejected'::character varying::text])", name: "retail_orders_confirmation_status_valid"
    t.check_constraint "source::text = ANY (ARRAY['manual'::character varying::text, 'store'::character varying::text])", name: "retail_orders_source_valid"
  end

  create_table "retail_product_flavors", force: :cascade do |t|
    t.bigint "retail_product_id", null: false
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "retail_product_id, lower((name)::text)", name: "index_retail_product_flavors_on_product_and_name", unique: true
    t.index ["retail_product_id"], name: "index_retail_product_flavors_on_retail_product_id"
  end

  create_table "retail_product_photos", force: :cascade do |t|
    t.bigint "retail_product_id", null: false
    t.boolean "primary", default: false, null: false
    t.integer "position", default: 0, null: false
    t.string "checksum", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["retail_product_id", "checksum"], name: "index_retail_product_photos_unique_checksum", unique: true
    t.index ["retail_product_id"], name: "index_retail_product_photos_on_retail_product_id"
    t.index ["retail_product_id"], name: "index_retail_product_photos_one_primary", unique: true, where: "\"primary\""
  end

  create_table "retail_product_variants", force: :cascade do |t|
    t.bigint "retail_product_id", null: false
    t.string "name"
    t.text "description"
    t.integer "position", default: 0, null: false
    t.bigint "price_cents", null: false
    t.boolean "active", default: true, null: false
    t.integer "stock_quantity"
    t.bigint "product_id"
    t.string "external_ref"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "content_units"
    t.index "retail_product_id, lower((COALESCE(name, ''::character varying))::text)", name: "index_retail_product_variants_on_product_and_name", unique: true
    t.index ["external_ref"], name: "index_retail_product_variants_on_external_ref", unique: true, where: "(external_ref IS NOT NULL)"
    t.index ["product_id"], name: "index_retail_product_variants_on_product_id"
    t.index ["retail_product_id"], name: "index_retail_product_variants_on_retail_product_id"
    t.check_constraint "content_units IS NULL OR content_units >= 1 AND content_units <= 200", name: "retail_product_variants_content_units_range"
    t.check_constraint "price_cents >= 0", name: "retail_product_variants_price_non_negative"
    t.check_constraint "stock_quantity IS NULL OR stock_quantity >= 0", name: "retail_product_variants_stock_non_negative"
  end

  create_table "retail_products", force: :cascade do |t|
    t.string "name", null: false
    t.string "code", null: false
    t.text "description"
    t.bigint "price_cents", null: false
    t.bigint "retail_category_id", null: false
    t.bigint "product_id"
    t.boolean "active", default: false, null: false
    t.boolean "featured", default: false, null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "customizable_content", default: false, null: false
    t.index "lower((code)::text)", name: "index_retail_products_on_lower_code", unique: true
    t.index ["active", "position"], name: "index_retail_products_on_active_and_position"
    t.index ["product_id"], name: "index_retail_products_on_product_id"
    t.index ["retail_category_id"], name: "index_retail_products_on_retail_category_id"
    t.check_constraint "price_cents >= 0", name: "retail_products_price_non_negative"
  end

  create_table "retail_service_closures", force: :cascade do |t|
    t.date "date", null: false
    t.string "service", null: false
    t.string "reason"
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_retail_service_closures_on_created_by_id"
    t.index ["date", "service"], name: "index_retail_service_closures_on_date_and_service", unique: true
    t.check_constraint "service::text = ANY (ARRAY['pickup'::character varying::text, 'delivery'::character varying::text, 'all'::character varying::text])", name: "retail_service_closures_service_valid"
  end

  create_table "retail_service_windows", force: :cascade do |t|
    t.string "service", null: false
    t.integer "wday", null: false
    t.boolean "enabled", default: false, null: false
    t.integer "opens_minute"
    t.integer "closes_minute"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["service", "wday"], name: "index_retail_service_windows_on_service_and_wday", unique: true
    t.check_constraint "NOT enabled OR opens_minute IS NOT NULL AND closes_minute IS NOT NULL AND opens_minute >= 0 AND closes_minute <= 1440 AND opens_minute < closes_minute", name: "retail_service_windows_enabled_has_hours"
    t.check_constraint "service::text = ANY (ARRAY['pickup'::character varying::text, 'delivery'::character varying::text])", name: "retail_service_windows_service_valid"
    t.check_constraint "wday >= 0 AND wday <= 6", name: "retail_service_windows_wday_valid"
  end

  create_table "retail_store_settings", force: :cascade do |t|
    t.boolean "published", default: false, null: false
    t.datetime "published_at"
    t.string "whatsapp_number", null: false
    t.text "bank_transfer_details"
    t.bigint "updated_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "hero_title"
    t.text "hero_subtitle"
    t.string "hero_image_alt"
    t.string "hero_image_position", default: "center", null: false
    t.index ["updated_by_id"], name: "index_retail_store_settings_on_updated_by_id"
    t.check_constraint "whatsapp_number::text ~ '^[0-9]{10,15}$'::text", name: "retail_store_settings_whatsapp_digits"
  end

  create_table "stock_items", force: :cascade do |t|
    t.string "stockable_type", null: false
    t.bigint "stockable_id", null: false
    t.decimal "quantity", precision: 12, scale: 3, default: "0.0", null: false
    t.decimal "minimum_quantity", precision: 12, scale: 3, default: "0.0", null: false
    t.boolean "active", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "production_batch_size", precision: 12, scale: 3
    t.date "stock_tracking_started_on", null: false
    t.index ["stockable_type", "stockable_id"], name: "index_stock_items_on_stockable_type_and_stockable_id", unique: true
  end

  create_table "stock_movements", force: :cascade do |t|
    t.bigint "stock_item_id", null: false
    t.string "movement_type", null: false
    t.decimal "quantity", precision: 12, scale: 3, null: false
    t.decimal "resulting_quantity", precision: 12, scale: 3, null: false
    t.bigint "order_id"
    t.bigint "user_id"
    t.text "note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "retail_order_id"
    t.index ["order_id"], name: "index_stock_movements_on_order_id"
    t.index ["retail_order_id"], name: "index_stock_movements_on_retail_order_id"
    t.index ["stock_item_id", "order_id"], name: "index_stock_movements_on_stock_item_id_and_order_id"
    t.index ["stock_item_id"], name: "index_stock_movements_on_stock_item_id"
  end

  create_table "suppliers", force: :cascade do |t|
    t.string "name", null: false
    t.string "tax_id"
    t.string "email"
    t.string "phone"
    t.string "address"
    t.text "notes"
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_suppliers_on_name"
    t.index ["tax_id"], name: "index_suppliers_on_tax_id_unique", unique: true, where: "((tax_id IS NOT NULL) AND ((tax_id)::text <> ''::text))"
  end

  create_table "user_events", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "actor_id", null: false
    t.string "event_type", null: false
    t.jsonb "data", default: {}, null: false
    t.datetime "created_at", null: false
    t.index ["actor_id"], name: "index_user_events_on_actor_id"
    t.index ["user_id"], name: "index_user_events_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.datetime "remember_created_at"
    t.string "role"
    t.bigint "customer_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "name"
    t.boolean "active", default: true, null: false
    t.boolean "must_change_password", default: false, null: false
    t.datetime "last_sign_in_at"
    t.index ["customer_id"], name: "index_users_on_customer_id"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "administration_attachments", "users"
  add_foreign_key "assistant_conversations", "users"
  add_foreign_key "assistant_messages", "assistant_conversations"
  add_foreign_key "assistant_messages", "users"
  add_foreign_key "assistant_proposals", "assistant_conversations"
  add_foreign_key "assistant_proposals", "assistant_messages", column: "source_message_id"
  add_foreign_key "assistant_proposals", "assistant_proposals", column: "previous_proposal_id"
  add_foreign_key "assistant_proposals", "users"
  add_foreign_key "assistant_proposals", "users", column: "confirmed_by_id"
  add_foreign_key "customer_payments", "customers"
  add_foreign_key "customer_payments", "users"
  add_foreign_key "customer_payments", "users", column: "voided_by_id"
  add_foreign_key "delivery_collections", "customer_payments"
  add_foreign_key "delivery_collections", "customers"
  add_foreign_key "delivery_collections", "delivery_collections", column: "replaces_id"
  add_foreign_key "delivery_collections", "delivery_routes"
  add_foreign_key "delivery_collections", "delivery_stops"
  add_foreign_key "delivery_collections", "users", column: "created_by_id"
  add_foreign_key "delivery_collections", "users", column: "voided_by_id"
  add_foreign_key "delivery_events", "delivery_routes"
  add_foreign_key "delivery_events", "delivery_stops"
  add_foreign_key "delivery_events", "users"
  add_foreign_key "delivery_expenses", "delivery_expenses", column: "replaces_id"
  add_foreign_key "delivery_expenses", "delivery_routes"
  add_foreign_key "delivery_expenses", "expenses"
  add_foreign_key "delivery_expenses", "users", column: "created_by_id"
  add_foreign_key "delivery_expenses", "users", column: "voided_by_id"
  add_foreign_key "delivery_incomes", "delivery_incomes", column: "replaces_id"
  add_foreign_key "delivery_incomes", "delivery_routes"
  add_foreign_key "delivery_incomes", "users", column: "created_by_id"
  add_foreign_key "delivery_incomes", "users", column: "voided_by_id"
  add_foreign_key "delivery_photos", "delivery_routes"
  add_foreign_key "delivery_photos", "delivery_stops"
  add_foreign_key "delivery_photos", "users", column: "taken_by_id"
  add_foreign_key "delivery_routes", "users", column: "confirmed_by_id"
  add_foreign_key "delivery_routes", "users", column: "created_by_id"
  add_foreign_key "delivery_routes", "users", column: "driver_id"
  add_foreign_key "delivery_routes", "users", column: "submitted_by_id"
  add_foreign_key "delivery_stops", "customers"
  add_foreign_key "delivery_stops", "delivery_routes"
  add_foreign_key "delivery_stops", "delivery_stops", column: "group_leader_id"
  add_foreign_key "delivery_stops", "orders"
  add_foreign_key "delivery_stops", "users", column: "delivery_recorded_by_id"
  add_foreign_key "delivery_stops", "users", column: "receipt_exception_by_id"
  add_foreign_key "delivery_stops", "users", column: "removed_by_id"
  add_foreign_key "expense_recurrences", "expense_categories"
  add_foreign_key "expense_recurrences", "suppliers"
  add_foreign_key "expense_recurrences", "users"
  add_foreign_key "expenses", "expense_categories"
  add_foreign_key "expenses", "expense_recurrences"
  add_foreign_key "obligations", "suppliers"
  add_foreign_key "obligations", "users"
  add_foreign_key "obligations", "users", column: "voided_by_id"
  add_foreign_key "order_events", "orders"
  add_foreign_key "order_events", "users"
  add_foreign_key "order_items", "orders"
  add_foreign_key "order_items", "products"
  add_foreign_key "order_items", "users", column: "restriction_override_by_id"
  add_foreign_key "orders", "customers"
  add_foreign_key "outgoing_payment_applications", "obligations"
  add_foreign_key "outgoing_payment_applications", "outgoing_payments"
  add_foreign_key "outgoing_payment_applications", "users"
  add_foreign_key "outgoing_payments", "suppliers"
  add_foreign_key "outgoing_payments", "users"
  add_foreign_key "outgoing_payments", "users", column: "voided_by_id"
  add_foreign_key "payments", "customer_payments"
  add_foreign_key "payments", "orders"
  add_foreign_key "payments", "users"
  add_foreign_key "product_customer_accesses", "customers"
  add_foreign_key "product_customer_accesses", "products"
  add_foreign_key "product_recipes", "products"
  add_foreign_key "product_stock_sources", "preparations"
  add_foreign_key "product_stock_sources", "products"
  add_foreign_key "products", "categories"
  add_foreign_key "purchase_items", "purchases"
  add_foreign_key "purchase_items", "raw_materials"
  add_foreign_key "push_subscriptions", "users"
  add_foreign_key "raw_material_cost_changes", "raw_materials"
  add_foreign_key "raw_material_cost_changes", "users", column: "changed_by_user_id"
  add_foreign_key "retail_order_confirmation_changes", "retail_orders"
  add_foreign_key "retail_order_confirmation_changes", "users"
  add_foreign_key "retail_order_items", "products"
  add_foreign_key "retail_order_items", "retail_orders"
  add_foreign_key "retail_order_items", "retail_product_variants", on_delete: :nullify
  add_foreign_key "retail_order_items", "retail_products", on_delete: :nullify
  add_foreign_key "retail_order_payments", "retail_orders"
  add_foreign_key "retail_order_payments", "users"
  add_foreign_key "retail_order_payments", "users", column: "voided_by_id"
  add_foreign_key "retail_order_status_changes", "retail_orders"
  add_foreign_key "retail_order_status_changes", "users"
  add_foreign_key "retail_orders", "retail_delivery_zones", column: "delivery_zone_id", on_delete: :restrict
  add_foreign_key "retail_orders", "users", column: "confirmed_by_id"
  add_foreign_key "retail_orders", "users", column: "created_by_id"
  add_foreign_key "retail_orders", "users", column: "rejected_by_id"
  add_foreign_key "retail_product_flavors", "retail_products", on_delete: :cascade
  add_foreign_key "retail_product_photos", "retail_products", on_delete: :cascade
  add_foreign_key "retail_product_variants", "products", on_delete: :nullify
  add_foreign_key "retail_product_variants", "retail_products", on_delete: :cascade
  add_foreign_key "retail_products", "products", on_delete: :nullify
  add_foreign_key "retail_products", "retail_categories", on_delete: :restrict
  add_foreign_key "retail_service_closures", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "retail_store_settings", "users", column: "updated_by_id", on_delete: :nullify
  add_foreign_key "stock_movements", "orders"
  add_foreign_key "stock_movements", "retail_orders"
  add_foreign_key "stock_movements", "stock_items"
  add_foreign_key "stock_movements", "users"
  add_foreign_key "user_events", "users"
  add_foreign_key "user_events", "users", column: "actor_id"
end
