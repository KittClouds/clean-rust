"""Trusted-side E012 relay. Only the prepared bundle is passed to the worker."""

from dataclasses import dataclass
from hashlib import file_digest, sha256
import http.client
import json
import os
from pathlib import Path
import re
from typing import NamedTuple


PRODUCTION_RUN = "rdc.e012.pc.family0.stage5.v1"
PUBLIC_BINDING_SHA256 = "aedacc233dcf782af150ac1e9c436a84131004db746f3ab8190a09af3dec4b8a"
RUNNER_SHA256 = "db319f36f02377d24cd341374cf29756ebbecd0c8e9b80b7d8d2a2ed6335b977"
CONFINEMENT_SHA256 = "701aa9117f625274995baa306390b701c702194ec33cbb5d54ec759c48674959"
HEX = re.compile(r"[0-9a-f]{64}")
IDENTITY = re.compile(r"sha256:[0-9a-f]{64}")
SAFE_ID = re.compile(r"[A-Za-z0-9][A-Za-z0-9._:-]{0,127}")
TASK_ID = re.compile(r"[0-9a-f]{32}")
PANEL_LIMIT = 128 * 1024
VARIANTS = ("reference", *(f"candidate-ordinal-{index}" for index in range(4)))


class RelayDenied(ValueError):
    """A bounded denial code. Never include transport errors or protected data."""


class Panel(NamedTuple):
    task_id: str
    panel_id: str
    artifact_id: str


PRODUCTION_PANELS = tuple(
    Panel(task, f"rdc.e012.stage5.family0.{task}", f"sha256:{digest}")
    for task, digest in (
        ("bea451c31f077e5d130a969af322d7cd", "35677e3fc0d2f3783f0f20a8eab0ce40d1047e7f5595b6674f32f1798430a44d"),
        ("945b957329a25fd9f17c88d0475f3ea1", "4d3ddc2d5c421b789f2bd7d4c148fee17d0062a4d12ba52ee3a10b83c606b263"),
        ("0853c564a8856a6a2aec1abf73c663a0", "5bcaa9fe0168c7b70dcf9641fa4f1ef214eab221aa6532d8f394df52b261e951"),
        ("e746771b06dcc6b36232b3bcafd215a6", "43955be166352108e3357a2408f006cb10ee6d436c13b53ce494ef723ac6a37a"),
    )
)


