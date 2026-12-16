-- pgTAP acceptance test specification. Full behavioral fixtures depend on Phase 1B RPC completion.
-- These executable assertions check core schema declarations without connecting to any database.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path=public,extensions;
SELECT plan(6);
SELECT has_index('public','project_cost_baselines','uq_initial_project_baseline','one initial baseline per project');
SELECT has_index('public','project_aliases','uq_approved_alias','approved aliases unique including null supplier account');
SELECT has_trigger('public','proposal_versions','issued_version_immutable','issued versions are protected');
SELECT has_trigger('public','estimates','approved_estimate_immutable','approved estimates are protected');
SELECT has_function('private','is_org_member',ARRAY['uuid'],'membership function exists');
SELECT has_function('private','has_org_role',ARRAY['uuid','text[]'],'role function exists');
SELECT * FROM finish();
ROLLBACK;
