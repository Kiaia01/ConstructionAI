# Remaining work and limits

- Apply the reviewed Phase 1F migration to the repository's active Supabase migration chain only after the checkpoint is approved and the release plan is set. It currently lives in the isolated Phase 1E candidate package.
- Build the authenticated upload service that creates intents, streams to the private bucket, computes checksums, and calls the service-role completion RPC with verified actor context.
- Add UI for category/document restrictions, version replacement retention choices, and cleanup decisions.
- Add scheduled cleanup orchestration for expired disposable artifacts and manager-approved non-original versions. The schema records artifact kind, eligibility time, hold state, and auditable purge operations; no worker or schedule is included.
- Integrate document associations into CRM flows and later blueprint processing, retaining exact version and extraction provenance.
- Add future email, cloud-storage, supplier portal, and accounting connectors. Only the tenant-scoped provenance schema exists.
- Run migration rehearsal and compatibility checks on a sanitized copy of the intended deployment dataset before hosted rollout. This review used the candidate schema and synthetic local fixtures.
- Review external authorization semantics for signed URLs operationally; already-issued signed URLs remain usable until their short expiration.

No hosted project, application code, original migrations, or blueprint engine was modified. See [PHASE1F_CHECKPOINT.md](./PHASE1F_CHECKPOINT.md) for local validation evidence.
