package novelty

import "core:mem"
import "core:os"
import "core:testing"

@(test)
test_nov_all_36_bindings_and_challengers :: proc(t: ^testing.T) {
	b25 := nov_verify_all_25_non_eye_bindings()
	for rec in b25 {
		testing.expect(t, rec.all_ok, rec.name)
	}
	b11 := nov_verify_all_11_eyes()
	for rec in b11 {
		testing.expect(t, rec.all_ok, rec.name)
	}
	qm_ok, qm_v, qm_b := nov_verify_qm_four_verdicts(0x514D_3430_3031)
	testing.expect(t, qm_ok, "QM 4 verdicts")
	testing.expect_value(t, qm_v[0], u8(5)) // Impossible_Tapestry_Certified
	testing.expect_value(t, qm_v[1], u8(1)) // Causal_Disturbance_Or_Drift
	testing.expect_value(t, qm_v[2], u8(2)) // Observer_Disturbance_Signaling
	testing.expect_value(t, qm_v[3], u8(3)) // Hidden_History_Stratified
	testing.expect_value(t, qm_b[0], u8(3)) // Contested
	ct, cp := nov_verify_challenger_switches()
	testing.expect_value(t, ct, u32(5))
	testing.expect_value(t, cp, u32(5))
}

@(test)
test_nov_translation_table_and_switches :: proc(t: ^testing.T) {
	org := nov_init_organism(42, "NOV-TEST-TT")
	f := Nov_Frame_64{
		epoch = 1, tick = 0, lineage_root = 1, socket_id = 0, auth_bits = AUTH_PRESET_LIVE,
		frame_ver = NOV_FRAME_VER_V1, domain = .Ocelli_Int_Exact, scale = .Q0_Int,
		bound_kind = .Integer_Exact, belnap = 1, payload = {3, 0, 0, 0},
	}
	// Valid separately billed translation Q0 -> Q12 Boundary
	dst, st := nov_translate_frame(&org.ledger, f, .Boundary_Symbol, .Q12_Fixed, false)
	testing.expect_value(t, st, Translation_Status.Ok)
	testing.expect_value(t, dst.payload[0], i64(3 << 12))
	testing.expect_value(t, org.ledger.translation_charges, u64(2))

	// Refuse unknown frame version (still billed!)
	f_badv := f; f_badv.frame_ver = 99
	_, st = nov_translate_frame(&org.ledger, f_badv, .Boundary_Symbol, .Q12_Fixed, false)
	testing.expect_value(t, st, Translation_Status.Refused_Version)

	// Refuse implicit Float64_Interval -> Integer domain coercion!
	f_f64 := f; f_f64.bound_kind = .Float64_Interval
	_, st = nov_translate_frame(&org.ledger, f_f64, .Rule_Proposal, .Q0_Int, false)
	testing.expect_value(t, st, Translation_Status.Refused_F64_Implicit)

	// Refuse unmatched domain/scale pair despite identical 64 B frame size!
	_, st = nov_translate_frame(&org.ledger, dst, .Rule_Proposal, .Q0_Int, false)
	testing.expect_value(t, st, Translation_Status.Refused_Domain_Or_Scale)

	// Authority fence checks: PRISM/BOLMO live refused, structural refused, missing prereq refused!
	a: [NOV_NUM_SOCKETS]u8
	a[Sock_Id.PRISM] = AUTH_PRESET_LIVE
	testing.expect_value(t, nov_configure_authority(&org, a), Chassis_Err.Ceiling_Violation)
	a = {}
	a[Sock_Id.BOLMO_ZF] = AUTH_PRESET_LIVE
	testing.expect_value(t, nov_configure_authority(&org, a), Chassis_Err.Ceiling_Violation)
	a = {}
	a[Sock_Id.Ocelli] = AUTH_PRESET_LIVE | AUTH_STRUCTURAL
	testing.expect_value(t, nov_configure_authority(&org, a), Chassis_Err.Structural_Disabled)
	a = {}
	a[Sock_Id.Ocelli] = AUTH_PRESET_LIVE
	a[Sock_Id.HOLO] = AUTH_PRESET_LIVE // missing Boundary!
	testing.expect_value(t, nov_configure_authority(&org, a), Chassis_Err.Dependency_Violation)
	// Noncommuting pair order: enabling ACT without Synapse fails; enabling Synapse then ACT succeeds!
	a = {}
	a[Sock_Id.Ocelli] = AUTH_PRESET_LIVE
	a[Sock_Id.ACT] = AUTH_PRESET_LIVE
	testing.expect_value(t, nov_configure_authority(&org, a), Chassis_Err.Dependency_Violation)
	a[Sock_Id.Synapse] = AUTH_PRESET_LIVE
	testing.expect_value(t, nov_configure_authority(&org, a), Chassis_Err.Ok)
	// Withdraw Synapse while ACT still live -> MUST refuse!
	a[Sock_Id.Synapse] = AUTH_NONE
	testing.expect_value(t, nov_configure_authority(&org, a), Chassis_Err.Dependency_Violation)
}

