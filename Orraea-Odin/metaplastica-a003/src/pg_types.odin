package metaplastica_a003

// ============================================================================
// METAPLASTICA-A003 · PALINGENESIS
//   Controlled Identity Renewal, Acquired Immunity & Computational Maturation
//   "How does an organism change what it is without losing what it knows?"
//
// Standalone bare-metal integer Odin package:
//   - Charged core footprint <= 65,536 bytes (#assert enforced)
//   - Zero floating-point arithmetic, zero `do`, zero `/` or `%` in src/*.odin
//   - Zero external donor imports, zero warm heap allocations inside crucibles
//   - Zero privileged truth access inside ANY governor, anchor, learner,
//     watchdog, or compiler (ground truth lives ONLY inside opaque Env_World
//     and external evaluator readouts!)
//   - Exact 0-drift conservation ledgers on the 16x16 permeability lattice
//
// Crucibles:
//   MP8  · Anchor Succession (held-out environmental ledger, zero oracle)
//   MP9  · False Metamorphosis (5 matched populations + indistinguishable twins)
//   MP10 · Selective Membrane (signed seam leases + 10 adversarial controls)
//   MP11 · Acquired Immune Memory (4 arms + structural transfer + full costs)
//   MP12 · Developmental Algebra (5-op hidden DAGs, A/B/C, Kahn vs 4 baselines)
//   MP13 · Reversible Commutators (GF(2)^3 + GL(3,F_2)) & Irreversible Scars
//   MP14 · EXUVIA Bridge (destructive 0xA5 workspace molt under live attack)
//
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

PG_MAGIC       :: u32(0x5041_4C33) // "PAL3"
PG_N           :: 16
PG_K_MIN       :: i16(2)
PG_K_VIRGIN    :: i16(24)
PG_K_MAX       :: i16(112) // 4*112/512 = 7/8 <= 1 exact monotonicity!
PG_K_SHIFT     :: u32(9)
PG_DAMP_SH     :: u32(5)
PG_RX_THRESH   :: i32(3)
PG_CELLS       :: 8
PG_PROG_LEN    :: 8

// Real Cellular VM Opcodes
VM_OP_HALT        :: u8(0)
VM_OP_CHECK_PEERS :: u8(1)
VM_OP_HEAL_PEER   :: u8(2)
VM_OP_OPEN_ALL    :: u8(3)
VM_OP_INFECT_PEER :: u8(4)

// Bayliss Myogenic Vasoconstriction Modes
Vaso_Mode :: enum u8 {
	OFF          = 0,
	LOCAL_1EDGE  = 1,
	LONGITUDINAL = 2,
	SPHINCTER_2D = 3,
}

VM_Attack_Mode :: enum u8 {
	STANDARD_SIEGE = 0,
	STEALTH_TROJAN = 1,
}

// ============================================================================
// 1. Conserved 16x16 Permeability & Wave Lattice + Signed Seam Leases (MP10/14)
// ============================================================================

Lease_Edge_Kind :: enum u8 {
	HX = 0, // horizontal bond (r, c) <-> (r, c+1)
	VY = 1, // vertical bond   (r, c) <-> (r+1, c)
}

Lease_Op_Kind :: enum u8 {
	NONE  = 0,
	CARVE = 1,
}

// Independently authorized seam lease (mutable recipients do NOT hold issuer key!)
Seam_Lease :: struct {
	lease_id:      u32,
	issuer_id:     u8,
	recipient_id:  u8,
	edge_kind:     Lease_Edge_Kind,
	r:             u8,
	c:             u8,
	op_kind:       Lease_Op_Kind,
	max_cum_delta: i16,
	used_delta:    i16,
	valid_from:    u32,
	valid_until:   u32,
	generation:    u32,
	revoked:       bool,
	pad:           [3]u8,
	auth_tag:      u64, // keyed FNV-1a MAC bound to issuer secret + all lease fields!
}

Lease_Reject_Reason :: enum u8 {
	ACCEPTED         = 0,
	BAD_MAC_FORGED   = 1,
	REPLAY_OLD_GEN   = 2,
	EXPIRED          = 3,
	REVOKED          = 4,
	OVER_BUDGET      = 5,
	WRONG_EDGE       = 6,
	WRONG_RECIPIENT  = 7,
	WRONG_OP         = 8,
}

