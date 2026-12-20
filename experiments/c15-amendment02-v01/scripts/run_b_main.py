"""15B-rs main run (attempt a001): train arc_hybrid_rs on EWT+GUM projective TRAIN trees, then grade
Gold-Tree Membrane Mode and Raw-Text End-to-End Mode. All configuration is frozen in the PREREG record before training.
Hard CPU guard: stages are skipped (and recorded as SKIPPED_CPU_GUARD) once process CPU exceeds CPU_GUARD."""
import collections, csv, heapq, json, math, os, random, re, statistics, sys, time
from collections import Counter, defaultdict
from pathlib import Path
import numpy as np
sys.path.insert(0, os.path.dirname(__file__))
import ah_bridge as B
T0 = time.process_time(); W0 = time.time()
CPU_GUARD = 215.0
EPOCHS, BEAM, SEED, BITS = 10, 8, 1507, 22
CACHE = Path(B.EXP + r"\orraenix-15b-ext\data\source-cache-v06")
RES = Path(B.OUT + r"\results"); RES.mkdir(exist_ok=True)
OUTF = RES / "15B-RS-RESULTS-A001.json"
if OUTF.exists(): raise SystemExit("refusing to overwrite attempt a001")
ah = B.load_ref()
out = {"schema": "C15-15B-RS-RESULTS-v1", "attempt": "15B-rs-a001", "scientific_qualification": "HOLD", "stages": {}}
def seal(): OUTF.write_text(json.dumps(out, indent=1, ensure_ascii=False), encoding="utf-8")
def cpu(): return time.process_time() - T0
def guard(name):
    if cpu() > CPU_GUARD:
        out["stages"][name] = {"status": "SKIPPED_CPU_GUARD", "cpu_at_skip": round(cpu(), 2)}; seal(); return True
    return False

# ---- exact binomial bounds
def betacf(a, b, x):
    qab, qap, qam = a + b, a + 1.0, a - 1.0; c, d = 1.0, 1.0 - qab * x / qap
    d = 1.0 / (d if abs(d) > 1e-300 else 1e-300); h = d
    for m in range(1, 201):
        m2 = 2 * m; aa = m * (b - m) * x / ((qam + m2) * (a + m2)); d = 1.0 + aa * d; d = d if abs(d) > 1e-300 else 1e-300
        c = 1.0 + aa / c; c = c if abs(c) > 1e-300 else 1e-300; d = 1.0 / d; h *= d * c
        aa = -(a + m) * (qab + m) * x / ((a + m2) * (qap + m2)); d = 1.0 + aa * d; d = d if abs(d) > 1e-300 else 1e-300
        c = 1.0 + aa / c; c = c if abs(c) > 1e-300 else 1e-300; d = 1.0 / d; dl = d * c; h *= dl
        if abs(dl - 1.0) < 3e-14: break
    return h
def ibeta(a, b, x):
    if x <= 0: return 0.0
    if x >= 1: return 1.0
    bt = math.exp(math.lgamma(a + b) - math.lgamma(a) - math.lgamma(b) + a * math.log(x) + b * math.log1p(-x))
    return bt * betacf(a, b, x) / a if x < (a + 1) / (a + b + 2) else 1 - bt * betacf(b, a, 1 - x) / b
def bppf(q, a, b):
    lo, hi = 0.0, 1.0
    for _ in range(60):
        mid = (lo + hi) / 2
        if ibeta(a, b, mid) < q: lo = mid
        else: hi = mid
    return (lo + hi) / 2
def sp(k, n):
    if n == 0: return {"successes": k, "n": 0}
    lo = 0.0 if k == 0 else bppf(0.025, k, n - k + 1); hi = 1.0 if k == n else bppf(0.975, k + 1, n - k)
    return {"successes": k, "n": n, "rate": k / n, "clopper_pearson_95": [round(lo, 5), round(hi, 5)], "zero_failure_3_over_n": (3 / n if k == n else None)}

