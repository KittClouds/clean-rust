"""Reusable ORRÆNIX Workbench R02 registration helper (website-agent.json only)."""

from __future__ import annotations

import hashlib
import json
import subprocess
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Tuple

REPO_ROOT = Path(r"C:\code land\clean-rust")
CAMP_ROOT = REPO_ROOT / "experiments" / "lg-c01-intervention-observatory-v01"
WORKBENCH_PY = Path(r"D:\orraenix-workbench-r02\workbench.py")
WORKBENCH_EXE = Path(r"D:\orraenix-workbench-r02\orraenix-workspace.exe")
AGENT_PROFILE = Path(r"D:\orraenix-workbench-r02\website-agent.json")


def sha256_file(path: Path) -> Tuple[int, str]:
    h = hashlib.sha256()
    size = 0
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            size += len(chunk)
            h.update(chunk)
    return size, h.hexdigest()


class StdioMcpClient:
    def __init__(self, cmd: List[str]) -> None:
        self.proc = subprocess.Popen(
            cmd,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            bufsize=1,
        )
        self._req_id = 0

    def request(self, method: str, params: Dict[str, Any] | None = None) -> Dict[str, Any]:
        self._req_id += 1
        msg: Dict[str, Any] = {"jsonrpc": "2.0", "id": self._req_id, "method": method}
        if params is not None:
            msg["params"] = params
        assert self.proc.stdin is not None and self.proc.stdout is not None
        self.proc.stdin.write(json.dumps(msg) + "\n")
        self.proc.stdin.flush()
        while True:
            line = self.proc.stdout.readline()
            if not line:
                stderr = self.proc.stderr.read() if self.proc.stderr else ""
                raise RuntimeError(f"Workbench EOF during {method}; stderr={stderr}")
            line = line.strip()
            if not line:
                continue
            resp = json.loads(line)
            if resp.get("id") == self._req_id:
                return resp

    def notify(self, method: str, params: Dict[str, Any] | None = None) -> None:
        msg: Dict[str, Any] = {"jsonrpc": "2.0", "method": method}
        if params is not None:
            msg["params"] = params
        assert self.proc.stdin is not None
        self.proc.stdin.write(json.dumps(msg) + "\n")
        self.proc.stdin.flush()

    def call_tool(self, name: str, arguments: Dict[str, Any]) -> Dict[str, Any]:
        resp = self.request("tools/call", {"name": name, "arguments": arguments})
        if "error" in resp:
            return {"_rpc_error": resp["error"]}
        result = resp.get("result", {})
        is_err = bool(result.get("isError", False))
        parsed: Any = result
        content = result.get("content", [])
        if content and isinstance(content, list) and "text" in content[0]:
            raw_txt = content[0]["text"]
            try:
                parsed = json.loads(raw_txt)
            except Exception:
                parsed = {"raw_text": raw_txt}
        return {"isError": is_err, "data": parsed}

    def close(self) -> None:
        try:
            if self.proc.stdin:
                self.proc.stdin.close()
            self.proc.wait(timeout=5)
        except Exception:
            self.proc.kill()


