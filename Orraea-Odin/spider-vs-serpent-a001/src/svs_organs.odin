package svs_a001

// ============================================================================
// SPIDER vs SERPENT · Combinatorix a001 · 7 Live Frozen Tile-Tech Seed Organs
//
// Live read-only donors (100% untouched):
//   0. CAP    -> cap-frozen/src  (080): Cap_Model, cap_observe_online, cap_try_crystallize_step, cap_factor_eval
//   1. WALSH  -> walshveil/src   (067): wv.fwht_column (spectral shrinkage over XOR-dyadic basis)
//   2. YGG    -> yggdrasil/src   (061): ygg.depth_bin (2-adic ultrametric depth basis)
//   3. HOLO   -> holo/src        (019): holo_bind_gf2, holo_add_hv_i32, holo_unbind_i32_gf2, holo_dot_i32_hv_gf2, holo_decay_vdc_i32
//   4. CREDIT -> credit/src      (021): PINS6_Schmitt_32, crd_pins6_get_i4/set_i4, crd_clamp
//   5. QST    -> qst-v3/src      (075): q3.Tracker (.ONE_HOT), q3.Chain, q3.step
//   6. HOMEOS -> homeostasis/src (016): hm.hm_rmsnorm_deferred, hm.hm_isqrt_u128
//
// Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// Zero heap allocations in hot loop.
// ============================================================================

import "base:runtime"
import cap "../../cap-frozen/src"
import wv  "../../walshveil/src"
import ygg "../../yggdrasil/src"
import hl  "../../holo/src"
import crd "../../credit/src"
import q3  "../../qst-v3/src"
import hm  "../../homeostasis/src"

SVS_MAGIC    :: u32(0x5356_5301) // "SVS\x01"
SVS_N        :: 16
SVS_N_ORGANS :: 7
SVS_N_QUARTS :: 35 // C(7, 4)
SVS_N_HABS   :: 6

Svs_Organ_Kind :: enum u8 {
	CAP    = 0, // Rank-1 outer-product law crystallizer (factors F only for prediction!)
	WALSH  = 1, // 16-bin XOR-dyadic Walsh-Hadamard spectral learner
	YGG    = 2, // 5-bin 2-adic ultrametric depth learner
	HOLO   = 3, // Superposed GF(2) 1024-dim i32 associative memory (VdC decayed)
	CREDIT = 4, // 16-bin circulant learner + PINS6 Schmitt hysteresis credit gate
	QST    = 5, // Competing-evidence conditional splitter (learns spatial OR ctx_in sign gate!)
	HOMEOS = 6, // Row/col marginal learner + live RMSNorm metabolic corridor governor
}

Svs_Topology :: enum u8 {
	SPIDER  = 0, // Spatial recurrence: symmetric 4-organ mesh (4 perimeter + 2 diagonals = 6 edges)
	SERPENT = 1, // Sequential recurrence: A->B->C->D spine + C<->B inner loop + D->A outer loop = 6 edges
}

Svs_Habitat :: enum u8 {
	H1_CHIMERA_SIM   = 0, // Simultaneous spatial chimera: (a^b)&1==0 ? RANK1 : XOR_DYADIC
	H2_NOISY_SHIFT   = 1, // Unannounced temporal shift (RANK1->XOR->2ADIC->RANK1) + 12.5% corruption
	H3_COMP_RESIDUAL = 2, // Additive multi-basis composition: RANK1 + XOR_DYADIC + ULTRA_2ADIC
	H4_DEEP_CASCADE  = 3, // Nonlinear cascade: (RANK1>=0 ? +XOR : -XOR + 2ADIC)
	H5_LOCAL_DRIFT   = 4, // Stable global RANK1 + drifting local quadrant/circulant exceptions
	H6_PURE_NOISE    = 5, // Zero-mean random null control (tests metabolic stability / anti-hallucination)
}