def _unique(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise RelayDenied("DUPLICATE_JSON_MEMBER")
        result[key] = value
    return result


def read_json(data):
    def invalid_constant(_value):
        raise RelayDenied("INVALID_JSON_CONSTANT")

    return json.loads(data, object_pairs_hook=_unique, parse_constant=invalid_constant)


def encode_json(value):
    return (json.dumps(value, sort_keys=True, indent=2, allow_nan=False) + "\n").encode("utf-8")


def create_file(path, data):
    with path.open("xb") as stream:
        stream.write(data)
        stream.flush()
        os.fsync(stream.fileno())


def digest_file(path):
    with path.open("rb") as stream:
        return file_digest(stream, "sha256").hexdigest()


@dataclass(frozen=True)
class Authorization:
    run_id: str
    stage_id: str
    actor_id: str
    authorization_id: str
    purpose: str


def parse_scope(record, expected_run, expected_panels):
    keys = {"run_id", "stage_id", "actor_id", "authorization_id", "purpose", "panels"}
    if type(record) is not dict or set(record) != keys:
        raise RelayDenied("INVALID_GRANT_SHAPE")
    if record["run_id"] != expected_run or record["purpose"] != "terminal":
        raise RelayDenied("GRANT_RUN_OR_PURPOSE_MISMATCH")
    for field in ("stage_id", "actor_id"):
        if type(record[field]) is not str or not SAFE_ID.fullmatch(record[field]):
            raise RelayDenied("INVALID_GRANT_ID")
    if type(record["authorization_id"]) is not str or not IDENTITY.fullmatch(record["authorization_id"]):
        raise RelayDenied("INVALID_AUTHORIZATION_ID")
    panels = record["panels"]
    if type(panels) is not list or len(panels) != 4 or len(expected_panels) != 4:
        raise RelayDenied("GRANT_PANEL_COUNT_MISMATCH")
    if panels != [panel._asdict() for panel in expected_panels]:
        raise RelayDenied("GRANT_PANEL_IDENTITY_MISMATCH")
    return Authorization(
        record["run_id"], record["stage_id"], record["actor_id"],
        record["authorization_id"], record["purpose"],
    )


def _request_id(grant, panel):
    identity = (grant.run_id, grant.stage_id, grant.actor_id, grant.authorization_id, panel.panel_id)
    digest = sha256("\n".join(identity).encode("ascii")).hexdigest()
    return f"e012-stage5-relay-v1:{digest}"


class Gateway:
    """One fixed loopback peer. A trusted verifier is called on each connected socket."""

    def __init__(self, port, token, verify_peer):
        if type(port) is not int or not 1 <= port <= 65535:
            raise RelayDenied("INVALID_GATEWAY_PORT")
        self._port = port
        self._token = token
        self._verify_peer = verify_peer

    def request(self, grant, panel):
        body = encode_json({
            "purpose": grant.purpose, "run_id": grant.run_id, "stage_id": grant.stage_id,
            "actor_id": grant.actor_id, "authorization_id": grant.authorization_id,
            "request_id": _request_id(grant, panel),
        })
        if not re.fullmatch(r"[A-Za-z0-9._~+/=-]{24,256}", self._token):
            raise RelayDenied("INVALID_RELAY_CREDENTIAL")
        connection = http.client.HTTPConnection("127.0.0.1", self._port, timeout=15)
        connection.auto_open = False
        try:
            connection.connect()
            if not self._verify_peer(connection.sock):
                raise RelayDenied("GATEWAY_PEER_IDENTITY_MISMATCH")
            connection.request("POST", f"/v1/panels/{panel.panel_id}/open", body, {
                "Authorization": f"Bearer {self._token}",
                "Content-Type": "application/json",
                "Connection": "close",
            })
            response = connection.getresponse()
            if response.status != 200:
                raise RelayDenied("PANEL_GATEWAY_DENIED")
            if response.getheader("Content-Type") != "application/octet-stream":
                raise RelayDenied("PANEL_GATEWAY_CONTENT_TYPE_MISMATCH")
            event = response.getheader("X-Exposure-Event")
            if not event or not IDENTITY.fullmatch(event):
                raise RelayDenied("PANEL_GATEWAY_EVENT_MISSING")
            data = response.read(PANEL_LIMIT + 1)
            if not 0 < len(data) <= PANEL_LIMIT:
                raise RelayDenied("PANEL_GATEWAY_SIZE_MISMATCH")
            return data, event
        except (OSError, http.client.HTTPException) as exc:
            raise RelayDenied("PANEL_GATEWAY_TRANSPORT_FAILURE") from exc
        finally:
            connection.close()


def acquire_panels(record, expected_run, expected_panels, gateway):
    """Verify the whole scope before I/O and return a bundle only after all checks."""
    grant = parse_scope(record, expected_run, expected_panels)
    panel_bytes, exposures = {}, []
    events = set()
    for panel in expected_panels:
        data, event = gateway.request(grant, panel)
        if len(data) > PANEL_LIMIT or f"sha256:{sha256(data).hexdigest()}" != panel.artifact_id:
            raise RelayDenied("PANEL_ARTIFACT_DIGEST_MISMATCH")
        if not IDENTITY.fullmatch(event) or event in events:
            raise RelayDenied("PANEL_EXPOSURE_IDENTITY_MISMATCH")
        panel_bytes[panel.task_id] = data
        events.add(event)
        exposures.append({
            **panel._asdict(), "bytes": len(data), "exposure_event": event,
            "request_id": _request_id(grant, panel),
        })
    return panel_bytes, exposures


def prepare_worker_binding(template, expected_panels, panel_bytes, input_root):
    """Create exact hidden files and the worker binding inside a private staging root."""
    tasks = template["tasks"]
    expected_tasks = tuple(panel.task_id for panel in expected_panels)
    if tuple(task["task_id"] for task in tasks) != expected_tasks or set(panel_bytes) != set(expected_tasks):
        raise RelayDenied("WORKER_TASK_SET_OR_ORDER_MISMATCH")
    allowed = {"task_id", "action_ids_by_producer_ordinal", "patches", "visible"}
    if any(set(task) != allowed for task in tasks):
        raise RelayDenied("WORKER_TEMPLATE_HAS_UNEXPECTED_MEMBERS")
    if set(template) != {
        "schema", "source", "source_verifier", "source_manifest", "tools",
        "rustup_home", "cargo_home", "command_timeout_seconds", "tasks",
    } or set(template["tools"]) != {"python", "cargo", "git"}:
        raise RelayDenied("WORKER_BINDING_HAS_UNEXPECTED_MEMBERS")
    for task, panel in zip(tasks, expected_panels):
        data = panel_bytes[panel.task_id]
        if f"sha256:{sha256(data).hexdigest()}" != panel.artifact_id:
            raise RelayDenied("WORKER_INPUT_DIGEST_MISMATCH")
        ids = task["action_ids_by_producer_ordinal"]
        if len(ids) != 4 or any(type(identifier) is not int for identifier in ids) or len(set(ids)) != 4:
            raise RelayDenied("WORKER_ACTION_ORDER_INVALID")
        if set(task["patches"]) != set(VARIANTS):
            raise RelayDenied("WORKER_VARIANT_SET_MISMATCH")
    for task, panel in zip(tasks, expected_panels):
        path = input_root / "tasks" / panel.task_id / "relay-hidden.rs"
        create_file(path, panel_bytes[panel.task_id])
        task["hidden"] = {"path": str(path), "sha256": panel.artifact_id.removeprefix("sha256:")}
    destination = input_root / "relay-binding.json"
    # The frozen runner visits variants in insertion order, with the reference first.
    create_file(destination, (json.dumps(template, indent=2, allow_nan=False) + "\n").encode("utf-8"))
    return destination


def load_public_binding(path):
    data = Path(path).read_bytes()
    if sha256(data).hexdigest() != PUBLIC_BINDING_SHA256:
        raise RelayDenied("PRODUCTION_PUBLIC_BINDING_DIGEST_MISMATCH")
    binding = read_json(data)
    if binding["run_id"] != PRODUCTION_RUN or binding["protected_inputs_opened"] is not False:
        raise RelayDenied("PRODUCTION_PUBLIC_BINDING_SCOPE_MISMATCH")
    if set(binding["verified_bindings"]) != {panel.task_id for panel in PRODUCTION_PANELS}:
        raise RelayDenied("PRODUCTION_PUBLIC_TASK_SET_MISMATCH")
    return binding
