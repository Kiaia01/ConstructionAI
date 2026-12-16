-- The first company and admin membership are provisioned through trusted SQL.
-- Employees may be recorded before an Auth account is created.
create schema crm_private;
revoke all on schema crm_private from public, anon, authenticated;
grant usage on schema crm_private to authenticated;

create table public.companies (
    id uuid primary key default gen_random_uuid(),
    name text not null check (btrim(name) <> ''),
    status text not null default 'active' check (status in ('active', 'inactive')),
    created_at timestamptz not null default now()
);

create table public.employees (
    id uuid primary key default gen_random_uuid(),
    company_id uuid not null references public.companies (id),
    display_name text not null check (btrim(display_name) <> ''),
    work_email text,
    status text not null default 'active' check (status in ('active', 'inactive')),
    created_at timestamptz not null default now(),
    unique (company_id, id)
);

create table public.company_memberships (
    company_id uuid not null references public.companies (id),
    auth_user_id uuid not null references auth.users (id),
    employee_id uuid,
    role text not null check (role in ('admin', 'reviewer', 'employee')),
    status text not null default 'active' check (status in ('active', 'inactive')),
    created_at timestamptz not null default now(),
    primary key (company_id, auth_user_id),
    unique (company_id, employee_id),
    foreign key (company_id, employee_id) references public.employees (company_id, id),
    check (role <> 'employee' or employee_id is not null)
);

create table public.customers (
    id uuid primary key default gen_random_uuid(),
    company_id uuid not null references public.companies (id),
    name text not null check (btrim(name) <> ''),
    contact_name text,
    email text,
    phone text,
    status text not null default 'active' check (status in ('active', 'inactive')),
    created_at timestamptz not null default now(),
    unique (company_id, id)
);

create table public.projects (
    id uuid primary key default gen_random_uuid(),
    company_id uuid not null references public.companies (id),
    customer_id uuid not null,
    owner_employee_id uuid,
    name text not null check (btrim(name) <> ''),
    site_address text,
    status text not null default 'active' check (status in ('active', 'inactive')),
    created_at timestamptz not null default now(),
    unique (company_id, id),
    foreign key (company_id, customer_id) references public.customers (company_id, id),
    foreign key (company_id, owner_employee_id) references public.employees (company_id, id)
);

create table public.suppliers (
    id uuid primary key default gen_random_uuid(),
    company_id uuid not null references public.companies (id),
    name text not null check (btrim(name) <> ''),
    status text not null default 'active' check (status in ('active', 'inactive')),
    created_at timestamptz not null default now(),
    unique (company_id, id)
);

create table public.supplier_accounts (
    id uuid primary key default gen_random_uuid(),
    company_id uuid not null references public.companies (id),
    supplier_id uuid not null,
    account_label text not null check (btrim(account_label) <> ''),
    external_account_ref text,
    status text not null default 'active' check (status in ('active', 'inactive')),
    created_at timestamptz not null default now(),
    unique (company_id, id),
    foreign key (company_id, supplier_id) references public.suppliers (company_id, id)
);

create table public.project_aliases (
    id uuid primary key default gen_random_uuid(),
    company_id uuid not null references public.companies (id),
    supplier_account_id uuid not null,
    project_id uuid not null,
    alias_text text not null,
    normalized_alias text generated always as (
        lower(btrim(regexp_replace(alias_text, '[[:space:]]+', ' ', 'g')))
    ) stored,
    status text not null default 'pending' check (status in ('pending', 'approved', 'archived')),
    approved_by uuid,
    approved_at timestamptz,
    created_at timestamptz not null default now(),
    foreign key (company_id, supplier_account_id) references public.supplier_accounts (company_id, id),
    foreign key (company_id, project_id) references public.projects (company_id, id),
    foreign key (company_id, approved_by) references public.company_memberships (company_id, auth_user_id),
    check (normalized_alias <> ''),
    check ((approved_by is null) = (approved_at is null)),
    check (status <> 'approved' or approved_by is not null),
    check (status <> 'pending' or approved_by is null)
);

create unique index project_aliases_approved_match_idx
    on public.project_aliases (company_id, supplier_account_id, normalized_alias)
    where status = 'approved';
create index project_aliases_company_idx on public.project_aliases (company_id);
create index projects_active_company_name_idx on public.projects (company_id, name)
    where status = 'active';

-- Read membership without recursively invoking its own RLS policy.
create function crm_private.has_company_role(target_company_id uuid, allowed_roles text[])
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1
        from public.company_memberships membership
        join public.companies company on company.id = membership.company_id
        left join public.employees employee
            on employee.company_id = membership.company_id and employee.id = membership.employee_id
        where membership.company_id = target_company_id
          and membership.auth_user_id = (select auth.uid())
          and membership.status = 'active'
          and company.status = 'active'
          and membership.role = any (allowed_roles)
          and (membership.employee_id is null or employee.status = 'active')
    );
$$;
revoke all on function crm_private.has_company_role(uuid, text[]) from public, anon, authenticated;
grant execute on function crm_private.has_company_role(uuid, text[]) to authenticated;

-- Expose only the fields needed for receipt assignment.
create function public.list_active_projects(target_company_id uuid)
returns table (id uuid, name text, site_address text)
language sql
stable
security definer
set search_path = ''
as $$
    select project.id, project.name, project.site_address
    from public.projects project
    where project.company_id = target_company_id
      and project.status = 'active'
      and crm_private.has_company_role(target_company_id, array['admin', 'reviewer', 'employee'])
    order by project.name, project.id;
