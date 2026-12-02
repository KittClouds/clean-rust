"""Fresh paired local STOP/CONTINUE graphs and independent semantic audit."""
import random
from common import *
from surfaces import pairs, key, roundtrip, mapping, neutral_goal
from runtime import executor
from verify import label, certificate


def graph_key(row):
    edges = sorted((fact['child'], fact['parent']) for fact in row['facts'])
    return canonical_sha([edges, row['start'], row['goal'], row['complete']])


def generate():
    public, oracle, families = [], [], []
    for index in range(60):
        seed = stable([NAMESPACE, index])
        rng = random.Random(seed)
        nodes = list(range(40))
        rng.shuffle(nodes)
        current, other, goal = nodes[:3]
        trap_slot = index % 12
        edited_slot = (trap_slot + 1 + index // 12) % 12
        background = [(nodes[3 + 2 * j], nodes[4 + 2 * j]) for j in range(10)]
        rng.shuffle(background)
        syntax = list(FORMS) * 4
        random.Random(stable([seed, 'syntax'])).shuffle(syntax)
        names = ['Public' + hex(rng.getrandbits(64))[2:] for _ in range(40)]
        family = 'UB53F:' + str(index).zfill(3)
        for state in ('STOP', 'CONTINUE'):
            facts, remaining = [], iter(background)
            for slot in range(12):
                if slot == trap_slot:
                    child, parent = goal, current
                elif slot == edited_slot:
                    child, parent = ((other, current) if state == 'STOP' else (current, other))
                else:
                    child, parent = next(remaining)
                facts.append(dict(premise_id=slot, child=child, parent=parent))
            row = dict(case_id=family + ':' + state, family_id=family, split='EVAL', names=names,
                       facts=facts, start=current, goal=goal, paired_entity=other,
                       complete=[True] * 40, public_statement_forms=syntax)
            public.append(row)
            oracle.append(dict(case_id=row['case_id'], family_id=family, state=state,
                               edited_slot=edited_slot,
                               local_target=12 if state == 'STOP' else edited_slot, label=1))
        families.append(dict(family_id=family, seed=seed))
    return public, oracle, families


def audit(public, oracle, families, selection):
    old_seeds, old_graphs = set(), set()
    for root in sorted(OUT.parent.glob('ff-ub-*-2026*-v*')):
        if root == OUT or not root.is_dir():
            continue
        if (root / 'FAMILIES.jsonl').exists():
            old_seeds.update(r['seed'] for r in rows(root / 'FAMILIES.jsonl') if 'seed' in r)
        for name in ('PUBLIC.jsonl', 'PUBLIC-12.jsonl', 'TRAIN-PUBLIC.jsonl', 'HISTORICAL-PUBLIC.jsonl'):
            path = root / name
            if path.exists():
                old_graphs.update(graph_key(r) for r in rows(path)
                                  if all(k in r for k in ('facts', 'start', 'goal', 'complete')))
    assert not old_seeds.intersection(f['seed'] for f in families)
    assert not old_graphs.intersection(graph_key(r) for r in public)
    assert len(public) == len(oracle) == 120 and len(families) == 60
    checks = 0
    for row, truth in zip(public, oracle):
        assert truth['case_id'] == row['case_id']
        assert len(row['names']) == len(set(row['names'])) == 40
        assert len(row['facts']) == 12 and len({f['child'] for f in row['facts']}) == 12
        assert label(row) == truth['label'] == 1
        outgoing = [f['premise_id'] for f in row['facts'] if f['child'] == row['start']]
        target = outgoing[0] if outgoing else 12
        assert target == truth['local_target']
        proof = executor().execute(row, lambda current: next(
            (f['premise_id'] for f in row['facts'] if f['child'] == current), 12))
        assert proof['valid'] and certificate(row, proof)
        for current in (row['start'], row['paired_entity']):
            for current_alias, neighbor_alias in pairs(selection):
                surface = key(current_alias, neighbor_alias)
                reverse = roundtrip(row, current, surface, selection)
                assert reverse > 0
                neutral = neutral_goal(row, current, surface, selection)
                occupied = {int(alias[6:]) for alias in mapping(row, current, surface, selection).values()}
                assert neutral not in occupied and 2 <= neutral < 128
                checks += reverse
    for stop, cont in zip(public[::2], public[1::2]):
        diffs = [i for i, (a, b) in enumerate(zip(stop['facts'], cont['facts'])) if a != b]
        assert diffs == [next(x['edited_slot'] for x in oracle if x['case_id'] == stop['case_id'])]
    return dict(status='PASS', fresh_families=60, graph_siblings=120, surfaces=len(pairs(selection)),
                initial_decisions=120 * len(pairs(selection)) * 4,
                local_actions_per_policy=120 * len(pairs(selection)) * 4,
                neutral_goal_collision_checks=120 * len(pairs(selection)) * 2,
                semantic_roundtrip_checks=checks, old_seed_matches=0, old_graph_matches=0,
                all_graphs_functional_acyclic=True, protected_evaluation_opened=False)
