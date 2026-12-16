-- Phase 1F | Centralized document management foundation
-- Apply after review-v3 migrations 001-003 in an isolated candidate database.
-- Existing documents/storage fields remain as compatibility pointers. New object
-- versions are immutable and use <org UUID>/<version UUID>/content object keys.
BEGIN;

ALTER TABLE public.documents
 ADD COLUMN title text,
 ADD COLUMN lifecycle_status text NOT NULL DEFAULT 'active'
   CHECK(lifecycle_status IN ('pending_upload','active','deleted')),
 ADD COLUMN access_mode text NOT NULL DEFAULT 'inherit'
   CHECK(access_mode IN ('inherit','restricted')),
 ADD COLUMN current_version_id uuid,
 ADD COLUMN updated_at timestamptz NOT NULL DEFAULT now();

CREATE TABLE public.document_versions (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL, document_id uuid NOT NULL,
 version_number integer NOT NULL CHECK(version_number>0), storage_bucket text NOT NULL DEFAULT 'private-documents',
 storage_key text NOT NULL, original_filename text, mime_type text, size_bytes bigint CHECK(size_bytes>=0),
 sha256 char(64), source_kind text NOT NULL CHECK(source_kind IN ('upload','imported','generated')),
 artifact_kind text NOT NULL DEFAULT 'source' CHECK(artifact_kind IN ('source','generated','temporary')),
 cleanup_after timestamptz,
 is_original_source boolean NOT NULL DEFAULT false,
 status text NOT NULL DEFAULT 'pending_upload'
   CHECK(status IN ('pending_upload','available','failed','purge_pending','purged')),
 retention_decision text NOT NULL DEFAULT 'retain'
   CHECK(retention_decision IN ('retain','delete_when_eligible')),
 retention_decided_by uuid, retention_decided_at timestamptz,
 uploaded_by uuid, created_at timestamptz NOT NULL DEFAULT now(), available_at timestamptz,
 purged_at timestamptz, UNIQUE(org_id,id), UNIQUE(org_id,document_id,id), UNIQUE(org_id,document_id,version_number),
 UNIQUE(org_id,storage_bucket,storage_key),
 FOREIGN KEY(org_id,document_id) REFERENCES public.documents(org_id,id),
 FOREIGN KEY(org_id,uploaded_by) REFERENCES public.organization_memberships(org_id,auth_user_id),
 FOREIGN KEY(org_id,retention_decided_by) REFERENCES public.organization_memberships(org_id,auth_user_id),
 CHECK((retention_decided_by IS NULL)=(retention_decided_at IS NULL)),
 CHECK(NOT is_original_source OR source_kind IN ('upload','imported')),
 CHECK(artifact_kind<>'temporary' OR (source_kind='generated' AND NOT is_original_source AND cleanup_after IS NOT NULL)),
 CHECK(sha256 IS NULL OR sha256 ~ '^[a-fA-F0-9]{64}$')
);
CREATE UNIQUE INDEX uq_document_one_original_version ON public.document_versions(org_id,document_id)
 WHERE is_original_source;
CREATE INDEX idx_document_versions_document ON public.document_versions(org_id,document_id,version_number DESC);
CREATE INDEX idx_document_versions_status ON public.document_versions(org_id,status);

-- Preserve legacy rows as version 1. Their old object key and document UUID remain
-- valid; future versions get unique version UUIDs in the same org-scoped path shape.
INSERT INTO public.document_versions(
 id,org_id,document_id,version_number,storage_bucket,storage_key,original_filename,mime_type,
 size_bytes,sha256,source_kind,is_original_source,status,uploaded_by,created_at,available_at
)
SELECT d.id,d.org_id,d.id,1,d.storage_bucket,d.storage_key,d.original_filename,d.mime_type,d.size_bytes,d.sha256,
 CASE WHEN d.source_code='generated' THEN 'generated' WHEN d.source_code='upload' THEN 'upload' ELSE 'imported' END,
 d.source_code<>'generated','available',d.uploaded_by,d.created_at,d.created_at
FROM public.documents d;
UPDATE public.documents SET current_version_id=id,title=coalesce(title,original_filename);
UPDATE public.documents SET lifecycle_status='deleted' WHERE deleted_at IS NOT NULL;
ALTER TABLE public.documents ADD CONSTRAINT documents_lifecycle_stamp_ck CHECK((lifecycle_status='deleted')=(deleted_at IS NOT NULL));
ALTER TABLE public.documents ADD CONSTRAINT documents_current_version_fk
 FOREIGN KEY(org_id,id,current_version_id) REFERENCES public.document_versions(org_id,document_id,id);

-- Keep old project/account/proposal fields and add typed, tenant-consistent links.
ALTER TABLE public.document_links DROP CONSTRAINT document_links_check;
ALTER TABLE public.document_links
 ADD COLUMN contact_id uuid,
 ADD COLUMN estimate_id uuid,
 ADD COLUMN import_batch_id uuid,
 ADD COLUMN source_transaction_id uuid,
 ADD COLUMN supplier_expense_id uuid,
 ADD COLUMN document_version_id uuid,
 ADD CONSTRAINT document_links_target_count_ck
  CHECK(num_nonnulls(proposal_id,project_id,account_id,contact_id,estimate_id,import_batch_id,source_transaction_id,supplier_expense_id)=1),
 ADD CONSTRAINT document_links_contact_fk FOREIGN KEY(org_id,contact_id) REFERENCES public.contacts(org_id,id),
 ADD CONSTRAINT document_links_estimate_fk FOREIGN KEY(org_id,estimate_id) REFERENCES public.estimates(org_id,id),
 ADD CONSTRAINT document_links_import_batch_fk FOREIGN KEY(org_id,import_batch_id) REFERENCES public.import_batches(org_id,id),
 ADD CONSTRAINT document_links_transaction_fk FOREIGN KEY(org_id,source_transaction_id) REFERENCES public.source_transactions(org_id,id),
 ADD CONSTRAINT document_links_expense_fk FOREIGN KEY(org_id,supplier_expense_id) REFERENCES public.supplier_expenses(org_id,id);
ALTER TABLE public.document_links ADD CONSTRAINT document_links_version_fk
 FOREIGN KEY(org_id,document_id,document_version_id) REFERENCES public.document_versions(org_id,document_id,id);
UPDATE public.document_links l SET document_version_id=d.current_version_id
FROM public.documents d WHERE d.org_id=l.org_id AND d.id=l.document_id;

ALTER TABLE public.proposal_versions ADD COLUMN document_version_id uuid;
UPDATE public.proposal_versions pv SET document_version_id=d.current_version_id
FROM public.documents d WHERE d.org_id=pv.org_id AND d.id=pv.document_id;
ALTER TABLE public.proposal_versions ADD CONSTRAINT proposal_versions_document_version_fk
 FOREIGN KEY(org_id,document_id,document_version_id) REFERENCES public.document_versions(org_id,document_id,id);
CREATE OR REPLACE FUNCTION private.pin_proposal_version_document() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v public.document_versions%ROWTYPE;
BEGIN
 IF NEW.document_id IS NULL THEN
  IF NEW.document_version_id IS NOT NULL THEN RAISE check_violation USING MESSAGE='Proposal version file version requires a document'; END IF;
  RETURN NEW;
 END IF;
 IF NEW.document_version_id IS NULL THEN
  SELECT * INTO v FROM public.document_versions WHERE org_id=NEW.org_id AND document_id=NEW.document_id
   AND id=(SELECT current_version_id FROM public.documents WHERE org_id=NEW.org_id AND id=NEW.document_id);
  NEW.document_version_id:=v.id;
 ELSE
  SELECT * INTO v FROM public.document_versions WHERE org_id=NEW.org_id AND document_id=NEW.document_id AND id=NEW.document_version_id;
 END IF;
 IF v.id IS NULL OR v.status<>'available' THEN RAISE check_violation USING MESSAGE='Proposal version must reference an available document version'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER pin_proposal_version_document BEFORE INSERT OR UPDATE OF document_id,document_version_id
 ON public.proposal_versions FOR EACH ROW EXECUTE FUNCTION private.pin_proposal_version_document();
CREATE OR REPLACE FUNCTION private.protect_issued_version() RETURNS trigger
LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
 IF OLD.status IN ('issued','accepted','declined','superseded') AND
  (NEW.proposal_id,NEW.version,NEW.estimate_id,NEW.document_id,NEW.document_version_id,NEW.quoted_price,
   NEW.internal_cost_total,NEW.contingency_amount,NEW.markup_amount,NEW.currency_code,NEW.issued_at)
  IS DISTINCT FROM
  (OLD.proposal_id,OLD.version,OLD.estimate_id,OLD.document_id,OLD.document_version_id,OLD.quoted_price,
   OLD.internal_cost_total,OLD.contingency_amount,OLD.markup_amount,OLD.currency_code,OLD.issued_at) THEN
  RAISE EXCEPTION 'Issued proposal version content is immutable' USING ERRCODE='55000';
 END IF;
 RETURN NEW;
