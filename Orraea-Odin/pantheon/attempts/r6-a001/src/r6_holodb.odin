package pantheon_r6

// ============================================================================
// PANTHEON-R6-a001 · Superposed Sharded KV Engine
//   16 Hadamard Banks (holo.Holo_SDM16) x 16 Slots (walshveil m=4) = 256 Records
//   Per-record BCH64 custody + N15 stealth-tamper healing (paladin)
// Zero binary-real, zero loop-control keyword, zero division or remainder.
// ============================================================================

import holo "../../../../holo/src"
import wv "../../../../walshveil/src"
import pld "../../../../paladin/src"

R6_BANKS    :: 16
R6_SLOTS    :: 16
R6_MAX_DIM  :: 64
R6_DIM_4X16 :: 4
R6_DIM_64B  :: 64
R6_LOG_M    :: 4

R6_Bank_Dir :: struct {
	tags: [R6_SLOTS]u64, // key[3] fingerprint per slot (128 B)
	live: u16,           // bitmask of occupied slots
}

R6_HoloDB :: struct {
	isomer:    R6_Isomer,
	dim:       int, // 4 for ISO_C, 64 for ISO_B/ISO_D (and SDM modes)
	router:    holo.Holo_SDM16,
	sched:     wv.Wv_Label_Schedule,
	dir:       [R6_BANKS]R6_Bank_Dir,
	// Superposed Walsh frames: frames[b * (16 * dim) + z * dim + j]
	frames:    [R6_BANKS * R6_SLOTS * R6_MAX_DIM]i64,
	// Raw bipolar superposition banks for HOLO_SDM_ONLY / ISO_A_SDM_BCH kill controls
	sdm_banks: [R6_BANKS][64]i16,
	total_live: u16,
	upserts:    u32,
}

r6_key_tag :: #force_inline proc "contextless" (key: holo.Holo_Vec) -> u64 {
	return r6_fold64(key[0], key[3])
}

r6_db_storage_bytes :: proc "contextless" (db: ^R6_HoloDB) -> u32 {
	// Honest footprint: active frames (i64) + key directory (tags + live mask)
	frame_bytes := u32(R6_BANKS * R6_SLOTS * db.dim * size_of(i64))
	dir_bytes := u32(R6_BANKS * size_of(R6_Bank_Dir))
	return frame_bytes + dir_bytes
}

r6_db_init :: proc "contextless" (db: ^R6_HoloDB, isomer: R6_Isomer) {
	db^ = {}
	db.isomer = isomer
	db.dim = R6_DIM_4X16 if isomer == .ISO_C_COMPACT_4X16 else R6_DIM_64B
	holo.holo_sdm16_init(&db.router)
	labels: [R6_SLOTS]u16
	for i in 0 ..< R6_SLOTS { labels[i] = u16(i) }
	_ = wv.labels_from(&db.sched, .STANDARD, labels[:], R6_LOG_M)
}

r6_bank_slice :: #force_inline proc "contextless" (db: ^R6_HoloDB, bank: int) -> []i64 {
	stride := R6_SLOTS * db.dim
	base := bank * stride
	return db.frames[base:][:stride]
}

// Convert 64-bit bound word into dim lanes (4x u16 or 64x {-1,+1}).
r6_encode_word_lanes :: proc "contextless" (dim: int, w: u64, out: []i64) {
	if dim == R6_DIM_4X16 {
		out[0] = i64(w & 0xFFFF)
		out[1] = i64((w >> 16) & 0xFFFF)
		out[2] = i64((w >> 32) & 0xFFFF)
		out[3] = i64((w >> 48) & 0xFFFF)
	} else {
		for j in 0 ..< 64 {
			out[j] = -1 if ((w >> uint(j)) & 1) != 0 else 1
		}
	}
}

// Decode dim lanes back into 64-bit bound word, checking strict limb/lane bounds.
r6_decode_word_lanes :: proc "contextless" (dim: int, lanes: []i64) -> (w: u64, oob: bool) {
	if dim == R6_DIM_4X16 {
		for k in 0 ..< 4 {
			v := lanes[k]
			if v < 0 || v > 65535 { oob = true }
			w |= (u64(v) & 0xFFFF) << uint(k * 16)
		}
	} else {
		for j in 0 ..< 64 {
			v := lanes[j]
			if v != 1 && v != -1 {
				oob = true
				if v < 0 { w |= u64(1) << uint(j) }
			} else if v == -1 {
				w |= u64(1) << uint(j)
			}
		}
	}
	return w, oob
}

