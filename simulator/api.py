"""Client for the local Supabase stack, with the standard library only.

Everything an attendee does goes through the same public API as the app, with the JWT of
that attendee, so the Row-Level Security policies apply. The secret key is only used to
create the fake accounts already confirmed, without opening a confirmation email.
"""

import json
import shutil
import subprocess
from dataclasses import dataclass
from typing import Any
from urllib.error import HTTPError
from urllib.parse import urlencode, urlsplit
from urllib.request import Request, urlopen

# The Edge Function waits up to 5 s for the route service.
TIMEOUT_S = 15


class SimulatorError(Exception):
    """A problem explained to whoever runs the simulator, without a traceback."""


class ApiError(Exception):
    def __init__(self, status: int, code: str | None, body: str):
        super().__init__(f"HTTP {status}: {body}")
        self.status = status
        self.code = code


@dataclass(frozen=True)
class Config:
    url: str
    publishable_key: str
    secret_key: str


def require_local(url: str) -> None:
    """Fake accounts must never be created in the hosted project."""
    if urlsplit(url).hostname not in ("127.0.0.1", "localhost"):
        raise SimulatorError(f"The simulator only runs against a local stack, not {url}")


def read_local_config() -> Config:
    """Asks the Supabase CLI for the URL and keys, so no key is written in a file."""
    cli = shutil.which("supabase")
    if cli is None:
        raise SimulatorError("The Supabase CLI is not installed or not in the PATH")
    result = subprocess.run(
        [cli, "status", "--output", "json"], capture_output=True, encoding="utf-8"
    )
    if result.returncode != 0:
        raise SimulatorError(
            f"The local stack is not running: run `supabase start`.\n{result.stderr}"
        )
    status = json.loads(result.stdout)
    return Config(status["API_URL"], status["PUBLISHABLE_KEY"], status["SECRET_KEY"])


class SupabaseApi:
    def __init__(self, config: Config):
        require_local(config.url)
        self._config = config

    def create_user(self, email: str, password: str, display_name: str) -> None:
        """Creates a confirmed account, or does nothing if it already exists."""
        try:
            self._request(
                "POST",
                "/auth/v1/admin/users",
                {
                    "email": email,
                    "password": password,
                    "email_confirm": True,
                    "user_metadata": {"display_name": display_name},
                },
                key=self._config.secret_key,
            )
        except ApiError as error:
            if error.code != "email_exists":
                raise

    def sign_in(self, email: str, password: str) -> str:
        """Returns the JWT (access token) of the user."""
        session = self._request(
            "POST",
            "/auth/v1/token?grant_type=password",
            {"email": email, "password": password},
        )
        return session["access_token"]

    def join_event(self, token: str, invite_code: str) -> str:
        """Returns the id of the event. Joining twice is allowed."""
        return self._request(
            "POST", "/rest/v1/rpc/join_event", {"code": invite_code}, token=token
        )

    def event(self, token: str, event_id: str) -> dict[str, Any]:
        query = urlencode({"id": f"eq.{event_id}", "select": "title,place_lat,place_lng"})
        return self._request("GET", f"/rest/v1/events?{query}", token=token)[0]

    def update_location(self, token: str, update: dict[str, Any]) -> dict[str, Any]:
        """Shares a position. Returns distance_m and eta_s, both null without a route."""
        return self._request("POST", "/functions/v1/update-location", update, token=token)

    def stop_sharing(self, token: str, event_id: str) -> None:
        # No user in the filter: the policy only lets users delete their own position.
        query = urlencode({"event_id": f"eq.{event_id}"})
        self._request("DELETE", f"/rest/v1/live_locations?{query}", token=token)

    def _request(
        self,
        method: str,
        path: str,
        body: dict[str, Any] | None = None,
        *,
        token: str | None = None,
        key: str | None = None,
    ) -> Any:
        headers = {
            "apikey": key or self._config.publishable_key,
            "Content-Type": "application/json",
        }
        if token is not None:
            headers["Authorization"] = f"Bearer {token}"
        data = None if body is None else json.dumps(body).encode()
        request = Request(self._config.url + path, data, headers, method=method)
        try:
            with urlopen(request, timeout=TIMEOUT_S) as response:
                content = response.read()
        except HTTPError as error:
            raise to_api_error(error.code, error.read().decode(errors="replace")) from None
        return json.loads(content) if content else None


def to_api_error(status: int, body: str) -> ApiError:
    """Each service names its error code differently."""
    try:
        fields = json.loads(body)
    except json.JSONDecodeError:
        fields = None
    if not isinstance(fields, dict):
        return ApiError(status, None, body)
    # Auth: error_code. Data API: code. Edge Function: error.
    code = fields.get("error_code") or fields.get("code") or fields.get("error")
    return ApiError(status, code, body)
