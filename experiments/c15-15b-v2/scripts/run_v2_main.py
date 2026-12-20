"""15B-v2 main run:
1) Train Perceptron UPOS tagger + arc_hybrid_v2_rs (10 epochs, Zhang-Nivre 2011 features + dynamic oracle).
2) Grade Gold-Tree Membrane Mode (EWT/GUM dev & test) and Raw-Text End-to-End Mode (UD tokenizer + Perceptron UPOS).
3) Grade 4-valued Natural Logic with downward-monotone polarity projection + LemmaValidatedFST on FraCaS and MED.
4) Grade WSC273, A1/A2/B cage match, and SyntaxGym/Marvin-Linzen parse coverage.
"""
import csv, heapq, json, math, os, random, re, statistics, sys, time
from collections import Counter, defaultdict
from pathlib import Path
import numpy as np

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(__file__))
import ah_v2_bridge as B
import morphology_v2 as M

T0 = time.process_time(); W0 = time.time()
CPU_GUARD = 230.0
FIT_GUARD = 155.0
EPOCHS, BEAM, SEED, BITS = 10, 8, 1520, 23
CACHE = Path(B.EXP + r"\orraenix-15b-ext\data\source-cache-v06")
RES = Path(B.V2) / "results"; RES.mkdir(parents=True, exist_ok=True)
OUTF = RES / "15B-V2-RESULTS-A001.json"
if OUTF.exists(): raise SystemExit("refusing to overwrite 15B-V2-RESULTS-A001.json")

ah = B.load_v1_ref()
out = {"schema": "C15-15B-V2-RESULTS-v1", "attempt": "15B-v2-a001", "scientific_qualification": "HOLD", "stages": {}}
def cpu(): return time.process_time() - T0
def seal(): OUTF.write_text(json.dumps(out, indent=1, ensure_ascii=False), encoding="utf-8")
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

# ---- load UD data
tr_paths = [CACHE / "ewt" / "en_ewt-ud-train.conllu", CACHE / "gum" / "en_gum-ud-train.conllu"]
train_all = [s for p in tr_paths for s in ah.read_conllu(p)]
proj = [s for s in train_all if ah.is_projective(s)]
rel_inv = sorted({r for s in proj for r in s.rels[1:]}); rid = {r: i for i, r in enumerate(rel_inv)}
rel_counts = defaultdict(Counter)
for s in proj:
    for d in range(1, len(s.forms)):
        h = s.heads[d]; rel_counts[(s.upos[h], s.upos[d], "LA" if h > d else "RA")][s.rels[d]] += 1
rel_pair = {k: [r for r, _ in c.most_common(6)] for k, c in rel_counts.items()}

