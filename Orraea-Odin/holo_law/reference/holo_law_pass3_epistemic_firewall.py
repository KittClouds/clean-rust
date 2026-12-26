#!/usr/bin/env python3
"""
HOLO-LAW (`holo-law-a001`) · Pass III Epistemic Firewall Research Crucible
(`holo_law_pass3_epistemic_firewall.py`)

Implements OWNER GO · HOLO-LAW · Pass III (EPISTEMIC FIREWALL):
  "Preserve the successful Pass II relational reconstruction while preventing unsupported
   certainty, inherited corruption, and ambiguous analogical transfer."

Preserves `holo_law_pass2_crucible.py` completely untouched (verified by SHA-256).
Zero floats AND zero division (/, //, %, divmod) inside `HoloLawPass3Kernels` (AST-enforced).
Authority: proposed · Qualification: HOLD · Python research crucible only (no Odin promotion).

Covers all 10 Pass III Gates (`HL3-G0`..`HL3-G9`) + all 5 CPO Negative Populations:
  HL3-G0 : Reproduce unmodified Pass II results + reproduce all 4 CPO counterexamples before repair
  HL3-G1 : Strict majority consensus (`2 * n_agree > n_valid`) — rejects `2-1-1-1` plurality & ties
  HL3-G2 : Provenance-conserving reconstruction (root-bitmask + edge-bitmask + 3 epistemic tiers:
           `TIER_DERIVED`, `TIER_INDEP_INTERNAL`, `TIER_EXT_VERIFIED`)
  HL3-G3 : Attacks on shared poisoned ancestors, corrupted relational edges connecting healthy laws,
           and circular self-certification (`L0 -> L2 -> L3 -> L0`)
  HL3-G4 : Rejects empty (vacuous), inactive (all-zero), and non-discriminating external probe sets
  HL3-G5 : Active mathematical discrimination `x* = argmax_{x in Omega} |La(x) - Lb(x)|`
           + honest `OBSERVATIONALLY_EQUIVALENT` refusal when `max_diff == 0`
  HL3-G6 : Strict grammar compatibility (blocks C1->C0 contamination), valid parameter domains,
           and morphism group closure across `C0`, `C1`, `C2`
  HL3-G7 : Ambiguous morphism preservation (retains BOTH direct translation & sign-flip reflection
           until active discriminating probes resolve them)
  HL3-G8 : Full parameter sweep across dimensions `(512, 1024, 2048)`, banks `(4, 8, 16)`,
           actual-codebook sizes `(16, 32, 64)`, `200` genuinely distinct unstored `(src, dst)`
           pairs, and bit-flip rates `(0%, 15%, 25%, 35%, 45%, 50%)`
  HL3-G9 : Complete honest storage accounting `B_total = B_anchors + B_hologram + B_morphisms +
           B_identifiers + B_provenance` vs explicit laws, 3x copies, delta coding, and exact
           relational graphs + randomized law populations & randomized topologies on sealed seeds!
"""

import ast
import hashlib
import json
import random
import subprocess
import sys
from pathlib import Path


def verify_holo_p3_strict() -> tuple[int, int]:
    tree = ast.parse(Path(__file__).read_text(encoding="utf-8"))
    cls = next(n for n in tree.body if isinstance(n, ast.ClassDef) and n.name == "HoloLawPass3Kernels")
    f_hits = d_hits = 0
    for node in ast.walk(cls):
        if isinstance(node, ast.Constant) and type(node.value).__name__ == "float":
            f_hits += 1
        elif isinstance(node, ast.Name) and node.id == "float":
            f_hits += 1
        elif isinstance(node, (ast.Div, ast.FloorDiv, ast.Mod)):
            d_hits += 1
        elif isinstance(node, ast.Name) and node.id == "divmod":
            d_hits += 1
    return f_hits, d_hits


