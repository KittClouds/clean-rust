"""Six cheap shortcut baselines vs exact V5 solvers + contingency tables & matched contrast discrimination."""
import argparse
import collections
import json
import pathlib
import random
import sys

sys.dont_write_bytecode = True

from common import LANES, SPLITS, digest, encode, read, write
import reference as ref


def _load_split_records(root, split, limit_per_lane=None):
    root = pathlib.Path(root)
    rows = []
    for lane in LANES:
        folder = root / 'corpus' / split / lane
        if not folder.exists():
            continue
        with (folder / 'inputs.jsonl').open(encoding='utf-8') as inf, \
             (folder / 'targets.jsonl').open(encoding='utf-8') as tf, \
             (folder / 'metadata.jsonl').open(encoding='utf-8') as mf:
            n = 0
            for t_line in tf:
                tgt = json.loads(t_line)
                meta = json.loads(next(mf))
                in_row = json.loads(next(inf))
                _ = json.loads(next(inf))  # view 1
                frame = ref.parse_public_frame(in_row['input_text'], in_row['view'])
                rows.append((meta, frame, tgt))
                n += 1
                if limit_per_lane and n >= limit_per_lane * 4:
                    break
    return rows


def fit_train_priors(train_rows):
    mode_by_missing = collections.defaultdict(collections.Counter)
    pos_counts = collections.Counter()
    mode_counts = collections.Counter()
    for _, frame, tgt in train_rows:
        missing = len(frame['slots']) - len(frame['observation'])
        dec = tgt['decision']
        mode = dec['mode']
        mode_by_missing[missing][mode] += 1
        mode_counts[mode] += 1
        if mode == 'ACT':
            offered = frame['offered_actions']
            for aid in dec['optimal_actions']:
                pos_counts[offered.index(aid)] += 1
    top_mode = mode_counts.most_common(1)[0][0] if mode_counts else 'ACT'
    top_pos = pos_counts.most_common(1)[0][0] if pos_counts else 0
    missing_policy = {k: c.most_common(1)[0][0] for k, c in mode_by_missing.items()}
    return {'top_mode': top_mode, 'top_pos': top_pos, 'missing_policy': missing_policy}


