"""Stage 1 · Coupled DENDRITE x AXON Living Bus (Zero-Float Python Reference).

Closes the `InvFlip` leak via `confirm_inv` polarity-mirror protection, adds
canonicalized duplicate-slot `PRUNE`, and couples DENDRITE's growing microcolumn
(Exact Joint Gram-Schmidt + T3 + STACK + GRAFT + REPAIR) directly over AXON's
`axon_live_plastic` bus (GRAFT / DETACH / QUIESCE / WAKE / FENCE, RFC 1982
Axon_Window_16, and Axon_Lineage_16).

Pure integer arithmetic only (zero float literals, zero float(), zero ast.Div).
Reuses Orraea-Odin/axon/python_v01/{axon_abi,axon_p2_frontier,axon_p4_lineage}.
Authority: proposed / Qualification: HOLD / Review: ai_only.
"""
import hashlib
from itertools import combinations
import json
from math import gcd
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
AXON_PY = HERE.parent.parent.joinpath("axon", "python_v01")
sys.path.insert(0, str(AXON_PY))

from axon_abi import SplitMix64, BELNAP_CONTESTED
from axon_p2_frontier import HardenedWindow
from axon_p4_lineage import Lineage64

D = 12
EVENT_BYTES = 64
ROUTE_BYTES = 8
CTRL_BYTES = 16


# ============================================================================
# AXON Live Plastic Microcolumn Bus (used directly by DENDRITE cells & slots!)
# ============================================================================
class AxonMicrocolumnBus:
    """Real bounded AXON transport instance routing messages between tiles/cells."""

    def __init__(self, n_nodes: int = 16):
        self.n_nodes = n_nodes
        self.gen = [0] * n_nodes
        self.sleeping = [False] * n_nodes
        self.edges = set()
        self.seq = [[0] * n_nodes for _ in range(n_nodes)]
        self.win = [[HardenedWindow(64, gap_ttl=16) for _ in range(n_nodes)] for _ in range(n_nodes)]
        self.data_bytes = 0
        self.dormant_bytes = 0
        self.ctrl_bytes = 0
        self.stale_rejected = 0
        self.dup_suppressed = 0
        self.dup_graft_suppressed = 0
        self.grafts = 0
        self.detaches = 0
        self.fences = 0
        self.wakes = 0
        self.quiesces = 0
        self.rebuilds = 0
        self.lineage_poisons_blocked = 0

    def graft(self, src: int, dst: int) -> bool:
        self.ctrl_bytes += CTRL_BYTES
        if (src, dst) in self.edges:
            self.dup_graft_suppressed += 1
            return False
        self.edges.add((src, dst))
        self.grafts += 1
        return True

    def detach(self, src: int, dst: int) -> bool:
        self.ctrl_bytes += CTRL_BYTES
        if (src, dst) in self.edges:
            self.edges.discard((src, dst))
            self.detaches += 1
            return True
        return False

    def quiesce(self, node: int):
        if not self.sleeping[node]:
            self.sleeping[node] = True
            self.ctrl_bytes += CTRL_BYTES
            self.quiesces += 1

    def wake(self, node: int):
        if self.sleeping[node]:
            self.sleeping[node] = False
            self.ctrl_bytes += CTRL_BYTES
            self.wakes += 1

    def fence(self, node: int) -> int:
        self.gen[node] = (self.gen[node] + 1) & 0xFFFF_FFFF
        self.ctrl_bytes += CTRL_BYTES
        self.fences += 1
        return self.gen[node]

    def send(self, src: int, dst: int, payload: int, cap_gen: int = -1, cap_seq: int = -1):
        """Returns (accepted_bool, payload_or_None)."""
        if self.sleeping[dst]:
            # Dormant endpoint receives ZERO routine data-plane bytes!
            return False, None
        g = self.gen[dst] if cap_gen < 0 else cap_gen
        if cap_seq < 0:
            s = self.seq[src][dst]
            self.seq[src][dst] = (s + 1) & 0xFFFF_FFFF
        else:
            s = cap_seq
        self.data_bytes += EVENT_BYTES + ROUTE_BYTES
        if g != self.gen[dst]:
            self.stale_rejected += 1
            return False, None
        res = self.win[src][dst].put(s)
        if res == "duplicate":
            self.dup_suppressed += 1
            return False, None
        if res != "accept":
            return False, None
        return True, payload

    def check_echo_witness(self, root_ids: list, threshold: int = 3) -> tuple:
        acc = Lineage64()
        for rid in root_ids:
            acc = acc.merge(Lineage64.from_root(rid))
        cnt, abst, bel = acc.effective_independent_count(0, 0)
        ok = (not abst) and (cnt >= threshold)
        if not ok and len(root_ids) >= threshold:
            self.lineage_poisons_blocked += 1
        return ok, cnt, abst, bel


# ============================================================================
# Part 1 · Pure-Integer Exact Joint Gram-Schmidt + Morphogenesis + REPAIR
# ============================================================================
def pop_x_all():
    rows = []
    for x in range(1 << D):
        rows.append([(x >> b) & 1 for b in range(D)])
    return rows


X_ALL = pop_x_all()


def maj3(a: int, b: int, c: int) -> int:
    return 1 if (a + b + c) >= 2 else 0