# ---- data
P = Path
tr_paths = [CACHE / "ewt" / "en_ewt-ud-train.conllu", CACHE / "gum" / "en_gum-ud-train.conllu"]
train_all = [s for p in tr_paths for s in ah.read_conllu(p)]
proj = [s for s in train_all if ah.is_projective(s)]
rel_inv = sorted({r for s in proj for r in s.rels[1:]}); rid = {r: i for i, r in enumerate(rel_inv)}
rel_counts = defaultdict(Counter)
for s in proj:
    for d in range(1, len(s.forms)):
        h = s.heads[d]; rel_counts[(s.upos[h], s.upos[d], "LA" if h > d else "RA")][s.rels[d]] += 1
rel_pair = {k: [r for r, _ in c.most_common(6)] for k, c in rel_counts.items()}
prereg = {"schema": "C15-15B-RS-PREREG-v1", "frozen_before_training": True, "epochs": EPOCHS, "beam": BEAM, "epoch_shuffle_seed_base": SEED, "table_slots_log2": BITS,
          "train": "EWT+GUM TRAIN projective only", "train_projective": len(proj), "train_total": len(train_all), "relation_inventory": len(rel_inv),
          "primary_metrics": ["gold-tree UAS/LAS on dev and test (single declared configuration, no tuning)", "raw-text aligned UAS/LAS on dev with conservative whole-dev lower bound"],
          "headline_inference_mode": "f64 averaged weights (reference-identical arithmetic)", "compact_mode": "i32 fixed point scale 2^16 (dev only)",
          "benchmark_claims": "none beyond coverage/accuracy-given-decision with Clopper-Pearson 95%; SyntaxGym/Marvin official LM accuracy NOT claimed",
          "not_run_by_design": ["Luz 10-seam gauntlet (not transferred)", "perceptron UPOS (budget; lexical-majority tagger used instead)"], "cpu_guard_seconds": CPU_GUARD,
          "reference_sha256": B.sha_file(B.REF), "dll_sha256": B.sha_file(B.DLL)}
(RES / "15B-RS-PREREG-A001.json").write_text(json.dumps(prereg, indent=1), encoding="utf-8")
out["prereg"] = prereg; seal()

# ---- stage 1: train
rs = B.Rust(rel_inv, bits=BITS); rs.set_pairs(rel_pair)
enc_tr = B.Enc(proj, rid)
order = list(range(len(proj))); ep_stats = []; trained_epochs = 0
for e in range(EPOCHS):
    random.Random(SEED + e).shuffle(order)
    c0 = time.process_time(); miss = rs.epoch(enc_tr, order); dt = time.process_time() - c0
    ep_stats.append({"epoch": e + 1, "transition_mistakes": int(miss), "cpu_s": round(dt, 2)})
    if miss < 0: out["stages"]["fit_error"] = {"code": int(miss)}; seal(); raise SystemExit("training error %d" % miss)
    trained_epochs += 1
    if cpu() > 130.0 and e + 1 < EPOCHS:
        ep_stats.append({"abort": "training CPU guard 130 s reached", "epochs_completed": trained_epochs}); break
rs.finalize()
pk, free = B.win_mem()
out["stages"]["fit"] = {"status": "complete" if trained_epochs == EPOCHS else "partial_guard", "epochs_completed": trained_epochs, "per_epoch": ep_stats,
                        "train_projective": len(proj), "avg_nonzero_trans": rs.stat(2), "avg_nonzero_rel": rs.stat(3), "used_slots_trans": rs.stat(4), "used_slots_rel": rs.stat(5),
                        "retained_model_bytes_estimate": (rs.stat(2) + rs.stat(3)) * 12, "resident_table_bytes": 2 * (1 << BITS) * 36, "peak_working_set_bytes": pk, "cpu_at_end_s": round(cpu(), 2)}
seal()

