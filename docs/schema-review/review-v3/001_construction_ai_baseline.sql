-- Construction AI | Fresh Supabase development database baseline | 2026-12-16
-- NOT an in-place migration. Apply only to an empty development database.
-- Supabase Auth owns authentication; never create passwords in public tables.
-- Public schema tables use RLS; tenant bootstrap/invitations require a trusted server workflow.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS citext;

CREATE TABLE public.organizations (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), name text NOT NULL CHECK (length(btrim(name))>0), slug citext NOT NULL UNIQUE,
 status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','suspended','closed')),
 timezone text NOT NULL DEFAULT 'America/New_York', currency_code char(3) NOT NULL DEFAULT 'USD',
 settings jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(settings)='object'),
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.employees (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 display_name text NOT NULL CHECK (length(btrim(display_name))>0), first_name text, last_name text,
 work_email citext, phone text, job_title_code text, status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','inactive')),
 hired_on date, terminated_on date, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(org_id,id)
);
CREATE TABLE public.organization_memberships (
 org_id uuid NOT NULL REFERENCES public.organizations(id), auth_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
 employee_id uuid, role text NOT NULL DEFAULT 'employee' CHECK (role IN ('owner','admin','manager','bookkeeper','employee','viewer')),
 status text NOT NULL DEFAULT 'invited' CHECK (status IN ('invited','active','suspended','revoked')),
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(org_id,auth_user_id), FOREIGN KEY(org_id,employee_id) REFERENCES public.employees(org_id,id)
);
CREATE INDEX idx_memberships_user ON public.organization_memberships(auth_user_id,status);

