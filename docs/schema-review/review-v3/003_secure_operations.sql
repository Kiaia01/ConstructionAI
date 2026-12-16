-- Secure workflows and grants. Apply after 001 and 002 on a fresh Supabase database.
BEGIN;

-- Alias approvals retain original approver and timestamp when archived.
ALTER TABLE public.project_aliases DROP CONSTRAINT project_aliases_check;
ALTER TABLE public.project_aliases ADD CONSTRAINT project_alias_approval_history_ck
 CHECK ((approved_by IS NULL) = (approved_at IS NULL) AND (status NOT IN ('approved','archived') OR approved_by IS NOT NULL));

-- Validate business roles and same-customer references at write time.
CREATE OR REPLACE FUNCTION private.validate_account_links() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE t uuid; c uuid;
BEGIN
 IF TG_TABLE_NAME='account_contacts' THEN
  IF NOT EXISTS(SELECT 1 FROM public.accounts p WHERE p.org_id=NEW.org_id AND p.id=NEW.account_id)
   OR NOT EXISTS(SELECT 1 FROM public.contacts c WHERE c.org_id=NEW.org_id AND c.id=NEW.contact_id) THEN RAISE foreign_key_violation; END IF;
 ELSIF TG_TABLE_NAME='projects' THEN
  IF NOT EXISTS(SELECT 1 FROM public.account_roles r WHERE r.org_id=NEW.org_id AND r.account_id=NEW.customer_account_id AND r.role_code='customer') THEN RAISE check_violation USING MESSAGE='Project customer must have customer role'; END IF;
 ELSIF TG_TABLE_NAME='proposals' THEN
  IF NOT EXISTS(SELECT 1 FROM public.account_roles r WHERE r.org_id=NEW.org_id AND r.account_id=NEW.customer_account_id AND r.role_code='customer') THEN RAISE check_violation USING MESSAGE='Proposal customer must have customer role'; END IF;
  IF NEW.project_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.projects p WHERE p.org_id=NEW.org_id AND p.id=NEW.project_id AND p.customer_account_id=NEW.customer_account_id) THEN RAISE check_violation USING MESSAGE='Proposal and project customer must match'; END IF;
  IF NEW.primary_contact_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.account_contacts pc WHERE pc.org_id=NEW.org_id AND pc.account_id=NEW.customer_account_id AND pc.contact_id=NEW.primary_contact_id) THEN RAISE check_violation USING MESSAGE='Proposal contact must be linked to customer'; END IF;
 ELSIF TG_TABLE_NAME='project_accounts' THEN
  IF NOT EXISTS(SELECT 1 FROM public.account_roles r WHERE r.org_id=NEW.org_id AND r.account_id=NEW.account_id AND r.role_code=NEW.relationship_code) THEN RAISE check_violation USING MESSAGE='Project account relationship requires matching account role'; END IF;
 ELSIF TG_TABLE_NAME='supplier_accounts' THEN
  IF NOT EXISTS(SELECT 1 FROM public.account_roles r WHERE r.org_id=NEW.org_id AND r.account_id=NEW.supplier_id AND r.role_code IN ('supplier','subcontractor','general_contractor')) THEN RAISE check_violation USING MESSAGE='Supplier account requires supplier, subcontractor or general contractor role'; END IF;
 ELSIF TG_TABLE_NAME='project_contacts' THEN
  SELECT customer_account_id INTO c FROM public.projects WHERE org_id=NEW.org_id AND id=NEW.project_id;
  IF NOT EXISTS(SELECT 1 FROM public.account_contacts pc WHERE pc.org_id=NEW.org_id AND pc.account_id=c AND pc.contact_id=NEW.contact_id) THEN RAISE check_violation USING MESSAGE='Project contact must be linked to project customer'; END IF;
 ELSIF TG_TABLE_NAME='supplier_expenses' THEN
  IF NOT EXISTS(SELECT 1 FROM public.account_roles r WHERE r.org_id=NEW.org_id AND r.account_id=NEW.supplier_id AND r.role_code IN ('supplier','subcontractor','general_contractor')) THEN RAISE check_violation USING MESSAGE='Expense account requires supplier, subcontractor or general contractor role'; END IF;
  IF NEW.supplier_account_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.supplier_accounts a WHERE a.org_id=NEW.org_id AND a.id=NEW.supplier_account_id AND a.supplier_id=NEW.supplier_id) THEN RAISE check_violation USING MESSAGE='Supplier account must belong to expense supplier'; END IF;
  IF NEW.project_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.projects p WHERE p.org_id=NEW.org_id AND p.id=NEW.project_id) THEN RAISE foreign_key_violation; END IF;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER validate_account_contact BEFORE INSERT OR UPDATE ON public.account_contacts FOR EACH ROW EXECUTE FUNCTION private.validate_account_links();