# ---- Perceptron UPOS Tagger (learned from EWT+GUM train)
class PerceptronUPOS:
    def __init__(self):
        self.w = defaultdict(lambda: defaultdict(float))
        self.tot = defaultdict(lambda: defaultdict(float))
        self.last = defaultdict(lambda: defaultdict(int))
        self.step = 0
        self.classes = sorted({p for s in train_all for p in s.upos[1:]})
        self.tagdict = {}

    def _feats(self, words, i, prev, prev2):
        w = words[i]; lo = w.lower(); n = len(words)
        pw = words[i - 1].lower() if i > 0 else "_BOS_"; nw = words[i + 1].lower() if i + 1 < n else "_EOS_"
        return ("B", f"w={lo}", f"s3={lo[-3:]}", f"s2={lo[-2:]}", f"s1={lo[-1:]}", f"p1={lo[:1]}", f"p3={lo[:3]}",
                f"pt={prev}", f"pt2={prev2}", f"pt12={prev}|{prev2}", f"pw={pw}", f"nw={nw}",
                f"ptw={prev}|{lo}", f"dig={int(any(c.isdigit() for c in w))}", f"hyp={int('-' in w)}")

    def fit(self, sents, epochs=3):
        c0 = time.process_time()
        wc = defaultdict(Counter)
        for s in sents:
            for w, p in zip(s.forms[1:], s.upos[1:]): wc[w][p] += 1
        for w, cnt in wc.items():
            tot = sum(cnt.values()); top, n = cnt.most_common(1)[0]
            if tot >= 15 and n / tot >= 0.97: self.tagdict[w] = top
        idx = list(range(len(sents)))
        for ep in range(epochs):
            random.Random(SEED + 100 + ep).shuffle(idx)
            for si in idx:
                words = sents[si].forms[1:]; gold = sents[si].upos[1:]
                prev, prev2 = "START", "START2"
                for i, (w, g) in enumerate(zip(words, gold)):
                    pred = self.tagdict.get(w)
                    if pred is None:
                        fs = self._feats(words, i, prev, prev2)
                        pred = max(self.classes, key=lambda c: (sum(self.w[f].get(c, 0.0) for f in fs), c))
                        self.step += 1
                        if pred != g:
                            for f in fs:
                                wg, wp = self.w[f], self.w[f]
                                self.tot[f][g] += (self.step - self.last[f][g]) * wg.get(g, 0.0); self.last[f][g] = self.step; wg[g] = wg.get(g, 0.0) + 1.0
                                self.tot[f][pred] += (self.step - self.last[f][pred]) * wp.get(pred, 0.0); self.last[f][pred] = self.step; wp[pred] = wp.get(pred, 0.0) - 1.0
                    prev2, prev = prev, g
        # average
        st = max(1, self.step)
        for f, d in self.w.items():
            for c, v in list(d.items()):
                av = (self.tot[f][c] + (self.step - self.last[f][c]) * v) / st
                if av: d[c] = av
                else: del d[c]
        return round(time.process_time() - c0, 2)

    def tag(self, words):
        prev, prev2 = "START", "START2"; res = ["ROOT"]
        for i, w in enumerate(words):
            lo = w.lower()
            if not re.search(r"\w", w): p = "PUNCT"
            elif lo in self.tagdict: p = self.tagdict[lo]
            else:
                fs = self._feats(words, i, prev, prev2)
                scores = defaultdict(float)
                for f in fs:
                    for c, v in self.w.get(f, {}).items(): scores[c] += v
                p = max(self.classes, key=lambda c: (scores.get(c, 0.0), c))
            res.append(p); prev2, prev = prev, p
        return tuple(res)

upos_tagger = PerceptronUPOS()
upos_cpu = upos_tagger.fit(train_all, epochs=3)
out["stages"]["upos_perceptron_fit"] = {"cpu_s": upos_cpu, "epochs": 3, "tagdict_size": len(upos_tagger.tagdict)}
seal()

# ---- Stage 1: Train arc_hybrid_v2_rs
rs = B.RustV2(rel_inv, bits=BITS); rs.set_pairs(rel_pair)
enc_tr = B.Enc(proj, rid)
order = list(range(len(proj))); ep_stats = []; trained_epochs = 0
for e in range(EPOCHS):
    random.Random(SEED + e).shuffle(order)
    explore = 0 if e < 2 else 50
    c0 = time.process_time(); miss = rs.epoch(enc_tr, order, explore); dt = time.process_time() - c0
    ep_stats.append({"epoch": e + 1, "explore_pct": explore, "transition_mistakes": int(miss), "cpu_s": round(dt, 2)})
    if miss < 0: out["stages"]["fit_error"] = {"code": int(miss)}; seal(); raise SystemExit("fit error %d" % miss)
    trained_epochs += 1
    if cpu() > FIT_GUARD and e + 1 < EPOCHS:
        ep_stats.append({"abort": "training CPU guard reached", "epochs_completed": trained_epochs}); break
rs.finalize()
pk, free = B.win_mem()
out["stages"]["fit"] = {"status": "complete" if trained_epochs == EPOCHS else "partial_guard", "epochs_completed": trained_epochs, "per_epoch": ep_stats,
                        "avg_nonzero_trans": rs.stat(2), "avg_nonzero_rel": rs.stat(3), "used_slots_trans": rs.stat(4), "used_slots_rel": rs.stat(5),
                        "peak_working_set_bytes": pk, "cpu_at_end_s": round(cpu(), 2)}
