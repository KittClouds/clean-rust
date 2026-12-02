"""Unit tests for the world-state campaign (run before any model contact beyond smoke):  python -B test_all.py

ABI faithfulness (no teacher leakage, oracle == targets), deterministic legality, id/candidate/token/padding invariances of every architecture,
graph/binding-tensor construction on a hand-built root, per-root loss weighting, sampler/split hygiene, metric hand-cases, recurrent full-backprop."""
import copy
import pickle
import sys
import unittest

import numpy as np
import torch

import archs
import core
import data
import evaluate as ev
import oracle
import train
from common import CACHE, STAGES

torch.manual_seed(0)
RECS = pickle.load(open(CACHE / 'roots-DEV.pkl', 'rb'))
ITEMS = data.tensorize('DEV')
SMALL = {'ruler': dict(d=32, heads=2), 'ruler_deep': dict(d=32, heads=2), 'graph': dict(d=32), 'recurrent': dict(d=32), 'tp': dict(d=32, hidden=64, heads=4), 'experts': dict(d=32, heads=2),
         'film': dict(d=32, heads=2), 'slots': dict(d=32, slots=8, heads=2), 'proof': dict(d=32), 'recurrent_cond': dict(d=32), 'energy': dict(d=32, heads=2)}


def pick(stage, n=3):
    return [k for k, it in enumerate(ITEMS) if it['stage'] == STAGES.index(stage)][:n]


MIX = pick('grounding', 2) + pick('uncertainty', 2) + pick('integration', 2) + pick('integrated-acquisition', 1)


class TestABI(unittest.TestCase):
    def test_oracle_matches_targets(self):
        bad = tot = 0
        stages = set()
        for r in RECS:
            ix = oracle.world_index(r['inp'])
            amap = {a['id']: a for a in r['inp']['actions']}
            for c in r['tgt']['candidates']:
                for cid, st in c['clauses']:
                    tot += 1
                    if oracle.clause_status(ix, amap[c['id']], cid) != st:
                        bad += 1
                        stages.add(r['stage'])
        self.assertLess(bad / tot, 5e-4)
        self.assertEqual(stages - {'uncertainty'}, set(), 'residual oracle mismatches must be confined to hidden-container ambiguity (uncertainty stage)')

    def test_inputs_independent_of_targets(self):
        for r in RECS[:50:7]:
            r2 = copy.deepcopy(r)
            for c in r2['tgt']['candidates']:
                c['clauses'] = [(cid, 'VIOLATED') for cid, _ in c['clauses']]
                c['legality'], c['permission'] = 'CERTAIN_ILLEGAL', False
            r2['tgt']['fact_queries'] = [(k, 'UNKNOWN') for k, _ in r2['tgt']['fact_queries']]
            a, b = data.tokenize_root(r), data.tokenize_root(r2)
            for k in ['tok', 'c_type', 'c_role', 'c_ent', 'n_ent']:
                self.assertTrue(np.array_equal(a[k], b[k]), k)
            self.assertTrue(np.array_equal(a['q'][:, :4], b['q'][:, :4]))

    def test_legality_composition_exact(self):
        ok = n = 0
        for it in ITEMS[::7]:
            pl = data.compose_legality(torch.as_tensor(it['y_clause'].astype(np.int64))).numpy()
            names = np.array(['CERTAIN_LEGAL', 'CERTAIN_ILLEGAL', 'UNRESOLVED'])[pl]
            ok += (names == np.array(it['legality'])).sum()
            n += len(names)
        self.assertEqual(ok, n)

    def test_clause_is_function_of_query_atom(self):
        for it in ITEMS[::9]:
            y, p, yq = it['y_clause'], it['y_ptr'], it['y_q']
            sign = it['y_sign']
            for c in range(y.shape[0]):
                for k in range(y.shape[1]):
                    if y[c, k] in (0, 1, 2) and p[c, k] >= 0:
                        s = int(yq[p[c, k]])
                        if sign[c, k] and s in (0, 1):
                            s = 1 - s
                        if y[c, k] != s:                      # only uncertainty hidden-container cases may disagree
                            self.assertEqual(STAGES[it['stage']], 'uncertainty')

    def test_make_ids_orthonormal_and_seeded(self):
        b = data.collate([ITEMS[0], ITEMS[1]])
        g1 = torch.Generator().manual_seed(1)
        a = core.make_ids(b, g1)
        g = a @ a.transpose(1, 2) / core.D_ID
        self.assertTrue(torch.allclose(g, torch.eye(40)[None].expand(2, -1, -1), atol=1e-4))
        c = core.make_ids(b, torch.Generator().manual_seed(1))
        d = core.make_ids(b, torch.Generator().manual_seed(2))
        self.assertTrue(torch.equal(a, c))
        self.assertFalse(torch.allclose(a, d))

    def test_no_silent_truncation(self):
        self.assertLessEqual(max(len(it['tok']) for it in ITEMS), 256)
        self.assertEqual(max(it['n_ent'] for it in ITEMS), 40)
        self.assertLessEqual(max(len(it['c_type']) for it in ITEMS), 83)


