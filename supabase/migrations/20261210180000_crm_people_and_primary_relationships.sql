alter table public.contacts
    add column first_name text,
    add column last_name text,
    add column job_title text,
    add column address_line1 text,
    add column address_line2 text,
    add column city text,
    add column region text,
    add column postal_code text,
    add column country text,
    add column customer_id uuid,
    add constraint contacts_customer_same_company foreign key (company_id, customer_id)
        references public.customers (company_id, id),
    add constraint contacts_customer_identity unique (company_id, customer_id, id);

alter table public.employees
    add column first_name text,
    add column last_name text,
    add column job_title text,
    add column work_phone text;

update public.contacts set first_name = split_part(btrim(name), ' ', 1),
    last_name = nullif(ltrim(substr(btrim(name), length(split_part(btrim(name), ' ', 1)) + 1)), '');
update public.employees set first_name = split_part(btrim(display_name), ' ', 1),
    last_name = nullif(ltrim(substr(btrim(display_name), length(split_part(btrim(display_name), ' ', 1)) + 1)), '');

alter table public.contacts alter column first_name set not null,
    add constraint contacts_first_name_present check (btrim(first_name) <> '');
alter table public.employees alter column first_name set not null,
    add constraint employees_first_name_present check (btrim(first_name) <> '');

-- Maintain the existing display columns for sorting, API consumers, and old inserts.
create function crm_private.sync_person_name()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
    full_name text;
    previous_full_name text;
    use_full_name boolean;
begin
    if tg_table_name = 'contacts' then
        full_name := new.name;
        if tg_op = 'UPDATE' then previous_full_name := old.name; end if;
    else
        full_name := new.display_name;
        if tg_op = 'UPDATE' then previous_full_name := old.display_name; end if;
    end if;
    use_full_name := new.first_name is null;
    if tg_op = 'UPDATE' then
        use_full_name := use_full_name or (
            full_name is distinct from previous_full_name
            and new.first_name is not distinct from old.first_name and new.last_name is not distinct from old.last_name
        );
    end if;
    if use_full_name then
        new.first_name := split_part(btrim(full_name), ' ', 1);
        new.last_name := nullif(ltrim(substr(btrim(full_name), length(new.first_name) + 1)), '');
    end if;
    full_name := concat_ws(' ', btrim(new.first_name), nullif(btrim(new.last_name), ''));
    if tg_table_name = 'contacts' then
        new.name := full_name;
    else
        new.display_name := full_name;
    end if;
    return new;
end;
$$;
revoke all on function crm_private.sync_person_name() from public, anon, authenticated;
create trigger contacts_sync_name before insert or update of name, first_name, last_name on public.contacts
    for each row execute function crm_private.sync_person_name();
create trigger employees_sync_name before insert or update of display_name, first_name, last_name on public.employees
    for each row execute function crm_private.sync_person_name();

alter table public.customers add column primary_contact_id uuid,
    add constraint customers_primary_contact_same_customer
        foreign key (company_id, id, primary_contact_id)
        references public.contacts (company_id, customer_id, id);

with migrated as (
    insert into public.contacts (company_id, customer_id, name, email, phone, contact_type)
    select company_id, id, coalesce(nullif(btrim(contact_name), ''), 'Primary contact'),
           nullif(btrim(email), ''), nullif(btrim(phone), ''), 'customer'
    from public.customers
    where coalesce(nullif(btrim(contact_name), ''), nullif(btrim(email), ''), nullif(btrim(phone), '')) is not null
    returning company_id, customer_id, id
)
update public.customers customer set primary_contact_id = migrated.id
from migrated where customer.company_id = migrated.company_id and customer.id = migrated.customer_id;

alter table public.suppliers
    add column trade text check (trade in ('plumbing', 'hvac', 'electrical', 'general_construction', 'other')),
    add column business_phone text,
    add column business_email text,
    add column business_address_line2 text,
    add column business_city text,
    add column business_region text,
    add column business_postal_code text,
    add column business_country text,
    add column mailing_address_line2 text,
    add column mailing_city text,
    add column mailing_region text,
    add column mailing_postal_code text,
    add column mailing_country text,
    add constraint suppliers_trade_applies_to_subcontractors check (trade is null or vendor_type <> 'supplier');

-- Project contact links remain. The existing owner_employee_id is the only project primary.
drop function public.set_project_primary_contact(uuid, uuid, uuid, boolean);
drop trigger project_contacts_copy_scope on public.project_contacts;
drop function crm_private.copy_project_contact_scope();
alter table public.project_contacts drop column is_primary, drop column vendor_scope;
alter table public.project_contacts
    add constraint project_contacts_contact_same_company foreign key (company_id, contact_id)
    references public.contacts (company_id, id);
alter table public.contacts drop column vendor_scope;

grant insert (first_name, last_name, job_title, address_line1, address_line2, city, region, postal_code, country, customer_id),
    update (first_name, last_name, job_title, address_line1, address_line2, city, region, postal_code, country, customer_id)
    on public.contacts to authenticated;
grant insert (first_name, last_name, job_title, work_phone),
    update (first_name, last_name, job_title, work_phone) on public.employees to authenticated;
grant update (primary_contact_id) on public.customers to authenticated;
grant insert (trade, business_phone, business_email, business_address_line2, business_city, business_region,
              business_postal_code, business_country, mailing_address_line2, mailing_city, mailing_region,
              mailing_postal_code, mailing_country),
    update (trade, business_phone, business_email, business_address_line2, business_city, business_region,
            business_postal_code, business_country, mailing_address_line2, mailing_city, mailing_region,
            mailing_postal_code, mailing_country) on public.suppliers to authenticated;

-- Link existing contacts atomically without reassigning any contact from another organization.
create function public.associate_crm_contacts(
    target_company_id uuid, organization_kind text, organization_id uuid, contact_ids uuid[]
)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
    updated bigint;
begin
    if cardinality(contact_ids) is null or cardinality(contact_ids) = 0 then
        raise check_violation using message = 'Select at least one contact';
    end if;
    if organization_kind = 'customer' then
        update public.contacts set customer_id = organization_id
        where company_id = target_company_id and id = any(contact_ids) and customer_id is null;
    elsif organization_kind = 'vendor' then
        update public.contacts set vendor_id = organization_id
        where company_id = target_company_id and id = any(contact_ids) and vendor_id is null;
    else
        raise check_violation using message = 'Invalid contact association';
    end if;
    get diagnostics updated = row_count;
    if updated <> cardinality(contact_ids) then
        raise check_violation using message = 'A selected contact is unavailable or already associated';
    end if;
end;
$$;
revoke all on function public.associate_crm_contacts(uuid, text, uuid, uuid[]) from public, anon, authenticated;
grant execute on function public.associate_crm_contacts(uuid, text, uuid, uuid[]) to authenticated;
