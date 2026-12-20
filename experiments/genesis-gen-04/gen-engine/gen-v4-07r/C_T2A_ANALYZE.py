"""V4-07R-T2a analysis (read-only over raw outputs).

Inputs:
  raw/T2A_BATTERY_RAW_V01.json          (T0, T1, T2a per query; from t2a_battery.rs)
  gate4-v02/results/GATE4_V02_RUN_R23_RAW.json   (registered historical R23 run; parity reference)
  gen-v4-07-step0/V4_07_RESIDUAL_LEDGER_V01.json (pair classes for GEN-ACQ-v02; MEASURED)
  neon-standalone/instrument qrels (S01), gate4-v02 FINAL_QRELS_R23 (R23)
  gen-engine-t2a/controls/T2A_CONTROLS_V01.json (synthetic control classes)

Outputs: T2A_ANALYSIS_V01.json (metrics and acceptance checks).
Labels: MEASURED (engine outputs or ledger), RECONSTRUCTED (offline token adjacency on doc text).
"""
import json
import re
from collections import Counter, defaultdict
from pathlib import Path
from statistics import mean

HERE = Path(__file__).resolve().parent
ENG = HERE.parent
ROOT = HERE.parents[3]
RAW = HERE / "raw" / "T2A_BATTERY_RAW_V01.json"
HIST = ENG / "gate4-v02" / "results" / "GATE4_V02_RUN_R23_RAW.json"
LEDGER = ENG / "gen-v4-07-step0" / "V4_07_RESIDUAL_LEDGER_V01.json"
R23_QRELS = ENG / "gate4-v02" / "judgments_v02" / "FINAL_QRELS_R23.json"
S01_QRELS = ROOT / "experiments" / "neon-standalone" / "instrument" / "s01_exhaustive_qrels_frozen.json"
CONTROLS = ENG.parent / "gen-engine-t2a" / "controls" / "T2A_CONTROLS_V01.json"
S01_CORPUS = ROOT / "experiments" / "neon-standalone" / "instrument" / "s01_exhaustive_corpus.json"
R23_CORPUS = ENG / "gate4-v02" / "selection_v02" / "G4V2_CORPUS_V01.json"
SIX = ["DOC-001", "DOC-016", "DOC-021", "DOC-022", "DOC-026", "DOC-031"]


def load(p):
    return json.loads(Path(p).read_text(encoding="utf-8"))


def tokenize(text):
    out, cur = [], []
    for ch in text:
        if ch.isalnum() or ch == "_":
            cur.append(ch.lower())
        else:
            if cur:
                out.append("".join(cur))
                cur = []
    if cur:
        out.append("".join(cur))
    return out


def adjacency(doc_text, segs):
    """True if the segment sequence occurs contiguously in the document token stream (RECONSTRUCTED)."""
    dt = tokenize(doc_text)
    n = len(segs)
    return any(dt[i:i + n] == segs for i in range(len(dt) - n + 1))


def notation_class(surface):
    t = surface.lower()
    if t == "v2-01":
        return "EXACT_SURFACE"
    if re.fullmatch(r"v2[._]01", t):
        return "NORMALIZED_OR_PLAUSIBLE_NOTATION" if t == "v2_01" else "PLAUSIBLE_NOTATION"
    if re.fullmatch(r"v2[._\-]01[a-z]+", t):
        return "INCOMPATIBLE_RELEASE"
    if re.fullmatch(r"v2[._\-]\d+", t) or re.fullmatch(r"v2-1\d", t):
        return "ADJACENT_IDENTIFIER"
    if re.fullmatch(r"\d+\.\d+", t):
        return "DECIMAL"
    return "OTHER"


raw = load(RAW)
hist = load(HIST)
ledger = load(LEDGER)
r23_qrels = {}
for r in load(R23_QRELS)["qrels"]:
    r23_qrels[(r["query_id"], r["doc_id"])] = r["grade"]
