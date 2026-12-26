package lacey_a001

// ============================================================================
// PANTHEON-LACEY-a001 · REAL Frozen Donor Adapters (Read-Only Imports!)
// ZERO hidden learning, ZERO silent proxies, EVERY call billed explicitly!
// Unavailable donors (ACULEUS, CRYOSTASIS) are NOT mocked here.
// ============================================================================

import pr  "../../../../prismatic/src"
import ec  "../../../../echomantia/src"
import no  "../../../../noesis/src"
import fm  "../../../../ferryman/src"
import syz "../../../../syzygy_tile/src"
import gw  "../../../../glasswing-tempest-a002/src"
import crd "../../../../credit/src"
import pal "../../../../palindromia/src"
import ygg "../../../../yggdrasil/src"
import am  "../../../../aether_mnemosyne/src"

// ── 1. Honest byte accounting for real donor states ──────────────────────────
donor_state_bytes :: proc "contextless" (mask: u32) -> i64 {
	bytes: i64 = 8 + 8 + 64 // Base truth table (u64) + valid mask + contradiction counters (64 B)
	if (mask & EL_PRISMATIC)   != 0 { bytes += i64(size_of(pr.Observer)) }
	if (mask & EL_ECHOMANTIA)  != 0 { bytes += 2 * 64 } // 64-tap mod-257 echo ring
	if (mask & EL_NOESIS)      != 0 { bytes += 8 * 8 }  // 8-row GF(2) RREF basis
	if (mask & EL_FERRYMAN)    != 0 { bytes += i64(size_of(fm.State)) }
	if (mask & EL_SYZYGY)      != 0 { bytes += i64(size_of(syz.Syz_Seam_Frame_64)) + 16 }
	if (mask & EL_GLASSWING)   != 0 { bytes += i64(size_of(gw.GW_Two_Speed_Cusum)) }
	if (mask & EL_CREDIT)      != 0 { bytes += 64 }     // 64 bounded ternary/metaplastic slots
	if (mask & EL_PALINDROMIA) != 0 { bytes += i64(size_of(pal.Palindromia_Cell_128)) }
	if (mask & EL_YGGDRASIL)   != 0 { bytes += 32 }     // Active 2-adic ball summaries
	if (mask & EL_AETHER)      != 0 { bytes += 4 * i64(size_of(am.FOEM_Factor_32)) }
	if (mask & EL_LOCAL_THAW)  != 0 { bytes += 64 }     // Per-address local thaw evidence counters
	return bytes
}

// ── 2. PRISMATIC adapter: live GF(2) Observer contradiction certificate ──────
adapt_prismatic_certify_linear :: proc "contextless" (
	row_masks: []u64,
	parities:  []u8,
	n_bits:    int,
) -> (contradictions: int, rank: int, ops: i64) {
	o: pr.Observer
	if pr.observer_init(&o, n_bits) != .RESOLVED {
		return 0, 0, 1
	}
	lim := min(len(row_masks), pr.OBS_MAX)
	for i in 0 ..< lim {
		adm, _ := pr.observe(&o, pr.Obs{
			mask    = row_masks[i],
			parity  = parities[i] & 1,
			domain  = u8(i & 63),
			epoch   = u32(i),
		})
		ops += 16
		if adm == .CONTRADICTION {
			contradictions += 1
		}
	}
	rank = pop64(o.pivots)
	return contradictions, rank, ops
}

// ── 3. ECHOMANTIA adapter: live Berlekamp-Massey mod 257 recurrence check ────
adapt_echomantia_order :: proc "contextless" (
	series: []u16,
) -> (order: int, is_low_order: bool, ops: i64) {
	if len(series) < 6 {
		return 0, false, 1
	}
	n := min(len(series), ec.MAX_SERIES)
	poly: [ec.MAX_SERIES + 1]u16
	order = ec.berlekamp_massey_257(series[:n], &poly)
	ops = i64(n * n)
	return order, (order > 0 && 2 * order + 1 <= n && order <= 4), ops
}

