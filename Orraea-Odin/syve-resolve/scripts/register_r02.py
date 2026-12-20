"""Register syve-resolve a022 in ORRAENIX Workbench R02 (Notebook record, then Library registration).

    python -I -B scripts/register_r02.py <head-commit>

Agent identity only (website-agent.json, writes the Notebook domain). Metadata only: identifiers, paths, sizes,
SHA-256 (client-computed), status and provenance. An existing record is never overwritten. The result is written
to D:/genesis-odin-syve-resolve-a022/registration-a022.json.
"""
import datetime
import hashlib
import json
import pathlib
import subprocess
import sys

ROOT = "D:/orraenix-workbench-r02"
COMMAND = [sys.executable, "-I", "-B", f"{ROOT}/workbench.py", f"{ROOT}/orraenix-workspace.exe", f"{ROOT}/website-agent.json"]
PKG = pathlib.Path(__file__).resolve().parents[1]
OUT = pathlib.Path("D:/genesis-odin-syve-resolve-a022")
CAMPAIGN = "ginger-kitsune-odin-lab-v01"
ATTEMPT = "syve-resolve-a022"
LOCAL_ID = f"research-run-{CAMPAIGN}-{ATTEMPT}"


def run(name, arguments):
    messages = [{"jsonrpc": "2.0", "id": 0, "method": "initialize", "params": {"protocolVersion": "2025-11-25"}},
                {"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": name, "arguments": arguments}}]
    ran = subprocess.run(COMMAND, input="".join(json.dumps(m) + "\n" for m in messages),
                         capture_output=True, encoding="utf-8", timeout=300)
    for line in ran.stdout.splitlines():
        if line.strip().startswith("{"):
            reply = json.loads(line)
            if reply.get("id") == 1:
                return reply
    raise SystemExit(f"no reply from the adapter for {name}")


def failed(reply):
    return "error" in reply or reply.get("result", {}).get("isError", False)


def payload(reply):
    if failed(reply):
        raise SystemExit(f"adapter error: {reply}")
    return json.loads(reply["result"]["content"][0]["text"])


def art(label, path):
    data = pathlib.Path(path).read_bytes()
    try:
        rel = pathlib.Path(path).resolve().relative_to(PKG.parents[1]).as_posix()
    except ValueError:
        rel = pathlib.Path(path).as_posix()
    return f"- {label}: {rel} | {len(data)} | {hashlib.sha256(data).hexdigest()}"


