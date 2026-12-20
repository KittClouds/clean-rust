import hashlib
import json
import os
import subprocess
import time
import urllib.request
from pathlib import Path

WS = Path(r"C:\code land\clean-rust\experiments\discovery-virus-wm-01a-discourse-anatomy-v01")
KAMMI_EXE = Path(r"C:\Program Files\KammiV3\local-agent-v03\kammi.exe")
V3_URL = "http://127.0.0.1:4193/mcp"
LIB_URL = "http://127.0.0.1:4196/mcp/library/v1"
V3_TOKEN = (Path(os.environ["LOCALAPPDATA"]) / "KammiV3" / "worker.token").read_text(encoding="utf-8").strip()
LINK_TOKEN = (Path(os.environ["LOCALAPPDATA"]) / "KammiLinkV01" / "secrets" / "antigravity.token").read_text(encoding="utf-8").strip()


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for ch in iter(lambda: f.read(1 << 20), b""):
            h.update(ch)
    return h.hexdigest()


def rpc_call(url: str, headers: dict, tool_name: str, arguments: dict, req_id: int):
    payload = json.dumps({
        "jsonrpc": "2.0",
        "id": req_id,
        "method": "tools/call",
        "params": {"name": tool_name, "arguments": arguments},
    }).encode("utf-8")
    req = urllib.request.Request(url, data=payload, headers=headers, method="POST")
    with urllib.request.urlopen(req, timeout=25) as r:
        body = json.loads(r.read().decode("utf-8"))
    if "error" in body:
        raise RuntimeError(f"{tool_name} JSON-RPC error: {body['error']}")
    res = body["result"]
    if res.get("isError"):
        raise RuntimeError(f"{tool_name} tool error: {res}")
    text = "".join(c.get("text", "") for c in res.get("content", []) if c.get("type") == "text")
    try:
        return json.loads(text)
    except Exception:
        return {"raw": text}


ARTIFACTS = [
    ("README.md", "summary", "text/markdown", "WM-01A Foundation Rendezvous Hold overview"),
    ("contracts/WM01A-EXECUTION-CONTRACT.md", "summary", "text/markdown", "WM-01A frozen W0-W2 contract and fail-closed gates"),
    ("contracts/CROSS-BANK-CONSUMER-OVERLAY.json", "receipt", "application/json", "Immutable consumer role overlay freezing LA-02 partitions across LA-02 and Bank V2"),
    ("contracts/STATISTICAL-PRECOMMITMENT.json", "receipt", "application/json", "Precommitted W1-W2 outcomes, component bootstrap, and 2pp reference criterion"),
    ("manifests/SOURCE-FREEZE.json", "receipt", "application/json", "Frozen W0 preflight scripts SHA-256"),
    ("receipts/FOUNDATION-RENDEZVOUS-RECEIPT.json", "receipt", "application/json", "W0.1-W0.5 foundation gate disposition (FOUNDATION_RENDEZVOUS_HOLD)"),
    ("receipts/RECOGNITION-GENERATION-MANIFEST.json", "receipt", "application/json", "W0.4 blocker receipt proving DV VII and DV-EK-01 do not exist yet"),
    ("receipts/BANK-CONSUMER-BINDING.json", "receipt", "application/json", "W0.1 Bank V2 V01.1 physical hash binding (39/39 verified, 51,887,434 B)"),
    ("receipts/CROSS-BANK-ROOT-ROLE-RECONCILIATION.json", "receipt", "application/json", "W0.2 exact 969-doc cross-bank transition matrix (19 V2-FRESH & 14 LA02-FRESH conflicts)"),
    ("receipts/SEMANTIC-AUTHORITY-RECEIPT.json", "receipt", "application/json", "W0.3 CRAFT biomedical concept vs named-entity authority audit"),
    ("receipts/POPULATION-AND-EXPOSURE-MANIFEST.json", "receipt", "application/json", "W0.5 eligible W1-W2 populations (DA-SELECT 164, DA-REG 326, DA-FRESH 150 untouched)"),
    ("receipts/NEGATIVE-CONTROL-RECEIPT.json", "receipt", "application/json", "W0 negative controls (WA-NC01 blocker caught; 9/9 runnable PASS; 18 W1/W2 unrun)"),
    ("receipts/RESOURCE-EXPENDITURE-LEDGER.json", "receipt", "application/json", "W0 Drive D expenditure (<1 MiB / 256 MiB ceiling, 0 C bulk)"),
    ("receipts/GATE-DISPOSITION.json", "receipt", "application/json", "WA-G0..WA-G14 gate disposition (WA-G1 FAIL_BLOCKER; W1/W2 NOT_RUN)"),
    ("receipts/HYPOTHESIS-DISPOSITION.json", "receipt", "application/json", "WA-H01..WA-H12 all honestly marked NOT_EXERCISED"),
    ("reports/NEGATIVE-DATA-LEDGER.md", "summary", "text/markdown", "W0 blocker, 33 cross-bank role conflicts, and CRAFT semantic separation ledger"),
    ("reports/SCIENTIST-HANDOFF.md", "summary", "text/markdown", "WM-01A W0 foundation handoff and explicit unblock options (DV VII/DV-EK-01 or waiver)"),
]

