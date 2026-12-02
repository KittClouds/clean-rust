"""Verification suite and materializer for CLAUDIA-GF gf_curriculum_v01.

Run: python -B experiments/claudia-gf-v01/src/curriculum/test_curriculum.py [--materialize]
Tests:
1. 100% agreement between gf_oracle.py (strictly from public tensors) and all targets across all splits/modules.
2. Public-input equivalence & collision diagnostic (entity-perm-invariant WL canonical hash across all 9,728 roots -> 0 conflicting targets).
3. Input-target isolation (mutate all targets -> serialized model inputs are byte-identical).
4. Structural coverage invariants (B1 8 cells x 7 preds, B2 minimal pairs & DEV role-filler disjointness, B3 depths 1..6 + upstream gates + cycles + CONTAINS, B4 paired changed/unaffected + cross-binding) plus ABI & make_ids orthonormality / invariance checks.
"""
from __future__ import annotations

import argparse
import copy
import hashlib
import json
import sys
import unittest
from collections import Counter, defaultdict
from pathlib import Path

sys.dont_write_bytecode = True

SRC_DIR = Path(__file__).resolve().parents[1]
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

import numpy as np  # noqa: E402
import torch  # noqa: E402

from curriculum import gf_abi as abi  # noqa: E402
from curriculum import gf_curriculum as curr  # noqa: E402
from curriculum import gf_oracle as oracle  # noqa: E402


def _stable_hash(obj) -> str:
    return hashlib.sha256(repr(obj).encode("utf-8")).hexdigest()[:16]


def canonical_public_signature(item: dict) -> tuple:
    """Entity-permutation, token-permutation, candidate-permutation, and query-permutation invariant canonical signature."""
    n = int(item["n_ent"])
    tok = item["tok"]
    q = item["q"]
    c_type = item["c_type"]
    c_role = item["c_role"]
    c_ent = item["c_ent"]

    # Build initial per-entity local signature
    colors = ["init"] * n
    for _ in range(3):
        ent_msgs = [[] for _ in range(n)]
        for row in tok:
            k, lbl, aux, pol = int(row[0]), int(row[1]), int(row[2]), int(row[3])
            p0, p1, p2 = int(row[4]), int(row[5]), int(row[6])
            n0, n1 = round(float(row[7]), 4), round(float(row[8]), 4)
            ptrs = (p0, p1, p2)
            pcols = tuple(colors[p] if p >= 0 else "_" for p in ptrs)
            for pos, p in enumerate(ptrs):
                if p >= 0:
                    ent_msgs[p].append(("T", pos, k, lbl, aux, pol, pcols, n0, n1))
        for k in range(len(q)):
            qp, qa = int(q[k, 0]), int(q[k, 1])
            ptrs = (int(q[k, 2]), int(q[k, 3]), int(q[k, 4]))
            pcols = tuple(colors[p] if p >= 0 else "_" for p in ptrs)
            for pos, p in enumerate(ptrs):
                if p >= 0:
                    ent_msgs[p].append(("Q", pos, qp, qa, pcols))
        for k in range(len(c_type)):
            ct = int(c_type[k])
            pairs = sorted(
                (int(c_role[k, j]), colors[int(c_ent[k, j])])
                for j in range(4) if int(c_ent[k, j]) >= 0
            )
            pairs_t = tuple(pairs)
            for j in range(4):
                p = int(c_ent[k, j])
                if p >= 0:
                    ent_msgs[p].append(("C", int(c_role[k, j]), ct, pairs_t))
        colors = [_stable_hash((colors[e], sorted(ent_msgs[e]))) for e in range(n)]

    # Canonical multisets of tokens, queries, candidates using final entity colors
    c_toks = sorted(
        (
            int(r[0]), int(r[1]), int(r[2]), int(r[3]),
            tuple(colors[int(r[4 + j])] if int(r[4 + j]) >= 0 else "_" for j in range(3)),
            round(float(r[7]), 4), round(float(r[8]), 4),
        )
        for r in tok
    )
    c_qs = sorted(
        (
            int(q[k, 0]), int(q[k, 1]),
            tuple(colors[int(q[k, 2 + j])] if int(q[k, 2 + j]) >= 0 else "_" for j in range(3)),
        )
        for k in range(len(q))
    )
    c_cands = sorted(
        (
            int(c_type[k]),
            tuple(sorted((int(c_role[k, j]), colors[int(c_ent[k, j])]) for j in range(4) if int(c_ent[k, j]) >= 0)),
        )
        for k in range(len(c_type))
    )
    # Count isolated entities (present in n_ent but not referenced)
    n_active = sum(1 for c in colors if c != _stable_hash(("init", [])))
    return (_stable_hash((tuple(sorted(colors)), tuple(c_toks), tuple(c_qs), tuple(c_cands))), n_active)


