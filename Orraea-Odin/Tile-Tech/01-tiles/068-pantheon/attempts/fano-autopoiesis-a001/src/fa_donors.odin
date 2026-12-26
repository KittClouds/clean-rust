package fano_autopoiesis

// Live Read-Only Donor Integration Layer (ZERO edits to any frozen donor!).
// Invokes REAL compiled procedures from:
//   1. glasswing-tempest-a002/src  (GW_BoolTensor12 pairwise spectral support detector)
//   2. dendrite_axon/src           (Axon_Window_16 wrap-safe window + Axon_Lineage_16 dedup/abstain)
//   3. axon_tile/src               (Axon_Event_64 CRC32 seal & verify)
//   4. tubulina-v2/src + tubulina/src (Log reversible XOR-syndrome error-correcting lattice!)

import gw  "../../../../glasswing-tempest-a002/src"
import da  "../../../../dendrite_axon/src"
import axt "../../../../axon_tile/src"
import tb  "../../../../tubulina/src"
import tb2 "../../../../tubulina-v2/src"

Donor_Call_Counters :: struct {
	gw_calls:   u64,
	da_calls:   u64,
	axt_calls:  u64,
	tb2_calls:  u64,
	tb2_repaired: u64,
	axt_rejected: u64,
	da_abstained: u64,
}

// 1. Live Glasswing GW_BoolTensor12 spectral support detector on a 4-bit target truth table.
// Returns inferred 4-bit active-variable mask without peeking at the target enum!
gw_detect_support :: proc(target_tt: u16, counters: ^Donor_Call_Counters) -> (mask: u8) {
	bt: gw.GW_BoolTensor12
	for x in u8(0)..<16 {
		y := 1 if (((target_tt >> x) & 1) == 1) else -1
		gw.gw_bt12_add(&bt, u32(x), y)
		counters.gw_calls += 1
	}
	// Check both linear M1 and pairwise C2 off-diagonal energy for each input bit 0..3!
	for b in 0..<4 {
		m1 := bt.m1[b]
		if m1 < 0 { m1 = -m1 }
		has_sig := (m1 > 0)
		if !has_sig {
			for j in 0..<4 {
				if j == b { continue }
				c2 := gw.gw_bt12_get_c2_off(&bt, b, j)
				if c2 != 0 {
					has_sig = true
					break
				}
			}
		}
		if has_sig {
			mask |= u8(1) << u8(b)
		}
	}
	if mask == 0 {
		mask = 0x0F
	}
	return mask
}

// 2. Live Axon_Event_64 CRC32 wire frame send/verify + Dendrite/Axon lineage & RFC-1982 window check.
axon_send_and_verify :: proc(
	src_node: u8,
	dst_node: u8,
	seq: u32,
	epoch: u32,
	payload_prog: ^Op_Program_16,
	root_id: u32,
	win: ^da.Axon_Window_16,
	prev_lin: da.Axon_Lineage_16,
	corrupt_wire: bool,
	cross_epoch_spoof: bool,
	counters: ^Donor_Call_Counters,
) -> (ok: bool, out_lin: da.Axon_Lineage_16, reason_rejected: bool) {
	// Pack 16 B Op_Program_16 straight into Axon_Event_64.payload ([2]i64)!
	raw_p := ([^]u8)(payload_prog)[:16]
	ev := axt.Axon_Event_64{
		seq       = seq,
		epoch     = epoch,
		root_mask = u64(1) << uint(root_id & 63),
		src_id    = u16(src_node),
		dst_id    = u16(dst_node),
		vc        = 0,
		op        = .Data,
		belnap    = axt.AXT_BELNAP_TRUE,
		lin_epoch = epoch,
	}
	dst_p := ([^]u8)(&ev.payload[0])[:16]
	for i in 0..<16 {
		dst_p[i] = raw_p[i]
	}
	axt.axt_seal_event(&ev)
	counters.axt_calls += 1

	// Optional injected wire bit-flip fault!
	if corrupt_wire {
		ev.payload[0] ~= 0x0000_0000_0000_0040
	}
	if !axt.axt_verify_event(&ev) {
		counters.axt_rejected += 1
		return false, prev_lin, true
	}

	// RFC 1982 wrap-safe sliding window check (dendrite_axon)
	wr := da.da_win_put(win, seq)
	counters.da_calls += 1
	if wr != .Accept {
		counters.axt_rejected += 1
		return false, prev_lin, true
	}

	// Lineage merge & cross-epoch ambiguous-abstain gate (dendrite_axon)
	in_lin := da.da_lin_from_root(root_id)
	if cross_epoch_spoof {
		in_lin.epoch = prev_lin.epoch + 1
	}
	merged := da.da_lin_merge(prev_lin, in_lin)
	counters.da_calls += 1
	if (merged.flags & da.DA_LF_AMBIGUOUS) != 0 {
		counters.da_abstained += 1
		return false, merged, true
	}
	return true, merged, false
}

// 3. Live Tubulina-v2 Reversible XOR-Syndrome Error-Correcting Lattice!
// Stores an Op_Program_16 inside a real 13-protofilament microtubule lattice (`tb.Lattice`),
// advances it with reversible `RULE_BEST` (0x9666) while recording only 2 B/tick notes (`tb2.Log`),
// optionally injects a random dimer bit-flip fault, and runs `tb2.log_repair` BACKWARD in time
// with ZERO undamaged copy to recover the exact operator!
tubulina_protect_and_recover :: proc(
	prog_in: Op_Program_16,
	inject_flip: bool,
	seed: u64,
	counters: ^Donor_Call_Counters,
) -> (recovered: Op_Program_16, exact: bool, repaired: bool) {
	prog := prog_in
	l: tb.Lattice
	raw := ([^]u8)(&prog)[:16]
	// Embed 16 bytes into protofilaments 0 and 1 (two u64 words)
	w0: u64 = 0
	w1: u64 = 0
	for i in 0..<8 {
		w0 |= u64(raw[i]) << uint(i * 8)
		w1 |= u64(raw[8 + i]) << uint(i * 8)
	}
	l[0] = w0
	l[1] = w1

	g := tb2.log_init(&l)
	for _ in 0..<4 {
		_ = tb2.log_step(&g, &l)
	}
	counters.tb2_calls += 1

	// Optional mid-flight memory bit-flip!
	if inject_flip {
		rng := fa_rng_init(seed)
		p := fa_rng_range(&rng, tb.N_PROTO)
		z := fa_rng_range(&rng, 64)
		l[p] ~= u64(1) << uint(z)
		rep := tb2.log_repair(&g, &l)
		counters.tb2_calls += 1
		if rep.ok && rep.count > 0 {
			repaired = true
			counters.tb2_repaired += 1
		}
	}

	// Run exact reversible rule backward to tick 0 to read out stored Op_Program_16!
	tb2.best_rule_run(&l, -4)
	counters.tb2_calls += 1

	out_raw := ([^]u8)(&recovered)[:16]
	for i in 0..<8 {
		out_raw[i] = u8((l[0] >> uint(i * 8)) & 0xFF)
		out_raw[8 + i] = u8((l[1] >> uint(i * 8)) & 0xFF)
	}
	exact = (prog_digest(&recovered) == prog_digest(&prog))
	return recovered, exact, repaired
}