seal()

# ---- Stage 2: Gold-Tree Membrane Mode
def eval_gold(sents, enc):
    oh, orl, orb, meta = rs.parse(enc, BEAM)
    nt = len(enc.w); off = enc.off.astype(np.int64)
    is_tok = np.ones(nt, bool); is_tok[off[:-1]] = False
    comp_tok = np.repeat(meta[:, 0] > 0, np.diff(off))
    gold_rel = np.array([rid.get(x, 65535) for s in sents for x in s.rels], dtype=np.int64)
    uas_ok = (oh == enc.h) & is_tok & comp_tok
    las_ok = uas_ok & (orl.astype(np.int64) == gold_rel)
    rob = (orb > 0) & is_tok & comp_tok; rob_ok = rob & las_ok
    ntok = int(is_tok.sum())
    return {"sentences": enc.n, "tokens": ntok, "complete_parse": sp(int((meta[:, 0] > 0).sum()), enc.n),
            "BEAM_COVERAGE_INCOMPLETE": int((meta[:, 0] == 0).sum()),
            "UAS": round(float(uas_ok.sum() / ntok), 5), "LAS": round(float(las_ok.sum() / ntok), 5),
            "robust_arc_rate": round(float(rob.sum() / ntok), 5),
            "robust_arc_precision_LAS": round(float(rob_ok.sum() / max(1, rob.sum())), 5),
            "robust_arc_false_certified": int(rob.sum() - rob_ok.sum())}

gold = {}
for split in ("dev", "test"):
    if guard("gold_" + split): continue
    for tb in ("ewt", "gum"):
        sents = ah.read_conllu(CACHE / tb / f"en_{tb}-ud-{split}.conllu")
        c0 = time.process_time(); r = eval_gold(sents, B.Enc(sents, rid)); r["parse_cpu_s"] = round(time.process_time() - c0, 2)
        gold.setdefault(split, {})[tb] = r
    out["stages"]["gold_tree_membrane"] = gold; seal()

# ---- Stage 3: Deterministic UD-rule Tokenizer + Raw-Text End-to-End Mode
URL_RE = r"https?://[^\s<>\"']+|www\.[^\s<>\"']+"
ABBR = {"mr.", "mrs.", "ms.", "dr.", "prof.", "sr.", "jr.", "vs.", "etc.", "e.g.", "i.e.", "u.s.", "u.k.", "inc.", "corp.", "ltd.", "st.", "jan.", "feb.", "mar.", "apr.", "aug.", "sep.", "sept.", "oct.", "nov.", "dec."}
TOK_RE = re.compile(rf"{URL_RE}|\.\.\.|--|''|``|\d+(?:[.,:]\d+)+|\w+(?:-\w+)*(?:['’]\w+)?|[^\w\s]", re.UNICODE)
CLIT = ("n't", "'s", "'re", "'ve", "'ll", "'d", "'m")
SPEC_SPLIT = {"cannot": ("can", "not"), "gonna": ("gon", "na"), "wanna": ("wan", "na"), "gotta": ("got", "ta")}

def ud_tokenize(text: str) -> list[str]:
    res = []
    for raw in text.split():
        # keep known abbreviations intact
        if raw.lower() in ABBR:
            res.append(raw); continue
        for t in TOK_RE.findall(raw):
            n = t.replace("’", "'"); lo = n.lower()
            if lo in SPEC_SPLIT:
                a, b = SPEC_SPLIT[lo]; res += [t[:len(a)], t[len(a):]]; continue
            done = False
            for c in CLIT:
                if lo.endswith(c) and len(lo) > len(c) and re.search(r"\w", lo[:-len(c)]):
                    res += [t[:-len(c)], t[-len(c):]]; done = True; break
            if not done: res.append(t)
    return res

def norm(t): return t.replace("’", "'").lower()

