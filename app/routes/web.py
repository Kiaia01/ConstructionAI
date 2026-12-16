from __future__ import annotations

import html
import errno
import json
import os
import shutil
import sys
from email.parser import BytesParser
from email.policy import default
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, quote, unquote, urlparse

from app.config import load_settings
from app.services.storage_service import LocalStorageService
from app.services.window_validation_service import WindowValidationService


HOST = "127.0.0.1"
PORT = int(os.getenv("CONSTRUCTION_AI_WEB_PORT", "8766"))
MAX_PORT_ATTEMPTS = 10


def esc(value: object) -> str:
    return html.escape(str(value or ""))


def find_reports(reports_dir: Path) -> list[Path]:
    return sorted(reports_dir.glob("**/window_validation_report.json"), reverse=True)


def load_report(path: Path | None) -> dict[str, object]:
    if not path or not path.exists():
        return {}
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError:
        return {}


def report_label(path: Path, report: dict[str, object]) -> str:
    run = report.get("run", {})
    if isinstance(run, dict):
        return f"{run.get('project_id', 'project')} - {run.get('name', path.parent.name)}"
    return path.parent.name


def render_table(rows: list[dict[str, object]], columns: list[tuple[str, str]]) -> str:
    if not rows:
        return '<div class="empty">No rows yet.</div>'
    head = "".join(f"<th>{esc(label)}</th>" for _, label in columns)
    body = []
    for row in rows:
        cells = "".join(render_cell(row, key) for key, _ in columns)
        body.append(f"<tr>{cells}</tr>")
    return f"<table><thead><tr>{head}</tr></thead><tbody>{''.join(body)}</tbody></table>"


def render_cell(row: dict[str, object], key: str) -> str:
    value = row.get(key, "")
    if key in {"status", "review_status", "severity"}:
        return f'<td><span class="pill {status_class(value)}">{esc(value)}</span></td>'
    return f"<td>{esc(value)}</td>"


def status_class(value: object) -> str:
    text = str(value).lower()
    if "found on plans" in text or "match" in text:
        return "ok"
    if "missing" in text or "not found" in text or "mismatch" in text or "high" in text:
        return "warn"
    return "review"


def report_query_value(path: Path) -> str:
    return quote(str(path), safe="")


def selected_report_from_query(reports_dir: Path, value: str) -> Path | None:
    if not value:
        return None
    candidate = Path(unquote(value)).expanduser()
    try:
        resolved = candidate.resolve()
        reports_root = reports_dir.resolve()
    except OSError:
        return None
    if reports_root == resolved or reports_root in resolved.parents:
        return resolved
    return None


def make_needs_review_rows(findings: list[dict[str, object]], summary: dict[str, object]) -> list[dict[str, object]]:
    rows = [
        {
            "type": finding.get("finding_type", ""),
            "mark": finding.get("mark", ""),
            "severity": finding.get("severity", ""),
            "confidence": finding.get("confidence", ""),
            "message": finding.get("message", ""),
        }
        for finding in findings
        if isinstance(finding, dict)
    ]
    if summary.get("vision_required"):
        rows.insert(
            0,
            {
                "type": "vision_required",
                "mark": "",
                "severity": "review",
                "confidence": "",
                "message": summary.get("vision_note", "Some pages need visual analysis before validation is complete."),
            },
        )
    return rows