manifest_entries = []
inv_entries = []
for rel, aclass, mtype, label in ARTIFACTS:
    fp = WS / rel
    assert fp.exists(), f"Missing {fp}"
    sz = fp.stat().st_size
    assert sz <= 2 * 1024 * 1024, f"Too large: {rel}"
    manifest_entries.append({"path": f"../{rel}", "artifact_class": aclass, "media_type": mtype, "label": label})
    inv_entries.append({"rel_path": rel, "bytes": sz, "sha256": sha256_file(fp), "artifact_class": aclass, "media_type": mtype, "label": label, "index_eligible": True})

v03_manifest = {
    "campaign": "discovery-virus-wm-01a-discourse-anatomy",
    "run_slug": "wm-01a-w0-hold-v01",
    "title": "Discovery Virus · WM-01A · Phase I: W0 Foundation Rendezvous Hold (WA-G1 Blocked on Missing DV VII & DV-EK-01)",
    "summary": (
        "Executed authorized W0 Foundation Rendezvous checks cleanly and halted fail-closed before W1/W2 with terminal disposition FOUNDATION_RENDEZVOUS_HOLD "
        "(Qualification: HOLD, authority: proposed). (W0.1 WA-G2 PASS) Verified all 39/39 DV-BANKV2-00 physical files (51,887,434 B, 0 mismatches) and 5 V01.1 reconciliation artifacts "
        "plus LA-02 V01. (W0.2 WA-G3 PASS_WITH_OVERLAY) Audited all 969 shared Re-DocRED (902) + CRAFT (67) roots between LA-02 and Bank V2: 462 exact match, 474 non-fresh swap, "
        "19 CRAFT docs exposed in LA-02 non-fresh splits promoted to Bank V2 DA-FRESH (10 ACQ/4 CAL/5 SELECT), 14 LA-02 DA-FRESH docs (13 CRAFT + 1 Re-DocRED) exposed in Bank V2 non-fresh splits, "
        "plus 6 component-tainted docs; published immutable contracts/CROSS-BANK-CONSUMER-OVERLAY.json freezing LA-02 as conservative primary authority without mutating either bank. "
        "(W0.3 WA-G4 PASS) Audited CRAFT 67 articles (PR=20,168, SO=9,442, CHEBI=7,734, NCBITaxon=7,308, CL=6,043 + 60,228 identity spans), separating nominal biomedical concepts (CL/SO) "
        "from K=4 DV named entities. (W0.5 WA-G5 PASS) Froze DA-SELECT (164), DA-REG (326), statistical precommitment (2pp oracle F1 reference), and 0-byte DA-FRESH isolation. "
        "(W0.4 WA-G1 FAIL_BLOCKER) Exhaustive disk, Kammi V3, Library, and Scientist Notebook check verified that neither DV VII (composed GE6+RF3+RF1+BC1+U4) nor DV-EK-01 (flat-table exact kernel) "
        "exists yet; per Section 7 and note_46cf532e71594acf, no silent waiver was applied and W1-W2 / WA-H01..H12 remain NOT_EXERCISED pending DV VII/DV-EK-01 or explicit owner waiver."
    ),
    "status": "succeeded",
    "config_sha256": {
        "cross_bank_overlay": sha256_file(WS / "contracts/CROSS-BANK-CONSUMER-OVERLAY.json"),
        "bank_consumer_binding": sha256_file(WS / "receipts/BANK-CONSUMER-BINDING.json"),
        "recognition_generation": sha256_file(WS / "receipts/RECOGNITION-GENERATION-MANIFEST.json"),
        "statistical_precommitment": sha256_file(WS / "contracts/STATISTICAL-PRECOMMITMENT.json"),
    },
    "provenance": {"produced_by": {"label": "Antigravity", "basis": "manifest_declared"}, "retention": "metadata_only"},
    "review": {"kind": "ai_only", "reviewers": ["Antigravity"]},
    "tags": ["discovery-virus", "wm-01a", "foundation-rendezvous-hold", "wa-g1-blocker", "cross-bank-overlay", "w0-preflight", "qualification-hold", "proposed"],
    "artifacts": manifest_entries,
}