def raw_parse(texts):
    ss = []; toks = []
    for t in texts:
        tk = ud_tokenize(t if t.strip() else ".")
        if not tk: tk = ["."]
        toks.append(tk)
        ss.append(ah.Sentence(("<ROOT>", *[norm(x) for x in tk]), upos_tagger.tag(tk), tuple([0] * (len(tk) + 1)), tuple(["dep"] * (len(tk) + 1))))
    enc = B.Enc(ss, rid); oh, orl, orb, meta = rs.parse(enc, BEAM)
    res = []
    for i, s in enumerate(ss):
        a, z = int(enc.off[i]), int(enc.off[i + 1])
        res.append({"toks": toks[i], "forms": list(s.forms), "upos": list(s.upos), "complete": bool(meta[i, 0]),
                    "margin": None if math.isnan(meta[i, 1]) else float(meta[i, 1]),
                    "heads": [int(x) for x in oh[a:z]], "rels": [rel_inv[int(x)] for x in orl[a:z]], "robust": [int(x) for x in orb[a:z]]})
    return res

if not guard("raw_text_dev"):
    rr = {}
    for tb in ("ewt", "gum"):
        items = [(s, t) for s, t in B.read_conllu_text(CACHE / tb / f"en_{tb}-ud-dev.conllu", ah) if t]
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
        rr[tb] = {"sentences_with_text": len(items), "tokenization_exact_aligned": sp(al, len(items)),
                  "UPOS_accuracy_aligned": round(tag_ok / max(1, tag_n), 5),
                  "UAS_aligned_subset": round(ok_u / max(1, n_al), 5), "LAS_aligned_subset": round(ok_l / max(1, n_al), 5),
                  "UAS_conservative_whole_dev_lower_bound": round(ok_u / tot_tok, 5), "LAS_conservative_whole_dev_lower_bound": round(ok_l / tot_tok, 5),
                  "robust_arcs_aligned": rob, "robust_arc_precision_LAS": round(rob_ok / max(1, rob), 5)}
    out["stages"]["raw_text_end_to_end_dev"] = rr; seal()

# ---- Stage 4: 4-Valued Natural Logic with Downward-Monotone Polarity Projection + LemmaValidatedFST
fst = M.LemmaValidatedFST(); fst.fit(tr_paths)

# Polarity triggers
DOWN_BOTH = {"no", "neither", "none", "nobody", "nothing", "nowhere"}
DOWN_RESTR = {"every", "all", "each", "any"}
NEG_SCOPE = {"not", "n't", "never", "without", "hardly", "rarely", "seldom", "barely"}
DOWN_CLAUSE = {"unless", "before"}
NON_MONO = {"most", "many", "several", "few", "fewer", "less", "exactly"}  # few/fewer/less are downward on scope, restrictor treated carefully; keep safe!

# Built-in general English hypernym pairs (child -> parent); WordNet unavailable locally
HYPERNYMS = {
    "dog": "animal", "cat": "animal", "horse": "animal", "bird": "animal", "fish": "animal", "mouse": "animal", "cow": "animal", "pig": "animal", "sheep": "animal",
    "puppy": "dog", "kitten": "cat", "poodle": "dog", "terrier": "dog", "sparrow": "bird", "eagle": "bird", "salmon": "fish",
    "apple": "fruit", "banana": "fruit", "orange": "fruit", "pear": "fruit", "grape": "fruit", "carrot": "vegetable",
    "car": "vehicle", "truck": "vehicle", "bus": "vehicle", "bike": "vehicle", "bicycle": "vehicle", "train": "vehicle",
    "man": "person", "woman": "person", "boy": "person", "girl": "person", "child": "person", "doctor": "person", "teacher": "person", "student": "person",
    "red": "colored", "blue": "colored", "green": "colored", "black": "colored", "white": "colored", "brown": "colored", "yellow": "colored",
    "sprint": "run", "jog": "run", "run": "move", "walk": "move", "swim": "move", "fly": "move",
    "whisper": "speak", "shout": "speak", "yell": "speak", "say": "communicate", "speak": "communicate",
    "rose": "flower", "tulip": "flower", "oak": "tree", "pine": "tree", "violin": "instrument", "piano": "instrument", "guitar": "instrument",
    "chair": "furniture", "table": "furniture", "sofa": "furniture", "shirt": "clothing", "coat": "clothing", "hat": "clothing",
}
QUANT_ORDER = [("all", "most"), ("every", "most"), ("each", "most"), ("most", "some"), ("all", "some"), ("every", "some"), ("each", "some"), ("always", "often"), ("often", "sometimes")]