// ── 4. NOESIS adapter: live GF(2) RREF rowspan & kernel witness check ────────
adapt_noesis_rep_check :: proc "contextless" (
	basis_rows:  []u64,
	target_mask: u64,
	n_cols:      int,
) -> (in_span: bool, ker_witness: u64, rank: int, ops: i64) {
	B: [16]u64
	piv: [16]int
	m := min(len(basis_rows), 16)
	rank = no.noe_gf2_rref(basis_rows[:m], n_cols, B[:], piv[:])
	ok, _ := no.noe_gf2_in_rowspan(B[:], piv[:], rank, target_mask)
	in_span = ok
	if !ok {
		_, kw := no.noe_gf2_find_ker_witness(B[:], piv[:], rank, n_cols, target_mask)
		ker_witness = kw
	}
	ops = i64(m * n_cols + rank)
	return in_span, ker_witness, rank, ops
}

// ── 5. FERRYMAN adapter: live exact LAPJV optimal row-correspondence solver ──
// Given two 8-row binary patterns (baseline vs observed row signatures), solves exact
// min-Hamming-distance assignment AND flags OK_EXACT vs OK_EXACT_MULTIPLE_OPTIMA!
adapt_ferryman_match_rows :: proc(
	base_rows: [8]u8,
	obs_rows:  [8]u8,
	obs_seen:  [8]u8, // bitmask of actually observed columns per row (causal!)
	perm_out:  ^[8]u8,
) -> (unique: bool, total_cost: i32, ops: i64) {
	cost: [64]i32
	for r_new in 0 ..< 8 {
		seen := obs_seen[r_new]
		for r_old in 0 ..< 8 {
			diff := (obs_rows[r_new] ~ base_rows[r_old]) & seen
			// Count mismatches on observed bits only!
			d: i32 = 0
			for b in uint(0) ..< 8 {
				if ((diff >> b) & 1) != 0 { d += 1 }
			}
			cost[r_new * 8 + r_old] = d
		}
	}
	c := fm.chain_begin()
	s: fm.State
	if !fm.state_init(&s, 8) {
		return false, 999, 64
	}
	rcpt := fm.op_lapjv(&c, &s, cost[:])
	for i in 0 ..< 8 {
		perm_out[i] = u8(s.row_assign[i])
	}
	total_cost = i32(s.objective)
	unique = (rcpt.status == .OK_EXACT)
	ops = 64 + i64(rcpt.evals_u32)
	return unique, total_cost, ops
}

// ── 6. SYZYGY adapter: live exact bijection audit & inverse permutation ──────
adapt_syzygy_verify_perm :: proc "contextless" (
	perm:    [8]u8,
	inv_out: ^[8]u8,
) -> (admitted: bool, cert: u64, ops: i64) {
	p := perm
	v, _, _, dg := syz.syz_audit_and_invert_perm(p[:], inv_out[:])
	return (v == .Admitted_Invertible), dg, 24
}

// ── 7. GLASSWING adapter: live 32-byte Two-Speed Q8 CUSUM drift detector ─────
adapt_glasswing_cusum_step :: #force_inline proc "contextless" (
	tsc:       ^gw.GW_Two_Speed_Cusum,
	err_bits:  int,
	warmup:    int,
	tick_lock: int,
) -> (alarm: bool, lane: u8, ops: i64) {
	a, ln := gw.gw_tsc_step(tsc, err_bits, warmup, tick_lock)
	return a, ln, 8
}

// ── 8. CREDIT adapter: live zero-div bitplane surprise + ternary metaplastic ─
adapt_credit_surprise :: #force_inline proc "contextless" (
	pred_tbl: u64,
	obs_tbl:  u64,
	obs_mask: u64,
) -> (cnt: int, e_pos: u64, e_neg: u64, ops: i64) {
	c, ep, en := crd.crd_bitplane_surprise(pred_tbl, obs_tbl, obs_mask)
	return c, ep, en, 4
}

adapt_credit_ternary_step :: #force_inline proc "contextless" (
	w: i8, m: i8, delta: i32, stiff: u8, clk: u32,
) -> (nw: i8, nm: i8) {
	return crd.crd_update_ternary_v2(w, m, delta, stiff, 4, 2, 7, clk)
}

