package ch_vs_holo

// ============================================================================
// COLD-H vs HOLO (a001) · 7 Paired Head-to-Head Experiments
//   B1_CAPACITY_LADDER         (N = 8, 16, 32, 64, 128, 256)
//   B2_NOISE_RESILIENCE        (N = 64; 0, 5, 15, 25, 35% query bit flips)
//   B3_OOD_REJECTION           (128 random OOD + 128 adversarial Hadamard OOD)
//   B4_STORAGE_TAMPER_SYMMETRY (detect+refuse vs silent survival on flips!)
//   B5_OVERWRITE_AND_GHOST     (N = 32, overwrite 8 keys, age=0 & age=10)
//   B6_TEMPORAL_STRESS_1024    (1,024 sequential writes, recall by lag)
//   B7_LATENCY_AND_IO          (wall time sidecar, excluded from raw JSON!)
// ============================================================================

import "core:fmt"
import "core:os"
import "core:time"
import mn   "../../mnemosyne-bc01/src"
import hl   "../../holo/src"

Ch_Cap_Row :: struct {
	n:                    int,
	queries:              int,
	i32_ok:               int,
	i32_bytes:            u64,
	sdm_ok:               int,
	sdm_bytes:            u64,
	hop_ok:               int,
	hop_bytes:            u64,
	cold_seq_ok:          int,
	cold_seq_disk_bytes:  u64,
	cold_seq_floor_bytes: u64,
	cold_seq_chunks:      u32,
	cold_seq_q_chunks:    u64,
	cold_seq_q_skip:      u64,
	cold_seq_q_bytes:     u64,
	cold_bkt_ok:          int,
	cold_bkt_disk_bytes:  u64,
	cold_bkt_chunks:      u32,
	cold_bkt_q_chunks:    u64,
	cold_bkt_q_skip:      u64,
	cold_bkt_q_bytes:     u64,
	reopen_payload_bytes: u64,
	reopen_sha_checks:    u64,
}

Ch_Noise_Row :: struct {
	noise_pct:         int,
	queries:           int,
	i32_ok:            int,
	sdm_route_ok:      int,
	sdm_ok:            int,
	hop_ok:            int,
	cold_exact_ok:     int,
	cold_fuzzy_ok:     int,
	cold_fuzzy_chunks: u64,
	cold_fuzzy_skip:   u64,
}

Ch_Ood_Summary :: struct {
	queries_each:    int,
	i32_rand_fp:     int,
	i32_adv_fp:      int,
	sdm_rand_fp:     int,
	sdm_adv_fp:      int,
	hop_rand_fp:     int,
	hop_adv_fp:      int,
	cold_ex_rand_fp: int,
	cold_ex_adv_fp:  int,
	cold_fz_rand_fp: int,
	cold_fz_adv_fp:  int,
}

Ch_Tamper_Row :: struct {
	zone_or_bits:  string,
	trials:        int,
	cold_detected: int,
	cold_served:   int,
	i32_detected:  int,
	i32_ok:        int,
	sdm_detected:  int,
	sdm_ok:        int,
	hop_detected:  int,
	hop_ok:        int,
}

Ch_Overwrite_Row :: struct {
	age_mode:     string,
	ov_trials:    int,
	unt_trials:   int,
	cold_new_ok:  int,
	cold_ghost:   int,
	cold_unt_ok:  int,
	cold_hist:    bool,
	hop_new_ok:   int,
	hop_ghost:    int,
	hop_unt_ok:   int,
	sdm_new_ok:   int,
	sdm_ghost:    int,
	sdm_unt_ok:   int,
	i32_new_ok:   int,
	i32_ghost:    int,
	i32_unt_ok:   int,
	i32_ghost_d:  i64,
}

Ch_Temp_Row :: struct {
	lag:               int,
	i32_ok:            int,
	sdm_ok:            int,
	hop_ok:            int,
	cold_ok:           int,
	cold_chunks_read:  u32,
	cold_chunks_skip:  u32,
}

Ch_Temporal_Summary :: struct {
	total_writes:      int,
	i32_bytes:         u64,
	sdm_bytes:         u64,
	hop_bytes:         u64,
	cold_disk_bytes:   u64,
	cold_floor_bytes:  u64,
	cold_chunks:       u32,
	cold_reopen_bytes: u64,
	lags:              [6]Ch_Temp_Row,
}

Ch_Timing_Summary :: struct {
	n:                 int,
	queries:           int,
	cold_write_us:     i64,
	cold_reopen_us:    i64,
	cold_q_nocache_us: i64,
	cold_q_lru32_us:   i64,
	cold_q_nocache_rd: u64,
	cold_q_lru32_hits: u64,
	i32_write_us:      i64,
	i32_q_us:          i64,
	sdm_write_us:      i64,
	sdm_q_us:          i64,
	hop_write_us:      i64,
	hop_q_us:          i64,
}

Ch_Suite_Result :: struct {
	cap_rows:    [6]Ch_Cap_Row,
	noise_rows:  [5]Ch_Noise_Row,
	ood:         Ch_Ood_Summary,
	tamper_rows: [7]Ch_Tamper_Row,
	ov_rows:     [2]Ch_Overwrite_Row,
	temporal:    Ch_Temporal_Summary,
	timing:      Ch_Timing_Summary,
	origin_root: u64,
	receipt:     ColdH_vs_Holo_Receipt_64,
}

