package noetica_a001

import "core:testing"

// Strict hygiene in src/*.odin: zero floats, zero `do`, zero `/` or `%` (no printf format specs!)

@(test)
test_core_memory_budget :: proc(t: ^testing.T) {
	testing.expect(t, size_of(Noetica_Core) <= 65536, "Noetica_Core exceeds 65536 B charged budget")
}

@(test)
test_opposite_bias_cancellation_preserves_h :: proc(t: ^testing.T) {
	core := new(Noetica_Core)
	defer free(core)

	// Court: h_0(x) = 0, h_1(x) = 1 -> w_0 = 0, H = 2 MUST NOT shrink -> D(x) = 4 everywhere
	court_reset(core, 5)
	court_add_hyp(core, 0, 0)
	court_add_hyp(core, 0, 1)
	st := court_build_sparse_spectrum(core)

	testing.expect(t, st.orig_h == 2, "Original H must stay 2 on opposite-bias cancellation")
	testing.expect(t, st.merge_cancellations == 1, "Must record merge cancellation")
	testing.expect(t, core.dc_coeff == 4, "DC coeff must equal H^2 - 0 = 4")
	testing.expect(t, core.term_count == 0, "No non-DC terms expected")

	ops: i64 = 0
	for x := u32(0); x < 32; x += 1 {
		ds := eval_sparse_d(core, u16(x), &ops)
		dd := eval_direct_lh_d(core, u16(x), &ops)
		testing.expect(t, ds == 4 && dd == 4, "D(x) must equal 4 everywhere")
	}

	// Second cancellation test: 4 hypotheses on 2 masks cancelling completely -> D(x) = 16
	court_reset(core, 5)
	court_add_hyp(core, 0x05, 0)
	court_add_hyp(core, 0x05, 1)
	court_add_hyp(core, 0x1A, 0)
	court_add_hyp(core, 0x1A, 1)
	st2 := court_build_sparse_spectrum(core)
	testing.expect(t, st2.orig_h == 4, "Original H must stay 4")
	testing.expect(t, st2.merge_cancellations == 2, "Must record 2 merge cancellations")
	testing.expect(t, core.dc_coeff == 16, "D(x) must equal 16 everywhere")
}

@(test)
test_zero_div_objective_and_safety_gate :: proc(t: ^testing.T) {
	core := new(Noetica_Core)
	defer free(core)

	// Exact integer formula: D - 2*H*(lambda*C + mu*S)
	sc_abstain := score_integer_objective(0, 16, 1, 0, 4, 0)
	sc_gentle := score_integer_objective(256, 16, 1, 2, 4, 0)
	sc_harsh := score_integer_objective(256, 16, 1, 2, 4, 2)
	testing.expect(t, sc_abstain == 0, "Abstention score must be 0")
	testing.expect(t, sc_gentle == 192, "Gentle score mismatch")
	testing.expect(t, sc_harsh == -64, "Harsh scarred score must be negative")
	testing.expect(t, sc_gentle > sc_abstain && sc_abstain > sc_harsh, "Objective ordering mismatch")

	// Safety gate excludes a >= B - z_hat BEFORE scoring
	p := Phys_Params{
		read_threshold_l   = 3,
		damage_threshold_b = 5,
		recovery_rho       = 1,
		max_amp            = 5,
		max_steps          = 8,
		max_abs_drift      = 10,
	}
	observer_reset(core)
	core.obs_z_hat = 2
	core.obs_z_hat_lo = 2
	// Fixed pulse a=3 would hit w=5 >= B=5 -> MUST abstain (a=0)!
	a_fixed := observer_select_safe_amp(core, p, 6, 16, 256, 1, 4, true, 3)
	testing.expect(t, a_fixed == 0, "Hard safety gate must block a=3 when z_hat=2, B=5")
	// Adaptive can lower a to 1 (w=3 >= L, 3 < B) -> MUST pick a=1!
	a_adapt := observer_select_safe_amp(core, p, 6, 16, 256, 1, 4, false, 0)
	testing.expect(t, a_adapt == 1, "Adaptive pacing must select minimum safe informative a=1")
}

@(test)
test_n04_physics_opaque_and_drift :: proc(t: ^testing.T) {
	p := Phys_Params{
		read_threshold_l   = 2,
		damage_threshold_b = 4,
		recovery_rho       = 1,
		max_amp            = 3,
		max_steps          = 4,
		max_abs_drift      = 20,
		opaque_sensor      = true,
	}
	ws := world_init(1, 0, -50)
	o := world_step(&ws, p, 2, 13)
	testing.expect(t, o.obs == OBS_BLANK, "Opaque sensor must always return blank")
	testing.expect(t, o.realized_w == 2 && o.realized_z == 1, "Displacement math mismatch")
	testing.expect(t, o.coord_diff_base == 1, "Drift-isolated baseline difference must equal z'")
	testing.expect(t, ws.v_probed == -37 && ws.v_baseline == -37, "Natural drift mismatch")
}

@(test)
test_full_crucibles_and_determinism :: proc(t: ^testing.T) {
	r1 := run_noetica_a001()
	r2 := run_noetica_a001()

	testing.expect(t, r1.n01.ok, "N01 failed")
	testing.expect(t, r1.n02.ok, "N02 failed")
	testing.expect(t, r1.n03.ok, "N03 failed")
	testing.expect(t, r1.n04.ok, "N04 failed")
	testing.expect(t, r1.n05.ok, "N05 failed")
	testing.expect(t, r1.n06.ok, "N06 failed")
	testing.expect(t, r1.all_ok && r1.passed_cnt == 6, "Not all 6 crucibles passed")
	testing.expect(t, r1.origin_root == r2.origin_root, "Non-deterministic origin_root across runs")
}