def make_plan_check_rows(
    schedule_entries: list[dict[str, object]], plan_references: list[dict[str, object]], summary: dict[str, object]
) -> list[dict[str, object]]:
    rows = summary.get("plan_check", [])
    if isinstance(rows, list) and rows:
        return [row for row in rows if isinstance(row, dict)]

    counts: dict[str, int] = {}
    pages: dict[str, set[int]] = {}
    for reference in plan_references:
        mark = str(reference.get("mark", ""))
        if mark:
            counts[mark] = counts.get(mark, 0) + 1
            page = reference.get("page_number")
            if isinstance(page, int):
                pages.setdefault(mark, set()).add(page)

    schedule_by_mark = {str(entry.get("mark", "")): entry for entry in schedule_entries if entry.get("mark")}
    rows = []
    for mark in sorted(set(schedule_by_mark) | set(counts)):
        entry = schedule_by_mark.get(mark, {})
        schedule_quantity = entry.get("quantity", "")
        plan_quantity = counts.get(mark, 0)
        if not entry:
            status = "Missing from Schedule"
        elif plan_quantity == 0:
            status = "Not Found on Plans"
        elif schedule_quantity in ("", None):
            status = "Needs Review"
        elif schedule_quantity == plan_quantity:
            status = "Found on Plans"
        else:
            status = "Quantity Mismatch"
        rows.append(
            {
                "mark": mark,
                "schedule_quantity": schedule_quantity,
                "plan_quantity": plan_quantity,
                "plan_pages": ", ".join(str(page) for page in sorted(pages.get(mark, set()))),
                "status": status,
            }
        )
    return rows


def make_location_review_rows(
    summary: dict[str, object], plan_references: list[dict[str, object]]
) -> list[dict[str, object]]:
    rows = summary.get("location_review", [])
    if isinstance(rows, list) and rows:
        shaped_rows = []
        for row in rows:
            if not isinstance(row, dict):
                continue
            if "plan_location_hints" in row or "schedule_hint" in row:
                shaped_rows.append(row)
            else:
                shaped_rows.append(
                    {
                        "mark": row.get("mark", ""),
                        "schedule_hint": "",
                        "plan_pages": row.get("page_number", ""),
                        "plan_location_hints": row.get("room_hint", ""),
                        "status": row.get("review_status", "Needs Review"),
                        "review_note": "",
                    }
                )
        return shaped_rows

    fallback: list[dict[str, object]] = []
    for reference in plan_references:
        fallback.append(
            {
                "mark": reference.get("mark", ""),
                "schedule_hint": "",
                "plan_pages": reference.get("page_number", ""),
                "plan_location_hints": reference.get("room_hint", "") or reference.get("location_hint", ""),
                "status": "Found on Plans" if reference.get("room_hint") or reference.get("location_hint") else "Needs Review",
                "review_note": "",
            }
        )
    return fallback


def make_occurrence_rows(summary: dict[str, object], plan_references: list[dict[str, object]]) -> list[dict[str, object]]:
    rows = summary.get("plan_occurrences", [])
    if isinstance(rows, list) and rows:
        return [row for row in rows if isinstance(row, dict)]
    return plan_references


