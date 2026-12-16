# Database test status and coverage

Phase 1F validation applies review-v3 migrations 001–004 in an isolated local Supabase stack; the command sequence is in [VALIDATION.md](./VALIDATION.md). Hosted Supabase was not linked or changed.

Coverage includes:

- Existing Phase 1C CRM, integrity, authorization and award workflow regressions.
- Existing Phase 1E Storage policy checks, updated for immutable version-specific keys.
- Active organization sharing, revoked membership denial, tenant isolation, document and category restrictions, and restriction-management authorization.
- Assigned employee upload intents and denied associations to unassigned projects.
- Version identity immutability, original-source protection, retention holds, temporary-artifact cleanup eligibility, and preservation of structured extraction history after eligible file cleanup.
- Exact-version processing records, external-reference schema, private Storage bucket, and organization usage deltas.
- Storage API upload and completion through the trusted service role, signed URL authorization, original-file deletion denial, cross-tenant operations, concurrent award protection, and concurrent last-owner protection.

See [PHASE1F_CHECKPOINT.md](./PHASE1F_CHECKPOINT.md) for the executed test totals. This is local candidate validation, not production certification. User-facing upload, retention prompts, automated cleanup orchestration, UI, hosted deployment, and integrations remain outside this milestone.
