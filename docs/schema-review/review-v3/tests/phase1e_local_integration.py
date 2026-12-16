#!/usr/bin/env python3
"""HTTP Storage and concurrent RPC checks for a disposable local Supabase stack."""
import base64
import hashlib
import hmac
import json
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path


def run(args, **kwargs):
    return subprocess.run(args, text=True, capture_output=True, **kwargs)


def require(condition, message):
    if not condition:
        raise AssertionError(message)
    print(f"PASS {message}")


def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def jwt(user_id, secret):
    now = int(time.time())
    payload = {
        "aud": "authenticated", "role": "authenticated", "sub": user_id,
        "iss": "supabase", "iat": now, "exp": now + 600,
        "email": "phase1e@test.invalid",
        "app_metadata": {"provider": "email", "providers": ["email"]},
        "user_metadata": {},
    }
    head = b64url(b'{"alg":"HS256","typ":"JWT"}')
    body = b64url(json.dumps(payload, separators=(",", ":")).encode())
    msg = f"{head}.{body}".encode()
    sig = hmac.new(secret.encode(), msg, hashlib.sha256).digest()
    return f"{head}.{body}.{b64url(sig)}"


def request(method, url, key, token=None, body=None, content_type="application/json"):
    headers = {"apikey": key}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    data = body
    if isinstance(body, (dict, list)):
        data = json.dumps(body).encode()
        headers["Content-Type"] = content_type
    elif body is not None:
        headers["Content-Type"] = content_type
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=15) as response:
            return response.status, response.read(), response.headers
    except urllib.error.HTTPError as e:
        return e.code, e.read(), e.headers


def psql(container, sql, background=False):
    args = ["docker", "exec", "-i", container, "psql", "-At", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "postgres", "-c", sql]
    return subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True) if background else run(args)


