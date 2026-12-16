from __future__ import annotations

import hmac
import html
import os
import secrets
import threading
import time
from dataclasses import dataclass
from http.cookies import SimpleCookie
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlencode, urlsplit
from uuid import UUID

from dotenv import load_dotenv

from app.services.crm_service import CRMError, CRMService


@dataclass(frozen=True)
class Field:
    key: str
    label: str
    kind: str = "text"
    required: bool = False
    relation: str = ""
    in_directory: bool = True


@dataclass(frozen=True)
class Resource:
    title: str
    singular: str
    fields: tuple[Field, ...]
    display_key: str = "name"


@dataclass(frozen=True)
class Address:
    label: str
    fields: tuple[Field, ...]


def address_fields(prefix: str, line1: str) -> tuple[Field, ...]:
    return (
        Field(line1, "Street address", in_directory=False),
        *(Field(f"{prefix}{suffix}", label, in_directory=False) for suffix, label in (
            ("address_line2", "Address line 2"), ("city", "City"), ("region", "State / region"),
            ("postal_code", "Postal code"), ("country", "Country"),
        )),
    )


ADDRESS_GROUPS = {
    "contacts": (Address("Mailing address", address_fields("", "address_line1")),),
    "suppliers": (
        Address("Business address", address_fields("business_", "business_address")),
        Address("Mailing address", address_fields("mailing_", "mailing_address")),
    ),
}


def address_keys(table: str) -> set[str]:
    return {field.key for group in ADDRESS_GROUPS.get(table, ()) for field in group.fields}


def address_lines(record: dict, group: Address) -> list[str]:
    street, unit, city, region, postal, country = (record.get(field.key) for field in group.fields)
    town = ", ".join(value for value in (city, region) if value)
    locality = " ".join(value for value in (town, postal) if value)
    return [value for value in (street, unit, locality, country) if value]


RESOURCES = {
    "customers": Resource("Customers", "customer", (
        Field("name", "Customer name", required=True),
    )),
    "projects": Resource("Projects", "project", (
        Field("name", "Project name", required=True),
        Field("customer_id", "Customer", required=True, relation="customers"),
        Field("site_address", "Site address"),
    )),
    "employees": Resource("Employees", "employee", (
        Field("first_name", "First name", required=True),
        Field("last_name", "Last name", in_directory=False),
        Field("job_title", "Job title"),
        Field("work_email", "Work email", "email"),
        Field("work_phone", "Work phone", "tel"),
    ), "display_name"),
    "suppliers": Resource("Vendors", "vendor", (
        Field("name", "Business name", required=True),
        Field("vendor_type", "Type", required=True),
        Field("trade", "Trade"),
        Field("business_phone", "Business phone", "tel", in_directory=False),
        Field("business_email", "Business email", "email", in_directory=False),
        *(field for group in ADDRESS_GROUPS["suppliers"] for field in group.fields),
    )),
    "contacts": Resource("Contacts", "contact", (
        Field("first_name", "First name", required=True),
        Field("last_name", "Last name", in_directory=False),
        Field("contact_type", "Type"),
        Field("job_title", "Job title", in_directory=False),
        Field("email", "Email", "email"),
        Field("phone", "Phone", "tel"),
        *ADDRESS_GROUPS["contacts"][0].fields,
    )),
    "supplier_accounts": Resource("Supplier accounts", "supplier account", (
        Field("account_label", "Account label", required=True),
        Field("supplier_id", "Vendor", required=True, relation="suppliers"),
        Field("external_account_ref", "External account reference"),
    ), "account_label"),
}
STATUS = Field("status", "Status", required=True)
PROJECT_STATUS = Field("status", "Status")
PROJECT_STATUSES = {"active": "Active", "in_progress": "In Progress", "abandoned": "Abandoned", "": "Blank"}
RECORD_STATUSES = {"active": "Active", "inactive": "Inactive"}
CONTACT_TYPES = {"customer": "Customer", "contractor": "Contractor", "supplier": "Supplier", "": "Blank"}
VENDOR_TYPES = {"supplier": "Supplier", "subcontractor": "Subcontractor", "both": "Supplier and subcontractor"}
TRADES = {"": "Blank", "plumbing": "Plumbing", "hvac": "HVAC", "electrical": "Electrical",
          "general_construction": "General Construction", "other": "Other"}
PROJECT_LINKS = {
    ("projects", "contacts"): ("project_contacts", "contacts", "project_id", "contact_id"),
    ("contacts", "projects"): ("project_contacts", "projects", "contact_id", "project_id"),
    ("projects", "vendors"): ("project_suppliers", "suppliers", "project_id", "supplier_id"),
    ("suppliers", "projects"): ("project_suppliers", "projects", "supplier_id", "project_id"),
}
ASSETS = {
    "/crm.css": ("crm.css", "text/css; charset=utf-8"),
    "/crm-picker.js": ("crm-picker.js", "text/javascript; charset=utf-8"),
}
COOKIE = "construction_crm"


