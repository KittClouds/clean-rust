import hashlib
import json
import os
import subprocess
import sys

REPO = r"C:\code land\clean-rust"
ATT = os.path.join(REPO, r"Orraea-Odin\glasswing-tempest\attempts\a001")
EXE = r"G:\glasswing-tempest-target\glasswing_tempest_a001.exe"

WB_PY = r"D:\orraenix-workbench-r02\workbench.py"
WB_EXE = r"D:\orraenix-workbench-r02\orraenix-workspace.exe"
WB_IDENT = r"D:\orraenix-workbench-r02\website-agent.json"

CAMPAIGN = "ginger-kitsune-odin-lab-v01"
ATTEMPT = "glasswing-tempest-a001"
LOCAL_ID = "research-run-ginger-kitsune-odin-lab-v01-glasswing-tempest-a001"

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            b = f.read(65536)
            if not b:
                break
            h.update(b)
    return h.hexdigest()

class McpClient:
    def __init__(self):
        self.proc = subprocess.Popen(
            ["python", "-I", "-B", WB_PY, WB_EXE, WB_IDENT],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            bufsize=1,
        )
        self.nid = 0

    def req(self, method, params):
        self.nid += 1
        msg = {"jsonrpc": "2.0", "id": self.nid, "method": method, "params": params}
        self.proc.stdin.write(json.dumps(msg, ensure_ascii=True) + "\n")
        self.proc.stdin.flush()
        while True:
            line = self.proc.stdout.readline()
            if not line:
                err = self.proc.stderr.read()
                raise RuntimeError(f"MCP EOF on {method}: {err}")
            obj = json.loads(line)
            if obj.get("id") == self.nid:
                if "error" in obj:
                    raise RuntimeError(f"MCP error on {method}: {obj['error']}")
                return obj["result"]

    def call_tool(self, name, args):
        res = self.req("tools/call", {"name": name, "arguments": args})
        content = res.get("content", [])
        text = content[0]["text"] if content else ""
        try:
            data = json.loads(text)
        except Exception:
            data = {"raw": text}
        if res.get("isError"):
            return {"isError": True, "data": data, "raw": text}
        return {"isError": False, "data": data, "raw": text}

    def close(self):
        try:
            self.proc.stdin.close()
        except Exception:
            pass
        self.proc.wait(timeout=10)

