BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path=public,extensions;
SELECT plan(7);
INSERT INTO auth.users(id,aud,role,email) VALUES
 ('81000000-0000-4000-8000-000000000001','authenticated','authenticated','storage-a@test.invalid'),
 ('82000000-0000-4000-8000-000000000002','authenticated','authenticated','storage-b@test.invalid'),
 ('83000000-0000-4000-8000-000000000003','authenticated','authenticated','storage-manager@test.invalid');
INSERT INTO public.organizations(id,name,slug) VALUES
 ('81000000-0000-4000-8000-000000000001','Storage A','storage-a'),
 ('82000000-0000-4000-8000-000000000002','Storage B','storage-b');
INSERT INTO public.organization_memberships(org_id,auth_user_id,role,status) VALUES
 ('81000000-0000-4000-8000-000000000001','81000000-0000-4000-8000-000000000001','owner','active'),
 ('82000000-0000-4000-8000-000000000002','82000000-0000-4000-8000-000000000002','owner','active'),
 ('81000000-0000-4000-8000-000000000001','83000000-0000-4000-8000-000000000003','manager','active');
INSERT INTO public.accounts(id,org_id,name) VALUES
 ('81000000-0000-4000-8000-000000000010','81000000-0000-4000-8000-000000000001','Storage Customer');
INSERT INTO public.account_roles(org_id,account_id,role_code) VALUES
 ('81000000-0000-4000-8000-000000000001','81000000-0000-4000-8000-000000000010','customer');
INSERT INTO public.proposals(id,org_id,proposal_number,title,customer_account_id,site_address,scope_summary)
 VALUES('81000000-0000-4000-8000-000000000020','81000000-0000-4000-8000-000000000001','S-1','Storage test','81000000-0000-4000-8000-000000000010','Site','Scope');
INSERT INTO public.documents(id,org_id,storage_bucket,storage_key,document_type_code,uploaded_by,lifecycle_status) VALUES
 ('81000000-0000-4000-8000-000000000030','81000000-0000-4000-8000-000000000001','private-documents','81000000-0000-4000-8000-000000000001/81000000-0000-4000-8000-000000000030/content','plan','81000000-0000-4000-8000-000000000001','pending_upload');
INSERT INTO public.document_versions(id,org_id,document_id,version_number,storage_bucket,storage_key,original_filename,mime_type,size_bytes,source_kind,is_original_source,status,uploaded_by)
VALUES('81000000-0000-4000-8000-000000000030','81000000-0000-4000-8000-000000000001','81000000-0000-4000-8000-000000000030',1,'private-documents','81000000-0000-4000-8000-000000000001/81000000-0000-4000-8000-000000000030/content','drawing.pdf','application/pdf',20,'upload',true,'pending_upload','81000000-0000-4000-8000-000000000001');
INSERT INTO public.document_links(org_id,document_id,proposal_id,document_version_id,purpose_code)
 VALUES('81000000-0000-4000-8000-000000000001','81000000-0000-4000-8000-000000000030','81000000-0000-4000-8000-000000000020','81000000-0000-4000-8000-000000000030','supporting');
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='81000000-0000-4000-8000-000000000001';
SELECT lives_ok($$INSERT INTO storage.objects(bucket_id,name) VALUES('private-documents','81000000-0000-4000-8000-000000000001/81000000-0000-4000-8000-000000000030/content')$$,'authorized tenant can upload a linked document');
SELECT lives_ok($$UPDATE storage.objects SET name='82000000-0000-4000-8000-000000000002/81000000-0000-4000-8000-000000000030/moved' WHERE name='81000000-0000-4000-8000-000000000001/81000000-0000-4000-8000-000000000030/content'$$,'storage object move request is safely rejected by row policy');
RESET ROLE;
SELECT is((SELECT count(*)::integer FROM storage.objects WHERE name='81000000-0000-4000-8000-000000000001/81000000-0000-4000-8000-000000000030/content'),1,'validated Storage object remains at its immutable key');
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub='82000000-0000-4000-8000-000000000002';
SELECT is_empty($$SELECT id FROM storage.objects WHERE name='81000000-0000-4000-8000-000000000001/81000000-0000-4000-8000-000000000030/content'$$,'other organization cannot read the object for signed URL authorization');
SELECT throws_ok($$INSERT INTO storage.objects(bucket_id,name) VALUES('private-documents','81000000-0000-4000-8000-000000000001/81000000-0000-4000-8000-000000000030/other-tenant.pdf')$$,'42501',NULL,'other organization cannot upload into tenant path');
SELECT throws_ok($$DELETE FROM storage.objects WHERE name='81000000-0000-4000-8000-000000000001/81000000-0000-4000-8000-000000000030/content'$$,'42501',NULL,'direct database deletion is blocked in favor of Storage API');
SET LOCAL request.jwt.claim.sub='81000000-0000-4000-8000-000000000001';
SELECT throws_ok($$INSERT INTO storage.objects(bucket_id,name) VALUES('private-documents','81000000-0000-4000-8000-000000000001/81000000-0000-4000-8000-000000000099/content')$$,'42501',NULL,'unlinked or unknown document path cannot be uploaded');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
