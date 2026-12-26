package main

import "core:fmt"
import "core:math/bits"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"
import r4 "../src"
import pal "../../../../palindromia/src"
import lst "../../../../liquid_transducer-a003/src"

DEFAULT_OUT_DIR :: "C:\\orraea-odin-target\\pantheon\\runs\\r4-a001"

append_rec :: proc(buf: ^[dynamic]u8, ch: ^r4.R4_Chain, rec: ^r4.R4_Receipt_64) {
	r4.r4_receipt_seal(ch, rec)
	bytes := transmute([64]u8)rec^
	append(buf, ..bytes[:])
}

pct_ns :: proc(s: []i64, pct: int) -> i64 {
	if len(s) == 0 { return 0 }
	idx := (len(s) * pct) / 100
	if idx >= len(s) { idx = len(s) - 1 }
	return s[idx]
}

// Find a wt-6 BCH64 codeword that flips at least 1 data bit (so unpacked Planes truly changes!).
find_wt6_data :: proc(codec: ^r4.R4_Bch_Codec, rng: ^r4.R4_Rng) -> u64 {
	data_mask := ~codec.piv_mask
	for _ in 0 ..< 1024 {
		cw := r4.r4_find_wt6_codeword(codec, rng)
		if cw != 0 && (cw & data_mask) != 0 { return cw }
	}
	return r4.r4_find_wt6_codeword(codec, rng)
}

// Find a wt-4 error whose blind BCH64 miscorrection flips at least 1 data bit.
find_wt4_data :: proc(codec: ^r4.R4_Bch_Codec, rng: ^r4.R4_Rng) -> u64 {
	cw := find_wt6_data(codec, rng)
	m := cw
	b0 := bits.count_trailing_zeros(m); m &= m - 1
	b1 := bits.count_trailing_zeros(m)
	return cw & ~((u64(1) << b0) | (u64(1) << b1))
}

// Flip `n` distinct bit positions across blocks 0..4 (for clean 1b/2b/6-scattered tests).
flip_block_bits :: proc(blks: ^[6]u64, blk: int, k: int, rng: ^r4.R4_Rng) {
	used: u64 = 0
	for _ in 0 ..< k {
		b := r4.r4_rng_below(rng, 64)
		for (used & (u64(1) << b)) != 0 { b = (b + 1) & 63 }
		used |= u64(1) << b
	}
	blks[blk] ~= used
}