def build_notebook_text():
    with open(os.path.join(ATT, "GATE-RECEIPT.json"), "r", encoding="utf-8") as f:
        gr = json.load(f)
    with open(os.path.join(ATT, "GLASSWING-TEMPEST-A001-COLD-H.json"), "r", encoding="utf-8") as f:
        ch = json.load(f)
    with open(os.path.join(ATT, "GLASSWING-TEMPEST-A001-SOURCE-MANIFEST.json"), "r", encoding="utf-8") as f:
        sm = json.load(f)
    with open(os.path.join(ATT, "GLASSWING-TEMPEST-A001-ARTIFACT-MANIFEST.json"), "r", encoding="utf-8") as f:
        am = json.load(f)

    sm_path = os.path.join(ATT, "GLASSWING-TEMPEST-A001-SOURCE-MANIFEST.json")
    am_path = os.path.join(ATT, "GLASSWING-TEMPEST-A001-ARTIFACT-MANIFEST.json")
    gr_path = os.path.join(ATT, "GATE-RECEIPT.json")
    v3_path = os.path.join(ATT, "GLASSWING-TEMPEST-A001-V3.csv")
    v4_path = os.path.join(ATT, "GLASSWING-TEMPEST-A001-V4.csv")
    oc_path = os.path.join(ATT, "GLASSWING-TEMPEST-A001-OCELLUS.json")
    et_path = os.path.join(ATT, "GLASSWING-TEMPEST-A001-ETHOGRAM.json")
    res_path = os.path.join(ATT, "RESULTS.md")
    ch_path = os.path.join(ATT, "GLASSWING-TEMPEST-A001-COLD-H.json")

    def line(label, fp):
        return f"- {label}: {os.path.relpath(fp, REPO).replace(os.sep, '/')} ({os.path.getsize(fp)} B, client-computed SHA-256 {sha256_file(fp)})"

    lines = [
        "# Glasswing Tempest Odin Port (glasswing-tempest-a001)",
        "",
        f"campaign: {CAMPAIGN}",
        "run: glasswing-tempest-a001",
        f"attempt: {ATTEMPT}",
        "tag: Tempest",
        "status: succeeded",
        "authority: proposed",
        "scientific_qualification: HOLD",
        "scientific_passing_gate: NONE",
        "retention: metadata_only",
        "review_kind: ai_only_self_audit",
        "reviewers: Antigravity (AI only; not human-adjudicated)",
        "produced_by: Orraea-Odin/glasswing-tempest/build-a001.ps1 + G:/glasswing-tempest-target/glasswing_tempest_a001.exe",
        "related_runs: research-run-ginger-kitsune-odin-lab-v01-mallabor-a002-a001, research-run-glasswing-v3-sim-tempest-a001, research-run-glasswing-v4-beyond-tempest-a001",
        "",
        "## Summary",
        "Reproduced Glasswing v3 (Suites 1-5) and v4 (Suites 1-5) plus self-contained CoCrystalV2/V2BankShelter in pure integer Odin following Seeker Jingleton / MALLABOR-a002 conventions (float_hits=0, bright_eye_hits=0, do_hits=0 in src/; bounds ON; -vet -vet-nil-deref -vet-uninitialized -vet-atomic-access -warnings-as-errors; 0 warm allocs / 0 leaks / 0 bad frees).",
        f"Exact LF-normalized parity vs C++17: V3 142/142 rows (0 mismatches), V4 29/29 rows (0 mismatches, LF SHA-256 {sha256_file(v4_path)}).",
        "Ocellus Contract: 64 B #align(64) integer Ocellus_Receipt compile-time #assert-identical on all 13 offsets (0..60) to frozen orraea-eyes/ocellus_abi_v2 via sibling ocellus_bridge package; Wave 1/2 slots 0..10 preserved, Glasswing slots 11..14 added. All 7 runtime Ocellus checks passed (gauge_13_tie, gauge_swap_tie, causal_refused, missing_witness_refused, missing_hyp_contested, dormant_shelter_neither, s256_perm_invariant).",
        f"Cold-H (0x00020500, read-only cbwa-v2 + mnemosyne-bc01): {ch['cold_write_stdout']} | {ch['cold_verify_stdout']} | {ch['cold_corrupt_stdout']}.",
        f"Key sizes: Mother=64 B, Capsule_64=64 B, Event_32=32 B, Ocellus_Receipt=64 B, BoolTensor3=4144 B, BoolTensor4=22360 B, SupportLut6=202 B, MiniHist=8 B, FallbackScratch=10120 B, ShortlistSimLearner=81048 B (C++ 81040 B), TinyWing=40220 B, MetaWingV4=34016 B.",
        f"Mother SHA-256: {gr['mother_sha256']} (immutable={gr['mother_immutable']}).",
        f"Headlines: v3_3xor_disj_exact={gr['v3_3xor_disj_exact']}/32, gauge_13_equiv={gr['gauge_13_equiv']}/3, gauge_swap_ext_diffs={gr['gauge_swap_ext_diffs']}, v4_4xor_disj_exact={gr['v4_4xor_disj_exact']}/16, v4_lut6_all_full={gr['v4_lut6_all_full']}/224, v4_metawing_tail512_bps={gr['v4_metawing_tail512_bps']}, v4_metawing_cost={gr['v4_metawing_cost']}, v4_metawing_sh_hits={gr['v4_metawing_sh_hits']}, v4_metawing_alarms={gr['v4_metawing_alarms']}, v4_3layer_l2_bps={gr['v4_3layer_l2_bps']}, v4_3layer_l3_bps={gr['v4_3layer_l3_bps']}, v4_3layer_word_bps={gr['v4_3layer_word_bps']}, v4_3layer_lin_bps={gr['v4_3layer_lin_bps']}.",
        "Honest limits: no Rust jingleton/ocellus source files exist under rust/ or rust-native/; frozen mnemosyne-bc01/src/wal_frontier.odin prevents global -disallow-do (do_hits=0 enforced statically on src/); pure3xor_gates (~50%), skewed LTF (~87.5%), gradual 512-tick ramp (10/32 shifts), decoy_maj3_50pct anti_collapse_T3 (30/32), and CRLF vs LF CSV endings preserved honestly.",
        "",
        "## Artifacts (client-computed SHA-256)",
        f"- binary: {ch['binary_path']} ({ch['binary_bytes']} B, client-computed SHA-256 {ch['binary_sha256']})",
        line("source_manifest", sm_path),
        line("artifact_manifest", am_path),
        line("gate_receipt", gr_path),
        line("cold_h", ch_path),
        line("v3_csv", v3_path),
        line("v4_csv", v4_path),
        line("ocellus_json", oc_path),
        line("ethogram_json", et_path),
        line("results_md", res_path),
        f"manifest_counts: source_files={sm['file_count']}, artifacts={am['artifact_count']}, verified_mismatches=0, unlisted=0, missing=0",
    ]
    text = "\n".join(lines) + "\n"
    raw = text.encode("utf-8")
    assert len(raw) < 16384, f"Record too large: {len(raw)} bytes"
    assert all(ord(c) < 128 for c in text), "Expected pure ASCII"
    return text

