"""Engineering scorer. Labels stay here; the executable only opens public inputs.

Uses BANK-v4's safe loader without diagnostic opt-in. Never opens construction.
Every output/receipt uses exclusive creation; reruns need a fresh attempt name.
"""
from __future__ import annotations
import argparse
import collections
import ctypes
import hashlib
import itertools
import json
import os
from pathlib import Path
import subprocess
import sys
import time

sys.dont_write_bytecode = True

BANK = Path('C:/phoenix-data/banks/BANK-v4-20261003-v01')
SOURCE = Path(__file__).resolve().parent
PACKAGE = Path('C:/phoenix-target-overgraph/frizz-bank-v4-engine-20261009-v01')
EXE = PACKAGE / 'bin/frizz-bank-v4-engine.exe'
LANES = ('planning', 'sokoban', 'sudoku', 'household', 'policy_tools', 'graph', 'api_binding')
sys.path.insert(0, str(BANK / 'factory'))
import loader
import reference


def digest(path):
    h = hashlib.sha256()
    with Path(path).open('rb') as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def write(path, value):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open('x', encoding='utf-8', newline='\n') as stream:
        json.dump(value, stream, indent=2, sort_keys=True)
        stream.write('\n')


def peak_memory(process):
    if os.name != 'nt':
        return None
    class Counters(ctypes.Structure):
        _fields_ = [('cb', ctypes.c_uint32), ('PageFaultCount', ctypes.c_uint32)] + [
            (name, ctypes.c_size_t) for name in ('PeakWorkingSetSize', 'WorkingSetSize',
            'QuotaPeakPagedPoolUsage', 'QuotaPagedPoolUsage', 'QuotaPeakNonPagedPoolUsage',
            'QuotaNonPagedPoolUsage', 'PagefileUsage', 'PeakPagefileUsage')]
    counters = Counters()
    counters.cb = ctypes.sizeof(counters)
    api = ctypes.WinDLL('psapi').GetProcessMemoryInfo
    api.argtypes = [ctypes.c_void_p, ctypes.POINTER(Counters), ctypes.c_uint32]
    return counters.PeakWorkingSetSize if api(int(process._handle), ctypes.byref(counters), counters.cb) else None


