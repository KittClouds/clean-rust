"""Synthetic tests for scope, transport, and receipt checks."""

from copy import deepcopy
from hashlib import sha256
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import os
from pathlib import Path
import tempfile
from threading import Thread
import unittest

from stage5_relay import (
    PRODUCTION_PANELS, PRODUCTION_RUN, Gateway, Panel, RelayDenied, acquire_panels,
    encode_json, parse_scope, read_json,
)
from stage5_relay_receipts import verify_job, verify_matrix


SYNTHETIC_RUN = "e012-relay-synthetic-v1"
TOKEN = "synthetic_fixture_never_a_live_credential"


def fixtures(hidden):
    panels = tuple(
        Panel(task, f"e012-relay-synthetic.{task}", f"sha256:{sha256(data).hexdigest()}")
        for task, data in hidden.items()
    )
    scope = {
        "run_id": SYNTHETIC_RUN, "stage_id": "stage5", "actor_id": "synthetic-relay",
        "authorization_id": "sha256:" + "a" * 64, "purpose": "terminal",
        "panels": [panel._asdict() for panel in panels],
    }
    return panels, scope


class SyntheticGateway:
    """Serve artificial Rust tests over the same bounded HTTP wire contract."""

    def __init__(self, panels, hidden, *, corruption=None):
        self.calls = []
        gateway = self
        by_path = {f"/v1/panels/{panel.panel_id}/open": panel for panel in panels}

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_args):
                return

            def do_POST(self):
                record = read_json(self.rfile.read(int(self.headers["Content-Length"])))
                authenticated = self.headers.get("Authorization") == f"Bearer {TOKEN}"
                gateway.calls.append((self.path, record, authenticated))
                if not authenticated or self.path not in by_path or corruption == "denied":
                    self.send_error(403)
                    return
                panel = by_path[self.path]
                data = hidden[panel.task_id]
                event_identity = f"sha256:{sha256(panel.panel_id.encode()).hexdigest()}"
                self.send_response(200)
                self.send_header("Content-Type", "application/octet-stream")
                if corruption != "missing-event":
                    self.send_header("X-Exposure-Event", (
                        "sha256:" + ("b" * 64) if corruption == "duplicate-event" else event_identity
                    ))
                self.end_headers()
                self.wfile.write(data + (b"!" if corruption == "body" else b""))

        self._server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self._thread = Thread(target=self._server.serve_forever, daemon=True)

    def __enter__(self):
        self._thread.start()
        return self

    def client(self, verify_peer=lambda sock: sock.getpeername()[0] == "127.0.0.1", token=TOKEN):
        return Gateway(self._server.server_port, token, verify_peer)

    def __exit__(self, *_args):
        self._server.shutdown()
        self._thread.join()
        self._server.server_close()


class ScopeTests(unittest.TestCase):
    def setUp(self):
        self.hidden = {f"{index:032x}": bytes([index + 1]) for index in range(4)}
        self.panels, self.scope = fixtures(self.hidden)

    def acquire(self, source, gateway):
        return acquire_panels(source, SYNTHETIC_RUN, self.panels, gateway)

    def test_exact_request_sequence_and_digest(self):
        with SyntheticGateway(self.panels, self.hidden) as server:
            opened, records = self.acquire(self.scope, server.client())
        self.assertEqual(opened, self.hidden)
        self.assertEqual([row["artifact_id"] for row in records], [panel.artifact_id for panel in self.panels])
        self.assertEqual([entry[0] for entry in server.calls], [
            f"/v1/panels/{panel.panel_id}/open" for panel in self.panels
        ])
        for (_, body, authenticated), row in zip(server.calls, records):
            self.assertTrue(authenticated)
            self.assertEqual(body["run_id"], SYNTHETIC_RUN)
            self.assertEqual(body["request_id"], row["request_id"])
            self.assertNotIn(TOKEN, repr(body))
        self.assertEqual(len({row["exposure_event"] for row in records}), 4)

    def test_mismatched_scope_never_contacts_gateway(self):
        corruptions = [
            lambda scope: scope["panels"].pop(),
            lambda scope: scope["panels"].append(scope["panels"][0]),
            lambda scope: scope["panels"].reverse(),
            lambda scope: scope["panels"][1].update(panel_id=scope["panels"][0]["panel_id"]),
            lambda scope: scope["panels"][0].update(artifact_id="sha256:" + "f" * 64),
            lambda scope: scope.update(run_id=PRODUCTION_RUN),
            lambda scope: scope.update(stage_id="foo/bar"),
            lambda scope: scope.update(actor_id="foo\r\nInjected"),
            lambda scope: scope.update(authorization_id="not-a-digest"),
            lambda scope: scope.update(master_token=TOKEN),
        ]
        with SyntheticGateway(self.panels, self.hidden) as server:
            for mutate in corruptions:
                with self.subTest(mutation=mutate):
                    scope = deepcopy(self.scope)
                    mutate(scope)
                    with self.assertRaises(RelayDenied):
                        self.acquire(scope, server.client())
        self.assertEqual(server.calls, [])

    def test_no_bearer_sent_to_unverified_socket(self):
        with SyntheticGateway(self.panels, self.hidden) as server:
            with self.assertRaisesRegex(RelayDenied, "GATEWAY_PEER_IDENTITY_MISMATCH"):
                self.acquire(self.scope, server.client(lambda _sock: False))
        self.assertEqual(server.calls, [])

    def test_body_event_and_authorization_denials(self):
        for mode, code, expected_calls in (
            ("body", "PANEL_ARTIFACT_DIGEST_MISMATCH", 1),
            ("missing-event", "PANEL_GATEWAY_EVENT_MISSING", 1),
            ("duplicate-event", "PANEL_EXPOSURE_IDENTITY_MISMATCH", 2),
            ("denied", "PANEL_GATEWAY_DENIED", 1),
        ):
            with self.subTest(mode=mode), SyntheticGateway(self.panels, self.hidden, corruption=mode) as server:
                with self.assertRaisesRegex(RelayDenied, code):
                    self.acquire(self.scope, server.client())
                self.assertEqual(len(server.calls), expected_calls)

    def test_production_policy_requires_exact_governed_set(self):
        scope = {**self.scope, "run_id": PRODUCTION_RUN, "panels": [panel._asdict() for panel in PRODUCTION_PANELS]}
        self.assertEqual(parse_scope(scope, PRODUCTION_RUN, PRODUCTION_PANELS).run_id, PRODUCTION_RUN)
        scope["panels"][2]["artifact_id"] = self.scope["panels"][2]["artifact_id"]
        with self.assertRaisesRegex(RelayDenied, "GRANT_PANEL_IDENTITY_MISMATCH"):
            parse_scope(scope, PRODUCTION_RUN, PRODUCTION_PANELS)

    def test_duplicate_json_members_and_non_json_constants_rejected(self):
        for damaged in (b'{"panels":[],"panels":[]}', b'{"limit":NaN}'):
            with self.assertRaises(RelayDenied):
                read_json(damaged)


