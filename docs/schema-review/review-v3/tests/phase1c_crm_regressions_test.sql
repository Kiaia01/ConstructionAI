BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path=public,extensions;
SELECT plan(23);
INSERT INTO auth.users(id) VALUES
 ('30000000-0000-4000-8000-000000000003'),('40000000-0000-4000-8000-000000000004');
INSERT INTO public.organizations(id,name,slug) VALUES('cccccccc-1000-4000-8000-000000000001','CRM test','crm-test');
INSERT INTO public.organization_memberships(org_id,auth_user_id,role,status) VALUES
 ('cccccccc-1000-4000-8000-000000000001','30000000-0000-4000-8000-000000000003','owner','active'),
 ('cccccccc-1000-4000-8000-000000000001','40000000-0000-4000-8000-000000000004','manager','active');
INSERT INTO public.accounts(id,org_id,name) VALUES
 ('cccccccc-2000-4000-8000-000000000001','cccccccc-1000-4000-8000-000000000001','Dual role account'),
 ('cccccccc-2000-4000-8000-000000000002','cccccccc-1000-4000-8000-000000000001','Second customer');
INSERT INTO public.account_roles(org_id,account_id,role_code) VALUES
 ('cccccccc-1000-4000-8000-000000000001','cccccccc-2000-4000-8000-000000000001','customer'),
 ('cccccccc-1000-4000-8000-000000000001','cccccccc-2000-4000-8000-000000000001','supplier'),
 ('cccccccc-1000-4000-8000-000000000001','cccccccc-2000-4000-8000-000000000002','customer');
INSERT INTO public.contacts(id,org_id,first_name) VALUES
 ('cccccccc-3000-4000-8000-000000000001','cccccccc-1000-4000-8000-000000000001','A'),
 ('cccccccc-3000-4000-8000-000000000002','cccccccc-1000-4000-8000-000000000001','B');
INSERT INTO public.employees(id,org_id,display_name) VALUES
 ('cccccccc-4000-4000-8000-000000000001','cccccccc-1000-4000-8000-000000000001','CRM employee');
INSERT INTO public.account_contacts(org_id,account_id,contact_id) VALUES
 ('cccccccc-1000-4000-8000-000000000001','cccccccc-2000-4000-8000-000000000001','cccccccc-3000-4000-8000-000000000001'),
 ('cccccccc-1000-4000-8000-000000000001','cccccccc-2000-4000-8000-000000000001','cccccccc-3000-4000-8000-000000000002'),
 ('cccccccc-1000-4000-8000-000000000001','cccccccc-2000-4000-8000-000000000002','cccccccc-3000-4000-8000-000000000001');
INSERT INTO public.projects(org_id,project_number,name,customer_account_id,status_code) VALUES
 ('cccccccc-1000-4000-8000-000000000001','CRM-P1','CRM project','cccccccc-2000-4000-8000-000000000001','planned'),
 ('cccccccc-1000-4000-8000-000000000001','CRM-P2','Second CRM project','cccccccc-2000-4000-8000-000000000001','planned');
INSERT INTO public.project_accounts(org_id,project_id,account_id,relationship_code) VALUES
 ('cccccccc-1000-4000-8000-000000000001',(SELECT id FROM public.projects WHERE project_number='CRM-P1'),'cccccccc-2000-4000-8000-000000000001','supplier'),
 ('cccccccc-1000-4000-8000-000000000001',(SELECT id FROM public.projects WHERE project_number='CRM-P2'),'cccccccc-2000-4000-8000-000000000001','supplier');
INSERT INTO public.project_contacts(org_id,project_id,contact_id,role_code) VALUES
 ('cccccccc-1000-4000-8000-000000000001',(SELECT id FROM public.projects WHERE project_number='CRM-P1'),'cccccccc-3000-4000-8000-000000000001','customer'),
 ('cccccccc-1000-4000-8000-000000000001',(SELECT id FROM public.projects WHERE project_number='CRM-P1'),'cccccccc-3000-4000-8000-000000000002','site_contact');
INSERT INTO public.project_employees(org_id,project_id,employee_id,role_code) VALUES
 ('cccccccc-1000-4000-8000-000000000001',(SELECT id FROM public.projects WHERE project_number='CRM-P1'),'cccccccc-4000-4000-8000-000000000001','project_manager');
INSERT INTO public.supplier_accounts(org_id,supplier_id,account_label) VALUES
 ('cccccccc-1000-4000-8000-000000000001','cccccccc-2000-4000-8000-000000000001','Dual account');
