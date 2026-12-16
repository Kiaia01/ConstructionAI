begin;

create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select no_plan();

insert into auth.users (id) values
    ('00000000-0000-4000-8000-000000000101'),
    ('00000000-0000-4000-8000-000000000102');

insert into public.companies (id, name) values
    ('00000000-0000-4000-8000-000000000001', 'Test Company A'),
    ('00000000-0000-4000-8000-000000000002', 'Test Company B');

insert into public.company_memberships (company_id, auth_user_id, role) values
    ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000101', 'reviewer'),
    ('00000000-0000-4000-8000-000000000002', '00000000-0000-4000-8000-000000000102', 'admin');

insert into public.customers (id, company_id, name) values
    ('00000000-0000-4000-8000-000000000301', '00000000-0000-4000-8000-000000000001', 'Customer A'),
    ('00000000-0000-4000-8000-000000000302', '00000000-0000-4000-8000-000000000002', 'Customer B');

insert into public.projects (id, company_id, customer_id, name) values
    ('00000000-0000-4000-8000-000000000401', '00000000-0000-4000-8000-000000000001',
        '00000000-0000-4000-8000-000000000301', 'First A Project'),
    ('00000000-0000-4000-8000-000000000402', '00000000-0000-4000-8000-000000000002',
        '00000000-0000-4000-8000-000000000302', 'B Project'),
    ('00000000-0000-4000-8000-000000000403', '00000000-0000-4000-8000-000000000001',
        '00000000-0000-4000-8000-000000000301', 'Second A Project');

insert into public.suppliers (id, company_id, name) values
    ('00000000-0000-4000-8000-000000000501', '00000000-0000-4000-8000-000000000001', 'Vendor A'),
    ('00000000-0000-4000-8000-000000000502', '00000000-0000-4000-8000-000000000002', 'Vendor B');

set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000101';

select results_eq(
    $$select vendor_type from public.suppliers$$, $$values ('supplier'::text)$$,
    'An existing supplier retains its classification by default');
select results_eq(
    $$update public.suppliers set vendor_type = 'both', business_address = 'Business',
        mailing_address = 'Mailing' where name = 'Vendor A'
      returning vendor_type, business_address, mailing_address$$,
    $$values ('both'::text, 'Business'::text, 'Mailing'::text)$$,
    'Reviewer can update the vendor type and addresses');
select throws_ok(
    $$update public.suppliers set vendor_type = 'unknown' where name = 'Vendor A'$$,
    '23514', null, 'Invalid vendor type is rejected');
select lives_ok(
    $$insert into public.project_suppliers (company_id, project_id, supplier_id) values
      ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000401',
       '00000000-0000-4000-8000-000000000501'),
      ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000403',
       '00000000-0000-4000-8000-000000000501')$$,
    'One vendor can serve multiple projects within its company');
select throws_ok(
    $$insert into public.project_suppliers (company_id, project_id, supplier_id) values
      ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000401',
       '00000000-0000-4000-8000-000000000501')$$,
    '23505', null, 'Duplicate associations are rejected');
select throws_ok(
    $$insert into public.project_suppliers (company_id, project_id, supplier_id) values
      ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000401',
       '00000000-0000-4000-8000-000000000502')$$,
    '23503', null, 'A project cannot be linked to a vendor from another company');

set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000102';
select is_empty($$select id from public.project_suppliers$$, 'An outside admin cannot see project links');
select is_empty($$delete from public.project_suppliers returning id$$, 'An outside admin cannot remove project links');

set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000101';
select results_eq(
    $$delete from public.project_suppliers where project_id = '00000000-0000-4000-8000-000000000401'
      returning supplier_id$$,
    $$values ('00000000-0000-4000-8000-000000000501'::uuid)$$,
    'Reviewer can remove a link within their company');

select lives_ok(
    $$insert into public.contacts (company_id, name, email, contact_type, vendor_id) values
      ('00000000-0000-4000-8000-000000000001', 'Default Contact', 'default@example.test', 'supplier',
       '00000000-0000-4000-8000-000000000501'),
      ('00000000-0000-4000-8000-000000000001', 'Site Contact', null, 'contractor',
       '00000000-0000-4000-8000-000000000501'),
      ('00000000-0000-4000-8000-000000000001', 'Unaffiliated Contact', null, null, null)$$,
    'Contacts can be typed or blank and can exist without a vendor');
