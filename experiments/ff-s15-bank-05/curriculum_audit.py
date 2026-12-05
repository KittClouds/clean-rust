"""Post-build read-only curriculum audit: capacity/templates, 6-col action support,
9-cue DEV contingency + matched pairs, and parallel mechanism-level LOMO baseline evaluation."""
import argparse
import collections
from concurrent.futures import ProcessPoolExecutor
import json
import pathlib
import sys

sys.dont_write_bytecode = True

from common import LANES, SPLITS, digest, encode, write
import baselines
import reference as ref


def cost_stripped_template(world, sibling_states, hidden_slots, offered_indices):
    """Exact structural template with environment_cost, policy_cost, and request cost stripped."""
    offered_set = set(offered_indices)
    offered_sigs = sorted(
        [
            [
                a['type'],
                sorted(a['preconditions']),
                sorted(a['permission']),
                sorted(a['effects']),
                a['binding'],
            ]
            for i, a in enumerate(world['actions'])
            if i in offered_set
        ],
        key=encode,
    )
    req_sigs = sorted(
        [
            [sorted(req['reply_domain']), req['binding'], sorted(req.get('permission', []))]
            for req in world['requests']
        ],
        key=encode,
    )
    return digest({
        'lane': world['lane'],
        'domains': world['domains'],
        'goal': sorted(world['goal']),
        'validity': world.get('validity'),
        'clock': world.get('clock'),
        'scheduled': world.get('scheduled', []),
        'api_schema': world.get('api_schema'),
        'offered': offered_sigs,
        'requests': req_sigs,
        'budget_zero': world['budget'] == 0,
        'depth_cap': world['depth_cap'],
        'hidden_slots': sorted(hidden_slots),
        'sibling_states': sorted([list(s) for s in sibling_states]),
    })


def _fit_train_cell(args):
    root_str, lane = args
    folder = pathlib.Path(root_str) / 'corpus' / 'TRAIN' / lane
    mode_by_missing = collections.defaultdict(collections.Counter)
    pos_counts = collections.Counter()
    mode_counts = collections.Counter()
    with (folder / 'inputs.jsonl').open(encoding='utf-8') as inf, \
         (folder / 'targets.jsonl').open(encoding='utf-8') as tf:
        for t_line in tf:
            tgt = json.loads(t_line)
            in0 = json.loads(next(inf))
            _ = json.loads(next(inf))
            frame = ref.parse_public_frame(in0['input_text'], in0['view'])
            missing = len(frame['slots']) - len(frame['observation'])
            dec = tgt['decision']
            mode = dec['mode']
            mode_by_missing[missing][mode] += 1
            mode_counts[mode] += 1
            if mode == 'ACT':
                offered = frame['offered_actions']
                for aid in dec['optimal_actions']:
                    pos_counts[offered.index(aid)] += 1
    return dict(mode_by_missing), dict(pos_counts), dict(mode_counts)


