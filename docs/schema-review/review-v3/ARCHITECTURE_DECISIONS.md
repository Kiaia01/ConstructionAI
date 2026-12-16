# Architecture decisions

- `organizations` represents a contractor tenant using Construction AI.
- `accounts` is the central external CRM entity for customers, suppliers, subcontractors, general contractors, architects, partners, individual homeowners and other business relationships.
- `account_roles` stores classifications as multiple rows per account. Seeded codes are stable, tenant additions are validated through the `account_role` picklist. No single account-type column is used.
- Contacts can belong to multiple accounts through `account_contacts`; one validated primary contact is allowed per account.
- Projects preserve employee and contact links, supplier/account relationships, aliases, approvals and tenant-scoped ownership.
- Application navigation should use **Accounts** as the main category, with Customers, Suppliers and Subcontractors as filtered views. The current application remains unchanged until the database passes isolated testing, then should be reconnected incrementally.
- Proposals, estimates, awards, source transactions, expenses, and blueprint extraction records remain as described in the Phase 1C schema. Organizations stay separate from Accounts.