class TestGraph(unittest.TestCase):
    def test_build_graph_hand_root(self):
        # entities 0..4; AT(0,1) CONNECTED(1,2) STATE(3 active) HOLDS(0,4) gate on edge (1,2) with cond (3 activation active) goal AT(0,2)
        tok = [(0, 0, 0, 0, 1, -1, 0, 0), (0, 1, 0, 1, 2, -1, 0, 0), (0, 2, 3, 3, -1, -1, 0, 0), (0, 3, 0, 0, 4, -1, 0, 0),
               (2, 10, 3, 1, 2, 3, 0, 0), (1, 6, 0, 1, 2, -1, 0, 0), (1, 8, 0, 0, -1, -1, 0, 0), (4, 0, 0, 0, 2, -1, 0, 0)]
        it = copy.deepcopy(ITEMS[0])
        it['tok'] = np.array(tok, np.float32)
        it['n_ent'] = 5
        g = archs.__dict__['ARCHS']  # noqa
        from graph import CH, MAX_ENT, build_graph
        gr = build_graph(data.collate([it]))
        rel, nf = gr['rel'][0], gr['nf'][0]
        self.assertEqual(rel[0, 1, CH['AT']].item(), 1)
        self.assertEqual(rel[1, 2, CH['CONNECTED']].item(), 1)
        self.assertEqual(rel[0, 4, CH['HOLDS']].item(), 1)
        self.assertEqual(rel[1, 2, CH['S_BLOCKED']].item(), 1)
        self.assertEqual(rel[0, 2, CH['G_AT']].item(), 1)
        self.assertEqual(rel[MAX_ENT, 1, CH['GS']].item(), 1)
        self.assertEqual(rel[MAX_ENT, 2, CH['GD']].item(), 1)
        self.assertEqual(rel[MAX_ENT, 3, CH['GC']].item(), 1)
        self.assertEqual(rel[1, 2, CH['GE']].item(), 1)
        self.assertEqual(nf[3, 2].item(), 1)              # state fact: activation-active is aux 3 -> feature 2
        self.assertEqual(nf[0, 4].item(), 1)              # location slot declared
        self.assertEqual(nf[MAX_ENT, 23].item(), 1)
        self.assertEqual(gr['rel'].sum().item(), 9)
        self.assertEqual(gr['node_mask'][0].sum().item(), 6)

    def test_tp_unbinding_is_exact(self):
        from tp import TensorProduct
        it = copy.deepcopy(ITEMS[0])
        it['tok'] = np.array([(0, 0, 0, 2, 5, -1, 0, 0), (0, 0, 0, 7, 9, -1, 0, 0)], np.float32)
        it['n_ent'] = 12
        b = data.collate([it])
        m = TensorProduct(d=32, hidden=64)
        from graph import build_graph
        ids = core.make_ids(b, torch.Generator().manual_seed(3))
        U, M2, M1, gu, ga = m.write(b, ids, build_graph(b))
        rd = lambda a, c: (U[0, a] @ M2[0, 0] @ U[0, c]).item()
        self.assertAlmostEqual(rd(2, 5), 1.0, places=4)
        self.assertAlmostEqual(rd(7, 9), 1.0, places=4)
        self.assertAlmostEqual(rd(5, 2), 0.0, places=4)
        self.assertAlmostEqual(rd(2, 9), 0.0, places=4)