def fields_for(table: str) -> tuple[Field, ...]:
    resource = RESOURCES[table]
    if table == "contacts":
        return resource.fields
    return (*resource.fields, PROJECT_STATUS if table == "projects" else STATUS)


def status_options_for(table: str) -> dict[str, str]:
    return PROJECT_STATUSES if table == "projects" else RECORD_STATUSES


@dataclass(frozen=True)
class Session:
    csrf: str
    expires: float
    token: str = ""
    user_id: str = ""
    email: str = ""


class CRMServer(ThreadingHTTPServer):
    def __init__(self, address, service: CRMService) -> None:
        super().__init__(address, Handler)
        self.service = service
        self.sessions: dict[str, Session] = {}
        self.lock = threading.Lock()

    def new_session(self, *, auth: dict | None = None) -> tuple[str, Session]:
        auth = auth or {}
        user = auth.get("user", {})
        key = secrets.token_urlsafe(32)
        session = Session(secrets.token_urlsafe(32), time.monotonic() + min(auth.get("expires_in", 600), 3600),
                          auth.get("access_token", ""), user.get("id", ""), user.get("email", ""))
        with self.lock:
            now = time.monotonic()
            self.sessions = {key: item for key, item in self.sessions.items() if item.expires > now}
            self.sessions[key] = session
        return key, session


def esc(value: object) -> str:
    return html.escape(str(value if value is not None else ""), quote=True)


def link(table: str, company: str, **params) -> str:
    return f"/crm/{table}?" + urlencode({"company": company, **params})


def valid_id(value: str) -> str:
    try:
        return str(UUID(value))
    except ValueError as exc:
        raise CRMError(400, "Invalid record or company ID.") from exc


def field_input(field: Field, value, options: list[tuple[str, str]] | None = None, *, name: str | None = None) -> str:
    required = " required" if field.required else ""
    attrs = f'id="{field.key}" name="{name or field.key}" aria-labelledby="label-{field.key}"{required}'
    if options is not None:
        choices = "".join(
            f'<option value="{esc(key)}"{" selected" if key == value else ""}>{esc(label)}</option>'
            for key, label in options
        )
        control = f'<select {attrs}>{choices}</select>'
    elif field.kind == "textarea":
        control = f'<textarea {attrs} rows="3" maxlength="300">{esc(value)}</textarea>'
    else:
        control = f'<input {attrs} type="{field.kind}" value="{esc(value)}" maxlength="300">'
    return f'<label for="{field.key}"><span id="label-{field.key}">{field.label}</span>{control}</label>'


def layout(title: str, body: str, sidebar: str = "", message: str = "", error: bool = False) -> str:
    notice = ""
    if message:
        notice = f'<p class="notice {"error" if error else ""}" role="{"alert" if error else "status"}">{esc(message)}</p>'
    return f'''<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{esc(title)} · Construction AI</title><link rel="stylesheet" href="/crm.css">
<script src="/crm-picker.js" defer></script></head>
<body><a class="skip" href="#main">Skip to content</a>{sidebar}
<main id="main" class="{'workspace' if sidebar else 'standalone'}">{notice}{body}</main></body></html>'''


def sidebar(table, company, companies, session, vendor_type=""):
    menu = []
    for key, item in RESOURCES.items():
        if key == "suppliers":
            for kind, title in (("supplier", "Suppliers"), ("subcontractor", "Subcontractors")):
                active = table == key and vendor_type == kind
                menu.append(f'<a href="{esc(link(key, company["id"], type=kind))}"'
                            f'{" aria-current=page" if active else ""}>{title}</a>')
        else:
            menu.append(f'<a href="{esc(link(key, company["id"]))}"'
                        f'{" aria-current=page" if key == table else ""}>{item.title}</a>')
    options = "".join(
        f'<option value="{esc(item["id"])}"{" selected" if item["id"] == company["id"] else ""}>{esc(item["name"])}</option>'
        for item in companies
    )
    switch = f'''<form class="company-switch" action="/crm/{table}">
<label for="company">Company</label><div><select id="company" name="company">{options}</select>
<button type="submit">Switch</button></div></form>''' if len(companies) > 1 else f'<p class="company">{esc(company["name"])}</p>'
    return f'''<aside class="sidebar"><a class="brand" href="/">Construction AI</a>{switch}
<nav aria-label="CRM sections">{"".join(menu)}</nav><form method="post" action="/logout" class="signout">
<input type="hidden" name="csrf" value="{esc(session.csrf)}"><p>{esc(session.email)}</p>
<button type="submit">Sign out</button></form></aside>'''


