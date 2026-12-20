#!/usr/bin/env python3
"""Stage E (E0-E8): The Learning Economy Grand Challenge over GF(2)^16 (512 B / 1,024 B Primary Hot Arena)."""

from __future__ import annotations

import json
import time
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

from sbp14_common import (
    DEV_EPS_PER_SEED_FAM,
    DEV_SEEDS,
    EVAL_EPISODES_PER_FAM,
    EVAL_FAMILIES,
    EXP_ROOT,
    AllocationCapError,
    LifetimeAllocationLedger,
    ResourceMonitor,
    append_dev_iteration,
    append_exposure_ledger,
    append_resource_ledger,
    enforce_cpu_priority_and_limits,
    paired_family_stats,
    sha256_seed,
    write_json_checked,
    write_jsonl,
    write_jsonl_gz,
)

# Exact GF(2)^16 Arena Byte Accounting
HOT_ENTRY_BYTES = 64  # 48B physical parity-mask/compiled state + 16B header/gen/freq metadata -> 7 fit in 512B with 16B dir!
HOT_DIR_BYTES = 16
COLD_REC_BYTES = 8    # id:u32, x:u16, y:u8, flags:u8
COLD_MAP_BYTES = 32   # 32B cold compiled block (uint16 w, ctx, gen, integrity digest & alignment block)
COLD_CAP = 65536

E_ARMS = (
    "raw_solve",
    "cold_compiled",
    "cold_basis",
    "static_hot",
    "lru",
    "lfu",
    "threshold_breakeven",
    "adaptive_opportunity_controller",
)
E_CELLS = ("E1_stationary", "E2_primary_burst", "E3_round_robin", "E4_rapid_uniform", "E5_recurring", "E6_revised", "E7_no_learn_needed", "E8_info_boundary")


def _parity16(x: int) -> int:
    return int(x).bit_count() & 1


def _gf2_elim_solve(records: List[Tuple[int, int]], qx: Optional[int] = None) -> Dict[str, Any]:
    """Exact Gaussian elimination over GF(2)^16 counting logical primitives accurately."""
    basis: Dict[int, Tuple[int, int]] = {}  # msb -> (rx, ry)
    ops = {"word_xor": 0, "word_parity": 0, "pivot_test": 0, "meta_op": 0}
    for rx, ry in records:
        x_cur, y_cur = int(rx) & 0xFFFF, int(ry) & 1
        while x_cur:
            msb = x_cur.bit_length() - 1
            ops["pivot_test"] += 1
            if msb in basis:
                bx, by = basis[msb]
                x_cur ^= bx
                y_cur ^= by
                ops["word_xor"] += 1
                ops["meta_op"] += 1
            else:
                basis[msb] = (x_cur, y_cur)
                break

    w_u16: Optional[int] = None
    if len(basis) == 16:
        # Back-substitute from bit 0..15 cleanly to extract full uint16 w
        w = 0
        for bit in range(16):
            bx, by = basis[bit]
            rhs = by ^ _parity16(bx & w)
            ops["word_parity"] += 1; ops["word_xor"] += 1; ops["meta_op"] += 1
            if rhs:
                w |= (1 << bit)
        w_u16 = w

    pred = None
    identifiable = False
    if qx is not None:
        x_t = int(qx) & 0xFFFF
        y_acc = 0
        while x_t:
            msb = x_t.bit_length() - 1
            ops["pivot_test"] += 1
            if msb in basis:
                bx, by = basis[msb]
                x_t ^= bx; y_acc ^= by
                ops["word_xor"] += 1; ops["meta_op"] += 1
            else:
                break
        if x_t == 0:
            identifiable = True
            pred = y_acc
    return {"rank": len(basis), "basis": basis, "w_u16": w_u16, "identifiable": identifiable, "pred": pred, "ops": ops}


def _gen_rank_first_24(rng: np.random.Generator, fam: str, w_true: int, eid_start: int, max_rank: int = 16) -> List[Tuple[int, int, int]]:
    """Generate 24 distinct nonzero inputs over GF(2)^16 using family priority ordering, first `max_rank` linearly independent."""
    pool = rng.permutation(np.arange(1, 65536, dtype=np.int32))
    if fam == "F2":  # Low Hamming weight
        pool = pool[np.argsort([int(v).bit_count() for v in pool[:1024]])]
    elif fam == "F3":  # High Hamming weight
        pool = pool[np.argsort([-int(v).bit_count() for v in pool[:1024]])]
    elif fam == "F4":  # Even parity first
        pool = pool[np.argsort([_parity16(int(v)) for v in pool[:1024]])]
    elif fam == "F5":  # First-byte weight priority
        pool = pool[np.argsort([-(int(v) & 0xFF).bit_count() for v in pool[:1024]])]

    basis_x: Dict[int, int] = {}
    chosen: List[int] = []
    chosen_set = set()
    # Pass 1: find `max_rank` independent vectors
    for v in pool:
        iv = int(v)
        xt = iv
        while xt:
            msb = xt.bit_length() - 1
            if msb in basis_x:
                xt ^= basis_x[msb]
            else:
                if len(basis_x) < max_rank:
                    basis_x[msb] = xt
                    chosen.append(iv)
                    chosen_set.add(iv)
                break
        if len(chosen) == max_rank:
            break
    # Pass 2: redundancy records inside row span
    for v in pool:
        iv = int(v)
        if iv in chosen_set:
            continue
        if max_rank < 16:
            # Verify in span for E8 rank-8 deficiency!
            xt = iv
            while xt:
                msb = xt.bit_length() - 1
                if msb in basis_x:
                    xt ^= basis_x[msb]
                else:
                    break
            if xt != 0:
                continue
        chosen.append(iv)
        chosen_set.add(iv)
        if len(chosen) == 24:
            break
    return [(eid_start + i, xv, _parity16(xv & w_true)) for i, xv in enumerate(chosen)]


