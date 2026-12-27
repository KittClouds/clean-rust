package elitzur_a001

// ELITZUR-A001 Module 4: Direct Scientific Collision with PHYSIS / TOMOGRAPHIA's Zero-Scar Wall!
// Models scar-sensitive living memory gel cells (K_cold = 16, K_hot = 96):
//   - A cold cell (K = 16) is transparent to the resonant probe (opacity = 0).
//   - A conditioned/hot cell (K = 96) is resonant/absorptive (opacity = 1_000_000 ppm), AND any absorbed
//     probe permanently scars its stored permeability memory (K -> K + 20, destroying exact memory state!).
// Compares Classical Direct Probing vs Classic EV (1993) vs Kwiat Zeno (N = 16, 32, 64, 128) on
// 256 living gel cells (128 hot + 128 cold) under matched single-shot query budgets:
//   - Measures Classification Accuracy AND Permanent Gel Memory Scar Rate!
// Zero floats, zero heap allocations, zero `do`.

Gel_Probe_Stats :: struct {
	cells_total:      int,
	hot_total:        int,
	cold_total:       int,
	classified_ok:    int,
	hot_scarred:      int, // hot cells whose stored permeability K was permanently altered by the probe!
	hot_preserved:    int, // hot cells detected WITHOUT scarring their stored permeability K!
	mean_scar_dk_x100: u32, // mean |K_after - K_before| across hot cells, scaled x100
}

elz_probe_living_gel :: proc "contextless" (
	mode:      int, // 0 = Classical direct probe, 1 = Classic EV 1993, 2 = Kwiat Zeno(sp)
	sp:        Pythag_Splitter,
	n_hot:     int,
	n_cold:    int,
	seed:      u64,
) -> (st: Gel_Probe_Stats) {
	st.hot_total = n_hot
	st.cold_total = n_cold
	st.cells_total = n_hot + n_cold

	mf := elz_sweep_minefield(mode, sp, n_hot, n_cold, seed)
	// Classical probe detects the hot cell by absorbing the pulse (classified OK, but 100% scarred!).
	// EV/Zeno detects hot via either Port A (unscarred!) or Boom (scarred!).
	st.hot_scarred   = mf.bombs_detonated
	st.hot_preserved = mf.bombs_ifm
	st.classified_ok = mf.bombs_ifm + mf.bombs_detonated + mf.empty_correct
	if n_hot > 0 {
		// Each scarred cell suffers permanent ΔK = +20
		st.mean_scar_dk_x100 = u32((st.hot_scarred * 20 * 100) / n_hot)
	}
	return st
}
