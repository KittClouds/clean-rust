package heph_mahoraga_a002

// ============================================================================
// HEPH-MAHORAGA-A002 (Tile #105) · Repaired Mahoraga Wheel Hephaestus Factorial
//
// Closes all 6 scientific audit seams from a001:
//   1. Blind Ambush: zero `shock` indicator passed to learner (pure blind echo).
//   2. Genuine Nemesis Synthesis: 64-program 2-step integer bytecode interpreter
//      over held-out per-episode novel targets (zero hardcoded target lookup).
//   3. Strict Aligned-Window Scoring: single shared `mh2_score_window` applies
//      discovered temporal alignment `lag` consistently to Bank, Base, Morphogen,
//      and Nemesis.
//   4. Reversible Quantum Mind Splitting: earned multi-context split (>=2 errs in
//      >=2 contexts) + reversible fusion when contexts reconverge for 4 calm ticks.
//   5. Independent MT4X Timelines: 4 parallel `(law, lag, score)` tuples with
//      strictly independent temporal lags `{0, 0, 4, 4}`.
//   6. Complete Compute Accounting: every single `mh2_eval_prog` call + FWHT/shield
//      step is billed directly to `work_ops` (zero unbilled evaluations).
//
// Plus: C4_WALSH_TRI_SHIELD (16-pt integer Walshveil FWHT spectral gate +
// blind Jester echo + Liquitsugi viscosity + reversible Quantum Mind) and
// host-side live CBWA v2.5 (`CBWA_ABI_V2_5`) cryptographic sealing gate!
//
// Zero floats, zero `do`, zero `/` or `%` in `src/*.odin`.
// ============================================================================

MH2_WG_SIZE       :: u32(128)
MH2_TICKS         :: u32(128)
MH2_EPISODES_CELL :: u32(4096)

MH2_NUM_A :: 4 // Core Acquirer
MH2_NUM_B :: 4 // Temporal / Counterfactual Engine
MH2_NUM_C :: 5 // Reflex / Ambush / Contextual / Walshveil Tri-Shield
MH2_NUM_D :: 3 // Memory Geometry / Crossover
MH2_NUM_E :: 2 // Observation Noise Regime
MH2_NUM_H :: 6 // Habitats

MH2_NUM_ARCHS :: MH2_NUM_A * MH2_NUM_B * MH2_NUM_C * MH2_NUM_D * MH2_NUM_E // 480
MH2_NUM_CELLS :: MH2_NUM_ARCHS * MH2_NUM_H                                 // 2,880

Mh2_Task_32 :: struct {
	a_core:   u32,
	b_temp:   u32,
	c_shield: u32,
	d_mem:    u32,
	e_noise:  u32,
	habitat:  u32,
	seed:     u32,
	ticks:    u32,
}

Mh2_Result_32 :: struct {
	correct_all:     u32,
	correct_post:    u32,
	switches:        u32,
	ambush_survived: u32, // measured strictly post-hoc by environment; never seen by learner
	work_ops:        u32, // 100% complete op count (every eval + FWHT + shield billed!)
	splits_fusions:  u32, // low 16 bits = ctx_splits, high 16 bits = ctx_fusions
	synth_hits:      u32, // morphogen crossover / nemesis bytecode synthesis hits
	state_digest:    u32,
}

#assert(size_of(Mh2_Task_32) == 32)
#assert(size_of(Mh2_Result_32) == 32)
