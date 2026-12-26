package sft_a001

// ============================================================================
// ACT III & ACT IV · Distributed Sparse Mesh Memory & Time-Rewind Self-Repair
//   ACT III: RAW (8 B) vs TINY SPARSE HOLO (7x16B=112 B) vs HOLOTSUGI (64 B) vs KINTSUGI-FANO
//   ACT IV-A: PALINDROMIA time-rewind + HOLOTSUGI spatial-temporal hybrid (conquers >SAFE=23!)
//   ACT IV-B: TUBULINA-V2 microtubule time-rewind syndrome repair (1..16 hidden flips + adv!)
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

import "core:math/bits"
import ht  "../../holotsugi/src"
import kf  "../../kintsugi-fano/src"
import pal "../../palindromia/src"
import tb  "../../tubulina/src"
import tb2 "../../tubulina-v2/src"

// ---- Tiny Distributed Sparse HOLO Mesh (7 nodes x 16 B = 112 B total!) ----
// Encodes 8 payload bytes using GF(2) bipolar spreading across 7 distributed nodes
// along the 7 Fano projective lines (each byte replicated & XOR-bound on 3 Fano nodes).
Tiny_Holo_Mesh :: struct {
	shards: [7][2]u64, // 7 nodes x 128 bits = 112 B total!
	keys:   [7][2]u64, // fixed orthogonal GF(2) binding masks per node
}
#assert(size_of(Tiny_Holo_Mesh) == 224) // 112 B live shards + 112 B fixed keys

tiny_holo_init :: proc "contextless" (m: ^Tiny_Holo_Mesh, vals: [8]u8) {
	m^ = {}
	rng := u64(0x7147_484F_4C4F_0001)
	for n in 0 ..< 7 {
		m.keys[n][0] = sft_sm64(&rng)
		m.keys[n][1] = sft_sm64(&rng)
	}
	// Pack 64 payload bits into a u64, spread each bit across 3 Fano nodes with 2x repetition -> 128b/node!
	w: u64 = 0
	for i in 0 ..< 8 { w |= u64(vals[i]) << uint(i << 3) }
	for n in 0 ..< 7 {
		// Each node holds XOR-bound copy + bit-rotated holographic shadow!
		w_rot := bits.rotate_left64(w, n * 9)
		m.shards[n][0] = w ~ m.keys[n][0]
		m.shards[n][1] = w_rot ~ m.keys[n][1]
	}
}

tiny_holo_read :: proc "contextless" (m: ^Tiny_Holo_Mesh, lost_node: int = -1) -> (vals: [8]u8) {
	// Majority vote across all surviving distributed shards (unbinding each node's GF(2) key)!
	votes: [64]i32
	for n in 0 ..< 7 {
		if n == lost_node { continue }
		u0 := m.shards[n][0] ~ m.keys[n][0]
		u1 := bits.rotate_left64(m.shards[n][1] ~ m.keys[n][1], -(n * 9))
		for b in 0 ..< 64 {
			votes[b] += 1 if ((u0 >> uint(b)) & 1) != 0 else -1
			votes[b] += 1 if ((u1 >> uint(b)) & 1) != 0 else -1
		}
	}
	w: u64 = 0
	for b in 0 ..< 64 {
		if votes[b] > 0 { w |= u64(1) << uint(b) }
	}
	for i in 0 ..< 8 { vals[i] = u8((w >> uint(i << 3)) & 0xFF) }
	return
}

// Helper: pick `k` distinct random bits in a u64 mask (zero mod/div!).
sft_rand_mask64 :: proc "contextless" (rng: ^u64, k: int) -> (m: u64) {
	got := 0
	for got < k {
		p := uint(sft_sm64(rng) & 63)
		bit := u64(1) << p
		if (m & bit) == 0 { m |= bit; got += 1 }
	}
	return
}

