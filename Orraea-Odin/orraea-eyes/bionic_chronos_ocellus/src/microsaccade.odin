package bionic_chronos_ocellus

// ============================================================================
// Organ III · Deterministic Micro-Saccade Retinotopy & Efference Cancellation
// Breaks Troxler blindness on static 8x8 scenes via deterministic shift + round-trip
// efference copy, cancelling self-motion to 0 false alarms while isolating
// exogenous movers verbatim! Zero floats.
// ============================================================================

Saccade_Result :: struct {
	static_edges:     [RETINA_PIXELS]u8, // 1 where static edge revealed by micro-saccade
	exo_residuals:    [RETINA_PIXELS]u8, // 1 where exogenous motion survived efference cancel
	static_edge_cnt:  u16,
	exo_residual_cnt: u16,
	troxler_spikes:   u16,               // zero-saccade baseline control
	digest:           u64,
}

@(private)
sample_clamped :: #force_inline proc "contextless" (scene: ^[RETINA_PIXELS]u32, x, y: int) -> u32 {
	cx := clamp(x, 0, RETINA_W - 1)
	cy := clamp(y, 0, RETINA_H - 1)
	return scene[cy * RETINA_W + cx]
}

// Run deterministic (+1, 0) forward micro-saccade followed by (-1, 0) return efference copy:
//   - scene_t0: scene before saccade (static Troxler baseline).
//   - scene_t1: scene during forward saccade (+1, 0).
//   - scene_t2: scene on return saccade (0, 0).
// If scene_t0 == scene_t1 == scene_t2 (purely static), round-trip residual MUST be identically 0!
// If an exogenous mover changed scene_t2 relative to scene_t0, exact mover pixels light up!
run_microsaccade_cycle :: proc "contextless" (
	scene_t0:    ^[RETINA_PIXELS]u32,
	scene_t1:    ^[RETINA_PIXELS]u32,
	scene_t2:    ^[RETINA_PIXELS]u32,
	contrast_q8: u16 = 32,
) -> Saccade_Result {
	res: Saccade_Result
	res.digest = chronos_fnv1a_init()

	// 1. Troxler zero-saccade baseline: compare scene_t0 against itself (dx=0, dy=0).
	for y in 0 ..< RETINA_H {
		for x in 0 ..< RETINA_W {
			st: DVS_Pixel_State
			dvs_pixel_init(&st, scene_t0[y * RETINA_W + x], contrast_q8)
			_, em := dvs_step(&st, scene_t0[y * RETINA_W + x], 0, u16(x), u16(y), 0)
			if em {
				res.troxler_spikes += 1
			}
		}
	}

	// 2. Forward micro-saccade (efference shift dx=+1, dy=0): reveals static edges!
	latched: [RETINA_PIXELS]DVS_Pixel_State
	for y in 0 ..< RETINA_H {
		for x in 0 ..< RETINA_W {
			idx := y * RETINA_W + x
			dvs_pixel_init(&latched[idx], sample_clamped(scene_t0, x, y), contrast_q8)
			_, em := dvs_step(&latched[idx], sample_clamped(scene_t1, x + 1, y), 1, u16(x), u16(y), EV_FLAG_SACCADE_PHASE)
			if em {
				res.static_edges[idx] = 1
				res.static_edge_cnt += 1
				res.digest = chronos_fnv1a_step(res.digest, u64(idx) | (1 << 16))
			}
		}
	}

	// 3. Round-trip return micro-saccade (efference copy restores dx=0, dy=0):
	//    Predict exact self-motion intensity I_pred = scene_t0[x, y]. Any residual vs scene_t2[x, y]
	//    beyond contrast_q8 cannot be explained by self-motion => EXOGENOUS target!
	for y in 0 ..< RETINA_H {
		for x in 0 ..< RETINA_W {
			idx := y * RETINA_W + x
			pred_st: DVS_Pixel_State
			dvs_pixel_init(&pred_st, sample_clamped(scene_t0, x, y), contrast_q8)
			_, exo := dvs_step(&pred_st, sample_clamped(scene_t2, x, y), 2, u16(x), u16(y), EV_FLAG_EFF_CANCELLED)
			if exo {
				res.exo_residuals[idx] = 1
				res.exo_residual_cnt += 1
				res.digest = chronos_fnv1a_step(res.digest, u64(idx) | (2 << 16))
			}
		}
	}
	return res
}
