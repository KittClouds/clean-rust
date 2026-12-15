"""OAuth-protected remote MCP gateway for ORRÆNIX Workbench R02."""

from __future__ import annotations

import asyncio
import base64
import hashlib
import html
import json
import os
import secrets
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any
from urllib.parse import urlencode, urlsplit, urlunsplit

import jwt
import win32crypt
from mcp.server.auth.provider import (
    AccessToken,
    AuthorizationCode,
    AuthorizationParams,
    OAuthAuthorizationServerProvider,
    OAuthClientInformationFull,
    OAuthToken,
    RefreshToken,
    TokenError,
    RegistrationError,
    AuthorizeError,
)
from mcp.server.auth.middleware.auth_context import get_access_token
from mcp.server.auth.settings import AuthSettings, ClientRegistrationOptions
from mcp.server.lowlevel import Server
from mcp.server.streamable_http import MCP_SESSION_ID_HEADER
from mcp.server.transport_security import TransportSecuritySettings
from mcp.types import CallToolResult, ListToolsResult, TextContent, Tool
from pydantic import AnyHttpUrl
from starlette.requests import Request
from starlette.responses import HTMLResponse, JSONResponse, RedirectResponse, Response
from starlette.middleware.base import BaseHTTPMiddleware
from starlette.routing import Route
import uvicorn


PUBLIC_BASE = os.environ.get("ORRAENIX_GEMINI_PUBLIC_BASE", "").rstrip("/")
MCP_URL = PUBLIC_BASE + "/mcp"
ISSUER = PUBLIC_BASE
AGENT_ID = "orraenix-gemini-agent"
RESOURCE = MCP_URL
SCOPES = ["memory:read", "notebook:write"]
ROOT = Path(os.environ.get("ORRAENIX_GEMINI_HOME", r"D:\orraenix-gemini-r01"))
STATE_DIR = ROOT / "state"
HOST_CONFIG = ROOT / "gemini-agent.json"
WORKER = Path(r"D:\orraenix-workbench-r02\orraenix-workspace.exe")
ADAPTER = Path(r"D:\orraenix-workbench-r02\workbench.py")
ADAPTER_SHA256 = "432ed37575cf5d4117c2046c1ce5e954ae33c46bad6623d4cd7bff325dff26c3"
TOKEN_LIFETIME = 900
REFRESH_LIFETIME = 60 * 60 * 24 * 180
STATE_ENTROPY = b"ORRAENIX-GEMINI-R01-state-v1"
GOOGLE_REDIRECT_HOSTS = {
    "oauth-redirect.googleusercontent.com",
    "oauth-redirect-sandbox.googleusercontent.com",
    "oauth-redirect-test.googleusercontent.com",
}


def dpapi_protect(data: bytes) -> bytes:
    return win32crypt.CryptProtectData(data, "ORRAENIX Gemini state", STATE_ENTROPY, None, None, 0)


def dpapi_unprotect(data: bytes) -> bytes:
    return win32crypt.CryptUnprotectData(data, STATE_ENTROPY, None, None, 0)[1]


def read_protected(path: Path, default: Any) -> Any:
    if not path.exists():
        return default
    try:
        return json.loads(dpapi_unprotect(path.read_bytes()))
    except Exception as exc:
        raise RuntimeError(f"Protected state is unreadable: {path.name}") from exc


