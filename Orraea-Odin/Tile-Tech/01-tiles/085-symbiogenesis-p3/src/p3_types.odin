package symbiogenesis_p3

// ============================================================================
// PANTHEON · SYMBIOGENESIS-P3 (Phase III: Regenerative Hidden Memory)
// LIVE read-only coupling of:
//   - kintsugi-fano/src (PG(2,2) distributed Fano XOR self-healing sheet)
//   - qst-v3/src        (exact hidden-symbol identity tracker & 64 B receipts)
//   - credit/src        (crd_clamp)
//
// Zero floats, zero gradients, zero `do`, zero `/` or `%` inside src/*.odin.
// Zero edits to any frozen or donor package.
// ============================================================================

import kf  "../../kintsugi-fano/src"
import q3  "../../qst-v3/src"
import crd "../../credit/src"

P3_MAGIC :: u32(0x5350_3301) // "SP3\x01"
P3_SEEDS :: 8

P3_Receipt_64 :: struct #align(64) {
	magic_ver:    u32,
	exp_id:       u8,
	arm_id:       u8,
	param_u8:     u8,
	reserved:     u8,
	whole_cnt:    u32,
	exact_cnt:    u32,
	false_heal:   u32,
	q3_caught:    u32,
	q3_false_alm: u32,
	trials:       u32,
	rounds_sum:   u32,
	bytes_lost:   u64,
	origin_root:  u64,
}

#assert(size_of(P3_Receipt_64) == 64 && align_of(P3_Receipt_64) == 64)

P3_Harm_Row :: struct {
	harm_kind:      kf.Harm,
	patch_side:     int,
	trials:         u32,
	whole_cnt:      u32,
	exact_cnt:      u32,
	no_heal_exact:  u32,
	false_heal:     u32,
	q3_caught:      u32,
	q3_false_alm:   u32,
	rounds_sum:     u32,
	lost_fams_pred: u32,
	// Mean unrecovered payload bytes (out of 3,072 B = 1,024 x 3)
	bytes_bad_sum:  u64,
	bytes_no_heal:  u64,
	q3_ans_caught:  u32, // caught strictly by q3.Tracker answer/changed (not just sig mismatch)
	origin_root:    u64,
}

P3_Scatter_Row :: struct {
	rate_of_16:    int, // e.g., 1=6.25%, 2=12.5%, 4=25%, 6=37.5%, 8=50%, 9=56.25%
	scribble:      bool,
	trials:        u32,
	whole_cnt:     u32,
	exact_cnt:     u32,
	false_heal:    u32,
	q3_caught:     u32,
	q3_false_alm:  u32,
	bytes_bad_sum: u64,
	bytes_no_heal: u64,
	origin_root:   u64,
}

P3_Stream_Row :: struct {
	arm_name_id:     u8, // 0=NO_HEAL, 1=HEAL_ONLY, 2=HEAL_PLUS_QST3
	seeds:           u32,
	pre_exact_ok:    u64,
	pre_tot:         u64,
	post_exact_ok:   u64,
	post_tot:        u64,
	q3_pre_match:    u64,
	q3_post_track:   u64,
	shocks_healed:   u64,
	shocks_total:    u64,
	false_alarms:    u64,
	false_heals:     u64,
	sheet_bytes:     u32,
	q3_bytes:        u32,
	total_bytes:     u32,
	origin_root:     u64,
}

p3_sm64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

p3_chain_root :: #force_inline proc "contextless" (prev, a, b, c: u64) -> u64 {
	h := prev ~ 0xCBF2_9CE4_8422_2325
	h = (h ~ a) * 0x1000_0000_1B3
	h = (h ~ b) * 0x1000_0000_1B3
	h = (h ~ c) * 0x1000_0000_1B3
	h = (h ~ (h >> 33)) * 0xFF51_AFD7_ED55_8CCD
	h = (h ~ (h >> 33)) * 0xC4CE_B9FE_1A85_EC53
	return h ~ (h >> 33)
}

p3_popcount8 :: #force_inline proc "contextless" (x: u8) -> u32 {
	v := u32(x)
	v -= (v >> 1) & 0x55
	v = (v & 0x33) + ((v >> 2) & 0x33)
	return (v + (v >> 4)) & 0x0F
}