r6_find_slot :: proc "contextless" (db: ^R6_HoloDB, bank: int, tag: u64) -> int {
	bd := &db.dir[bank]
	for s in 0 ..< R6_SLOTS {
		if ((bd.live >> uint(s)) & 1) != 0 && bd.tags[s] == tag {
			return s
		}
	}
	return -1
}

r6_alloc_slot :: proc "contextless" (db: ^R6_HoloDB, bank: int) -> int {
	bd := &db.dir[bank]
	for s in 0 ..< R6_SLOTS {
		if ((bd.live >> uint(s)) & 1) == 0 {
			return s
		}
	}
	return -1
}

// In-place additive delta upsert into all 16 Walsh frames (zero full-bank rebuild, zero crosstalk!).
r6_upsert :: proc "contextless" (
	db: ^R6_HoloDB,
	codec: ^R6_Bch_Codec,
	key: holo.Holo_Vec,
	payload51: u64,
) -> (status: R6_Status, bank: int, slot: int) {
	bank, _, _ = holo.holo_sdm16_route(&db.router, key)
	tag := r6_key_tag(key)
	msg := payload51 & R6_DATA_MASK51

	if db.isomer == .HOLO_SDM_ONLY || db.isomer == .ISO_A_SDM_BCH {
		cw := r6_bch64_encode51(codec, msg) if db.isomer == .ISO_A_SDM_BCH else msg
		bound := key[2] ~ cw
		for j in 0 ..< 64 {
			sgn := i16(-1) if ((bound >> uint(j)) & 1) != 0 else i16(1)
			db.sdm_banks[bank][j] += sgn
		}
		slot = r6_find_slot(db, bank, tag)
		if slot < 0 {
			slot = r6_alloc_slot(db, bank)
			if slot >= 0 {
				db.dir[bank].tags[slot] = tag
				db.dir[bank].live |= u16(1) << uint(slot)
				db.total_live += 1
			}
		}
		db.upserts += 1
		return .OK_UPSERTED, bank, slot
	}

	slot = r6_find_slot(db, bank, tag)
	is_new := (slot < 0)
	if is_new {
		slot = r6_alloc_slot(db, bank)
		if slot < 0 { return .REFUSED_CONTRACT, bank, -1 }
	}

	cw := r6_bch64_encode51(codec, msg)
	bound := key[2] ~ cw
	new_lanes: [R6_MAX_DIM]i64
	old_lanes: [R6_MAX_DIM]i64
	delta: [R6_MAX_DIM]i64
	r6_encode_word_lanes(db.dim, bound, new_lanes[:db.dim])

	frames := r6_bank_slice(db, bank)
	if !is_new {
		_, _ = wv.holo_pick(&db.sched, frames, db.dim, slot, true, old_lanes[:db.dim])
	}
	for j in 0 ..< db.dim {
		delta[j] = new_lanes[j] - old_lanes[j]
	}
	lbl := u32(db.sched.label[slot])
	for z in 0 ..< R6_SLOTS {
		m := -i64(wv.parity(lbl & u32(z)))
		fbase := z * db.dim
		for j in 0 ..< db.dim {
			frames[fbase + j] += (delta[j] ~ m) - m
		}
	}
	if is_new {
		db.dir[bank].tags[slot] = tag
		db.dir[bank].live |= u16(1) << uint(slot)
		db.total_live += 1
	}
	db.upserts += 1
	return .OK_UPSERTED, bank, slot
}

// Exact in-place delete (subtracts slot's lanes from all 16 frames and clears directory bit).
r6_delete :: proc "contextless" (
	db: ^R6_HoloDB,
	key: holo.Holo_Vec,
) -> (status: R6_Status, bank: int, slot: int) {
	bank, _, _ = holo.holo_sdm16_route(&db.router, key)
	tag := r6_key_tag(key)
	slot = r6_find_slot(db, bank, tag)
	if slot < 0 { return .REFUSED_CONTRACT, bank, -1 }

	if db.isomer != .HOLO_SDM_ONLY && db.isomer != .ISO_A_SDM_BCH {
		frames := r6_bank_slice(db, bank)
		old_lanes: [R6_MAX_DIM]i64
		_, _ = wv.holo_pick(&db.sched, frames, db.dim, slot, true, old_lanes[:db.dim])
		lbl := u32(db.sched.label[slot])
		for z in 0 ..< R6_SLOTS {
			m := -i64(wv.parity(lbl & u32(z)))
			fbase := z * db.dim
			for j in 0 ..< db.dim {
				frames[fbase + j] -= (old_lanes[j] ~ m) - m
			}
		}
	}
	db.dir[bank].tags[slot] = 0
	db.dir[bank].live &= ~(u16(1) << uint(slot))
	db.total_live -= 1
	return .OK_UPSERTED, bank, slot
}

