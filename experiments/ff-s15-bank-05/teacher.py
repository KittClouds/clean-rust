"""Rendering, parsing, and Rust fast-engine bridge; never leaks hidden truth into public frames."""
import json
import pathlib
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True

from common import SOURCE, CARGO_TARGET, CONV_CANONICAL, CONV_WITHHELD, encode, rng

ENGINE_EXE = CARGO_TARGET / 'release' / 'bank-v5-engine.exe'


def render_withheld(frame, salt='withheld'):
    """Lossless symbol-table presentation convention (WITHHELD_TYPED_V1)."""
    r = rng('render_withheld', salt, frame['lane'], len(frame['slots']))
    n = len(frame['slots'])
    slot_perm = list(range(n))
    r.shuffle(slot_perm)
    slot_syms = {idx: f'S{pos:02d}' for pos, idx in enumerate(slot_perm)}
    slot_table = sorted([[slot_syms[i], i, name] for i, name in enumerate(frame['slots'])], key=lambda x: x[0])

    act_perm = list(range(len(frame['actions'])))
    r.shuffle(act_perm)
    act_syms = {frame['actions'][idx]['id']: f'A{pos:03d}' for pos, idx in enumerate(act_perm)}
    act_table = sorted([[sym, aid] for aid, sym in act_syms.items()], key=lambda x: x[0])

    reqs = frame.get('requests', [])
    req_perm = list(range(len(reqs)))
    r.shuffle(req_perm)
    req_syms = {reqs[idx]['id']: f'R{pos:02d}' for pos, idx in enumerate(req_perm)}
    req_table = sorted([[sym, rid] for rid, sym in req_syms.items()], key=lambda x: x[0])

    def enc_clauses(cs):
        return [[slot_syms[s], op, v] for s, op, v in cs]

    def enc_effects(es):
        return [[slot_syms[s], v] for s, v in es]

    slot_domains = sorted([[slot_syms[i], dom] for i, dom in enumerate(frame['domains'])], key=lambda x: x[0])
    observed = sorted([[slot_syms[int(k)], v] for k, v in frame['observation'].items()], key=lambda x: x[0])
    action_specs = sorted(
        [
            {
                'ref': act_syms[a['id']],
                'type': a['type'],
                'preconditions': enc_clauses(a['preconditions']),
                'permission': enc_clauses(a['permission']),
                'effects': enc_effects(a['effects']),
                'environment_cost': a['environment_cost'],
                'policy_cost': a['policy_cost'],
                'binding': a['binding'],
            }
            for a in frame['actions']
        ],
        key=lambda x: x['ref'],
    )
    offered_refs = [act_syms[aid] for aid in frame['offered_actions']]

    request_specs = []
    for req in reqs:
        b = req['binding']
        if b['kind'] == 'slot_value':
            nb = {'kind': 'slot_value', 'slot_ref': slot_syms[b['slot']]}
        elif b['kind'] == 'slot_map':
            nb = {'kind': 'slot_map', 'slot_ref': slot_syms[b['slot']], 'mapping': b['mapping']}
        elif b['kind'] == 'predicate':
            nb = {'kind': 'predicate', 'slot_refs': [slot_syms[s] for s in b['slots']], 'clauses': enc_clauses(b['clauses'])}
        elif b['kind'] == 'case_table':
            nb = {'kind': 'case_table', 'slot_refs': [slot_syms[s] for s in b['slots']], 'table': b['table']}
        else:
            raise ValueError(f"UNKNOWN_REQ_BINDING:{b['kind']}")
        request_specs.append({
            'ref': req_syms[req['id']],
            'cost': req['cost'],
            'reply_domain': req['reply_domain'],
            'binding': nb,
            'permission': enc_clauses(req.get('permission', [])),
        })
    request_specs.sort(key=lambda x: x['ref'])

    decl = {
        'slot_domains': slot_domains,
        'observed': observed,
        'goal_clauses': enc_clauses(frame['goal']),
        'action_specs': action_specs,
        'offered_refs': offered_refs,
        'request_specs': request_specs,
        'budget': frame['budget'],
        'depth_cap': frame['depth_cap'],
    }
    for opt in ('validity', 'api_schema', 'geometry', 'graph_edges'):
        if opt in frame and frame[opt] is not None:
            decl[opt] = frame[opt]
    if frame.get('clock') is not None:
        decl['clock'] = {'slot_ref': slot_syms[frame['clock']['slot']], 'maximum': frame['clock']['maximum']}
    if frame.get('scheduled'):
        decl['scheduled'] = [
            {'at': e['at'], 'when': enc_clauses(e['when']), 'effects': enc_effects(e['effects'])}
            for e in frame['scheduled']
        ]

    return {
        'schema_profile': frame['schema_profile'],
        'convention': CONV_WITHHELD,
        'lane': frame['lane'],
        'symbol_table': {
            'slots': slot_table,
            'actions': act_table,
            'requests': req_table,
        },
        'declarations': decl,
    }


def render(frame, style, convention=None, salt='withheld'):
    conv = convention or frame.get('convention', CONV_CANONICAL)
    obj = render_withheld(frame, salt=salt) if conv == CONV_WITHHELD else frame
    if style == 0:
        return encode(obj).decode('utf-8')
    if style == 1:
        return '\n'.join(k + '\t' + encode(v).decode('utf-8') for k, v in sorted(obj.items()))
    raise ValueError(f'UNKNOWN_STYLE:{style}')


def run_rust_batch(rows):
    """Run Rust fast engine batch over a list of {root_id, view, input_text} dicts."""
    assert ENGINE_EXE.exists(), f'Rust engine binary missing: {ENGINE_EXE}'
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = pathlib.Path(tmp)
        inp = tmp_path / 'inputs.jsonl'
        out = tmp_path / 'results.jsonl'
        with inp.open('wb') as f:
            for row in rows:
                f.write(encode(row) + b'\n')
        proc = subprocess.run(
            [str(ENGINE_EXE), 'batch', str(inp), str(out)],
            capture_output=True,
            text=True,
            check=True,
        )
        results = [json.loads(line) for line in out.read_text(encoding='utf-8').splitlines() if line]
        stats = json.loads(proc.stderr.strip().splitlines()[-1]) if proc.stderr.strip() else {}
        return results, stats


def run_rust_frame(frame, view=0):
    assert ENGINE_EXE.exists(), f'Rust engine binary missing: {ENGINE_EXE}'
    with tempfile.TemporaryDirectory() as tmp:
        p = pathlib.Path(tmp) / 'frame.txt'
        p.write_text(render(frame, view), encoding='utf-8')
        proc = subprocess.run(
            [str(ENGINE_EXE), 'solve', str(view), str(p)],
            capture_output=True,
            text=True,
            check=True,
        )
        return json.loads(proc.stdout)
