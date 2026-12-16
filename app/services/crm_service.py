from __future__ import annotations

import base64
import json
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode, urlsplit
from urllib.request import Request, urlopen


class CRMError(Exception):
    def __init__(self, status: int, message: str) -> None:
        super().__init__(message)
        self.status = status


class CRMService:
    """Use the signed-in user's token so PostgreSQL enforces tenant access."""

    def __init__(self, url: str, publishable_key: str) -> None:
        parsed = urlsplit(url)
        local = parsed.hostname in {"localhost", "127.0.0.1", "::1"}
        if not parsed.hostname or not (parsed.scheme == "https" or local and parsed.scheme == "http"):
            raise ValueError("SUPABASE_URL must use HTTPS, or HTTP on localhost.")
        if parsed.username or parsed.password or parsed.query or parsed.fragment or parsed.path.rstrip("/"):
            raise ValueError("SUPABASE_URL must be the base URL of the Supabase API.")
        if not publishable_key.startswith("sb_publishable_"):
            try:
                encoded = publishable_key.split(".")[1]
                role = json.loads(base64.urlsafe_b64decode(encoded + "=" * (-len(encoded) % 4)))["role"]
            except (ValueError, IndexError, KeyError, TypeError):
                role = None
            if role != "anon":
                raise ValueError("Use a Supabase publishable key or legacy anon key.")
        self.url = url.rstrip("/")
        self.key = publishable_key

    def request(self, path, *, token=None, method="GET", params=None, body=None, prefer=None):
        url = self.url + path
        if params:
            url += "?" + urlencode(params)
        headers = {"apikey": self.key, "Accept": "application/json"}
        if token:
            headers["Authorization"] = f"Bearer {token}"
        if body is not None:
            headers["Content-Type"] = "application/json"
        if prefer:
            headers["Prefer"] = prefer
        request = Request(url, json.dumps(body).encode() if body is not None else None,
                          headers=headers, method=method)
        try:
            with urlopen(request, timeout=10) as response:
                payload = response.read()
                return json.loads(payload) if payload else None
        except HTTPError as exc:
            status = exc.code
            if path.startswith("/auth/") and status in {400, 401, 422}:
                raise CRMError(401, "Sign-in failed. Check your email and password.") from exc
            if status == 401:
                raise CRMError(401, "Your session has expired. Please sign in again.") from exc
            if status == 403:
                raise CRMError(403, "Your company role does not allow that change.") from exc
            if status in {400, 409, 422}:
                raise CRMError(status, "The record could not be saved. Check the fields and related records.") from exc
            raise CRMError(502, "Supabase could not complete the request.") from exc
        except (URLError, TimeoutError):
            raise CRMError(502, "Could not reach Supabase. Try again shortly.") from None

    def sign_in(self, email: str, password: str) -> dict:
        return self.request("/auth/v1/token", method="POST", params={"grant_type": "password"},
                            body={"email": email, "password": password})

    def rows(self, table: str, token: str, **filters) -> list[dict]:
        records = []
        while True:
            page = self.request(f"/rest/v1/{table}", token=token, params={
                "limit": 200, "offset": len(records), "order": "id", **filters,
            })
            records.extend(page)
            if len(page) < 200:
                return records

    def save(self, table: str, token: str, company_id: str, data: dict, record_id: str | None) -> None:
        params = {"select": "id"}
        if record_id:
            params.update(id=f"eq.{record_id}", company_id=f"eq.{company_id}")
        records = self.request(f"/rest/v1/{table}", token=token,
                               method="PATCH" if record_id else "POST", params=params,
                               body=data if record_id else {"company_id": company_id, **data},
                               prefer="return=representation")
        if not records:
            raise CRMError(404, "This record is unavailable or your role cannot change it.")

    def unlink(self, table: str, token: str, company_id: str, link_id: str, record_filter: dict) -> None:
        records = self.request(
            f"/rest/v1/{table}", token=token, method="DELETE",
            params={"select": "id", "id": f"eq.{link_id}", "company_id": f"eq.{company_id}",
                    **record_filter},
            prefer="return=representation",
        )
        if not records:
            raise CRMError(404, "This association is unavailable.")

    def rpc(self, function: str, token: str, **arguments):
        return self.request(f"/rest/v1/rpc/{function}", token=token, method="POST", body=arguments)
