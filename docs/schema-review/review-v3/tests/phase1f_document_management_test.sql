-- Phase 1F document lifecycle, access, retention, provenance and usage tests.
-- Run only in the disposable local candidate database.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path=public,extensions;
SELECT plan(52);

INSERT INTO auth.users(id,aud,role,email) VALUES
 ('a1000000-0000-4000-8000-000000000101','authenticated','authenticated','phase1f-owner@test.invalid'),
 ('a1000000-0000-4000-8000-000000000102','authenticated','authenticated','phase1f-employee@test.invalid'),
 ('a1000000-0000-4000-8000-000000000103','authenticated','authenticated','phase1f-viewer@test.invalid'),
 ('a1000000-0000-4000-8000-000000000104','authenticated','authenticated','phase1f-manager@test.invalid'),
 ('b2000000-0000-4000-8000-000000000101','authenticated','authenticated','phase1f-other-owner@test.invalid');
INSERT INTO public.organizations(id,name,slug) VALUES
 ('a1000000-0000-4000-8000-000000000001','Phase 1F A','phase1f-a'),
 ('b2000000-0000-4000-8000-000000000001','Phase 1F B','phase1f-b');
INSERT INTO public.employees(id,org_id,display_name,status) VALUES
 ('a1000000-0000-4000-8000-000000000201','a1000000-0000-4000-8000-000000000001','Assigned Employee','active');
INSERT INTO public.organization_memberships(org_id,auth_user_id,employee_id,role,status) VALUES
 ('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000101',NULL,'owner','active'),
 ('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000102','a1000000-0000-4000-8000-000000000201','employee','active'),
 ('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000103',NULL,'viewer','active'),
 ('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000104',NULL,'manager','active'),
 ('b2000000-0000-4000-8000-000000000001','b2000000-0000-4000-8000-000000000101',NULL,'owner','active');
INSERT INTO public.accounts(id,org_id,name) VALUES
 ('a1000000-0000-4000-8000-000000000301','a1000000-0000-4000-8000-000000000001','Customer A'),
 ('b2000000-0000-4000-8000-000000000301','b2000000-0000-4000-8000-000000000001','Customer B');
INSERT INTO public.account_roles(org_id,account_id,role_code) VALUES
 ('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000301','customer'),
 ('b2000000-0000-4000-8000-000000000001','b2000000-0000-4000-8000-000000000301','customer');
INSERT INTO public.projects(id,org_id,project_number,name,customer_account_id,status_code) VALUES
 ('a1000000-0000-4000-8000-000000000401','a1000000-0000-4000-8000-000000000001','F1-A','Project A','a1000000-0000-4000-8000-000000000301','active'),
 ('a1000000-0000-4000-8000-000000000402','a1000000-0000-4000-8000-000000000001','F1-A2','Unassigned Project','a1000000-0000-4000-8000-000000000301','active'),
 ('b2000000-0000-4000-8000-000000000401','b2000000-0000-4000-8000-000000000001','F1-B','Project B','b2000000-0000-4000-8000-000000000301','active');
INSERT INTO public.project_employees(org_id,project_id,employee_id,assigned_on) VALUES
 ('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000401','a1000000-0000-4000-8000-000000000201',current_date);

INSERT INTO public.documents(id,org_id,storage_bucket,storage_key,original_filename,mime_type,size_bytes,sha256,
 document_type_code,source_code,uploaded_by,title,lifecycle_status,access_mode) VALUES
 ('a1000000-0000-4000-8000-000000000501','a1000000-0000-4000-8000-000000000001','private-documents','a1000000-0000-4000-8000-000000000001/a1000000-0000-4000-8000-000000000601/content','plan.pdf','application/pdf',12,repeat('a',64),'plan','upload','a1000000-0000-4000-8000-000000000101','Shared plan','active','inherit'),
 ('a1000000-0000-4000-8000-000000000502','a1000000-0000-4000-8000-000000000001','private-documents','a1000000-0000-4000-8000-000000000001/a1000000-0000-4000-8000-000000000602/content','invoice.pdf','application/pdf',12,repeat('b',64),'invoice','upload','a1000000-0000-4000-8000-000000000101','Restricted invoice','active','restricted'),
 ('b2000000-0000-4000-8000-000000000501','b2000000-0000-4000-8000-000000000001','private-documents','b2000000-0000-4000-8000-000000000001/b2000000-0000-4000-8000-000000000601/content','other.pdf','application/pdf',12,repeat('c',64),'plan','upload','b2000000-0000-4000-8000-000000000101','Other tenant','active','inherit');
