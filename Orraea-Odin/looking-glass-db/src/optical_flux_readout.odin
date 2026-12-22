package looking_glass_db

import "core:math"
import cbwa "../../cbwa-v2/src"

// ============================================================================
// looking-glass-db-a009 · Vacuum-Gated RDR Equation 1 & Semantic-Floored
// Optical Flux / Lens / Reciprocal-Bridge Readout.
//
// 1. Ground-State Vacuum channel (theta_vac) breaks shift-invariance of softmax
//    so out-of-domain probability mass drains into Belnap Unknown (p_vac)
//    while preserving exact conservation: p_vac + sum_c R+(c) == 1.0.
// 2. Semantic floor gate sem_gate(s0, theta_floor) ensures high graph flux
//    cannot boost unrelated/OOD spans below theta_floor.
// 3. Zero warm heap allocations; all workspaces caller-owned (allocate > 8 KiB
//    on heap via new(Optical_RDR_Workspace)).
// ============================================================================

OPT_FLUX_DEFAULT_THETA_FLOOR :: 0.42
OPT_FLUX_FLOOR_RAMP          :: 0.15
OPT_FLUX_VAC_THRESHOLD       :: 0.50
OPT_FLUX_VAC_MARGIN          :: 0.03
OPT_FLUX_LOO_ALPHA           :: 0.10

Optical_Fusion_Config :: struct {
	name:            string,
	alpha_flux:      f64,
	alpha_well:      f64,
	alpha_recip:     f64,
	theta_floor:     f64,
	theta_vac:       f64,
	lambda_hat_plus: f64,
	temperature:     f64,
}

Optical_RDR_Workspace :: struct {
	rdr:             RDR_Workspace,
	opt_term:        [RDR_MAX_CANDIDATES]f64,
	sem_gate:        [RDR_MAX_CANDIDATES]f64,
	root_cos:        [RDR_MAX_CANDIDATES]f64,
	flux_norm:       [RDR_MAX_CANDIDATES]f64,
	belnap_labels:   [RDR_MAX_CANDIDATES]Belnap_4Val,
	depth_vac_acc:   [RDR_DEPTH]cbwa.Double_Double,
	p_vac:           f64,
	max_support:     f64,
	query_abstained: bool,
}

// Smooth semantic floor: 0.0 at or below theta_floor, linear ramp to 1.0 at
// theta_floor + 0.15. Strictly prevents graph flux from inflating OOD garbage.
sem_floor_gate :: #force_inline proc "contextless" (s0, theta_floor: f64) -> f64 {
	return clamp((s0 - theta_floor) / OPT_FLUX_FLOOR_RAMP, 0.0, 1.0)
}

