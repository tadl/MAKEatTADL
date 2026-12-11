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

ActiveRecord::Schema[8.1].define(version: 2026_12_11_190400) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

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

  create_table "audits", force: :cascade do |t|
    t.integer "auditable_id"
    t.string "auditable_type"
    t.integer "associated_id"
    t.string "associated_type"
    t.integer "user_id"
    t.string "user_type"
    t.string "username"
    t.string "action"
    t.integer "version", default: 0
    t.string "comment"
    t.string "remote_address"
    t.string "request_uuid"
    t.datetime "created_at"
    t.jsonb "audited_changes", default: {}, null: false
    t.index ["associated_type", "associated_id"], name: "associated_index"
    t.index ["auditable_type", "auditable_id", "version"], name: "auditable_index"
    t.index ["created_at"], name: "index_audits_on_created_at"
    t.index ["request_uuid"], name: "index_audits_on_request_uuid"
    t.index ["user_id", "user_type"], name: "user_index"
  end

  create_table "automation_policies", force: :cascade do |t|
    t.boolean "quote_reminder_enabled", default: true, null: false
    t.integer "quote_reminder_days", default: 7, null: false
    t.boolean "auto_cancel_enabled", default: true, null: false
    t.integer "auto_cancel_days", default: 14, null: false
    t.boolean "pickup_reminder_enabled", default: true, null: false
    t.integer "pickup_reminder_days", default: 7, null: false
    t.boolean "auto_abandon_enabled", default: true, null: false
    t.integer "auto_abandon_days", default: 30, null: false
    t.integer "lock_version", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "quote_reminder_message"
    t.text "auto_cancel_message"
    t.text "pickup_reminder_message"
    t.text "auto_abandon_message"
    t.check_constraint "NOT (pickup_reminder_enabled AND auto_abandon_enabled) OR pickup_reminder_days < auto_abandon_days", name: "automation_policies_pickup_before_abandon"
    t.check_constraint "NOT (quote_reminder_enabled AND auto_cancel_enabled) OR quote_reminder_days < auto_cancel_days", name: "automation_policies_quote_before_cancel"
    t.check_constraint "auto_abandon_days >= 1 AND auto_abandon_days <= 3650", name: "automation_policies_auto_abandon_days_range"
    t.check_constraint "auto_cancel_days >= 1 AND auto_cancel_days <= 3650", name: "automation_policies_auto_cancel_days_range"
    t.check_constraint "char_length(auto_abandon_message) >= 1 AND char_length(auto_abandon_message) <= 4000", name: "automation_policies_auto_abandon_message_length"
    t.check_constraint "char_length(auto_cancel_message) >= 1 AND char_length(auto_cancel_message) <= 4000", name: "automation_policies_auto_cancel_message_length"
    t.check_constraint "char_length(pickup_reminder_message) >= 1 AND char_length(pickup_reminder_message) <= 4000", name: "automation_policies_pickup_reminder_message_length"
    t.check_constraint "char_length(quote_reminder_message) >= 1 AND char_length(quote_reminder_message) <= 4000", name: "automation_policies_quote_reminder_message_length"
    t.check_constraint "id = 1", name: "automation_policies_singleton"
    t.check_constraint "pickup_reminder_days >= 1 AND pickup_reminder_days <= 3650", name: "automation_policies_pickup_reminder_days_range"
    t.check_constraint "quote_reminder_days >= 1 AND quote_reminder_days <= 3650", name: "automation_policies_quote_reminder_days_range"
  end

  create_table "categories", force: :cascade do |t|
    t.string "name"
    t.integer "position"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "conversations", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "conversation_token"
    t.index ["conversation_token"], name: "index_conversations_on_conversation_token", unique: true
    t.index ["job_id"], name: "index_conversations_on_job_id"
  end

  create_table "filament_colors", force: :cascade do |t|
    t.string "name"
    t.string "code"
    t.integer "position"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "active", default: true, null: false
    t.string "rgb"
  end

  create_table "job_contributions", primary_key: ["staff_user_id", "job_id"], force: :cascade do |t|
    t.bigint "staff_user_id", null: false
    t.bigint "job_id", null: false
    t.index ["job_id"], name: "index_job_contributions_on_job_id"
  end

  create_table "jobs", force: :cascade do |t|
    t.bigint "patron_id", null: false
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "url"
    t.string "filament_color"
    t.string "pickup_location"
    t.integer "print_time_estimate"
    t.decimal "slicer_weight", precision: 10, scale: 2
    t.decimal "slicer_cost", precision: 10, scale: 2
    t.decimal "actual_weight", precision: 10, scale: 2
    t.decimal "actual_cost", precision: 10, scale: 2
    t.date "completion_date"
    t.bigint "assigned_printer_id"
    t.boolean "spray_ok", default: false, null: false, comment: "Whether it’s OK to apply scanning spray/powder to the object"
    t.string "type", default: "PrintJob", null: false
    t.bigint "status_id", null: false
    t.string "print_type_code"
    t.bigint "category_id", null: false
    t.bigint "printable_model_id"
    t.decimal "resin_volume_ml", precision: 8, scale: 2
    t.integer "quantity"
    t.date "pickup_date"
    t.datetime "last_pickup_reminder_sent_at"
    t.bigint "started_by_id"
    t.bigint "finished_by_id"
    t.datetime "information_requested_at"
    t.datetime "last_quote_reminder_sent_at"
    t.datetime "started_at", precision: nil
    t.datetime "finished_at", precision: nil
    t.boolean "print_notify", default: false, null: false
    t.string "origin", default: "print", null: false
    t.index ["assigned_printer_id"], name: "index_jobs_on_assigned_printer_id"
    t.index ["category_id"], name: "index_jobs_on_category_id"
    t.index ["finished_by_id"], name: "index_jobs_on_finished_by_id"
    t.index ["information_requested_at"], name: "index_jobs_on_information_requested_at"
    t.index ["origin"], name: "index_jobs_on_origin"
    t.index ["patron_id"], name: "index_jobs_on_patron_id"
    t.index ["print_notify"], name: "index_jobs_on_print_notify"
    t.index ["printable_model_id"], name: "index_jobs_on_printable_model_id"
    t.index ["started_by_id"], name: "index_jobs_on_started_by_id"
    t.index ["status_id"], name: "index_jobs_on_status_id"
    t.check_constraint "origin::text = ANY (ARRAY['print'::character varying::text, 'scan'::character varying::text])", name: "jobs_origin_check"
  end

  create_table "mailgun_deliveries", id: { type: :string, limit: 64 }, force: :cascade do |t|
    t.datetime "expires_at", null: false
    t.index ["expires_at"], name: "index_mailgun_deliveries_on_expires_at"
  end

  create_table "messages", force: :cascade do |t|
    t.bigint "conversation_id", null: false
    t.string "author_type", null: false
    t.bigint "author_id", null: false
    t.text "body"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "staff_note_only", default: false, null: false
    t.datetime "read_at"
    t.boolean "response_pending", default: false, null: false
    t.index ["author_type", "author_id"], name: "index_messages_on_author"
    t.index ["conversation_id"], name: "index_messages_on_conversation_id"
    t.index ["read_at"], name: "index_messages_on_read_at"
  end

  create_table "notifications", force: :cascade do |t|
    t.bigint "staff_user_id", null: false
    t.bigint "message_id", null: false
    t.datetime "read_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["message_id"], name: "index_notifications_on_message_id"
    t.index ["staff_user_id"], name: "index_notifications_on_staff_user_id"
  end

  create_table "patron_access_tokens", force: :cascade do |t|
    t.bigint "patron_id", null: false
    t.string "token_digest", limit: 64, null: false
    t.datetime "expires_at", null: false
    t.index ["expires_at"], name: "index_patron_access_tokens_on_expires_at"
    t.index ["patron_id"], name: "index_patron_access_tokens_on_patron_id"
    t.index ["token_digest"], name: "index_patron_access_tokens_on_token_digest", unique: true
  end

  create_table "patrons", force: :cascade do |t|
    t.string "email"
    t.string "name"
    t.string "access_token"
    t.datetime "token_sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["access_token"], name: "index_patrons_on_access_token", unique: true
    t.index ["email"], name: "index_patrons_on_email", unique: true
  end

  create_table "pickup_locations", force: :cascade do |t|
    t.string "name"
    t.string "code"
    t.integer "position"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "active", default: true, null: false
    t.boolean "scanner", default: false, null: false
    t.boolean "fdm_printer", default: false, null: false
    t.boolean "resin_printer", default: false, null: false
  end

  create_table "print_request_settings", force: :cascade do |t|
    t.integer "jobs_per_period", default: 0, null: false
    t.integer "period_days", default: 30, null: false
    t.integer "concurrent_jobs", default: 0, null: false
    t.integer "lock_version", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.check_constraint "concurrent_jobs >= 0", name: "print_request_settings_concurrent_jobs_nonnegative"
    t.check_constraint "id = 1", name: "print_request_settings_singleton"
    t.check_constraint "jobs_per_period >= 0", name: "print_request_settings_jobs_per_period_nonnegative"
    t.check_constraint "period_days > 0", name: "print_request_settings_period_days_positive"
  end

  create_table "print_types", force: :cascade do |t|
    t.string "name"
    t.string "code"
    t.integer "position"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "active", default: true, null: false
    t.index ["code"], name: "index_print_types_on_code", unique: true
  end

  create_table "printable_models", force: :cascade do |t|
    t.string "name"
    t.string "code"
    t.integer "position"
    t.bigint "category_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "notes"
    t.integer "weight_grams"
    t.text "public_description"
    t.index ["category_id"], name: "index_printable_models_on_category_id"
  end

  create_table "printers", force: :cascade do |t|
    t.string "name", null: false
    t.string "printer_type"
    t.string "printer_model"
    t.string "bed_size"
    t.string "location"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "pickup_location_id"
    t.string "print_type_code"
    t.boolean "public", default: true, null: false
    t.index ["name"], name: "index_printers_on_name", unique: true
    t.index ["pickup_location_id"], name: "index_printers_on_pickup_location_id"
  end

  create_table "solid_queue_batch_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "batch_id", null: false
    t.datetime "created_at", null: false
    t.index ["batch_id"], name: "index_solid_queue_batch_executions_on_batch_id"
    t.index ["job_id"], name: "index_solid_queue_batch_executions_on_job_id", unique: true
  end

  create_table "solid_queue_batches", force: :cascade do |t|
    t.string "active_job_batch_id"
    t.string "description"
    t.text "on_finish"
    t.text "on_success"
    t.text "on_failure"
    t.text "metadata"
    t.integer "total_jobs", default: 0, null: false
    t.integer "completed_jobs", default: 0, null: false
    t.integer "failed_jobs", default: 0, null: false
    t.datetime "enqueued_at"
    t.datetime "finished_at"
    t.datetime "failed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["active_job_batch_id"], name: "index_solid_queue_batches_on_active_job_batch_id", unique: true
    t.index ["finished_at"], name: "index_solid_queue_batches_on_finished_at"
  end

  create_table "solid_queue_blocked_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.string "concurrency_key", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.text "error"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "queue_name", null: false
    t.string "class_name", null: false
    t.text "arguments"
    t.integer "priority", default: 0, null: false
    t.string "active_job_id"
    t.datetime "scheduled_at"
    t.datetime "finished_at"
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "batch_id"
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["batch_id"], name: "index_solid_queue_jobs_on_batch_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", force: :cascade do |t|
    t.string "queue_name", null: false
    t.datetime "created_at", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", force: :cascade do |t|
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.bigint "supervisor_id"
    t.integer "pid", null: false
    t.string "hostname"
    t.text "metadata"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "task_key", null: false
    t.datetime "run_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", force: :cascade do |t|
    t.string "key", null: false
    t.string "schedule", null: false
    t.string "command", limit: 2048
    t.string "class_name"
    t.text "arguments"
    t.string "queue_name"
    t.integer "priority", default: 0
    t.boolean "static", default: true, null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "scheduled_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", force: :cascade do |t|
    t.string "key", null: false
    t.integer "value", default: 1, null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "staff_users", force: :cascade do |t|
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.datetime "remember_created_at"
    t.string "name"
    t.string "avatar_url"
    t.string "uid", null: false
    t.boolean "admin", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "theme", default: "system", null: false
    t.string "ui_density", default: "normal", null: false
    t.integer "per_page", default: 25, null: false
    t.index ["email"], name: "index_staff_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_staff_users_on_reset_password_token", unique: true
    t.index ["uid"], name: "index_staff_users_on_uid", unique: true
    t.check_constraint "per_page = ANY (ARRAY[25, 50, 100])", name: "staff_users_per_page_check"
    t.check_constraint "theme::text = ANY (ARRAY['system'::character varying, 'light'::character varying, 'dark'::character varying]::text[])", name: "staff_users_theme_check"
    t.check_constraint "ui_density::text = ANY (ARRAY['normal'::character varying, 'condensed'::character varying]::text[])", name: "staff_users_ui_density_check"
  end

  create_table "statuses", force: :cascade do |t|
    t.string "name"
    t.string "code"
    t.integer "position"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_statuses_on_code"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "conversations", "jobs"
  add_foreign_key "job_contributions", "jobs", on_delete: :cascade
  add_foreign_key "job_contributions", "staff_users", on_delete: :cascade
  add_foreign_key "jobs", "categories"
  add_foreign_key "jobs", "patrons"
  add_foreign_key "jobs", "printable_models"
  add_foreign_key "jobs", "printers", column: "assigned_printer_id"
  add_foreign_key "jobs", "staff_users", column: "finished_by_id"
  add_foreign_key "jobs", "staff_users", column: "started_by_id"
  add_foreign_key "jobs", "statuses"
  add_foreign_key "messages", "conversations"
  add_foreign_key "notifications", "messages"
  add_foreign_key "notifications", "staff_users"
  add_foreign_key "patron_access_tokens", "patrons", on_delete: :cascade
  add_foreign_key "printable_models", "categories"
  add_foreign_key "printers", "pickup_locations"
  add_foreign_key "solid_queue_batch_executions", "solid_queue_batches", column: "batch_id", on_delete: :cascade
  add_foreign_key "solid_queue_batch_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
end
