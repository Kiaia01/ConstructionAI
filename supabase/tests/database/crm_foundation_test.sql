begin;

create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select no_plan();

-- All people, companies, accounts and projects below are synthetic.
insert into auth.users (id) values
    ('00000000-0000-4000-8000-000000000101'),
    ('00000000-0000-4000-8000-000000000102'),
    ('00000000-0000-4000-8000-000000000103'),
    ('00000000-0000-4000-8000-000000000104'),
    ('00000000-0000-4000-8000-000000000105');

insert into public.companies (id, name) values
    ('00000000-0000-4000-8000-000000000001', 'Test Company A'),
    ('00000000-0000-4000-8000-000000000002', 'Test Company B');

insert into public.employees (id, company_id, display_name) values
    ('00000000-0000-4000-8000-000000000201', '00000000-0000-4000-8000-000000000001', 'Submitter A'),
    ('00000000-0000-4000-8000-000000000202', '00000000-0000-4000-8000-000000000001', 'Project Owner Without Login'),
    ('00000000-0000-4000-8000-000000000203', '00000000-0000-4000-8000-000000000002', 'Employee B');

insert into public.company_memberships (company_id, auth_user_id, employee_id, role, status) values
    ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000101', null, 'admin', 'active'),
    ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000102', null, 'reviewer', 'active'),
    ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000103',
        '00000000-0000-4000-8000-000000000201', 'employee', 'active'),
    ('00000000-0000-4000-8000-000000000002', '00000000-0000-4000-8000-000000000104', null, 'admin', 'active'),
    ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000105', null, 'reviewer', 'inactive');

insert into public.customers (id, company_id, name) values
    ('00000000-0000-4000-8000-000000000301', '00000000-0000-4000-8000-000000000001', 'Customer A'),
    ('00000000-0000-4000-8000-000000000302', '00000000-0000-4000-8000-000000000002', 'Customer B');

insert into public.projects (id, company_id, customer_id, owner_employee_id, name, status) values
    ('00000000-0000-4000-8000-000000000401', '00000000-0000-4000-8000-000000000001',
        '00000000-0000-4000-8000-000000000301', '00000000-0000-4000-8000-000000000202', 'A Active Owned', 'active'),
    ('00000000-0000-4000-8000-000000000402', '00000000-0000-4000-8000-000000000001',
        '00000000-0000-4000-8000-000000000301', null, 'A Abandoned', 'abandoned'),
    ('00000000-0000-4000-8000-000000000403', '00000000-0000-4000-8000-000000000002',
        '00000000-0000-4000-8000-000000000302', null, 'B Active', 'active'),
    ('00000000-0000-4000-8000-000000000404', '00000000-0000-4000-8000-000000000001',
        '00000000-0000-4000-8000-000000000301', null, 'A Active Unowned', 'active');

insert into public.suppliers (id, company_id, name) values
    ('00000000-0000-4000-8000-000000000501', '00000000-0000-4000-8000-000000000001', 'Vendor A'),
    ('00000000-0000-4000-8000-000000000502', '00000000-0000-4000-8000-000000000002', 'Vendor B');

insert into public.supplier_accounts (id, company_id, supplier_id, account_label) values
    ('00000000-0000-4000-8000-000000000601', '00000000-0000-4000-8000-000000000001',
        '00000000-0000-4000-8000-000000000501', 'Account A'),
    ('00000000-0000-4000-8000-000000000602', '00000000-0000-4000-8000-000000000002',
        '00000000-0000-4000-8000-000000000502', 'Account B');

set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000102';

select results_eq(
    $$select name from public.customers order by name$$,
    $$values ('Customer A'::text)$$, 'Reviewer sees only their own company customers');
select results_eq(
    $$update public.customers set contact_name = 'Test Contact'
      where id = '00000000-0000-4000-8000-000000000301' returning contact_name$$,
    $$values ('Test Contact'::text)$$, 'Reviewer can maintain their own company customers');
select throws_ok(
    $$insert into public.customers (company_id, name)
      values ('00000000-0000-4000-8000-000000000002', 'Blocked')$$,
    '42501', null, 'Reviewer cannot write into another company');
select throws_ok(
    $$update public.projects set customer_id = '00000000-0000-4000-8000-000000000302'
      where id = '00000000-0000-4000-8000-000000000401'$$,
    '23503', null, 'Foreign key blocks a cross-company customer');
select throws_ok(
    $$update public.projects set owner_employee_id = '00000000-0000-4000-8000-000000000203'
      where id = '00000000-0000-4000-8000-000000000401'$$,
    '23503', null, 'Foreign key blocks a cross-company project owner');
select throws_ok(
    $$update public.supplier_accounts set supplier_id = '00000000-0000-4000-8000-000000000502'
      where id = '00000000-0000-4000-8000-000000000601'$$,
    '23503', null, 'Foreign key blocks a cross-company supplier');