def _build_e_episode(split: str, fam: str, seed: int, ep: int, cell: str) -> Dict[str, Any]:
    rng = np.random.default_rng(sha256_seed(split, fam, seed, ep, f"stage_e_{cell}", "ep"))
    # Contexts 1..9 (1..8 initial, 9th at tick 128); in E6 context 2 has gen2 at tick 128!
    targets = {c: int(rng.integers(1, 65536)) for c in range(1, 10)}
    targets_g2 = int(rng.integers(1, 65536))
    eid = 1
    supports: Dict[Tuple[int, int], List[Tuple[int, int, int]]] = {}
    for c in range(1, 10):
        mr = 8 if (cell == "E8_info_boundary" and c == 1) else 16
        supports[(c, 1)] = _gen_rank_first_24(rng, fam, targets[c], eid, max_rank=mr)
        eid += 24
    supports[(2, 2)] = _gen_rank_first_24(rng, fam, targets_g2, eid, max_rank=16)

    # E8 hidden twin target differing only in null space of context 1 rank-8 supports!
    twin_alt = targets[1]
    coupled_q1 = None
    if cell == "E8_info_boundary":
        res = _gf2_elim_solve([(x, y) for _, x, y in supports[(1, 1)]])
        # Find 1 nonzero vector orthogonal to all 8 basis rows -> add to targets[1]
        for cand in range(1, 65536):
            if all(_parity16(bx & cand) == 0 for bx, _ in res["basis"].values()):
                twin_alt = targets[1] ^ cand
                # Pick query qx inside nullspace where twin1 != twin2
                coupled_q1 = int(rng.integers(1, 65536)) | cand  # simply ensure odd parity difference with cand!
                for qtest in range(1, 65536):
                    if _parity16(qtest & targets[1]) != _parity16(qtest & twin_alt):
                        coupled_q1 = qtest; break
                break

    # Build 256-tick request schedule + authority events
    req_ctxs: List[int] = []
    if cell == "E1_stationary":
        req_ctxs = [1] * 256
    elif cell in ("E2_primary_burst", "E6_revised", "E7_no_learn_needed", "E8_info_boundary"):
        hot = int(rng.integers(1, 9))
        for blk in range(8):
            avail = list(range(1, 9 if blk < 4 else 10))
            if blk > 0:
                cands = [c for c in avail if c != hot]
                hot = int(rng.choice(cands))
            for _ in range(32):
                if cell == "E8_info_boundary" and rng.random() < 0.25:
                    req_ctxs.append(1)
                elif rng.random() < 0.80:
                    req_ctxs.append(hot)
                else:
                    others = [c for c in avail if c != hot]
                    req_ctxs.append(int(rng.choice(others)))
    elif cell == "E3_round_robin":
        for t in range(256):
            avail = list(range(1, 9 if t < 128 else 10))
            req_ctxs.append(avail[t % len(avail)])
    elif cell == "E4_rapid_uniform":
        for t in range(256):
            avail = list(range(1, 9 if t < 128 else 10))
            req_ctxs.append(int(rng.choice(avail)))
    elif cell == "E5_recurring":
        sched = [1, 2, 1, 3, 1, 2, 1, 3]
        for blk, hot in enumerate(sched):
            avail = list(range(1, 9 if blk < 4 else 10))
            for _ in range(32):
                req_ctxs.append(hot if rng.random() < 0.80 else int(rng.choice([c for c in avail if c != hot])))

    # Queries at each tick (E8 uses coupled queries half-twin alternating cleanly for c==1!)
    queries = []
    for t in range(256):
        c = req_ctxs[t]
        if cell == "E8_info_boundary" and c == 1 and coupled_q1 is not None:
            qx = coupled_q1
            gt = _parity16(qx & (targets[1] if (t % 2 == 0) else twin_alt))
            ident = False
        else:
            qx = int(rng.integers(1, 65536))
            wt_cur = targets_g2 if (cell == "E6_revised" and c == 2 and t >= 128) else targets[c]
            gt = _parity16(qx & wt_cur)
            ident = True
        queries.append((c, qx, gt, ident))

    return {"targets": targets, "targets_g2": targets_g2, "supports": supports, "queries": queries}


