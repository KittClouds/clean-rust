package morphogenesis_tests

import "core:testing"
import m "../src"

@(test)
test_morph_conservation_and_no_hidden_roles :: proc(t: ^testing.T) {
	w := new(m.Morph_World); defer free(w)
	for pop in m.Population_Kind {
		if pop == .P6_PRIVILEGED_REF { continue }
		m.morph_world_init(w, 16, pop, 0x1001_0001, 500)
		// Verify zero hidden roles and identical initial skills!
		for i in 0 ..< w.n {
			testing.expect_value(t, w.cells[i].role_hint, u8(0))
			testing.expect_value(t, w.cells[i].comm_id, u16(i))
			for ch in 0 ..< m.MORPH_NUM_CH {
				testing.expect_value(t, w.cells[i].skill[ch], i32(24))
			}
		}
		m.morph_run_pop(w, 96, 0x0F, 64, 24)
		testing.expect_value(t, m.morph_conservation_error(w), i64(0))
		testing.expect_value(t, w.ledger.exec_intervene, u64(0))
	}
}

@(test)
test_morph_m01_useful_vs_spurious_association :: proc(t: ^testing.T) {
	w := new(m.Morph_World); defer free(w)
	m.morph_world_init(w, 16, .P4_MORPHOGENESIS, 0x1001_0002, 500)
	m.morph_run_pop(w, 128, 0x0F, 64, 24)
	ku := m.morph_mean_k_by_kind(w, 1)
	ks := m.morph_mean_k_by_kind(w, 2)
	testing.expect(t, ku - ks >= 40, "Useful links must substantially exceed equally frequent spurious links")
	testing.expect_value(t, m.morph_conservation_error(w), i64(0))
}

@(test)
test_morph_m02_hysteresis_and_m05_theseus :: proc(t: ^testing.T) {
	pt := m.run_m02_phase_point(2, 160, 40, 2, 110, 256)
	testing.expect(t, pt.hyst_gap >= 20, "Bistable native integer regime must exhibit hysteresis gap")

	base := new(m.Morph_World); defer free(base)
	tmp  := new(m.Morph_World); defer free(tmp)
	m.morph_world_init(base, 16, .P4_MORPHOGENESIS, 0x1001_0003, 600)
	m.morph_run_pop(base, 160, 0x0F, 64, 24)
	r1 := m.run_m05_theseus_arm(base, tmp, .T1_RESET_X)
	r6 := m.run_m05_theseus_arm(base, tmp, .T6_ALL_WIPED)
	testing.expect_value(t, r1.cons_err, i64(0))
	testing.expect_value(t, r6.cons_err, i64(0))
	testing.expect(t, r1.rec_acc_x100 >= r6.rec_acc_x100, "Keeping A+C must preserve or improve recovery vs full wipe")
}

@(test)
test_morph_m07_rejects_external_sync_and_live_donors :: proc(t: ^testing.T) {
	wa := new(m.Morph_World); defer free(wa)
	wb := new(m.Morph_World); defer free(wb)
	rs := m.run_m07_individuality_real("EXT_SYNC", true, .P0_INDEPENDENT, 0x1001_0004, wa, wb)
	testing.expect(t, rs.mi_raw_x1000 >= 900, "External clock must show high raw predictive coherence")
	testing.expect_value(t, rs.ind_class, m.Ind_Class.NO_IDENTIFIABLE_INDIVIDUAL)

	dp: m.Donor_Probe_Report
	m.run_live_donor_probes(&dp)
	testing.expect(t, dp.gmn_all_pass, "Live unmodified GMN-A001 suite must pass 100%")
	testing.expect_value(t, dp.ex_omega_drifts, u64(0))
	testing.expect(t, dp.ex_cryst_ok, "Live unmodified CAP Ex-Nihilo must crystallize additive matrix")
}