CREATE TRIGGER validate_project_customer BEFORE INSERT OR UPDATE ON public.projects FOR EACH ROW EXECUTE FUNCTION private.validate_account_links();
CREATE TRIGGER validate_proposal_links BEFORE INSERT OR UPDATE ON public.proposals FOR EACH ROW EXECUTE FUNCTION private.validate_account_links();
CREATE TRIGGER validate_supplier_account BEFORE INSERT OR UPDATE ON public.supplier_accounts FOR EACH ROW EXECUTE FUNCTION private.validate_account_links();
CREATE TRIGGER validate_project_account_role BEFORE INSERT OR UPDATE ON public.project_accounts FOR EACH ROW EXECUTE FUNCTION private.validate_account_links();
CREATE TRIGGER validate_project_contact BEFORE INSERT OR UPDATE ON public.project_contacts FOR EACH ROW EXECUTE FUNCTION private.validate_account_links();
CREATE TRIGGER validate_expense_supplier BEFORE INSERT OR UPDATE ON public.supplier_expenses FOR EACH ROW EXECUTE FUNCTION private.validate_account_links();

-- Audit helper is called only inside definer workflows. Never accepts actor identity from caller.
CREATE OR REPLACE FUNCTION private.audit(p_org uuid,p_action text,p_type text,p_id uuid,p_details jsonb) RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path='' AS $$
 INSERT INTO public.audit_events(org_id,actor_user_id,action,entity_type,entity_id,details)
 VALUES(p_org,(SELECT auth.uid()),p_action,p_type,p_id,coalesce(p_details,'{}'::jsonb)) $$;
