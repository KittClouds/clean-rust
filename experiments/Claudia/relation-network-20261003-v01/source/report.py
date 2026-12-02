"""Presentation only: CONTEXT.json, DISPOSITION.json, REPORT.md. Written AFTER DEV scoring; hash recorded in ANALYSIS-ADDENDUM.json first.

Nothing scored depends on this file. It reads receipts (and, for historical context, sealed sibling experiments read-only when present).
"""
import torch

from common import ALL_ARMS, CLAUDIA, OUT, P6A, read, receipt, run_dir
import data as dd

FINDING = 'RELATION_NETWORK_SEED0_DOES_NOT_SURVIVE_NO_WITHIN_TYPE_GAIN_OVER_UNARY_UTILITY'
NAME = {'unary_bt': 'A  unary Bradley-Terry (control)', 'relation_net': 'B  Relation Network (primary)'}


def f3(x):
    return 'n/a' if x is None else f'{x:.3f}'


def table(rows, header):
    out = ['| ' + ' | '.join(header) + ' |', '|' + '---|' * len(header)]
    out += ['| ' + ' | '.join(str(c) for c in r) + ' |' for r in rows]
    return '\n'.join(out)


def ci(b, digits=3):
    if b['delta'] is None:
        return 'n/a'
    return f'{b["delta"]:+.{digits}f} [{b["ci95"][0]:+.{digits}f}, {b["ci95"][1]:+.{digits}f}]'


def context():
    ctx = {'references': {}}
    m = read(P6A / 'panel' / 'E' / 'trained' / 'e' / 'linear' / 'metrics.json')['metrics']['selected_ranking']
    ctx['references']['Phase 6A best independent scorer (E trained e-linear)'] = {
        'top1': m['unrestricted']['all']['selected']['top1'], 'MRR': m['unrestricted']['all']['selected']['MRR'],
        'gold_type_top1': m['gold_type']['all']['selected']['top1'], 'gold_type_MRR': m['gold_type']['all']['selected']['MRR']}
    sib = {'Phase 7A SetRank (sealed sibling)': CLAUDIA.parent.parent.parent / 'phoenix-target-overgraph' / 'frizz-phase7a-setrank-20261003-v01' / 'metrics' / 'set-epoch12-DEV.json'}
    for label, p in sib.items():
        if p.exists():
            r = read(p)['metrics']['ranking']
            ctx['references'][label] = {'top1': r['unrestricted']['all']['selected']['top1'], 'MRR': r['unrestricted']['all']['selected']['MRR'],
                                        'gold_type_top1': r['gold_type']['all']['selected']['top1'], 'gold_type_MRR': r['gold_type']['all']['selected']['MRR']}
    p7b = CLAUDIA / 'partitioned-pl-20261003-v01' / 'runs' / 'seed0' / 'metrics' / 'ce-epoch12-DEV.json'
    if p7b.exists():
        m = read(p7b)['metrics']
        r = m['ranking']
        ctx['references']['Partitioned-PL experiment CE scorer'] = {
            'top1': r['unrestricted']['all']['selected']['top1'], 'MRR': r['unrestricted']['all']['selected']['MRR'],
            'gold_type_top1': r['gold_type']['all']['selected']['top1'], 'gold_type_MRR': r['gold_type']['all']['selected']['MRR'],
            'S1_same_type_sel_gt_legal_other': m['partition_order']['same_type']['selected_gt_legal_other']['root_mean'],
            'S2_sel_gt_legal_other': m['partition_order']['full']['selected_gt_legal_other']['root_mean']}
    return ctx


