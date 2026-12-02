-- VietOCR Studio – schema khởi tạo (tham chiếu cho Alembic migration 0001)
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

CREATE TYPE user_role AS ENUM ('admin','reviewer','operator','viewer');
CREATE TYPE doc_status AS ENUM ('uploaded','processing','ready','failed');
CREATE TYPE review_status AS ENUM ('unreviewed','in_review','approved');
CREATE TYPE run_status AS ENUM ('queued','running','done','failed','cancelled');
CREATE TYPE line_status AS ENUM ('unreviewed','edited','confirmed','deleted');
CREATE TYPE line_source AS ENUM ('ocr','vlm','manual');
CREATE TYPE edit_action AS ENUM ('text','polygon','delete','restore','merge','split','reorder','confirm');
CREATE TYPE engine_kind AS ENUM ('detect','recognize','vlm');

CREATE TABLE users (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email TEXT NOT NULL UNIQUE,
  password_hash TEXT NOT NULL,
  display_name TEXT NOT NULL,
  role user_role NOT NULL DEFAULT 'operator',
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE projects (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL,
  description TEXT,
  owner_id UUID NOT NULL REFERENCES users(id),
  default_profile TEXT NOT NULL DEFAULT 'balanced',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE documents (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id UUID NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  filename TEXT NOT NULL,
  mime_type TEXT NOT NULL,
  file_key TEXT NOT NULL,
  sha256 CHAR(64) NOT NULL,
  page_count INT NOT NULL DEFAULT 0,
  doc_type TEXT,
  status doc_status NOT NULL DEFAULT 'uploaded',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_documents_project ON documents(project_id);

CREATE TABLE pages (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  document_id UUID NOT NULL REFERENCES documents(id) ON DELETE CASCADE,
  page_no INT NOT NULL,
  image_key TEXT NOT NULL,
  width INT NOT NULL,
  height INT NOT NULL,
  dpi INT,
  review_status review_status NOT NULL DEFAULT 'unreviewed',
  approved_by UUID REFERENCES users(id),
  approved_at TIMESTAMPTZ,
  version INT NOT NULL DEFAULT 1,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (document_id, page_no)
);

CREATE TABLE ocr_runs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  document_id UUID NOT NULL REFERENCES documents(id) ON DELETE CASCADE,
  profile TEXT NOT NULL,
  engine_versions JSONB NOT NULL DEFAULT '{}',
  params JSONB NOT NULL DEFAULT '{}',
  status run_status NOT NULL DEFAULT 'queued',
  benchmark_run_id UUID,
  started_at TIMESTAMPTZ,
  finished_at TIMESTAMPTZ,
  created_by UUID REFERENCES users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_runs_document ON ocr_runs(document_id, created_at DESC);

CREATE TABLE page_results (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  run_id UUID NOT NULL REFERENCES ocr_runs(id) ON DELETE CASCADE,
  page_id UUID NOT NULL REFERENCES pages(id) ON DELETE CASCADE,
  status run_status NOT NULL DEFAULT 'queued',
  preprocessed_key TEXT,
  transform JSONB,                       -- ma trận quy đổi tọa độ 3x3
  duration_ms JSONB NOT NULL DEFAULT '{}',
  error TEXT,
  attempts INT NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (run_id, page_id)
);

CREATE TABLE ocr_lines (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  page_result_id UUID NOT NULL REFERENCES page_results(id) ON DELETE CASCADE,
  idx INT NOT NULL,
  polygon JSONB NOT NULL,
  bbox JSONB NOT NULL,
  text_original TEXT NOT NULL,
  text_corrected TEXT,
  confidence REAL,
  engine TEXT NOT NULL,
  source line_source NOT NULL DEFAULT 'ocr',
  line_status line_status NOT NULL DEFAULT 'unreviewed',
  is_manual BOOLEAN NOT NULL DEFAULT false,
  orig_polygon JSONB,
  block_id INT,
  para_id INT,
  meta JSONB NOT NULL DEFAULT '{}',      -- suspect_tokens, alt_text, ...
  version INT NOT NULL DEFAULT 1,        -- khóa lạc quan cho If-Match
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (page_result_id, idx) DEFERRABLE INITIALLY DEFERRED
);
CREATE INDEX ix_lines_status ON ocr_lines(page_result_id, line_status);
CREATE INDEX ix_lines_conf ON ocr_lines(confidence);

-- text_original bất biến
CREATE OR REPLACE FUNCTION forbid_text_original_update() RETURNS trigger AS $$
BEGIN
  IF NEW.text_original IS DISTINCT FROM OLD.text_original THEN
    RAISE EXCEPTION 'text_original is immutable';
  END IF;
  RETURN NEW;
END $$ LANGUAGE plpgsql;
CREATE TRIGGER trg_text_original_immutable BEFORE UPDATE ON ocr_lines
  FOR EACH ROW EXECUTE FUNCTION forbid_text_original_update();

CREATE TABLE line_edits (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  line_id UUID NOT NULL REFERENCES ocr_lines(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES users(id),
  action edit_action NOT NULL,
  before JSONB,
  after JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_edits_line ON line_edits(line_id, created_at);
-- append-only
CREATE OR REPLACE FUNCTION forbid_edit_mutation() RETURNS trigger AS $$
BEGIN RAISE EXCEPTION 'line_edits is append-only'; END $$ LANGUAGE plpgsql;
CREATE TRIGGER trg_edits_append_only BEFORE UPDATE OR DELETE ON line_edits
  FOR EACH ROW EXECUTE FUNCTION forbid_edit_mutation();

CREATE TABLE page_metrics (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  page_result_id UUID NOT NULL UNIQUE REFERENCES page_results(id) ON DELETE CASCADE,
  cer REAL, wer REAL, cer_e2e REAL, wer_e2e REAL, cer_no_diacritics REAL,
  tone_error_rate REAL, accent_error_rate REAL,
  exact_line_rate REAL, edited_line_rate REAL,
  det_precision REAL, det_recall REAL, det_f1 REAL, det_f1_iou75 REAL,
  n_chars_gt INT NOT NULL, n_words_gt INT NOT NULL, n_lines_gt INT NOT NULL,
  error_breakdown JSONB,                 -- {sub,del,ins, char_err, tone_err, accent_err}
  confusions JSONB,                      -- ma trận nhầm dấu
  confusable_pairs JSONB,                -- top cặp nhầm ký tự/âm tiết
  calibration_bins JSONB,
  review_seconds INT,
  metric_version TEXT NOT NULL,
  computed_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE benchmark_sets (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL,
  description TEXT,
  snapshot JSONB NOT NULL,               -- đóng băng GT: [{page_id, lines:[{polygon,text}]}]
  created_by UUID REFERENCES users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE benchmark_runs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  set_id UUID NOT NULL REFERENCES benchmark_sets(id) ON DELETE CASCADE,
  profiles JSONB NOT NULL,
  status run_status NOT NULL DEFAULT 'queued',
  summary JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  finished_at TIMESTAMPTZ
);

CREATE TABLE engine_configs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL UNIQUE,
  kind engine_kind NOT NULL,
  config JSONB NOT NULL,
  enabled BOOLEAN NOT NULL DEFAULT true
);

CREATE TABLE export_jobs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  document_id UUID REFERENCES documents(id) ON DELETE CASCADE,
  project_id UUID REFERENCES projects(id) ON DELETE CASCADE,
  kind TEXT NOT NULL,                    -- txt|docx|pdf|json|hocr|alto|finetune_vietocr|finetune_paddle
  params JSONB NOT NULL DEFAULT '{}',
  status run_status NOT NULL DEFAULT 'queued',
  file_key TEXT,
  error TEXT,
  created_by UUID REFERENCES users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE page_review_sessions (       -- đo thời gian duyệt
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  page_id UUID NOT NULL REFERENCES pages(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES users(id),
  opened_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  closed_at TIMESTAMPTZ,
  active_seconds INT NOT NULL DEFAULT 0
);