R6_Get_Out :: struct {
	payload51:     u64,
	status:        R6_Status,
	flags:         u16,
	repaired_bits: u16,
	bank:          int,
	slot:          int,
}

r6_get :: proc "contextless" (
	db: ^R6_HoloDB,
	codec: ^R6_Bch_Codec,
	key: holo.Holo_Vec,
) -> (out: R6_Get_Out) {
	bank, _, _ := holo.holo_sdm16_route(&db.router, key)
	out.bank = bank
	tag := r6_key_tag(key)
	slot := r6_find_slot(db, bank, tag)
	out.slot = slot
	if slot < 0 {
		out.flags |= R6_FLAG_KEY_NOT_FOUND
		out.status = .REFUSED_CONTRACT
		return out
	}

	if db.isomer == .HOLO_SDM_ONLY || db.isomer == .ISO_A_SDM_BCH {
		raw: u64 = 0
		for j in 0 ..< 64 {
			if db.sdm_banks[bank][j] < 0 { raw |= u64(1) << uint(j) }
		}
		cw := raw ~ key[2]
		if db.isomer == .HOLO_SDM_ONLY {
			out.payload51 = cw & R6_DATA_MASK51
			out.status = .OK_CLEAN
		} else {
			rw, rc := pld.bch64_repair_blind(&codec.tables, cw)
			if rc.status == .REJECTED_OUT_OF_RADIUS {
				out.flags |= R6_FLAG_BCH_REJECTED
				out.status = .CAUGHT_TAMPER_REFUSED
			} else {
				out.payload51 = r6_bch64_extract51(codec, rw)
				out.repaired_bits = u16(rc.repaired_weight)
				out.status = .OK_HEALED_ALL if rc.repaired_weight > 0 else .OK_CLEAN
			}
		}
		return out
	}

	frames := r6_bank_slice(db, bank)
	lanes: [R6_MAX_DIM]i64
	left, _ := wv.holo_pick(&db.sched, frames, db.dim, slot, true, lanes[:db.dim])
	if left != 0 {
		out.flags |= R6_FLAG_WV_REM_NONZERO
		if db.isomer != .ISO_B_WV_HOLO {
			out.status = .CAUGHT_TAMPER_REFUSED
			return out
		}
	} else {
		out.flags |= R6_FLAG_STEALTH_LEFT0
	}

	bound, oob := r6_decode_word_lanes(db.dim, lanes[:db.dim])
	if oob {
		out.flags |= R6_FLAG_LANE_OOB
	}
	cw := bound ~ key[2]

	// ISO_B_WV_HOLO: no Paladin BCH64 custody -> blind to stealth N15 tampers!
	if db.isomer == .ISO_B_WV_HOLO {
		out.payload51 = r6_bch64_extract51(codec, cw)
		out.status = .OK_CLEAN
		return out
	}

	// ISO_C_COMPACT_4X16: fail-closed on ANY OOB lane or nonzero BCH64 syndrome (no healing!)
	if db.isomer == .ISO_C_COMPACT_4X16 {
		if oob || pld.bch64_syndrome(cw) != 0 {
			out.flags |= R6_FLAG_BCH_REJECTED
			out.status = .CAUGHT_TAMPER_REFUSED
			return out
		}
		out.payload51 = r6_bch64_extract51(codec, cw)
		out.status = .OK_CLEAN
		return out
	}

	// ISO_D_BITLANE_HEAL: Paladin BCH64 detects AND uniquely repairs 1..2 flipped lanes!
	rw, rc := pld.bch64_repair_blind(&codec.tables, cw)
	if rc.status == .REJECTED_OUT_OF_RADIUS {
		out.flags |= R6_FLAG_BCH_REJECTED
		out.status = .CAUGHT_TAMPER_REFUSED
		return out
	}
	out.payload51 = r6_bch64_extract51(codec, rw)
	out.repaired_bits = u16(rc.repaired_weight)
	if rc.repaired_weight > 0 {
		out.flags |= R6_FLAG_BCH_REPAIRED
		out.status = .OK_HEALED_ALL
	} else if oob {
		out.status = .CAUGHT_TAMPER_REFUSED
	} else {
		out.status = .OK_CLEAN
	}
	return out
}