// Shared read-only Holo basis keys (4 KiB, built once deterministically, zero per-creature overhead).
Svs_Holo_Basis :: struct {
	row_k:  [SVS_N]hl.Holo_Vec,
	col_k:  [SVS_N]hl.Holo_Vec,
	v_unit: hl.Holo_Vec,
}

// Unified fixed-size organ container so SPIDER and SERPENT hold byte-identical organ structs!
Svs_Organ :: struct {
	kind:        Svs_Organ_Kind,
	_pad0:       [3]u8,
	tick:        u32,
	// CAP live state (predicts strictly from crystallized active Cap_Factors, never raw 256-cell E!)
	cap_m:       cap.Cap_Model,
	// WALSH live state (16 XOR-dyadic Q4 accumulators + denoised table via wv.fwht_column)
	wv_acc:      [16]i32,
	wv_den:      [16]i32,
	// YGG live state (5 depth-bin Q4 accumulators)
	ygg_acc:     [5]i32,
	// HOLO live state (1024-dim GF(2) i32 bank + VdC clock)
	holo_acc:    [hl.HOLO_DIM]i32,
	holo_clk:    u32,
	// CREDIT live state (16 circulant Q4 accumulators + live PINS6_Schmitt_32!)
	crd_acc:     [16]i32,
	pins:        crd.PINS6_Schmitt_32,
	// QST live state (live qst-v3 ONE_HOT tracker + 4 candidate binary gates: xor&1, a>=8, b>=8, ctx>=0)
	q3_tr:       q3.Tracker,
	q3_ch:       q3.Chain,
	qst_ev:      [4]i32,      // decayed goodness per candidate gate feature
	qst_val:     [4][2]i32,   // Q4 mean target per (gate f, polarity v in {0,1})
	qst_sgn_ev:  [4][2]i32,   // Q4 sign-modulation correlation with ctx_in (for cascade/chimera!)
	qst_active:  u8,
	_pad1:       [3]u8,
	// HOMEOS live state (row + col Q4 marginals normalized via live hm.hm_rmsnorm_deferred!)
	hm_row:      [16]i32,
	hm_col:      [16]i32,
	hm_norm_row: [16]i32,
	hm_norm_col: [16]i32,
	hm_scale_q8: i32,
	// Shared local error EWMA (Q4) for confidence reporting
	err_ewma:    i32,
}

Svs_Receipt_64 :: struct #align(64) {
	magic_ver:        u32,
	n_quartets:       u16,
	n_habitats:       u16,
	spider_wins:      u32,
	serpent_wins:     u32,
	ties:             u32,
	perm_spider_diff: u32,
	organ_bytes:      u32,
	creature_bytes:   u32,
	msgs_per_tick:    u32,
	_pad_r:           u32,
	origin_root:      u64,
	reserved:         [16]u8,
}
#assert(size_of(Svs_Receipt_64) == 64 && align_of(Svs_Receipt_64) == 64)

svs_sm64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9E37_79B9_7F4A_7C15
	z := s^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

svs_chain :: #force_inline proc "contextless" (prev, a, b, c: u64) -> u64 {
	h := prev ~ 0xCBF2_9CE4_8422_2325
	h = (h ~ a) * 0x1000_0000_1B3
	h = (h ~ b) * 0x1000_0000_1B3
	h = (h ~ c) * 0x1000_0000_1B3
	h = (h ~ (h >> 33)) * 0xFF51_AFD7_ED55_8CCD
	h = (h ~ (h >> 33)) * 0xC4CE_B9FE_1A85_EC53
	return h ~ (h >> 33)
}

svs_abs :: #force_inline proc "contextless" (x: i32) -> i32 {
	return -x if x < 0 else x
}

svs_ygg_depth :: #force_inline proc "contextless" (a, b: int) -> int {
	context = runtime.default_context()
	return ygg.depth_bin(u64(a), u64(b), 4)
}