def main():
    if len(sys.argv) != 2:
        raise SystemExit("usage: phase1e_local_integration.py SCRATCH_PROJECT_DIR")
    scratch = str(Path(sys.argv[1]).resolve())
    status = run(["supabase", "status", "--workdir", scratch, "-o", "env"])
    if status.returncode:
        raise RuntimeError("Could not read status for scratch Supabase stack")
    values = {}
    for line in status.stdout.splitlines():
        if "=" in line:
            k, _, v = line.partition("=")
            values[k] = v.strip().strip('"')
    api, anon, service_key, secret = values["API_URL"], values["ANON_KEY"], values["SERVICE_ROLE_KEY"], values["JWT_SECRET"]
    containers = run(["docker", "ps", "--filter", f"name=supabase_db_{Path(scratch).name}", "--format", "{{.Names}}"])
    container = containers.stdout.splitlines()[0] if containers.stdout.strip() else ""
    require(bool(container), "scratch local database container is running")

    setup = Path(__file__).resolve().with_name("phase1e_local_integration_setup.sql")
    q = run(["docker", "exec", "-i", container, "psql", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "postgres"], input=setup.read_text())
    if q.returncode:
        raise RuntimeError("Local fixture load failed: " + (q.stdout + q.stderr).strip())
    require(True, "HTTP and concurrency fixtures loaded into local database")

    owner1, owner2 = "91000000-0000-4000-8000-000000000001", "92000000-0000-4000-8000-000000000002"
    token1, token2 = jwt(owner1, secret), jwt(owner2, secret)
    key = "91000000-0000-4000-8000-000000000001/91000000-0000-4000-8000-000000000031/content"
    path = "/storage/v1/object/private-documents/" + urllib.parse.quote(key, safe="/")
    status_code, _, _ = request("POST", api + path, anon, token1, b"phase1e storage authorization", "application/pdf")
    require(status_code in (200, 201), "authorized owner uploads linked document through Storage API")

    completion = {
        "p_org": "91000000-0000-4000-8000-000000000001",
        "p_version": "91000000-0000-4000-8000-000000000031",
        "p_actor": owner1,
        "p_verified_sha256": "e7c25113633a418b9d12b550da64f708af8581259578459657018062290c1dfa",
    }
    code, data, _ = request("POST", api + "/rest/v1/rpc/complete_document_version", service_key,
                            service_key, completion)
    require(code == 200 and data.strip() == b"true", "trusted upload completion activates only a verified original version")

    sign_path = "/storage/v1/object/sign/private-documents/" + urllib.parse.quote(key, safe="/")
    code, data, _ = request("POST", api + sign_path, anon, token1, {"expiresIn": 120})
    signed = json.loads(data).get("signedURL") if code == 200 else None
    require(bool(signed), "authorized owner receives a signed URL for linked document")
    signed_url = signed if signed.startswith("http") else api + (signed if signed.startswith("/storage/v1/") else "/storage/v1" + signed)
    code, payload, _ = request("GET", signed_url, anon)
    require(code == 200 and payload == b"phase1e storage authorization", "signed URL retrieves the authorized document")

    code, _, _ = request("POST", api + sign_path, anon, token2, {"expiresIn": 120})
    require(code in (400, 401, 403, 404), "another organization cannot create a signed URL")
    move_code, _, _ = request("POST", api + "/storage/v1/object/move", anon, token2,
                              {"bucketId": "private-documents", "sourceKey": key,
                               "destinationKey": "92000000-0000-4000-8000-000000000002/moved.pdf"})
    require(move_code in (400, 401, 403, 404), "another organization cannot move the document")
    delete_code, _, _ = request("DELETE", api + path, anon, token2)
    require(delete_code in (400, 401, 403, 404), "another organization cannot delete the document")
    delete_code, _, _ = request("DELETE", api + path, anon, token1)
    code, payload, _ = request("GET", signed_url, anon)
    require(code == 200 and payload == b"phase1e storage authorization",
            "original source remains available after an authorized user requests deletion")

    award_sql = "BEGIN; SET LOCAL ROLE authenticated; SET LOCAL request.jwt.claim.sub='" + owner1 + "'; SELECT public.award_proposal('91000000-0000-4000-8000-000000000001','91000000-0000-4000-8000-000000000050',NULL,'RACE-P1','Race Project'); SELECT pg_sleep(1.5); COMMIT;"
    award2_sql = award_sql.replace("; SELECT pg_sleep(1.5);", ";")
    a = psql(container, award_sql, background=True)
    time.sleep(0.2)
    b = psql(container, award2_sql, background=True)
    aout, aerr = a.communicate(timeout=20)
    bout, berr = b.communicate(timeout=20)
    require(a.returncode == 0 and b.returncode != 0 and "issued" in berr.lower(), "concurrent award calls accept exactly one issued proposal version")
    q = psql(container, "SELECT count(*) FROM public.project_cost_baselines WHERE org_id='91000000-0000-4000-8000-000000000001' AND baseline_kind='initial_award';")
    require(q.returncode == 0 and q.stdout.strip().endswith("1"), "concurrent award creates exactly one original baseline")

    revoke_a = "BEGIN; UPDATE public.organization_memberships SET status='revoked' WHERE org_id='92000000-0000-4000-8000-000000000002' AND auth_user_id='92000000-0000-4000-8000-000000000002'; SELECT pg_sleep(1.5); COMMIT;"
    revoke_b = "BEGIN; UPDATE public.organization_memberships SET status='revoked' WHERE org_id='92000000-0000-4000-8000-000000000002' AND auth_user_id='93000000-0000-4000-8000-000000000003'; COMMIT;"
    a = psql(container, revoke_a, background=True)
    time.sleep(0.2)
    b = psql(container, revoke_b, background=True)
    aout, aerr = a.communicate(timeout=20)
    bout, berr = b.communicate(timeout=20)
    require(a.returncode == 0 and b.returncode != 0 and "active owner" in berr.lower(), "concurrent owner removals preserve at least one active owner")
    q = psql(container, "SELECT count(*) FROM public.organization_memberships WHERE org_id='92000000-0000-4000-8000-000000000002' AND role='owner' AND status='active';")
    require(q.returncode == 0 and q.stdout.strip().endswith("1"), "owner race leaves exactly one active owner")


if __name__ == "__main__":
    main()