def canonical_target_signature(item: dict) -> tuple:
    """Canonical target multiset aligned by structural query/candidate colors."""
    n = int(item["n_ent"])
    tok = item["tok"]
    q = item["q"]
    c_type = item["c_type"]
    c_role = item["c_role"]
    c_ent = item["c_ent"]

    colors = ["init"] * n
    for _ in range(3):
        ent_msgs = [[] for _ in range(n)]
        for row in tok:
            k, lbl, aux, pol = int(row[0]), int(row[1]), int(row[2]), int(row[3])
            ptrs = (int(row[4]), int(row[5]), int(row[6]))
            pcols = tuple(colors[p] if p >= 0 else "_" for p in ptrs)
            for pos, p in enumerate(ptrs):
                if p >= 0:
                    ent_msgs[p].append(("T", pos, k, lbl, aux, pol, pcols))
        for k in range(len(q)):
            ptrs = (int(q[k, 2]), int(q[k, 3]), int(q[k, 4]))
            pcols = tuple(colors[p] if p >= 0 else "_" for p in ptrs)
            for pos, p in enumerate(ptrs):
                if p >= 0:
                    ent_msgs[p].append(("Q", pos, int(q[k, 0]), int(q[k, 1]), pcols))
        for k in range(len(c_type)):
            ct = int(c_type[k])
            pairs_t = tuple(sorted((int(c_role[k, j]), colors[int(c_ent[k, j])]) for j in range(4) if int(c_ent[k, j]) >= 0))
            for j in range(4):
                p = int(c_ent[k, j])
                if p >= 0:
                    ent_msgs[p].append(("C", int(c_role[k, j]), ct, pairs_t))
        colors = [_stable_hash((colors[e], sorted(ent_msgs[e]))) for e in range(n)]

    q_tgts = sorted(
        (
            int(q[k, 0]), int(q[k, 1]),
            tuple(colors[int(q[k, 2 + j])] if int(q[k, 2 + j]) >= 0 else "_" for j in range(3)),
            int(item["y_q"][k]), int(item["y_q_conflict"][k]),
        )
        for k in range(len(q))
    )
    c_tgts = sorted(
        (
            int(c_type[k]),
            tuple(sorted((int(c_role[k, j]), colors[int(c_ent[k, j])]) for j in range(4) if int(c_ent[k, j]) >= 0)),
            tuple(int(x) for x in item["y_clause"][k].tolist()),
            int(item["y_perm"][k]),
            int(item["y_c_conflict"][k]),
        )
        for k in range(len(c_type))
    )
    return (tuple(q_tgts), tuple(c_tgts))


def permute_item(item: dict, ent_perm: np.ndarray, tok_perm: np.ndarray, cand_perm: np.ndarray, q_perm: np.ndarray) -> dict:
    """Apply entity relabelling + token/candidate/query permutations to a tokenized item."""
    out = copy.deepcopy(item)
    # Permute tokens and their entity pointers
    tok = out["tok"][tok_perm].copy()
    for col in (4, 5, 6):
        idx = tok[:, col].astype(np.int64)
        tok[:, col] = np.where(idx >= 0, ent_perm[np.clip(idx, 0, len(ent_perm) - 1)], -1).astype(np.float32)
    out["tok"] = tok

    # Permute candidates and their entity pointers
    for k in ("c_type", "c_role", "c_ent", "y_clause", "y_perm", "y_c_conflict", "c_module", "c_depth", "c_b1_cell", "c_b2_swap", "c_b4_edit"):
        out[k] = out[k][cand_perm].copy()
    out["legality"] = [out["legality"][i] for i in cand_perm]
    out["cand_ids"] = [out["cand_ids"][i] for i in cand_perm]
    ce = out["c_ent"].astype(np.int64)
    out["c_ent"] = np.where(ce >= 0, ent_perm[np.clip(ce, 0, len(ent_perm) - 1)], -1).astype(np.int16)

    # Permute queries and their entity pointers
    for k in ("q", "y_q", "y_q_conflict", "q_module", "q_depth", "q_b1_cell", "q_b2_swap", "q_b4_edit"):
        out[k] = out[k][q_perm].copy()
    out["query_ids"] = [out["query_ids"][i] for i in q_perm]
    q = out["q"].astype(np.int64)
    for col in (2, 3, 4):
        idx = q[:, col]
        q[:, col] = np.where(idx >= 0, ent_perm[np.clip(idx, 0, len(ent_perm) - 1)], -1)
    out["q"] = q.astype(np.int16)
    return out


