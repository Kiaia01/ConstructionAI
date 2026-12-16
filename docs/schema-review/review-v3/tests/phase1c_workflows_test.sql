-- Behavioral pgTAP test for review-v3 candidate. Run only in a disposable Supabase DB.
BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path=public,extensions;
SELECT plan(30);
INSERT INTO auth.users(id,aud,role,email) VALUES
 ('10000000-0000-4000-8000-000000000001','authenticated','authenticated','owner-a@test.invalid'),
 ('20000000-0000-4000-8000-000000000002','authenticated','authenticated','owner-b@test.invalid'),
 ('30000000-0000-4000-8000-000000000003','authenticated','authenticated','owner-a-second@test.invalid');
INSERT INTO public.organizations(id,name,slug) VALUES
 ('aaaaaaaa-0000-4000-8000-000000000001','Tenant A','tenant-a'),
 ('bbbbbbbb-0000-4000-8000-000000000002','Tenant B','tenant-b');
INSERT INTO public.employees(id,org_id,display_name,first_name) VALUES
 ('eeeeeeee-0000-4000-8000-000000000001','aaaaaaaa-0000-4000-8000-000000000001','Owner A','Owner'),
 ('eeeeeeee-0000-4000-8000-000000000002','bbbbbbbb-0000-4000-8000-000000000002','Owner B','Owner');
INSERT INTO public.organization_memberships(org_id,auth_user_id,employee_id,role,status) VALUES
 ('aaaaaaaa-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','eeeeeeee-0000-4000-8000-000000000001','owner','active'),
 ('bbbbbbbb-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000002','eeeeeeee-0000-4000-8000-000000000002','owner','active'),
 ('aaaaaaaa-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000003',NULL,'owner','active');
INSERT INTO public.accounts(id,org_id,name) VALUES
 ('cccccccc-0000-4000-8000-000000000001','aaaaaaaa-0000-4000-8000-000000000001','Customer A'),
 ('cccccccc-0000-4000-8000-000000000002','bbbbbbbb-0000-4000-8000-000000000002','Customer B'),
 ('cccccccc-0000-4000-8000-000000000003','aaaaaaaa-0000-4000-8000-000000000001','Other Customer A');
INSERT INTO public.account_roles(org_id,account_id,role_code) VALUES
 ('aaaaaaaa-0000-4000-8000-000000000001','cccccccc-0000-4000-8000-000000000001','customer'),
 ('bbbbbbbb-0000-4000-8000-000000000002','cccccccc-0000-4000-8000-000000000002','customer'),
 ('aaaaaaaa-0000-4000-8000-000000000001','cccccccc-0000-4000-8000-000000000003','customer');