def main(commit):
    r = json.loads((PKG / "SYVE-RESOLVE-RECEIPT.json").read_text())
    d = r["dispositions"]
    k4 = r["gates"]["K4"]["summary"]
    now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    files = [("receipt", PKG / "SYVE-RESOLVE-RECEIPT.json"), ("receipt sha256", PKG / "SYVE-RESOLVE-RECEIPT.json.sha256"),
             ("preregistration", PKG / "results/R4-K3-PREREGISTRATION-V01.json"),
             ("source manifest", PKG / "results/SYVE-RESOLVE-SOURCE-MANIFEST-V01.json")]
    files += [(f"K3 {p.stem[3:]}", p) for p in sorted((PKG / "results").glob("K3-*.json"))]
    files += [("K4 scale", PKG / "results/K4-scale.json")]
    files += [(f"source {p.name}", p) for p in sorted((PKG / "src").glob("*.odin"))]
    files += [(f"bench {p.name}", p) for p in sorted((PKG / "bench").glob("*.odin"))]
    files += [(f"script {p.name}", p) for p in sorted((PKG / "scripts").glob("*")) if p.suffix in (".py", ".ps1")]
    files += [("bench binary (off-repo)", OUT / "bin/main.exe"), ("ring4 test binary (off-repo)", OUT / "bin/ring4-test.exe"),
              ("bake-off env (off-repo)", OUT / "bakeoff-env.json")]
    files += [(f"log {p.name} (off-repo)", p) for p in sorted((OUT / "logs").glob("*.log"))]
    files += [(f"aborted invocation log {p.name} (off-repo)", p) for p in sorted(OUT.glob("bakeoff-run*-aborted-*.log"))]
    k4line = "; ".join(f"{n}: build {e['build_ms']} ms, peak WS {e['peak_working_set_bytes']} B, warm allocs {e['sufficient_fastpath_warm_allocs']['allocs']}"
                       for n, e in k4.items())
    text = "\n".join([
        f"[record=research_run | campaign={CAMPAIGN} | run=syve-resolve | attempt=a022 | status=partial (every gate executed; K4 <2% fast-path overhead target missed; all four arm dispositions HOLD) | "
        "authority=proposed | retention=metadata_only | review=ai_only, no reviewers | produced_by=claude_code (self-declared), operator Frizz]",
        "",
        f"Registered {now}. Repository HEAD {commit}; the syve-resolve files are uncommitted. Root: C:/code land/clean-rust. "
        "Ring 4 (package syve_resolve, Orraea-Odin/syve-resolve) under OWNER:GO: one a022 build, five isolated arms (R4-0, R4-D, R4-R, R4-A, R4-Full). "
        "Lower rings syve (Ring 1), syve-weave (Ring 2), syve-span (Ring 3, HOLD) and pharos-substrate imported read-only; pinned receipt hashes unchanged before and after; 0 lower-ring edits.",
        "",
        f"Dispositions (frozen preregistration R4-K3-PREREGISTRATION-V01, sha256 {r['preregistration']['sha256']}): "
        + ", ".join(f"{k} {v['disposition']}" for k, v in d.items()) + ". No RING-4-FREEZE written; Ring 2 a020 stays incumbent.",
        "",
        "Summary: K1/K2 pass (12/12 Ring 4 tests, 0 leaks, 0 warm allocations on SUFFICIENT fast path and R4-A, F1/F2/F3 faults caught, gold-leakage mutation 144/144 bit-exact). "
        f"R4-D A2-Lex AUROC {d['R4-D']['a2_lex_auroc_ord'][0]:.4f} [{d['R4-D']['a2_lex_auroc_ord'][1]:.4f}, {d['R4-D']['a2_lex_auroc_ord'][2]:.4f}] (bar 0.80); answerable routed INSUFFICIENT {d['R4-D']['answerable_routed_insufficient'][0]}/{d['R4-D']['answerable_routed_insufficient'][1]}. "
        f"R4-R nDCG@10 vs R4-0 S01 {d['R4-R']['ndcg10_vs_R4_0']['S01'][0]:+.4f} [{d['R4-R']['ndcg10_vs_R4_0']['S01'][1]:+.4f}, {d['R4-R']['ndcg10_vs_R4_0']['S01'][2]:+.4f}]. "
        f"R4-Full SUFFICIENT regressions {d['R4-Full']['sufficient_regressions'][0]}/{d['R4-Full']['sufficient_regressions'][1]}, tie trigger {d['R4-Full']['tie_trigger_fired']}/32, 3B resolved {d['R4-Full']['tie_3b_resolved']}/32. "
        f"K4 (5 rotated reps): {k4line}.",
        "",
        "Did not work:",
        *[f"- {x}" for x in r["did_not_work"]],
        "",
        "Failed attempts within a022 (kept, logs listed below): three bake-off invocations aborted. Invocations 0 and 1 stopped before any test ran "
        "(Windows PowerShell 5.1 turned odin stderr into a terminating error; then cmd nested-quote mangling). Invocation 2 completed Ring 1-4 tests (6/2/8/12 pass), K3 and K4, "
        "then failed hashing ring4-test.exe (odin test deletes it; fixed with -keep-executable); its K3 raw output was bit-identical to the development run. Invocation 3 is the official run. "
        "During development, Ring-3 tests crashed under -o:speed from stack overflow (by-value corpus); fixed by heap allocation before any K3 scoring.",
        "",
        "Checks: K3 raw bench output (9 datasets) bit-identical between the development run, invocation 2 and the official run; K4 rows differ by timing only. "
        "The receipt's bm25_references_in_src=1 is the boundary comment in src/types.odin ('zero BM25'); no BM25 code. "
        "git status -- rust rust-native empty. scripts/register_r02.py was edited after the source manifest was taken; its current hash is listed below.",
        "",
        "Artifacts (label: path | bytes | sha256, client-computed, raw bytes):",
        *[art(l, p) for l, p in files],
        "",
        "Related: Ring 3 a021 research:run:ginger-kitsune-odin-lab-v01:syve-span-a021:f057c1bee7d3300783d9 (HOLD).",
    ])
    size = len(text.encode("utf-8"))
    assert size <= 16384, f"record too large: {size}"
    ref = {"domain": "notebook", "local_id": LOCAL_ID}
    if not failed(run("orraenix_record_current", ref)):
        raise SystemExit(f"{LOCAL_ID} already exists; not overwriting")
    payload(run("orraenix_document_publish", {**ref, "title": "Ginger Kitsune syve-resolve a022 (Ring 4) run record, proposed/HOLD",
                                              "operation_id": "claude-code-syve-resolve-a022-publish", "text": text, "shared": True}))
    cur = payload(run("orraenix_record_current", ref))
    back = payload(run("orraenix_source_read", {"domain": "notebook", "reference": {"key": cur["key"], "revision_id": cur["current_revision_id"]},
                                                "length": cur["payload_length"]}))["data"]
    ok = text in back and hashlib.sha256(back.encode("utf-8")).hexdigest() == cur["payload_digest"]
    if not ok:
        raise SystemExit("notebook readback mismatch")
    receipt = payload(run("orraenix_library_register", {"operation_id": "syve-resolve-a022-lib", "campaign": CAMPAIGN, "attempt": ATTEMPT,
                                                        "status": r["status"], "sources": [{"local_id": LOCAL_ID, "revision_id": cur["current_revision_id"]}]}))
    entry = {"local_id": LOCAL_ID, "revision_id": cur["current_revision_id"], "payload_digest": cur["payload_digest"],
             "payload_length": cur["payload_length"], "record_bytes": size, "verified": receipt.get("verified"), "queued": bool(receipt.get("queued"))}
    if receipt.get("verified"):
        checks = []
        for record, digest in zip(receipt["records"], receipt["sha256"]):
            lib = payload(run("orraenix_record_current", {"domain": record["key"]["domain_id"], "local_id": record["key"]["local_id"]}))
            checks.append(lib.get("current_revision_id") == record["revision_id"] and lib.get("created_commit_id") == receipt["commit_id"]
                          and lib.get("payload_digest") == digest)
        entry |= {"run_key": receipt["reference"]["key"]["local_id"], "commit_id": receipt["commit_id"], "sha256": receipt["sha256"],
                  "records_checked": all(checks) and len(checks) > 0}
    else:
        entry["receipt"] = receipt
    (OUT / "registration-a022.json").write_text(json.dumps(entry, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(entry, indent=2))


if __name__ == "__main__":
    main(sys.argv[1])