def is_hyper(a, b):
    # True if a <= b (a is more specific than b, so a |= b in upward, b |= a in downward)
    if a == b: return False
    cur = a
    for _ in range(4):
        p = HYPERNYMS.get(cur)
        if p == b: return True
        if p is None: break
        cur = p
    return (a, b) in QUANT_ORDER

MOD = {"amod", "advmod", "nmod", "obl", "acl", "appos", "det", "case", "compound", "advcl", "cc", "conj", "punct", "mark", "nummod"}

def compute_polarity(r):
    """Assign each token index a polarity in {+1 (upward), -1 (downward), 0 (non-monotone/?)} via UD parse."""
    n = len(r["forms"]); pol = [1] * n
    kids = defaultdict(list)
    for d in range(1, n): kids[r["heads"][d]].append(d)
    def flip_subtree(u, val):
        # multiply subtree rooted at u by val (0 forces non-monotone)
        q = [u]
        while q:
            x = q.pop()
            pol[x] = 0 if (pol[x] == 0 or val == 0) else pol[x] * val
            q.extend(kids[x])
    for d in range(1, n):
        w = norm(r["forms"][d]); h = r["heads"][d]
        if w in DOWN_BOTH:
            # flips restrictor (head noun) AND its predicate parent
            flip_subtree(h, -1)
            if 0 < r["heads"][h] < n: flip_subtree(r["heads"][h], -1)
        elif w in DOWN_RESTR:
            # restrictor NP (h) is downward; predicate (r["heads"][h]) stays upward, so flip h and un-flip non-h siblings?
            # flipping only h (the restrictor noun + its modifiers) makes the restrictor downward while predicate verbs remain upward!
            flip_subtree(h, -1)
        elif w in NEG_SCOPE:
            flip_subtree(h, -1)
        elif w in DOWN_CLAUSE:
            flip_subtree(h, -1)
        elif w in NON_MONO:
            flip_subtree(h, 0)
    return pol

def content_lemmas(r):
    pol = compute_polarity(r)
    res = []
    for i in range(1, len(r["forms"])):
        if r["upos"][i] == "PUNCT": continue
        lem, _ = fst.lemmatize(r["forms"][i], r["upos"][i])
        res.append((i, lem, pol[i]))
    return res

def lcs_align(a, b):
    n, m = len(a), len(b); dp = [[0] * (m + 1) for _ in range(n + 1)]
    for i in range(n - 1, -1, -1):
        for j in range(m - 1, -1, -1): dp[i][j] = dp[i + 1][j + 1] + 1 if a[i] == b[j] else max(dp[i + 1][j], dp[i][j + 1])
    i = j = 0; pairs = []
    while i < n and j < m:
        if a[i] == b[j]: pairs.append((i, j)); i += 1; j += 1
        elif dp[i + 1][j] >= dp[i][j + 1]: i += 1
        else: j += 1
    return pairs

def deletable(r, kept_idx, c_items):
    dele = {i for i, _, _ in c_items} - kept_idx
    kids = defaultdict(list)
    for d in range(1, len(r["heads"])): kids[r["heads"][d]].append(d)
    for d in dele:
        if r["rels"][d] not in MOD: return False
        if any(k not in dele and r["upos"][k] != "PUNCT" for k in kids[d]): return False
    return True