class TestModels(unittest.TestCase):
    def setUp(self):
        self.items = [ITEMS[k] for k in MIX]

    def run_model(self, name, items, ids, perm_c=None):
        m = archs.ARCHS[name](**SMALL[name]).eval()
        b = data.collate(items)
        with torch.no_grad():
            return m, b, m(b, ids)

    def test_candidate_permutation_equivariance(self):
        for name in SMALL:
            torch.manual_seed(1)
            m = archs.ARCHS[name](**SMALL[name]).eval()
            it = self.items[-1]
            C = len(it['c_type'])
            perm = np.random.default_rng(0).permutation(C)
            it2 = dict(it)
            for k in ['c_type', 'c_role', 'c_ent', 'y_clause', 'y_perm', 'y_ptr', 'y_sign']:
                it2[k] = it[k][perm]
            b1, b2 = data.collate([it]), data.collate([it2])
            ids = core.make_ids(b1, torch.Generator().manual_seed(4))
            with torch.no_grad():
                o1, o2 = m(b1, ids), m(b2, ids)
            self.assertTrue(torch.allclose(o1['clause'][0, perm], o2['clause'][0, :C], atol=1e-4), name)
            self.assertTrue(torch.allclose(o1['fq'], o2['fq'], atol=1e-4), name)

    def test_token_permutation_invariance(self):
        for name in SMALL:
            torch.manual_seed(2)
            m = archs.ARCHS[name](**SMALL[name]).eval()
            it = self.items[-1]
            perm = np.random.default_rng(1).permutation(len(it['tok']))
            it2 = dict(it)
            it2['tok'] = it['tok'][perm]
            b1, b2 = data.collate([it]), data.collate([it2])
            ids = core.make_ids(b1, torch.Generator().manual_seed(4))
            with torch.no_grad():
                o1, o2 = m(b1, ids), m(b2, ids)
            self.assertTrue(torch.allclose(o1['clause'], o2['clause'], atol=1e-3), name)

    def test_padding_and_batch_invariance(self):
        for name in SMALL:
            torch.manual_seed(3)
            m = archs.ARCHS[name](**SMALL[name]).eval()
            its = self.items
            b = data.collate(its)
            ids = core.make_ids(b, torch.Generator().manual_seed(5))
            with torch.no_grad():
                full = m(b, ids)
                for i, it in enumerate(its[:4]):
                    bi = data.collate([it])
                    one = m(bi, ids[i:i + 1])
                    C = len(it['c_type'])
                    self.assertTrue(torch.allclose(full['clause'][i, :C], one['clause'][0, :C], atol=1e-3), (name, i))
                    Q = len(it['y_q'])
                    self.assertTrue(torch.allclose(full['fq'][i, :Q], one['fq'][0, :Q], atol=1e-3), (name, i))

    def test_entity_relabelling_equivariance(self):
        """Renaming entities (a permutation of 0..n-1 applied to every pointer, with the id vectors moved along) must not change any output."""
        for name in SMALL:
            torch.manual_seed(4)
            m = archs.ARCHS[name](**SMALL[name]).eval()
            it = self.items[2]
            n = it['n_ent']
            pi = np.random.default_rng(2).permutation(n)
            it2 = copy.deepcopy(it)

            def mp(a):
                a = a.copy()
                m_ = a >= 0
                a[m_] = pi[a[m_]]
                return a
            it2['tok'][:, 3:6] = np.where(it['tok'][:, 3:6] >= 0, pi[np.clip(it['tok'][:, 3:6].astype(int), 0, n - 1)], -1)
            it2['c_ent'] = mp(it['c_ent'].astype(np.int64)).astype(np.int16)
            q = it['q'].astype(np.int64).copy()
            for j in (2, 3, 4):
                q[:, j] = np.where(q[:, j] >= 0, pi[np.clip(q[:, j], 0, n - 1)], -1)
            it2['q'] = q.astype(np.int16)
            b1, b2 = data.collate([it]), data.collate([it2])
            ids = core.make_ids(b1, torch.Generator().manual_seed(6))
            ids2 = ids.clone()
            ids2[0, pi] = ids[0, :n]                                    # the id vector travels with its entity
            with torch.no_grad():
                o1, o2 = m(b1, ids), m(b2, ids2)
            self.assertTrue(torch.allclose(o1['clause'], o2['clause'], atol=1e-3), name)
            self.assertTrue(torch.allclose(o1['fq'], o2['fq'], atol=1e-3), name)

    def test_recurrent_rounds_matter_and_backprop_through_all(self):
        m = archs.ARCHS['recurrent'](d=32).train()
        b = data.collate(self.items[:3])
        ids = core.make_ids(b, torch.Generator().manual_seed(7))
        o1, o4 = m(b, ids, rounds=1), m(b, ids, rounds=4)
        self.assertGreater((o1['clause'] - o4['clause']).abs().max().item(), 1e-4)
        h_ids = ids.clone().requires_grad_(True)
        out = m(b, h_ids, rounds=4)
        out['clause'].sum().backward()
        self.assertGreater(h_ids.grad.abs().sum().item(), 0)
        import inspect
        self.assertNotIn('.detach(', inspect.getsource(type(m).forward))