@(test)
test_nov_zero_warm_alloc_shadow_parity_and_crashes :: proc(t: ^testing.T) {
	// 1. Shadow live-trajectory invariance: control vs +PRISM+BOLMO+shadow organs must match BIT-FOR-BIT!
	ctrl := nov_init_organism(77, "NOV-CTRL")
	shad := nov_init_organism(77, "NOV-SHAD")
	ac := nov_make_stage_auth(3)
	ac[Sock_Id.PRISM] = AUTH_NONE
	as := ac
	as[Sock_Id.PRISM] = AUTH_PRESET_SHADOW
	as[Sock_Id.BOLMO_ZF] = AUTH_PRESET_SHADOW
	as[Sock_Id.Boundary] = AUTH_PRESET_SHADOW
	testing.expect_value(t, nov_configure_authority(&ctrl, ac), Chassis_Err.Ok)
	testing.expect_value(t, nov_configure_authority(&shad, as), Chassis_Err.Ok)

	wc := orchard_init(77)
	ws := orchard_init(77)
	for i in 0 ..< 64 {
		oc, tdc, _, dc, uc := orchard_next_step(&wc)
		os_in, tds, _, ds, us := orchard_next_step(&ws)
		d_c, ec := nov_phase_a_start(&ctrl, oc)
		d_s, es := nov_phase_a_start(&shad, os_in)
		testing.expect_value(t, ec, Chassis_Err.Ok)
		testing.expect_value(t, es, Chassis_Err.Ok)
		testing.expect_value(t, d_c.action_id, d_s.action_id)
		testing.expect_value(t, d_c.dormant_frames, u32(0))
		testing.expect_value(t, d_s.dormant_frames, u32(0))
		root := nov_mix64(77, u64(i) + 1)
		_ = nov_phase_b_finish(&ctrl, oc, Phase_B_Feedback{outcome = tdc, source = .World, ticket_epoch = d_c.expected_epoch, ticket_tick = d_c.expected_tick, evidence_root = root, arrival_tick = u64(i)+1, deadline_tick = oc.t_max, delayed = dc, frame_known = !uc})
		_ = nov_phase_b_finish(&shad, os_in, Phase_B_Feedback{outcome = tds, source = .World, ticket_epoch = d_s.expected_epoch, ticket_tick = d_s.expected_tick, evidence_root = root, arrival_tick = u64(i)+1, deadline_tick = os_in.t_max, delayed = ds, frame_known = !us})
	}
	// Exact live trajectory match net of observer bookkeeping!
	testing.expect_value(t, ctrl.ledger.live_spent, shad.ledger.live_spent)
	testing.expect_value(t, ctrl.actions_committed, shad.actions_committed)
	testing.expect_value(t, ctrl.gw_table, shad.gw_table)
	testing.expect(t, shad.ledger.observer_spent > 0, "observer meter billed")
	testing.expect_value(t, shad.ledger.dormant_bytes_moved, u64(0))

	// 2. Zero warm allocation in hot path!
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	old_alloc := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	_ = orchard_eval_seed(1000, .Novelty_Full)
	context.allocator = old_alloc
	testing.expect_value(t, track.total_allocation_count, 0)

	// 3. Crash injection at every transaction boundary + dream/dup/stale/pending overflow!
	cr := nov_init_organism(99, "NOV-CRASH")
	_ = nov_configure_authority(&cr, nov_make_stage_auth(3))
	inp := Public_Tick_Input{cue = 1, mark_clue = 0, action_menu_mask = 0b1111, warp_gen = 0, warp_hint_perm = {0,1,2,3}, t_min = 0, t_max = 2}
	for cp in Crash_Point.Pre_Phase_A ..= Crash_Point.Post_Intent_Pre_Exec {
		_, cerr := nov_phase_a_start(&cr, inp, cp)
		testing.expect(t, cerr != .Ok && !cr.in_transaction, "crash leaves drained")
	}
	// Pending queue overflow (16 ok, 17th refused!)
	for k in 0 ..< NOV_PENDING_CAP {
		testing.expect_value(t, nov_pending_push(&cr, Nov_Pending_Item{deadline_tick = 999, origin_tick = u64(k)}), Chassis_Err.Ok)
	}
	testing.expect_value(t, nov_pending_push(&cr, Nov_Pending_Item{deadline_tick = 999}), Chassis_Err.Pending_Queue_Full)
	testing.expect_value(t, cr.pending.overflow_refuse, u32(1))
}

