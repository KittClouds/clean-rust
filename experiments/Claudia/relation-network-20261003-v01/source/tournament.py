"""Evaluation of a pairwise arm: full relation matrix -> tournament scores -> ranking, pair accuracy, coherence diagnostics.

Tournament (Borda-style) score of candidate i in universe U:   T_i = (1 / (|U| - 1)) * sum_{j in U, j != i} r_ij        (0 if |U| = 1)
  * FULL-universe tournament: U = all valid candidates      -> unrestricted ranking.
  * GOLD-TYPE-ONLY tournament (PRIMARY within-type diagnostic): U = candidates sharing the selected candidate's action type, the
    tournament RE-COMPUTED inside that universe (not a filtered full-universe score). Gold type is diagnostic only, never an input.
  * 'full-universe tournament then restrict' is reported as a secondary view.
  * SECONDARY aggregator (pre-declared, outside the survival rule): COPELAND win-fraction W_i = |{j: r_ij > 0}| / (|U| - 1), ties broken by the
    Borda score T (lexicographic: W first, then T). It ignores logit magnitude, which the mean-logit Borda score does not.
For the unary arm r_ij = u_i - u_j, so T is a monotone transform of u inside any universe and both views rank exactly by u.

Pair accuracy = P(r_winner,loser > 0), ties counting 1/2, over the COMPLETE labelled populations (never the sampled training pairs):
  S1 selected > same-type legal-other   S2 selected > any legal-other   S3 legal-other > illegal   S4 selected > illegal
  (+ selected > every same-type alternative). Slices over the union of labelled pairs: same/different action type, both-legal /
  one-illegal, argument overlap / none (entity ids are used ONLY to slice, never as a model input).
Coherence (descriptive, not a gate): fraction of cyclic 3-sets, Condorcet winner frequency, selected-is-Condorcet-winner, selected
tournament margin and margin over the runner-up, and approximate transitivity P(r_ik > 0 | r_ij > 0, r_jk > 0).
"""
import torch

import data as dd
import metrics
from common import BANDS

POPS = ['S1_sel_gt_same_type_legal_other', 'S2_sel_gt_legal_other', 'S3_legal_other_gt_illegal', 'S4_sel_gt_illegal', 'sel_gt_any_same_type_alternative',
        'slice_same_type', 'slice_different_type', 'slice_both_legal', 'slice_one_illegal', 'slice_argument_overlap', 'slice_no_argument_overlap']


def tournament_scores(R, universe):
    """R [B,N,N], universe [B,N] bool -> [B,N] mean relation of each candidate against the others in the universe (0 outside)."""
    n = R.shape[1]
    eye = torch.eye(n, dtype=torch.bool, device=R.device)[None]
    pair = universe[:, :, None] & universe[:, None, :] & ~eye
    size = universe.sum(1).clamp_min(2) - 1
    return ((R * pair).sum(2) / size[:, None]) * universe


def _overlap(ent):
    """[B,N,4] entity ids (-1 = empty slot) -> [B,N,N] bool: the two candidates share at least one argument entity."""
    a, b = ent[:, :, None, :, None], ent[:, None, :, None, :]
    return ((a == b) & (a >= 0)).flatten(3).any(-1)


