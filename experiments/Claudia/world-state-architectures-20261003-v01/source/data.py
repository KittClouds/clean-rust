"""Typed tensor ABI for BANK-v3-expanded roots.

A root is a SET of typed tokens (facts, declared-complete slots, gates, scheduled observations, goal, policy) whose arguments are
POINTERS to entity indices, a set of candidates (action type + role-named entity pointers) and a set of fact queries. Entity names/ids carry no
information: a model receives per-batch random orthonormal id vectors for the pointers (variable binding must be learned from structure).
Targets: per candidate x 27 primitive clauses a 4-way status {SATISFIED, VIOLATED, UNKNOWN, NOT_APPLICABLE} (-1 = clause impossible for the action type),
per candidate permission, per query status.  Legality is NEVER a model output: it is composed deterministically (compose_legality)."""
import pickle

import numpy as np
import torch

from common import CACHE, STAGES, STATUS_INDEX
from oracle import CLAUSE_IDS, CLAUSE_INDEX, clause_atom, world_index

PREDS = ['AT', 'CONNECTED', 'STATE', 'HOLDS', 'CONTAINS', 'BLOCKED']
ACTION_TYPES = ['MOVE', 'TAKE', 'DROP', 'ACTIVATE', 'DEACTIVATE', 'OPEN', 'CLOSE', 'WAIT', 'TRANSFER']
ROLES = ['agent', 'src', 'dst', 'at', 'obj', 'target', 'source', 'from', 'to']
KINDS = ['FACT', 'SLOT', 'GATE', 'SCHED', 'GOAL', 'POLICY']
# joint label vocabulary: 0-5 predicates | 6 slot-edge-BLOCKED 7 slot-edge-CONNECTED 8 slot-location 9 slot-state | 10 gate 11 sched | 12-20 action types (policy)
LABEL_SLOT = {('edge', 'BLOCKED'): 6, ('edge', 'CONNECTED'): 7, ('location', None): 8, ('state', None): 9}
N_LABELS = 21
AUX = {None: 0, ('openness', 'open'): 1, ('openness', 'closed'): 2, ('activation', 'active'): 3, ('activation', 'inactive'): 4,
       'slot-openness': 5, 'slot-activation': 6}
N_AUX = 7
MAX_ENT = 40
N_CLAUSE = len(CLAUSE_IDS)
CLAUSE_TYPE = np.array([ACTION_TYPES.index(c.split(':')[0]) for c in CLAUSE_IDS])
VARIABLE_CLAUSES = ['DROP:positive:AT:1', 'DROP:positive:STATE:0', 'TAKE:positive:CONTAINS:0', 'TAKE:positive:STATE:0', 'MOVE:positive:STATE:0']
S_SAT, S_VIO, S_UNK, S_NA = 0, 1, 2, 3
FQ_STATUS = {'SATISFIED': 0, 'VIOLATED': 1, 'UNKNOWN': 2}


def eidx(e):
    return int(e[1:])