// Vacuum-gated depth-balanced global readout accumulated strictly in cbwa.Double_Double.
// Exact conservation invariant: p_vacuum_out^ + sum_{c=0..<candidate_count} output[c] == 1.0.
rdr_vacuum_depth_balanced_readout :: proc(
	logits:             []f64,
	state_depths:       []u8,
	state_count:        int,
	candidate_count:    int,
	theta_vac:          f64,
	temperature:        f64,
	output:             []f64,
	p_vacuum_out:       ^f64,
	depth_accumulators: []cbwa.Double_Double,
	depth_vac_acc:      []cbwa.Double_Double = nil,
) -> RDR_Status {
	if candidate_count <= 0 || candidate_count > RDR_MAX_CANDIDATES ||
		state_count < 0 || state_count > RDR_MAX_STATES ||
		len(state_depths) < state_count || len(output) < candidate_count ||
		len(depth_accumulators) < RDR_DEPTH*RDR_MAX_CANDIDATES ||
		len(logits) < state_count*candidate_count ||
		p_vacuum_out == nil ||
		temperature <= 0.0 || math.is_nan(temperature) || math.is_inf(temperature) ||
		math.is_nan(theta_vac) || math.is_inf(theta_vac) {
		return .Invalid_Input
	}
	for i in 0..<candidate_count do output[i] = 0.0
	p_vacuum_out^ = 0.0
	if state_count == 0 do return .Ok

	depth_state_counts: [RDR_DEPTH]int
	for s in 0..<state_count {
		depth := int(state_depths[s])
		if depth < 0 || depth >= RDR_DEPTH do return .Invalid_Input
		depth_state_counts[depth] += 1
	}
	active_depths := 0
	for cnt in depth_state_counts do if cnt > 0 do active_depths += 1
	if active_depths == 0 do return .Ok

	accumulators := depth_accumulators[:RDR_DEPTH*RDR_MAX_CANDIDATES]
	for &v in accumulators do v = {}
	local_vac_acc: [RDR_DEPTH]cbwa.Double_Double
	vac_acc := depth_vac_acc[:RDR_DEPTH] if (depth_vac_acc != nil && len(depth_vac_acc) >= RDR_DEPTH) else local_vac_acc[:]
	for &v in vac_acc do v = {}

	for s in 0..<state_count {
		row := logits[s*candidate_count:(s+1)*candidate_count]
		m := theta_vac
		for val in row {
			if math.is_nan(val) || math.is_inf(val) do return .Invalid_Input
			if val > m do m = val
		}
		e_vac := math.exp((theta_vac - m) / temperature)
		z := cbwa.Double_Double{hi = e_vac}
		for val in row {
			z = cbwa.dd_add(z, math.exp((val - m) / temperature))
		}
		denom := z.hi + z.lo
		if denom <= 0.0 || math.is_nan(denom) || math.is_inf(denom) do return .Invalid_Input
		depth := int(state_depths[s])
		p_vac_s := e_vac / denom
		vac_acc[depth] = cbwa.dd_add(vac_acc[depth], p_vac_s)
		for c in 0..<candidate_count {
			p := math.exp((row[c] - m) / temperature) / denom
			at := depth*RDR_MAX_CANDIDATES + c
			accumulators[at] = cbwa.dd_add(accumulators[at], p)
		}
	}

	vac_total := cbwa.Double_Double{}
	for depth in 0..<RDR_DEPTH {
		cnt := depth_state_counts[depth]
		if cnt == 0 do continue
		inv_scale := 1.0 / (f64(cnt) * f64(active_depths))
		vac_total = cbwa.dd_add(vac_total, (vac_acc[depth].hi + vac_acc[depth].lo) * inv_scale)
		for c in 0..<candidate_count {
			acc := accumulators[depth*RDR_MAX_CANDIDATES + c]
			val := (acc.hi + acc.lo) * inv_scale
			out := cbwa.dd_add(cbwa.Double_Double{hi = output[c]}, val)
			output[c] = out.hi + out.lo
		}
	}
	p_vacuum_out^ = vac_total.hi + vac_total.lo
	return .Ok
}