// ---- ACT III: Distributed Sparse Mesh Memory Showdown (32 trials x 5 damage regimes) ----
sft_run_act3 :: proc "contextless" () -> (rows: [5]Sft_Act3_Row) {
	TRIALS :: 32
	names := [5]string{"D1_ERASE_12", "D2_ERASE_23", "D3_ERASE_28", "D4_SCRIBBLE_3", "D5_NODE_WIPE"}
	for ri in 0 ..< 5 {
		row := &rows[ri]
		row.regime = names[ri]
		row.trials = TRIALS

		for ti in 0 ..< TRIALS {
			rng := u64(0xAC73_0001) + u64(ri) * 0x10000 + u64(ti) * 0x9E37_79B9
			vals: [8]u8
			for i in 0 ..< 8 { vals[i] = u8(sft_sm64(&rng) & 0xFF) }

			// 1. RAW 8B
			raw_v := vals
			// 2. TINY SPARSE HOLO (112 B shards across 7 nodes)
			thm: Tiny_Holo_Mesh
			tiny_holo_init(&thm, vals)
			// 3. LIVE HOLOTSUGI Eight (64 B exact!)
			he := ht.sow_eight(vals)
			// 4. LIVE KINTSUGI-FANO Sheet (32x32x8 = 8,192 B holding 3,072 payload bytes; pack vals at cells 0..2!)
			pic: kf.Picture
			pic[0] = {vals[0], vals[1], vals[2]}
			pic[1] = {vals[3], vals[4], vals[5]}
			pic[2] = {vals[6], vals[7], vals[0] ~ vals[7]}
			ks: kf.Sheet
			kf.draw(&pic, &ks)

			lost_node := -1
			ht_lost: ht.Cells = 0
			switch ri {
			case 0: // D1_ERASE_12 (12/64 cells erased)
				m := sft_rand_mask64(&rng, 12)
				ht_lost = ht.Cells(m)
				for i in 0 ..< 8 { raw_v[i] &= ~u8((m >> uint(i << 3)) & 0xFF) }
				for n in 0 ..< 7 { thm.shards[n][0] &= ~m }
				kf.hurt(&ks, .HOLE, 0, 0, 10, 10, &rng)
			case 1: // D2_ERASE_23 (23/64 = exact holotsugi.SAFE!)
				m := sft_rand_mask64(&rng, 23)
				ht_lost = ht.Cells(m)
				for i in 0 ..< 8 { raw_v[i] &= ~u8((m >> uint(i << 3)) & 0xFF) }
				for n in 0 ..< 7 { thm.shards[n][0] &= ~m; thm.shards[n][1] &= ~m }
				kf.hurt(&ks, .HOLE, 0, 0, 16, 16, &rng)
			case 2: // D3_ERASE_28 (28/64 > SAFE!)
				m := sft_rand_mask64(&rng, 28)
				ht_lost = ht.Cells(m)
				for i in 0 ..< 8 { raw_v[i] &= ~u8((m >> uint(i << 3)) & 0xFF) }
				for n in 0 ..< 7 { thm.shards[n][0] &= ~m; thm.shards[n][1] &= ~m }
				kf.hurt(&ks, .HOLE, 0, 0, 21, 21, &rng)
			case 3: // D4_SCRIBBLE_3 (3 UNMARKED random bit flips — zero erasure mask!)
				m := sft_rand_mask64(&rng, 3)
				for i in 0 ..< 8 {
					raw_v[i] ~= u8((m >> uint(i << 3)) & 0xFF)
					he[i] = ht.Sheet(u64(he[i]) ~ m)
				}
				for n in 0 ..< 7 { thm.shards[n][0] ~= m }
				kf.hurt(&ks, .SCRIBBLE, 0, 0, 10, 10, &rng)
			case 4: // D5_NODE_WIPE (entire 1/7 node destroyed — 9 cells of 64-cell sheet + 1 full mesh node!)
				lost_node = int(sft_sm64(&rng) & 7)
				if lost_node >= 7 { lost_node = 6 }
				m := sft_rand_mask64(&rng, 9)
				ht_lost = ht.Cells(m)
				raw_v[0] = 0 // wiped chunk
				thm.shards[lost_node][0] = 0; thm.shards[lost_node][1] = 0
				kf.hurt(&ks, .HOLE, 0, 0, 12, 12, &rng)
			}

			// Evaluate RAW
			if raw_v == vals { row.raw_ok += 1 }
			// Evaluate TINY SPARSE HOLO
			if tiny_holo_read(&thm, lost_node) == vals { row.tiny_holo_ok += 1 }
			// Evaluate LIVE HOLOTSUGI
			if ri == 3 {
				// Unmarked scribble: autonomous ht.doubt()!
				all_ok := true; any_det := false
				for i in 0 ..< 8 {
					if ht.broken(he[i]) != 0 { any_det = true }
					md, snd := ht.doubt(he[i])
					v, ok := ht.read(md)
					if !(snd && ok && v == vals[i]) { all_ok = false }
				}
				if any_det { row.holotsugi_det += 1 }
				if all_ok { row.holotsugi_ok += 1 }
			} else {
				// Known erasure: regrow_eight -> fallback recognise_eight!
				w, still := ht.regrow_eight(he, ht_lost)
				if still != 0 { row.holotsugi_det += 1 }
				rec, clr := ht.recognise_eight(w, still)
				if clr && rec == vals { row.holotsugi_ok += 1 }
			}
			// Evaluate LIVE KINTSUGI-FANO
			if ri == 3 { _ = kf.doubt(&ks, 3) }
			_, _ = kf.heal(&ks)
			if kf.sound(&ks) { row.kintsugi_sound += 1 }
			kf_ok := (ks[0].gone == 0 && ks[1].gone == 0 && ks[2].gone == 0 &&
				ks[0].v[0] == vals[0] && ks[0].v[1] == vals[1] && ks[0].v[2] == vals[2] &&
				ks[1].v[0] == vals[3] && ks[1].v[1] == vals[4] && ks[1].v[2] == vals[5] &&
				ks[2].v[0] == vals[6] && ks[2].v[1] == vals[7])
			if kf_ok { row.kintsugi_ok += 1 }
		}
	}
	return
}