@(private)
ch_gen_had_pairs :: proc(rng: ^hl.Holo_Rng, had: ^[hl.HOLO_BANKS]hl.Holo_Had128_Row, cb: []hl.Holo_Vec, keys: []hl.Holo_Vec, banks: []int, vids: []int, vals: []hl.Holo_Vec) {
	for i in 0 ..< len(keys) {
		k := hl.holo_rng_vec(rng)
		b := int(hl.holo_rng_u64(rng) & 15)
		k[0] = had[b][0]
		k[1] = had[b][1]
		vid := int(hl.holo_rng_u64(rng) % u64(len(cb)))
		keys[i] = k
		banks[i] = b
		vids[i] = vid
		vals[i] = cb[vid]
	}
}

@(private)
ch_query_i32 :: proc(acc: []i32, qkey: hl.Holo_Vec, cb: []hl.Holo_Vec, tau_sq: u64) -> (admitted: bool, best_i: int) {
	e := hl.holo_bank_energy_i32(acc)
	ub: [hl.HOLO_DIM]i32
	hl.holo_unbind_i32_gf2(acc, qkey, ub[:])
	bi, bs, _ := hl.holo_cleanup_i32_top1(ub[:], cb)
	return hl.holo_energy_admit_nodiv(bs, e, tau_sq), bi
}