END $$;
CREATE UNIQUE INDEX uq_document_link_proposal ON public.document_links(org_id,document_id,proposal_id,purpose_code) WHERE proposal_id IS NOT NULL;
CREATE UNIQUE INDEX uq_document_link_project ON public.document_links(org_id,document_id,project_id,purpose_code) WHERE project_id IS NOT NULL;
CREATE UNIQUE INDEX uq_document_link_account ON public.document_links(org_id,document_id,account_id,purpose_code) WHERE account_id IS NOT NULL;
CREATE UNIQUE INDEX uq_document_link_contact ON public.document_links(org_id,document_id,contact_id,purpose_code) WHERE contact_id IS NOT NULL;
CREATE UNIQUE INDEX uq_document_link_estimate ON public.document_links(org_id,document_id,estimate_id,purpose_code) WHERE estimate_id IS NOT NULL;
CREATE UNIQUE INDEX uq_document_link_import_batch ON public.document_links(org_id,document_id,import_batch_id,purpose_code) WHERE import_batch_id IS NOT NULL;
CREATE UNIQUE INDEX uq_document_link_transaction ON public.document_links(org_id,document_id,source_transaction_id,purpose_code) WHERE source_transaction_id IS NOT NULL;
CREATE UNIQUE INDEX uq_document_link_expense ON public.document_links(org_id,document_id,supplier_expense_id,purpose_code) WHERE supplier_expense_id IS NOT NULL;
-- Preserve legacy typed document references as associations too.
INSERT INTO public.document_links(org_id,document_id,proposal_id,purpose_code)
 SELECT pv.org_id,pv.document_id,pv.proposal_id,'supporting' FROM public.proposal_versions pv WHERE pv.document_id IS NOT NULL ON CONFLICT DO NOTHING;
INSERT INTO public.document_links(org_id,document_id,import_batch_id,purpose_code)
 SELECT b.org_id,b.file_document_id,b.id,'supporting' FROM public.import_batches b WHERE b.file_document_id IS NOT NULL ON CONFLICT DO NOTHING;
INSERT INTO public.document_links(org_id,document_id,source_transaction_id,purpose_code)
 SELECT t.org_id,t.document_id,t.id,'supporting' FROM public.source_transactions t WHERE t.document_id IS NOT NULL ON CONFLICT DO NOTHING;
INSERT INTO public.document_links(org_id,document_id,supplier_expense_id,purpose_code)
 SELECT e.org_id,e.document_id,e.id,'supporting' FROM public.supplier_expenses e WHERE e.document_id IS NOT NULL ON CONFLICT DO NOTHING;
INSERT INTO public.document_links(org_id,document_id,estimate_id,purpose_code)
 SELECT DISTINCT e.org_id,x.document_id,e.estimate_id,'supporting' FROM public.estimate_lines e
 JOIN public.document_extractions x ON x.org_id=e.org_id AND x.id=e.extraction_id WHERE e.extraction_id IS NOT NULL ON CONFLICT DO NOTHING;

CREATE TABLE public.document_category_policies (
 org_id uuid NOT NULL REFERENCES public.organizations(id), category_code text NOT NULL,
 access_mode text NOT NULL DEFAULT 'organization' CHECK(access_mode IN ('organization','restricted')),
 created_by uuid, updated_by uuid, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(org_id,category_code),
 FOREIGN KEY(org_id,created_by) REFERENCES public.organization_memberships(org_id,auth_user_id),
 FOREIGN KEY(org_id,updated_by) REFERENCES public.organization_memberships(org_id,auth_user_id)
);
CREATE TABLE public.document_access_grants (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 document_id uuid, category_code text, auth_user_id uuid, role_code text,
 created_by uuid NOT NULL, created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(org_id,id),
 FOREIGN KEY(org_id,document_id) REFERENCES public.documents(org_id,id),
 FOREIGN KEY(org_id,auth_user_id) REFERENCES public.organization_memberships(org_id,auth_user_id),
 FOREIGN KEY(org_id,created_by) REFERENCES public.organization_memberships(org_id,auth_user_id),
 CHECK(num_nonnulls(document_id,category_code)=1),
 CHECK(num_nonnulls(auth_user_id,role_code)=1),
 CHECK(role_code IS NULL OR role_code IN ('owner','admin','manager','bookkeeper','employee','viewer'))
);
CREATE UNIQUE INDEX uq_doc_grant_user ON public.document_access_grants(org_id,document_id,auth_user_id)
 WHERE document_id IS NOT NULL AND auth_user_id IS NOT NULL;
CREATE UNIQUE INDEX uq_doc_grant_role ON public.document_access_grants(org_id,document_id,role_code)
 WHERE document_id IS NOT NULL AND role_code IS NOT NULL;
CREATE UNIQUE INDEX uq_category_grant_user ON public.document_access_grants(org_id,category_code,auth_user_id)
 WHERE category_code IS NOT NULL AND auth_user_id IS NOT NULL;
CREATE UNIQUE INDEX uq_category_grant_role ON public.document_access_grants(org_id,category_code,role_code)
 WHERE category_code IS NOT NULL AND role_code IS NOT NULL;

CREATE TABLE public.document_processing_runs (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL, document_id uuid NOT NULL,
 document_version_id uuid NOT NULL, purpose_code text NOT NULL DEFAULT 'analysis',
 provider text, model text, configuration jsonb NOT NULL DEFAULT '{}'::jsonb CHECK(jsonb_typeof(configuration)='object'),
 status text NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','running','succeeded','failed','needs_review','cancelled')),
 idempotency_key text NOT NULL, retry_of_run_id uuid, error text, retain_provenance boolean NOT NULL DEFAULT true,
 created_by uuid, started_at timestamptz, completed_at timestamptz, created_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(org_id,id), UNIQUE(org_id,idempotency_key), UNIQUE(org_id,id,document_id,document_version_id),
 FOREIGN KEY(org_id,document_id) REFERENCES public.documents(org_id,id),
 FOREIGN KEY(org_id,document_id,document_version_id) REFERENCES public.document_versions(org_id,document_id,id),
 FOREIGN KEY(org_id,retry_of_run_id,document_id,document_version_id)
  REFERENCES public.document_processing_runs(org_id,id,document_id,document_version_id),
 FOREIGN KEY(org_id,created_by) REFERENCES public.organization_memberships(org_id,auth_user_id),
 CHECK(completed_at IS NULL OR started_at IS NOT NULL)
);
CREATE INDEX idx_document_runs_version ON public.document_processing_runs(org_id,document_version_id,created_at DESC);
ALTER TABLE public.document_extractions
 ADD COLUMN document_version_id uuid,
 ADD COLUMN processing_run_id uuid,
 ADD COLUMN page_references jsonb NOT NULL DEFAULT '[]'::jsonb CHECK(jsonb_typeof(page_references)='array'),
 ADD COLUMN evidence jsonb NOT NULL DEFAULT '[]'::jsonb CHECK(jsonb_typeof(evidence)='array'),
 ADD COLUMN review_decision text NOT NULL DEFAULT 'pending' CHECK(review_decision IN ('pending','accepted','corrected','rejected','needs_review')),
 ADD COLUMN reviewed_by uuid,
 ADD COLUMN reviewed_at timestamptz,
 ADD COLUMN review_notes text,
 ADD CONSTRAINT document_extractions_reviewer_fk FOREIGN KEY(org_id,reviewed_by) REFERENCES public.organization_memberships(org_id,auth_user_id),
 ADD CONSTRAINT document_extractions_review_stamp_ck CHECK((reviewed_by IS NULL)=(reviewed_at IS NULL));

CREATE TABLE public.document_retention_holds (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL, document_version_id uuid NOT NULL,
 hold_type text NOT NULL CHECK(hold_type IN ('accepted_proposal','approved_estimate','accounting_record','audit_obligation','analysis_provenance','legal','other')),
 reference_type text, reference_id uuid, reason text NOT NULL CHECK(length(btrim(reason))>0),
 status text NOT NULL DEFAULT 'active' CHECK(status IN ('active','released')),
 created_by uuid NOT NULL, created_at timestamptz NOT NULL DEFAULT now(), released_by uuid, released_at timestamptz,
 UNIQUE(org_id,id), FOREIGN KEY(org_id,document_version_id) REFERENCES public.document_versions(org_id,id),
 FOREIGN KEY(org_id,created_by) REFERENCES public.organization_memberships(org_id,auth_user_id),
 FOREIGN KEY(org_id,released_by) REFERENCES public.organization_memberships(org_id,auth_user_id),
 CHECK((status='released')=(released_at IS NOT NULL)), CHECK((status='released')=(released_by IS NOT NULL))
);
CREATE INDEX idx_document_holds_active ON public.document_retention_holds(org_id,document_version_id) WHERE status='active';

CREATE TABLE public.document_usage_events (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, org_id uuid NOT NULL REFERENCES public.organizations(id),
 document_id uuid, document_version_id uuid, processing_run_id uuid,
 event_type text NOT NULL CHECK(event_type IN ('storage_added','storage_removed','processing_started','processing_completed','provider_usage','provider_cost_adjustment')),
 storage_bytes_delta bigint NOT NULL DEFAULT 0, unit_type text, unit_count numeric(18,6), provider text, model text,
 estimated_cost numeric(14,6) CHECK(estimated_cost IS NULL OR estimated_cost>=0),
 actual_cost numeric(14,6) CHECK(actual_cost IS NULL OR actual_cost>=0), currency_code char(3), details jsonb NOT NULL DEFAULT '{}'::jsonb CHECK(jsonb_typeof(details)='object'),
 actor_user_id uuid, created_at timestamptz NOT NULL DEFAULT now(),
 FOREIGN KEY(org_id,document_id) REFERENCES public.documents(org_id,id),
 FOREIGN KEY(org_id,document_id,document_version_id) REFERENCES public.document_versions(org_id,document_id,id),
 FOREIGN KEY(org_id,processing_run_id,document_id,document_version_id) REFERENCES public.document_processing_runs(org_id,id,document_id,document_version_id),
 FOREIGN KEY(org_id,actor_user_id) REFERENCES public.organization_memberships(org_id,auth_user_id),
 CHECK(unit_count IS NULL OR unit_count>=0), CHECK(currency_code IS NULL OR actual_cost IS NOT NULL OR estimated_cost IS NOT NULL),
 CHECK(document_version_id IS NULL OR document_id IS NOT NULL),
 CHECK(processing_run_id IS NULL OR (document_id IS NOT NULL AND document_version_id IS NOT NULL))
);
CREATE INDEX idx_document_usage_org_date ON public.document_usage_events(org_id,created_at DESC);

