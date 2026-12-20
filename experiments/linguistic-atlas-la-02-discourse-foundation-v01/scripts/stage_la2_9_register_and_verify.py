import hashlib
import json
import os
import subprocess
import time
import urllib.request
from pathlib import Path

WS = Path(r"C:\code land\clean-rust\experiments\linguistic-atlas-la-02-discourse-foundation-v01")
EXT = Path(r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01")
ATLAS = Path(r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas")
KAMMI_EXE = Path(r"C:\Program Files\KammiV3\local-agent-v03\kammi.exe")
V3_URL = "http://127.0.0.1:4193/mcp"
LIB_URL = "http://127.0.0.1:4196/mcp/library/v1"
HEALTH_URL = "http://127.0.0.1:4196/health"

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
    ("README.md", "summary", "text/markdown", "LA-02 Discourse Atlas charter, disposition, and deliverable index"),
    ("LA02-EXECUTION-CONTRACT.md", "summary", "text/markdown", "LA-02 frozen resource budgets, source pinning, and execution contract"),
    ("SOURCE-FEASIBILITY-ATLAS.md", "summary", "text/markdown", "Stage LA2-1 source feasibility, licenses, and DWIE/PreCo/WikiCoref/GENTLE exclusions"),
    ("HISTORICAL-DISCOURSE-EXTENSION-REPORT.md", "summary", "text/markdown", "Stage LA2-2 GUM V12.2.0 and LitBank historical coref/bridging/copular/apposition alignment"),
    ("NATIVE-DOCUMENT-GEOMETRY-REPORT.md", "summary", "text/markdown", "LA-02 original paragraph vs explicitly reconstructed sentence-sequence geometry"),
    ("DISCOURSE-RELATIONSHIP-ABI.md", "summary", "text/markdown", "la02-discourse-relationship-v1 schema separating identity, apposition, copular, bridging, semantic, and containment"),
    ("DISCOURSE-COVERAGE-ATLAS.md", "summary", "text/markdown", "Section 15 complete discourse coverage metrics across DA-REG, DA-ACQ, DA-CAL, DA-SELECT, DA-FRESH"),
    ("NATURAL-WITNESS-DISTANCE-ATLAS.md", "summary", "text/markdown", "Identity link sentence/paragraph/token distances and earlier vs later witness availability"),
    ("IDENTITY-AND-STRUCTURAL-COVERAGE-REPORT.md", "summary", "text/markdown", "Complementary typing+identity vs full-article nesting/OOO coverage report"),
    ("DV-DISCOURSE-V1-CONSUMER-CONTRACT.md", "summary", "text/markdown", "dv-discourse-v1 consumer interface contract and operational zero-leak isolation rules"),
    ("NEGATIVE-DATA-LEDGER.md", "summary", "text/markdown", "LA-02 negative findings, 2,299 cross-Atlas Wikipedia exclusions, source limits, and disk cap enforcement"),
    ("SCIENTIST-HANDOFF.md", "summary", "text/markdown", "Complete Section 20 answers to all 14 LA-02 scientist handoff questions"),
    ("WM01A-READINESS.md", "summary", "text/markdown", "LA-02 -> WM-01A readiness handshake and consumer safeguards"),
    ("PARENT-EXPOSURE-RECONCILIATION.json", "receipt", "application/json", "Stage LA2-0 exact 17,584 strict + 1,024 K1 = 18,608 exposure reconciliation (0 unexposed GUM/LitBank)"),
    ("SOURCE-LICENSE-LEDGER.json", "receipt", "application/json", "Admitted and excluded source licensing and provenance ledger"),
    ("ANNOTATION-AUTHORITY-LEDGER.json", "receipt", "application/json", "H1/H2/D1 authority tiers and M_entity/type/identity/boundary/discourse mask policy"),
    ("FRESH-LONG-DOCUMENT-MANIFEST.json", "receipt", "application/json", "969 fresh unexposed roots across Re-DocRED and CRAFT v5.0.2 (150 in DA-FRESH)"),
    ("MENTION-ALIGNMENT-RECEIPT.json", "receipt", "application/json", "100% UTF-8 interval verification across all 229,553 occurrences (0 failures)"),
    ("RELATIONSHIP-ALIGNMENT-RECEIPT.json", "receipt", "application/json", "Typed relationship counts across DA-REG and fresh partitions"),
    ("SUPERVISION-MASK-CONTRACT.json", "receipt", "application/json", "Machine-readable M_entity/type/identity/boundary/discourse mask contract"),
    ("CROSS-ATLAS-EXPOSURE-FIREWALL.json", "receipt", "application/json", "175,791-doc Cross-Atlas firewall receipt (2,299 Wikipedia overlaps excluded; 0 residual overlap)"),
    ("DOCUMENT-ROOT-CLOSURE-RECEIPT.json", "receipt", "application/json", "Zero doc, root, and component overlap proof across all 4 fresh partitions"),
    ("DISCOURSE-PARTITION-MANIFEST.json", "receipt", "application/json", "Full quantitative coverage metrics per partition and sub-source"),
    ("CONSUMER-ALIGNMENT-RECEIPT.json", "receipt", "application/json", "dv-discourse-v1 Drive D stream SHA-256 verification receipt"),
    ("EVALUATOR-ISOLATION-RECEIPT.json", "receipt", "application/json", "Strict evaluator isolation and SHA-256 perturbation invariance proof"),
    ("RESOURCE-EXPENDITURE-LEDGER.json", "receipt", "application/json", "Drive D storage expenditure ledger (337.12 MiB <= 512.0 MiB ceiling; 0 C bulk)"),
    ("NEGATIVE-CONTROL-RECEIPT.json", "receipt", "application/json", "20/20 LA-02 negative controls (LA2-NC01..NC20) passing"),
    ("GATE-DISPOSITION.json", "receipt", "application/json", "LA2-G0..LA2-G13 gate disposition receipt"),
    ("LA02-ADMISSION-MANIFEST.json", "receipt", "application/json", "Master LA-02 Discourse Atlas admission manifest"),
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

reg_dir = WS / "registrations"
rb_dir = reg_dir / "readbacks"
rb_dir.mkdir(parents=True, exist_ok=True)

v03_manifest = {
    "campaign": "linguistic-atlas-la-02-discourse-foundation",
    "run_slug": "la-02-discourse-v01",
    "title": "Linguistic Atlas LA-02 · The Discourse Atlas (Historical GUM/LitBank Extension + Fresh Re-DocRED/CRAFT Discourse Population)",
    "summary": (
        "Constructed immutable LA-02 Discourse Atlas extension on Drive D (337.12 MiB <= 512 MiB ceiling, 0 bulk data on Drive C, "
        "0 Atlas-Q access, 0 official test splits, LA-01R immutability SHA-256 unchanged, 20/20 negative controls PASS). "
        "Terminal Disposition: LA02_DISCOURSE_FOUNDATION_COMPLETE__READY_FOR_SCIENTIFIC_REVIEW (Qualification: HOLD, authority: proposed). "
        "(LA2-0) Reconciled exact parent exposure 17,584 strict + 1,024 K1 = 18,608 (0 overlap; 0 unexposed GUM/LitBank remaining). "
        "(LA2-2) Aligned 227/227 GUM V12.2.0 TSV/CoNLL-U & 100/100 LitBank exact-SHA256 coref/bridging/copular/appos layers into DA-REG (326 docs, 167,649 edges). "
        "(LA2-3..LA2-7) Admitted 969 unexposed independent roots across 2 independent families after screening against all 175,791 Atlas docs "
        "(excluded 2,248 6-gram + 41 sentence + 10 GUM-title Wikipedia overlaps; audited 60/67 CRAFT boilerplate 6-grams with 0 doc/PMID/sentence match): "
        "DA-ACQ=491 (31 CRAFT + 460 Re-DocRED), DA-CAL=164 (10+154), DA-SELECT=164 (10+154), evaluator-only DA-FRESH=150 (16 full PMC CRAFT + 134 Wikipedia Re-DocRED). "
        "(LA2-8) DA-FRESH delivers 82.31% entity repetition (97.33% docs), 60.87% alias diversity, 213 contradictory same-surface distinct-identity cases, "
        "8,903 nested mentions, IDENTITY distances up to 10,951 tokens (p90=4,843), 77.37% earlier / 77.37% later witnesses, and SHA-256 perturbation-invariant dv-discourse-v1 views."
    ),
    "status": "succeeded",
    "config_sha256": {
        "la01r_admission_overlay": sha256_file(ATLAS / "overlays/la-01r-v01.1/LA-01R-ADMISSION-OVERLAY.json"),
        "parent_exposure_reconciliation": sha256_file(WS / "PARENT-EXPOSURE-RECONCILIATION.json"),
        "fresh_firewall": sha256_file(WS / "CROSS-ATLAS-EXPOSURE-FIREWALL.json"),
        "consumer_alignment": sha256_file(WS / "CONSUMER-ALIGNMENT-RECEIPT.json"),
    },
    "provenance": {"produced_by": {"label": "Antigravity", "basis": "manifest_declared"}, "retention": "metadata_only"},
    "review": {"kind": "ai_only", "reviewers": ["Antigravity"]},
    "tags": ["linguistic-atlas", "la-02", "discourse-atlas", "da-fresh", "da-reg", "re-docred", "craft", "dv-discourse-v1", "qualification-hold", "proposed"],
    "artifacts": manifest_entries,
}
m_path = reg_dir / "la-02-discourse-v01-a001.json"
m_path.write_text(json.dumps(v03_manifest, indent=2) + "\n", encoding="utf-8")
(WS / "LIBRARY-REGISTRATION-MANIFEST.json").write_text(json.dumps({
    "schema": "la02.library-registration-manifest/v1",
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
(rb_dir / "receipt-la02-a001.json").write_text(json.dumps(reg_resp, indent=2) + "\n", encoding="utf-8")
run_key = reg_resp.get("run_key") or reg_resp.get("run", {}).get("key")
print("RUN_KEY:", run_key)

# Link V3 lineage & record empirical pain signals
v3_headers = {"Authorization": f"Bearer {V3_TOKEN}", "Host": "127.0.0.1:4193", "Content-Type": "application/json"}
rid = 1
for kind, tgt in [
    ("derived_from", "research:run:linguistic-atlas-la-01r-admission:la-01r-admission-v01-1:a001"),
    ("derived_from", "research:run:linguistic-atlas-la-00-foundation:la-00-foundation-v01:a001"),
    ("relates_to", "research:run:discovery-virus-dv-00a-03b-admission-geometry:dv-00a-03b-r-v01:a001"),
]:
    rpc_call(V3_URL, v3_headers, "graph_link", {"source_key": run_key, "target_key": tgt, "kind": kind}, rid)
    rid += 1
    print(f"V3 LINK {kind} -> {tgt}: OK")

pains = [
    {
        "id": "la-02-zero-unexposed-gum-litbank-in-la01r",
        "title": "LA-02: Zero unexposed GUM or LitBank documents remain in LA-01R (18,608 = 17,584 strict + 1,024 K1)",
        "lesson": "Reconciliation of LA-01R confirmed all 226 strict-admitted GUM and all 100 LitBank docs were exposed in DV-00A.3b-L/R, restricting GUM and LitBank strictly to DA-REG regression diagnostics and requiring fresh external long-doc acquisition for WM-01.",
        "tags": ["linguistic-atlas", "la-02", "exposure-reconciliation", "da-reg"],
        "targets": [run_key],
    },
    {
        "id": "la-02-redocred-cross-atlas-6gram-pruning-and-partial-scope",
        "title": "LA-02: Cross-Atlas 6-gram screening pruned 2,299 Re-DocRED Wikipedia candidates; surviving 902 docs remain PARTIALLY_ANNOTATED",
        "lesson": "Screening 3,553 MIT-licensed Re-DocRED docs against 175,791 LA-01R docs caught 2,248 6-gram overlaps, 41 sentence containments, and 10 GUM Wikipedia titles. The remaining 902 clean docs provide K=4 PER/ORG/LOC + vertexSet coref + Wikidata relations, but carry PARTIALLY_ANNOTATED scope and reconstructed_sentence_sequence geometry.",
        "tags": ["linguistic-atlas", "la-02", "re-docred", "exposure-firewall", "partial-annotation"],
        "targets": [run_key],
    },
    {
        "id": "la-02-single-fresh-corpus-split-craft-ooo-vs-redocred-seq",
        "title": "LA-02: No single fresh corpus provides both exhaustive K=4 PER/ORG/LOC typing and 2,000+ token original paragraph geometry",
        "lesson": "CRAFT v5.0.2 (67 CC-BY-3.0 train+dev PMC articles) provides genuine 6,685-token original paragraph articles, APPOS, deep nesting, and IDENTITY links up to 10,951 tokens, but all human entity concepts are biomedical (ENTITY_OUT_OF_ONTOLOGY, type_sup=false). Re-DocRED provides K=4 PER/ORG/LOC + coref across 8-19 sentence leads. WM-01A must evaluate both roles alongside DA-REG.",
        "tags": ["linguistic-atlas", "la-02", "craft", "re-docred", "wm-01a"],
        "targets": [run_key],
    },
    {
        "id": "la-02-dwie-preco-wikicoref-excluded-from-primary",
        "title": "LA-02: DWIE, PreCo, and WikiCoref excluded or quarantined from primary named-entity admission",
        "lesson": "DWIE lacked redistributed Deutsche Welle text rights; PreCo was non-commercial form-gated and coref-only; WikiCoref CoNLL NER tags proved CoreNLP-predicted rather than human-curated. Only fully licensed human-curated layers (Re-DocRED MIT, CRAFT CC-BY-3.0, GUM, LitBank CC-BY-4.0) were admitted.",
        "tags": ["linguistic-atlas", "la-02", "source-feasibility", "licensing"],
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

# Live Kammi-Link readbacks
with urllib.request.urlopen(HEALTH_URL, timeout=10) as hr:
    health = json.loads(hr.read().decode("utf-8"))
print("HEALTH live_library:", health.get("live_library", {}))

lib_headers = {"Authorization": f"Bearer {LINK_TOKEN}", "Content-Type": "application/json"}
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

s_all = rpc_call(LIB_URL, lib_headers, "library_search", {"query": "LA-02 Discourse Atlas CRAFT Re-DocRED", "source": "all", "limit": 10}, rid)
rid += 1
s_v3 = rpc_call(LIB_URL, lib_headers, "library_search", {"query": "LA02_DISCOURSE_FOUNDATION_COMPLETE", "source": "v3", "limit": 10}, rid)
rid += 1
lin = rpc_call(LIB_URL, lib_headers, "library_trace_lineage", {"key": run_key, "max_depth": 2}, rid)
rid += 1
p_hits = rpc_call(LIB_URL, lib_headers, "library_find_pain_signals", {"query": "la-02", "limit": 10}, rid)
rid += 1
sample_aid = linked_map.get(art_keys[0])
read_art = rpc_call(LIB_URL, lib_headers, "library_read_artifact", {"artifact_id": sample_aid, "max_bytes": 1024}, rid) if sample_aid else None

rb_summary = {
    "contract": "la02.registration-readback/v1",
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
    "la2_g13_passed": (len(linked_map) == len(art_keys)) and verify.get("consistent", False) and bool(read_art and read_art.get("content")) and int(lin.get("count", 0)) >= 30,
    "all_readbacks_pass": (len(linked_map) == len(art_keys)) and verify.get("consistent", False) and bool(read_art and read_art.get("content")) and int(lin.get("count", 0)) >= 30,
}
(WS / "REGISTRATION-READBACK.json").write_text(json.dumps(rb_summary, indent=2) + "\n", encoding="utf-8")
(EXT / "receipts" / "REGISTRATION-READBACK.json").write_text(json.dumps(rb_summary, indent=2) + "\n", encoding="utf-8")
print("READBACK SUMMARY:", json.dumps(rb_summary, indent=2))
