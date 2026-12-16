# Database test status and coverage

**Validated locally** with Supabase CLI 3.6.0 and Docker Desktop in the isolated scratch project documented in `VALIDATION.md`. Migrations 001–003 applied in order. The four review-v3 pgTAP files ran serially and passed **49 assertions, 0 failures**.

Coverage includes:

- Proposal/customer/project relationships and successful estimate approval and proposal award.
- Cross-tenant award and document-read denial, inactive employee, revoked membership, suspended tenant, and protected membership operation.
- Estimate, issued proposal version and baseline immutability.
- Multi-role Accounts, linked primary contacts, alias approval permissions/history, custom picklist values and default resolution.
- Structural table, index, trigger, function and private bucket declarations.

The tests do not cover actual concurrent transactions. Add concurrent award and last-owner tests, Storage upload/move/delete authorization tests, picklist in-use deactivation tests, additional-award tests, and a full port of both existing CRM database suites before treating those areas as validated.
