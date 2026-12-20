"""Gate R4-K3 driver for syve-resolve a022.

Builds packets that carry runtime-observable fields only (title/sig/path/body text,
attachment_bytes, query text, budgets), runs the Odin bench, and grades the emitted
rankings / diagnostics / assemblies against qrels and witness sets that ONLY this
script reads. Raw bench stdout is kept on D: (outside the Kammi-watched experiments tree);
compact graded results go to ../results/K3-*.json.
"""
from pathlib import Path
import hashlib, json, re, subprocess, sys, tempfile
import numpy as np

BASE = Path(__file__).resolve().parents[1]
EXP = BASE.parents[1] / 'experiments'
BIN = Path('D:/genesis-odin-syve-resolve-a022/bin/main.exe')
RAW = Path('D:/genesis-odin-syve-resolve-a022/raw')
SEED = 0x2202B00757A92026
RESAMPLES = 10_000
ARMS = {0: 'R4-0', 2: 'R4-R', 3: 'R4-R-Always', 4: 'R4-R-WholeDoc', 5: 'R4-Full'}
STATES = {0: 'INSUFFICIENT', 1: 'SUFFICIENT', 2: 'PARTIAL_GAP'}
PROFILES = {0: 'R2_E_ZFBXQ_RIDF', 1: 'R2_B_OLXQ'}
DEFAULT_BUDGET = [24, 32768, 1500]


def read(p):
    return json.loads(Path(p).read_bytes())


def sha(b):
    return hashlib.sha256(b).hexdigest()


