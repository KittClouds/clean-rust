package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import syz "../src"

compute_run :: proc() -> (mother: syz.Syz_Mother_64, receipt: syz.Syz_Receipt_64, state: syz.Syz_State_64, snap: [8]u64, bench_csv: string) {
	t0 := time.tick_now()
	rng := syz.syz_rng_seed(0x5359_5A5F_3230_3236)

	// 1. Audit 64 random GF(2) 8x8 transforms + 64 1-bit-lossy projections
	gf2_inv_ok: u32 = 0
	gf2_loss_ref: u32 = 0
	inv8: [8]u64
	for _ in 0 ..< 64 {
		// Construct guaranteed invertible GF(2) 8x8 matrix (permutation + upper-triangular shears)
		mat := [8]u64{1, 2, 4, 8, 16, 32, 64, 128}
		for i in 0 ..< 8 {
			for j := i + 1; j < 8; j += 1 {
				if (syz.syz_rng_u64(&rng) & 1) != 0 { mat[i] ~= (u64(1) << uint(j)) }
			}
		}
		for i := 7; i > 0; i -= 1 {
			j := int(syz.syz_rng_u64(&rng) % u64(i + 1))
			mat[i], mat[j] = mat[j], mat[i]
		}
		vv, _, _, _, _ := syz.syz_audit_and_invert_gf2(mat[:], 8, inv8[:])
		if vv == .Admitted_Invertible { gf2_inv_ok += 1 }
		// Drop 1 bit (copy row 0 into row 1) -> MUST refuse!
		bad := mat
		bad[1] = bad[0]
		vb, _, _, _, _ := syz.syz_audit_and_invert_gf2(bad[:], 8, inv8[:])
		if vb != .Admitted_Invertible { gf2_loss_ref += 1 }
	}

	// 2. Orthogonal Walsh-Hadamard D=4 and D=8 exact roundtrips (zero float, zero sqrt!)
	orth_ok: u32 = 0
	h8: [64]i64; h8_inv: [64]i64
	for r in 0 ..< 8 {
		for c in 0 ..< 8 {
			b := u32(r & c)
			p := 0
			for k in 0 ..< 3 { p ~= int((b >> uint(k)) & 1) }
			h8[r * 8 + c] = -1 if p != 0 else 1
		}
	}
	vo8, sh8, _ := syz.syz_audit_and_invert_orth(h8[:], 8, h8_inv[:])
	if vo8 == .Admitted_Invertible && sh8 == 3 {
		x8 := [8]i64{5, -9, 14, 2, -11, 7, 3, -6}
		y8: [8]i64; xr8: [8]i64
		syz.syz_transport_vec_orth(h8[:], 8, 0, x8[:], y8[:])
		syz.syz_transport_vec_orth(h8_inv[:], 8, sh8, y8[:], xr8[:])
		ok := true
		for i in 0 ..< 8 { if xr8[i] != x8[i] { ok = false } }
		if ok { orth_ok += 1 }
	}

	// 3. CAMP FANG-Ω F2B Exact Arena (1,024 seeds × Invertible vs 1-Bit Lossy!)
	ih, it, ic, lr, la := syz.syz_run_f2b_arena(&state)
	f2b_acc_pm := i32((ih * 1000) / it)

	// 4. Vespera 4-Organ Co-Adaptation Seam Simulation (BOLMO-ZF, HOLO, ATTENTION, CREDIT)
	wh, nh, vtot, cw, sr, lrv, nor := syz.syz_run_vespera_seam_sim(&state)
	v_syz_pm := i32((wh * 1000) / vtot)
	v_raw_pm := i32((nh * 1000) / vtot)
	ns_total := time.duration_nanoseconds(time.tick_since(t0))

	mother = syz.syz_make_mother()
	receipt = syz.Syz_Receipt_64{
		magic                   = syz.SYZT_MAGIC,
		abi_version             = 0x0002_0500,
		belnap                  = u8(syz.Syz_Belnap.True),
		f2b_inv_acc_permille    = f2b_acc_pm,
		f2b_inv_collisions      = ic,
		f2b_lossy_refused_1024  = lr,
		f2b_lossy_admitted_1024 = la,
		gf2_invert_ok           = gf2_inv_ok,
		gf2_1bit_loss_refused   = gf2_loss_ref,
		orth_roundtrip_ok       = orth_ok,
		vespera_with_syz_acc_pm = v_syz_pm,
		vespera_no_syz_acc_pm   = v_raw_pm,
		vespera_corrupt_writes  = cw,
		vespera_stale_refused   = sr,
	}
	raw_r := ([^]u8)(&receipt)[:52]
	receipt.checksum_crc32 = syz.syz_crc32_bytes(raw_r)
	snap = [8]u64{u64(ih), u64(it), u64(wh), u64(nh), u64(vtot), u64(lrv), u64(nor), state.admitted_count}
	bench_csv = fmt.tprintf("metric,value,unit,notes\nsyzygy_full_suite_ns,%d,ns,gf2_64_h8_f2b_1024_vespera_256\nadmitted_frames,%d,count,state_counter\nrefused_frames,%d,count,state_counter\n", ns_total, state.admitted_count, state.refused_count)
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
			res := syz.syz_cold_write(dir, &m, &r, &st, &snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("SYZT_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := syz.syz_cold_verify(dir, &m, &r, &st, &snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("SYZT_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := r; bad.f2b_lossy_admitted_1024 = 99
			res := syz.syz_cold_verify(dir, &m, &bad, &st, &snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("SYZT_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)
	m, r, st, snap, bench_csv := compute_run()
	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"syzygy-tile-a001\",\n  \"abi\": \"0x%08x\",\n  \"ocellus_slots_added\": %d,\n  \"belnap\": %d,\n  \"f2b_inv_acc_permille\": %d,\n  \"f2b_inv_collisions\": %d,\n  \"f2b_lossy_refused_1024\": %d,\n  \"f2b_lossy_admitted_1024\": %d,\n  \"gf2_8x8_invert_ok_64\": %d,\n  \"gf2_8x8_1bit_loss_refused_64\": %d,\n  \"orth_h8_roundtrip_ok\": %d,\n  \"vespera_with_syzygy_acc_permille\": %d,\n  \"vespera_without_syzygy_acc_permille\": %d,\n  \"vespera_corrupt_writes\": %d,\n  \"vespera_stale_refused\": %d,\n  \"vespera_lossy_refused\": %d,\n  \"vespera_non_orth_refused\": %d,\n  \"admitted_frames\": %d,\n  \"refused_frames\": %d,\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		m.abi_version, m.ocellus_slots_added, r.belnap,
		r.f2b_inv_acc_permille, r.f2b_inv_collisions, r.f2b_lossy_refused_1024, r.f2b_lossy_admitted_1024,
		r.gf2_invert_ok, r.gf2_1bit_loss_refused, r.orth_roundtrip_ok,
		r.vespera_with_syz_acc_pm, r.vespera_no_syz_acc_pm, r.vespera_corrupt_writes,
		r.vespera_stale_refused, snap[5], snap[6], st.admitted_count, st.refused_count, r.checksum_crc32,
	)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SYZT-A001-RECEIPT.json"}), transmute([]u8)rec_json)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SYZT-A001-BENCH.csv"}), transmute([]u8)bench_csv)
}