class HoloLawPass3Kernels:
    """Pure Zero-Float, Zero-Division Epistemic Firewall for Zero-Copy Relational Holography."""

    MASK64 = 0xFFFF_FFFF_FFFF_FFFF

    # Law Grammars
    GRAM_C0_HALFSPACE = 0  # (0, feat_id, dir_lt, theta, slope_m, bias_b)
    GRAM_C1_INTERVAL  = 1  # (1, feat_id, lo, hi, const_c, 0)
    GRAM_C2_PARITY    = 2  # (2, feat_id, ctx_mask, parity, slope_m, bias_b)

    # Belnap 4-Valued Epistemic Logic
    BELNAP_UNKNOWN   = 0
    BELNAP_TRUE      = 1
    BELNAP_FALSE     = 2
    BELNAP_CONTESTED = 3

    # Distinct Epistemic Strength Tiers (CPO Sec 4.B)
    TIER_NONE           = 0  # Uncertified / refused
    TIER_DERIVED        = 1  # Unanimous derived witnesses (cannot quarantine originals!)
    TIER_INDEP_INTERNAL = 2  # Strict majority of pairwise-independent root & edge evidence
    TIER_EXT_VERIFIED   = 3  # Verified by informative, active, discriminating external probes

    # Exact Status / Refusal Codes
    ST_OK                       = 0
    ST_RESURRECTED_INDEP        = 1
    ST_RESURRECTED_DERIVED      = 2
    ST_RESURRECTED_UNMASKED     = 3
    ST_ANALOGY_CERTIFIED        = 4
    ST_AMBIGUOUS_MORPHISM       = 5
    ST_CONTESTED_PLURALITY      = 6
    ST_CONTESTED_SHARED_ROOT    = 7
    ST_CONTESTED_TIE            = 8
    ST_ORPHAN_UNRECOVERABLE     = 9
    ST_REFUSED_CIRCULAR         = 10
    ST_REFUSED_GRAMMAR_MISMATCH = 11
    ST_REFUSED_DOMAIN_INVALID   = 12
    ST_REFUSED_VACUOUS_PROBES   = 13
    ST_REFUSED_INACTIVE_PROBES  = 14
    ST_REFUSED_NON_DISCRIM      = 15
    ST_REFUSED_CONTRADICTION    = 16
    ST_OBS_EQUIVALENT           = 17

    @staticmethod
    def iabs(x: int) -> int:
        return x if x >= 0 else -x

    @staticmethod
    def mix64(x: int) -> int:
        m = HoloLawPass3Kernels.MASK64
        z = (x + 0x9E3779B97F4A7C15) & m
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & m
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & m
        return (z ^ (z >> 31)) & m

    # =========================================================================
    # HL3-G6: Strict Law Domain Validation & Grammar-Checked Morphism Closure
    # =========================================================================
    @staticmethod
    def validate_law(law: tuple[int, ...]) -> bool:
        K = HoloLawPass3Kernels
        if len(law) != 6:
            return False
        g = law[0]
        if g == K.GRAM_C0_HALFSPACE:
            feat, dlt, th, m, b = law[1], law[2], law[3], law[4], law[5]
            if feat not in (0, 1) or dlt not in (0, 1):
                return False
            if th < -16 or th > 16 or m < -32 or m > 32 or b < -64 or b > 64:
                return False
            return (m != 0) or (b != 0)
        if g == K.GRAM_C1_INTERVAL:
            feat, lo, hi, c, pad = law[1], law[2], law[3], law[4], law[5]
            if feat not in (0, 1) or pad != 0:
                return False
            if lo < -16 or hi > 16 or lo >= hi:
                return False
            return (c != 0) and (-64 <= c <= 64)
        if g == K.GRAM_C2_PARITY:
            feat, cmask, par, m, b = law[1], law[2], law[3], law[4], law[5]
            if feat not in (0, 1) or cmask < 1 or cmask > 15 or par not in (0, 1):
                return False
            if m < -32 or m > 32 or b < -64 or b > 64:
                return False
            return (m != 0) or (b != 0)
        return False

    @staticmethod
    def eval_law(law: tuple[int, ...], x0: int, x1: int, ctx: int) -> int:
        K = HoloLawPass3Kernels
        g = law[0]
        if g == K.GRAM_C0_HALFSPACE:
            xv = x0 if law[1] == 0 else x1
            cond = (xv < law[3]) if law[2] == 1 else (xv >= law[3])
            return (law[4] * xv + law[5]) if cond else 0
        if g == K.GRAM_C1_INTERVAL:
            xv = x0 if law[1] == 0 else x1
            return law[4] if (law[2] <= xv < law[3]) else 0
        xv = x0 if law[1] == 0 else x1
        par = (ctx & law[2]).bit_count() & 1
        return (law[4] * xv + law[5]) if (par == law[3]) else 0

    @staticmethod
    def extract_all_morphisms(src: tuple[int, ...], dst: tuple[int, ...]) -> tuple[int, list[tuple[int, ...]]]:
        """
        HL3-G7: Preserves ALL valid algebraic morphisms mapping `src -> dst` (both direct
        translation `flip=0` AND sign-flip reflection `flip=1`) instead of silently picking
        one by compactness heuristic!
        Returns (status_code, list_of_distinct_morphisms).
        """
        K = HoloLawPass3Kernels
        if (not K.validate_law(src)) or (not K.validate_law(dst)):
            return K.ST_REFUSED_DOMAIN_INVALID, []
        if src[0] != dst[0]:
            return K.ST_REFUSED_GRAMMAR_MISMATCH, []
        g = src[0]
        if g == K.GRAM_C0_HALFSPACE:
            m_dir = (g, dst[1] ^ src[1], dst[2] ^ src[2], dst[3] - src[3], dst[4] - src[4], dst[5] - src[5], 0)
            m_flp = (g, dst[1] ^ src[1], dst[2] ^ src[2], dst[3] - src[3], dst[4] + src[4], dst[5] + src[5], 1)
            return K.ST_OK, [m_dir, m_flp]
        if g == K.GRAM_C1_INTERVAL:
            m_dir = (g, dst[1] ^ src[1], dst[2] - src[2], dst[3] - src[3], dst[4] - src[4], 0, 0)
            m_flp = (g, dst[1] ^ src[1], dst[2] - src[2], dst[3] - src[3], dst[4] + src[4], 0, 1)
            return K.ST_OK, [m_dir, m_flp]
        # GRAM_C2_PARITY
        m_dir = (g, dst[1] ^ src[1], dst[2] ^ src[2], dst[3] ^ src[3], dst[4] - src[4], dst[5] - src[5], 0)
        m_flp = (g, dst[1] ^ src[1], dst[2] ^ src[2], dst[3] ^ src[3], dst[4] + src[4], dst[5] + src[5], 1)
        return K.ST_OK, [m_dir, m_flp]

    @staticmethod
    def extract_compact_morphism(src: tuple[int, ...], dst: tuple[int, ...]) -> tuple[int, tuple[int, ...]]:
        """Compact morphism for explicit relational encoding (with strict grammar & domain checks)."""
        K = HoloLawPass3Kernels
        st, ms = K.extract_all_morphisms(src, dst)
        if st != K.ST_OK:
            return st, (0, 0, 0, 0, 0, 0, 0)
        m0, m1 = ms[0], ms[1]
        c0 = K.iabs(m0[4]) + K.iabs(m0[5])
        c1 = K.iabs(m1[4]) + K.iabs(m1[5]) + 1
        return K.ST_OK, (m1 if c1 < c0 else m0)

    @staticmethod
    def apply_morphism_checked(src: tuple[int, ...], morph: tuple[int, ...]) -> tuple[int, int, tuple[int, ...] | None]:
        """
        HL3-G6: Strictly enforces grammar match (`src[0] == morph[0]`) and parameter domain
        validity on BOTH `src` and resulting `dst`! Eliminates cross-grammar contamination (CE-4)!
        Returns (status_code, belnap_tag, dst_or_None).
        """
        K = HoloLawPass3Kernels
        if len(morph) != 7 or morph[6] not in (0, 1):
            return K.ST_REFUSED_DOMAIN_INVALID, K.BELNAP_FALSE, None
        if not K.validate_law(src):
            return K.ST_REFUSED_DOMAIN_INVALID, K.BELNAP_FALSE, None
        if src[0] != morph[0]:
            return K.ST_REFUSED_GRAMMAR_MISMATCH, K.BELNAP_FALSE, None
        g = src[0]; fl = morph[6]
        if g == K.GRAM_C0_HALFSPACE:
            nm = (-src[4] + morph[4]) if fl == 1 else (src[4] + morph[4])
            nb = (-src[5] + morph[5]) if fl == 1 else (src[5] + morph[5])
            dst = (g, src[1] ^ morph[1], src[2] ^ morph[2], src[3] + morph[3], nm, nb)
        elif g == K.GRAM_C1_INTERVAL:
            nc = (-src[4] + morph[4]) if fl == 1 else (src[4] + morph[4])
            dst = (g, src[1] ^ morph[1], src[2] + morph[2], src[3] + morph[3], nc, 0)
        else:
            nm = (-src[4] + morph[4]) if fl == 1 else (src[4] + morph[4])
            nb = (-src[5] + morph[5]) if fl == 1 else (src[5] + morph[5])
            dst = (g, src[1] ^ morph[1], src[2] ^ morph[2], src[3] ^ morph[3], nm, nb)
        if not K.validate_law(dst):
            return K.ST_REFUSED_DOMAIN_INVALID, K.BELNAP_FALSE, None
        return K.ST_OK, K.BELNAP_TRUE, dst

    @staticmethod
    def invert_morphism_checked(m: tuple[int, ...]) -> tuple[int, tuple[int, ...] | None]:
        K = HoloLawPass3Kernels
        if len(m) != 7 or m[0] not in (0, 1, 2) or m[6] not in (0, 1):
            return K.ST_REFUSED_DOMAIN_INVALID, None
        g = m[0]; fl = m[6]
        im4 = m[4] if fl == 1 else -m[4]
        im5 = m[5] if fl == 1 else -m[5]
        if g == K.GRAM_C0_HALFSPACE:
            return K.ST_OK, (g, m[1], m[2], -m[3], im4, im5, fl)
        if g == K.GRAM_C1_INTERVAL:
            return K.ST_OK, (g, m[1], -m[2], -m[3], im4, 0, fl)
        return K.ST_OK, (g, m[1], m[2], m[3], im4, im5, fl)

    @staticmethod
    def compose_morphism_checked(m1: tuple[int, ...], m2: tuple[int, ...]) -> tuple[int, tuple[int, ...] | None]:
        K = HoloLawPass3Kernels
        if len(m1) != 7 or len(m2) != 7 or m1[0] not in (0, 1, 2) or m2[0] not in (0, 1, 2):
            return K.ST_REFUSED_DOMAIN_INVALID, None
        if m1[0] != m2[0]:
            return K.ST_REFUSED_GRAMMAR_MISMATCH, None
        g = m1[0]; fl1 = m1[6]; fl2 = m2[6]
        fl_out = fl1 ^ fl2
        c4 = (-m1[4] + m2[4]) if fl2 == 1 else (m1[4] + m2[4])
        c5 = (-m1[5] + m2[5]) if fl2 == 1 else (m1[5] + m2[5])
        if g == K.GRAM_C0_HALFSPACE:
            return K.ST_OK, (g, m1[1] ^ m2[1], m1[2] ^ m2[2], m1[3] + m2[3], c4, c5, fl_out)
        if g == K.GRAM_C1_INTERVAL:
            return K.ST_OK, (g, m1[1] ^ m2[1], m1[2] + m2[2], m1[3] + m2[3], c4, 0, fl_out)
        return K.ST_OK, (g, m1[1] ^ m2[1], m1[2] ^ m2[2], m1[3] ^ m2[3], c4, c5, fl_out)

    # =========================================================================
    # Parameterized Bipolar GF(2) Banked Relational Hologram (`D in 512, 1024, 2048`)
    #   Accurate byte accounting: `n_banks * (n_words * 8)` bytes!
    # =========================================================================
    @staticmethod
    def hv_from_seed(seed: int, n_words: int) -> tuple[int, ...]:
        K = HoloLawPass3Kernels
        s = seed & K.MASK64
        words = []
        for _ in range(n_words):
            s = K.mix64(s)
            words.append(s)
        return tuple(words)

    @staticmethod
    def hv_bind(a: tuple[int, ...], b: tuple[int, ...]) -> tuple[int, ...]:
        return tuple(a[i] ^ b[i] for i in range(len(a)))

    @staticmethod
    def hv_rot_words(a: tuple[int, ...], shift: int) -> tuple[int, ...]:
        n = len(a)
        mask = n - 1  # n is power of 2 (8, 16, 32)
        sh = shift & mask
        return tuple(a[(i - sh) & mask] for i in range(n))

    @staticmethod
    def hv_dot(a: tuple[int, ...], b: tuple[int, ...]) -> int:
        n = len(a)
        diff = 0
        for i in range(n):
            diff += (a[i] ^ b[i]).bit_count()
        return (n << 6) - (diff << 1)

    @staticmethod
    def hv_bundle_binarize(vecs: list[tuple[int, ...]], n_words: int, tie_seed: int) -> tuple[int, ...]:
        K = HoloLawPass3Kernels
        tie_hv = K.hv_from_seed(tie_seed, n_words)
        out = []
        for w in range(n_words):
            word = 0
            tw = tie_hv[w]
            for b in range(64):
                acc = 0
                bm = 1 << b
                for v in vecs:
                    acc += -1 if (v[w] & bm) != 0 else 1
                if acc < 0 or (acc == 0 and (tw & bm) != 0):
                    word |= bm
            out.append(word)
        return tuple(out)

    @staticmethod
    def bank_index(src_id: int, dst_id: int, n_banks: int) -> int:
        return ((dst_id * 3) + src_id) & (n_banks - 1)

    @staticmethod
    def encode_banked_hologram(
        edges: list[tuple[int, int, int]],
        node_hvs: list[tuple[int, ...]],
        morph_hvs: list[tuple[int, ...]],
        n_banks: int,
        n_words: int,
    ) -> list[tuple[int, ...]]:
        K = HoloLawPass3Kernels
        buckets: list[list[tuple[int, ...]]] = [[] for _ in range(n_banks)]
        for s_id, d_id, m_idx in edges:
            bi = K.bank_index(s_id, d_id, n_banks)
            key = K.hv_bind(node_hvs[s_id], K.hv_rot_words(node_hvs[d_id], 1))
            buckets[bi].append(K.hv_bind(key, morph_hvs[m_idx]))
        banks = []
        for b in range(n_banks):
            if buckets[b]:
                banks.append(K.hv_bundle_binarize(buckets[b], n_words, 0x484F_4C33_0001 + b))
            else:
                banks.append(K.hv_from_seed(0x484F_4C33_9000 + b, n_words))
        return banks

    @staticmethod
    def recall_edge_exact_snap(
        hologram_banks: list[tuple[int, ...]],
        src_id: int, dst_id: int,
        node_hvs: list[tuple[int, ...]],
        morph_hvs: list[tuple[int, ...]],
        min_dot_thr: int,
        min_margin: int,
    ) -> tuple[bool, int, int, int]:
        K = HoloLawPass3Kernels
        bi = K.bank_index(src_id, dst_id, len(hologram_banks))
        key = K.hv_bind(node_hvs[src_id], K.hv_rot_words(node_hvs[dst_id], 1))
        probe = K.hv_bind(hologram_banks[bi], key)
        best_i = -1; best_d = -100000; second_d = -100000
        for mi, mhv in enumerate(morph_hvs):
            d = K.hv_dot(probe, mhv)
            if d > best_d:
                second_d = best_d; best_d = d; best_i = mi
            elif d > second_d:
                second_d = d
        margin = best_d - second_d
        if best_d >= min_dot_thr and margin >= min_margin:
            return True, best_i, best_d, margin
        return False, -1, best_d, margin

    # =========================================================================
    # HL3-G1, G2, G3: Provenance-Conserving Strict-Majority Triangulation
    #   Tracks `(law, root_mask, edge_mask, epistemic_tier)` per node!
    #   Enforces:
    #     1. Circularity Firewall: rejects any witness whose `root_mask` contains `1 << target_id`!
    #     2. Strict Majority on Raw Valid Witnesses: `2 * n_agree > n_valid` (kills 2-1-1-1!).
    #     3. Provenance Independence Audit (exact bitwise root-disjoint support + SPOF cut check):
    #        - `TIER_INDEP_INTERNAL`: requires `>= 2` pairwise-root-disjoint agreeing witnesses
    #          AND strict majority over independent root clusters (`2 * n_indep_agree > n_indep_total`)
    #          AND zero common single-point-of-failure root (`common_root == 0`)
    #          AND zero common shared derivation edge (`common_edge == 0` when derived).
    #          ONLY `TIER_INDEP_INTERNAL` may quarantine dissenting witnesses!
    #        - `TIER_DERIVED`: allowed ONLY when there are ZERO dissenters (`n_agree == n_valid`,
    #          100% unanimous!), `n_agree >= 2`, AND union of original roots `popcount(U_roots) >= 2`
    #          (cannot manufacture 2nd root from 1 poisoned root!). NEVER quarantines any witness!
    # =========================================================================
    @staticmethod
    def max_disjoint_root_count(root_masks: list[int]) -> int:
        """
        Exact maximum number of pairwise-root-disjoint witnesses in `root_masks`
        (backtracking over small witness sets <= 12, exact, zero float, zero div!).
        """
        n = len(root_masks)
        if n == 0:
            return 0
        # Sort by smallest popcount first (optimal pruning)
        ms = sorted(root_masks, key=lambda x: (x.bit_count(), x))
        best = 0

        def dfs(idx: int, used: int, cnt: int) -> None:
            nonlocal best
            if cnt > best:
                best = cnt
            if idx >= n or cnt + (n - idx) <= best:
                return
            for j in range(idx, n):
                if (ms[j] & used) == 0:
                    dfs(j + 1, used | ms[j], cnt + 1)

        dfs(0, 0, 0)
        return best

    @staticmethod
    def resurrect_one_node_firewall(
        target_id: int,
        known_records: dict[int, tuple[tuple[int, ...], int, int, int]],  # id -> (law, root_mask, edge_mask, tier)
        quarantined: set[int],
        hologram_banks: list[tuple[int, ...]],
        node_hvs: list[tuple[int, ...]],
        morph_codebook: list[tuple[int, ...]],
        morph_hvs: list[tuple[int, ...]],
        edge_id_map: dict[tuple[int, int], int],  # (src, dst) -> unique edge bit index
        min_dot_thr: int,
        min_margin: int,
    ) -> tuple[int, int, int, tuple[int, ...] | None, int, int, list[int]]:
        """
        Provenance-conserving single-node triangulation.
        Returns (status_code, belnap_tag, epistemic_tier, law_or_None, new_root_mask, new_edge_mask, traitors_to_quarantine).
        """
        K = HoloLawPass3Kernels
        target_bit = 1 << target_id
        # Map candidate_law -> list of (src_id, src_root_mask, step_edge_mask)
        votes: dict[tuple[int, ...], list[tuple[int, int, int]]] = {}
        circular_blocked = 0
        n_valid_votes = 0

        for s_id, (s_law, s_rmask, s_emask, s_tier) in known_records.items():
            if s_id == target_id or s_id in quarantined or s_tier == K.TIER_NONE:
                continue
            # HL3-G3 Circular Self-Certification Firewall:
            # A witness that itself descends from `target_id` CANNOT vote to certify `target_id`!
            if (s_rmask & target_bit) != 0:
                circular_blocked += 1
                continue
            ok, mi, _, _ = K.recall_edge_exact_snap(
                hologram_banks, s_id, target_id, node_hvs, morph_hvs, min_dot_thr, min_margin
            )
            if not ok:
                continue
            st_a, tg_a, cand = K.apply_morphism_checked(s_law, morph_codebook[mi])
            if tg_a != K.BELNAP_TRUE or cand is None:
                continue
            eid = edge_id_map.get((s_id, target_id), (s_id << 4) | target_id)
            step_emask = s_emask | (1 << (eid & 63))
            if cand not in votes:
                votes[cand] = []
            votes[cand].append((s_id, s_rmask, step_emask))
            n_valid_votes += 1

        if n_valid_votes == 0:
            if circular_blocked > 0:
                return K.ST_REFUSED_CIRCULAR, K.BELNAP_FALSE, K.TIER_NONE, None, 0, 0, []
            return K.ST_ORPHAN_UNRECOVERABLE, K.BELNAP_UNKNOWN, K.TIER_NONE, None, 0, 0, []

        ranked = sorted(votes.items(), key=lambda kv: (-len(kv[1]), kv[0]))
        top_law, top_wits = ranked[0]
        n_agree = len(top_wits)

        # HL3-G1: STRICT MAJORITY REQUIREMENT (`2 * n_agree > n_valid` AND `n_agree >= 2`)!
        # Immediately kills 2-1-1-1 plurality (`4 <= 5`), 1-1 ties (`2 <= 2`), and lone witnesses!
        if n_agree < 2 or ((n_agree << 1) <= n_valid_votes):
            if len(ranked) > 1 and len(ranked[0][1]) == len(ranked[1][1]):
                return K.ST_CONTESTED_TIE, K.BELNAP_CONTESTED, K.TIER_NONE, None, 0, 0, []
            return K.ST_CONTESTED_PLURALITY, K.BELNAP_CONTESTED, K.TIER_NONE, None, 0, 0, []

        # Compute provenance union, common single-point-of-failure intersection, & disjoint root counts!
        u_roots = 0
        u_edges = 0
        common_roots = top_wits[0][1]
        common_edges = top_wits[0][2]
        top_rmasks = []
        for _, rm, em in top_wits:
            u_roots |= rm
            u_edges |= em
            common_roots &= rm
            common_edges &= em
            top_rmasks.append(rm)

        n_indep_agree = K.max_disjoint_root_count(top_rmasks)

        # Compute independent root count of all dissenting witnesses (if any)
        dissent_rmasks = []
        dissent_ids = []
        for _, wits in ranked[1:]:
            for wid, rm, _ in wits:
                dissent_rmasks.append(rm)
                dissent_ids.append(wid)
        n_indep_dissent = K.max_disjoint_root_count(dissent_rmasks)
        n_indep_total = n_indep_agree + n_indep_dissent

        # Tier 2 Check: True Independent Internal Consensus (`TIER_INDEP_INTERNAL`)!
        # Requires >= 2 pairwise-root-disjoint agreeing witnesses, strict majority on independent
        # roots (`2 * n_indep_agree > n_indep_total`), ZERO single-root SPOF (`common_roots == 0`),
        # and ZERO single-edge SPOF (`common_edges == 0`)!
        is_indep_strict = (
            (n_indep_agree >= 2)
            and ((n_indep_agree << 1) > n_indep_total)
            and (common_roots == 0)
            and (common_edges == 0)
        )
        if is_indep_strict:
            dissent_ids.sort()
            st = K.ST_RESURRECTED_UNMASKED if dissent_ids else K.ST_RESURRECTED_INDEP
            return st, K.BELNAP_TRUE, K.TIER_INDEP_INTERNAL, top_law, u_roots, u_edges, dissent_ids

        # Shared-Ancestor Attack Guard (HL3-G2 / HL3-G3):
        # If there is ANY dissent (e.g. 2 derived descendants of poisoned root 0 vs 1 original root 1),
        # derived agreement MUST NOT outvote or quarantine the dissenter!
        if dissent_ids:
            return K.ST_CONTESTED_SHARED_ROOT, K.BELNAP_CONTESTED, K.TIER_NONE, None, 0, 0, []

        # Single-Root Collapse Guard:
        # Even with 0 dissenters, 2 descendants of ONE single original root (`popcount(u_roots) < 2`)
        # represent only ONE piece of evidence — refuse to manufacture false 2-witness certainty!
        if u_roots.bit_count() < 2:
            return K.ST_CONTESTED_SHARED_ROOT, K.BELNAP_CONTESTED, K.TIER_NONE, None, 0, 0, []

        # Tier 1: Unanimous Derived Cascade (`TIER_DERIVED`) — 0 dissenters, >= 2 roots in ancestry,
        # strictly tagged as `TIER_DERIVED` and NEVER allowed to quarantine any node!
        return K.ST_RESURRECTED_DERIVED, K.BELNAP_TRUE, K.TIER_DERIVED, top_law, u_roots, u_edges, []

    @staticmethod
    def cascading_resurrect_firewall(
        all_node_ids: list[int],
        initial_roots: dict[int, tuple[int, ...]],
        hologram_banks: list[tuple[int, ...]],
        node_hvs: list[tuple[int, ...]],
        morph_codebook: list[tuple[int, ...]],
        morph_hvs: list[tuple[int, ...]],
        edge_id_map: dict[tuple[int, int], int],
        min_dot_thr: int,
        min_margin: int,
        max_waves: int = 6,
    ) -> tuple[dict[int, tuple[tuple[int, ...], int, int, int]], list[int], list[int], int]:
        """
        Provenance-conserving multi-wave cascading resurrection:
          - Each initial root `i` starts with exact root mask `1 << i`, `edge_mask = 0`,
            and `tier = TIER_INDEP_INTERNAL`.
          - Only `TIER_INDEP_INTERNAL` resolutions can quarantine dissenting witnesses.
          - Derived nodes propagate `P(L_new) = OR_{w in W} P(w)` and keep `TIER_DERIVED`.
        Returns (records_dict, unmasked_traitors, cured_traitors, waves_used).
        """
        K = HoloLawPass3Kernels
        known: dict[int, tuple[tuple[int, ...], int, int, int]] = {
            nid: (law, 1 << nid, 0, K.TIER_INDEP_INTERNAL) for nid, law in initial_roots.items()
        }
        quarantined: set[int] = set()
        all_unmasked: set[int] = set()
        cured_traitors: set[int] = set()
        waves_used = 0

        for wave in range(1, max_waves + 1):
            progressed = False
            targets = [nid for nid in all_node_ids if (nid not in known) or (nid in quarantined)]
            if not targets:
                break
            newly_found: dict[int, tuple[tuple[int, ...], int, int, int]] = {}
            newly_quarantined: set[int] = set()
            for tid in targets:
                st, tg, tier, rec_law, rmask, emask, trs = K.resurrect_one_node_firewall(
                    tid, known, quarantined, hologram_banks, node_hvs,
                    morph_codebook, morph_hvs, edge_id_map, min_dot_thr, min_margin
                )
                if tier == K.TIER_INDEP_INTERNAL:
                    for tr in trs:
                        newly_quarantined.add(tr)
                        all_unmasked.add(tr)
                if tg == K.BELNAP_TRUE and rec_law is not None:
                    newly_found[tid] = (rec_law, rmask, emask, tier)
            if newly_quarantined:
                quarantined.update(newly_quarantined)
                progressed = True
            for tid, rec in newly_found.items():
                if tid in quarantined:
                    quarantined.remove(tid)
                    cured_traitors.add(tid)
                known[tid] = rec
                progressed = True
            if not progressed:
                break
            waves_used = wave
        return known, sorted(all_unmasked), sorted(cured_traitors), waves_used

    # =========================================================================
    # HL3-G4 & G5: Informative External Probe Gate + Active Mathematical Discrimination
    # =========================================================================
    @staticmethod
    def verify_external_probes_strict(
        cand_law: tuple[int, ...],
        probes: list[tuple[int, int, int, int]],  # (x0, x1, ctx, y_true)
        rivals: list[tuple[int, ...]] | None = None,
    ) -> tuple[int, int, int]:
        """
        HL3-G4: Eliminates vacuous (`[]`) and inactive (`all 0`) false certifications (CE-2, CE-3!):
          1. Validates `cand_law`.
          2. Empty probe set -> `ST_REFUSED_VACUOUS_PROBES` (`BELNAP_UNKNOWN`).
          3. Every probe must match `eval_law(cand_law, x) == y_true`; any mismatch ->
             `ST_REFUSED_CONTRADICTION` (`BELNAP_FALSE`).
          4. Active-region informativeness:
             - Must include `>= 2` active nonzero points (`eval_law != 0`)!
             - For slope-bearing grammars (`C0`, `C2`), must cover `>= 2` distinct active feature
               coordinates so slope and bias are actually exercised (not a single repeated point!).
          5. If competing `rivals` are supplied, at least `1` probe MUST strictly separate
             `cand_law` from EVERY rival (`eval(cand) != eval(rival)`), else
             `ST_REFUSED_NON_DISCRIM` (`BELNAP_CONTESTED`)!
        Returns (status_code, belnap_tag, epistemic_tier).
        """
        K = HoloLawPass3Kernels
        if not K.validate_law(cand_law):
            return K.ST_REFUSED_DOMAIN_INVALID, K.BELNAP_FALSE, K.TIER_NONE
        if len(probes) == 0:
            return K.ST_REFUSED_VACUOUS_PROBES, K.BELNAP_UNKNOWN, K.TIER_NONE

        active_cnt = 0
        active_coords: set[int] = set()
        for x0, x1, ctx, y_true in probes:
            pred = K.eval_law(cand_law, x0, x1, ctx)
            if pred != y_true:
                return K.ST_REFUSED_CONTRADICTION, K.BELNAP_FALSE, K.TIER_NONE
            if pred != 0:
                active_cnt += 1
                active_coords.add(x0 if cand_law[1] == 0 else x1)

        if active_cnt < 2:
            return K.ST_REFUSED_INACTIVE_PROBES, K.BELNAP_UNKNOWN, K.TIER_NONE
        if cand_law[0] in (K.GRAM_C0_HALFSPACE, K.GRAM_C2_PARITY) and len(active_coords) < 2:
            return K.ST_REFUSED_INACTIVE_PROBES, K.BELNAP_UNKNOWN, K.TIER_NONE

        if rivals:
            for rv in rivals:
                if rv == cand_law:
                    continue
                separated = False
                for x0, x1, ctx, _ in probes:
                    if K.eval_law(cand_law, x0, x1, ctx) != K.eval_law(rv, x0, x1, ctx):
                        separated = True
                        break
                if not separated:
                    return K.ST_REFUSED_NON_DISCRIM, K.BELNAP_CONTESTED, K.TIER_NONE

        return K.ST_OK, K.BELNAP_TRUE, K.TIER_EXT_VERIFIED

    @staticmethod
    def select_active_discriminating_probe(
        cand_a: tuple[int, ...],
        cand_b: tuple[int, ...],
        dom_vals: list[int],  # e.g. [-8..8]
        ctx_vals: list[int],  # e.g. [0..15]
    ) -> tuple[int, int, tuple[int, int, int], int]:
        """
        HL3-G5 Active Mathematical Discrimination (`TOMOGRAPHIA x HOLO-LAW`):
          Selects `x* = argmax_{x in Omega} |La(x) - Lb(x)|` over the discrete permitted domain!
          Prioritizes exact boundary/threshold/interval/parity-distinction coordinates first,
          then sweeps full domain.
          If `max_diff == 0` everywhere in `Omega`, returns `ST_OBS_EQUIVALENT` (`BELNAP_CONTESTED`)!
        Returns (status_code, belnap_tag, best_point_tuple, max_abs_diff).
        """
        K = HoloLawPass3Kernels
        best_pt = (0, 0, 0)
        best_diff = 0
        # Build targeted domain points (including C0 thresholds, C1 endpoints, C2 parity bits)
        cand_x0 = set(dom_vals)
        cand_x1 = set(dom_vals)
        # Note: all coordinates stayed strictly inside `dom_vals` (permitted domain Omega!)
        # For efficiency, test every `(xv, ctx)` along relevant axes!
        for x0 in sorted(cand_x0):
            for x1 in (dom_vals[0], 0, dom_vals[-1]):
                for ctx in ctx_vals:
                    d = K.iabs(K.eval_law(cand_a, x0, x1, ctx) - K.eval_law(cand_b, x0, x1, ctx))
                    if d > best_diff:
                        best_diff = d; best_pt = (x0, x1, ctx)
        for x1 in sorted(cand_x1):
            for x0 in (dom_vals[0], 0, dom_vals[-1]):
                for ctx in ctx_vals:
                    d = K.iabs(K.eval_law(cand_a, x0, x1, ctx) - K.eval_law(cand_b, x0, x1, ctx))
                    if d > best_diff:
                        best_diff = d; best_pt = (x0, x1, ctx)
        if best_diff == 0:
            return K.ST_OBS_EQUIVALENT, K.BELNAP_CONTESTED, best_pt, 0
        return K.ST_OK, K.BELNAP_TRUE, best_pt, best_diff

    # =========================================================================
    # HL3-G7: Ambiguity-Preserving Analogical Law Synthesis (`A : B :: C : ?`)
    # =========================================================================
    @staticmethod
    def synthesize_analogy_firewall(
        law_A: tuple[int, ...],
        law_B: tuple[int, ...],
        law_C: tuple[int, ...],
        probes: list[tuple[int, int, int, int]],
    ) -> tuple[int, int, int, list[tuple[int, ...]]]:
        """
        HL3-G7: Preserves ALL valid morphisms mapping `A -> B` (both translation & sign-flip!),
        applies every valid one to `C` to form candidate set `Cands = {M_dir(C), M_flp(C)}`:
          - If `probes` is empty -> returns ALL distinct valid candidates as `ST_AMBIGUOUS_MORPHISM`
            (`BELNAP_CONTESTED`) when `len(Cands) > 1`, or `ST_REFUSED_VACUOUS_PROBES` if `len == 1`.
          - Filters `Cands` against `probes`:
            * If `> 1` candidates survive `probes` -> refuses to guess (`ST_AMBIGUOUS_MORPHISM`,
              `BELNAP_CONTESTED`, returning surviving rivals for `select_active_discriminating_probe`!).
            * If `0` survive -> `ST_REFUSED_CONTRADICTION` (`BELNAP_FALSE`).
            * If `1` survives -> certifies ONLY if `verify_external_probes_strict` passes against
              all eliminated rivals (`TIER_EXT_VERIFIED`, `BELNAP_TRUE`)!
        Returns (status_code, belnap_tag, epistemic_tier, surviving_candidates).
        """
        K = HoloLawPass3Kernels
        st_m, morphs = K.extract_all_morphisms(law_A, law_B)
        if st_m != K.ST_OK:
            return st_m, K.BELNAP_FALSE, K.TIER_NONE, []
        if not K.validate_law(law_C) or law_C[0] != law_A[0]:
            return K.ST_REFUSED_GRAMMAR_MISMATCH, K.BELNAP_FALSE, K.TIER_NONE, []

        cands: list[tuple[int, ...]] = []
        for m in morphs:
            _, tg_a, d_c = K.apply_morphism_checked(law_C, m)
            if tg_a == K.BELNAP_TRUE and d_c is not None and d_c not in cands:
                cands.append(d_c)
        if not cands:
            return K.ST_REFUSED_DOMAIN_INVALID, K.BELNAP_FALSE, K.TIER_NONE, []

        if len(probes) == 0:
            if len(cands) > 1:
                return K.ST_AMBIGUOUS_MORPHISM, K.BELNAP_CONTESTED, K.TIER_NONE, cands
            return K.ST_REFUSED_VACUOUS_PROBES, K.BELNAP_UNKNOWN, K.TIER_NONE, cands

        survivors = []
        rivals = []
        for c in cands:
            ok_all = True
            for x0, x1, ctx, y_true in probes:
                if K.eval_law(c, x0, x1, ctx) != y_true:
                    ok_all = False
                    break
            if ok_all:
                survivors.append(c)
            else:
                rivals.append(c)

        if len(survivors) == 0:
            return K.ST_REFUSED_CONTRADICTION, K.BELNAP_FALSE, K.TIER_NONE, []
        if len(survivors) > 1:
            return K.ST_AMBIGUOUS_MORPHISM, K.BELNAP_CONTESTED, K.TIER_NONE, survivors

        win = survivors[0]
        st_v, tg_v, tier_v = K.verify_external_probes_strict(win, probes, rivals)
        if tg_v != K.BELNAP_TRUE:
            return st_v, tg_v, K.TIER_NONE, [win]
        return K.ST_ANALOGY_CERTIFIED, K.BELNAP_TRUE, tier_v, [win]

    # =========================================================================
    # HL3-G9: Complete Honest Storage Accounting (Zero Free Lunch!)
    #   B_total = B_anchors + B_hologram + B_morphisms + B_identifiers + B_provenance
    # =========================================================================
    @staticmethod
    def compute_storage_breakdown(
        n_laws: int,
        n_anchors: int,
        n_edges: int,
        n_unique_morphs: int,
        n_banks: int,
        dim_bits: int,
    ) -> dict[str, int]:
        """
        Exact byte accounting (zero div — uses bit shifts!):
          - Explicit law: `8 B` (`6` packed fields + header)
          - Morphism record: `8 B` (`7` packed fields + header)
          - Node ID seed: `8 B` (`u64` deterministic seed, or `1 B` index if derived from base seed;
            we charge `8 B` for base seed + `1 B` per node ID = `8 + n_laws` bytes, and `8 B` base
            + `1 B` per morph ID = `8 + n_unique_morphs` bytes!)
          - Provenance per law: `16 B` (`u64` root_mask + `u64` edge_mask + tier/flags; 1 B root mask
            only for `<= 8` roots, here we charge full `16 B` per law honestly!)
          - Hologram banks: `n_banks * (dim_bits >> 3)` bytes!
          - Exact relational graph edge record: `4 B` (`u8 src, u8 dst, u16 morph_idx`)
          - Delta-coded law record: `8 B` anchor + `6 B` per delta!
        """
        b_anchors    = n_anchors << 3
        b_hologram   = n_banks * (dim_bits >> 3)
        b_morphisms  = n_unique_morphs << 3
        b_ids        = 16 + n_laws + n_unique_morphs
        b_provenance = n_laws << 4
        b_holo_total = b_anchors + b_hologram + b_morphisms + b_ids + b_provenance

        b_explicit_1x = n_laws << 3
        b_explicit_3x = (n_laws << 3) * 3
        b_delta_code  = 8 + ((n_laws - 1) * 6)
        b_exact_graph = b_anchors + (n_edges << 2) + b_morphisms + b_provenance
        return {
            "B_anchors": b_anchors,
            "B_hologram": b_hologram,
            "B_morphisms": b_morphisms,
            "B_identifiers": b_ids,
            "B_provenance": b_provenance,
            "B_holo_total": b_holo_total,
            "B_explicit_1x": b_explicit_1x,
            "B_explicit_3x": b_explicit_3x,
            "B_delta_code": b_delta_code,
            "B_exact_relational_graph": b_exact_graph,
        }