def tokenize_root(rec):
    """Convert one cached root record to numpy arrays (the model-facing ABI + targets)."""
    i, t = rec['inp'], rec['tgt']
    n_ent = len(i['bindings'])
    assert max(eidx(b['id']) for b in i['bindings']) < MAX_ENT
    toks = []

    def add(kind, label, aux, p=(), num=(0.0, 0.0)):
        p = list(p) + [-1] * (3 - len(p))
        toks.append((KINDS.index(kind), label, AUX[aux], p[0], p[1], p[2], num[0], num[1]))

    for f in i['observed_relations']:
        a = f['args']
        if f['predicate'] == 'STATE':
            add('FACT', PREDS.index('STATE'), (a[1], a[2]), [eidx(a[0])])
        else:
            add('FACT', PREDS.index(f['predicate']), None, [eidx(a[0]), eidx(a[1])])
    for c in i['complete_slots']:
        if c[0] == 'edge':
            add('SLOT', LABEL_SLOT[('edge', c[1])], None, [eidx(c[2]), eidx(c[3])])
        elif c[0] == 'location':
            add('SLOT', LABEL_SLOT[('location', None)], None, [eidx(c[1])])
        else:
            add('SLOT', LABEL_SLOT[('state', None)], 'slot-' + c[2], [eidx(c[1])])
    for g in i['gates']:
        e, cond = g['edge'], g['cond']
        add('GATE', 10, (cond[1], cond[2]), [eidx(e[0]), eidx(e[1]), eidx(cond[0])])
    for s in i['scheduled_observations']:
        k = s['key']
        add('SCHED', 11, (k[2], k[3]), [eidx(k[1])], (float(s['valid_from']), -1.0 if s['valid_to'] is None else float(s['valid_to'])))
    g = i['goal']
    if g:
        a = g['args']
        if g['predicate'] == 'STATE':
            add('GOAL', PREDS.index('STATE'), (a[1], a[2]), [eidx(a[0])])
        else:
            add('GOAL', PREDS.index(g['predicate']), None, [eidx(a[0]), eidx(a[1])])
    for ty in ACTION_TYPES:
        add('POLICY', 12 + ACTION_TYPES.index(ty), None, [],
            (i['policy']['action_costs'][ty] / 3.0, 1.0 if i['policy']['permissions'][ty] else 0.0))
    tok = np.array(toks, dtype=np.float32)

    cands = t['candidates']
    amap = {a['id']: a for a in i['actions']}
    C = len(cands)
    c_type = np.zeros(C, np.int16)
    c_role = np.full((C, 4), -1, np.int16)
    c_ent = np.full((C, 4), -1, np.int16)
    y_clause = np.full((C, N_CLAUSE), -1, np.int8)
    y_perm = np.zeros(C, np.int8)
    for k, c in enumerate(cands):
        a = amap[c['id']]
        c_type[k] = ACTION_TYPES.index(a['type'])
        for j, (role, e) in enumerate(sorted(a['args'].items(), key=lambda kv: ROLES.index(kv[0]))):
            c_role[k, j], c_ent[k, j] = ROLES.index(role), eidx(e)
        y_clause[k, CLAUSE_TYPE == c_type[k]] = S_NA
        for cid, st in c['clauses']:
            y_clause[k, CLAUSE_INDEX[cid]] = STATUS_INDEX[st]
        y_perm[k] = 1 if c['permission'] else 0
    qs = t['fact_queries']
    q = np.full((len(qs), 5), -1, np.int16)
    y_q = np.zeros(len(qs), np.int8)
    for k, (key, st) in enumerate(qs):
        pred = key[0]
        if pred == 'STATE':
            q[k] = (PREDS.index('STATE'), AUX[(key[2], key[3])], eidx(key[1]), -1, -1)
        else:
            q[k] = (PREDS.index(pred), 0, eidx(key[1]), eidx(key[2]), -1)
        y_q[k] = FQ_STATUS[st]
    qkey = {tuple(key): k for k, (key, _) in enumerate(qs)}
    ix = world_index(i)
    y_ptr = np.full((C, N_CLAUSE), -1, np.int16)
    y_sign = np.zeros((C, N_CLAUSE), np.int8)                                  # 1 = negative clause (status is the atom status inverted)
    for k, c in enumerate(cands):
        for cid, st in c['clauses']:
            key = clause_atom(ix, amap[c['id']], cid)
            if key is not None and key in qkey:
                y_ptr[k, CLAUSE_INDEX[cid]] = qkey[key]
            y_sign[k, CLAUSE_INDEX[cid]] = 1 if cid.split(':')[1] == 'negative' else 0
    return {'y_ptr': y_ptr, 'y_sign': y_sign, 'tok': tok, 'c_type': c_type, 'c_role': c_role, 'c_ent': c_ent, 'y_clause': y_clause, 'y_perm': y_perm, 'q': q, 'y_q': y_q,
            'n_ent': n_ent, 'stage': STAGES.index(rec['stage']), 'root': rec['root'], 'family': rec['family'],
            'cand_ids': [c['id'] for c in cands], 'legality': [c['legality'] for c in cands]}


def tensorize(split):
    path = CACHE / f'tensors-{split}.pkl'
    if path.exists():
        return pickle.load(open(path, 'rb'))
    recs = pickle.load(open(CACHE / f'roots-{split}.pkl', 'rb'))
    out = [tokenize_root(r) for r in recs]
    pickle.dump(out, open(path, 'wb'), protocol=4)
    return out