CREATE TABLE public.document_source_connections (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL REFERENCES public.organizations(id),
 provider_code text NOT NULL, display_name text NOT NULL, external_account_ref text,
 status text NOT NULL DEFAULT 'configured' CHECK(status IN ('configured','active','paused','revoked')),
 created_by uuid, created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(org_id,id),
 FOREIGN KEY(org_id,created_by) REFERENCES public.organization_memberships(org_id,auth_user_id)
);
CREATE TABLE public.document_external_references (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), org_id uuid NOT NULL, document_id uuid NOT NULL,
 document_version_id uuid, connection_id uuid NOT NULL, source_type text NOT NULL,
 external_object_id text NOT NULL, external_parent_id text, external_modified_at timestamptz,
 imported_at timestamptz, sync_status text NOT NULL DEFAULT 'linked'
   CHECK(sync_status IN ('linked','imported','pending','failed','removed')),
 content_sha256 char(64), idempotency_key text NOT NULL, local_copy_preserved boolean NOT NULL DEFAULT false,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE(org_id,id),
 FOREIGN KEY(org_id,document_id) REFERENCES public.documents(org_id,id),
 FOREIGN KEY(org_id,document_id,document_version_id) REFERENCES public.document_versions(org_id,document_id,id),
 FOREIGN KEY(org_id,connection_id) REFERENCES public.document_source_connections(org_id,id),
 CHECK((local_copy_preserved AND document_version_id IS NOT NULL) OR (NOT local_copy_preserved AND document_version_id IS NULL))
 ,CHECK(sync_status<>'imported' OR local_copy_preserved)
);
CREATE UNIQUE INDEX uq_external_ref_idempotency ON public.document_external_references(org_id,connection_id,idempotency_key);
CREATE UNIQUE INDEX uq_external_ref_object ON public.document_external_references(org_id,connection_id,source_type,external_object_id);
CREATE OR REPLACE FUNCTION private.validate_document_external_reference() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NEW.local_copy_preserved AND NOT EXISTS(SELECT 1 FROM public.document_versions v
  WHERE v.org_id=NEW.org_id AND v.document_id=NEW.document_id AND v.id=NEW.document_version_id AND v.status='available') THEN
  RAISE check_violation USING MESSAGE='External reference can claim a local copy only for an available file version';
 END IF;
 IF NEW.sync_status='imported' AND NEW.imported_at IS NULL THEN RAISE check_violation USING MESSAGE='Imported external references require an import timestamp'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER validate_document_external_reference BEFORE INSERT OR UPDATE ON public.document_external_references
 FOR EACH ROW EXECUTE FUNCTION private.validate_document_external_reference();

-- Seed storage usage from the file metadata available at migration time.
INSERT INTO public.document_usage_events(org_id,document_id,document_version_id,event_type,storage_bytes_delta,details)
SELECT org_id,document_id,id,'storage_added',coalesce(size_bytes,0),jsonb_build_object('source','phase1f_backfill')
FROM public.document_versions;

-- Backfill each legacy extraction as its own completed/pending run against version 1.
INSERT INTO public.document_processing_runs(
 id,org_id,document_id,document_version_id,purpose_code,provider,model,configuration,status,
 idempotency_key,error,retain_provenance,started_at,completed_at,created_at
)
SELECT e.id,e.org_id,e.document_id,d.current_version_id,e.kind,e.provider,e.model,
 jsonb_build_object('prompt_version',e.prompt_version),e.status,'legacy-'||e.id::text,e.error,true,
 e.created_at,CASE WHEN e.status IN ('succeeded','failed','needs_review') THEN e.created_at END,e.created_at
FROM public.document_extractions e JOIN public.documents d ON d.org_id=e.org_id AND d.id=e.document_id;
UPDATE public.document_extractions e SET document_version_id=d.current_version_id,processing_run_id=e.id
FROM public.documents d WHERE d.org_id=e.org_id AND d.id=e.document_id;
ALTER TABLE public.document_extractions
 ALTER COLUMN document_version_id SET NOT NULL,
 ALTER COLUMN processing_run_id SET NOT NULL,
 ADD CONSTRAINT document_extractions_version_fk FOREIGN KEY(org_id,document_id,document_version_id) REFERENCES public.document_versions(org_id,document_id,id),
 ADD CONSTRAINT document_extractions_run_version_fk FOREIGN KEY(org_id,processing_run_id,document_id,document_version_id) REFERENCES public.document_processing_runs(org_id,id,document_id,document_version_id);

-- Validate category codes against the existing document_type picklist.
CREATE OR REPLACE FUNCTION private.validate_document_category() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NOT private.validate_picklist(NEW.org_id,'document_type',NEW.category_code) THEN
  RAISE check_violation USING MESSAGE='Unknown document category';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER validate_document_category BEFORE INSERT OR UPDATE OF category_code
 ON public.document_category_policies FOR EACH ROW EXECUTE FUNCTION private.validate_document_category();
CREATE TRIGGER validate_document_access_category BEFORE INSERT OR UPDATE OF category_code
 ON public.document_access_grants FOR EACH ROW WHEN(NEW.category_code IS NOT NULL)
 EXECUTE FUNCTION private.validate_document_category();

CREATE OR REPLACE FUNCTION private.document_grant_matches(p_org uuid,p_document uuid,p_category text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(
  SELECT 1 FROM public.organization_memberships m
  WHERE m.org_id=p_org AND m.auth_user_id=(SELECT auth.uid()) AND m.status='active'
   AND EXISTS(
    SELECT 1 FROM public.document_access_grants g
    WHERE g.org_id=p_org AND
     ((g.document_id=p_document) OR (g.category_code=p_category AND g.document_id IS NULL))
     AND ((g.auth_user_id=m.auth_user_id) OR (g.role_code=m.role))
   )
 )
$$;
CREATE OR REPLACE FUNCTION private.can_access_document(p_org uuid,p_document uuid) RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE d public.documents%ROWTYPE; category_restricted boolean;
BEGIN
 IF NOT private.is_org_member(p_org) THEN RETURN false; END IF;
 SELECT * INTO d FROM public.documents WHERE org_id=p_org AND id=p_document AND deleted_at IS NULL AND lifecycle_status<>'deleted';
 IF NOT FOUND THEN RETURN false; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.document_links l WHERE l.org_id=p_org AND l.document_id=p_document) THEN RETURN false; END IF;
 SELECT coalesce(access_mode='restricted',false) INTO category_restricted
 FROM public.document_category_policies WHERE org_id=p_org AND category_code=d.document_type_code;
 IF category_restricted AND NOT EXISTS(
  SELECT 1 FROM public.document_access_grants g JOIN public.organization_memberships m
   ON m.org_id=g.org_id AND m.auth_user_id=(SELECT auth.uid()) AND m.status='active'
  WHERE g.org_id=p_org AND g.category_code=d.document_type_code AND g.document_id IS NULL
   AND (g.auth_user_id=m.auth_user_id OR g.role_code=m.role)
 ) THEN RETURN false; END IF;
 IF d.access_mode='restricted' AND NOT EXISTS(
  SELECT 1 FROM public.document_access_grants g JOIN public.organization_memberships m
   ON m.org_id=g.org_id AND m.auth_user_id=(SELECT auth.uid()) AND m.status='active'
  WHERE g.org_id=p_org AND g.document_id=p_document
   AND (g.auth_user_id=m.auth_user_id OR g.role_code=m.role)
 ) THEN RETURN false; END IF;
 RETURN true;
END $$;
CREATE OR REPLACE FUNCTION private.document_target_editable(
 p_org uuid,p_type text,p_target uuid
) RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE eid uuid; pid uuid;
BEGIN
 IF private.has_org_role(p_org,ARRAY['owner','admin','manager']) THEN RETURN true; END IF;
 IF NOT private.has_org_role(p_org,ARRAY['employee']) THEN RETURN false; END IF;
 SELECT employee_id INTO eid FROM public.organization_memberships
  WHERE org_id=p_org AND auth_user_id=(SELECT auth.uid()) AND status='active';
 IF eid IS NULL THEN RETURN false; END IF;
 IF p_type='project' THEN pid:=p_target;
 ELSIF p_type='proposal' THEN SELECT project_id INTO pid FROM public.proposals WHERE org_id=p_org AND id=p_target;
 ELSIF p_type='estimate' THEN
  SELECT coalesce(e.project_id,p.project_id) INTO pid FROM public.estimates e
   LEFT JOIN public.proposals p ON p.org_id=e.org_id AND p.id=e.proposal_id
   WHERE e.org_id=p_org AND e.id=p_target;
 ELSIF p_type='supplier_expense' THEN SELECT project_id INTO pid FROM public.supplier_expenses WHERE org_id=p_org AND id=p_target;
 ELSE RETURN false;
 END IF;
 RETURN pid IS NOT NULL AND EXISTS(SELECT 1 FROM public.project_employees pe
  WHERE pe.org_id=p_org AND pe.project_id=pid AND pe.employee_id=eid AND pe.released_on IS NULL);