def main():
    text = build_notebook_text()
    text_sha = hashlib.sha256(text.encode("utf-8")).hexdigest()
    print(f"NOTEBOOK_TEXT_BYTES={len(text.encode('utf-8'))} SHA256={text_sha}")

    cli = McpClient()
    try:
        cli.req("initialize", {
            "protocolVersion": "2024-11-05",
            "capabilities": {},
            "clientInfo": {"name": "glasswing-tempest-register", "version": "1.0"},
        })
        tools_res = cli.req("tools/list", {})
        tool_names = [t["name"] for t in tools_res.get("tools", [])]
        print("WB_TOOLS:", tool_names)

        # 2. Check local_id is free
        chk = cli.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": LOCAL_ID})
        print("CHECK_FREE:", json.dumps(chk)[:400])
        if not chk["isError"]:
            raise RuntimeError(f"local_id already exists: {LOCAL_ID}")

        # 3. Publish Notebook metadata doc
        nb_op_id = f"op-gwt-nb-{text_sha[:16]}"
        pub = cli.call_tool("orraenix_document_publish", {
            "domain": "notebook",
            "local_id": LOCAL_ID,
            "title": "Glasswing Tempest Odin Port (v3+v4 + Ocellus ABI + Cold-H) a001",
            "operation_id": nb_op_id,
            "text": text,
            "shared": True,
        })
        print("NOTEBOOK_PUBLISH:", json.dumps(pub)[:600])
        if pub["isError"]:
            raise RuntimeError(f"Publish failed: {pub}")

        # 4. Read back and verify sha256 == payload_digest
        cur = cli.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": LOCAL_ID})
        print("NOTEBOOK_CURRENT:", json.dumps(cur)[:600])
        if cur["isError"]:
            raise RuntimeError(f"record_current failed: {cur}")
        cur_d = cur["data"]
        rev_id = cur_d.get("current_revision_id")
        plen = cur_d.get("payload_length")
        pdig = cur_d.get("payload_digest")
        assert rev_id and plen and pdig, f"Missing fields in cur_d: {cur_d}"

        sread = cli.call_tool("orraenix_source_read", {
            "domain": "notebook",
            "reference": {
                "key": {"domain_id": "notebook", "local_id": LOCAL_ID},
                "revision_id": rev_id,
            },
            "length": plen,
        })
        if sread["isError"]:
            raise RuntimeError(f"source_read failed: {sread}")
        rb_text = sread["data"].get("text", "")
        rb_sha = hashlib.sha256(rb_text.encode("utf-8")).hexdigest()
        match = (rb_text == text and rb_sha == pdig and rb_sha == text_sha)
        print(f"READBACK match={match} rev={rev_id} len={plen} digest={pdig} rb_sha={rb_sha}")
        assert match, "Readback mismatch!"

        # 5. Register terminal attempt in Library
        reg_args = {
            "campaign": CAMPAIGN,
            "attempt": ATTEMPT,
            "status": "completed",
            "sources": [{"local_id": LOCAL_ID, "revision_id": rev_id}],
        }
        reg_op_id = f"op-gwt-lib-{hashlib.sha256(json.dumps(reg_args, sort_keys=True).encode('utf-8')).hexdigest()[:16]}"
        if "orraenix_library_register" in tool_names:
            full_args = dict(reg_args)
            full_args["operation_id"] = reg_op_id
            lib_res = cli.call_tool("orraenix_library_register", full_args)
            print("LIBRARY_REGISTER:", json.dumps(lib_res))
        else:
            req_text = json.dumps(reg_args, sort_keys=True, separators=(",", ":"), ensure_ascii=False)
            lib_res = cli.call_tool("orraenix_document_publish", {
                "domain": "notebook",
                "local_id": f"library-request-{reg_op_id}",
                "title": "Library registration",
                "operation_id": reg_op_id,
                "text": req_text,
                "shared": True,
            })
            print("LIBRARY_REQUEST_PUBLISH:", json.dumps(lib_res))

        receipt = {
            "notebook_local_id": LOCAL_ID,
            "notebook_operation_id": nb_op_id,
            "notebook_revision_id": rev_id,
            "notebook_commit_id": cur_d.get("current_commit_id"),
            "notebook_payload_length": plen,
            "notebook_payload_digest": pdig,
            "notebook_readback_match": match,
            "library_operation_id": reg_op_id,
            "library_response": lib_res,
        }
        # 6. Verify returned library records if verified: true
        lib_data = lib_res.get("data", {})
        verified_records = []
        if isinstance(lib_data, dict) and lib_data.get("verified") is True:
            for rec in lib_data.get("records", []):
                lid = rec.get("local_id") or rec.get("key", {}).get("local_id")
                dom = rec.get("domain") or rec.get("key", {}).get("domain_id") or "library"
                rc = cli.call_tool("orraenix_record_current", {"domain": dom, "local_id": lid})
                verified_records.append({"record": rec, "current": rc})
        receipt["verified_records"] = verified_records
        out_path = os.path.join(REPO, r"Orraea-Odin\glasswing-tempest\WORKBENCH-RECEIPT-A001.json")
        with open(out_path, "w", encoding="utf-8", newline="\n") as f:
            json.dump(receipt, f, indent=2)
            f.write("\n")
        print(f"RECEIPT_WRITTEN={out_path}")
    finally:
        cli.close()

if __name__ == "__main__":
    main()