m_path = WS / "registrations" / "wm-01a-w0-hold-v01-a001.json"
m_path.write_text(json.dumps(v03_manifest, indent=2) + "\n", encoding="utf-8")
(WS / "registrations" / "LIBRARY-REGISTRATION-MANIFEST.json").write_text(json.dumps({
    "schema": "wm01a.library-registration-manifest/v1",
    "campaign": v03_manifest["campaign"],
    "run_slug": v03_manifest["run_slug"],
    "artifact_count": len(inv_entries),
    "artifacts": inv_entries,
}, indent=2) + "\n", encoding="utf-8")

proc = subprocess.run([str(KAMMI_EXE), "library", "register", "--manifest", str(m_path)], capture_output=True, text=True)
print("REGISTER EXIT:", proc.returncode)
if proc.returncode != 0:
    print("STDERR:", proc.stderr[:1500])
    raise SystemExit(proc.returncode)

reg_resp = json.loads(proc.stdout)
(WS / "registrations" / "receipt-wm01a-w0-a001.json").write_text(json.dumps(reg_resp, indent=2) + "\n", encoding="utf-8")
run_key = reg_resp.get("run_key") or reg_resp.get("run", {}).get("key")
print("RUN_KEY:", run_key)

v3_headers = {"Authorization": f"Bearer {V3_TOKEN}", "Host": "127.0.0.1:4193", "Content-Type": "application/json"}
lib_headers = {"Authorization": f"Bearer {LINK_TOKEN}", "Content-Type": "application/json"}
rid = 1

# Link all required lineages (only existing V3 nodes)
cand_links = [
    ("derived_from", "research:run:linguistic-atlas-la-02-discourse-foundation:la-02-discourse-v01:a001"),
    ("derived_from", "research:run:dv-bankv2-00:dv-bankv2-00-v01:a001"),
    ("derived_from", "research:run:dv-bankv2-00:dv-bankv2-00-v01-1:a001"),
    ("relates_to", "research:run:discovery-virus-dv-00a-03b-admission-geometry:dv-00a-03b-r-v01:a001"),
]
# Look up SBP-11..13 & FPI-00 run keys dynamically via library_search(v3)
for q in ["sbp-11-anatomy-of-plasticity-v01", "sbp-12-geometry-of-learning-v01", "sbp-13-memory-of-learning-v01", "fpi-00"]:
    s = rpc_call(LIB_URL, lib_headers, "library_search", {"query": q, "source": "v3", "limit": 3}, rid)
    rid += 1
    for rec in s.get("v3_research_records", []):
        if rec.get("kind") == "experiment" and rec.get("key", "").startswith("research:run:"):
            cand_links.append(("relates_to", rec["key"]))
            break

for kind, tgt in cand_links:
    rpc_call(V3_URL, v3_headers, "graph_link", {"source_key": run_key, "target_key": tgt, "kind": kind}, rid)
    rid += 1
    print(f"V3 LINK {kind} -> {tgt}: OK")