END $$;
CREATE OR REPLACE FUNCTION private.can_edit_document(p_org uuid,p_document uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT private.has_org_role(p_org,ARRAY['owner','admin','manager']) OR EXISTS(
  SELECT 1 FROM public.document_links l WHERE l.org_id=p_org AND l.document_id=p_document AND
   ((l.project_id IS NOT NULL AND private.document_target_editable(p_org,'project',l.project_id)) OR
    (l.proposal_id IS NOT NULL AND private.document_target_editable(p_org,'proposal',l.proposal_id)) OR
    (l.estimate_id IS NOT NULL AND private.document_target_editable(p_org,'estimate',l.estimate_id)) OR
    (l.supplier_expense_id IS NOT NULL AND private.document_target_editable(p_org,'supplier_expense',l.supplier_expense_id)))
 )
$$;
CREATE OR REPLACE FUNCTION private.actor_can_edit_document(p_org uuid,p_document uuid,p_actor uuid) RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE m public.organization_memberships%ROWTYPE; eid uuid;
BEGIN
 SELECT * INTO m FROM public.organization_memberships WHERE org_id=p_org AND auth_user_id=p_actor AND status='active';
 IF NOT FOUND THEN RETURN false; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.organizations WHERE id=p_org AND status='active') THEN RETURN false; END IF;
 IF m.role IN ('owner','admin','manager') THEN RETURN true; END IF;
 IF m.role<>'employee' OR m.employee_id IS NULL THEN RETURN false; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.employees WHERE org_id=p_org AND id=m.employee_id AND status='active') THEN RETURN false; END IF;
 eid:=m.employee_id;
 RETURN EXISTS(
  SELECT 1 FROM public.document_links l JOIN public.project_employees pe
   ON pe.org_id=l.org_id AND pe.employee_id=eid AND pe.released_on IS NULL
  LEFT JOIN public.proposals pr ON pr.org_id=l.org_id AND pr.id=l.proposal_id
  LEFT JOIN public.estimates e ON e.org_id=l.org_id AND e.id=l.estimate_id
  LEFT JOIN public.proposals ep ON ep.org_id=e.org_id AND ep.id=e.proposal_id
  LEFT JOIN public.supplier_expenses se ON se.org_id=l.org_id AND se.id=l.supplier_expense_id
  WHERE l.org_id=p_org AND l.document_id=p_document AND
   pe.project_id=coalesce(l.project_id,pr.project_id,e.project_id,ep.project_id,se.project_id)
 );
