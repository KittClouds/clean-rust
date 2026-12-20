from __future__ import annotations
import hashlib, json, pathlib, subprocess, sys
from datetime import datetime, timezone

ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\abyss-aperture-forge-01-afe01-v01")
MANIFEST_PATH = ROOT / "results" / "AFE-12-ARTIFACT-SHA256-MANIFEST-V01.json"
MANIFEST_BYTES = MANIFEST_PATH.read_bytes()
MANIFEST_SHA = hashlib.sha256(MANIFEST_BYTES).hexdigest()
MANIFEST = json.loads(MANIFEST_BYTES)

WORKBENCH_CMD = [
    "python", "-I", "-B",
    r"D:\orraenix-workbench-r02\workbench.py",
    r"D:\orraenix-workbench-r02\orraenix-workspace.exe",
    r"D:\orraenix-workbench-r02\website-agent.json",
]

class McpClient:
    def __init__(self):
        self.proc = subprocess.Popen(
            WORKBENCH_CMD,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
        )
        self.req_id = 0
        init_res = self._call("initialize", {"protocolVersion": "2024-11-05"})
        if "error" in init_res:
            raise RuntimeError(f"MCP initialize failed: {init_res}")

    def _call(self, method: str, params: dict) -> dict:
        self.req_id += 1
        msg = {"jsonrpc": "2.0", "id": self.req_id, "method": method, "params": params}
        assert self.proc.stdin is not None and self.proc.stdout is not None
        self.proc.stdin.write(json.dumps(msg, ensure_ascii=False) + "\n")
        self.proc.stdin.flush()
        line = self.proc.stdout.readline()
        if not line:
            err = self.proc.stderr.read() if self.proc.stderr else ""
            raise RuntimeError(f"MCP EOF: {err}")
        return json.loads(line)

    def tool(self, name: str, arguments: dict) -> tuple[bool, dict | str]:
        res = self._call("tools/call", {"name": name, "arguments": arguments})
        if "error" in res:
            return True, res["error"]
        r = res["result"]
        is_err = bool(r.get("isError", False))
        txt = r["content"][0]["text"]
        try:
            parsed = json.loads(txt)
        except Exception:
            parsed = txt
        return is_err, parsed

    def close(self):
        if self.proc.stdin:
            self.proc.stdin.close()
        self.proc.wait(timeout=10)


def file_meta(rel_or_abs: str) -> dict:
    p = pathlib.Path(rel_or_abs)
    if not p.is_absolute():
        p = ROOT / rel_or_abs
    b = p.read_bytes()
    return {
        "path": str(p),
        "bytes": len(b),
        "client_computed_sha256": hashlib.sha256(b).hexdigest(),
    }