svs_build_holo_basis :: proc "contextless" () -> (hb: Svs_Holo_Basis) {
	rng := hl.holo_rng_seed(0x5653_484F_4C4F_0001)
	for i in 0 ..< SVS_N { hb.row_k[i] = hl.holo_rng_vec(&rng) }
	for i in 0 ..< SVS_N { hb.col_k[i] = hl.holo_rng_vec(&rng) }
	hb.v_unit = hl.holo_rng_vec(&rng)
	return
}

svs_organ_init :: proc "contextless" (o: ^Svs_Organ, kind: Svs_Organ_Kind) {
	o^ = {}
	o.kind = kind
	o.q3_tr = q3.Tracker{mode = .ONE_HOT}
	o.hm_scale_q8 = 64
	o.err_ewma = 64
}

// Predict strictly from `o` using live frozen donor math (ZERO memorization tables!).
// Returns integer prediction `pred` in [-12..+12] and confidence `conf` in [1..16].
svs_organ_predict :: proc "contextless" (
	o: ^Svs_Organ,
	hb: ^Svs_Holo_Basis,
	a, b: int,
	ctx_in: i32,
) -> (pred: i32, conf: i32) {
	switch o.kind {
	case .CAP:
		// Predict strictly from crystallized active Cap_Factors (NO raw E memorization!).
		sum: i32 = 0
		act: i32 = 0
		for i in 0 ..< cap.CAP_MAX_F {
			f := &o.cap_m.factors[i]
			if f.state == u8(cap.Cap_Factor_State.ACTIVE) {
				sum += cap.cap_factor_eval(f, a, b)
				act += 1
			}
		}
		pred = crd.crd_clamp(sum, -12, 12)
		conf = 12 if act > 0 else 2

	case .WALSH:
		pred = crd.crd_clamp((o.wv_den[(a ~ b) & 15] + 8) >> 4, -12, 12)
		conf = crd.crd_clamp(16 - (o.err_ewma >> 3), 2, 16)

	case .YGG:
		d := svs_ygg_depth(a, b)
		pred = crd.crd_clamp((o.ygg_acc[d] + 8) >> 4, -12, 12)
		conf = crd.crd_clamp(16 - (o.err_ewma >> 3), 2, 16)

	case .HOLO:
		k_ab := hl.holo_bind_gf2(hb.row_k[a & 15], hb.col_k[b & 15])
		ub: [hl.HOLO_DIM]i32
		hl.holo_unbind_i32_gf2(o.holo_acc[:], k_ab, ub[:])
		vu := hb.v_unit
		dot := hl.holo_dot_i32_hv_gf2(ub[:], vu[:])
		// Stored weight was scaled << 2, dot multiplies by 1024 -> >> 12 recovers integer target!
		val := i32((dot + 2048) >> 12) if dot >= 0 else -i32(((-dot) + 2048) >> 12)
		pred = crd.crd_clamp(val, -12, 12)
		conf = crd.crd_clamp(16 - (o.err_ewma >> 3), 2, 16)

	case .CREDIT:
		idx := (a - b) & 15
		pred = crd.crd_clamp((o.crd_acc[idx] + 8) >> 4, -12, 12)
		// Stability confidence from live PINS6 nibble!
		nib := crd.crd_pins6_get_i4(&o.pins, u32(idx))
		conf = crd.crd_clamp(8 + nib, 2, 16)

	case .QST:
		// Conditional splitter across 4 generic binary gates: 0=(a^b)&1, 1=(a>=8), 2=(b>=8), 3=(ctx_in>=0)!
		gf := int(o.qst_active & 3)
		fv := svs_qst_feat(gf, a, b, ctx_in)
		base_v := (o.qst_val[gf][fv] + 8) >> 4
		// If gate 3 (ctx_in) or spatial gate learned a sign-inversion modulation on ctx_in, apply it!
		sgn_c := o.qst_sgn_ev[gf][fv]
		mod_v: i32 = 0
		if sgn_c < -24 && ctx_in != 0 {
			mod_v = -(ctx_in << 1) // flips +ctx_in -> -ctx_in!
		}
		pred = crd.crd_clamp(base_v + mod_v, -12, 12)
		conf = crd.crd_clamp(16 - (o.err_ewma >> 3), 2, 16)

	case .HOMEOS:
		// Row + col marginals scaled by live RMSNorm corridor!
		r := o.hm_norm_row[a & 15]
		c := o.hm_norm_col[b & 15]
		raw := ((r + c) * o.hm_scale_q8) >> 14
		pred = crd.crd_clamp(raw, -12, 12)
		conf = crd.crd_clamp(16 - (o.err_ewma >> 3), 2, 16)
	}
	return
}

