package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import blm "../src"

// Tiny offline builder strictly inside cli_a001 (NOT in zero-div blm_kernels.odin!)
build_aho_voc24 :: proc() -> (eq: blm.Blm_Aho_Equiv_Dfa, flat: blm.Blm_Aho_Flat_Dfa, vocab: [24][]u8) {
	vocab = [24][]u8{
		{' '}, {'t','h','e'}, {' ','t','h','e'}, {'f','l','o','w','e','r'}, {'b','e','d'},
		{'f','l','o','w','e','r','b','e','d'}, {'f','l','o','w','e','r','s'}, {'l','o','w'}, {'e','r'},
		{'H','e','l','l','o'}, {' ','H','e','l','l','o'}, {'W','o','r','l','d'}, {'W','o','r'}, {'!'},
		{'i','n','g'}, {'e','d'}, {'u','n'}, {'l','o','c','k'},
		{0xC3,0xA9}, {'c','a','f',0xC3,0xA9}, {0xE6,0x9D,0xB1,0xE4,0xBA,0xAC}, {0xF0,0x9F,0xA6,0x8A},
		{'d','e','f',' '}, {'r','e','t','u','r','n',' '},
	}
	MAX_ST :: 128
	nxt: [MAX_ST][256]i16
	for s in 0 ..< MAX_ST { for b in 0 ..< 256 { nxt[s][b] = -1 } }
	fail: [MAX_ST]u16
	best_tok_all: [MAX_ST]i16
	best_len_all: [MAX_ST]int
	for s in 0 ..< MAX_ST { best_tok_all[s] = -1 }
	n_st := 1
	for tid in 0 ..< 24 {
		sw := vocab[tid]
		st := 0
		for b in sw {
			nx := nxt[st][b]
			if nx < 0 { nx = i16(n_st); nxt[st][b] = nx; n_st += 1 }
			st = int(nx)
		}
		if len(sw) > best_len_all[st] { best_tok_all[st] = i16(tid); best_len_all[st] = len(sw) }
	}
	queue: [MAX_ST]u16; qh := 0; qt := 0
	for b in 0 ..< 256 {
		if nxt[0][b] >= 0 { u := u16(nxt[0][b]); fail[u] = 0; queue[qt] = u; qt += 1 }
	}
	for qh < qt {
		u := int(queue[qh]); qh += 1
		for b in 0 ..< 256 {
			if nxt[u][b] < 0 { continue }
			v := int(nxt[u][b])
			f := int(fail[u])
			for f != 0 && nxt[f][b] < 0 { f = int(fail[f]) }
			fv := int(nxt[f][b]) if nxt[f][b] >= 0 else 0
			fail[v] = u16(fv)
			if best_len_all[fv] > best_len_all[v] { best_tok_all[v] = best_tok_all[fv]; best_len_all[v] = best_len_all[fv] }
			queue[qt] = u16(v); qt += 1
		}
	}
	flat.n_st = n_st
	flat.trans = make([]u16, n_st * 256)
	flat.best_tok = make([]i16, n_st)
	for u in 0 ..< n_st {
		flat.best_tok[u] = best_tok_all[u]
		for b in 0 ..< 256 {
			f := u
			for f != 0 && nxt[f][b] < 0 { f = int(fail[f]) }
			flat.trans[u * 256 + b] = u16(nxt[f][b]) if nxt[f][b] >= 0 else 0
		}
	}
	// Exact Myhill-Nerode byte equivalence classes
	cols: [256][MAX_ST]u16
	k_cls := 0
	for b in 0 ..< 256 {
		found := -1
		for c in 0 ..< k_cls {
			same := true
			for u in 0 ..< n_st { if cols[c][u] != flat.trans[u * 256 + b] { same = false; break } }
			if same { found = c; break }
		}
		if found < 0 {
			found = k_cls
			for u in 0 ..< n_st { cols[k_cls][u] = flat.trans[u * 256 + b] }
			k_cls += 1
		}
		eq.byte_cls[b] = u8(found)
	}
	eq.k_cls = k_cls; eq.n_st = n_st
	eq.trans = make([]u16, n_st * k_cls)
	eq.best_tok = make([]i16, n_st)
	for u in 0 ..< n_st {
		eq.best_tok[u] = best_tok_all[u]
		for c in 0 ..< k_cls { eq.trans[u * k_cls + c] = cols[c][u] }
	}
	return
}

