import datetime
import hashlib
import json
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\abyss-chiasma-bci-02-receipt-calculus-v01")
V04 = ROOT / "foundation-v04"
NATIVE = ROOT / "native"
RES = NATIVE / "results"
REP = NATIVE / "reports"
REP.mkdir(parents=True, exist_ok=True)

WORKBENCH_CMD = [
    sys.executable,
    "-I",
    "-B",
    r"D:\orraenix-workbench-r02\workbench.py",
    r"D:\orraenix-workbench-r02\orraenix-workspace.exe",
    r"D:\orraenix-workbench-r02\website-agent.json",
]


def sha256_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        while chunk := f.read(1024 * 1024):
            h.update(chunk)
    return h.hexdigest()


def verify_journal(journal_path: pathlib.Path) -> int:
    prev = "0" * 64
    seq = 0
    for line in journal_path.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        obj = json.loads(line)
        seq += 1
        assert obj["sequence"] == seq
        assert obj["previous_sha256"] == prev
        msg = f"{seq}\n{prev}\n{obj['kind']}\n{obj['payload_json']}".encode("utf-8")
        calc = hashlib.sha256(msg).hexdigest()
        assert calc == obj["sha256"]
        prev = calc
    return seq


class R02Client:
    def __init__(self):
        self.proc = subprocess.Popen(
            WORKBENCH_CMD,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
        )
        self.next_id = 1
        self._rpc("initialize", {"protocolVersion": "2024-11-05"})

    def _rpc(self, method, params):
        req_id = self.next_id
        self.next_id += 1
        msg = json.dumps({"jsonrpc": "2.0", "id": req_id, "method": method, "params": params}, ensure_ascii=False)
        self.proc.stdin.write(msg + "\n")
        self.proc.stdin.flush()
        line = self.proc.stdout.readline()
        resp = json.loads(line)
        return resp["result"] if "error" not in resp else {"rpc_error": resp["error"]}

    def call_tool(self, name, arguments):
        res = self._rpc("tools/call", {"name": name, "arguments": arguments})
        if "rpc_error" in res:
            return res
        if res.get("isError"):
            return {"tool_error": res.get("content", [{}])[0].get("text", "")}
        txt = res.get("content", [{}])[0].get("text", "")
        try:
            return json.loads(txt)
        except Exception:
            return {"raw_text": txt}

    def close(self):
        try:
            self.proc.stdin.close()
            self.proc.wait(timeout=5)
        except Exception:
            self.proc.kill()