svs_qst_feat :: #force_inline proc "contextless" (f, a, b: int, ctx_in: i32) -> int {
	switch f {
	case 0: return (a ~ b) & 1
	case 1: return 1 if a >= 8 else 0
	case 2: return 1 if b >= 8 else 0
	case 3: return 1 if ctx_in >= 0 else 0
	}
	return 0
}

// Update organ `o` strictly AFTER prediction, given target signal and plasticity gate `gate_q8 in [0..256]`.
svs_organ_update :: proc "contextless" (
	o: ^Svs_Organ,
	hb: ^Svs_Holo_Basis,
	a, b: int,
	target: i32,
	ctx_in: i32,
	gate_q8: i32,
) {
	o.tick += 1
	p_now, _ := svs_organ_predict(o, hb, a, b, ctx_in)
	ae := svs_abs(target - p_now)
	o.err_ewma = o.err_ewma - (o.err_ewma >> 4) + (min(ae, 12) << 1)

	if gate_q8 <= 0 { return }
	tgt := crd.crd_clamp(target, -12, 12)
	// Effective Q4 step size: gate_q8 in [64..256] -> step_shift in {5, 4, 3} (zero div!)
	step_sh: uint = 3 if gate_q8 >= 224 else (4 if gate_q8 >= 128 else 5)

	switch o.kind {
	case .CAP:
		// Live CAP online observation + periodic crystallization every 32 ticks!
		if gate_q8 >= 128 {
			cap.cap_observe_online(&o.cap_m, a & 15, b & 15, tgt, true)
			if (o.tick & 31) == 0 {
				_ = cap.cap_try_crystallize_step(&o.cap_m, true, true)
			}
		}

	case .WALSH:
		idx := (a ~ b) & 15
		err_q4 := (tgt << 4) - o.wv_acc[idx]
		o.wv_acc[idx] = crd.crd_clamp(o.wv_acc[idx] + (err_q4 >> step_sh), -256, 256)
		// Periodically apply live walshveil FWHT spectral shrinkage (denoises high-freq outlier noise)!
		if (o.tick & 15) == 0 {
			spec: [16]i64
			for i in 0 ..< 16 { spec[i] = i64(o.wv_acc[i]) }
			wv.fwht_column(spec[:]) // LIVE walshveil call!
			for i in 0 ..< 16 {
				if spec[i] > 24 { spec[i] -= 12 }
				else if spec[i] < -24 { spec[i] += 12 }
				else { spec[i] = 0 }
			}
			wv.fwht_column(spec[:])
			for i in 0 ..< 16 { o.wv_den[i] = i32(spec[i] >> 4) }
		} else {
			o.wv_den[idx] = o.wv_acc[idx]
		}

	case .YGG:
		d := svs_ygg_depth(a, b)
		err_q4 := (tgt << 4) - o.ygg_acc[d]
		o.ygg_acc[d] = crd.crd_clamp(o.ygg_acc[d] + (err_q4 >> step_sh), -256, 256)

	case .HOLO:
		// Live HOLO VdC decay + GF(2) bind/bundle!
		hl.holo_decay_vdc_i32(o.holo_acc[:], o.holo_clk, 6)
		o.holo_clk += 1
		w_add := crd.crd_clamp((tgt - p_now) << 2, -24, 24)
		if gate_q8 < 128 { w_add >>= 1 }
		if w_add != 0 {
			k_ab := hl.holo_bind_gf2(hb.row_k[a & 15], hb.col_k[b & 15])
			pair := hl.holo_bind_gf2(k_ab, hb.v_unit)
			hl.holo_add_hv_i32(o.holo_acc[:], pair[:], w_add)
		}

	case .CREDIT:
		idx := (a - b) & 15
		nib := crd.crd_pins6_get_i4(&o.pins, u32(idx))
		// Live PINS6 Schmitt hysteresis: if slot is pinned stable (nib >= 4) and error is an outlier jump, damp update!
		loc_sh := step_sh
		if nib >= 4 && ae >= 5 { loc_sh += 2 }
		err_q4 := (tgt << 4) - o.crd_acc[idx]
		o.crd_acc[idx] = crd.crd_clamp(o.crd_acc[idx] + (err_q4 >> loc_sh), -256, 256)
		dn: i32 = 1 if ae <= 1 else -1
		crd.crd_pins6_set_i4(&o.pins, u32(idx), nib + dn)

	case .QST:
		// Score all 4 candidate binary gates counterfactually, then feed best gate to live qst-v3 ONE_HOT tracker!
		best_f := 0
		best_sc: i32 = -1000
		for f in 0 ..< 4 {
			fv := svs_qst_feat(f, a, b, ctx_in)
			pf := (o.qst_val[f][fv] + 8) >> 4
			if o.qst_sgn_ev[f][fv] < -24 && ctx_in != 0 { pf = crd.crd_clamp(pf - (ctx_in << 1), -12, 12) }
			sc := 4 - min(svs_abs(tgt - pf), 4)
			o.qst_ev[f] = o.qst_ev[f] - (o.qst_ev[f] >> 4) + (sc << 3)
			if o.qst_ev[f] > best_sc { best_sc = o.qst_ev[f]; best_f = f }

			err_q4 := (tgt << 4) - o.qst_val[f][fv]
			o.qst_val[f][fv] = crd.crd_clamp(o.qst_val[f][fv] + (err_q4 >> step_sh), -256, 256)
			if ctx_in != 0 {
				corr: i32 = 8 if ((tgt > 0 && ctx_in > 0) || (tgt < 0 && ctx_in < 0)) else -8
				o.qst_sgn_ev[f][fv] = crd.crd_clamp(o.qst_sgn_ev[f][fv] - (o.qst_sgn_ev[f][fv] >> 4) + corr, -128, 128)
			}
		}
		qrec := q3.step(&o.q3_tr, &o.q3_ch, u64(best_f & 3)) // LIVE qst-v3 call!
		if qrec.answer < 4 { o.qst_active = u8(qrec.answer) } else { o.qst_active = u8(best_f) }

	case .HOMEOS:
		ra := a & 15; cb := b & 15
		err_q4 := (tgt << 4) - ((o.hm_row[ra] + o.hm_col[cb]) >> 1)
		o.hm_row[ra] = crd.crd_clamp(o.hm_row[ra] + (err_q4 >> (step_sh + 1)), -256, 256)
		o.hm_col[cb] = crd.crd_clamp(o.hm_col[cb] + (err_q4 >> (step_sh + 1)), -256, 256)
		// Update RMSNorm corridor every 8 ticks via live homeostasis hm_rmsnorm_deferred!
		if (o.tick & 7) == 0 {
			hm.hm_rmsnorm_deferred(o.hm_row[:], o.hm_norm_row[:], 16)
			hm.hm_rmsnorm_deferred(o.hm_col[:], o.hm_norm_col[:], 16)
			er: u128 = 0
			for i in 0 ..< 16 {
				vr := i128(o.hm_row[i]); vc := i128(o.hm_col[i])
				er += u128(vr * vr + vc * vc)
			}
			rms := i32(hm.hm_isqrt_u128(er >> 5))
			o.hm_scale_q8 = crd.crd_clamp(rms << 2, 16, 256)
		}
	}
}
