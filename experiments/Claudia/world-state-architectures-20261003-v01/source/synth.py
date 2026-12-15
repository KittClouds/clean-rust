"""Synthetic counterfactuals with exact oracle gold (fully observed stages only).

role_swap_items : candidates whose argument roles are re-bound (swap two role values of a real action). The new candidates are evaluated with oracle gold;
                  the public fact-query list is extended with the atoms the new candidates need (as the bank does for its own candidates).
deletion_pairs  : (original, edited) root pairs where ONE observed supporting fact is deleted (declared-complete slots stay, so absence means VIOLATED); the oracle
                  recomputes every candidate clause. Evaluated with the sibling-pair counterfactual machinery.
Roots used: non-uncertainty roots on which the oracle agrees with the teacher on every candidate (applicability + status)."""
import copy

import numpy as np

import oracle
from data import tokenize_root
from oracle import CLAUSE_INDEX

SWAP_PAIRS = {'MOVE': [('src', 'dst'), ('agent', 'src'), ('agent', 'dst')], 'TAKE': [('at', 'source'), ('agent', 'obj'), ('obj', 'source')],
              'DROP': [('at', 'target'), ('agent', 'obj'), ('obj', 'target')], 'TRANSFER': [('from', 'to'), ('from', 'obj'), ('at', 'to')],
              'OPEN': [('at', 'target'), ('agent', 'target')], 'CLOSE': [('at', 'target'), ('agent', 'target')],
              'ACTIVATE': [('at', 'target'), ('agent', 'target')], 'DEACTIVATE': [('at', 'target'), ('agent', 'target')]}


def oracle_consistent(rec):
    ix = oracle.world_index(rec['inp'])
    amap = {a['id']: a for a in rec['inp']['actions']}
    for c in rec['tgt']['candidates']:
        a = amap[c['id']]
        ids = [x for x, _ in c['clauses']]
        if sorted(ids) != sorted(oracle.applicable(ix, a)):
            return False
        if any(oracle.clause_status(ix, a, cid) != st for cid, st in c['clauses']):
            return False
    return True


def usable(recs, stage_names=None):
    return [r for r in recs if r['stage'] != 'uncertainty' and (stage_names is None or r['stage'] in stage_names) and oracle_consistent(r)]


def _atom_query(atom):
    """fact-query key tuple for an atom (matches prep.py: (pred, a, b) or ('STATE', e, attr, val))."""
    return tuple(atom)


def _status_of_atom(ix, atom):
    facts, slots, gates = ix
    if atom[0] == 'STATE':
        return oracle.atom_status(facts, slots, 'STATE', atom[1:])
    return oracle.atom_status(facts, slots, atom[0], atom[1:])


def _evaluate_candidates(rec, actions):
    """oracle clauses for a list of actions -> (candidate dicts, extended fact_queries)."""
    ix = oracle.world_index(rec['inp'])
    perms = rec['inp']['policy']['permissions']
    qs = list(rec['tgt']['fact_queries'])
    have = {k for k, _ in qs}
    cands = []
    for a in actions:
        clauses = []
        for cid in oracle.applicable(ix, a):
            st = oracle.clause_status(ix, a, cid)
            clauses.append((cid, st))
            atom = oracle.clause_atom(ix, a, cid)
            if atom is not None and _atom_query(atom) not in have:
                have.add(_atom_query(atom))
                qs.append((_atom_query(atom), _status_of_atom(ix, atom)))
        sts = [s for _, s in clauses]
        leg = 'CERTAIN_ILLEGAL' if 'VIOLATED' in sts else ('UNRESOLVED' if 'UNKNOWN' in sts else 'CERTAIN_LEGAL')
        cands.append({'id': a['id'], 'clauses': clauses, 'legality': leg, 'permission': bool(perms[a['type']]), 'authority': '', 'legal_canonical': None})
    return cands, qs