END $$;
CREATE OR REPLACE FUNCTION private.document_version_has_hold(p_org uuid,p_version uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(SELECT 1 FROM public.document_retention_holds h WHERE h.org_id=p_org AND h.document_version_id=p_version AND h.status='active')
 OR EXISTS(SELECT 1 FROM public.document_processing_runs r WHERE r.org_id=p_org AND r.document_version_id=p_version AND r.retain_provenance)
 OR EXISTS(SELECT 1 FROM public.proposal_versions pv WHERE pv.org_id=p_org
   AND pv.document_version_id=p_version AND pv.status IN ('issued','accepted','declined','superseded'))
 OR EXISTS(SELECT 1 FROM public.document_links l JOIN public.estimates e
   ON e.org_id=l.org_id AND e.id=l.estimate_id AND e.status='approved'
   WHERE l.org_id=p_org AND l.document_version_id=p_version)
 OR EXISTS(SELECT 1 FROM public.document_extractions x JOIN public.estimate_lines el
   ON el.org_id=x.org_id AND el.extraction_id=x.id JOIN public.estimates e
   ON e.org_id=el.org_id AND e.id=el.estimate_id AND e.status='approved'
   WHERE x.org_id=p_org AND x.document_version_id=p_version)
 OR EXISTS(SELECT 1 FROM public.document_links l WHERE l.org_id=p_org AND l.document_version_id=p_version
   AND (l.source_transaction_id IS NOT NULL OR l.import_batch_id IS NOT NULL))
 OR EXISTS(SELECT 1 FROM public.document_links l JOIN public.supplier_expenses e
   ON e.org_id=l.org_id AND e.id=l.supplier_expense_id AND e.status='approved'
   WHERE l.org_id=p_org AND l.document_version_id=p_version)
 OR EXISTS(SELECT 1 FROM public.document_versions v JOIN public.source_transactions t
   ON t.org_id=v.org_id AND t.document_id=v.document_id WHERE v.org_id=p_org AND v.id=p_version)
 OR EXISTS(SELECT 1 FROM public.document_versions v JOIN public.import_batches b
   ON b.org_id=v.org_id AND b.file_document_id=v.document_id WHERE v.org_id=p_org AND v.id=p_version)
 OR EXISTS(SELECT 1 FROM public.document_versions v JOIN public.supplier_expenses e
   ON e.org_id=v.org_id AND e.document_id=v.document_id WHERE v.org_id=p_org AND v.id=p_version)
$$;
CREATE OR REPLACE FUNCTION private.document_version_cleanup_eligible(p_org uuid,p_version uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(
  SELECT 1 FROM public.document_versions v JOIN public.documents d ON d.org_id=v.org_id AND d.id=v.document_id
  WHERE v.org_id=p_org AND v.id=p_version AND NOT v.is_original_source
   AND v.status IN ('available','failed')
   AND (v.retention_decision='delete_when_eligible'
        OR (v.artifact_kind='temporary' AND v.cleanup_after<=now()))
   AND d.current_version_id IS DISTINCT FROM v.id
   AND NOT private.document_version_has_hold(p_org,p_version)
 )
$$;

REVOKE ALL ON FUNCTION private.document_grant_matches(uuid,uuid,text),private.can_access_document(uuid,uuid),
 private.document_target_editable(uuid,text,uuid),private.can_edit_document(uuid,uuid),
 private.actor_can_edit_document(uuid,uuid,uuid),private.document_version_has_hold(uuid,uuid),
 private.document_version_cleanup_eligible(uuid,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.document_grant_matches(uuid,uuid,text),private.can_access_document(uuid,uuid),
 private.document_target_editable(uuid,text,uuid),private.can_edit_document(uuid,uuid),
 private.actor_can_edit_document(uuid,uuid,uuid),private.document_version_has_hold(uuid,uuid) TO authenticated;

-- A document read is shared across active org members unless the document or
-- category is restricted. Storage metadata and content use this same decision.
DROP POLICY tenant_read ON public.documents;
CREATE POLICY document_member_read ON public.documents FOR SELECT TO authenticated
 USING(private.can_access_document(org_id,id));
DROP POLICY tenant_read ON public.document_links;
DROP POLICY op_insert ON public.document_links;
DROP POLICY op_update ON public.document_links;
CREATE POLICY document_link_read ON public.document_links FOR SELECT TO authenticated
 USING(private.can_access_document(org_id,document_id));
DROP POLICY tenant_read ON public.document_extractions;
CREATE POLICY document_link_insert ON public.document_links FOR INSERT TO authenticated
 WITH CHECK(private.is_org_member(org_id) AND private.can_access_document(org_id,document_id) AND
  CASE WHEN project_id IS NOT NULL THEN private.document_target_editable(org_id,'project',project_id)
   WHEN proposal_id IS NOT NULL THEN private.document_target_editable(org_id,'proposal',proposal_id)
   WHEN estimate_id IS NOT NULL THEN private.document_target_editable(org_id,'estimate',estimate_id)
   WHEN supplier_expense_id IS NOT NULL THEN private.document_target_editable(org_id,'supplier_expense',supplier_expense_id)
   ELSE private.document_target_editable(org_id,'manager_only',coalesce(account_id,contact_id,import_batch_id,source_transaction_id)) END);
CREATE POLICY document_link_update ON public.document_links FOR UPDATE TO authenticated
 USING(private.is_org_member(org_id) AND private.can_access_document(org_id,document_id) AND
  private.has_org_role(org_id,ARRAY['owner','admin','manager']))
 WITH CHECK(private.is_org_member(org_id) AND private.can_access_document(org_id,document_id) AND
  CASE WHEN project_id IS NOT NULL THEN private.document_target_editable(org_id,'project',project_id)
   WHEN proposal_id IS NOT NULL THEN private.document_target_editable(org_id,'proposal',proposal_id)
   WHEN estimate_id IS NOT NULL THEN private.document_target_editable(org_id,'estimate',estimate_id)
   WHEN supplier_expense_id IS NOT NULL THEN private.document_target_editable(org_id,'supplier_expense',supplier_expense_id)
   ELSE private.document_target_editable(org_id,'manager_only',coalesce(account_id,contact_id,import_batch_id,source_transaction_id)) END);
CREATE POLICY document_link_delete ON public.document_links FOR DELETE TO authenticated
 USING(private.is_org_member(org_id) AND private.can_access_document(org_id,document_id) AND
  private.has_org_role(org_id,ARRAY['owner','admin','manager']));
CREATE OR REPLACE FUNCTION private.prevent_orphan_document_link() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF (SELECT lifecycle_status FROM public.documents WHERE org_id=OLD.org_id AND id=OLD.document_id)<>'deleted'
  AND (SELECT count(*) FROM public.document_links WHERE org_id=OLD.org_id AND document_id=OLD.document_id)<=1 THEN
  RAISE check_violation USING MESSAGE='Retire the document through the audited lifecycle operation before removing its last link';
 END IF;
 RETURN OLD;
END $$;
CREATE TRIGGER prevent_orphan_document_link BEFORE DELETE ON public.document_links
 FOR EACH ROW EXECUTE FUNCTION private.prevent_orphan_document_link();

ALTER TABLE public.document_versions ENABLE ROW LEVEL SECURITY; ALTER TABLE public.document_versions FORCE ROW LEVEL SECURITY;
ALTER TABLE public.document_category_policies ENABLE ROW LEVEL SECURITY; ALTER TABLE public.document_category_policies FORCE ROW LEVEL SECURITY;
ALTER TABLE public.document_access_grants ENABLE ROW LEVEL SECURITY; ALTER TABLE public.document_access_grants FORCE ROW LEVEL SECURITY;
ALTER TABLE public.document_processing_runs ENABLE ROW LEVEL SECURITY; ALTER TABLE public.document_processing_runs FORCE ROW LEVEL SECURITY;
ALTER TABLE public.document_retention_holds ENABLE ROW LEVEL SECURITY; ALTER TABLE public.document_retention_holds FORCE ROW LEVEL SECURITY;
ALTER TABLE public.document_usage_events ENABLE ROW LEVEL SECURITY; ALTER TABLE public.document_usage_events FORCE ROW LEVEL SECURITY;
ALTER TABLE public.document_source_connections ENABLE ROW LEVEL SECURITY; ALTER TABLE public.document_source_connections FORCE ROW LEVEL SECURITY;
ALTER TABLE public.document_external_references ENABLE ROW LEVEL SECURITY; ALTER TABLE public.document_external_references FORCE ROW LEVEL SECURITY;

CREATE POLICY document_version_read ON public.document_versions FOR SELECT TO authenticated
 USING(private.can_access_document(org_id,document_id));
CREATE POLICY document_category_policy_read ON public.document_category_policies FOR SELECT TO authenticated
 USING(private.has_org_role(org_id,ARRAY['owner','admin','manager']));
CREATE POLICY document_grant_read ON public.document_access_grants FOR SELECT TO authenticated
 USING(private.has_org_role(org_id,ARRAY['owner','admin','manager']));
CREATE POLICY document_run_read ON public.document_processing_runs FOR SELECT TO authenticated
 USING(private.can_access_document(org_id,document_id));
CREATE POLICY document_extraction_read ON public.document_extractions FOR SELECT TO authenticated
 USING(private.can_access_document(org_id,document_id));
CREATE POLICY document_hold_read ON public.document_retention_holds FOR SELECT TO authenticated
 USING(private.has_org_role(org_id,ARRAY['owner','admin','manager']));
CREATE POLICY document_usage_read ON public.document_usage_events FOR SELECT TO authenticated
 USING(private.has_org_role(org_id,ARRAY['owner','admin','manager','bookkeeper']));
CREATE POLICY document_connection_read ON public.document_source_connections FOR SELECT TO authenticated
 USING(private.has_org_role(org_id,ARRAY['owner','admin','manager']));
CREATE POLICY document_external_reference_read ON public.document_external_references FOR SELECT TO authenticated
 USING(private.can_access_document(org_id,document_id));

-- Immutable version rows may change lifecycle metadata only through trusted
-- functions; object keys, identity, hashes and source bytes are never updated.
CREATE OR REPLACE FUNCTION private.protect_document_version_identity() RETURNS trigger
LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
 IF (NEW.id,NEW.org_id,NEW.document_id,NEW.version_number,NEW.storage_bucket,NEW.storage_key,
     NEW.original_filename,NEW.mime_type,NEW.size_bytes,NEW.sha256,NEW.source_kind,NEW.artifact_kind,
     NEW.cleanup_after,NEW.is_original_source)
    IS DISTINCT FROM
    (OLD.id,OLD.org_id,OLD.document_id,OLD.version_number,OLD.storage_bucket,OLD.storage_key,
     OLD.original_filename,OLD.mime_type,OLD.size_bytes,OLD.sha256,OLD.source_kind,OLD.artifact_kind,
     OLD.cleanup_after,OLD.is_original_source) THEN
  RAISE EXCEPTION 'Document version file identity is immutable; create a new version' USING ERRCODE='55000';
 END IF;
 IF OLD.status IS DISTINCT FROM NEW.status AND NOT (
   (OLD.status='pending_upload' AND NEW.status IN ('available','failed')) OR
   (OLD.status IN ('available','failed') AND NEW.status='purge_pending') OR
   (OLD.status='purge_pending' AND NEW.status='purged')
 ) THEN RAISE EXCEPTION 'Invalid document version lifecycle transition' USING ERRCODE='55000'; END IF;
 IF OLD.is_original_source AND NEW.status IN ('purge_pending','purged') THEN
  RAISE EXCEPTION 'Original source versions cannot be purged' USING ERRCODE='55000';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER document_version_identity_immutable BEFORE UPDATE ON public.document_versions
 FOR EACH ROW EXECUTE FUNCTION private.protect_document_version_identity();

CREATE OR REPLACE FUNCTION private.validate_document_type() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NOT private.validate_picklist(NEW.org_id,'document_type',NEW.document_type_code) THEN
  RAISE check_violation USING MESSAGE='Unknown document type';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER validate_document_type BEFORE INSERT OR UPDATE OF document_type_code
 ON public.documents FOR EACH ROW EXECUTE FUNCTION private.validate_document_type();

CREATE OR REPLACE FUNCTION private.validate_document_access_grant() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NOT private.has_org_role(NEW.org_id,ARRAY['owner','admin','manager']) THEN RAISE insufficient_privilege; END IF;
 IF NEW.auth_user_id IS NOT NULL AND NOT EXISTS(
  SELECT 1 FROM public.organization_memberships m WHERE m.org_id=NEW.org_id AND m.auth_user_id=NEW.auth_user_id
   AND m.status='active') THEN RAISE check_violation USING MESSAGE='Access grant user must be an active organization member'; END IF;
 IF NEW.category_code IS NOT NULL AND NOT private.validate_picklist(NEW.org_id,'document_type',NEW.category_code) THEN
  RAISE check_violation USING MESSAGE='Unknown document category';
 END IF;
 IF NEW.document_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.documents d
  WHERE d.org_id=NEW.org_id AND d.id=NEW.document_id AND d.access_mode='restricted') THEN
  RAISE check_violation USING MESSAGE='Document must be restricted before adding grants';
 END IF;
 IF NEW.category_code IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.document_category_policies p
  WHERE p.org_id=NEW.org_id AND p.category_code=NEW.category_code AND p.access_mode='restricted') THEN
  RAISE check_violation USING MESSAGE='Category must be restricted before adding grants';
 END IF;
 NEW.created_by=(SELECT auth.uid());
 RETURN NEW;
END $$;
CREATE TRIGGER validate_document_access_grant BEFORE INSERT OR UPDATE ON public.document_access_grants
 FOR EACH ROW EXECUTE FUNCTION private.validate_document_access_grant();

CREATE OR REPLACE FUNCTION private.audit_document_link() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE row_id uuid; tenant_id uuid; doc_id uuid;
BEGIN
 row_id:=coalesce(NEW.id,OLD.id); tenant_id:=coalesce(NEW.org_id,OLD.org_id); doc_id:=coalesce(NEW.document_id,OLD.document_id);
 PERFORM private.audit(tenant_id,lower(TG_OP)||'_document_link','document_link',row_id,jsonb_build_object('document_id',doc_id));
 IF TG_OP='DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
END $$;
CREATE TRIGGER audit_document_link_change AFTER INSERT OR UPDATE OR DELETE ON public.document_links
 FOR EACH ROW EXECUTE FUNCTION private.audit_document_link();

-- Upload intent creation is authenticated and atomically creates the logical
-- document, initial version, and one typed association. Object key is server-made.
CREATE OR REPLACE FUNCTION public.create_document(
 p_org uuid,p_title text,p_category text,p_source_kind text,p_filename text,p_mime_type text,
 p_size_bytes bigint,p_sha256 char(64),p_target_type text,p_target_id uuid,p_purpose text DEFAULT 'supporting'
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE did uuid:=gen_random_uuid(); vid uuid:=gen_random_uuid(); objkey text;
BEGIN
 IF NOT private.is_org_member(p_org) THEN RAISE insufficient_privilege; END IF;
 IF p_title IS NULL OR length(btrim(p_title))=0 OR p_filename IS NULL OR length(btrim(p_filename))=0
  OR p_size_bytes IS NULL OR p_size_bytes<0 OR p_source_kind NOT IN ('upload','imported','generated') THEN RAISE check_violation; END IF;
 IF p_source_kind IN ('imported','generated') AND NOT private.has_org_role(p_org,ARRAY['owner','admin','manager']) THEN RAISE insufficient_privilege; END IF;
 IF NOT private.validate_picklist(p_org,'document_type',p_category) THEN RAISE check_violation USING MESSAGE='Unknown document category'; END IF;
 IF NOT private.document_target_editable(p_org,p_target_type,p_target_id) THEN RAISE insufficient_privilege; END IF;
 objkey:=p_org::text||'/'||vid::text||'/content';
 INSERT INTO public.documents(id,org_id,storage_bucket,storage_key,original_filename,mime_type,size_bytes,sha256,
  document_type_code,source_code,uploaded_by,title,lifecycle_status,access_mode)
 VALUES(did,p_org,'private-documents',objkey,p_filename,p_mime_type,p_size_bytes,p_sha256,p_category,p_source_kind,
  (SELECT auth.uid()),p_title,'pending_upload','inherit');
 INSERT INTO public.document_versions(id,org_id,document_id,version_number,storage_key,original_filename,mime_type,
  size_bytes,sha256,source_kind,is_original_source,status,uploaded_by)
 VALUES(vid,p_org,did,1,objkey,p_filename,p_mime_type,p_size_bytes,p_sha256,p_source_kind,p_source_kind IN ('upload','imported'),
  'pending_upload',(SELECT auth.uid()));
 CASE p_target_type
  WHEN 'project' THEN INSERT INTO public.document_links(org_id,document_id,project_id,document_version_id,purpose_code) VALUES(p_org,did,p_target_id,vid,p_purpose);
  WHEN 'account' THEN INSERT INTO public.document_links(org_id,document_id,account_id,document_version_id,purpose_code) VALUES(p_org,did,p_target_id,vid,p_purpose);
  WHEN 'contact' THEN INSERT INTO public.document_links(org_id,document_id,contact_id,document_version_id,purpose_code) VALUES(p_org,did,p_target_id,vid,p_purpose);
  WHEN 'proposal' THEN INSERT INTO public.document_links(org_id,document_id,proposal_id,document_version_id,purpose_code) VALUES(p_org,did,p_target_id,vid,p_purpose);
  WHEN 'estimate' THEN INSERT INTO public.document_links(org_id,document_id,estimate_id,document_version_id,purpose_code) VALUES(p_org,did,p_target_id,vid,p_purpose);
  WHEN 'import_batch' THEN INSERT INTO public.document_links(org_id,document_id,import_batch_id,document_version_id,purpose_code) VALUES(p_org,did,p_target_id,vid,p_purpose);
  WHEN 'source_transaction' THEN INSERT INTO public.document_links(org_id,document_id,source_transaction_id,document_version_id,purpose_code) VALUES(p_org,did,p_target_id,vid,p_purpose);
  WHEN 'supplier_expense' THEN INSERT INTO public.document_links(org_id,document_id,supplier_expense_id,document_version_id,purpose_code) VALUES(p_org,did,p_target_id,vid,p_purpose);
  ELSE RAISE check_violation USING MESSAGE='Unsupported document link target';
 END CASE;
 PERFORM private.audit(p_org,'document_created','document',did,jsonb_build_object('version_id',vid,'target_type',p_target_type));
 RETURN jsonb_build_object('document_id',did,'version_id',vid,'bucket','private-documents','object_key',objkey);
END $$;
REVOKE ALL ON FUNCTION public.create_document(uuid,text,text,text,text,text,bigint,char,text,uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.create_document(uuid,text,text,text,text,text,bigint,char,text,uuid,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.create_document_version(
 p_org uuid,p_document uuid,p_filename text,p_mime_type text,p_size_bytes bigint,p_sha256 char(64),
 p_source_kind text,p_prior_nonoriginal_decision text DEFAULT 'retain'
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE vid uuid:=gen_random_uuid(); objkey text; next_version integer; d public.documents%ROWTYPE;
BEGIN
 IF NOT private.is_org_member(p_org) OR NOT private.can_edit_document(p_org,p_document) THEN RAISE insufficient_privilege; END IF;
 IF p_source_kind NOT IN ('upload','imported','generated') OR p_prior_nonoriginal_decision NOT IN ('retain','delete_when_eligible')
  OR p_size_bytes IS NULL OR p_size_bytes<0 THEN RAISE check_violation; END IF;
 IF p_source_kind IN ('imported','generated') AND NOT private.has_org_role(p_org,ARRAY['owner','admin','manager']) THEN RAISE insufficient_privilege; END IF;
 SELECT * INTO d FROM public.documents WHERE org_id=p_org AND id=p_document AND lifecycle_status<>'deleted' FOR UPDATE;
 IF NOT FOUND THEN RAISE no_data_found; END IF;
 SELECT coalesce(max(version_number),0)+1 INTO next_version FROM public.document_versions WHERE org_id=p_org AND document_id=p_document;
 objkey:=p_org::text||'/'||vid::text||'/content';
 INSERT INTO public.document_versions(id,org_id,document_id,version_number,storage_key,original_filename,mime_type,
  size_bytes,sha256,source_kind,is_original_source,status,uploaded_by)
 VALUES(vid,p_org,p_document,next_version,objkey,p_filename,p_mime_type,p_size_bytes,p_sha256,p_source_kind,false,
  'pending_upload',(SELECT auth.uid()));
 UPDATE public.document_versions SET retention_decision=p_prior_nonoriginal_decision,
  retention_decided_by=(SELECT auth.uid()),retention_decided_at=now()
 WHERE org_id=p_org AND document_id=p_document AND is_original_source=false AND status<>'purged' AND id<>vid;
 UPDATE public.documents SET lifecycle_status=CASE WHEN current_version_id IS NULL THEN 'pending_upload' ELSE lifecycle_status END,
  updated_at=now() WHERE org_id=p_org AND id=p_document;
 PERFORM private.audit(p_org,'document_version_created','document',p_document,
  jsonb_build_object('version_id',vid,'prior_nonoriginal_decision',p_prior_nonoriginal_decision));
 RETURN jsonb_build_object('document_id',p_document,'version_id',vid,'bucket','private-documents','object_key',objkey);
END $$;
REVOKE ALL ON FUNCTION public.create_document_version(uuid,uuid,text,text,bigint,char,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.create_document_version(uuid,uuid,text,text,bigint,char,text,text) TO authenticated;

-- Completion is reserved for the trusted upload service, which must compute the
-- checksum from uploaded bytes and pass the authenticated actor it already verified.
CREATE OR REPLACE FUNCTION public.complete_document_version(
 p_org uuid,p_version uuid,p_actor uuid,p_verified_sha256 char(64)
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v public.document_versions%ROWTYPE; object_size bigint; object_mime text;
BEGIN
 IF auth.role()<>'service_role' THEN RAISE insufficient_privilege; END IF;
 SELECT * INTO v FROM public.document_versions WHERE org_id=p_org AND id=p_version AND status='pending_upload' FOR UPDATE;
 IF NOT FOUND THEN RETURN false; END IF;
 IF NOT private.actor_can_edit_document(p_org,v.document_id,p_actor) OR v.uploaded_by IS DISTINCT FROM p_actor THEN RAISE insufficient_privilege; END IF;
 SELECT nullif(metadata->>'size','')::bigint,metadata->>'mimetype' INTO object_size,object_mime
  FROM storage.objects WHERE bucket_id=v.storage_bucket AND name=v.storage_key;
 IF NOT FOUND THEN RAISE check_violation USING MESSAGE='Uploaded Storage object is missing'; END IF;
 IF object_size IS NULL OR object_size<>v.size_bytes OR (v.mime_type IS NOT NULL AND object_mime IS DISTINCT FROM v.mime_type)
  OR v.sha256 IS DISTINCT FROM p_verified_sha256 THEN RAISE check_violation USING MESSAGE='Uploaded object metadata or checksum does not match'; END IF;
 UPDATE public.document_versions SET status='available',available_at=now() WHERE org_id=p_org AND id=p_version;
 UPDATE public.documents d SET current_version_id=v.id,storage_bucket=v.storage_bucket,storage_key=v.storage_key,
  original_filename=v.original_filename,mime_type=v.mime_type,size_bytes=v.size_bytes,sha256=v.sha256,
  lifecycle_status='active',deleted_at=NULL,updated_at=now()
 WHERE d.org_id=p_org AND d.id=v.document_id;
 INSERT INTO public.document_usage_events(org_id,document_id,document_version_id,event_type,storage_bytes_delta,actor_user_id)
 VALUES(p_org,v.document_id,v.id,'storage_added',v.size_bytes,p_actor);
 PERFORM private.audit(p_org,'document_version_available','document_version',v.id,jsonb_build_object('document_id',v.document_id));
 RETURN true;
END $$;
REVOKE ALL ON FUNCTION public.complete_document_version(uuid,uuid,uuid,char) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.complete_document_version(uuid,uuid,uuid,char) TO service_role;

CREATE OR REPLACE FUNCTION public.record_document_provider_usage(
 p_org uuid,p_run uuid,p_actor uuid,p_unit_type text,p_unit_count numeric,
 p_estimated_cost numeric,p_actual_cost numeric,p_currency char(3),p_details jsonb DEFAULT '{}'::jsonb
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE r public.document_processing_runs%ROWTYPE; event_id bigint;
BEGIN
 IF auth.role()<>'service_role' THEN RAISE insufficient_privilege; END IF;
 IF p_unit_count<0 OR p_estimated_cost<0 OR p_actual_cost<0 THEN RAISE check_violation; END IF;
 IF NOT private.actor_can_edit_document(p_org,(SELECT document_id FROM public.document_processing_runs WHERE org_id=p_org AND id=p_run),p_actor) THEN RAISE insufficient_privilege; END IF;
 SELECT * INTO r FROM public.document_processing_runs WHERE org_id=p_org AND id=p_run;
 IF NOT FOUND THEN RAISE no_data_found; END IF;
 INSERT INTO public.document_usage_events(org_id,document_id,document_version_id,processing_run_id,event_type,
  unit_type,unit_count,provider,model,estimated_cost,actual_cost,currency_code,details,actor_user_id)
 VALUES(p_org,r.document_id,r.document_version_id,r.id,'provider_usage',p_unit_type,p_unit_count,r.provider,r.model,
  p_estimated_cost,p_actual_cost,p_currency,coalesce(p_details,'{}'::jsonb),p_actor) RETURNING id INTO event_id;
 RETURN event_id;
END $$;
REVOKE ALL ON FUNCTION public.record_document_provider_usage(uuid,uuid,uuid,text,numeric,numeric,numeric,char,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.record_document_provider_usage(uuid,uuid,uuid,text,numeric,numeric,numeric,char,jsonb) TO service_role;

CREATE OR REPLACE FUNCTION private.track_document_processing_usage() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF TG_OP='INSERT' AND NEW.status='running' THEN
  INSERT INTO public.document_usage_events(org_id,document_id,document_version_id,processing_run_id,event_type,provider,model,actor_user_id)
  VALUES(NEW.org_id,NEW.document_id,NEW.document_version_id,NEW.id,'processing_started',NEW.provider,NEW.model,NEW.created_by);
 ELSIF TG_OP='UPDATE' AND OLD.status IS DISTINCT FROM NEW.status AND NEW.status='running' THEN
  INSERT INTO public.document_usage_events(org_id,document_id,document_version_id,processing_run_id,event_type,provider,model,actor_user_id)
  VALUES(NEW.org_id,NEW.document_id,NEW.document_version_id,NEW.id,'processing_started',NEW.provider,NEW.model,NEW.created_by);
 ELSIF TG_OP='UPDATE' AND OLD.status IS DISTINCT FROM NEW.status AND NEW.status IN ('succeeded','failed','needs_review','cancelled') THEN
  INSERT INTO public.document_usage_events(org_id,document_id,document_version_id,processing_run_id,event_type,provider,model,actor_user_id)
  VALUES(NEW.org_id,NEW.document_id,NEW.document_version_id,NEW.id,'processing_completed',NEW.provider,NEW.model,NEW.created_by);
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
END $$;
CREATE TRIGGER track_document_processing_usage AFTER INSERT OR UPDATE OF status
 ON public.document_processing_runs FOR EACH ROW EXECUTE FUNCTION private.track_document_processing_usage();

CREATE OR REPLACE FUNCTION public.set_document_restriction(p_org uuid,p_document uuid,p_restricted boolean) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NOT private.has_org_role(p_org,ARRAY['owner','admin','manager']) THEN RAISE insufficient_privilege; END IF;
 UPDATE public.documents SET access_mode=CASE WHEN p_restricted THEN 'restricted' ELSE 'inherit' END,updated_at=now()
  WHERE org_id=p_org AND id=p_document AND deleted_at IS NULL;
 IF NOT FOUND THEN RAISE no_data_found; END IF;
END $$;
CREATE OR REPLACE FUNCTION public.set_document_category_policy(p_org uuid,p_category text,p_restricted boolean) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NOT private.has_org_role(p_org,ARRAY['owner','admin','manager']) THEN RAISE insufficient_privilege; END IF;
 IF NOT private.validate_picklist(p_org,'document_type',p_category) THEN RAISE check_violation USING MESSAGE='Unknown document category'; END IF;
 INSERT INTO public.document_category_policies(org_id,category_code,access_mode,created_by,updated_by)
 VALUES(p_org,p_category,CASE WHEN p_restricted THEN 'restricted' ELSE 'organization' END,(SELECT auth.uid()),(SELECT auth.uid()))
 ON CONFLICT(org_id,category_code) DO UPDATE SET access_mode=excluded.access_mode,updated_by=excluded.updated_by,updated_at=now();
END $$;
CREATE OR REPLACE FUNCTION public.grant_document_access(p_org uuid,p_document uuid,p_auth_user uuid DEFAULT NULL,p_role text DEFAULT NULL) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE gid uuid;
BEGIN
 IF NOT private.has_org_role(p_org,ARRAY['owner','admin','manager']) THEN RAISE insufficient_privilege; END IF;
 INSERT INTO public.document_access_grants(org_id,document_id,auth_user_id,role_code,created_by)
 VALUES(p_org,p_document,p_auth_user,p_role,(SELECT auth.uid())) RETURNING id INTO gid;
 RETURN gid;
END $$;
CREATE OR REPLACE FUNCTION public.grant_document_category_access(p_org uuid,p_category text,p_auth_user uuid DEFAULT NULL,p_role text DEFAULT NULL) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE gid uuid;
BEGIN
 IF NOT private.has_org_role(p_org,ARRAY['owner','admin','manager']) THEN RAISE insufficient_privilege; END IF;
 INSERT INTO public.document_access_grants(org_id,category_code,auth_user_id,role_code,created_by)
 VALUES(p_org,p_category,p_auth_user,p_role,(SELECT auth.uid())) RETURNING id INTO gid;
 RETURN gid;
END $$;
CREATE OR REPLACE FUNCTION public.revoke_document_access_grant(p_org uuid,p_grant uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE g public.document_access_grants%ROWTYPE;
BEGIN
 IF NOT private.has_org_role(p_org,ARRAY['owner','admin','manager']) THEN RAISE insufficient_privilege; END IF;
 SELECT * INTO g FROM public.document_access_grants WHERE org_id=p_org AND id=p_grant FOR UPDATE;
 IF NOT FOUND THEN RETURN false; END IF;
 DELETE FROM public.document_access_grants WHERE org_id=p_org AND id=p_grant;
 RETURN true;
END $$;

CREATE OR REPLACE FUNCTION public.create_document_retention_hold(
 p_org uuid,p_version uuid,p_hold_type text,p_reference_type text,p_reference_id uuid,p_reason text
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE hid uuid;
BEGIN
 IF NOT private.has_org_role(p_org,ARRAY['owner','admin','manager']) THEN RAISE insufficient_privilege; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.document_versions WHERE org_id=p_org AND id=p_version AND status<>'purged') THEN RAISE no_data_found; END IF;
 INSERT INTO public.document_retention_holds(org_id,document_version_id,hold_type,reference_type,reference_id,reason,created_by)
 VALUES(p_org,p_version,p_hold_type,p_reference_type,p_reference_id,p_reason,(SELECT auth.uid())) RETURNING id INTO hid;
 PERFORM private.audit(p_org,'document_retention_hold_created','document_version',p_version,jsonb_build_object('hold_id',hid,'type',p_hold_type));
 RETURN hid;
END $$;
CREATE OR REPLACE FUNCTION public.release_document_retention_hold(p_org uuid,p_hold uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v uuid;
BEGIN
 IF NOT private.has_org_role(p_org,ARRAY['owner','admin']) THEN RAISE insufficient_privilege; END IF;
 UPDATE public.document_retention_holds SET status='released',released_by=(SELECT auth.uid()),released_at=now()
  WHERE org_id=p_org AND id=p_hold AND status='active' RETURNING document_version_id INTO v;
 IF NOT FOUND THEN RETURN false; END IF;
 PERFORM private.audit(p_org,'document_retention_hold_released','document_version',v,jsonb_build_object('hold_id',p_hold));
 RETURN true;
END $$;
CREATE OR REPLACE FUNCTION public.set_document_run_provenance_retained(p_org uuid,p_run uuid,p_retain boolean) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v uuid;
BEGIN
 IF p_retain AND NOT private.has_org_role(p_org,ARRAY['owner','admin','manager']) THEN RAISE insufficient_privilege; END IF;
 IF NOT p_retain AND NOT private.has_org_role(p_org,ARRAY['owner','admin']) THEN RAISE insufficient_privilege; END IF;
 UPDATE public.document_processing_runs SET retain_provenance=p_retain WHERE org_id=p_org AND id=p_run RETURNING document_version_id INTO v;
 IF NOT FOUND THEN RETURN false; END IF;
 PERFORM private.audit(p_org,'document_analysis_retention_changed','document_version',v,jsonb_build_object('run_id',p_run,'retain',p_retain));
 RETURN true;
END $$;

CREATE OR REPLACE FUNCTION public.set_document_version_retention_decision(
 p_org uuid,p_version uuid,p_decision text
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NOT private.has_org_role(p_org,ARRAY['owner','admin','manager']) THEN RAISE insufficient_privilege; END IF;
 IF p_decision NOT IN ('retain','delete_when_eligible') THEN RAISE check_violation; END IF;
 UPDATE public.document_versions SET retention_decision=p_decision,retention_decided_by=(SELECT auth.uid()),retention_decided_at=now()
  WHERE org_id=p_org AND id=p_version AND NOT is_original_source AND status<>'purged';
 IF NOT FOUND THEN RAISE check_violation USING MESSAGE='Original or unavailable version retention cannot be changed'; END IF;
 PERFORM private.audit(p_org,'document_retention_decision','document_version',p_version,jsonb_build_object('decision',p_decision));
 RETURN true;
END $$;
CREATE OR REPLACE FUNCTION public.retire_document(p_org uuid,p_document uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NOT private.has_org_role(p_org,ARRAY['owner','admin','manager']) THEN RAISE insufficient_privilege; END IF;
 IF EXISTS(SELECT 1 FROM public.import_batches WHERE org_id=p_org AND file_document_id=p_document)
  OR EXISTS(SELECT 1 FROM public.source_transactions WHERE org_id=p_org AND document_id=p_document)
  OR EXISTS(SELECT 1 FROM public.supplier_expenses WHERE org_id=p_org AND document_id=p_document) THEN
  RAISE check_violation USING MESSAGE='Document remains required by a business record';
 END IF;
 IF EXISTS(SELECT 1 FROM public.document_versions v WHERE v.org_id=p_org AND v.document_id=p_document
  AND private.document_version_has_hold(p_org,v.id)) THEN RAISE check_violation USING MESSAGE='Document has a retention hold'; END IF;
 UPDATE public.documents SET lifecycle_status='deleted',deleted_at=now(),current_version_id=NULL,updated_at=now()
  WHERE org_id=p_org AND id=p_document AND lifecycle_status<>'deleted';
 IF NOT FOUND THEN RETURN false; END IF;
 DELETE FROM public.document_links WHERE org_id=p_org AND document_id=p_document;
 PERFORM private.audit(p_org,'document_retired','document',p_document,'{}');
 RETURN true;
END $$;

CREATE OR REPLACE FUNCTION public.purge_document_version(p_org uuid,p_version uuid) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v public.document_versions%ROWTYPE;
BEGIN
 IF NOT private.has_org_role(p_org,ARRAY['owner','admin']) THEN RAISE insufficient_privilege; END IF;
 SELECT * INTO v FROM public.document_versions WHERE org_id=p_org AND id=p_version FOR UPDATE;
 IF NOT FOUND OR v.status IN ('purged','purge_pending') THEN RAISE no_data_found; END IF;
 IF v.is_original_source THEN RAISE check_violation USING MESSAGE='Original source versions cannot be purged'; END IF;
 IF EXISTS(SELECT 1 FROM public.documents d WHERE d.org_id=p_org AND d.id=v.document_id AND d.current_version_id=v.id) THEN
  RAISE check_violation USING MESSAGE='Current document version cannot be purged';
 END IF;
 IF NOT private.document_version_cleanup_eligible(p_org,p_version) THEN
  RAISE check_violation USING MESSAGE='Version is not eligible for cleanup';
 END IF;
 UPDATE public.document_versions SET status='purge_pending' WHERE org_id=p_org AND id=p_version;
 PERFORM private.audit(p_org,'document_version_purge_approved','document_version',p_version,
  jsonb_build_object('decision',v.retention_decision,'object_key',v.storage_key));
 RETURN v.storage_bucket||'/'||v.storage_key;
END $$;
CREATE OR REPLACE FUNCTION public.finalize_document_version_purge(p_org uuid,p_version uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v public.document_versions%ROWTYPE;
BEGIN
 IF NOT private.has_org_role(p_org,ARRAY['owner','admin']) THEN RAISE insufficient_privilege; END IF;
 SELECT * INTO v FROM public.document_versions WHERE org_id=p_org AND id=p_version AND status='purge_pending' FOR UPDATE;
 IF NOT FOUND THEN RETURN false; END IF;
 IF EXISTS(SELECT 1 FROM storage.objects WHERE bucket_id=v.storage_bucket AND name=v.storage_key) THEN
  RAISE check_violation USING MESSAGE='Storage object must be removed through the Storage API first';
 END IF;
 IF v.is_original_source OR private.document_version_has_hold(p_org,p_version) THEN RAISE check_violation USING MESSAGE='Version became ineligible for purge'; END IF;
 UPDATE public.document_versions SET status='purged',purged_at=now() WHERE org_id=p_org AND id=p_version;
 INSERT INTO public.document_usage_events(org_id,document_id,document_version_id,event_type,storage_bytes_delta,actor_user_id)
 VALUES(p_org,v.document_id,v.id,'storage_removed',-coalesce(v.size_bytes,0),(SELECT auth.uid()));
 PERFORM private.audit(p_org,'document_version_purged','document_version',p_version,jsonb_build_object('object_key',v.storage_key));
 RETURN true;
END $$;

-- Storage policies use the version row as the sole object-to-tenant binding.
DROP POLICY IF EXISTS doc_read ON storage.objects;
DROP POLICY IF EXISTS doc_insert ON storage.objects;
DROP POLICY IF EXISTS doc_update ON storage.objects;
DROP POLICY IF EXISTS doc_delete ON storage.objects;
CREATE OR REPLACE FUNCTION private.can_access_document_path(p_name text) RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE parts text[]; oid uuid; vid uuid; did uuid;
BEGIN
 parts:=storage.foldername(p_name);
 IF cardinality(parts)<>2 THEN RETURN false; END IF;
 BEGIN oid:=parts[1]::uuid; vid:=parts[2]::uuid; EXCEPTION WHEN invalid_text_representation THEN RETURN false; END;
 SELECT v.document_id INTO did FROM public.document_versions v JOIN public.documents d ON d.org_id=v.org_id AND d.id=v.document_id
 WHERE v.org_id=oid AND v.id=vid AND v.storage_bucket='private-documents' AND v.storage_key=p_name
  AND v.status='available' AND d.deleted_at IS NULL AND d.lifecycle_status='active';
 RETURN did IS NOT NULL AND private.can_access_document(oid,did);
END $$;
CREATE OR REPLACE FUNCTION private.can_upload_document_path(p_name text) RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE parts text[]; oid uuid; vid uuid; did uuid;
BEGIN
 parts:=storage.foldername(p_name);
 IF cardinality(parts)<>2 THEN RETURN false; END IF;
 BEGIN oid:=parts[1]::uuid; vid:=parts[2]::uuid; EXCEPTION WHEN invalid_text_representation THEN RETURN false; END;
 SELECT v.document_id INTO did FROM public.document_versions v
 WHERE v.org_id=oid AND v.id=vid AND v.storage_bucket='private-documents' AND v.storage_key=p_name AND v.status='pending_upload';
 RETURN did IS NOT NULL AND private.is_org_member(oid) AND private.can_edit_document(oid,did);
END $$;
-- Retain the Phase 1E predicate signature for older SQL callers.
DROP FUNCTION IF EXISTS private.can_access_document_path(text,boolean);
CREATE OR REPLACE FUNCTION private.can_access_document_path(p_name text,p_write boolean) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT CASE WHEN p_write THEN private.can_upload_document_path(p_name)
             ELSE private.can_access_document_path(p_name) END
$$;
CREATE OR REPLACE FUNCTION private.can_delete_document_path(p_name text) RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE parts text[]; oid uuid; vid uuid;
BEGIN
 parts:=storage.foldername(p_name);
 IF cardinality(parts)<>2 THEN RETURN false; END IF;
 BEGIN oid:=parts[1]::uuid; vid:=parts[2]::uuid; EXCEPTION WHEN invalid_text_representation THEN RETURN false; END;
 RETURN private.has_org_role(oid,ARRAY['owner','admin']) AND EXISTS(
  SELECT 1 FROM public.document_versions v WHERE v.org_id=oid AND v.id=vid AND v.storage_bucket='private-documents'
   AND v.storage_key=p_name AND v.status='purge_pending' AND NOT v.is_original_source
   AND NOT private.document_version_has_hold(oid,vid));
END $$;
REVOKE ALL ON FUNCTION private.can_access_document_path(text),private.can_upload_document_path(text),
 private.can_delete_document_path(text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION private.can_access_document_path(text,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION private.can_access_document_path(text),private.can_upload_document_path(text),
 private.can_delete_document_path(text) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_access_document_path(text,boolean) TO authenticated;
CREATE POLICY doc_read ON storage.objects FOR SELECT TO authenticated
 USING(bucket_id='private-documents' AND private.can_access_document_path(name));
CREATE POLICY doc_insert ON storage.objects FOR INSERT TO authenticated
 WITH CHECK(bucket_id='private-documents' AND private.can_upload_document_path(name));
CREATE POLICY doc_delete ON storage.objects FOR DELETE TO authenticated
 USING(bucket_id='private-documents' AND private.can_delete_document_path(name));

-- Audit and usage rows are durable. They are never cascaded when a file is purged.
CREATE OR REPLACE FUNCTION private.audit_document_security_change() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE oid uuid; entity uuid; act text; details jsonb;
BEGIN
 oid:=coalesce(NEW.org_id,OLD.org_id);
 IF TG_TABLE_NAME='documents' THEN entity:=coalesce(NEW.id,OLD.id); act:='document_metadata_changed';
  details:=jsonb_build_object('access_mode',coalesce(NEW.access_mode,OLD.access_mode),'category',coalesce(NEW.document_type_code,OLD.document_type_code));
 ELSIF TG_TABLE_NAME='document_category_policies' THEN entity:=NULL; act:='document_category_policy_changed';
  details:=jsonb_build_object('category',coalesce(NEW.category_code,OLD.category_code),'access_mode',coalesce(NEW.access_mode,OLD.access_mode));
 ELSE entity:=coalesce(NEW.id,OLD.id); act:='document_access_grant_changed';
  details:=jsonb_build_object('document_id',coalesce(NEW.document_id,OLD.document_id),'category',coalesce(NEW.category_code,OLD.category_code),'auth_user_id',coalesce(NEW.auth_user_id,OLD.auth_user_id),'role',coalesce(NEW.role_code,OLD.role_code));
 END IF;
 PERFORM private.audit(oid,lower(TG_OP)||'_'||act,CASE WHEN TG_TABLE_NAME='documents' THEN 'document' ELSE TG_TABLE_NAME END,entity,details);
 IF TG_OP='DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
END $$;
CREATE TRIGGER audit_document_security AFTER UPDATE OF access_mode,document_type_code ON public.documents
 FOR EACH ROW EXECUTE FUNCTION private.audit_document_security_change();
CREATE TRIGGER audit_document_category_policy AFTER INSERT OR UPDATE OR DELETE ON public.document_category_policies
 FOR EACH ROW EXECUTE FUNCTION private.audit_document_security_change();
CREATE TRIGGER audit_document_access_grant AFTER INSERT OR UPDATE OR DELETE ON public.document_access_grants
 FOR EACH ROW EXECUTE FUNCTION private.audit_document_security_change();

-- No ordinary client can directly mutate version lifecycle, holds, runs, or usage.
GRANT EXECUTE ON FUNCTION public.set_document_restriction(uuid,uuid,boolean),
 public.set_document_category_policy(uuid,text,boolean),public.grant_document_access(uuid,uuid,uuid,text),
 public.grant_document_category_access(uuid,text,uuid,text),public.revoke_document_access_grant(uuid,uuid),
 public.create_document_retention_hold(uuid,uuid,text,text,uuid,text),public.release_document_retention_hold(uuid,uuid),
 public.set_document_run_provenance_retained(uuid,uuid,boolean),public.set_document_version_retention_decision(uuid,uuid,text),
 public.retire_document(uuid,uuid),public.purge_document_version(uuid,uuid),
 public.finalize_document_version_purge(uuid,uuid) TO authenticated;

-- Client writes are limited to scoped association links and explicit security RPCs.
DROP POLICY op_insert ON public.documents;
DROP POLICY op_update ON public.documents;
DROP POLICY op_insert ON public.document_extractions;
DROP POLICY op_update ON public.document_extractions;
REVOKE INSERT,UPDATE,DELETE ON public.documents,public.document_versions,public.document_extractions FROM authenticated;
REVOKE INSERT,UPDATE,DELETE ON public.document_processing_runs,public.document_retention_holds,
 public.document_usage_events,public.document_external_references,public.document_source_connections FROM authenticated;
REVOKE INSERT,UPDATE,DELETE ON public.document_category_policies,public.document_access_grants FROM authenticated;
GRANT SELECT ON public.documents,public.document_versions,public.document_links,public.document_extractions,
 public.document_processing_runs,public.document_category_policies,public.document_access_grants,
 public.document_retention_holds,public.document_usage_events,public.document_source_connections,
 public.document_external_references TO authenticated;
GRANT INSERT,UPDATE,DELETE ON public.document_links TO authenticated;
GRANT INSERT,UPDATE,SELECT ON public.documents,public.document_versions,public.document_extractions,
 public.document_processing_runs,public.document_retention_holds,public.document_usage_events,
 public.document_external_references,public.document_source_connections,public.document_category_policies,
 public.document_access_grants TO service_role;

COMMIT;
