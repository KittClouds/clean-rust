"""Wren · Workbench R02 custody: publish the bench record and register the attempt.

Route per AGENTS.md: notebook document (shared) -> read back -> orraenix_library_register.
Nothing here promotes or verifies the work; authority stays `proposed`.
"""
import hashlib
import json
import os
import subprocess
import sys

WB = r"D:\orraenix-workbench-r02"
HERE = os.path.dirname(os.path.abspath(__file__))
EXP = os.path.abspath(os.path.join(HERE, "..", ".."))
CMD = [sys.executable, "-I", "-B", os.path.join(WB, "workbench.py"),
       os.path.join(WB, "orraenix-workspace.exe"),
       os.path.join(WB, "website-agent.json")]

LOCAL_ID = "looking-glass-c01-ch23-wren-bench-v01"
TITLE = "Looking Glass Ch.XXIII Part IV · Wren bench audit of the Part III blade"
PUBLISH_OP = "wren-ch23-bench-20261215-publish-v1"
REGISTER_OP = "wren-ch23-bench-20261215-register-v1"
CAMPAIGN = "lg-c01"
ATTEMPT = "a048"

ARTIFACTS = [
    ("bench/chapter23/pylara_blade_verbatim.py", "artifact under test"),
    ("bench/chapter23/wren_bench_ch23.py", "audits A1-A7"),
    ("bench/chapter23/wren_probe_diag.py", "exact-population + ordering diagnostic"),
    ("bench/chapter23/wren_probe_diag2.py", "convention visibility, n-sweep, magnitudes"),
    ("bench/chapter23/wren_repair_lens.py", "exact cover repair"),
    ("bench/chapter23/run_all.py", "single entry point"),
    ("bench/chapter23/wren_bench_ch23_results.json", "audit results"),
    ("bench/chapter23/wren_probe_diag_results.json", "diagnostic results"),
    ("bench/chapter23/wren_probe_diag2_results.json", "diagnostic results"),
    ("bench/chapter23/wren_repair_lens_results.json", "cover results"),
    ("bench/chapter23/wren_bench_ledger.json", "resource ledger"),
    ("reports/WREN-CH23-BENCH-REPORT.md", "bench report"),
    ("reports/WREN-CH23-PART-IV.md", "chapter narrative"),
]