s01_qrels = {}
s01_tag = {}
for j in load(S01_QRELS)["judgments"]:
    s01_qrels[(j["query_id"], j["doc_id"])] = j["grade"]
    s01_tag[(j["query_id"], j["doc_id"])] = j["relation_tag"]
ctrl = load(CONTROLS)
ctrl_class = {d["doc_id"]: d["control_class"] for d in ctrl["docs"]}
ctrl_text = {d["doc_id"]: d["text"] for d in ctrl["docs"]}
s01_docs = {d["doc_id"]: d["text"] for d in load(S01_CORPUS)["docs"]}
s01_title = {d["doc_id"]: d["title"] for d in load(S01_CORPUS)["docs"]}
r23_docs = {d["doc_id"]: d["title"] + " " + d["text"] for d in load(R23_CORPUS)["docs"]}
led_pairs = ledger["populations"]["S01"]["pairs"]
led_r23 = ledger["populations"]["R23"]["pairs"]

out = {"schema": "genesis.v4_07r_t2a.analysis/v1", "labels": {
    "MEASURED": "engine outputs (raw) or existing ledger rows",
    "RECONSTRUCTED": "offline token adjacency and notation class on document text"}}

# ---------------------------------------------------------------- parity
parity = {}
hist_r23 = hist["profiles"]
r23_raw = raw["batteries"]["R23"]
ext2doc_r23 = {d["ext_id"]: d["doc_id"] for d in r23_raw["docs"]}
s01_raw = raw["batteries"]["S01"]
ext2doc_s01 = {d["ext_id"]: d["doc_id"] for d in s01_raw["docs"]}
ctrl_raw = raw["batteries"]["CONTROLS"]
ext2doc_ctrl = {d["ext_id"]: d["doc_id"] for d in ctrl_raw["docs"]}


def arm(batt, name):
    return batt["arms"][name]


def cmp_menus(a, b):
    mism = []
    for x, y in zip(a, b):
        if x["query_id"] != y["query_id"]:
            mism.append(("id", x["query_id"], y["query_id"]))
            continue
        if x.get("menu") != y.get("menu") or x.get("delivered") != y.get("delivered"):
            mism.append(x["query_id"])
    return mism


# T0 vs registered historical GEN; T1 vs registered historical GEN-ACQ v02 (R23)
hist_gen = hist_r23["GEN"]["per_query"]
hist_acq = hist_r23["GEN-ACQ v02"]["per_query"]
parity["R23_T0_vs_historical_GEN"] = {"queries": len(hist_gen), "mismatches": cmp_menus(
    [{"query_id": h["query_id"], "menu": h["menu"], "delivered": h["delivered"]} for h in hist_gen],
    arm(r23_raw, "T0"))}
parity["R23_T1_vs_historical_GEN-ACQ_v02"] = {"queries": len(hist_acq), "mismatches": cmp_menus(
    [{"query_id": h["query_id"], "menu": h["menu"], "delivered": h["delivered"]} for h in hist_acq],
    arm(r23_raw, "T1"))}
parity["R23_T2a_vs_T1_menus_and_delivered"] = {"queries": len(arm(r23_raw, "T1")), "mismatches": cmp_menus(
    arm(r23_raw, "T1"), arm(r23_raw, "T2a"))}
parity["S01_T2a_vs_T1_menus_and_delivered"] = {"queries": len(arm(s01_raw, "T1")), "mismatches": cmp_menus(
    arm(s01_raw, "T1"), arm(s01_raw, "T2a"))}
parity["CONTROLS_T2a_vs_T1_menus_and_delivered"] = {"queries": len(arm(ctrl_raw, "T1")), "mismatches": cmp_menus(
    arm(ctrl_raw, "T1"), arm(ctrl_raw, "T2a"))}
# group counts (denominator) unchanged
gc = {}
for name, b in [("R23", r23_raw), ("S01", s01_raw), ("CONTROLS", ctrl_raw)]:
    diffs = [(x["query_id"], x["group_count"], y["group_count"]) for x, y in zip(arm(b, "T1"), arm(b, "T2a")) if x.get("group_count") != y.get("group_count")]
    gc[name] = {"queries": len(arm(b, "T1")), "group_count_differences": diffs}