INSERT INTO public.document_versions(id,org_id,document_id,version_number,storage_key,original_filename,mime_type,
 size_bytes,sha256,source_kind,is_original_source,status,uploaded_by,available_at) VALUES
 ('a1000000-0000-4000-8000-000000000601','a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501',1,'a1000000-0000-4000-8000-000000000001/a1000000-0000-4000-8000-000000000601/content','plan.pdf','application/pdf',12,repeat('a',64),'upload',true,'available','a1000000-0000-4000-8000-000000000101',now()),
 ('a1000000-0000-4000-8000-000000000602','a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000502',1,'a1000000-0000-4000-8000-000000000001/a1000000-0000-4000-8000-000000000602/content','invoice.pdf','application/pdf',12,repeat('b',64),'upload',true,'available','a1000000-0000-4000-8000-000000000101',now()),
 ('b2000000-0000-4000-8000-000000000601','b2000000-0000-4000-8000-000000000001','b2000000-0000-4000-8000-000000000501',1,'b2000000-0000-4000-8000-000000000001/b2000000-0000-4000-8000-000000000601/content','other.pdf','application/pdf',12,repeat('c',64),'upload',true,'available','b2000000-0000-4000-8000-000000000101',now());
UPDATE public.documents SET current_version_id=CASE id
 WHEN 'a1000000-0000-4000-8000-000000000501' THEN 'a1000000-0000-4000-8000-000000000601'::uuid
 WHEN 'a1000000-0000-4000-8000-000000000502' THEN 'a1000000-0000-4000-8000-000000000602'::uuid
 WHEN 'b2000000-0000-4000-8000-000000000501' THEN 'b2000000-0000-4000-8000-000000000601'::uuid END
 WHERE id IN ('a1000000-0000-4000-8000-000000000501','a1000000-0000-4000-8000-000000000502','b2000000-0000-4000-8000-000000000501');
INSERT INTO public.document_links(org_id,document_id,project_id,document_version_id,purpose_code) VALUES
 ('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501','a1000000-0000-4000-8000-000000000401','a1000000-0000-4000-8000-000000000601','supporting'),
 ('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000502','a1000000-0000-4000-8000-000000000401','a1000000-0000-4000-8000-000000000602','supporting'),
 ('b2000000-0000-4000-8000-000000000001','b2000000-0000-4000-8000-000000000501','b2000000-0000-4000-8000-000000000401','b2000000-0000-4000-8000-000000000601','supporting');
INSERT INTO public.document_source_connections(id,org_id,provider_code,display_name,status,created_by) VALUES
 ('a1000000-0000-4000-8000-000000000901','a1000000-0000-4000-8000-000000000001','email','Tenant A email','active','a1000000-0000-4000-8000-000000000101'),
 ('b2000000-0000-4000-8000-000000000901','b2000000-0000-4000-8000-000000000001','drive','Tenant B drive','active','b2000000-0000-4000-8000-000000000101');
INSERT INTO public.document_external_references(org_id,document_id,connection_id,source_type,external_object_id,idempotency_key)
VALUES
 ('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501','a1000000-0000-4000-8000-000000000901','email_attachment','message-1/attachment-1','email-1'),
 ('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501','a1000000-0000-4000-8000-000000000901','drive_file','drive-file-2','drive-2');
INSERT INTO public.document_processing_runs(id,org_id,document_id,document_version_id,purpose_code,status,idempotency_key,
 retain_provenance,created_by,started_at,completed_at) VALUES
 ('a1000000-0000-4000-8000-000000000701','a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501','a1000000-0000-4000-8000-000000000601','plan_analysis','succeeded','phase1f-original-run',true,'a1000000-0000-4000-8000-000000000101',now(),now());
INSERT INTO public.document_processing_runs(id,org_id,document_id,document_version_id,purpose_code,status,idempotency_key,retry_of_run_id,
 retain_provenance,created_by) VALUES
 ('a1000000-0000-4000-8000-000000000703','a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501','a1000000-0000-4000-8000-000000000601','plan_analysis','pending','phase1f-retry-run','a1000000-0000-4000-8000-000000000701',false,'a1000000-0000-4000-8000-000000000101');