// ── 9. PALINDROMIA adapter: live reversible 16x16 Feistel snapshot/rollback ──
adapt_palindromia_roundtrip :: proc "contextless" (
	tbl: u64,
) -> (exact_ok: bool, ops: i64) {
	cell: pal.Palindromia_Cell_128
	planes := pal.Planes{tbl, ~tbl, tbl ~ 0x5555_AAAA_5555_AAAA, tbl ~ 0xAAAA_5555_AAAA_5555}
	pal.cell_init(&cell, planes, pal.VAULT_4X4, .FEISTEL2X2)
	_ = pal.cell_evolve(&cell, 4)
	r := pal.cell_reverse(&cell, 4)
	exact_ok = (r.status == .OK_REVERSED && cell.planes[0] == tbl)
	return exact_ok, 16
}

// ── 10. YGGDRASIL adapter: live 2-adic ultrametric fiber grouping ────────────
// Groups contradicting 6-bit addresses by their exact 2-adic shared low-bit depth!
adapt_yggdrasil_fiber_ball :: proc(
	addr_a: u64,
	addr_b: u64,
) -> (depth: int, join_prefix: u64, join_k: int, ops: i64) {
	d := ygg.depth_bin(addr_a, addr_b, 6)
	ba := ygg.ball_make(addr_a, 6)
	bb := ygg.ball_make(addr_b, 6)
	bj := ygg.ball_join(ba, bb)
	return d, bj.prefix, bj.k, 6
}

// ── 11. AETHER-MNEMOSYNE adapter: live FOEM_Factor_32 historical context slot ─
Aether_Ctx_Bank :: struct {
	factors: [LACEY_MAX_CTX]am.FOEM_Factor_32,
	n_ctx:   u8,
	active:  u8,
}

adapt_aether_save :: proc "contextless" (bank: ^Aether_Ctx_Bank, tbl: u64, epoch: u32) -> i64 {
	// Store tbl if sufficiently novel (Hamming distance >= 12 from existing stored contexts).
	for i in 0 ..< int(bank.n_ctx) {
		if pop64(bank.factors[i].val_bits ~ tbl) < 12 {
			bank.factors[i].val_bits = tbl
			if bank.factors[i].hit_count < 65535 { bank.factors[i].hit_count += 1 }
			return 4
		}
	}
	if int(bank.n_ctx) < LACEY_MAX_CTX {
		idx := int(bank.n_ctx)
		bank.factors[idx] = am.FOEM_Factor_32{
			key_bits    = u64(idx + 1),
			val_bits    = tbl,
			coeff_q4    = 16,
			birth_epoch = epoch,
			hit_count   = 1,
		}
		bank.n_ctx += 1
		return 8
	}
	// Replace least-used slot
	vic := 0
	for i in 1 ..< LACEY_MAX_CTX {
		if bank.factors[i].hit_count < bank.factors[vic].hit_count { vic = i }
	}
	bank.factors[vic].val_bits = tbl
	bank.factors[vic].birth_epoch = epoch
	bank.factors[vic].hit_count = 1
	return 10
}

adapt_aether_recall :: proc "contextless" (
	bank:     ^Aether_Ctx_Bank,
	obs_tbl:  u64,
	obs_mask: u64,
) -> (found: bool, recalled_tbl: u64, idx: int, mismatch_bits: int, ops: i64) {
	seen_cnt := pop64(obs_mask)
	if seen_cnt < 4 {
		return false, 0, -1, 64, 2
	}
	best_i := -1
	best_mm := 65
	for i in 0 ..< int(bank.n_ctx) {
		mm := pop64((bank.factors[i].val_bits ~ obs_tbl) & obs_mask)
		if mm < best_mm {
			best_mm = mm
			best_i = i
		}
	}
	ops = i64(int(bank.n_ctx) * 3)
	if best_i >= 0 && best_mm == 0 {
		return true, bank.factors[best_i].val_bits, best_i, best_mm, ops
	}
	return false, 0, -1, best_mm, ops
}

// ── 12. Donor self-test verifying all 10 live native donors execute cleanly ──
Donor_Smoke_Report :: struct {
	prismatic_ok:   bool,
	echomantia_ok:  bool,
	noesis_ok:      bool,
	ferryman_ok:    bool,
	syzygy_ok:      bool,
	glasswing_ok:   bool,
	credit_ok:      bool,
	palindromia_ok: bool,
	yggdrasil_ok:   bool,
	aether_ok:      bool,
	all_10_ok:      bool,
}