def main():
    # 1. Verify ALL native journals (both V05 and V06 interruption runs)
    journals = []
    for jp in sorted((NATIVE / "runs").rglob("journal.jsonl")):
        n = verify_journal(jp)
        journals.append({"run": jp.parent.name, "entries": n, "sha256": sha256_file(jp), "chain_valid": True})

    pb = json.loads((RES / "PHASE-B-RESULT-V05.json").read_text(encoding="utf-8"))
    pc = json.loads((RES / "PHASE-C-RESULT-V05.json").read_text(encoding="utf-8"))
    pd = json.loads((RES / "PHASE-D-RESULT-V05.json").read_text(encoding="utf-8"))
    pe = json.loads((RES / "PHASE-E-RESULT-V05.json").read_text(encoding="utf-8"))
    pf = json.loads((RES / "PHASE-F-RESULT-V05.json").read_text(encoding="utf-8"))
    h10 = json.loads((RES / "PHASE-F-H10-AUDIT-V06.json").read_text(encoding="utf-8"))
    ledger = json.loads((NATIVE / "RESOURCE-LEDGER-V05.json").read_text(encoding="utf-8-sig"))

    # Inspect the 3 genuine crash-interruption recovery worker journals
    interruption_runs = {}
    for b in ["before-stage", "after-stage", "after-publication"]:
        kill_j = [j for j in journals if j["run"] == f"interrupt-kill-{b}"][0]
        rec_j = [j for j in journals if j["run"] == f"recover-after-kill-{b}"][0]
        stdout_txt = (NATIVE / "runs" / f"recover-after-kill-{b}" / "stdout.log").read_text(encoding="utf-8").strip()
        kill_lines = (NATIVE / "runs" / f"interrupt-kill-{b}" / "journal.jsonl").read_text(encoding="utf-8").splitlines()
        kill_reason = [json.loads(json.loads(l)["payload_json"]).get("reason") for l in kill_lines if '"guard_decision"' in l]
        interruption_runs[b] = {
            "kill_reason": kill_reason,
            "kill_journal_entries": kill_j["entries"],
            "recovery_stdout": stdout_txt,
            "recovery_journal_entries": rec_j["entries"],
        }

    # Crosswalk reconciliation (retracting unverified V05 RC-H04..RC-H09 inferred mapping)
    crosswalk = {
        "schema": "CHIASMA-BCI02-PHASE-G-CROSSWALK-RECONCILIATION-V06",
        "campaign": "abyss-chiasma-bci-02-receipt-calculus-v01",
        "qualification": "HOLD",
        "reconciled_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "hypothesis_crosswalk_audit": {
            "finding": "RETRACT_UNVERIFIED_V05_PHASE_TO_RC_H_MAPPING",
            "explanation": (
                "foundation-v04/HYPOTHESIS-DISPOSITION-MATRIX-V04.json records IDs RC-H01..RC-H10 without prose definitions "
                "because abyss-chiasma-bci02-mathematical-lock-owner-go-v01.txt stores only a summary ('Full operative draft in conversation'). "
                "In V05, RC-H04..RC-H07 were conflated with First Incarnation H04..H07 and RC-H08/RC-H09 were inferred onto Phases D/E. "
                "Inspection shows INHERITANCE-MANIFEST-V04.json treats H04..H07 (BCI-01) and RC-H01..RC-H10 (BCI-02 Receipt Calculus) as distinct series."
            ),
            "verified_bindings_from_host_documents": {
                "RC-H01": {"known_binding": "Resurrection / Finite Verdict Contract (Phase B)", "phase_gate": pb["gate_passed"]},
                "RC-H02": {"known_binding": "Forgetting Chamber / Retraction (Phase C Mandatory)", "phase_gate": pc["mandatory_chamber_passed"]},
                "RC-H03": {"known_binding": "Optional Scoped Geometric Restoration Arm (Phase C Optional, optional=true)", "phase_gate": pc["optional_geometry_arm_passed"]},
                "RC-H04..RC-H09": {
                    "crosswalk_status": "CROSSWALK_OPEN_PENDING_ORIGINAL_COMMISSION_TEXT",
                    "empirical_organs_verified_independently": {
                        "Phase_D_Receipt_Algebra": pd,
                        "Phase_E_Numerical_Bloodstream": pe,
                        "Phase_F_Continuity_Ledger": pf,
                    },
                    "inherited_bci01_H04_H07_preserved": {
                        "BCI01_H04": "ACCEPTED_FROZEN_STAGE_B_SCOPE",
                        "BCI01_H05": "DERIVED_SUCCESSOR_380_ACCEPTED_760_REJECTED_PLUS_NATIVE_CONTROLS",
                        "BCI01_H06": "UNAVAILABLE_HISTORICAL_SELECTOR",
                        "BCI01_H07": "EXPLICIT_CHECKPOINT_PLUS_NATIVE_RECOVERY",
                    },
                },
                "RC-H10": {"known_binding": "Mandatory New Autonomous Selector Evidence (Phase F + H10_AUDIT min-B fix)", "audit": h10},
            },
        },
        "rc_h10_inspection_and_repair": {
            "v05_finding": "Initial Phase F probe (512 steps at step%16==0) forced b0.applicable=false, masking a sticky preferred_idx=0 bug when multiple applicable baselines competed.",
            "v06_audit_defect_caught": "Initial stateful H10_AUDIT flagged 7,085 suboptimal selections where preferred slot 0 returned a looser finite bound than a fresher applicable slot.",
            "v06_repair": "Updated autonomous_select_baseline to minimize exact bound B across all valid applicable slots (breaking ties toward preferred_idx).",
            "v06_post_repair_verified": h10,
        },
        "recovery_vs_genuine_interruption_distinction": {
            "static_fresh_process_checks_count": 5,
            "static_checks_description": "Reads pre-written static directories (before-stage, after-stage, after-publication, corrupt-bytes, valid-hash-wrong-semantics).",
            "genuine_process_interruption_tests_count": 3,
            "genuine_interruption_description": "Live Rust writer process sync-writes snapshot/staging checkpoints, signals boundary flag, is killed mid-flight by Win32 TerminateJobObject (guard INTERRUPTION_AT_BOUNDARY), then fresh guarded bci02_recovery_worker.exe recovers.",
            "genuine_interruption_results": interruption_runs,
        },
        "resource_ledger_snapshot": {
            "cumulative_cpu_upper_seconds": ledger["cumulative_cpu_upper_seconds"],
            "remaining_cpu_seconds": ledger["remaining_cpu_seconds"],
            "remaining_wall_seconds": ledger["remaining_wall_seconds"],
            "total_journals_verified": len(journals),
        },
    }
    (RES / "PHASE-G-CROSSWALK-RECONCILIATION-V06.json").write_text(json.dumps(crosswalk, indent=2) + "\n", encoding="utf-8")

    addendum_md = f"""# CHIASMA BCI-02 · Reconciliation Addendum V06

**Campaign:** `abyss-chiasma-bci-02-receipt-calculus-v01`  
**Qualification:** HOLD (awaiting formal Scientist/Owner crosswalk admission; exploratory BCI-03 math remains decoupled)

## 1. Reconciliation of `RC-H01..RC-H10` Hypothesis Crosswalk

- **Defect Identified:** `foundation-v04/HYPOTHESIS-DISPOSITION-MATRIX-V04.json` lists `RC-H01..RC-H10` without inline prose definitions, and the full operative commission conversation text is absent from disk (`MATHEMATICAL-LOCK-OWNER-GO-V01.txt` stores a 3,508-byte summary). Our prior `PHASE-G-HYPOTHESIS-DISPOSITIONS-V05.json` therefore **inferred** `RC-H04..RC-H07` onto First Incarnation `H04..H07`, `RC-H08` onto Phase D, and `RC-H09` onto Phase E.
- **Correction:** That inferred Phase-to-ID crosswalk is formally **retracted** for `RC-H04..RC-H09` (`CROSSWALK_OPEN_PENDING_ORIGINAL_COMMISSION_TEXT`). `BCI-01 H04..H07` and `BCI-02 RC-H01..RC-H10` remain separated.
- **Empirical Computation Unchanged & Reverified:** All computational organ gates remain `PASS` (`0` oracle mismatches across Phase B Resurrection, Phase C Chamber + Optional Geometry, Phase D Receipt Algebra, Phase E Numerical Bloodstream, and Phase F Continuity Ledger).

## 2. `RC-H10` Autonomous Baseline Selection Inspection & Bugfix

- **What V05 Actually Checked:** `run_phase_f_integrated_and_controls` tested `512` revocation probes (`b0.applicable = false`, `b1.applicable = true` at `step % 16 == 0`), exercising revoked-slot fallback only (`rc_h10_fallback_acquisitions: 0`).
- **Real Defect Caught in V06 Audit (`H10_AUDIT`):** Testing stateful 4-slot multi-baseline competition across all `8,192` transactions exposed **`7,085` tightness-suboptimal selections** caused by an early-return on `preferred_idx = 0` inside `autonomous_select_baseline`.
- **Fix Verified:** Updated `autonomous_select_baseline` to select strictly minimal `bound` (`min B`) across all applicable finite baselines. Re-running both `F` and `H10_AUDIT` across all **8,192** steps yields:
  - `enclosure_mismatches`: **`0`**
  - `multi_candidate_decisions` / `tightness_optimality_verified`: **`6,976` / `6,976`**
  - `strict_non_preferred_switches`: **`7,216`**
  - `overflow_or_revoked_fallbacks` (`NeedsAcquisition` -> lawful reacquisition -> exact parity): **`256`**
  - `zero_oracle_leakage`: **`true`**

## 3. Static Fresh-Process Checks vs. Genuine OS Interruption Tests

- **Static Fresh-Process Readback & Audit Checks (5/5, preserved from V05):** Tested recovery and rejection against pre-written fixture directories (`before-stage`, `after-stage`, `after-publication`, `corrupt-bytes`, `valid-hash-wrong-semantics`).
- **Genuine Win32 Crash-Interruption Tests (3/3, newly executed in V06):** Live writer processes (`bci02_recovery_worker.exe live-writer`) synchronously persisted disk artifacts, wrote partial/staging files, signaled exact persistence boundaries, and were **terminated mid-flight via Win32 `TerminateJobObject` (`guard = INTERRUPTION_AT_BOUNDARY`)**, after which separate fresh guarded recovery processes verified exact survival (`before-stage -> old`, `after-stage -> old` despite orphan `staging.tmp.partial`/`staging.json`, `after-publication -> new`).
"""
    (REP / "PHASE-G-RECONCILIATION-ADDENDUM-V06.md").write_text(addendum_md, encoding="utf-8")

    # Manifest V06
    manifest_entries = []
    for p in sorted(NATIVE.rglob("*")):
        if p.is_file() and p.name not in ("PHASE-G-ARTIFACT-MANIFEST-V06.json", "PHASE-G-ORRAENIX-REGISTRATION-READBACK-V06.json"):
            manifest_entries.append({
                "path": p.relative_to(ROOT).as_posix(),
                "bytes": p.stat().st_size,
                "sha256": sha256_file(p),
            })
    canonical = json.dumps(manifest_entries, sort_keys=True, separators=(",", ":")).encode("utf-8")
    manifest_v06 = {
        "schema": "CHIASMA-BCI02-PHASE-G-ARTIFACT-MANIFEST-V06",
        "campaign": "abyss-chiasma-bci-02-receipt-calculus-v01",
        "artifact_count": len(manifest_entries),
        "manifest_digest_sha256": hashlib.sha256(canonical).hexdigest(),
        "artifacts": manifest_entries,
    }
    (RES / "PHASE-G-ARTIFACT-MANIFEST-V06.json").write_text(json.dumps(manifest_v06, indent=2) + "\n", encoding="utf-8")

    # Register V06 reconciliation in ORRÆNIX R02 (new attempt a002, never overwrite a001!)
    client = R02Client()
    try:
        attempt_num = 2
        while True:
            tag = f"a{attempt_num:03d}"
            id_main = f"research-run-abyss-chiasma-bci02-phases-bg-v06-{tag}"
            chk = client.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": id_main})
            if "tool_error" in chk or "rpc_error" in chk:
                break
            attempt_num += 1
        op_prefix = f"bci02-bg-v06-20261215-{attempt_num:03d}"

        key_files = [
            RES / "PHASE-F-H10-AUDIT-V06.json",
            RES / "PHASE-G-CROSSWALK-RECONCILIATION-V06.json",
            RES / "PHASE-G-ARTIFACT-MANIFEST-V06.json",
            REP / "PHASE-G-RECONCILIATION-ADDENDUM-V06.md",
            NATIVE / "RESOURCE-LEDGER-V05.json",
        ]
        lines = [
            "campaign: abyss-chiasma-bci-02-receipt-calculus-v01",
            f"run: {id_main}",
            f"attempt: native-phases-bg-reconciled-v06-{tag}",
            "status: partial",
            "authority: proposed",
            "qualification: HOLD",
            "retention: metadata-and-derived-summaries-only",
            "review_kind: scientist-prompted-crosswalk-and-rc-h10-audit",
            "reviewers: Antigravity-Engineer",
            "supersedes_v05_crosswalk_only: research:run:abyss-chiasma-bci-02-receipt-calculus-v01:native-phases-bg-v05-a001:5c4eab4c36f44cc22e0d",
            "",
            "summary:",
            "Reconciliation Addendum V06 preserving V05 empirical organ results while addressing all three Scientist review points:",
            "1) Crosswalk: retracted unverified inferred mapping of RC-H04..RC-H09 onto BCI-01 H04..H07 / Phases D-E (original commission prose mapping not on disk; marked CROSSWALK_OPEN_PENDING_ORIGINAL_COMMISSION_TEXT). Empirical Phase B-F computational gates remain PASS.",
            f"2) RC-H10 audit & fix: detected 7,085 suboptimal sticky-preferred selections under stateful multi-baseline competition; fixed autonomous_select_baseline to minimize bound B across applicable slots -> 0/{h10['total_steps']} enclosure mismatches, {h10['tightness_optimality_verified']} multi-candidate optimal checks, {h10['strict_non_preferred_switches']} switches, {h10['overflow_or_revoked_fallbacks']} NeedsAcquisition fallbacks.",
            "3) Recovery distinction: clearly separates 5 static fresh-process fixture readback checks from 3 genuine mid-flight Win32 TerminateJobObject interruption-crash + fresh recovery worker runs (before-stage->old, after-stage->old, after-publication->new).",
            f"Ledger V05 cumulative_cpu={ledger['cumulative_cpu_upper_seconds']}s, remaining_cpu={ledger['remaining_cpu_seconds']}s ({len(journals)} verified hash-chained journals).",
            f"Manifest V06 ({manifest_v06['artifact_count']} files) digest: {manifest_v06['manifest_digest_sha256']}.",
            "artifacts (path | bytes | client_computed_sha256):",
        ]
        for p in key_files:
            lines.append(f"- {p} | {p.stat().st_size} | {sha256_file(p)}")
        main_text = "\n".join(lines)
        assert len(main_text.encode("utf-8")) <= 16384

        pub = client.call_tool("orraenix_document_publish", {
            "domain": "notebook",
            "local_id": id_main,
            "title": f"CHIASMA BCI-02 Phases B-G Reconciliation Addendum V06 ({tag})",
            "operation_id": f"{op_prefix}-main",
            "text": main_text,
            "shared": True,
        })
        cur = client.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": id_main})
        rev_id = cur["current_revision_id"]
        src = client.call_tool("orraenix_source_read", {
            "domain": "notebook",
            "reference": {"key": {"domain_id": "notebook", "local_id": id_main}, "revision_id": rev_id},
            "offset": 0,
            "length": cur["payload_length"],
        })
        assert src["data"] == main_text
        assert hashlib.sha256(src["data"].encode("utf-8")).hexdigest() == cur["payload_digest"]

        lib_rec = client.call_tool("orraenix_library_register", {
            "operation_id": f"{op_prefix}-libreg",
            "campaign": "abyss-chiasma-bci-02-receipt-calculus-v01",
            "attempt": f"native-phases-bg-v06-{tag}",
            "status": "partial",
            "sources": [{"local_id": id_main, "revision_id": rev_id}],
        })
        assert lib_rec.get("verified") is True
        lib_checks = []
        shas = lib_rec.get("sha256", [])
        c_id = lib_rec.get("commit_id")
        for idx, rec in enumerate(lib_rec.get("records", [])):
            l_lid = rec["key"]["local_id"]
            l_head = client.call_tool("orraenix_record_current", {"domain": "library", "local_id": l_lid})
            assert l_head.get("current_revision_id") == rec["revision_id"]
            assert l_head.get("created_commit_id") == c_id
            assert l_head.get("payload_digest") == shas[idx]
            lib_checks.append({"record": rec, "expected_sha256": shas[idx], "verified_head": l_head})

        readback = {
            "schema": "CHIASMA-BCI02-PHASE-G-ORRAENIX-READBACK-V06",
            "notebook_local_id": id_main,
            "notebook_revision_id": rev_id,
            "notebook_digest": cur["payload_digest"],
            "library_receipt": lib_rec,
            "library_record_checks": lib_checks,
        }
        (RES / "PHASE-G-ORRAENIX-REGISTRATION-READBACK-V06.json").write_text(json.dumps(readback, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(readback, indent=2))
    finally:
        client.close()


if __name__ == "__main__":
    main()