# Record empirical blockers/findings as pain signals
pains = [
    {
        "id": "wm-01a-blocked-missing-dv-vii-and-dv-ek-01",
        "title": "WM-01A W0 Blocker (WA-G1): DV VII composed generation and DV-EK-01 exact kernel do not exist yet",
        "lesson": "Verification of experiments/, Kammi V3, Library, and Scientist Notebook confirmed neither DV VII (GE6+RF3+RF1+BC1+U4 composition) nor DV-EK-01 (flat-table exact kernel) has been run. Per Section 7 fail-closed contract, W1-W2 stopped at FOUNDATION_RENDEZVOUS_HOLD pending DV VII/DV-EK-01 or explicit owner waiver.",
        "tags": ["discovery-virus", "wm-01a", "wa-g1", "dv-vii", "dv-ek-01", "blocker"],
        "targets": [run_key],
    },
    {
        "id": "wm-01a-cross-bank-fresh-exposure-conflicts-reconciled",
        "title": "WM-01A W0.2: 33 direct cross-bank role conflicts (19 V2-FRESH + 14 LA02-FRESH) + 6 component-tainted roots between LA-02 and Bank V2",
        "lesson": "Independent hashing across LA-02 and DV-BANKV2-00 placed 19 LA02-non-fresh CRAFT docs into Bank V2 DA-FRESH and 14 LA02 DA-FRESH docs (13 CRAFT + 1 Re-DocRED) into Bank V2 non-fresh splits. Never consume Bank V2 partitions without CROSS-BANK-CONSUMER-OVERLAY.json.",
        "tags": ["discovery-virus", "wm-01a", "cross-bank-closure", "la-02", "dv-bankv2-00"],
        "targets": [run_key],
    },
]
for p in pains:
    rpc_call(V3_URL, v3_headers, "graph_record_pain", p, rid)
    rid += 1
    print(f"PAIN {p['id']}: OK")

verify = rpc_call(V3_URL, v3_headers, "graph_verify_consistency", {}, rid)
rid += 1
ckpt = rpc_call(V3_URL, v3_headers, "graph_checkpoint", {}, rid)
rid += 1
print("VERIFY:", verify, "CKPT rev:", ckpt.get("stats", {}).get("revision"))

art_keys = [a["key"] for a in reg_resp["artifact_receipts"]]
linked_map = {}
for attempt in range(8):
    missing = []
    for k in art_keys:
        if k in linked_map:
            continue
        rec = rpc_call(LIB_URL, lib_headers, "library_get_record", {"key": k}, rid)
        rid += 1
        aid = rec.get("record", {}).get("linked_artifact_id")
        if aid:
            linked_map[k] = aid
        else:
            missing.append(k)
    print(f"Link poll {attempt+1}: {len(linked_map)}/{len(art_keys)} linked")
    if not missing:
        break
    time.sleep(5)

s_all = rpc_call(LIB_URL, lib_headers, "library_search", {"query": "WM-01A FOUNDATION_RENDEZVOUS_HOLD CROSS-BANK", "source": "all", "limit": 10}, rid)
rid += 1
s_v3 = rpc_call(LIB_URL, lib_headers, "library_search", {"query": "wm-01a-w0-hold-v01", "source": "v3", "limit": 10}, rid)
rid += 1
lin = rpc_call(LIB_URL, lib_headers, "library_trace_lineage", {"key": run_key, "max_depth": 2}, rid)
rid += 1
p_hits = rpc_call(LIB_URL, lib_headers, "library_find_pain_signals", {"query": "wm-01a", "limit": 10}, rid)
rid += 1
sample_aid = linked_map.get(art_keys[0])
read_art = rpc_call(LIB_URL, lib_headers, "library_read_artifact", {"artifact_id": sample_aid, "max_bytes": 1024}, rid) if sample_aid else None

rb = {
    "contract": "wm01a.registration-readback/v1",
    "run_key": run_key,
    "v3_consistent": verify.get("consistent", False),
    "v3_checkpoint_revision": ckpt.get("stats", {}).get("revision"),
    "registered_artifact_count": len(art_keys),
    "linked_artifact_count": len(linked_map),
    "all_artifacts_linked": len(linked_map) == len(art_keys),
    "sample_linked_artifact_id": sample_aid,
    "library_read_artifact_ok": bool(read_art and read_art.get("content")),
    "library_search_all_artifact_hits": int(s_all.get("artifact_count", len(s_all.get("artifact_hits", [])))),
    "library_search_v3_hits": int(s_v3.get("v3_research_count", len(s_v3.get("v3_research_records", [])))),
    "library_trace_lineage_hits": int(lin.get("count", len(lin.get("hits", [])))),
    "library_find_pain_signals_hits": int(p_hits.get("count", len(p_hits.get("pain_signals", [])))),
    "all_readbacks_pass": (len(linked_map) == len(art_keys)) and verify.get("consistent", False) and bool(read_art and read_art.get("content")) and int(lin.get("count", 0)) >= 20,
}
(WS / "registrations" / "REGISTRATION-READBACK.json").write_text(json.dumps(rb, indent=2) + "\n", encoding="utf-8")
print("READBACK SUMMARY:", json.dumps(rb, indent=2))