parity["group_count_T1_vs_T2a"] = gc

# T1 vs ledger (S01, R23): delivered and menu flags for GEN-ACQ-v02 (ledger-exact)
def ledger_sets(pairs, flag):
    s = set()
    for k, v in pairs.items():
        if k.startswith("GEN-ACQ-v02|") and v.get(flag):
            _, q, d = k.split("|")
            s.add((q, d))
    return s


def engine_sets(batt, arm_name, ext2doc, key):
    s = set()
    for q in arm(batt, arm_name):
        for e in q.get(key, []):
            s.add((q["query_id"], ext2doc[e]))
    return s


# The ledger lacks a delivered flag per pair in this form, so use the class labels: DELIVERED.
s01_led_deliv = {tuple(k.split("|")[1:]) for k, v in led_pairs.items() if k.startswith("GEN-ACQ-v02|") and v["class"] == "DELIVERED"}
r23_led_deliv = {tuple(k.split("|")[1:]) for k, v in led_r23.items() if k.startswith("GEN-ACQ-v02|") and v["class"] == "DELIVERED"}
s01_rel = {k for k, g in s01_qrels.items() if g >= 1}
r23_rel = {k for k, g in r23_qrels.items() if g >= 1}
s01_eng_deliv = engine_sets(s01_raw, "T1", ext2doc_s01, "delivered")
r23_eng_deliv = engine_sets(r23_raw, "T1", ext2doc_r23, "delivered")
# Ledger rows cover relevant pairs only (grade >= 1); compare engine deliveries on the same pair set.
parity["S01_T1_delivered_vs_ledger_on_relevant_pairs"] = {
    "ledger_delivered": len(s01_led_deliv),
    "engine_delivered_relevant": len((s01_eng_deliv & s01_rel)),
    "ledger_not_engine": len(s01_led_deliv - s01_eng_deliv),
    "engine_relevant_not_ledger": len((s01_eng_deliv & s01_rel) - s01_led_deliv),
}
parity["R23_T1_delivered_vs_ledger_on_relevant_pairs"] = {
    "ledger_delivered": len(r23_led_deliv),
    "engine_delivered_relevant": len((r23_eng_deliv & r23_rel)),
    "ledger_not_engine": len(r23_led_deliv - r23_eng_deliv),
    "engine_relevant_not_ledger": len((r23_eng_deliv & r23_rel) - r23_led_deliv),
}
out["parity"] = parity

# ---------------------------------------------------------------- observation metrics
def observation_records(batt, ext2doc, qrels, label_of):
    rows = []
    for q in arm(batt, "T2a"):
        qid = q["query_id"]
        menu_del = set(q.get("menu", [])) | set(q.get("delivered", []))
        seen = set()
        for ext, tid in q.get("observation", []):
            d = ext2doc[ext]
            seen.add((d, tid))
        obs_docs = {d for d, _ in seen}
        for d in obs_docs:
            g = qrels.get((qid, d)) if qrels is not None else None
            rows.append({"query_id": qid, "doc_id": d, "grade": g,
                         "tokens": sorted({batt["token_map"][str(t)] for dd, t in seen if dd == d}),
                         "in_menu_or_delivered": ext_of_doc(ext2doc, d) in menu_del})
    return rows


def ext_of_doc(ext2doc, d):
    for e, dd in ext2doc.items():
        if dd == d:
            return e
    return None


r23_obs = observation_records(r23_raw, ext2doc_r23, r23_qrels, None)
s01_obs = observation_records(s01_raw, ext2doc_s01, s01_qrels, None)
ctrl_obs = observation_records(ctrl_raw, ext2doc_ctrl, None, None)


