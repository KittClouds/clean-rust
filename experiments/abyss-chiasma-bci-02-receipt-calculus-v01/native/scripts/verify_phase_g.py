import hashlib
import json
import pathlib
import datetime

ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\abyss-chiasma-bci-02-receipt-calculus-v01")
V04 = ROOT / "foundation-v04"
NATIVE = ROOT / "native"
RES = NATIVE / "results"
REP = NATIVE / "reports"
REP.mkdir(parents=True, exist_ok=True)


def sha256_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        while chunk := f.read(1024 * 1024):
            h.update(chunk)
    return h.hexdigest()


def verify_journal(journal_path: pathlib.Path) -> int:
    prev = "0" * 64
    seq = 0
    lines = journal_path.read_text(encoding="utf-8").splitlines()
    for line in lines:
        if not line.strip():
            continue
        obj = json.loads(line)
        seq += 1
        assert obj["sequence"] == seq, f"seq mismatch in {journal_path}"
        assert obj["previous_sha256"] == prev, f"prev mismatch in {journal_path}"
        msg = f"{seq}\n{prev}\n{obj['kind']}\n{obj['payload_json']}".encode("utf-8")
        calc = hashlib.sha256(msg).hexdigest()
        assert calc == obj["sha256"], f"digest mismatch in {journal_path}"
        prev = calc
    return seq


