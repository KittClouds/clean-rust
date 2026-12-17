"""Complete readback verification and Library registration for already-published
Notebook record research-run-lg-c01-c00-c01a-pilot-a001.
"""

from __future__ import annotations

import hashlib
import json
import sys
import time
from pathlib import Path
from typing import Any, Dict, List

from register_workbench_a001 import (
    AGENT_PROFILE,
    ARTIFACT_PATHS,
    CAMP_ROOT,
    REPO_ROOT,
    StdioMcpClient,
    WORKBENCH_EXE,
    WORKBENCH_PY,
    sha256_file,
)


def main() -> None:
    local_id = "research-run-lg-c01-c00-c01a-pilot-a001"
    reg_op_id = "lg-c01-c00-c01a-pilot-a001-lib-reg-01"
    manifests_dir = CAMP_ROOT / "manifests"
    record_text = (manifests_dir / "WORKBENCH-RECORD-A001.md").read_text(encoding="utf-8")
    record_sha256 = hashlib.sha256(record_text.encode("utf-8")).hexdigest()

    artifact_manifest = []
    for label, rel in ARTIFACT_PATHS:
        size, digest = sha256_file(REPO_ROOT / rel)
        artifact_manifest.append({"label": label, "path": rel, "bytes": size, "sha256_client": digest})

    client = StdioMcpClient(
        [sys.executable, "-I", "-B", str(WORKBENCH_PY), str(WORKBENCH_EXE), str(AGENT_PROFILE)]
    )
    receipt: Dict[str, Any] = {
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "local_id": local_id,
        "reg_op_id": reg_op_id,
        "record_sha256_client": record_sha256,
        "artifacts": artifact_manifest,
    }
    try:
        client.request(
            "initialize",
            {
                "protocolVersion": "2024-11-05",
                "capabilities": {},
                "clientInfo": {"name": "lg-c01-registrar", "version": "0.1"},
            },
        )
        client.notify("notifications/initialized", {})

        # Inspect orraenix_source_read schema to be 100% sure of arguments
        cur_resp = client.call_tool(
            "orraenix_record_current", {"domain": "notebook", "local_id": local_id}
        )
        receipt["notebook_current"] = cur_resp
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
        print("source_read resp keys:", list(read_resp.keys()))
        if "_rpc_error" in read_resp or read_resp.get("isError"):
            print("source_read error:", json.dumps(read_resp))
            return
        rd = read_resp.get("data", {})
        print("source_read data keys:", list(rd.keys()) if isinstance(rd, dict) else type(rd))

        # Extract returned text field
        read_text = None
        for k in ("data", "text", "content", "payload", "raw_text", "chunk", "slice"):
            if isinstance(rd, dict) and isinstance(rd.get(k), str):
                read_text = rd[k]
                break
        if read_text is None and isinstance(rd, str):
            read_text = rd
        readback_sha = hashlib.sha256(read_text.encode("utf-8")).hexdigest() if isinstance(read_text, str) else None
        exact_match = (read_text == record_text) and (readback_sha == record_sha256) and (payload_digest == record_sha256)
        receipt["notebook_readback"] = {
            "revision_id": rev_id,
            "payload_length": payload_len,
            "payload_digest": payload_digest,
            "readback_sha256": readback_sha,
            "exact_text_and_sha256_match": exact_match,
        }
        print("Readback:", json.dumps(receipt["notebook_readback"]))
        if not exact_match:
            print("Readback keys/sample:", str(rd)[:400])
            return

        # Step 5: Call orraenix_library_register
        lib_resp = client.call_tool(
            "orraenix_library_register",
            {
                "operation_id": reg_op_id,
                "campaign": "lg-c01",
                "attempt": "a001",
                "status": "completed",
                "sources": [{"local_id": local_id, "revision_id": rev_id}],
            },
        )
        receipt["library_register"] = lib_resp
        print("Library register:", json.dumps(lib_resp))

        # Step 6: Verify every returned Library record with orraenix_record_current
        lib_data = lib_resp.get("data", {}) if isinstance(lib_resp, dict) else {}
        lib_checks: List[Dict[str, Any]] = []

        def collect_ids(obj: Any) -> List[str]:
            found: List[str] = []
            if isinstance(obj, dict):
                if obj.get("domain_id") == "library" and obj.get("local_id"):
                    found.append(str(obj["local_id"]))
                elif obj.get("library_local_id"):
                    found.append(str(obj["library_local_id"]))
                for v in obj.values():
                    found.extend(collect_ids(v))
            elif isinstance(obj, list):
                for item in obj:
                    found.extend(collect_ids(item))
            return found

        lib_ids = sorted(set(collect_ids(lib_data)))
        for lid in lib_ids:
            chk = client.call_tool(
                "orraenix_record_current", {"domain": "library", "local_id": lid}
            )
            lib_checks.append({"local_id": lid, "current": chk})
        receipt["library_record_checks"] = lib_checks
        if lib_checks:
            print("Library checks:", json.dumps(lib_checks))

        receipt["workbench_status"] = "VERIFIED" if (not lib_resp.get("isError") and lib_data.get("verified") is True) else "QUEUED_OR_PENDING"
    finally:
        client.close()

    out_path = manifests_dir / "workbench_registration_receipt_a001.json"
    out_path.write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print("Saved:", out_path)


if __name__ == "__main__":
    main()