select throws_ok(
    $$insert into public.contacts (company_id, name, vendor_id) values
       ('00000000-0000-4000-8000-000000000001', 'Cross-company Contact',
        '00000000-0000-4000-8000-000000000502')$$,
    '23503', null, 'A contact cannot link to a vendor in a different company');
select results_eq(
    $$update public.suppliers set primary_contact_id =
        (select id from public.contacts where name = 'Default Contact')
      where name = 'Vendor A' returning primary_contact_id is not null$$,
    $$values (true)$$, 'A vendor can designate one of its contacts as the default');
select throws_ok(
    $$update public.suppliers set primary_contact_id =
        (select id from public.contacts where name = 'Unaffiliated Contact') where name = 'Vendor A'$$,
    '23503', null, 'An unaffiliated contact cannot become the vendor default');
select lives_ok(
    $$insert into public.project_contacts (company_id, project_id, contact_id)
      select company_id, '00000000-0000-4000-8000-000000000401', id from public.contacts$$,
    'Office user can associate several contacts with one project');
select lives_ok(
    $$insert into public.project_contacts (company_id, project_id, contact_id)
      select company_id, '00000000-0000-4000-8000-000000000403', id from public.contacts where name = 'Default Contact'$$,
    'A single contact can belong to two projects');
insert into public.customers (company_id, name) values
    ('00000000-0000-4000-8000-000000000001', 'Another Customer');
select lives_ok(
    $$select public.associate_crm_contacts(
       '00000000-0000-4000-8000-000000000001', 'customer', '00000000-0000-4000-8000-000000000301',
       array[(select id from public.contacts where name = 'Unaffiliated Contact')])$$,
    'Existing contact can be linked from the customer director');
select results_eq(
    $$update public.customers set primary_contact_id =
        (select id from public.contacts where name = 'Unaffiliated Contact')
      where id = '00000000-0000-4000-8000-000000000301' returning primary_contact_id is not null$$,
    $$values (true)$$, 'Customer can designate its linked primary contact');
select throws_ok(
    $$update public.customers set primary_contact_id =
        (select id from public.contacts where name = 'Unaffiliated Contact') where name = 'Another Customer'$$,
    '23503', null, 'Customer primary contact must be linked to that customer');
select throws_ok(
    $$select public.associate_crm_contacts(
       '00000000-0000-4000-8000-000000000001', 'vendor', '00000000-0000-4000-8000-000000000501',
       array[(select id from public.contacts where name = 'Default Contact'),
             (select id from public.contacts where name = 'Unaffiliated Contact')])$$,
    '23514', null, 'A stale multi-selection does not overwrite an existing vendor association');
select results_eq(
    $$select vendor_id is null from public.contacts where name = 'Unaffiliated Contact'$$,
    $$values (true)$$, 'Unsafe bulk association rolls back in full');
select results_eq(
    $$select first_name, last_name from public.contacts where name = 'Default Contact'$$,
    $$values ('Default'::text, 'Contact'::text)$$, 'Legacy full names populate separate person fields');
select lives_ok(
    $$insert into public.contacts (company_id, first_name, last_name, job_title, address_line1)
      values ('00000000-0000-4000-8000-000000000001', 'Sample', 'Person', 'Estimator', 'Demo Lane')$$,
    'New contacts can be saved with separate names and CRM fields');
select is_empty(
    $$select column_name from information_schema.columns
      where table_schema = 'public' and table_name = 'project_contacts' and column_name = 'is_primary'$$,
    'External project contacts have no independent primary designation');
update public.projects set status='in_progress' where name='First A Project';
update public.projects set status='abandoned' where name='Second A Project';
insert into public.projects (company_id, customer_id, name, status)
values ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000301', 'Active Project', 'active'),
       ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000301', 'Unclassified Project', null);
select results_eq(
    $$select status from public.list_project_options('00000000-0000-4000-8000-000000000001')$$,
    $$values ('active'::text), ('in_progress'::text), ('abandoned'::text), (null::text)$$,
    'Picker exposes all four status choices in status order');

set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000102';
select is_empty($$select id from public.contacts$$, 'Outside admin cannot see contacts');
select is_empty($$select id from public.project_contacts$$, 'Outside admin cannot see project contact links');
select is_empty(
    $$select status from public.list_project_options('00000000-0000-4000-8000-000000000001')$$,
    'Outside admin cannot access the project options');

reset role;
select * from finish();
rollback;