def make_records() -> list[tuple[str, str, str, str]]:
    frontier_text = "\n".join([
        "ABYSS · Aperture Forge I · AFE-01 Economic Frontier & Verification",
        "campaign: abyss-aperture-forge-01-v01",
        "run: afe01-engineering-polish",
        "attempt: afe01-polish-a001",
        "status: completed",
        "authority: proposed",
        "qualification: HOLD",
        "retention: metadata_only",
        "review_kind: ai_only",
        "reviewers: Antigravity (engineering polish + independent Shewchuk/Rust verification)",
        "produced_by: Antigravity",
        "predecessor_run: research:run:abyss-aperture-forge-01-v01:terminal-bounded-partial-v01:f9fabd933b941a9a7050",
        "predecessor_manifest_sha256: 5e794d1a3b4a8d5826de9e9ed8a9481a778ce1cf91cfd4eb8d3703ee9ce36af0",
        "",
        "Summary: 16-round counterbalanced release benchmark (192 trials/arm, Ryzen 7 5800X3D, 865x768 W1 cohort):",
        "- E0 (Original Direct Exact): 1.411 ms p50 (1,410,600 ns), 1,747 heap allocs/q (10.66 MB).",
        "- E1 (Original Decoded-Center Eye): 3.490 ms p50 (3,490,100 ns), 761.5/865 refined (88.0%), 2,584,576 B pages (97.2%).",
        "- E2 (Optimized Direct Exact, E2c two-tier f32/f64 AVX2+FMA): 0.048 ms p50 (48,100 ns, 29.33x vs E0), 14 output allocs (743 B).",
        "- E3 (Optimized Eye, E3d8 256-bit vpshufb 14-bit dual-u8 + monotone seq): 0.073 ms p50 (72,900 ns, 47.88x vs E1; 63.3 us in ablation), 133.5/865 refined (15.4%), 743,424 B pages (28.0%), 14 output allocs (790 B).",
        "- Warm L3 ratio E3/E2 = 1.516x (gap 24.8 us); E0/E3 = 19.35x.",
        "- Verification: 0 mismatches across 18 W1 variants, 10,380 W1 intervals, 11,264 synthetic intervals (DEV/SELECT/STRESS), zero-query tie refusal, near-tie (1e-6), and invalid inputs.",
        "",
        "Artifacts (client-computed SHA-256):",
        json.dumps([
            file_meta("results/AFE-09-ECONOMIC-FRONTIER-V01.json"),
            file_meta("reports/AFE-09-ECONOMIC-FRONTIER-V01.md"),
            file_meta("results/AFE-05-VERIFICATION-RECEIPT-V01.json"),
        ], indent=2),
    ])

    autopsy_text = "\n".join([
        "ABYSS · Aperture Forge I · AFE-01 Computational Autopsy, Waste Inventory & Ablations",
        "campaign: abyss-aperture-forge-01-v01",
        "run: afe01-engineering-polish",
        "attempt: afe01-polish-a001",
        "status: completed",
        "authority: proposed",
        "qualification: HOLD",
        "retention: metadata_only",
        "review_kind: ai_only",
        "reviewers: Antigravity",
        "produced_by: Antigravity",
        "related_local_id: research-run-af01-afe01-frontier-a001",
        "",
        "Summary: 97.9% of E1 latency (3,417.2 us of 3,490.1 us) was accidental waste:",
        "- W-01 repeated invariant z_norm across 865 rows (625.8 us/q)",
        "- W-02 Round-0 eager batch refinement at unrefined low[kth] (761.5 -> 133.5 rows)",
        "- W-03 per-row Vec<f64> heap allocs in exact_score (1,303-1,747 allocs, 7.9-10.7 MB -> 14 allocs, 743-790 B)",
        "- W-04 branchy scalar TwoSum in aperture (1,047.4 us -> replaced by 256-bit vpshufb 14-bit dual-u8 + Cauchy-Schwarz bound)",
        "- W-05 strided row_z materialization (496.3 us -> block-of-8 4-block tiled vpshufb)",
        "- W-06 four full 865-row String sorts + HashSet page telemetry",
        "- AFE-06 native scorer audit: 7-bit u8 LUT (E3d2) bounded deterministically but inflated refined rows to 560/865 (64.7%); 14-bit dual-u8 (E3d8) restored 133.5/865 (15.4%) with 37.98 us avg scan.",
        "",
        "Artifacts (client-computed SHA-256):",
        json.dumps([
            file_meta("results/AFE-02-COMPUTATIONAL-AUTOPSY-RAW-V01.json"),
            file_meta("results/AFE-03-WASTE-INVENTORY-V01.json"),
            file_meta("results/AFE-04-OPTIMIZATION-ATTEMPT-LEDGER-V01.json"),
            file_meta("results/AFE-06-ABLATION-SWEEP-V01.json"),
            file_meta("reports/AFE-02-COMPUTATIONAL-AUTOPSY-V01.md"),
        ], indent=2),
    ])

    handoff_text = "\n".join([
        "ABYSS · Aperture Forge I · AFE-01 Scientist Handoff & Artifact Manifest",
        "campaign: abyss-aperture-forge-01-v01",
        "run: afe01-engineering-polish",
        "attempt: afe01-polish-a001",
        "status: completed",
        "authority: proposed",
        "qualification: HOLD",
        "retention: metadata_only",
        "review_kind: ai_only",
        "reviewers: Antigravity",
        "produced_by: Antigravity",
        "related_local_id: research-run-af01-afe01-frontier-a001",
        "",
        "Summary: On Ryzen 7 5800X3D (warm 96 MiB L3 V-Cache, 865x768 W1 cohort), optimizing both arms shows:",
        "- E3 is 47.88x faster than E1 (3.490 ms -> 0.073 ms) and touches 15.4% exact rows / 28.0% 4 KiB pages (5.7% on Hopf).",
        "- E2 is 29.33x faster than E0 (1.411 ms -> 0.048 ms) and still beats E3 by 1.516x (24.8 us) in warm L3 cache because 4-bit LUT prep+scan (~47.6 us) matches E2's entire AVX2+FMA scan (48.1 us).",
        "- Cold/storage-backed regimes saving > ~53 ns per avoided 4 KiB page (~77 GB/s threshold) remain unmeasured.",
        "",
        "Artifacts (client-computed SHA-256):",
        json.dumps([
            file_meta("reports/AFE-13-SCIENTIST-HANDOFF-V01.md"),
            file_meta("results/AFE-10-REMAINING-EXPENDITURE-V01.json"),
            file_meta("results/AFE-11-NEGATIVE-RESULT-LEDGER-V01.json"),
            {
                "path": str(MANIFEST_PATH),
                "bytes": len(MANIFEST_BYTES),
                "client_computed_sha256": MANIFEST_SHA,
            },
            *MANIFEST["release_binaries"],
        ], indent=2),
    ])

    return [
        ("research-run-af01-afe01-frontier-a001", "ABYSS AF-01 AFE-01 Economic Frontier", "af01-afe01-nb-frontier-a001", frontier_text),
        ("research-run-af01-afe01-autopsy-a001", "ABYSS AF-01 AFE-01 Autopsy & Ablations", "af01-afe01-nb-autopsy-a001", autopsy_text),
        ("research-run-af01-afe01-handoff-a001", "ABYSS AF-01 AFE-01 Scientist Handoff", "af01-afe01-nb-handoff-a001", handoff_text),
    ]