def render_home(selected_report: Path | None = None, message: str = "") -> bytes:
    settings = load_settings()
    reports = find_reports(settings.reports_dir)
    if selected_report is None and reports:
        selected_report = reports[0]

    report = load_report(selected_report)
    summary = report.get("summary", {}) if isinstance(report.get("summary", {}), dict) else {}
    schedule_entries = report.get("schedule_entries", []) if isinstance(report.get("schedule_entries", []), list) else []
    plan_references = report.get("plan_references", []) if isinstance(report.get("plan_references", []), list) else []
    findings = report.get("findings", []) if isinstance(report.get("findings", []), list) else []
    resource_usage = report.get("resource_usage", {}) if isinstance(report.get("resource_usage", {}), dict) else {}
    impact = report.get("operational_impact", {}) if isinstance(report.get("operational_impact", {}), dict) else {}

    options = []
    for report_path in reports:
        loaded = load_report(report_path)
        selected = "selected" if selected_report and report_path == selected_report else ""
        options.append(
            f'<option value="{report_query_value(report_path)}" {selected}>{esc(report_label(report_path, loaded))}</option>'
        )

    finding_rows = [row for row in findings if isinstance(row, dict)]
    schedule_rows = [row for row in schedule_entries if isinstance(row, dict)]
    reference_rows = [row for row in plan_references if isinstance(row, dict)]
    plan_check_rows = make_plan_check_rows(schedule_rows, reference_rows, summary)
    needs_review_rows = make_needs_review_rows(finding_rows, summary)
    location_rows = make_location_review_rows(summary, reference_rows)
    occurrence_rows = make_occurrence_rows(summary, reference_rows)
    validation_rows = summary.get("validation_findings", [])
    if not isinstance(validation_rows, list) or not validation_rows:
        validation_rows = needs_review_rows
    provider_rows = summary.get("provider_registry", [])
    if not isinstance(provider_rows, list):
        provider_rows = []

    page = f"""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Construction AI POC</title>
  <style>
    :root {{
      --ink: #1e252b;
      --muted: #65717b;
      --line: #d9e1e6;
      --panel: #fff;
      --band: #f4f7f8;
      --accent: #256f7c;
      --ok: #1f7a4d;
      --warn: #a35c00;
      --review: #6b5d00;
    }}
    * {{ box-sizing: border-box; }}
    body {{
      margin: 0;
      font-family: Inter, ui-sans-serif, system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
      color: var(--ink);
      background: var(--band);
    }}
    header {{
      padding: 20px 28px;
      background: #27333a;
      color: #fff;
      display: flex;
      justify-content: space-between;
      gap: 20px;
      align-items: center;
    }}
	    h1 {{ margin: 0; font-size: 22px; letter-spacing: 0; }}
	    a {{ color: var(--accent); font-weight: 800; text-decoration: none; }}
	    main {{ padding: 20px 28px 34px; }}
    .grid {{ display: grid; grid-template-columns: minmax(320px, 1fr) minmax(280px, 420px); gap: 16px; margin-bottom: 18px; }}
    .panel {{ background: var(--panel); border: 1px solid var(--line); border-radius: 8px; padding: 16px; }}
    .module-tabs {{ display: flex; gap: 8px; margin-bottom: 16px; }}
    .module-tab {{ min-height: 34px; border-radius: 999px; border: 1px solid var(--line); background: #fff; color: var(--muted); font-weight: 800; padding: 6px 13px; }}
    .module-tab.active {{ background: var(--accent); border-color: var(--accent); color: #fff; }}
    .module-tab[disabled] {{ opacity: .55; cursor: not-allowed; }}
	    form.upload {{ display: grid; grid-template-columns: minmax(240px, 1fr) minmax(160px, 220px) minmax(160px, 220px) auto; gap: 12px; align-items: end; }}
	    .guidance {{ margin-top: 12px; }}
    .field {{ display: grid; gap: 6px; }}
    label {{ color: var(--muted); font-size: 12px; font-weight: 800; text-transform: uppercase; letter-spacing: .04em; }}
	    input, select, textarea, button {{ min-height: 40px; border: 1px solid var(--line); border-radius: 6px; background: #fff; color: var(--ink); padding: 8px 12px; font: inherit; }}
	    textarea {{ min-height: 74px; resize: vertical; }}
    button.primary {{ background: var(--accent); border-color: var(--accent); color: #fff; font-weight: 800; }}
    .stats {{ display: grid; grid-template-columns: repeat(4, minmax(140px, 1fr)); gap: 12px; margin-bottom: 18px; }}
    .stat {{ background: var(--panel); border: 1px solid var(--line); border-radius: 8px; padding: 14px; }}
    .stat .label {{ color: var(--muted); font-size: 12px; text-transform: uppercase; letter-spacing: .04em; }}
    .stat .value {{ margin-top: 6px; font-size: 26px; font-weight: 800; }}
    .message {{ margin-bottom: 14px; border: 1px solid #bad7df; background: #e9f7fa; color: #254b55; padding: 10px 12px; border-radius: 8px; }}
    .tabs {{ display: flex; gap: 8px; border-bottom: 1px solid var(--line); }}
    .tab {{ border: 0; border-bottom: 3px solid transparent; border-radius: 0; background: transparent; color: var(--muted); font-weight: 800; cursor: pointer; }}
    .tab.active {{ color: var(--accent); border-bottom-color: var(--accent); }}
    .tab-panel {{ display: none; padding-top: 16px; }}
    .tab-panel.active {{ display: block; }}
    .pill {{ display: inline-flex; align-items: center; min-height: 24px; border-radius: 999px; padding: 3px 9px; font-size: 12px; font-weight: 800; }}
    .pill.ok {{ color: var(--ok); background: #e4f4ec; }}
    .pill.warn {{ color: var(--warn); background: #fff0dc; }}
    .pill.review {{ color: var(--review); background: #fff8cc; }}
    table {{ width: 100%; border-collapse: collapse; background: #fff; }}
    th, td {{ padding: 10px 12px; border-bottom: 1px solid var(--line); text-align: left; vertical-align: top; font-size: 14px; }}
    th {{ background: #edf3f5; color: #42515b; font-size: 12px; text-transform: uppercase; letter-spacing: .03em; }}
	    .empty {{ padding: 28px; color: var(--muted); border: 1px dashed var(--line); border-radius: 8px; background: #fff; text-align: center; }}
	    .actions {{ display: flex; flex-wrap: wrap; gap: 12px; margin-top: 12px; align-items: center; }}
    pre {{ overflow: auto; background: #172027; color: #e8f0f3; padding: 14px; border-radius: 8px; }}
    @media (max-width: 980px) {{ .grid, form.upload, .stats {{ grid-template-columns: 1fr; }} header {{ align-items: flex-start; flex-direction: column; }} }}
  </style>
</head>
<body>
  <header>
    <h1>Construction AI POC</h1>
    <div>Window Schedule Validation test harness</div>
  </header>
  <main>
    {f'<div class="message">{esc(message)}</div>' if message else ''}
    <nav class="module-tabs" aria-label="Analysis modules">
      <button class="module-tab active" type="button">Windows</button>
      <button class="module-tab" type="button" disabled>Doors</button>
      <button class="module-tab" type="button" disabled>Future Modules</button>
    </nav>
    <section class="grid">
      <div class="panel">
	        <form class="upload" method="post" action="/upload" enctype="multipart/form-data">
          <div class="field">
            <label for="blueprint">Blueprint PDF</label>
            <input id="blueprint" type="file" name="blueprint" accept=".pdf,application/pdf" required>
          </div>
          <div class="field">
            <label for="project_name">Project</label>
            <input id="project_name" type="text" name="project_name" placeholder="Demo Project">
          </div>
          <div class="field">
            <label for="review_name">Review Run</label>
            <input id="review_name" type="text" name="review_name" placeholder="Permit Set R1">
	          </div>
	          <button class="primary" type="submit">Analyze</button>
	        </form>
	        <div class="field guidance">
	          <label for="analysis_prompt">Project Guidance</label>
	          <textarea id="analysis_prompt" name="analysis_prompt" placeholder="Optional: focus on floor plans, elevations, storefront tags, or known architect naming patterns."></textarea>
	        </div>
	      </div>
	      <div class="panel">
	        <form method="get" action="/">
          <div class="field">
            <label for="report">Saved Report</label>
            <select id="report" name="report">{''.join(options) or '<option>No reports yet</option>'}</select>
          </div>
	          <div class="actions">
	            <button type="submit">Open Report</button>
	          </div>
	        </form>
	      </div>
    </section>
    {f'<div class="message">{esc(summary.get("vision_note", ""))}</div>' if summary.get("vision_required") else ''}
    <section class="stats">
      <div class="stat"><div class="label">Schedule Entries</div><div class="value">{esc(summary.get('schedule_entries', 0))}</div></div>
      <div class="stat"><div class="label">Plan References</div><div class="value">{esc(summary.get('plan_references', 0))}</div></div>
      <div class="stat"><div class="label">Findings</div><div class="value">{esc(summary.get('findings', 0))}</div></div>
      <div class="stat"><div class="label">Image Pages</div><div class="value">{esc(summary.get('image_required_pages', 0))}</div></div>
    </section>
    <section class="panel">
      <nav class="tabs">
        <button class="tab active" type="button" data-tab="schedule">Window Schedule</button>
        <button class="tab" type="button" data-tab="plan-check">Plan Check</button>
        <button class="tab" type="button" data-tab="locations">Location Review</button>
        <button class="tab" type="button" data-tab="occurrences">Plan Occurrences</button>
        <button class="tab" type="button" data-tab="review">Needs Review</button>
        <button class="tab" type="button" data-tab="findings">Validation Findings</button>
        <button class="tab" type="button" data-tab="diagnostics">Diagnostics</button>
      </nav>
      <div id="schedule" class="tab-panel active">{render_table(schedule_rows, [('mark', 'Mark'), ('quantity', 'Qty'), ('width', 'Width'), ('height', 'Height'), ('window_type', 'Type'), ('model', 'Model'), ('notes', 'Notes'), ('source_page', 'Page'), ('confidence', 'Confidence')])}</div>
      <div id="plan-check" class="tab-panel">{render_table(plan_check_rows, [('mark', 'Mark'), ('schedule_quantity', 'Schedule Qty'), ('plan_quantity', 'Plan Count'), ('plan_pages', 'Plan Pages'), ('status', 'Status')])}</div>
	      <div id="locations" class="tab-panel">{render_table(location_rows, [('mark', 'Mark'), ('schedule_hint', 'Schedule Hint'), ('plan_pages', 'Plan Pages'), ('plan_location_hints', 'Plan Location Hints'), ('status', 'Status'), ('review_note', 'Review Note')])}</div>
	      <div id="occurrences" class="tab-panel">{render_table(occurrence_rows, [('mark', 'Mark'), ('page_number', 'Page'), ('room_hint', 'Room / Area'), ('location_hint', 'Location Hint'), ('source', 'Source'), ('confidence', 'Confidence'), ('status', 'Status'), ('evidence', 'Evidence')])}</div>
      <div id="review" class="tab-panel">{render_table(needs_review_rows, [('type', 'Type'), ('mark', 'Mark'), ('severity', 'Severity'), ('confidence', 'Confidence'), ('message', 'Review Note')])}</div>
      <div id="findings" class="tab-panel">{render_table([row for row in validation_rows if isinstance(row, dict)], [('type', 'Type'), ('mark', 'Mark'), ('severity', 'Severity'), ('confidence', 'Confidence'), ('message', 'Finding'), ('evidence', 'Evidence')])}</div>
      <div id="diagnostics" class="tab-panel">
        <h3>Summary</h3><pre>{esc(json.dumps(summary, indent=2))}</pre>
        <h3>Resource Usage</h3><pre>{esc(json.dumps(resource_usage, indent=2))}</pre>
        <h3>Operational Impact</h3><pre>{esc(json.dumps(impact, indent=2))}</pre>
        <h3>Providers</h3>{render_table([row for row in provider_rows if isinstance(row, dict)], [('provider_name', 'Provider'), ('provider_type', 'Type'), ('purpose', 'Purpose'), ('usage_metric', 'Metric'), ('status', 'Status')])}
      </div>
    </section>
  </main>
  <script>
    for (const tab of document.querySelectorAll('.tab')) {{
	        tab.addEventListener('click', () => {{
        for (const item of document.querySelectorAll('.tab')) item.classList.remove('active');
        for (const panel of document.querySelectorAll('.tab-panel')) panel.classList.remove('active');
        tab.classList.add('active');
        document.getElementById(tab.dataset.tab).classList.add('active');
      }});
	    }}
	    const uploadForm = document.querySelector('form.upload');
	    const guidance = document.getElementById('analysis_prompt');
	    if (uploadForm && guidance) {{
	      uploadForm.addEventListener('submit', () => {{
	        let hidden = uploadForm.querySelector('input[name="analysis_prompt"]');
	        if (!hidden) {{
	          hidden = document.createElement('input');
	          hidden.type = 'hidden';
	          hidden.name = 'analysis_prompt';
	          uploadForm.appendChild(hidden);
	        }}
	        hidden.value = guidance.value;
	      }});
	    }}
	  </script>
</body>
</html>"""
    return page.encode("utf-8")