INSERT INTO public.document_extractions(org_id,id,document_id,document_version_id,processing_run_id,kind,status,raw_output,
 confidence,page_references,evidence,review_decision,reviewed_by,reviewed_at) VALUES
 ('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000801','a1000000-0000-4000-8000-000000000501','a1000000-0000-4000-8000-000000000601','a1000000-0000-4000-8000-000000000701','plan_analysis','succeeded','{"findings":["window"]}',0.95,'[{"page":1}]','[{"page":1,"text":"W1"}]','accepted','a1000000-0000-4000-8000-000000000101',now());

SELECT has_table('public','document_versions','immutable document version rows exist');
SELECT has_table('public','document_processing_runs','processing attempts are recorded');
SELECT has_table('public','document_external_references','external source provenance is modeled');
SELECT has_column('public','proposal_versions','document_version_id','issued proposal files pin an exact version');
SELECT has_index('public','document_versions','uq_document_one_original_version','a document has at most one original version');
SELECT ok((SELECT NOT public FROM storage.buckets WHERE id='private-documents'),'document bucket remains private');
SELECT is((SELECT count(*)::integer FROM public.document_external_references WHERE document_id='a1000000-0000-4000-8000-000000000501'),2,'one document can retain multiple external provenance references');
SELECT throws_ok($$INSERT INTO public.document_external_references(org_id,document_id,connection_id,source_type,external_object_id,idempotency_key) VALUES('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501','a1000000-0000-4000-8000-000000000901','email_attachment','message-1/attachment-1','email-1')$$,'23505',NULL,'external source idempotency prevents duplicate import references');
SELECT throws_ok($$INSERT INTO public.document_external_references(org_id,document_id,connection_id,source_type,external_object_id,idempotency_key) VALUES('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501','b2000000-0000-4000-8000-000000000901','drive_file','foreign-file','foreign')$$,'23503',NULL,'external source connection cannot cross organizations');
SELECT is((SELECT count(*)::integer FROM public.document_processing_runs WHERE retry_of_run_id='a1000000-0000-4000-8000-000000000701'),1,'processing retry retains its parent run for the same exact version');
SELECT throws_ok($$INSERT INTO public.document_processing_runs(org_id,document_id,document_version_id,purpose_code,status,idempotency_key,retry_of_run_id,created_by) VALUES('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501','a1000000-0000-4000-8000-000000000602','plan_analysis','pending','phase1f-invalid-retry','a1000000-0000-4000-8000-000000000701','a1000000-0000-4000-8000-000000000101')$$,'23503',NULL,'processing retry cannot switch to another document version');

SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='a1000000-0000-4000-8000-000000000102';
SELECT ok(private.can_access_document('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501'),'active employee can read shared organization document');
SELECT is((SELECT count(*)::integer FROM public.documents WHERE id='a1000000-0000-4000-8000-000000000501'),1,'employee sees shared document metadata');
SELECT is((SELECT count(*)::integer FROM public.documents WHERE id='b2000000-0000-4000-8000-000000000501'),0,'employee cannot see another organization document');
SELECT is((SELECT count(*)::integer FROM public.document_extractions WHERE id='a1000000-0000-4000-8000-000000000801'),1,'active employee sees processing results for a shared document');
SET LOCAL request.jwt.claim.sub='b2000000-0000-4000-8000-000000000101';
SELECT is((SELECT count(*)::integer FROM public.document_extractions WHERE id='a1000000-0000-4000-8000-000000000801'),0,'processing results remain isolated across organizations');
SET LOCAL request.jwt.claim.sub='a1000000-0000-4000-8000-000000000102';
SELECT throws_ok($$INSERT INTO public.document_links(org_id,document_id,project_id,document_version_id,purpose_code) VALUES('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501','b2000000-0000-4000-8000-000000000401','a1000000-0000-4000-8000-000000000601','supporting')$$,'42501',NULL,'employee cannot associate a document to another organization project');
RESET ROLE;

UPDATE public.organization_memberships SET status='revoked'
 WHERE org_id='a1000000-0000-4000-8000-000000000001' AND auth_user_id='a1000000-0000-4000-8000-000000000103';
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='a1000000-0000-4000-8000-000000000103';
SELECT ok(NOT private.can_access_document('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501'),'revoked member loses shared document access');
RESET ROLE;
UPDATE public.organization_memberships SET status='active'
 WHERE org_id='a1000000-0000-4000-8000-000000000001' AND auth_user_id='a1000000-0000-4000-8000-000000000103';

SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='a1000000-0000-4000-8000-000000000101';
SELECT lives_ok($$SELECT public.set_document_restriction('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501',true)$$,'owner can restrict an individual document');
SELECT lives_ok($$SELECT public.set_document_category_policy('a1000000-0000-4000-8000-000000000001','invoice',true)$$,'owner can restrict invoice category');
SELECT lives_ok($$SELECT public.grant_document_access('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501','a1000000-0000-4000-8000-000000000101',NULL)$$,'owner can grant explicit document access');
SELECT lives_ok($$SELECT public.grant_document_access('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501','a1000000-0000-4000-8000-000000000102',NULL)$$,'owner can grant an active employee access');
SELECT lives_ok($$SELECT public.set_document_category_policy('a1000000-0000-4000-8000-000000000001','plan',true)$$,'owner can restrict a document category');
SELECT lives_ok($$SELECT public.grant_document_category_access('a1000000-0000-4000-8000-000000000001','plan','a1000000-0000-4000-8000-000000000101',NULL)$$,'owner can grant category access');
SELECT lives_ok($$SELECT public.grant_document_category_access('a1000000-0000-4000-8000-000000000001','plan',NULL,'employee')$$,'owner can grant category access to a role');
SELECT lives_ok($$SELECT public.grant_document_access('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000502','a1000000-0000-4000-8000-000000000101',NULL)$$,'owner can grant individual access to restricted invoice');
SELECT ok(private.can_access_document('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501'),'document and category grants combine for their recipient');
RESET ROLE;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='a1000000-0000-4000-8000-000000000103';
SELECT ok(NOT private.can_access_document('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501'),'ungranted member is denied by document and category restrictions');
SELECT throws_ok($$SELECT public.set_document_restriction('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501',false)$$,'42501',NULL,'viewer cannot change document restrictions');
RESET ROLE;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='a1000000-0000-4000-8000-000000000101';
SELECT ok(NOT private.can_access_document('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000502'),'document grant cannot broaden a restricted category');
SELECT lives_ok($$SELECT public.grant_document_category_access('a1000000-0000-4000-8000-000000000001','invoice','a1000000-0000-4000-8000-000000000101',NULL)$$,'owner can grant access within restricted invoice category');
SELECT ok(private.can_access_document('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000502'),'document is accessible when both document and category grants match');
RESET ROLE;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='a1000000-0000-4000-8000-000000000102';
SELECT lives_ok($$SELECT public.create_document('a1000000-0000-4000-8000-000000000001','Field photo','site_photo','upload','field.jpg','image/jpeg',50,repeat('d',64)::char(64),'project','a1000000-0000-4000-8000-000000000401','supporting')$$,'assigned employee can create and associate an upload intent');
SELECT is((SELECT count(*)::integer FROM public.documents WHERE title='Field photo' AND lifecycle_status='pending_upload'),1,'upload intent remains unavailable until trusted completion');
SELECT throws_ok($$SELECT public.create_document('a1000000-0000-4000-8000-000000000001','Wrong project','site_photo','upload','field.jpg','image/jpeg',50,repeat('d',64)::char(64),'project','a1000000-0000-4000-8000-000000000402','supporting')$$,'42501',NULL,'employee cannot associate upload to an uneditable project');
SELECT throws_ok($$INSERT INTO public.document_links(org_id,document_id,project_id,document_version_id,purpose_code) VALUES('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501','a1000000-0000-4000-8000-000000000401','a1000000-0000-4000-8000-000000000601','supporting')$$,'23505',NULL,'duplicate document association is rejected');
RESET ROLE;
SELECT throws_ok($$INSERT INTO public.document_links(org_id,document_id,purpose_code) VALUES('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501','supporting')$$,'23514',NULL,'document link must have exactly one typed target');

SELECT throws_ok($$UPDATE public.document_versions SET storage_key='tampered' WHERE org_id='a1000000-0000-4000-8000-000000000001' AND id='a1000000-0000-4000-8000-000000000601'$$,'55000',NULL,'stored version file identity cannot be changed');
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='a1000000-0000-4000-8000-000000000101';
SELECT throws_ok($$SELECT public.purge_document_version('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000601')$$,'23514',NULL,'original source version cannot be purged');
RESET ROLE;
INSERT INTO public.document_versions(id,org_id,document_id,version_number,storage_key,original_filename,mime_type,size_bytes,sha256,
 source_kind,is_original_source,status,retention_decision,retention_decided_by,retention_decided_at,uploaded_by,available_at)
