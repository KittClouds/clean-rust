import hashlib
import json
import pathlib
import subprocess
import sys

BASE = pathlib.Path(r"C:\code land\clean-rust\experiments\abyss-living-eye-01-v01")
RESULTS = BASE / "results"
REPORTS = BASE / "reports"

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
    le00 = json.loads((RESULTS / "LE00-INHERITANCE-AND-ADMISSION-V01.json").read_text(encoding="utf-8"))
    le02 = json.loads((RESULTS / "LE02-MEMORY-OF-DISTINCTION-V01.json").read_text(encoding="utf-8"))
    le03 = json.loads((RESULTS / "LE03-CLOSED-EYE-STATE-V01.json").read_text(encoding="utf-8"))
    le04 = json.loads((RESULTS / "LE04-CREATIVE-EYE-V01.json").read_text(encoding="utf-8"))
    le05 = json.loads((RESULTS / "LE05-INHABITED-EYE-V01.json").read_text(encoding="utf-8"))
    manifest = json.loads((RESULTS / "LE06-ARTIFACT-SHA256-MANIFEST-V01.json").read_text(encoding="utf-8"))

    client = R02Client()
    try:
        # Check if a001 already has our identical published records (replay/continue same attempt) or pick next free
        attempt_num = 1
        already_published = False
        while True:
            tag = f"a{attempt_num:03d}"
            id_main = f"research-run-abyss-living-eye-01-v01-{tag}"
            id_arts = f"research-run-abyss-living-eye-01-artifacts-{tag}"
            chk1 = client.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": id_main})
            chk2 = client.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": id_arts})
            if ("tool_error" in chk1 or "rpc_error" in chk1) and ("tool_error" in chk2 or "rpc_error" in chk2):
                break
            if isinstance(chk1, dict) and isinstance(chk2, dict) and chk1.get("title", "").endswith(f"({tag})") and chk2.get("title", "").endswith(f"({tag})"):
                already_published = True
                break
            attempt_num += 1

        op_prefix = f"le01-20261214-{attempt_num:03d}"

        main_text = "\n".join([
            f"campaign: abyss-living-eye-01-v01",
            f"run: {id_main}",
            f"attempt: living-eye-01-{tag}",
            "status: partial",
            "authority: proposed",
            "qualification: HOLD",
            "retention: metadata-and-derived-summaries-only",
            "review_kind: automated-oracle-parity-and-engineer-verified",
            "reviewers: Antigravity-Engineer",
            "produced_by: abyss-living-eye-01 Rust crate + independent Python oracle",
            "related_records: abyss-living-eye-01-owner-go-draft-v01, abyss-living-eye-01-inheritance-receipt-v01, abyss-living-eye-mathematical-pass-i-v01, abyss-living-eye-mathematical-pass-ii-v01, abyss-living-eye-mathematical-pass-iii-v01, research-run-abyss-aperture-forge-01-v01-afe01-polish-a001",
            "",
            "summary:",
            f"Executed Camps LE00-LE06 for ABYSS The Living Eye Expedition I. Qualification remains HOLD; status partial because external abyss_living_eye_mathematical_inheritance_v01.zip ({le00['unavailable_external_bundles'][0]['expected_sha256']}) is UNAVAILABLE_ON_HOST and native TQ4 error bound remains open.",
            f"- LE02 Pass II numerical={le02['pass2_numerical_checks']} checks (0 mismatches; BrokenLatestEditOnly={le02['pass2_broken_control_violations']} violations); structural={le02['pass2_structural_checks']} checks (0 mismatches; {le02['pass2_structural_repairs_total']} repairs: {le02['pass2_structural_repairs_answer_changed']} answer changed, {le02['pass2_structural_repairs_answer_remained_true']} remained true).",
            f"- LE02 Pass III coupled={le02['pass3_coupled_tasks']} tasks ({le02['pass3_underfilled_tasks']} underfilled), 0 ordered mismatches; struct_acq Fresh={le02['pass3_fresh_struct_acq']} SF={le02['pass3_sf_struct_acq']} Coupled={le02['pass3_coupled_struct_acq']}; score_acq Fresh={le02['pass3_fresh_score_acq']} SF={le02['pass3_sf_score_acq']} Coupled={le02['pass3_coupled_score_acq']}; Coupled left {le02['pass3_coupled_unresolved_remaining']} structural unresolved and completed {le02['pass3_coupled_zero_acq_tasks']} zero-acq tasks.",
            f"- LE03 Closed Eye reload sequence={le03['reload_sequence_steps']} steps (0 mismatches; retain={le03['retain_transitions']}, repair={le03['repair_transitions']}, unknown={le03['unknown_transitions']}, refuse={le03['refuse_transitions']}); atomic failure, authority revocation, answer-only and dropped-excluded counterexamples passed.",
            f"- LE04 Creative Eye Bell(6)={le04['bell_6_partition_count']}, {le04['num_random_systems']} random 6-world 3-action systems across Opaque/Partial/FullSuccessor; non-transitive, depth-2 delayed, deterministic-transform refusal, depth-2 transparent macro, structural conflict bridge, and unrecoverable obstruction controls passed.",
            f"- LE05 Real Wild Body 865x768 cohort (552 edges, 12 W1 queries): {le05['steps_executed']} steps, 0 parity mismatches vs Shewchuk+BFS exact reference (and independent Python step-0 parity); state JSON={le05['serialized_state_bytes']} bytes; struct_acq Fresh={le05['total_fresh_struct_acq']} SF={le05['total_sf_struct_acq']} Coupled={le05['total_coupled_struct_acq']}; score_acq Fresh={le05['total_fresh_score_acq']} SF={le05['total_sf_score_acq']} Coupled={le05['total_coupled_score_acq']}.",
            f"- Crate artifact manifest ({manifest['artifact_count']} files) digest (client-computed): {manifest['manifest_digest_sha256']}.",
        ])

        artifact_files = [
            RESULTS / "LE00-INHERITANCE-AND-ADMISSION-V01.json",
            RESULTS / "LE01-OBSERVATION-CONTRACT-V01.json",
            RESULTS / "LE02-MEMORY-OF-DISTINCTION-V01.json",
            RESULTS / "LE03-CLOSED-EYE-STATE-V01.json",
            RESULTS / "LE04-CREATIVE-EYE-V01.json",
            RESULTS / "LE05-INHABITED-EYE-V01.json",
            RESULTS / "LE06-INDEPENDENT-PARITY-V01.json",
            RESULTS / "LE06-HYPOTHESIS-DISPOSITIONS-V01.json",
            RESULTS / "LE06-FAILURE-AND-REPAIR-LEDGER-V01.json",
            RESULTS / "LE06-ARTIFACT-SHA256-MANIFEST-V01.json",
            REPORTS / "LE06-TERMINAL-ATLAS-V01.md",
            REPORTS / "LE06-SCIENTIST-HANDOFF-V01.md",
        ]
        arts_lines = [
            "campaign: abyss-living-eye-01-v01",
            f"run: {id_arts}",
            f"attempt: living-eye-01-{tag}",
            "status: partial",
            "authority: proposed",
            "retention: metadata-only",
            "review_kind: automated-hash-manifest",
            "reviewers: Antigravity-Engineer",
            "produced_by: build_manifest.py",
            f"parent_record: {id_main}",
            "artifacts (path | bytes | client_computed_sha256):",
        ]
        for p in artifact_files:
            path_s, nbytes, sha = file_info(p)
            arts_lines.append(f"- {path_s} | {nbytes} | {sha}")
        arts_text = "\n".join(arts_lines)

        assert len(main_text.encode("utf-8")) <= 16384
        assert len(arts_text.encode("utf-8")) <= 16384

        # Publish both shared Notebook records (idempotent with operation_id if already published)
        pub1 = client.call_tool("orraenix_document_publish", {
            "domain": "notebook",
            "local_id": id_main,
            "title": f"ABYSS Living Eye I (LE00-LE06) Run Record ({tag})",
            "operation_id": f"{op_prefix}-main",
            "text": main_text,
            "shared": True,
        })
        pub2 = client.call_tool("orraenix_document_publish", {
            "domain": "notebook",
            "local_id": id_arts,
            "title": f"ABYSS Living Eye I (LE00-LE06) Artifact Hashes ({tag})",
            "operation_id": f"{op_prefix}-arts",
            "text": arts_text,
            "shared": True,
        })
        _ = already_published

        # Read back and verify both Notebook records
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
            if isinstance(src, dict) and "data" in src:
                read_txt = src["data"]
            elif isinstance(src, dict) and "raw_text" in src:
                read_txt = src["raw_text"]
            elif isinstance(src, dict) and "text" in src:
                read_txt = src["text"]
            elif isinstance(src, dict) and "content" in src:
                read_txt = src["content"]
            else:
                raise RuntimeError(f"Unexpected source_read response: {src}")
            calc_sha = hashlib.sha256(read_txt.encode("utf-8")).hexdigest()
            assert read_txt == orig_text, f"Notebook readback text mismatch for {lid}"
            assert calc_sha == pdig, f"Notebook readback digest mismatch for {lid}"
            sources.append({"local_id": lid, "revision_id": rev_id})
            nb_readbacks.append({
                "local_id": lid,
                "revision_id": rev_id,
                "payload_length": plen,
                "payload_digest": pdig,
                "exact_readback_verified": True,
            })

        # Register in Library via workbench adapter
        reg_args = {
            "operation_id": f"{op_prefix}-libreg",
            "campaign": "abyss-living-eye-01-v01",
            "attempt": f"living-eye-01-{tag}",
            "status": "partial",
            "sources": sources,
        }
        assert len(json.dumps(reg_args).encode("utf-8")) < 4096
        lib_receipt = client.call_tool("orraenix_library_register", reg_args)
        assert lib_receipt.get("verified") is True, f"Library registration not verified: {lib_receipt}"

        lib_record_checks = []
        sha_list = lib_receipt.get("sha256", [])
        expected_commit = lib_receipt.get("commit_id")
        for idx, rec in enumerate(lib_receipt.get("records", [])):
            l_lid = rec["key"]["local_id"]
            l_rev = rec["revision_id"]
            l_sha = sha_list[idx] if idx < len(sha_list) else None
            cur_lib = client.call_tool("orraenix_record_current", {"domain": "library", "local_id": l_lid})
            rev_ok = cur_lib.get("current_revision_id") == l_rev
            commit_ok = cur_lib.get("created_commit_id") == expected_commit
            sha_ok = cur_lib.get("payload_digest") == l_sha
            assert rev_ok and commit_ok and sha_ok, f"Library record verification failed for {l_lid}: {cur_lib}"
            lib_record_checks.append({
                "receipt_record": rec,
                "expected_sha256": l_sha,
                "current_head": cur_lib,
                "revision_matches": rev_ok,
                "commit_matches": commit_ok,
                "sha256_matches": sha_ok,
            })

        out = {
            "schema": "abyss.living_eye.le06.orraenix_readback.v1",
            "campaign": "abyss-living-eye-01-v01",
            "publish_receipts": [pub1, pub2],
            "notebook_readbacks": nb_readbacks,
            "library_receipt": lib_receipt,
            "library_record_checks": lib_record_checks,
        }
        out_path = RESULTS / "LE06-ORRAENIX-REGISTRATION-READBACK-V01.json"
        out_path.write_text(json.dumps(out, indent=2), encoding="utf-8")
        print(json.dumps(out, indent=2))
    finally:
        client.close()


if __name__ == "__main__":
    main()