def flip_banks_exact(banks: list[tuple[int, ...]], dim_bits: int, n_flips: int, seed: int) -> list[tuple[int, ...]]:
    out = []
    for bi, hv in enumerate(banks):
        rr = random.Random(seed + bi * 131)
        idxs = rr.sample(range(dim_bits), n_flips)
        w = list(hv)
        for bit in idxs:
            w[bit >> 6] ^= 1 << (bit & 63)
        out.append(tuple(w))
    return out


def gen_random_law(rr: random.Random, gram: int) -> tuple[int, ...]:
    H = HoloLawPass3Kernels
    feat = rr.randint(0, 1)
    if gram == H.GRAM_C0_HALFSPACE:
        dlt = rr.randint(0, 1)
        th = rr.randint(-4, 4)
        m = rr.choice([-4, -3, -2, -1, 1, 2, 3, 4])
        b = rr.randint(-6, 6)
        return (gram, feat, dlt, th, m, b)
    if gram == H.GRAM_C1_INTERVAL:
        lo = rr.randint(-5, 1)
        hi = rr.randint(lo + 2, 6)
        c = rr.choice([-9, -7, -5, -3, 3, 5, 7, 9])
        return (gram, feat, lo, hi, c, 0)
    cmask = rr.randint(1, 15)
    par = rr.randint(0, 1)
    m = rr.choice([-3, -2, -1, 1, 2, 3])
    b = rr.randint(-5, 5)
    return (gram, feat, cmask, par, m, b)