def parse_multipart_form(handler: BaseHTTPRequestHandler) -> tuple[dict[str, str], dict[str, tuple[str, bytes]]]:
    content_type = handler.headers.get("Content-Type", "")
    content_length = int(handler.headers.get("Content-Length", "0"))
    body = handler.rfile.read(content_length)
    message = BytesParser(policy=default).parsebytes(
        b"Content-Type: " + content_type.encode("utf-8") + b"\r\nMIME-Version: 1.0\r\n\r\n" + body
    )

    fields: dict[str, str] = {}
    files: dict[str, tuple[str, bytes]] = {}
    if not message.is_multipart():
        return fields, files

    for part in message.iter_parts():
        name = part.get_param("name", header="content-disposition")
        if not name:
            continue
        filename = part.get_param("filename", header="content-disposition")
        payload = part.get_payload(decode=True) or b""
        if filename:
            files[name] = (filename, payload)
        else:
            fields[name] = payload.decode(part.get_content_charset() or "utf-8", errors="replace")
    return fields, files


class Handler(BaseHTTPRequestHandler):
    def send_html(self, body: bytes, status: HTTPStatus = HTTPStatus.OK) -> None:
        self.send_response(status)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self) -> None:
        parsed = urlparse(self.path)
        if parsed.path == "/report.json":
            self.send_json_report(parsed)
            return
        if parsed.path != "/":
            self.send_error(HTTPStatus.NOT_FOUND)
            return
        settings = load_settings()
        report_param = parse_qs(parsed.query).get("report", [""])[0]
        selected = selected_report_from_query(settings.reports_dir, report_param)
        self.send_html(render_home(selected))

    def send_json_report(self, parsed: object) -> None:
        settings = load_settings()
        report_param = parse_qs(parsed.query).get("report", [""])[0]  # type: ignore[attr-defined]
        selected = selected_report_from_query(settings.reports_dir, report_param)
        if not selected or not selected.exists():
            self.send_error(HTTPStatus.NOT_FOUND)
            return
        body = selected.read_bytes()
        self.send_response(HTTPStatus.OK)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self) -> None:
        if urlparse(self.path).path != "/upload":
            self.send_error(HTTPStatus.NOT_FOUND)
            return
        fields, files = parse_multipart_form(self)
        upload = files.get("blueprint")
        if upload is None or not upload[0]:
            self.send_html(render_home(message="Choose a blueprint PDF first."), HTTPStatus.BAD_REQUEST)
            return
        original_name = Path(upload[0]).name
        if Path(original_name).suffix.lower() != ".pdf":
            self.send_html(render_home(message="This test harness accepts PDF files only."), HTTPStatus.BAD_REQUEST)
            return

        settings = load_settings()
        staging = settings.temp_dir / "web_uploads"
        staging.mkdir(parents=True, exist_ok=True)
        upload_path = staging / original_name
        with upload_path.open("wb") as handle:
            handle.write(upload[1])

        storage = LocalStorageService(settings)
        company = storage.default_company()
        project_name = fields.get("project_name", "").strip() or "Default Project"
        review_name = fields.get("review_name", "").strip() or Path(original_name).stem
        analysis_prompt = fields.get("analysis_prompt", "").strip()
        project = storage.create_project(company, project_name)
        document = storage.store_upload(company, project, upload_path)
        run = storage.create_review_run(document, review_name, analysis_prompt)
        try:
            report_path = WindowValidationService(settings).analyze(document, run, storage.run_dir(run))
        except Exception as exc:
            self.send_html(
                render_home(message=f"Analysis failed: {type(exc).__name__}: {exc}"),
                HTTPStatus.INTERNAL_SERVER_ERROR,
            )
            return

        self.send_response(HTTPStatus.SEE_OTHER)
        self.send_header("Location", f"/?report={report_query_value(report_path)}")
        self.end_headers()

    def log_message(self, format: str, *args: object) -> None:
        print(format % args)


def main() -> None:
    server = None
    port = PORT
    for candidate in range(PORT, PORT + MAX_PORT_ATTEMPTS):
        try:
            server = ThreadingHTTPServer((HOST, candidate), Handler)
            port = candidate
            break
        except OSError as exc:
            if exc.errno != errno.EADDRINUSE:
                raise
    if server is None:
        raise RuntimeError(f"No available preview port found from {PORT} to {PORT + MAX_PORT_ATTEMPTS - 1}.")
    print(f"Construction AI POC preview running at http://{HOST}:{port}")
    server.serve_forever()


if __name__ == "__main__":
    main()