select lives_ok(
    $$insert into public.project_aliases (company_id, supplier_account_id, project_id, alias_text)
      values ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000601',
              '00000000-0000-4000-8000-000000000401', '  Job   North  '),
             ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000601',
              '00000000-0000-4000-8000-000000000404', 'JOB NORTH')$$,
    'Reviewer can record conflicting proposals for review');
select throws_ok(
    $$insert into public.project_aliases (company_id, supplier_account_id, project_id, alias_text)
      values ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000602',
              '00000000-0000-4000-8000-000000000401', 'Cross-company account')$$,
    '23503', null, 'Alias rejects a supplier account from another company');
select throws_ok(
    $$update public.project_aliases set status = 'approved'$$,
    '42501', null, 'Reviewer cannot change approval status directly');
select throws_ok(
    $$select public.approve_project_alias('00000000-0000-4000-8000-000000000001',
        (select id from public.project_aliases where alias_text = 'JOB NORTH'))$$,
    '42501', null, 'Reviewer cannot call the approval function');
select is_empty(
    $$update public.company_memberships set role = 'admin' returning auth_user_id$$,
    'Reviewer cannot elevate a membership');

set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000101';
select results_eq(
    $$update public.company_memberships set status = 'inactive'
      where auth_user_id = '00000000-0000-4000-8000-000000000102' returning status$$,
    $$values ('inactive'::text)$$, 'Admin can deactivate another member in their company');
select is_empty(
    $$update public.company_memberships set role = 'reviewer'
      where auth_user_id = '00000000-0000-4000-8000-000000000101' returning role$$,
    'Admin cannot remove their own admin role through the CRM');
select ok(
    public.approve_project_alias('00000000-0000-4000-8000-000000000001',
        (select id from public.project_aliases where alias_text = '  Job   North  ')),
    'Company admin can approve a pending alias');
select results_eq(
    $$select normalized_alias, approved_by, approved_at is not null
      from public.project_aliases where status = 'approved'$$,
    $$values ('job north'::text, '00000000-0000-4000-8000-000000000101'::uuid, true)$$,
    'Approval normalizes the match and records the authenticated approver');
select throws_ok(
    $$select public.approve_project_alias('00000000-0000-4000-8000-000000000001',
        (select id from public.project_aliases where alias_text = 'JOB NORTH'))$$,
    '23505', null, 'The same account and normalized alias cannot have two approved mappings');
select is_empty(
    $$update public.project_aliases set alias_text = 'Changed'
      where status = 'approved' returning id$$,
    'An approved alias cannot be silently rewritten');
select ok(
    public.archive_project_alias('00000000-0000-4000-8000-000000000001',
        (select id from public.project_aliases where status = 'approved')),
    'Admin can archive an approved alias');
select ok(
    public.approve_project_alias('00000000-0000-4000-8000-000000000001',
        (select id from public.project_aliases where alias_text = 'JOB NORTH')),
    'Replacement can be approved after archiving the original');
select results_eq(
    $$select approved_by from public.project_aliases where status = 'archived'$$,
    $$values ('00000000-0000-4000-8000-000000000101'::uuid)$$,
    'Archiving preserves the original approver');

set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000104';
select is_empty($$select id from public.project_aliases$$, 'Other company admin cannot read aliases');
select throws_ok(
    $$select public.approve_project_alias('00000000-0000-4000-8000-000000000001',
        '00000000-0000-4000-8000-000000000801')$$,
    '42501', null, 'Admin cannot approve an alias in another company');

set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000103';
select results_eq(
    $$select name from public.list_active_projects('00000000-0000-4000-8000-000000000001') order by name$$,
    $$values ('A Abandoned'::text), ('A Active Owned'::text), ('A Active Unowned'::text)$$,
    'Employee project picker includes abandoned projects and projects without owners');
select is_empty(
    $$select * from public.list_active_projects('00000000-0000-4000-8000-000000000002')$$,
    'Employee picker excludes other companies');
select is_empty($$select id from public.projects$$, 'Employee cannot bypass the picker to read project records');
select is_empty($$select id from public.customers$$, 'Employee cannot see customer contacts');
select is_empty($$select id from public.supplier_accounts$$, 'Employee cannot see supplier accounts');
select throws_ok(
    $$insert into public.projects (company_id, customer_id, name)
      values ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000301', 'Blocked')$$,
    '42501', null, 'Employee cannot create projects');

set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000105';
select is_empty($$select id from public.customers$$, 'Inactive membership loses CRM access');
select is_empty(
    $$select * from public.list_active_projects('00000000-0000-4000-8000-000000000001')$$,
    'Inactive membership loses picker access');

set local role anon;
set local request.jwt.claim.sub = '';
select throws_ok(
    $$select * from public.list_active_projects('00000000-0000-4000-8000-000000000001')$$,
    '42501', null, 'Anonymous caller cannot access the picker');

reset role;
select * from finish();
rollback;
