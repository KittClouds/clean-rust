"""Register LG-C01 C01-00 + bounded C01-01a pilot attempt a001 in ORRÆNIX Workbench R02
via website-agent.json stdio MCP adapter (no Kammi V3, no local-owner.json).
"""

from __future__ import annotations

import hashlib
import json
import subprocess
import sys
import time
from pathlib import Path
from typing import Any, Dict, List

REPO_ROOT = Path(r"C:\code land\clean-rust")
CAMP_ROOT = REPO_ROOT / "experiments" / "lg-c01-intervention-observatory-v01"
WORKBENCH_PY = Path(r"D:\orraenix-workbench-r02\workbench.py")
WORKBENCH_EXE = Path(r"D:\orraenix-workbench-r02\orraenix-workspace.exe")
AGENT_PROFILE = Path(r"D:\orraenix-workbench-r02\website-agent.json")

ARTIFACT_PATHS = [
    ("report", "experiments/lg-c01-intervention-observatory-v01/reports/LG-C01-C00-C01A-REPORT.md"),
    ("c01_00_receipt", "experiments/lg-c01-intervention-observatory-v01/results/c01_00_receipt.json"),
    ("c01_01a_summary", "experiments/lg-c01-intervention-observatory-v01/results/c01_01a_summary.json"),
    ("c01_01a_trials_jsonl", "experiments/lg-c01-intervention-observatory-v01/results/c01_01a_trials.jsonl"),
    ("resource_ledger", "experiments/lg-c01-intervention-observatory-v01/results/resource_ledger.json"),
    ("failure_ledger", "experiments/lg-c01-intervention-observatory-v01/results/failure_ledger.json"),
    ("archive_manifest", "experiments/lg-c01-intervention-observatory-v01/immutable_originals/MANIFEST.json"),
    ("sim_terra01", "experiments/lg-c01-intervention-observatory-v01/sim/terra01.py"),
    ("sim_binary_world", "experiments/lg-c01-intervention-observatory-v01/sim/binary_world.py"),
    ("sim_resource_guard", "experiments/lg-c01-intervention-observatory-v01/sim/resource_guard.py"),
    ("oracle_independent", "experiments/lg-c01-intervention-observatory-v01/oracles/independent_oracle.py"),
    ("acquirers_learners", "experiments/lg-c01-intervention-observatory-v01/acquirers/learners.py"),
    ("eval_c01_00_gate", "experiments/lg-c01-intervention-observatory-v01/eval/run_c01_00_gate.py"),
    ("eval_c01_01a_pilot", "experiments/lg-c01-intervention-observatory-v01/eval/run_c01_01a_pilot.py"),
]


def sha256_file(path: Path) -> tuple[int, str]:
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