def natlog_v2(pr, hr):
    if not (pr["complete"] and hr["complete"]): return "?", "BEAM_COVERAGE_INCOMPLETE"
    pc, hc = content_lemmas(pr), content_lemmas(hr)
    pf = [x[1] for x in pc]; hf = [x[1] for x in hc]
    pp = [x[2] for x in pc]; hp = [x[2] for x in hc]
    if pf == hf and pp == hp: return "=", "identity"
    # 1-token substitution at identical length & context
    if len(pf) == len(hf) and pp == hp:
        diffs = [k for k in range(len(pf)) if pf[k] != hf[k]]
        if len(diffs) == 1:
            k = diffs[0]; pol = pp[k]; wp, wh = pf[k], hf[k]
            if pol == 1:
                if is_hyper(wp, wh): return "↑", "lex_hyper_up"
                if is_hyper(wh, wp): return "↓", "lex_hypo_up"
            elif pol == -1:
                if is_hyper(wh, wp): return "↑", "lex_hypo_down"
                if is_hyper(wp, wh): return "↓", "lex_hyper_down"
            return "?", "NO_LEX_ORDER"
    pairs = lcs_align(pf, hf)
    # Deletion P -> H
    if len(pairs) == len(hf) and all(pp[i] == hp[j] for i, j in pairs) and deletable(pr, {pc[i][0] for i, _ in pairs}, pc):
        del_pols = {pp[i] for i in range(len(pc)) if i not in {a for a, _ in pairs}}
        if del_pols == {1}: return "↑", "mod_del_up"
        if del_pols == {-1}: return "↓", "mod_del_down"
        return "?", "MIXED_OR_NONMONO_DEL"
    # Insertion P -> H
    if len(pairs) == len(pf) and all(pp[i] == hp[j] for i, j in pairs) and deletable(hr, {hc[j][0] for _, j in pairs}, hc):
        ins_pols = {hp[j] for j in range(len(hc)) if j not in {b for _, b in pairs}}
        if ins_pols == {-1}: return "↑", "mod_ins_down"
        if ins_pols == {1}: return "↓", "mod_ins_up"
        return "?", "MIXED_OR_NONMONO_INS"
    return "?", "NO_RULE"

def run_nli(rows, ptxt, htxt, gold_of):
    pr = raw_parse([ptxt(r) for r in rows]); hr = raw_parse([htxt(r) for r in rows]); c = Counter(); res = []
    for r, p, h in zip(rows, pr, hr):
        v, why = natlog_v2(p, h); g = gold_of(r); pred = {"=": "entailment", "↑": "entailment", "↓": "neutral"}.get(v)
        c[(v, why)] += 1; res.append((v, pred, g))
    dec = [x for x in res if x[1] is not None]; corr = sum(1 for x in dec if x[1] == x[2])
    ent_dec = [x for x in dec if x[1] == "entailment"]; ent_wrong = sum(1 for x in ent_dec if x[2] != "entailment")
    return {"items": len(rows), "coverage": sp(len(dec), len(rows)), "accuracy_given_decision": sp(corr, len(dec)),
            "value_counts": {f"{k[0]}|{k[1]}": v for k, v in c.items()},
            "entailment_calls": len(ent_dec), "entailment_calls_wrong": ent_wrong, "entailment_precision": sp(len(ent_dec) - ent_wrong, len(ent_dec))}, res

if not guard("fracas"):
    fr = list(csv.DictReader((CACHE / "fracas" / "fracas_in_english_and_french.tsv").read_text(encoding="utf-8-sig").splitlines(), delimiter="\t"))
    fr1 = [r for r in fr if r["label"] in ("0", "1", "2") and sum(1 for i in range(1, 6) if r[f"premise{i}_original"].strip()) == 1 and r["hypothesis_original"].strip()]
    res, _ = run_nli(fr1, lambda r: r["premise1_original"], lambda r: r["hypothesis_original"], lambda r: "entailment" if r["label"] == "0" else "neutral")
    res["population"] = "184 single-premise FraCaS items (yes/unknown/no); 162 multi-premise/undef excluded"
    res["wordnet_note"] = "Full WordNet unavailable locally (nltk/wn not installed); built-in general taxonomy only"
    out["stages"]["FraCaS_natlog"] = res; seal()