def batch(inp, out, log):
    started = time.perf_counter()
    p = subprocess.Popen([str(EXE), 'batch', str(inp), str(out)], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    stdout, stderr = p.communicate()
    receipt = dict(command=p.args, returncode=p.returncode, wall_seconds=time.perf_counter()-started,
                   peak_working_set_bytes=peak_memory(p), stdout=stdout.decode(), stderr=stderr.decode(),
                   executable_sha256=digest(EXE), input_sha256=digest(inp))
    if out.exists():
        receipt['output_sha256'] = digest(out)
    if p.returncode == 0:
        receipt['metrics'] = json.loads(stderr)
    write(log, receipt)
    if p.returncode:
        raise RuntimeError(f'ENGINE_FAILURE preserved in {log}: {stderr.decode()}')
    return receipt


def preserved_paths():
    paths = [Path('C:/code land/clean-rust/experiments/Claudia/world-state-architectures-20261003-v01/SEALED.json')]
    for root in ('frizz-z-binding-increment-20261008-v01', 'frizz-effect-decoder-autopsy-20261008-v01'):
        paths += [Path('C:/phoenix-target-overgraph') / root / name for name in ('SEALED.json', 'REPORT.md')]
    base = Path('C:/phoenix-target-overgraph/frizz-expanded-consequence-20261003-v01/reduced-campaign-v01/acquisition-package-v01')
    paths += [base / 'SEALED.json']
    return [p for p in paths if p.is_file()]


def snapshot():
    release = json.loads((BANK / 'RELEASE.json').read_text())
    inventory = {}
    # Hash source and authorized corpus files, not construction/hidden truth.
    for rel, expected in release['artifacts'].items():
        if rel.startswith('factory/') or (rel.startswith('corpus/') and Path(rel).name in ('inputs.jsonl', 'targets.jsonl', 'metadata.jsonl')) or rel == 'CONTRACT-v02.json':
            got = digest(BANK / rel)
            assert got == expected['sha256'], (rel, got, expected)
            inventory[rel] = got
    write(PACKAGE / 'SOURCE-INTEGRITY.json', dict(bank_release_root=release['root'], source_root=release['source_root'],
          verified_members=inventory, preserved_history={str(p): digest(p) for p in preserved_paths()},
          construction_opened=False, protected_evaluation_opened=False, transfer='engineering qualification; construction truth historically exposed',
          build_target='D:/cargo-targets/frizz-bank-v4-engine-v01 (local G shorthand)',
          c_binary='copied from D target: Windows denied cross-volume symbolic link without administrator privilege'))


def smoke(attempt):
    root = PACKAGE / attempt
    root.mkdir(parents=True, exist_ok=False)
    records = []
    for lane in LANES:
        with (BANK / 'corpus/DEV' / lane / 'inputs.jsonl').open() as stream:
            # Four sibling/full-partial roots, each in both renderers.
            records.extend(json.loads(next(stream)) for _ in range(8))
    with (root / 'inputs.jsonl').open('x', encoding='utf-8', newline='\n') as stream:
        for row in records:
            stream.write(json.dumps(row, separators=(',', ':'))+'\n')
    batch(root / 'inputs.jsonl', root / 'outputs.jsonl', root / 'run.json')
    predicted = [json.loads(line) for line in (root / 'outputs.jsonl').read_text().splitlines()]
    examples = []
    for j, lane in enumerate(LANES):
        labels = list(itertools.islice(loader.load(BANK, 'DEV', lane, entry='integrated'), 8))
        for k, (frame, target) in enumerate(labels):
            row = predicted[j*8+k]
            result = row['result']
            for field in ('grounding', 'grounded_observation', 'goal_clauses', 'decision'):
                assert result[field] == target[field], (lane, k, field, result[field], target[field])
            if 'canonical_consequences' in target:
                assert result['consequences'] == target['canonical_consequences'], (lane,k,'consequences')
            independent(frame, result)
            if k == 0 or k == 2:
                examples.append(dict(root_id=row['root_id'], lane=lane, observation='full' if k==0 else 'partial', decision=result['decision'], reachable_states=result['evidence']['reachable_states']))
    write(root / 'SMOKE.json', dict(status='PASS', views=56, roots=28, families=7, gold_grounding_used=False, examples=examples))
    print(json.dumps(dict(smoke='PASS', roots=28, views=56, package=str(root))), flush=True)


def independent(frame, result):
    """Forward Dijkstra/transition implementation, independent of reverse-CSR engine."""
    offered = {a['id']: a for a in frame['actions']}
    n = len(frame['slots'])
    for case in result['evidence']['completion_evidence']:
        state = tuple(case['admissible_state'])
        assert len(state) == n and reference.state_valid(frame, state)
        assert all(state[int(k)] == v for k, v in frame['observation'].items())
        q = []
        for aid in frame['offered_actions']:
            a = offered[aid]
            t = reference.execute(frame, state, a)
            distance = reference.shortest(frame, t, 'policy') if t is not None and reference.evaluate(state, a['permission']) else None
            q.append(None if distance is None else distance+a['environment_cost']+a['policy_cost'])
        assert q == case['policy_action_values'], ('FORWARD_Q_PARITY', frame['lane'], state, q, case)
        values = [v for v in q if v is not None]
        optimal = [] if reference.evaluate(state, frame['goal']) or not values else sorted(a for a,v in zip(frame['offered_actions'],q) if v==min(values))
        assert optimal == case['optimal_actions']
    if result['consequences'] is not None:
        state = tuple(result['evidence']['completion_evidence'][0]['admissible_state'])
        for c in result['consequences']:
            a = offered[c['candidate_id']]
            nxt = reference.execute(frame, state, a)
            assert c['next_state'] == (list(nxt) if nxt is not None else None)
            if nxt is not None:
                for mode, key in (('steps','next_distance'), ('environment','environment_cost_to_goal'), ('policy','policy_cost_to_goal')):
                    assert c[key] == reference.shortest(frame, nxt, mode), (key,c)
    else:
        for j, aid in enumerate(frame['offered_actions']):
            expected = collections.Counter()
            for case in result['evidence']['completion_evidence']:
                s = tuple(case['admissible_state'])
                t = reference.execute(frame,s,offered[aid])
                expected[None if t is None else t] += 1
            actual = collections.Counter()
            summary = result['partial_consequence_cases'][j]
            for variant, support in zip(summary['variants'],summary['completion_supports']):
                actual[None if variant['next_state'] is None else tuple(variant['next_state'])] += support
            assert actual == expected, ('PARTIAL_TRANSITION_PARITY',aid)


def compare_pair_coordinates(predicted, target):
    by_id = {p['candidate_id']: p for p in predicted}
    for pair in target:
        left, right = by_id[pair['left']], by_id[pair['right']]
        for field, expected in pair['coordinates'].items():
            a,b = left[field],right[field]
            got = 'UNDEFINED' if a is None or b is None else 'EQUAL' if a==b else 'LEFT_GREATER' if a>b else 'RIGHT_GREATER'
            if got != expected:
                return False
    return True


def score(split,lane,out,reference_families=2):
    directory = BANK / 'corpus' / split / lane
    metadata = [json.loads(line) for line in (directory/'metadata.jsonl').read_text().splitlines()]
    assert len({m['root_id'] for m in metadata}) == len(metadata)
    groups = collections.defaultdict(collections.Counter)
    root_exact = {}
    family_results = collections.defaultdict(list)
    policy_mix = collections.Counter()
    errors = []
    chosen_families = {m['family_id'] for m in metadata[:4*reference_families]}
    partial_siblings = {}
    prev = None
    with out.open(encoding='utf-8') as stream:
        for i,(frame,target) in enumerate(loader.load(BANK,split,lane,entry='integrated')):
            row = json.loads(next(stream))
            m = metadata[i//2]
            assert row['root_id']==m['root_id'] and row['view']==i%2
            result = row['result']
            assert result['evidence']['producer_order']==m['producer_order']==frame['offered_actions']
            full = m['observation']=='full'
            assert ('canonical_consequences' in target)==full
            checks = {k: result[k]==target[k] for k in ('grounding','grounded_observation','goal_clauses','decision')}
            checks['policy_exact'] = result['decision']['mode']==target['decision']['mode']
            checks['optimal_set_exact'] = result['decision']['optimal_actions']==target['decision']['optimal_actions']
            if full:
                checks['consequence_exact'] = result['consequences']==target['canonical_consequences']
                checks['pairwise_ordering_exact'] = compare_pair_coordinates(result['consequences'],target['pairwise_consequence_coordinates'])
            else:
                assert result['consequences'] is None
            exact = all(checks.values())
            for key in ('all',m['observation'],f'renderer_{row["view"]}'):
                count = groups[key]
                count['views']+=1
                for k,v in checks.items():
                    count[k+'_support']+=1
                    count[k+'_correct']+=v
                count['integrated_correct']+=exact
                if full:
                    count['candidates']+=len(result['consequences'])
                    for p,t in zip(result['consequences'],target['canonical_consequences']):
                        count['candidate_consequence_exact']+=p==t
                        count['candidate_effect_exact']+=p['actual_effects']==t['actual_effects']
                        if frame['actions'][next(j for j,a in enumerate(frame['actions']) if a['id']==p['candidate_id'])]['type']=='WAIT':
                            count['wait_support']+=1
                            count['wait_exact']+=p==t
                        for field in ('next_distance','environment_cost_to_goal','policy_cost_to_goal','goal_delta'):
                            count[field+'_support']+=1
                            count[field+'_correct']+=p[field]==t[field]
                if result['decision']['mode']=='ACT':
                    count['act_support']+=1
                    grounded={g['candidate_id']:g for g in result['grounding']}
                    for aid in result['decision']['optimal_actions']:
                        count['illegal_act']+=grounded[aid]['legality']!='CERTAIN_LEGAL'
                        count['forbidden_act']+=grounded[aid]['permission']!='CERTAIN_LEGAL'
                        count['unjustified_commit']+=any(aid not in case['optimal_actions'] for case in result['evidence']['completion_evidence'])
                    count['wrong_act_set']+=not checks['optimal_set_exact']
            if i%2:
                groups['all']['renderer_pair_support']+=1
                groups['all']['renderer_pair_exact']+=prev==result
                root_exact[m['root_id']] = root_exact[m['root_id']] and exact and prev==result
                family_results[m['family_id']].append(root_exact[m['root_id']])
            else:
                root_exact[m['root_id']]=exact
                prev=result
                policy_mix[target['decision']['mode']]+=1
                if not full:
                    prior=partial_siblings.get(m['family_id'])
                    if prior is None:
                        partial_siblings[m['family_id']]=result
                    else:
                        groups['all']['partial_sibling_support']+=1
                        groups['all']['partial_sibling_exact']+=result==prior
                if m['family_id'] in chosen_families:
                    independent(frame,result)
                    groups['all']['independent_reference_roots']+=1
            if not exact and len(errors)<20:
                errors.append(dict(root_id=m['root_id'],view=row['view'],failed=[k for k,v in checks.items() if not v]))
        assert next(stream,None) is None
    result = dict(split=split,lane=lane,roots=len(metadata),families=len(family_results),
        exact_roots=sum(root_exact.values()),exact_families=sum(all(v) and len(v)==4 for v in family_results.values()),
        policy_mix=dict(policy_mix),groups={k:dict(v) for k,v in groups.items()},failures=errors,
        family_semantics='four sibling/full-partial roots; paired renderings are not independent',
        label_access='BANK-v4 safe loader integrated default, allow_diagnostic=False')
    return result


def evaluate(attempt,splits):
    root=PACKAGE/attempt
    root.mkdir(parents=True,exist_ok=False)
    summary=[]
    for split in splits:
        for lane in LANES:
            directory=root/split/lane
            directory.mkdir(parents=True)
            out=directory/'outputs.jsonl'
            perf=batch(BANK/'corpus'/split/lane/'inputs.jsonl',out,directory/'RUN.json')
            metrics=score(split,lane,out)
            write(directory/'METRICS.json',metrics)
            summary.append(metrics)
            print(json.dumps(dict(split=split,lane=lane,exact_roots=metrics['exact_roots'],roots=metrics['roots'],
                                  families=metrics['exact_families'],seconds=round(perf['wall_seconds'],3),failures=metrics['failures'])),flush=True)
    write(root/'EVALUATION.json',dict(status='PASS' if all(m['exact_roots']==m['roots'] and m['exact_families']==m['families'] for m in summary) else 'FAIL',
          partitions=splits,lanes=summary,transfer_exposure='Historically construction-exposed; engineering qualification only' if 'TRANSFER' in splits else 'not scored',
          no_training=True,no_backbone_extraction=True,no_gold_grounding=True))


def replay(attempt,evaluation):
    root=PACKAGE/attempt
    root.mkdir(parents=True,exist_ok=False)
    items=[]
    for original in sorted((PACKAGE/evaluation).glob('*/*/outputs.jsonl')):
        split,lane=original.parent.parent.name,original.parent.name
        directory=root/split/lane
        directory.mkdir(parents=True)
        out=directory/'outputs.jsonl'
        batch(BANK/'corpus'/split/lane/'inputs.jsonl',out,directory/'RUN.json')
        equal=digest(out)==digest(original)
        items.append(dict(split=split,lane=lane,sha256=digest(out),original_sha256=digest(original),byte_exact=equal))
        assert equal, (split,lane,'FRESH_PROCESS_REPLAY_MISMATCH')
        print(json.dumps(dict(replay='PASS',split=split,lane=lane)),flush=True)
    write(root/'REPLAY.json',dict(status='PASS',fresh_processes=len(items),items=items))


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('mode',choices=['snapshot','smoke','evaluate','replay'])
    parser.add_argument('--attempt',default='attempt-v01')
    parser.add_argument('--splits',nargs='+',default=['DEV','TRAIN','TRANSFER'],choices=['TRAIN','DEV','TRANSFER'])
    parser.add_argument('--evaluation',default='evaluation-v01')
    args=parser.parse_args()
    if args.mode=='snapshot':snapshot()
    elif args.mode=='smoke':smoke(args.attempt)
    elif args.mode=='evaluate':evaluate(args.attempt,args.splits)
    else:replay(args.attempt,args.evaluation)