def write_protected(path: Path, value: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    payload = dpapi_protect(json.dumps(value, separators=(",", ":")).encode("utf-8"))
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_bytes(payload)
    os.replace(temporary, path)


def redirect_allowed(raw: Any) -> bool:
    try:
        parsed = urlsplit(str(raw))
        return (
            parsed.scheme == "https"
            and parsed.hostname in GOOGLE_REDIRECT_HOSTS
            and parsed.port is None
            and parsed.username is None
            and parsed.password is None
            and (parsed.path.startswith("/r/") or parsed.path.startswith("/a/"))
            and not parsed.fragment
        )
    except ValueError:
        return False


def jwt_decode(token: str, key: bytes, expected_kind: str) -> dict[str, Any] | None:
    try:
        claims = jwt.decode(
            token,
            key,
            algorithms=["HS256"],
            issuer=ISSUER,
            audience=RESOURCE,
            options={"require": ["iss", "aud", "exp", "iat", "jti", "sub", "kind"]},
        )
        if claims.get("kind") != expected_kind or claims.get("sub") != AGENT_ID:
            return None
        return claims
    except jwt.PyJWTError:
        return None


class GeminiOAuthProvider(OAuthAuthorizationServerProvider[AuthorizationCode, RefreshToken, AccessToken]):
    def __init__(self) -> None:
        STATE_DIR.mkdir(parents=True, exist_ok=True)
        key_path = STATE_DIR / "signing-key.dpapi"
        if key_path.exists():
            self.signing_key = dpapi_unprotect(key_path.read_bytes())
        else:
            self.signing_key = secrets.token_bytes(32)
            key_path.write_bytes(dpapi_protect(self.signing_key))
        if len(self.signing_key) != 32:
            raise RuntimeError("Invalid protected OAuth signing key")
        stored = read_protected(STATE_DIR / "oauth-state.dpapi", {"clients": [], "revoked": []})
        self.clients: dict[str, OAuthClientInformationFull] = {
            row["client_id"]: OAuthClientInformationFull.model_validate(row)
            for row in stored.get("clients", [])
        }
        self.revoked: set[str] = set(stored.get("revoked", []))
        self.pending: dict[str, dict[str, Any]] = {}
        self.codes: dict[str, AuthorizationCode] = {}
        self.admin_sessions: dict[str, tuple[str, float]] = {}
        self._lock = asyncio.Lock()

    def persist(self) -> None:
        write_protected(
            STATE_DIR / "oauth-state.dpapi",
            {"clients": [client.model_dump(mode="json") for client in self.clients.values()],
             "revoked": sorted(self.revoked)},
        )

    async def get_client(self, client_id: str) -> OAuthClientInformationFull | None:
        return self.clients.get(client_id)

    async def register_client(self, client_info: OAuthClientInformationFull) -> None:
        if not client_info.redirect_uris or not all(redirect_allowed(uri) for uri in client_info.redirect_uris):
            raise RegistrationError("invalid_redirect_uri", "Only Google Gemini OAuth callback URLs are accepted")
        if client_info.response_types != ["code"]:
            raise RegistrationError("invalid_client_metadata", "Only authorization-code clients are supported")
        if client_info.scope:
            requested = set(client_info.scope.split())
            if not requested.issubset(set(SCOPES)):
                raise RegistrationError("invalid_client_metadata", "Requested scope is not available")
        self.clients[client_info.client_id] = client_info
        self.persist()

    async def authorize(self, client: OAuthClientInformationFull, params: AuthorizationParams) -> str:
        requested = list(params.scopes or SCOPES)
        if not requested or not set(requested).issubset(set(SCOPES)):
            raise AuthorizeError("invalid_scope", "The requested scope is unavailable")
        if params.resource and params.resource.rstrip("/") != RESOURCE.rstrip("/"):
            raise AuthorizeError("invalid_target", "The requested resource is not this Workbench")
        tx = secrets.token_urlsafe(32)
        async with self._lock:
            now = time.time()
            self.pending = {key: row for key, row in self.pending.items() if row["expires"] > now}
            self.pending[tx] = {
                "client_id": client.client_id,
                "client_name": client.client_name or "Gemini Connected App",
                "scopes": requested,
                "state": params.state,
                "redirect_uri": str(params.redirect_uri),
                "redirect_uri_provided_explicitly": params.redirect_uri_provided_explicitly,
                "code_challenge": params.code_challenge,
                "resource": params.resource or RESOURCE,
                "expires": now + 600,
                "decision": "pending",
            }
        return f"{PUBLIC_BASE}/oauth/consent?tx={tx}"

    async def load_authorization_code(self, client: OAuthClientInformationFull, authorization_code: str) -> AuthorizationCode | None:
        code = self.codes.get(authorization_code)
        if code and code.client_id == client.client_id and code.expires_at > time.time():
            return code
        return None

    def _issue(self, client_id: str, scopes: list[str], kind: str, ttl: int, resource: str) -> str:
        now = int(time.time())
        claims = {
            "iss": ISSUER, "aud": RESOURCE, "sub": AGENT_ID, "client_id": client_id,
            "scope": scopes, "kind": kind, "iat": now, "exp": now + ttl,
            "jti": secrets.token_urlsafe(24), "resource": resource,
        }
        return jwt.encode(claims, self.signing_key, algorithm="HS256")

    def _oauth_token(self, client_id: str, scopes: list[str], resource: str) -> OAuthToken:
        access = self._issue(client_id, scopes, "access", TOKEN_LIFETIME, resource)
        refresh = self._issue(client_id, scopes, "refresh", REFRESH_LIFETIME, resource)
        return OAuthToken(access_token=access, expires_in=TOKEN_LIFETIME,
                          scope=" ".join(scopes), refresh_token=refresh)

    async def exchange_authorization_code(self, client: OAuthClientInformationFull, authorization_code: AuthorizationCode) -> OAuthToken:
        self.codes.pop(authorization_code.code, None)
        if authorization_code.client_id != client.client_id or authorization_code.expires_at <= time.time():
            raise TokenError("invalid_grant", "Authorization code expired or does not match")
        if not set(authorization_code.scopes).issubset(set(SCOPES)):
            raise TokenError("invalid_scope", "The requested scope is unavailable")
        return self._oauth_token(client.client_id, authorization_code.scopes, authorization_code.resource or RESOURCE)

    async def load_refresh_token(self, client: OAuthClientInformationFull, refresh_token: str) -> RefreshToken | None:
        claims = jwt_decode(refresh_token, self.signing_key, "refresh")
        if not claims or claims.get("client_id") != client.client_id or claims["jti"] in self.revoked:
            return None
        scopes = claims.get("scope")
        if not isinstance(scopes, list) or not set(scopes).issubset(set(SCOPES)):
            return None
        return RefreshToken(token=refresh_token, client_id=client.client_id, scopes=scopes,
                            expires_at=claims["exp"], resource=claims.get("resource", RESOURCE), subject=AGENT_ID)

    async def exchange_refresh_token(self, client: OAuthClientInformationFull, refresh_token: RefreshToken, scopes: list[str]) -> OAuthToken:
        prior = await self.load_refresh_token(client, refresh_token.token)
        if prior is None:
            raise TokenError("invalid_grant", "Refresh token expired or revoked")
        granted = scopes or prior.scopes
        if not set(granted).issubset(set(prior.scopes)):
            raise TokenError("invalid_scope", "Refresh cannot broaden the existing grant")
        claims = jwt_decode(prior.token, self.signing_key, "refresh")
        self.revoked.add(claims["jti"])
        self.persist()
        return self._oauth_token(client.client_id, granted, prior.resource or RESOURCE)

    async def load_access_token(self, token: str) -> AccessToken | None:
        claims = jwt_decode(token, self.signing_key, "access")
        if not claims or claims["jti"] in self.revoked:
            return None
        scopes = claims.get("scope")
        if not isinstance(scopes, list) or not set(scopes).issubset(set(SCOPES)):
            return None
        return AccessToken(token=token, client_id=claims["client_id"], scopes=scopes,
                           expires_at=claims["exp"], resource=claims.get("resource", RESOURCE),
                           subject=AGENT_ID, claims=claims)

    async def verify_token(self, token: str) -> AccessToken | None:
        return await self.load_access_token(token)

    async def revoke_token(self, token: AccessToken | RefreshToken) -> None:
        claims = jwt_decode(token.token, self.signing_key, "access") or jwt_decode(token.token, self.signing_key, "refresh")
        if claims:
            self.revoked.add(claims["jti"])
            self.persist()

    async def approve(self, tx: str, decision: str) -> bool:
        async with self._lock:
            row = self.pending.get(tx)
            if not row or row["expires"] <= time.time() or row["decision"] != "pending":
                return False
            row["decision"] = decision
            if decision == "approve":
                code = secrets.token_urlsafe(32)
                self.codes[code] = AuthorizationCode(
                    code=code, scopes=row["scopes"], expires_at=time.time() + 180,
                    client_id=row["client_id"], code_challenge=row["code_challenge"],
                    redirect_uri=row["redirect_uri"],
                    redirect_uri_provided_explicitly=row["redirect_uri_provided_explicitly"],
                    resource=row["resource"], subject=AGENT_ID,
                )
                row["code"] = code
            return True


provider = GeminiOAuthProvider()


def owner_only(request: Request) -> bool:
    peer = request.client.host if request.client else ""
    host = request.headers.get("host", "").lower()
    return peer in {"127.0.0.1", "::1"} and "cf-connecting-ip" not in request.headers and host in {
        "127.0.0.1:4197", "localhost:4197", "[::1]:4197"
    }


async def consent(request: Request) -> Response:
    tx = request.query_params.get("tx", "")
    row = provider.pending.get(tx)
    if not row or row["expires"] <= time.time():
        return HTMLResponse("<h1>Authorization request expired</h1>", status_code=410)
    name = html.escape(row["client_name"])
    scopes = html.escape(", ".join(row["scopes"]))
    content = f"""<!doctype html><meta charset=utf-8><meta name=viewport content='width=device-width'>
<meta http-equiv=Content-Security-Policy content=\"default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'\">
<title>ORRÆNIX Workbench approval</title><main><h1>ORRÆNIX Workbench R02</h1>
<p>Waiting for owner approval for <b>{name}</b>.</p><p>Requested access: <code>{scopes}</code></p>
<p>Approve this request in the local Workbench approval page on this computer.</p><p id=s>Waiting…</p></main>
<script>const tx={json.dumps(tx)}; async function poll(){{try{{let r=await fetch('/oauth/consent/status?tx='+encodeURIComponent(tx),{{cache:'no-store'}});let j=await r.json();if(j.status==='approved'){{location.replace('/oauth/consent/finish?tx='+encodeURIComponent(tx));return}}if(j.status==='denied'){{document.getElementById('s').textContent='The owner denied this request.';return}}if(j.status==='expired'){{document.getElementById('s').textContent='This request expired. Restart the connection in Gemini.';return}}}}catch{{}}setTimeout(poll,1200)}}poll();</script>"""
    return HTMLResponse(content, headers={"Cache-Control": "no-store", "Referrer-Policy": "no-referrer"})


async def consent_status(request: Request) -> Response:
    tx = request.query_params.get("tx", "")
    row = provider.pending.get(tx)
    decision = row["decision"] if row and row["expires"] > time.time() else "expired"
    status = {"approve": "approved", "deny": "denied"}.get(decision, decision)
    return JSONResponse({"status": status}, headers={"Cache-Control": "no-store"})


async def consent_finish(request: Request) -> Response:
    tx = request.query_params.get("tx", "")
    row = provider.pending.get(tx)
    if not row or row["decision"] != "approve" or row["expires"] <= time.time():
        return HTMLResponse("<h1>Authorization not approved</h1>", status_code=403)
    query = {"code": row.pop("code")}
    if row.get("state") is not None:
        query["state"] = row["state"]
    parsed = urlsplit(row["redirect_uri"])
    location = urlunsplit((parsed.scheme, parsed.netloc, parsed.path, urlencode(query), parsed.fragment))
    provider.pending.pop(tx, None)
    return RedirectResponse(location, status_code=302, headers={"Cache-Control": "no-store", "Referrer-Policy": "no-referrer"})


async def owner_requests(request: Request) -> Response:
    if not owner_only(request):
        return Response(status_code=404)
    cookie = request.cookies.get("orx_owner")
    valid_session = bool(cookie and cookie in provider.admin_sessions and provider.admin_sessions[cookie][1] > time.time())
    if not valid_session:
        cookie = secrets.token_urlsafe(32)
        csrf = secrets.token_urlsafe(32)
        provider.admin_sessions[cookie] = (csrf, time.time() + 1800)
    else:
        csrf = provider.admin_sessions[cookie][0]
    entries = []
    for tx, row in list(provider.pending.items()):
        if row["decision"] == "pending" and row["expires"] > time.time():
            title = html.escape(row["client_name"])
            scopes = html.escape(", ".join(row["scopes"]))
            entries.append(
                f"<article><b>{title}</b><p>Access: {scopes}</p>"
                f"<form method=post action=/owner/decision>"
                f"<input type=hidden name=csrf value=\"{html.escape(csrf)}\">"
                f"<input type=hidden name=tx value=\"{html.escape(tx)}\">"
                f"<button name=decision value=approve>Approve this Gemini connection</button>"
                f"<button name=decision value=deny>Deny</button></form></article>"
            )
    body = "".join(entries) or "<p>No pending Gemini requests.</p>"
    response = HTMLResponse(f"""<!doctype html><meta charset=utf-8><meta name=viewport content='width=device-width'>
<title>Local ORRÆNIX approvals</title><h1>ORRÆNIX Workbench R02 · local approvals</h1>
<p>This page only works from this computer. Approve only a Gemini request you just initiated.</p>{body}""",
        headers={"Cache-Control": "no-store", "Referrer-Policy": "no-referrer", "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'"})
    if not valid_session:
        response.set_cookie("orx_owner", cookie, httponly=True, samesite="strict", secure=False, max_age=1800)
    return response


async def owner_decision(request: Request) -> Response:
    if not owner_only(request):
        return Response(status_code=404)
    cookie = request.cookies.get("orx_owner")
    session = provider.admin_sessions.get(cookie or "")
    session_valid = bool(session and session[1] > time.time())
    if not session_valid:
        return HTMLResponse(
            "<h1>Approval session expired</h1><p>Reload the local approvals page and try again.</p>",
            status_code=403,
            headers={"Cache-Control": "no-store", "Referrer-Policy": "no-referrer"},
        )
    form = await request.form()
    csrf_valid = bool(
        secrets.compare_digest(str(form.get("csrf", "")), session[0])
    )
    if not csrf_valid:
        return HTMLResponse(
            "<h1>Approval token did not match</h1><p>Reload the local approvals page and try again.</p>",
            status_code=403,
            headers={"Cache-Control": "no-store", "Referrer-Policy": "no-referrer"},
        )
    decision = str(form.get("decision", ""))
    if decision not in {"approve", "deny"}:
        return Response("Invalid decision.", status_code=400)
    if not await provider.approve(str(form.get("tx", "")), decision):
        return Response("The request expired or was already handled.", status_code=410)
    return RedirectResponse("/owner/requests", status_code=303, headers={"Cache-Control": "no-store"})


def load_adapter():
    if hashlib.sha256(ADAPTER.read_bytes()).hexdigest() != ADAPTER_SHA256:
        raise RuntimeError("Pinned R02 adapter changed; refusing to start")
    import importlib.util
    spec = importlib.util.spec_from_file_location("orraenix_r02_workbench", ADAPTER)
    if spec is None or spec.loader is None:
        raise RuntimeError("Could not load the pinned R02 adapter")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return r08(module.Governed(module.Workbench(WORKER, HOST_CONFIG)), "gemini")

def r08(base,channel):
    import hashlib,importlib.util
    root=Path('C:/phoenix-bin/orraenix-r08-live')
    for file,pin in {'gemini_instruments.py': '0e0105a8764b2c6c6cc8cee719186d0c0883c1fa2829a1cba2385b9b093a66ca', 'composed_workbench_loom.py': 'b785b1383beec72f9fc97d768d01534d57409b3a5b607d267246fe8cfb480412', 'workbench_fdr11_rc.py': '18a0e2f3f0c45c1d47028a955a0f1944ae1989b6898ac93ca52c1fc669e067c4', 'raw-tool-descriptors.json': 'd710cccf189f64c6da9eb45f7a2958bac2eaabe6132dbd572df111f9cb4053b1', 'loom_mcp_server.exe': '89c6a4434f62b233a7855bbefa7cf154469dd476acd35496d936ad67d7b153c3'}.items():
        if hashlib.sha256((root/file).read_bytes()).hexdigest()!=pin:raise RuntimeError('Instrument pin changed')
    spec=importlib.util.spec_from_file_location("r08_instruments",root/'gemini_instruments.py')
    mod=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod.Instruments(base,channel)




def make_server(adapter: Any) -> Server:
    tools = [Tool.model_validate(item) for item in adapter.tools.values()]

    async def list_tools(_ctx, _params):
        return ListToolsResult(tools=tools)

    async def call_tool(_ctx, params):
        token = get_access_token()
        if token is None:
            return CallToolResult(content=[TextContent(type="text", text="Authentication required")], isError=True)
        if "memory:read" not in token.scopes:
            return CallToolResult(content=[TextContent(type="text", text="Read scope required")], isError=True)
        if params.name not in adapter.tools:
            return CallToolResult(content=[TextContent(type="text", text="Unknown tool")], isError=True)
        tool = adapter.tools[params.name]
        if tool.get("annotations", {}).get("readOnlyHint") is False and "notebook:write" not in token.scopes:
            return CallToolResult(content=[TextContent(type="text", text="This grant does not include Notebook write access")], isError=True)
        result = adapter.dispatch("tools/call", {"name": params.name, "arguments": params.arguments or {}})
        if "error" in result:
            return CallToolResult(content=[TextContent(type="text", text=result["error"].get("message", "Request failed"))], isError=True)
        native_result = result.get("result", {})
        try:
            return CallToolResult.model_validate(native_result)
        except Exception:
            return CallToolResult(content=[TextContent(type="text", text=json.dumps(native_result, ensure_ascii=False))])

    return Server(
        name="orraenix-workbench-r02-gemini",
        version="0.1.0",
        instructions="ORRÆNIX Workbench R02 for an independently authenticated Gemini principal. Read admitted memory; write only Notebook notes, observations, annotations, and Lifeboats. Every write requires owner-granted OAuth and Gemini confirms write actions.",
        on_list_tools=list_tools,
        on_call_tool=call_tool,
    )


class OAuthTraceMiddleware(BaseHTTPMiddleware):
    """Record OAuth handshake outcomes without recording credentials or request data."""

    async def dispatch(self, request: Request, call_next):
        watched = {
            "/register", "/authorize", "/token", "/userinfo",
            "/oauth/consent", "/oauth/consent/status", "/oauth/consent/finish",
            "/mcp",
        }
        if request.url.path not in watched:
            return await call_next(request)
        status = 500
        try:
            response = await call_next(request)
            status = response.status_code
            return response
        finally:
            event = {
                "time": datetime.now(timezone.utc).isoformat(),
                "method": request.method,
                "path": request.url.path,
                "status": status,
            }
            trace_path = STATE_DIR / "gateway-http-events.jsonl"
            try:
                with trace_path.open("a", encoding="utf-8") as trace:
                    trace.write(json.dumps(event, separators=(",", ":")) + "\n")
            except OSError:
                pass


def create_app() -> Any:
    if not PUBLIC_BASE.startswith("https://"):
        raise RuntimeError("ORRAENIX_GEMINI_PUBLIC_BASE must be the final HTTPS origin")
    if not HOST_CONFIG.is_file() or not WORKER.is_file() or not ADAPTER.is_file():
        raise RuntimeError("R02 runtime or the Gemini principal profile is missing")
    provider_obj = provider
    adapter = load_adapter()
    auth = AuthSettings(
        issuer_url=AnyHttpUrl(ISSUER),
        resource_server_url=AnyHttpUrl(MCP_URL),
        required_scopes=SCOPES,
        validate_token_resource=True,
        client_registration_options=ClientRegistrationOptions(
            enabled=True,
            client_secret_expiry_seconds=None,
            valid_scopes=SCOPES,
            default_scopes=SCOPES,
        ),
    )
    custom = [
        Route("/oauth/consent", consent, methods=["GET"]),
        Route("/oauth/consent/status", consent_status, methods=["GET"]),
        Route("/oauth/consent/finish", consent_finish, methods=["GET"]),
        Route("/owner/requests", owner_requests, methods=["GET"]),
        Route("/owner/decision", owner_decision, methods=["POST"]),
    ]
    public_host = urlsplit(PUBLIC_BASE).netloc
    app = make_server(adapter).streamable_http_app(
        streamable_http_path="/mcp",
        json_response=True,
        stateless_http=True,
        auth=auth,
        auth_server_provider=provider_obj,
        token_verifier=provider_obj,
        custom_starlette_routes=custom,
        host="127.0.0.1",
        transport_security=TransportSecuritySettings(
            enable_dns_rebinding_protection=True,
            allowed_hosts=[public_host, "127.0.0.1:*", "localhost:*"],
            allowed_origins=[PUBLIC_BASE],
        ),
        max_request_body_size=1_048_576,
    )
    app.add_middleware(OAuthTraceMiddleware)
    return app


if __name__ == "__main__":
    if not PUBLIC_BASE:
        raise SystemExit("Set ORRAENIX_GEMINI_PUBLIC_BASE before starting")
    uvicorn.run(create_app(), host="127.0.0.1", port=4197, access_log=False, log_level="warning")
