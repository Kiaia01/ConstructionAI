# CRM regression coverage

The original `supabase/tests/database/crm_foundation_test.sql` and `vendor_project_links_test.sql` remain unchanged. Their applicable data and security behaviors are ported into `tests/phase1c_crm_regressions_test.sql` and `tests/phase1c_workflows_test.sql` for the organizations/accounts schema.

| Existing behavior | Candidate coverage |
| --- | --- |
| Tenant scoping and cross-tenant account/project relationships | `phase1c_workflows_test.sql`, `phase1c_security_test.sql` |
| Multiple account roles and multiple account/contact associations | `phase1c_crm_regressions_test.sql` |
| Primary contact must be associated; exactly one primary contact per account | `phase1c_crm_regressions_test.sql` |
| Employee/project associations and supplier links to multiple projects | `phase1c_crm_regressions_test.sql` |
| Supplier account alias approval, authorization, archive and history | `phase1c_crm_regressions_test.sql` |
| Tenant project customer, manager and relationship-role validation | `phase1c_workflows_test.sql`, `phase1c_integrity_test.sql` |
| Membership suspension, inactive employee and last-owner behavior | `phase1c_workflows_test.sql`, `phase1e_local_integration.py` |
| Proposal award and one-time baseline behavior | `phase1c_workflows_test.sql`, `phase1e_local_integration.py` |
| Private Storage read/upload/move/delete/signed URL isolation | `phase1e_storage_test.sql`, `phase1e_local_integration.py` |

## Legacy behaviors without a direct v3 equivalent

- `list_project_options` status ordering is not ported; project statuses are controlled by the new picklist model.
- The old `associate_crm_contacts` bulk RPC is absent. The Accounts schema uses `account_contacts` and `project_contacts`; the reconnection should preserve the UI's multi-select behavior with an authorized write path.
- The old picker-only employee visibility semantics need to be compared with the current CRM interface before integration.

These are integration compatibility checks, not schema blockers. Do not change the original CRM migrations or test files during the database validation phase.
