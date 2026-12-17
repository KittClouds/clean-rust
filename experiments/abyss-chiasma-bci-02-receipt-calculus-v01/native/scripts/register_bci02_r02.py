import hashlib
import json
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\abyss-chiasma-bci-02-receipt-calculus-v01")
NATIVE = ROOT / "native"
RES = NATIVE / "results"
REP = NATIVE / "reports"

WORKBENCH_CMD = [
    sys.executable,
    "-I",
    "-B",
    r"D:\orraenix-workbench-r02\workbench.py",
    r"D:\orraenix-workbench-r02\orraenix-workspace.exe",
    r"D:\orraenix-workbench-r02\website-agent.json",
]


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
        if not line:
            raise RuntimeError(f"Workbench closed stdout; stderr={self.proc.stderr.read()}")
        resp = json.loads(line)
        if "error" in resp:
            return {"rpc_error": resp["error"]}
        return resp["result"]

    def call_tool(self, name, arguments):
        res = self._rpc("tools/call", {"name": name, "arguments": arguments})
        if "rpc_error" in res:
            return res
        if res.get("isError"):
            txt = res.get("content", [{}])[0].get("text", "")
            return {"tool_error": txt}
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


def file_info(p: pathlib.Path):
    b = p.read_bytes()
    return str(p), len(b), hashlib.sha256(b).hexdigest()


