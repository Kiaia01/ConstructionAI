# Phase 1G checkpoint: organization entity labels and CRM reconciliation

**Status:** Candidate foundation prepared and locally validated. This work does not reconnect or change existing CRM screens/services, add migrations to the active Supabase chain, or modify the hosted project. It adds only a standalone label-defaults module for later integration.

## Changes

- Added candidate migration `005_organization_entity_labels.sql` after the approved 001–004 database and document-management foundation. It defines stable entity identifiers, fixed/customizable label rules, tenant-scoped overrides, validation, least-privilege writes, forced RLS, and trusted audit capture.
- Added `app/entity_labels.py` as the centralized application defaults registry and resolver. Existing CRM screens and services do not consume it yet.
- Added SQL and Python tests for registry integrity, default resolution, validation, tenant isolation, permitted roles, key immutability and audit writes.
- Added `ARCHITECTURE_RECONCILIATION.md` to map existing CRM records and service contracts to the approved candidate, and document rehearsal, rollback, and remaining conversion decisions.

## Validation evidence

- Migrations 001–005 applied successfully in order to a new disposable local Supabase/Docker environment.
- All seven serial pgTAP files passed: **157 assertions passed, 0 failed**.
- Existing local Storage/concurrency integration harness: **14 checks passed**.
- Entity-label unit tests: **13 passed**.
- Combined executed checks: **184 passed, 0 failed**.
- The scratch stack was stopped after testing. No hosted Supabase project was linked, accessed or modified.

## Scope and limitations

The reconciliation identifies mapping and integration work; it does not migrate user data or change application interfaces. The required owner/role mapping, inactive-user semantics, account crosswalk, local document import scope, legacy project-contact-primary dependency, and retention/pricing choices remain open. These block production data conversion and cutover. Existing CRM behavior and blueprint-processing code remain unchanged. See [REMAINING_ISSUES.md](./REMAINING_ISSUES.md) for deferred document-management operations and [ARCHITECTURE_RECONCILIATION.md](./ARCHITECTURE_RECONCILIATION.md) for the detailed mapping.

This checkpoint records isolated candidate validation only. It does not establish production readiness, hosted compatibility, or successful CRM integration.