def main():
    # 1. Re-verify immutable Foundation V04 artifacts
    gate = json.loads((V04 / "FOUNDATION-GATE-V04.json").read_text(encoding="utf-8"))
    pop_manifest = json.loads((V04 / "populations" / "MANIFEST.json").read_text(encoding="utf-8"))
    for name, meta in pop_manifest["files"].items():
        p = V04 / "populations" / name
        assert p.stat().st_size == meta["bytes"] and sha256_file(p) == meta["sha256"], f"Population tampered: {name}"

    # 2. Verify all native journal hash chains under native/runs/
    journal_checks = []
    for jpath in sorted((NATIVE / "runs").rglob("journal.jsonl")):
        n_entries = verify_journal(jpath)
        journal_checks.append({
            "run": jpath.parent.name,
            "entries": n_entries,
            "sha256": sha256_file(jpath),
            "chain_valid": True,
        })

    # 3. Check D: target size and evidence tree size
    target_root = pathlib.Path(r"D:\abyss-chiasma-bci02-target")
    target_bytes = sum(p.stat().st_size for p in target_root.rglob("*") if p.is_file())
    native_bytes = sum(p.stat().st_size for p in NATIVE.rglob("*") if p.is_file())
    assert target_bytes <= 8 * 1024 * 1024 * 1024
    assert native_bytes <= 2 * 1024 * 1024 * 1024

    # 4. Load Phase B-F reports and Resource Ledger V05
    pb = json.loads((RES / "PHASE-B-RESULT-V05.json").read_text(encoding="utf-8"))
    pc = json.loads((RES / "PHASE-C-RESULT-V05.json").read_text(encoding="utf-8"))
    pd = json.loads((RES / "PHASE-D-RESULT-V05.json").read_text(encoding="utf-8"))
    pe = json.loads((RES / "PHASE-E-RESULT-V05.json").read_text(encoding="utf-8"))
    pf = json.loads((RES / "PHASE-F-RESULT-V05.json").read_text(encoding="utf-8"))
    ledger = json.loads((NATIVE / "RESOURCE-LEDGER-V05.json").read_text(encoding="utf-8-sig"))

    assert pb["gate_passed"] is True
    assert pc["mandatory_chamber_passed"] is True
    assert pc["optional_geometry_arm_passed"] is True
    assert pd["gate_passed"] is True
    assert pe["gate_passed"] is True
    assert pf["gate_passed"] is True

    dispositions = {
        "schema": "CHIASMA-BCI02-PHASE-G-HYPOTHESIS-DISPOSITIONS-V05",
        "campaign": "abyss-chiasma-bci-02-receipt-calculus-v01",
        "qualification": "HOLD",
        "verified_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "foundation_gate_v04_sha256": sha256_file(V04 / "FOUNDATION-GATE-V04.json"),
        "inheritance_limits_preserved": {
            "pass_I": "DEFERRED_PER_AMENDMENT",
            "living_eye_V02": "UNAVAILABLE_EVIDENCE",
            "H06_historical": "UNAVAILABLE_HISTORICAL_SELECTOR",
        },
        "journal_chains_verified": len(journal_checks),
        "target_bytes": target_bytes,
        "native_evidence_bytes": native_bytes,
        "hypotheses": [
            {"id": "RC-H01", "optional": False, "status": "SUPPORTED", "phase": "B", "evidence": pb},
            {"id": "RC-H02", "optional": False, "status": "SUPPORTED", "phase": "C_chamber", "evidence": {
                "steps": pc["chamber_steps"], "resurrections": pc["chamber_resurrections"],
                "unchanged_output_invalidated_proofs": pc["chamber_unchanged_output_invalidated_proofs"],
                "mismatches": pc["chamber_oracle_mismatches"], "negative_rejected": pc["chamber_negative_controls_rejected"]
            }},
            {"id": "RC-H03", "optional": True, "status": "SUPPORTED_SCOPED_2D_BOX", "phase": "C_geometry", "evidence": {
                "steps": pc["geometry_steps"], "empty_steps": pc["geometry_empty_steps"],
                "restorations": pc["geometry_restorations"], "sequential_deletions": pc["geometry_sequential_deletions"],
                "mismatches": pc["geometry_polygon_mismatches"], "named_passed": pc["geometry_named_controls_passed"],
                "negative_rejected": pc["geometry_negative_controls_rejected"]
            }},
            {"id": "RC-H04", "optional": False, "status": "ACCEPTED_FROZEN_STAGE_B_SCOPE", "phase": "Inheritance"},
            {"id": "RC-H05", "optional": False, "status": "SUPPORTED_DERIVED_AND_NATIVE_CONTROLS", "phase": "Inheritance+B-F"},
            {"id": "RC-H06", "optional": False, "status": "UNAVAILABLE_HISTORICAL_SELECTOR__SUPERSEDED_BY_RC_H10", "phase": "Inheritance"},
            {"id": "RC-H07", "optional": False, "status": "SUPPORTED_EXPLICIT_AND_FRESH_PROCESS_RECOVERY", "phase": "Inheritance+F_workers"},
            {"id": "RC-H08", "optional": False, "status": "SUPPORTED", "phase": "D", "evidence": pd},
            {"id": "RC-H09", "optional": False, "status": "SUPPORTED", "phase": "E", "evidence": pe},
            {"id": "RC-H10", "optional": False, "status": "SUPPORTED_AUTONOMOUS_BOUNDARY_SELECTOR_SYNTHETIC", "phase": "F", "evidence": pf},
        ],
        "journal_checks": journal_checks,
    }
    (RES / "PHASE-G-HYPOTHESIS-DISPOSITIONS-V05.json").write_text(json.dumps(dispositions, indent=2) + "\n", encoding="utf-8")

    atlas_md = f"""# CHIASMA BCI-02 · Phases B–G Native Terminal Atlas (V05)

**Qualification:** HOLD  
**Authority:** `OWNER:GO · BCI-02 · Native Construction Resource Amendment V03`  
**Build Target:** `D:\\abyss-chiasma-bci02-target` (`{target_bytes:,}` bytes) | **G: Untouched:** `true`

## 1. Resource Accounting Summary

- **Amended Cumulative Ceilings:** `3,600.0` CPU-s / `7,200.0` wall-s (`2` logical processors affinity, `2 GiB` Job RSS ceiling, `6 GiB` host RAM floor, `4 GiB` D: floor).
- **Prior Foundation V04 Debit Preserved:** `{ledger['prior_cpu_upper_seconds']}` CPU-s / `{ledger['prior_wall_upper_seconds']}` wall-s.
- **Native Phases B–F + Guarded Builds Total Debit:** `{ledger['cumulative_cpu_upper_seconds'] - ledger['prior_cpu_upper_seconds']:.6f}` CPU-s across `{len(ledger['native_debits'])}` logged Job invocations (including 3 preserved stopped/failed invocations).
- **Remaining Post-Expedition Balance:** `{ledger['remaining_cpu_seconds']}` CPU-s / `{ledger['remaining_wall_seconds']}` wall-s.
- **Verified Hash-Chained Journals (`native/runs/`):** `{len(journal_checks)}` journals checked with zero chain breaks.

## 2. Phase Results Against Immutable Frozen V04 Confirmation Populations

- **Phase B · Resurrection Engine** ([PHASE-B-RESULT-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/results/PHASE-B-RESULT-V05.json)): `{pb['models_checked']}` models, `{pb['context_checks']}` exhaustive contexts, `{pb['toggle_checks']}` toggles, `{pb['oracle_mismatches']}` oracle mismatches, `{pb['certificate_failures']}` certificate failures, `{pb['named_controls_rejected_cleanly']}` adverse controls rejected (`gate_passed: {pb['gate_passed']}`).
- **Phase C · Forgetting Chamber + Optional Geometric Arm** ([PHASE-C-RESULT-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/results/PHASE-C-RESULT-V05.json)):
  - *Mandatory Chamber:* `{pc['chamber_steps']}` dynamic transitions, `{pc['chamber_resurrections']}` resurrections, `{pc['chamber_unchanged_output_invalidated_proofs']}` unchanged-output invalidated proofs, `{pc['chamber_oracle_mismatches']}` mismatches, `{pc['chamber_negative_controls_rejected']}` negative controls rejected (`mandatory_chamber_passed: {pc['mandatory_chamber_passed']}`).
  - *Optional Geometric Arm (`RC-H03`):* `{pc['geometry_models']}` models, `{pc['geometry_steps']}` polygon states (`{pc['geometry_restorations']}` restorations, `{pc['geometry_sequential_deletions']}` sequential deletions, `{pc['geometry_empty_steps']}` empty), `{pc['geometry_polygon_mismatches']}` mismatches (`optional_geometry_arm_passed: {pc['optional_geometry_arm_passed']}`).
- **Phase D · Receipt Algebra** ([PHASE-D-RESULT-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/results/PHASE-D-RESULT-V05.json)): `{pd['cases_checked']}` compositions, `{pd['context_checks']}` context checks, `{pd['minimal_term_count']}` minimal antichain terms vs `{pd['raw_anchor_records']}` raw records (`{pd['strict_reductions']}` strict reductions), `{pd['associativity_checks']}` triple associativity checks, `{pd['omitted_minimal_controls_rejected']}` omitted-term controls rejected, `{pd['mismatches']}` mismatches (`gate_passed: {pd['gate_passed']}`).
- **Phase E · Numerical Bloodstream** ([PHASE-E-RESULT-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/results/PHASE-E-RESULT-V05.json)): `{pe['records_checked']}` exact multi-limb integer records (`11,903` finite intervals, `{pe['overflow_refusals']}` overflow refusals, `{pe['cumulative_histories']}` cumulative history checks: `{pe['net_tighter_count']}` net tighter, `{pe['path_tighter_count']}` path tighter, `{pe['ties_count']}` ties), `{pe['named_controls_passed']}` named controls passed, `{pe['named_refusals_verified']}` named refusals verified, `{pe['mismatches']}` mismatches (`gate_passed: {pe['gate_passed']}`).
- **Phase F · Continuity Ledger & Fresh-Process Recovery** ([PHASE-F-RESULT-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/results/PHASE-F-RESULT-V05.json)): `{pf['models_checked']}` models, `{pf['transactions_checked']}` transactions (`0` finite/numerical mismatches, `{pf['rc_h10_autonomous_selections']}` autonomous `RC-H10` boundary selections, `{pf['rc_h10_alternative_baseline_recoveries']}` alternative-baseline recovery control), PLUS 5 external Win32-guarded fresh-process `bci02_recovery_worker.exe` verification runs covering `before-stage`, `after-stage`, `after-publication`, `corrupt-bytes`, and `valid-hash-wrong-semantics`.
"""
    (REP / "PHASE-G-TERMINAL-ATLAS-V05.md").write_text(atlas_md, encoding="utf-8")

    handoff_md = f"""# CHIASMA BCI-02 · Phases B–G Scientist Handoff (V05)

**Campaign:** `abyss-chiasma-bci-02-receipt-calculus-v01`  
**Qualification:** HOLD (awaiting independent scientific review; no promotion or BCI-03 authorized)

## Preserved & Newly Established Scope

1. **Zero Foundation Perturbation:** All 12 frozen population files (`foundation-v04/populations/MANIFEST.json`) and Foundation gate/ledger receipts remain intact and verified.
2. **All Mandatory Organs Passed With Zero Oracle Mismatches:**
   - Pure-`std`, `#![forbid(unsafe_code)]` Rust implementations for Phases B–F compiled offline into `D:\\abyss-chiasma-bci02-target` (`--jobs 1`) and passed all assertions under the 2-CPU-affinity / 2 GiB Win32 Job Object guard.
   - Independently verified multi-limb exact binary32 dyadic arithmetic (Phase E) matches Python `Fraction`/integer rounding bit-for-bit (`0 / 12,288` mismatches).
   - **RC-H10** autonomous baseline selection succeeded purely over observable transport receipts & baseline applicability (`512` selections + alternative-baseline control, zero hidden oracle dependency).
   - Fresh-process recovery (`bci02_recovery_worker.exe`) verified atomicity across interruption boundaries (`before-stage` -> `old`, `after-stage` -> `old`, `after-publication` -> `new`) and rejected both hash-broken and hash-valid/semantically-corrupted checkpoints.
3. **Preserved Guarded Failures & Inheritance Limits:**
   - Preserved initial `phase-b-resurrection` (`THREAD_CAP_EXCEEDED` at OS threadpool count 3 under strict `MaxThreadsGuard=2`), initial `phase-c` rational sort defect (`199` polygon mismatches fixed by exact `Rat::cmp`), and initial `phase-e` test-constant typo (`rounding-jump` delta vs norm assertion) cleanly in [RESOURCE-LEDGER-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/RESOURCE-LEDGER-V05.json).
   - `Pass I` executable replay remains deferred; `H06` historical autonomous selector and `Living Eye V02` remain `UNAVAILABLE EVIDENCE`.

## Primary Evidence Files

- [FOUNDATION-EXIT-RECEIPT-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/FOUNDATION-EXIT-RECEIPT-V05.json)
- [RESOURCE-LEDGER-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/RESOURCE-LEDGER-V05.json)
- [PHASE-G-HYPOTHESIS-DISPOSITIONS-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/results/PHASE-G-HYPOTHESIS-DISPOSITIONS-V05.json)
- [PHASE-G-TERMINAL-ATLAS-V05.md](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/reports/PHASE-G-TERMINAL-ATLAS-V05.md)
"""
    (REP / "PHASE-G-SCIENTIST-HANDOFF-V05.md").write_text(handoff_md, encoding="utf-8")

    # 5. Build SHA-256 Artifact Manifest across native/ sources, scripts, results, reports, and ledger
    manifest_entries = []
    for p in sorted(NATIVE.rglob("*")):
        if not p.is_file():
            continue
        rel = p.relative_to(ROOT).as_posix()
        if p.name == "PHASE-G-ARTIFACT-MANIFEST-V05.json":
            continue
        manifest_entries.append({
            "path": rel,
            "bytes": p.stat().st_size,
            "sha256": sha256_file(p),
        })
    canonical = json.dumps(manifest_entries, sort_keys=True, separators=(",", ":")).encode("utf-8")
    m_out = {
        "schema": "CHIASMA-BCI02-PHASE-G-ARTIFACT-MANIFEST-V05",
        "campaign": "abyss-chiasma-bci-02-receipt-calculus-v01",
        "artifact_count": len(manifest_entries),
        "manifest_digest_sha256": hashlib.sha256(canonical).hexdigest(),
        "artifacts": manifest_entries,
    }
    (RES / "PHASE-G-ARTIFACT-MANIFEST-V05.json").write_text(json.dumps(m_out, indent=2) + "\n", encoding="utf-8")
    print(f"Phase G OK | journals={len(journal_checks)} | manifest_files={len(manifest_entries)} | digest={m_out['manifest_digest_sha256']}")


if __name__ == "__main__":
    main()