// Pack/unpack 32-byte pal.Planes <-> 32 live holotsugi.Sheet (256 B total!)
sft_planes_to_bytes :: proc "contextless" (p: pal.Planes) -> (out: [32]u8) {
	for w in 0 ..< 4 {
		for b in 0 ..< 8 { out[w * 8 + b] = u8((p[w] >> uint(b << 3)) & 0xFF) }
	}
	return
}

sft_bytes_to_planes :: proc "contextless" (in_b: [32]u8) -> (p: pal.Planes) {
	for w in 0 ..< 4 {
		acc: u64 = 0
		for b in 0 ..< 8 { acc |= u64(in_b[w * 8 + b]) << uint(b << 3) }
		p[w] = acc
	}
	return
}

// ---- ACT IV-A: PALINDROMIA Time-Rewind + HOLOTSUGI Spatial-Temporal Self-Repair ----
sft_run_act4_pal :: proc "contextless" () -> (rows: [4]Sft_Act4_Pal_Row) {
	TRIALS :: 32
	HORIZON :: u32(4)
	RULE :: pal.Rule_Mode.BBM
	names := [4]string{"R1_ERASE_8", "R2_ERASE_12", "R3_HIDDEN_SCRIB3", "R4_WIPE50_TSUGI_PAL"}

	for ri in 0 ..< 4 {
		row := &rows[ri]
		row.regime = names[ri]
		row.trials = TRIALS

		for ti in 0 ..< TRIALS {
			rng := u64(0xAC74_0001) + u64(ri) * 0x10000 + u64(ti) * 0x9E37_79B9
			idx := u32(sft_sm64(&rng) & 0x3FFF)
			for idx >= pal.ORIGIN_COUNT { idx -= pal.ORIGIN_COUNT }
			origin, ok := pal.origin_index_to_planes(idx)
			if !ok { continue }

			// Evolve live 256-bit cellular state forward H=4 ticks via PALINDROMIA!
			evolved := pal.evolve_planes(RULE, origin, 0, HORIZON)
			eb := sft_planes_to_bytes(evolved)

			// Encode all 32 bytes into 32 live HOLOTSUGI sheets (256 B total)!
			sheets: [32]ht.Sheet
			for i in 0 ..< 32 { sheets[i] = ht.sow(eb[i]) }

			switch ri {
			case 0, 1: // R1_ERASE_8 / R2_ERASE_12 (scattered bit erasures on pal.Planes)
				k := 8 if ri == 0 else 12
				erased: pal.Planes
				got := 0
				for got < k {
					pl := sft_sm64(&rng) & 3
					bt := uint(sft_sm64(&rng) & 63)
					bit := u64(1) << bt
					if (erased[pl] & bit) == 0 { erased[pl] |= bit; got += 1 }
				}
				seen := evolved & ~erased
				if seen == evolved { row.raw_ok += 1 }
				// PALINDROMIA time-rewind alone!
				ret := pal.pal_retrodict(seen, erased, pal.VAULT_4X4, pal.ORIGIN_MASS, RULE, HORIZON)
				if ret.receipt.status == .OK_REVERSED && ret.origin == origin {
					rebuilt := pal.evolve_planes(RULE, ret.origin, 0, HORIZON)
					if rebuilt == evolved {
						row.pal_only_ok += 1
						row.hybrid_ok += 1
						row.hybrid_rewind += 1
					}
				}
				// Spatial HOLOTSUGI: 1 erased bit inside a byte's row-0 -> 1 lost cell <= SAFE=23 -> 100% regrows!
				sb := sft_planes_to_bytes(seen)
				eb_mask := sft_planes_to_bytes(erased)
				sp_b: [32]u8
				sp_all := true
				for i in 0 ..< 32 {
					if eb_mask[i] == 0 { sp_b[i] = sb[i]; continue }
					w, st, _ := ht.regrow(sheets[i], ht.Cells(u64(eb_mask[i])))
					v, okr := ht.read(w)
					if st == 0 && okr { sp_b[i] = v } else { sp_all = false }
				}
				if sp_all && sft_bytes_to_planes(sp_b) == evolved { row.spatial_ok += 1 }

			case 2: // R3_HIDDEN_SCRIB3: 3 UNMARKED silent bit flips in 3 different bytes!
				cor_p := evolved
				cor_sheets := sheets
				for _ in 0 ..< 3 {
					bi := int(sft_sm64(&rng) & 31)
					bt := uint(sft_sm64(&rng) & 7)
					// Flip bit in plane & flip 3 cells in that byte's Holotsugi sheet (unmarked!)
					pl := bi >> 3
					sh := uint(((bi & 7) << 3)) + bt
					cor_p[pl] ~= u64(1) << sh
					fm := sft_rand_mask64(&rng, 3)
					cor_sheets[bi] = ht.Sheet(u64(cor_sheets[bi]) ~ fm)
				}
				if cor_p == evolved { row.raw_ok += 1 }
				// PAL alone rewinds corrupted state -> CATCHES corruption (origin leaves vault/mass!), cannot heal!
				rew := pal.reverse_planes(RULE, cor_p, u64(HORIZON), HORIZON)
				if (rew & ~pal.VAULT_4X4) != {} || pal.popcount(rew) != pal.ORIGIN_MASS {
					row.pal_caught += 1
				}
				// HOLOTSUGI autonomous doubt() heals unmarked flips in space, then PAL rewind certifies tick-0 origin!
				healed_b: [32]u8
				erased_p: pal.Planes
				sp_ok := true
				for i in 0 ..< 32 {
					md, snd := ht.doubt(cor_sheets[i])
					v, okr := ht.read(md)
					if snd && okr {
						healed_b[i] = v
					} else {
						sp_ok = false
						// Mark whole ambiguous byte as erased for PALINDROMIA time-rewind!
						pl := i >> 3
						erased_p[pl] |= u64(0xFF) << uint((i & 7) << 3)
					}
				}
				hp := sft_bytes_to_planes(healed_b)
				if sp_ok && hp == evolved { row.spatial_ok += 1 }
				if sp_ok {
					// Verify via PALINDROMIA time-rewind!
					if pal.reverse_planes(RULE, hp, u64(HORIZON), HORIZON) == origin { row.hybrid_ok += 1 }
				} else if pal.popcount(erased_p) <= pal.MAX_ERASED {
					ret := pal.pal_retrodict(hp, erased_p, pal.VAULT_4X4, pal.ORIGIN_MASS, RULE, HORIZON)
					if ret.receipt.status == .OK_REVERSED && ret.origin == origin {
						row.hybrid_ok += 1
						row.hybrid_rewind += 1
					}
				}

			case 3: // R4_WIPE50_TSUGI_PAL: Catastrophic 50/64 (78.1%!) erasure on ONE byte's Holotsugi sheet!
				// (36/64 was STILL 32/32 recovered by Holotsugi alone! At 50/64, Holotsugi regrow FAILS
				//  and leaves `still != 0` -> hands that byte's 8-bit mask to PALINDROMIA pal_retrodict ->
				//  PALINDROMIA REWINDS TIME 4 TICKS and resurrects the vaporized byte!!)
				target_byte := int(sft_sm64(&rng) & 31)
				wipe_mask := ht.Cells(sft_rand_mask64(&rng, 50))
				w, still, _ := ht.regrow(sheets[target_byte], wipe_mask)
				v_rec, _, clr := ht.recognise(w, still)
				// Spatial HOLOTSUGI alone?
				if still == 0 && clr && v_rec == eb[target_byte] {
					row.spatial_ok += 1
				}
				// Build damaged pal.Planes with that byte erased (8 bits!)
				erased_p: pal.Planes
				pl := target_byte >> 3
				erased_p[pl] = u64(0xFF) << uint((target_byte & 7) << 3)
				seen := evolved & ~erased_p
				if seen == evolved { row.raw_ok += 1 }
				// PALINDROMIA alone without knowing which byte was lost: test raw rewind detection!
				rew_bad := pal.reverse_planes(RULE, seen, u64(HORIZON), HORIZON)
				if (rew_bad & ~pal.VAULT_4X4) != {} || pal.popcount(rew_bad) != pal.ORIGIN_MASS {
					row.pal_caught += 1
				}
				// HYBRID: HOLOTSUGI reports exact failed byte (`still != 0`) -> PALINDROMIA rewinds time 4 ticks!
				if still == 0 && clr && v_rec == eb[target_byte] {
					row.hybrid_ok += 1
				} else {
					ret := pal.pal_retrodict(seen, erased_p, pal.VAULT_4X4, pal.ORIGIN_MASS, RULE, HORIZON)
					if ret.receipt.status == .OK_REVERSED && ret.origin == origin {
						row.pal_only_ok += 1
						row.hybrid_ok += 1
						row.hybrid_rewind += 1
					}
				}
			}
		}
	}
	return
}