# ---- helpers
def eval_gold(sents, enc, mode_q=False):
    rs.mode(mode_q); oh, orl, orb, meta = rs.parse(enc, BEAM); rs.mode(False)
    nt = len(enc.w); off = enc.off.astype(np.int64)
    is_tok = np.ones(nt, bool); is_tok[off[:-1]] = False
    comp_tok = np.repeat(meta[:, 0] > 0, np.diff(off))
    gold_rel = np.array([rid.get(x, 65535) for s in sents for x in s.rels], dtype=np.int64)
    uas_ok = (oh == enc.h) & is_tok & comp_tok
    las_ok = uas_ok & (orl.astype(np.int64) == gold_rel)
    rob = (orb > 0) & is_tok & comp_tok; rob_ok = rob & las_ok
    ntok = int(is_tok.sum())
    mg = meta[:, 1]; ok = ~np.isnan(mg)
    sent_ok = np.add.reduceat(uas_ok.astype(np.int64), off[:-1]); sent_n = np.diff(off) - 1
    bins = {}
    if ok.sum() >= 8:
        qs = np.quantile(mg[ok], [0.25, 0.5, 0.75]); idx = np.digitize(mg, qs)
        for b in range(4):
            m = ok & (idx == b); bins["margin_quartile_%d" % (b + 1)] = {"sentences": int(m.sum()), "UAS": float(sent_ok[m].sum() / max(1, sent_n[m].sum()))}
    return {"sentences": enc.n, "tokens": ntok, "complete_parse": sp(int((meta[:, 0] > 0).sum()), enc.n), "BEAM_COVERAGE_INCOMPLETE": int((meta[:, 0] == 0).sum()),
            "UAS": float(uas_ok.sum() / ntok), "LAS": float(las_ok.sum() / ntok), "robust_arc_rate": float(rob.sum() / ntok),
            "robust_arc_precision_LAS": float(rob_ok.sum() / max(1, rob.sum())), "robust_arc_false_certified": int(rob.sum() - rob_ok.sum()),
            "mean_margin": float(np.nanmean(mg)) if ok.any() else None, "uas_by_margin_quartile": bins}, (oh, orl, orb, meta)

gold = {}
for split in ("dev", "test"):
    if guard("gold_" + split): continue
    for tb in ("ewt", "gum"):
        sents = ah.read_conllu(CACHE / tb / f"en_{tb}-ud-{split}.conllu")
        c0 = time.process_time(); r, _ = eval_gold(sents, B.Enc(sents, rid)); r["parse_cpu_s"] = round(time.process_time() - c0, 2)
        gold.setdefault(split, {})[tb] = r
    out["stages"]["gold_tree_membrane"] = gold; seal()
if not guard("gold_dev_quantized"):
    q = {}
    for tb in ("ewt", "gum"):
        sents = ah.read_conllu(CACHE / tb / f"en_{tb}-ud-dev.conllu"); r, _ = eval_gold(sents, B.Enc(sents, rid), True)
        q[tb] = {k: r[k] for k in ("UAS", "LAS", "complete_parse", "robust_arc_rate")}
    out["stages"]["gold_dev_quantized_i32"] = q; seal()

# ---- cage match (A1/A2/B) rerun with the repaired fixture (stack is built only by replay)
def cage():
    rng = random.Random(1505); o = {"seed": 1505, "trials_per_regime": 10000, "scope": "algorithmic schedule equality only; not language boundary discovery"}
    for name, dm in (("A1_punctuated_lifo", 16), ("A2_zero_relativizer_lifo", 24)):
        eq = 0; ops_s = ops_r = 0
        for _ in range(10000):
            depth = rng.randint(1, dm); opens = [rng.getrandbits(32) for _ in range(depth)]
            ev = [(i + 1, "open", x) for i, x in enumerate(opens)] + [(depth + 1 + j, "close", x) for j, x in enumerate(reversed(opens))]
            stack = []; so = []; ok_s = True
            for t, k, x in ev:
                ops_s += 1
                if k == "open": stack.append(x)
                elif stack and stack[-1] == x: so.append(stack.pop())
                else: ok_s = False; break
            ring = defaultdict(list)
            for t, k, x in ev:
                if k == "close": ring[t % 64].append(x); ops_r += 1
            ro = []
            for t, k, x in ev:
                if k == "close" and x in ring[t % 64]: ring[t % 64].remove(x); ro.append(x); ops_r += 1
            eq += int(ok_s and so == list(reversed(opens)) and ro == list(reversed(opens)) and not stack)
        o[name] = {"ring_matches_stack": sp(eq, 10000), "stack_ops": ops_s, "ring_ops": ops_r}
    trials = eq2 = 0; rops = hops = 0
    for _ in range(10000):
        now = 0; evs = []
        for ident in range(rng.randint(8, 32)):
            now += rng.randint(0, 2); evs.append((now + rng.randint(1, 63), ident))
        ring = [[] for _ in range(64)]; heap = []
        for due, i in evs: ring[due % 64].append((due, i)); heapq.heappush(heap, (due, i)); rops += 1; hops += 1
        ro = []; ho = []
        for tick in range(max(d for d, _ in evs) + 1):
            keep = []
            for due, i in ring[tick % 64]:
                (ro.append((due, i)) if due == tick else keep.append((due, i))); rops += 1
            ring[tick % 64] = keep
            while heap and heap[0][0] == tick: ho.append(heapq.heappop(heap)); hops += 1
        trials += 1; eq2 += int(sorted(ro) == sorted(ho))
    o["B_crossing_multirate"] = {"ring_vs_heap_exact": sp(eq2, trials), "ring_ops": rops, "heap_ops": hops}
    return o