class Handler(BaseHTTPRequestHandler):
    server: CRMServer

    def log_message(self, format, *args):
        # Request URLs can contain customer search terms.
        pass

    def send_page(self, body: str, status=200, cookie=None, content_type="text/html; charset=utf-8"):
        payload = body.encode()
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy", "default-src 'none'; style-src 'self'; script-src 'self'; connect-src 'self'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'")
        if cookie is not None:
            self.set_cookie(cookie)
        self.end_headers()
        self.wfile.write(payload)

    def set_cookie(self, value: str):
        age = "; Max-Age=0" if not value else ""
        self.send_header("Set-Cookie", f"{COOKIE}={value}; Path=/; HttpOnly; SameSite=Strict{age}")

    def redirect(self, location: str, cookie=None):
        self.send_response(303)
        self.send_header("Location", location)
        self.send_header("Cache-Control", "no-store")
        if cookie is not None:
            self.set_cookie(cookie)
        self.end_headers()

    def current_session(self):
        cookie = SimpleCookie()
        cookie.load(self.headers.get("Cookie", ""))
        key = cookie[COOKIE].value if COOKIE in cookie else ""
        with self.server.lock:
            session = self.server.sessions.get(key)
            if session and session.expires <= time.monotonic():
                self.server.sessions.pop(key, None)
                session = None
        return key, session

    def login_page(self, message="", status=200):
        key, session = self.server.new_session()
        self.send_page(layout("Sign in", f'''
<a class="brand login-brand" href="/">Construction AI</a><section class="panel login">
<h1>Sign in</h1><p class="muted">Use your company’s CRM account.</p>
<form method="post" action="/login" class="fields">
<input type="hidden" name="csrf" value="{esc(session.csrf)}">
<label>Email<input name="email" type="email" autocomplete="username" required></label>
<label>Password<input name="password" type="password" autocomplete="current-password" required></label>
<button class="primary">Sign in</button></form></section>''', message=message, error=bool(message)), status, key)

    def route(self):
        path = urlsplit(self.path)
        query = {key: values[0] for key, values in parse_qs(path.query).items()}
        return path.path, query

    def do_GET(self):
        path, query = self.route()
        if path in ASSETS:
            filename, content_type = ASSETS[path]
            self.send_page(Path(__file__).with_name(filename).read_text(encoding="utf-8"), content_type=content_type)
            return
        _, session = self.current_session()
        if not session or not session.token:
            self.login_page()
            return
        if path == "/":
            self.redirect("/crm/customers")
            return
        table = path.removeprefix("/crm/")
        if not path.startswith("/crm/") or table not in RESOURCES:
            self.show_error(CRMError(404, "This page was not found."))
            return
        try:
            self.render_resource(table, query, session)
        except CRMError as exc:
            self.show_error(exc)

    def do_POST(self):
        path, _ = self.route()
        key, session = self.current_session()
        table = path.removeprefix("/crm/")
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 < size <= 16384:
                raise CRMError(400, "The form is empty or too large.")
            submitted = parse_qs(self.rfile.read(size).decode(), keep_blank_values=True, max_num_fields=100)
            form = {name: values[0] for name, values in submitted.items()}
            csrf = form.get("csrf", "")
            if not session or not csrf.isascii() or not hmac.compare_digest(session.csrf, csrf):
                raise CRMError(403, "The form expired. Reload the page and try again.")
            if path == "/login":
                auth = self.server.service.sign_in(form.get("email", "").strip(), form.get("password", ""))
                new_key, _ = self.server.new_session(auth=auth)
                self.discard_session(key)
                self.redirect("/crm/customers", new_key)
                return
            if not session.token:
                raise CRMError(401, "Please sign in.")
            if path == "/logout":
                self.discard_session(key)
                self.redirect("/", "")
                return
            if not path.startswith("/crm/") or table not in RESOURCES:
                raise CRMError(404, "This page was not found.")
            company = valid_id(form.get("company", ""))
            record = valid_id(form["record"]) if form.get("record") else None
            if form.get("association"):
                selected = list(dict.fromkeys(valid_id(value) for value in submitted.get("related", []) if value))
                self.change_association(table, company, record, session, form, selected)
                self.redirect(link(table, company, view=record, saved="1"))
                return
            values = self.form_values(table, form)
            self.server.service.save(table, session.token, company, values, record)
            filters = {"type": form["directory_type"]} if table == "suppliers" and form.get("directory_type") else {}
            self.redirect(link(table, company, saved="1", **filters))
        except (ValueError, UnicodeError):
            self.show_error(CRMError(400, "The form could not be read."))
        except CRMError as exc:
            if path == "/login":
                self.login_page(str(exc), exc.status)
            elif session and session.token and table in RESOURCES and "form" in locals() and exc.status in {400, 403, 409, 422}:
                try:
                    target = {"view": form["record"]} if form.get("association") and form.get("record") else {
                        "edit": form.get("record") or "new", "type": form.get("directory_type", "")
                    }
                    self.render_resource(table, {"company": form.get("company", ""), **target},
                                         session, form=form, error=exc)
                except CRMError as render_error:
                    self.show_error(render_error)
            else:
                self.show_error(exc)

    def discard_session(self, key: str):
        with self.server.lock:
            self.server.sessions.pop(key, None)

    def show_error(self, exc: CRMError):
        if exc.status == 401:
            key, _ = self.current_session()
            self.discard_session(key)
            self.login_page(str(exc), 401)
        else:
            self.send_page(layout("CRM", '<h1>CRM</h1><a href="/">Return to CRM</a>',
                                  message=str(exc), error=True), exc.status)

    @staticmethod
    def form_values(table, form):
        values = {}
        for field in fields_for(table):
            value = form.get(field.key, "").strip()
            if field.required and not value:
                raise CRMError(400, f"{field.label} is required.")
            if len(value) > 300:
                raise CRMError(400, f"{field.label} must be 300 characters or fewer.")
            if field.relation and value:
                value = valid_id(value)
            values[field.key] = value or None
        if table != "contacts" and (values["status"] or "") not in status_options_for(table):
            raise CRMError(400, "Choose a valid status.")
        if table == "contacts" and (values["contact_type"] or "") not in CONTACT_TYPES:
            raise CRMError(400, "Choose a valid contact type.")
        if table == "suppliers":
            if values["vendor_type"] not in VENDOR_TYPES or (values["trade"] or "") not in TRADES:
                raise CRMError(400, "Choose a valid vendor type and trade.")
            if values["vendor_type"] == "supplier" and values["trade"]:
                raise CRMError(400, "Select Subcontractor or Both to assign a trade.")
        return values

    def change_association(self, table, company, record, session, form, selected):
        if not record:
            raise CRMError(400, "Save the record before linking it.")
        service = self.server.service
        action, category = form["association"], form.get("category")
        if category == "employee" and table == "projects" and action in {"set", "clear"}:
            if action == "set" and len(selected) != 1:
                raise CRMError(400, "Select one employee.")
            employee = selected[0] if action == "set" else None
            if employee and not service.rows("employees", session.token, company_id=f"eq.{company}",
                                             id=f"eq.{employee}", status="eq.active"):
                raise CRMError(400, "Choose an active employee in this company.")
            service.save(table, session.token, company, {"owner_employee_id": employee}, record)
            return
        if category == "organization_contacts" and table in {"suppliers", "customers"}:
            key = "customer_id" if table == "customers" else "vendor_id"
            if action == "add" and selected:
                service.rpc("associate_crm_contacts", session.token, target_company_id=company,
                            organization_kind="customer" if table == "customers" else "vendor",
                            organization_id=record, contact_ids=selected)
                return
            if action in {"primary", "clear"}:
                contact = valid_id(form.get("association_id", "")) if action == "primary" else None
                service.save(table, session.token, company, {"primary_contact_id": contact}, record)
                return
            if action == "remove":
                contact = valid_id(form.get("association_id", ""))
                service.request("/rest/v1/contacts", token=session.token, method="PATCH",
                                params={"company_id": f"eq.{company}", "id": f"eq.{contact}", key: f"eq.{record}"},
                                body={key: None})
                return
        relationship = PROJECT_LINKS.get((table, category))
        if relationship:
            junction, _, own_key, other_key = relationship
            if action == "add" and selected:
                service.request(f"/rest/v1/{junction}", token=session.token, method="POST",
                                body=[{"company_id": company, own_key: record, other_key: item} for item in selected])
                return
            if action == "remove":
                service.unlink(junction, session.token, company, valid_id(form.get("association_id", "")),
                               {own_key: f"eq.{record}"})
                return
        raise CRMError(400, "Select at least one available record.")

    def render_resource(self, table, query, session, *, form=None, error=None):
        service = self.server.service
        resource = RESOURCES[table]
        companies = sorted(service.rows("companies", session.token), key=lambda row: row["name"].casefold())
        if not companies:
            body = f'''<a class="brand login-brand" href="/">Construction AI</a>
<section class="panel"><h1>No CRM company available</h1>
<p>Ask your administrator to activate your company membership.</p>
<form method="post" action="/logout"><input type="hidden" name="csrf" value="{esc(session.csrf)}">
<button>Sign out</button></form></section>'''
            self.send_page(layout("CRM", body), 403)
            return
        company_id = valid_id(query["company"]) if query.get("company") else companies[0]["id"]
        company = next((row for row in companies if row["id"] == company_id), None)
        if company is None:
            raise CRMError(404, "This company is unavailable.")
        tenant = {"company_id": f"eq.{company_id}"}
        can_edit = table != "employees" or bool(service.rows(
            "company_memberships", session.token, **tenant, auth_user_id=f"eq.{session.user_id}",
            role="eq.admin", status="eq.active", order="auth_user_id",
        ))
        edit, view = query.get("edit", ""), query.get("view", "")
        selected = edit or view
        record_id = valid_id(selected) if selected and edit != "new" else None
        records = service.rows(table, session.token, **tenant,
                               **({"id": f"eq.{record_id}"} if record_id else {})) if edit != "new" else []
        records.sort(key=lambda row: row[resource.display_key].casefold())
        relations = {}
        for field in resource.fields:
            if field.relation:
                name_key = RESOURCES[field.relation].display_key
                relations[field.key] = {
                    row["id"]: (row[name_key], row["status"])
                    for row in service.rows(field.relation, session.token, **tenant)
                }
        if edit and not can_edit:
            raise CRMError(403, "Only a company admin can manage employees.")
        if record_id and not records:
            raise CRMError(404, "This record is unavailable.")
        record = records[0] if record_id else None
        if edit:
            values = form if not (form or {}).get("association") else None
            body = self.editor(table, company_id, session, record, relations, values, query.get("type", ""))
        elif view:
            body = self.detail(table, company_id, record, relations, can_edit, session)
        else:
            body = self.directory(table, company_id, records, relations, query, can_edit, session)
        if record and view:
            body += self.record_links(table, company_id, session, record, query)
        message = str(error) if error else "Record saved." if query.get("saved") == "1" else ""
        self.send_page(layout(resource.title, body, sidebar(table, company, companies, session, query.get("type", "")), message, bool(error)),
                       error.status if error else 200)

    def editor(self, table, company, session, record, relations, form, directory_type):
        resource = RESOURCES[table]
        defaults = {"status": "" if table == "projects" else "active",
                    "vendor_type": directory_type if directory_type in VENDOR_TYPES else "supplier"}
        values = form if form is not None else record or defaults
        controls = []
        grouped_keys = address_keys(table)
        for field in fields_for(table):
            if field.key in grouped_keys:
                continue
            value = values.get(field.key) or ""
            options = None
            if field.relation:
                options = [("", f"Select {field.label.lower()}" if field.required else "Unassigned")]
                options.extend(
                    (key, label if status == "active" else f"{label} (inactive)")
                    for key, (label, status) in sorted(relations[field.key].items(), key=lambda item: item[1][0].casefold())
                    if status == "active" or key == value
                )
            elif field.key == "vendor_type":
                options = list(VENDOR_TYPES.items())
            elif field.key == "trade":
                options = list(TRADES.items())
            elif field.key == "contact_type":
                options = list(CONTACT_TYPES.items())
            elif field.key == "status":
                options = list(status_options_for(table).items())
            controls.append(field_input(field, value, options))
        for group in ADDRESS_GROUPS.get(table, ()):
            inputs = "".join(field_input(field, values.get(field.key) or "") for field in group.fields)
            controls.append(f'<fieldset class="address-fields"><legend>{group.label}</legend>'
                            f'<div class="fields">{inputs}</div></fieldset>')
        title = f"{'Edit' if record else 'Add'} {resource.singular}"
        return f'''<section class="panel editor" aria-labelledby="editor-title"><h1 id="editor-title">{title}</h1>
<form class="fields" method="post" action="/crm/{table}">
<input type="hidden" name="csrf" value="{esc(session.csrf)}">
<input type="hidden" name="company" value="{esc(company)}">
<input type="hidden" name="record" value="{esc(record['id'] if record else '')}">
<input type="hidden" name="directory_type" value="{esc(directory_type)}">
{''.join(controls)}<div class="actions"><button class="primary">Save {resource.singular}</button>
<a class="button" href="{esc(link(table, company, view=record["id"]) if record else link(table, company))}">Cancel</a></div></form></section>'''

    @staticmethod
    def labeled_value(table, field, value, relations):
        if field.relation:
            return relations[field.key].get(value, ("", ""))[0]
        if field.key == "vendor_type":
            return VENDOR_TYPES[value]
        if field.key == "contact_type":
            return CONTACT_TYPES[value or ""]
        if field.key == "trade":
            return TRADES[value or ""]
        if field.key == "status":
            return status_options_for(table)[value or ""]
        return value

    def detail(self, table, company, record, relations, can_edit, session):
        resource = RESOURCES[table]
        sections = []
        excluded = {resource.display_key, "first_name", "last_name"} | address_keys(table)
        for field in fields_for(table):
            if field.key in excluded:
                continue
            value = self.labeled_value(table, field, record[field.key], relations)
            if table in {"contacts", "suppliers"} and (not value or value == "Blank"):
                continue
            display = esc(value) if value else "–"
            if field.relation and value:
                display = f'<a href="{esc(link(field.relation, company, view=record[field.key]))}">{display}</a>'
            sections.append(f'<div><dt>{esc(field.label)}</dt><dd>{display}</dd></div>')
        service = self.server.service
        tenant = {"company_id": f"eq.{company}"}
        if table in {"customers", "suppliers"} and record["primary_contact_id"]:
            contacts = service.rows("contacts", session.token, **tenant, id=f'eq.{record["primary_contact_id"]}')
            if contacts:
                contact = contacts[0]
                target = link("contacts", company, view=contact["id"])
                sections.append(f'<div><dt>Primary contact</dt><dd><a href="{esc(target)}">{esc(contact["name"])}</a></dd></div>')
        if table == "contacts":
            for key, related, label in (("customer_id", "customers", "Customer"), ("vendor_id", "suppliers", "Vendor")):
                if record[key]:
                    rows = service.rows(related, session.token, **tenant, id=f"eq.{record[key]}")
                    if rows:
                        target = link(related, company, view=record[key])
                        sections.append(f'<div><dt>{label}</dt><dd><a href="{esc(target)}">{esc(rows[0]["name"])}</a></dd></div>')
        addresses = []
        for group in ADDRESS_GROUPS.get(table, ()):
            lines = address_lines(record, group)
            if lines:
                address = "<br>".join(esc(line).replace("\n", "<br>") for line in lines)
                addresses.append(f'<section class="panel address-card"><h2>{group.label}</h2><address>{address}</address></section>')
        address_cards = f'<div class="address-grid">{"".join(addresses)}</div>' if addresses else ""
        edit = (
            f'<a class="button primary" href="{esc(link(table, company, edit=record["id"]))}">Edit {resource.singular}</a>'
            if can_edit else ""
        )
        fields = f'<dl class="record-details">{"".join(sections)}</dl>' if sections else ""
        return f'''<header class="page-head"><h1>{esc(record[resource.display_key])}</h1><div class="page-actions">
<a class="button" href="{esc(link(table, company))}">Back to {resource.title.lower()}</a>{edit}</div></header>
{f'<section class="panel editor">{fields}</section>' if fields else ''}{address_cards}'''

    @staticmethod
    def association_fields(company, session, record, category):
        return f'''<input type="hidden" name="csrf" value="{esc(session.csrf)}">
<input type="hidden" name="company" value="{esc(company)}">
<input type="hidden" name="record" value="{esc(record)}">
<input type="hidden" name="category" value="{esc(category)}">'''

    def record_links(self, table, company, session, record, query):
        record_id = record["id"]
        tenant = {"company_id": f"eq.{company}"}
        service = self.server.service
        panels = []
        if table == "projects":
            employees = service.rows("employees", session.token, **tenant, order="display_name,id")
            owner = next((item for item in employees if item["id"] == record["owner_employee_id"]), None)
            fields = self.association_fields(company, session, record_id, "employee")
            if owner:
                target = link("employees", company, view=owner["id"])
                listing = f'''<ul class="association-list"><li><a href="{esc(target)}">{esc(owner["display_name"])}</a>
<form method="post" action="/crm/projects">{fields}<button name="association" value="clear">Clear primary</button></form></li></ul>'''
            else:
                listing = '<p class="muted">No primary employee selected.</p>'
            choices = [item for item in employees if item["status"] == "active" and item != owner]
            panels.append(self.picker_panel(table, company, session, record_id, "employee", "Primary employee",
                                            "Select primary employee", "employees", choices, listing, query, single=True))
        if table in {"customers", "suppliers"}:
            key = "customer_id" if table == "customers" else "vendor_id"
            contacts = service.rows("contacts", session.token, **tenant, order="name,id", **{key: f"eq.{record_id}"})
            items = [(item, item["id"]) for item in contacts]
            listing = self.association_items(table, company, session, record_id, "organization_contacts", "contacts",
                                             items, primary_id=record["primary_contact_id"], allow_primary=True)
            available = (
                service.rows("contacts", session.token, **tenant, order="name,id", **{key: "is.null"})
                if query.get("picker") == "organization_contacts" else []
            )
            panels.append(self.picker_panel(table, company, session, record_id, "organization_contacts", "Contacts",
                                            "Add contact", "contacts", available, listing, query))
        if table == "customers":
            projects = service.rows("projects", session.token, **tenant, customer_id=f"eq.{record_id}", order="name,id")
            employee_ids = sorted({project["owner_employee_id"] for project in projects if project["owner_employee_id"]})
            employees = service.rows("employees", session.token, **tenant) if employee_ids else []
            owners = {employee["id"]: employee["display_name"] for employee in employees}
            project_items = []
            for project in projects:
                target = link("projects", company, view=project["id"])
                status = PROJECT_STATUSES[project["status"] or ""]
                owner = owners.get(project["owner_employee_id"], "No primary employee")
                project_items.append(f'<li><div><a href="{esc(target)}">{esc(project["name"])}</a>'
                                     f'<div class="muted">{esc(owner)}</div></div>'
                                     f'<span class="badge {esc(project["status"] or "blank")}">{esc(status)}</span></li>')
            listing = f'<ul class="association-list">{"".join(project_items)}</ul>' if project_items else '<p class="muted">No related projects.</p>'
            panels.insert(0, f'<section class="panel editor" id="customer-projects"><h2>Projects</h2>{listing}</section>')
        for (source, category), (junction, related, own_key, other_key) in PROJECT_LINKS.items():
            if source != table:
                continue
            links = service.rows(junction, session.token, **tenant, **{own_key: f"eq.{record_id}"})
            if related == "projects":
                rows = service.rpc("list_project_options", session.token, target_company_id=company)
            else:
                rows = service.rows(related, session.token, **tenant, order="name,id")
            by_id = {item["id"]: item for item in rows}
            attached = {row[other_key] for row in links}
            items = [(by_id[row[other_key]], row["id"]) for row in links if row[other_key] in by_id]
            listing = self.association_items(table, company, session, record_id, category, related, items)
            choices = [item for item in rows if item["id"] not in attached
                       and (related != "suppliers" or item["status"] == "active")]
            resource = RESOURCES[related]
            panels.append(self.picker_panel(table, company, session, record_id, category, resource.title,
                                            f"Add {resource.singular}", related, choices, listing, query))
        return "".join(panels)

    def association_items(self, table, company, session, record, category, related, items, *,
                          primary_id=None, allow_primary=False):
        display_key = RESOURCES[related].display_key
        fields = self.association_fields(company, session, record, category)
        content = []
        for item, association_id in sorted(items, key=lambda pair: pair[0][display_key].casefold()):
            name = item[display_key]
            target = link(related, company, view=item["id"])
            primary = allow_primary and item["id"] == primary_id
            badge = ' <span class="badge">Primary contact</span>' if primary else ""
            remove = f'<button name="association" value="remove" aria-label="Remove {esc(name)}">Remove</button>'
            set_primary = f'<button name="association" value="primary" aria-label="Make {esc(name)} primary">Make primary</button>'
            clear = '<button name="association" value="clear">Clear primary</button>'
            actions = clear if primary else (set_primary + remove if allow_primary else remove)
            content.append(f'''<li><div><a href="{esc(target)}">{esc(name)}</a>{badge}</div>
<form method="post" action="/crm/{table}" class="page-actions">{fields}
<input type="hidden" name="association_id" value="{esc(association_id)}">{actions}</form></li>''')
        if not content:
            return f'<p class="muted">No linked {RESOURCES[related].title.lower()}.</p>'
        return f'<ul class="association-list">{"".join(content)}</ul>'

    def picker_panel(self, table, company, session, record, category, title, button_label,
                     related, choices, listing, query, *, single=False):
        section = f"associations-{category}"
        back = link(table, company, view=record) + f"#{section}"
        picker_url = link(table, company, view=record, picker=category) + f"#{section}"
        if query.get("picker") != category:
            action = f'<a class="button" href="{esc(picker_url)}">{button_label}</a>'
            return f'<section id="{section}" class="panel editor"><header class="association-head"><h2>{title}</h2>{action}</header>{listing}</section>'

        search = query.get("lookup", "").strip()
        display_key = RESOURCES[related].display_key
        organizations = {}
        if related == "contacts":
            service = self.server.service
            for key, resource in (("customer_id", "customers"), ("vendor_id", "suppliers")):
                if any(item.get(key) for item in choices):
                    organizations[key] = {item["id"]: item["name"] for item in service.rows(
                        resource, session.token, company_id=f"eq.{company}", select="id,name"
                    )}
        results = []
        search_terms = search.casefold().split()
        for item in choices:
            name = item[display_key]
            if related == "projects":
                info = f'{PROJECT_STATUSES[item["status"] or ""]} · {item["site_address"] or ""}'.rstrip(" ·")
            else:
                details = [item.get(key) for key in ("job_title", "email", "work_email", "phone", "work_phone", "trade")]
                details.extend(names.get(item.get(key)) for key, names in organizations.items())
                info = " · ".join(value for value in details if value)
            haystack = f"{name} {info}".casefold()
            if all(term in haystack for term in search_terms):
                results.append((item["id"], name, info))
        fields = self.association_fields(company, session, record, category)
        check_type = "radio" if single else "checkbox"
        rows = "".join(
            f'<label class="picker-option"><input type="{check_type}" name="related" value="{esc(item_id)}" data-name="{esc(name)}">'
            f'<span><span>{esc(name)}</span><small>{esc(info)}</small></span></label>'
            for item_id, name, info in results[:50]
        )
        action = "set" if single else "add"
        if results:
            count = f"{len(results)} {'match' if len(results) == 1 else 'matches'}" if search else f"{len(results)} eligible"
            if len(results) > 50:
                count += " · Showing the first 50. Use search to narrow the list."
        elif search and choices:
            count = "No matches. Try part of a name, email, or organization."
        elif category == "organization_contacts":
            count = f'No eligible contacts. Contacts already linked to a {"customer" if table == "customers" else "vendor"} are excluded.'
        else:
            count = "No eligible records."
        hint = ""
        if category == "organization_contacts" and choices:
            hint = f'<p class="muted">Contacts already linked to a {"customer" if table == "customers" else "vendor"} are excluded.</p>'
        return f'''<section id="{section}" class="panel editor" data-inline-picker><header class="association-head">
<h2>{title}</h2><a class="button" href="{esc(back)}">Cancel</a></header>{listing}
<form method="get" action="/crm/{table}#{section}" class="fields" data-picker-search>
<input type="hidden" name="company" value="{esc(company)}"><input type="hidden" name="view" value="{esc(record)}">
<input type="hidden" name="picker" value="{esc(category)}">
<label>Search {RESOURCES[related].title.lower()}<input type="search" name="lookup" value="{esc(search)}" maxlength="200"></label>
<button>Search</button></form>{hint}
<p class="muted" role="status" data-picker-count>{esc(count)}</p>
<form method="post" action="/crm/{table}" class="picker-results">{fields}
<div data-picker-selected class="selected-contacts" aria-label="Selected records" hidden></div>
<div class="picker-scroll" data-picker-options role="group" aria-label="Search results" tabindex="0">{rows}</div>
<div data-picker-hidden></div>
<button class="primary" name="association" value="{action}">Save selection</button></form></section>'''

    def directory(self, table, company, records, relations, query, can_edit, session):
        resource = RESOURCES[table]
        search, status, vendor_type = query.get("q", "").strip(), query.get("status", "all"), query.get("type", "all")
        visible_fields = [field for field in fields_for(table) if field.in_directory]
        rows = []
        project_names = {}
        if table == "contacts" and search:
            service = self.server.service
            projects = {row["id"]: row["name"] for row in service.rpc("list_project_options", session.token, target_company_id=company)}
            for assignment in service.rows("project_contacts", session.token, company_id=f"eq.{company}"):
                project_names.setdefault(assignment["contact_id"], []).append(projects.get(assignment["project_id"], ""))
        for record in records:
            values = {field.key: self.labeled_value(table, field, record[field.key], relations)
                      for field in fields_for(table)}
            if table == "suppliers" and vendor_type in VENDOR_TYPES and record["vendor_type"] not in {vendor_type, "both"}:
                continue
            searchable = [record[resource.display_key], *values.values(), *project_names.get(record["id"], [])]
            if search.casefold() not in " ".join(str(value or "") for value in searchable).casefold():
                continue
            if table != "contacts" and status != "all" and (record["status"] or "blank") != status:
                continue
            cells = []
            for index, field in enumerate(visible_fields):
                value = values[field.key]
                display = esc(value) if value else "–"
                if index == 0:
                    display = f'<a href="{esc(link(table, company, view=record["id"]))}">{esc(record[resource.display_key])}</a>'
                elif field.key == "status":
                    display = f'<span class="badge {esc(record["status"] or "blank")}">{display}</span>'
                cells.append(f'<td role="cell"><span class="cell-label" aria-hidden="true">{esc(field.label)}</span>'
                             f'<span>{display}</span></td>')
            action = (
                f'<td role="cell" class="record-action"><a href="{esc(link(table, company, edit=record["id"]))}">Edit</a></td>'
                if can_edit else ""
            )
            rows.append(f'<tr role="row">{"".join(cells)}{action}</tr>')
        headings = "".join(f"<th scope=col>{field.label}</th>" for field in visible_fields)
        actions_heading = '<th scope=col><span class="sr-only">Actions</span></th>' if can_edit else ""
        listing = (f'<div class="table-wrap"><table role="table"><thead role="rowgroup"><tr role="row">{headings}'
                   f'{actions_heading}</tr></thead><tbody role="rowgroup">{"".join(rows)}</tbody></table></div>') if rows else (
                       '<p class="empty">No matching records.</p>' if search or status != "all" or vendor_type != "all"
                       else f'<p class="empty">No {resource.title.lower()} yet.</p>')
        status_filter = ""
        if table != "contacts":
            status_items = [("all", "All statuses"), *((key or "blank", label) for key, label in status_options_for(table).items())]
            options = "".join(
                f'<option value="{key}"{" selected" if status == key else ""}>{label}</option>'
                for key, label in status_items
            )
            status_filter = f'<label>Status<select name="status">{options}</select></label>'
        type_filter = ""
        if table == "suppliers":
            options = "".join(
                f'<option value="{key}"{" selected" if key == vendor_type else ""}>{label}</option>'
                for key, label in (("all", "All types"), *VENDOR_TYPES.items())
            )
            type_filter = f'<label>Type<select name="type">{options}</select></label>'
        title = {"supplier": "Suppliers", "subcontractor": "Subcontractors"}.get(vendor_type, resource.title) if table == "suppliers" else resource.title
        kind = {"supplier": "supplier", "subcontractor": "subcontractor"}.get(vendor_type, resource.singular) if table == "suppliers" else resource.singular
        options = {"type": vendor_type} if table == "suppliers" and vendor_type in VENDOR_TYPES else {}
        add = f'<a class="button primary" href="{esc(link(table, company, edit="new", **options))}">Add {kind}</a>' if can_edit else ""
        return f'''<header class="page-head"><h1>{title}</h1>{add}</header>
<section class="panel records"><form method="get" action="/crm/{table}" class="filters">
<input type="hidden" name="company" value="{esc(company)}">
<label>Search<input type="search" name="q" value="{esc(search)}" maxlength="200"></label>
{status_filter}{type_filter}<button>Filter</button></form>{listing}</section>'''

def main():
    load_dotenv(Path(__file__).resolve().parents[2] / ".env")
    url = os.getenv("SUPABASE_URL", "")
    key = os.getenv("SUPABASE_PUBLISHABLE_KEY", "")
    if not url or not key:
        raise SystemExit("Set SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY before starting the CRM.")
    try:
        service = CRMService(url, key)
    except ValueError as exc:
        raise SystemExit(str(exc)) from exc
    port = int(os.getenv("CONSTRUCTION_AI_CRM_PORT", "8767"))
    with CRMServer(("127.0.0.1", port), service) as server:
        print(f"Construction AI CRM running at http://127.0.0.1:{server.server_port}", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