def main() -> None:
    # 1. Hash all artifacts
    artifact_lines: List[str] = []
    artifact_manifest: List[Dict[str, Any]] = []
    for label, rel in ARTIFACT_PATHS:
        p = REPO_ROOT / rel
        size, digest = sha256_file(p)
        artifact_manifest.append(
            {"label": label, "path": rel, "bytes": size, "sha256_client": digest}
        )
        artifact_lines.append(f"- {label}: {rel} | {size} bytes | sha256 {digest} (client-computed)")

    ts_utc = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    local_id = "research-run-lg-c01-c00-c01a-pilot-a001"
    pub_op_id = "lg-c01-c00-c01a-pilot-a001-nb-pub-01"
    reg_op_id = "lg-c01-c00-c01a-pilot-a001-lib-reg-01"

    record_text = "\n".join(
        [
            "[record=research_run | campaign=lg-c01 | run=c00-c01a-pilot | attempt=a001 | status=succeeded | authority=proposed | retention=metadata_only | review=ai_only, no independent human adjudication | produced_by=antigravity_maeris (self-declared)]",
            "",
            f"Registered {ts_utc}. Root: C:/code land/clean-rust. Disposition: exploratory, qualification HOLD, C01-01b/C01-02+ HOLD, AMPHORA SEALED.",
            "",
            "Summary: Executed Operation Looking Glass LG-C01 Camp 00 (TERRA-01 exact-flow thermal metrology gate + independent analytical/RK4 oracles) and bounded Camp 01a Influence Observatory pilot (26/26 conditions, 1,895 trials across d=64 sentinel and d=256 expanded tiers) under CPU-only Owner GO envelope (0.08248/4.0000 CPU core-hours, 0.0717/2.0 GiB peak RSS, 8.56 GiB min host free RAM). Initial C01-00 attempt failed (8/10) and caught a silent 64-bit Windows RSS ctypes bug (LG-C01-FAIL-001); repaired and verified PASS (10/10). C01-01a verified R0/R1/R2/R3 regime isolation, 0/40 pure-null FWER at d=64 and d=256 (exact 95% UCB 7.22%), R0 GF(2) dominance on clean parity (112-304 calls), R3_COORD_MEDIAN collapse on dense laws (0/20, 0/10), SCINTILLA-01 randomized vs fixed-mask cancellation (20/20 vs 0/20), global confounder rejection (0/20 vs 20/20 passive FPs), sleeping-dependency conditional context recovery, CRN vs independent noise ceiling at eta=0.35, and logged open repairs FAIL-002 (Stage-2 premature parity lock on majority) and FAIL-004 (dense fallback overhead). Immutable Chapter V/VI archives remain PENDING_IMMUTABLE_SOURCE on this host.",
            "",
            "Artifacts:",
            *artifact_lines,
        ]
    )

    manifests_dir = CAMP_ROOT / "manifests"
    manifests_dir.mkdir(parents=True, exist_ok=True)
    record_file = manifests_dir / "WORKBENCH-RECORD-A001.md"
    record_file.write_text(record_text, encoding="utf-8")
    record_bytes = record_text.encode("utf-8")
    record_sha256 = hashlib.sha256(record_bytes).hexdigest()
    print(f"Prepared record text: {len(record_bytes)} bytes, sha256={record_sha256}")
    assert len(record_bytes) < 16384, "Record exceeds 16384 byte source_read limit!"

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
        (manifests_dir / "workbench_registration_receipt_a001.json").write_text(
            json.dumps(receipt, indent=2), encoding="utf-8"
        )
        print("Workbench files missing; registration pending.")
        return

    client = StdioMcpClient(
        [sys.executable, "-I", "-B", str(WORKBENCH_PY), str(WORKBENCH_EXE), str(AGENT_PROFILE)]
    )
    try:
        init_resp = client.request(
            "initialize",
            {
                "protocolVersion": "2024-11-05",
                "capabilities": {},
                "clientInfo": {"name": "lg-c01-registrar", "version": "0.1"},
            },
        )
        client.notify("notifications/initialized", {})
        tools_resp = client.request("tools/list", {})
        tool_names = [t["name"] for t in tools_resp.get("result", {}).get("tools", [])]
        receipt["available_tools"] = tool_names
        print(f"Connected to Workbench R02. Tools: {tool_names}")

        # Step 2: Check local_id is free
        pre_check = client.call_tool(
            "orraenix_record_current", {"domain": "notebook", "local_id": local_id}
        )
        receipt["pre_check"] = pre_check
        print("Pre-check:", json.dumps(pre_check))

        # If already occupied, do not overwrite; pick next attempt number
        if not pre_check.get("isError", False) and "error" not in str(pre_check.get("data", "")).lower():
            raise RuntimeError(f"local_id {local_id} already exists! Refusing to overwrite.")

        # Step 3: Publish shared Notebook record
        pub_resp = client.call_tool(
            "orraenix_document_publish",
            {
                "domain": "notebook",
                "local_id": local_id,
                "title": "LG-C01 C01-00 + bounded C01-01a pilot (attempt a001)",
                "operation_id": pub_op_id,
                "text": record_text,
                "shared": True,
            },
        )
        receipt["notebook_publish"] = pub_resp
        print("Publish:", json.dumps(pub_resp))
        if pub_resp.get("isError"):
            raise RuntimeError(f"Notebook publish failed: {pub_resp}")

        # Step 4: Read back metadata and payload, verify exact text and SHA-256
        cur_resp = client.call_tool(
            "orraenix_record_current", {"domain": "notebook", "local_id": local_id}
        )
        receipt["notebook_current"] = cur_resp
        print("Current:", json.dumps(cur_resp))
        cur_data = cur_resp.get("data", {})
        rev_id = cur_data.get("current_revision_id")
        payload_len = int(cur_data.get("payload_length", 0))
        payload_digest = cur_data.get("payload_digest", "")

        read_resp = client.call_tool(
            "orraenix_source_read",
            {
                "domain": "notebook",
                "local_id": local_id,
                "revision_id": rev_id,
                "offset": 0,
                "length": payload_len,
            },
        )
        read_data = read_resp.get("data", {})
        read_text = read_data.get("text") if isinstance(read_data, dict) else None
        readback_sha = hashlib.sha256(read_text.encode("utf-8")).hexdigest() if isinstance(read_text, str) else None
        readback_exact = (read_text == record_text) and (readback_sha == record_sha256)
        digest_match = payload_digest.endswith(record_sha256) or (payload_digest == record_sha256)
        receipt["notebook_readback"] = {
            "revision_id": rev_id,
            "payload_length": payload_len,
            "payload_digest": payload_digest,
            "readback_sha256": readback_sha,
            "exact_text_match": readback_exact,
            "digest_match": digest_match,
        }
        print("Readback verified:", json.dumps(receipt["notebook_readback"]))
        if not (readback_exact and digest_match):
            raise RuntimeError(f"Notebook readback mismatch: {receipt['notebook_readback']}")

        # Step 5: Register terminal attempt in Library
        reg_args = {
            "campaign": "lg-c01",
            "attempt": "a001",
            "status": "completed",
            "sources": [{"local_id": local_id, "revision_id": rev_id}],
        }
        if "orraenix_library_register" in tool_names:
            lib_resp = client.call_tool(
                "orraenix_library_register",
                {"operation_id": reg_op_id, **reg_args},
            )
            receipt["library_register_route"] = "orraenix_library_register"
        else:
            compact_json = json.dumps(reg_args, sort_keys=True, separators=(",", ":"), ensure_ascii=False)
            lib_resp = client.call_tool(
                "orraenix_document_publish",
                {
                    "domain": "notebook",
                    "local_id": f"library-request-{reg_op_id}",
                    "title": "Library registration",
                    "operation_id": reg_op_id,
                    "text": compact_json,
                    "shared": True,
                },
            )
            receipt["library_register_route"] = "notebook_library_request_fallback"

        receipt["library_register"] = lib_resp
        print("Library register:", json.dumps(lib_resp))

        # Step 6: Verify returned Library record(s) with orraenix_record_current if present
        lib_data = lib_resp.get("data", {}) if isinstance(lib_resp, dict) else {}
        lib_checks: List[Dict[str, Any]] = []
        if isinstance(lib_data, dict):
            # Handle both single record and records list formats
            candidates = []
            if "records" in lib_data and isinstance(lib_data["records"], list):
                candidates.extend(lib_data["records"])
            elif "library_records" in lib_data and isinstance(lib_data["library_records"], list):
                candidates.extend(lib_data["library_records"])
            elif "local_id" in lib_data:
                candidates.append(lib_data)
            for rec in candidates:
                lid = rec.get("local_id") or rec.get("library_local_id")
                if lid:
                    chk = client.call_tool(
                        "orraenix_record_current", {"domain": "library", "local_id": lid}
                    )
                    lib_checks.append({"local_id": lid, "current": chk})
        receipt["library_record_checks"] = lib_checks
        if lib_checks:
            print("Library record checks:", json.dumps(lib_checks))

        receipt["workbench_status"] = "REGISTERED" if not lib_resp.get("isError") else "REGISTER_ERROR"
    finally:
        client.close()

    out_path = manifests_dir / "workbench_registration_receipt_a001.json"
    out_path.write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(f"Saved receipt to {out_path}")


if __name__ == "__main__":
    main()