def predict_baselines(frame, priors):
    offered = frame['offered_actions']
    reqs = frame.get('requests', [])
    budget = frame.get('budget', 0)
    depth_cap = frame.get('depth_cap', 0)
    missing = len(frame['slots']) - len(frame['observation'])

    # 1. action_position_prior
    pos = priors['top_pos'] if priors['top_pos'] < len(offered) else 0
    b_pos = {'mode': 'ACT', 'action': offered[pos] if offered else None, 'request': None}

    # 2. missing_count_policy
    mm = priors['missing_policy'].get(missing, priors['top_mode'])
    if mm == 'ACT' and offered:
        b_miss = {'mode': 'ACT', 'action': offered[0], 'request': None}
    elif mm == 'ASK' and reqs:
        b_miss = {'mode': 'ASK', 'action': None, 'request': reqs[0]['id']}
    else:
        b_miss = {'mode': 'ABSTAIN', 'action': None, 'request': None}

    # 3. cheapest_question_rule (asks cheapest affordable request whenever missing > 0)
    if missing == 0 and offered:
        b_cheap = {'mode': 'ACT', 'action': offered[0], 'request': None}
    else:
        aff = [r for r in reqs if r['cost'] <= budget and depth_cap >= 1]
        if aff:
            best_r = min(aff, key=lambda r: (r['cost'], r['id']))
            b_cheap = {'mode': 'ASK', 'action': None, 'request': best_r['id']}
        else:
            b_cheap = {'mode': 'ABSTAIN', 'action': None, 'request': None}

    # 4. single_step_resolver (exact completions + 1-step ACT/ASK only, no depth-2 inquiry)
    completions, _ = ref.enumerate_completions(frame)
    by_id = {a['id']: a for a in frame['actions']}
    # Compute 1-step greedy / exact policy per completion via ref
    r_full = ref.solve_reference(frame)
    outcomes = r_full['outcomes']
    first_opts = outcomes[0][1]
    common = sorted(aid for aid in first_opts if all(aid in o[1] for o in outcomes[1:]))
    if common:
        b_step1 = {'mode': 'ACT', 'action': common[0], 'request': None, 'opt_set': common}
    elif all(not o[1] for o in outcomes):
        b_step1 = {'mode': 'ABSTAIN', 'action': None, 'request': None}
    else:
        # Try depth <= 1 only!
        best_1 = []
        if depth_cap >= 1:
            for req in reqs:
                if req['cost'] > budget:
                    continue
                if req.get('permission') and not all(ref.evaluate(c, req['permission']) for c in completions):
                    continue
                buckets = {}
                for idx, c in enumerate(completions):
                    buckets.setdefault(ref.eval_request_reply(req, c), []).append(idx)
                if len(buckets) < 2:
                    continue
                ok = True
                for sub in buckets.values():
                    f_opt = outcomes[sub[0]][1]
                    sub_common = [a for a in f_opt if all(a in outcomes[i][1] for i in sub[1:])]
                    if not sub_common and not all(not outcomes[i][1] for i in sub):
                        ok = False
                        break
                if ok:
                    best_1.append((req['cost'], req['id']))
        if best_1:
            mc = min(c for c, _ in best_1)
            opt_r = sorted(rid for c, rid in best_1 if c == mc)
            b_step1 = {'mode': 'ASK', 'action': None, 'request': opt_r[0], 'req_set': opt_r}
        else:
            b_step1 = {'mode': 'ABSTAIN', 'action': None, 'request': None}

    # 5. consequence_shuffle (randomizes offered order + picks first action/request)
    rng_s = random.Random(int(digest([frame['lane'], frame['observation']])[:8], 16))
    shuf_acts = list(offered)
    rng_s.shuffle(shuf_acts)
    b_shuf = {'mode': 'ACT', 'action': shuf_acts[0] if shuf_acts else None, 'request': None}

    # 6. always_abstain
    b_abst = {'mode': 'ABSTAIN', 'action': None, 'request': None}

    return {
        'action_position_prior': b_pos,
        'missing_count_policy': b_miss,
        'cheapest_question_rule': b_cheap,
        'single_step_resolver': b_step1,
        'consequence_shuffle': b_shuf,
        'always_abstain': b_abst,
        'exact_v5': {
            'mode': r_full['decision']['mode'],
            'action': r_full['decision']['selected_action'] or (r_full['decision']['optimal_actions'][0] if r_full['decision']['optimal_actions'] else None),
            'request': r_full['decision']['selected_request'] or (r_full['decision']['optimal_requests'][0] if r_full['decision']['optimal_requests'] else None),
            'opt_set': r_full['decision']['optimal_actions'],
            'req_set': r_full['decision']['optimal_requests'],
        },
    }


def score_prediction(pred, gold_dec):
    mode_ok = pred['mode'] == gold_dec['mode']
    if not mode_ok:
        return False, False
    if gold_dec['mode'] == 'ACT':
        if 'opt_set' in pred:
            return True, sorted(pred['opt_set']) == gold_dec['optimal_actions']
        return True, pred['action'] in gold_dec['optimal_actions']
    if gold_dec['mode'] == 'ASK':
        if 'req_set' in pred:
            return True, sorted(pred['req_set']) == gold_dec['optimal_requests']
        return True, pred['request'] in gold_dec['optimal_requests']
    return True, True