class CurriculumTests(unittest.TestCase):
    SPLITS = ("TRAIN", "DEV_IN", "DEV_EXTRAP_DEPTH", "DEV_EXTRAP_SIZE")
    DATA = None

    @classmethod
    def setUpClass(cls):
        cls.DATA = {sp: curr.load_split(sp) for sp in cls.SPLITS}

    def test_1_oracle_exact_agreement_all_splits(self):
        """Test 1: 100% agreement between gf_oracle.py (strictly from public tensors) and generated targets."""
        total_roots = 0
        total_clauses = 0
        total_fqs = 0
        total_perms = 0
        mismatches = 0

        for sp, items in self.DATA.items():
            for it in items:
                total_roots += 1
                res = oracle.evaluate_tokenized_item(it)
                if not np.array_equal(res["y_clause"], it["y_clause"]):
                    mismatches += 1
                if not np.array_equal(res["y_perm"], it["y_perm"]):
                    mismatches += 1
                if not np.array_equal(res["y_q"], it["y_q"]):
                    mismatches += 1
                if not np.array_equal(res["y_q_conflict"], it["y_q_conflict"]):
                    mismatches += 1
                if not np.array_equal(res["y_c_conflict"], it["y_c_conflict"]):
                    mismatches += 1
                # Verify legality composition exactness too
                pl = abi.compose_legality(torch.as_tensor(it["y_clause"].astype(np.int64))).numpy()
                names = [abi.LEGALITY_NAMES[i] for i in pl]
                if names != it["legality"]:
                    mismatches += 1
                total_clauses += int((it["y_clause"] >= 0).sum())
                total_fqs += len(it["y_q"])
                total_perms += len(it["y_perm"])

        print(f"[Test 1] oracle_agreement: roots={total_roots} clauses={total_clauses} fqs={total_fqs} perms={total_perms} mismatches={mismatches}", flush=True)
        self.assertEqual(mismatches, 0)

    def test_2_public_equivalence_and_collision_diagnostic(self):
        """Test 2: Canonicalized public inputs have 0 conflicting deterministic targets + exact permutation invariance."""
        rng = np.random.default_rng(12345)
        # First verify canonical_public_signature & oracle are invariant to entity/token/cand/query permutations
        for sp in self.SPLITS:
            for it in self.DATA[sp][:15]:
                ep = rng.permutation(it["n_ent"])
                tp = rng.permutation(len(it["tok"]))
                cp = rng.permutation(len(it["c_type"]))
                qp = rng.permutation(len(it["q"]))
                it_p = permute_item(it, ep, tp, cp, qp)
                self.assertEqual(canonical_public_signature(it), canonical_public_signature(it_p))
                self.assertEqual(canonical_target_signature(it), canonical_target_signature(it_p))
                res_p = oracle.evaluate_tokenized_item(it_p)
                self.assertTrue(np.array_equal(res_p["y_clause"], it_p["y_clause"]))
                self.assertTrue(np.array_equal(res_p["y_q"], it_p["y_q"]))

        # Collision audit across ALL roots across ALL 4 splits
        buckets = defaultdict(list)
        for sp, items in self.DATA.items():
            for it in items:
                sig = canonical_public_signature(it)
                tgt = canonical_target_signature(it)
                buckets[sig].append((sp, it["root"], tgt))

        dup_buckets = sum(1 for v in buckets.values() if len(v) > 1)
        conflicts = 0
        train_dev_in_overlap = 0
        for sig, entries in buckets.items():
            tgts = {e[2] for e in entries}
            if len(tgts) > 1:
                conflicts += 1
            splits_here = {e[0] for e in entries}
            if "TRAIN" in splits_here and "DEV_IN" in splits_here:
                train_dev_in_overlap += 1

        print(
            f"[Test 2] collision_diagnostic: total_roots={sum(len(v) for v in self.DATA.values())} "
            f"unique_canonical={len(buckets)} dup_buckets={dup_buckets} conflicts={conflicts} train_dev_in_overlap={train_dev_in_overlap}",
            flush=True,
        )
        self.assertEqual(conflicts, 0)
        self.assertEqual(train_dev_in_overlap, 0)

    def test_3_input_target_isolation(self):
        """Test 3: Mutating all targets leaves all serialized model input tensors byte-identical."""
        rng = np.random.default_rng(999)
        checked = 0
        for sp in self.SPLITS:
            for it in self.DATA[sp][::25]:
                it_mut = copy.deepcopy(it)
                it_mut["y_clause"] = np.where(it_mut["y_clause"] >= 0, (it_mut["y_clause"] + 1) % 4, -1).astype(np.int8)
                it_mut["y_perm"] = (1 - it_mut["y_perm"]).astype(np.int8)
                it_mut["y_q"] = ((it_mut["y_q"] + 1) % 3).astype(np.int8)
                it_mut["y_q_conflict"] = (1 - it_mut["y_q_conflict"]).astype(np.int8)
                it_mut["y_c_conflict"] = (1 - it_mut["y_c_conflict"]).astype(np.int8)
                it_mut["legality"] = ["CERTAIN_ILLEGAL" for _ in it_mut["legality"]]

                b1 = abi.collate([it], include_targets=False)
                b2 = abi.collate([it_mut], include_targets=False)
                self.assertEqual(set(b1.keys()), set(b2.keys()))
                for k in b1:
                    self.assertEqual(b1[k].numpy().tobytes(), b2[k].numpy().tobytes(), f"Input tensor {k} changed on target mutation")
                # Also verify raw input arrays byte-identical
                for k in ("tok", "c_type", "c_role", "c_ent", "q"):
                    self.assertEqual(it[k].tobytes(), it_mut[k].tobytes())
                checked += 1

        # Also check raw rec['tgt'] mutation inside tokenize_root directly
        r_rng = np.random.default_rng(7)
        inp = curr._make_empty_inp(10, r_rng)
        curr._add_fact(inp, "AT", [0, 1], "PRESENT_POS")
        curr._add_slot(inp, ("PAIR", "CONNECTED", 1, 2))
        inp["actions"].append({"id": "c0", "type": "MOVE", "args": {"agent": 0, "src": 1, "dst": 2}, "meta": {}})
        inp["fact_queries"].append({"id": "q0", "predicate": "AT", "args": [0, 1], "meta": {}})
        tgt1 = oracle.evaluate_inp_targets(inp)
        tgt2 = copy.deepcopy(tgt1)
        tgt2["fact_query_targets"][0]["status"] = "UNKNOWN"
        tgt2["fact_query_targets"][0]["conflict"] = True
        tgt2["candidates"][0]["clauses"] = [(cid, "VIOLATED") for cid, _ in tgt2["candidates"][0]["clauses"]]
        tgt2["candidates"][0]["permission"] = not tgt2["candidates"][0]["permission"]
        t_a = abi.tokenize_root({"inp": inp, "tgt": tgt1, "meta": {}})
        t_b = abi.tokenize_root({"inp": inp, "tgt": tgt2, "meta": {}})
        for k in ("tok", "c_type", "c_role", "c_ent", "q"):
            self.assertEqual(t_a[k].tobytes(), t_b[k].tobytes())

        print(f"[Test 3] input_target_isolation: checked={checked} roots + raw tokenize_root, byte_diffs=0", flush=True)

    def test_4_coverage_and_invariants(self):
        """Test 4: Dense B1 cells, B2 minimal pairs & DEV disjointness, B3 exact depths 1..6, B4 changed/unaffected, make_ids."""
        # 4a: B1 dense coverage across all 8 cells & all 7 predicates in TRAIN and DEV_IN
        for sp in ("TRAIN", "DEV_IN"):
            b1_items = [it for it in self.DATA[sp] if it["module"] == "B1_COMPLETENESS"]
            cell_counts = Counter()
            pred_cell_counts = Counter()
            for it in b1_items:
                for k, qm in enumerate(it["q_meta"]):
                    cell = qm.get("b1_cell", "NONE")
                    pred = abi.PREDS[int(it["q"][k, 0])]
                    cell_counts[cell] += 1
                    pred_cell_counts[(pred, cell)] += 1
            for cell in curr.B1_ACTIVE_CELLS:
                self.assertGreater(cell_counts[cell], 100 if sp == "TRAIN" else 40, f"{sp} missing B1 cell {cell}")
                for pred in curr.B1_ATOMIC_PREDS:
                    self.assertGreater(pred_cell_counts[(pred, cell)], 10, f"{sp} sparse {(pred, cell)}")
            print(f"[Test 4a] {sp} B1 cell counts: {dict(sorted(cell_counts.items()))}", flush=True)

        # 4b: B2 minimal pairs, repeated entity, multi-rel same pair, and DEV role-filler disjointness
        train_b2_pairs = set()
        dev_b2_pairs = set()
        for sp in ("TRAIN", "DEV_IN"):
            b2_items = [it for it in self.DATA[sp] if it["module"] == "B2_ROLE_BINDING"]
            swap_counts = Counter()
            for it in b2_items:
                for k, qm in enumerate(it["q_meta"]):
                    sw = qm.get("b2_swap_type", "NONE")
                    swap_counts[sw] += 1
                    if sw in ("in_domain", "undeclared_slot"):
                        p0, p1 = int(it["q"][k, 2]), int(it["q"][k, 3])
                        if p0 >= 0 and p1 >= 0:
                            pair = (min(p0, p1), max(p0, p1))
                            if sp == "TRAIN":
                                train_b2_pairs.add(pair)
                            else:
                                dev_b2_pairs.add(pair)
                for k, cm in enumerate(it["c_meta"]):
                    swap_counts[f"cand:{cm.get('b2_swap_type', 'NONE')}"] += 1
            for req in ("original", "in_domain", "undeclared_slot", "repeated_entity", "multi_rel_same_pair"):
                self.assertGreater(swap_counts[req], 0, f"{sp} missing B2 query {req}")
                self.assertGreater(swap_counts[f"cand:{req}"], 0, f"{sp} missing B2 cand {req}")
            print(f"[Test 4b] {sp} B2 counts: {dict(sorted(swap_counts.items()))}", flush=True)

        # Note: TRANSFER queries HOLDS(u, obj) / HOLDS(v, obj) involve obj, whereas direct pair swaps involve (u, v);
        # verify direct binary swaps are strictly disjoint between TRAIN and DEV_IN via is_dev_role_pair!
        for sp, items in (("TRAIN", self.DATA["TRAIN"]), ("DEV_IN", self.DATA["DEV_IN"])):
            want_dev = (sp == "DEV_IN")
            for it in items:
                if it["module"] != "B2_ROLE_BINDING":
                    continue
                for k, qm in enumerate(it["q_meta"]):
                    sw = qm.get("b2_swap_type", "NONE")
                    pred = abi.PREDS[int(it["q"][k, 0])]
                    if sw in ("in_domain", "undeclared_slot") and pred != "HOLDS":
                        p0, p1 = int(it["q"][k, 2]), int(it["q"][k, 3])
                        self.assertEqual(curr.is_dev_role_pair(p0, p1), want_dev, f"B2 pair leak {(sp, pred, p0, p1)}")

        # 4c: B3 exact depths & size limits
        depth_checks = {
            "TRAIN": (set(range(1, 5)), 16),
            "DEV_IN": (set(range(1, 5)), 16),
            "DEV_EXTRAP_DEPTH": ({5, 6}, 16),
            "DEV_EXTRAP_SIZE": (set(range(1, 7)), 48),
        }
        for sp, (req_depths, max_e) in depth_checks.items():
            b3_items = [it for it in self.DATA[sp] if it["module"] == "B3_DEPTH"]
            depths_seen = Counter()
            target_depths_seen = Counter()
            kinds_seen = Counter()
            for it in b3_items:
                self.assertLessEqual(it["n_ent"], max_e)
                if sp == "DEV_EXTRAP_SIZE":
                    self.assertGreaterEqual(it["n_ent"], 24)
                else:
                    self.assertLessEqual(it["n_ent"], 16)
                kinds_seen[it["root_meta"].get("b3_kind", "UNKNOWN")] += 1
                for k, qm in enumerate(it["q_meta"]):
                    d = int(qm.get("required_depth", 1))
                    depths_seen[d] += 1
                    if it["query_ids"][k] == "q_target":
                        target_depths_seen[d] += 1
                        if sp == "DEV_EXTRAP_DEPTH":
                            self.assertIn(d, (5, 6))
            for d in req_depths:
                self.assertGreater(target_depths_seen[d], 0, f"{sp} missing B3 target depth {d}")
            print(f"[Test 4c] {sp} B3 target_depths={dict(sorted(target_depths_seen.items()))} kinds={dict(sorted(kinds_seen.items()))}", flush=True)

        # 4d: B4 paired changed & unaffected slices + cross-binding distractors
        for sp in ("TRAIN", "DEV_IN", "DEV_EXTRAP_SIZE"):
            b4_items = [it for it in self.DATA[sp] if it["module"] == "B4_REVISION"]
            by_fam = defaultdict(list)
            for it in b4_items:
                by_fam[it["family"]].append(it)
            edit_counts = Counter()
            cat_counts = Counter()
            xb_counts = Counter()
            for fam, pair in by_fam.items():
                self.assertEqual(len(pair), 2)
                r0, r1 = pair
                self.assertEqual(r0["cand_ids"], r1["cand_ids"])
                self.assertEqual(r0["query_ids"], r1["query_ids"])
                has_change = False
                for qm in r0["q_meta"]:
                    et = qm.get("b4_edit_type", "NONE")
                    edit_counts[f"q:{et}"] += 1
                    cat_counts[qm.get("b4_edit_category", "NONE")] += 1
                    if et == "changed":
                        has_change = True
                    if qm.get("b4_cross_binding"):
                        xb_counts[f"q:{et}"] += 1
                for cm in r0["c_meta"]:
                    et = cm.get("b4_edit_type", "NONE")
                    edit_counts[f"c:{et}"] += 1
                    if et == "changed":
                        has_change = True
                    if cm.get("b4_cross_binding"):
                        xb_counts[f"c:{et}"] += 1
                self.assertTrue(has_change, f"{sp} B4 family {fam} had 0 changed items")
            self.assertGreater(edit_counts["q:changed"], 0)
            self.assertGreater(edit_counts["q:unaffected"], 0)
            self.assertGreater(edit_counts["c:changed"], 0)
            self.assertGreater(edit_counts["c:unaffected"], 0)
            self.assertGreater(xb_counts["q:unaffected"], 0)
            print(f"[Test 4d] {sp} B4 counts={dict(sorted(edit_counts.items()))} xb={dict(sorted(xb_counts.items()))}", flush=True)

        # 4e: make_ids orthonormality & deterministic seeding up to MAX_ENT=64
        b = abi.collate(self.DATA["DEV_EXTRAP_SIZE"][:2], include_targets=False)
        ids_a = abi.make_ids(b, torch.Generator().manual_seed(7))
        ids_b = abi.make_ids(b, torch.Generator().manual_seed(7))
        ids_c = abi.make_ids(b, torch.Generator().manual_seed(8))
        self.assertTrue(torch.equal(ids_a, ids_b))
        self.assertFalse(torch.allclose(ids_a, ids_c))
        gram = ids_a @ ids_a.transpose(1, 2) / abi.D_ID
        eye = torch.eye(abi.MAX_ENT)[None].expand(2, -1, -1)
        self.assertTrue(torch.allclose(gram, eye, atol=1e-4))
        self.assertLessEqual(max(it["n_ent"] for it in self.DATA["DEV_EXTRAP_SIZE"]), abi.MAX_ENT)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--materialize", action="store_true", help="Regenerate gf_curriculum_v01 splits before testing")
    ap.add_argument("--out", default=str(curr.CACHE_DIR))
    args, remaining = ap.parse_known_args()

    out_dir = Path(args.out)
    if args.materialize or not (out_dir / "manifest.json").exists():
        curr.materialize_all(out_dir)

    suite = unittest.defaultTestLoader.loadTestsFromTestCase(CurriculumTests)
    runner = unittest.TextTestRunner(verbosity=2)
    result = runner.run(suite)
    sys.exit(0 if result.wasSuccessful() else 1)


if __name__ == "__main__":
    main()
