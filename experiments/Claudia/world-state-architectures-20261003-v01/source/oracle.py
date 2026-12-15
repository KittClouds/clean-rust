"""Symbolic reference evaluator for the BANK-v3-expanded primitive clauses, reverse-engineered from the PUBLIC inputs.

It exists for (a) validating that the typed tokenisation lost nothing (oracle on tokens == teacher targets), (b) generating
synthetic counterfactual worlds with exact gold (role swaps, fact deletion), (c) the proof-generator architecture's support-fact
supervision. It is never a model input and never a fallback of any model."""
S, V, U = 'SATISFIED', 'VIOLATED', 'UNKNOWN'

# clause_id -> (sign, predicate, role-spec). role-spec: ('rel', role_a, role_b) | ('state', role, attr, value) | ('loc', role)
TEMPLATES = {
    'ACTIVATE:positive:AT:0': ('AT', 'agent', 'at'), 'ACTIVATE:positive:AT:1': ('AT', 'target', 'at'), 'ACTIVATE:positive:STATE:0': ('STATE', 'target', 'activation', 'inactive'),
    'DEACTIVATE:positive:AT:0': ('AT', 'agent', 'at'), 'DEACTIVATE:positive:AT:1': ('AT', 'target', 'at'), 'DEACTIVATE:positive:STATE:0': ('STATE', 'target', 'activation', 'active'),
    'CLOSE:positive:AT:0': ('AT', 'agent', 'at'), 'CLOSE:positive:AT:1': ('AT', 'target', 'at'), 'CLOSE:positive:STATE:0': ('STATE', 'target', 'openness', 'open'),
    'OPEN:positive:AT:0': ('AT', 'agent', 'at'), 'OPEN:positive:AT:1': ('AT', 'target', 'at'), 'OPEN:positive:STATE:0': ('STATE', 'target', 'openness', 'closed'),
    'DROP:positive:AT:0': ('AT', 'agent', 'at'), 'DROP:positive:AT:1': ('AT', 'target', 'at'), 'DROP:positive:HOLDS:0': ('HOLDS', 'agent', 'obj'), 'DROP:positive:STATE:0': ('STATE', 'target', 'openness', 'open'),
    'TAKE:positive:AT:0': ('AT', 'agent', 'at'), 'TAKE:positive:AT:1': ('AT', 'source', 'at'), 'TAKE:positive:CONTAINS:0': ('CONTAINS', 'source', 'obj'), 'TAKE:positive:STATE:0': ('STATE', 'source', 'openness', 'open'),
    'TRANSFER:positive:AT:0': ('AT', 'from', 'at'), 'TRANSFER:positive:AT:1': ('AT', 'to', 'at'), 'TRANSFER:positive:HOLDS:0': ('HOLDS', 'from', 'obj'),
    'MOVE:positive:AT:0': ('AT', 'agent', 'src'), 'MOVE:positive:CONNECTED:0': ('CONNECTED', 'src', 'dst'), 'MOVE:negative:BLOCKED:0': ('BLOCKED', 'src', 'dst'),
    'MOVE:positive:STATE:0': ('GATE', 'src', 'dst'),
}
CLAUSE_IDS = sorted(TEMPLATES)
CLAUSE_INDEX = {c: i for i, c in enumerate(CLAUSE_IDS)}


def world_index(inp):
    facts = {(f['predicate'],) + tuple(f['args']) for f in inp['observed_relations']}
    slots = {tuple(c) for c in inp['complete_slots']}
    gates = {tuple(g['edge']): tuple(g['cond']) for g in inp['gates']}
    return facts, slots, gates


def atom_status(facts, slots, pred, args):
    """Kleene status of one primitive atom under the observation: present -> S; absent + declared complete -> V; absent + undeclared -> U."""
    if pred == 'AT':
        slot = ('location', args[0])
    elif pred in ('CONNECTED', 'BLOCKED'):
        slot = ('edge', pred, args[0], args[1])
    elif pred == 'STATE':
        e, attr, val = args
        if ('STATE', e, attr, val) in facts:
            return S
        other = [f for f in facts if f[0] == 'STATE' and f[1] == e and f[2] == attr]
        if other:
            return V
        return V if ('state', e, attr) in slots else U
    elif pred in ('HOLDS', 'CONTAINS'):            # complete iff the second argument's location is declared (else it may be held/contained elsewhere)
        slot = ('location', args[1])
    else:
        slot = None
    if (pred,) + tuple(args) in facts:
        return S
    return V if slot is None or slot in slots else U


def is_container(inp_index, entity, at):
    """Container-ness is visible as openness state information on the entity (fact or declared state slot); a source/target equal to the
    action's own location is the plain-location variant."""
    facts, slots, _ = inp_index
    return entity != at and ('state', entity, 'openness') in slots or any(f[0] == 'STATE' and f[1] == entity and f[2] == 'openness' for f in facts)


def applicable(inp_index, action):
    """Clause ids that apply to this candidate (container variants add DROP/TAKE clauses; gated edges add MOVE:STATE)."""
    t, a = action['type'], action['args']
    base = [c for c in CLAUSE_IDS if c.startswith(t + ':')]
    out = []
    for c in base:
        if c in ('DROP:positive:AT:1', 'DROP:positive:STATE:0') and not is_container(inp_index, a['target'], a['at']):
            continue
        if c in ('TAKE:positive:CONTAINS:0', 'TAKE:positive:STATE:0') and not is_container(inp_index, a['source'], a['at']):
            continue
        if c == 'MOVE:positive:STATE:0' and (a['src'], a['dst']) not in inp_index[2]:
            continue
        out.append(c)
    return out


def clause_status(inp_index, action, clause_id, container=None):
    """container: override for the TAKE/DROP variant (None -> derived from the world)."""
    facts, slots, gates = inp_index
    spec = TEMPLATES[clause_id]
    sign = clause_id.split(':')[1]
    a = action['args']
    if spec[0] == 'STATE':
        return atom_status(facts, slots, 'STATE', (a[spec[1]], spec[2], spec[3]))
    if spec[0] == 'GATE':
        g = gates.get((a['src'], a['dst']))
        return S if g is None else atom_status(facts, slots, 'STATE', g)
    if clause_id == 'TAKE:positive:AT:1':
        cont = is_container(inp_index, a['source'], a['at']) if container is None else container
        return atom_status(facts, slots, 'AT', (a['source'], a['at']) if cont else (a['obj'], a['source']))
    st = atom_status(facts, slots, spec[0], (a[spec[1]], a[spec[2]]))
    if sign == 'negative':
        return {S: V, V: S, U: U}[st]
    return st


def clause_atom(inp_index, action, clause_id):
    """The primitive atom a clause is a (sign-adjusted) function of: ('AT'|'CONNECTED'|'HOLDS'|'CONTAINS'|'BLOCKED', a, b) or ('STATE', e, attr, value);
    None for a gated-edge clause on an ungated edge. Every clause's status equals its atom's fact-query status (negative clauses invert it)."""
    spec = TEMPLATES[clause_id]
    a = action['args']
    if spec[0] == 'STATE':
        return ('STATE', a[spec[1]], spec[2], spec[3])
    if spec[0] == 'GATE':
        g = inp_index[2].get((a['src'], a['dst']))
        return None if g is None else ('STATE', g[0], g[1], g[2])
    if clause_id == 'TAKE:positive:AT:1':
        cont = is_container(inp_index, a['source'], a['at'])
        return ('AT', a['source'], a['at']) if cont else ('AT', a['obj'], a['source'])
    return (spec[0], a[spec[1]], a[spec[2]])
