-- 0072: Recruitment & referrals. A manager raises a candidate requirement;
-- MD approves; HR writes the JD and publishes it; employees refer candidates
-- against published openings. When the referred candidate completes the
-- Phase-3 onboarding validation, the referral bonus becomes due.

CREATE TABLE IF NOT EXISTS job_requisitions (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  workspace_id uuid NOT NULL REFERENCES client_workspaces(id),
  org_id      uuid NOT NULL,
  title       text NOT NULL,
  division_id uuid REFERENCES organizations(id) ON DELETE SET NULL,
  positions   integer NOT NULL DEFAULT 1,
  employment_type text NOT NULL DEFAULT 'full_time',
  min_experience_years integer NOT NULL DEFAULT 0,
  location    text NOT NULL DEFAULT '',
  skills      text[] NOT NULL DEFAULT '{}',
  summary     text NOT NULL DEFAULT '',
  status      text NOT NULL DEFAULT 'pending_md',
  -- pending_md → approved / rejected (MD) → open (HR published) → filled / closed
  jd          text NOT NULL DEFAULT '',
  published   boolean NOT NULL DEFAULT false,
  md_decided_by uuid REFERENCES users(id) ON DELETE SET NULL,
  md_decided_at timestamptz,
  md_comment  text NOT NULL DEFAULT '',
  created_by  uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS job_requisitions_ws_status ON job_requisitions(workspace_id, status);

CREATE TABLE IF NOT EXISTS job_referrals (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  workspace_id uuid NOT NULL REFERENCES client_workspaces(id),
  org_id      uuid NOT NULL,
  requisition_id uuid NOT NULL REFERENCES job_requisitions(id) ON DELETE CASCADE,
  referrer_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  candidate_name  text NOT NULL,
  candidate_email text NOT NULL DEFAULT '',
  candidate_phone text NOT NULL DEFAULT '',
  current_company text NOT NULL DEFAULT '',
  relation    text NOT NULL DEFAULT '',
  notice_period_days integer,
  resume_file_key text NOT NULL DEFAULT '',
  resume_file_name text NOT NULL DEFAULT '',
  status      text NOT NULL DEFAULT 'submitted',
  -- submitted → screening → shortlisted → interviewing → selected → onboarded | rejected
  hr_note     text NOT NULL DEFAULT '',
  referral_bonus numeric(12,2) NOT NULL DEFAULT 0,
  bonus_status text NOT NULL DEFAULT 'none', -- none | due | paid
  decided_by  uuid REFERENCES users(id) ON DELETE SET NULL,
  decided_at  timestamptz,
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS job_referrals_ws ON job_referrals(workspace_id, requisition_id);
CREATE INDEX IF NOT EXISTS job_referrals_referrer ON job_referrals(referrer_id);

-- Grant the "referrals" menu to every role that already has a menus array.
UPDATE roles SET menus = menus || '["referrals"]'::jsonb
WHERE menus IS NOT NULL AND NOT (menus @> '["referrals"]'::jsonb);