if not guard("cage"):
    out["stages"]["LIFO_vs_polychrony"] = cage(); seal()

# ---- raw-text mode: tokenizer + lexical-majority UPOS (NOT a perceptron tagger)
CLIT = ("n't", "'s", "'re", "'ve", "'ll", "'d", "'m")
TOK = re.compile(r"\w+(?:-\w+)*(?:['’]\w+)?|[^\w\s]", re.UNICODE)
def tokenize(text):
    res = []
    for t in TOK.findall(text):
        n = t.replace("’", "'"); lo = n.lower(); done = False
        for c in CLIT:
            if lo.endswith(c) and len(lo) > len(c) and re.search(r"\w", lo[:-len(c)]):
                res += [t[:-len(c)], t[-len(c):]]; done = True; break
        if not done: res.append(t)
    return res
def norm(t): return t.replace("’", "'").lower()
word_pos = defaultdict(Counter); suf_pos = defaultdict(Counter)
for s in train_all:
    for w, p in zip(s.forms[1:], s.upos[1:]): word_pos[w][p] += 1
for w, c in word_pos.items():
    if sum(c.values()) <= 3 and len(w) > 3:
        for p, n in c.items(): suf_pos[w[-3:]][p] += n
def tag_tok(i, t):
    lo = norm(t)
    if not re.search(r"\w", t): return "PUNCT"
    if re.fullmatch(r"[\d.,:/-]+", lo): return "NUM"
    c = word_pos.get(lo)
    if c: return max(c, key=lambda x: (c[x], x))
    if t[0].isupper() and i > 0: return "PROPN"
    c = suf_pos.get(lo[-3:])
    return max(c, key=lambda x: (c[x], x)) if c else "NOUN"
def raw_sent(text):
    toks = tokenize(text)
    return toks, ah.Sentence(("<ROOT>", *[norm(t) for t in toks]), ("ROOT", *[tag_tok(i, t) for i, t in enumerate(toks)]), tuple([0] * (len(toks) + 1)), tuple(["dep"] * (len(toks) + 1)))
def raw_parse(texts):
    ss = []; toks = []
    for t in texts:
        a, s = raw_sent(t if t.strip() else "."); toks.append(a); ss.append(s)
    enc = B.Enc(ss, rid); oh, orl, orb, meta = rs.parse(enc, BEAM)
    res = []
    for i, s in enumerate(ss):
        a, z = int(enc.off[i]), int(enc.off[i + 1])
        res.append({"toks": toks[i], "forms": list(s.forms), "upos": list(s.upos), "complete": bool(meta[i, 0]), "margin": None if math.isnan(meta[i, 1]) else float(meta[i, 1]),
                    "heads": [int(x) for x in oh[a:z]], "rels": [rel_inv[int(x)] for x in orl[a:z]], "robust": [int(x) for x in orb[a:z]]})
    return res