@torch.no_grad()
def evaluate(model, D, stats, D_tok=None, chunk=4):
    """Everything for one pairwise arm on one endpoint-eligible root set. Returns (metrics dict, per-root vectors dict)."""
    model.eval()
    D_tok = D if D_tok is None else D_tok
    t = D['targets']
    Rn = D['R']
    Tfull, Ttype = torch.zeros(Rn, 171), torch.zeros(Rn, 171)
    Cfull, Ctype = torch.zeros(Rn, 171, dtype=torch.float64), torch.zeros(Rn, 171, dtype=torch.float64)
    wins = {p: torch.zeros(Rn) for p in POPS}
    npairs = {p: torch.zeros(Rn) for p in POPS}
    coh = {k: torch.full((Rn,), float('nan')) for k in
           ('cyclic_fraction', 'condorcet_winner', 'selected_is_condorcet_winner', 'transitivity', 'tied_pairs', 'margin_vs_runner_up', 'selected_T')}
    for i0 in range(0, Rn, chunk):
        idx = torch.arange(i0, min(i0 + chunk, Rn))
        x, _, _ = dd.tokens(D_tok, idx.to(x_device(D_tok)), stats)
        R = model.relation_matrix(x).float().cpu()
        n = R.shape[1]
        m, typ = t['mask'][idx, :n], t['types'][idx, :n]
        legal, sel, ent = D['legal'][idx, :n] & m, t['selected'][idx], D['ent'][idx, :n].long()
        oh = torch.zeros_like(m)
        oh.scatter_(1, sel[:, None], True)
        eye = torch.eye(n, dtype=torch.bool)[None]
        pair = m[:, :, None] & m[:, None, :] & ~eye
        ts = typ.gather(1, sel[:, None])
        m_type = m & (typ == ts)
        Tfull[idx, :n] = tournament_scores(R, m)
        Ttype[idx, :n] = tournament_scores(R, m_type)
        Aw = (R > 0) & pair
        wf = Aw.sum(2).double() / (m.sum(1).clamp_min(2) - 1)[:, None].double()
        wt = (Aw & m_type[:, :, None] & m_type[:, None, :]).sum(2).double() / (m_type.sum(1).clamp_min(2) - 1)[:, None].double()
        Cfull[idx, :n] = (wf * 1e6 + Tfull[idx, :n].double()) * m
        Ctype[idx, :n] = (wt * 1e6 + Ttype[idx, :n].double()) * m_type
        P1, P2, P3 = oh, legal & ~oh, m & ~legal
        S2, S4, S3 = P1[:, :, None] & P2[:, None, :], P1[:, :, None] & P3[:, None, :], P2[:, :, None] & P3[:, None, :]
        same_t = typ[:, :, None] == typ[:, None, :]
        L = S2 | S3 | S4
        ov = _overlap(ent)
        W = {'S1_sel_gt_same_type_legal_other': S2 & same_t, 'S2_sel_gt_legal_other': S2, 'S3_legal_other_gt_illegal': S3, 'S4_sel_gt_illegal': S4,
             'sel_gt_any_same_type_alternative': P1[:, :, None] & (m_type & ~oh)[:, None, :],
             'slice_same_type': L & same_t, 'slice_different_type': L & ~same_t, 'slice_both_legal': S2, 'slice_one_illegal': S3 | S4,
             'slice_argument_overlap': L & ov, 'slice_no_argument_overlap': L & ~ov}
        correct = (R > 0).float() + 0.5 * (R == 0).float()
        for p in POPS:
            wins[p][idx] = (correct * W[p]).sum((1, 2))
            npairs[p][idx] = W[p].sum((1, 2)).float()
        # coherence of the full-universe relation graph
        A = (R > 0) & pair
        deg = A.sum(2).float()
        nu = m.sum(1).float()
        tri = nu * (nu - 1) * (nu - 2) / 6
        cyc = tri - (deg * (deg - 1) / 2 * m).sum(1)
        A2 = A.float() @ A.float()
        ok = tri > 0
        coh['cyclic_fraction'][idx] = torch.where(ok, cyc / tri.clamp_min(1), torch.full_like(tri, float('nan')))
        coh['condorcet_winner'][idx] = ((deg == (nu[:, None] - 1)) & m).any(1).float()
        coh['selected_is_condorcet_winner'][idx] = (deg.gather(1, sel[:, None]).squeeze(1) == nu - 1).float()
        coh['transitivity'][idx] = (A.float() * A2).sum((1, 2)) / A2.sum((1, 2)).clamp_min(1)
        coh['tied_pairs'][idx] = (((R == 0) & pair).sum((1, 2)) / 2).float()
        Tf = Tfull[idx, :n]
        coh['selected_T'][idx] = Tf.gather(1, sel[:, None]).squeeze(1)
        runner = Tf.masked_fill(~m | oh, float('-inf')).max(1).values
        coh['margin_vs_runner_up'][idx] = coh['selected_T'][idx] - runner
    # ranking: full-universe tournament (unrestricted) and gold-type-ONLY tournament (primary within-type)
    res_full, raw_full = metrics.rank_all(Tfull, D)
    res_type, raw_type = metrics.rank_all(Ttype, D)
    res_cfull, raw_cfull = metrics.rank_all(Cfull, D)
    res_ctype, raw_ctype = metrics.rank_all(Ctype, D)
    ranking = {'unrestricted': res_full['unrestricted'], 'gold_type': res_type['gold_type'],
               'gold_type_full_universe_then_restrict': res_full['gold_type'],
               'copeland_unrestricted': res_cfull['unrestricted'], 'copeland_gold_type': res_ctype['gold_type']}
    raw_primary = {'unrestricted': raw_full['unrestricted'], 'gold_type': raw_type['gold_type']}
    vec = metrics.per_root_vectors(raw_primary, D)
    sec = metrics.per_root_vectors({'unrestricted': raw_full['unrestricted'], 'gold_type': raw_full['gold_type']}, D)
    vec['gold_type_full_restrict_top1'], vec['gold_type_full_restrict_mrr'] = sec['gold_type_top1'], sec['gold_type_mrr']
    cv = metrics.per_root_vectors({'unrestricted': raw_cfull['unrestricted'], 'gold_type': raw_ctype['gold_type']}, D)
    vec['copeland_unrestricted_top1'], vec['copeland_unrestricted_mrr'] = cv['unrestricted_top1'], cv['unrestricted_mrr']
    vec['copeland_gold_type_top1'], vec['copeland_gold_type_mrr'] = cv['gold_type_top1'], cv['gold_type_mrr']
    pair_summary, nanvec = {}, torch.full((Rn,), float('nan'))
    for p in POPS:
        ok = npairs[p] > 0
        pair_summary[p] = {'roots': int(ok.sum()), 'pairs': int(npairs[p].sum()),
                           'pooled_accuracy': float(wins[p].sum() / npairs[p].sum()) if npairs[p].sum() > 0 else None,
                           'root_mean_accuracy': float((wins[p][ok] / npairs[p][ok]).mean()) if ok.any() else None}
        vec['pair:' + p] = torch.where(ok, wins[p] / npairs[p].clamp_min(1), nanvec)
    count = t['mask'].sum(1)
    el = t['selected_eligible']
    bands = {}
    s1v = vec['pair:S1_sel_gt_same_type_legal_other']
    for label, lo, hi in BANDS:
        g = el & (count >= lo) & (count <= hi)
        e = {'roots': int(g.sum())}
        if g.any():
            v = s1v[g]
            e['S1_root_mean_accuracy'] = float(v[~torch.isnan(v)].mean()) if bool((~torch.isnan(v)).any()) else None
            e['selected_top1'] = float(vec['unrestricted_top1'][g].mean())
            e['gold_type_top1'] = float(vec['gold_type_top1'][g].mean())
        bands[label] = e
    coherence = {}
    for k, v in coh.items():
        ok = ~torch.isnan(v)
        coherence[k] = {'roots': int(ok.sum()), 'mean': float(v[ok].mean()) if ok.any() else None}
    out = {'ranking': ranking, 'pair_accuracy': pair_summary, 'coherence': coherence, 'candidate_count_bands': bands,
           'per_action_type': metrics.per_type(raw_primary, D)}
    vec.update({'coh:' + k: v for k, v in coh.items()})
    return out, vec


def x_device(D):
    return D['c'].device


def compact(m):
    pa, rk = m['pair_accuracy'], m['ranking']
    return {'selected_top1': rk['unrestricted']['all']['selected']['top1'], 'selected_MRR': rk['unrestricted']['all']['selected']['MRR'],
            'gold_type_top1': rk['gold_type']['all']['selected']['top1'], 'gold_type_MRR': rk['gold_type']['all']['selected']['MRR'],
            'S1': pa['S1_sel_gt_same_type_legal_other']['root_mean_accuracy'], 'S2': pa['S2_sel_gt_legal_other']['root_mean_accuracy'],
            'S3': pa['S3_legal_other_gt_illegal']['root_mean_accuracy'], 'S4': pa['S4_sel_gt_illegal']['root_mean_accuracy'],
            'copeland_top1': rk['copeland_unrestricted']['all']['selected']['top1'], 'copeland_gold_type_top1': rk['copeland_gold_type']['all']['selected']['top1'],
            'cyclic_fraction': m['coherence']['cyclic_fraction']['mean']}