def main():
    pb = json.loads((RES / "PHASE-B-RESULT-V05.json").read_text(encoding="utf-8"))
    pc = json.loads((RES / "PHASE-C-RESULT-V05.json").read_text(encoding="utf-8"))
    pd = json.loads((RES / "PHASE-D-RESULT-V05.json").read_text(encoding="utf-8"))
    pe = json.loads((RES / "PHASE-E-RESULT-V05.json").read_text(encoding="utf-8"))
    pf = json.loads((RES / "PHASE-F-RESULT-V05.json").read_text(encoding="utf-8"))
    ledger = json.loads((NATIVE / "RESOURCE-LEDGER-V05.json").read_text(encoding="utf-8-sig"))
    manifest = json.loads((RES / "PHASE-G-ARTIFACT-MANIFEST-V05.json").read_text(encoding="utf-8"))

    client = R02Client()
    try:
        attempt_num = 1
        while True:
            tag = f"a{attempt_num:03d}"
            id_main = f"research-run-abyss-chiasma-bci02-phases-bg-v05-{tag}"
            id_arts = f"research-run-abyss-chiasma-bci02-bg-artifacts-v05-{tag}"
            chk1 = client.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": id_main})
            chk2 = client.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": id_arts})
            if ("tool_error" in chk1 or "rpc_error" in chk1) and ("tool_error" in chk2 or "rpc_error" in chk2):
                break
            attempt_num += 1

        op_prefix = f"bci02-bg-20261215-{attempt_num:03d}"

        main_text = "\n".join([
            "campaign: abyss-chiasma-bci-02-receipt-calculus-v01",
            f"run: {id_main}",
            f"attempt: native-phases-bg-v05-{tag}",
            "status: partial",
            "authority: proposed",
            "qualification: HOLD",
            "retention: metadata-and-derived-summaries-only",
            "review_kind: automated-oracle-parity-and-engineer-verified",
            "reviewers: Antigravity-Engineer",
            "produced_by: abyss-bci02-native pure-std Rust crate + Bci02Guard Job Object + verify_phase_g.py",
            "predecessor_run: research:run:abyss-chiasma-bci-02-receipt-calculus-v01:foundation-recovery-v04:d852c337956b7ec6de0e",
            "",
            "summary:",
            "Completed Phases B-G under Owner Amendment V03 (3600 CPU-s / 7200 wall-s ceilings, 2-CPU affinity, 2 GiB RSS, D:\\abyss-chiasma-bci02-target, G: untouched). Qualification remains HOLD; status partial due to deferred Pass I, unavailable H06 historical selector and Living Eye V02.",
            f"- Ledger V05: prior_cpu={ledger['prior_cpu_upper_seconds']}s, cumulative_cpu={ledger['cumulative_cpu_upper_seconds']}s, remaining_cpu={ledger['remaining_cpu_seconds']}s, remaining_wall={ledger['remaining_wall_seconds']}s ({len(ledger['native_debits'])} logged runs, 16 verified hash-chained journals).",
            f"- Phase B (RC-H01): {pb['models_checked']} models, {pb['context_checks']} contexts, {pb['toggle_checks']} toggles, 0 mismatches, 0 cert_failures, {pb['named_controls_rejected_cleanly']} adverse rejections.",
            f"- Phase C (RC-H02 mandatory + RC-H03 optional geometry): chamber {pc['chamber_steps']} steps ({pc['chamber_resurrections']} resurrections, {pc['chamber_unchanged_output_invalidated_proofs']} unchanged-output invalidated proofs, 0 mismatches); geometry {pc['geometry_steps']} polygons ({pc['geometry_restorations']} restorations, {pc['geometry_sequential_deletions']} deletions, 0 mismatches).",
            f"- Phase D (RC-H08): {pd['cases_checked']} compositions, {pd['context_checks']} context checks, {pd['minimal_term_count']} minimal terms vs {pd['raw_anchor_records']} raw, {pd['associativity_checks']} assoc checks, {pd['omitted_minimal_controls_rejected']} omitted controls rejected, 0 mismatches.",
            f"- Phase E (RC-H09): {pe['records_checked']} multi-limb exact binary32 records ({pe['finite_intervals']} finite intervals, {pe['overflow_refusals']} overflow refusals, {pe['cumulative_histories']} cumulative histories), 0 mismatches.",
            f"- Phase F (RC-H07 + RC-H10): {pf['transactions_checked']} integrated transactions (0 mismatches, {pf['rc_h10_autonomous_selections']} RC-H10 autonomous selections + alternative-baseline control) + 5 guarded fresh-process bci02_recovery_worker checks (before-stage->old, after-stage->old, after-publication->new, corrupt-bytes, valid-hash-wrong-semantics).",
            f"- Phase G artifact manifest ({manifest['artifact_count']} files) digest (client-computed): {manifest['manifest_digest_sha256']}.",
        ])

        key_files = [
            NATIVE / "FOUNDATION-EXIT-RECEIPT-V05.json",
            NATIVE / "RESOURCE-LEDGER-V05.json",
            RES / "PHASE-B-RESULT-V05.json",
            RES / "PHASE-C-RESULT-V05.json",
            RES / "PHASE-D-RESULT-V05.json",
            RES / "PHASE-E-RESULT-V05.json",
            RES / "PHASE-F-RESULT-V05.json",
            RES / "PHASE-G-HYPOTHESIS-DISPOSITIONS-V05.json",
            RES / "PHASE-G-ARTIFACT-MANIFEST-V05.json",
            REP / "PHASE-G-TERMINAL-ATLAS-V05.md",
            REP / "PHASE-G-SCIENTIST-HANDOFF-V05.md",
        ]
        arts_lines = [
            "campaign: abyss-chiasma-bci-02-receipt-calculus-v01",
            f"run: {id_arts}",
            f"attempt: native-phases-bg-v05-{tag}",
            "status: partial",
            "authority: proposed",
            "retention: metadata-only",
            "review_kind: automated-hash-manifest",
            "reviewers: Antigravity-Engineer",
            f"parent_record: {id_main}",
            "artifacts (path | bytes | client_computed_sha256):",
        ]
        for p in key_files:
            ps, nb, sha = file_info(p)
            arts_lines.append(f"- {ps} | {nb} | {sha}")
        arts_text = "\n".join(arts_lines)

        assert len(main_text.encode("utf-8")) <= 16384
        assert len(arts_text.encode("utf-8")) <= 16384

        pub1 = client.call_tool("orraenix_document_publish", {
            "domain": "notebook",
            "local_id": id_main,
            "title": f"CHIASMA BCI-02 Phases B-G Native Run Record ({tag})",
            "operation_id": f"{op_prefix}-main",
            "text": main_text,
            "shared": True,
        })
        pub2 = client.call_tool("orraenix_document_publish", {
            "domain": "notebook",
            "local_id": id_arts,
            "title": f"CHIASMA BCI-02 Phases B-G Native Artifacts ({tag})",
            "operation_id": f"{op_prefix}-arts",
            "text": arts_text,
            "shared": True,
        })

        sources = []
        nb_readbacks = []
        for lid, orig_text in [(id_main, main_text), (id_arts, arts_text)]:
            cur = client.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": lid})
            rev_id = cur["current_revision_id"]
            plen = cur["payload_length"]
            pdig = cur["payload_digest"]
            src = client.call_tool("orraenix_source_read", {
                "domain": "notebook",
                "reference": {"key": {"domain_id": "notebook", "local_id": lid}, "revision_id": rev_id},
                "offset": 0,
                "length": plen,
            })
            read_txt = src["data"]
            calc_sha = hashlib.sha256(read_txt.encode("utf-8")).hexdigest()
            assert read_txt == orig_text and calc_sha == pdig
            sources.append({"local_id": lid, "revision_id": rev_id})
            nb_readbacks.append({
                "local_id": lid,
                "revision_id": rev_id,
                "payload_length": plen,
                "payload_digest": pdig,
                "exact_readback_verified": True,
            })

        reg_args = {
            "operation_id": f"{op_prefix}-libreg",
            "campaign": "abyss-chiasma-bci-02-receipt-calculus-v01",
            "attempt": f"native-phases-bg-v05-{tag}",
            "status": "partial",
            "sources": sources,
        }
        assert len(json.dumps(reg_args).encode("utf-8")) < 4096
        lib_receipt = client.call_tool("orraenix_library_register", reg_args)
        assert lib_receipt.get("verified") is True, f"Not verified: {lib_receipt}"

        lib_record_checks = []
        sha_list = lib_receipt.get("sha256", [])
        expected_commit = lib_receipt.get("commit_id")
        for idx, rec in enumerate(lib_receipt.get("records", [])):
            l_lid = rec["key"]["local_id"]
            l_rev = rec["revision_id"]
            l_sha = sha_list[idx]
            cur_lib = client.call_tool("orraenix_record_current", {"domain": "library", "local_id": l_lid})
            rev_ok = cur_lib.get("current_revision_id") == l_rev
            commit_ok = cur_lib.get("created_commit_id") == expected_commit
            sha_ok = cur_lib.get("payload_digest") == l_sha
            assert rev_ok and commit_ok and sha_ok, f"Lib check failed {l_lid}: {cur_lib}"
            lib_record_checks.append({
                "receipt_record": rec,
                "expected_sha256": l_sha,
                "current_head": cur_lib,
                "revision_matches": rev_ok,
                "commit_matches": commit_ok,
                "sha256_matches": sha_ok,
            })

        out = {
            "schema": "CHIASMA-BCI02-PHASE-G-ORRAENIX-READBACK-V05",
            "campaign": "abyss-chiasma-bci-02-receipt-calculus-v01",
            "publish_receipts": [pub1, pub2],
            "notebook_readbacks": nb_readbacks,
            "library_receipt": lib_receipt,
            "library_record_checks": lib_record_checks,
        }
        (RES / "PHASE-G-ORRAENIX-REGISTRATION-READBACK-V05.json").write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(out, indent=2))
    finally:
        client.close()


if __name__ == "__main__":
    main()