if not guard("raw_text_dev"):
    rr = {}
    for tb in ("ewt", "gum"):
        items = B.read_conllu_text(CACHE / tb / f"en_{tb}-ud-dev.conllu", ah)
        items = [(s, t) for s, t in items if t]
        res = raw_parse([t for _, t in items])
        al = n_al = tot_tok = ok_u = ok_l = tag_ok = tag_n = 0; rob = rob_ok = 0
        for (g, _), r in zip(items, res):
            tot_tok += len(g.forms) - 1
            if [norm(x) for x in r["toks"]] == [norm(x) for x in g.forms[1:]]:
                al += 1; n_al += len(g.forms) - 1
                tag_n += len(g.forms) - 1; tag_ok += sum(a == b for a, b in zip(r["upos"][1:], g.upos[1:]))
                if r["complete"]:
                    for d in range(1, len(g.forms)):
                        u = r["heads"][d] == g.heads[d]; l = u and r["rels"][d] == g.rels[d]; ok_u += u; ok_l += l
                        if r["robust"][d]: rob += 1; rob_ok += l
        rr[tb] = {"sentences_with_text": len(items), "tokenization_exact_aligned": sp(al, len(items)), "tokens_total": tot_tok, "tokens_in_aligned_sentences": n_al,
                  "UPOS_accuracy_aligned": tag_ok / max(1, tag_n), "UAS_aligned_subset": ok_u / max(1, n_al), "LAS_aligned_subset": ok_l / max(1, n_al),
                  "UAS_conservative_whole_dev_lower_bound": ok_u / tot_tok, "LAS_conservative_whole_dev_lower_bound": ok_l / tot_tok,
                  "robust_arcs_aligned": rob, "robust_arc_precision_LAS": rob_ok / max(1, rob), "incomplete_beam": sum(not r["complete"] for r in res)}
    out["stages"]["raw_text_end_to_end_dev"] = rr; seal()

# ---- natural-logic (4-valued) on FraCaS + MED
MOD = {"amod", "advmod", "nmod", "obl", "acl", "appos", "det", "case", "compound", "advcl", "cc", "conj", "punct", "mark"}
OPS = {"no", "not", "n't", "never", "nobody", "none", "nothing", "nowhere", "neither", "nor", "without", "few", "fewer", "less", "only", "every", "all", "each", "any", "most", "if", "unless",
       "whether", "doubt", "deny", "denies", "denied", "fail", "fails", "failed", "refuse", "refused", "hardly", "rarely", "seldom", "barely", "or", "than", "least", "more", "both", "either", "than"}
def content(r): return [(i, f) for i, f in enumerate(r["forms"]) if i > 0 and r["upos"][i] != "PUNCT"]
def lcs_match(a, b):
    n, m = len(a), len(b); dp = [[0] * (m + 1) for _ in range(n + 1)]
    for i in range(n - 1, -1, -1):
        for j in range(m - 1, -1, -1): dp[i][j] = dp[i + 1][j + 1] + 1 if a[i] == b[j] else max(dp[i + 1][j], dp[i][j + 1])
    i = j = 0; pairs = []
    while i < n and j < m:
        if a[i] == b[j]: pairs.append((i, j)); i += 1; j += 1
        elif dp[i + 1][j] >= dp[i][j + 1]: i += 1
        else: j += 1
    return pairs
def deletable(rr, kept_idx, forms_idx):
    """Unmatched tokens of parse rr form complete modifier subtrees."""
    dele = {i for i, _ in forms_idx} - kept_idx; kids = defaultdict(list)
    for d in range(1, len(rr["heads"])): kids[rr["heads"][d]].append(d)
    for d in dele:
        if rr["rels"][d] not in MOD: return False
        if any(k not in dele and rr["upos"][k] != "PUNCT" for k in kids[d]): return False
    return True
def natlog(pr, hr):
    if not (pr["complete"] and hr["complete"]): return "?", "BEAM_COVERAGE_INCOMPLETE"
    pc, hc = content(pr), content(hr); pf = [norm(f) for _, f in pc]; hf = [norm(f) for _, f in hc]
    if set(pf) & OPS or set(hf) & OPS: return "?", "OPERATOR_BLOCK"
    if pf == hf: return "=", "identity"
    pairs = lcs_match(pf, hf)
    if len(pairs) == len(hf) and deletable(pr, {pc[i][0] for i, _ in pairs}, pc): return "↑", "modifier_deletion"
    if len(pairs) == len(pf) and deletable(hr, {hc[j][0] for _, j in pairs}, hc): return "↓", "modifier_insertion"
    return "?", "NO_RULE"