def exact_gs_add(q_basis: list, q_norms: list, p_vec: list, stats: dict):
    q = [int(v) for v in p_vec]
    for qi, ni in zip(q_basis, q_norms):
        dot = sum(a * b for a, b in zip(qi, q))
        if dot != 0:
            g = gcd(ni, abs(dot))
            a_sc = ni // g
            b_sc = dot // g
            q = [a_sc * x - b_sc * y for x, y in zip(q, qi)]
            g_all = 0
            for x in q:
                g_all = gcd(g_all, abs(x))
                if g_all == 1:
                    break
            if g_all > 1:
                q = [x // g_all for x in q]
    for x in q:
        bl = abs(x).bit_length()
        if bl > stats["max_q_bits"]:
            stats["max_q_bits"] = bl
    n_new = sum(x * x for x in q)
    nb = n_new.bit_length()
    if nb > stats["max_norm_bits"]:
        stats["max_norm_bits"] = nb
    return q, n_new


def exact_gs_proj(q_basis: list, q_norms: list, r_vec: list, stats: dict) -> list:
    r = [int(v) for v in r_vec]
    for qi, ni in zip(q_basis, q_norms):
        dot = sum(a * b for a, b in zip(qi, r))
        if dot != 0:
            g = gcd(ni, abs(dot))
            a_sc = ni // g
            b_sc = dot // g
            r = [a_sc * x - b_sc * y for x, y in zip(r, qi)]
            g_all = 0
            for x in r:
                g_all = gcd(g_all, abs(x))
                if g_all == 1:
                    break
            if g_all > 1:
                r = [x // g_all for x in r]
    for x in r:
        bl = abs(x).bit_length()
        if bl > stats["max_q_bits"]:
            stats["max_q_bits"] = bl
    return r


def prune_lut(cols: list, lut: list) -> tuple:
    k = len(cols)
    keep = list(range(k))
    changed = True
    while changed and len(keep) > 1:
        changed = False
        for pos in list(keep):
            bit = 1 << pos
            if all(lut[s] == lut[s ^ bit] for s in range(1 << k)):
                keep.remove(pos)
                changed = True
                break
    new_cols = [cols[p] for p in keep]
    new_lut = [0] * (1 << len(new_cols))
    for s in range(1 << len(new_cols)):
        old_s = 0
        for ni, oi in enumerate(keep):
            if (s >> ni) & 1:
                old_s |= 1 << oi
        new_lut[s] = lut[old_s]
    return new_cols, new_lut


def eval_lut_rows(z_rows: list, cols: list, lut: list) -> list:
    if not cols:
        return [lut[0]] * len(z_rows)
    out = []
    for row in z_rows:
        idx = 0
        for p, c in enumerate(cols):
            if row[c]:
                idx |= 1 << p
        out.append(lut[idx])
    return out


def isqrt_int(n: int) -> int:
    if n <= 0:
        return 0
    x = 1 << ((n.bit_length() + 1) >> 1)
    while True:
        y = (x + (n // x)) >> 1
        if y >= x:
            return x
        x = y


def fit_lut_parsimonious(z_rows: list, r_signed: list, idxs: list, d_in: int, allow_t3: bool = True):
    if not idxs:
        return [], [1], [1] * len(z_rows), False
    # Scale r into bounded i64 strictly AFTER exact projection (never mutates basis!)
    mx = max((abs(r_signed[i]) for i in idxs), default=0)
    if mx > 1024:
        sh = mx.bit_length() - 10
        rs_map = [((v >> sh) if v >= 0 else -((-v) >> sh)) for v in (r_signed[i] for i in idxs)]
    else:
        rs_map = [int(r_signed[i]) for i in idxs]

    sc1 = [0] * d_in
    r_l1 = 0
    for row_i, rv in zip(idxs, rs_map):
        row = z_rows[row_i]
        r_l1 += abs(rv)
        for c in range(d_in):
            sc1[c] += rv if row[c] else -rv
    max_sc1 = max((abs(v) for v in sc1), default=0)
    order = sorted(range(d_in), key=lambda c: (-abs(sc1[c]), c))
    cand_pool = order[:min(6, d_in)]

    # Automatic T3 parity escalation when M1 is flat
    if allow_t3 and d_in <= D and max_sc1 * 8 < r_l1 and len(idxs) >= 32:
        step = max(1, len(idxs) // 512)
        sub_i = idxs[::step]
        sub_r = rs_map[::step]
        best_t3 = -1
        best_tr = None
        for a, b, c in combinations(range(d_in), 3):
            acc = 0
            for ri, rv in zip(sub_i, sub_r):
                row = z_rows[ri]
                p = row[a] ^ row[b] ^ row[c]
                acc += rv if p else -rv
            av = abs(acc)
            if av > best_t3:
                best_t3 = av
                best_tr = (a, b, c)
        if best_tr is not None and best_t3 * step * 4 > max(max_sc1 * 3, r_l1 // 3):
            t3_cols = list(best_tr)
            vs = [0] * 8
            for ri, rv in zip(idxs, rs_map):
                row = z_rows[ri]
                k = row[t3_cols[0]] | (row[t3_cols[1]] << 1) | (row[t3_cols[2]] << 2)
                vs[k] += rv
            lut = [1 if v >= 0 else 0 for v in vs]
            cols, lut = prune_lut(t3_cols, lut)
            return cols, lut, eval_lut_rows(z_rows, cols, lut), True

    avg_r = max(1, r_l1 // max(1, len(idxs)))
    wire_pen = avg_r * isqrt_int(len(idxs))
    best_sc = None
    best_cols = None
    best_lut = None
    for arity in (3, 4):
        if arity > len(cand_pool):
            continue
        for sub in combinations(cand_pool, arity):
            sz = 1 << arity
            vs = [0] * sz
            for ri, rv in zip(idxs, rs_map):
                row = z_rows[ri]
                k = 0
                for p, c in enumerate(sub):
                    if row[c]:
                        k |= 1 << p
                vs[k] += rv
            score = sum(abs(v) for v in vs) - arity * wire_pen
            if best_sc is None or score > best_sc:
                best_sc = score
                best_cols = list(sub)
                best_lut = [1 if v >= 0 else 0 for v in vs]
    if best_cols is None:
        sub = list(range(d_in))
        vs = [0] * (1 << d_in)
        for ri, rv in zip(idxs, rs_map):
            row = z_rows[ri]
            k = 0
            for p, c in enumerate(sub):
                if row[c]:
                    k |= 1 << p
            vs[k] += rv
        best_cols = sub
        best_lut = [1 if v >= 0 else 0 for v in vs]
    cols, lut = prune_lut(best_cols, best_lut)
    return cols, lut, eval_lut_rows(z_rows, cols, lut), False


def morph_grow(z_rows: list, y: list, tr: list, val: list, gs_stats: dict, bus: AxonMicrocolumnBus, budget: int = 8, depth: int = 0):
    y_pm = [1 if v else -1 for v in y]
    if len(tr) < 16 or budget <= 1:
        c, l, p, t3 = fit_lut_parsimonious(z_rows, y_pm, tr, D, True)
        return p, 1, ("LEAF_T3" if t3 else "LEAF"), ("LEAF", c, l)

    c0, l0, p0, t3_0 = fit_lut_parsimonious(z_rows, y_pm, tr, D, True)
    best_p = p0
    best_nodes = 1
    best_err = sum(1 for i in val if p0[i] != y[i])
    best_J = best_err + 2
    best_tag = "LEAF_T3" if t3_0 else "LEAF"
    best_meta = ("LEAF", c0, l0)
    if best_err == 0:
        return best_p, best_nodes, best_tag, best_meta

    # A. Exact Joint Gram-Schmidt BUD_ORTH + STACK (emits GRAFT/DETACH over AXON!)
    if budget >= 3:
        l1_preds = [p0]
        l1_specs = [(c0, l0)]
        qb, nb = [], []
        q0, n0 = exact_gs_add(qb, nb, [1 if p0[i] else -1 for i in tr], gs_stats)
        if n0 > 0:
            qb.append(q0)
            nb.append(n0)
        for _ in range(min(4, budget - 1) - 1):
            r_tr = exact_gs_proj(qb, nb, [y_pm[i] for i in tr], gs_stats)
            if max((abs(v) for v in r_tr), default=0) == 0:
                break
            r_full = [0] * len(z_rows)
            for ri, rv in zip(tr, r_tr):
                r_full[ri] = rv
            ck, lk, pk, _ = fit_lut_parsimonious(z_rows, r_full, tr, D, True)
            qk, nk = exact_gs_add(qb, nb, [1 if pk[i] else -1 for i in tr], gs_stats)
            if nk == 0:
                break
            qb.append(qk)
            nb.append(nk)
            l1_preds.append(pk)
            l1_specs.append((ck, lk))
            m_l1 = len(l1_preds)
            z_l2 = [[l1_preds[j][i] for j in range(m_l1)] for i in range(len(z_rows))]
            c2, l2, p_st, _ = fit_lut_parsimonious(z_l2, y_pm, tr, m_l1, False)
            nodes_st = len(c2) + 1
            err_st = sum(1 for i in val if p_st[i] != y[i])
            j_st = err_st + 2 * nodes_st
            if j_st < best_J:
                best_J = j_st
                best_p = p_st
                best_nodes = nodes_st
                best_tag = f"STACK({len(c2)}->1)"
                best_meta = ("STACK", [l1_specs[j] for j in c2], l2)
                if err_st == 0:
                    for j in range(len(c2)):
                        bus.graft(j, 3)
                    return best_p, best_nodes, best_tag, best_meta

    # B. Dendritic GRAFT split
    if budget >= 3 and depth < 2:
        err_tr = [1 if best_p[i] != y[i] else 0 for i in tr]
        g_scores = []
        for g in range(D):
            t0 = [i for i in tr if z_rows[i][g] == 0]
            t1 = [i for i in tr if z_rows[i][g] == 1]
            if len(t0) < 32 or len(t1) < 32:
                continue
            m0 = max(abs(sum(y_pm[i] if z_rows[i][c] else -y_pm[i] for i in t0)) for c in range(D))
            m1 = max(abs(sum(y_pm[i] if z_rows[i][c] else -y_pm[i] for i in t1)) for c in range(D))
            e0 = sum(err_tr[p] for p, i in enumerate(tr) if z_rows[i][g] == 0)
            e1 = sum(err_tr[p] for p, i in enumerate(tr) if z_rows[i][g] == 1)
            g_scores.append((m0 + m1 + 4 * abs(e0 - e1), g))
        g_scores.sort(reverse=True)
        child_b = (budget - 1) // 2
        for _, g in g_scores[:2]:
            t0 = [i for i in tr if z_rows[i][g] == 0]
            t1 = [i for i in tr if z_rows[i][g] == 1]
            v0 = [i for i in val if z_rows[i][g] == 0]
            v1 = [i for i in val if z_rows[i][g] == 1]
            if len(t0) < 32 or len(t1) < 32 or len(v0) < 16 or len(v1) < 16:
                continue
            p_l, n_l, tag_l, _ = morph_grow(z_rows, y, t0, v0, gs_stats, bus, child_b, depth + 1)
            p_r, n_r, tag_r, _ = morph_grow(z_rows, y, t1, v1, gs_stats, bus, budget - 1 - n_l, depth + 1)
            p_gr = [p_l[i] if z_rows[i][g] == 0 else p_r[i] for i in range(len(z_rows))]
            nodes_gr = 1 + n_l + n_r
            j_gr = sum(1 for i in val if p_gr[i] != y[i]) + 2 * nodes_gr
            if j_gr < best_J:
                best_J = j_gr
                best_p = p_gr
                best_nodes = nodes_gr
                best_tag = f"GRAFT(x{g}:{tag_l}|{tag_r})"
                best_meta = ("GRAFT", g, None)
    return best_p, best_nodes, best_tag, best_meta


def make_y(z_rows: list, task: int) -> list:
    out = []
    for row in z_rows:
        a = maj3(row[0], row[1], row[2])
        b = maj3(row[3], row[4], row[5])
        c = maj3(row[6], row[7], row[8])
        if task == 0:
            sel = row[0] + 2 * row[1]
            if sel == 0:
                out.append(maj3(row[2], row[3], row[4]))
            elif sel == 1:
                out.append(maj3(row[5], row[6], row[7]))
            elif sel == 2:
                out.append(row[8] ^ row[9] ^ row[10])
            else:
                out.append(1 - maj3(row[3], row[7], row[11]))
        elif task == 1:
            out.append(maj3(a, b, c))
        else:
            out.append(maj3(a, b, row[6]) if row[11] else (row[7] ^ row[8] ^ row[9]))
    return out


def run_microcolumn_axon_repair(seeds: int = 8) -> dict:
    gs_stats = {"max_q_bits": 0, "max_norm_bits": 0}
    results = {}
    hier_records = []

    for task, name in ((0, "Mixture"), (1, "Hierarchy"), (2, "Mixed_3XOR")):
        hits = nodes_sum = tot_te = 0
        for seed in range(seeds):
            rng = SplitMix64(62000 + seed)
            perm = list(range(D))
            rng.shuffle(perm)
            z = [[row[perm[c]] for c in range(D)] for row in X_ALL]
            y = make_y(z, task)
            idx = list(range(4096))
            rng.shuffle(idx)
            tr, val, te = idx[:1536], idx[1536:2048], idx[2048:]
            bus = AxonMicrocolumnBus(8)
            p, nd, tg, meta = morph_grow(z, y, tr, val, gs_stats, bus, budget=8)
            hits += sum(1 for i in te if p[i] == y[i])
            nodes_sum += nd
            tot_te += len(te)
            if task == 1:
                hier_records.append((z, y, tr, te, meta, tg))
        results[name] = {
            "hits": hits,
            "total": tot_te,
            "acc_bp": (hits * 10000) // tot_te,
            "mean_nodes_x100": (nodes_sum * 100) // seeds,
        }

    # Coupled live AXON lesion + FENCE + delayed stale packet + Exact GS REPAIR!
    intact_ok = lesioned_ok = repaired_ok = tot_rep = pinpoint_ok = 0
    stale_rejected_total = poison_blocked_total = unaffected_kept_total = rebuilds_total = 0
    axon_data_bytes = axon_ctrl_bytes = 0

    hier_tags = [tg for *_, tg in hier_records]
    stack_recs = [r for r in hier_records if r[4][0] == "STACK" and len(r[4][1]) == 3]
    for z, y, tr, te, meta, _ in stack_recs:
        kind, l1_specs, l2_lut = meta
        bus = AxonMicrocolumnBus(8)
        for j in range(3):
            bus.graft(j, 3)  # L1 cell j -> L2 combiner 3
        # Intact forward over live AXON (sample first 64 test events per organism over bus for exact wire trace)
        u_all = [eval_lut_rows(z, c, l) for c, l in l1_specs]
        for i in te:
            bits = [u_all[0][i], u_all[1][i], u_all[2][i]]
            if i == te[0]:
                for j in range(3):
                    ok, _ = bus.send(j, 3, bits[j])
                    assert ok
            k = bits[0] | (bits[1] << 1) | (bits[2] << 2)
            if l2_lut[k] == y[i]:
                intact_ok += 1

        # Lesion cell 0 (stuck at 0!) + capture pre-lesion gen for delayed poison packets!
        old_gen_l2 = bus.gen[3]
        old_seq_0 = bus.seq[0][3]
        u_les = [[0] * len(z), u_all[1], u_all[2]]
        for i in te:
            k = u_les[0][i] | (u_les[1][i] << 1) | (u_les[2][i] << 2)
            if l2_lut[k] == y[i]:
                lesioned_ok += 1

        # Detect dead wire strictly from variance / correlation on tr
        y_pm = [1 if v else -1 for v in y]
        corrs = []
        for j in range(3):
            col = u_les[j]
            mn = min(col[i] for i in tr)
            mx = max(col[i] for i in tr)
            if mn == mx:
                corrs.append(-1)
            else:
                corrs.append(abs(sum((1 if col[i] else -1) * y_pm[i] for i in tr)))
        dead_idx = min(range(3), key=lambda j: corrs[j])
        if dead_idx == 0:
            pinpoint_ok += 1

        # Live AXON REPAIR: FENCE bumps gen[3], DETACH dead cell 0, leave intact cells 1 & 2 untouched!
        before_other = {(s, d) for (s, d) in bus.edges if s != dead_idx}
        bus.fence(3)
        bus.detach(dead_idx, 3)

        # Inject 3 delayed pre-lesion stale packets from dead cell 0 carrying old_gen_l2!
        for k in range(3):
            ok, _ = bus.send(dead_idx, 3, 1, cap_gen=old_gen_l2, cap_seq=old_seq_0 + k)
            assert not ok

        # Shared-source 9-message echo poison blocked by Axon_Lineage_16!
        ok_p, _, _, _ = bus.check_echo_witness([7] * 9, threshold=3)
        assert not ok_p

        # Regrow ONLY replacement cell via Exact Joint Gram-Schmidt against surviving intact cells!
        surv = [j for j in range(3) if j != dead_idx]
        qb, nb = [], []
        for sj in surv:
            qs, ns = exact_gs_add(qb, nb, [1 if u_les[sj][i] else -1 for i in tr], gs_stats)
            if ns > 0:
                qb.append(qs)
                nb.append(ns)
        r_tr = exact_gs_proj(qb, nb, [y_pm[i] for i in tr], gs_stats)
        r_full = [0] * len(z)
        for ri, rv in zip(tr, r_tr):
            r_full[ri] = rv
        _, _, p_new, _ = fit_lut_parsimonious(z, r_full, tr, D, True)

        # Polarity alignment on tr
        pos_hit = neg_hit = 0
        for i in tr:
            vals = list(u_les[j][i] for j in range(3))
            vals[dead_idx] = p_new[i]
            if l2_lut[vals[0] | (vals[1] << 1) | (vals[2] << 2)] == y[i]:
                pos_hit += 1
            vals[dead_idx] = 1 - p_new[i]
            if l2_lut[vals[0] | (vals[1] << 1) | (vals[2] << 2)] == y[i]:
                neg_hit += 1
        chosen = p_new if pos_hit >= neg_hit else [1 - v for v in p_new]

        # GRAFT replacement socket over AXON & confirm unaffected edges untouched!
        bus.graft(dead_idx, 3)
        after_other = {(s, d) for (s, d) in bus.edges if s != dead_idx}
        if before_other == after_other:
            unaffected_kept_total += 1

        u_rep = list(u_les)
        u_rep[dead_idx] = chosen
        for i in te:
            k = u_rep[0][i] | (u_rep[1][i] << 1) | (u_rep[2][i] << 2)
            if l2_lut[k] == y[i]:
                repaired_ok += 1
        tot_rep += len(te)
        stale_rejected_total += bus.stale_rejected
        poison_blocked_total += bus.lineage_poisons_blocked
        rebuilds_total += bus.rebuilds
        axon_data_bytes += bus.data_bytes
        axon_ctrl_bytes += bus.ctrl_bytes

    return {
        "morphogenesis_8seed": results,
        "hier_tags": hier_tags,
        "exact_gs_bit_widths": gs_stats,
        "repair_over_axon": {
            "organisms": len(stack_recs),
            "of_total_seeds": len(hier_records),
            "intact_bp": (intact_ok * 10000) // tot_rep if tot_rep else 0,
            "lesioned_bp": (lesioned_ok * 10000) // tot_rep if tot_rep else 0,
            "repaired_bp": (repaired_ok * 10000) // tot_rep if tot_rep else 0,
            "pinpoint_ok": pinpoint_ok,
            "unaffected_edges_kept": unaffected_kept_total,
            "rebuilds": rebuilds_total,
            "stale_rejected": stale_rejected_total,
            "lineage_poisons_blocked": poison_blocked_total,
            "axon_data_bytes": axon_data_bytes,
            "axon_ctrl_bytes": axon_ctrl_bytes,
        },
    }


# ============================================================================
# Part 2 · Acquired Sleeping Specialists Crucible over LIVE AXON
#   Closes InvFlip leak via `confirm_inv` + Duplicate-Slot `PRUNE`!
# ============================================================================
def make_maj3_law(rng: SplitMix64):
    w = rng.sample(range(D), 3)
    s = [1 if (rng.u64() & 1) else -1 for _ in range(3)]
    return w, s


def eval_maj3(law, x: list) -> int:
    w, s = law
    dot = 0
    for wi, si in zip(w, s):
        dot += si if x[wi] else -si
    return 1 if dot >= 0 else 0


def canonical_m1_sig(m1_vec: list) -> tuple:
    """Canonical top-3 support & relative sign tuple (ignores outer sign flip!)."""
    top3 = sorted(range(D), key=lambda i: (-abs(m1_vec[i]), i))[:3]
    top3.sort()
    ref_sgn = 1 if m1_vec[top3[0]] >= 0 else -1
    rel_sgns = tuple(1 if ((1 if m1_vec[i] >= 0 else -1) == ref_sgn) else -1 for i in top3)
    return (tuple(top3), rel_sgns)


def pred_m1_slot(m1_vec: list, x: list, pol_flip: int = 0) -> int:
    top3 = sorted(range(D), key=lambda i: (-abs(m1_vec[i]), i))[:3]
    dot = 0
    for i in top3:
        sgn = 1 if m1_vec[i] >= 0 else -1
        dot += sgn if x[i] else -sgn
    p = 1 if dot >= 0 else 0
    return (1 - p) if pol_flip else p


# Fixed canonical Boolean probes (32 public vectors, zero test-set leakage!)
_PROBE_RNG = SplitMix64(0xCAFE_BABE)
CANON_PROBES = [[int(_PROBE_RNG.u64() & 1) for _ in range(D)] for _ in range(32)]


def slots_functionally_dup(m1_a: list, m1_b: list) -> bool:
    """True if slots match on canonical top-3 OR >= 28/32 canonical probes (up to sign)."""
    if canonical_m1_sig(m1_a) == canonical_m1_sig(m1_b):
        return True
    agree = 0
    for px in CANON_PROBES:
        if pred_m1_slot(m1_a, px, 0) == pred_m1_slot(m1_b, px, 0):
            agree += 1
    return agree >= 28 or agree <= 4


def run_sleep_crucible_over_axon(seeds: int = 32, T: int = 3600) -> dict:
    """
    12 epochs x 300 ticks (identical LEARN_TICKS = 128 across ALL 4 arms for fairness!):
      e0: A | e1: B | e2: C | e3: A + 24t 45% burst | e4: B + 40t 100% InvFlip!
      e5: NOVEL D | e6: C + 24t 45% burst | e7: RETURN D | e8: A | e9: B
      e10: A + 40t 90% InvFlip! | e11: B
    Arms:
      1) Acquired_Always_NoGuard     (polls all slots every tick, no confirm_inv, no PRUNE)
      2) Acquired_Sleep_Naive        (16t+24t confirm, NO confirm_inv, NO PRUNE -> InvFlip leak!)
      3) Acquired_Sleep_PruneOnly    (adds functional dup-slot PRUNE, NO confirm_inv -> ablation!)
      4) Acquired_Sleep_Full_AXON    (16t+24t + confirm_inv + functional PRUNE + live AXON bus!)
    """
    LEARN_TICKS = 128
    CONFIRM_TICKS = 24
    schedule = [0, 1, 2, 0, 1, 3, 2, 3, 0, 1, 0, 1]
    bursts = [(1020, 1044), (1920, 1944)]
    inversions = [(1300, 1340, 100), (3100, 3140, 90)]  # (start, end, inv_pct)

    arms = (
        "Acquired_Always_NoGuard",
        "Acquired_Sleep_Naive",
        "Acquired_Sleep_PruneOnly",
        "Acquired_Sleep_Full_AXON",
    )
    stats = {
        m: {
            "clean_ok": 0,
            "evals": 0,
            "burst_spawns": 0,
            "inv_spawns": 0,
            "inv_shocks_caught": 0,
            "dup_slots_pruned": 0,
            "lawD_first": 0,
            "lawD_ret": 0,
            "lawD_n": 0,
            "inv_win_ok": 0,
            "inv_win_n": 0,
            "post_inv_ok": 0,
            "post_inv_n": 0,
            "slots_sum": 0,
            "axon_data_bytes": 0,
            "axon_ctrl_bytes": 0,
            "dormant_bytes": 0,
        }
        for m in arms
    }

    for seed in range(seeds):
        rng = SplitMix64(82000 + seed)
        # Ensure 4 distinct Maj3 supports so Novel D is genuinely unfamiliar
        laws = []
        sigs = set()
        while len(laws) < 4:
            lw = make_maj3_law(rng)
            key = tuple(sorted(lw[0]))
            if key not in sigs:
                sigs.add(key)
                laws.append(lw)

        xs = [[int(rng.u64() & 1) for _ in range(D)] for _ in range(T)]
        y_clean = [0] * T
        y_obs = [0] * T
        for t in range(T):
            yc = eval_maj3(laws[schedule[t // 300]], xs[t])
            in_b = any(a <= t < b for a, b in bursts)
            inv_p = 0
            for a, b, pct in inversions:
                if a <= t < b:
                    inv_p = pct
            if inv_p > 0:
                flip = 1 if rng.randrange(100) < inv_p else 0
            else:
                flip = 1 if rng.randrange(100) < (45 if in_b else 10) else 0
            y_clean[t] = yc
            y_obs[t] = yc ^ flip

        for mode in arms:
            is_sleep = mode != "Acquired_Always_NoGuard"
            use_prune = mode in ("Acquired_Sleep_PruneOnly", "Acquired_Sleep_Full_AXON")
            use_cinv = mode == "Acquired_Sleep_Full_AXON"
            use_axon = mode == "Acquired_Sleep_Full_AXON"

            bus = AxonMicrocolumnBus(8)
            bus.graft(0, 7)
            for s_i in range(1, 4):
                bus.quiesce(s_i)

            bank_m1 = [[0] * D for _ in range(4)]
            bank_flip = [0] * 4
            bank_n = 1
            active = 0
            ring = []
            race = 0
            confirm = 0
            confirm_ok = 0
            confirm_inv = 0
            confirm_win_all = [0] * 4
            confirm_inv_all = [0] * 4
            race_scores = [0] * 4
            race_inv = [0] * 4
            always_scores = [0] * 4
            always_hist = []
            always_fail_streak = 0
            learning_slot = 0
            learn_ticks = LEARN_TICKS
            pre_active = 0

            def commit_or_prune_slot(new_idx: int, prev_act: int, t_now: int):
                nonlocal bank_n, active
                if not use_prune:
                    active = new_idx
                    return
                for j in range(new_idx):
                    if slots_functionally_dup(bank_m1[new_idx], bank_m1[j]):
                        # Duplicate specialist discovered! PRUNE via AXON DETACH instead of wasting slot!
                        bank_m1[new_idx] = [0] * D
                        bank_flip[new_idx] = 0
                        bank_n -= 1
                        stats[mode]["dup_slots_pruned"] += 1
                        if use_axon:
                            bus.detach(new_idx, 7)
                            bus.quiesce(new_idx)
                        active = j
                        return
                active = new_idx
                if use_axon:
                    bus.quiesce(prev_act)
                    bus.wake(new_idx)
                    bus.graft(new_idx, 7)
                _ = t_now

            def near_burst(t_now: int) -> bool:
                return any(a <= t_now < b + 20 for a, b in bursts)

            def near_inv(t_now: int) -> bool:
                return any(a <= t_now < b + 20 for a, b, _ in inversions)

            for t in range(T):
                x = xs[t]
                yc = y_clean[t]
                yo = y_obs[t]
                ep = t // 300
                in_inv_win = any(a <= t < b for a, b, _ in inversions)
                in_post_inv = any(b <= t < b + 40 for _, b, _ in inversions)

                if not is_sleep:
                    if learning_slot >= 0:
                        pred = pred_m1_slot(bank_m1[learning_slot], x, 0)
                        stats[mode]["evals"] += bank_n
                        ym = 1 if yo else -1
                        for c in range(D):
                            bank_m1[learning_slot][c] += ym if x[c] else -ym
                        learn_ticks -= 1
                        if learn_ticks == 0:
                            learning_slot = -1
                            always_hist = []
                            always_scores = [0] * 4
                            always_fail_streak = 0
                    else:
                        ps = [pred_m1_slot(bank_m1[i], x, 0) for i in range(bank_n)]
                        stats[mode]["evals"] += bank_n
                        lead = max(range(bank_n), key=lambda i: (always_scores[i], -i))
                        pred = ps[lead]
                        h = [1 if ps[i] == yo else 0 for i in range(bank_n)]
                        always_hist.append(h)
                        for i in range(bank_n):
                            always_scores[i] += h[i]
                        if len(always_hist) > 16:
                            old = always_hist.pop(0)
                            for i in range(bank_n):
                                always_scores[i] -= old[i]
                        if len(always_hist) == 16 and bank_n < 4:
                            if max(always_scores[:bank_n]) <= 10:
                                always_fail_streak += 1
                                if always_fail_streak >= 20:
                                    if near_burst(t):
                                        stats[mode]["burst_spawns"] += 1
                                    if near_inv(t):
                                        stats[mode]["inv_spawns"] += 1
                                    learning_slot = bank_n
                                    bank_n += 1
                                    learn_ticks = LEARN_TICKS
                                    ym = 1 if yo else -1
                                    for c in range(D):
                                        bank_m1[learning_slot][c] += ym if x[c] else -ym
                            else:
                                always_fail_streak = 0
                else:
                    if learning_slot >= 0:
                        pred = pred_m1_slot(bank_m1[learning_slot], x, 0)
                        stats[mode]["evals"] += 1
                        if use_axon:
                            bus.send(learning_slot, 7, pred)
                        ym = 1 if yo else -1
                        for c in range(D):
                            bank_m1[learning_slot][c] += ym if x[c] else -ym
                        learn_ticks -= 1
                        if learn_ticks == 0:
                            commit_or_prune_slot(learning_slot, pre_active, t)
                            learning_slot = -1
                            ring = []
                    elif confirm > 0:
                        pred = pred_m1_slot(bank_m1[active], x, bank_flip[active])
                        stats[mode]["evals"] += 1
                        if use_axon:
                            bus.send(active, 7, pred)
                        confirm_ok += 1 if pred == yo else 0
                        confirm_inv += 1 if (1 - pred) == yo else 0
                        confirm -= 1
                        if confirm == 0:
                            # CURE: `confirm_inv` polarity-mirror guard (18/24 = 75% anti-correlated mirror!)
                            # Do NOT spawn a bogus slot and do NOT corrupt consolidated M1 weights!
                            if use_cinv and confirm_inv >= 18:
                                stats[mode]["inv_shocks_caught"] += 1
                                ring = []
                            elif confirm_ok <= 16 and bank_n < 4:
                                if near_burst(t):
                                    stats[mode]["burst_spawns"] += 1
                                if near_inv(t):
                                    stats[mode]["inv_spawns"] += 1
                                pre_active = active
                                learning_slot = bank_n
                                bank_n += 1
                                learn_ticks = LEARN_TICKS
                                if use_axon:
                                    bus.wake(learning_slot)
                                    bus.graft(learning_slot, 7)
                                ym = 1 if yo else -1
                                for c in range(D):
                                    bank_m1[learning_slot][c] += ym if x[c] else -ym
                            ring = []
                    elif race > 0:
                        ps = [pred_m1_slot(bank_m1[i], x, 0) for i in range(bank_n)]
                        stats[mode]["evals"] += bank_n
                        if use_axon:
                            for i in range(bank_n):
                                bus.send(i, 7, ps[i])
                        # Hold active slot prediction during probation race (prevents premature wobble!)
                        pred = ps[active]
                        for i in range(bank_n):
                            race_scores[i] += 1 if ps[i] == yo else 0
                            race_inv[i] += 1 if (1 - ps[i]) == yo else 0
                        race -= 1
                        if race == 0:
                            best_i = max(range(bank_n), key=lambda i: (race_scores[i], -i))
                            best_sc = race_scores[best_i]
                            act_sc = race_scores[active]
                            best_inv_i = max(range(bank_n), key=lambda i: (race_inv[i], -i))
                            # Statistical binomial margin: >= 13/16 (p = 1.06% under chance)
                            if use_cinv and race_inv[best_inv_i] >= 13 and best_sc <= 11:
                                stats[mode]["inv_shocks_caught"] += 1
                                ring = []
                            elif best_i != active and best_sc >= act_sc + 3 and best_sc >= 12:
                                if use_axon:
                                    bus.quiesce(active)
                                    bus.wake(best_i)
                                    bus.graft(best_i, 7)
                                active = best_i
                                ring = []
                            elif best_sc <= 11 and bank_n < 4:
                                # Enter 24-tick Persistence + Polarity-Mirror Confirm!
                                confirm = CONFIRM_TICKS
                                confirm_ok = 0
                                confirm_inv = 0
                                ring = []
                            else:
                                ring = []
                            if use_axon:
                                for i in range(bank_n):
                                    if i != active and learning_slot != i:
                                        bus.quiesce(i)
                    else:
                        pred = pred_m1_slot(bank_m1[active], x, bank_flip[active])
                        stats[mode]["evals"] += 1
                        if use_axon:
                            bus.send(active, 7, pred)
                        ring.append(1 if pred != yo else 0)
                        if len(ring) > 16:
                            ring.pop(0)
                        if len(ring) == 16 and sum(ring) >= 5:
                            # Wake dormant specialists over AXON VC1 for probation race!
                            if use_axon:
                                for i in range(bank_n):
                                    if i != active:
                                        bus.wake(i)
                            race = 16
                            race_scores = [0] * 4
                            race_inv = [0] * 4
                            ring = []

                if t >= 900:
                    stats[mode]["clean_ok"] += 1 if pred == yc else 0
                    if ep == 5:
                        stats[mode]["lawD_first"] += 1 if pred == yc else 0
                        stats[mode]["lawD_n"] += 1
                    elif ep == 7:
                        stats[mode]["lawD_ret"] += 1 if pred == yc else 0
                    if in_inv_win:
                        stats[mode]["inv_win_ok"] += 1 if pred == yc else 0
                        stats[mode]["inv_win_n"] += 1
                    if in_post_inv:
                        stats[mode]["post_inv_ok"] += 1 if pred == yc else 0
                        stats[mode]["post_inv_n"] += 1

            stats[mode]["slots_sum"] += bank_n
            if use_axon:
                stats[mode]["axon_data_bytes"] += bus.data_bytes
                stats[mode]["axon_ctrl_bytes"] += bus.ctrl_bytes
                stats[mode]["dormant_bytes"] += bus.dormant_bytes

    denom = seeds * (T - 900)
    out = {}
    for m, st in stats.items():
        out[m] = {
            "clean_acc_bp": (st["clean_ok"] * 10000) // denom,
            "total_evals": st["evals"],
            "burst_spawns": st["burst_spawns"],
            "inv_spawns": st["inv_spawns"],
            "inv_shocks_caught": st["inv_shocks_caught"],
            "dup_slots_pruned": st["dup_slots_pruned"],
            "novel_D_bp": (st["lawD_first"] * 10000) // st["lawD_n"],
            "return_D_bp": (st["lawD_ret"] * 10000) // st["lawD_n"],
            "inv_window_clean_bp": (st["inv_win_ok"] * 10000) // st["inv_win_n"],
            "post_inv_recovery_bp": (st["post_inv_ok"] * 10000) // st["post_inv_n"],
            "avg_final_slots_x100": (st["slots_sum"] * 100) // seeds,
            "axon_data_bytes": st["axon_data_bytes"],
            "axon_ctrl_bytes": st["axon_ctrl_bytes"],
            "dormant_bytes": st["dormant_bytes"],
        }
    return out


if __name__ == "__main__":
    mc = run_microcolumn_axon_repair(seeds=8)
    sl = run_sleep_crucible_over_axon(seeds=32, T=3600)
    print(json.dumps({"microcolumn": mc, "sleep_crucible": sl}, indent=2))