def summarize(rows, label):
    grades = Counter()
    for r in rows:
        grades[r["grade"]] += 1
    strong = sum(1 for r in rows if r["grade"] is not None and r["grade"] >= 2)
    contextual = sum(1 for r in rows if r["grade"] == 1)
    grade0 = sum(1 for r in rows if r["grade"] == 0)
    return {"observed_query_doc_pairs": len(rows), "unique_docs_observed_any_query": len({r["doc_id"] for r in rows}),
            "strong_grade_ge2_pairs": strong, "contextual_grade1_pairs": contextual, "grade0_pairs": grade0,
            "unjudged_pairs": sum(1 for r in rows if r["grade"] is None),
            "observed_in_menu_or_delivered": sum(1 for r in rows if r["in_menu_or_delivered"])}


out["observation_summary"] = {"R23": summarize(r23_obs, "R23"), "S01": summarize(s01_obs, "S01"),
                              "CONTROLS": summarize(ctrl_obs, "CONTROLS")}

# Per-pair notation and adjacency for the S01 Q29 observations (RECONSTRUCTED on doc text)
q29 = next(q for q in arm(s01_raw, "T2a") if q["query_id"] == "Q29")
q29_obs = [r for r in s01_obs if r["query_id"] == "Q29"]
seg_sets = {"v2-01 segments": ["v2", "01"]}
q29_rows = []
for d in sorted({r["doc_id"] for r in q29_obs} | set(SIX)):
    text = s01_docs[d]
    notation = sorted(set(m.group(0) for m in re.finditer(r"[Vv]2[.\-_ ]?0?1\b", text)))
    toks = sorted({r["tokens"][0] for r in q29_obs if r["doc_id"] == d for _ in [0]} | {t for r in q29_obs if r["doc_id"] == d for t in r["tokens"]})
    obs = [r for r in q29_obs if r["doc_id"] == d]
    q29_rows.append({"doc_id": d, "observed_T2a": bool(obs), "observed_tokens": obs[0]["tokens"] if obs else [],
                     "grade": s01_qrels.get(("Q29", d)), "relation_tag": s01_tag.get(("Q29", d)),
                     "T1_class_MEASURED": led_pairs.get(f"GEN-ACQ-v02|Q29|{d}", {}).get("class"),
                     "notation_forms": notation, "adjacent_v2_01": adjacency(text, ["v2", "01"]),
                     "in_T2a_menu_or_delivered": any(ext == ext_of_doc(ext2doc_s01, d) for ext in q29["menu"] + q29["delivered"])})
out["q29_six_witnesses"] = [r for r in q29_rows if r["doc_id"] in SIX]
out["q29_other_notation_docs"] = [r for r in q29_rows if r["doc_id"] not in SIX]

# Adjacency and notation class for every observed pair across batteries (RECONSTRUCTED)
def class_table(rows, docs_text, batt_name):
    tab = Counter()
    for r in rows:
        d = r["doc_id"]
        g = r["grade"]
        cls = "NO_NOTATION_OBSERVED"
        forms = re.findall(r"[Vv]2[.\-_ ]?0?1[a-z]?\b|[Vv]2[.\-_]\d+|\b2\.01\b|\b\d+\.\d+\b", docs_text.get(d, ""))
        if forms:
            cls = Counter(notation_class(f.replace(" ", "-")) for f in forms).most_common(1)[0][0]
        tab[(cls, "strong" if (g or 0) >= 2 else ("contextual" if g == 1 else ("grade0" if g == 0 else "unjudged")))] += 1
    return {f"{c}|{g}": n for (c, g), n in sorted(tab.items())}

SPAN_RE = re.compile(r"(?<![A-Za-z0-9])[A-Za-z0-9]+(?:[_-][A-Za-z0-9]+)+(?![A-Za-z0-9])")


def query_spans(qtext):
    spans = []
    for m in SPAN_RE.finditer(qtext):
        segs = re.split(r"[_-]", m.group(0))
        if 2 <= len(segs) <= 6 and not all(x.isdigit() for x in segs):
            spans.append(m.group(0))
    return spans