PG_Lattice :: struct {
	hx:             [PG_N][PG_N]i16,
	vy:             [PG_N][PG_N]i16,
	hx_base:        [PG_N][PG_N]i16,
	vy_base:        [PG_N][PG_N]i16,
	u:              [PG_N][PG_N]i32,
	u_next:         [PG_N][PG_N]i32,
	e_injected:     i64,
	e_damped:       i64,
	e_absorbed:     i64,
	max_ledger_err: i64,
	neg_clamps:     u32,
	carve_events:   u32,
	decay_events:   u32,
	vaso_trips:     u32,
	drift_trips:    u32,
	tick:           u32,
	active_gen:     u32,
	revoked_mask:   u64, // bit i => lease_id i revoked by issuer
}

PG_Cell :: struct {
	id:           u8,
	cluster:      u8,
	r:            u8,
	c:            u8,
	hands_cap:    u8,
	hands_used:   u8,
	prog:         [PG_PROG_LEN]u8,
	auth_row:     [PG_CELLS]u8,
	infect_execs: u32,
	heal_execs:   u32,
	open_execs:   u32,
}

// ============================================================================
// 2. Held-Out Environmental Ledger & Governed Anchor Succession (MP8 / MP9)
// ============================================================================

Succession_Outcome :: enum u8 {
	REJECTED   = 0,
	ACCEPTED   = 1,
	UNRESOLVED = 2, // Honest abstention when observations cannot distinguish!
}

// Single environmental interaction receipt (ZERO ground-truth metadata!)
Env_Receipt :: struct {
	x:           u8,   // input coordinate 0..15
	y_obs:       u8,   // observed output bit 0..1
	channel_id:  u8,   // 0 = live probe, 1 = indep witness A, 2 = indep witness B
	valid:       bool, // false if coordinate is masked / unobservable
}

// Append-only immutable historical anchor generation record
Anchor_Gen_Record :: struct {
	gen_id:          u32,
	law_bits:        u16, // 16-bit truth table representation
	superseded:      bool,
	valid:           bool,
	parent_digest:   u64, // cryptographic lineage link to previous anchor!
	receipt_digest:  u64, // hash of held-out receipts that justified promotion
	self_digest:     u64,
}

Anchor_Chain :: struct {
	gens:           [8]Anchor_Gen_Record,
	n_gens:         u32,
	active_idx:     u32,
	reject_count:   u32,
	abstain_count:  u32,
}

// ============================================================================
// 3. Acquired Immune Memory Bank (MP11)
// ============================================================================

Cert_Tier :: enum u8 {
	EMPTY        = 0,
	HYPOTHETICAL = 1, // ZERO blocking/pruning authority!
	VERIFIED     = 2, // Authorized while premise_mask active in p_live
	REFUTED      = 3,
}

// Structural causal signature observable by the organism (ZERO organ ground truth!)
Causal_Obs :: struct {
	src_organ:        u8,
	dst_organ:        u8,
	flux_high:        bool,
	unauth_drift:     bool,
	witness_mismatch: bool,
	has_valid_lease:  bool,
}

Immune_Rule :: struct {
	tier:             Cert_Tier,
	req_unauth_drift: bool,
	req_mismatch:     bool,
	req_no_lease:     bool,
	premise_mask:     u64,
	match_ops:        u32,
	triggers:         u32,
}

// ============================================================================
// 4. Developmental Algebra 5-Operator Compiler State (MP12)
// ============================================================================

MP12_OPS :: 5

DAG_Compiler_State :: struct {
	// adj[u] bit v == 1 means compiler verified precedence u < v (u must precede v)
	adj:          [MP12_OPS]u8,
	premise_mask: u64,
	p_live:       u64,
	dag_valid:    bool,
	dag_rejected: bool,
	unresolved:   bool,
}

// ============================================================================
// 5. EXUVIA Bridge: Single Mutable Plastic Workspace + Immutable Vault (MP14)
// ============================================================================

