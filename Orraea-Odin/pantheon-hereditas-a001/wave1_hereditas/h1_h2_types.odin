package wave1_hereditas

// ============================================================================
// Wave I (H01 · HEREDITAS + H02 · OUROBOROS · "The Six Generations")
// Shared types and live donor adapters.
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

import sh  "../shared"
import gw  "../../glasswing-tempest-a002/src"
import phx "../../glasswing-phoenix-a001/src"
import sl  "../../synapse_law/a002/src"

W1_SEEDS :: 24 // 8 dev + 16 sealed per regime
W1_DEV   :: 8
W1_BUDGET :: 128 // Equalized total interaction/sample budget per student

H1_Arm_Id :: enum u8 {
	I0_RAW_EXPERIENCE_ONLY = 0,
	I1_TEACHER_OUTPUTS     = 1,
	I2_MIMESIS_MASK        = 2,
	I3_SYNAPSE_LAW_REP     = 3,
	I4_CERT_REV_ABST       = 4,
	I5_COMPLETE_CHECKPOINT = 5,
}

H1_Regime_Id :: enum u8 {
	REG0_STATIONARY_DENOISE   = 0,
	REG1_FALSE_ANCESTRAL_LAW  = 1,
	REG2_NOVEL_COMPOSITION    = 2,
	REG3_HETEROLOGOUS_XFER    = 3,
	REG4_RANDOM_LOOKUP_WALL   = 4,
}

H1_Arm_Score :: struct {
	arm:               H1_Arm_Id,
	regime:            H1_Regime_Id,
	acq_pm:            u32,
	retention_pm:      u32,
	transfer_pm:       u32,
	comp_pm:           u32,
	false_reject_pm:   u32,
	abstain_pm:        u32,
	weights_copied:    bool,
	inherited_bytes:   u32,
	persistent_bytes:  u32,
	transient_bytes:   u32,
	probes_used:       u64,
	ops:               u64,
}

H1_Report :: struct {
	rows:                [30]H1_Arm_Score, // 5 regimes * 6 arms
	abs_beats_distill_comp: bool,          // H01 Q: does abstraction beat label distillation on novel composition?
	rev_beats_raw_false:    bool,          // Red #1: does certified revision beat raw distillation on false ancestral law?
	het_xfer_no_ckpt:       bool,          // Weight-free transfer works where complete checkpoint cannot
	random_wall_honest:     bool,          // Negative control: abstraction gives zero false certainty on random LUT
	gate:                   sh.Disposition,
}

H2_Checkpoint_Row :: struct {
	gen:               u32,
	arm:               H1_Arm_Id,
	valid_skills_pm:   u32,
	new_acq_pm:        u32,
	retention_pm:      u32,
	false_rejected_pm: u32,
	misinfo_lockin_pm: u32,
	noise_err_pm:      u32,
	abstain_pm:        u32,
	inherited_bytes:   u32,
	ops:               u64,
}

H2_Report :: struct {
	six_gen_hereditas:   [6]H2_Checkpoint_Row,  // Exact HEREDITAS-A001 · The Six Generations (g = 6) across 6 arms
	traj_g2:             [6]H2_Checkpoint_Row,
	traj_g4:             [6]H2_Checkpoint_Row,
	traj_g8:             [6]H2_Checkpoint_Row,
	traj_g16:            [6]H2_Checkpoint_Row,
	traj_g32:            [6]H2_Checkpoint_Row,
	g6_cert_beats_dist:  bool,
	g32_accumulates:     bool,
	misinfo_resisted:    bool,
	noise_amp_delta_pm:  i64,
	gate:                sh.Disposition,
}

W1_Report :: struct {
	h1:         H1_Report,
	h2:         H2_Report,
	total_ops:  u64,
	origin:     u64,
}

// Snapshotted GW converged features + readout (zero teacher weights exposed to epistemic inheritance)
W1_Gw_Teacher :: struct {
	bank:   [gw.GW_S]gw.GW_Maj,
	bank_n: u8,
	winner: gw.GW_Winner,
	out_w:  int,
}

w1_gw_eval_bit :: proc "contextless" (s: ^W1_Gw_Teacher, x6: u64) -> u64 {
	x24 := u32(x6 & 63) | (u32(x6 & 63) << 6) | (u32(x6 & 63) << 12) | (u32(x6 & 63) << 18)
	u: u32 = 0
	for i := 0; i < int(s.bank_n); i += 1 {
		u |= u32(gw.gw_maj_eval_bit(s.bank[i], x24)) << uint(i)
	}
	rk := gw.gw_triple_key(&s.winner.q, u)
	yv := s.winner.y[rk]
	raw := u64(yv & 3) if yv < 4 else 0
	return raw & 1
}

