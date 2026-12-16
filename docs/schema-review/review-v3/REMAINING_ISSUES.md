# Remaining work and limits

## Phase 1G reconciliation decisions

- Approve an explicit migration mapping for legacy `admin`, `reviewer`, and `employee` memberships to candidate roles, including which user becomes each organization's owner. Do not infer ownership from an old admin role.
- Decide whether inactive legacy organizations and memberships become suspended, revoked, or remain historically inactive, and define access for former employees.
- Approve deterministic account consolidation and ID crosswalk rules where the same party appears as both a customer and supplier or legacy IDs collide.
- Confirm whether any process depends on the retired `project_contacts.is_primary` flag. The final CRM migration removed that flag; the candidate preserves the project employee primary relationship instead.
- Decide whether local blueprint uploads and generated reports are in scope for document import, and authorize a source inventory before copying any files.
- Set retention targets and obtain current provider pricing before forecasting Storage or AI processing costs.

These decisions block a production data conversion or cutover, but do not block the additive label foundation or its isolated local validation. The implementation mapping and rollback sequence are in [ARCHITECTURE_RECONCILIATION.md](./ARCHITECTURE_RECONCILIATION.md).

## Deferred application and operations work

- Apply the reviewed Phase 1F migration to the repository's active Supabase migration chain only after the checkpoint is approved and the release plan is set. It currently lives in the isolated Phase 1E candidate package.
- Build the authenticated upload service that creates intents, streams to the private bucket, computes checksums, and calls the service-role completion RPC with verified actor context.
- Add UI for category/document restrictions, version replacement retention choices, and cleanup decisions.
- Add scheduled cleanup orchestration for expired disposable artifacts and manager-approved non-original versions. The schema records artifact kind, eligibility time, hold state, and auditable purge operations; no worker or schedule is included.
- Integrate document associations into CRM flows and later blueprint processing, retaining exact version and extraction provenance.
- Add future email, cloud-storage, supplier portal, and accounting connectors. Only the tenant-scoped provenance schema exists.
- Run migration rehearsal and compatibility checks on a sanitized copy of the intended deployment dataset before hosted rollout. This review used the candidate schema and synthetic local fixtures.
- Review external authorization semantics for signed URLs operationally; already-issued signed URLs remain usable until their short expiration.

No hosted project, application code, original migrations, or blueprint engine was modified. See [PHASE1F_CHECKPOINT.md](./PHASE1F_CHECKPOINT.md) and [PHASE1G_CHECKPOINT.md](./PHASE1G_CHECKPOINT.md) for local validation evidence.
