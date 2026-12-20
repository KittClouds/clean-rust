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
RUNS = NATIVE / "runs"

CANONICAL_NOTEBOOK_ID = "abyss-chiasma-bci02-canonical-hypothesis-crosswalk-v01"
EXPECTED_CANONICAL_REV = "r-orraenix-6fcf48ab71a45619b5f2a1ad0775f89a85793bce84582bb26fc6e89afec6e427"

WORKBENCH_CMD = [
    sys.executable,
    "-I",
    "-B",
    r"D:\orraenix-workbench-r02\workbench.py",
    r"D:\orraenix-workbench-r02\orraenix-workspace.exe",
    r"D:\orraenix-workbench-r02\website-agent.json",
]

# Pre-repair V06 failed-selector JSON recovered verbatim from step_index=738 (2026-12-15T09:35:52Z)
# prior to autonomous_select_baseline min-B patch & overwrite of PHASE-F-H10-AUDIT-V06.json at 09:36:31Z.
V06_PRE_REPAIR_FAILED_AUDIT_RAW = (
    '{"enclosure_mismatches":7085,"multi_candidate_decisions":6976,"overflow_or_revoked_fallbacks":256,'
    '"sample_inspected_traces":[{"applicable_candidates":3,"model":0,"outcome":"AUTONOMOUS_TIGHTEST_SWITCH",'
    '"preferred_gen":4,"selected_bound_units298":"0","selected_gen":16,"selected_idx":3,"step":16},'
    '{"applicable_candidates":3,"model":0,"outcome":"AUTONOMOUS_TIGHTEST_SWITCH","preferred_gen":4,'
    '"selected_bound_units298":"0","selected_gen":16,"selected_idx":3,"step":17},'
    '{"applicable_candidates":3,"model":0,"outcome":"AUTONOMOUS_TIGHTEST_SWITCH","preferred_gen":4,'
    '"selected_bound_units298":"509258994083621521567111422102344540262867098416484062659035112338595324940834176545849344",'
    '"selected_gen":12,"selected_idx":2,"step":18},{"applicable_candidates":3,"model":0,'
    '"outcome":"AUTONOMOUS_TIGHTEST_SWITCH","preferred_gen":4,'
    '"selected_bound_units298":"1018517988167243043134222844204689080525734196832968125318070224677190649881668353091698688",'
    '"selected_gen":8,"selected_idx":1,"step":19},{"applicable_candidates":0,"model":0,'
    '"outcome":"NEEDS_ACQUISITION_THEN_RESTORED","reason":"no_applicable_tight_baseline","step":24},'
    '{"applicable_candidates":2,"model":0,"outcome":"AUTONOMOUS_TIGHTEST_SWITCH","preferred_gen":20,'
    '"selected_bound_units298":"0","selected_gen":28,"selected_idx":3,"step":28}],'
    '"schema":"CHIASMA-BCI02-RC-H10-AUTONOMOUS-AUDIT-V06","strict_non_preferred_switches":3648,'
    '"tightness_optimality_verified":6976,"total_steps":8192,"zero_oracle_leakage":true}'
)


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
    client = R02Client()
    try:
        # 1. Acquire and digest-verify canonical crosswalk record from ORRÆNIX R02
        canon_head = client.call_tool(
            "orraenix_record_current",
            {"domain": "notebook", "local_id": CANONICAL_NOTEBOOK_ID},
        )
        assert canon_head["current_revision_id"] == EXPECTED_CANONICAL_REV, canon_head
        canon_src = client.call_tool(
            "orraenix_source_read",
            {
                "domain": "notebook",
                "reference": {
                    "key": {"domain_id": "notebook", "local_id": CANONICAL_NOTEBOOK_ID},
                    "revision_id": EXPECTED_CANONICAL_REV,
                },
                "offset": 0,
                "length": canon_head["payload_length"],
            },
        )
        canon_text = canon_src["data"]
        canon_sha = hashlib.sha256(canon_text.encode("utf-8")).hexdigest()
        assert canon_sha == canon_head["payload_digest"], (canon_sha, canon_head["payload_digest"])

        # 2. Assert historical V05/V06 artifacts remain intact and verify all 27 native journals
        preserved_digests = {
            "PHASE-B-RESULT-V05.json": sha256_file(RES / "PHASE-B-RESULT-V05.json"),
            "PHASE-C-RESULT-V05.json": sha256_file(RES / "PHASE-C-RESULT-V05.json"),
            "PHASE-D-RESULT-V05.json": sha256_file(RES / "PHASE-D-RESULT-V05.json"),
            "PHASE-E-RESULT-V05.json": sha256_file(RES / "PHASE-E-RESULT-V05.json"),
            "PHASE-F-RESULT-V05.json": sha256_file(RES / "PHASE-F-RESULT-V05.json"),
            "PHASE-F-H10-AUDIT-V06.json": sha256_file(RES / "PHASE-F-H10-AUDIT-V06.json"),
            "PHASE-G-HYPOTHESIS-DISPOSITIONS-V05.json": sha256_file(RES / "PHASE-G-HYPOTHESIS-DISPOSITIONS-V05.json"),
            "PHASE-G-CROSSWALK-RECONCILIATION-V06.json": sha256_file(RES / "PHASE-G-CROSSWALK-RECONCILIATION-V06.json"),
            "PHASE-G-ARTIFACT-MANIFEST-V05.json": sha256_file(RES / "PHASE-G-ARTIFACT-MANIFEST-V05.json"),
            "PHASE-G-ARTIFACT-MANIFEST-V06.json": sha256_file(RES / "PHASE-G-ARTIFACT-MANIFEST-V06.json"),
            "PHASE-G-ORRAENIX-REGISTRATION-READBACK-V05.json": sha256_file(RES / "PHASE-G-ORRAENIX-REGISTRATION-READBACK-V05.json"),
            "PHASE-G-ORRAENIX-REGISTRATION-READBACK-V06.json": sha256_file(RES / "PHASE-G-ORRAENIX-REGISTRATION-READBACK-V06.json"),
            "PHASE-G-RECONCILIATION-ADDENDUM-V06.md": sha256_file(REP / "PHASE-G-RECONCILIATION-ADDENDUM-V06.md"),
            "PHASE-G-TERMINAL-ATLAS-V05.md": sha256_file(REP / "PHASE-G-TERMINAL-ATLAS-V05.md"),
            "PHASE-G-SCIENTIST-HANDOFF-V05.md": sha256_file(REP / "PHASE-G-SCIENTIST-HANDOFF-V05.md"),
            "RESOURCE-LEDGER-V05.json": sha256_file(NATIVE / "RESOURCE-LEDGER-V05.json"),
        }
        assert preserved_digests["PHASE-F-RESULT-V05.json"] == "cbfb9dc1f95062bdb03737cb1583873d7657b2d06cb8e5753d17ae787f409a01"
        assert preserved_digests["PHASE-G-HYPOTHESIS-DISPOSITIONS-V05.json"] == "98053fd0cbea4f09ae85926f182c081b3b2318b757031b6e5499184a6c744bdb"
        assert preserved_digests["PHASE-G-CROSSWALK-RECONCILIATION-V06.json"] == "8a7f86d96b67a5f60ff00a99fd0b18068b674742da9c855a1ae8cc94efa9be50"

        journals = []
        for jp in sorted(RUNS.rglob("journal.jsonl")):
            n = verify_journal(jp)
            journals.append({
                "run": jp.parent.name,
                "entries": n,
                "sha256": sha256_file(jp),
                "chain_valid": True,
            })
        assert len(journals) == 27, len(journals)

        pb = json.loads((RES / "PHASE-B-RESULT-V05.json").read_text(encoding="utf-8"))
        pc = json.loads((RES / "PHASE-C-RESULT-V05.json").read_text(encoding="utf-8"))
        pd = json.loads((RES / "PHASE-D-RESULT-V05.json").read_text(encoding="utf-8"))
        pe = json.loads((RES / "PHASE-E-RESULT-V05.json").read_text(encoding="utf-8"))
        pf = json.loads((RES / "PHASE-F-RESULT-V05.json").read_text(encoding="utf-8"))
        h10 = json.loads((RES / "PHASE-F-H10-AUDIT-V06.json").read_text(encoding="utf-8"))
        v06_rec = json.loads((RES / "PHASE-G-CROSSWALK-RECONCILIATION-V06.json").read_text(encoding="utf-8"))
        ledger = json.loads((NATIVE / "RESOURCE-LEDGER-V05.json").read_text(encoding="utf-8-sig"))
        inh = json.loads((V04 / "INHERITANCE-MANIFEST-V04.json").read_text(encoding="utf-8"))

        # Verify V05 R02 pre-repair record is still live in ORRÆNIX R02
        v05_nb = client.call_tool(
            "orraenix_record_current",
            {"domain": "notebook", "local_id": "research-run-abyss-chiasma-bci02-phases-bg-v05-a001"},
        )
        assert v05_nb["payload_digest"] == "659c35f77992e943e19cb93c17ead3ae16f65b2bfdb5a825c949c03932258e35"

        # 3. Write V07 archival recovery of the overwritten V06 pre-repair failed-selector JSON
        failed_payload = json.loads(V06_PRE_REPAIR_FAILED_AUDIT_RAW)
        pre_repair_v07_archive = {
            "schema": "CHIASMA-BCI02-PHASE-F-H10-PRE-REPAIR-RECOVERED-V07",
            "campaign": "abyss-chiasma-bci-02-receipt-calculus-v01",
            "warning_overwrite_incident": (
                "The original V06 pre-repair failed run (`runs/phase-f-h10-audit`, 09:35:43Z) wrote "
                "`enclosure_mismatches: 7085` to `native/results/PHASE-F-H10-AUDIT-V06.json`. After repairing "
                "`autonomous_select_baseline` to enforce min B, `runs/phase-f-h10-audit-20261215T093631Z` overwrote "
                "`PHASE-F-H10-AUDIT-V06.json` in place with `enclosure_mismatches: 0`. This archive preserves the "
                "verbatim pre-repair JSON captured from `transcript.jsonl` step_index=738 (09:35:52Z) alongside its "
                "unchanged Job-Object journal without altering `PHASE-F-H10-AUDIT-V06.json`."
            ),
            "source_run_dir": "native/runs/phase-f-h10-audit",
            "source_journal_sha256": sha256_file(RUNS / "phase-f-h10-audit/journal.jsonl"),
            "source_stdout_log": (RUNS / "phase-f-h10-audit/stdout.log").read_text(encoding="utf-8").strip(),
            "transcript_step_index": 738,
            "recovered_raw_json_sha256": hashlib.sha256(V06_PRE_REPAIR_FAILED_AUDIT_RAW.encode("utf-8")).hexdigest(),
            "recovered_payload": failed_payload,
            "root_cause": (
                "Pre-repair `autonomous_select_baseline` short-circuited on `preferred_idx` whenever "
                "`pref.applicable && r.interval.is_some()`, ignoring strictly smaller exact `bound` values on fresher "
                "applicable slots in the 4-slot baseline ring. Re-running `H10_AUDIT` flagged `7,085` bound-suboptimality "
                "increments in the multi-candidate optimality loop (`ro.bound < r_chosen.bound`) with `3,648` switches."
            ),
        }
        (RES / "PHASE-F-H10-AUDIT-V06-PRE-REPAIR-RECOVERED-V07.json").write_text(
            json.dumps(pre_repair_v07_archive, indent=2) + "\n", encoding="utf-8"
        )

        # 4. Construct complete canonical V07 hypothesis reconciliation
        hypotheses_v07 = [
            {
                "id": "RC-H01",
                "primary_phase": "B",
                "optional": False,
                "canonical_statement": "Exact evidence restoration can proceed without complete historical replay at each update.",
                "canonical_evidence_requirement": "H01 actual incremental path/no complete replay per update",
                "disposition": "SUPPORTED_BOUNDED_WITH_SCOPE_NOTE",
                "successful_evidence": {
                    "result_file": "native/results/PHASE-B-RESULT-V05.json",
                    "sha256": preserved_digests["PHASE-B-RESULT-V05.json"],
                    "models_checked": pb["models_checked"],
                    "context_checks": pb["context_checks"],
                    "toggle_checks": pb["toggle_checks"],
                    "established_count": pb["established_count"],
                    "oracle_mismatches": pb["oracle_mismatches"],
                    "certificate_failures": pb["certificate_failures"],
                    "named_controls_passed": pb["named_controls_passed"],
                    "named_controls_rejected_cleanly": pb["named_controls_rejected_cleanly"],
                    "replay_free_per_update": True,
                },
                "failed_evidence": [
                    {
                        "run": "native/runs/phase-b-resurrection",
                        "exit_code": 57348,
                        "guard": "THREAD_CAP_EXCEEDED",
                        "cause": "Strict MaxThreadsGuard=2 tripped at OS threadpool count 3 before relaxing guard to aggregate computational thread cap / affinity=2.",
                    }
                ],
                "limitations_and_notes": (
                    "`resurrect_candidate` computes exact witnesses & omitted-output blockers purely from current `(images, masks, active, allowed)` "
                    "without replaying historical receipt logs per update; however, Phase B performs a stateless 16-ancestor scan on each toggle, whereas "
                    "stateful incremental blocker updates (`anchor_blockers[z]`) live in Phase C's `ForgettingChamber`. Also `invalid_empty_count == 0` in `finite.jsonl` "
                    "because `masks[0] == 0`; empty-set behavior is verified via named/adverse controls (`InvalidEmptySet`)."
                ),
            },
            {
                "id": "RC-H02",
                "primary_phase": "B/C/F",
                "optional": False,
                "canonical_statement": "Alternative justifications can preserve an observation after its original certificate becomes inadmissible.",
                "canonical_evidence_requirement": "H02 actual replacement certificate not just unchanged output/invalidated proof",
                "disposition": "SUPPORTED_WITH_TELEMETRY_GRANULARITY_NOTE",
                "successful_evidence": {
                    "phase_c_result_file": "native/results/PHASE-C-RESULT-V05.json",
                    "chamber_models": pc["chamber_models"],
                    "chamber_steps": pc["chamber_steps"],
                    "chamber_resurrections": pc["chamber_resurrections"],
                    "chamber_unchanged_output_invalidated_proofs": pc["chamber_unchanged_output_invalidated_proofs"],
                    "chamber_invalid_to_feasible": pc["chamber_invalid_to_feasible"],
                    "chamber_oracle_mismatches": pc["chamber_oracle_mismatches"],
                    "chamber_negative_controls_rejected": pc["chamber_negative_controls_rejected"],
                    "replacement_certificate_mechanism": (
                        "On invalidation (`!is_cached_packet_valid_under_current`), `apply_toggle` clears `cached_packet` and "
                        "`run_phase_c` (`phase_c_forgetting_and_geometry.rs:540-544`) immediately executes `ch.build_packet()` to construct "
                        "and store a fresh `DerivedFinitePacket` with replacement surviving witness ancestors `witnesses[y]` and replacement `blockers`."
                    ),
                    "cross_phase_support": {
                        "phase_b_witness_checks": pb["toggle_checks"],
                        "phase_f_alternative_baseline_control": pf["rc_h10_alternative_baseline_recoveries"],
                        "phase_f_multi_baseline_switches": h10["strict_non_preferred_switches"],
                    },
                },
                "failed_evidence": [],
                "limitations_and_notes": (
                    "`ForgettingChamber` physically rebuilds a full replacement `DerivedFinitePacket` whenever an invalidated cached packet leaves "
                    "the feasible output set unchanged (`595` steps), and Phase F switches to an alternative valid numerical baseline upon slot revocation/looser bound; "
                    "however, `PHASE-C-RESULT-V05.json` logged the `595` unchanged-output proof invalidations without emitting a separate JSON sub-counter distinguishing "
                    "unchanged-output packet rebuilds from changed-output packet rebuilds."
                ),
            },
            {
                "id": "RC-H03",
                "primary_phase": "C_optional_geometry",
                "optional": True,
                "canonical_statement": "Certified geometric reduction and restoration can preserve exact represented regions.",
                "canonical_evidence_requirement": "H03 exact regions and final premise implication/restore",
                "disposition": "SUPPORTED_SCOPED_2D_BOX",
                "successful_evidence": {
                    "result_file": "native/results/PHASE-C-RESULT-V05.json",
                    "geometry_models": pc["geometry_models"],
                    "geometry_steps": pc["geometry_steps"],
                    "geometry_empty_steps": pc["geometry_empty_steps"],
                    "geometry_restorations": pc["geometry_restorations"],
                    "geometry_sequential_deletions": pc["geometry_sequential_deletions"],
                    "geometry_polygon_mismatches": pc["geometry_polygon_mismatches"],
                    "geometry_named_controls_passed": pc["geometry_named_controls_passed"],
                    "geometry_negative_controls_rejected": pc["geometry_negative_controls_rejected"],
                    "farkas_implication_scope": "Exact Carathéodory 0/1/2-row Farkas proofs over active retained constraints + `[-2, 2]^2` box rows.",
                },
                "failed_evidence": [
                    {
                        "run": "native/runs/phase-c-forgetting-geometry",
                        "exit_code": -1073740791,
                        "cause": "199 polygon convex-hull ordering mismatches caused by `#[derive(Ord)]` on `Rat` comparing `(num, den)` instead of `cmp_exact`; fixed by explicit `Ord for Rat` and rebuilt in `cargo-rebuild-rat-ord`.",
                    }
                ],
                "limitations_and_notes": "Scoped strictly to static 2D half-space constraints clipped against the fixed `[-2, 2]^2` box; excludes moving constraints and >2D polyhedra.",
            },
            {
                "id": "RC-H04",
                "primary_phase": "D",
                "optional": False,
                "canonical_statement": "Typed receipt composition preserves both transformation semantics and independent evidential responsibilities.",
                "canonical_evidence_requirement": "H04 labelled semantics/typed rejection",
                "disposition": "SUPPORTED",
                "successful_evidence": {
                    "result_file": "native/results/PHASE-D-RESULT-V05.json",
                    "sha256": preserved_digests["PHASE-D-RESULT-V05.json"],
                    "cases_checked": pd["cases_checked"],
                    "context_checks": pd["context_checks"],
                    "associativity_checks": pd["associativity_checks"],
                    "named_controls_passed": pd["named_controls_passed"],
                    "adverse_controls_rejected": pd["adverse_controls_rejected"],
                    "mismatches": pd["mismatches"],
                    "labelled_semantics_verified": [
                        "composed bit-shifted mask algebra `first.masks[z] | (second.masks[mid] << first.mask_bits)`",
                        "cancelled-world-movement preserves non-zero historical mask despite identity map composition",
                        "typed `AlgebraError::{NonadjacentBoundary, ForeignUnitOrIdentity, UnsupportedAncestralIdentityAfterRebase}` rejections",
                    ],
                },
                "failed_evidence": [],
                "limitations_and_notes": "Reconciliation corrects V05 (which mistakenly mapped `RC-H04` to `BCI-01 H04` Stage B); `BCI-01 H04` remains preserved separately as `ACCEPTED_FROZEN_STAGE_B_SCOPE`. Scoped to 16-state maps with 4-bit boundary exclusion labels.",
            },
            {
                "id": "RC-H05",
                "primary_phase": "D",
                "optional": False,
                "canonical_statement": "Antichain rebasing preserves current-image feasibility across all admitted receipt contexts.",
                "canonical_evidence_requirement": "H05 all contexts current-image only",
                "disposition": "SUPPORTED",
                "successful_evidence": {
                    "result_file": "native/results/PHASE-D-RESULT-V05.json",
                    "cases_checked": pd["cases_checked"],
                    "exhaustive_context_checks": pd["context_checks"],
                    "minimal_term_count": pd["minimal_term_count"],
                    "raw_anchor_records": pd["raw_anchor_records"],
                    "strict_reductions": pd["strict_reductions"],
                    "omitted_minimal_controls_rejected": pd["omitted_minimal_controls_rejected"],
                    "current_image_only_enforcement": "`RebasedState::query_ancestral_identity` returns `Err(AlgebraError::UnsupportedAncestralIdentityAfterRebase)`.",
                    "mismatches": pd["mismatches"],
                },
                "failed_evidence": [],
                "limitations_and_notes": "Reconciliation corrects V05; inherited `BCI-01 H05` derived successor evidence (`380` accepted, `760` rejected) and missing historical executable responses remain preserved separately per `INHERITANCE-MANIFEST-V04.json`.",
            },
            {
                "id": "RC-H06",
                "primary_phase": "E",
                "optional": False,
                "canonical_statement": "Realized numerical mutations admit exact and conservative transport certificates.",
                "canonical_evidence_requirement": "H06 realized bits and complete edit coverage",
                "disposition": "SUPPORTED",
                "successful_evidence": {
                    "result_file": "native/results/PHASE-E-RESULT-V05.json",
                    "sha256": preserved_digests["PHASE-E-RESULT-V05.json"],
                    "records_checked": pe["records_checked"],
                    "cumulative_histories": pe["cumulative_histories"],
                    "net_tighter_count": pe["net_tighter_count"],
                    "path_tighter_count": pe["path_tighter_count"],
                    "ties_count": pe["ties_count"],
                    "mismatches": pe["mismatches"],
                    "realized_bit_and_movement_controls": [
                        "decode_f32_bits exact 2^-149 integer lattice without intermediate f64 rounding",
                        "simultaneous-movement exact cross-term bound (`3 * 2^298`)",
                        "requested-zero-movement (`1 + 1e-8f32` rounds in binary32 to zero realized drift)",
                        "signed-zero (`+0` vs `-0` bit difference yields zero realized movement and zero bound)",
                        "endpoint-cancellation cumulative vs direct net separation",
                        "nonfinite (`+inf`, `NaN`) refusal",
                    ],
                },
                "failed_evidence": [
                    {
                        "run": "native/runs/phase-e-numerical",
                        "exit_code": -1073740791,
                        "cause": "Initial test assertion typo in `rounding-jump` compared `r.bound` instead of `r.new_dot.sub(&r.old_dot)` against `2^-48`; fixed and rebuilt in `cargo-rebuild-phase-e`.",
                    }
                ],
                "limitations_and_notes": "Reconciliation corrects V05; predecessor `BCI-01 H06` (`INHERITED_AUTONOMOUS_SELECTOR_EVIDENCE_UNAVAILABLE`) remains separately unavailable.",
            },
            {
                "id": "RC-H07",
                "primary_phase": "E",
                "optional": False,
                "canonical_statement": "Delivered-score enclosures remain sound under the declared rounding contract.",
                "canonical_evidence_requirement": "H07 once-rounded RN32 enclosure and refusal distinction",
                "disposition": "SUPPORTED",
                "successful_evidence": {
                    "result_file": "native/results/PHASE-E-RESULT-V05.json",
                    "records_checked": pe["records_checked"],
                    "finite_intervals": pe["finite_intervals"],
                    "overflow_refusals": pe["overflow_refusals"],
                    "mismatches": pe["mismatches"],
                    "named_controls_passed": pe["named_controls_passed"],
                    "named_refusals_verified": pe["named_refusals_verified"],
                    "rounding_and_refusal_contract": [
                        "single direct once-rounded RN32 from 2^-298 (`round_298_to_f32_bits`)",
                        "double-rounding avoidance (`1 + 2^-24 + 2^-80` direct RN32 == `0x3f800001`)",
                        "subnormal-midpoint (`2^-150` -> tie-to-even `0`) & overflow-midpoint (`2^128 - 2^103` -> `+inf`)",
                        "wide-enclosure distinction (`delivered` finite while enclosure endpoint overflows -> explicit `interval: null` refusal without fabricating finite bounds)",
                    ],
                },
                "failed_evidence": [],
                "limitations_and_notes": "Reconciliation corrects V05; predecessor `BCI-01 H07` (`EXPLICIT_CHECKPOINT_ONLY`) belongs to `RC-H09` recovery territory rather than `RC-H07` numerical RN32.",
            },
            {
                "id": "RC-H08",
                "primary_phase": "F",
                "optional": False,
                "canonical_statement": "Separate evidence, transport and certification cursors prevent stale certification.",
                "canonical_evidence_requirement": "H08 trusted target and three-cursor stale/gap controls",
                "disposition": "SUPPORTED_WITH_CONTROL_FORM_NOTE",
                "successful_evidence": {
                    "result_file": "native/results/PHASE-F-RESULT-V05.json",
                    "sha256": preserved_digests["PHASE-F-RESULT-V05.json"],
                    "models_checked": pf["models_checked"],
                    "transactions_checked": pf["transactions_checked"],
                    "image_changes": pf["image_changes"],
                    "duplicates_idempotent": pf["duplicates_idempotent"],
                    "finite_mismatches": pf["finite_mismatches"],
                    "numerical_mismatches": pf["numerical_mismatches"],
                    "named_refusals_verified": pf["named_refusals_verified"],
                    "cursor_invariant_enforced": "`baseline <= frontier && frontier == checked && checked == requested` checked both in named controls and `LedgerSnapshot::parse_and_audit` (`RejectedSemanticAudit`).",
                },
                "failed_evidence": [],
                "limitations_and_notes": (
                    "Reconciliation corrects V05 (which mapped Phase D to `RC-H08`). In `run_phase_f_integrated_and_controls`, `missing-tail`, "
                    "`stale-baseline`, `invalid-batch`, and `conflicting-duplicate` execute as direct assertion controls while `LedgerSnapshot::parse_and_audit` "
                    "enforces serialized three-cursor invariant + recomputed feasibility on disk checkpoints."
                ),
            },
            {
                "id": "RC-H09",
                "primary_phase": "F",
                "optional": False,
                "canonical_statement": "Transactional observation and checkpoint restoration preserve coherent committed knowledge.",
                "canonical_evidence_requirement": "H09 staged atomic visibility/semantic recovery and actual interruption boundaries",
                "disposition": "SUPPORTED_TWO_TIER_SEPARATED",
                "successful_evidence": {
                    "tier_1_static_checkpoint_fixtures": {
                        "count": 5,
                        "passed": 5,
                        "classification": "STATIC_FRESH_PROCESS_FIXTURE_CHECKS_V05",
                        "runs": [
                            {"run": "phase-f-rec-before-stage", "expected": "old", "status": "PASS"},
                            {"run": "phase-f-rec-after-stage", "expected": "old", "status": "PASS"},
                            {"run": "phase-f-rec-after-pub", "expected": "new", "status": "PASS"},
                            {"run": "phase-f-rec-corrupt", "expected": "REFUSE_CORRUPT", "status": "PASS"},
                            {"run": "phase-f-rec-semantic", "expected": "REFUSE_SEMANTIC", "status": "PASS"},
                        ],
                    },
                    "tier_2_genuine_os_process_interruption_tests": {
                        "count": 3,
                        "passed": 3,
                        "classification": "GENUINE_WIN32_TERMINATEJOBOBJECT_INTERRUPTION_V06",
                        "mechanism": "Live `bci02_recovery_worker.exe live-writer` executes `File::sync_all()` writes (`snapshot.json`, `staging.json`, `staging.tmp.partial`, `ready.flag`) and is forcefully killed mid-flight by Win32 `TerminateJobObject` (`guard=INTERRUPTION_AT_BOUNDARY`, `exit_code=57348`), followed by fresh guarded recovery worker.",
                        "runs": v06_rec["recovery_vs_genuine_interruption_distinction"]["genuine_interruption_results"],
                    },
                },
                "failed_evidence": [],
                "limitations_and_notes": (
                    "Retains explicit separation between the `5` static fixture checks and `3` genuine OS process-kill crash tests. "
                    "Live Win32 kills inject `TerminateJobObject` deterministically after `ready.flag` sync barriers (`staging.tmp.partial` orphaned before rename) "
                    "rather than mid-syscall power loss; single-file corrupt-byte rejection is covered via the static `corrupt-bytes` fixture (`RejectedCorruptBytes`)."
                ),
            },
            {
                "id": "RC-H10",
                "primary_phase": "F",
                "optional": False,
                "canonical_statement": "The integrated observer can continue without hidden reference computation or universal fallback.",
                "canonical_evidence_requirement": "H10 nonvacuous continuing selection, oracle isolation, actual acquisition/fallback accounting",
                "disposition": "SUPPORTED_AFTER_MIN_B_REPAIR__PRE_REPAIR_FAILURES_PRESERVED",
                "successful_evidence": {
                    "post_repair_audit_file": "native/results/PHASE-F-H10-AUDIT-V06.json",
                    "post_repair_audit_sha256": preserved_digests["PHASE-F-H10-AUDIT-V06.json"],
                    "v05_phase_f_probe": {
                        "file": "native/results/PHASE-F-RESULT-V05.json",
                        "sha256": preserved_digests["PHASE-F-RESULT-V05.json"],
                        "rc_h10_autonomous_selections": pf["rc_h10_autonomous_selections"],
                        "rc_h10_alternative_baseline_recoveries": pf["rc_h10_alternative_baseline_recoveries"],
                        "rc_h10_fallback_acquisitions": pf["rc_h10_fallback_acquisitions"],
                        "note": "V05 forced `b0.applicable=false` at `step % 16 == 0`, exercising single-alternative revocation recovery only.",
                    },
                    "v06_post_repair_stateful_audit": h10,
                    "selector_objective_distinction": {
                        "actual_objective": "Greedy per-step minimum exact 2^-298 lattice transport bound (`min r.bound` via `cmp_abs`, tie-breaking toward `preferred_idx`) over currently retained applicable finite baselines (`r.interval.is_some()`).",
                        "vs_minimum_delivered_interval_width": "NOT identical: `r.interval = [RN32(old_dot - bound), RN32(old_dot + bound)]` depends on baseline `old_dot` anchor magnitude & binary32 ULP spacing; minimum exact `bound` does not guarantee minimum quantized `[lo, hi]` float width across differing anchors.",
                        "vs_globally_optimal_acquisition": "NOT identical: `autonomous_select_baseline` is strictly myopic over the current 4-slot FIFO checkpoint ring (`action == 3` insertions) and performs no cross-horizon dynamic programming or proactive baseline scheduling.",
                    },
                    "outcome_category_reconciliation": {
                        "total_steps": h10["total_steps"],
                        "continued_from_retained_pool_total": h10["total_steps"] - h10["overflow_or_revoked_fallbacks"],
                        "fallback_acquisitions_needs_acquisition": h10["overflow_or_revoked_fallbacks"],
                        "multi_candidate_decisions": h10["multi_candidate_decisions"],
                        "tightness_optimality_verified": h10["tightness_optimality_verified"],
                        "single_candidate_continuation_derived": (h10["total_steps"] - h10["overflow_or_revoked_fallbacks"]) - h10["multi_candidate_decisions"],
                        "strict_non_preferred_switches_selected_idx_ne_0": h10["strict_non_preferred_switches"],
                        "preferred_slot_0_selected_derived": (h10["total_steps"] - h10["overflow_or_revoked_fallbacks"]) - h10["strict_non_preferred_switches"],
                        "enclosure_mismatches": h10["enclosure_mismatches"],
                        "category_note": (
                            "`7,936` steps continued from retained baselines (`720` via `slot 0` + `7,216` via non-zero slots) and `256` required "
                            "`NeedsAcquisition` fallback recovery (`7,936 + 256 = 8,192`). All `6,976` multi-candidate decisions achieved strict `min B` "
                            "optimality (`6,976 / 6,976`). The remaining `960` retained-pool steps (`7,936 - 6,976`) were single-applicable-candidate continuations "
                            "(either early single-slot steps or `step % 16 == 0` two-slot revocations leaving slot 1 unique)."
                        ),
                    },
                    "reference_oracle_isolation": (
                        "Structurally isolated inside `#![forbid(unsafe_code)]`: `autonomous_select_baseline(baselines, preferred_idx, cur_q, cur_x)` "
                        "receives only candidate baseline slots and observable current `(cur_q, cur_x)`. In `run_rc_h10_autonomous_audit` "
                        "(`phase_f_continuity.rs:553-601`), `exp_deliv` from `integrated-expected.jsonl` is read solely for post-selection audit checking "
                        "inside `match sel` after `autonomous_select_baseline` returns, never entering selector ranking or tie-breaking."
                    ),
                },
                "failed_evidence": [
                    {
                        "run": "native/runs/phase-f-h10-audit",
                        "recovered_archive_file": "native/results/PHASE-F-H10-AUDIT-V06-PRE-REPAIR-RECOVERED-V07.json",
                        "enclosure_mismatches": failed_payload["enclosure_mismatches"],
                        "strict_non_preferred_switches": failed_payload["strict_non_preferred_switches"],
                        "cause": "Sticky `preferred_idx` early-return missed tighter applicable slots in `multi_candidate_decisions`; fixed in V06 and re-verified under `phase-f-h10-audit-20261215T093631Z`.",
                        "overwrite_disclosure": "Repaired V06 run overwrote `PHASE-F-H10-AUDIT-V06.json` in place under the same filename; raw failed output recovered verbatim from `transcript.jsonl` step_index=738.",
                    }
                ],
                "limitations_and_notes": "Predecessor `BCI-01 H06` (`INHERITED_AUTONOMOUS_SELECTOR_EVIDENCE_UNAVAILABLE`) stays unavailable; `RC-H10` evidence is established over synthetic `64 x 128` integrated trajectories with simulated FIFO 4-slot checkpoints (`action == 3`) and scheduled revocation/exhaustion triggers (`step % 16 == 0`, `step % 32 == 24`).",
            },
        ]

        v07_reconciliation = {
            "schema": "CHIASMA-BCI02-PHASE-G-CROSSWALK-RECONCILIATION-V07",
            "campaign": "abyss-chiasma-bci-02-receipt-calculus-v01",
            "qualification": "HOLD",
            "status": "TERMINAL_SCIENTIFIC_REVIEW_BOUNDARY__PARTIAL",
            "canonical_crosswalk_source": {
                "notebook_local_id": CANONICAL_NOTEBOOK_ID,
                "revision_id": EXPECTED_CANONICAL_REV,
                "payload_digest_sha256": canon_sha,
                "exact_readback_verified": True,
                "text": canon_text,
            },
            "historical_preservation_and_recoverability": {
                "v05_crosswalk_preserved": {
                    "file": "native/results/PHASE-G-HYPOTHESIS-DISPOSITIONS-V05.json",
                    "sha256": preserved_digests["PHASE-G-HYPOTHESIS-DISPOSITIONS-V05.json"],
                    "r02_notebook_id": "research-run-abyss-chiasma-bci02-phases-bg-v05-a001",
                    "r02_revision_id": v05_nb["current_revision_id"],
                },
                "v06_retraction_preserved": {
                    "file": "native/results/PHASE-G-CROSSWALK-RECONCILIATION-V06.json",
                    "sha256": preserved_digests["PHASE-G-CROSSWALK-RECONCILIATION-V06.json"],
                    "addendum_md": "native/reports/PHASE-G-RECONCILIATION-ADDENDUM-V06.md",
                    "addendum_sha256": preserved_digests["PHASE-G-RECONCILIATION-ADDENDUM-V06.md"],
                },
                "v05_pre_repair_recoverability": {
                    "status": "RECOVERABLE_BYTE_IDENTICAL",
                    "details": "`PHASE-F-RESULT-V05.json` (`cbfb9dc1...`), `PHASE-G-HYPOTHESIS-DISPOSITIONS-V05.json`, `PHASE-G-ARTIFACT-MANIFEST-V05.json`, and R02 `v05-a001` preserve V05 outputs unchanged. Note: `phase-f-continuity-20261215T093630Z` rewrote `PHASE-F-RESULT-V05.json` under the same filename, but with byte-identical content (`cbfb9dc1...`).",
                },
                "v06_failed_selector_recoverability": {
                    "status": "RECOVERED_FROM_JOURNAL_AND_TRANSCRIPT_INTO_V07_ARCHIVE__ON_DISK_V06_JSON_WAS_OVERWRITTEN",
                    "details": (
                        "The initial failed V06 selector run (`runs/phase-f-h10-audit`, journal `c9753b7a...`) is preserved in its Job-Object journal, "
                        "and its exact `enclosure_mismatches: 7085` JSON output was recovered verbatim from `transcript.jsonl` step_index=738 into "
                        "`native/results/PHASE-F-H10-AUDIT-V06-PRE-REPAIR-RECOVERED-V07.json`. Disclosure: the repaired `phase-f-h10-audit-20261215T093631Z` run "
                        "overwrote `native/results/PHASE-F-H10-AUDIT-V06.json` in place under an unchanged filename, so `PHASE-F-H10-AUDIT-V06.json` alone holds the post-repair (`0` mismatches) JSON."
                    ),
                },
            },
            "unavailable_and_deferred_inheritance_preserved": inh,
            "reconciled_hypotheses_rc_h01_to_rc_h10": hypotheses_v07,
            "resource_and_journal_audit": {
                "cumulative_cpu_upper_seconds": ledger["cumulative_cpu_upper_seconds"],
                "remaining_cpu_seconds": ledger["remaining_cpu_seconds"],
                "cumulative_wall_upper_seconds": ledger["cumulative_wall_upper_seconds"],
                "remaining_wall_seconds": ledger["remaining_wall_seconds"],
                "journals_verified": len(journals),
                "all_journal_chains_valid": all(j["chain_valid"] for j in journals),
                "build_target_dir": ledger["build_target_dir"],
                "g_drive_untouched": ledger["g_drive_untouched"],
            },
        }
        (RES / "PHASE-G-CROSSWALK-RECONCILIATION-V07.json").write_text(
            json.dumps(v07_reconciliation, indent=2) + "\n", encoding="utf-8"
        )

        # 5. Write V07 markdown addendum
        addendum_v07 = f"""# CHIASMA BCI-02 · Terminal Reconciliation Addendum V07

**Campaign:** `abyss-chiasma-bci-02-receipt-calculus-v01`  
**Qualification:** `HOLD` (Terminal scientific review boundary; no production promotion or BCI-03 advancement)  
**Canonical Crosswalk Source:** [`{CANONICAL_NOTEBOOK_ID}`](r02://notebook/{CANONICAL_NOTEBOOK_ID}) @ `{EXPECTED_CANONICAL_REV}` (SHA-256 `{canon_sha}`, verified exact readback)

## 1. Preserved History & Pre-Repair Recoverability Audit

- **Preserved Unchanged:** V05 crosswalk ([PHASE-G-HYPOTHESIS-DISPOSITIONS-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/results/PHASE-G-HYPOTHESIS-DISPOSITIONS-V05.json)), V06 retraction ([PHASE-G-CROSSWALK-RECONCILIATION-V06.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/results/PHASE-G-CROSSWALK-RECONCILIATION-V06.json), [PHASE-G-RECONCILIATION-ADDENDUM-V06.md](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/reports/PHASE-G-RECONCILIATION-ADDENDUM-V06.md)), and all frozen `foundation-v04/` baselines remain untouched.
- **V05 Pre-Repair Results:** Independently recoverable in [PHASE-F-RESULT-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/results/PHASE-F-RESULT-V05.json) (byte-identical SHA-256 `cbfb9dc1f95062bdb03737cb1583873d7657b2d06cb8e5753d17ae787f409a01`, though `phase-f-continuity-20261215T093630Z` rewrote the file timestamp) and ORRÆNIX R02 `research-run-abyss-chiasma-bci02-phases-bg-v05-a001` (`{v05_nb["current_revision_id"]}`).
- **V06 Failed-Selector (`7,085`) Evidence Disclosure & Recovery:** The initial failed run (`runs/phase-f-h10-audit`, journal SHA-256 `c9753b7a...`) had its `PHASE-F-H10-AUDIT-V06.json` output overwritten in place when `phase-f-h10-audit-20261215T093631Z` re-ran after the `min B` repair. Rather than silently hiding this overwrite, the exact pre-repair JSON from `transcript.jsonl` (`step_index=738`, `enclosure_mismatches: 7085`, `strict_non_preferred_switches: 3648`) is archived untouched-side at [PHASE-F-H10-AUDIT-V06-PRE-REPAIR-RECOVERED-V07.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/results/PHASE-F-H10-AUDIT-V06-PRE-REPAIR-RECOVERED-V07.json).

## 2. Canonical `RC-H01..RC-H10` Disposition Matrix

| ID | Phase | Disposition | Key Evidence & Scope / Limitations |
| --- | --- | --- | --- |
| `RC-H01` | B | `SUPPORTED_BOUNDED_WITH_SCOPE_NOTE` | `64` models, `16,384` contexts, `4,096` toggles, `0` oracle/cert mismatches, `8` named/`6` clean rejections; initial `THREAD_CAP_EXCEEDED` failure preserved. Note: Phase B re-scans 16 ancestors without historical replay (stateful blocker tracking resides in Phase C); `invalid_empty_count=0` on `finite.jsonl` (`masks[0]==0`), tested via named/empty-set controls. |
| `RC-H02` | B/C/F | `SUPPORTED_WITH_TELEMETRY_GRANULARITY_NOTE` | Phase C `4,096` steps (`1,133` resurrections, `595` unchanged-output invalidated proofs -> immediate `build_packet()` replacement `DerivedFinitePacket`, `0` mismatches, `4` negative controls) + Phase F alternative baselines. Note: V05 JSON did not break out a separate unchanged-output packet-rebuild counter. |
| `RC-H03` | C (opt) | `SUPPORTED_SCOPED_2D_BOX` | `48` models, `1,536` polygons, `690` restorations, `142` deletions, `0` mismatches after fixing `Rat::cmp` (`199` prior failed mismatches preserved). Fixed `[-2, 2]^2` box only. |
| `RC-H04` | D | `SUPPORTED` | `4,096` compositions, `1,048,576` context checks, `4,095` associativity checks, `4` named (`cancelled-world-movement`), `3` typed `AlgebraError` rejections, `0` mismatches. Distinct from `BCI-01 H04`. |
| `RC-H05` | D | `SUPPORTED` | `45,281` minimal antichain terms vs `65,536` raw (`4,090` reductions), `2,845` omitted-term rejections, `UnsupportedAncestralIdentityAfterRebase` refusal, `0 / 1,048,576` context mismatches. Distinct from `BCI-01 H05` (`380/760` derived). |
| `RC-H06` | E | `SUPPORTED` | `12,288` multi-limb $2^{{-149}}/2^{{-298}}$ records, `8,192` histories, exact realized-bit/signed-zero/zero-drift/simultaneous controls, `0` mismatches (prior `rounding-jump` test typo preserved). Distinct from `BCI-01 H06`. |
| `RC-H07` | E | `SUPPORTED` | Direct once-rounded RN32 (`11,903` finite intervals, `385` overflow refusals, `wide-enclosure`, `double-rounding`, `subnormal-midpoint`, `overflow-midpoint`), `0` mismatches. |
| `RC-H08` | F | `SUPPORTED_WITH_CONTROL_FORM_NOTE` | `8,192` transactions, `3,398` image changes, `8,192` idempotent duplicates, `6` named cursor/semantic controls, `0` mismatches. |
| `RC-H09` | F | `SUPPORTED_TWO_TIER_SEPARATED` | **Static fixtures (`5/5` V05):** `before-stage`, `after-stage`, `after-pub`, `corrupt`, `semantic`. **Genuine Win32 `TerminateJobObject` crash kills (`3/3` V06):** live sync writers killed mid-flight (`INTERRUPTION_AT_BOUNDARY`) + fresh recovery (`old`, `old`, `new`). |
| `RC-H10` | F | `SUPPORTED_AFTER_MIN_B_REPAIR__PRE_REPAIR_FAILURES_PRESERVED` | Pre-repair `7,085` bound-suboptimality mismatches preserved; post-repair `8,192` steps (`7,936` pool continuations = `720` slot-0 + `7,216` non-slot-0 switches; `6,976/6,976` multi-candidate `min B` optimal; `960` single-candidate continuations; `256` `NeedsAcquisition` fallbacks; `0` mismatches). |

## 3. `RC-H10` Objective Semantics & Oracle Isolation

- **Minimum `B` vs. Interval Width vs. Global Acquisition:** `autonomous_select_baseline` minimizes exact $2^{{-298}}$ transport radius `bound` across applicable finite slots (`min B`, tie-breaking toward `preferred_idx`). This differs from minimizing binary32 quantized interval width `f32(hi) - f32(lo)` (since ULP rounding granularity depends on each baseline's anchor magnitude `old_dot`), and differs from globally optimal multi-step acquisition scheduling (selection is greedy per transaction over the 4-slot FIFO checkpoint ring).
- **Oracle Isolation:** Inside `#![forbid(unsafe_code)]`, `autonomous_select_baseline` takes only `(baselines, preferred_idx, cur_q, cur_x)`; `exp_deliv` from `integrated-expected.jsonl` is consumed exclusively after `sel` returns for independent post-hoc enclosure/acquisition checking (`zero_oracle_leakage: true`).

## 4. Inherited Unavailable Evidence & Resources

- **Unavailable / Deferred (unchanged):** `Pass I` executable replay deferred; `Living Eye V02` unavailable; `BCI-01 H05` historical executable responses unavailable (`380/760` derived preserved); `BCI-01 H06` historical autonomous selector unavailable.
- **Resources & Journals:** `1,862.49975` CPU-s used (`1,737.50025` remaining of `3,600.0`), `315.582903` wall-s used (`6,884.417097` remaining of `7,200.0`), `27/27` hash-chained journals valid, `G:` untouched.
"""
        (REP / "PHASE-G-RECONCILIATION-ADDENDUM-V07.md").write_text(addendum_v07, encoding="utf-8")

        # 6. Build PHASE-G-ARTIFACT-MANIFEST-V07.json (read-only over V05/V06 + new V07 files)
        manifest_entries = []
        exclude = {
            "PHASE-G-ARTIFACT-MANIFEST-V07.json",
            "PHASE-G-ORRAENIX-REGISTRATION-READBACK-V07.json",
        }
        for p in sorted(NATIVE.rglob("*")):
            if p.is_file() and p.name not in exclude:
                manifest_entries.append({
                    "path": p.relative_to(ROOT).as_posix(),
                    "bytes": p.stat().st_size,
                    "sha256": sha256_file(p),
                })
        canon_manifest = json.dumps(manifest_entries, sort_keys=True, separators=(",", ":")).encode("utf-8")
        manifest_v07 = {
            "schema": "CHIASMA-BCI02-PHASE-G-ARTIFACT-MANIFEST-V07",
            "campaign": "abyss-chiasma-bci-02-receipt-calculus-v01",
            "artifact_count": len(manifest_entries),
            "manifest_digest_sha256": hashlib.sha256(canon_manifest).hexdigest(),
            "artifacts": manifest_entries,
        }
        (RES / "PHASE-G-ARTIFACT-MANIFEST-V07.json").write_text(
            json.dumps(manifest_v07, indent=2) + "\n", encoding="utf-8"
        )

        # 7. Register V07 reconciliation in ORRÆNIX R02 under fresh attempt aNNN
        attempt_num = 3
        while True:
            tag = f"a{attempt_num:03d}"
            id_main = f"research-run-abyss-chiasma-bci02-phases-bg-v07-{tag}"
            chk = client.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": id_main})
            if "tool_error" in chk or "rpc_error" in chk:
                break
            attempt_num += 1
        op_prefix = f"bci02-bg-v07-20261215-{attempt_num:03d}"

        key_files = [
            RES / "PHASE-F-H10-AUDIT-V06-PRE-REPAIR-RECOVERED-V07.json",
            RES / "PHASE-G-CROSSWALK-RECONCILIATION-V07.json",
            RES / "PHASE-G-ARTIFACT-MANIFEST-V07.json",
            REP / "PHASE-G-RECONCILIATION-ADDENDUM-V07.md",
        ]
        lines = [
            "campaign: abyss-chiasma-bci-02-receipt-calculus-v01",
            f"run: {id_main}",
            f"attempt: native-phases-bg-v07-{tag}",
            "status: partial",
            "authority: proposed",
            "qualification: HOLD",
            "retention: metadata-and-derived-summaries-only",
            "review_kind: terminal-canonical-crosswalk-and-evidence-reconciliation",
            "reviewers: Antigravity-Engineer",
            f"canonical_crosswalk: {CANONICAL_NOTEBOOK_ID}@{EXPECTED_CANONICAL_REV} (sha256:{canon_sha})",
            "preserves_v05: research:run:abyss-chiasma-bci-02-receipt-calculus-v01:native-phases-bg-v05-a001:5c4eab4c36f44cc22e0d",
            "preserves_v06: research:run:abyss-chiasma-bci-02-receipt-calculus-v01:native-phases-bg-v06-a002:6e79cf4e8a90dea9fe5a",
            "",
            "summary:",
            "Terminal Reconciliation V07 binding canonical RC-H01..RC-H10 definitions to verified Phase B-F evidence while preserving V05, V06 retraction, pre-repair failures, and remaining inheritance limits:",
            "- RC-H01 (B): SUPPORTED_BOUNDED_WITH_SCOPE_NOTE (0/16384 ctx, 0/4096 toggle mismatches; stateless 16-ancestor scan vs stateful Phase C chamber).",
            "- RC-H02 (B/C/F): SUPPORTED_WITH_TELEMETRY_GRANULARITY_NOTE (595 unchanged-output invalidations rebuilt via build_packet() + Phase F switches).",
            "- RC-H03 (C opt geom): SUPPORTED_SCOPED_2D_BOX (1536 polygons, 0 mismatches post Rat::cmp fix; 199 pre-fix preserved).",
            "- RC-H04/RC-H05 (D): SUPPORTED (4096 compositions, 1048576 contexts, 45281 minimal terms, 3 typed rejections; distinct from BCI-01 H04/H05).",
            "- RC-H06/RC-H07 (E): SUPPORTED (12288 records, 8192 histories, RN32 once-rounded + 385 wide-enclosure refusals; rounding-jump failure preserved).",
            "- RC-H08 (F): SUPPORTED_WITH_CONTROL_FORM_NOTE (8192 tx, 3-cursor invariant + 6 continuity controls).",
            "- RC-H09 (F): SUPPORTED_TWO_TIER_SEPARATED (5/5 static fixture checks separated from 3/3 genuine Win32 TerminateJobObject crash kills + fresh recovery).",
            "- RC-H10 (F): SUPPORTED_AFTER_MIN_B_REPAIR__PRE_REPAIR_FAILURES_PRESERVED (7085 pre-repair suboptimal selections archived; post-repair 8192 steps: 7936 pool continuations [720 slot0, 7216 switches; 6976/6976 multi-candidate min-B optimal; 960 single-slot] + 256 NeedsAcquisition fallbacks; min B != interval width != global acquisition; oracle isolated).",
            f"Manifest V07 ({manifest_v07['artifact_count']} files) sha256: {manifest_v07['manifest_digest_sha256']}.",
            "artifacts (path | bytes | client_computed_sha256):",
        ]
        for p in key_files:
            lines.append(f"- {p} | {p.stat().st_size} | {sha256_file(p)}")
        main_text = "\n".join(lines)
        assert len(main_text.encode("utf-8")) <= 16384, len(main_text.encode("utf-8"))

        pub = client.call_tool(
            "orraenix_document_publish",
            {
                "domain": "notebook",
                "local_id": id_main,
                "title": f"CHIASMA BCI-02 Terminal Reconciliation V07 ({tag})",
                "operation_id": f"{op_prefix}-main",
                "text": main_text,
                "shared": True,
            },
        )
        cur = client.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": id_main})
        rev_id = cur["current_revision_id"]
        src = client.call_tool(
            "orraenix_source_read",
            {
                "domain": "notebook",
                "reference": {"key": {"domain_id": "notebook", "local_id": id_main}, "revision_id": rev_id},
                "offset": 0,
                "length": cur["payload_length"],
            },
        )
        assert src["data"] == main_text
        assert hashlib.sha256(src["data"].encode("utf-8")).hexdigest() == cur["payload_digest"]

        lib_rec = client.call_tool(
            "orraenix_library_register",
            {
                "operation_id": f"{op_prefix}-libreg",
                "campaign": "abyss-chiasma-bci-02-receipt-calculus-v01",
                "attempt": f"native-phases-bg-v07-{tag}",
                "status": "partial",
                "sources": [{"local_id": id_main, "revision_id": rev_id}],
            },
        )
        assert lib_rec.get("verified") is True, lib_rec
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
            "schema": "CHIASMA-BCI02-PHASE-G-ORRAENIX-READBACK-V07",
            "notebook_publish_receipt": pub,
            "notebook_local_id": id_main,
            "notebook_revision_id": rev_id,
            "notebook_digest": cur["payload_digest"],
            "library_receipt": lib_rec,
            "library_record_checks": lib_checks,
        }
        (RES / "PHASE-G-ORRAENIX-REGISTRATION-READBACK-V07.json").write_text(
            json.dumps(readback, indent=2) + "\n", encoding="utf-8"
        )
        print(json.dumps(readback, indent=2))
    finally:
        client.close()


if __name__ == "__main__":
    main()