@(test)
test_nov_authority_store_lock_cas_fork_and_cold_h :: proc(t: ^testing.T) {
	dir := "C:\\orraea-odin-target\\novelty\\a001\\unit_store_test"
	if os.exists(dir) { _ = os.remove_all(dir) }
	lk, err := nov_store_acquire_lock(dir)
	testing.expect_value(t, err, Authority_Error.None)
	// Second concurrent lock MUST be refused!
	_, err2 := nov_store_acquire_lock(dir)
	testing.expect_value(t, err2, Authority_Error.Lock_Held_By_Other)

	org := nov_init_organism(123, "NOV-STORE-UNIT")
	_ = nov_configure_authority(&org, nov_make_stage_auth(3))
	// Fork cannot commit!
	fk := nov_fork_experiment(&org, 55)
	testing.expect_value(t, nov_store_seal_genesis(&lk, &fk), Authority_Error.Fork_Cannot_Commit)
	// First genesis succeeds; duplicate genesis refused!
	testing.expect_value(t, nov_store_seal_genesis(&lk, &org), Authority_Error.None)
	testing.expect_value(t, nov_store_seal_genesis(&lk, &org), Authority_Error.Duplicate_Genesis)
	// Recovery fences previous writer with monotone incarnation!
	inc2, ferr := nov_store_fence_recovery(&lk, &org)
	testing.expect_value(t, ferr, Authority_Error.None)
	testing.expect_value(t, inc2, u32(2))
	// Stale writer CAS with expected_inc=1 refused!
	stale_h := Nov_Head_64{magic = NOV_HEAD_MAGIC, abi_version = NOV_ABI_VERSION, schema_version = NOV_SCHEMA_VERSION, incarnation = 3}
	testing.expect_value(t, nov_store_cas_head(&lk, 1, &stale_h), Authority_Error.Stale_Writer_Fenced)
	// Rollback appends recovery event preserving abandoned branch!
	testing.expect_value(t, nov_store_rollback_append(&lk, &org, 777), Authority_Error.None)
	testing.expect_value(t, org.env.incarnation, u32(3))
	nov_store_release_lock(&lk)

	// Cold-H whole-organism write & restore + wrong-schema / stale-inc refusal
	cdir := "C:\\orraea-odin-target\\novelty\\a001\\unit_cold_test"
	cw := nov_cold_write_organism(cdir, &org, 0)
	testing.expect(t, cw.ok, "cold write ok")
	restored: Nov_Organism
	cr := nov_cold_restore_organism(cdir, NOV_SCHEMA_VERSION, 1, &restored)
	testing.expect(t, cr.ok, "cold restore ok")
	testing.expect_value(t, nov_compute_logical_digest(&org), nov_compute_logical_digest(&restored))
	testing.expect_value(t, restored.env.incarnation, org.env.incarnation + 1)
	// Wrong schema refused!
	cr_ws := nov_cold_restore_organism(cdir, 999, 1, &restored)
	testing.expect_value(t, cr_ws.err, Authority_Error.Wrong_Schema)
	// Outdated writer (min_incarnation > written) refused!
	cr_st := nov_cold_restore_organism(cdir, NOV_SCHEMA_VERSION, 99, &restored)
	testing.expect_value(t, cr_st.err, Authority_Error.Stale_Writer_Fenced)
}