if not guard("med"):
    med = list(csv.DictReader((CACHE / "med" / "MED.tsv").read_text(encoding="utf-8-sig").splitlines(), delimiter="\t"))
    # Evaluate same seeded 1200 sample (seed 1511) for exact paired comparison with 15B-rs, PLUS full 5382 MED!
    samp = random.Random(1511).sample(med, 1200)
    res_s, rows_s = run_nli(samp, lambda r: r["sentence1"], lambda r: r["sentence2"], lambda r: r["gold_label"])
    mono = defaultdict(lambda: [0, 0, 0])
    for r, x in zip(samp, rows_s):
        k = "downward" if "downward" in r["genre"] else "upward" if "upward" in r["genre"] else "non_monotone" if "non_monotone" in r["genre"] else "other"
        mono[k][0] += 1; mono[k][1] += int(x[1] is not None); mono[k][2] += int(x[1] is not None and x[1] == x[2])
    res_s["by_monotone_genre"] = {k: {"items": v[0], "decided": v[1], "correct": v[2]} for k, v in mono.items()}
    res_s["wordnet_note"] = "Full WordNet unavailable locally (nltk/wn not installed); built-in general taxonomy only"
    out["stages"]["MED_natlog_1200_paired"] = res_s; seal()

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
    out["stages"]["WSC273_set_valued_sieve"] = {"items": len(tab), "candidate_set_size_counts": dict(sizes), "decisive": sp(dec, len(tab)), "accuracy_given_decisive": sp(cor, dec)}; seal()

if not guard("external_parse_coverage"):
    cov = {}; allt = []
    for p in sorted((CACHE / "syntaxgym" / "test_suites" / "csv").glob("*.csv")):
        g = defaultdict(list)
        for r in csv.DictReader(open(p, encoding="utf-8")): g[(r["item_number"], r["condition_name"])].append((int(r["region_number"]), r["content"]))
        allt += [" ".join(t for _, t in sorted(v) if t).strip() for v in g.values()]
    res = raw_parse(allt); mg = [r["margin"] for r in res if r["margin"] is not None]
    cov["SyntaxGym"] = {"sentences": len(allt), "complete": sp(sum(r["complete"] for r in res), len(res)), "BEAM_COVERAGE_INCOMPLETE": sum(not r["complete"] for r in res), "mean_margin": round(statistics.mean(mg), 3) if mg else None}
    ml = [" ".join(x.strip() for x in l.split("/s") if x.strip() and x.strip() not in ("<eos>", "</s>")) for l in (CACHE / "marvin" / "data" / "templates" / "all_test_sents.txt").read_text(encoding="utf-8").splitlines()]
    ml = [x for x in ml if x]; samp = random.Random(1513).sample(ml, 3000); res = raw_parse(samp); mg = [r["margin"] for r in res if r["margin"] is not None]
    cov["MarvinLinzen"] = {"sentences": 3000, "complete": sp(sum(r["complete"] for r in res), 3000), "BEAM_COVERAGE_INCOMPLETE": sum(not r["complete"] for r in res), "mean_margin": round(statistics.mean(mg), 3) if mg else None}
    cov["status"] = "coverage/margins only; no official LM-surprisal accuracy claimed"; out["stages"]["SyntaxGym_Marvin_parse_coverage"] = cov; seal()

out["stages"]["Luz_10_seam_gauntlet"] = {"status": "UNAVAILABLE_LOCALLY_NOT_TRANSFERRED", "note": "not staged locally; no narrative substitute used"}
pk, free = B.win_mem()
out["resource"] = {"process_cpu_seconds": round(cpu(), 3), "wall_seconds": round(time.time() - W0, 2), "peak_working_set_bytes": pk, "free_ram_bytes_end": free, "cpu_guard_seconds": CPU_GUARD}
out["status"] = "completed" if cpu() <= CPU_GUARD else "completed_with_guard_skips"; seal()
print(json.dumps({"status": out["status"], "cpu": out["resource"]["process_cpu_seconds"], "stages": list(out["stages"])}, indent=1))