INSERT INTO public.project_aliases(org_id,supplier_account_id,project_id,alias_text) VALUES
 ('cccccccc-1000-4000-8000-000000000001',(SELECT id FROM public.supplier_accounts WHERE account_label='Dual account'),(SELECT id FROM public.projects WHERE project_number='CRM-P1'),'Site Alias');
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='30000000-0000-4000-8000-000000000003';
SELECT lives_ok($$SELECT public.set_primary_account_contact('cccccccc-1000-4000-8000-000000000001','cccccccc-2000-4000-8000-000000000001','cccccccc-3000-4000-8000-000000000001')$$,'owner can set linked primary contact');
SELECT throws_ok($$SELECT public.set_primary_account_contact('cccccccc-1000-4000-8000-000000000001','cccccccc-2000-4000-8000-000000000001','cccccccc-3000-4000-8000-000000000099')$$,'23503',NULL,'cannot set an unlinked primary contact');
SELECT lives_ok($$SELECT public.set_primary_account_contact('cccccccc-1000-4000-8000-000000000001','cccccccc-2000-4000-8000-000000000001','cccccccc-3000-4000-8000-000000000002')$$,'primary contact can be changed to another linked contact');
SELECT is((SELECT count(*)::int FROM public.account_contacts WHERE account_id='cccccccc-2000-4000-8000-000000000001' AND is_primary),1,'account has exactly one primary contact');
SELECT is((SELECT count(*)::int FROM public.project_employees pe JOIN public.projects p ON p.org_id=pe.org_id AND p.id=pe.project_id WHERE p.project_number='CRM-P1'),1,'CRM project retains assigned employee association');
SELECT is((SELECT count(*)::int FROM public.project_accounts pa JOIN public.projects p ON p.org_id=pa.org_id AND p.id=pa.project_id WHERE pa.account_id='cccccccc-2000-4000-8000-000000000001' AND pa.relationship_code='supplier'),2,'supplier account can be linked to multiple projects');
SELECT is((SELECT count(*)::int FROM public.project_contacts pc JOIN public.projects p ON p.org_id=pc.org_id AND p.id=pc.project_id WHERE p.project_number='CRM-P1'),2,'project can retain multiple contact associations');
SELECT is((SELECT count(*)::int FROM public.account_contacts WHERE contact_id='cccccccc-3000-4000-8000-000000000001'),2,'contact can be associated with multiple accounts');
SELECT is((SELECT count(*)::int FROM public.account_roles WHERE account_id='cccccccc-2000-4000-8000-000000000001'),2,'one account supports multiple classifications');
SELECT lives_ok($$INSERT INTO public.tenant_picklist_values(org_id,list_key,code,label) VALUES('cccccccc-1000-4000-8000-000000000001','project_type','tenant_special','Tenant special')$$,'tenant can add a local picklist value');
SELECT throws_ok($$INSERT INTO public.tenant_picklist_values(org_id,list_key,code,label) VALUES('cccccccc-1000-4000-8000-000000000001','project_type','addition','Shadow')$$,'23514',NULL,'tenant cannot shadow stable code');
SELECT lives_ok($$INSERT INTO public.tenant_field_defaults(org_id,field_key,list_key,value_code) VALUES('cccccccc-1000-4000-8000-000000000001','project_type_code','project_type','tenant_special')$$,'valid tenant default is accepted');
SELECT is(public.resolve_field_default('cccccccc-1000-4000-8000-000000000001','project_type_code','project_type'),'tenant_special','valid default resolves for tenant');
SELECT lives_ok($$UPDATE public.projects SET project_type_code='tenant_special' WHERE project_number='CRM-P1'$$,'custom tenant project type can be used');
SELECT throws_ok($$UPDATE public.tenant_picklist_values SET is_active=false WHERE org_id='cccccccc-1000-4000-8000-000000000001' AND list_key='project_type' AND code='tenant_special'$$,'23514',NULL,'in-use tenant picklist value cannot be deactivated');
SELECT lives_ok($$UPDATE public.projects SET project_type_code='addition' WHERE project_number='CRM-P1'$$,'system project type can be used');
SELECT lives_ok($$INSERT INTO public.tenant_picklist_overrides(org_id,list_key,code,is_active) VALUES('cccccccc-1000-4000-8000-000000000001','project_type','addition',true)$$,'tenant can create a permitted system-value override');
SELECT throws_ok($$UPDATE public.tenant_picklist_overrides SET is_active=false WHERE org_id='cccccccc-1000-4000-8000-000000000001' AND list_key='project_type' AND code='addition'$$,'23514',NULL,'in-use system picklist override cannot be disabled');
SET LOCAL request.jwt.claim.sub='40000000-0000-4000-8000-000000000004';
SELECT throws_ok($$SELECT public.approve_project_alias('cccccccc-1000-4000-8000-000000000001',(SELECT id FROM public.project_aliases WHERE alias_text='Site Alias'))$$,'42501',NULL,'manager cannot approve project alias');
SET LOCAL request.jwt.claim.sub='30000000-0000-4000-8000-000000000003';
SELECT lives_ok($$SELECT public.approve_project_alias('cccccccc-1000-4000-8000-000000000001',(SELECT id FROM public.project_aliases WHERE alias_text='Site Alias'))$$,'owner can approve alias');
SELECT lives_ok($$SELECT public.archive_project_alias('cccccccc-1000-4000-8000-000000000001',(SELECT id FROM public.project_aliases WHERE alias_text='Site Alias'))$$,'owner can archive approved alias');
SELECT is((SELECT status FROM public.project_aliases WHERE alias_text='Site Alias'),'archived','alias remains archived');
SELECT is((SELECT approved_by FROM public.project_aliases WHERE alias_text='Site Alias'),'30000000-0000-4000-8000-000000000003'::uuid,'archive preserves original approval actor');
SELECT * FROM finish();
ROLLBACK;