class TestEnergy(unittest.TestCase):
    def test_enumeration_matches_bruteforce(self):
        import itertools
        from archs2 import EnergyJoint, _clause_positions
        m = EnergyJoint(d=32, heads=2).eval()
        with torch.no_grad():
            m.pair.normal_(0, 1.0)
        b = data.collate([ITEMS[MIX[-1]]])
        ids = core.make_ids(b, torch.Generator().manual_seed(1))
        with torch.no_grad():
            out = m(b, ids)
        u, pos = out['clause_marginal_base'][0], _clause_positions()
        c = 0
        for c in range(len(ITEMS[MIX[-1]]['c_type'])):
            t = int(b['c_type'][0, c])
            js = [j for j in range(4) if pos[t, j] >= 0]
            best, arg = -1e18, None
            for a in itertools.product(range(4), repeat=len(js)):
                s = sum(u[c, pos[t, j], a[i]].item() for i, j in enumerate(js))
                s += sum(m.pair[t, js[i], js[k], a[i], a[k]].item() for i in range(len(js)) for k in range(i + 1, len(js)))
                if s > best:
                    best, arg = s, a
            got = tuple(int(out['clause'][0, c, pos[t, j]].argmax()) for j in js)
            self.assertEqual(got, arg)


class TestTraining(unittest.TestCase):
    def test_loss_is_per_root_mean(self):
        b = data.collate([ITEMS[MIX[0]], ITEMS[MIX[-1]]])
        torch.manual_seed(0)
        out = {'clause': torch.randn(*b['y_clause'].shape, 4), 'perm': torch.randn(*b['y_perm'].shape, 2), 'fq': torch.randn(*b['y_q'].shape, 3)}
        tot, _ = core.loss_fn(out, b)
        per = []
        for r in range(2):
            o = {k: v[r:r + 1] for k, v in out.items()}
            bb = {k: v[r:r + 1] for k, v in b.items()}
            per.append(core.loss_fn(o, bb)[0].item())
        self.assertAlmostEqual(tot.item(), float(np.mean(per)), places=4)

    def test_sampler_whole_families_and_weights(self):
        items = ITEMS
        s = data.FamilySampler(items, seed=0)
        idx = s.draw({0: 1.0}, 20)
        self.assertEqual(len(idx), 40)
        fams = {(items[k]['stage'], items[k]['family']) for k in idx}
        self.assertLessEqual(len(fams), 20)
        for k in idx:
            self.assertEqual(items[k]['stage'], 0)
        counts = np.zeros(10)
        for _ in range(200):
            for k in s.draw({0: 1.0, 9: 3.0}, 8)[::2]:
                counts[items[k]['stage']] += 1
        self.assertTrue(abs(counts[9] / counts[[0, 9]].sum() - 0.75) < 0.06)

    def test_split_family_disjoint_and_stratified(self):
        val = train.split_families(ITEMS)
        fit = {(it['stage'], it['family']) for it in ITEMS} - val
        self.assertEqual(len(val & fit), 0)
        for s in range(10):
            n_v = sum(1 for v in val if v[0] == s)
            n_all = len({it['family'] for it in ITEMS if it['stage'] == s})
            self.assertAlmostEqual(n_v / n_all, 0.1, delta=0.02)

    def test_curriculum_rehearsal(self):
        total = 1000
        w = train.stage_weights('staged', 0, total)
        self.assertEqual(set(w), {0})
        w = train.stage_weights('staged', int(0.20 * total), total)
        self.assertIn(0, w)
        self.assertIn(1, w)
        self.assertAlmostEqual(w[1], 0.5, places=6)
        self.assertEqual(set(train.stage_weights('staged', total - 1, total)), set(range(10)))


