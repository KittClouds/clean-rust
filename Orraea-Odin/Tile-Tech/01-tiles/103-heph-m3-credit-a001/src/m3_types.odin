package heph_m3_credit

// ============================================================================
// HEPH-M3-CREDIT-A001 · Shared std430 ABI, 8 Credit Mechanisms & Habitats
//
// Strictly inherits frozen `hephaestus/src`, `tilewires/src`, `tilewires-a002/src`,
// and `heph-fano-mind-a001/src` (all 11 geometries x 5 latent materials).
// Zero floats in all computational structs/kernels. Zero `do`, `/`, or `%`.
// ============================================================================

import hfm "../../heph-fano-mind-a001/src"

M3_NODES     :: hfm.HFM_NODES
M3_MAX_WIRES :: hfm.HFM_MAX_WIRES
M3_TICKS     :: 128
M3_WG_SIZE   :: 128

Credit_Kind :: enum u32 {
	C0_HARNESS_RESIDUAL       = 0, // Original champion control (prescribed sensitivity mask)
	C1_UNIFORM_GLOBAL         = 1, // Minimal unguided control (uniform global error broadcast)
	C2_INT_ELIGIBILITY        = 2, // Conventional single-scale integer eligibility trace
	C3_CAUSAL_ANCESTRY        = 3, // Structural participation (wire-carried 7-bit ancestry mask)
	C4_DYADIC_ELIGIBILITY     = 4, // Multiscale temporal responsibility (fast/mid/slow shift traces)
	C5_LOCAL_PERTURBATION     = 5, // Acquired causal potency (local flip/shadow counterfactual delta)
	C6_COOPERATIVE_ATTRIBUTION = 6, // Joint organ contributions (pairwise synergy over solo marginal)
	C7_CIRCULATING_HYBRID     = 7, // Circulating hybrid (ancestry + dyadic traces + local perturbation)
}

M3_NUM_CREDITS :: 8

M3_Habitat_Kind :: enum u32 {
	H0_CLEAN_MULTI_HOP      = 0, // Clean multi-hop binding (immediate feedback)
	H1_DELAYED_CREDIT       = 1, // Delayed feedback (D_fb = 4 ticks) testing recurrence vs history
	H2_COOPERATIVE_XOR      = 2, // Purely synergistic XOR binding (zero solo correlation)
	H3_ABA_RESP_SWITCH      = 3, // Unannounced A -> B -> A responsibility switch & recovery
	H4_CORRUPT_CREDIT_STRESS = 4, // Silent credit-state corruption bursts + noise + phase test
}

M3_NUM_HABITATS :: 5

// Input task buffer (binding 0): exact 32 B std430 record per parallel episode.
M3_Task_32 :: struct {
	graph_idx:   u32,
	latent_kind: u32,
	credit_kind: u32,
	habitat:     u32,
	seed:        u32,
	conn_flags:  u32, // wire_kind(0..7) | delay(8..15) | width(16..23) | ablate(24..31)
	ticks:       u32,
	aux:         u32,
}
#assert(size_of(M3_Task_32) == 32)
#assert(offset_of(M3_Task_32, aux) == 28)

// Output buffer (binding 2): exact 32 B std430 record per parallel episode.
M3_Result_32 :: struct {
	correct_all:   u32, // exact 4-bit matches over evaluated ticks (t >= 16)
	eval_all:      u32, // total evaluated ticks
	correct_post:  u32, // late/return/synergy/post-burst exact matches
	eval_post:     u32, // evaluated ticks in focus window
	resp_a_b_pack: u32, // packed avg responsibility gain of organ A: regA(0..7)|regB(8..15)|retA(16..23)|coop(24..31)
	msgs_sent:     u32, // total packets transmitted (unweighted economics)
	cred_ops:      u32, // credit update / probe operations performed
	state_digest:  u32, // exact integer digest of final 7-node mind + credit state
}
#assert(size_of(M3_Result_32) == 32)
#assert(offset_of(M3_Result_32, state_digest) == 28)

M3_Cell_Summary :: struct {
	stage:         u32,
	geom:          hfm.Geom_Kind,
	latent:        hfm.Latent_Kind,
	credit:        Credit_Kind,
	habitat:       M3_Habitat_Kind,
	conn_name:     string,
	wire_kind:     u32,
	n_wires:       u32,
	organ_bytes:   u32,
	credit_bytes:  u32,
	episodes:      u32,
	acc_ppm:       u64,
	post_ppm:      u64,
	resp_a_reg_a:  u32, // 0..15 mean Q0 responsibility of organ A during Regime A
	resp_a_reg_b:  u32, // 0..15 mean Q0 responsibility of organ A during Regime B
	resp_a_ret_a:  u32, // 0..15 mean Q0 responsibility of organ A during Return-A
	coop_score:    u32, // 0..255 discovered cooperative synergy indicator
	msgs_per_ep:   u64,
	cred_ops_ep:   u64,
	digest_xor:    u32,
	drc_ok:        bool,
}

CREDIT_NAMES := [M3_NUM_CREDITS]string{
	"C0_HARNESS_RESIDUAL",
	"C1_UNIFORM_GLOBAL",
	"C2_INT_ELIGIBILITY",
	"C3_CAUSAL_ANCESTRY",
	"C4_DYADIC_ELIGIBILITY",
	"C5_LOCAL_PERTURBATION",
	"C6_COOPERATIVE_ATTRIBUTION",
	"C7_CIRCULATING_HYBRID",
}

M3_HABITAT_NAMES := [M3_NUM_HABITATS]string{
	"H0_CLEAN_MULTI_HOP",
	"H1_DELAYED_CREDIT",
	"H2_COOPERATIVE_XOR",
	"H3_ABA_RESP_SWITCH",
	"H4_CORRUPT_CREDIT_STRESS",
}

// Honest marginal credit-state byte overhead across 7 nodes (pure integer, measured).
m3_credit_bytes_total :: proc "contextless" (ck: Credit_Kind) -> u32 {
	switch ck {
	case .C0_HARNESS_RESIDUAL:        return 7   // 7 x 1 B gain (static sensitivity mask in harness)
	case .C1_UNIFORM_GLOBAL:          return 7   // 7 x 1 B gain
	case .C2_INT_ELIGIBILITY:         return 14  // 7 x (1 B gain + 1 B single trace)
	case .C3_CAUSAL_ANCESTRY:         return 14  // 7 x (1 B gain + 1 B 7-bit ancestry mask)
	case .C4_DYADIC_ELIGIBILITY:      return 28  // 7 x (1 B gain + 3 B fast/mid/slow traces)
	case .C5_LOCAL_PERTURBATION:      return 21  // 7 x (1 B gain + 2 B delta potency)
	case .C6_COOPERATIVE_ATTRIBUTION: return 35  // 7 x (1 B gain + 4 B pairwise synergy stats)
	case .C7_CIRCULATING_HYBRID:      return 42  // 7 x (1 B gain + 1 B anc + 3 B dyadic + 1 B pert)
	}
	return 7
}