REVOKE ALL ON FUNCTION private.audit(uuid,text,text,uuid,jsonb) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.approve_project_alias(p_org uuid,p_alias uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NOT private.has_org_role(p_org,ARRAY['owner','admin']) THEN RAISE insufficient_privilege; END IF;
 UPDATE public.project_aliases SET status='approved',approved_by=(SELECT auth.uid()),approved_at=now()
 WHERE org_id=p_org AND id=p_alias AND status='pending';
 IF FOUND THEN PERFORM private.audit(p_org,'alias_approved','project_alias',p_alias,'{}'); RETURN true; END IF;
 RETURN false;
END $$;
CREATE OR REPLACE FUNCTION public.archive_project_alias(p_org uuid,p_alias uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NOT private.has_org_role(p_org,ARRAY['owner','admin']) THEN RAISE insufficient_privilege; END IF;
 UPDATE public.project_aliases SET status='archived' WHERE org_id=p_org AND id=p_alias AND status IN ('pending','approved');
 IF FOUND THEN PERFORM private.audit(p_org,'alias_archived','project_alias',p_alias,'{}'); RETURN true; END IF;
 RETURN false;
END $$;

CREATE OR REPLACE FUNCTION public.approve_estimate(p_org uuid,p_estimate uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NOT private.has_org_role(p_org,ARRAY['owner','admin','manager']) THEN RAISE insufficient_privilege; END IF;
 UPDATE public.estimates e SET status='approved',total_internal_cost=coalesce((SELECT sum(l.extended_cost) FROM public.estimate_lines l WHERE l.org_id=p_org AND l.estimate_id=e.id),0) WHERE e.org_id=p_org AND e.id=p_estimate AND e.status IN ('draft','review');
 IF FOUND THEN PERFORM private.audit(p_org,'estimate_approved','estimate',p_estimate,'{}'); RETURN true; END IF;
 RETURN false;
END $$;

CREATE OR REPLACE FUNCTION public.award_proposal(p_org uuid,p_version uuid,p_project uuid,p_project_number text,p_project_name text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v public.proposal_versions%ROWTYPE; pr public.proposals%ROWTYPE; pid uuid; est public.estimates%ROWTYPE; b uuid; total_cost numeric(14,2);
BEGIN
 IF NOT private.has_org_role(p_org,ARRAY['owner','admin','manager']) THEN RAISE insufficient_privilege; END IF;
 SELECT * INTO v FROM public.proposal_versions WHERE org_id=p_org AND id=p_version FOR UPDATE;
 IF NOT FOUND OR v.status NOT IN ('issued') THEN RAISE check_violation USING MESSAGE='Only an issued proposal version can be awarded'; END IF;
 SELECT * INTO pr FROM public.proposals WHERE org_id=p_org AND id=v.proposal_id FOR UPDATE;
 IF v.estimate_id IS NULL THEN RAISE check_violation USING MESSAGE='Award requires an estimate'; END IF;
 SELECT * INTO est FROM public.estimates WHERE org_id=p_org AND id=v.estimate_id FOR UPDATE;
 IF est.proposal_id<>pr.id OR est.status<>'approved' THEN RAISE check_violation USING MESSAGE='Approved estimate must belong to proposal'; END IF;
 SELECT coalesce(sum(extended_cost),0) INTO total_cost FROM public.estimate_lines WHERE org_id=p_org AND estimate_id=est.id;
 IF p_project IS NULL THEN
  IF p_project_number IS NULL OR p_project_name IS NULL THEN RAISE check_violation USING MESSAGE='New project number and name are required'; END IF;
  INSERT INTO public.projects(org_id,project_number,name,customer_account_id,manager_employee_id,project_type_code,status_code,site_address,description,contract_value,budget_cost)
  VALUES(p_org,p_project_number,p_project_name,pr.customer_account_id,pr.owner_employee_id,NULL,'planned',pr.site_address,pr.scope_summary,v.quoted_price,total_cost) RETURNING id INTO pid;
 ELSE
  SELECT id INTO pid FROM public.projects WHERE org_id=p_org AND id=p_project AND customer_account_id=pr.customer_account_id FOR UPDATE;
  IF pid IS NULL THEN RAISE check_violation USING MESSAGE='Existing project must belong to proposal customer'; END IF;
 END IF;
 IF EXISTS(SELECT 1 FROM public.project_cost_baselines WHERE org_id=p_org AND project_id=pid AND baseline_kind='initial_award') THEN
  INSERT INTO public.project_cost_baselines(org_id,project_id,proposal_id,proposal_version_id,estimate_id,baseline_kind,accepted_cost,accepted_price,currency_code,accepted_by)
  VALUES(p_org,pid,pr.id,v.id,est.id,'additional_award',total_cost,v.quoted_price,v.currency_code,(SELECT auth.uid())) RETURNING id INTO b;
 ELSE
  INSERT INTO public.project_cost_baselines(org_id,project_id,proposal_id,proposal_version_id,estimate_id,baseline_kind,accepted_cost,accepted_price,currency_code,accepted_by)
  VALUES(p_org,pid,pr.id,v.id,est.id,'initial_award',total_cost,v.quoted_price,v.currency_code,(SELECT auth.uid())) RETURNING id INTO b;
 END IF;
 INSERT INTO public.project_cost_baseline_lines(org_id,baseline_id,line_number,line_type_code,description,quantity,unit_code,unit_cost,extended_cost)
 SELECT org_id,b,line_number,line_type_code,description,purchase_quantity,unit_code,unit_cost,extended_cost FROM public.estimate_lines WHERE org_id=p_org AND estimate_id=est.id;
 UPDATE public.proposal_versions SET status='accepted',accepted_at=now() WHERE org_id=p_org AND id=v.id;
 UPDATE public.proposals SET project_id=pid,status_code='won',decided_at=now() WHERE org_id=p_org AND id=pr.id;
 PERFORM private.audit(p_org,'proposal_awarded','proposal',pr.id,jsonb_build_object('version_id',v.id,'project_id',pid,'baseline_id',b));
 RETURN pid;
END $$;

-- Membership functions are service-role only. Invitations are created by Auth Admin API first.
CREATE OR REPLACE FUNCTION public.set_membership(p_org uuid,p_user uuid,p_employee uuid,p_role text,p_status text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF auth.role()<>'service_role' AND NOT private.has_org_role(p_org,ARRAY['owner','admin']) THEN RAISE insufficient_privilege; END IF;
 IF p_role NOT IN ('owner','admin','manager','bookkeeper','employee','viewer') OR p_status NOT IN ('invited','active','suspended','revoked') THEN RAISE check_violation; END IF;
 INSERT INTO public.organization_memberships(org_id,auth_user_id,employee_id,role,status) VALUES(p_org,p_user,p_employee,p_role,p_status)
 ON CONFLICT(org_id,auth_user_id) DO UPDATE SET employee_id=excluded.employee_id,role=excluded.role,status=excluded.status,updated_at=now();
 PERFORM private.audit(p_org,'membership_changed','membership',NULL,jsonb_build_object('user_id',p_user,'role',p_role,'status',p_status));
END $$;
REVOKE ALL ON FUNCTION public.set_membership(uuid,uuid,uuid,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.set_membership(uuid,uuid,uuid,text,text) TO service_role;

-- Tenant picklist codes cannot shadow seeded codes; defaults resolve only to active valid choices.
CREATE OR REPLACE FUNCTION private.validate_tenant_picklist_write() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF TG_TABLE_NAME='tenant_picklist_values' AND EXISTS(SELECT 1 FROM public.picklist_values v WHERE v.list_key=NEW.list_key AND v.code=NEW.code) THEN RAISE check_violation USING MESSAGE='Tenant value cannot shadow system code'; END IF;
 IF TG_TABLE_NAME='tenant_picklist_overrides' AND NOT EXISTS(SELECT 1 FROM public.picklist_values v JOIN public.picklist_definitions d USING(list_key) WHERE v.list_key=NEW.list_key AND v.code=NEW.code AND d.mode IN ('tenant_extend','tenant_override')) THEN RAISE check_violation USING MESSAGE='System value is not tenant-overridable'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER tenant_custom_picklist_guard BEFORE INSERT OR UPDATE ON public.tenant_picklist_values FOR EACH ROW EXECUTE FUNCTION private.validate_tenant_picklist_write();
CREATE TRIGGER tenant_override_guard BEFORE INSERT OR UPDATE ON public.tenant_picklist_overrides FOR EACH ROW EXECUTE FUNCTION private.validate_tenant_picklist_write();
CREATE OR REPLACE FUNCTION public.resolve_field_default(p_org uuid,p_field text,p_list text) RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT CASE WHEN private.validate_picklist(p_org,p_list,d.value_code) THEN d.value_code ELSE NULL END FROM public.tenant_field_defaults d JOIN public.picklist_field_registry r ON r.field_key=d.field_key AND r.list_key=d.list_key WHERE d.org_id=p_org AND d.field_key=p_field AND d.list_key=p_list AND p_list=r.list_key AND private.is_org_member(p_org) $$;
CREATE OR REPLACE FUNCTION private.validate_default() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN IF NOT EXISTS(SELECT 1 FROM public.picklist_field_registry r WHERE r.field_key=NEW.field_key AND r.list_key=NEW.list_key) OR NOT private.validate_picklist(NEW.org_id,NEW.list_key,NEW.value_code) THEN RAISE check_violation USING MESSAGE='Invalid field default or field/list mapping'; END IF; RETURN NEW; END $$;
CREATE TRIGGER tenant_default_guard BEFORE INSERT OR UPDATE ON public.tenant_field_defaults FOR EACH ROW EXECUTE FUNCTION private.validate_default();
CREATE OR REPLACE FUNCTION private.protect_in_use_picklist() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE r record; in_use boolean; tenant uuid; code text; list text;
BEGIN
 IF TG_OP<>'UPDATE' OR coalesce(NEW.is_active,true) THEN RETURN NEW; END IF;
 tenant:=NEW.org_id; code:=NEW.code; list:=NEW.list_key;
 FOR r IN SELECT relation_table,relation_column FROM public.picklist_field_registry WHERE list_key=list LOOP
  EXECUTE format('SELECT EXISTS(SELECT 1 FROM public.%I WHERE org_id=$1 AND %I=$2)',r.relation_table,r.relation_column) INTO in_use USING tenant,code;
  IF in_use THEN RAISE check_violation USING MESSAGE='Picklist value is in use'; END IF;
 END LOOP;
 RETURN NEW;
END $$;
CREATE TRIGGER protect_custom_picklist_use BEFORE UPDATE OF is_active ON public.tenant_picklist_values FOR EACH ROW EXECUTE FUNCTION private.protect_in_use_picklist();
CREATE TRIGGER protect_override_picklist_use BEFORE UPDATE OF is_active ON public.tenant_picklist_overrides FOR EACH ROW EXECUTE FUNCTION private.protect_in_use_picklist();

CREATE POLICY tenant_picklist_custom_insert ON public.tenant_picklist_values FOR INSERT TO authenticated WITH CHECK(private.has_org_role(org_id,ARRAY['owner','admin']));
CREATE POLICY tenant_picklist_custom_update ON public.tenant_picklist_values FOR UPDATE TO authenticated USING(private.has_org_role(org_id,ARRAY['owner','admin'])) WITH CHECK(private.has_org_role(org_id,ARRAY['owner','admin']));
CREATE POLICY tenant_override_custom_insert ON public.tenant_picklist_overrides FOR INSERT TO authenticated WITH CHECK(private.has_org_role(org_id,ARRAY['owner','admin']));
CREATE POLICY tenant_override_custom_update ON public.tenant_picklist_overrides FOR UPDATE TO authenticated USING(private.has_org_role(org_id,ARRAY['owner','admin'])) WITH CHECK(private.has_org_role(org_id,ARRAY['owner','admin']));
CREATE POLICY tenant_default_custom_insert ON public.tenant_field_defaults FOR INSERT TO authenticated WITH CHECK(private.has_org_role(org_id,ARRAY['owner','admin']));
CREATE POLICY tenant_default_custom_update ON public.tenant_field_defaults FOR UPDATE TO authenticated USING(private.has_org_role(org_id,ARRAY['owner','admin'])) WITH CHECK(private.has_org_role(org_id,ARRAY['owner','admin']));
GRANT INSERT,UPDATE ON public.tenant_picklist_values,public.tenant_picklist_overrides,public.tenant_field_defaults TO authenticated;
REVOKE ALL ON FUNCTION public.resolve_field_default(uuid,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.resolve_field_default(uuid,text,text) TO authenticated;
-- Controlled CRUD roles. Protected tables have no direct writes and use the workflows above.
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['employees','accounts','account_roles','contacts','account_contacts','projects','project_employees','project_contacts','project_accounts','supplier_accounts','proposal_contacts','documents','document_links','document_extractions','cost_codes','materials','supplier_materials','estimate_lines','import_batches','source_transactions','supplier_expenses','supplier_expense_lines','expense_source_links','review_exceptions'] LOOP
  EXECUTE format('CREATE POLICY op_insert ON public.%I FOR INSERT TO authenticated WITH CHECK(private.has_org_role(org_id,ARRAY[''owner'',''admin'',''manager'']))',t);
  EXECUTE format('CREATE POLICY op_update ON public.%I FOR UPDATE TO authenticated USING(private.has_org_role(org_id,ARRAY[''owner'',''admin'',''manager''])) WITH CHECK(private.has_org_role(org_id,ARRAY[''owner'',''admin'',''manager'']))',t);
  EXECUTE format('GRANT INSERT,UPDATE ON public.%I TO authenticated',t);
 END LOOP;
END $$;
REVOKE UPDATE ON public.account_roles FROM authenticated;

-- Pending project aliases can be created/edited, but approval state is RPC controlled.
CREATE POLICY alias_pending_insert ON public.project_aliases FOR INSERT TO authenticated WITH CHECK(private.has_org_role(org_id,ARRAY['owner','admin','manager']) AND status='pending' AND approved_by IS NULL AND approved_at IS NULL);
CREATE POLICY alias_pending_update ON public.project_aliases FOR UPDATE TO authenticated USING(private.has_org_role(org_id,ARRAY['owner','admin','manager']) AND status='pending') WITH CHECK(private.has_org_role(org_id,ARRAY['owner','admin','manager']) AND status='pending' AND approved_by IS NULL AND approved_at IS NULL);
GRANT INSERT(org_id,supplier_account_id,project_id,alias_text), UPDATE(supplier_account_id,project_id,alias_text) ON public.project_aliases TO authenticated;
-- Safe proposal and estimate CRUD excludes workflow-controlled columns.
CREATE POLICY proposal_insert ON public.proposals FOR INSERT TO authenticated WITH CHECK(private.has_org_role(org_id,ARRAY['owner','admin','manager']));
CREATE POLICY proposal_update ON public.proposals FOR UPDATE TO authenticated USING(private.has_org_role(org_id,ARRAY['owner','admin','manager'])) WITH CHECK(private.has_org_role(org_id,ARRAY['owner','admin','manager']));
GRANT INSERT(org_id,proposal_number,title,customer_account_id,primary_contact_id,proposal_type_code,loss_reason_code,site_address,scope_summary,exclusions,assumptions,bid_due_at,owner_employee_id), UPDATE(title,primary_contact_id,proposal_type_code,loss_reason_code,site_address,scope_summary,exclusions,assumptions,bid_due_at,owner_employee_id,deleted_at) ON public.proposals TO authenticated;
CREATE POLICY estimate_insert ON public.estimates FOR INSERT TO authenticated WITH CHECK(private.has_org_role(org_id,ARRAY['owner','admin','manager']));
CREATE POLICY estimate_update ON public.estimates FOR UPDATE TO authenticated USING(private.has_org_role(org_id,ARRAY['owner','admin','manager'])) WITH CHECK(private.has_org_role(org_id,ARRAY['owner','admin','manager']));
GRANT INSERT(org_id,proposal_id,project_id,estimate_name,version,markup_pct,contingency_pct,currency_code,created_by), UPDATE(estimate_name,markup_pct,contingency_pct,currency_code) ON public.estimates TO authenticated;
CREATE OR REPLACE FUNCTION public.issue_proposal_version(p_org uuid,p_proposal uuid,p_estimate uuid,p_document uuid,p_version integer,p_price numeric,p_contingency numeric,p_markup numeric) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v uuid; cost numeric(14,2);
BEGIN
 IF NOT private.has_org_role(p_org,ARRAY['owner','admin','manager']) THEN RAISE insufficient_privilege; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.estimates WHERE org_id=p_org AND id=p_estimate AND proposal_id=p_proposal AND status='approved') THEN RAISE check_violation USING MESSAGE='Issued version requires approved proposal estimate'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.documents d JOIN public.document_links l ON l.org_id=d.org_id AND l.document_id=d.id WHERE d.org_id=p_org AND d.id=p_document AND l.proposal_id=p_proposal) THEN RAISE check_violation USING MESSAGE='Proposal document must be linked to proposal'; END IF;
 SELECT total_internal_cost INTO cost FROM public.estimates WHERE org_id=p_org AND id=p_estimate;
 INSERT INTO public.proposal_versions(org_id,proposal_id,version,estimate_id,document_id,status,quoted_price,internal_cost_total,contingency_amount,markup_amount,currency_code,issued_at)
 SELECT p_org,p_proposal,p_version,p_estimate,p_document,'issued',p_price,cost,p_contingency,p_markup,currency_code,now() FROM public.estimates WHERE org_id=p_org AND id=p_estimate RETURNING id INTO v;
 PERFORM private.audit(p_org,'proposal_version_issued','proposal_version',v,jsonb_build_object('proposal_id',p_proposal,'estimate_id',p_estimate)); RETURN v;
END $$;
GRANT EXECUTE ON FUNCTION public.set_primary_account_contact(uuid,uuid,uuid),public.approve_project_alias(uuid,uuid),public.archive_project_alias(uuid,uuid),public.approve_estimate(uuid,uuid),public.issue_proposal_version(uuid,uuid,uuid,uuid,integer,numeric,numeric,numeric),public.award_proposal(uuid,uuid,uuid,text,text) TO authenticated;
GRANT SELECT,INSERT,UPDATE ON public.organization_memberships TO service_role;
GRANT SELECT,INSERT,UPDATE ON public.organizations TO service_role;
GRANT SELECT,INSERT,UPDATE ON public.employees TO service_role;
GRANT SELECT,INSERT ON public.audit_events TO service_role;

-- Storage object path is <org UUID>/<document UUID>/<filename>. Require matching authorized document link.
CREATE OR REPLACE FUNCTION private.can_access_document_path(p_name text,p_write boolean DEFAULT false) RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE parts text[]; oid uuid; did uuid;
BEGIN
 parts:=storage.foldername(p_name);
 IF cardinality(parts)<>2 THEN RETURN false; END IF;
 BEGIN oid:=parts[1]::uuid; did:=parts[2]::uuid; EXCEPTION WHEN invalid_text_representation THEN RETURN false; END;
 IF NOT private.is_org_member(oid) THEN RETURN false; END IF;
 RETURN EXISTS(SELECT 1 FROM public.documents d WHERE d.org_id=oid AND d.id=did AND d.storage_bucket='private-documents' AND d.storage_key=p_name AND d.deleted_at IS NULL
 AND EXISTS(SELECT 1 FROM public.document_links l WHERE l.org_id=oid AND l.document_id=did));
END $$;
REVOKE ALL ON FUNCTION private.can_access_document_path(text,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.can_access_document_path(text,boolean) TO authenticated;
DROP POLICY IF EXISTS tenant_document_read ON storage.objects;
DROP POLICY IF EXISTS tenant_document_insert ON storage.objects;
DROP POLICY IF EXISTS tenant_document_delete ON storage.objects;
CREATE OR REPLACE FUNCTION private.can_upload_document_path(p_name text) RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE parts text[]; oid uuid; did uuid; eid uuid;
BEGIN
 parts:=storage.foldername(p_name);
 IF cardinality(parts)<>2 THEN RETURN false; END IF;
 BEGIN oid:=parts[1]::uuid; did:=parts[2]::uuid; EXCEPTION WHEN invalid_text_representation THEN RETURN false; END;
 IF private.has_org_role(oid,ARRAY['owner','admin','manager']) THEN RETURN private.can_access_document_path(p_name,true); END IF;
 SELECT employee_id INTO eid FROM public.organization_memberships WHERE org_id=oid AND auth_user_id=(SELECT auth.uid()) AND status='active';
 IF eid IS NULL OR NOT private.has_org_role(oid,ARRAY['employee']) THEN RETURN false; END IF;
 RETURN EXISTS(SELECT 1 FROM public.documents d JOIN public.document_links l ON l.org_id=d.org_id AND l.document_id=d.id JOIN public.project_employees pe ON pe.org_id=l.org_id AND pe.project_id=l.project_id WHERE d.org_id=oid AND d.id=did AND d.storage_key=p_name AND pe.employee_id=eid AND pe.released_on IS NULL);
END $$;
REVOKE ALL ON FUNCTION private.can_upload_document_path(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.can_upload_document_path(text) TO authenticated;
CREATE POLICY doc_read ON storage.objects FOR SELECT TO authenticated USING(bucket_id='private-documents' AND private.can_access_document_path(name,false));
CREATE POLICY doc_insert ON storage.objects FOR INSERT TO authenticated WITH CHECK(bucket_id='private-documents' AND private.can_upload_document_path(name));
CREATE POLICY doc_update ON storage.objects FOR UPDATE TO authenticated USING(bucket_id='private-documents' AND private.can_upload_document_path(name)) WITH CHECK(bucket_id='private-documents' AND private.can_upload_document_path(name));
CREATE POLICY doc_delete ON storage.objects FOR DELETE TO authenticated USING(bucket_id='private-documents' AND private.has_org_role((storage.foldername(name))[1]::uuid,ARRAY['owner','admin']) AND private.can_access_document_path(name,false));

COMMIT;