class TestMetrics(unittest.TestCase):
    def test_hand_case(self):
        it = {'y_clause': np.array([[0, 1, 2, 3] + [-1] * 23, [0, 0, -1, -1] + [-1] * 23], np.int8), 'y_q': np.array([0, 2, 1], np.int8), 'y_perm': np.array([1, 1], np.int8),
              'c_type': np.array([0, 7], np.int16), 'stage': 7}
        it['y_clause'] = np.full((2, 27), -1, np.int8)
        it['y_clause'][0, :4] = [0, 1, 2, 3]
        it['y_clause'][1, :2] = [0, 0]
        pr = {'clause': np.full((2, 27), -1, np.int8), 'fq': np.array([0, 2, 0], np.int8), 'perm': np.array([1, 0], np.int8)}
        pr['clause'][0, :4] = [0, 1, 0, 3]                       # UNKNOWN missed
        pr['clause'][1, :2] = [0, 0]
        row = ev.root_counts(it, pr)
        C = ev.COL
        self.assertEqual((row[C['clause_c']], row[C['clause_n']]), (5, 6))
        self.assertEqual(row[C['unk_fn']], 1)
        self.assertEqual(row[C['unk_tp']], 0)
        self.assertEqual((row[C['fq_c']], row[C['fq_n']]), (2, 3))
        self.assertEqual(row[C['cand_exact_c']], 1)
        self.assertEqual(row[C['root_exact_clauses']], 0)
        self.assertEqual(row[C['perm_c']], 1)
        self.assertEqual(row[C['single_n']] + row[C['multi_n']], 2)

    def test_counterfactual_hand_case(self):
        def mk(fam, y, ids):
            return {'stage': 0, 'family': fam, 'y_clause': np.array(y, np.int8), 'cand_ids': ids, 'tok': np.zeros((2, 8), np.float32)}
        y = np.full((2, 27), -1)
        ya = y.copy()
        ya[:, 0] = [0, 0]
        yb = y.copy()
        yb[:, 0] = [1, 0]                                        # candidate 0 flips, candidate 1 stays
        items = [mk('f', ya, ['x', 'y']), mk('f', yb, ['x', 'y'])]
        preds = [{'clause': ya.astype(np.int8)}, {'clause': yb.astype(np.int8)}]
        R, keys = ev.counterfactual(items, preds)
        s = ev.cf_summary(R, keys)['all']
        self.assertEqual(s['flip_recovered'], 1.0)
        self.assertEqual(s['unrelated_stable_correct'], 1.0)
        self.assertEqual(s['pair_exact'], 1.0)
        preds[1]['clause'] = ya.astype(np.int8)                  # model ignores the intervention
        s = ev.cf_summary(*ev.counterfactual(items, preds))['all']
        self.assertEqual(s['flip_recovered'], 0.0)
        self.assertEqual(s['unrelated_unchanged_pred'], 1.0)


if __name__ == '__main__':
    unittest.main(verbosity=1)