def bag(p, h):
    pt = set(re.findall(r"\w+", p.lower())); ht = set(re.findall(r"\w+", h.lower())); return "entailment" if ht <= pt else "neutral"
def run_nli(rows, ptxt, htxt, gold_of):
    pr = raw_parse([ptxt(r) for r in rows]); hr = raw_parse([htxt(r) for r in rows]); c = Counter(); res = []
    for r, p, h in zip(rows, pr, hr):
        v, why = natlog(p, h); g = gold_of(r); pred = {"=": "entailment", "↑": "entailment", "↓": "neutral"}.get(v)
        b = bag(ptxt(r), htxt(r))
        c[(v, why)] += 1; res.append((v, pred, g, b))
    dec = [x for x in res if x[1] is not None]; corr = sum(1 for x in dec if x[1] == x[2])
    ent_dec = [x for x in dec if x[1] == "entailment"]; ent_wrong = sum(1 for x in ent_dec if x[2] != "entailment")
    return {"items": len(rows), "coverage": sp(len(dec), len(rows)), "accuracy_given_decision": sp(corr, len(dec)), "value_counts": {f"{k[0]}|{k[1]}": v for k, v in c.items()},
            "entailment_calls": len(ent_dec), "entailment_calls_wrong": ent_wrong, "entailment_precision": sp(len(ent_dec) - ent_wrong, len(ent_dec)),
            "bag_of_words_subset_control_accuracy_all_items": sp(sum(1 for x in res if x[3] == x[2]), len(rows))}, res
if not guard("fracas"):
    fr = list(csv.DictReader((CACHE / "fracas" / "fracas_in_english_and_french.tsv").read_text(encoding="utf-8-sig").splitlines(), delimiter="\t"))
    fr1 = [r for r in fr if r["label"] in ("0", "1", "2") and sum(1 for i in range(1, 6) if r[f"premise{i}_original"].strip()) == 1 and r["hypothesis_original"].strip()]
    gmap = lambda r: "entailment" if r["label"] == "0" else "neutral"
    res, _ = run_nli(fr1, lambda r: r["premise1_original"], lambda r: r["hypothesis_original"], gmap)
    res["population"] = "single-premise FraCaS items with label in {yes,unknown,no}; multi-premise/undef items excluded (not scored)"; res["gold_mapping_verified_by_answer_column"] = {"0": "yes", "1": "unknown", "2": "no"}
    res["items_excluded"] = len(fr) - len(fr1); out["stages"]["FraCaS_natlog"] = res; seal()
if not guard("med"):
    med = list(csv.DictReader((CACHE / "med" / "MED.tsv").read_text(encoding="utf-8-sig").splitlines(), delimiter="\t"))
    rng = random.Random(1511); samp = rng.sample(med, 1200)
    res, rows = run_nli(samp, lambda r: r["sentence1"], lambda r: r["sentence2"], lambda r: r["gold_label"])
    mono = defaultdict(lambda: [0, 0, 0])
    for r, x in zip(samp, rows):
        k = "downward" if "downward" in r["genre"] else "upward" if "upward" in r["genre"] else "non_monotone" if "non_monotone" in r["genre"] else "other"
        mono[k][0] += 1; mono[k][1] += int(x[1] is not None); mono[k][2] += int(x[1] is not None and x[1] == x[2])
    res["by_monotone_genre"] = {k: {"items": v[0], "decided": v[1], "correct": v[2]} for k, v in mono.items()}
    res["population"] = "seeded random sample of 1200 of 5382 MED pairs (seed 1511); not the full benchmark"; out["stages"]["MED_natlog"] = res; seal()

