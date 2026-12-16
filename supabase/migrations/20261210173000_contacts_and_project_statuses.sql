alter table public.projects drop constraint projects_status_check;
alter table public.projects alter column status drop not null;
alter table public.projects alter column status drop default;
update public.projects set status = null where status = 'inactive';
alter table public.projects add constraint projects_status_check
    check (status in ('active', 'in_progress', 'abandoned'));

create function public.list_project_options(target_company_id uuid)
returns table (id uuid, name text, site_address text, status text)
language sql
stable
security definer
set search_path = ''
as $$
    select project.id, project.name, project.site_address, project.status
    from public.projects project
    where project.company_id = target_company_id
      and crm_private.has_company_role(target_company_id, array['admin', 'reviewer', 'employee'])
    order by case project.status when 'active' then 0 when 'in_progress' then 1
                 when 'abandoned' then 2 else 3 end, project.name, project.id;
$$;
revoke all on function public.list_project_options(uuid) from public, anon, authenticated;
grant execute on function public.list_project_options(uuid) to authenticated;

-- Preserve the established RPC signature for clients that only need names and addresses.
create or replace function public.list_active_projects(target_company_id uuid)
returns table (id uuid, name text, site_address text)
language sql
stable
security definer
set search_path = ''
as $$
    select option.id, option.name, option.site_address
    from public.list_project_options(target_company_id) option;
$$;

create table public.contacts (
    id uuid primary key default gen_random_uuid(),
    company_id uuid not null references public.companies (id),
    name text not null check (btrim(name) <> ''),
    email text,
    phone text,
    contact_type text check (contact_type in ('customer', 'contractor', 'supplier')),
    vendor_id uuid,
    vendor_scope uuid generated always as (
        coalesce(vendor_id, '00000000-0000-0000-0000-000000000000'::uuid)
    ) stored,
    created_at timestamptz not null default now(),
    unique (company_id, id),
    unique (company_id, vendor_id, id),
    unique (company_id, id, vendor_scope),
    foreign key (company_id, vendor_id) references public.suppliers (company_id, id)
);

alter table public.suppliers
    add column primary_contact_id uuid,
    add constraint suppliers_primary_contact_same_vendor
        foreign key (company_id, id, primary_contact_id)
        references public.contacts (company_id, vendor_id, id);

-- Preserve the primary contact details already recorded on vendors.
with migrated as (
    insert into public.contacts (company_id, vendor_id, name, email, phone, contact_type)
    select company_id, id, coalesce(nullif(btrim(contact_name), ''), 'Primary contact'),
           nullif(btrim(email), ''), nullif(btrim(phone), ''),
           case when vendor_type = 'subcontractor' then 'contractor'
                when vendor_type = 'supplier' then 'supplier' end
    from public.suppliers
    where coalesce(nullif(btrim(contact_name), ''), nullif(btrim(email), ''), nullif(btrim(phone), '')) is not null
    returning company_id, vendor_id, id
)
update public.suppliers supplier
set primary_contact_id = migrated.id
from migrated
where supplier.company_id = migrated.company_id and supplier.id = migrated.vendor_id;

create table public.project_contacts (
    id uuid primary key default gen_random_uuid(),
    company_id uuid not null references public.companies (id),
    project_id uuid not null,
    contact_id uuid not null,
    vendor_scope uuid not null,
    is_primary boolean not null default false,
    created_at timestamptz not null default now(),
    unique (company_id, project_id, contact_id),
    foreign key (company_id, project_id) references public.projects (company_id, id),
    foreign key (company_id, contact_id, vendor_scope)
        references public.contacts (company_id, id, vendor_scope) on update cascade
);
create unique index project_contacts_primary_scope_idx
    on public.project_contacts (company_id, project_id, vendor_scope) where is_primary;
create index project_contacts_company_contact_idx on public.project_contacts (company_id, contact_id);

create function crm_private.copy_project_contact_scope()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    select vendor_scope into new.vendor_scope from public.contacts
    where company_id = new.company_id and id = new.contact_id;
    if not found then
        raise foreign_key_violation using message = 'Contact must belong to the same company';
    end if;
    return new;
end;
$$;
revoke all on function crm_private.copy_project_contact_scope() from public, anon, authenticated;
create trigger project_contacts_copy_scope before insert on public.project_contacts
    for each row execute function crm_private.copy_project_contact_scope();

create function public.set_project_primary_contact(
    target_company_id uuid, target_project_id uuid, target_link_id uuid, make_primary boolean
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
    contact_scope uuid;
begin
    if not crm_private.has_company_role(target_company_id, array['admin', 'reviewer']) then
        raise insufficient_privilege using message = 'Project primary contacts require CRM edit access';
    end if;

    -- Serialize changes to primary contacts within a project.
    perform 1 from public.projects
    where company_id = target_company_id and id = target_project_id for update;
    if not found then
        return false;
    end if;

    select vendor_scope into contact_scope from public.project_contacts
    where company_id = target_company_id and project_id = target_project_id and id = target_link_id
    for update;
    if not found then
        return false;
    end if;

    if make_primary then
        update public.project_contacts set is_primary = false
        where company_id = target_company_id and project_id = target_project_id
          and vendor_scope = contact_scope and id <> target_link_id and is_primary;
    end if;

    update public.project_contacts set is_primary = make_primary
    where company_id = target_company_id and project_id = target_project_id and id = target_link_id;
    return true;
end;
$$;
revoke all on function public.set_project_primary_contact(uuid, uuid, uuid, boolean) from public, anon, authenticated;
grant execute on function public.set_project_primary_contact(uuid, uuid, uuid, boolean) to authenticated;

alter table public.contacts enable row level security;
alter table public.project_contacts enable row level security;
revoke all on public.contacts, public.project_contacts from public, anon, authenticated;
grant select on public.contacts, public.project_contacts to authenticated;
grant insert (company_id, name, email, phone, contact_type, vendor_id),
    update (name, email, phone, contact_type, vendor_id) on public.contacts to authenticated;
grant update (primary_contact_id) on public.suppliers to authenticated;
revoke insert (contact_name, email, phone), update (contact_name, email, phone)
    on public.suppliers from authenticated;
grant insert (company_id, project_id, contact_id) on public.project_contacts to authenticated;
grant delete on public.project_contacts to authenticated;

create policy contacts_office_read on public.contacts for select to authenticated
    using (crm_private.has_company_role(company_id, array['admin', 'reviewer']));
create policy contacts_office_insert on public.contacts for insert to authenticated
    with check (crm_private.has_company_role(company_id, array['admin', 'reviewer']));
create policy contacts_office_update on public.contacts for update to authenticated
    using (crm_private.has_company_role(company_id, array['admin', 'reviewer']))
    with check (crm_private.has_company_role(company_id, array['admin', 'reviewer']));

create policy project_contacts_office_read on public.project_contacts for select to authenticated
    using (crm_private.has_company_role(company_id, array['admin', 'reviewer']));
create policy project_contacts_office_insert on public.project_contacts for insert to authenticated
    with check (crm_private.has_company_role(company_id, array['admin', 'reviewer']));
create policy project_contacts_office_delete on public.project_contacts for delete to authenticated
    using (crm_private.has_company_role(company_id, array['admin', 'reviewer']));