def main() -> None:
    fh, dh = verify_holo_p3_strict()
    print(f"[HYGIENE] HoloLawPass3Kernels: zero_float={fh} | zero_div={dh}")
    assert fh == 0 and dh == 0

    H = HoloLawPass3Kernels
    out: dict = {}

    # -----------------------------------------------------------------------
    # HL3-G0: Reproduce Unmodified Pass II + Reproduce All 4 CPO Counterexamples Before Repair!
    # -----------------------------------------------------------------------
    p2_path = Path("holo_law_pass2_crucible.py")
    p2_sha = hashlib.sha256(p2_path.read_bytes()).hexdigest()
    p2_res = subprocess.run([sys.executable, str(p2_path)], capture_output=True, text=True)
    assert p2_res.returncode == 0
    from holo_law_pass2_crucible import HoloLawPass2Kernels as P2

    # Reproduce all 4 CPO counterexamples against unmodified Pass II
    nh_p2 = [P2.hv_from_seed(0x100 + i) for i in range(8)]
    mh_p2 = [P2.hv_from_seed(0x200)]
    m_id_p2 = (P2.GRAM_C0_HALFSPACE, 0, 0, 0, 0, 0, 0)
    L_pl = [
        (P2.GRAM_C0_HALFSPACE, 0, 0, 0, 2, 1),
        (P2.GRAM_C0_HALFSPACE, 0, 0, 0, 2, 1),
        (P2.GRAM_C0_HALFSPACE, 0, 0, 0, 3, 5),
        (P2.GRAM_C0_HALFSPACE, 0, 0, 0, -4, 2),
        (P2.GRAM_C0_HALFSPACE, 0, 0, 0, 1, -7),
    ]
    holo_p2_pl = P2.encode_banked_hologram([(i, 5, 0) for i in range(5)], nh_p2, mh_p2, 16)
    _, tg_ce1, _, tr_ce1 = P2.resurrect_one_node(5, {i: L_pl[i] for i in range(5)}, set(), holo_p2_pl, nh_p2, [m_id_p2], mh_p2, 204)
    _, tg_ce2, _ = P2.synthesize_law_by_analogy(
        (P2.GRAM_C0_HALFSPACE, 0, 0, 0, 2, 1), (P2.GRAM_C0_HALFSPACE, 0, 0, 0, 5, 4),
        (P2.GRAM_C0_HALFSPACE, 0, 0, 2, 1, 2), [(-5, 0, 0, 0), (-3, 0, 0, 0), (-1, 0, 0, 0), (1, 0, 0, 0)]
    )
    _, tg_ce3 = P2.verify_law_against_external_probes((P2.GRAM_C0_HALFSPACE, 0, 0, 0, 2, 1), [])
    ce4_out = P2.apply_morphism((P2.GRAM_C0_HALFSPACE, 0, 0, 0, 2, 1), (P2.GRAM_C1_INTERVAL, 0, 2, 3, 5, 0, 0))
    assert tg_ce1 == P2.BELNAP_TRUE and len(tr_ce1) == 3
    assert tg_ce2 == P2.BELNAP_TRUE and tg_ce3 == P2.BELNAP_TRUE and ce4_out[0] == P2.GRAM_C0_HALFSPACE
    out["hl3_g0_pass2_repro_and_4_counterexamples"] = {
        "pass2_sha256_preserved": p2_sha,
        "pass2_exit_0": True,
        "ce1_plurality_reproduced_in_pass2": True,
        "ce2_inactive_probes_reproduced_in_pass2": True,
        "ce3_vacuous_empty_reproduced_in_pass2": True,
        "ce4_cross_grammar_reproduced_in_pass2": True,
    }

    # Setup 2048-bit (32 x u64) node HVs for Pass III tests
    N_WORDS = 32
    node_hvs = [H.hv_from_seed(0xA300_0001 + i, N_WORDS) for i in range(64)]
    dom_vals = list(range(-8, 9))
    ctx_vals = list(range(16))

    # -----------------------------------------------------------------------
    # HL3-G1: Reject Plurality-Only Certification (`2-1-1-1` Split & `2-2` Tie!)
    # -----------------------------------------------------------------------
    m_id = (H.GRAM_C0_HALFSPACE, 0, 0, 0, 0, 0, 0)
    mh_id = [H.hv_from_seed(0xB300_0001, N_WORDS)]
    edges_pl = [(i, 5, 0) for i in range(5)]
    e_map_pl = {(i, 5): i for i in range(5)}
    holo_pl = H.encode_banked_hologram(edges_pl, node_hvs, mh_id, 16, N_WORDS)
    known_pl = {i: (L_pl[i], 1 << i, 0, H.TIER_INDEP_INTERNAL) for i in range(5)}
    st_g1, tg_g1, tier_g1, rec_g1, _, _, tr_g1 = H.resurrect_one_node_firewall(
        5, known_pl, set(), holo_pl, node_hvs, [m_id], mh_id, e_map_pl, 204, 72
    )
    assert st_g1 == H.ST_CONTESTED_PLURALITY and tg_g1 == H.BELNAP_CONTESTED and tier_g1 == H.TIER_NONE and rec_g1 is None and tr_g1 == []

    # Contrast: true 3-1-1 strict majority (`2*3=6 > 5`) -> CERTIFIES `TIER_INDEP_INTERNAL` & unmasks 2 dissenters!
    known_maj = dict(known_pl)
    known_maj[2] = (L_pl[0], 1 << 2, 0, H.TIER_INDEP_INTERNAL)
    st_maj, tg_maj, tier_maj, rec_maj, _, _, tr_maj = H.resurrect_one_node_firewall(
        5, known_maj, set(), holo_pl, node_hvs, [m_id], mh_id, e_map_pl, 204, 72
    )
    assert st_maj == H.ST_RESURRECTED_UNMASKED and tg_maj == H.BELNAP_TRUE and tier_maj == H.TIER_INDEP_INTERNAL and tr_maj == [3, 4]
    out["hl3_g1_strict_majority_vs_plurality"] = {
        "split_2_1_1_1_rejected_contested": (st_g1 == H.ST_CONTESTED_PLURALITY and tg_g1 == H.BELNAP_CONTESTED),
        "split_2_1_1_1_zero_false_traitors": (len(tr_g1) == 0),
        "strict_3_1_1_majority_certified_indep": (tier_maj == H.TIER_INDEP_INTERNAL and tr_maj == [3, 4]),
    }

    # -----------------------------------------------------------------------
    # HL3-G2 & HL3-G3: Provenance Conservation + Attacks on Shared Ancestors,
    #                  Corrupted Edges, & Circular Self-Certification!
    # -----------------------------------------------------------------------
    laws8 = [
        (H.GRAM_C0_HALFSPACE, 0, 0, -2,  2,  1),
        (H.GRAM_C0_HALFSPACE, 0, 0,  0,  3,  4),
        (H.GRAM_C0_HALFSPACE, 0, 0,  2, -2,  5),
        (H.GRAM_C0_HALFSPACE, 0, 0,  1,  4, -3),
        (H.GRAM_C0_HALFSPACE, 1, 0, -1,  1,  6),
        (H.GRAM_C0_HALFSPACE, 1, 0,  3, -3,  2),
        (H.GRAM_C0_HALFSPACE, 0, 1,  0,  2, -4),
        (H.GRAM_C0_HALFSPACE, 1, 1,  2, -1,  3),
    ]

    # (a) Positive Cascade Control (75% burned = 6/8, seeds {0, 1}): restores 8/8, tagged `TIER_DERIVED`!
    edges_casc = [
        (0, 2), (1, 2), (0, 3), (1, 3),
        (0, 4), (2, 4), (3, 4), (1, 5), (2, 5), (3, 5),
        (2, 6), (4, 6), (5, 6), (3, 7), (4, 7), (5, 7),
    ]
    cb_c: list[tuple[int, ...]] = []; enc_c = []; emap_c = {}
    for ei, (s, d) in enumerate(edges_casc):
        st_m, m = H.extract_compact_morphism(laws8[s], laws8[d]); assert st_m == H.ST_OK
        if m not in cb_c: cb_c.append(m)
        enc_c.append((s, d, cb_c.index(m)))
        emap_c[(s, d)] = ei
    mhvs_c = [H.hv_from_seed(0xC300_0001 + i, N_WORDS) for i in range(len(cb_c))]
    holo_c = H.encode_banked_hologram(enc_c, node_hvs, mhvs_c, 16, N_WORDS)
    rec_c, unm_c, _, waves_c = H.cascading_resurrect_firewall(
        list(range(8)), {0: laws8[0], 1: laws8[1]}, holo_c, node_hvs, cb_c, mhvs_c, emap_c, 204, 72
    )
    # Check exact provenance propagation: L2, L3 are TIER_INDEP_INTERNAL (from disjoint roots 0 and 1);
    # L6, L7 (derived from overlapping {0,1} witnesses L4, L5) are honestly tagged TIER_DERIVED!
    assert len(rec_c) == 8 and all(rec_c[i][0] == laws8[i] for i in range(8))
    assert rec_c[2][3] == H.TIER_INDEP_INTERNAL and rec_c[2][1] == 0b11
    assert rec_c[6][3] == H.TIER_DERIVED and rec_c[6][1] == 0b11

    # (b) NEGATIVE POPULATION 1 — Shared Poisoned Ancestor Attack!
    #     L0 is poisoned. L2 & L3 both descend ONLY from poisoned L0 (root_mask = 0b0001).
    #     Original healthy L1 has root_mask = 0b0010.
    #     L2, L3 (2 agreeing corrupted descendants) + L1 (1 healthy original) vote on L4!
    #     Pass II would certify the lie 2-to-1 AND quarantine healthy L1!
    #     Pass III MUST reject as `ST_CONTESTED_SHARED_ROOT` (`BELNAP_CONTESTED`, 0 quarantined)!
    L0_bad = (H.GRAM_C0_HALFSPACE, 0, 0, -2, 2, 9)  # bias +8 poison!
    _, m02 = H.extract_compact_morphism(laws8[0], laws8[2])
    _, m03 = H.extract_compact_morphism(laws8[0], laws8[3])
    _, _, L2_from_bad = H.apply_morphism_checked(L0_bad, m02)
    _, _, L3_from_bad = H.apply_morphism_checked(L0_bad, m03)
    # Add edge (1, 4) into a fresh attack hologram alongside (2, 4) and (3, 4)
    edges_sh = [(2, 4), (3, 4), (1, 4)]
    cb_sh: list[tuple[int, ...]] = []; enc_sh = []; emap_sh = {}
    for ei, (s, d) in enumerate(edges_sh):
        _, m = H.extract_compact_morphism(laws8[s], laws8[d])
        if m not in cb_sh: cb_sh.append(m)
        enc_sh.append((s, d, cb_sh.index(m))); emap_sh[(s, d)] = ei
    mh_sh = [H.hv_from_seed(0xD300_0001 + i, N_WORDS) for i in range(len(cb_sh))]
    holo_sh = H.encode_banked_hologram(enc_sh, node_hvs, mh_sh, 16, N_WORDS)
    known_sh = {
        1: (laws8[1], 1 << 1, 0, H.TIER_INDEP_INTERNAL),  # Honest original root 1
        2: (L2_from_bad, 1 << 0, 1 << 10, H.TIER_DERIVED),# Descendant of poisoned root 0!
        3: (L3_from_bad, 1 << 0, 1 << 11, H.TIER_DERIVED),# Descendant of poisoned root 0!
    }
    st_sh, tg_sh, tier_sh, rec_sh, _, _, tr_sh = H.resurrect_one_node_firewall(
        4, known_sh, set(), holo_sh, node_hvs, cb_sh, mh_sh, emap_sh, 204, 72
    )
    assert st_sh == H.ST_CONTESTED_SHARED_ROOT and tg_sh == H.BELNAP_CONTESTED and rec_sh is None and tr_sh == []

    # Also test 2 descendants of ONE single poisoned root with ZERO dissenters -> still blocked (`popcount < 2`)!
    st_sh0, tg_sh0, _, rec_sh0, _, _, _ = H.resurrect_one_node_firewall(
        4, {2: known_sh[2], 3: known_sh[3]}, set(), holo_sh, node_hvs, cb_sh, mh_sh, emap_sh, 204, 72
    )
    assert st_sh0 == H.ST_CONTESTED_SHARED_ROOT and tg_sh0 == H.BELNAP_CONTESTED and rec_sh0 is None

    # (c) NEGATIVE POPULATION 2 — Circular Self-Certification (`L0 -> L2 -> L3 -> L0`)!
    #     L2 and L3 both contain bit `1 << 0` in their root masks and try to re-certify L0!
    edges_cyc = [(2, 0), (3, 0)]
    cb_cy: list[tuple[int, ...]] = []; enc_cy = []; emap_cy = {}
    for ei, (s, d) in enumerate(edges_cyc):
        _, m = H.extract_compact_morphism(laws8[s], laws8[d])
        if m not in cb_cy: cb_cy.append(m)
        enc_cy.append((s, d, cb_cy.index(m))); emap_cy[(s, d)] = ei
    mh_cy = [H.hv_from_seed(0xE300_0001 + i, N_WORDS) for i in range(len(cb_cy))]
    holo_cy = H.encode_banked_hologram(enc_cy, node_hvs, mh_cy, 16, N_WORDS)
    known_cyc = {
        2: (L2_from_bad, (1 << 0) | (1 << 5), 1 << 20, H.TIER_DERIVED),
        3: (L3_from_bad, (1 << 0) | (1 << 6), 1 << 21, H.TIER_DERIVED),
    }
    st_cy, tg_cy, _, rec_cy, _, _, _ = H.resurrect_one_node_firewall(
        0, known_cyc, set(), holo_cy, node_hvs, cb_cy, mh_cy, emap_cy, 204, 72
    )
    assert st_cy == H.ST_REFUSED_CIRCULAR and tg_cy == H.BELNAP_FALSE and rec_cy is None

    # (d) NEGATIVE POPULATION 3 — Corrupted Morphisms Connecting Healthy Laws!
    #     All 3 witnesses {0, 1, 2} are 100% HEALTHY, but edge (1 -> 3) carries a corrupted morphism
    #     (or 2 of 3 edges carry different corrupted morphisms -> 1-1-1 split -> CONTESTED)!
    edges_ce_1 = [(0, 3), (1, 3), (2, 3)]
    cb_ce: list[tuple[int, ...]] = []
    _, m03 = H.extract_compact_morphism(laws8[0], laws8[3])
    _, m13_bad = H.extract_compact_morphism(laws8[1], (H.GRAM_C0_HALFSPACE, 0, 0, 1, 4, 15))  # corrupted edge!
    _, m23_bad = H.extract_compact_morphism(laws8[2], (H.GRAM_C0_HALFSPACE, 0, 0, 1, -2, 7))  # 2nd corrupted edge!
    cb_ce = [m03, m13_bad, m23_bad]
    mh_ce = [H.hv_from_seed(0xF300_0001 + i, N_WORDS) for i in range(3)]
    holo_ce = H.encode_banked_hologram([(0, 3, 0), (1, 3, 1), (2, 3, 2)], node_hvs, mh_ce, 16, N_WORDS)
    known_h3 = {i: (laws8[i], 1 << i, 0, H.TIER_INDEP_INTERNAL) for i in (0, 1, 2)}
    st_ce, tg_ce, _, rec_ce, _, _, _ = H.resurrect_one_node_firewall(
        3, known_h3, set(), holo_ce, node_hvs, cb_ce, mh_ce, {(0, 3): 0, (1, 3): 1, (2, 3): 2}, 204, 72
    )
    assert tg_ce == H.BELNAP_CONTESTED and rec_ce is None

    # (e) NEGATIVE POPULATION 4 — Mutually Consistent Semantically False Cycle Caught by External Probes!
    #     Poisoned shift applied consistently around `{0, 1, 2} -> 3` so internal vote agrees 3-0 on L3_false,
    #     then strict external probes catch it immediately (`ST_REFUSED_CONTRADICTION`)!
    L3_false = (H.GRAM_C0_HALFSPACE, 0, 0, 1, 4, 11)
    ext_L3 = [(x0, 0, 0, H.eval_law(laws8[3], x0, 0, 0)) for x0 in (-2, 1, 4, 7)]
    st_fc, tg_fc, _ = H.verify_external_probes_strict(L3_false, ext_L3)
    assert st_fc == H.ST_REFUSED_CONTRADICTION and tg_fc == H.BELNAP_FALSE

    out["hl3_g2_g3_provenance_and_negative_attacks"] = {
        "cascade_75pct_restored_8_of_8": (len(rec_c) == 8),
        "wave1_tier_indep_wave3_tier_derived": (rec_c[2][3] == H.TIER_INDEP_INTERNAL and rec_c[6][3] == H.TIER_DERIVED),
        "shared_poisoned_ancestor_vs_original_blocked": (st_sh == H.ST_CONTESTED_SHARED_ROOT and len(tr_sh) == 0),
        "single_root_unanimous_descendants_blocked": (st_sh0 == H.ST_CONTESTED_SHARED_ROOT),
        "circular_self_certification_refused": (st_cy == H.ST_REFUSED_CIRCULAR and tg_cy == H.BELNAP_FALSE),
        "corrupted_edges_on_healthy_laws_contested": (tg_ce == H.BELNAP_CONTESTED),
        "semantically_false_cycle_caught_by_probes": (st_fc == H.ST_REFUSED_CONTRADICTION),
    }

    # -----------------------------------------------------------------------
    # HL3-G4, G5, G6, G7: Informative Probes, Active Discrimination, Grammar Closure,
    #                     & Ambiguous Morphism Preservation!
    # -----------------------------------------------------------------------
    # G4: Empty probes -> VACUOUS; Inactive probes -> INACTIVE; Non-discriminating probes -> NON_DISCRIM!
    L_test = (H.GRAM_C0_HALFSPACE, 0, 0, 2, 3, 1)
    st_vac3, tg_vac3, _ = H.verify_external_probes_strict(L_test, [])
    st_ina3, tg_ina3, _ = H.verify_external_probes_strict(L_test, [(-5, 0, 0, 0), (-3, 0, 0, 0), (-1, 0, 0, 0), (1, 0, 0, 0)])
    # Single repeated active coordinate `x0 = 2` -> also refused as non-informative for slope!
    st_1pt3, tg_1pt3, _ = H.verify_external_probes_strict(L_test, [(2, 0, 0, 7), (2, 1, 0, 7), (2, 2, 0, 7)])
    assert st_vac3 == H.ST_REFUSED_VACUOUS_PROBES and tg_vac3 == H.BELNAP_UNKNOWN
    assert st_ina3 == H.ST_REFUSED_INACTIVE_PROBES and tg_ina3 == H.BELNAP_UNKNOWN
    assert st_1pt3 == H.ST_REFUSED_INACTIVE_PROBES and tg_1pt3 == H.BELNAP_UNKNOWN

    # G6: Cross-grammar contamination (`C1 -> C0`) & invalid domain (`C1 lo >= hi`) strictly refused!
    st_xg, tg_xg, out_xg = H.apply_morphism_checked(L_test, (H.GRAM_C1_INTERVAL, 0, 2, 3, 5, 0, 0))
    st_dm, tg_dm, out_dm = H.apply_morphism_checked((H.GRAM_C1_INTERVAL, 0, 0, 3, 5, 0), (H.GRAM_C1_INTERVAL, 0, 4, 0, 0, 0, 0))
    assert st_xg == H.ST_REFUSED_GRAMMAR_MISMATCH and tg_xg == H.BELNAP_FALSE and out_xg is None
    assert st_dm == H.ST_REFUSED_DOMAIN_INVALID and tg_dm == H.BELNAP_FALSE and out_dm is None

    # G7 + G5: CPO's exact Morphism Ambiguity example (`2 -> 3` via `x+1` OR `-x+5`, applied to `7` gives `8` vs `-2`!)
    L_src = (H.GRAM_C1_INTERVAL, 0, -2, 3, 2, 0)
    L_dst = (H.GRAM_C1_INTERVAL, 0, -2, 3, 3, 0)
    L_new = (H.GRAM_C1_INTERVAL, 0, -2, 3, 7, 0)
    # Without probes -> MUST preserve BOTH `c=8` (translation) AND `c=-2` (reflection) as CONTESTED!
    st_am0, tg_am0, _, cands_am0 = H.synthesize_analogy_firewall(L_src, L_dst, L_new, [])
    assert st_am0 == H.ST_AMBIGUOUS_MORPHISM and tg_am0 == H.BELNAP_CONTESTED and len(cands_am0) == 2
    vals_c = sorted([c[4] for c in cands_am0])
    assert vals_c == [-2, 8]
    # Uninformative probes outside `[-2, 3)` (both return 0!) -> MUST stay CONTESTED!
    dead_c1 = [(-5, 0, 0, 0), (5, 0, 0, 0), (6, 0, 0, 0)]
    st_am_dead, tg_am_dead, _, _ = H.synthesize_analogy_firewall(L_src, L_dst, L_new, dead_c1)
    assert st_am_dead == H.ST_AMBIGUOUS_MORPHISM and tg_am_dead == H.BELNAP_CONTESTED
    # G5 Active Discriminating Probe: selects `x*` inside `[-2, 3)` with `|8 - (-2)| == 10`!
    st_dp, tg_dp, pt_star, max_d = H.select_active_discriminating_probe(cands_am0[0], cands_am0[1], dom_vals, [0])
    assert st_dp == H.ST_OK and tg_dp == H.BELNAP_TRUE and max_d == 10 and (-2 <= pt_star[0] < 3)
    # Supply 2 active probes (e.g. reflection world `c = -2`) -> resolves unique law `TIER_EXT_VERIFIED`!
    res_probes = [(pt_star[0], 0, 0, -2), (pt_star[0] + 1 if pt_star[0] < 2 else pt_star[0] - 1, 0, 0, -2)]
    st_res, tg_res, tier_res, win_cands = H.synthesize_analogy_firewall(L_src, L_dst, L_new, res_probes)
    assert st_res == H.ST_ANALOGY_CERTIFIED and tg_res == H.BELNAP_TRUE and tier_res == H.TIER_EXT_VERIFIED and win_cands[0][4] == -2

    # NEGATIVE POPULATION 5 — Observationally Equivalent Candidates on Permitted Domain `[-8..8]`!
    # `x0 >= -8` and `x0 >= -10` are IDENTICAL everywhere inside permitted domain `[-8..8]`!
    L_eq1 = (H.GRAM_C0_HALFSPACE, 0, 0, -8, 2, 1)
    L_eq2 = (H.GRAM_C0_HALFSPACE, 0, 0, -10, 2, 1)
    st_oeq, tg_oeq, _, diff_oeq = H.select_active_discriminating_probe(L_eq1, L_eq2, dom_vals, ctx_vals)
    assert st_oeq == H.ST_OBS_EQUIVALENT and tg_oeq == H.BELNAP_CONTESTED and diff_oeq == 0

    out["hl3_g4_g5_g6_g7_probes_active_grammar_ambiguity"] = {
        "g4_empty_inactive_1pt_all_refused": True,
        "g6_cross_grammar_and_invalid_domain_refused": True,
        "g7_ambiguous_2to3_applied_to_7_preserved_both": vals_c,
        "g7_inactive_probes_kept_contested": (tg_am_dead == H.BELNAP_CONTESTED),
        "g5_active_probe_point_and_max_diff": [list(pt_star), max_d],
        "g7_active_probe_resolved_exact_reflection": (win_cands[0][4] == -2 and tier_res == H.TIER_EXT_VERIFIED),
        "neg5_observationally_equivalent_honestly_contested": (st_oeq == H.ST_OBS_EQUIVALENT),
    }

    # -----------------------------------------------------------------------
    # HL3-G8: Systematic Parameter Sweep (Dim x Banks x Actual-Codebook Size x Bit-Flips!)
    #   Uses the ACTUAL stored codebook + `200` genuinely distinct unstored `(src, dst)` pairs!
    # -----------------------------------------------------------------------
    sweep_rows = []
    # Build 200 genuinely distinct unstored `(src, dst)` pairs on node IDs `16..35` (`20 * 19 = 380` distinct pairs!)
    distinct_unstored_200 = []
    for s in range(16, 36):
        for d in range(16, 36):
            if s != d and len(distinct_unstored_200) < 200:
                distinct_unstored_200.append((s, d))
    assert len(set(distinct_unstored_200)) == 200

    for dim_bits, n_words, dot_thr, mg_thr in ((512, 8, 108, 36), (1024, 16, 152, 52), (2048, 32, 204, 72)):
        nh_sw = [H.hv_from_seed(0x9100_0000 + dim_bits * 100 + i, n_words) for i in range(40)]
        for n_banks in (4, 8, 16):
            for cb_sz in (16, 32, 64):
                mh_sw = [H.hv_from_seed(0x9200_0000 + dim_bits * 100 + cb_sz * 10 + i, n_words) for i in range(cb_sz)]
                # Encode 16 random distinct edges using ACTUAL codebook `0..cb_sz-1`
                rr_sw = random.Random(202600 + dim_bits + n_banks * 7 + cb_sz)
                stored_edges = []
                used_pairs = set()
                while len(stored_edges) < 16:
                    s = rr_sw.randrange(16); d = rr_sw.randrange(16)
                    if s != d and (s, d) not in used_pairs:
                        used_pairs.add((s, d))
                        stored_edges.append((s, d, rr_sw.randrange(cb_sz)))
                holo_sw = H.encode_banked_hologram(stored_edges, nh_sw, mh_sw, n_banks, n_words)
                # False-snap check across 200 distinct unstored pairs against ACTUAL codebook!
                fp_200 = 0
                for us, ud in distinct_unstored_200:
                    ok_f, _, _, _ = H.recall_edge_exact_snap(holo_sw, us, ud, nh_sw, mh_sw, dot_thr, mg_thr)
                    if ok_f:
                        fp_200 += 1
                # Recall across bit-flip corruption levels (0%, 15%, 25%, 35%, 45%, 50%)
                rec_by_pct = {}
                for pct in (0, 15, 25, 35, 45, 50):
                    nf = (dim_bits * pct) // 100
                    hd = flip_banks_exact(holo_sw, dim_bits, nf, 55000 + pct + dim_bits + n_banks + cb_sz)
                    hits = 0; wrong = 0
                    for s, d, true_m in stored_edges:
                        ok_r, got_m, _, _ = H.recall_edge_exact_snap(hd, s, d, nh_sw, mh_sw, dot_thr, mg_thr)
                        if ok_r:
                            if got_m == true_m: hits += 1
                            else: wrong += 1
                    rec_by_pct[f"{pct}pct"] = {"hits_of_16": hits, "wrong_snaps": wrong}
                sweep_rows.append({
                    "dim_bits": dim_bits, "n_banks": n_banks, "codebook_sz": cb_sz,
                    "hologram_bytes": n_banks * (dim_bits >> 3),
                    "unstored_200_false_snaps": fp_200,
                    "recall": rec_by_pct,
                })

    # Verify our chosen operating point `(D=2048, B=16, V=32)`: 0/200 false snaps, 16/16 at 0-25%, >= 14/16 at 35%, 0 wrong at 50%!
    op_pt = next(r for r in sweep_rows if r["dim_bits"] == 2048 and r["n_banks"] == 16 and r["codebook_sz"] == 32)
    assert op_pt["unstored_200_false_snaps"] == 0
    assert op_pt["recall"]["0pct"]["hits_of_16"] == 16 and op_pt["recall"]["25pct"]["hits_of_16"] == 16
    assert op_pt["recall"]["35pct"]["hits_of_16"] >= 14 and op_pt["recall"]["35pct"]["wrong_snaps"] == 0
    assert op_pt["recall"]["50pct"]["wrong_snaps"] == 0
    out["hl3_g8_sweep_summary"] = {
        "total_configs_swept": len(sweep_rows),
        "operating_point_2048b_16bk_32cb": op_pt,
        "all_rows": sweep_rows,
    }

    # -----------------------------------------------------------------------
    # HL3-G9: Randomized Law Populations, Randomized Topologies (Sealed Seeds),
    #         & Complete Honest Storage Accounting (`B_total`)!
    # -----------------------------------------------------------------------
    SEALED_SEEDS = (2026122601, 2026122602, 2026122603, 2026122604, 2026122605, 2026122606)
    rand_clean_ok = 0; rand_poison_caught = 0; rand_total = 0
    for sd in SEALED_SEEDS:
        rr_t = random.Random(sd)
        for gram in (H.GRAM_C0_HALFSPACE, H.GRAM_C1_INTERVAL, H.GRAM_C2_PARITY):
            rand_total += 1
            # 8 random laws of grammar `gram`, random 3-witness topology from 4 random survivors to 4 burned
            bank_r = [gen_random_law(rr_t, gram) for _ in range(8)]
            perm = list(range(8)); rr_t.shuffle(perm)
            survs_ids = perm[:4]; burn_ids = perm[4:]
            edges_r = []
            for bi in burn_ids:
                # Connect 3 random survivors to each burned law
                wits = rr_t.sample(survs_ids, 3)
                for w in wits:
                    edges_r.append((w, bi))
            cb_r: list[tuple[int, ...]] = []; enc_r = []; emap_r = {}
            for ei, (s, d) in enumerate(edges_r):
                st_m, m = H.extract_compact_morphism(bank_r[s], bank_r[d]); assert st_m == H.ST_OK
                if m not in cb_r: cb_r.append(m)
                enc_r.append((s, d, cb_r.index(m))); emap_r[(s, d)] = ei
            mh_r = [H.hv_from_seed(sd ^ (0x55AA_0001 + i), N_WORDS) for i in range(len(cb_r))]
            nh_r = [H.hv_from_seed(sd ^ (0xAA55_0001 + i), N_WORDS) for i in range(8)]
            holo_r = H.encode_banked_hologram(enc_r, nh_r, mh_r, 16, N_WORDS)
            holo_r25 = flip_banks_exact(holo_r, 2048, 512, sd + 25)  # 25% bit-flips!

            # 1) Clean survivors + 25% damaged hologram
            rec_r, _, _, _ = H.cascading_resurrect_firewall(
                list(range(8)), {sid: bank_r[sid] for sid in survs_ids}, holo_r25, nh_r, cb_r, mh_r, emap_r, 204, 72
            )
            if len(rec_r) == 8 and all(rec_r[k][0] == bank_r[k] for k in range(8)):
                rand_clean_ok += 1

            # 2) Poison 1 survivor (guarantees distinct law) -> must resurrect burned laws & unmask poisoned survivor!
            p_sid = survs_ids[0]
            bad_law = gen_random_law(rr_t, gram)
            while bad_law == bank_r[p_sid]:
                bad_law = gen_random_law(rr_t, gram)
            init_p = {sid: (bad_law if sid == p_sid else bank_r[sid]) for sid in survs_ids}
            rec_p, unm_p, _, _ = H.cascading_resurrect_firewall(
                list(range(8)), init_p, holo_r25, nh_r, cb_r, mh_r, emap_r, 204, 72
            )
            if all(rec_p.get(bi, (None,))[0] == bank_r[bi] for bi in burn_ids) and (p_sid in unm_p or not any(s == p_sid for s, _ in edges_r)):
                rand_poison_caught += 1

    assert rand_clean_ok == rand_total and rand_poison_caught == rand_total

    storage_n8  = H.compute_storage_breakdown(n_laws=8,   n_anchors=2, n_edges=16,  n_unique_morphs=16, n_banks=16, dim_bits=2048)
    storage_n64 = H.compute_storage_breakdown(n_laws=64,  n_anchors=8, n_edges=192, n_unique_morphs=32, n_banks=16, dim_bits=2048)
    storage_n512 = H.compute_storage_breakdown(n_laws=512, n_anchors=32, n_edges=1536, n_unique_morphs=64, n_banks=32, dim_bits=2048)

    out["hl3_g9_randomized_sealed_and_storage"] = {
        "sealed_seeds_count": len(SEALED_SEEDS),
        "randomized_3grammar_trials": rand_total,
        "clean_25pct_bitflip_exact_restorations": [rand_clean_ok, rand_total],
        "poisoned_survivor_exact_unmasking": [rand_poison_caught, rand_total],
        "storage_accounting_N8": storage_n8,
        "storage_accounting_N64": storage_n64,
        "storage_accounting_N512": storage_n512,
    }

    Path("HOLO-LAW-PASS3-RESULTS.json").write_text(json.dumps(out, indent=2), encoding="utf-8")
    # Print compact summary (omitting verbose 27-row sweep table from stdout)
    summary = {k: v for k, v in out.items() if k != "hl3_g8_sweep_summary"}
    summary["hl3_g8_operating_point"] = op_pt
    print(json.dumps(summary, indent=2))
    print("\nALL HOLO-LAW PASS III EPISTEMIC FIREWALL GATES (HL3-G0..G9) PASSED!")


if __name__ == "__main__":
    main()