def main():
    client = McpClient()
    try:
        records = make_records()
        published_sources = []
        notebook_receipts = []

        for local_id, title, op_id, text in records:
            assert len(local_id) <= 64
            text_bytes = text.encode("utf-8")
            assert len(text_bytes) <= 16384, f"{local_id} too long: {len(text_bytes)}"

            # 1. Check free
            is_err, cur = client.tool("orraenix_record_current", {"domain": "notebook", "local_id": local_id})
            if not is_err:
                raise RuntimeError(f"Notebook record {local_id} already exists: {cur}")

            # 2. Publish shared=true
            is_err, pub = client.tool("orraenix_document_publish", {
                "domain": "notebook",
                "local_id": local_id,
                "title": title,
                "operation_id": op_id,
                "text": text,
                "shared": True,
            })
            if is_err:
                raise RuntimeError(f"Publish failed for {local_id}: {pub}")

            # 3. Record current + source_read exact readback
            is_err, cur = client.tool("orraenix_record_current", {"domain": "notebook", "local_id": local_id})
            if is_err:
                raise RuntimeError(f"record_current failed after publish for {local_id}: {cur}")
            rev_id = cur["current_revision_id"]
            plen = cur["payload_length"]
            pdig = cur["payload_digest"]

            is_err, sread = client.tool("orraenix_source_read", {
                "domain": "notebook",
                "reference": {"key": {"domain_id": "notebook", "local_id": local_id}, "revision_id": rev_id},
                "length": plen,
            })
            if is_err:
                raise RuntimeError(f"source_read failed for {local_id}: {sread}")
            read_data = sread["data"]
            read_sha = hashlib.sha256(read_data.encode("utf-8")).hexdigest()
            expected_sha = hashlib.sha256(text_bytes).hexdigest()
            if read_data != text or read_sha != pdig or read_sha != expected_sha:
                raise RuntimeError(f"Readback mismatch for {local_id}")

            published_sources.append({"local_id": local_id, "revision_id": rev_id})
            notebook_receipts.append({
                "local_id": local_id,
                "revision_id": rev_id,
                "commit_id": cur.get("created_commit_id"),
                "payload_bytes": plen,
                "payload_sha256": read_sha,
                "shared": True,
                "exact_readback_verified": True,
            })

        # 4. Library register
        lib_op_id = "af01-afe01-lib-reg-20261214-a001"
        lib_args = {
            "operation_id": lib_op_id,
            "campaign": "abyss-aperture-forge-01-v01",
            "attempt": "afe01-polish-a001",
            "status": "completed",
            "sources": published_sources,
        }
        assert len(json.dumps(lib_args).encode("utf-8")) < 4096

        is_err, lib_res = client.tool("orraenix_library_register", lib_args)
        if is_err:
            raise RuntimeError(f"orraenix_library_register failed: {lib_res}")

        # 5. Verify library receipt and readback every returned Library record
        verified = bool(isinstance(lib_res, dict) and lib_res.get("verified") is True)
        lib_readbacks = []
        if verified:
            to_check = []
            if "run" in lib_res:
                to_check.append(lib_res["run"])
            if "records" in lib_res and isinstance(lib_res["records"], list):
                to_check.extend(lib_res["records"])
            if "artifacts" in lib_res and isinstance(lib_res["artifacts"], list):
                to_check.extend(lib_res["artifacts"])
            # Also check any dict inside lib_res with key/local_id
            for rec in to_check:
                if not isinstance(rec, dict):
                    continue
                lid = rec.get("local_id") or (rec.get("key", {}) if isinstance(rec.get("key"), dict) else {}).get("local_id")
                if not lid:
                    continue
                is_err, lcur = client.tool("orraenix_record_current", {"domain": "library", "local_id": lid})
                lib_readbacks.append({
                    "local_id": lid,
                    "receipt_entry": rec,
                    "record_current_error": is_err,
                    "record_current": lcur,
                })

        out_receipt = {
            "schema": "abyss.aperture_forge.afe01.orraenix_registration_readback.v1",
            "campaign": "abyss-aperture-forge-01-v01",
            "engineering_pass": "AFE-01",
            "attempt": "afe01-polish-a001",
            "status": "completed",
            "scientific_qualification": "HOLD",
            "registered_at_utc": datetime.now(timezone.utc).isoformat(),
            "registration_authority": "ORRÆNIX Workbench R02 (website-agent.json); retired Kammi V3 not used",
            "artifact_manifest_sha256": MANIFEST_SHA,
            "notebook_publications": notebook_receipts,
            "library_registration_receipt": lib_res,
            "library_verified": verified,
            "library_record_readbacks": lib_readbacks,
        }
        out_path = ROOT / "results" / "AFE-14-ORRAENIX-REGISTRATION-READBACK-V01.json"
        out_path.write_text(json.dumps(out_receipt, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        print(json.dumps(out_receipt, indent=2, sort_keys=True))
    finally:
        client.close()


if __name__ == "__main__":
    main()
