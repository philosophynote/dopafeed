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

ActiveRecord::Schema[8.1].define(version: 2026_12_18_000000) do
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

  create_table "app_settings", force: :cascade do |t|
    t.boolean "judgments_enabled", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "article_judgments", force: :cascade do |t|
    t.integer "article_id", null: false
    t.float "originality"
    t.float "depth"
    t.float "practicality"
    t.float "evidence"
    t.float "insight"
    t.float "applicability"
    t.string "model"
    t.integer "input_tokens"
    t.float "cost"
    t.datetime "judged_at"
    t.datetime "failed_at"
    t.string "error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.float "closeness"
    t.float "novelty"
    t.float "primary_source"
    t.float "usable_now"
    t.float "timeliness"
    t.float "spread"
    t.index ["article_id"], name: "index_article_judgments_on_article_id", unique: true
  end

  create_table "article_tags", force: :cascade do |t|
    t.integer "article_id", null: false
    t.integer "tag_id", null: false
    t.datetime "created_at", null: false
    t.index ["article_id", "tag_id"], name: "index_article_tags_on_article_id_and_tag_id", unique: true
    t.index ["tag_id"], name: "index_article_tags_on_tag_id"
  end

  create_table "articles", force: :cascade do |t|
    t.integer "feed_id", null: false
    t.string "title", null: false
    t.string "url", null: false
    t.text "summary"
    t.datetime "published_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "guid"
    t.text "content"
    t.datetime "liked_at"
    t.datetime "bookmarked_at"
    t.datetime "content_fetched_at"
    t.string "content_error"
    t.datetime "summary_failed_at"
    t.string "summary_error"
    t.datetime "dismissed_at"
    t.string "image_url"
    t.datetime "comments_failed_at"
    t.string "comments_error"
    t.datetime "comments_requested_at"
    t.index ["bookmarked_at"], name: "index_articles_on_bookmarked_at"
    t.index ["dismissed_at"], name: "index_articles_on_dismissed_at"
    t.index ["feed_id", "guid"], name: "index_articles_on_feed_id_and_guid", unique: true
    t.index ["feed_id"], name: "index_articles_on_feed_id"
    t.index ["liked_at"], name: "index_articles_on_liked_at"
    t.index ["published_at"], name: "index_articles_on_published_at"
    t.index ["url"], name: "index_articles_on_url", unique: true
  end

  create_table "claude_api_calls", force: :cascade do |t|
    t.string "purpose", null: false
    t.string "model", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_claude_api_calls_on_created_at"
  end

  create_table "daily_goals", force: :cascade do |t|
    t.date "day", null: false
    t.datetime "achieved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "chest_opened_at"
    t.index ["day"], name: "index_daily_goals_on_day", unique: true
  end

  create_table "feeds", force: :cascade do |t|
    t.string "title", null: false
    t.string "url", null: false
    t.string "site_url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "last_fetched_at"
    t.string "last_error"
    t.string "etag"
    t.string "last_modified"
    t.boolean "import_past", default: false, null: false
    t.index ["url"], name: "index_feeds_on_url", unique: true
  end

  create_table "passkeys", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "external_id", null: false
    t.text "public_key", null: false
    t.integer "sign_count", default: 0, null: false
    t.string "name", null: false
    t.datetime "last_used_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["external_id"], name: "index_passkeys_on_external_id", unique: true
    t.index ["user_id"], name: "index_passkeys_on_user_id"
  end

  create_table "persona_comments", force: :cascade do |t|
    t.integer "article_id", null: false
    t.string "persona_id", null: false
    t.text "body"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "failed_at"
    t.string "error"
    t.datetime "shown_at"
    t.boolean "written_for_voice", default: false, null: false
    t.datetime "speech_requested_at"
    t.datetime "speech_failed_at"
    t.string "speech_error"
    t.boolean "speech_chunked", default: false, null: false
    t.datetime "queued_at"
    t.index ["article_id", "persona_id"], name: "index_persona_comments_on_article_id_and_persona_id", unique: true
    t.index ["article_id"], name: "index_persona_comments_on_article_id"
  end

  create_table "personas", force: :cascade do |t|
    t.string "slug", null: false
    t.string "name", null: false
    t.string "title", null: false
    t.string "color", null: false
    t.string "description", null: false
    t.text "system_prompt", null: false
    t.boolean "enabled", default: true, null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "voice_model"
    t.string "voice_name"
    t.string "voice_credit"
    t.index ["slug"], name: "index_personas_on_slug", unique: true
  end

  create_table "purged_articles", force: :cascade do |t|
    t.integer "feed_id", null: false
    t.string "guid"
    t.string "url", null: false
    t.string "reason", null: false
    t.datetime "purged_at", null: false
    t.index ["feed_id", "guid"], name: "index_purged_articles_on_feed_id_and_guid", unique: true
    t.index ["url"], name: "index_purged_articles_on_url", unique: true
  end

  create_table "push_subscriptions", force: :cascade do |t|
    t.string "endpoint", null: false
    t.string "p256dh", null: false
    t.string "auth", null: false
    t.string "user_agent"
    t.date "digest_sent_on"
    t.date "streak_warning_sent_on"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["endpoint"], name: "index_push_subscriptions_on_endpoint", unique: true
  end

  create_table "readings", force: :cascade do |t|
    t.integer "article_id", null: false
    t.datetime "opened_at", null: false
    t.datetime "returned_at"
    t.datetime "completed_at"
    t.string "tier"
    t.text "note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["article_id"], name: "index_readings_on_article_id", unique: true
    t.index ["completed_at"], name: "index_readings_on_completed_at"
  end

  create_table "sessions", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "speech_calls", force: :cascade do |t|
    t.string "model", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_speech_calls_on_created_at"
  end

  create_table "tags", force: :cascade do |t|
    t.string "name", null: false
    t.string "key", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_tags_on_key", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.string "email_address", null: false
    t.string "password_digest", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "webauthn_id", null: false
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
    t.index ["webauthn_id"], name: "index_users_on_webauthn_id", unique: true
  end

  create_table "webauthn_challenges", force: :cascade do |t|
    t.string "challenge", null: false
    t.string "purpose", null: false
    t.string "holder", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.index ["expires_at"], name: "index_webauthn_challenges_on_expires_at"
    t.index ["holder", "purpose"], name: "index_webauthn_challenges_on_holder_and_purpose"
  end

  create_table "weekly_comments", force: :cascade do |t|
    t.date "week_start", null: false
    t.text "body"
    t.string "model"
    t.datetime "failed_at"
    t.string "error"
    t.string "job_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["week_start"], name: "index_weekly_comments_on_week_start", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "article_judgments", "articles", on_delete: :cascade
  add_foreign_key "article_tags", "articles", on_delete: :cascade
  add_foreign_key "article_tags", "tags", on_delete: :cascade
  add_foreign_key "articles", "feeds"
  add_foreign_key "passkeys", "users"
  add_foreign_key "persona_comments", "articles", on_delete: :cascade
  add_foreign_key "purged_articles", "feeds", on_delete: :cascade
  add_foreign_key "readings", "articles"
  add_foreign_key "sessions", "users"
end