def register_attempt(
    campaign: str,
    run_slug: str,
    attempt: str,
    title: str,
    summary_text: str,
    artifact_paths: List[Tuple[str, str]],
    status: str = "completed",
    related_refs: List[str] | None = None,
) -> Dict[str, Any]:
    """Publish Notebook record, verify readback SHA-256, register in Library, verify Library records."""
    artifact_lines: List[str] = []
    artifact_manifest: List[Dict[str, Any]] = []
    for label, rel in artifact_paths:
        p = REPO_ROOT / rel
        size, digest = sha256_file(p)
        artifact_manifest.append({"label": label, "path": rel, "bytes": size, "sha256_client": digest})
        artifact_lines.append(f"- {label}: {rel} | {size} bytes | sha256 {digest} (client-computed)")

    ts_utc = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    local_id = f"research-run-{campaign}-{run_slug}-{attempt}"
    pub_op_id = f"{campaign}-{run_slug}-{attempt}-nb-pub-01"
    reg_op_id = f"{campaign}-{run_slug}-{attempt}-lib-reg-01"

    lines = [
        f"[record=research_run | campaign={campaign} | run={run_slug} | attempt={attempt} | status={status} | authority=proposed | retention=metadata_only | review=ai_only, no independent human adjudication | produced_by=antigravity_maeris (self-declared)]",
        "",
        f"Registered {ts_utc}. Root: C:/code land/clean-rust. Disposition: exploratory, qualification HOLD, C01-02+/ARIADNE/VELARI HOLD, AMPHORA SEALED.",
        "",
        f"Summary: {summary_text}",
        "",
        "Artifacts:",
        *artifact_lines,
    ]
    if related_refs:
        lines.extend(["", f"Related runs: {', '.join(related_refs)}"])

    record_text = "\n".join(lines)
    record_bytes = record_text.encode("utf-8")
    assert len(record_bytes) < 16384, f"Record too large: {len(record_bytes)} bytes"
    record_sha256 = hashlib.sha256(record_bytes).hexdigest()

    manifests_dir = CAMP_ROOT / "manifests"
    manifests_dir.mkdir(parents=True, exist_ok=True)
    record_file = manifests_dir / f"WORKBENCH-RECORD-{attempt.upper()}-{run_slug}.md"
    record_file.write_text(record_text, encoding="utf-8")

    receipt: Dict[str, Any] = {
        "timestamp_utc": ts_utc,
        "local_id": local_id,
        "pub_op_id": pub_op_id,
        "reg_op_id": reg_op_id,
        "record_bytes": len(record_bytes),
        "record_sha256_client": record_sha256,
        "artifacts": artifact_manifest,
    }

    if not (WORKBENCH_PY.exists() and WORKBENCH_EXE.exists() and AGENT_PROFILE.exists()):
        receipt["workbench_status"] = "UNREACHABLE_MISSING_FILES"
        return receipt

    client = StdioMcpClient(
        [sys.executable, "-I", "-B", str(WORKBENCH_PY), str(WORKBENCH_EXE), str(AGENT_PROFILE)]
    )
    try:
        client.request(
            "initialize",
            {
                "protocolVersion": "2024-11-05",
                "capabilities": {},
                "clientInfo": {"name": "lg-c01-registrar", "version": "0.2"},
            },
        )
        client.notify("notifications/initialized", {})

        pre_check = client.call_tool(
            "orraenix_record_current", {"domain": "notebook", "local_id": local_id}
        )
        receipt["pre_check"] = pre_check
        if not pre_check.get("isError", False):
            raise RuntimeError(f"local_id {local_id} already exists! Refusing to overwrite.")

        pub_resp = client.call_tool(
            "orraenix_document_publish",
            {
                "domain": "notebook",
                "local_id": local_id,
                "title": title,
                "operation_id": pub_op_id,
                "text": record_text,
                "shared": True,
            },
        )
        receipt["notebook_publish"] = pub_resp
        if pub_resp.get("isError"):
            raise RuntimeError(f"Notebook publish failed: {pub_resp}")

        cur_resp = client.call_tool(
            "orraenix_record_current", {"domain": "notebook", "local_id": local_id}
        )
        cur_data = cur_resp["data"]
        rev_id = cur_data["current_revision_id"]
        payload_len = int(cur_data["payload_length"])
        payload_digest = cur_data["payload_digest"]

        read_resp = client.call_tool(
            "orraenix_source_read",
            {
                "domain": "notebook",
                "reference": {
                    "key": {"domain_id": "notebook", "local_id": local_id},
                    "revision_id": rev_id,
                },
                "offset": 0,
                "length": payload_len,
            },
        )
        rd = read_resp.get("data", {})
        read_text = rd.get("data") if isinstance(rd, dict) else None
        readback_sha = hashlib.sha256(read_text.encode("utf-8")).hexdigest() if isinstance(read_text, str) else None
        exact_match = (read_text == record_text) and (readback_sha == record_sha256) and (payload_digest == record_sha256)
        receipt["notebook_readback"] = {
            "revision_id": rev_id,
            "payload_length": payload_len,
            "payload_digest": payload_digest,
            "readback_sha256": readback_sha,
            "exact_text_and_sha256_match": exact_match,
        }
        if not exact_match:
            raise RuntimeError(f"Notebook readback mismatch: {receipt['notebook_readback']}")

        lib_resp = client.call_tool(
            "orraenix_library_register",
            {
                "operation_id": reg_op_id,
                "campaign": campaign,
                "attempt": attempt,
                "status": status,
                "sources": [{"local_id": local_id, "revision_id": rev_id}],
            },
        )
        receipt["library_register"] = lib_resp

        lib_data = lib_resp.get("data", {}) if isinstance(lib_resp, dict) else {}
        lib_checks: List[Dict[str, Any]] = []
        for rec in lib_data.get("records", []):
            key = rec.get("key", {})
            lid = key.get("local_id")
            if lid:
                chk = client.call_tool(
                    "orraenix_record_current", {"domain": "library", "local_id": lid}
                )
                lib_checks.append({"local_id": lid, "current": chk})
        receipt["library_record_checks"] = lib_checks
        receipt["workbench_status"] = (
            "VERIFIED" if (not lib_resp.get("isError") and lib_data.get("verified") is True) else "QUEUED_OR_PENDING"
        )
    finally:
        client.close()

    out_path = manifests_dir / f"workbench_registration_receipt_{attempt}_{run_slug}.json"
    out_path.write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    return receipt