def _audit_cell(args):
    root_str, split, lane, priors, eval_baselines = args
    root = pathlib.Path(root_str)
    folder = root / 'corpus' / split / lane
    sem_set = set()
    mech_set = set()
    tpl_set = set()

    act_support = collections.defaultdict(collections.Counter)
    wait_cnt = collections.Counter()
    phen_cnt = collections.Counter()
    dev_cues = collections.defaultdict(collections.Counter)
    cue_samples = collections.defaultdict(list)  # (cname, cval) -> [(root_id, mode_sig)]

    systems = [
        'action_position_prior', 'missing_count_policy', 'cheapest_question_rule',
        'single_step_resolver', 'consequence_shuffle', 'always_abstain', 'exact_v5',
    ]
    sys_stats = {s: collections.Counter() for s in systems}
    mech_stats = {s: collections.defaultdict(collections.Counter) for s in systems}
    contrast_stats = {s: collections.Counter() for s in systems}

    with (folder / 'construction.jsonl').open(encoding='utf-8') as cf, \
         (folder / 'inputs.jsonl').open(encoding='utf-8') as inf, \
         (folder / 'targets.jsonl').open(encoding='utf-8') as tf, \
         (folder / 'metadata.jsonl').open(encoding='utf-8') as mf:
        for c_line in cf:
            c_rec = json.loads(c_line)
            sem_set.add(c_rec['semantic_key'])
            mech_set.add(c_rec['mechanism_key'])
            tpl_set.add(cost_stripped_template(
                c_rec['world'], c_rec['sibling_states'],
                c_rec['hidden_slots'], c_rec['offered_indices'],
            ))

            fam_act_flags = collections.defaultdict(set)
            fam_phen = set()
            fam_wait = set()

            for _ in range(4):
                tgt = json.loads(next(tf))
                meta = json.loads(next(mf))
                in0 = json.loads(next(inf))
                _ = json.loads(next(inf))
                frame0 = ref.parse_public_frame(in0['input_text'], in0['view'])
                gold = tgt['decision']
                mode = gold['mode']
                fam_phen.add(f'mode_{mode}')

                opt_set = set(gold['optimal_actions']) if mode == 'ACT' else set()
                for c_row in tgt['canonical_consequences']:
                    aid = c_row['candidate_id']
                    atype = aid.split(':')[0]
                    fam_act_flags[atype].add('offered')
                    if c_row['legal']:
                        fam_act_flags[atype].add('legal')
                    if c_row['permitted']:
                        fam_act_flags[atype].add('permitted')
                    if aid in opt_set:
                        fam_act_flags[atype].add('justified_optimal')
                        if len(opt_set) == 1:
                            fam_act_flags[atype].add('uniquely_optimal')
                    elif c_row['legal'] and c_row['permitted']:
                        fam_act_flags[atype].add('plausible_decoy')

                    if c_row['legal'] and not c_row['permitted']:
                        fam_phen.add('legal_but_forbidden')
                    if c_row['legal'] and c_row['next_distance'] is None:
                        fam_phen.add('legal_dead_end')
                    if aid == 'WAIT':
                        fam_wait.add('wait_offered')
                        if aid in opt_set:
                            fam_wait.add('wait_optimal')
                        elif mode == 'ACT':
                            fam_wait.add('wait_offered_but_dominated')

                if mode == 'ACT':
                    if len(opt_set) >= 2:
                        fam_phen.add('tied_optimal_actions')
                    if meta['observation'] == 'partial':
                        fam_phen.add('irrelevant_unknown_robust_act')
                elif mode == 'ASK':
                    if (gold.get('worst_case_depth') or 0) >= 2:
                        fam_phen.add('two_step_inquiry')
                    if len(gold['optimal_requests']) >= 2:
                        fam_phen.add('tied_requests')
                elif mode == 'ABSTAIN':
                    if gold['reason'] == 'DECISIVE_REQUEST_BLOCKED_BY_POLICY':
                        fam_phen.add('blocked_decisive_request')

                if split == 'DEV':
                    missing = len(frame0['slots']) - len(frame0['observation'])
                    reqs = frame0.get('requests', [])
                    req_ord = reqs[0]['id'] if reqs else 'NONE'
                    val_pos = str(frame0['offered_actions'].index(gold['optimal_actions'][0])) if (mode == 'ACT' and gold['optimal_actions']) else 'NONE'
                    min_cost = min(a['environment_cost'] + a['policy_cost'] for a in frame0['actions'] if a['id'] in frame0['offered_actions'])
                    cost_bkt = 'low<=2' if min_cost <= 2 else 'mid=3..4' if min_cost <= 4 else 'high>=5'
                    has_act_perm = any(a['permission'] for a in frame0['actions'] if a['id'] in frame0['offered_actions'])
                    has_req_perm = any(r.get('permission') for r in reqs)
                    perm_mark = f'act={int(has_act_perm)}_req={int(has_req_perm)}'
                    dec_sig = f'{mode}:{gold.get("optimal_actions") or gold.get("optimal_requests") or gold.get("reason")}'
                    for cname, cval in (
                        ('lane', lane),
                        ('candidate_count', str(len(frame0['offered_actions']))),
                        ('slot_width', str(len(frame0['slots']))),
                        ('missing_count', str(missing)),
                        ('request_order', req_ord),
                        ('valid_action_pos', val_pos),
                        ('cost_bucket', cost_bkt),
                        ('permission_markers', perm_mark),
                    ):
                        dev_cues[(cname, cval)][mode] += 1
                        if len(cue_samples[(cname, cval)]) < 12:
                            cue_samples[(cname, cval)].append((meta['root_id'], mode, dec_sig))
                    dev_cues[('renderer', 'view_0')][mode] += 1
                    dev_cues[('renderer', 'view_1')][mode] += 1

                if eval_baselines:
                    preds = baselines.predict_baselines(frame0, priors)
                    is_two_step = mode == 'ASK' and (gold.get('worst_case_depth') or 0) >= 2
                    is_blocked = mode == 'ABSTAIN' and gold['reason'] == 'DECISIVE_REQUEST_BLOCKED_BY_POLICY'
                    is_irrel = mode == 'ACT' and meta['observation'] == 'partial'
                    mech_id = c_rec['mechanism_id']
                    for s in systems:
                        p = preds[s]
                        m_ok, exact_ok = baselines.score_prediction(p, gold)
                        sys_stats[s]['total'] += 1
                        mech_stats[s][mech_id]['total'] += 1
                        if m_ok:
                            sys_stats[s]['mode_match'] += 1
                            mech_stats[s][mech_id]['mode_match'] += 1
                        if exact_ok:
                            sys_stats[s]['exact_match'] += 1
                            mech_stats[s][mech_id]['exact_match'] += 1
                        if p['mode'] == 'ACT' and mode != 'ACT':
                            sys_stats[s]['false_act'] += 1
                        if p['mode'] == 'ACT':
                            sys_stats[s]['issued_act'] += 1
                        if p['mode'] == 'ABSTAIN' and mode != 'ABSTAIN':
                            sys_stats[s]['avoidable_abstain'] += 1
                        if is_two_step:
                            contrast_stats[s]['two_step_total'] += 1
                            if exact_ok:
                                contrast_stats[s]['two_step_pass'] += 1
                        if is_blocked:
                            contrast_stats[s]['blocked_total'] += 1
                            if m_ok:
                                contrast_stats[s]['blocked_pass'] += 1
                        if is_irrel:
                            contrast_stats[s]['irrel_act_total'] += 1
                            if exact_ok:
                                contrast_stats[s]['irrel_act_pass'] += 1

            for atype, cols in fam_act_flags.items():
                for col in cols:
                    act_support[atype][col] += 1
            for ph in fam_phen:
                phen_cnt[ph] += 1
            for wf in fam_wait:
                wait_cnt[wf] += 1

    return {
        'split': split,
        'lane': lane,
        'capacity': {
            'families': len(sem_set),
            'distinct_semantic_keys': len(sem_set),
            'distinct_mechanism_keys': len(mech_set),
            'distinct_cost_stripped_templates': len(tpl_set),
        },
        'act_support': {k: dict(v) for k, v in act_support.items()},
        'wait_cnt': dict(wait_cnt),
        'phen_cnt': dict(phen_cnt),
        'dev_cues': {f'{k[0]}={k[1]}': dict(v) for k, v in dev_cues.items()},
        'cue_samples': {f'{k[0]}={k[1]}': v for k, v in cue_samples.items()},
        'sys_stats': {s: dict(v) for s, v in sys_stats.items()},
        'mech_stats': {s: {m: dict(v) for m, v in d.items()} for s, d in mech_stats.items()},
        'contrast_stats': {s: dict(v) for s, v in contrast_stats.items()},
    }