INSERT INTO public.contacts(id,org_id,first_name,last_name) VALUES('dddddddd-0000-4000-8000-000000000001','aaaaaaaa-0000-4000-8000-000000000001','Pat','A');
INSERT INTO public.account_contacts(org_id,account_id,contact_id) VALUES('aaaaaaaa-0000-4000-8000-000000000001','cccccccc-0000-4000-8000-000000000001','dddddddd-0000-4000-8000-000000000001');
INSERT INTO public.projects(org_id,project_number,name,customer_account_id,status_code) VALUES('aaaaaaaa-0000-4000-8000-000000000001','P-1','Project A','cccccccc-0000-4000-8000-000000000001','planned');
INSERT INTO public.projects(org_id,project_number,name,customer_account_id,status_code) VALUES('aaaaaaaa-0000-4000-8000-000000000001','P-OTHER','Other customer project','cccccccc-0000-4000-8000-000000000003','planned');
INSERT INTO public.proposals(org_id,proposal_number,title,customer_account_id,primary_contact_id,site_address,scope_summary,owner_employee_id)
VALUES('aaaaaaaa-0000-4000-8000-000000000001','B-1','Bid A','cccccccc-0000-4000-8000-000000000001','dddddddd-0000-4000-8000-000000000001','Site','Scope','eeeeeeee-0000-4000-8000-000000000001');
INSERT INTO public.documents(id,org_id,storage_key,document_type_code,uploaded_by) VALUES('aaaaaaaa-1000-4000-8000-000000000001','aaaaaaaa-0000-4000-8000-000000000001','aaaaaaaa-0000-4000-8000-000000000001/aaaaaaaa-1000-4000-8000-000000000001/content','plan','10000000-0000-4000-8000-000000000001');
INSERT INTO public.document_versions(id,org_id,document_id,version_number,storage_key,original_filename,mime_type,size_bytes,source_kind,is_original_source,status,uploaded_by,available_at)
VALUES('aaaaaaaa-1000-4000-8000-000000000001','aaaaaaaa-0000-4000-8000-000000000001','aaaaaaaa-1000-4000-8000-000000000001',1,'aaaaaaaa-0000-4000-8000-000000000001/aaaaaaaa-1000-4000-8000-000000000001/content','drawing.pdf','application/pdf',20,'upload',true,'available','10000000-0000-4000-8000-000000000001',now());
UPDATE public.documents SET current_version_id=id WHERE id='aaaaaaaa-1000-4000-8000-000000000001';
INSERT INTO public.document_links(org_id,document_id,proposal_id,document_version_id,purpose_code) SELECT org_id,id,(SELECT id FROM public.proposals WHERE proposal_number='B-1'),id,'supporting' FROM public.documents WHERE id='aaaaaaaa-1000-4000-8000-000000000001';
INSERT INTO storage.objects(bucket_id,name) VALUES('private-documents','aaaaaaaa-0000-4000-8000-000000000001/aaaaaaaa-1000-4000-8000-000000000001/content');
INSERT INTO public.estimates(id,org_id,proposal_id,estimate_name,status,total_internal_cost) VALUES('ffffffff-0000-4000-8000-000000000001','aaaaaaaa-0000-4000-8000-000000000001',(SELECT id FROM public.proposals WHERE proposal_number='B-1'),'Base','review',10);
INSERT INTO public.estimate_lines(org_id,estimate_id,line_number,line_type_code,description,purchase_quantity,unit_code,unit_cost)
VALUES('aaaaaaaa-0000-4000-8000-000000000001','ffffffff-0000-4000-8000-000000000001',1,'material','Lumber',2,'ea',5);
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
SELECT set_config('request.jwt.claim.role','authenticated',true);
SELECT throws_ok($$INSERT INTO public.projects(org_id,project_number,name,customer_account_id,status_code) VALUES('aaaaaaaa-0000-4000-8000-000000000001','BAD','Bad project','cccccccc-0000-4000-8000-000000000002','planned')$$,'23514',NULL,'cross-tenant account rejected by customer-role validation');
SELECT throws_ok($$INSERT INTO public.supplier_accounts(org_id,supplier_id,account_label) VALUES('aaaaaaaa-0000-4000-8000-000000000001','cccccccc-0000-4000-8000-000000000001','wrong role')$$,'23514',NULL,'customer cannot be supplier account');
SELECT throws_ok($$INSERT INTO public.proposals(org_id,proposal_number,title,customer_account_id,project_id) VALUES('aaaaaaaa-0000-4000-8000-000000000001','BAD','Direct link','cccccccc-0000-4000-8000-000000000001',(SELECT id FROM public.projects WHERE project_number='P-1'))$$,'42501',NULL,'proposal-project associations are protected and require award workflow');
SELECT throws_ok($$SELECT public.set_membership('aaaaaaaa-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001',NULL,'admin','active')$$,'42501',NULL,'authenticated users cannot edit membership roles');
SELECT is((SELECT count(*)::int FROM storage.objects WHERE name='aaaaaaaa-0000-4000-8000-000000000001/aaaaaaaa-1000-4000-8000-000000000001/content'),1,'linked document visible to authorized tenant');
SELECT lives_ok($$SELECT private.can_access_document_path('malformed-path',false)$$,'invalid storage path is handled safely');
SELECT lives_ok($$SELECT public.approve_estimate('aaaaaaaa-0000-4000-8000-000000000001','ffffffff-0000-4000-8000-000000000001')$$,'owner can approve estimate');
RESET ROLE;
UPDATE public.proposals SET status_code='submitted',submitted_at=now() WHERE proposal_number='B-1';
RESET ROLE;
INSERT INTO public.proposal_versions(org_id,proposal_id,version,estimate_id,status,quoted_price,internal_cost_total)
SELECT org_id,id,1,'ffffffff-0000-4000-8000-000000000001','issued',20,10 FROM public.proposals WHERE proposal_number='B-1';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
SELECT is((SELECT count(*)::int FROM storage.objects WHERE name='aaaaaaaa-0000-4000-8000-000000000001/aaaaaaaa-1000-4000-8000-000000000001/content'),0,'other tenant cannot read linked document');
SELECT throws_ok($$SELECT public.award_proposal('aaaaaaaa-0000-4000-8000-000000000001',(SELECT id FROM public.proposal_versions WHERE version=1),NULL,'P-X','Denied')$$,'42501',NULL,'other tenant owner cannot award');
SELECT set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
SELECT throws_ok($$SELECT public.award_proposal('aaaaaaaa-0000-4000-8000-000000000001',(SELECT id FROM public.proposal_versions WHERE version=1),(SELECT id FROM public.projects WHERE project_number='P-OTHER'),NULL,NULL)$$,'23514',NULL,'award rejects existing project for different customer');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
SELECT is(public.award_proposal('aaaaaaaa-0000-4000-8000-000000000001',(SELECT id FROM public.proposal_versions WHERE version=1),NULL,'P-2','Awarded project') IS NOT NULL,true,'owner awards proposal and creates project');
SELECT is((SELECT count(*)::int FROM public.project_cost_baselines WHERE baseline_kind='initial_award'),1,'initial baseline created');
SELECT is((SELECT accepted_cost FROM public.project_cost_baselines WHERE baseline_kind='initial_award'),10::numeric,'baseline uses internal cost');
SELECT is((SELECT budget_cost FROM public.projects WHERE project_number='P-2'),10::numeric,'new project receives the approved estimate cost');
RESET ROLE;
INSERT INTO public.proposals(org_id,proposal_number,title,customer_account_id,primary_contact_id,site_address,scope_summary,owner_employee_id) VALUES('aaaaaaaa-0000-4000-8000-000000000001','B-2','Additional scope','cccccccc-0000-4000-8000-000000000001','dddddddd-0000-4000-8000-000000000001','Site','Added scope','eeeeeeee-0000-4000-8000-000000000001');
INSERT INTO public.estimates(id,org_id,proposal_id,estimate_name,status) SELECT 'ffffffff-0000-4000-8000-000000000002',org_id,id,'Additional','review' FROM public.proposals WHERE proposal_number='B-2';
INSERT INTO public.estimate_lines(org_id,estimate_id,line_number,line_type_code,description,purchase_quantity,unit_code,unit_cost) VALUES('aaaaaaaa-0000-4000-8000-000000000001','ffffffff-0000-4000-8000-000000000002',1,'material','Added lumber',1,'ea',7);
INSERT INTO public.documents(id,org_id,storage_key,document_type_code,uploaded_by) VALUES('aaaaaaaa-1000-4000-8000-000000000002','aaaaaaaa-0000-4000-8000-000000000001','aaaaaaaa-0000-4000-8000-000000000001/aaaaaaaa-1000-4000-8000-000000000002/content','proposal','10000000-0000-4000-8000-000000000001');
INSERT INTO public.document_versions(id,org_id,document_id,version_number,storage_key,original_filename,mime_type,size_bytes,source_kind,is_original_source,status,uploaded_by,available_at)
VALUES('aaaaaaaa-1000-4000-8000-000000000002','aaaaaaaa-0000-4000-8000-000000000001','aaaaaaaa-1000-4000-8000-000000000002',1,'aaaaaaaa-0000-4000-8000-000000000001/aaaaaaaa-1000-4000-8000-000000000002/content','proposal-b2.pdf','application/pdf',20,'upload',true,'available','10000000-0000-4000-8000-000000000001',now());
UPDATE public.documents SET current_version_id=id WHERE id='aaaaaaaa-1000-4000-8000-000000000002';
INSERT INTO public.document_links(org_id,document_id,proposal_id,document_version_id,purpose_code) SELECT org_id,id,(SELECT id FROM public.proposals WHERE proposal_number='B-2'),id,'customer_proposal' FROM public.documents WHERE id='aaaaaaaa-1000-4000-8000-000000000002';
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.approve_estimate('aaaaaaaa-0000-4000-8000-000000000001','ffffffff-0000-4000-8000-000000000002')$$,'additional work estimate can be approved');
SELECT lives_ok($$SELECT public.issue_proposal_version('aaaaaaaa-0000-4000-8000-000000000001',(SELECT id FROM public.proposals WHERE proposal_number='B-2'),'ffffffff-0000-4000-8000-000000000002','aaaaaaaa-1000-4000-8000-000000000002',1,12,0,0)$$,'additional proposal revision can be issued');
SELECT is(public.award_proposal('aaaaaaaa-0000-4000-8000-000000000001',(SELECT id FROM public.proposal_versions WHERE proposal_id=(SELECT id FROM public.proposals WHERE proposal_number='B-2')),(SELECT id FROM public.projects WHERE project_number='P-2'),NULL,NULL),(SELECT id FROM public.projects WHERE project_number='P-2'),'additional award reuses the existing project');
SELECT throws_ok($$SELECT public.award_proposal('aaaaaaaa-0000-4000-8000-000000000001',(SELECT id FROM public.proposal_versions WHERE proposal_id=(SELECT id FROM public.proposals WHERE proposal_number='B-2')),(SELECT id FROM public.projects WHERE project_number='P-2'),NULL,NULL)$$,'23514',NULL,'an accepted version cannot be awarded twice');
SELECT is((SELECT count(*)::int FROM public.project_cost_baselines WHERE project_id=(SELECT id FROM public.projects WHERE project_number='P-2') AND baseline_kind='additional_award'),1,'additional award has a separate cost baseline');
SELECT is((SELECT accepted_cost FROM public.project_cost_baselines WHERE project_id=(SELECT id FROM public.projects WHERE project_number='P-2') AND baseline_kind='initial_award'),10::numeric,'additional award leaves initial cost baseline unchanged');
RESET ROLE;
SELECT throws_ok($$UPDATE public.project_cost_baselines SET accepted_cost=999 WHERE baseline_kind='initial_award'$$,'55000',NULL,'baseline cannot be edited');
SELECT throws_ok($$UPDATE public.estimate_lines SET unit_cost=999 WHERE estimate_id='ffffffff-0000-4000-8000-000000000001'$$,'55000',NULL,'approved estimate lines cannot be changed');
SELECT throws_ok($$UPDATE public.proposal_versions SET quoted_price=999 WHERE version=1$$,'55000',NULL,'issued proposal content cannot be changed');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
SELECT is(public.archive_project_alias('aaaaaaaa-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000001'),false,'unknown alias cannot be archived');
SELECT is((SELECT count(*)::int FROM public.audit_events WHERE action IN ('estimate_approved','proposal_awarded')),4,'both estimate approvals and both awards audited');
SELECT is(private.is_org_member('bbbbbbbb-0000-4000-8000-000000000002'),false,'tenant A member cannot read tenant B through membership helper');
UPDATE public.employees SET status='inactive' WHERE id='eeeeeeee-0000-4000-8000-000000000001';
SELECT is(private.is_org_member('aaaaaaaa-0000-4000-8000-000000000001'),false,'inactive employee loses access');
RESET ROLE;
UPDATE public.employees SET status='active' WHERE id='eeeeeeee-0000-4000-8000-000000000001';
UPDATE public.organization_memberships SET status='revoked' WHERE org_id='aaaaaaaa-0000-4000-8000-000000000001' AND auth_user_id='10000000-0000-4000-8000-000000000001';
SET LOCAL ROLE authenticated;
SELECT is(private.is_org_member('aaaaaaaa-0000-4000-8000-000000000001'),false,'revoked membership loses access');
RESET ROLE;
SELECT throws_ok($$UPDATE public.organization_memberships SET status='revoked' WHERE org_id='aaaaaaaa-0000-4000-8000-000000000001' AND auth_user_id='30000000-0000-4000-8000-000000000003'$$,'P0001',NULL,'last active owner cannot be revoked');
UPDATE public.organizations SET status='suspended' WHERE id='aaaaaaaa-0000-4000-8000-000000000001';
SET LOCAL ROLE authenticated;
SELECT is(private.is_org_member('aaaaaaaa-0000-4000-8000-000000000001'),false,'suspended organization loses access');
SELECT * FROM finish();
ROLLBACK;