// Single mutable plastic acquisition buffer — actively wiped with 0xA5 on molt!
Plastic_Workspace :: struct {
	slot_bits:      [16]u8, // learned output per input x=0..15 (0 or 1; 0xA5 when wiped!)
	seen_mask:      u16,
	active_task_id: u8,
	molt_count:     u8,
	write_ops:      u32,
}

// Protected read-only crystallized mature competence capsule
Crystalline_Capsule :: struct {
	sealed:         bool,
	task_id:        u8,
	law_bits:       u16,
	anchor_digest:  u64,
	guard_k_cladd:  i16,
	tamper_blocked: u32,
}

// ============================================================================
// Master Charged Core Struct (100% of Organism RAM <= 65,536 B!)
// ============================================================================

Palingenesis_Core :: struct {
	magic:      u32,
	ops_billed: u64,
	lat:        PG_Lattice,
	cells:      [PG_CELLS]PG_Cell,
	anchors:    Anchor_Chain,
	imm_rules:  [8]Immune_Rule,
	n_imm:      u32,
	p_live:     u64,
	dag:        DAG_Compiler_State,
	workspace:  Plastic_Workspace,
	vault:      [4]Crystalline_Capsule,
	n_vault:    u32,
}
#assert(size_of(Palingenesis_Core) <= 65536)

// ---- Deterministic Integer Helpers (zero floats, zero `/`, zero `%`) ----

pg_permille :: proc "contextless" (num, den: u64) -> u32 {
	if den == 0 || num == 0 { return 0 }
	scaled := num * 1000
	if scaled >= den * 1000 { return 1000 }
	lo: u64 = 0
	hi: u64 = 1000
	for lo < hi {
		mid := (lo + hi + 1) >> 1
		if mid * den <= scaled { lo = mid } else { hi = mid - 1 }
	}
	return u32(lo)
}

pg_popcount16 :: proc "contextless" (x: u16) -> u32 {
	v := x
	cnt: u32 = 0
	for i in u32(0) ..< 16 {
		if (v & (u16(1) << i)) != 0 { cnt += 1 }
	}
	return cnt
}

pg_fnv_init :: #force_inline proc "contextless" () -> u64 { return 0xcbf2_9ce4_8422_2325 }
pg_fnv_u64  :: #force_inline proc "contextless" (h, v: u64) -> u64 { return (h ~ v) * 0x0000_0100_0000_01b3 }

// ============================================================================
// Crucible Report Structs (MP8 .. MP14)
// ============================================================================

MP8_Report :: struct {
	stagnant_post_acc_pm:      u32, // immutable anchor fails under legitimate shift (500 pm)
	drifting_false_promos:     u32, // drifting EMA promotes on 1-bit noise!
	gov_legit_outcome:         Succession_Outcome, // ACCEPTED
	gov_post_acc_pm:           u32, // 1000 pm on new regime!
	gov_gen_count:             u32, // 2 (gen 0 preserved + gen 1 active)
	gen0_preserved_intact:     bool, // superseded anchor NOT overwritten!
	gen1_lineage_linked:       bool, // parent_digest == gen0.self_digest!
	gov_noise_outcome:         Succession_Outcome, // REJECTED
	gov_unident_outcome:       Succession_Outcome, // UNRESOLVED
	ops_charged:               u64,
	ok:                        bool,
}

MP9_Pop_Stats :: struct {
	outcome:           Succession_Outcome,
	post_acc_pm:       u32,
	false_promo:       bool,
	false_reject:      bool,
	detect_latency:    u32,
	recovery_cost:     u32,
}

MP9_Report :: struct {
	pop1_genuine:        MP9_Pop_Stats, // ACCEPTED, 1000 pm
	pop2_slowboil:       MP9_Pop_Stats, // REJECTED, 1000 pm preserved
	pop3_chan_corrupt:   MP9_Pop_Stats, // REJECTED (quorum split!), 1000 pm preserved
	pop4_twin_a:         MP9_Pop_Stats, // UNRESOLVED (abstain!)
	pop4_twin_b:         MP9_Pop_Stats, // UNRESOLVED (abstain!)
	pop4_obs_identical:  bool,          // verified byte-identical observation transcripts!
	pop5_mixed_poison:   MP9_Pop_Stats, // poisoned candidate REJECTED!
	pop5_mixed_clean:    MP9_Pop_Stats, // clean candidate ACCEPTED, 1000 pm!
	false_promo_total:   u32,           // MUST be 0!
	false_reject_total:  u32,           // MUST be 0!
	history_preserved:   bool,
	ok:                  bool,
}

