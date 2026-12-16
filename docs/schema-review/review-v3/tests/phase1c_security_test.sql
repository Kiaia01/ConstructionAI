-- pgTAP starter checks for fresh Supabase database. Requires two fixture tenants and authenticated JWT claims.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path=public,extensions;
SELECT plan(8);
SELECT has_table('public','account_contacts','contact association junction exists');
SELECT has_table('public','project_cost_baselines','baseline snapshots exist');
SELECT has_table('public','project_cost_baseline_lines','baseline line snapshots exist');
SELECT has_trigger('public','project_cost_baselines','immutable_baseline','baseline rows are immutable');
SELECT has_trigger('public','project_cost_baseline_lines','immutable_baseline_lines','baseline lines are immutable');
SELECT has_trigger('public','organization_memberships','last_owner_guard','last owner guard exists');
SELECT ok((SELECT NOT public FROM storage.buckets WHERE id='private-documents'),'document bucket is private');
SELECT ok(EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname='doc_read'),'tenant storage read policy exists');
SELECT * FROM finish();
ROLLBACK;