def _bounded(pattern):
    # Left: not preceded by an alphanumeric or by a separator-plus-alphanumeric.
    # Right: not followed by an alphanumeric or by a separator-plus-alphanumeric (so FF-UB does not match FF-UB-40).
    return r"(?<![a-z0-9])(?<![a-z0-9][-_])" + pattern + r"(?![a-z0-9])(?![-_][a-z0-9])"


def correspondence(span, doc_text):
    """Per-token correspondence of a query span with a document (RECONSTRUCTED on doc text).

    Matches are bounded so that a span is not matched inside a longer identifier (FF-UB inside FF-UB-40)."""
    dl = doc_text.lower()
    segs = [x.lower() for x in re.split(r"[_-]", span)]
    seg_tokens = tokenize(doc_text)
    if re.search(_bounded(re.escape(span.lower())), dl):
        cls = "EXACT_SURFACE"
    elif re.search(_bounded("[_-]".join(map(re.escape, segs))), dl):
        cls = "NORMALIZED_SEPARATOR"
    elif re.search(_bounded(r"[._\- ]".join(map(re.escape, segs))), dl):
        cls = "NOTATION_CONTIGUOUS"
    elif any(x in seg_tokens for x in segs):
        cls = "PARTIAL_FRAGMENT"
    else:
        cls = "NONE"
    contiguous = any(seg_tokens[i:i + len(segs)] == segs for i in range(len(seg_tokens) - len(segs) + 1))
    decimal = bool(re.search(r"(?<![a-z0-9])2[._]01(?![0-9])", dl))
    return cls, contiguous, decimal


def correspondence_table(batt, ext2doc, qrels, qtexts, texts):
    tab = Counter()
    detail = []
    for q in arm(batt, "T2a"):
        qid = q["query_id"]
        spans = query_spans(qtexts[qid])
        tm = batt["token_map"]
        for ext, tid in q.get("observation", []):
            d = ext2doc[ext]
            tok = tm.get(str(tid), "")
            span = next((sp for sp in spans if tok in [x.lower() for x in re.split(r"[_-]", sp)]), None)
            if span is None:
                cls, contig, dec = "NO_SPAN_FOR_TOKEN", False, False
            else:
                cls, contig, dec = correspondence(span, texts[d])
            g = qrels.get((qid, d)) if qrels is not None else None
            band = "UNJUDGED" if g is None else ("strong" if g >= 2 else ("contextual" if g == 1 else "grade0"))
            tab[(cls, band)] += 1
            detail.append({"query_id": qid, "doc_id": d, "token": tok, "span": span, "class": cls,
                           "contiguous": contig, "decimal_form_present": dec, "grade": g})
    return {f"{c}|{b}": n for (c, b), n in sorted(tab.items())}, detail


s01_qtexts = {qq["query_id"]: qq["query_text"] for qq in load(ROOT / "experiments" / "neon-standalone" / "instrument" / "s01_exhaustive_queries.json")["queries"]}
r23_qtexts = {qq["query_id"]: qq["query_text"] for qq in load(ENG / "gate4-v02" / "questions_v02" / "QUESTION_SET_R23_FROZEN.json")["questions"]}
ctrl_qtexts = {qq["query_id"]: qq["query_text"] for qq in ctrl["queries"]}
s01_texts = {d: s01_title[d] + " " + s01_docs[d] for d in s01_docs}
ctrl_texts = {d: ctrl_text[d] for d in ctrl_text}
tab_s01, det_s01 = correspondence_table(s01_raw, ext2doc_s01, s01_qrels, s01_qtexts, s01_texts)
tab_r23, det_r23 = correspondence_table(r23_raw, ext2doc_r23, r23_qrels, r23_qtexts, r23_docs)
tab_ctrl, det_ctrl = correspondence_table(ctrl_raw, ext2doc_ctrl, None, ctrl_qtexts, ctrl_texts)
out["correspondence_by_grade"] = {"S01": tab_s01, "R23": tab_r23, "CONTROLS": tab_ctrl}
out["correspondence_detail_S01_relevant"] = [r for r in det_s01 if (r["grade"] or 0) >= 1]
out["correspondence_detail_R23_relevant"] = [r for r in det_r23 if (r["grade"] or 0) >= 1]

