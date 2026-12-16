# Trusted provisioning and invitation contract

Database access and Supabase Auth account management are separate responsibilities.

## Trusted server responsibilities

Use a server-only Supabase service-role client in a private backend. Never expose the service key to a browser, employee client or SQL function caller.

1. Create organization and initial owner membership in one trusted transaction or an idempotent provisioning RPC. Bootstrap is the only operation allowed to create the first owner when no active owner exists.
2. Invite a user with Supabase Auth Admin API. Only after Auth returns a user UUID, call `public.set_membership` with `status='invited'`, employee, role and tenant. Do not accept an arbitrary `auth_user_id` from an untrusted browser.
3. On verified invitation acceptance, activate membership through the trusted service and write an audit event. Membership status is never activated from client SQL.
4. Membership role changes, suspension and revocation use `public.set_membership`. The database last-owner trigger prevents removing/downgrading the final active owner.
5. Validate organization/employee ownership and role limits in the endpoint before calling the function. Use idempotency keys, rate limits, audit request identifiers and redacted logs.
6. Set request JWT subject only for an authenticated user action. Background/service action has null actor unless the backend supplies a separately validated actor context and records it as details. Do not forge `auth.uid()`.

## Database responsibilities

- `organization_memberships` references `auth.users` and tenant-scoped employees.
- Membership roles/status are constrained. RLS immediately rejects invited, suspended and revoked members, suspended organizations and inactive employee-linked memberships.
- Service role alone may call `public.set_membership`; last-owner protection is enforced in the database.
- The database cannot send invitations, verify email, provision passwords, or authenticate a caller to Supabase Auth. Those belong to Auth Admin API and trusted backend.

The v3 SQL contains the service-role membership function and last-owner trigger. Endpoints, Auth Admin calls, bootstrap RPC and end-to-end identity lifecycle tests are outside the SQL package and remain prerequisites for application use.