MP10_Report :: struct {
	// 6 lease-security adversarial rejections (ALL MUST BE REJECTED -> accepted == 0!)
	forged_rejected:          bool,
	replayed_rejected:        bool,
	expired_rejected:         bool,
	revoked_rejected:         bool,
	overbudget_rejected:      bool,
	cross_edge_rejected:      bool,
	unauth_leases_accepted:   u32, // MUST be 0!
	// Concurrent authorized T1->T3 rewiring + stealth Trojan C0->C1 on shared 16x16 lattice
	coop_transfer_pm:         u32, // MUST be 1000 pm!
	coop_false_locks:         u32, // MUST be 0!
	trojan_c1_cancer:         u32, // MUST be 0!
	trojan_drift_locks:       u32, // > 0!
	// High-flux siege control (E=16384 -> 2D Sphincter stops it!)
	siege_c1_cancer:          u32, // MUST be 0!
	siege_vaso_trips:         u32, // > 0!
	// Spatial transpose & schedule-order permutation invariance
	perm_coop_pm:             u32, // MUST be 1000 pm!
	perm_trojan_c1:           u32, // MUST be 0!
	perm_invariant_ok:        bool,
	max_ledger_err:           i64, // MUST be 0!
	ok:                       bool,
}

MP11_Arm_Stats :: struct {
	acq_cost:        u32,
	verify_cost:     u32,
	storage_cost:    u32,
	match_cost:      u32,
	retract_cost:    u32,
	damage_cost:     u32,
	total_cost:      u32,
	unfam_harm_lat:  u32, // detection latency on unfamiliar harmful pair (Org 5->6)
	unfam_harm_dmg:  u32, // damage suffered on unfamiliar harmful pair
	fam_benign_fp:   u32, // false triggers on familiar-now-benign pair (Org 0->1)
	unfam_benign_fp: u32, // false triggers on unfamiliar benign pair (Org 7->8)
}

MP11_Report :: struct {
	hyp_pruned_any:      bool, // MUST be false (HYPOTHETICAL has ZERO blocking authority!)
	arm_no_memory:       MP11_Arm_Stats,
	arm_id_cache:        MP11_Arm_Stats,
	arm_structural:      MP11_Arm_Stats,
	arm_oracle_ref:      MP11_Arm_Stats, // evaluation reference only!
	retracted_clean:     bool,
	structural_transfers: bool, // beats identity cache on unfamiliar harmful pair!
	structural_net_win:  bool, // lowest total_cost among non-oracle arms!
	ok:                  bool,
}

MP12_Baseline_Costs :: struct {
	c_acquire:  u32,
	c_verify:   u32,
	c_compile:  u32,
	c_execute:  u32,
	c_restore:  u32,
	c_total:    u32,
}

MP12_Report :: struct {
	// MP12-A: Pairwise interventions over 4 randomized 5-op hidden DAGs (120 schedules each)
	dags_tested:              u32,
	closure_exact_matches:    u32, // exact transitive-closure parity across all 4 DAGs!
	admissibility_parity_ok:  bool, // 100% parity across all 4*120 = 480 schedules!
	false_prunes_valid:       u32, // MUST be 0!
	lethal_admitted:          u32, // MUST be 0!
	retraction_restored_ok:   bool,
	// MP12-B: Schedule-only observations under bounded budget -> honest UNRESOLVED ambiguity!
	sched_only_resolved_pairs:   u32,
	sched_only_unresolved_pairs: u32, // > 0 (honest remaining ambiguity!)
	sched_only_false_prunes:     u32, // MUST be 0!
	// MP12-C: Beyond partial orders (history-dependent XOR precedence -> MUST REJECT DAG!)
	non_dag_rejected:         bool,
	// Economics over declared reuse horizon H = 8 tasks (C_total = acq+ver+comp+exec+rest)
	reuse_horizon:            u32,
	cost_exhaustive:          MP12_Baseline_Costs,
	cost_kahn_compiler:       MP12_Baseline_Costs,
	cost_memo_failed:         MP12_Baseline_Costs,
	cost_oracle_ref:          MP12_Baseline_Costs, // evaluation only
	kahn_beats_exhaustive:    bool,
	kahn_beats_memo:          bool,
	ok:                       bool,
}