# Controls: class and whether any identity credit or delivery occurs
ctrl_rows = []
for d in sorted(ext2doc_ctrl.values()):
    obs = [r for r in ctrl_obs if r["doc_id"] == d]
    ctrl_rows.append({"doc_id": d, "control_class": ctrl_class[d], "observed_T2a_queries": sorted({r["query_id"] for r in obs}),
                      "observed_tokens": sorted({t for r in obs for t in r["tokens"]}),
                      "adjacent_v2_01": adjacency(ctrl_text[d], ["v2", "01"])})
delivered_ctrl = {}
for name in ["T1", "T2a"]:
    delivered_ctrl[name] = {q["query_id"]: [ext2doc_ctrl[e] for e in q["delivered"]] for q in arm(ctrl_raw, name)}
out["controls"] = {"docs": ctrl_rows, "delivered_T1": delivered_ctrl["T1"], "delivered_T2a": delivered_ctrl["T2a"]}

# Costs
def timing_rows(b):
    return {arm_name: b["timing"][arm_name] for arm_name in ["T0", "T1", "T2a"]}

scanned = {}
for name, b in [("R23", r23_raw), ("S01", s01_raw), ("CONTROLS", ctrl_raw)]:
    qs = arm(b, "T2a")
    scanned[name] = {"postings_scanned_total": sum(q.get("postings_scanned", 0) for q in qs),
                     "postings_scanned_per_query_mean": round(mean(q.get("postings_scanned", 0) for q in qs), 2),
                     "already_touched_total": sum(q.get("already_touched", 0) for q in qs),
                     "observed_pairs_total": sum(len(q.get("observation", [])) for q in qs)}
out["cost"] = {"postings": scanned, "timing": {"R23": timing_rows(r23_raw), "S01": timing_rows(s01_raw), "CONTROLS": timing_rows(ctrl_raw)}}

# Acceptance checks
checks = {}
checks["six_named_Q29_pairs_observable_via_route"] = all(r["observed_T2a"] for r in out["q29_six_witnesses"])
checks["existing_outputs_unchanged_T2a_vs_T1"] = all(not parity[k]["mismatches"] for k in
    ["R23_T2a_vs_T1_menus_and_delivered", "S01_T2a_vs_T1_menus_and_delivered", "CONTROLS_T2a_vs_T1_menus_and_delivered"])
checks["historical_T0_parity_R23"] = not parity["R23_T0_vs_historical_GEN"]["mismatches"]
checks["historical_T1_parity_R23"] = not parity["R23_T1_vs_historical_GEN-ACQ_v02"]["mismatches"]
checks["denominator_and_group_count_unchanged"] = all(not v["group_count_differences"] for v in gc.values())
checks["observed_docs_never_delivered_or_in_menu"] = (
    out["observation_summary"]["R23"]["observed_in_menu_or_delivered"] == 0
    and out["observation_summary"]["S01"]["observed_in_menu_or_delivered"] == 0
    and out["observation_summary"]["CONTROLS"]["observed_in_menu_or_delivered"] == 0)
out["acceptance"] = checks
(HERE / "T2A_ANALYSIS_V01.json").write_text(json.dumps(out, indent=1, ensure_ascii=False), encoding="utf-8", newline="\n")

print(json.dumps(parity, indent=1)[:3500])
print("ACCEPTANCE", json.dumps(checks, indent=1))
print("OBSERVATION", json.dumps(out["observation_summary"], indent=1))
print("CORRESP S01", json.dumps(out["correspondence_by_grade"]["S01"], indent=0))
print("CORRESP R23", json.dumps(out["correspondence_by_grade"]["R23"], indent=0))
print("CORRESP CTRL", json.dumps(out["correspondence_by_grade"]["CONTROLS"], indent=0))
print("Q29 six", json.dumps(out["q29_six_witnesses"], indent=1))
print("COST", json.dumps(out["cost"]["postings"], indent=1))