class MatrixTests(unittest.TestCase):
    def test_malformed_job_counters_are_rejected(self):
        cwd = str(Path.cwd())
        expected_argv = [None] * 17 + ["worker.exe"]
        expected_argv[5], expected_argv[7] = cwd, "480"
        job = {
            "schema": "e012.pc.stage5-job-receipt.v1", "command": ["worker.exe"], "cwd": cwd,
            "exit_code": 0, "timed_out": False, "elapsed_ms": 4, "root_pid": 123,
            "limits": {"kill_on_job_close": True, "timeout_seconds": 480.0, "max_processes": 64,
                       "max_job_memory_mb": 4096, "max_process_memory_mb": None},
            "accounting": {"total_processes": 4, "active_processes_before_cleanup": 0,
                "active_processes_after_cleanup": 0, "total_terminated_processes": 0,
                "peak_process_memory_bytes": 12, "peak_job_memory_bytes": 25},
        }
        self.assertIsNone(verify_job(job, expected_argv))
        for field, value in (
            ("total_processes", True), ("total_processes", 0), ("active_processes_after_cleanup", False),
            ("active_processes_after_cleanup", 1), ("peak_job_memory_bytes", -1),
            ("peak_job_memory_bytes", 4096 * 1024 * 1024 + 1),
            ("peak_process_memory_bytes", 26), ("peak_process_memory_bytes", 12.0),
        ):
            with self.subTest(field=field, value=value):
                altered = deepcopy(job)
                altered["accounting"][field] = value
                with self.assertRaises(RelayDenied):
                    verify_job(altered, expected_argv)

    def test_rederive_and_reject_malformed_receipt(self):
        success = {"outcome": "PASS", "tests": [["one", "ok"]], "exit_code": 0, "elapsed_ms": 1}
        tasks = [{"task_id": str(index), "action_ids_by_producer_ordinal": [1, 2, 3, 4]} for index in range(4)]
        matrix = {
            "schema": "e012.pc.stage5-label-matrix.v1",
            "tasks": {
                task["task_id"]: {
                    variant: [
                        {"visible": deepcopy(success), "hidden": deepcopy(success)} for _ in range(2)
                    ] for variant in ("reference", *(f"candidate-ordinal-{i}" for i in range(4)))
                } for task in tasks
            },
            "derived_valid_sets": {task["task_id"]: [1, 2, 3, 4] for task in tasks},
        }
        self.assertEqual(verify_matrix(matrix, tasks)[0], 80)
        bad = deepcopy(matrix)
        bad["tasks"]["0"]["candidate-ordinal-0"][1]["hidden"]["tests"] = [["different-test", "ok"]]
        with self.assertRaisesRegex(RelayDenied, "MATRIX_REPEAT_DISAGREEMENT"):
            verify_matrix(bad, tasks)
        bad = deepcopy(matrix)
        bad["derived_valid_sets"]["0"] = []
        with self.assertRaisesRegex(RelayDenied, "MATRIX_DERIVED_SET_MISMATCH"):
            verify_matrix(bad, tasks)


if __name__ == "__main__":
    unittest.main()