ch_run_suite :: proc(work_dir: string) -> (res: Ch_Suite_Result) {
	if !os.exists(work_dir) { _ = os.make_directory_all(work_dir) }
	rng := hl.holo_rng_seed(0xC01D_4010_2026_0001)
	had := hl.holo_build_had128_table()

	// Shared 512-entry random GF(2) value codebook
	V_CB :: 512
	cb := make([]hl.Holo_Vec, V_CB); defer delete(cb)
	for i in 0 ..< V_CB { cb[i] = hl.holo_rng_vec(&rng) }

	root: u64 = 0x4348_4831_0001

	// ========================================================================
	// B1: CAPACITY LADDER (N = 8, 16, 32, 64, 128, 256)
	// ========================================================================
	Ns := [6]int{8, 16, 32, 64, 128, 256}
	for ni in 0 ..< 6 {
		N := Ns[ni]
		qn := min(N, 64)
		keys := make([]hl.Holo_Vec, N); defer delete(keys)
		banks := make([]int, N); defer delete(banks)
		vids := make([]int, N); defer delete(vids)
		vals := make([]hl.Holo_Vec, N); defer delete(vals)
		ch_gen_had_pairs(&rng, &had, cb, keys, banks, vids, vals)

		acc1d: [hl.HOLO_DIM]i32
		sdm: hl.Holo_SDM16; hl.holo_sdm16_init(&sdm)
		hop: hl.Holo_Hopfield; defer hl.holo_hop_destroy(&hop)
		seq_recs := make([]mn.A006_V2_Record, N); defer delete(seq_recs)
		bkt_recs := make([]mn.A006_V2_Record, N); defer delete(bkt_recs)

		for i in 0 ..< N {
			p := hl.holo_bind_gf2(keys[i], vals[i])
			hl.holo_add_hv_i32(acc1d[:], p[:], 1)
			hl.holo_sdm16_store(&sdm, banks[i], keys[i], vals[i], 1, 0)
			hl.holo_hop_append(&hop, keys[i], vals[i])
			ch_pack_pair_record(&seq_recs[i], u64(i), u16(banks[i]), keys[i], vals[i])
		}
		ch_build_bucketed_records(keys, vals, banks, bkt_recs)

		dir_seq := fmt.tprintf("%s\\b1_seq_%d", work_dir, N)
		dir_bkt := fmt.tprintf("%s\\b1_bkt_%d", work_dir, N)
		cst_seq := ch_cold_write_records(dir_seq, seq_recs)
		cst_bkt := ch_cold_write_records(dir_bkt, bkt_recs)

		r_seq: mn.A007_Paged_Reader
		r_bkt: mn.A007_Paged_Reader
		_ = mn.a007_paged_open(&r_seq, dir_seq, 0, .Buffered_OS_Cached, context.allocator)
		defer mn.a007_paged_close(&r_seq)
		_ = mn.a007_paged_open(&r_bkt, dir_bkt, 0, .Buffered_OS_Cached, context.allocator)
		defer mn.a007_paged_close(&r_bkt)

		scratch := make([]mn.A006_V2_Record, N); defer delete(scratch)
		uh: [hl.HOLO_DIM]i32
		row := &res.cap_rows[ni]
		row.n = N
		row.queries = qn
		row.i32_bytes = size_of(acc1d)
		row.sdm_bytes = size_of(sdm)
		row.hop_bytes = u64(len(hop.keys)) * 256
		row.cold_seq_disk_bytes = cst_seq.total_disk_bytes
		row.cold_seq_floor_bytes = cst_seq.packed_floor_bytes
		row.cold_seq_chunks = cst_seq.chunk_count
		row.cold_bkt_disk_bytes = cst_bkt.total_disk_bytes
		row.cold_bkt_chunks = cst_bkt.chunk_count
		row.reopen_payload_bytes = r_bkt.telemetry.reopen_payload_bytes
		row.reopen_sha_checks = r_bkt.telemetry.reopen_payload_sha_checks

		for qi in 0 ..< qn {
			k := keys[qi]; v := vals[qi]; vid := vids[qi]; b := u16(banks[qi])
			if adm, bi := ch_query_i32(acc1d[:], k, cb, 0); adm && bi == vid { row.i32_ok += 1 }
			if adm, bi, _, _ := hl.holo_sdm16_query(&sdm, k, cb, 0); adm && bi == vid { row.sdm_ok += 1 }
			if ah, _ := hl.holo_hop_query(&hop, k, 6, 0, uh[:]); ah {
				if hbi, _, _ := hl.holo_cleanup_i32_top1(uh[:], cb); hbi == vid { row.hop_ok += 1 }
			}
			f1, rv1, _, cr1, cs1, e1 := ch_cold_query(&r_seq, b, k, true, 1024, scratch)
			row.cold_seq_q_chunks += u64(cr1); row.cold_seq_q_skip += u64(cs1)
			if e1 == .None && f1 && hl.holo_vec_eq(rv1, v) { row.cold_seq_ok += 1 }
			f2, rv2, _, cr2, cs2, e2 := ch_cold_query(&r_bkt, b, k, true, 1024, scratch)
			row.cold_bkt_q_chunks += u64(cr2); row.cold_bkt_q_skip += u64(cs2)
			if e2 == .None && f2 && hl.holo_vec_eq(rv2, v) { row.cold_bkt_ok += 1 }
		}
		row.cold_seq_q_bytes = r_seq.telemetry.query_logical_bytes
		row.cold_bkt_q_bytes = r_bkt.telemetry.query_logical_bytes
		root = ch_chain(root, u64(N), u64(row.i32_ok << 16 | row.sdm_ok), u64(row.cold_bkt_ok << 16 | row.hop_ok))
	}

	// ========================================================================
	// B2 & B3: NOISE RESILIENCE (N=64; 0,5,15,25,35%) & OOD REJECTION (128+128)
	// ========================================================================
	N64 :: 64
	k64: [N64]hl.Holo_Vec; b64: [N64]int; vid64: [N64]int; v64: [N64]hl.Holo_Vec
	ch_gen_had_pairs(&rng, &had, cb, k64[:], b64[:], vid64[:], v64[:])
	acc64: [hl.HOLO_DIM]i32
	sdm64: hl.Holo_SDM16; hl.holo_sdm16_init(&sdm64)
	hop64: hl.Holo_Hopfield; defer hl.holo_hop_destroy(&hop64)
	rec64: [N64]mn.A006_V2_Record
	for i in 0 ..< N64 {
		p := hl.holo_bind_gf2(k64[i], v64[i])
		hl.holo_add_hv_i32(acc64[:], p[:], 1)
		hl.holo_sdm16_store(&sdm64, b64[i], k64[i], v64[i], 1, 0)
		hl.holo_hop_append(&hop64, k64[i], v64[i])
	}
	ch_build_bucketed_records(k64[:], v64[:], b64[:], rec64[:])
	dir64 := fmt.tprintf("%s\\b2_bkt_64", work_dir)
	_ = ch_cold_write_records(dir64, rec64[:])
	r64: mn.A007_Paged_Reader
	_ = mn.a007_paged_open(&r64, dir64, 4, .Buffered_OS_Cached, context.allocator)
	defer mn.a007_paged_close(&r64)
	sc64: [N64]mn.A006_V2_Record

	noises := [5]int{0, 5, 15, 25, 35}
	for ni in 0 ..< 5 {
		nr := &res.noise_rows[ni]
		nr.noise_pct = noises[ni]
		nr.queries = N64
		uh: [hl.HOLO_DIM]i32
		for qi in 0 ..< N64 {
			kn := ch_corrupt_vec(k64[qi], noises[ni], &rng)
			if adm, bi := ch_query_i32(acc64[:], kn, cb, 18); adm && bi == vid64[qi] { nr.i32_ok += 1 }
			adm_s, bi_s, _, bk_s := hl.holo_sdm16_query(&sdm64, kn, cb, 18)
			if bk_s == b64[qi] { nr.sdm_route_ok += 1 }
			if adm_s && bi_s == vid64[qi] { nr.sdm_ok += 1 }
			if ah, _ := hl.holo_hop_query(&hop64, kn, 6, 220, uh[:]); ah {
				if hbi, _, _ := hl.holo_cleanup_i32_top1(uh[:], cb); hbi == vid64[qi] { nr.hop_ok += 1 }
			}
			// Cold-H EXACT (using routed bank as Bloom hint; exact bitwise key required)
			fex, rvex, _, _, _, eex := ch_cold_query(&r64, u16(bk_s), kn, true, 1024, sc64[:])
			if eex == .None && fex && hl.holo_vec_eq(rvex, v64[qi]) { nr.cold_exact_ok += 1 }
			// Cold-H PAGED FUZZY (fairness control: Bloom-filtered chunk read + XNOR scan, thr=220!)
			ffz, rvfz, _, crf, csf, efz := ch_cold_query(&r64, u16(bk_s), kn, false, 220, sc64[:])
			nr.cold_fuzzy_chunks += u64(crf); nr.cold_fuzzy_skip += u64(csf)
			if efz == .None && ffz && hl.holo_vec_eq(rvfz, v64[qi]) { nr.cold_fuzzy_ok += 1 }
		}
		root = ch_chain(root, u64(noises[ni]), u64(nr.sdm_ok << 16 | nr.cold_exact_ok), u64(nr.cold_fuzzy_ok << 16 | nr.hop_ok))
	}

	// B3: OOD Rejection (128 unseen random + 128 adversarial Hadamard-cloned header keys)
	res.ood.queries_each = 128
	uh_o: [hl.HOLO_DIM]i32
	for _ in 0 ..< 128 {
		kr := hl.holo_rng_vec(&rng)
		if adm, _ := ch_query_i32(acc64[:], kr, cb, 18); adm { res.ood.i32_rand_fp += 1 }
		adm_r, _, _, bkr := hl.holo_sdm16_query(&sdm64, kr, cb, 18)
		if adm_r { res.ood.sdm_rand_fp += 1 }
		if ah, _ := hl.holo_hop_query(&hop64, kr, 6, 220, uh_o[:]); ah { res.ood.hop_rand_fp += 1 }
		if f, _, _, _, _, _ := ch_cold_query(&r64, u16(bkr), kr, true, 1024, sc64[:]); f { res.ood.cold_ex_rand_fp += 1 }
		if f, _, _, _, _, _ := ch_cold_query(&r64, u16(bkr), kr, false, 220, sc64[:]); f { res.ood.cold_fz_rand_fp += 1 }

		ka := hl.holo_rng_vec(&rng)
		ba := int(hl.holo_rng_u64(&rng) & 15)
		ka[0] = had[ba][0]; ka[1] = had[ba][1]
		if adm, _ := ch_query_i32(acc64[:], ka, cb, 18); adm { res.ood.i32_adv_fp += 1 }
		if adm, _, _, _ := hl.holo_sdm16_query(&sdm64, ka, cb, 18); adm { res.ood.sdm_adv_fp += 1 }
		if ah, _ := hl.holo_hop_query(&hop64, ka, 6, 220, uh_o[:]); ah { res.ood.hop_adv_fp += 1 }
		if f, _, _, _, _, _ := ch_cold_query(&r64, u16(ba), ka, true, 1024, sc64[:]); f { res.ood.cold_ex_adv_fp += 1 }
		if f, _, _, _, _, _ := ch_cold_query(&r64, u16(ba), ka, false, 220, sc64[:]); f { res.ood.cold_fz_adv_fp += 1 }
	}
	root = ch_chain(root, u64(res.ood.sdm_adv_fp), u64(res.ood.cold_fz_adv_fp), u64(res.ood.hop_adv_fp))

	// ========================================================================
	// B4: STORAGE CORRUPTION / TAMPER SYMMETRY (32 trials per row!)
	//   Measures: (a) detected+refused vs (b) silent survival (exact recall!)
	//   Note: Raw HOLO structs have zero integrity digests -> detected == 0.
	// ========================================================================
	orig_bin, read_ok := os.read_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", dir64), context.allocator)
	defer if read_ok == nil { delete(orig_bin) }
	orig_man, mread_ok := os.read_entire_file(fmt.tprintf("%s\\MANIFEST.active", dir64), context.allocator)
	defer if mread_ok == nil { delete(orig_man) }
	T_TRIALS :: 32
	zones := [7]string{"hdr_1bit", "idx_1bit", "pay_1bit", "pay_lsb", "pay_msb", "burst_64b", "burst_256b"}
	for zi in 0 ..< 7 {
		tr := &res.tamper_rows[zi]
		tr.zone_or_bits = zones[zi]
		tr.trials = T_TRIALS
		for ti in 0 ..< T_TRIALS {
			qi := ti & 63
			// Copy COLD-H archive & corrupt!
			if read_ok == nil && mread_ok == nil {
				tdir := fmt.tprintf("%s\\b4_t_%d_%d", work_dir, zi, ti)
				if os.exists(tdir) { _ = os.remove_all(tdir) }
				_ = os.make_directory_all(tdir)
				buf := make([]u8, len(orig_bin))
				copy(buf, orig_bin)
				switch zi {
				case 0: buf[20] ~= 0x01 // file header record_count LSB
				case 1: buf[len(buf) - 17] ~= 0x01 // EOF index digest table
				case 2, 3, 4:
					off := 144 + 160 + 64 + int(hl.holo_rng_u64(&rng) % 512)
					buf[off] ~= u8(1) << uint(hl.holo_rng_u64(&rng) & 7)
				case 5:
					for _ in 0 ..< 8 {
						off := 144 + 160 + 64 + int(hl.holo_rng_u64(&rng) % 1024)
						buf[off] ~= 0xFF
					}
				case 6:
					for _ in 0 ..< 32 {
						off := 144 + 160 + 64 + int(hl.holo_rng_u64(&rng) % 1024)
						buf[off] ~= 0xFF
					}
				}
				_ = os.write_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", tdir), buf)
				_ = os.write_entire_file(fmt.tprintf("%s\\MANIFEST.active", tdir), orig_man)
				rt: mn.A007_Paged_Reader
				oerr := mn.a007_paged_open(&rt, tdir, 0, .Buffered_OS_Cached, context.allocator)
				if oerr != .None {
					tr.cold_detected += 1
				} else {
					bad := false
					for ci in 0 ..< rt.gens[0].chunk_count {
						_, rerr := mn.a007_paged_read_chunk(&rt, 0, ci)
						if rerr != .None { bad = true; break }
					}
					if bad { tr.cold_detected += 1 } else { tr.cold_served += 1 }
					mn.a007_paged_close(&rt)
				}
				delete(buf)
			}

			// Corrupt HOLO_1D_I32, HOLO_SDM16, HOLO_HOP_EXP in RAM (raw, no digest!)
			acc_c := acc64
			sdm_c := sdm64
			hop_c: hl.Holo_Hopfield
			append(&hop_c.keys, ..hop64.keys[:])
			append(&hop_c.vals, ..hop64.vals[:])
			switch zi {
			case 0, 1, 2: // random 1-bit flip in stored memory!
				j1 := int(hl.holo_rng_u64(&rng) & 1023)
				acc_c[j1] ~= i32(u32(1) << uint(hl.holo_rng_u64(&rng) & 31))
				b1 := b64[qi]
				j2 := int(hl.holo_rng_u64(&rng) % hl.HOLO_PAY_DIM)
				sdm_c.payload[b1][j2] ~= i16(u16(1) << uint(hl.holo_rng_u64(&rng) & 15))
				w1 := int(hl.holo_rng_u64(&rng) & 15)
				hop_c.vals[qi][w1] ~= u64(1) << uint(hl.holo_rng_u64(&rng) & 63)
			case 3: // 1-bit LSB flip (bit 0)
				j1 := int(hl.holo_rng_u64(&rng) & 1023)
				acc_c[j1] ~= 1
				sdm_c.payload[b64[qi]][int(hl.holo_rng_u64(&rng) % hl.HOLO_PAY_DIM)] ~= 1
				hop_c.vals[qi][0] ~= 1
			case 4: // 1-bit MSB/sign flip (shows catastrophic energy blowup in i32/i16!)
				j1 := int(hl.holo_rng_u64(&rng) & 1023)
				acc_c[j1] = i32(u32(acc_c[j1]) ~ 0x8000_0000)
				j2 := int(hl.holo_rng_u64(&rng) % hl.HOLO_PAY_DIM)
				sdm_c.payload[b64[qi]][j2] = i16(u16(sdm_c.payload[b64[qi]][j2]) ~ 0x8000)
				hop_c.vals[qi][0] ~= (u64(1) << 63)
			case 5: // 64-bit random burst
				for _ in 0 ..< 64 {
					j1 := int(hl.holo_rng_u64(&rng) & 1023)
					acc_c[j1] ~= i32(u32(1) << uint(hl.holo_rng_u64(&rng) & 15))
					j2 := int(hl.holo_rng_u64(&rng) % hl.HOLO_PAY_DIM)
					sdm_c.payload[b64[qi]][j2] ~= i16(u16(1) << uint(hl.holo_rng_u64(&rng) & 11))
					hop_c.vals[qi][int(hl.holo_rng_u64(&rng) & 15)] ~= u64(1) << uint(hl.holo_rng_u64(&rng) & 63)
				}
			case 6: // 256-bit random burst
				for _ in 0 ..< 256 {
					j1 := int(hl.holo_rng_u64(&rng) & 1023)
					acc_c[j1] ~= i32(u32(1) << uint(hl.holo_rng_u64(&rng) & 15))
					j2 := int(hl.holo_rng_u64(&rng) % hl.HOLO_PAY_DIM)
					sdm_c.payload[b64[qi]][j2] ~= i16(u16(1) << uint(hl.holo_rng_u64(&rng) & 11))
					hop_c.vals[qi][int(hl.holo_rng_u64(&rng) & 15)] ~= u64(1) << uint(hl.holo_rng_u64(&rng) & 63)
				}
			}
			if adm, bi := ch_query_i32(acc_c[:], k64[qi], cb, 18); adm && bi == vid64[qi] { tr.i32_ok += 1 }
			if adm, bi, _, _ := hl.holo_sdm16_query(&sdm_c, k64[qi], cb, 18); adm && bi == vid64[qi] { tr.sdm_ok += 1 }
			uh_t: [hl.HOLO_DIM]i32
			if ah, _ := hl.holo_hop_query(&hop_c, k64[qi], 6, 220, uh_t[:]); ah {
				if hbi, _, _ := hl.holo_cleanup_i32_top1(uh_t[:], cb); hbi == vid64[qi] { tr.hop_ok += 1 }
			}
			hl.holo_hop_destroy(&hop_c)
		}
		root = ch_chain(root, u64(zi), u64(tr.cold_detected << 16 | tr.sdm_ok), u64(tr.i32_ok << 16 | tr.hop_ok))
	}

	// ========================================================================
	// B5: OVERWRITE, GHOST & HISTORY AUDIT (N=32, overwrite 8 keys; age=0 & age=10)
	// ========================================================================
	modes := [2]string{"age0_fresh", "age10_decayed"}
	for mi in 0 ..< 2 {
		ov := &res.ov_rows[mi]
		ov.age_mode = modes[mi]
		ov.ov_trials = 8
		ov.unt_trials = 24
		ko: [32]hl.Holo_Vec; bo: [32]int; vo_old: [32]int; vo_new: [8]int; tmp_vs: [32]hl.Holo_Vec
		ch_gen_had_pairs(&rng, &had, cb[:256], ko[:], bo[:], vo_old[:], tmp_vs[:])
		// Actually populate exact cb[:256] values cleanly!
		acc_o: [hl.HOLO_DIM]i32
		sdm_o: hl.Holo_SDM16; hl.holo_sdm16_init(&sdm_o)
		hop_o: hl.Holo_Hopfield; defer hl.holo_hop_destroy(&hop_o)
		ov_recs := make([]mn.A006_V2_Record, 40); defer delete(ov_recs)
		dec_w := mi == 1
		for i in 0 ..< 32 {
			v := cb[vo_old[i]]
			if dec_w {
				hl.holo_decay_mulshift_i32(acc_o[:], 61440)
				hl.holo_sdm16_store(&sdm_o, bo[i], ko[i], v, 32, 4)
			} else {
				hl.holo_sdm16_store(&sdm_o, bo[i], ko[i], v, 32, 0)
			}
			p := hl.holo_bind_gf2(ko[i], v)
			hl.holo_add_hv_i32(acc_o[:], p[:], 1024)
			_, _, _ = hl.holo_hop_upsert(&hop_o, ko[i], v, 768)
			ch_pack_pair_record(&ov_recs[i], u64(i), u16(bo[i]), ko[i], v)
		}
		for i in 0 ..< 8 {
			nv := (vo_old[i] + 1 + int(hl.holo_rng_u64(&rng) % 255)) % 256
			vo_new[i] = nv
			vnew := cb[nv]
			_, _, _ = hl.holo_projected_delta_overwrite(acc_o[:], ko[i], vnew, cb[:256], 1024, 16)
			hl.holo_sdm16_store(&sdm_o, bo[i], ko[i], vnew, 32, 0) // blind append (no exact delete in SDM16!)
			_, _, _ = hl.holo_hop_upsert(&hop_o, ko[i], vnew, 768)
			ch_pack_pair_record(&ov_recs[32 + i], u64(32 + i), u16(bo[i]), ko[i], vnew)
		}
		diro := fmt.tprintf("%s\\b5_ov_%d", work_dir, mi)
		_ = ch_cold_write_records(diro, ov_recs)
		ro: mn.A007_Paged_Reader
		_ = mn.a007_paged_open(&ro, diro, 4, .Buffered_OS_Cached, context.allocator)
		defer mn.a007_paged_close(&ro)
		sco: [40]mn.A006_V2_Record

		// Check if Cold-H retained BOTH old and new records for overwritten key 0 (auditability!)
		rcnt, _, _, _ := mn.a007_paged_collect_cluster(&ro, 1, u16(bo[0]), max(u64), sco[:])
		saw_old := false; saw_new := false
		for j in 0 ..< rcnt {
			rk, rv, rok := ch_unpack_pair_record(&sco[j])
			if rok && hl.holo_vec_eq(rk, ko[0]) {
				if hl.holo_vec_eq(rv, cb[vo_old[0]]) { saw_old = true }
				if hl.holo_vec_eq(rv, cb[vo_new[0]]) { saw_new = true }
			}
		}
		ov.cold_hist = saw_old && saw_new

		ub: [hl.HOLO_DIM]i32
		for i in 0 ..< 8 {
			f, rv, _, _, _, e := ch_cold_query(&ro, u16(bo[i]), ko[i], true, 1024, sco[:])
			if e == .None && f && hl.holo_vec_eq(rv, cb[vo_new[i]]) { ov.cold_new_ok += 1 }
			if e == .None && f && hl.holo_vec_eq(rv, cb[vo_old[i]]) { ov.cold_ghost += 1 }
			if ah, _ := hl.holo_hop_query(&hop_o, ko[i], 6, 220, ub[:]); ah {
				hbi, _, _ := hl.holo_cleanup_i32_top1(ub[:], cb[:256])
				if hbi == vo_new[i] { ov.hop_new_ok += 1 }
				if hbi == vo_old[i] { ov.hop_ghost += 1 }
			}
			_, sbi, _, _ := hl.holo_sdm16_query(&sdm_o, ko[i], cb[:256], 0)
			if sbi == vo_new[i] { ov.sdm_new_ok += 1 }
			if sbi == vo_old[i] { ov.sdm_ghost += 1 }
			hl.holo_unbind_i32_gf2(acc_o[:], ko[i], ub[:])
			ibi, _, _ := hl.holo_cleanup_i32_top1(ub[:], cb[:256])
			if ibi == vo_new[i] { ov.i32_new_ok += 1 }
			if ibi == vo_old[i] { ov.i32_ghost += 1 }
			oldv := cb[vo_old[i]]
			gd := hl.holo_dot_i32_hv_gf2(ub[:], oldv[:])
			ov.i32_ghost_d += -gd if gd < 0 else gd
		}
		for i in 8 ..< 32 {
			f, rv, _, _, _, e := ch_cold_query(&ro, u16(bo[i]), ko[i], true, 1024, sco[:])
			if e == .None && f && hl.holo_vec_eq(rv, cb[vo_old[i]]) { ov.cold_unt_ok += 1 }
			if ah, _ := hl.holo_hop_query(&hop_o, ko[i], 6, 220, ub[:]); ah {
				if hbi, _, _ := hl.holo_cleanup_i32_top1(ub[:], cb[:256]); hbi == vo_old[i] { ov.hop_unt_ok += 1 }
			}
			if _, sbi, _, _ := hl.holo_sdm16_query(&sdm_o, ko[i], cb[:256], 0); sbi == vo_old[i] { ov.sdm_unt_ok += 1 }
			hl.holo_unbind_i32_gf2(acc_o[:], ko[i], ub[:])
			if ibi, _, _ := hl.holo_cleanup_i32_top1(ub[:], cb[:256]); ibi == vo_old[i] { ov.i32_unt_ok += 1 }
		}
	}

	// ========================================================================
	// B6: TEMPORAL STRESS 1,024 WRITES (flat RAM vs linear disk!)
	// ========================================================================
	T_W :: 1024
	kt := make([]hl.Holo_Vec, T_W); defer delete(kt)
	bt := make([]int, T_W); defer delete(bt)
	vt_id := make([]int, T_W); defer delete(vt_id)
	vt := make([]hl.Holo_Vec, T_W); defer delete(vt)
	ch_gen_had_pairs(&rng, &had, cb, kt, bt, vt_id, vt)

	acc_t: [hl.HOLO_DIM]i32
	sdm_t: hl.Holo_SDM16; hl.holo_sdm16_init(&sdm_t)
	hop_t: hl.Holo_Hopfield; defer hl.holo_hop_destroy(&hop_t)
	t_recs := make([]mn.A006_V2_Record, T_W); defer delete(t_recs)
	for i in 0 ..< T_W {
		hl.holo_decay_vdc_i32(acc_t[:], u32(i), 6)
		p := hl.holo_bind_gf2(kt[i], vt[i])
		hl.holo_add_hv_i32(acc_t[:], p[:], 32)
		hl.holo_sdm16_store(&sdm_t, bt[i], kt[i], vt[i], 32, 6)
		hl.holo_hop_append(&hop_t, kt[i], vt[i])
	}
	ch_build_bucketed_records(kt, vt, bt, t_recs)
	dirt := fmt.tprintf("%s\\b6_1024", work_dir)
	cst_t := ch_cold_write_records(dirt, t_recs)
	rt2: mn.A007_Paged_Reader
	_ = mn.a007_paged_open(&rt2, dirt, 4, .Buffered_OS_Cached, context.allocator)
	defer mn.a007_paged_close(&rt2)
	sct := make([]mn.A006_V2_Record, T_W); defer delete(sct)

	res.temporal.total_writes = T_W
	res.temporal.i32_bytes = size_of(acc_t)
	res.temporal.sdm_bytes = size_of(sdm_t)
	res.temporal.hop_bytes = u64(len(hop_t.keys)) * 256
	res.temporal.cold_disk_bytes = cst_t.total_disk_bytes
	res.temporal.cold_floor_bytes = cst_t.packed_floor_bytes
	res.temporal.cold_chunks = cst_t.chunk_count
	res.temporal.cold_reopen_bytes = rt2.telemetry.reopen_payload_bytes

	lags := [6]int{8, 32, 64, 128, 256, 512}
	for li in 0 ..< 6 {
		lr := &res.temporal.lags[li]
		lr.lag = lags[li]
		idx := T_W - 1 - lags[li]
		if adm, bi := ch_query_i32(acc_t[:], kt[idx], cb, 18); adm && bi == vt_id[idx] { lr.i32_ok = 1 }
		if adm, bi, _, _ := hl.holo_sdm16_query(&sdm_t, kt[idx], cb, 18); adm && bi == vt_id[idx] { lr.sdm_ok = 1 }
		uh_l: [hl.HOLO_DIM]i32
		if ah, _ := hl.holo_hop_query(&hop_t, kt[idx], 6, 220, uh_l[:]); ah {
			if hbi, _, _ := hl.holo_cleanup_i32_top1(uh_l[:], cb); hbi == vt_id[idx] { lr.hop_ok = 1 }
		}
		f, rv, _, crl, csl, e := ch_cold_query(&rt2, u16(bt[idx]), kt[idx], true, 1024, sct)
		lr.cold_chunks_read = crl
		lr.cold_chunks_skip = csl
		if e == .None && f && hl.holo_vec_eq(rv, vt[idx]) { lr.cold_ok = 1 }
	}

	// ========================================================================
	// B7: WALL LATENCY & I/O (written to separate timing sidecar JSON!)
	// ========================================================================
	N_L :: 256
	kl: [N_L]hl.Holo_Vec; bl: [N_L]int; vl_id: [N_L]int; vl: [N_L]hl.Holo_Vec
	ch_gen_had_pairs(&rng, &had, cb, kl[:], bl[:], vl_id[:], vl[:])
	rl_recs: [N_L]mn.A006_V2_Record
	ch_build_bucketed_records(kl[:], vl[:], bl[:], rl_recs[:])
	dirl := fmt.tprintf("%s\\b7_lat", work_dir)

	t0 := time.now()
	_ = ch_cold_write_records(dirl, rl_recs[:])
	res.timing.cold_write_us = i64(time.duration_nanoseconds(time.since(t0))) / 1000

	t0 = time.now()
	rl_nc: mn.A007_Paged_Reader
	_ = mn.a007_paged_open(&rl_nc, dirl, 0, .Buffered_OS_Cached, context.allocator)
	res.timing.cold_reopen_us = i64(time.duration_nanoseconds(time.since(t0))) / 1000
	defer mn.a007_paged_close(&rl_nc)
	scl: [N_L]mn.A006_V2_Record
	t0 = time.now()
	for qi in 0 ..< N_L {
		_, _, _, _, _, _ = ch_cold_query(&rl_nc, u16(bl[qi]), kl[qi], true, 1024, scl[:])
	}
	res.timing.cold_q_nocache_us = i64(time.duration_nanoseconds(time.since(t0))) / 1000
	res.timing.cold_q_nocache_rd = rl_nc.telemetry.query_logical_bytes

	rl_lru: mn.A007_Paged_Reader
	_ = mn.a007_paged_open(&rl_lru, dirl, 32, .Buffered_OS_Cached, context.allocator)
	defer mn.a007_paged_close(&rl_lru)
	t0 = time.now()
	for qi in 0 ..< N_L {
		_, _, _, _, _, _ = ch_cold_query(&rl_lru, u16(bl[qi]), kl[qi], true, 1024, scl[:])
	}
	res.timing.cold_q_lru32_us = i64(time.duration_nanoseconds(time.since(t0))) / 1000
	res.timing.cold_q_lru32_hits = rl_lru.telemetry.cache_hits

	acc_l: [hl.HOLO_DIM]i32
	t0 = time.now()
	for i in 0 ..< N_L {
		p := hl.holo_bind_gf2(kl[i], vl[i]); hl.holo_add_hv_i32(acc_l[:], p[:], 1)
	}
	res.timing.i32_write_us = i64(time.duration_nanoseconds(time.since(t0))) / 1000
	t0 = time.now()
	for qi in 0 ..< N_L { _, _ = ch_query_i32(acc_l[:], kl[qi], cb, 18) }
	res.timing.i32_q_us = i64(time.duration_nanoseconds(time.since(t0))) / 1000

	sdm_l: hl.Holo_SDM16; hl.holo_sdm16_init(&sdm_l)
	t0 = time.now()
	for i in 0 ..< N_L { hl.holo_sdm16_store(&sdm_l, bl[i], kl[i], vl[i], 1, 0) }
	res.timing.sdm_write_us = i64(time.duration_nanoseconds(time.since(t0))) / 1000
	t0 = time.now()
	for qi in 0 ..< N_L { _, _, _, _ = hl.holo_sdm16_query(&sdm_l, kl[qi], cb, 18) }
	res.timing.sdm_q_us = i64(time.duration_nanoseconds(time.since(t0))) / 1000

	hop_l: hl.Holo_Hopfield; defer hl.holo_hop_destroy(&hop_l)
	t0 = time.now()
	for i in 0 ..< N_L { hl.holo_hop_append(&hop_l, kl[i], vl[i]) }
	res.timing.hop_write_us = i64(time.duration_nanoseconds(time.since(t0))) / 1000
	uh_lt: [hl.HOLO_DIM]i32
	t0 = time.now()
	for qi in 0 ..< N_L { _, _ = hl.holo_hop_query(&hop_l, kl[qi], 6, 220, uh_lt[:]) }
	res.timing.hop_q_us = i64(time.duration_nanoseconds(time.since(t0))) / 1000
	res.timing.n = N_L
	res.timing.queries = N_L

	res.origin_root = root
	res.receipt = ColdH_vs_Holo_Receipt_64{
		magic_ver     = CH_MAGIC,
		cold_n256_ok  = u32(res.cap_rows[5].cold_bkt_ok),
		sdm_n256_ok   = u32(res.cap_rows[5].sdm_ok),
		i32_n256_ok   = u32(res.cap_rows[5].i32_ok),
		hop_n256_ok   = u32(res.cap_rows[5].hop_ok),
		cold_tamper   = u32(res.tamper_rows[2].cold_detected),
		holo_tamper   = u32(res.tamper_rows[2].sdm_detected),
		cold_bytes256 = res.cap_rows[5].cold_bkt_disk_bytes,
		sdm_bytes256  = res.cap_rows[5].sdm_bytes,
		origin_root   = root,
	}
	return
}
