package vitalis

import "core:mem"
import "core:testing"

@(test)
test_abi_and_zero_padding :: proc(t: ^testing.T) {
	testing.expect(t, size_of(Vitalis_Receipt_32) == 32 && align_of(Vitalis_Receipt_32) == 16, "Vitalis_Receipt_32 ABI")
	testing.expect(t, size_of(Vitalis_Treasury_64) == 64 && align_of(Vitalis_Treasury_64) == 64, "Vitalis_Treasury_64 ABI")
	testing.expect(t, size_of(Vitalis_Regulator_64) == 64 && align_of(Vitalis_Regulator_64) == 64, "Vitalis_Regulator_64 ABI")
	testing.expect(t, size_of(VT_Mother_64) == 64 && align_of(VT_Mother_64) == 64, "VT_Mother_64 ABI")
	testing.expect(t, size_of(Vitalis_Core) <= 16384, "Vitalis_Core <= 16 KiB")
}

@(test)
test_endurance_1m_zero_alloc_zero_viol :: proc(t: ^testing.T) {
	core := new(Vitalis_Core); defer free(core)
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	res := vt_run_endurance_1m(core)
	context.allocator = orig
	testing.expect(t, track.current_memory_allocated == 0 && len(track.allocation_map) == 0, "0 leaks")
	testing.expect(t, len(track.bad_free_array) == 0, "0 bad frees")
	testing.expect(t, track.total_allocation_count == 0, "0 warm allocs across 1M ticks")
	testing.expect(t, res.conserv_viols == 0 && res.neg_balance_viols == 0, "0 conservation/negative viols")
	testing.expect(t, res.dup_rejected > 1000 && res.drought_lux_ops > 10000, "dedup + drought Lux protection")
}

@(test)
test_v7_equal_byte_256b :: proc(t: ^testing.T) {
	v7 := vt_run_v7_eqbyte()
	lru := v7.rows[0]
	adm := v7.rows[3]
	testing.expect(t, lru.bytes == 256 && adm.bytes == 256, "equal 256 B budget")
	testing.expect(t, int(adm.hit_bp) >= int(lru.hit_bp) + 150, "Admit_14d+8g4 >= +1.5 pp over LRU_16")
	testing.expect(t, adm.writes * 4 <= lru.writes, "Admit_14d+8g4 >= 75% write reduction")
}

@(test)
test_v8_economy_invest_fraud :: proc(t: ^testing.T) {
	v8a := vt_run_v8a()
	for w in 0 ..< 5 {
		for m in 0 ..< 3 {
			testing.expect(t, v8a.rows[w][m].conserv_viols == 0, "V8-A 0 conserv viols")
		}
	}
	testing.expect(t, v8a.rows[4][2].drought_lux_ops > 0, "V8-A drought Lux active")

	bc := vt_run_v8bc()
	for m in 0 ..< 6 {
		testing.expect(t, bc.rows[m].conserv_viol == 0 && bc.rows[m].credit_viol == 0, "V8-B/C 0 viols")
	}
	testing.expect(t, bc.rows[5].fac_maxgap <= 128, "fac_lease_adaptive fac_maxgap <= 128")
	testing.expect(t, bc.rows[5].total_util > bc.rows[4].total_util, "fac_lease_adaptive beats adaptive_joint")

	d := vt_run_v8d()
	testing.expect(t, d.rows[0][2].net_roi > 0 && d.rows[1][2].invested == 0, "V8-D invests recurring & refuses transient")

	e := vt_run_v8e()
	testing.expect(t, e.guarded.mean_trust[1] < 32 && e.guarded.mean_trust[0] > 200, "V8-E slashes fraud trust, keeps honest")
	testing.expect(t, e.guarded.fraud_exploit_picks < e.naive.fraud_exploit_picks, "V8-E cuts exploitative fraud picks")
}

@(test)
test_v5_delib_and_v9c_prism :: proc(t: ^testing.T) {
	core := new(Vitalis_Core); defer free(core)
	v5 := vt_run_v5_and_v9c(core)
	testing.expect(t, v5.conserv_viols == 0, "V5 0 conserv viols")
	testing.expect(t, v5.chain_exact_vt == v5.chain_queries, "V5 192/192 exact multi-hop")
	testing.expect(t, v5.cycles_killed == v5.cycles_injected, "V5 32/32 cycles killed")
	testing.expect(t, v5.bogus_refused == v5.bogus_injected, "V5 32/32 bogus refused")
	testing.expect(t, v5.vita_reclaimed > 0, "V5 Vita reclaimed")
	testing.expect(t, v5.ow_mutable_kv == v5.ow_total_bits, "Fair mutable KV 100% static overwrite")
	testing.expect(t, v5.prism_vol_h0 == 1 && v5.prism_vol_h3 == 45, "V9-C PRISM volume 1->5->16->45")
}