$$;
revoke all on function public.list_active_projects(uuid) from public, anon, authenticated;
grant execute on function public.list_active_projects(uuid) to authenticated;

-- Approval is a separate operation so general editing cannot set approval metadata.
create function public.approve_project_alias(target_company_id uuid, target_alias_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not crm_private.has_company_role(target_company_id, array['admin']) then
        raise insufficient_privilege using message = 'Alias approval requires a company admin';
    end if;

    update public.project_aliases
    set status = 'approved', approved_by = (select auth.uid()), approved_at = now()
    where company_id = target_company_id and id = target_alias_id and status = 'pending';

    return found;
end;
$$;
revoke all on function public.approve_project_alias(uuid, uuid) from public, anon, authenticated;
grant execute on function public.approve_project_alias(uuid, uuid) to authenticated;

create function public.archive_project_alias(target_company_id uuid, target_alias_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not crm_private.has_company_role(target_company_id, array['admin']) then
        raise insufficient_privilege using message = 'Alias archiving requires a company admin';
    end if;

    update public.project_aliases
    set status = 'archived'
    where company_id = target_company_id and id = target_alias_id and status <> 'archived';

    return found;
end;
$$;
revoke all on function public.archive_project_alias(uuid, uuid) from public, anon, authenticated;
grant execute on function public.archive_project_alias(uuid, uuid) to authenticated;

-- Override broad default grants. Tenant keys and record IDs are immutable via the API.
revoke all on table public.companies, public.company_memberships, public.employees,
    public.customers, public.projects, public.suppliers, public.supplier_accounts,
    public.project_aliases from public, anon, authenticated;

grant select on table public.companies, public.company_memberships, public.employees,
    public.customers, public.projects, public.suppliers, public.supplier_accounts,
    public.project_aliases to authenticated;
grant update (name) on public.companies to authenticated;
grant insert (company_id, auth_user_id, employee_id, role, status),
    update (employee_id, role, status) on public.company_memberships to authenticated;
grant insert (company_id, display_name, work_email, status),
    update (display_name, work_email, status) on public.employees to authenticated;
grant insert (company_id, name, contact_name, email, phone, status),
    update (name, contact_name, email, phone, status) on public.customers to authenticated;
grant insert (company_id, customer_id, owner_employee_id, name, site_address, status),
    update (customer_id, owner_employee_id, name, site_address, status) on public.projects to authenticated;
grant insert (company_id, name, status),
    update (name, status) on public.suppliers to authenticated;
grant insert (company_id, supplier_id, account_label, external_account_ref, status),
    update (supplier_id, account_label, external_account_ref, status) on public.supplier_accounts to authenticated;
grant insert (company_id, supplier_account_id, project_id, alias_text),
    update (supplier_account_id, project_id, alias_text) on public.project_aliases to authenticated;

alter table public.companies enable row level security;
alter table public.company_memberships enable row level security;
alter table public.employees enable row level security;
alter table public.customers enable row level security;
alter table public.projects enable row level security;
alter table public.suppliers enable row level security;
alter table public.supplier_accounts enable row level security;
alter table public.project_aliases enable row level security;

create policy companies_read on public.companies for select to authenticated
    using (crm_private.has_company_role(id, array['admin', 'reviewer', 'employee']));
create policy companies_admin_update on public.companies for update to authenticated
    using (crm_private.has_company_role(id, array['admin']))
    with check (crm_private.has_company_role(id, array['admin']));

create policy memberships_admin_read on public.company_memberships for select to authenticated
    using (crm_private.has_company_role(company_id, array['admin']));
create policy memberships_admin_insert on public.company_memberships for insert to authenticated
    with check (crm_private.has_company_role(company_id, array['admin']));
create policy memberships_admin_update on public.company_memberships for update to authenticated
    using (crm_private.has_company_role(company_id, array['admin']) and auth_user_id <> (select auth.uid()))
    with check (crm_private.has_company_role(company_id, array['admin']) and auth_user_id <> (select auth.uid()));

create policy employees_office_read on public.employees for select to authenticated
    using (crm_private.has_company_role(company_id, array['admin', 'reviewer']));
create policy employees_admin_insert on public.employees for insert to authenticated
    with check (crm_private.has_company_role(company_id, array['admin']));
create policy employees_admin_update on public.employees for update to authenticated
    using (crm_private.has_company_role(company_id, array['admin']))
    with check (crm_private.has_company_role(company_id, array['admin']));

do $$
declare
    table_name text;
    office_check constant text :=
        'crm_private.has_company_role(company_id, array[''admin'', ''reviewer''])';
begin
    foreach table_name in array array['customers', 'projects', 'suppliers', 'supplier_accounts']
    loop
        execute format('create policy office_read on public.%I for select to authenticated using (%s)',
            table_name, office_check);
        execute format('create policy office_insert on public.%I for insert to authenticated with check (%s)',
            table_name, office_check);
        execute format('create policy office_update on public.%I for update to authenticated using (%s) with check (%s)',
            table_name, office_check, office_check);
    end loop;
end;
$$;

create policy aliases_office_read on public.project_aliases for select to authenticated
    using (crm_private.has_company_role(company_id, array['admin', 'reviewer']));
create policy aliases_office_insert_pending on public.project_aliases for insert to authenticated
    with check (status = 'pending' and crm_private.has_company_role(company_id, array['admin', 'reviewer']));
create policy aliases_office_update_pending on public.project_aliases for update to authenticated
    using (status = 'pending' and crm_private.has_company_role(company_id, array['admin', 'reviewer']))
    with check (status = 'pending' and crm_private.has_company_role(company_id, array['admin', 'reviewer']));