-- SECURITY DEFINER functions read membership without recursive membership RLS evaluation.
-- They do not allow users to select an arbitrary tenant: membership is checked against auth.uid().
CREATE SCHEMA IF NOT EXISTS private;
CREATE OR REPLACE FUNCTION private.is_org_member(p_org uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path = '' AS $$ SELECT EXISTS(SELECT 1 FROM public.organization_memberships m JOIN public.organizations o ON o.id=m.org_id LEFT JOIN public.employees e ON e.org_id=m.org_id AND e.id=m.employee_id
 WHERE m.org_id=p_org AND m.auth_user_id=(SELECT auth.uid()) AND m.status='active' AND o.status='active' AND (m.employee_id IS NULL OR e.status='active')) $$;
CREATE OR REPLACE FUNCTION private.has_org_role(p_org uuid, p_roles text[]) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path = '' AS $$ SELECT EXISTS(SELECT 1 FROM public.organization_memberships m JOIN public.organizations o ON o.id=m.org_id LEFT JOIN public.employees e ON e.org_id=m.org_id AND e.id=m.employee_id
 WHERE m.org_id=p_org AND m.auth_user_id=(SELECT auth.uid()) AND m.status='active' AND o.status='active' AND (m.employee_id IS NULL OR e.status='active') AND m.role=ANY(p_roles)) $$;
REVOKE ALL ON FUNCTION private.is_org_member(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION private.has_org_role(uuid,text[]) FROM PUBLIC;
GRANT USAGE ON SCHEMA private TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_org_member(uuid),private.has_org_role(uuid,text[]) TO authenticated;

-- External organizations are business accounts, not tenant organizations.
CREATE TABLE public.accounts (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 name text NOT NULL CHECK(length(btrim(name))>0), legal_name text, email citext, phone text, website text,
 address_line1 text, address_line2 text, city text, region text, postal_code text, country_code char(2) DEFAULT 'US',
 notes text, status text NOT NULL DEFAULT 'active' CHECK(status IN ('active','inactive','blocked')),
 deleted_at timestamptz, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE(org_id,id)
);
CREATE INDEX idx_accounts_name ON public.accounts(org_id,lower(name));
CREATE TABLE public.account_roles (
 org_id uuid NOT NULL, account_id uuid NOT NULL, role_code text NOT NULL,
 PRIMARY KEY(org_id,account_id,role_code), FOREIGN KEY(org_id,account_id) REFERENCES public.accounts(org_id,id) ON DELETE CASCADE
);
CREATE TABLE public.contacts (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 first_name text, last_name text, display_name text, email citext, phone text, mobile text,
 job_title text, notes text, status text NOT NULL DEFAULT 'active' CHECK(status IN ('active','inactive')),
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE(org_id,id)
);
-- A contact may be associated with multiple customers or vendors.
CREATE TABLE public.account_contacts (
 org_id uuid NOT NULL, account_id uuid NOT NULL, contact_id uuid NOT NULL, relationship_code text,
 is_primary boolean NOT NULL DEFAULT false, created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(org_id,account_id,contact_id),
 FOREIGN KEY(org_id,account_id) REFERENCES public.accounts(org_id,id) ON DELETE CASCADE,
 FOREIGN KEY(org_id,contact_id) REFERENCES public.contacts(org_id,id) ON DELETE CASCADE
);
CREATE UNIQUE INDEX uq_account_primary_contact ON public.account_contacts(org_id,account_id) WHERE is_primary;
CREATE TABLE public.projects (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 project_number text NOT NULL, name text NOT NULL CHECK(length(btrim(name))>0), customer_account_id uuid NOT NULL,
 manager_employee_id uuid, project_type_code text,
 status_code text NOT NULL DEFAULT 'planned', site_address text, description text,
 contract_value numeric(14,2), budget_cost numeric(14,2), start_date date, end_date date,
 deleted_at timestamptz, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(org_id,id), UNIQUE(org_id,project_number),
 FOREIGN KEY(org_id,customer_account_id) REFERENCES public.accounts(org_id,id),
 FOREIGN KEY(org_id,manager_employee_id) REFERENCES public.employees(org_id,id),
 CHECK(end_date IS NULL OR start_date IS NULL OR end_date>=start_date)
);
CREATE INDEX idx_projects_customer ON public.projects(org_id,customer_account_id);
CREATE INDEX idx_projects_status ON public.projects(org_id,status_code);
CREATE TABLE public.project_employees (
 org_id uuid NOT NULL, project_id uuid NOT NULL, employee_id uuid NOT NULL, role_code text, assigned_on date, released_on date,
 PRIMARY KEY(org_id,project_id,employee_id), FOREIGN KEY(org_id,project_id) REFERENCES public.projects(org_id,id),
 FOREIGN KEY(org_id,employee_id) REFERENCES public.employees(org_id,id)
);
CREATE TABLE public.project_contacts (
 org_id uuid NOT NULL, project_id uuid NOT NULL, contact_id uuid NOT NULL, role_code text,
 PRIMARY KEY(org_id,project_id,contact_id), FOREIGN KEY(org_id,project_id) REFERENCES public.projects(org_id,id),
 FOREIGN KEY(org_id,contact_id) REFERENCES public.contacts(org_id,id)
);
CREATE TABLE public.project_accounts (
 org_id uuid NOT NULL, project_id uuid NOT NULL, account_id uuid NOT NULL,
 relationship_code text NOT NULL CHECK(relationship_code IN ('supplier','subcontractor','general_contractor','architect','engineer','consultant','partner','other')),
 PRIMARY KEY(org_id,project_id,account_id,relationship_code),
 FOREIGN KEY(org_id,project_id) REFERENCES public.projects(org_id,id) ON DELETE CASCADE,
 FOREIGN KEY(org_id,account_id) REFERENCES public.accounts(org_id,id)
);
CREATE TABLE public.supplier_accounts (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 supplier_id uuid NOT NULL, account_label text NOT NULL, external_account_ref text,
 payment_terms_code text, status text NOT NULL DEFAULT 'active' CHECK(status IN ('active','on_hold','closed')),
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE(org_id,id),
 FOREIGN KEY(org_id,supplier_id) REFERENCES public.accounts(org_id,id)
);
CREATE TABLE public.project_aliases (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 supplier_account_id uuid, project_id uuid NOT NULL, alias_text text NOT NULL CHECK(length(btrim(alias_text))>0),
 normalized_alias text GENERATED ALWAYS AS (lower(btrim(regexp_replace(alias_text,'[[:space:]]+',' ','g')))) STORED,
 status text NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','approved','archived')),
 approved_by uuid, approved_at timestamptz, created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(org_id,id),
 FOREIGN KEY(org_id,supplier_account_id) REFERENCES public.supplier_accounts(org_id,id),
 FOREIGN KEY(org_id,project_id) REFERENCES public.projects(org_id,id),
 FOREIGN KEY(org_id,approved_by) REFERENCES public.organization_memberships(org_id,auth_user_id),
 CHECK((status = 'approved' AND approved_by IS NOT NULL AND approved_at IS NOT NULL) OR (status <> 'approved' AND approved_by IS NULL AND approved_at IS NULL))
);
CREATE UNIQUE INDEX uq_approved_alias ON public.project_aliases(org_id,coalesce(supplier_account_id,'00000000-0000-0000-0000-000000000000'::uuid),normalized_alias) WHERE status='approved';

-- Proposal is a sales/bid record; a project is optional until awarded.
CREATE TABLE public.proposals (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 proposal_number text NOT NULL, title text NOT NULL CHECK(length(btrim(title))>0),
 customer_account_id uuid NOT NULL, primary_contact_id uuid, project_id uuid,
 proposal_type_code text, status_code text NOT NULL DEFAULT 'draft', loss_reason_code text,
 site_address text, scope_summary text, exclusions text, assumptions text,
 bid_due_at timestamptz, submitted_at timestamptz, decided_at timestamptz,
 owner_employee_id uuid, deleted_at timestamptz,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(org_id,id), UNIQUE(org_id,proposal_number),
 FOREIGN KEY(org_id,customer_account_id) REFERENCES public.accounts(org_id,id),
 FOREIGN KEY(org_id,primary_contact_id) REFERENCES public.contacts(org_id,id),
 FOREIGN KEY(org_id,project_id) REFERENCES public.projects(org_id,id),
 FOREIGN KEY(org_id,owner_employee_id) REFERENCES public.employees(org_id,id)
);
CREATE INDEX idx_proposals_customer ON public.proposals(org_id,customer_account_id,status_code);
CREATE TABLE public.proposal_contacts (
 org_id uuid NOT NULL, proposal_id uuid NOT NULL, contact_id uuid NOT NULL, role_code text,
 PRIMARY KEY(org_id,proposal_id,contact_id), FOREIGN KEY(org_id,proposal_id) REFERENCES public.proposals(org_id,id),
 FOREIGN KEY(org_id,contact_id) REFERENCES public.contacts(org_id,id)
);

CREATE TABLE public.documents (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 storage_bucket text NOT NULL DEFAULT 'private-documents', storage_key text NOT NULL,
 original_filename text, mime_type text, size_bytes bigint CHECK(size_bytes>=0), sha256 char(64),
 document_type_code text NOT NULL DEFAULT 'other', source_code text NOT NULL DEFAULT 'upload',
 uploaded_by uuid, created_at timestamptz NOT NULL DEFAULT now(), deleted_at timestamptz,
 UNIQUE(org_id,id), UNIQUE(org_id,storage_bucket,storage_key),
 FOREIGN KEY(org_id,uploaded_by) REFERENCES public.organization_memberships(org_id,auth_user_id)
);
CREATE INDEX idx_documents_hash ON public.documents(org_id,sha256);
CREATE TABLE public.document_links (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 document_id uuid NOT NULL, proposal_id uuid, project_id uuid, account_id uuid,
 purpose_code text NOT NULL DEFAULT 'supporting', created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(org_id,id),
 FOREIGN KEY(org_id,document_id) REFERENCES public.documents(org_id,id),
 FOREIGN KEY(org_id,proposal_id) REFERENCES public.proposals(org_id,id),
 FOREIGN KEY(org_id,project_id) REFERENCES public.projects(org_id,id),
 FOREIGN KEY(org_id,account_id) REFERENCES public.accounts(org_id,id),
 CHECK(num_nonnulls(proposal_id,project_id,account_id)=1)
);
CREATE TABLE public.document_extractions (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 document_id uuid NOT NULL, kind text NOT NULL CHECK(kind IN ('invoice','receipt','plan_analysis','material_takeoff','other')),
 provider text, model text, prompt_version text, status text NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','running','succeeded','failed','needs_review')),
 raw_output jsonb, confidence numeric(4,3) CHECK(confidence BETWEEN 0 AND 1), error text,
 created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(org_id,id),
 FOREIGN KEY(org_id,document_id) REFERENCES public.documents(org_id,id)
);

CREATE TABLE public.cost_codes (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 code text NOT NULL, name text NOT NULL, category_code text NOT NULL DEFAULT 'material', active boolean NOT NULL DEFAULT true,
 UNIQUE(org_id,id), UNIQUE(org_id,code)
);
CREATE TABLE public.materials (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 name text NOT NULL, description text, category_code text, base_unit_code text NOT NULL,
 default_unit_cost numeric(14,4) CHECK(default_unit_cost>=0), active boolean NOT NULL DEFAULT true,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE(org_id,id)
);
CREATE TABLE public.supplier_materials (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 material_id uuid NOT NULL, supplier_account_id uuid NOT NULL, supplier_sku text, supplier_description text,
 purchase_unit_code text, units_per_base_unit numeric(14,4) CHECK(units_per_base_unit>0),
 last_unit_price numeric(14,4) CHECK(last_unit_price>=0), updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE(org_id,id),
 FOREIGN KEY(org_id,material_id) REFERENCES public.materials(org_id,id),
 FOREIGN KEY(org_id,supplier_account_id) REFERENCES public.supplier_accounts(org_id,id)
);
CREATE TABLE public.estimates (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 proposal_id uuid, project_id uuid, estimate_name text NOT NULL, version integer NOT NULL DEFAULT 1 CHECK(version>0),
 status text NOT NULL DEFAULT 'draft' CHECK(status IN ('draft','review','approved','superseded','rejected')),
 markup_pct numeric(8,4) NOT NULL DEFAULT 0 CHECK(markup_pct>=0), contingency_pct numeric(8,4) NOT NULL DEFAULT 0 CHECK(contingency_pct>=0), total_internal_cost numeric(14,2) NOT NULL DEFAULT 0 CHECK(total_internal_cost>=0),
 currency_code char(3) NOT NULL DEFAULT 'USD', created_by uuid,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE(org_id,id),
 FOREIGN KEY(org_id,proposal_id) REFERENCES public.proposals(org_id,id),
 FOREIGN KEY(org_id,project_id) REFERENCES public.projects(org_id,id),
 FOREIGN KEY(org_id,created_by) REFERENCES public.organization_memberships(org_id,auth_user_id),
 CHECK(proposal_id IS NOT NULL OR project_id IS NOT NULL), CHECK(proposal_id IS NULL OR project_id IS NULL)
);
CREATE UNIQUE INDEX uq_estimate_proposal_version ON public.estimates(org_id,proposal_id,estimate_name,version) WHERE proposal_id IS NOT NULL;
CREATE UNIQUE INDEX uq_estimate_project_version ON public.estimates(org_id,project_id,estimate_name,version) WHERE proposal_id IS NULL;
CREATE TABLE public.estimate_lines (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 estimate_id uuid NOT NULL, line_number integer NOT NULL CHECK(line_number>0),
 line_type_code text NOT NULL DEFAULT 'material', cost_code_id uuid, material_id uuid,
 description text NOT NULL, measured_quantity numeric(14,4) NOT NULL DEFAULT 0 CHECK(measured_quantity>=0),
 waste_pct numeric(8,4) NOT NULL DEFAULT 0 CHECK(waste_pct>=0),
 purchase_quantity numeric(14,4) NOT NULL CHECK(purchase_quantity>=0), unit_code text,
 unit_cost numeric(14,4) NOT NULL CHECK(unit_cost>=0),
 extended_cost numeric(14,2) GENERATED ALWAYS AS (round(purchase_quantity*unit_cost,2)) STORED,
 origin_code text NOT NULL DEFAULT 'manual' CHECK(origin_code IN ('manual','ai','imported')),
 extraction_id uuid, source_page integer CHECK(source_page>0), notes text,
 created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(org_id,id), UNIQUE(org_id,estimate_id,line_number),
 FOREIGN KEY(org_id,estimate_id) REFERENCES public.estimates(org_id,id) ON DELETE CASCADE,
 FOREIGN KEY(org_id,cost_code_id) REFERENCES public.cost_codes(org_id,id),
 FOREIGN KEY(org_id,material_id) REFERENCES public.materials(org_id,id),
 FOREIGN KEY(org_id,extraction_id) REFERENCES public.document_extractions(org_id,id)
);
CREATE TABLE public.proposal_versions (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 proposal_id uuid NOT NULL, version integer NOT NULL CHECK(version>0), estimate_id uuid,
 document_id uuid, status text NOT NULL DEFAULT 'draft' CHECK(status IN ('draft','issued','accepted','declined','superseded')),
 quoted_price numeric(14,2) CHECK(quoted_price>=0), internal_cost_total numeric(14,2) CHECK(internal_cost_total>=0),
 contingency_amount numeric(14,2) NOT NULL DEFAULT 0 CHECK(contingency_amount>=0), markup_amount numeric(14,2) NOT NULL DEFAULT 0 CHECK(markup_amount>=0),
 currency_code char(3) NOT NULL DEFAULT 'USD',
 issued_at timestamptz, accepted_at timestamptz, created_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(org_id,id), UNIQUE(org_id,proposal_id,version),
 FOREIGN KEY(org_id,proposal_id) REFERENCES public.proposals(org_id,id),
 FOREIGN KEY(org_id,estimate_id) REFERENCES public.estimates(org_id,id),
 FOREIGN KEY(org_id,document_id) REFERENCES public.documents(org_id,id)
);

-- Frozen initial awarded cost and price baseline, with copied line snapshots.
CREATE TABLE public.project_cost_baselines (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL, project_id uuid NOT NULL,
 proposal_id uuid NOT NULL, proposal_version_id uuid NOT NULL, estimate_id uuid NOT NULL,
 accepted_cost numeric(14,2) NOT NULL CHECK(accepted_cost>=0), accepted_price numeric(14,2) NOT NULL CHECK(accepted_price>=0),
 currency_code char(3) NOT NULL, accepted_at timestamptz NOT NULL DEFAULT now(), accepted_by uuid,
 UNIQUE(org_id,project_id), UNIQUE(org_id,id),
 FOREIGN KEY(org_id,project_id) REFERENCES public.projects(org_id,id),
 FOREIGN KEY(org_id,proposal_id) REFERENCES public.proposals(org_id,id),
 FOREIGN KEY(org_id,proposal_version_id) REFERENCES public.proposal_versions(org_id,id),
 FOREIGN KEY(org_id,estimate_id) REFERENCES public.estimates(org_id,id),
 FOREIGN KEY(org_id,accepted_by) REFERENCES public.organization_memberships(org_id,auth_user_id)
);
CREATE TABLE public.project_cost_baseline_lines (
 org_id uuid NOT NULL, baseline_id uuid NOT NULL, line_number integer NOT NULL, line_type_code text NOT NULL,
 description text NOT NULL, quantity numeric(14,4) NOT NULL, unit_code text, unit_cost numeric(14,4) NOT NULL,
 extended_cost numeric(14,2) NOT NULL, PRIMARY KEY(org_id,baseline_id,line_number),
 FOREIGN KEY(org_id,baseline_id) REFERENCES public.project_cost_baselines(org_id,id)
);
-- Preserve imported/source evidence separately from canonical expense records.
CREATE TABLE public.import_batches (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 source_code text NOT NULL, file_document_id uuid, status text NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','running','completed','failed')),
 started_at timestamptz NOT NULL DEFAULT now(), completed_at timestamptz, UNIQUE(org_id,id),
 FOREIGN KEY(org_id,file_document_id) REFERENCES public.documents(org_id,id)
);
CREATE TABLE public.source_transactions (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 import_batch_id uuid, source_code text NOT NULL, external_record_id text, raw_job_reference text,
 supplier_account_id uuid, document_id uuid, raw_payload jsonb NOT NULL DEFAULT '{}'::jsonb,
 source_fingerprint text, occurred_on date, created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(org_id,id),
 FOREIGN KEY(org_id,import_batch_id) REFERENCES public.import_batches(org_id,id),
 FOREIGN KEY(org_id,supplier_account_id) REFERENCES public.supplier_accounts(org_id,id),
 FOREIGN KEY(org_id,document_id) REFERENCES public.documents(org_id,id)
);
CREATE UNIQUE INDEX uq_source_external ON public.source_transactions(org_id,source_code,supplier_account_id,external_record_id) WHERE external_record_id IS NOT NULL;
CREATE TABLE public.supplier_expenses (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 supplier_id uuid NOT NULL, supplier_account_id uuid, invoice_number text, invoice_date date,
 description text, total_amount numeric(14,2) NOT NULL, currency_code char(3) NOT NULL DEFAULT 'USD',
 status text NOT NULL DEFAULT 'needs_review' CHECK(status IN ('draft','needs_review','approved','void')),
 project_id uuid, document_id uuid, reviewed_by uuid, reviewed_at timestamptz,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE(org_id,id),
 FOREIGN KEY(org_id,supplier_id) REFERENCES public.accounts(org_id,id),
 FOREIGN KEY(org_id,supplier_account_id) REFERENCES public.supplier_accounts(org_id,id),
 FOREIGN KEY(org_id,project_id) REFERENCES public.projects(org_id,id),
 FOREIGN KEY(org_id,document_id) REFERENCES public.documents(org_id,id),
 FOREIGN KEY(org_id,reviewed_by) REFERENCES public.organization_memberships(org_id,auth_user_id)
);
CREATE INDEX idx_expenses_project ON public.supplier_expenses(org_id,project_id);
CREATE UNIQUE INDEX uq_expense_invoice ON public.supplier_expenses(org_id,supplier_id,invoice_number) WHERE invoice_number IS NOT NULL AND status<>'void';
CREATE TABLE public.supplier_expense_lines (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 expense_id uuid NOT NULL, line_number integer NOT NULL CHECK(line_number>0), description text,
 quantity numeric(14,4), unit_code text, unit_cost numeric(14,4), amount numeric(14,2) NOT NULL,
 material_id uuid, cost_code_id uuid, project_id uuid, UNIQUE(org_id,id), UNIQUE(org_id,expense_id,line_number),
 FOREIGN KEY(org_id,expense_id) REFERENCES public.supplier_expenses(org_id,id) ON DELETE CASCADE,
 FOREIGN KEY(org_id,material_id) REFERENCES public.materials(org_id,id),
 FOREIGN KEY(org_id,cost_code_id) REFERENCES public.cost_codes(org_id,id),
 FOREIGN KEY(org_id,project_id) REFERENCES public.projects(org_id,id)
);
CREATE TABLE public.expense_source_links (
 org_id uuid NOT NULL, expense_id uuid NOT NULL, source_transaction_id uuid NOT NULL,
 match_method text NOT NULL DEFAULT 'manual' CHECK(match_method IN ('manual','exact','ai')),
 confidence numeric(4,3) CHECK(confidence BETWEEN 0 AND 1), approved_by uuid, created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(org_id,expense_id,source_transaction_id),
 FOREIGN KEY(org_id,expense_id) REFERENCES public.supplier_expenses(org_id,id),
 FOREIGN KEY(org_id,source_transaction_id) REFERENCES public.source_transactions(org_id,id),
 FOREIGN KEY(org_id,approved_by) REFERENCES public.organization_memberships(org_id,auth_user_id)
);
CREATE TABLE public.review_exceptions (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 exception_type text NOT NULL, severity text NOT NULL DEFAULT 'medium' CHECK(severity IN ('low','medium','high')),
 source_transaction_id uuid, expense_id uuid, proposal_id uuid, project_id uuid,
 details jsonb NOT NULL DEFAULT '{}'::jsonb, status text NOT NULL DEFAULT 'open' CHECK(status IN ('open','in_review','resolved','dismissed')),
 created_at timestamptz NOT NULL DEFAULT now(), resolved_at timestamptz, UNIQUE(org_id,id),
 FOREIGN KEY(org_id,source_transaction_id) REFERENCES public.source_transactions(org_id,id),
 FOREIGN KEY(org_id,expense_id) REFERENCES public.supplier_expenses(org_id,id),
 FOREIGN KEY(org_id,proposal_id) REFERENCES public.proposals(org_id,id),
 FOREIGN KEY(org_id,project_id) REFERENCES public.projects(org_id,id)
);
CREATE TABLE public.audit_events (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, org_id uuid NOT NULL REFERENCES public.organizations(id),
 actor_user_id uuid, action text NOT NULL, entity_type text NOT NULL, entity_id uuid,
 details jsonb NOT NULL DEFAULT '{}'::jsonb, created_at timestamptz NOT NULL DEFAULT now(),
 FOREIGN KEY(org_id,actor_user_id) REFERENCES public.organization_memberships(org_id,auth_user_id)
);
CREATE INDEX idx_audit_entity ON public.audit_events(org_id,entity_type,entity_id,created_at DESC);

-- System picklists, tenant additions/overrides, and tenant defaults.
CREATE TABLE public.picklist_definitions (
 list_key text PRIMARY KEY, label text NOT NULL,
 mode text NOT NULL CHECK(mode IN ('system','tenant_extend','tenant_override')),
 description text
);
INSERT INTO public.picklist_definitions(list_key,label,mode,description) VALUES
 ('project_type','Project type','tenant_extend','Contractor project classifications'),
 ('project_status','Project status','system','Project workflow states'),
 ('proposal_type','Proposal type','tenant_extend','Proposal categories'),
 ('proposal_status','Proposal status','system','Proposal workflow states'),
 ('proposal_loss_reason','Proposal loss reason','tenant_extend','Reasons for lost proposals'),
 ('job_title','Employee job title','tenant_extend','Employee job titles'),
 ('payment_terms','Payment terms','tenant_extend','Supplier account payment terms'),
 ('estimate_line_type','Estimate line type','system','Estimate line categories'),
 ('unit','Unit of measure','tenant_extend','Measurement units'),
 ('project_staff_role','Project staff role','tenant_extend','Project employee roles'),
 ('project_contact_role','Project contact role','tenant_extend','Project contact roles'),
 ('cost_code_category','Cost code category','system','Cost code categories'),
 ('document_type','Document type','system','Document classification'),
 ('account_role','Account classification','tenant_extend','Multi-valued account classifications'),
 ('contact_role','Contact role','tenant_extend','Contact relationship roles'),
 ('supplier_trade','Supplier trade','tenant_extend','Supplier and subcontractor trades'),
 ('document_purpose','Document purpose','system','Document link purposes')
ON CONFLICT(list_key) DO NOTHING;
CREATE TABLE public.picklist_values (
 list_key text NOT NULL REFERENCES public.picklist_definitions(list_key), code text NOT NULL, label text NOT NULL,
 sort_order integer NOT NULL DEFAULT 0, is_active boolean NOT NULL DEFAULT true,
 PRIMARY KEY(list_key,code)
);
CREATE TABLE public.tenant_picklist_values (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 list_key text NOT NULL REFERENCES public.picklist_definitions(list_key), code text NOT NULL, label text NOT NULL,
 sort_order integer NOT NULL DEFAULT 0, is_active boolean NOT NULL DEFAULT true,
 created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(org_id,id), UNIQUE(org_id,list_key,code)
);
CREATE TABLE public.tenant_picklist_overrides (
 org_id uuid NOT NULL REFERENCES public.organizations(id), list_key text NOT NULL, code text NOT NULL,
 label_override text, is_active boolean, sort_order integer,
 PRIMARY KEY(org_id,list_key,code), FOREIGN KEY(list_key,code) REFERENCES public.picklist_values(list_key,code)
);
CREATE TABLE public.tenant_field_defaults (
 org_id uuid NOT NULL REFERENCES public.organizations(id), field_key text NOT NULL,
 list_key text NOT NULL REFERENCES public.picklist_definitions(list_key), value_code text NOT NULL,
 PRIMARY KEY(org_id,field_key)
);
CREATE TABLE public.picklist_field_registry (
 field_key text PRIMARY KEY, list_key text NOT NULL REFERENCES public.picklist_definitions(list_key),
 relation_table text NOT NULL, relation_column text NOT NULL
);
INSERT INTO public.picklist_field_registry(field_key,list_key,relation_table,relation_column) VALUES
 ('account_role','account_role','account_roles','role_code'),
 ('project_type_code','project_type','projects','project_type_code'),('project_status_code','project_status','projects','status_code'),
 ('proposal_type_code','proposal_type','proposals','proposal_type_code'),('proposal_status_code','proposal_status','proposals','status_code'),
 ('proposal_loss_reason_code','proposal_loss_reason','proposals','loss_reason_code'),('employee_job_title_code','job_title','employees','job_title_code'),
 ('supplier_payment_terms_code','payment_terms','supplier_accounts','payment_terms_code'),
 ('estimate_line_type_code','estimate_line_type','estimate_lines','line_type_code'),
 ('unit_code','unit','estimate_lines','unit_code'),('material_base_unit_code','unit','materials','base_unit_code'),
 ('expense_unit_code','unit','supplier_expense_lines','unit_code');
ALTER TABLE public.picklist_field_registry ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.picklist_field_registry FORCE ROW LEVEL SECURITY;
CREATE POLICY picklist_field_registry_read ON public.picklist_field_registry FOR SELECT TO authenticated USING(true);
-- Trigger validates configurable values against system or same-tenant custom options.
CREATE OR REPLACE FUNCTION private.validate_picklist(p_org uuid,p_list text,p_code text) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT p_code IS NULL OR EXISTS (
 SELECT 1 FROM public.picklist_values v LEFT JOIN public.tenant_picklist_overrides o
 ON o.org_id=p_org AND o.list_key=v.list_key AND o.code=v.code
 WHERE v.list_key=p_list AND v.code=p_code AND v.is_active AND coalesce(o.is_active,true)
 ) OR EXISTS (
 SELECT 1 FROM public.tenant_picklist_values v JOIN public.picklist_definitions d ON d.list_key=v.list_key
 WHERE v.org_id=p_org AND v.list_key=p_list AND v.code=p_code AND v.is_active AND d.mode<>'system'
 ); $$;
REVOKE ALL ON FUNCTION private.validate_picklist(uuid,text,text) FROM PUBLIC;
-- Trigger checks keep stored dropdown codes valid even when the GUI is bypassed.
CREATE OR REPLACE FUNCTION private.enforce_picklist_fields() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE spec jsonb; k text; v text;
BEGIN
 spec:=TG_ARGV[0]::jsonb;
 FOR k,v IN SELECT key,value FROM jsonb_each_text(spec) LOOP
  IF NOT private.validate_picklist(NEW.org_id,v,to_jsonb(NEW)->>k) THEN
   RAISE EXCEPTION 'Invalid option for field %',k USING ERRCODE='23514';
  END IF;
 END LOOP;
 RETURN NEW;
END $$;
CREATE TRIGGER trg_project_picklists BEFORE INSERT OR UPDATE OF project_type_code,status_code ON public.projects
 FOR EACH ROW EXECUTE FUNCTION private.enforce_picklist_fields('{"project_type_code":"project_type","status_code":"project_status"}');
CREATE TRIGGER trg_proposal_picklists BEFORE INSERT OR UPDATE OF proposal_type_code,status_code,loss_reason_code ON public.proposals
 FOR EACH ROW EXECUTE FUNCTION private.enforce_picklist_fields('{"proposal_type_code":"proposal_type","status_code":"proposal_status","loss_reason_code":"proposal_loss_reason"}');
CREATE TRIGGER trg_employee_picklists BEFORE INSERT OR UPDATE OF job_title_code ON public.employees
 FOR EACH ROW EXECUTE FUNCTION private.enforce_picklist_fields('{"job_title_code":"job_title"}');
CREATE TRIGGER trg_supplier_account_picklists BEFORE INSERT OR UPDATE OF payment_terms_code ON public.supplier_accounts
 FOR EACH ROW EXECUTE FUNCTION private.enforce_picklist_fields('{"payment_terms_code":"payment_terms"}');
CREATE TRIGGER trg_estimate_line_picklists BEFORE INSERT OR UPDATE OF line_type_code ON public.estimate_lines
 FOR EACH ROW EXECUTE FUNCTION private.enforce_picklist_fields('{"line_type_code":"estimate_line_type"}');
CREATE TRIGGER trg_expense_line_picklists BEFORE INSERT OR UPDATE OF unit_code ON public.supplier_expense_lines
 FOR EACH ROW EXECUTE FUNCTION private.enforce_picklist_fields('{"unit_code":"unit"}');
CREATE TRIGGER trg_material_picklists BEFORE INSERT OR UPDATE OF base_unit_code ON public.materials
 FOR EACH ROW EXECUTE FUNCTION private.enforce_picklist_fields('{"base_unit_code":"unit"}');

CREATE TRIGGER account_role_picklist BEFORE INSERT OR UPDATE OF role_code ON public.account_roles FOR EACH ROW EXECUTE FUNCTION private.enforce_picklist_fields('{"role_code":"account_role"}');

CREATE OR REPLACE FUNCTION private.touch_updated_at() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
BEGIN NEW.updated_at=now(); RETURN NEW; END $$;
DO $$ DECLARE r record; BEGIN
 FOR r IN SELECT c.table_name FROM information_schema.columns c
 WHERE c.table_schema='public' AND c.column_name='updated_at' LOOP
  EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION private.touch_updated_at()', 'trg_'||r.table_name||'_updated',r.table_name);
 END LOOP;
END $$;

-- RLS and grants are explicit. Security-definer helpers always derive the actor from auth.uid().
DO $$ DECLARE r record; BEGIN
 FOR r IN SELECT table_name FROM information_schema.columns WHERE table_schema='public' AND column_name='org_id' LOOP
  EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY',r.table_name);
  EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY',r.table_name);
 END LOOP;
END $$;
ALTER TABLE public.organizations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.organizations FORCE ROW LEVEL SECURITY;
CREATE POLICY organizations_member_read ON public.organizations FOR SELECT TO authenticated USING(private.is_org_member(id));
DO $$ DECLARE r record; BEGIN
 FOR r IN SELECT table_name FROM information_schema.columns WHERE table_schema='public' AND column_name='org_id'
 AND table_name NOT IN ('organization_memberships','audit_events','tenant_picklist_values','tenant_picklist_overrides','tenant_field_defaults','estimates','estimate_lines','proposal_versions','project_cost_baselines','project_cost_baseline_lines','source_transactions','supplier_expenses','supplier_expense_lines','expense_source_links','review_exceptions','supplier_materials') LOOP
  EXECUTE format('CREATE POLICY tenant_read ON public.%I FOR SELECT TO authenticated USING(private.is_org_member(org_id))',r.table_name);
 END LOOP;
END $$;
CREATE POLICY membership_self_read ON public.organization_memberships FOR SELECT TO authenticated USING(auth_user_id=(SELECT auth.uid()) OR private.has_org_role(org_id,ARRAY['owner','admin']));
CREATE POLICY audit_admin_read ON public.audit_events FOR SELECT TO authenticated USING(private.has_org_role(org_id,ARRAY['owner','admin']));
CREATE POLICY estimates_finance_read ON public.estimates FOR SELECT TO authenticated USING(private.has_org_role(org_id,ARRAY['owner','admin','manager','bookkeeper']));
CREATE POLICY estimate_lines_finance_read ON public.estimate_lines FOR SELECT TO authenticated USING(private.has_org_role(org_id,ARRAY['owner','admin','manager','bookkeeper']));
CREATE POLICY proposal_versions_finance_read ON public.proposal_versions FOR SELECT TO authenticated USING(private.has_org_role(org_id,ARRAY['owner','admin','manager','bookkeeper']));
CREATE POLICY baseline_finance_read ON public.project_cost_baselines FOR SELECT TO authenticated USING(private.has_org_role(org_id,ARRAY['owner','admin','manager','bookkeeper']));
CREATE POLICY baseline_lines_finance_read ON public.project_cost_baseline_lines FOR SELECT TO authenticated USING(private.has_org_role(org_id,ARRAY['owner','admin','manager','bookkeeper']));
CREATE POLICY source_transactions_finance_read ON public.source_transactions FOR SELECT TO authenticated USING(private.has_org_role(org_id,ARRAY['owner','admin','bookkeeper']));
CREATE POLICY expenses_finance_read ON public.supplier_expenses FOR SELECT TO authenticated USING(private.has_org_role(org_id,ARRAY['owner','admin','bookkeeper']));
CREATE POLICY expense_lines_finance_read ON public.supplier_expense_lines FOR SELECT TO authenticated USING(private.has_org_role(org_id,ARRAY['owner','admin','bookkeeper']));
CREATE POLICY expense_links_finance_read ON public.expense_source_links FOR SELECT TO authenticated USING(private.has_org_role(org_id,ARRAY['owner','admin','bookkeeper']));
CREATE POLICY review_exceptions_finance_read ON public.review_exceptions FOR SELECT TO authenticated USING(private.has_org_role(org_id,ARRAY['owner','admin','manager','bookkeeper']));
CREATE POLICY supplier_materials_finance_read ON public.supplier_materials FOR SELECT TO authenticated USING(private.has_org_role(org_id,ARRAY['owner','admin','manager','bookkeeper']));
CREATE POLICY tenant_picklist_read ON public.tenant_picklist_values FOR SELECT TO authenticated USING(private.is_org_member(org_id));
CREATE POLICY tenant_override_read ON public.tenant_picklist_overrides FOR SELECT TO authenticated USING(private.is_org_member(org_id));
CREATE POLICY tenant_default_read ON public.tenant_field_defaults FOR SELECT TO authenticated USING(private.is_org_member(org_id));

-- No direct table writes. All writes are exposed through narrowly scoped RPCs added below.
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon, authenticated;
GRANT SELECT ON public.picklist_definitions,public.picklist_values,public.picklist_field_registry TO authenticated;
GRANT SELECT ON public.organizations,public.employees,public.organization_memberships,public.accounts,public.account_roles,public.contacts,public.account_contacts,public.projects,public.project_employees,public.project_contacts,public.project_accounts,public.supplier_accounts,public.project_aliases,public.proposals,public.proposal_contacts,public.documents,public.document_links,public.document_extractions,public.cost_codes,public.materials,public.supplier_materials,public.estimates,public.estimate_lines,public.proposal_versions,public.project_cost_baselines,public.project_cost_baseline_lines,public.import_batches,public.source_transactions,public.supplier_expenses,public.supplier_expense_lines,public.expense_source_links,public.review_exceptions,public.audit_events,public.tenant_picklist_values,public.tenant_picklist_overrides,public.tenant_field_defaults TO authenticated;
GRANT USAGE ON SCHEMA private TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_org_member(uuid),private.has_org_role(uuid,text[]) TO authenticated;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM anon,authenticated;

-- Primary contact is represented once, on the association row. This function enforces linked contact.
CREATE OR REPLACE FUNCTION public.set_primary_account_contact(p_org uuid,p_account uuid,p_contact uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NOT private.has_org_role(p_org,ARRAY['owner','admin','manager']) THEN RAISE insufficient_privilege; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.account_contacts WHERE org_id=p_org AND account_id=p_account AND contact_id=p_contact) THEN RAISE foreign_key_violation; END IF;
 UPDATE public.account_contacts SET is_primary=false WHERE org_id=p_org AND account_id=p_account;
 UPDATE public.account_contacts SET is_primary=true WHERE org_id=p_org AND account_id=p_account AND contact_id=p_contact;
 PERFORM private.write_audit(p_org,'set_primary_contact','business_account',p_account,jsonb_build_object('contact_id',p_contact));
END $$;

-- Trusted audit function is not executable by client roles. RPCs call it in the same transaction.
CREATE OR REPLACE FUNCTION private.write_audit(p_org uuid,p_action text,p_type text,p_id uuid,p_details jsonb)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path='' AS $$
 INSERT INTO public.audit_events(org_id,actor_user_id,action,entity_type,entity_id,details)
 VALUES(p_org,(SELECT auth.uid()),p_action,p_type,p_id,coalesce(p_details,'{}'::jsonb)) $$;
REVOKE ALL ON FUNCTION private.write_audit(uuid,text,text,uuid,jsonb) FROM PUBLIC,anon,authenticated;

-- Awarded scope is append-only. Original baseline unique per project; later awards are separate additions.
ALTER TABLE public.project_cost_baselines ADD COLUMN baseline_kind text NOT NULL DEFAULT 'initial_award' CHECK(baseline_kind IN ('initial_award','additional_award'));
ALTER TABLE public.project_cost_baselines DROP CONSTRAINT project_cost_baselines_org_id_project_id_key;
CREATE UNIQUE INDEX uq_initial_project_baseline ON public.project_cost_baselines(org_id,project_id) WHERE baseline_kind='initial_award';
CREATE OR REPLACE FUNCTION private.reject_immutable_change() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
BEGIN RAISE EXCEPTION 'Record is immutable' USING ERRCODE='55000'; END $$;
CREATE TRIGGER immutable_baseline BEFORE UPDATE OR DELETE ON public.project_cost_baselines FOR EACH ROW EXECUTE FUNCTION private.reject_immutable_change();
CREATE TRIGGER immutable_baseline_lines BEFORE UPDATE OR DELETE ON public.project_cost_baseline_lines FOR EACH ROW EXECUTE FUNCTION private.reject_immutable_change();
CREATE OR REPLACE FUNCTION private.protect_issued_version() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
BEGIN IF OLD.status IN ('issued','accepted','declined','superseded') AND (NEW.proposal_id,NEW.version,NEW.estimate_id,NEW.document_id,NEW.quoted_price,NEW.internal_cost_total,NEW.contingency_amount,NEW.markup_amount,NEW.currency_code,NEW.issued_at) IS DISTINCT FROM (OLD.proposal_id,OLD.version,OLD.estimate_id,OLD.document_id,OLD.quoted_price,OLD.internal_cost_total,OLD.contingency_amount,OLD.markup_amount,OLD.currency_code,OLD.issued_at) THEN RAISE EXCEPTION 'Issued proposal version content is immutable' USING ERRCODE='55000'; END IF; RETURN NEW; END $$;
CREATE TRIGGER issued_version_immutable BEFORE UPDATE OR DELETE ON public.proposal_versions FOR EACH ROW EXECUTE FUNCTION private.protect_issued_version();
CREATE OR REPLACE FUNCTION private.protect_approved_estimate() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
BEGIN IF OLD.status='approved' THEN RAISE EXCEPTION 'Approved estimate is immutable' USING ERRCODE='55000'; END IF; RETURN NEW; END $$;
CREATE TRIGGER approved_estimate_immutable BEFORE UPDATE OR DELETE ON public.estimates FOR EACH ROW EXECUTE FUNCTION private.protect_approved_estimate();
CREATE OR REPLACE FUNCTION private.protect_estimate_line() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
DECLARE target_org uuid; target_estimate uuid;
BEGIN
 target_org:=coalesce(NEW.org_id,OLD.org_id); target_estimate:=coalesce(NEW.estimate_id,OLD.estimate_id);
 IF EXISTS(SELECT 1 FROM public.estimates e WHERE e.org_id=target_org AND e.id=target_estimate AND e.status='approved') THEN RAISE EXCEPTION 'Approved estimate lines are immutable' USING ERRCODE='55000'; END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
END $$;
CREATE TRIGGER approved_estimate_line_immutable BEFORE INSERT OR UPDATE OR DELETE ON public.estimate_lines FOR EACH ROW EXECUTE FUNCTION private.protect_estimate_line();

-- Storage policy applies to org-id as first folder and requires document/link authorization.
INSERT INTO storage.buckets(id,name,public) VALUES('private-documents','private-documents',false) ON CONFLICT(id) DO UPDATE SET public=false;
-- Storage access policies are installed in 003_secure_operations.sql.

-- Bootstrap/invite/revoke/role changes require service-role endpoint. Last active owner cannot be removed.
CREATE OR REPLACE FUNCTION private.prevent_last_owner() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 -- Serialize owner removals per tenant. Without this lock, two concurrent
 -- revocations can both observe the other active owner and leave none.
 PERFORM 1 FROM public.organizations WHERE id=OLD.org_id FOR UPDATE;
 IF OLD.role='owner' AND OLD.status='active' AND (TG_OP='DELETE' OR NEW.status<>'active' OR NEW.role<>'owner') AND NOT EXISTS(SELECT 1 FROM public.organization_memberships m WHERE m.org_id=OLD.org_id AND m.auth_user_id<>OLD.auth_user_id AND m.role='owner' AND m.status='active') THEN RAISE EXCEPTION 'Organization must retain an active owner'; END IF;
 RETURN CASE WHEN TG_OP='DELETE' THEN OLD ELSE NEW END;
END $$;
CREATE TRIGGER last_owner_guard BEFORE UPDATE OR DELETE ON public.organization_memberships FOR EACH ROW EXECUTE FUNCTION private.prevent_last_owner();
COMMIT;