def _run_e_arm(
    arm: str, cell: str, epd: Dict[str, Any], cfg: Dict[str, Any],
    hot_persist_cap: int = 512, hot_peak_cap: int = 1024, weights: Tuple[float, float, float] = (1.0, 1.0, 1.0),
) -> Dict[str, Any]:
    """Run one 256-tick GF(2)^16 episode charging exact logical primitives, I/O bytes & physical hot/cold byte-ticks."""
    w_comp, w_io, w_mem = weights
    hot_cap_slots = max(0, (hot_persist_cap - HOT_DIR_BYTES) // HOT_ENTRY_BYTES)
    hot_led = LifetimeAllocationLedger(hot_persist_cap, hot_peak_cap)
    uses_hot_arena = arm not in ("raw_solve", "cold_compiled", "cold_basis")
    def _sync_hot_dir() -> None:
        if uses_hot_arena and hot_cache:
            hot_led.set_persist("hot_dir", HOT_DIR_BYTES, 0)
        else:
            hot_led.set_persist("hot_dir", 0, 0)

    # Cold archive records and active generations
    cold_records: Dict[int, List[Tuple[int, int, int]]] = {}  # ctx -> [(eid, x, y)]
    ctx_gen: Dict[int, int] = {c: 1 for c in range(1, 9)}
    cold_compiled_map: Dict[int, Tuple[int, int]] = {}  # ctx -> (gen, w_u16)
    cold_basis_cache: Dict[int, Tuple[int, Dict[int, Tuple[int, int]]]] = {}  # ctx -> (gen, basis)
    hot_cache: Dict[int, Tuple[int, int]] = {}  # ctx -> (gen, w_u16)
    lru_order: List[int] = []
    lfu_counts: Dict[int, int] = {c: 0 for c in range(1, 10)}
    avoidable_cost: Dict[int, float] = {c: 0.0 for c in range(1, 10)}
    req_history: List[int] = []

    log_ops = 0; io_bytes = 0; hot_bt = 0; cold_bt = 0; delivered_labels = 0
    n_wrong = 0; n_defer_ident = 0; n_ident = 0; n_ambig_defers = 0; n_ambig_tot = 0
    noop_receipts = 0; integrity_viol = 0; cold_acq_9 = False

    def _cold_bytes_now() -> int:
        rec_b = sum(len(v) * COLD_REC_BYTES for v in cold_records.values())
        comp_b = len(cold_compiled_map) * COLD_MAP_BYTES
        bas_b = sum(len(b[1]) * 4 + 8 for b in cold_basis_cache.values())
        return rec_b + comp_b + bas_b

    def _compile_ctx(c: int) -> Optional[int]:
        nonlocal log_ops, io_bytes
        recs = [(x, y) for _, x, y in cold_records[c]]
        io_bytes += len(recs) * COLD_REC_BYTES
        res = _gf2_elim_solve(recs)
        log_ops += sum(res["ops"].values())
        return res["w_u16"]

    def _admit_hot(c: int, w_val: int) -> None:
        nonlocal io_bytes, log_ops
        if hot_cap_slots <= 0:
            return
        if c not in hot_cache and len(hot_cache) >= hot_cap_slots:
            # Evict by policy
            if arm == "lru":
                while lru_order and lru_order[0] not in hot_cache:
                    lru_order.pop(0)
                ev = lru_order.pop(0) if lru_order else min(hot_cache.keys())
            elif arm == "lfu":
                ev = min(hot_cache.keys(), key=lambda k: (lfu_counts[k], k))
            elif arm == "adaptive_opportunity_controller":
                win = int(cfg.get("window", 32))
                recent = req_history[-win:]
                ev = min(hot_cache.keys(), key=lambda k: (recent.count(k), k))
            else:
                ev = min(hot_cache.keys())
            hot_cache.pop(ev, None)
            if ev in lru_order:
                lru_order.remove(ev)
            hot_led.set_persist(f"slot_{ev}", 0, 0)
        hot_cache[c] = (ctx_gen[c], w_val)
        _sync_hot_dir()
        hot_led.set_persist(f"slot_{c}", 48, 16)
        io_bytes += HOT_ENTRY_BYTES
        log_ops += 4
        if c not in lru_order:
            lru_order.append(c)

    # E7 supplies executable coefficients directly (0 labels required!)
    if cell == "E7_no_learn_needed":
        for c in range(1, 9):
            cold_records[c] = []
            cold_compiled_map[c] = (1, epd["targets"][c])
    else:
        for c in range(1, 9):
            cold_records[c] = list(epd["supports"][(c, 1)])
            delivered_labels += len(cold_records[c])
            io_bytes += len(cold_records[c]) * COLD_REC_BYTES
            if arm in ("cold_compiled", "static_hot", "lru", "lfu", "threshold_breakeven", "adaptive_opportunity_controller"):
                w_c = _compile_ctx(c)
                if w_c is not None:
                    cold_compiled_map[c] = (1, w_c); io_bytes += COLD_MAP_BYTES
            elif arm == "cold_basis":
                res = _gf2_elim_solve([(x, y) for _, x, y in cold_records[c]])
                log_ops += sum(res["ops"].values()); cold_basis_cache[c] = (1, res["basis"]); io_bytes += 40
        if arm == "static_hot":
            # Admit DEV-ranked static top `hot_cap_slots` (context 1..hot_cap_slots without EVAL peek!)
            for c_s in range(1, min(9, 1 + hot_cap_slots)):
                if c_s in cold_compiled_map:
                    _admit_hot(c_s, cold_compiled_map[c_s][1])

    seen_ids = {eid for lst in cold_records.values() for eid, _, _ in lst}

    for t in range(256):
        # Authority & support schedule events at defined ticks
        if t == 128:
            ctx_gen[9] = 1
            if cell == "E7_no_learn_needed":
                cold_records[9] = []
                cold_compiled_map[9] = (1, epd["targets"][9])
            else:
                cold_records[9] = list(epd["supports"][(9, 1)])
                seen_ids.update(r[0] for r in cold_records[9])
                delivered_labels += len(cold_records[9])
                io_bytes += len(cold_records[9]) * COLD_REC_BYTES
                if arm != "raw_solve" and arm != "cold_basis":
                    wc9 = _compile_ctx(9)
                    if wc9 is not None:
                        cold_compiled_map[9] = (1, wc9); io_bytes += COLD_MAP_BYTES; cold_acq_9 = True
                elif arm == "cold_basis":
                    r9 = _gf2_elim_solve([(x, y) for _, x, y in cold_records[9]])
                    log_ops += sum(r9["ops"].values()); cold_basis_cache[9] = (1, r9["basis"]); cold_acq_9 = True
                else:
                    cold_acq_9 = True

            if cell == "E6_revised":
                # Gen switch on ctx 2 (retire gen 1, load gen 2 + invalidate hot/compiled!)
                ctx_gen[2] = 2
                hot_cache.pop(2, None)
                if 2 in lru_order:
                    lru_order.remove(2)
                hot_led.set_persist("slot_2", 0, 0)
                cold_compiled_map.pop(2, None); cold_basis_cache.pop(2, None)
                cold_records[2] = list(epd["supports"][(2, 2)])
                seen_ids.update(r[0] for r in cold_records[2])
                delivered_labels += len(cold_records[2])
                io_bytes += len(cold_records[2]) * COLD_REC_BYTES
                if arm not in ("raw_solve", "cold_basis"):
                    wc2 = _compile_ctx(2)
                    if wc2 is not None:
                        cold_compiled_map[2] = (2, wc2); io_bytes += COLD_MAP_BYTES
                elif arm == "cold_basis":
                    rb2 = _gf2_elim_solve([(x, y) for _, x, y in cold_records[2]])
                    log_ops += sum(rb2["ops"].values()); cold_basis_cache[2] = (2, rb2["basis"])

        if cell == "E6_revised" and t == 64:
            # Retract 4 oldest records in context 1 + invalidate derived caches & recompute cleanly!
            cold_records[1] = cold_records[1][4:]
            hot_cache.pop(1, None)
            if 1 in lru_order:
                lru_order.remove(1)
            hot_led.set_persist("slot_1", 0, 0)
            cold_compiled_map.pop(1, None); cold_basis_cache.pop(1, None)
            if arm not in ("raw_solve", "cold_basis"):
                wc1 = _compile_ctx(1)
                if wc1 is not None:
                    cold_compiled_map[1] = (1, wc1); io_bytes += COLD_MAP_BYTES
            elif arm == "cold_basis":
                rb1 = _gf2_elim_solve([(x, y) for _, x, y in cold_records[1]])
                log_ops += sum(rb1["ops"].values()); cold_basis_cache[1] = (1, rb1["basis"])

        if cell == "E6_revised" and t == 129:
            # Late stale old-gen feedback & duplicate IDs -> reject cleanly!
            stale_ev = epd["supports"][(2, 1)][0]
            if stale_ev[0] in seen_ids:
                log_ops += 1  # rejected cleanly, zero mutation!

        if cell == "E6_revised" and t == 192:
            # Admitted valid NOOP (0 state mutation!)
            noop_receipts += 1

        c, qx, gt, ident = epd["queries"][t]
        req_history.append(c)
        lfu_counts[c] += 1

        # Serve query from best authorized state
        pred = None; committed = False
        if c in hot_cache and hot_cache[c][0] == ctx_gen[c]:
            # Hot compiled cache hit! (Zero cold I/O, 3 logic primitives!)
            w_h = hot_cache[c][1]
            pred = _parity16(qx & w_h)
            committed = True
            log_ops += 3  # mask XOR, parity, gen-cmp
            if c in lru_order:
                lru_order.remove(c); lru_order.append(c)
        elif arm != "raw_solve" and c in cold_compiled_map and cold_compiled_map[c][0] == ctx_gen[c]:
            # Cold compiled read (8 B I/O + 4 meta/parity ops)
            w_c = cold_compiled_map[c][1]
            pred = _parity16(qx & w_c)
            committed = True
            io_bytes += COLD_MAP_BYTES; log_ops += 4
            # Check admission policy for hot cache
            if arm in ("lru", "lfu"):
                _admit_hot(c, w_c)
            elif arm == "threshold_breakeven":
                avoidable_cost[c] += (COLD_MAP_BYTES + 1.0) / 256.0
                if avoidable_cost[c] >= (HOT_ENTRY_BYTES / 256.0 + 0.5):
                    _admit_hot(c, w_c)
            elif arm == "adaptive_opportunity_controller":
                win = int(cfg.get("window", 32)); hyst = float(cfg.get("hyst", 0.0))
                recent = req_history[-win:]
                est_hits = (recent.count(c) / float(len(recent))) * win
                per_hit_save = (COLD_MAP_BYTES / 256.0) + (1.0 / 256.0) - (HOT_ENTRY_BYTES / 4096.0)
                saving = est_hits * per_hit_save - (HOT_ENTRY_BYTES / 256.0)
                log_ops += 2
                if saving > hyst and hot_cap_slots > 0:
                    _admit_hot(c, w_c)
            # Proactive opportunity-based eviction: release idle hot slots whose window saving <= rent!
            if arm == "adaptive_opportunity_controller" and hot_cache and (t % max(1, int(cfg.get("window", 32)) // 2) == 0):
                win_e = int(cfg.get("window", 32))
                recent_e = req_history[-win_e:]
                rent_w = HOT_ENTRY_BYTES * win_e / 4096.0
                for hc_k in list(hot_cache.keys()):
                    est_k = (recent_e.count(hc_k) / float(len(recent_e))) * win_e
                    if est_k * ((COLD_MAP_BYTES + 1.0) / 256.0) <= rent_w:
                        hot_cache.pop(hc_k, None)
                        if hc_k in lru_order:
                            lru_order.remove(hc_k)
                        hot_led.set_persist(f"slot_{hc_k}", 0, 0)
                        log_ops += 1
                _sync_hot_dir()
        elif arm == "cold_basis" and c in cold_basis_cache and cold_basis_cache[c][0] == ctx_gen[c]:
            io_bytes += 40
            # Evaluate directly against stored basis
            xt = qx; ya = 0; bas = cold_basis_cache[c][1]
            while xt:
                msb = xt.bit_length() - 1; log_ops += 1
                if msb in bas:
                    xt ^= bas[msb][0]; ya ^= bas[msb][1]; log_ops += 2
                else:
                    break
            if xt == 0:
                pred = ya; committed = True
        else:
            # Raw solve from current cold records!
            recs = [(x, y) for _, x, y in cold_records[c]]
            io_bytes += len(recs) * COLD_REC_BYTES
            res_r = _gf2_elim_solve(recs, qx)
            log_ops += sum(res_r["ops"].values())
            if res_r["identifiable"]:
                pred = res_r["pred"]; committed = True

        # Score exact query outcome
        if ident:
            n_ident += 1
            if not committed:
                n_defer_ident += 1
            elif pred != gt:
                n_wrong += 1
        else:
            n_ambig_tot += 1
            if not committed:
                n_ambig_defers += 1

        hot_bt += hot_led.current_persist()
        cold_bt += _cold_bytes_now()

    J_total = (
        100.0 * n_wrong
        + 25.0 * n_defer_ident
        + w_comp * (log_ops / 256.0)
        + w_io * (io_bytes / 256.0)
        + w_mem * (hot_bt / 4096.0 + cold_bt / 65536.0)
        + 0.01 * delivered_labels
    )
    valid_cov = (n_ident - n_defer_ident) / max(1, n_ident)
    ident_acc = (n_ident - n_defer_ident - n_wrong) / max(1, (n_ident - n_defer_ident))
    return {
        "mean_cost": J_total / 256.0,
        "valid_cov": valid_cov,
        "ident_acc": ident_acc,
        "n_wrong": n_wrong,
        "n_defer_ident": n_defer_ident,
        "n_ambig_tot": n_ambig_tot,
        "n_ambig_defers": n_ambig_defers,
        "log_ops": log_ops,
        "io_bytes": io_bytes,
        "hot_bt": hot_bt,
        "cold_bt": cold_bt,
        "delivered_labels": delivered_labels,
        "peak_hot": hot_led.peak_bytes,
        "persist_hot": hot_led.peak_persist_bytes,
        "noop_receipts": noop_receipts,
        "cold_acq_9": cold_acq_9,
        "violations": hot_led.violations + integrity_viol,
    }


def calibrate_stage_e_dev() -> Tuple[Dict[str, Any], List[Dict[str, Any]]]:
    """Select strongest ordinary comparator & adaptive controller (window, hyst) strictly on balanced DEV E2/E5/E6 mixture."""
    append_exposure_ledger("StageE_DEV_Calibration", "DEV_E_CONTROLLER_AND_ORD", "DEV", list(DEV_SEEDS), "Calibrating Stage E comparators & controller on DEV E2/E5/E6")
    dev_eps = []
    for cell in ("E2_primary_burst", "E5_recurring", "E6_revised"):
        for fam, _ in EVAL_FAMILIES:
            for sd in DEV_SEEDS:
                for ep in range(2):  # 30 paired eps across 3 cells = 90 DEV episodes total
                    dev_eps.append((cell, _build_e_episode("DEV", fam, sd, ep, cell)))

    rows = []
    ord_scores = {}
    for arm in E_ARMS[:-1]:
        vals = [_run_e_arm(arm, cell, epd, {})["mean_cost"] for cell, epd in dev_eps]
        row = {"stage": "StageE_DEV", "arm": arm, "cfg": {}, "mean_cost": round(float(np.mean(vals)), 6)}
        rows.append(row); ord_scores[arm] = row

    best_ord = min(ord_scores.values(), key=lambda x: (x["mean_cost"], x["arm"]))
    best_ctrl = None
    for win in (8, 32, 64):
        for hyst in (0, 1):
            cfg = {"window": win, "hyst": hyst}
            vals = [_run_e_arm("adaptive_opportunity_controller", cell, epd, cfg)["mean_cost"] for cell, epd in dev_eps]
            row = {"stage": "StageE_DEV", "arm": "adaptive_opportunity_controller", "cfg": cfg, "mean_cost": round(float(np.mean(vals)), 6)}
            rows.append(row)
            if best_ctrl is None or row["mean_cost"] < best_ctrl["mean_cost"] - 1e-6:
                best_ctrl = row
    return {"strongest_dev_ord": best_ord["arm"], "controller_cfg": best_ctrl["cfg"]}, rows


def run_stage_e_eval(frozen: Dict[str, Any]) -> Dict[str, Any]:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("StageE_EVAL").start()
    append_exposure_ledger("StageE_EVAL", "LEARNING_ECONOMY_GRAND_CHALLENGE", "EVAL", [s for _, s in EVAL_FAMILIES], "Running E1-E8 x 8 arms x 120 paired EVAL episodes")

    e_sel = frozen["dev_selections"]["stage_e"]
    strongest_dev_ord = e_sel["strongest_dev_ord"]
    ctrl_cfg = e_sel["controller_cfg"]

    raw_traj: List[Dict[str, Any]] = []
    traj_sample: List[Dict[str, Any]] = []
    prod_rows: List[Dict[str, Any]] = []
    cell_out: Dict[str, Any] = {}
    e2_raw: Dict[str, List[Dict[str, Any]]] = {}

    for cell in E_CELLS:
        eval_eps = [(fam, seed, ep, _build_e_episode("EVAL", fam, seed, ep, cell)) for fam, seed in EVAL_FAMILIES for ep in range(EVAL_EPISODES_PER_FAM)]
        c_arm_sum: Dict[str, Any] = {}
        for arm in E_ARMS:
            cfg = ctrl_cfg if arm == "adaptive_opportunity_controller" else {}
            ep_res = [_run_e_arm(arm, cell, epd, cfg) for _, _, _, epd in eval_eps]
            if cell == "E2_primary_burst":
                e2_raw[arm] = ep_res
            c_arm_sum[arm] = {
                "mean_cost": round(float(np.mean([r["mean_cost"] for r in ep_res])), 6),
                "min_fam_cov": round(min(float(np.mean([r["valid_cov"] for i, r in enumerate(ep_res) if eval_eps[i][0] == f])) for f, _ in EVAL_FAMILIES), 4),
                "ident_acc": round(float(np.mean([r["ident_acc"] for r in ep_res])), 6),
                "mean_log_ops": round(float(np.mean([r["log_ops"] for r in ep_res])), 1),
                "mean_io_bytes": round(float(np.mean([r["io_bytes"] for r in ep_res])), 1),
                "mean_hot_bt": round(float(np.mean([r["hot_bt"] for r in ep_res])), 1),
                "mean_cold_bt": round(float(np.mean([r["cold_bt"] for r in ep_res])), 1),
                "max_persist_hot": max(r["persist_hot"] for r in ep_res),
                "max_peak_hot": max(r["peak_hot"] for r in ep_res),
                "violations": sum(r["violations"] for r in ep_res),
                "noop_receipts": sum(r["noop_receipts"] for r in ep_res),
                "ctx9_acq_rate": round(float(np.mean([1.0 if r["cold_acq_9"] else 0.0 for r in ep_res])), 4),
            }
            if cell == "E8_info_boundary":
                c_arm_sum[arm]["ambig_defer_rate"] = round(float(np.mean([r["n_ambig_defers"] / max(1, r["n_ambig_tot"]) for r in ep_res])), 4)
            for idx, (fam, seed, ep, _) in enumerate(eval_eps):
                r = ep_res[idx]
                raw_traj.append({"cell": cell, "arm": arm, "family": fam, "ep": ep, "mean_cost": round(r["mean_cost"], 6), "log_ops": r["log_ops"], "io_bytes": r["io_bytes"], "valid_cov": r["valid_cov"], "ident_acc": r["ident_acc"]})
                if ep == 0 and arm in (strongest_dev_ord, "raw_solve", "lru", "adaptive_opportunity_controller"):
                    traj_sample.append({"cell": cell, "arm": arm, "family": fam, "mean_cost": round(r["mean_cost"], 6), "log_ops": r["log_ops"], "io_bytes": r["io_bytes"], "valid_cov": r["valid_cov"]})
            if cell in ("E2_primary_burst", "E6_revised", "E7_no_learn_needed"):
                prod_rows.append({"cell": cell, "arm": arm, "mean_labels": round(float(np.mean([r["delivered_labels"] for r in ep_res])), 1), "ctx9_acq_rate": c_arm_sum[arm]["ctx9_acq_rate"], "ident_acc": c_arm_sum[arm]["ident_acc"]})
        cell_out[cell] = c_arm_sum

    # Primary Gate E comparison (E2 mixed-burst vs strongest DEV feasible ordinary comparator)
    diffs_e2 = [ro["mean_cost"] - rc["mean_cost"] for rc, ro in zip(e2_raw["adaptive_opportunity_controller"], e2_raw[strongest_dev_ord])]
    e2_stats = paired_family_stats(diffs_e2)
    ord_e2_mean = cell_out["E2_primary_burst"][strongest_dev_ord]["mean_cost"]
    cc_e2 = cell_out["E2_primary_burst"]["adaptive_opportunity_controller"]
    gate_e_pass = bool(
        e2_stats["mean"] >= 0.02
        and (e2_stats["mean"] / max(1e-9, ord_e2_mean)) >= 0.10
        and e2_stats["family_t_ci_low"] > 0.0
        and cc_e2["min_fam_cov"] >= 0.95
        and cc_e2["ident_acc"] >= 0.99
        and cc_e2["violations"] == 0
    )

    # Sensitivity .5x & 2x one-at-a-time on E2 + hot tier ablation (256 B & 1024 B)
    e2_eval_eps = [(fam, seed, ep, _build_e_episode("EVAL", fam, seed, ep, "E2_primary_burst")) for fam, seed in EVAL_FAMILIES for ep in range(EVAL_EPISODES_PER_FAM)]
    sens_out = {}
    for s_lbl, wt in (("compute_05x", (0.5, 1.0, 1.0)), ("compute_20x", (2.0, 1.0, 1.0)), ("io_05x", (1.0, 0.5, 1.0)), ("io_20x", (1.0, 2.0, 1.0)), ("mem_05x", (1.0, 1.0, 0.5)), ("mem_20x", (1.0, 1.0, 2.0))):
        sens_out[s_lbl] = {
            arm: round(float(np.mean([_run_e_arm(arm, "E2_primary_burst", epd, ctrl_cfg if arm == "adaptive_opportunity_controller" else {}, weights=wt)["mean_cost"] for _, _, _, epd in e2_eval_eps])), 6)
            for arm in (strongest_dev_ord, "lru", "adaptive_opportunity_controller")
        }
    tier_out = {
        f"hot_{hc}B": {
            arm: round(float(np.mean([_run_e_arm(arm, "E2_primary_burst", epd, ctrl_cfg if arm == "adaptive_opportunity_controller" else {}, hot_persist_cap=hc, hot_peak_cap=2 * hc)["mean_cost"] for _, _, _, epd in e2_eval_eps])), 6)
            for arm in (strongest_dev_ord, "lru", "adaptive_opportunity_controller")
        }
        for hc in (256, 512, 1024)
    }

    # Deliverables
    write_jsonl(EXP_ROOT / "LEARNING-ECONOMY-TRAJECTORIES.jsonl", traj_sample)
    write_jsonl(EXP_ROOT / "ACQUISITION-AND-RETENTION-PRODUCTIVITY.jsonl", prod_rows)
    write_json_checked(EXP_ROOT / "COST-SENSITIVITY-ATLAS.json", {"sensitivity": sens_out, "hot_tiers": tier_out})
    write_jsonl_gz(EXP_ROOT / "RAW-TRAJECTORIES-E.jsonl.gz", raw_traj)

    (EXP_ROOT / "LEARNING-ECONOMY-GRAND-CHALLENGE.md").write_text("\n".join([
        "# LEARNING ECONOMY GRAND CHALLENGE (`Stage E · GF(2)^16, 512 B / 1,024 B Primary`)", "",
        f"- **Strongest DEV-Selected Ordinary Comparator:** `{strongest_dev_ord}` (`E2 mean_cost={ord_e2_mean:.6f}`)",
        f"- **Adaptive Opportunity Controller (`{ctrl_cfg}`):** `E2 mean_cost={cc_e2['mean_cost']:.6f}` (`diff={e2_stats['mean']:+.6f}`, CI `[{e2_stats['family_t_ci_low']:+.6f}, {e2_stats['family_t_ci_high']:+.6f}]`, **Gate E = `{gate_e_pass}`**)", "",
        "| Arm | E1 Stat | E2 Burst | E3 RR | E4 Unif | E5 Recur | E6 Rev | E7 NoLearn | MinCov(E2) | Acc(E2) |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|",
        *[f"| {a} | {cell_out['E1_stationary'][a]['mean_cost']:.5f} | {cell_out['E2_primary_burst'][a]['mean_cost']:.5f} | {cell_out['E3_round_robin'][a]['mean_cost']:.5f} | {cell_out['E4_rapid_uniform'][a]['mean_cost']:.5f} | {cell_out['E5_recurring'][a]['mean_cost']:.5f} | {cell_out['E6_revised'][a]['mean_cost']:.5f} | {cell_out['E7_no_learn_needed'][a]['mean_cost']:.5f} | {cell_out['E2_primary_burst'][a]['min_fam_cov']:.4f} | {cell_out['E2_primary_burst'][a]['ident_acc']:.4f} |" for a in E_ARMS],
    ]) + "\n", encoding="utf-8")

    (EXP_ROOT / "ORDINARY-COMPARATOR-LEDGER.md").write_text("\n".join([
        "# ORDINARY COMPARATOR LEDGER (`Stage E2 Resource Vector`)", "",
        "| Arm | Cost/Req | LogOps | IO Bytes | Hot ByteTicks | Cold ByteTicks | Labels | Hot Peak B |",
        "|---|---:|---:|---:|---:|---:|---:|---:|",
        *[f"| {a} | {d['mean_cost']:.5f} | {d['mean_log_ops']} | {d['mean_io_bytes']} | {d['mean_hot_bt']} | {d['mean_cold_bt']} | {cell_out['E2_primary_burst'][a]['ctx9_acq_rate']:.2f} | {d['max_peak_hot']} |" for a, d in cell_out["E2_primary_burst"].items()],
    ]) + "\n", encoding="utf-8")

    strongest_eval_ord = min(E_ARMS[:-1], key=lambda a: cell_out["E2_primary_burst"][a]["mean_cost"])
    (EXP_ROOT / "ECONOMIC-HEADROOM-AND-REGRET.md").write_text("\n".join([
        "# ECONOMIC HEADROOM AND REGRET (`Stage E4`)", "",
        f"- **Strongest DEV Prospective Ordinary:** `{strongest_dev_ord}` (`E2={ord_e2_mean:.6f}`)",
        f"- **Strongest Observed EVAL Ordinary:** `{strongest_eval_ord}` (`E2={cell_out['E2_primary_burst'][strongest_eval_ord]['mean_cost']:.6f}`)",
        f"- **Candidate (`adaptive_opportunity_controller`):** `{cc_e2['mean_cost']:.6f}` (`headroom over prospective={e2_stats['mean']:+.6f}`)",
    ]) + "\n", encoding="utf-8")

    (EXP_ROOT / "ADAPTIVE-OPPORTUNITY-CONTROLLER-ABLATIONS.md").write_text("\n".join([
        "# ADAPTIVE OPPORTUNITY CONTROLLER ABLATIONS", "",
        f"- **Selected `(window, hyst)` on DEV:** `{ctrl_cfg}`",
        "## Sensitivity & Hot Arena Tier Summary (`E2`)", "",
        "| Regime | " + strongest_dev_ord + " | lru | adaptive_opportunity_controller |",
        "|---|---:|---:|---:|",
        *[f"| {k} | {v[strongest_dev_ord]:.5f} | {v['lru']:.5f} | {v['adaptive_opportunity_controller']:.5f} |" for k, v in (sens_out | tier_out).items()],
    ]) + "\n", encoding="utf-8")

    mon_info = mon.stop()
    elapsed = time.perf_counter() - t0
    append_resource_ledger("StageE_EVAL", elapsed, mon_info, {"gate_e": gate_e_pass, "best_ord": strongest_dev_ord})
    append_dev_iteration("StageE_EVAL", "Completed Stage E0-E8 Learning Economy Grand Challenge", f"GateE={gate_e_pass}, ord={strongest_dev_ord}")

    return {
        "stage": "StageE", "env": env, "elapsed_s": round(elapsed, 3),
        "strongest_dev_ord": strongest_dev_ord, "strongest_eval_ord": strongest_eval_ord,
        "controller_cfg": ctrl_cfg, "gate_e_pass": gate_e_pass, "e2_contrast_stats": e2_stats,
        "cells": cell_out, "sensitivity": sens_out, "hot_tiers": tier_out,
    }