// Compute four-state algebraic RDR scores with semantic-floored optical flux,
// shared conceptual-well affinity, reciprocal bridge consistency, and the
// calibrated Ground-State Vacuum channel. Zero heap allocations.
optical_fused_rdr_scores :: proc(
	query:             []f64,
	entity_ids:        []u64,
	candidate_vectors: []f64,
	bridge_vectors:    []f64,
	coherent:          []bool,
	phi_plus:          []f64,
	well_affinity:     []f64,
	recip_bonus:       []f64,
	dim:               int,
	cfg:               Optical_Fusion_Config,
	ws:                ^Optical_RDR_Workspace,
) -> (count: int, expanded: u32, status: RDR_Status) {
	count = len(entity_ids)
	if ws == nil || dim <= 0 || count == 0 || count > RDR_MAX_CANDIDATES ||
		len(query) < dim || len(candidate_vectors) < count*dim ||
		len(bridge_vectors) < count*dim || len(coherent) < count {
		return 0, 0, .Invalid_Input
	}
	tau := cfg.temperature if cfg.temperature > 0.0 else RDR_TEMPERATURE
	rdr := &ws.rdr
	state_storage := rdr.state_vectors[:]
	state := state_storage[:SEMANTIC_DIM]
	next_state := state_storage[SEMANTIC_DIM:2*SEMANTIC_DIM]
	root := state_storage[2*SEMANTIC_DIM:]
	if dim > len(state) || !rdr_normalize(query[:dim], root[:dim]) {
		return 0, 0, .Degenerate_Vector
	}
	copy(state[:dim], root[:dim])

	// Precompute root cosines, normalized constructive flux, semantic floor gate,
	// and bounded optical structural potential once per candidate.
	phi_max_q := 1.0
	if phi_plus != nil && len(phi_plus) >= count {
		for c in 0..<count {
			if phi_plus[c] > phi_max_q && !math.is_nan(phi_plus[c]) && !math.is_inf(phi_plus[c]) {
				phi_max_q = phi_plus[c]
			}
		}
	}
	log_phi_ref := math.ln(1.0 + phi_max_q)
	for c in 0..<count {
		s0 := rdr_cosine(root[:dim], candidate_vectors[c*dim:(c+1)*dim], dim)
		ws.root_cos[c] = s0
		fn := 0.0
		if phi_plus != nil && len(phi_plus) >= count {
			pv := max(0.0, phi_plus[c])
			if !math.is_nan(pv) && !math.is_inf(pv) && log_phi_ref > 0.0 {
				fn = math.ln(1.0 + pv) / log_phi_ref
			}
		}
		ws.flux_norm[c] = fn
		wa := clamp(well_affinity[c], 0.0, 1.0) if (well_affinity != nil && len(well_affinity) >= count) else 0.0
		rb := clamp(recip_bonus[c], 0.0, 1.0) if (recip_bonus != nil && len(recip_bonus) >= count) else 0.0
		gate := sem_floor_gate(s0, cfg.theta_floor)
		ws.sem_gate[c] = gate
		ws.opt_term[c] = gate * (cfg.alpha_flux*fn + cfg.alpha_well*wa + cfg.alpha_recip*rb)

		rdr.union_ids[c] = entity_ids[c]
		rdr.state_logits[c] = s0 + ws.opt_term[c]
	}

	rdr.used_pivot_count = 0
	rdr.state_depths[0] = 0
	rdr.state_count = 1
	for step in 1..<RDR_DEPTH {
		prior_row := rdr.state_logits[(step-1)*count:step*count]
		pivot_index, pick_status := rdr_select_mmr_pivot(entity_ids, prior_row, candidate_vectors, dim, rdr.used_pivots[:rdr.used_pivot_count])
		if pick_status != .Ok do return count, expanded, pick_status
		rdr.used_pivots[rdr.used_pivot_count] = entity_ids[pivot_index]
		rdr.used_pivot_count += 1
		pivot := candidate_vectors[pivot_index*dim:(pivot_index+1)*dim]
		bridge := bridge_vectors[pivot_index*dim:(pivot_index+1)*dim]
		update_status := rdr_update_state(state[:dim], pivot, bridge, next_state[:dim], coherent[pivot_index])
		if update_status == .Invalid_Input do return count, expanded, update_status
		copy(state[:dim], next_state[:dim])
		row_start := step * count
		for c in 0..<count {
			rdr.state_logits[row_start+c] = rdr_cosine(state[:dim], candidate_vectors[c*dim:(c+1)*dim], dim) + ws.opt_term[c]
		}
		rdr.state_depths[step] = u8(step)
		rdr.state_count = step + 1
		expanded += 1
	}

	for c in 0..<count do rdr.union_scores[c] = 0.0
	readout := rdr.readout[:count]
	status = rdr_vacuum_depth_balanced_readout(
		rdr.state_logits[:RDR_DEPTH*count],
		rdr.state_depths[:RDR_DEPTH],
		RDR_DEPTH,
		count,
		cfg.theta_vac,
		tau,
		readout,
		&ws.p_vac,
		rdr.depth_accumulators[:],
		ws.depth_vac_acc[:],
	)
	if status != .Ok do return count, expanded, status
	copy(rdr.union_scores[:count], readout)

	max_sup := 0.0
	for c in 0..<count {
		if rdr.union_scores[c] > max_sup do max_sup = rdr.union_scores[c]
	}
	ws.max_support = max_sup
	ws.query_abstained = (ws.p_vac >= OPT_FLUX_VAC_THRESHOLD) || (max_sup < cfg.lambda_hat_plus)
	if ws.query_abstained {
		for c in 0..<count do ws.belnap_labels[c] = .Unknown
	} else {
		for c in 0..<count {
			ws.belnap_labels[c] = belnap_classify(rdr.union_scores[c], 0.0, cfg.lambda_hat_plus, 1.0)
		}
	}
	return count, expanded, .Ok
}

// Lower empirical quantile helper (sorted ascending copy via caller scratch).
// Used for honest Leave-One-Out (LOO) theta_vac and split-conformal lambda_hat_plus.
opt_flux_lower_quantile :: proc(values: []f64, alpha: f64, scratch: []f64) -> (q: f64, ok: bool) {
	n := len(values)
	if n == 0 || len(scratch) < n || alpha <= 0.0 || alpha >= 1.0 do return 0.0, false
	copy(scratch[:n], values)
	conformal_sort(scratch[:n])
	idx := conformal_lower_index(n, alpha)
	return scratch[idx], true
}