// Compute exact payload mismatch bytes vs original picture (out of 3,072 B).
p3_bad_bytes :: proc "contextless" (s: ^kf.Sheet, orig: ^kf.Picture) -> u64 {
	bad: u64 = 0
	for i in 0..<kf.CELLS {
		c := s[i]
		for b in 0..<kf.COLOURS {
			lost := ((c.gone >> u8(b)) & 1) != 0
			if lost || c.v[b] != orig[i][b] { bad += 1 }
		}
	}
	return bad
}

// Compute a deterministic 16-bit QST-V3 parity/signature witness directly from the sheet's
// 3,072 payload bytes (16 striped banks x XOR parity -> 16-bit mask for q3.PARITY_EITHER!).
// Notice: reads strictly from the sheet's live cells — zero oracle ground-truth access!
p3_sheet_sig16 :: proc "contextless" (s: ^kf.Sheet) -> u64 {
	banks: [16]u8
	for i in 0..<kf.CELLS {
		bi := i & 15
		c := s[i]
		v := (c.v[0] ~ c.v[1] ~ c.v[2]) if (c.gone & 7) == 0 else (c.v[0] ~ 0xFF)
		banks[bi] ~= v
	}
	mask: u64 = 0
	for bi in 0..<16 {
		if (p3_popcount8(banks[bi]) & 1) != 0 {
			mask |= u64(1) << u64(bi)
		}
	}
	return mask
}

// Fill a picture deterministically from seed (zero div/mod).
p3_fill_picture :: proc "contextless" (p: ^kf.Picture, seed: u64) {
	rng := seed
	for i in 0..<kf.CELLS {
		z := p3_sm64(&rng)
		p[i][0] = u8(z & 0xFF)
		p[i][1] = u8((z >> 8) & 0xFF)
		p[i][2] = u8((z >> 16) & 0xFF)
	}
}

// Encode a Walsh-modulated 16-lane parity identity directly into the first 16 cells of picture p
// so LIVE q3.Tracker(.PARITY_EITHER) literally reads the sheet's acquired hidden identity!
p3_embed_q3_identity :: proc "contextless" (p: ^kf.Picture, key_id: u16, turned: bool, seed: u64) {
	p3_fill_picture(p, seed)
	// Clear stripe-0 parity cleanly, then inject exact 16-bit Walsh codeword for key_id!
	code := q3.walsh_code(key_id & 15, 16, 1)[0]
	if turned { code ~= 0xFFFF }
	// Zero out bank parities first by adjusting cells 16..31:
	banks: [16]u8
	for i in 0..<kf.CELLS {
		banks[i & 15] ~= p[i][0] ~ p[i][1] ~ p[i][2]
	}
	for bi in 0..<16 {
		want_odd := ((code >> u64(bi)) & 1) != 0
		cur_odd := (p3_popcount8(banks[bi]) & 1) != 0
		if want_odd != cur_odd {
			p[bi][0] ~= 1 // flip 1 LSB in bank bi to realize exact Walsh codeword!
		}
	}
}

// Build a valid Walsh-keyed sheet & seal its pre-damage QST-V3 receipt.
p3_seal_sheet_with_q3 :: proc "contextless" (
	p: ^kf.Picture,
	s: ^kf.Sheet,
	tr: ^q3.Tracker,
	ch: ^q3.Chain,
	key_id: u16,
	seed: u64,
) -> (pre_rec: q3.Receipt_64, pre_sig: u64) {
	p3_embed_q3_identity(p, key_id, false, seed)
	kf.draw(p, s)
	tr^ = q3.Tracker{mode = .PARITY_EITHER}
	ch^ = {}
	pre_sig = p3_sheet_sig16(s)
	// Warm QST-V3 tracker with clean pre-damage identity observations (simulates acquired state!).
	for _ in 0..<8 {
		pre_rec = q3.step(tr, ch, pre_sig)
	}
	_ = crd.crd_clamp(i32(pre_rec.evidence), -1024, 1024)
	return
}

// Compute a 64-bit exact structural fingerprint of the 3,072 payload bytes (for tamper/false-heal check!).
p3_payload_digest64 :: proc "contextless" (s: ^kf.Sheet) -> u64 {
	h: u64 = 0xCBF2_9CE4_8422_2325
	for i in 0..<kf.CELLS {
		c := s[i]
		w := u64(c.v[0]) | (u64(c.v[1]) << 8) | (u64(c.v[2]) << 16) | (u64(c.gone & 7) << 24)
		h = (h ~ w) * 0x1000_0000_1B3
	}
	return h
}