verify_all_10_donors_live :: proc() -> Donor_Smoke_Report {
	r: Donor_Smoke_Report

	// 1. PRISMATIC: contradictory parity equations x0=0, x1=1, x0^x1=0 -> 1 contradiction!
	pm := [3]u64{0b01, 0b10, 0b11}
	pp := [3]u8{0, 1, 0}
	cnt, rk, _ := adapt_prismatic_certify_linear(pm[:], pp[:], 4)
	r.prismatic_ok = (cnt == 1 && rk == 2)

	// 2. ECHOMANTIA: Fibonacci-mod-257 series (order 2!)
	fib := [12]u16{1, 1, 2, 3, 5, 8, 13, 21, 34, 55, 89, 144}
	ord, low, _ := adapt_echomantia_order(fib[:])
	r.echomantia_ok = (ord == 2 && low)

	// 3. NOESIS: span{0b0011, 0b0101} contains 0b0110, excludes 0b1000!
	br := [2]u64{0b0011, 0b0101}
	in1, _, _, _ := adapt_noesis_rep_check(br[:], 0b0110, 4)
	in2, kw, _, _ := adapt_noesis_rep_check(br[:], 0b1000, 4)
	r.noesis_ok = (in1 && !in2 && kw != 0)

	// 4. FERRYMAN: exact row permutation recovery
	base_r := [8]u8{0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80}
	obs_r  := [8]u8{0x80, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40}
	seen_r := [8]u8{0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF}
	p_out: [8]u8
	uniq, cost, _ := adapt_ferryman_match_rows(base_r, obs_r, seen_r, &p_out)
	r.ferryman_ok = (uniq && cost == 0 && p_out[0] == 7 && p_out[1] == 0)

	// 5. SYZYGY: verify bijection & inverse, reject duplicate collision!
	inv: [8]u8
	ad1, _, _ := adapt_syzygy_verify_perm(p_out, &inv)
	bad_p := [8]u8{0, 0, 1, 2, 3, 4, 5, 6}
	ad2, _, _ := adapt_syzygy_verify_perm(bad_p, &inv)
	r.syzygy_ok = (ad1 && !ad2 && inv[7] == 0)

	// 6. GLASSWING: Two-Speed CUSUM fires on abrupt high error!
	tsc: gw.GW_Two_Speed_Cusum
	gw.gw_tsc_init(&tsc, 0)
	fired := false
	for ti in 0 ..< 20 {
		al, _, _ := adapt_glasswing_cusum_step(&tsc, 10, 4, ti)
		if al { fired = true }
	}
	r.glasswing_ok = fired

	// 7. CREDIT: bitplane surprise + ternary step
	sc, ep, en, _ := adapt_credit_surprise(0b1010, 0b1100, 0b1111)
	nw, _ := adapt_credit_ternary_step(0, 0, 6, 0, 1)
	r.credit_ok = (sc == 2 && ep == 0b0100 && en == 0b0010 && nw > 0)

	// 8. PALINDROMIA: exact forward/backward Feistel roundtrip!
	pok, _ := adapt_palindromia_roundtrip(0xDEAD_BEEF_CAFE_BABE)
	r.palindromia_ok = pok

	// 9. YGGDRASIL: 2-adic depth of 0b010100 and 0b011100 is 3 low bits!
	dp, _, _, _ := adapt_yggdrasil_fiber_ball(0b010100, 0b011100)
	r.yggdrasil_ok = (dp == 3)

	// 10. AETHER-MNEMOSYNE: save & exact recall of FOEM factor!
	ab: Aether_Ctx_Bank
	_ = adapt_aether_save(&ab, 0x0F0F_3333_5555_AAAA, 1)
	_ = adapt_aether_save(&ab, 0xF0F0_CCCC_AAAA_5555, 2)
	ok_rc, rtbl, _, _, _ := adapt_aether_recall(&ab, 0x0F0F_3333_5555_AAAA, 0x0000_0000_0000_FFFF)
	r.aether_ok = (ok_rc && rtbl == 0x0F0F_3333_5555_AAAA)

	r.all_10_ok = r.prismatic_ok && r.echomantia_ok && r.noesis_ok && r.ferryman_ok &&
	              r.syzygy_ok && r.glasswing_ok && r.credit_ok && r.palindromia_ok &&
	              r.yggdrasil_ok && r.aether_ok
	return r
}