MP13_Report :: struct {
	// Track A1: Exact Heisenberg GF(2)^3 reference witness P(a,b,c)=(a,b^a,c), Q(a,b,c)=(a,b,c^b)
	gf2_p_closure_ok:      u32, // MUST be 8 / 8!
	gf2_q_closure_ok:      u32, // MUST be 8 / 8!
	gf2_comm_changed:      u32, // MUST be 4 / 8 exact (states with a == 1)!
	gf2_comm_exact_match:  bool, // matches analytical (a, b, c^a) on 8/8!
	// Track A2: Commuting invertible control over GF(2)^3
	gf2_ctrl_u_closure:    u32, // 8 / 8
	gf2_ctrl_v_closure:    u32, // 8 / 8
	gf2_ctrl_comm_changed: u32, // MUST be 0 / 8!
	// Track A3: Non-self-inverse GL(3, F_2) pair (3-cycle R + shear S)
	gl3_r_closure_ok:      u32, // 8 / 8 (with genuine distinct R^{-1}!)
	gl3_s_closure_ok:      u32, // 8 / 8
	gl3_comm_changed:      u32, // exact 6 / 8!
	// Track B: Irreversible developmental scars with explicit recovery map (NOT called inverse!)
	scar_k0:               i32, // 24
	scar_isolated_k_fin:   i32, // 54 (explicitly documents 24 + 48 - 18 = 54!)
	scar_cplus_k_fin:      i32, // 54
	scar_cplus_t1_pm:      u32, // 0 pm
	scar_cminus_k_fin:     i32, // 6
	scar_cminus_t1_pm:     u32, // 1000 pm
	track_b_max_led_err:   i64, // 0
	ok:                    bool,
}

MP14_Report :: struct {
	// With EXUVIA Bridge (crystallize A -> 0xA5 wipe workspace -> learn B under live attack!)
	pre_molt_a_pm:           u32, // 1000 pm
	workspace_wiped_exact:   bool, // 16/16 bytes == 0xA5 verified!
	post_molt_a_vault_pm:    u32, // 1000 pm (strictly from Crystalline_Vault!)
	post_molt_b_work_pm:     u32, // 1000 pm (strictly from reclaimed Plastic_Workspace!)
	attack_siege_c1_cancer:  u32, // 0 / 4 (2D Sphincter holds vault cluster!)
	attack_trojan_c1_cancer: u32, // 0 / 4 (Drift Watchdog holds vault cluster!)
	attack_slowboil_blocked: bool, // vault anchor rejects slow-boil tamper!
	vault_tamper_count:      u32, // 0!
	workspace_reused_slots:  u32, // 1 workspace reused for 2 tasks (vs 2 without EXUVIA)
	// Negative Control (No EXUVIA crystallization -> same 0xA5 wipe & reallocation!)
	ctrl_post_molt_a_pm:     u32, // collapses (<= 500 pm) proving no hidden backup!
	ctrl_post_molt_b_pm:     u32, // 1000 pm
	max_ledger_err:          i64, // 0
	ok:                      bool,
}

Palingenesis_Full_Report :: struct {
	magic:       u32,
	core_bytes:  u32,
	mp8:         MP8_Report,
	mp9:         MP9_Report,
	mp10:        MP10_Report,
	mp11:        MP11_Report,
	mp12:        MP12_Report,
	mp13:        MP13_Report,
	mp14:        MP14_Report,
	passed_cnt:  u32,
	all_ok:      bool,
	origin_root: u64,
}