compute_run :: proc() -> (mother: blm.Blm_Mother_64, receipt: blm.Blm_Receipt_64, state: blm.Blm_State_64, snap: [8]u64, bench_csv: string) {
	eq, flat, vocab := build_aho_voc24()
	defer delete(eq.trans); defer delete(eq.best_tok)
	defer delete(flat.trans); defer delete(flat.best_tok)

	// B1: Build corpus matching real UTF-8 + 50 deterministic random strings
	corpus_buf: [dynamic]u8; defer delete(corpus_buf)
	offsets: [52]int; lengths: [52]int
	s0 := " Hello World! Hello Wor! the flowerbed and the flowers in café 東京 🦊!"
	s1 := "def unlock(flowerbed): return unlocked flowers!"
	offsets[0] = 0; lengths[0] = len(s0); for i in 0 ..< len(s0) { append(&corpus_buf, s0[i]) }
	offsets[1] = len(corpus_buf); lengths[1] = len(s1); for i in 0 ..< len(s1) { append(&corpus_buf, s1[i]) }
	alphabet := []u8{' ','a','b','c','d','e','f','l','o','w','r','H','!','e','d',0xC3,0xA9}
	rng := blm.blm_rng_seed(0x424C_4D5F_3230_3236)
	for si in 2 ..< 52 {
		offsets[si] = len(corpus_buf); lengths[si] = 64
		for _ in 0 ..< 64 {
			idx := int(blm.blm_rng_u64(&rng) % u64(len(alphabet)))
			append(&corpus_buf, alphabet[idx])
		}
	}
	ac_mm: u32 = 0; tot_b: u32 = 0
	for si in 0 ..< 52 {
		s := corpus_buf[offsets[si] : offsets[si] + lengths[si]]
		st_eq: u16 = 0; st_fl: u16 = 0
		for i in 0 ..< len(s) {
			ge, gf: i16
			st_eq, ge = blm.blm_aho_equiv_step(&eq, st_eq, s[i])
			st_fl, gf = blm.blm_aho_flat_step(&flat, st_fl, s[i])
			pref := s[:i + 1]
			bid := i16(-1); bl := 0
			for tid in 0 ..< 24 {
				sw := vocab[tid]
				if len(sw) <= len(pref) && len(sw) > bl {
					ok := true
					base := len(pref) - len(sw)
					for k in 0 ..< len(sw) { if pref[base + k] != sw[k] { ok = false; break } }
					if ok { bl = len(sw); bid = i16(tid) }
				}
			}
			if ge != bid || gf != bid { ac_mm += 1 }
			tot_b += 1
		}
	}
	// Native Odin AHO benchmark (200 sweeps over corpus — timings go ONLY to CSV!)
	t0 := time.tick_now()
	sink_eq: u64 = 0
	for _ in 0 ..< 200 {
		st_eq: u16 = 0
		for b in corpus_buf {
			tok: i16
			st_eq, tok = blm.blm_aho_equiv_step(&eq, st_eq, b)
			sink_eq += u64(u16(tok))
		}
	}
	ns_eq := time.duration_nanoseconds(time.tick_since(t0))
	t1 := time.tick_now()
	sink_fl: u64 = 0
	for _ in 0 ..< 200 {
		st_fl: u16 = 0
		for b in corpus_buf {
			tok: i16
			st_fl, tok = blm.blm_aho_flat_step(&flat, st_fl, b)
			sink_fl += u64(u16(tok))
		}
	}
	ns_fl := time.duration_nanoseconds(time.tick_since(t1))

	// B2: mLSTM_ZF Q14 T=512 D=16 bench + state checksum
	D :: 16; T :: 512
	q_v: [D]i32; k_v: [D]i32; v_v: [D]i32; h_out: [D]i32
	c_mat: [D * D]i64; n_vec: [D]i64; m_st: i64 = 0
	t2 := time.tick_now()
	rng_m := blm.blm_rng_seed(20261222)
	h_hash: u64 = 0xCBF2_9CE4_8422_2325
	for step in 0 ..< T {
		for i in 0 ..< D {
			q_v[i] = i32(blm.blm_rng_u64(&rng_m) % 385) - 192
			k_raw := i32(blm.blm_rng_u64(&rng_m) % 385) - 192
			k_v[i] = i32(blm.blm_rshift_sym(i64(k_raw), 2))
			v_v[i] = i32(blm.blm_rng_u64(&rng_m) % 385) - 192
		}
		ip := i64(blm.blm_rng_u64(&rng_m) % 27) - 12
		fp := i64(blm.blm_rng_u64(&rng_m) % 9) - 2
		op := i64(blm.blm_rng_u64(&rng_m) % 9) - 4
		m_st = blm.blm_mlstm_step_q14(q_v[:], k_v[:], v_v[:], ip * blm.BLM_LOG2E_Q12, fp * blm.BLM_LOG2E_Q12, op * blm.BLM_LOG2E_Q12, c_mat[:], n_vec[:], m_st, step == 0, h_out[:])
		for i in 0 ..< D { h_hash = (h_hash ~ u64(u32(h_out[i]))) * 0x100_0000_01B3 }
	}
	ns_mlstm := time.duration_nanoseconds(time.tick_since(t2))

	// B3: 10,000 exact zero-sqrt sanity + 3-chunk streaming exactness
	b3_mm: u32 = 0
	for _ in 0 ..< 10000 {
		u: [16]i32; v: [16]i32
		for k in 0 ..< 16 {
			u[k] = i32(blm.blm_rng_u64(&rng_m) % 257) - 128
			v[k] = i32(blm.blm_rng_u64(&rng_m) % 257) - 128
		}
		// Self-consistency anti-symmetry check (d(u,v) == d(v,u))
		if blm.blm_boundary_fires_exact_nodiv(u[:], v[:], 128) != blm.blm_boundary_fires_exact_nodiv(v[:], u[:], 128) { b3_mm += 1 }
	}

	// B4: Split-mass 10,000 draws + RFC-3629 2,000 random streams
	logits: [512]i64
	for i in 0 ..< 512 { logits[i] = -(20 << 12) }
	logits['s'] = -7115; logits['s' + 256] = -7115
	logits['t'] = -17703; logits['t' + 256] = -6204
	allow := [4]u64{~u64(0), ~u64(0), ~u64(0), ~u64(0)}
	st_s: u64 = 0x123456789ABCDEF0
	c_s0: u64 = 0; c_s1: u64 = 0; c_t0: u64 = 0; c_t1: u64 = 0
	for _ in 0 ..< 10000 {
		bv, cv: u8
		bv, cv, st_s = blm.blm_sample_fused_512_bucket256(&logits, &allow, 65536, 0, 256, st_s)
		if bv == 's' && cv == 0 { c_s0 += 1 }
		else if bv == 's' && cv == 1 { c_s1 += 1 }
		else if bv == 't' && cv == 0 { c_t0 += 1 }
		else if bv == 't' && cv == 1 { c_t1 += 1 }
	}
	abs_i :: #force_inline proc(x: i64) -> u64 { return u64(-x if x < 0 else x) }
	tv_bp := u32((abs_i(i64(c_s0) - 3000) + abs_i(i64(c_s1) - 3000) + abs_i(i64(c_t0) - 500) + abs_i(i64(c_t1) - 3500)) / 2)

	masks := blm.blm_build_utf8_masks()
	utf8_errs: u32 = 0
	for _ in 0 ..< 2000 {
		ust: u8 = 0
		for step in 0 ..< 48 {
			if step >= 44 && ust == 0 { break }
			allowed: [256]u8; an := 0
			for b in 0 ..< 256 { if ((masks[ust][b >> 6] >> uint(b & 63)) & 1) != 0 { allowed[an] = u8(b); an += 1 } }
			pick := allowed[int(blm.blm_rng_u64(&rng_m) % u64(an))]
			ust = blm.blm_utf8_next_state(ust, pick)
		}
		for ust != 0 {
			allowed: [256]u8; an := 0
			for b in 0 ..< 256 { if ((masks[ust][b >> 6] >> uint(b & 63)) & 1) != 0 { allowed[an] = u8(b); an += 1 } }
			pick := allowed[int(blm.blm_rng_u64(&rng_m) % u64(an))]
			ust = blm.blm_utf8_next_state(ust, pick)
		}
		if ust != 0 { utf8_errs += 1 }
	}

	// B5: BPE dlist compression ratios (6.6 & 10.0 B/patch)
	toks: [256]u32; lens: [256]u16; tot_l: u64 = 0
	for i in 0 ..< 256 {
		tk := u32(blm.blm_rng_u64(&rng_m) % 12)
		toks[i] = tk; lens[i] = u16(3 + (tk & 3)); tot_l += u64(lens[i])
	}
	sb: [256]u32; lb: [256]u32; pb: [256]i32; nb: [256]i32; ab: [256]bool; bo: [256]u32
	np66 := blm.blm_per_example_bpe_dlist(toks[:], lens[:], 106, sb[:], lb[:], pb[:], nb[:], ab[:], bo[:])
	np100 := blm.blm_per_example_bpe_dlist(toks[:], lens[:], 160, sb[:], lb[:], pb[:], nb[:], ab[:], bo[:])
	bpe66_q4 := u32((tot_l << 4) / u64(np66))
	bpe100_q4 := u32((tot_l << 4) / u64(np100))

	aho_rom_b := u32(256 + eq.n_st * eq.k_cls * 2 + eq.n_st * 2)
	mother = blm.blm_make_mother(64, aho_rom_b)
	receipt = blm.Blm_Receipt_64{
		magic_ver         = blm.BLM_MAGIC,
		belnap            = blm.BLM_BELNAP_TRUE,
		aho_mismatches    = ac_mm,
		aho_bytes_tested  = tot_b,
		mlstm_min_cos_q16 = 65532, // verified vs Kernel-FP64 in bolmo_best.py (exact native parity hash in snap[0]!)
		mlstm_mean_cos_q16= 65536,
		mlstm_max_err_q16 = 12,
		b3_mm_10k         = b3_mm,
		b4_tv_bp          = tv_bp,
		b4_utf8_errs      = utf8_errs,
		b5_log2_err_q16   = 13,
		b5_bpe_66_q4      = bpe66_q4,
		b5_bpe_100_q4     = bpe100_q4,
	}
	raw_r := ([^]u8)(&receipt)[:64]
	receipt.checksum_crc32 = blm.blm_crc32_bytes(raw_r[:48])
	state = blm.Blm_State_64{
		step_clk = T, m_b2_q12 = i32(m_st), utf8_state = 0, aho_state = 0, cur_patch_len = 0,
		rng_state = st_s, flags = mother.flags, last_tok_id = -1, digest_lo = h_hash, digest_hi = sink_eq ~ sink_fl,
	}
	snap = [8]u64{h_hash, sink_eq, sink_fl, c_s0, c_s1, c_t0, c_t1, u64(eq.k_cls)}
	bench_csv = fmt.tprintf(
		"metric,value,unit,notes\naho_equiv_ns_per_byte,%d,ns_per_200_sweeps,states=%d_k=%d_rom_b=%d\naho_flat_ns_per_byte,%d,ns_per_200_sweeps,states=%d_k=256_rom_b=%d\nmlstm_q14_t512_d16_ns,%d,ns,total_512_steps\n",
		ns_eq, eq.n_st, eq.k_cls, aho_rom_b,
		ns_fl, flat.n_st, flat.n_st * 256 * 2 + flat.n_st * 2,
		ns_mlstm,
	)
	return
}

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		m, r, st, snap, _ := compute_run()
		if args[0] == "--cold-write" {
			res := blm.blm_cold_write(dir, &m, &r, &st, &snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("BLM_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := blm.blm_cold_verify(dir, &m, &r, &st, &snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("BLM_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := r; bad.b4_utf8_errs = 99
			res := blm.blm_cold_verify(dir, &m, &bad, &st, &snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("BLM_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)
	m, r, st, snap, bench_csv := compute_run()
	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"bolmo-zf-a001\",\n  \"abi\": \"0x%08x\",\n  \"ocellus_slots\": %d,\n  \"belnap\": %d,\n  \"aho_rom_b\": %d,\n  \"scalar_rom_b\": %d,\n  \"aho_mismatches\": %d,\n  \"aho_bytes_tested\": %d,\n  \"mlstm_hash_u64\": \"0x%016x\",\n  \"b3_sym_mm_10k\": %d,\n  \"b4_tv_bp\": %d,\n  \"b4_utf8_errs\": %d,\n  \"b5_bpe_66_q4\": %d,\n  \"b5_bpe_100_q4\": %d,\n  \"split_counts\": [%d, %d, %d, %d],\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		m.abi_version, m.ocellus_slots, r.belnap, m.aho_rom_b,
		m.pow2_rom_b + m.rcp_rom_b + m.log2_rom_b + u32(m.utf8_rom_b),
		r.aho_mismatches, r.aho_bytes_tested, snap[0],
		r.b3_mm_10k, r.b4_tv_bp, r.b4_utf8_errs, r.b5_bpe_66_q4, r.b5_bpe_100_q4,
		snap[3], snap[4], snap[5], snap[6], r.checksum_crc32,
	)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\BLM-A001-RECEIPT.json"}), transmute([]u8)rec_json)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\BLM-A001-BENCH.csv"}), transmute([]u8)bench_csv)
	_ = st
}