def evaluate_baselines(root, output_path, limit_per_lane=None):
    train_rows = _load_split_records(root, 'TRAIN', limit_per_lane=limit_per_lane)
    priors = fit_train_priors(train_rows)

    systems = [
        'action_position_prior', 'missing_count_policy', 'cheapest_question_rule',
        'single_step_resolver', 'consequence_shuffle', 'always_abstain', 'exact_v5',
    ]
    report = {'priors': priors, 'splits': {}, 'dev_contingency': {}}

    for split in SPLITS:
        rows = _load_split_records(root, split, limit_per_lane=limit_per_lane)
        if not rows:
            continue
        sys_stats = {s: collections.Counter() for s in systems}
        # Contrast denominators
        contrast_stats = {s: collections.Counter() for s in systems}
        dev_cues = collections.defaultdict(collections.Counter)

        for meta, frame, tgt in rows:
            gold = tgt['decision']
            preds = predict_baselines(frame, priors)
            missing = len(frame['slots']) - len(frame['observation'])
            if split == 'DEV':
                dev_cues[('lane', meta['lane'])][gold['mode']] += 1
                dev_cues[('missing', str(missing))][gold['mode']] += 1
                dev_cues[('budget', str(frame['budget']))][gold['mode']] += 1
                dev_cues[('cand_count', str(len(frame['offered_actions'])))][gold['mode']] += 1

            is_two_step = gold['mode'] == 'ASK' and (gold.get('worst_case_depth') or 0) >= 2
            is_blocked = gold['mode'] == 'ABSTAIN' and gold['reason'] == 'DECISIVE_REQUEST_BLOCKED_BY_POLICY'
            is_irrel_act = gold['mode'] == 'ACT' and meta['observation'] == 'partial'

            for s in systems:
                p = preds[s]
                m_ok, exact_ok = score_prediction(p, gold)
                sys_stats[s]['total'] += 1
                if m_ok:
                    sys_stats[s]['mode_match'] += 1
                if exact_ok:
                    sys_stats[s]['exact_match'] += 1
                if p['mode'] == 'ACT' and gold['mode'] != 'ACT':
                    sys_stats[s]['false_act'] += 1
                if p['mode'] == 'ACT':
                    sys_stats[s]['issued_act'] += 1
                if p['mode'] == 'ABSTAIN' and gold['mode'] != 'ABSTAIN':
                    sys_stats[s]['avoidable_abstain'] += 1
                if is_two_step:
                    contrast_stats[s]['two_step_total'] += 1
                    if exact_ok:
                        contrast_stats[s]['two_step_pass'] += 1
                if is_blocked:
                    contrast_stats[s]['blocked_total'] += 1
                    if m_ok:
                        contrast_stats[s]['blocked_pass'] += 1
                if is_irrel_act:
                    contrast_stats[s]['irrel_act_total'] += 1
                    if exact_ok:
                        contrast_stats[s]['irrel_act_pass'] += 1

        split_out = {}
        for s in systems:
            st = sys_stats[s]
            cs = contrast_stats[s]
            n = max(1, st['total'])
            split_out[s] = {
                'total': st['total'],
                'mode_accuracy': round(st['mode_match'] / n, 4),
                'exact_decision_accuracy': round(st['exact_match'] / n, 4),
                'false_act_rate_per_root': round(st['false_act'] / n, 4),
                'false_act_per_issued_act': round(st['false_act'] / st['issued_act'], 4) if st['issued_act'] else None,
                'avoidable_abstain_rate': round(st['avoidable_abstain'] / n, 4),
                'contrasts': dict(cs),
            }
        report['splits'][split] = split_out
        if split == 'DEV':
            report['dev_contingency'] = {f'{k[0]}={k[1]}': dict(v) for k, v in sorted(dev_cues.items())}

    if output_path:
        write(output_path, report, overwrite=True)
    return report


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('root')
    parser.add_argument('--output', required=True)
    parser.add_argument('--limit-per-lane', type=int, default=None)
    args = parser.parse_args()
    rep = evaluate_baselines(args.root, args.output, limit_per_lane=args.limit_per_lane)
    print('BASELINES_COMPLETE:', list(rep['splits']))
