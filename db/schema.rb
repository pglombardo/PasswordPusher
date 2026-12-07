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

ActiveRecord::Schema[8.1].define(version: 2026_12_07_250200) do
  create_table "active_storage_attachments", force: :cascade do |t|
    t.integer "blob_id", null: false
    t.datetime "created_at", precision: nil, null: false
    t.string "name", null: false
    t.integer "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", precision: nil, null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.integer "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "audit_logs", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "ip"
    t.integer "kind", null: false
    t.integer "push_id", null: false
    t.string "referrer"
    t.datetime "updated_at", null: false
    t.string "user_agent"
    t.integer "user_id"
    t.index ["kind"], name: "index_audit_logs_on_kind"
    t.index ["push_id"], name: "index_audit_logs_on_push_id"
    t.index ["user_id"], name: "index_audit_logs_on_user_id"
  end

  create_table "authentication_events", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "detail"
    t.string "event", null: false
    t.string "ip"
    t.string "provider"
    t.string "uid"
    t.datetime "updated_at", null: false
    t.integer "user_id"
    t.index ["created_at"], name: "index_authentication_events_on_created_at"
    t.index ["event"], name: "index_authentication_events_on_event"
    t.index ["user_id"], name: "index_authentication_events_on_user_id"
  end

  create_table "authentication_settings", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.boolean "enforce_sso", default: false, null: false
    t.boolean "jit_link_existing_accounts_by_email", default: false, null: false
    t.string "ldap_base_dn"
    t.string "ldap_bind_dn"
    t.text "ldap_bind_password"
    t.boolean "ldap_enabled", default: false, null: false
    t.string "ldap_email_attribute", default: "mail"
    t.string "ldap_encryption", default: "starttls"
    t.string "ldap_group_attribute", default: "memberOf"
    t.string "ldap_group_base_dn"
    t.string "ldap_host"
    t.integer "ldap_port", default: 389
    t.string "ldap_uid_attribute", default: "uid"
    t.string "oidc_attribute_email", default: "email"
    t.string "oidc_attribute_groups", default: "groups"
    t.string "oidc_authorization_endpoint"
    t.string "oidc_client_id"
    t.text "oidc_client_secret"
    t.boolean "oidc_enabled", default: false, null: false
    t.string "oidc_issuer"
    t.string "oidc_jwks_uri"
    t.string "oidc_token_endpoint"
    t.string "saml_attribute_email", default: "email"
    t.string "saml_attribute_groups", default: "groups"
    t.string "saml_attribute_name", default: "name"
    t.boolean "saml_enabled", default: false, null: false
    t.text "saml_idp_cert"
    t.string "saml_idp_metadata_url"
    t.string "saml_idp_slo_url"
    t.string "saml_idp_sso_url"
    t.string "saml_sp_entity_id"
    t.string "scim_bearer_token_digest", limit: 64
    t.string "scim_bearer_token_hint", limit: 4
    t.boolean "scim_enabled", default: false, null: false
    t.datetime "updated_at", null: false
  end

  create_table "data_migration_statuses", force: :cascade do |t|
    t.boolean "completed", default: false
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_data_migration_statuses_on_name", unique: true
  end

  create_table "external_identities", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "provider", null: false
    t.string "provider_key", default: "", null: false
    t.json "raw_info"
    t.string "uid", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["provider", "provider_key", "uid"], name: "index_external_identities_on_provider_and_key_and_uid", unique: true
    t.index ["user_id"], name: "index_external_identities_on_user_id"
  end

  create_table "group_mappings", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "external_group", null: false
    t.string "role", default: "member", null: false
    t.integer "team_id", null: false
    t.datetime "updated_at", null: false
    t.index ["external_group"], name: "index_group_mappings_on_external_group", unique: true
    t.index ["team_id"], name: "index_group_mappings_on_team_id"
  end

  create_table "memberships", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "role", default: "member", null: false
    t.string "source", default: "manual", null: false
    t.integer "team_id", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["team_id"], name: "index_memberships_on_team_id"
    t.index ["user_id", "team_id"], name: "index_memberships_on_user_id_and_team_id", unique: true
    t.index ["user_id"], name: "index_memberships_on_user_id"
  end

  create_table "notify_by_emails", force: :cascade do |t|
    t.integer "audit_log_id", null: false
    t.datetime "created_at", null: false
    t.text "error_message_ciphertext"
    t.text "locale_ciphertext"
    t.datetime "proceed_at"
    t.text "recipients_ciphertext", null: false
    t.integer "recipients_count", default: 0, null: false
    t.integer "status", default: 0, null: false
    t.text "successful_sends_ciphertext"
    t.datetime "updated_at", null: false
    t.index ["audit_log_id"], name: "index_notify_by_emails_on_audit_log_id"
  end

  create_table "pushes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.boolean "deletable_by_viewer", default: true
    t.integer "expire_after_days"
    t.integer "expire_after_views"
    t.boolean "expired", default: false
    t.datetime "expired_on"
    t.integer "kind", null: false
    t.string "name"
    t.text "note_ciphertext"
    t.text "passphrase_ciphertext", limit: 2048
    t.text "payload_ciphertext", limit: 16777215
    t.boolean "retrieval_step", default: false
    t.integer "team_id"
    t.datetime "updated_at", null: false
    t.string "url_token"
    t.integer "user_id"
    t.boolean "is_canary", default: false, null: false
    t.boolean "pending_approval", default: false, null: false
    t.integer "approved_by_id"
    t.datetime "approved_at"
    t.datetime "rotation_reminder_sent_at"
    t.index ["approved_by_id"], name: "index_pushes_on_approved_by_id"
    t.index ["is_canary"], name: "index_pushes_on_is_canary"
    t.index ["team_id"], name: "index_pushes_on_team_id"
    t.index ["url_token"], name: "index_pushes_on_url_token", unique: true
    t.index ["user_id"], name: "index_pushes_on_user_id"
  end

  create_table "saml_identity_providers", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.string "saml_attribute_email", default: "email"
    t.string "saml_attribute_groups", default: "groups"
    t.string "saml_attribute_name", default: "name"
    t.boolean "saml_enabled", default: false, null: false
    t.text "saml_idp_cert"
    t.string "saml_idp_metadata_url"
    t.string "saml_idp_slo_url"
    t.string "saml_idp_sso_url"
    t.string "saml_sp_entity_id"
    t.string "slug", null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_saml_identity_providers_on_slug", unique: true
  end

  create_table "security_alerts", force: :cascade do |t|
    t.integer "kind", null: false
    t.integer "push_id"
    t.integer "user_id"
    t.string "details", default: "", null: false
    t.datetime "resolved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["kind"], name: "index_security_alerts_on_kind"
    t.index ["push_id"], name: "index_security_alerts_on_push_id"
    t.index ["resolved_at"], name: "index_security_alerts_on_resolved_at"
    t.index ["user_id"], name: "index_security_alerts_on_user_id"
  end

  create_table "site_settings", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "key", null: false
    t.datetime "updated_at", null: false
    t.text "value"
    t.index ["key"], name: "index_site_settings_on_key", unique: true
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
    t.string "concurrency_key", null: false
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "error"
    t.bigint "job_id", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "active_job_id"
    t.text "arguments"
    t.string "class_name", null: false
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "finished_at"
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.datetime "scheduled_at"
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
    t.datetime "created_at", null: false
    t.string "queue_name", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "hostname"
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.text "metadata"
    t.string "name", null: false
    t.integer "pid", null: false
    t.bigint "supervisor_id"
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.datetime "run_at", null: false
    t.string "task_key", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", force: :cascade do |t|
    t.text "arguments"
    t.string "class_name"
    t.string "command", limit: 2048
    t.datetime "created_at", null: false
    t.text "description"
    t.string "key", null: false
    t.integer "priority", default: 0
    t.string "queue_name"
    t.string "schedule", null: false
    t.boolean "static", default: true, null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.datetime "scheduled_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "key", null: false
    t.datetime "updated_at", null: false
    t.integer "value", default: 1, null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "team_audit_logs", force: :cascade do |t|
    t.integer "team_id", null: false
    t.integer "user_id"
    t.integer "kind", null: false
    t.string "details", default: "", null: false
    t.string "ip"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["kind"], name: "index_team_audit_logs_on_kind"
    t.index ["team_id"], name: "index_team_audit_logs_on_team_id"
    t.index ["user_id"], name: "index_team_audit_logs_on_user_id"
  end

  create_table "team_push_policies", force: :cascade do |t|
    t.integer "team_id", null: false
    t.integer "max_expire_after_days"
    t.integer "max_expire_after_views"
    t.boolean "require_passphrase", default: false, null: false
    t.string "allowed_kinds", default: "", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "require_approval", default: false, null: false
    t.integer "rotation_reminder_days"
    t.index ["team_id"], name: "index_team_push_policies_on_team_id", unique: true
  end

  create_table "teams", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.boolean "default_team", default: false, null: false
    t.string "name", null: false
    t.string "slug", null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_teams_on_slug", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.boolean "admin", default: false
    t.string "authentication_token", limit: 30
    t.datetime "confirmation_sent_at", precision: nil
    t.string "confirmation_token"
    t.datetime "confirmed_at", precision: nil
    t.datetime "created_at", precision: nil
    t.datetime "current_sign_in_at", precision: nil
    t.string "current_sign_in_ip"
    t.datetime "deactivated_at"
    t.string "email", default: "", null: false
    t.integer "email_sent_count", default: 0, null: false
    t.datetime "email_sent_count_reset_at"
    t.string "encrypted_password", default: "", null: false
    t.integer "failed_attempts", default: 0
    t.string "instance_role", default: "member", null: false
    t.integer "last_otp_timestep"
    t.datetime "last_sign_in_at", precision: nil
    t.string "last_sign_in_ip"
    t.datetime "locked_at", precision: nil
    t.text "otp_backup_code_digests"
    t.boolean "otp_required_for_login"
    t.text "otp_secret_ciphertext"
    t.string "preferred_language"
    t.datetime "remember_created_at", precision: nil
    t.datetime "reset_password_sent_at", precision: nil
    t.string "reset_password_token"
    t.integer "sign_in_count", default: 0
    t.string "unconfirmed_email"
    t.string "unlock_token"
    t.datetime "updated_at", precision: nil
    t.string "authentication_token_digest", limit: 64
    t.string "authentication_token_hint", limit: 4
    t.boolean "authentication_token_legacy", default: false, null: false
    t.index ["authentication_token_digest"], name: "index_users_on_authentication_token_digest", unique: true
    t.index ["confirmation_token"], name: "index_users_on_confirmation_token", unique: true
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["instance_role"], name: "index_users_on_instance_role"
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.index ["unlock_token"], name: "index_users_on_unlock_token", unique: true
  end

  create_table "views", force: :cascade do |t|
    t.datetime "created_at", precision: nil
    t.integer "file_push_id"
    t.string "ip"
    t.integer "kind", default: 0
    t.integer "password_id"
    t.string "referrer"
    t.boolean "successful"
    t.datetime "updated_at", precision: nil
    t.integer "url_id"
    t.string "user_agent"
    t.integer "user_id"
    t.index ["file_push_id"], name: "index_views_on_file_push_id"
    t.index ["kind"], name: "index_views_on_kind"
    t.index ["password_id"], name: "index_views_on_password_id"
    t.index ["successful"], name: "index_views_on_successful"
    t.index ["url_id"], name: "index_views_on_url_id"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "audit_logs", "pushes"
  add_foreign_key "authentication_events", "users"
  add_foreign_key "external_identities", "users"
  add_foreign_key "group_mappings", "teams"
  add_foreign_key "memberships", "teams"
  add_foreign_key "memberships", "users"
  add_foreign_key "notify_by_emails", "audit_logs"
  add_foreign_key "pushes", "teams"
  add_foreign_key "pushes", "users"
  add_foreign_key "pushes", "users", column: "approved_by_id"
  add_foreign_key "security_alerts", "pushes"
  add_foreign_key "security_alerts", "users"
  add_foreign_key "solid_queue_batch_executions", "solid_queue_batches", column: "batch_id", on_delete: :cascade
  add_foreign_key "solid_queue_batch_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "team_audit_logs", "teams"
  add_foreign_key "team_audit_logs", "users"
  add_foreign_key "team_push_policies", "teams"
end