VALUES('a1000000-0000-4000-8000-000000000603','a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501',2,
 'a1000000-0000-4000-8000-000000000001/a1000000-0000-4000-8000-000000000603/content','generated.pdf','application/pdf',20,repeat('e',64),
 'generated',false,'available','delete_when_eligible','a1000000-0000-4000-8000-000000000101',now(),'a1000000-0000-4000-8000-000000000101',now());
INSERT INTO public.document_processing_runs(id,org_id,document_id,document_version_id,purpose_code,status,idempotency_key,
 retain_provenance,created_by,started_at,completed_at) VALUES
 ('a1000000-0000-4000-8000-000000000702','a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501','a1000000-0000-4000-8000-000000000603','plan_analysis','succeeded','phase1f-generated-run',true,'a1000000-0000-4000-8000-000000000101',now(),now());
INSERT INTO public.document_extractions(org_id,id,document_id,document_version_id,processing_run_id,kind,status,raw_output,
 confidence,page_references,evidence,review_decision,reviewed_by,reviewed_at) VALUES
 ('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000802','a1000000-0000-4000-8000-000000000501','a1000000-0000-4000-8000-000000000603','a1000000-0000-4000-8000-000000000702','plan_analysis','succeeded','{"findings":["door"]}',0.91,'[{"page":2}]','[{"page":2,"text":"D1"}]','accepted','a1000000-0000-4000-8000-000000000101',now());
INSERT INTO public.document_versions(id,org_id,document_id,version_number,storage_key,original_filename,mime_type,size_bytes,source_kind,
 artifact_kind,cleanup_after,is_original_source,status,uploaded_by,available_at) VALUES
 ('a1000000-0000-4000-8000-000000000604','a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501',3,'a1000000-0000-4000-8000-000000000001/a1000000-0000-4000-8000-000000000604/content','page-1.png','image/png',5,'generated','temporary',now()-interval '1 hour',false,'available','a1000000-0000-4000-8000-000000000101',now()),
 ('a1000000-0000-4000-8000-000000000605','a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000501',4,'a1000000-0000-4000-8000-000000000001/a1000000-0000-4000-8000-000000000605/content','page-2.png','image/png',5,'generated','temporary',now()+interval '1 day',false,'available','a1000000-0000-4000-8000-000000000101',now());
SELECT ok(private.document_version_cleanup_eligible('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000604'),'expired temporary page image becomes eligible without losing retained analysis data');
SELECT ok(NOT private.document_version_cleanup_eligible('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000605'),'temporary page image remains ineligible before its cleanup time');
SELECT ok(private.document_version_has_hold('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000603'),'retained AI provenance blocks file purge');
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='a1000000-0000-4000-8000-000000000104';
SELECT throws_ok($$SELECT public.set_document_run_provenance_retained('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000702',false)$$,'42501',NULL,'manager cannot remove a retained analysis hold');
RESET ROLE;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='a1000000-0000-4000-8000-000000000101';
SELECT lives_ok($$SELECT public.set_document_run_provenance_retained('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000702',false)$$,'owner can explicitly release analysis provenance hold');
SELECT lives_ok($$SELECT public.create_document_retention_hold('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000603','legal',NULL,NULL,'legal hold')$$,'owner can create an explicit retention hold');
SELECT throws_ok($$SELECT public.purge_document_version('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000603')$$,'23514',NULL,'explicit retention hold blocks purge');
SELECT lives_ok($$SELECT public.release_document_retention_hold('a1000000-0000-4000-8000-000000000001',(SELECT id FROM public.document_retention_holds WHERE reason='legal hold'))$$,'owner can separately release a retention hold');
SELECT lives_ok($$SELECT public.purge_document_version('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000603')$$,'eligible non-original version can enter purge state');
SELECT lives_ok($$SELECT public.finalize_document_version_purge('a1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000603')$$,'purge finalizes only after Storage object is absent');
SELECT is((SELECT count(*)::integer FROM public.document_extractions WHERE id='a1000000-0000-4000-8000-000000000802'),1,'structured extraction survives file purge');
SELECT is((SELECT status FROM public.document_versions WHERE id='a1000000-0000-4000-8000-000000000603'),'purged','purged version retains its metadata tombstone');
SELECT is((SELECT count(*)::integer FROM public.document_usage_events WHERE document_version_id='a1000000-0000-4000-8000-000000000603' AND event_type='storage_removed' AND storage_bytes_delta=-20),1,'purge records organization storage usage delta');

SELECT * FROM finish();
ROLLBACK;