main :: proc() {
	args := os.args[1:]
	if len(args) >= 2 && args[0] == "--verify-snapshot" {
		ok, root, count := r4.r4_verify_chain_file(args[1])
		if !ok {
			fmt.eprintf("SNAPSHOT_VERIFY_FAIL path=%s count=%d root=0x%016x\n", args[1], count, root)
			os.exit(4)
		}
		fmt.printf("SNAPSHOT_VERIFY_OK path=%s count=%d root=0x%016x\n", args[1], count, root)
		os.exit(0)
	}

	out_dir := DEFAULT_OUT_DIR
	for i := 0; i + 1 < len(args); i += 1 {
		if args[i] == "--out-dir" { out_dir = args[i + 1] }
	}
	_ = os.make_directory(out_dir)

	codec: r4.R4_Bch_Codec
	r4.r4_bch_codec_init(&codec)

	// Caller-owned 402 KiB Palindromia codebook (allocated ONCE in CLI setup)
	book := make([]pal.Planes, pal.ORIGIN_COUNT)
	defer delete(book)
	book_ok := pal.build_codebook(book, .FEISTEL2X2, 16)
	if !book_ok {
		fmt.eprintf("CODEBOOK_BUILD_FAIL\n")
		os.exit(2)
	}

	ch := r4.R4_Chain{root = r4.R4_ORIGIN}
	recs: [dynamic]u8
	defer delete(recs)

	// =========================================================================
	// R4-G1 · Mutual Custody Rescue (200 trials x 7 attack profiles)
	// =========================================================================
	G1_TRIALS :: 200
	prof_names := [7]string{
		"clean", "flip_1b", "flip_2b_1blk", "flip_6b_scattered",
		"wt4_miscorrect", "wt6_silent_bypass", "wt6_6blk_36flips",
	}
	pld_silent: [7]int
	c_exact:    [7]int
	c_caught:   [7]int
	c_silent:   [7]int
	c_esc:      [7]int
	d_exact:    [7]int
	d_drop:     [7]int
	d_silent:   [7]int
	d_max_dist: [7]u16

	rng_g1 := r4.R4_Rng{0x4100_2026_1224}
	for pf in 0 ..< 7 {
		for _ in 0 ..< G1_TRIALS {
			pkt := r4.r4_rng_below(&rng_g1, 8192)
			blks, _ := r4.r4_encode_packet(&codec, pkt)
			switch pf {
			case 0: // clean
			case 1: flip_block_bits(&blks, int(r4.r4_rng_below(&rng_g1, 5)), 1, &rng_g1)
			case 2: flip_block_bits(&blks, int(r4.r4_rng_below(&rng_g1, 5)), 2, &rng_g1)
			case 3:
				for b in 0 ..< 6 { flip_block_bits(&blks, b, 1, &rng_g1) }
			case 4:
				blk := int(r4.r4_rng_below(&rng_g1, 5))
				blks[blk] ~= find_wt4_data(&codec, &rng_g1)
			case 5:
				blk := int(r4.r4_rng_below(&rng_g1, 5))
				blks[blk] ~= find_wt6_data(&codec, &rng_g1)
			case 6:
				for b in 0 ..< 6 { blks[b] ~= find_wt6_data(&codec, &rng_g1) }
			}

			dp := r4.r4_decode_packet(&codec, .PALADIN_LST, blks, book)
			if dp.accepted && dp.pkt13 != pkt { pld_silent[pf] += 1 }

			dc := r4.r4_decode_packet(&codec, .ISO_C_3TIER_DROP, blks, book)
			if dc.accepted && dc.pkt13 == pkt { c_exact[pf] += 1 }
			else if !dc.accepted { c_caught[pf] += 1 }
			else { c_silent[pf] += 1 }
			if dc.escalated { c_esc[pf] += 1 }

			dd := r4.r4_decode_packet(&codec, .ISO_D_3TIER_HEAL, blks, book)
			if dd.accepted && dd.pkt13 == pkt { d_exact[pf] += 1 }
			else if !dd.accepted { d_drop[pf] += 1 }
			else { d_silent[pf] += 1 }
			if dd.decode_dist > d_max_dist[pf] { d_max_dist[pf] = dd.decode_dist }
		}
		rec := r4.R4_Receipt_64{
			state_digest      = u64(pf),
			isomer_id         = .ISO_D_3TIER_HEAL,
			status            = .OK_PAL_HEALED if pf >= 4 else .OK_BCH_REPAIRED,
			pal_decode_dist   = d_max_dist[pf],
			silent_wrong      = u16(d_silent[pf]),
			packets_dropped   = u32(d_drop[pf]),
			tier2_escalations = u32(c_caught[pf]),
			aux_digest        = u64(d_exact[pf]) | (u64(pld_silent[pf]) << 16) | (u64(c_caught[pf]) << 32),
		}
		append_rec(&recs, &ch, &rec)
	}

	// =========================================================================
	// R4-G2 · Full 3-Tier Stream (50 streams x 512 ticks across 5 isomers)
	// =========================================================================
	STREAMS :: 50
	TICKS :: 512
	FLIP_T :: 256
	isomers := [5]r4.R4_Isomer{.LST_ONLY, .PALADIN_LST, .PALINDROMIA_LST, .ISO_C_3TIER_DROP, .ISO_D_3TIER_HEAL}
	iso_names := [5]string{"LST_ONLY", "PALADIN_LST", "PALINDROMIA_LST", "ISO_C_3TIER_DROP", "ISO_D_3TIER_HEAL"}

	g2_learned:  [5]int
	g2_whole:    [5]int
	g2_local:    [5]int
	g2_drops:    [5]u64
	g2_o15_ok:   [5]u64
	g2_o15_tot:  [5]u64
	g2_lat_sum:  [5]u64
	g2_lat_cnt:  [5]u64
	g2_esc:      [5]u64

	for si in 0 ..< STREAMS {
		rng := r4.R4_Rng{0x4200_0000 + u64(si) * 0x9e37_79b9_7f4a_7c15}
		lut0 := u64(r4.r4_rng_next(&rng)) & 0xFFFF
		flip_addr := u8(r4.r4_rng_below(&rng, 16))
		lut1 := lut0 ~ (u64(1) << flip_addr)

		cells: [5]lst.Lst_Cell_640
		for ai in 0 ..< 5 {
			lst.lst_cell_init(&cells[ai], .SELECTIVE)
			lst.lst_load_crystal(&cells[ai], lut0, 0xFFFF)
		}
		lat_recorded: [5]bool

		for t in 0 ..< TICKS {
			addr := u8(t & 15)
			cur_lut := lut1 if t >= FLIP_T else lut0
			lbit := u8((cur_lut >> addr) & 1)
			pkt := r4.r4_pack_pkt13(addr, lbit, u8(t & 0xFF))
			blks, _ := r4.r4_encode_packet(&codec, pkt)

			// Inject 20% 1..2b channel flips + 12% adversarial wt-6 BCH bypass bursts
			roll := r4.r4_rng_below(&rng, 100)
			if roll < 20 {
				fb := int(r4.r4_rng_below(&rng, 5))
				fk := 1 if (roll & 1) == 0 else 2
				flip_block_bits(&blks, fb, fk, &rng)
			} else if roll < 32 {
				fb := int(r4.r4_rng_below(&rng, 5))
				blks[fb] ~= find_wt6_data(&codec, &rng)
			}

			for ai in 0 ..< 5 {
				dec := r4.r4_decode_packet(&codec, isomers[ai], blks, book)
				if !dec.accepted { g2_drops[ai] += 1 }
				if dec.escalated { g2_esc[ai] += 1 }
				ev := r4.r4_deliver_to_lst(&cells[ai], dec)
				if ev == .MELTED_ABRUPT || ev == .MELTED_GRADUAL { g2_whole[ai] += 1 }
				if ev == .LOCAL_MELT { g2_local[ai] += 1 }
				if t >= FLIP_T && !lat_recorded[ai] {
					if u8((cells[ai].lut >> flip_addr) & 1) == u8((lut1 >> flip_addr) & 1) {
						lat_recorded[ai] = true
						g2_lat_sum[ai] += u64(t - FLIP_T)
						g2_lat_cnt[ai] += 1
					}
				}
			}
		}

		for ai in 0 ..< 5 {
			if u8((cells[ai].lut >> flip_addr) & 1) == u8((lut1 >> flip_addr) & 1) {
				g2_learned[ai] += 1
			}
			for a in u8(0) ..< 16 {
				if a == flip_addr { continue }
				g2_o15_tot[ai] += 1
				if ((cells[ai].lut >> a) & 1) == ((lut1 >> a) & 1) { g2_o15_ok[ai] += 1 }
			}
		}

		rec_s := r4.R4_Receipt_64{
			state_digest      = lut1,
			isomer_id         = .ISO_D_3TIER_HEAL,
			status            = .OK_PAL_HEALED,
			learned_count     = u16(g2_learned[4]),
			whole_melts       = u16(g2_whole[4]),
			local_melts       = u16(g2_local[4]),
			packets_dropped   = u32(g2_drops[4]),
			tier2_escalations = u32(g2_esc[4]),
			other15_acc_pm    = r4.r4_permille(g2_o15_ok[4], g2_o15_tot[4]),
		}
		append_rec(&recs, &ch, &rec_s)
	}

	// =========================================================================
	// R4-G3 · Mandatory Red-Marker Control: Closest-Pair Forgery (6043, 7045)
	// =========================================================================
	p_6043, _ := pal.encode_origin(6043, .FEISTEL2X2, 16)
	p_7045, _ := pal.encode_origin(7045, .FEISTEL2X2, 16)
	d_pair := pal.distance(p_6043, p_7045)
	b_7045, _ := r4.r4_encode_packet(&codec, 7045)
	dc_forg := r4.r4_decode_packet(&codec, .ISO_C_3TIER_DROP, b_7045, book)
	dd_forg := r4.r4_decode_packet(&codec, .ISO_D_3TIER_HEAL, b_7045, book)

	// 42-bit directed corruption along (6043 -> 7045)
	diff_p := p_6043 ~ p_7045
	corrupt_p := p_6043
	flipped := 0
	for k in 0 ..< 4 {
		m := diff_p[k]
		for m != 0 && flipped < 42 {
			b := bits.count_trailing_zeros(m)
			corrupt_p[k] ~= u64(1) << b
			m &= m - 1
			flipped += 1
		}
	}
	b_42 := r4.r4_pack_pal_bch(&codec, corrupt_p)
	dc_42 := r4.r4_decode_packet(&codec, .ISO_C_3TIER_DROP, b_42, book)
	dd_42 := r4.r4_decode_packet(&codec, .ISO_D_3TIER_HEAL, b_42, book)

	rec_g3 := r4.R4_Receipt_64{
		state_digest    = u64(d_pair),
		isomer_id       = .ISO_D_3TIER_HEAL,
		status          = .OK_CLEAN if (dc_forg.status == .OK_CLEAN && dd_forg.status == .OK_CLEAN) else .REFUSED_CONTRACT,
		pal_decode_dist = dd_42.decode_dist,
		aux_digest      = u64(dd_42.pkt13) | (u64(dc_42.status) << 32),
	}
	append_rec(&recs, &ch, &rec_g3)

	// =========================================================================
	// R4-G5 · Native p50/p95 timings (outside receipt chain!)
	// =========================================================================
	TN :: 256
	t_fast: [TN]i64
	t_heal: [TN]i64
	rng_t := r4.R4_Rng{0x4500_2026}
	b_clean, _ := r4.r4_encode_packet(&codec, 1234)
	b_byp := b_clean
	b_byp[0] ~= find_wt6_data(&codec, &rng_t)

	for i in 0 ..< TN {
		sw := time.tick_now()
		for _ in 0 ..< 100 { _ = r4.r4_decode_packet(&codec, .ISO_C_3TIER_DROP, b_clean, book) }
		t_fast[i] = time.duration_nanoseconds(time.tick_since(sw)) / 100

		sw = time.tick_now()
		_ = r4.r4_decode_packet(&codec, .ISO_D_3TIER_HEAL, b_byp, book)
		t_heal[i] = time.duration_nanoseconds(time.tick_since(sw))
	}
	slice.sort(t_fast[:]); slice.sort(t_heal[:])

	// Write binary receipt chain + JSON summary
	bin_path := strings.concatenate({out_dir, "\\r4_receipts.bin"}, context.temp_allocator)
	_ = os.write_entire_file(bin_path, recs[:])

	b := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&b, "{{\n")
	fmt.sbprintf(&b, "  \"attempt\": \"r4-a001\",\n")
	fmt.sbprintf(&b, "  \"receipt_count\": %d,\n", ch.tick)
	fmt.sbprintf(&b, "  \"chain_root\": \"0x%016x\",\n", ch.root)
	fmt.sbprintf(&b, "  \"receipts_bin_bytes\": %d,\n", len(recs))
	fmt.sbprintf(&b, "  \"structs\": {{\n")
	fmt.sbprintf(&b, "    \"R4_Receipt_64\": %d,\n", size_of(r4.R4_Receipt_64))
	fmt.sbprintf(&b, "    \"R4_Bch_Codec\": %d,\n", size_of(r4.R4_Bch_Codec))
	fmt.sbprintf(&b, "    \"Lst_Cell_640\": %d,\n", size_of(lst.Lst_Cell_640))
	fmt.sbprintf(&b, "    \"Pal_Codebook_Bytes\": %d\n", len(book) * size_of(pal.Planes))
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g1_attacks\": {{\n")
	for pf in 0 ..< 7 {
		comma := "," if pf < 6 else ""
		fmt.sbprintf(&b, "    \"%s\": {{\"pld_silent\": %d, \"iso_c_exact\": %d, \"iso_c_caught\": %d, \"iso_c_silent\": %d, \"iso_d_exact\": %d, \"iso_d_drop\": %d, \"iso_d_silent\": %d, \"iso_d_max_dist\": %d}}%s\n",
			prof_names[pf], pld_silent[pf], c_exact[pf], c_caught[pf], c_silent[pf], d_exact[pf], d_drop[pf], d_silent[pf], d_max_dist[pf], comma)
	}
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g2_streams\": {{\n")
	for ai in 0 ..< 5 {
		comma := "," if ai < 4 else ""
		lat_x10 := r4.r4_permille(g2_lat_sum[ai], g2_lat_cnt[ai]) / 100 if g2_lat_cnt[ai] > 0 else 0
		fmt.sbprintf(&b, "    \"%s\": {{\"learned\": %d, \"whole_melts\": %d, \"local_melts\": %d, \"drops\": %d, \"other15_pm\": %d, \"drift_lat_x10\": %d, \"escalations\": %d}}%s\n",
			iso_names[ai], g2_learned[ai], g2_whole[ai], g2_local[ai], g2_drops[ai],
			r4.r4_permille(g2_o15_ok[ai], g2_o15_tot[ai]), lat_x10, g2_esc[ai], comma)
	}
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g3_forgery\": {{\n")
	fmt.sbprintf(&b, "    \"pair_dh\": %d,\n", d_pair)
	fmt.sbprintf(&b, "    \"iso_c_forgery_status\": \"%v\", \"iso_d_forgery_status\": \"%v\",\n", dc_forg.status, dd_forg.status)
	fmt.sbprintf(&b, "    \"corr42_iso_c_status\": \"%v\", \"corr42_iso_d_status\": \"%v\", \"corr42_iso_d_pkt13\": %d, \"corr42_iso_d_dist\": %d\n",
		dc_42.status, dd_42.status, dd_42.pkt13, dd_42.decode_dist)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"timings_ns\": {{\n")
	fmt.sbprintf(&b, "    \"iso_c_fast_p50_ns\": %d, \"iso_c_fast_p95_ns\": %d,\n", pct_ns(t_fast[:], 50), pct_ns(t_fast[:], 95))
	fmt.sbprintf(&b, "    \"iso_d_heal_p50_ns\": %d, \"iso_d_heal_p95_ns\": %d\n", pct_ns(t_heal[:], 50), pct_ns(t_heal[:], 95))
	fmt.sbprintf(&b, "  }}\n")
	fmt.sbprintf(&b, "}}\n")

	sum_path := strings.concatenate({out_dir, "\\R4-SUMMARY.json"}, context.temp_allocator)
	_ = os.write_entire_file(sum_path, transmute([]u8)strings.to_string(b))

	fmt.printf("R4_RUN_OK receipts=%d bytes=%d root=0x%016x\n", ch.tick, len(recs), ch.root)
	for pf in 0 ..< 7 {
		fmt.printf("G1 %s: pld_sil=%d C(ex=%d,ct=%d,sil=%d) D(ex=%d,dr=%d,sil=%d,maxd=%d)\n",
			prof_names[pf], pld_silent[pf], c_exact[pf], c_caught[pf], c_silent[pf], d_exact[pf], d_drop[pf], d_silent[pf], d_max_dist[pf])
	}
	for ai in 0 ..< 5 {
		lat_x10 := r4.r4_permille(g2_lat_sum[ai], g2_lat_cnt[ai]) / 100 if g2_lat_cnt[ai] > 0 else 0
		fmt.printf("G2 %s: learn=%d/50 wm=%d lm=%d drop=%d o15=%d lat_x10=%d\n",
			iso_names[ai], g2_learned[ai], g2_whole[ai], g2_local[ai], g2_drops[ai], r4.r4_permille(g2_o15_ok[ai], g2_o15_tot[ai]), lat_x10)
	}
	fmt.printf("G3 FORG(dH=%d): C=%v D=%v | CORR42: C=%v D=%v(pkt=%d,dist=%d)\n",
		d_pair, dc_forg.status, dd_forg.status, dc_42.status, dd_42.status, dd_42.pkt13, dd_42.decode_dist)
}