# ---- WSC273 set-valued sieve (number + gender-lexicon); abstains to the full candidate set otherwise
if not guard("wsc"):
    import pyarrow.parquet as pq
    numc = defaultdict(set)
    for p in tr_paths:
        for line in open(p, encoding="utf-8"):
            c = line.rstrip("\n").split("\t")
            if len(c) == 10 and c[0].isdigit() and c[3] in ("NOUN", "PROPN", "PRON"):
                for f in c[5].split("|"):
                    if f.startswith("Number="): numc[c[1].lower()].add(f.split("=", 1)[1])
    FEM = {"she", "her", "hers", "herself"}; MAS = {"he", "him", "his", "himself"}
    FW = {"woman", "girl", "mother", "sister", "daughter", "queen", "mary", "anne", "susan", "lady", "aunt", "grandmother", "wife", "actress", "mrs.", "ms."}
    MW = {"man", "boy", "father", "brother", "son", "king", "john", "paul", "tom", "sam", "uncle", "grandfather", "husband", "actor", "mr."}
    tab = pq.read_table(CACHE / "wsc273" / "test-00000-of-00001.parquet").to_pylist(); sizes = Counter(); dec = cor = 0
    for r in tab:
        keep = {0, 1}; pr = str(r["pronoun"]).lower(); pn = numc.get(pr, set())
        for k, opt in enumerate(r["options"]):
            ws = re.findall(r"\w+", opt.lower()); hn = numc.get(ws[-1], set()) if ws else set()
            if pn and hn and not (pn & hn): keep.discard(k)
            if pr in FEM and ws and ws[-1] in MW: keep.discard(k)
            if pr in MAS and ws and ws[-1] in FW: keep.discard(k)
        sizes[len(keep)] += 1
        if len(keep) == 1: dec += 1; cor += int(next(iter(keep)) == int(r["label"]))
    out["stages"]["WSC273_set_valued_sieve"] = {"items": len(tab), "candidate_set_size_counts": dict(sizes), "decisive": sp(dec, len(tab)), "accuracy_given_decisive": sp(cor, dec),
                                                 "limitation": "number agreement + tiny gender lexicon only; syntax and world knowledge unused; the full set is returned when evidence is insufficient"}; seal()

# ---- SyntaxGym / Marvin-Linzen: parse coverage and margins only
if not guard("external_parse_coverage"):
    cov = {}; allt = []
    for p in sorted((CACHE / "syntaxgym" / "test_suites" / "csv").glob("*.csv")):
        g = defaultdict(list)
        for r in csv.DictReader(open(p, encoding="utf-8")): g[(r["item_number"], r["condition_name"])].append((int(r["region_number"]), r["content"]))
        allt += [" ".join(t for _, t in sorted(v) if t).strip() for v in g.values()]
    res = raw_parse(allt); mg = [r["margin"] for r in res if r["margin"] is not None]
    cov["SyntaxGym"] = {"sentences": len(allt), "complete": sp(sum(r["complete"] for r in res), len(res)), "BEAM_COVERAGE_INCOMPLETE": sum(not r["complete"] for r in res), "mean_margin": statistics.mean(mg) if mg else None}
    ml = [" ".join(x.strip() for x in l.split("/s") if x.strip() and x.strip() not in ("<eos>", "</s>")) for l in (CACHE / "marvin" / "data" / "templates" / "all_test_sents.txt").read_text(encoding="utf-8").splitlines()]
    ml = [x for x in ml if x]; samp = random.Random(1513).sample(ml, 3000); res = raw_parse(samp); mg = [r["margin"] for r in res if r["margin"] is not None]
    cov["MarvinLinzen"] = {"population": f"seeded sample of 3000 of {len(ml)} lines (seed 1513)", "sentences": 3000, "complete": sp(sum(r["complete"] for r in res), 3000), "BEAM_COVERAGE_INCOMPLETE": sum(not r["complete"] for r in res), "mean_margin": statistics.mean(mg) if mg else None}
    cov["status"] = "coverage/margins only; no official LM-surprisal accuracy claimed"; out["stages"]["SyntaxGym_Marvin_parse_coverage"] = cov; seal()

out["stages"]["Luz_10_seam_gauntlet"] = {"status": "UNAVAILABLE_LOCALLY_NOT_TRANSFERRED", "note": "no narrative substitute used"}
pk, free = B.win_mem()
out["resource"] = {"process_cpu_seconds": round(cpu(), 3), "wall_seconds": round(time.time() - W0, 2), "peak_working_set_bytes": pk, "free_ram_bytes_end": free, "cpu_guard_seconds": CPU_GUARD}
out["status"] = "completed" if cpu() <= CPU_GUARD else "completed_with_guard_skips"; seal()
print(json.dumps({"status": out["status"], "cpu": out["resource"]["process_cpu_seconds"], "stages": list(out["stages"])}, indent=1))