def _pad(arrs, fill, dtype, extra=()):
    n = max((len(a) for a in arrs), default=0)
    shape = (len(arrs), max(n, 1)) + tuple(extra)
    out = np.full(shape, fill, dtype)
    for b, a in enumerate(arrs):
        if len(a):
            out[b, :len(a)] = a
    return out


def collate(items, device='cpu'):
    tok = _pad([it['tok'] for it in items], -1.0, np.float32, (8,))
    mask_t = tok[..., 0] >= 0
    tok_pad = np.where(mask_t[..., None], tok, 0.0)
    q = _pad([it['q'] for it in items], -1, np.int16, (5,))
    b = {
        'tok_kind': tok_pad[..., 0].astype(np.int64), 'tok_label': tok_pad[..., 1].astype(np.int64), 'tok_aux': tok_pad[..., 2].astype(np.int64),
        'tok_ptr': np.where(mask_t[..., None], tok[..., 3:6], -1).astype(np.int64), 'tok_num': tok_pad[..., 6:8].astype(np.float32), 'tok_mask': mask_t,
        'c_type': _pad([it['c_type'] for it in items], 0, np.int64), 'c_role': _pad([it['c_role'] for it in items], -1, np.int64, (4,)),
        'c_ent': _pad([it['c_ent'] for it in items], -1, np.int64, (4,)),
        'y_clause': _pad([it['y_clause'] for it in items], -1, np.int64, (N_CLAUSE,)),
        'y_ptr': _pad([it['y_ptr'] for it in items], -1, np.int64, (N_CLAUSE,)),
        'y_sign': _pad([it['y_sign'] for it in items], 0, np.int64, (N_CLAUSE,)),
        'y_perm': _pad([it['y_perm'] for it in items], -1, np.int64), 'q': q.astype(np.int64), 'y_q': _pad([it['y_q'] for it in items], -1, np.int64),
        'n_ent': np.array([it['n_ent'] for it in items], np.int64), 'stage': np.array([it['stage'] for it in items], np.int64),
    }
    b['c_mask'] = np.zeros(b['c_type'].shape, bool)
    for k, it in enumerate(items):
        b['c_mask'][k, :len(it['c_type'])] = True
    b['q_mask'] = b['q'][..., 0] >= 0
    return {k: torch.from_numpy(v).to(device) for k, v in b.items()}


def compose_legality(status):
    """Deterministic Kleene composition. status: [..., 27] int in {S,V,U,NA,-1}. Returns 0 CERTAIN_LEGAL, 1 CERTAIN_ILLEGAL, 2 UNRESOLVED.
    Violation dominates unknown; NOT_APPLICABLE / impossible clauses are ignored (a candidate with no applicable clause is legal)."""
    vio = (status == S_VIO).any(-1)
    unk = (status == S_UNK).any(-1)
    return torch.where(vio, torch.ones_like(status[..., 0]), torch.where(unk, torch.full_like(status[..., 0], 2), torch.zeros_like(status[..., 0])))


class FamilySampler:
    """Family-uniform sampling: every batch draws whole families (all sibling roots) so counterfactual pairs share a batch; per-stage weights
    set by the curriculum; no weighting by candidate multiplicity."""

    def __init__(self, items, families=None, seed=0):
        self.items = items
        fam = {}
        for k, it in enumerate(items):
            fam.setdefault((it['stage'], it['family']), []).append(k)
        self.by_stage = {s: [v for (st, f), v in fam.items() if st == s and (families is None or f in families)] for s in range(len(STAGES))}
        self.rng = np.random.default_rng(seed)

    def draw(self, stage_weights, n_families):
        w = np.array([stage_weights.get(s, 0.0) if self.by_stage[s] else 0.0 for s in range(len(STAGES))], dtype=np.float64)
        w /= w.sum()
        stages = self.rng.choice(len(STAGES), size=n_families, p=w)
        idx = []
        for s in stages:
            idx.extend(self.by_stage[s][self.rng.integers(len(self.by_stage[s]))])
        return idx
