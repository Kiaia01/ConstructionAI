alter table public.suppliers
    add column vendor_type text not null default 'supplier'
        check (vendor_type in ('supplier', 'subcontractor', 'both')),
    add column contact_name text,
    add column email text,
    add column phone text,
    add column business_address text,
    add column mailing_address text;

grant insert (vendor_type, contact_name, email, phone, business_address, mailing_address),
    update (vendor_type, contact_name, email, phone, business_address, mailing_address)
    on public.suppliers to authenticated;

create table public.project_suppliers (
    id uuid primary key default gen_random_uuid(),
    company_id uuid not null references public.companies (id),
    project_id uuid not null,
    supplier_id uuid not null,
    created_at timestamptz not null default now(),
    unique (company_id, project_id, supplier_id),
    foreign key (company_id, project_id) references public.projects (company_id, id),
    foreign key (company_id, supplier_id) references public.suppliers (company_id, id)
);

create index project_suppliers_company_supplier_idx
    on public.project_suppliers (company_id, supplier_id);

alter table public.project_suppliers enable row level security;
revoke all on public.project_suppliers from public, anon, authenticated;
grant select, delete on public.project_suppliers to authenticated;
grant insert (company_id, project_id, supplier_id) on public.project_suppliers to authenticated;

create policy project_suppliers_office_read on public.project_suppliers for select to authenticated
    using (crm_private.has_company_role(company_id, array['admin', 'reviewer']));
create policy project_suppliers_office_insert on public.project_suppliers for insert to authenticated
    with check (crm_private.has_company_role(company_id, array['admin', 'reviewer']));
create policy project_suppliers_office_delete on public.project_suppliers for delete to authenticated
    using (crm_private.has_company_role(company_id, array['admin', 'reviewer']));
