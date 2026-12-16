-- Persistent fixtures for the disposable-local HTTP and concurrency harness.
-- Only run against the scratch project documented in VALIDATION.md.
INSERT INTO auth.users(id,aud,role,email) VALUES
 ('91000000-0000-4000-8000-000000000001','authenticated','authenticated','phase1e-owner@test.invalid'),
 ('92000000-0000-4000-8000-000000000002','authenticated','authenticated','phase1e-owner2@test.invalid'),
 ('93000000-0000-4000-8000-000000000003','authenticated','authenticated','phase1e-owner3@test.invalid')
ON CONFLICT(id) DO NOTHING;
INSERT INTO public.organizations(id,name,slug) VALUES
 ('91000000-0000-4000-8000-000000000001','Phase 1E API','phase1e-api'),
 ('92000000-0000-4000-8000-000000000002','Phase 1E Owner Race','phase1e-owner-race')
ON CONFLICT(id) DO NOTHING;
INSERT INTO public.organization_memberships(org_id,auth_user_id,role,status) VALUES
 ('91000000-0000-4000-8000-000000000001','91000000-0000-4000-8000-000000000001','owner','active'),
 ('92000000-0000-4000-8000-000000000002','92000000-0000-4000-8000-000000000002','owner','active'),
 ('92000000-0000-4000-8000-000000000002','93000000-0000-4000-8000-000000000003','owner','active')
ON CONFLICT(org_id,auth_user_id) DO NOTHING;
INSERT INTO public.accounts(id,org_id,name) VALUES
 ('91000000-0000-4000-8000-000000000010','91000000-0000-4000-8000-000000000001','Integration Customer')
ON CONFLICT(id) DO NOTHING;
INSERT INTO public.account_roles(org_id,account_id,role_code) VALUES
 ('91000000-0000-4000-8000-000000000001','91000000-0000-4000-8000-000000000010','customer')
ON CONFLICT DO NOTHING;
INSERT INTO public.proposals(id,org_id,proposal_number,title,customer_account_id,site_address,scope_summary,status_code)
 VALUES('91000000-0000-4000-8000-000000000020','91000000-0000-4000-8000-000000000001','API-1','Storage and award','91000000-0000-4000-8000-000000000010','Site','Scope','submitted')
ON CONFLICT(id) DO NOTHING;
INSERT INTO public.documents(id,org_id,storage_bucket,storage_key,original_filename,mime_type,size_bytes,sha256,
 document_type_code,source_code,uploaded_by,title,lifecycle_status,access_mode) VALUES
 ('91000000-0000-4000-8000-000000000030','91000000-0000-4000-8000-000000000001','private-documents',
  '91000000-0000-4000-8000-000000000001/91000000-0000-4000-8000-000000000031/content',
  'api-document.pdf','application/pdf',29,'e7c25113633a418b9d12b550da64f708af8581259578459657018062290c1dfa',
  'plan','upload','91000000-0000-4000-8000-000000000001','API document','pending_upload','inherit')
ON CONFLICT(id) DO NOTHING;
INSERT INTO public.document_versions(id,org_id,document_id,version_number,storage_bucket,storage_key,original_filename,mime_type,
 size_bytes,sha256,source_kind,is_original_source,status,uploaded_by)
VALUES('91000000-0000-4000-8000-000000000031','91000000-0000-4000-8000-000000000001','91000000-0000-4000-8000-000000000030',1,
 'private-documents','91000000-0000-4000-8000-000000000001/91000000-0000-4000-8000-000000000031/content',
 'api-document.pdf','application/pdf',29,'e7c25113633a418b9d12b550da64f708af8581259578459657018062290c1dfa',
 'upload',true,'pending_upload','91000000-0000-4000-8000-000000000001')
ON CONFLICT(id) DO NOTHING;
INSERT INTO public.document_links(org_id,document_id,proposal_id,document_version_id,purpose_code)
 VALUES('91000000-0000-4000-8000-000000000001','91000000-0000-4000-8000-000000000030','91000000-0000-4000-8000-000000000020','91000000-0000-4000-8000-000000000031','supporting')
ON CONFLICT DO NOTHING;
INSERT INTO public.estimates(id,org_id,proposal_id,estimate_name,status,total_internal_cost) VALUES
 ('91000000-0000-4000-8000-000000000040','91000000-0000-4000-8000-000000000001','91000000-0000-4000-8000-000000000020','Concurrency estimate','draft',25)
ON CONFLICT(id) DO NOTHING;
INSERT INTO public.estimate_lines(org_id,estimate_id,line_number,line_type_code,description,purchase_quantity,unit_code,unit_cost)
 VALUES('91000000-0000-4000-8000-000000000001','91000000-0000-4000-8000-000000000040',1,'material','Concurrent lumber',5,'ea',5)
ON CONFLICT DO NOTHING;
UPDATE public.estimates SET status='approved' WHERE id='91000000-0000-4000-8000-000000000040' AND status='draft';
INSERT INTO public.proposal_versions(id,org_id,proposal_id,version,estimate_id,status,quoted_price,internal_cost_total)
 VALUES('91000000-0000-4000-8000-000000000050','91000000-0000-4000-8000-000000000001','91000000-0000-4000-8000-000000000020',1,'91000000-0000-4000-8000-000000000040','issued',40,25)
ON CONFLICT(org_id,proposal_id,version) DO NOTHING;