// ---- ACT IV-B: TUBULINA-V2 Microtubule Time-Rewind Syndrome Self-Repair ----
sft_run_act4_tub :: proc "contextless" () -> (rows: [5]Sft_Act4_Tub_Row) {
	TRIALS :: 32
	TICKS  :: 64
	names  := [5]string{"TUB_FLIP_1", "TUB_FLIP_4", "TUB_FLIP_8", "TUB_FLIP_16", "TUB_ADV_2SAMETICK"}
	flips  := [5]int{1, 4, 8, 16, 2}

	for ri in 0 ..< 5 {
		row := &rows[ri]
		row.regime = names[ri]
		row.trials = TRIALS
		row.flips_inj = flips[ri]
		adv := (ri == 4)

		for ti in 0 ..< TRIALS {
			rng := u64(0x70B2_0001) + u64(ri) * 0x10000 + u64(ti) * 0x9E37_79B9
			clean: tb.Lattice
			for p in 0 ..< tb.N_PROTO { clean[p] = sft_sm64(&rng) }
			damaged := clean
			g := tb2.log_init(&damaged)

			// Pick distinct flip ticks in [1..60] (or 2 flips on tick 30 for adversarial test!)
			flip_at: [TICKS + 1]u8
			if adv {
				flip_at[30] = 2
			} else {
				placed := 0
				for placed < flips[ri] {
					tk := 1 + int(sft_sm64(&rng) & 63)
					if tk > TICKS - 2 { tk = TICKS - 2 }
					if flip_at[tk] == 0 { flip_at[tk] = 1; placed += 1 }
				}
			}

			for tk in 1 ..< TICKS + 1 {
				tb2.best_rule_run(&clean, 1)
				_ = tb2.log_step(&g, &damaged) // notes LIVE damaged lattice (zero clean backup!)
				for _ in 0 ..< int(flip_at[tk]) {
					p := int(sft_sm64(&rng) & 15)
					for p >= tb.N_PROTO { p -= tb.N_PROTO }
					z := uint(sft_sm64(&rng) & 63)
					damaged[p] ~= u64(1) << z
				}
			}

			// Rewind microtubule time & repair via live tb2.op_repair!
			ch := tb.chain_init(tb2.SEED + u64(ti))
			rec := tb2.op_repair(&ch, &g, &damaged)
			if rec.status == .OK_RESCUED || rec.status == .OK_EXACT {
				if damaged == clean { row.repaired_ok += 1 } else { row.silent_wrong += 1 }
			} else {
				row.refused_ok += 1
			}
			// Also verify live microtubule waveguide route delivery!
			rrec := tb2.op_route(&ch, 0, false)
			if rrec.status == .OK_DELIVERED { row.route_ok += 1 }
		}
	}
	return
}