def run_bench(name, docs, queries, attach=None, budget=None, ring3=True):
    RAW.mkdir(parents=True, exist_ok=True)
    pkt = dict(mode='real', docs=docs, attach=attach or [0] * len(docs), queries=queries,
               budget=budget or DEFAULT_BUDGET, ring3=ring3, n=len(docs), reps=1, seed=0, gs=[])
    data = json.dumps(pkt, ensure_ascii=False).encode('utf8')
    with tempfile.TemporaryDirectory(dir=RAW) as td:
        path = Path(td) / 'packet.json'
        path.write_bytes(data)
        res = subprocess.run([str(BIN), str(path)], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if res.returncode != 0:
        sys.stderr.write(res.stderr.decode('utf8', 'replace'))
        raise SystemExit(f'{name}: bench failed rc={res.returncode}')
    out = res.stdout
    (RAW / f'{name}.txt').write_bytes(out)
    return parse(out.decode('utf8')), dict(packet_sha256=sha(data), raw_sha256=sha(out), raw_bytes=len(out))


def parse(text):
    meta, diag, rank, asm = {}, {}, {}, {}
    for line in text.splitlines():
        f = line.split()
        if not f:
            continue
        if f[0] == 'meta':
            meta[int(f[1])] = dict(bytes=int(f[2]), tokens=int(f[3]), attach=int(f[4]), qd=int(f[5]))
        elif f[0] == 'diag':
            qi, p = int(f[1]), int(f[2])
            v = list(map(float, f[5:13]))
            diag[qi, p] = dict(state=int(f[3]), hits=int(f[4]), s_vis_hat=v[0], c_full=v[1], u_rare=v[2], delta_12=v[3],
                               clarity_1=v[4], top2_c_full=v[5], u_oov=v[6], m_vis=v[7], vis=int(f[13]), oov=int(f[14]))
        elif f[0] == 'rank':
            qi, p, arm = int(f[1]), int(f[2]), int(f[3])
            rank[qi, p, arm] = dict(pass2=int(f[4]), tie_clusters=int(f[5]), tie_inv=int(f[6]), suppressed=int(f[7]),
                                    abstained=int(f[8]), reordered=int(f[9]), rm3_terms=int(f[10]), anchored=int(f[11]),
                                    new_cands=int(f[12]), ids=list(map(int, f[13:])))
        elif f[0] == 'asm':
            qi, p, src, var = map(int, f[1:5])
            asm[qi, p, src, var] = dict(count=int(f[5]), stopped=int(f[6]), ids=list(map(int, f[7:])))
    return dict(meta=meta, diag=diag, rank=rank, asm=asm)


# ── metrics ────────────────────────────────────────────────────────────────────

def dcg(gs):
    return sum((2 ** g - 1) / np.log2(i + 2) for i, g in enumerate(gs))


def rank_metrics(ids, rel, k=10):
    top = ids[:k]
    ideal = dcg(sorted(rel.values(), reverse=True)[:k])
    nd = dcg([rel.get(d, 0) for d in top]) / ideal if ideal else 0.0
    found = sum(1 for d in top if rel.get(d, 0) > 0)
    rec = found / max(1, sum(1 for g in rel.values() if g > 0))
    mrr = next((1.0 / (i + 1) for i, d in enumerate(top) if rel.get(d, 0) > 0), 0.0)
    return nd, rec, mrr


def boot(diff, seed=SEED):
    diff = np.asarray(diff, dtype=float)
    n = len(diff)
    if n == 0:
        return [0.0, 0.0, 0.0]
    idx = np.random.default_rng(seed).integers(n, size=(RESAMPLES, n))
    m = diff[idx].mean(1)
    return [float(diff.mean()), float(np.quantile(m, .025)), float(np.quantile(m, .975))]


def wtl(a, b):
    d = np.asarray(a) - np.asarray(b)
    return [int((d > 1e-9).sum()), int((abs(d) <= 1e-9).sum()), int((d < -1e-9).sum())]


def auroc(pos, neg):
    pos, neg = np.asarray(pos, float), np.asarray(neg, float)
    if len(pos) == 0 or len(neg) == 0:
        return None
    gt = (pos[:, None] > neg[None, :]).mean()
    eq = (pos[:, None] == neg[None, :]).mean()
    return float(gt + 0.5 * eq)


def auroc_ci(pos, neg):
    pos, neg = np.asarray(pos, float), np.asarray(neg, float)
    rng = np.random.default_rng(SEED)
    vals = []
    for _ in range(2000 if len(pos) * len(neg) > 20000 else RESAMPLES):
        vals.append(auroc(pos[rng.integers(len(pos), size=len(pos))], neg[rng.integers(len(neg), size=len(neg))]))
    return [auroc(pos, neg), float(np.quantile(vals, .025)), float(np.quantile(vals, .975))]


def ranking_report(parsed, rels, qids, profile):
    """rels: list (by query index) of {doc_idx: grade}; qids: query indices to grade."""
    per = {}
    for arm in ARMS:
        per[arm] = np.array([rank_metrics(parsed['rank'][qi, profile, arm]['ids'], rels[qi]) for qi in qids])
    out = dict(n=len(qids), arms={}, comparisons={})
    for arm, name in ARMS.items():
        m = per[arm]
        p2 = [parsed['rank'][qi, profile, arm]['pass2'] for qi in qids]
        out['arms'][name] = dict(ndcg10=float(m[:, 0].mean()), recall10=float(m[:, 1].mean()), mrr10=float(m[:, 2].mean()),
                                 pct_pass2=float(np.mean(p2)) * 100)
    for a, b in [(2, 0), (2, 3), (2, 4), (3, 0), (4, 0), (5, 0)]:
        ma, mb = per[a], per[b]
        out['comparisons'][f'{ARMS[a]} vs {ARMS[b]}'] = dict(
            ndcg10=boot(ma[:, 0] - mb[:, 0]), recall10=boot(ma[:, 1] - mb[:, 1]), mrr10=boot(ma[:, 2] - mb[:, 2]),
            wtl_ndcg10=wtl(ma[:, 0], mb[:, 0]))
    states = [parsed['diag'][qi, profile]['state'] for qi in qids]
    out['router'] = {STATES[s]: states.count(s) for s in STATES}
    # SUFFICIENT no-regression check for R4-Full
    suff = [i for i, qi in enumerate(qids) if parsed['diag'][qi, profile]['state'] == 1]
    out['sufficient_full_regressions'] = int(sum(per[5][i, 0] < per[0][i, 0] - 1e-9 for i in suff))
    out['sufficient_n'] = len(suff)
    out['tie'] = dict(clusters=int(sum(parsed['rank'][qi, profile, 5]['tie_clusters'] for qi in qids)),
                      invocations=int(sum(parsed['rank'][qi, profile, 5]['tie_inv'] for qi in qids)),
                      suppressed=int(sum(parsed['rank'][qi, profile, 5]['suppressed'] for qi in qids)),
                      reordered=int(sum(parsed['rank'][qi, profile, 5]['reordered'] for qi in qids)))
    out['rm3'] = dict(anchored_docs=int(sum(parsed['rank'][qi, profile, 2]['anchored'] for qi in qids)),
                      wholedoc_runs=int(sum(parsed['rank'][qi, profile, 4]['pass2'] for qi in qids)))
    return out


# ── assembly ──────────────────────────────────────────────────────────────────

def within(sel, meta, budget, atomic):
    b = sum(meta[d]['bytes'] + (meta[d]['attach'] if atomic else 0) for d in sel)
    t = sum(meta[d]['tokens'] for d in sel)
    return len(sel) <= budget[0] and b <= budget[1] and t <= budget[2], b


def asm_metrics(sel, meta, budget, atomic, alts, rel_any):
    ok, b = within(sel, meta, budget, atomic)
    s = set(sel)
    witness = set()
    complete = False
    for alt in alts:
        witness |= {w for w, _ in alt}
        if all(w in s and (atomic or not ra) for w, ra in alt):
            complete = True
    stranded = 0
    if not atomic:
        for alt in alts:
            stranded += sum(1 for w, ra in alt if ra and w in s)
    irr_att = sum(meta[d]['attach'] for d in sel if d not in witness and d not in rel_any) if atomic else 0
    return dict(complete=float(complete and ok), relevant=float(sum(1 for d in sel if d in rel_any)), items=float(len(sel)),
                bytes=float(b), stranded=float(stranded), irr_att=float(irr_att), over_budget=float(not ok))


def controls(ranked, meta, budget, atomic, r4a_sel):
    topk = ranked[:10]
    same_item = ranked[:len(r4a_sel)]
    _, r4_bytes = within(r4a_sel, meta, budget, atomic)
    same_byte, acc = [], 0
    for d in ranked:
        c = meta[d]['bytes'] + (meta[d]['attach'] if atomic else 0)
        if acc + c > r4_bytes:
            break
        same_byte.append(d)
        acc += c
    pack, bb, tt = [], 0, 0
    for d in ranked[:32]:
        c = meta[d]['bytes'] + (meta[d]['attach'] if atomic else 0)
        if len(pack) < budget[0] and bb + c <= budget[1] and tt + meta[d]['tokens'] <= budget[2]:
            pack.append(d)
            bb += c
            tt += meta[d]['tokens']
    return dict(TopK10=topk, SameItem=same_item, SameByte=same_byte, RankPack=pack)


def assembly_report(parsed, alts_list, rel_list, qids, profile, budget, watch=None):
    out = dict(n=len(qids), variants={})
    meta = parsed['meta']
    for atomic in (True, False):
        var_fixed = 0 if atomic else 1
        var_adapt = 2 if atomic else 3
        rows = {k: [] for k in ('R4-A', 'R4-A-Adaptive', 'TopK10', 'SameItem', 'SameByte', 'RankPack')}
        per_query = {}
        for qi in qids:
            ranked = parsed['rank'][qi, profile, 0]['ids']
            fixed = parsed['asm'][qi, profile, 0, var_fixed]['ids']
            adapt = parsed['asm'][qi, profile, 0, var_adapt]['ids']
            ctr = controls(ranked, meta, budget, atomic, fixed)
            sels = dict(**{'R4-A': fixed, 'R4-A-Adaptive': adapt}, **ctr)
            for k, sel in sels.items():
                rows[k].append(asm_metrics(sel, meta, budget, atomic, alts_list[qi], rel_list[qi]))
            if watch and qi in watch:
                per_query[watch[qi]] = {k: rows[k][-1]['complete'] for k in rows}
        summ = {k: {m: float(np.mean([r[m] for r in v])) for m in v[0]} if v else {} for k, v in rows.items()}
        cmp = {}
        for ctrl in ('TopK10', 'SameItem', 'SameByte', 'RankPack'):
            for cand in ('R4-A', 'R4-A-Adaptive'):
                a = [r['complete'] for r in rows[cand]]
                b = [r['complete'] for r in rows[ctrl]]
                ra = [r['relevant'] for r in rows[cand]]
                rb = [r['relevant'] for r in rows[ctrl]]
                cmp[f'{cand} vs {ctrl}'] = dict(complete=boot(np.array(a) - np.array(b)), relevant=boot(np.array(ra) - np.array(rb)), wtl_complete=wtl(a, b))
        out['variants']['atomic' if atomic else 'nonatomic'] = dict(summary=summ, comparisons=cmp, watch=per_query)
    return out


def diag_rows(parsed, qids, profile):
    return [parsed['diag'][qi, profile] for qi in qids]


# ── datasets ──────────────────────────────────────────────────────────────────

def tok(s):
    return re.findall(r'[a-z0-9_]+(?:-[a-z0-9_]+)*', s.lower())


def load_qrels_dataset(name):
    ne = EXP / 'neon-standalone/instrument'
    g = EXP / 'genesis-gen-04/gen-engine/gate4-v02'
    if name == 'S01':
        d, q, r = ne / 's01_exhaustive_corpus.json', ne / 's01_exhaustive_queries.json', ne / 's01_exhaustive_qrels_frozen.json'
        qs = read(q)['queries']
        js = read(r)['judgments']
    else:
        d, q, r = g / 'selection_v02/G4V2_CORPUS_V01.json', g / 'questions_v02/QUESTION_SET_R23_FROZEN.json', g / 'judgments_v02/FINAL_QRELS_R23.json'
        qs = read(q)['questions']
        js = read(r)['qrels']
    docs = read(d)['docs']
    ids = {x['doc_id']: i for i, x in enumerate(docs)}
    rel = {}
    for x in js:
        if x['grade'] > 0 and x['doc_id'] in ids:
            a = rel.setdefault(x['query_id'], {})
            j = ids[x['doc_id']]
            a[j] = max(a.get(j, 0), x['grade'])
    return [[x.get('title', ''), '', x.get('origin_path', ''), x['text']] for x in docs], qs, rel


def gen00(label):
    for p in read(EXP / 'genesis-gen-00/data/packet_allowlist_v02.json')['packets']:
        if p['split_label'] == label:
            path = Path(p['path'])
            raw = path.read_bytes()
            assert sha(raw) == p['sha256'], label
            return json.loads(raw)
    raise KeyError(label)


def missing_entity_battery(data):
    df = {}
    for ps in data['passages']:
        for t in set(tok(ps.get('title', '') + ' ' + ps['text'])):
            df[t] = df.get(t, 0) + 1
    vocab = set(df)
    order = sorted(data['queries'], key=lambda q: sha(q['query_id'].encode()))
    out = []
    for q in order:
        ts = tok(q['text'])
        if len(ts) < 2:
            continue
        vis = [t for t in ts if t in df]
        if not vis:
            continue
        target = min(vis, key=lambda t: (df[t], ts.index(t)))
        absent = 'zq' + sha(q['query_id'].encode())[:8] + 'x'
        assert absent not in vocab
        new = re.sub(r'(?i)(?<![a-z0-9_-])' + re.escape(target) + r'(?![a-z0-9_-])', absent, q['text'], count=1)
        if new == q['text']:
            continue
        out.append(dict(query_id='ME_' + q['query_id'], source=q['query_id'], replaced=target, text=new))
        if len(out) == 40:
            break
    assert len(out) == 40
    return out


def main():
    results = {}
    RESULTS = BASE / 'results'
    # 1. S01 and R2.3
    for name in ('S01', 'R23'):
        docs, qs, rel = load_qrels_dataset(name)
        absent = ['Q24', 'Q27', 'Q52', 'Q53'] if name == 'R23' else []
        qs = [x for x in qs if x['query_id'] in rel or x['query_id'] in absent]
        parsed, prov = run_bench(name, docs, [x['query_text'] for x in qs])
        rels = [rel.get(x['query_id'], {}) for x in qs]
        ans = [i for i, x in enumerate(qs) if x['query_id'] in rel and x['query_id'] not in absent]
        res = dict(provenance=prov, ranking={}, assembly={}, diag={})
        alts = [[[(d, False)] for d, g in r.items() if g == max(r.values())] if r else [] for r in rels]
        for p in PROFILES:
            res['ranking'][PROFILES[p]] = ranking_report(parsed, rels, ans, p)
            res['assembly'][PROFILES[p]] = assembly_report(parsed, alts, [set(r) for r in rels], ans, p, DEFAULT_BUDGET)
            res['diag'][PROFILES[p]] = dict(answerable=diag_rows(parsed, ans, p),
                                            absent=diag_rows(parsed, [i for i, x in enumerate(qs) if x['query_id'] in absent], p))
        results[name] = res
        print(name, {k: round(v['ndcg10'], 5) for k, v in res['ranking']['R2_E_ZFBXQ_RIDF']['arms'].items()}, flush=True)

    # 2. GEN-00 graded packets (+ missing-entity battery on diagnostic_ge_v02)
    for label in ('ordinary_dev_v02', 'transfer_dev_v02', 'diagnostic_ge_v02'):
        data = gen00(label)
        ids = {x['id']: i for i, x in enumerate(data['passages'])}
        docs = [[x.get('title', ''), '', '', x['text']] for x in data['passages']]
        attach = [int(x.get('attachment_bytes', 0)) for x in data['passages']]
        budget = [data.get('item_budget', 24), data.get('byte_budget', 32768), data.get('token_budget', 1500)]
        qs = list(data['queries'])
        battery = missing_entity_battery(data) if label == 'diagnostic_ge_v02' else []
        texts = [q['text'] for q in qs] + [b['text'] for b in battery]
        parsed, prov = run_bench(label, docs, texts, attach, budget)
        rels = [{ids[w['passage_id']]: 1 for alt in q['witness_alternatives'] for w in alt} for q in qs]
        alts = [[[(ids[w['passage_id']], bool(w.get('requires_attachment'))) for w in alt] for alt in q['witness_alternatives']] for q in qs]
        qids = list(range(len(qs)))
        watch = None
        if label == 'diagnostic_ge_v02':
            hist = ['fam_v2_ge_comp_1_q7'] + [f'fam_v2_ge_comp_2_q{i}' for i in range(8)]
            watch = {i: q['query_id'] for i, q in enumerate(qs) if q['query_id'] in hist}
        res = dict(provenance=prov, budget=budget, ranking={}, assembly={}, diag={})
        for p in PROFILES:
            res['ranking'][PROFILES[p]] = ranking_report(parsed, rels, qids, p)
            res['assembly'][PROFILES[p]] = assembly_report(parsed, alts, [set(r) for r in rels], qids, p, budget, watch)
            res['diag'][PROFILES[p]] = dict(answerable=diag_rows(parsed, qids, p))
            if battery:
                res['diag'][PROFILES[p]]['missing_entity'] = diag_rows(parsed, list(range(len(qs), len(qs) + 40)), p)
        if battery:
            res['missing_entity_battery'] = battery
        results[label] = res
        print(label, {k: round(v['ndcg10'], 5) for k, v in res['ranking']['R2_E_ZFBXQ_RIDF']['arms'].items()}, flush=True)

    # 3. diag_unobservable (A2-Lex zero-overlap + A2-Neg) and sentinels
    for label in ('diag_unobservable_v02', 'sentinels_v02'):
        data = gen00(label)
        docs = [[x.get('title', ''), '', '', x['text']] for x in data['passages']]
        attach = [int(x.get('attachment_bytes', 0)) for x in data['passages']]
        budget = [data.get('item_budget', 24), data.get('byte_budget', 32768), data.get('token_budget', 1500)]
        qs = data['queries']
        parsed, prov = run_bench(label, docs, [q['text'] for q in qs], attach, budget)
        res = dict(provenance=prov, diag={}, rows=[])
        for p in PROFILES:
            res['diag'][PROFILES[p]] = {}
            for i, q in enumerate(qs):
                key = q.get('cell_id') or q.get('sentinel_role')
                res['diag'][PROFILES[p]].setdefault(key, []).append(parsed['diag'][i, p])
        for i, q in enumerate(qs):
            d = parsed['diag'][i, 0]
            fr = parsed['rank'][i, 0, 5]
            res['rows'].append(dict(query_id=q['query_id'], cell=q.get('cell_id'), role=q.get('sentinel_role'),
                                    expected=q.get('expected_status'), state=STATES[d['state']], abstained=fr['abstained'],
                                    hits=d['hits'], tie_clusters=fr['tie_clusters'], suppressed=fr['suppressed'],
                                    residual='LEXICALLY_INDISTINGUISHABLE_NEGATION_RESIDUAL' if q.get('cell_id') == 'DIAG_CORPUS_INSUFFICIENT_A2' else None))
        results[label] = res
        print(label, [(r['query_id'], r['state']) for r in res['rows'][:4]], flush=True)

    # 4. Non-repeated long-doc fixture (Q_d >= 3)
    lp = EXP / 'genesis-gen-04/gen-engine/fob-v4/bench-dev'
    secs = read(lp / 'LONGPROSE_DEV_V01_SECTIONS.json')['sections']
    groups = [secs[i:i + 3] for i in range(0, len(secs), 3)]
    docs = [['', '', '', '\n\n'.join(s['text'] for s in g)] for g in groups]
    where = {s['section_id']: gi for gi, g in enumerate(groups) for s in g}
    lq = read(lp / 'LONGPROSE_DEV_V01_SMOKE_QUERIES.json')['queries']
    parsed, prov = run_bench('longdoc', docs, [q['text'] for q in lq])
    rels = [{where[q['section_hint']]: 1} if q.get('section_hint') in where else {} for q in lq]
    qids = [i for i, r in enumerate(rels) if r]
    res = dict(provenance=prov, docs=len(docs), long_docs_qd_ge3=sum(1 for m in parsed['meta'].values() if m['qd'] >= 3), ranking={})
    for p in PROFILES:
        res['ranking'][PROFILES[p]] = ranking_report(parsed, rels, qids, p)
    results['longdoc'] = res
    print('longdoc', res['long_docs_qd_ge3'], {k: round(v['ndcg10'], 5) for k, v in res['ranking']['R2_E_ZFBXQ_RIDF']['arms'].items()}, flush=True)

    # 5. R4-D AUROC / confusion
    rd = {}
    for p in PROFILES.values():
        def score(rows, kind):
            return [{0: 2, 2: 1, 1: 0}[r['state']] if kind == 'ord' else 1 - r['c_full'] for r in rows]
        neg = results['R23']['diag'][p]['answerable'] + results['diagnostic_ge_v02']['diag'][p]['answerable']
        comps = dict(R23_absent=results['R23']['diag'][p]['absent'],
                     zero_overlap=results['diag_unobservable_v02']['diag'][p].get('DIAG_ZERO_OVERLAP_UNOBSERVABLE', []),
                     missing_entity=results['diagnostic_ge_v02']['diag'][p]['missing_entity'])
        pos_lex = sum(comps.values(), [])
        neg_rows = results['diag_unobservable_v02']['diag'][p].get('DIAG_CORPUS_INSUFFICIENT_A2', [])
        entry = dict(confusion={}, auroc={})
        def conf(rows):
            return {STATES[s]: sum(1 for r in rows if r['state'] == s) for s in STATES}
        entry['confusion']['answerable_R23+diag_ge'] = conf(neg)
        for k, v in comps.items():
            entry['confusion'][k] = conf(v)
        entry['confusion']['A2_Neg'] = conf(neg_rows)
        for kind in ('ord', 'cfull'):
            entry['auroc'][f'A2_Lex_{kind}'] = auroc_ci(score(pos_lex, kind), score(neg, kind))
            for k, v in comps.items():
                entry['auroc'][f'{k}_{kind}'] = auroc_ci(score(v, kind), score(neg, kind))
            entry['auroc'][f'A2_Neg_{kind}'] = auroc_ci(score(neg_rows, kind), score(neg, kind))
        ans_ins = 0
        ans_n = 0
        for ds in ('S01', 'R23'):
            rows = results[ds]['diag'][p]['answerable']
            ans_ins += sum(1 for r in rows if r['state'] == 0)
            ans_n += len(rows)
        rows = results['diagnostic_ge_v02']['diag'][p]['answerable']
        ans_ins += sum(1 for r in rows if r['state'] == 0)
        ans_n += len(rows)
        entry['answerable_routed_insufficient'] = [ans_ins, ans_n]
        rd[p] = entry
    results['R4-D'] = rd
    print('R4-D', {p: {k: [round(x, 4) for x in v] for k, v in rd[p]['auroc'].items() if k.startswith('A2')} for p in rd}, flush=True)

    for name, res in results.items():
        with (RESULTS / f'K3-{name}.json').open('w') as f:
            json.dump(res, f, separators=(',', ':'))


if __name__ == '__main__':
    main()