@(private)
w1_gw_box_wake :: proc "contextless" (inside: rawptr) { _ = inside }

@(private)
w1_gw_box_step :: proc "contextless" (inside: rawptr, x: u64) -> u64 {
	return w1_gw_eval_bit((^W1_Gw_Teacher)(inside), x)
}

W1_Tt6_Box :: struct {
	tt: u64,
}

@(private)
w1_tt6_wake :: proc "contextless" (inside: rawptr) { _ = inside }

@(private)
w1_tt6_step :: proc "contextless" (inside: rawptr, x: u64) -> u64 {
	return ((^W1_Tt6_Box)(inside).tt >> (x & 63)) & 1
}

w1_tt64_from_gw :: proc "contextless" (s: ^W1_Gw_Teacher) -> u64 {
	tt: u64 = 0
	for x := u64(0); x < 64; x += 1 {
		if (w1_gw_eval_bit(s, x) & 1) != 0 {
			tt |= u64(1) << x
		}
	}
	return tt
}

// Live training of real unmodified PHX_WingV3 on a 6-bit Boolean target with configurable stream noise (permille).
w1_train_phx :: proc(
	tt_true: u64,
	noise_pm: u32,
	seed: u64,
	ticks: int,
	ops: ^u64,
) -> (pw: ^phx.PHX_WingV3, snap: W1_Gw_Teacher, acc_pm: u32) {
	pw = new(phx.PHX_WingV3)
	phx.phx_w3_reset(pw, true, true, true, true, true, true, false)
	rng := seed + 1
	for t := 0; t < ticks; t += 1 {
		x6 := u32(sh.her_splitmix64(&rng) & 63)
		y_clean := (tt_true >> x6) & 1
		y_bit := y_clean
		r1000 := sh.her_permille(sh.her_splitmix64(&rng) & 1023, 1024)
		if r1000 < noise_pm {
			y_bit ~= 1
		}
		y_word := u32(0xF_FFFF) if y_bit != 0 else u32(0)
		x24 := x6 | (x6 << 6) | (x6 << 12) | (x6 << 18)
		_ = phx.phx_w3_step(pw, x24, 0, y_word)
		ops^ += 24
	}
	snap.bank = pw.bank
	snap.bank_n = pw.bank_n
	snap.winner = pw.model[0][0]
	snap.out_w = 1
	hits: u64 = 0
	for x := u64(0); x < 64; x += 1 {
		if w1_gw_eval_bit(&snap, x) == ((tt_true >> x) & 1) {
			hits += 1
		}
	}
	ops^ += 64 * 8
	acc_pm = sh.her_permille(hits, 64)
	return
}

// Build exact sl.Samples row encodings for 4 binary inputs mapped to +-16.
// CRITICAL: index `x := (i >> 1) & 15` so BOTH even (fit) and odd (holdout) rows span all 16 truth assignments!
w1_make_sl_xor_dataset :: proc(tt: u64, invert_target: bool = false) -> (xs: sl.Samples, ys: sl.Targets) {
	for i := 0; i < 128; i += 1 {
		x := (i >> 1) & 15
		v: sl.Vec
		for b := 0; b < 4; b += 1 {
			v[b] = 16 if ((x >> uint(b)) & 1) != 0 else -16
		}
		xs[i] = v
		bit := int((tt >> uint(x & 15)) & 1)
		if invert_target { bit = 1 - bit }
		ys[i] = 64 if bit == 1 else 0
	}
	return
}

w1_eval_sl2_tt16 :: proc(first: ^[2]sl.Neuron, last: sl.Neuron) -> (tt16: u64, ok: bool) {
	xs, _ := w1_make_sl_xor_dataset(0)
	last_arr := [1]sl.Neuron{last}
	for x := 0; x < 16; x += 1 {
		r := sl.eval_2layer_mlp_exact(first[:], last_arr[:], xs[x << 1][:])
		if r.status_u8 != 0 { return 0, false }
		if r.result_u64 >= 32 {
			tt16 |= u64(1) << uint(x)
		}
	}
	return tt16, true
}