def main():
    ctx = context()
    receipt(OUT / 'CONTEXT.json', ctx)
    rd = run_dir(0)
    cmp_ = read(rd / 'COMPARISON.json')
    B = cmp_['bootstrap']
    rule = cmp_['survival_rule']
    assert rule['output'] == 'DOES_NOT_SURVIVE', 'FINDING text describes a non-surviving run; rewrite it for this result'
    M = {s: {a: read(rd / 'metrics' / f'{a}-epoch12-{s}.json')['metrics'] for a in ALL_ARMS} for s in ('DEV', 'TRAIN')}
    traj = {a: read(rd / 'arms' / a / 'trajectory.json')['trajectory'] for a in ALL_ARMS}
    cost = {a: read(rd / 'arms' / a / 'cost.json') for a in ALL_ARMS}
    hashes = {a: read(rd / 'arms' / a / 'checkpoint-hashes.json') for a in ALL_ARMS}
    lat = read(rd / 'scoring-cost.json')['single_root_tournament_latency']
    ident = read(OUT / 'INPUT-IDENTITY.json')
    support = read(OUT / 'PAIR-SUPPORT.json')
    qual = read(rd / 'INVARIANCE-QUALIFICATION.json')
    eng = read(OUT / 'ENGINEERING-RECEIPT.json')
    over = read(OUT / 'OVERFIT-CHECK.json')
    replay = read(rd / 'REPLAY.json')
    dose = read(OUT / 'DOSE-DIAGNOSTIC.json')
    dose_replay = read(OUT / 'DOSE-DIAGNOSTIC-REPLAY.json')
    ph = read(OUT / 'POSTHOC-OVERLAP.json')
    phb = ph['paired_bootstrap_DEV_relation_net_minus_unary_bt']
    ph_replay = read(OUT / 'POSTHOC-OVERLAP-REPLAY.json')

    def rk(a, view='unrestricted', split='DEV'):
        return M[split][a]['ranking'][view]['all']['selected']

    def pa(a, key, split='DEV', field='root_mean_accuracy'):
        return M[split][a]['pair_accuracy'][key][field]

    s1 = B['pair:S1_sel_gt_same_type_legal_other']
    receipt(OUT / 'DISPOSITION.json', {
        'finding': FINDING, 'survival_rule_output': rule['output'], 'rule_detail': rule, 'seed': 0, 'confirmation_seeds_run': 0,
        'one_sentence_answer': 'No: on these frozen states the antisymmetric Relation Network did not recover within-type preference beyond a matched unary utility '
                               '(gold-type top1 identical; S1 pair accuracy lower), and its relation graph is a transitive utility in disguise.',
        'reason_no_confirmation': 'frozen survival rule not met', 'secondary_dose_diagnostic': 'TRAIN pair accuracy reaches 1.0 for both arms, DEV S1 stays ~0.536',
        'evaluation_opened': False})

    L = []
    A = L.append
    A('# Claudia - antisymmetric pairwise Relation Network tournament\n')
    A(f'Status: complete, seed 0 (primary) + one pre-declared secondary dose diagnostic + one labelled post-hoc slice refinement. **Finding: `{FINDING}`** (frozen rule output: `{rule["output"]}`). '
      f'Fresh-process replay: **{replay["status"]}** (primary), **{dose_replay["status"]}** (dose), **{ph_replay["status"]}** (post-hoc). Protected evaluation unopened.\n')
    A('## Answer\n')
    A('> Does an explicit antisymmetric candidate-vs-candidate relation function recover within-type preference that unary scoring cannot?\n')
    A('**No.** Relation Network minus matched unary Bradley-Terry, epoch 12, 333 eligible DEV roots, paired canonical-root bootstrap:\n')
    A(table([[k, f3(B[key]['a_mean']), f3(B[key]['b_mean']), ci(B[key]), str(B[key]['roots'])] for k, key in (
        ('gold-type top1 (primary; gold-type-only tournament)', 'gold_type_top1'), ('gold-type MRR', 'gold_type_MRR'), ('unrestricted selected top1 (guard)', 'selected_top1'),
        ('unrestricted selected MRR', 'selected_MRR'), ('**S1 selected > same-type legal-other (mechanism)**', 'pair:S1_sel_gt_same_type_legal_other'),
        ('S2 selected > any legal-other', 'pair:S2_sel_gt_legal_other'), ('S3 legal-other > illegal', 'pair:S3_legal_other_gt_illegal'), ('S4 selected > illegal', 'pair:S4_sel_gt_illegal'))],
            ['coordinate', 'Relation Net', 'unary BT', 'delta [95% CI]', 'roots']))
    A(f'\nRule: ranking route **{rule["ranking_route"]}** (gold-type top1 delta {B["gold_type_top1"]["delta"]:+.4f}, need +0.05; MRR delta {B["gold_type_MRR"]["delta"]:+.4f}, need +0.03); '
      f'guard **{rule["selected_top1_not_materially_degraded"]}** (selected top1 delta {B["selected_top1"]["delta"]:+.4f}; the -0.02 limit is missed by 0.001, which does not matter because the route already fails); '
      f'mechanism **{rule["S1_mechanism_moved"]}** (S1 delta {s1["delta"]:+.4f}, need >= +0.10 with a positive lower bound). No confirmation seeds were run and nothing was modified afterwards.\n')
    A('Reading, in order of importance:\n')
    A(f'1. **Within-type there is no relational gain.** Gold-type top1 is identical ({rk("relation_net", "gold_type")["top1"]:.4f} vs {rk("unary_bt", "gold_type")["top1"]:.4f}); the relation net is slightly *worse* on S1 (selected > same-type legal-other: '
      f'{pa("relation_net", "S1_sel_gt_same_type_legal_other"):.3f} vs {pa("unary_bt", "S1_sel_gt_same_type_legal_other"):.3f}). S1 has only {support["complete_populations_DEV"]["S1_sel_gt_same_type_legal_other"]["roots"]} DEV roots / {support["complete_populations_DEV"]["S1_sel_gt_same_type_legal_other"]["pairs"]} pairs, '
      f'so its delta interval is wide (about +/-4 pp); the +0.10 mechanism threshold is far outside it.')
    A(f'2. **It is a utility in disguise.** The learned pair function is almost perfectly transitive: cyclic 3-sets {M["DEV"]["relation_net"]["coherence"]["cyclic_fraction"]["mean"]:.1e} of all triples, transitivity {M["DEV"]["relation_net"]["coherence"]["transitivity"]["mean"]:.6f}; '
      f'a Condorcet winner exists in every root. Structurally it is indistinguishable from a unary utility, so there is no relational structure left for it to exploit.')
    A(f'3. **It learned something different, not something better.** The relation net is clearly better on *cross-type* selected-vs-legal-other comparisons (S2 {B["pair:S2_sel_gt_legal_other"]["delta"]:+.3f}, CI [{B["pair:S2_sel_gt_legal_other"]["ci95"][0]:+.3f}, {B["pair:S2_sel_gt_legal_other"]["ci95"][1]:+.3f}]) and on selected > illegal '
      f'(S4 {B["pair:S4_sel_gt_illegal"]["delta"]:+.3f}); post-hoc, on legal-other pairs that share no non-agent entity with the selected candidate it reaches '
      f'{phb["S2_sel_gt_legal_other_no_overlap_nonagent"]["a_mean"]:.3f} vs {phb["S2_sel_gt_legal_other_no_overlap_nonagent"]["b_mean"]:.3f} for the unary scorer (below chance). '
      'None of this reaches the ranking: unrestricted top1 is lower and gold-type ranking is unchanged.')
    A(f'4. **TRAIN-DEV wall.** S1 pair accuracy is {pa("relation_net", "S1_sel_gt_same_type_legal_other", "TRAIN"):.3f} (Relation Net) / {pa("unary_bt", "S1_sel_gt_same_type_legal_other", "TRAIN"):.3f} (unary) on TRAIN vs {pa("relation_net", "S1_sel_gt_same_type_legal_other"):.3f} / {pa("unary_bt", "S1_sel_gt_same_type_legal_other"):.3f} on DEV. '
      'At the pre-declared extended dose TRAIN S1 is 1.000 for both and DEV stays at 0.536 / 0.535.')
    A('5. This is a statement about *this relation-network construction on these frozen states*, not about pairwise comparison in general.\n')

    A('## Frozen identities\n')
    A(f'- BANK-v3-core synthetic-only release `{ident["bank_v3_core"]["release_identity"]}`; corrected handoff `{ident["bank_v3_core"]["corrected_handoff_sha256"]}`.')
    A(f'- Frozen trained-E inputs (Phase 6A caches), consumed read-only and re-verified against the Phase 6B seal closure ({ident["phase6b"]["artifacts_verified"]} artifacts) and the Phase 6A seal-v02:\n')
    A(table([[k, v['sha256'][:16] + '...', ', '.join(v['verified_against'])] for k, v in ident['consumed'].items()], ['file', 'sha256', 'verified against']))
    A('\nSame endpoint population, canonical primary rendering and TRAIN-only standardisation as the partitioned-PL experiment. Protected/EVAL files never opened.\n')

    A('## Candidate ABI, pair-generation contract and supports\n')
    A('- **Token** (365): `[cs 320; e 32; action-type one-hot 9; argument presence 4]`. Never inputs: gold legality, selected/optimal ID, transition distance, simulator state, candidate order/index, protected truth. Entity IDs are used only to slice diagnostics.')
    A('- **Labels** (TRAIN, from the ordered partition selected > other legal > illegal): selected > legal-other, selected > illegal, legal-other > illegal only; **no** label for legal-other vs legal-other or illegal vs illegal.')
    A('- **Strata / frozen weights:** S1 selected > same-type legal-other (all pairs, 1.00); S2 selected > any legal-other (all, 0.50; S1 is a subset); S3 legal-other > illegal (<= 8 pairs/root, 0.25); S4 selected > illegal (<= 8/root, 0.25). Pairs sampled by `default_rng([seed, epoch, root])`, identical tables for both arms; root-normalised loss; absent strata are absent, never substituted.\n')
    rows = []
    for name in ('S1_sel_gt_same_type_legal_other', 'S2_sel_gt_legal_other', 'S3_legal_other_gt_illegal', 'S4_sel_gt_illegal'):
        t, d, s = support['complete_populations_TRAIN'][name], support['complete_populations_DEV'][name], support['TRAIN_sampled_per_epoch_mean_over_epochs_1_2'][name[:2]]
        rows.append([name, f'{t["roots"]} / {t["pairs"]:,}', f'{d["roots"]} / {d["pairs"]:,}', f'{s["roots"]:.0f} / {s["pairs"]:.0f}'])
    A('Stratum supports (reported before training; roots / pairs):\n')
    A(table(rows, ['stratum', 'TRAIN complete population', 'DEV complete population (evaluation)', 'TRAIN sampled per epoch']))
    A('\n## Architectures (frozen before DEV scoring)\n')
    A(f'- **Common candidate projection** `365 -> 128 -> GELU -> 96`, identical initial weights in both arms (hash `{cost["unary_bt"]["projection_initial_weights_sha256"][:16]}...`).')
    A(f'- **A unary Bradley-Terry:** `u_i = f(P(x_i))`, `r_ij = u_i - u_j`, head `96 -> 297 -> GELU -> 192 -> GELU -> 1`: **{cost["unary_bt"]["parameters"]:,}** parameters.')
    A(f'- **B Relation Network:** `h = P(x)`, `q_ij = phi([h_i; h_j; h_i-h_j; h_i*h_j])`, phi `384 -> 192 -> GELU -> 64 -> GELU -> 1`, `r_ij = q_ij - q_ji` (exactly antisymmetric, `r_ii = 0`): **{cost["relation_net"]["parameters"]:,}** parameters (0.08% apart). Plain layers, no residual/LayerNorm.')
    A('- No self/cross attention, recurrence, LoRA, legality head, Plackett-Luce, cardinality head or graph machinery. Loss: pairwise logistic `-log sigmoid(r_ij)`, root-mean within stratum, mean over roots having the stratum, frozen weighted sum.')
    A('- **Training:** seed 0, 12 epochs, AdamW 3e-4 / wd 0.01, clip 1.0, cosine, root batch 32, FP32, 504 steps on the 1,333 eligible TRAIN roots; epoch 12 scored on CPU/FP32; no checkpoint selection.')
    A('- **Tournament:** `T_i = mean_{j != i} r_ij` (Borda, mean not sum). Primary within-type view = **gold-type-only tournament** (recomputed inside the selected action type). Secondary: full-universe-then-restrict, and a pre-declared **Copeland win-fraction** aggregator (ties by Borda).\n')

    A('## Verification before interpretation\n')
    A(f'{eng["summary"]} (37 tests): antisymmetry `r_ji = -r_ij`, `r_ii = 0`, candidate-permutation equivariance of R and of T, padding invariance, batch packing, pair orientation, mean-tournament order invariance, pair logistic loss vs hand calculation, root-stratum weighting vs brute force, '
      'empty S1 / single-candidate / two-candidate roots, sampling determinism, unary relation == u_i - u_j, gradients through both pair arguments, a **negative-control non-antisymmetric network that the same detector catches**, hand-computed evaluator case, cycle/transitivity vs brute force, tiny synthetic overfit of both arms, and the Borda-vs-Copeland aggregation case.\n')
    A(f'**Real-data TRAIN-only overfit check** (67 roots, real loss and sampler, no DEV contact): **{over["status"]}** - ' + '; '.join(
        f'{a}: S1/S2/S3/S4 = ' + '/'.join(f'{over["results"][a][s]:.2f}' for s in ('S1', 'S2', 'S3', 'S4')) for a in ALL_ARMS) +
      f'. Findings fixed before the freeze: the Relation Network needs ~600 epochs to memorise (a 300-epoch gate was simply too short - not an instrument defect); the converged run showed all labelled pairs at 1.0 but Borda top-1 near 0 '
      f'(unlabelled pair margins hijack a mean of raw logits; Copeland top-1 = 1.0), which is why the Copeland secondary was pre-declared; `receipt()` could leave a half-written file on a serialisation error (made atomic); `paired_bootstrap` returned NaN on empty input (explicit nulls).\n')
    rows = [[k, r['roots'], f'{r["antisymmetry_max"]:.1e}', f'{r["candidate_permutation_R_max"]:.1e}', f'{r["candidate_permutation_T_max"]:.1e}', f'{r["alone_vs_padded_max"]:.1e}', f'{r["batch_packing_max"]:.1e}', f'{r["orientation_max"]:.1e}', 'PASS' if r['pass'] else 'FAIL']
            for k, r in qual['results'].items() if k.endswith('float32')]
    A(f'Real-data qualification (FP32 shown; FP64 also passed; overall **{"PASS" if qual["pass"] else "FAIL"}**; negative control detected: **{qual["negative_control"]["detected_as_violating"]}**, antisymmetry violation {qual["negative_control"]["antisymmetry_max"]:.2f}):\n')
    A(table(rows, ['arm:epoch:split', 'roots', 'antisymmetry max', 'permutation R', 'permutation T', 'alone vs padded', 'batch packing', 'orientation', 'result']))
    A('')

    A('## Candidate ranking (333 eligible DEV roots)\n')
    r = []
    for a in ALL_ARMS:
        u, g, gf, cu, cg = rk(a), rk(a, 'gold_type'), rk(a, 'gold_type_full_universe_then_restrict'), rk(a, 'copeland_unrestricted'), rk(a, 'copeland_gold_type')
        o = M['DEV'][a]['ranking']['unrestricted']['all']['optimal']
        r.append([NAME[a], f3(u['top1']), f3(u['top3']), f3(u['top5']), f3(u['MRR']), f'{u["mean_rank"]:.1f}', f3(g['top1']), f3(g['MRR']), f'{g["mean_rank"]:.2f}', f'{o["top1"]:.3f} / {o["MRR"]:.3f}'])
    r.append(['uniform chance', '0.019', '', '', '', '', '0.114', '0.310', '', ''])
    for label, v in ctx['references'].items():
        r.append([f'context: {label}', f3(v['top1']), '', '', f3(v['MRR']), '', f3(v['gold_type_top1']), f3(v['gold_type_MRR']), '', ''])
    A(table(r, ['arm', 'top1', 'top3', 'top5', 'MRR', 'mean rank', 'gold-type top1', 'gold-type MRR', 'gold-type mean rank', 'optimal top1 / MRR']))
    A('\nGold-type metrics use the **gold-type-only tournament** (primary); gold type is diagnostic only. Optimal-set and selected endpoints coincide on this population. Context rows are sealed sibling results on the same 333 roots; they are **not** the control (the control is matched unary BT).\n')
    r = []
    for a in ALL_ARMS:
        r.append([NAME[a]] + [f3(rk(a, v)['top1']) + ' / ' + f3(rk(a, v)['MRR']) for v in ('unrestricted', 'copeland_unrestricted', 'gold_type', 'gold_type_full_universe_then_restrict', 'copeland_gold_type')])
    A('Tournament aggregators (top1 / MRR):\n')
    A(table(r, ['arm', 'Borda, full universe', 'Copeland, full universe', 'Borda, gold-type-ONLY (primary)', 'Borda full universe then restrict', 'Copeland, gold-type-only']))
    A(f'\nCopeland (secondary, pre-declared) does not rescue the relation net on DEV (selected top1 {B["copeland_selected_top1"]["a_mean"]:.3f} vs {B["copeland_selected_top1"]["b_mean"]:.3f}; gold-type top1 delta {B["copeland_gold_type_top1"]["delta"]:+.3f}). '
      f'On TRAIN the Borda aggregation is visibly hijacked by unlabelled pair margins (Relation Net TRAIN top1 {rk("relation_net", split="TRAIN")["top1"]:.3f} vs Copeland {rk("relation_net", "copeland_unrestricted", "TRAIN")["top1"]:.3f}; unary {rk("unary_bt", split="TRAIN")["top1"]:.3f} for both), so local preference and tournament ranking can diverge.\n')

    A('## Pairwise discrimination (complete DEV populations; accuracy ties = 1/2)\n')
    names = [('S1 selected > same-type legal-other (primary mechanism)', 'S1_sel_gt_same_type_legal_other'), ('S2 selected > any legal-other', 'S2_sel_gt_legal_other'),
             ('S3 legal-other > illegal', 'S3_legal_other_gt_illegal'), ('S4 selected > illegal', 'S4_sel_gt_illegal'), ('selected > every same-type alternative', 'sel_gt_any_same_type_alternative')]
    rows = []
    for label, key in names:
        a, b = M['DEV']['relation_net']['pair_accuracy'][key], M['DEV']['unary_bt']['pair_accuracy'][key]
        rows.append([label, a['roots'], f'{a["pairs"]:,}', f'{a["pooled_accuracy"]:.3f} / {a["root_mean_accuracy"]:.3f}', f'{b["pooled_accuracy"]:.3f} / {b["root_mean_accuracy"]:.3f}', ci(B['pair:' + key])])
    A(table(rows, ['relation', 'contributing roots', 'pairs', 'Relation Net pooled / root-mean', 'unary BT pooled / root-mean', 'root-mean delta [95% CI]']))
    A('\nRoot-mean is the estimand for inference (root = bootstrap unit); pooled pair accuracy is shown because the pair populations are very unequal (S3 has 50,048 pairs over 333 roots).\n')
    A('Slices of the labelled pairs (selected > legal-other, selected > illegal, legal-other > illegal):\n')
    rows = []
    for label, key in (('same action type', 'slice_same_type'), ('different action type', 'slice_different_type'), ('both legal (= S2)', 'slice_both_legal'), ('one illegal (S3 + S4)', 'slice_one_illegal'),
                       ('argument overlap (FROZEN definition: any shared entity)', 'slice_argument_overlap'), ('no argument overlap (FROZEN definition)', 'slice_no_argument_overlap')):
        a, b = M['DEV']['relation_net']['pair_accuracy'][key], M['DEV']['unary_bt']['pair_accuracy'][key]
        rows.append([label, f'{a["pairs"]:,}', f3(a['pooled_accuracy']), f3(b['pooled_accuracy']), ci(B['pair:' + key]) if B['pair:' + key]['delta'] is not None else 'empty'])
    A(table(rows, ['slice', 'pairs', 'Relation Net pooled', 'unary BT pooled', 'root-mean delta [95% CI]']))
    A('\n**The frozen argument-overlap slice is degenerate:** slot 0 of the candidate arguments is the *agent*, shared by every action of a root, so every labelled pair "overlaps" and the no-overlap slice is empty. '
      'This is a defect in the pre-specified slice definition (not in any scored ranking or pair number). It is reported as degenerate rather than redefined; a **post-hoc, clearly labelled** refinement on the non-agent slots (1-3) follows.\n')
    rows = []
    for label, key in (('all labelled pairs sharing a non-agent entity', 'labelled_overlap_nonagent'), ('all labelled pairs sharing none', 'labelled_no_overlap_nonagent'),
                       ('S2 (selected > legal-other), shares a non-agent entity', 'S2_sel_gt_legal_other_overlap_nonagent'), ('S2 (selected > legal-other), shares none', 'S2_sel_gt_legal_other_no_overlap_nonagent'),
                       ('S1 (same-type legal-other), shares a non-agent entity', 'S1_sel_gt_same_type_legal_other_overlap_nonagent')):
        a, b = ph['results']['relation_net:DEV'][key], ph['results']['unary_bt:DEV'][key]
        rows.append([label, a['roots'], f'{a["pairs"]:,}', f3(a['root_mean_accuracy']), f3(b['root_mean_accuracy']), ci(phb[key])])
    A('Post-hoc non-agent overlap (root-mean accuracy; outside the contract and the survival rule):\n')
    A(table(rows, ['slice', 'roots', 'pairs', 'Relation Net', 'unary BT', 'delta [95% CI]']))
    A('\nEvery S1 pair (same-type legal-other) shares a non-agent entity with the selected candidate, so S1 cannot be split further. The relation net\'s S2 gain is concentrated where the selected and legal-other candidates share *no* entity '
      '(necessarily different action types, since every same-type legal-other pair shares a non-agent entity), where the unary scorer is below chance - the relation net learned cross-type selection structure, which unary utilities represent poorly, but that is not the within-type problem.\n')

    A('## Candidate-count bands (descriptive; no band reaches the 200-root floor)\n')
    rows = []
    for band in ('1-28', '29-64', '65-128', '129-171'):
        a, b = cmp_['candidate_count_bands']['relation_net'][band], cmp_['candidate_count_bands']['unary_bt'][band]
        if a['roots']:
            rows.append([band, a['roots'], f'{a.get("S1_root_mean_accuracy") or float("nan"):.3f} / {b.get("S1_root_mean_accuracy") or float("nan"):.3f}', f'{a["selected_top1"]:.3f} / {b["selected_top1"]:.3f}', f'{a["gold_type_top1"]:.3f} / {b["gold_type_top1"]:.3f}'])
    A(table(rows, ['candidates', 'eligible roots', 'S1 (RN / BT)', 'selected top1 (RN / BT)', 'gold-type top1 (RN / BT)']))
    A('\nNo band shows a relational advantage; the 1-28 band has 17 roots and 129-171 has 1.')
    A('Per action type (only MOVE, 249 roots, reaches the 200-root floor): gold-type top1 on MOVE Relation Net / unary: ' + ' / '.join(f'{M["DEV"][a]["per_action_type"]["MOVE"]["gold_type"]["top1"]:.3f}' for a in ('relation_net', 'unary_bt')) + '. Other types are descriptive only.\n')

    A('## Tournament coherence (descriptive, not a gate)\n')
    rows = []
    for a in ALL_ARMS:
        c = M['DEV'][a]['coherence']
        rows.append([NAME[a], f'{c["cyclic_fraction"]["mean"]:.2e}', f'{c["transitivity"]["mean"]:.6f}', f3(c['condorcet_winner']['mean']), f3(c['selected_is_condorcet_winner']['mean']),
                     f'{c["selected_T"]["mean"]:+.2f}', f'{c["margin_vs_runner_up"]["mean"]:+.2f}'])
    A(table(rows, ['arm', 'cyclic 3-set fraction', 'transitivity: P(r_ik>0 given r_ij>0 and r_jk>0)', 'Condorcet winner exists', 'selected is Condorcet winner', 'selected tournament score (mean)', 'selected margin over runner-up (mean)']))
    A('\nThe unary arm is perfectly transitive by construction (a sanity check of the diagnostic). The relation net is within rounding of it: it did not learn a context-sensitive, cyclic preference structure. '
      'Mean selected-vs-runner-up margin is negative for both (the selected candidate is usually not the tournament winner).\n')

    A('## Training dynamics and the TRAIN-DEV wall (frozen dose; recorded every epoch, never used for selection)\n')
    rows = []
    for e in (0, 1, 2, 4, 8, 12):
        row = [e]
        for a in ALL_ARMS:
            t = traj[a][e]
            row += [f'{t["TRAIN_monitor"]["S1"]:.3f}', f'{t["DEV_monitor"]["S1"]:.3f}', f'{t["TRAIN_monitor"]["S3"]:.3f}', f'{t["TRAIN_monitor"]["selected_top1"]:.3f}', f'{t["DEV_monitor"]["selected_top1"]:.3f}']
        rows.append(row)
    A(table(rows, ['epoch'] + [f'{n} {c}' for n in ('unary', 'relation') for c in ('TRAIN S1', 'DEV S1', 'TRAIN S3', 'TRAIN top1', 'DEV top1')]))
    A(f'\nTRAIN S1 rises to {pa("relation_net", "S1_sel_gt_same_type_legal_other", "TRAIN"):.2f} / {pa("unary_bt", "S1_sel_gt_same_type_legal_other", "TRAIN"):.2f} while DEV S1 stays within 0.47-0.60 throughout: relational memorisation, not generalisation. '
      '(The Relation Network\'s epoch-1 DEV S1 of 0.571 is a monitoring record, not selected on.)\n')

    A('## Pre-declared secondary dose diagnostic (outside the survival rule)\n')
    A('Declared in the frozen specification and `DOSE-DIAGNOSTIC-PLAN.json` before any training; run regardless of the primary result: both arms, lr 3e-3, 60 epochs, everything else identical.\n')
    rows = []
    for a in ALL_ARMS:
        dd_, tt = dose['final_epoch_metrics'][f'{a}:DEV']['metrics'], dose['final_epoch_metrics'][f'{a}:TRAIN']['metrics']
        du, dg, tu = dd_['ranking']['unrestricted']['all']['selected'], dd_['ranking']['gold_type']['all']['selected'], tt['ranking']['unrestricted']['all']['selected']
        p, tp = dd_['pair_accuracy'], tt['pair_accuracy']
        rows.append([NAME[a], f3(tp['S1_sel_gt_same_type_legal_other']['root_mean_accuracy']), f3(p['S1_sel_gt_same_type_legal_other']['root_mean_accuracy']), f3(tp['S3_legal_other_gt_illegal']['root_mean_accuracy']),
                     f3(p['S3_legal_other_gt_illegal']['root_mean_accuracy']), f3(tu['top1']), f3(du['top1']), f3(dg['top1']), f'{dd_["coherence"]["cyclic_fraction"]["mean"]:.1e}'])
    A(table(rows, ['arm (lr 3e-3, 60 ep)', 'TRAIN S1', 'DEV S1', 'TRAIN S3', 'DEV S3', 'TRAIN top1', 'DEV top1', 'DEV gold-type top1', 'DEV cyclic fraction']))
    b = dose['paired_bootstrap_DEV']
    A(f'\nBoth arms memorise S1 on TRAIN (1.000) and DEV stays at 0.535/0.536: relation net minus unary S1 {b["pair:S1_sel_gt_same_type_legal_other"]["delta"]:+.3f} '
      f'[{b["pair:S1_sel_gt_same_type_legal_other"]["ci95"][0]:+.3f}, {b["pair:S1_sel_gt_same_type_legal_other"]["ci95"][1]:+.3f}]. The one nominally positive gap - gold-type top1 {b["gold_type_top1"]["delta"]:+.3f} '
      f'[{b["gold_type_top1"]["ci95"][0]:+.3f}, {b["gold_type_top1"]["ci95"][1]:+.3f}] - comes from the *unary* arm collapsing at this dose (gold-type top1 {dose["final_epoch_metrics"]["unary_bt:DEV"]["metrics"]["ranking"]["gold_type"]["all"]["selected"]["top1"]:.3f}, below the 0.114 chance level), '
      f'not from the relation net improving (it falls from 0.153 to {dose["final_epoch_metrics"]["relation_net:DEV"]["metrics"]["ranking"]["gold_type"]["all"]["selected"]["top1"]:.3f}); selected top1 delta is {b["selected_top1"]["delta"]:+.3f} [{b["selected_top1"]["ci95"][0]:+.3f}, {b["selected_top1"]["ci95"][1]:+.3f}]. '
      'With enough dose the relation net starts to show a few cycles (0.2% of triples) but remains essentially transitive. This does not change the disposition.\n')

    A('## Cost, runtime, memory, latency\n')
    A(table([[NAME[a], f'{cost[a]["parameters"]:,}', f'{cost[a]["pure_training_seconds"]:.0f}', f'{dose["costs"][a]["pure_training_seconds"]:.0f}', f'{cost[a]["peak_cuda_memory_bytes"]/1e6:.0f}', f'{lat[a]["width_60"]["cpu"]["median_ms"]:.1f} / {lat[a]["width_150"]["cpu"]["median_ms"]:.1f}',
             f'{lat[a]["width_60"]["cuda"]["median_ms"]:.1f} / {lat[a]["width_150"]["cuda"]["median_ms"]:.1f}'] for a in ALL_ARMS],
            ['arm', 'parameters', 'train s (12 ep)', 'train s (dose, 60 ep)', 'peak CUDA MB (training)', 'CPU ms/root tournament (N=60 / 138)', 'GPU ms/root tournament (N=60 / 138)']))
    A('\nThe relation net needs the full N x N pair matrix at inference (O(N^2) pair evaluations): ~8x (N=60) to ~34x (N=138) the CPU latency of the unary arm and ~2.6x the training memory; training itself is cheap because it samples ~20 pairs per root.\n')

    A('## Outcome catalogue\n')
    A(table([
        ['Relation >> unary on same-type legal pairs and ranking improves', 'no'],
        ['Relation improves pair accuracy but tournament ranking stays weak', 'partly: better cross-type S2/S4 pair accuracy, no S1 gain, ranking not improved (Copeland does not rescue it)'],
        ['Relation ~ unary (pair interaction adds little beyond scalar utility)', '**yes** for within-type: gold-type top1 identical, S1 slightly lower, graph transitive to ~1e-6'],
        ['Relation learns legal-vs-illegal only (coarse partition trap)', 'no: its S3 is lower than unary\'s; its gains are cross-type selected comparisons'],
        ['TRAIN pair accuracy high, DEV near chance', f'**yes**: S1 {pa("relation_net","S1_sel_gt_same_type_legal_other","TRAIN"):.2f} -> {pa("relation_net","S1_sel_gt_same_type_legal_other"):.2f}; at the dose diagnostic 1.00 -> 0.54'],
        ['Relation creates many cycles', 'no: essentially none']], ['pre-listed outcome', 'observed']))
    A('\n## What this does and does not conclude\n')
    A('- Concluded: an exactly antisymmetric pairwise relation function, given the same labels, data and dose as a matched unary utility, did not recover within-type preference on these frozen trained-E candidate states; what it learned is transitive and utility-like, and it memorises TRAIN relations that do not transfer.')
    A('- Not concluded: that pairwise comparison cannot help with other inputs or architectures (attention, richer pair features, cross-candidate context were excluded by design); that a different pair-sampling or loss scheme would fail; anything about other seeds (none run: the rule was not met); anything about unseen renderings.')
    A('- Caveats: (a) S1, the primary mechanistic coordinate, has only 134 DEV roots / 185 pairs, so a +0.10 effect would be hard to certify and a small effect cannot be excluded; (b) the frozen argument-overlap slice was degenerate (post-hoc refinement provided); (c) the unary control does substantially worse on S2 than the earlier CE scorer '
      f'({ctx["references"].get("Partitioned-PL experiment CE scorer", {}).get("S2_sel_gt_legal_other", float("nan")):.3f} on the same population), because the frozen stratum weights deliberately emphasise the hard S1 stratum; (d) the dose diagnostic is single-dose and exploratory in purpose; (e) context rows are sealed sibling results, not the control.')
    A('- The next experiment is **not** started from this one.\n')

    A('## Artifacts\n')
    A(table([[NAME[a], 'epoch 0', hashes[a][f'{a}-epoch00.pt'][:20] + '...', 'epoch 12 (scored)', hashes[a][f'{a}-epoch12.pt'][:20] + '...'] for a in ALL_ARMS], ['arm', '', 'sha256', '', 'sha256']))
    A('\n`SPECIFICATION.json` (frozen before DEV scoring) - `INPUT-IDENTITY.json` - `PAIR-SUPPORT.json` - `OVERFIT-CHECK.json` - `ENGINEERING-RECEIPT.json` - `runs/seed0/` (checkpoints, per-root vectors, metrics, `COMPARISON.json`, `INVARIANCE-QUALIFICATION.json`, `REPLAY.json`, `scoring-cost.json`) - '
      '`DOSE-DIAGNOSTIC-PLAN.json` / `DOSE-DIAGNOSTIC.json` / `DOSE-DIAGNOSTIC-REPLAY.json` / `dose-diagnostic/` - `POSTHOC-OVERLAP.json` / `POSTHOC-OVERLAP-REPLAY.json` - `CONTEXT.json` - `DISPOSITION.json` - `ANALYSIS-ADDENDUM.json` - `SEALED.json`.')
    (OUT / 'REPORT.md').open('x', encoding='utf-8').write('\n'.join(L) + '\n')
    print('REPORT written;', FINDING)


if __name__ == '__main__':
    main()
