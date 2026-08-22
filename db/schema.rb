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

ActiveRecord::Schema[8.1].define(version: 2026_08_22_025717) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.string "resource_type", default: "context", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
    t.index ["record_type", "record_id", "name", "resource_type"], name: "index_active_storage_attachments_on_resource_type"
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "ai_generations", force: :cascade do |t|
    t.datetime "applied_at"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.integer "document_bytes"
    t.string "error_code"
    t.integer "extracted_text_characters"
    t.integer "feature", null: false
    t.datetime "generated_at", null: false
    t.integer "input_tokens"
    t.string "model"
    t.integer "openai_elapsed_ms"
    t.integer "output_tokens"
    t.bigint "project_id", null: false
    t.string "provider_request_id"
    t.string "provider_response_id"
    t.jsonb "request_payload", default: {}, null: false
    t.jsonb "result_payload", default: {}, null: false
    t.jsonb "source_document_ids", default: [], null: false
    t.jsonb "source_note_ids", default: [], null: false
    t.datetime "started_at"
    t.integer "status", default: 0, null: false
    t.integer "total_tokens"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["project_id", "generated_at"], name: "index_ai_generations_on_project_id_and_generated_at"
    t.index ["project_id", "status", "generated_at"], name: "index_ai_generations_for_quota"
    t.index ["project_id"], name: "index_ai_generations_on_one_pending_project_plan", unique: true, where: "((status = 0) AND (feature = 0))"
    t.index ["project_id"], name: "index_ai_generations_on_project_id"
    t.index ["user_id"], name: "index_ai_generations_on_user_id"
  end

  create_table "autonomous_builds", force: :cascade do |t|
    t.text "blocked_details"
    t.string "blocked_reason"
    t.datetime "created_at", null: false
    t.bigint "current_milestone_id"
    t.integer "current_phase_attempt", default: 0, null: false
    t.datetime "customer_notified_at"
    t.string "deploy_url"
    t.datetime "deployed_at"
    t.datetime "deployment_health_checked_at"
    t.string "error_code"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "phase_started_at"
    t.datetime "phase_updated_at"
    t.bigint "project_id", null: false
    t.bigint "project_plan_generation_id"
    t.datetime "ready_at"
    t.bigint "requirements_generation_id"
    t.datetime "sample_account_created_at"
    t.integer "state", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["current_milestone_id"], name: "index_autonomous_builds_on_current_milestone_id"
    t.index ["project_id"], name: "index_autonomous_builds_on_project_id", unique: true
    t.index ["state"], name: "index_autonomous_builds_on_state"
  end

  create_table "benchmark_briefs", force: :cascade do |t|
    t.bigint "autonomous_build_id", null: false
    t.jsonb "comparable_product_names", default: [], null: false
    t.datetime "created_at", null: false
    t.bigint "generation_id"
    t.jsonb "research_payload", default: {}, null: false
    t.text "summary_text"
    t.datetime "updated_at", null: false
    t.jsonb "user_provided_comparables", default: [], null: false
    t.index ["autonomous_build_id"], name: "index_benchmark_briefs_on_autonomous_build_id", unique: true
  end

  create_table "build_environments", force: :cascade do |t|
    t.bigint "autonomous_build_id", null: false
    t.string "branch", null: false
    t.datetime "created_at", null: false
    t.string "external_id"
    t.datetime "last_used_at"
    t.jsonb "metadata", default: {}, null: false
    t.integer "provider", default: 0, null: false
    t.string "repo_full_name", null: false
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["autonomous_build_id"], name: "index_build_environments_on_autonomous_build_id", unique: true
  end

  create_table "change_request_notes", force: :cascade do |t|
    t.bigint "change_request_id", null: false
    t.datetime "created_at", null: false
    t.bigint "project_note_id", null: false
    t.datetime "updated_at", null: false
    t.index ["change_request_id", "project_note_id"], name: "index_change_request_notes_uniqueness", unique: true
    t.index ["change_request_id"], name: "index_change_request_notes_on_change_request_id"
    t.index ["project_note_id"], name: "index_change_request_notes_on_project_note_id"
  end

  create_table "change_requests", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description", null: false
    t.text "desired_outcome"
    t.text "inspiration_reference"
    t.integer "kind", default: 0, null: false
    t.text "preserve_notes"
    t.bigint "project_id", null: false
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["project_id"], name: "index_change_requests_on_project_id"
    t.index ["user_id"], name: "index_change_requests_on_user_id"
  end

  create_table "coding_agent_runs", force: :cascade do |t|
    t.bigint "ai_generation_id", null: false
    t.integer "attempt_number", default: 1, null: false
    t.string "base_sha"
    t.bigint "build_environment_id", null: false
    t.string "commit_sha"
    t.datetime "created_at", null: false
    t.jsonb "files_changed", default: [], null: false
    t.bigint "milestone_id", null: false
    t.integer "status", default: 0, null: false
    t.jsonb "transcript", default: [], null: false
    t.datetime "updated_at", null: false
    t.index ["ai_generation_id"], name: "index_coding_agent_runs_on_ai_generation_id"
    t.index ["build_environment_id"], name: "index_coding_agent_runs_on_build_environment_id"
    t.index ["milestone_id"], name: "index_coding_agent_runs_on_milestone_id"
  end

  create_table "deployments", force: :cascade do |t|
    t.bigint "autonomous_build_id", null: false
    t.datetime "created_at", null: false
    t.string "external_database_id"
    t.string "external_service_id"
    t.datetime "health_checked_at"
    t.jsonb "metadata", default: {}, null: false
    t.string "plan"
    t.integer "provider", default: 0, null: false
    t.string "region"
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.string "url"
    t.index ["autonomous_build_id"], name: "index_deployments_on_autonomous_build_id", unique: true
  end

  create_table "feedbacks", force: :cascade do |t|
    t.text "admin_response"
    t.integer "category", default: 0, null: false
    t.datetime "created_at", null: false
    t.text "message", null: false
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["category"], name: "index_feedbacks_on_category"
    t.index ["status"], name: "index_feedbacks_on_status"
    t.index ["user_id"], name: "index_feedbacks_on_user_id"
  end

  create_table "github_installations", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "account_login", null: false
    t.string "account_type", null: false
    t.datetime "created_at", null: false
    t.bigint "installation_id", null: false
    t.jsonb "permissions", default: {}, null: false
    t.text "refresh_token_ciphertext"
    t.datetime "refresh_token_expires_at"
    t.string "repository_selection", null: false
    t.datetime "revoked_at"
    t.datetime "updated_at", null: false
    t.text "user_access_token_ciphertext"
    t.datetime "user_access_token_expires_at"
    t.bigint "user_id", null: false
    t.index ["installation_id"], name: "index_github_installations_on_installation_id"
    t.index ["user_id", "account_id"], name: "index_github_installations_on_user_id_and_account_id", unique: true
    t.index ["user_id", "installation_id"], name: "index_github_installations_on_user_id_and_installation_id", unique: true
    t.index ["user_id"], name: "index_github_installations_on_user_id"
  end

  create_table "github_repositories", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "default_branch"
    t.bigint "github_installation_id", null: false
    t.string "html_url", null: false
    t.string "name", null: false
    t.string "owner", null: false
    t.boolean "private", default: true, null: false
    t.bigint "project_id", null: false
    t.string "readme_error"
    t.datetime "readme_initialization_attempted_at"
    t.datetime "readme_initialized_at"
    t.integer "readme_status", default: 0, null: false
    t.bigint "repository_id", null: false
    t.integer "source", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["github_installation_id"], name: "index_github_repositories_on_github_installation_id"
    t.index ["project_id"], name: "index_github_repositories_on_project_id", unique: true
    t.index ["repository_id"], name: "index_github_repositories_on_repository_id", unique: true
  end

  create_table "hire_inquiries", force: :cascade do |t|
    t.string "budget"
    t.string "company"
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.string "name", null: false
    t.string "timeline"
    t.datetime "updated_at", null: false
    t.text "work_needed", null: false
  end

  create_table "milestone_comments", force: :cascade do |t|
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.bigint "milestone_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["milestone_id", "created_at"], name: "index_milestone_comments_on_milestone_id_and_created_at"
    t.index ["milestone_id"], name: "index_milestone_comments_on_milestone_id"
    t.index ["user_id"], name: "index_milestone_comments_on_user_id"
  end

  create_table "milestone_items", force: :cascade do |t|
    t.boolean "completed", default: false, null: false
    t.datetime "created_at", null: false
    t.bigint "milestone_id", null: false
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.jsonb "source_references", default: [], null: false
    t.datetime "updated_at", null: false
    t.index ["milestone_id", "position"], name: "index_milestone_items_on_milestone_id_and_position"
    t.index ["milestone_id"], name: "index_milestone_items_on_milestone_id"
  end

  create_table "milestones", force: :cascade do |t|
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.date "due_date"
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.bigint "project_id", null: false
    t.string "shipped_commit_sha"
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.string "video_url"
    t.index ["project_id", "position"], name: "index_milestones_on_project_id_and_position"
    t.index ["project_id"], name: "index_milestones_on_project_id"
  end

  create_table "notifications", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "project_activity_id"
    t.bigint "project_id", null: false
    t.datetime "read_at"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["project_activity_id"], name: "index_notifications_on_project_activity_id"
    t.index ["project_id"], name: "index_notifications_on_project_id"
    t.index ["user_id", "read_at", "created_at"], name: "index_notifications_on_user_id_and_read_at_and_created_at"
    t.index ["user_id"], name: "index_notifications_on_user_id"
  end

  create_table "project_activities", force: :cascade do |t|
    t.string "action", null: false
    t.datetime "created_at", null: false
    t.string "detail"
    t.datetime "occurred_at", null: false
    t.bigint "project_id", null: false
    t.string "subject", null: false
    t.bigint "trackable_id"
    t.string "trackable_type"
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["project_id", "occurred_at"], name: "index_project_activities_on_project_id_and_occurred_at"
    t.index ["project_id"], name: "index_project_activities_on_project_id"
    t.index ["trackable_type", "trackable_id"], name: "index_project_activities_on_trackable"
    t.index ["user_id"], name: "index_project_activities_on_user_id"
  end

  create_table "project_applications", force: :cascade do |t|
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.bigint "opportunity_id", null: false
    t.bigint "participant_project_id", null: false
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["opportunity_id", "user_id"], name: "index_project_applications_on_opportunity_id_and_user_id", unique: true
    t.index ["opportunity_id"], name: "index_project_applications_on_opportunity_id"
    t.index ["participant_project_id"], name: "index_project_applications_on_participant_project_id"
    t.index ["status"], name: "index_project_applications_on_status"
    t.index ["user_id"], name: "index_project_applications_on_user_id"
  end

  create_table "project_memberships", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.bigint "project_id", null: false
    t.integer "role", default: 0, null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["project_id", "email"], name: "index_project_memberships_on_project_id_and_email", unique: true
    t.index ["project_id"], name: "index_project_memberships_on_project_id"
    t.index ["user_id"], name: "index_project_memberships_on_user_id"
  end

  create_table "project_notes", force: :cascade do |t|
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.bigint "project_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["project_id", "created_at"], name: "index_project_notes_on_project_id_and_created_at"
    t.index ["project_id"], name: "index_project_notes_on_project_id"
    t.index ["user_id"], name: "index_project_notes_on_user_id"
  end

  create_table "project_secrets", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "kind", null: false
    t.bigint "project_id", null: false
    t.datetime "rotated_at"
    t.datetime "updated_at", null: false
    t.text "value"
    t.index ["project_id", "kind"], name: "index_project_secrets_on_project_id_and_kind", unique: true
    t.index ["project_id"], name: "index_project_secrets_on_project_id"
  end

  create_table "project_subscriptions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.bigint "project_id", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id", "email"], name: "index_project_subscriptions_on_project_id_and_email", unique: true
    t.index ["project_id"], name: "index_project_subscriptions_on_project_id"
  end

  create_table "projects", force: :cascade do |t|
    t.boolean "autonomous_build_enabled", default: false, null: false
    t.integer "client_access", default: 0, null: false
    t.string "client_email"
    t.datetime "client_last_viewed_at"
    t.string "client_name", null: false
    t.string "company_name"
    t.jsonb "comparable_products", default: [], null: false
    t.datetime "created_at", null: false
    t.bigint "creator_id", null: false
    t.date "deadline"
    t.string "demo_url", limit: 2048
    t.text "description"
    t.date "enrollment_deadline"
    t.boolean "featured_on_hire", default: false, null: false
    t.string "gig_platform"
    t.datetime "last_shared_at"
    t.string "name", null: false
    t.integer "opportunity_poster", default: 0, null: false
    t.string "other_role"
    t.integer "participant_limit"
    t.integer "project_details_mode", default: 0, null: false
    t.integer "project_kind", default: 0, null: false
    t.string "resource_url", limit: 2048
    t.integer "role_type", default: 0, null: false
    t.string "share_token", null: false
    t.boolean "show_on_portfolio", default: false, null: false
    t.string "slug", null: false
    t.bigint "source_opportunity_id"
    t.integer "source_type", default: 0, null: false
    t.datetime "updated_at", null: false
    t.integer "visibility", default: 1, null: false
    t.index "lower((client_email)::text)", name: "index_projects_on_lower_client_email"
    t.index ["client_access"], name: "index_projects_on_client_access"
    t.index ["creator_id", "show_on_portfolio"], name: "index_projects_on_creator_id_and_show_on_portfolio"
    t.index ["creator_id", "slug"], name: "index_projects_on_creator_id_and_slug", unique: true
    t.index ["creator_id"], name: "index_projects_on_creator_id"
    t.index ["featured_on_hire"], name: "index_projects_on_featured_on_hire"
    t.index ["opportunity_poster"], name: "index_projects_on_opportunity_poster"
    t.index ["project_kind"], name: "index_projects_on_project_kind"
    t.index ["share_token"], name: "index_projects_on_share_token", unique: true
    t.index ["source_opportunity_id"], name: "index_projects_on_source_opportunity_id"
  end

  create_table "qa_reports", force: :cascade do |t|
    t.integer "attempt_number", default: 1, null: false
    t.bigint "autonomous_build_id", null: false
    t.jsonb "checks_payload", default: {}, null: false
    t.datetime "created_at", null: false
    t.jsonb "findings", default: [], null: false
    t.bigint "generation_id"
    t.integer "kind", default: 0, null: false
    t.bigint "milestone_id"
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["autonomous_build_id"], name: "index_qa_reports_on_autonomous_build_id"
    t.index ["milestone_id"], name: "index_qa_reports_on_milestone_id"
  end

  create_table "railway_connections", force: :cascade do |t|
    t.text "access_token"
    t.datetime "access_token_expires_at"
    t.string "account_name"
    t.datetime "created_at", null: false
    t.string "external_account_id", null: false
    t.text "refresh_token"
    t.datetime "revoked_at"
    t.string "scope"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["user_id", "external_account_id"], name: "index_railway_connections_on_user_and_account", unique: true
    t.index ["user_id"], name: "index_railway_connections_on_user_id"
  end

  create_table "showcase_videos", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description", null: false
    t.integer "position", default: 0, null: false
    t.boolean "published", default: false, null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.string "youtube_url", null: false
    t.index ["published", "position"], name: "index_showcase_videos_on_published_and_position"
  end

  create_table "site_settings", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.boolean "privacy_mode", default: false, null: false
    t.datetime "updated_at", null: false
  end

  create_table "terms_acceptances", force: :cascade do |t|
    t.datetime "accepted_at", null: false
    t.datetime "created_at", null: false
    t.integer "kind", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["user_id", "kind"], name: "index_terms_acceptances_on_user_id_and_kind", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.string "business_name"
    t.datetime "created_at", null: false
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "full_name", default: "", null: false
    t.boolean "profile_private", default: false, null: false
    t.datetime "remember_created_at"
    t.datetime "reset_password_sent_at"
    t.string "reset_password_token"
    t.integer "role", default: 0, null: false
    t.datetime "terms_accepted_at"
    t.string "terms_version"
    t.string "time_zone", default: "Pacific Time (US & Canada)", null: false
    t.datetime "updated_at", null: false
    t.string "username", null: false
    t.string "website_url"
    t.index "lower((username)::text)", name: "index_users_on_lower_username", unique: true
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.index ["role"], name: "index_users_on_role"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "ai_generations", "projects"
  add_foreign_key "ai_generations", "users"
  add_foreign_key "autonomous_builds", "ai_generations", column: "project_plan_generation_id"
  add_foreign_key "autonomous_builds", "ai_generations", column: "requirements_generation_id"
  add_foreign_key "autonomous_builds", "milestones", column: "current_milestone_id"
  add_foreign_key "autonomous_builds", "projects"
  add_foreign_key "benchmark_briefs", "ai_generations", column: "generation_id"
  add_foreign_key "benchmark_briefs", "autonomous_builds"
  add_foreign_key "build_environments", "autonomous_builds"
  add_foreign_key "change_request_notes", "change_requests"
  add_foreign_key "change_request_notes", "project_notes"
  add_foreign_key "change_requests", "projects"
  add_foreign_key "change_requests", "users"
  add_foreign_key "coding_agent_runs", "ai_generations"
  add_foreign_key "coding_agent_runs", "build_environments"
  add_foreign_key "coding_agent_runs", "milestones"
  add_foreign_key "deployments", "autonomous_builds"
  add_foreign_key "feedbacks", "users"
  add_foreign_key "github_installations", "users"
  add_foreign_key "github_repositories", "github_installations"
  add_foreign_key "github_repositories", "projects"
  add_foreign_key "milestone_comments", "milestones"
  add_foreign_key "milestone_comments", "users"
  add_foreign_key "milestone_items", "milestones"
  add_foreign_key "milestones", "projects"
  add_foreign_key "notifications", "project_activities"
  add_foreign_key "notifications", "projects"
  add_foreign_key "notifications", "users"
  add_foreign_key "project_activities", "projects"
  add_foreign_key "project_activities", "users"
  add_foreign_key "project_applications", "projects", column: "opportunity_id"
  add_foreign_key "project_applications", "projects", column: "participant_project_id"
  add_foreign_key "project_applications", "users"
  add_foreign_key "project_memberships", "projects"
  add_foreign_key "project_memberships", "users"
  add_foreign_key "project_notes", "projects"
  add_foreign_key "project_notes", "users"
  add_foreign_key "project_secrets", "projects"
  add_foreign_key "project_subscriptions", "projects"
  add_foreign_key "projects", "projects", column: "source_opportunity_id"
  add_foreign_key "projects", "users", column: "creator_id"
  add_foreign_key "qa_reports", "ai_generations", column: "generation_id"
  add_foreign_key "qa_reports", "autonomous_builds"
  add_foreign_key "qa_reports", "milestones"
  add_foreign_key "railway_connections", "users"
  add_foreign_key "terms_acceptances", "users"
end