def sha(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for c in iter(lambda: f.read(1 << 20), b""):
            h.update(c)
    return h.hexdigest()


def build_text():
    lines = [
        "WREN · Ch.XXIII Part IV · BENCH AUDIT OF THE PART III BLADE",
        "",
        f"campaign: {CAMPAIGN}",
        "run: ch23-wren-bench (engineering audit of Pylara's honed blade)",
        f"attempt: {ATTEMPT}",
        "status: completed",
        "authority: proposed",
        "retention: metadata_only",
        "review_kind: ai_only_single_reviewer (Wren, bench operator, no human adjudication)",
        "produced_by: Wren (Maeris's bench) via OpenCode session, 2026-12-15",
        "interpreter: CPython 3.13.15 / NumPy 2.5.3, OPENBLAS_NUM_THREADS=1",
        "",
        "SUMMARY",
        "The Part III blade was executed unedited on a bench. It runs. Two of its three",
        "tracks reach the reported verdict for the wrong reason and two do not reach it.",
        "Five findings, four repairs, five properties that stand. No claim here is a",
        "promotion: this is bench evidence, agent-reported, metadata only.",
        "",
        "FINDINGS",
        "F1 BLADE-1: on the directed 6-ring the selector certifies rank 1 with NLL 0.6931",
        "  (= ln 2, a coin) on 6/6 seeds, while the Weyl candidate set is exactly 1..6 and",
        "  sigma6/sigma7 = 50.1 at every n from 1000 to 32000. Cone-valid ranks are {1,2}",
        "  only; ranks 3..8 violate the cone (13,2,1,13,16,3 violations per 10000). The",
        "  audit is correct and the fallback fabricates a discovery. Exact-population",
        "  Hankels at rank 6 give NLL 0.32649 against a true entropy 0.32508 with zero",
        "  violations, so the operator family is sound and the estimate is not realisable.",
        "F2 BLADE-2: parallax2_doubling_discover has no seed parameter, so the lens family",
        "  is frozen at seed 2311. The 24-seed test therefore contains 1 distinct family.",
        "  Fresh families cover ages {2,3,15} in 13/24 draws against an analytic 0.522.",
        "  The deterministic algebraic lenses collapse to (1,2,3,4,5,6) in 10/10 shell-1",
        "  cases and 8/10 are rejected outright in shell 2.",
        "F3 BLADE-3: at equal bytes (4 KiB) the 64 B aligned bundle pi = 0.064 beats",
        "  individual 8 B records only from m >= 5 moments; crossover m* = 4.11. At m=3",
        "  records give 0.134. Overlapping bundles also break the Horvitz-Thompson",
        "  variance claim, which the earliest-moment attribution rule repairs.",
        "F4 BLADE-4: the simultaneous 2x2 residual is structurally blind to any lag.",
        "  Detects 0/3 couplings (independent, lag-1, parity). A cross-pattern rank test",
        "  detects 3/3 with 0 false merges; the parity coupling is exactly uncorrelated at",
        "  every single lag (T0 = 0.00010) and still determines B at 90 percent.",
        "F5 CONVENTION: the code returns w0=b_row, sigma=c_col while its docstring says",
        "  w0=c, sigma=b. Measured cost 2e-5 nats; |cos(c,b)| = 1.00000 on reversible and",
        "  0.99999 on non-reversible worlds. Invisible because every world in this",
        "  campaign is stationary.",
        "",
        "REPAIRS",
        "R1 verdict is a triple: rank_support, operator_status, executable. A supported",
        "   but cone-invalid rank yields NO_EXECUTABLE_MODEL_ON_SURFACE, never rank 1.",
        "R2 enumerate exactly while enumeration is cheap: the complete cover over ages",
        "   1..16 costs 43 tables and 0.328 CPU-s (H=12: 15 tables, 0.016 s), is",
        "   deterministic and contains {2,3,15}; above H=24 report measured coverage.",
        "R3 one witness, one bundle: attribute a witness to the bundle holding its",
        "   earliest moment, so pi_witness = pi_bundle exactly; spans beyond the window",
        "   emit WITNESS_SPAN_EXCEEDS_BUNDLE_WINDOW.",
        "R4 merge scopes on cross-pattern rank with a split-half Weyl floor and a k sweep,",
        "   not on a simultaneous residual.",
        "",
        "WHAT STANDS (not a courtesy)",
        "The Weyl split-half floor; the streaming 1 KiB table evaluation; the pre-update",
        "cone audit (it caught a real -0.539); RANK_BOUNDED_TO_SURFACE; and",
        "NO_STRUCTURE_FOUND_WITHIN_SCOPE on both IID and age-29 controls.",
        "",
        "METERS (client-computed)",
        "195.0937 CPU s = 0.05419269 core-hours. Peak traced 0.0053 GiB. No escalation.",
        "Amended Commission 11 ceiling 0.550 -> 0.615 core-hours (+0.065); reserve after",
        "the amendment 1.099197 h, above the 1.079353 h protected floor.",
        "Frozen baseline re-verified by this session: 17/17 hashes unchanged.",
        "scientific_qualification: HOLD",
        "",
        "RELATED RUNS",
        "looking-glass-c01-ch23-pylara-honed-workshop-c11-v01 (Part III, artifact source)",
        "looking-glass-c01-ch23-luz-reverse-clock-v01 (Part II, controls under test)",
        "lg-c01 a039..a047 (Commission 10 closeout)",
        "",
        "ARTIFACTS (path, bytes, sha256 client-computed)",
    ]
    for rel, note in ARTIFACTS:
        p = os.path.join(EXP, rel.replace("/", os.sep))
        lines.append(f"{rel} | {os.path.getsize(p)} | {sha(p)} | {note}")
    return "\n".join(lines)


class Rpc:
    def __init__(self):
        self.p = subprocess.Popen(CMD, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.PIPE, text=True, encoding="utf-8",
                                  bufsize=1)
        self.n = 0

    def call(self, method, params=None):
        self.n += 1
        msg = {"jsonrpc": "2.0", "method": method, "id": self.n}
        if params is not None:
            msg["params"] = params
        self.p.stdin.write(json.dumps(msg) + "\n")
        self.p.stdin.flush()
        line = self.p.stdout.readline()
        if not line:
            raise RuntimeError("no response to " + method)
        return json.loads(line)

    def notify(self, method, params=None):
        msg = {"jsonrpc": "2.0", "method": method}
        if params is not None:
            msg["params"] = params
        self.p.stdin.write(json.dumps(msg) + "\n")
        self.p.stdin.flush()

    def tool(self, name, args):
        r = self.call("tools/call", {"name": name, "arguments": args})
        if "error" in r:
            return {"_rpc_error": r["error"]}
        res = r.get("result", {})
        if isinstance(res, dict) and "content" in res:
            out = []
            for c in res["content"]:
                try:
                    out.append(json.loads(c.get("text", "{}")))
                except Exception:
                    out.append({"raw": c.get("text")})
            return out[0] if len(out) == 1 else out
        return res


def main():
    text = build_text()
    print("record text bytes:", len(text.encode("utf-8")))
    r = Rpc()
    r.call("initialize", {"protocolVersion": "2024-11-05", "capabilities": {},
                          "clientInfo": {"name": "wren-bench", "version": "1"}})
    r.notify("notifications/initialized", {})

    cur = r.tool("orraenix_record_current", {"domain": "notebook", "local_id": LOCAL_ID})
    print("1 record_current:", json.dumps(cur)[:400])

    pub = r.tool("orraenix_document_publish", {
        "domain": "notebook", "local_id": LOCAL_ID, "title": TITLE,
        "operation_id": PUBLISH_OP, "text": text, "shared": True,
    })
    print("2 publish:", json.dumps(pub)[:600])

    cur = r.tool("orraenix_record_current", {"domain": "notebook", "local_id": LOCAL_ID})
    print("3 record_current:", json.dumps(cur)[:800])
    with open(os.path.join(HERE, "workbench_publish_receipt.json"), "w",
              encoding="utf-8") as f:
        json.dump({"record_current": cur, "publish": pub,
                   "text_bytes": len(text.encode("utf-8")),
                   "text_sha256": hashlib.sha256(text.encode("utf-8")).hexdigest()},
                  f, indent=2)
    r.p.terminate()


if __name__ == "__main__":
    main()
