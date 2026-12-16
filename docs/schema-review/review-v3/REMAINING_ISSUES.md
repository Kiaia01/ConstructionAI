# Remaining issues and test limits

The review-v3 candidate applies cleanly to the disposable local Supabase stack. The five serial pgTAP files pass 73 assertions, and the local integration harness passes 13 checks for Storage API authorization and concurrent award/owner operations. This supports beginning incremental CRM integration; it is not a production security certification.

## Remaining coverage

- Existing CRM regression behavior has been ported for account roles, multiple contacts, primary contact validation, employee/project links, supplier accounts/project relationships, aliases and tenant boundaries. The complete legacy suites are not one-to-one ports: the old project picker ordering and bulk `associate_crm_contacts` helper have no equivalent in this candidate and must be addressed if the reconnecting UI still depends on them.
- Storage integration exercises owner upload, signed URL creation and retrieval, cross-tenant signed URL/move/delete denial, and owner delete. Employee project-scoped upload and manager-level Storage access need coverage when the relevant app roles are wired.
- The concurrency harness runs two simultaneous award calls for one version and concurrent owner removals. It does not stress simultaneous distinct awards to the same project or run repeated randomized stress loops.
- Provisioning, invitations, Auth Admin user creation and initial owner bootstrap remain trusted server responsibilities. The SQL contract does not implement those Auth service calls.

## Scope limits

- No hosted project, app, original migration, or blueprint engine was modified. The isolated local database was disposable and has been stopped.
- Payment processing, reconciliation and QuickBooks writeback remain out of scope. Future import and expense structures are present but their workflows are unimplemented.
- Review the first CRM integration against the exact operations and roles used by the current interface before exposing tenant data.