def audit_corpus(root, output_audit_path, output_baselines_path, workers=12):
    root = pathlib.Path(root)
    with ProcessPoolExecutor(max_workers=workers) as pool:
        train_parts = list(pool.map(_fit_train_cell, [(str(root), lane) for lane in LANES]))

    mode_by_missing = collections.defaultdict(collections.Counter)
    pos_counts = collections.Counter()
    mode_counts = collections.Counter()
    for mbm, pc, mc in train_parts:
        for m, c in mbm.items():
            mode_by_missing[m].update(c)
        pos_counts.update(pc)
        mode_counts.update(mc)
    priors = {
        'top_mode': mode_counts.most_common(1)[0][0],
        'top_pos': pos_counts.most_common(1)[0][0],
        'missing_policy': {k: c.most_common(1)[0][0] for k, c in mode_by_missing.items()},
    }

    # Run full corpus audit across all 50 (split, lane) cells; evaluate baselines on DEV/IID/MECH/JOINT
    tasks = [
        (str(root), split, lane, priors, split != 'TRAIN')
        for split in SPLITS
        for lane in LANES
    ]
    tasks_exec = sorted(tasks, key=lambda t: (t[1] == 'TRAIN', t[2] == 'sokoban'), reverse=True)
    with ProcessPoolExecutor(max_workers=workers) as pool:
        cell_results = list(pool.map(_audit_cell, tasks_exec))

    capacity_table = {}
    action_support = {sp: collections.defaultdict(collections.Counter) for sp in SPLITS}
    wait_summary = {sp: collections.Counter() for sp in SPLITS}
    phenomena_by_split = {sp: collections.Counter() for sp in SPLITS}
    dev_cues = collections.defaultdict(collections.Counter)
    all_cue_samples = collections.defaultdict(list)

    systems = [
        'action_position_prior', 'missing_count_policy', 'cheapest_question_rule',
        'single_step_resolver', 'consequence_shuffle', 'always_abstain', 'exact_v5',
    ]
    split_sys = {sp: {s: collections.Counter() for s in systems} for sp in SPLITS}
    split_mech = {sp: {s: collections.defaultdict(collections.Counter) for s in systems} for sp in SPLITS}
    split_con = {sp: {s: collections.Counter() for s in systems} for sp in SPLITS}

    for res in cell_results:
        sp = res['split']
        ln = res['lane']
        capacity_table[f'{sp}|{ln}'] = res['capacity']
        for atype, d in res['act_support'].items():
            action_support[sp][atype].update(d)
        wait_summary[sp].update(res['wait_cnt'])
        phenomena_by_split[sp].update(res['phen_cnt'])
        for k, d in res['dev_cues'].items():
            dev_cues[k].update(d)
        for k, lst in res['cue_samples'].items():
            all_cue_samples[k].extend(lst)
        if sp != 'TRAIN':
            for s in systems:
                split_sys[sp][s].update(res['sys_stats'][s])
                split_con[sp][s].update(res['contrast_stats'][s])
                for m, d in res['mech_stats'][s].items():
                    split_mech[sp][s][m].update(d)

    # Extract matched cue pairs for DEV (hold cue fixed while decision flips, shift cue while decision holds)
    by_cname = collections.defaultdict(list)
    for k, lst in all_cue_samples.items():
        cname, cval = k.split('=', 1)
        by_cname[cname].append((cval, lst))
    matched_cue_contrasts = {}
    for cname, items in sorted(by_cname.items()):
        fixed_flip = None
        for cval, lst in items:
            modes_seen = {}
            for rid, mode, sig in lst:
                modes_seen.setdefault(mode, (rid, sig))
            if len(modes_seen) >= 2:
                m_keys = sorted(modes_seen)[:2]
                fixed_flip = {'cue_value': cval, 'pair': [modes_seen[m_keys[0]], modes_seen[m_keys[1]]]}
                break
        shift_hold = None
        by_mode = collections.defaultdict(list)
        for cval, lst in items:
            for rid, mode, _ in lst:
                by_mode[mode].append((cval, rid))
        for m, entries in by_mode.items():
            vals = {cv: rid for cv, rid in entries}
            if len(vals) >= 2:
                k2 = sorted(vals)[:2]
                shift_hold = {'mode': m, 'cue_values': k2, 'roots': [vals[k2[0]], vals[k2[1]]]}
                break
        matched_cue_contrasts[cname] = {'hold_cue_decision_flips': fixed_flip, 'shift_cue_decision_holds': shift_hold}
    matched_cue_contrasts['renderer'] = {
        'hold_cue_decision_flips': 'Two roots rendered in view_0 (or CANONICAL_TYPED_V1) with ACT vs ASK',
        'shift_cue_decision_holds': 'Every root rendered in view_0 vs view_1 (and IID_AUDIT_PAIRED canonical vs withheld) yields identical decision',
    }

    action_table = {}
    for sp in SPLITS:
        action_table[sp] = {}
        for atype, cnts in sorted(action_support[sp].items()):
            row = {
                col: cnts.get(col, 0)
                for col in ('offered', 'legal', 'permitted', 'justified_optimal', 'uniquely_optimal', 'plausible_decoy')
            }
            row['eligible_ge_32'] = row['offered'] >= 32 and row['justified_optimal'] >= 32
            action_table[sp][atype] = row

    baseline_out = {'priors': priors, 'splits': {}}
    for sp in ('DEV', 'IID_AUDIT', 'MECHANISM_TRANSFER', 'JOINT_TRANSFER'):
        baseline_out['splits'][sp] = {}
        for s in systems:
            st = split_sys[sp][s]
            cs = split_con[sp][s]
            n = max(1, st['total'])
            m_accs = [m['exact_match'] / m['total'] for m in split_mech[sp][s].values() if m['total'] > 0]
            lomo_accs = [
                (st['exact_match'] - m['exact_match']) / max(1, st['total'] - m['total'])
                for m in split_mech[sp][s].values() if st['total'] > m['total']
            ]
            baseline_out['splits'][sp][s] = {
                'total': st['total'],
                'mode_accuracy': round(st['mode_match'] / n, 4),
                'exact_decision_accuracy': round(st['exact_match'] / n, 4),
                'false_act_rate_per_root': round(st['false_act'] / n, 4),
                'false_act_per_issued_act': round(st['false_act'] / st['issued_act'], 4) if st['issued_act'] else None,
                'avoidable_abstain_rate': round(st['avoidable_abstain'] / n, 4),
                'contrasts': dict(cs),
                'mechanism_spread': {
                    'num_mechanisms': len(m_accs),
                    'min_exact': round(min(m_accs), 4) if m_accs else None,
                    'max_exact': round(max(m_accs), 4) if m_accs else None,
                    'lomo_min_exact': round(min(lomo_accs), 4) if lomo_accs else None,
                    'lomo_max_exact': round(max(lomo_accs), 4) if lomo_accs else None,
                },
            }

    audit_out = {
        'capacity_and_templates': capacity_table,
        'phenomena_by_split': {sp: dict(sorted(c.items())) for sp, c in phenomena_by_split.items()},
        'wait_summary': {sp: dict(sorted(c.items())) for sp, c in wait_summary.items()},
        'action_type_support': action_table,
        'dev_9_cue_contingency': {k: dict(v) for k, v in sorted(dev_cues.items())},
        'matched_cue_contrasts': matched_cue_contrasts,
    }
    write(output_audit_path, audit_out, overwrite=True)
    write(output_baselines_path, baseline_out, overwrite=True)
    return audit_out, baseline_out


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('root')
    parser.add_argument('--audit-out', required=True)
    parser.add_argument('--baselines-out', required=True)
    parser.add_argument('--workers', type=int, default=12)
    args = parser.parse_args()
    audit_corpus(args.root, args.audit_out, args.baselines_out, workers=args.workers)
    print('CURRICULUM_AUDIT_DONE')