def role_swap_items(recs, per_root=3, seed=0):
    rng = np.random.default_rng(seed)
    out, meta = [], []
    for r in recs:
        acts = [a for a in r['inp']['actions'] if a['type'] in SWAP_PAIRS]
        rng.shuffle(acts)
        new = []
        for a in acts:
            pairs = [p for p in SWAP_PAIRS[a['type']] if a['args'][p[0]] != a['args'][p[1]]]
            if not pairs:
                continue
            p = pairs[rng.integers(len(pairs))]
            args = dict(a['args'])
            args[p[0]], args[p[1]] = args[p[1]], args[p[0]]
            new.append({'id': f"syn_{a['id']}_{p[0]}_{p[1]}", 'type': a['type'], 'args': args, '_swap': p})
            if len(new) >= per_root:
                break
        if not new:
            continue
        s = copy.deepcopy(r)
        s['inp']['actions'] = [{k: v for k, v in x.items() if k != '_swap'} for x in new]
        s['tgt']['candidates'], s['tgt']['fact_queries'] = _evaluate_candidates(r, s['inp']['actions'])
        out.append(tokenize_root(s))
        meta.append([x['_swap'] for x in new])
    return out, meta


def slot_of(atom):
    """the declared-complete slot that licenses absence-based negation of this atom."""
    if atom[0] == 'AT':
        return ['location', atom[1]]
    if atom[0] in ('HOLDS', 'CONTAINS'):
        return ['location', atom[2]]
    if atom[0] in ('CONNECTED', 'BLOCKED'):
        return ['edge', atom[0], atom[1], atom[2]]
    return ['state', atom[1], atom[2]]


def deletion_pairs(recs, seed=0, kinds=('AT', 'CONNECTED', 'HOLDS', 'CONTAINS', 'STATE'), drop_slot=False):
    rng = np.random.default_rng(seed)
    pairs = []
    for r in recs:
        ix = oracle.world_index(r['inp'])
        facts = {(f['predicate'],) + tuple(f['args']) for f in r['inp']['observed_relations']}
        gate_cond = {(g[0], g[1], g[2]) for g in ix[2].values()}
        amap = {a['id']: a for a in r['inp']['actions']}
        sup = set()
        for c in r['tgt']['candidates']:
            for cid, st in c['clauses']:
                atom = oracle.clause_atom(ix, amap[c['id']], cid)
                if atom is None or st != 'SATISFIED' or atom[0] not in kinds or cid.split(':')[1] == 'negative':
                    continue
                if atom in facts and not (atom[0] == 'STATE' and atom[1:] in gate_cond):
                    sup.add(atom)
        if not sup:
            continue
        sup = sorted(sup)
        atom = sup[rng.integers(len(sup))]
        e = copy.deepcopy(r)
        e['inp']['observed_relations'] = [f for f in e['inp']['observed_relations'] if (f['predicate'],) + tuple(f['args']) != atom]
        if drop_slot:                                              # the observation no longer declares the slot: absence now means UNKNOWN, not VIOLATED
            sl = slot_of(atom)
            e['inp']['complete_slots'] = [c for c in e['inp']['complete_slots'] if list(c) != sl]
        ix2 = oracle.world_index(e['inp'])
        cands = []
        for c in r['tgt']['candidates']:
            a = amap[c['id']]
            cl = [(cid, oracle.clause_status(ix2, a, cid)) for cid, _ in c['clauses']]
            sts = [s for _, s in cl]
            cands.append({**c, 'clauses': cl, 'legality': 'CERTAIN_ILLEGAL' if 'VIOLATED' in sts else ('UNRESOLVED' if 'UNKNOWN' in sts else 'CERTAIN_LEGAL')})
        e['tgt']['candidates'] = cands
        e['tgt']['fact_queries'] = [(k, _status_of_atom(ix2, k)) for k, _ in r['tgt']['fact_queries']]
        e['family'] = r['family']
        a_, b_ = tokenize_root(r), tokenize_root(e)
        a_['family'] = b_['family'] = r['root']                 # unique pair key (siblings of a family each get their own pair)
        pairs.append((a_, b_, atom))
    return pairs
