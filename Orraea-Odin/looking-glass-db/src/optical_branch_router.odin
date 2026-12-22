package looking_glass_db

import "core:math"
import "core:mem"
import bq "../../bionic-quant/src"

// ============================================================================
// looking-glass-db-a010 · 2D Geometric Vacuum Detector & 3-Branch Optical Router
// (Direct · Dwell · Vacuum) + Relay-Coherence Gate.
//
// 1. Centered 2D Query Geometry Telemetry (bridge.mean-centered space):
//      - Z_peak: Peak-to-plateau Z-score over background ranks 5..<M (M <= 32).
//      - R_bar_cloud: Spherical concentration of top-5 centered answers.
//      - V_conf: 0.5 * clamp(Z_peak / 4.0, 0, 1) + 0.5 * R_bar_cloud.
// 2. Leave-One-Query-Out (LOO) zero-peeking calibration strictly on judged queries.
// 3. 3-Branch Router:
//      - Vacuum: drains probability mass into Belnap Unknown (P_vac > 0.50,
//                exact conservation P_vac + sum_c R+(c) == 1.0).
//      - Direct: locks top-3 dense semantic winners (MRR Protection Law) and
//                applies conservative optical-flux RDR strictly to tail 3..9.
//      - Dwell:  replaces 1-hop floor with Relay-Coherence Floor
//                relay_cos(q, c) = max_{h in shared_lenses} min(<z0,e_h>, <e_h,e_c>).
// Zero warm heap allocations; allocate Optical_Router_Workspace via new().
// ============================================================================

OPT_ROUTER_PROFILE_M    :: 32
OPT_ROUTER_CLOUD_K      :: 5
OPT_ROUTER_RELAY_FLOOR  :: 0.42
OPT_ROUTER_Z_NORM_SCALE :: 4.0
OPT_ROUTER_MAX_QLENSES  :: 64

Optical_Branch :: enum u8 {
	Direct = 0,
	Dwell  = 1,
	Vacuum = 2,
}

Query_Optical_Profile :: struct {
	c0:          f64,
	z_peak:      f64,
	margin_1_10: f64,
	r_bar_cloud: f64,
	v_conf:      f64,
	sample_m:    int,
	ok:          bool,
}

Router_Thresholds :: struct {
	z_vac_hat:       f64,
	r_cloud_vac_hat: f64,
	c0_vac_hat:      f64,
	v_conf_vac_hat:  f64,
	z_direct_hat:    f64,
	cal_count:       int,
	valid:           bool,
}

Branch_Mode_Config :: struct {
	name:                string,
	direct_alpha_flux:   f64,
	direct_alpha_well:   f64,
	direct_alpha_recip:  f64,
	dwell_alpha_flux:    f64,
	dwell_alpha_well:    f64,
	dwell_alpha_recip:   f64,
	dwell_alpha_graph:   f64,
	theta_relay_floor:   f64,
	theta_vac_fallback:  f64,
	temperature:         f64,
	use_relay_coherence: bool,
	lock_direct_top3:    bool,
}

Optical_Lens_Centroids :: struct {
	span_count:  int,
	hub_count:   int,
	lens_count:  int,
	hub_to_lens: []i32, // len = hub_count; -1 if not coherent (R_bar_mu < 0.45)
	centroids:   []f64, // len = lens_count * SEMANTIC_DIM (unit vectors in f64)
	allocator:   mem.Allocator,
}

Optical_Router_Workspace :: struct {
	opt_rdr:         Optical_RDR_Workspace,
	q_c:             [SEMANTIC_DIM]f64,
	sum_cloud:       [SEMANTIC_DIM]f64,
	centered_scores: [OPT_ROUTER_PROFILE_M]f64,
	centered_order:  [OPT_ROUTER_PROFILE_M]int,
	relay_cos:       [RDR_MAX_CANDIDATES]f64,
	dwell_gate:      [RDR_MAX_CANDIDATES]f64,
	out_scores:      [RDR_MAX_CANDIDATES]f64,
	out_order:       [RDR_MAX_CANDIDATES]int,
	root_order:      [RDR_MAX_CANDIDATES]int,
	locked_mask:     [RDR_MAX_CANDIDATES]bool,
	belnap_labels:   [RDR_MAX_CANDIDATES]Belnap_4Val,
	q_lens_ids:      [OPT_ROUTER_MAX_QLENSES]i32,
	q_lens_qleg:     [OPT_ROUTER_MAX_QLENSES]f64,
	q_lens_cnt:      int,
	branch:          Optical_Branch,
	p_vac:           f64,
	abstained:       bool,
}

optical_lens_centroids_destroy :: proc(lc: ^Optical_Lens_Centroids) {
	if lc == nil do return
	delete(lc.hub_to_lens, lc.allocator)
	delete(lc.centroids, lc.allocator)
	lc^ = {}
}

// Precompute unit centroids e_h of all coherent optical lens hubs (R_bar_mu >= 0.45)
// once at index build time so Relay-Coherence runs with zero warm heap allocations.
optical_lens_centroids_build :: proc(
	bridge:    ^Semantic_Cow_Bridge,
	csr:       ^Active_Lawvere_CSR,
	opt_field: ^Optical_Field_Result,
	out:       ^Optical_Lens_Centroids,
	allocator := context.allocator,
) -> bool {
	if bridge == nil || csr == nil || opt_field == nil || out == nil do return false
	span_n := int(bridge.row_count)
	hub_n := len(opt_field.hubs)
	out^ = Optical_Lens_Centroids{
		span_count  = span_n,
		hub_count   = hub_n,
		hub_to_lens = make([]i32, hub_n, allocator),
		allocator   = allocator,
	}
	if out.hub_to_lens == nil do return false

	lens_n := 0
	for hi in 0..<hub_n {
		if opt_field.hubs[hi].degree > 0 && opt_field.hubs[hi].r_bar_mu >= OPTICAL_WELL_MIN_R {
			out.hub_to_lens[hi] = i32(lens_n)
			lens_n += 1
		} else {
			out.hub_to_lens[hi] = -1
		}
	}
	out.lens_count = lens_n
	if lens_n == 0 do return true

	out.centroids = make([]f64, lens_n * SEMANTIC_DIM, allocator)
	if out.centroids == nil {
		optical_lens_centroids_destroy(out)
		return false
	}

	handle, acq := bq.cow_acquire(bridge.directory, 0)
	if !acq || handle.root == nil {
		optical_lens_centroids_destroy(out)
		return false
	}
	defer bq.cow_release(bridge.directory, handle)
	exact_rows := handle.root.view.exact_rows

	seen_stamp := make([]u32, span_n, allocator)
	defer delete(seen_stamp, allocator)
	cur_stamp := u32(0)

	for hi in 0..<hub_n {
		li := out.hub_to_lens[hi]
		if li < 0 do continue
		vid := span_n + hi
		cur_stamp += 1
		if cur_stamp == 0 {
			for &v in seen_stamp do v = 0
			cur_stamp = 1
		}
		dst := out.centroids[int(li) * SEMANTIC_DIM:(int(li) + 1) * SEMANTIC_DIM]
		used := 0
		lo, hi_e := int(csr.fwd_offsets[vid]), int(csr.fwd_offsets[vid + 1])
		for p := lo; p < hi_e; p += 1 {
			sr := int(csr.edges[int(csr.fwd_edge_idx[p])].to)
			if sr >= span_n || seen_stamp[sr] == cur_stamp do continue
			seen_stamp[sr] = cur_stamp
			ro := int(bridge.row_ids[sr]) * SEMANTIC_DIM
			for d in 0..<SEMANTIC_DIM do dst[d] += f64(exact_rows[ro + d])
			used += 1
		}
		if used == 0 {
			out.hub_to_lens[hi] = -1
			continue
		}
		nsq := 0.0
		for d in 0..<SEMANTIC_DIM do nsq += dst[d] * dst[d]
		if nsq <= 1.0e-24 {
			for d in 0..<SEMANTIC_DIM do dst[d] = 0.0
			out.hub_to_lens[hi] = -1
			continue
		}
		inv := 1.0 / math.sqrt(nsq)
		for d in 0..<SEMANTIC_DIM do dst[d] *= inv
	}
	return true
}

// Gather coherent lenses attached to the query's top-3 anchor spans and compute
// q_leg = max(0, <z_0, e_h>) once per query (zero warm heap allocations).
router_gather_query_lenses :: proc "contextless" (
	csr:       ^Active_Lawvere_CSR,
	lc:        ^Optical_Lens_Centroids,
	q_unit:    []f64,
	q_anchors: []int,
	dim:       int,
	ws:        ^Optical_Router_Workspace,
) {
	ws.q_lens_cnt = 0
	if csr == nil || lc == nil || lc.lens_count == 0 || dim <= 0 do return
	span_n := lc.span_count
	for anc in q_anchors {
		if anc < 0 || anc >= span_n do continue
		lo, hi := int(csr.fwd_offsets[anc]), int(csr.fwd_offsets[anc + 1])
		for p := lo; p < hi && ws.q_lens_cnt < OPT_ROUTER_MAX_QLENSES; p += 1 {
			hub := int(csr.edges[int(csr.fwd_edge_idx[p])].to)
			if hub < span_n || hub >= span_n + lc.hub_count do continue
			li := lc.hub_to_lens[hub - span_n]
			if li < 0 do continue
			dup := false
			for j in 0..<ws.q_lens_cnt {
				if ws.q_lens_ids[j] == li { dup = true; break }
			}
			if dup do continue
			eh := lc.centroids[int(li) * SEMANTIC_DIM:int(li) * SEMANTIC_DIM + dim]
			dot := 0.0
			for d in 0..<dim do dot += q_unit[d] * eh[d]
			ws.q_lens_ids[ws.q_lens_cnt] = li
			ws.q_lens_qleg[ws.q_lens_cnt] = max(0.0, dot)
			ws.q_lens_cnt += 1
		}
	}
}

// Compute relay_cos(q, c) = max_{h in shared_lenses(q, c)} min(q_leg(h), t_leg(h))
// for a single span candidate row (zero warm heap allocations).
router_candidate_relay_cos :: proc "contextless" (
	csr:      ^Active_Lawvere_CSR,
	lc:       ^Optical_Lens_Centroids,
	cand_row: int,
	cand_vec: []f64,
	dim:      int,
	ws:       ^Optical_Router_Workspace,
) -> f64 {
	if csr == nil || lc == nil || ws.q_lens_cnt == 0 || cand_row < 0 || cand_row >= lc.span_count do return 0.0
	span_n := lc.span_count
	best := 0.0
	lo, hi := int(csr.fwd_offsets[cand_row]), int(csr.fwd_offsets[cand_row + 1])
	for p := lo; p < hi; p += 1 {
		hub := int(csr.edges[int(csr.fwd_edge_idx[p])].to)
		if hub < span_n || hub >= span_n + lc.hub_count do continue
		li := lc.hub_to_lens[hub - span_n]
		if li < 0 do continue
		q_idx := -1
		for j in 0..<ws.q_lens_cnt {
			if ws.q_lens_ids[j] == li { q_idx = j; break }
		}
		if q_idx < 0 do continue
		q_leg := ws.q_lens_qleg[q_idx]
		if q_leg <= best do continue
		eh := lc.centroids[int(li) * SEMANTIC_DIM:int(li) * SEMANTIC_DIM + dim]
		dot := 0.0
		for d in 0..<dim do dot += eh[d] * cand_vec[d]
		t_leg := max(0.0, dot)
		rc := min(q_leg, t_leg)
		if rc > best do best = rc
	}
	return best
}

// Compute Centered 2D Query Geometry Telemetry in bridge.mean-centered space.
// Zero warm heap allocations.
router_compute_profile :: proc "contextless" (
	query_raw:   []f64,
	bridge_mean: []f64,
	top_vecs:    []f64, // row-major top-M dense candidate vectors (length >= M * dim)
	cand_count:  int,
	dim:         int,
	ws:          ^Optical_Router_Workspace,
) -> Query_Optical_Profile {
	prof := Query_Optical_Profile{}
	if ws == nil || dim <= 0 || dim > SEMANTIC_DIM || cand_count <= 0 ||
		len(query_raw) < dim || len(bridge_mean) < dim {
		return prof
	}
	m := min(OPT_ROUTER_PROFILE_M, cand_count)
	if len(top_vecs) < m * dim do return prof

	// Center and normalize query: q_c = normalize(q - mu).
	qnsq := 0.0
	for d in 0..<dim {
		v := query_raw[d] - bridge_mean[d]
		ws.q_c[d] = v
		qnsq += v * v
	}
	if qnsq <= 1.0e-24 || math.is_nan(qnsq) || math.is_inf(qnsq) do return prof
	qinv := 1.0 / math.sqrt(qnsq)
	for d in 0..<dim do ws.q_c[d] *= qinv

	// Pass 1: centered cosines c_i = <q_c, normalize(u_i - mu)>.
	for i in 0..<m {
		u := top_vecs[i * dim:(i + 1) * dim]
		vnsq := 0.0
		dot := 0.0
		for d in 0..<dim {
			vc := u[d] - bridge_mean[d]
			vnsq += vc * vc
			dot += ws.q_c[d] * vc
		}
		ci := 0.0
		if vnsq > 1.0e-24 do ci = dot / math.sqrt(vnsq)
		ws.centered_scores[i] = ci
		ws.centered_order[i] = i
	}

	// Sort indices descending by centered similarity (stable deterministic tie-break).
	for i in 1..<m {
		j := i
		for j > 0 {
			a, b := ws.centered_order[j - 1], ws.centered_order[j]
			if ws.centered_scores[a] > ws.centered_scores[b] || (ws.centered_scores[a] == ws.centered_scores[b] && a <= b) do break
			ws.centered_order[j - 1], ws.centered_order[j] = b, a
			j -= 1
		}
	}

	c0 := ws.centered_scores[ws.centered_order[0]]
	c_m1 := ws.centered_scores[ws.centered_order[min(9, m - 1)]]

	bg_start := 5 if m > 6 else 1
	z_peak := 0.0
	if m > bg_start {
		bg_n := m - bg_start
		sum_bg := 0.0
		for r in bg_start..<m do sum_bg += ws.centered_scores[ws.centered_order[r]]
		mean_bg := sum_bg / f64(bg_n)
		var_bg := 0.0
		for r in bg_start..<m {
			diff := ws.centered_scores[ws.centered_order[r]] - mean_bg
			var_bg += diff * diff
		}
		std_bg := max(1.0e-4, math.sqrt(var_bg / f64(bg_n)))
		z_peak = (c0 - mean_bg) / std_bg
	}

	// Pass 2: Answer-Cloud Spherical Concentration R_bar_cloud over top-5 centered answers.
	k_cloud := min(OPT_ROUTER_CLOUD_K, m)
	for d in 0..<dim do ws.sum_cloud[d] = 0.0
	used_cloud := 0
	for r in 0..<k_cloud {
		idx := ws.centered_order[r]
		u := top_vecs[idx * dim:(idx + 1) * dim]
		vnsq := 0.0
		for d in 0..<dim {
			vc := u[d] - bridge_mean[d]
			vnsq += vc * vc
		}
		if vnsq <= 1.0e-24 do continue
		vinv := 1.0 / math.sqrt(vnsq)
		for d in 0..<dim do ws.sum_cloud[d] += (u[d] - bridge_mean[d]) * vinv
		used_cloud += 1
	}
	r_cloud := 0.0
	if used_cloud > 0 {
		rsq := 0.0
		for d in 0..<dim do rsq += ws.sum_cloud[d] * ws.sum_cloud[d]
		r_cloud = clamp(math.sqrt(rsq) / f64(used_cloud), 0.0, 1.0)
	}

	z_norm := clamp(z_peak / OPT_ROUTER_Z_NORM_SCALE, 0.0, 1.0)
	prof = Query_Optical_Profile{
		c0          = c0,
		z_peak      = z_peak,
		margin_1_10 = c0 - c_m1,
		r_bar_cloud = r_cloud,
		v_conf      = 0.5 * z_norm + 0.5 * r_cloud,
		sample_m    = m,
		ok          = true,
	}
	return prof
}

// Compute conservative lower-quantile (alpha = 0.10) & median thresholds strictly
// from the supplied judged-query calibration slice (zero peeking at target or probes!).
router_calibrate_thresholds :: proc(
	profiles: []Query_Optical_Profile,
	scratch:  []f64,
) -> Router_Thresholds {
	n := len(profiles)
	if n == 0 || len(scratch) < n do return {}
	th := Router_Thresholds{cal_count = n}

	for i in 0..<n do scratch[i] = profiles[i].z_peak
	conformal_sort(scratch[:n])
	th.z_vac_hat = scratch[conformal_lower_index(n, OPT_FLUX_LOO_ALPHA)]
	if (n & 1) == 1 {
		th.z_direct_hat = scratch[n / 2]
	} else {
		th.z_direct_hat = 0.5 * (scratch[n / 2 - 1] + scratch[n / 2])
	}

	for i in 0..<n do scratch[i] = profiles[i].r_bar_cloud
	conformal_sort(scratch[:n])
	th.r_cloud_vac_hat = scratch[conformal_lower_index(n, OPT_FLUX_LOO_ALPHA)]

	for i in 0..<n do scratch[i] = profiles[i].c0
	conformal_sort(scratch[:n])
	th.c0_vac_hat = scratch[conformal_lower_index(n, OPT_FLUX_LOO_ALPHA)]

	for i in 0..<n do scratch[i] = profiles[i].v_conf
	conformal_sort(scratch[:n])
	th.v_conf_vac_hat = scratch[conformal_lower_index(n, OPT_FLUX_LOO_ALPHA)]

	th.valid = true
	return th
}

// Unified 3-Branch Optical Router (Direct · Dwell · Vacuum) with exact probability
// conservation (P_vac + sum_c out_scores[c] == 1.0), Direct-Branch top-3 MRR shield,
// and Dwell-Branch Relay-Coherence Floor. Zero warm heap allocations.
router_route_and_score :: proc(
	query:             []f64,
	entity_ids:        []u64,
	candidate_vectors: []f64,
	bridge_vectors:    []f64,
	coherent:          []bool,
	phi_plus:          []f64,
	well_affinity:     []f64,
	recip_bonus:       []f64,
	relay_cos:         []f64,
	graph_rank:        []i32, // 0..9 if in active optical graph top-10, else -1
	dim:               int,
	profile:           Query_Optical_Profile,
	th:                Router_Thresholds,
	cfg:               Branch_Mode_Config,
	ws:                ^Optical_Router_Workspace,
) -> (count: int, status: RDR_Status) {
	count = len(entity_ids)
	if ws == nil || !profile.ok || !th.valid || dim <= 0 || count == 0 || count > RDR_MAX_CANDIDATES ||
		len(query) < dim || len(candidate_vectors) < count * dim ||
		len(bridge_vectors) < count * dim || len(coherent) < count {
		return 0, .Invalid_Input
	}
	tau := cfg.temperature if cfg.temperature > 0.0 else RDR_TEMPERATURE
	rdr := &ws.opt_rdr.rdr

	// 1. Vacuum Branch check (2D geometric detector: V_conf OR joint axis collapse).
	is_vac := (profile.v_conf < th.v_conf_vac_hat) ||
		(profile.z_peak < th.z_vac_hat && profile.r_bar_cloud < th.r_cloud_vac_hat) ||
		(profile.c0 < th.c0_vac_hat && profile.r_bar_cloud < th.r_cloud_vac_hat)

	if is_vac {
		ws.branch = .Vacuum
		ws.abstained = true
		p_vac := 1.0 - clamp(profile.v_conf / max(1.0e-6, th.v_conf_vac_hat), 0.0, 0.49)
		ws.p_vac = p_vac
		_, _, rst := rdr_four_state_scores(query, entity_ids, candidate_vectors, bridge_vectors, coherent, dim, rdr)
		if rst != .Ok do return count, rst
		scale := 1.0 - p_vac
		for c in 0..<count {
			ws.out_scores[c] = rdr.union_scores[c] * scale
			ws.out_order[c] = c
			ws.belnap_labels[c] = .Unknown
		}
		for i in 1..<count {
			j := i
			for j > 0 {
				a, b := ws.out_order[j - 1], ws.out_order[j]
				if ws.out_scores[a] > ws.out_scores[b] || (ws.out_scores[a] == ws.out_scores[b] && entity_ids[a] <= entity_ids[b]) do break
				ws.out_order[j - 1], ws.out_order[j] = b, a
				j -= 1
			}
		}
		return count, .Ok
	}

	// Shared RDR state setup (root cosines + normalized flux).
	state_storage := rdr.state_vectors[:]
	state := state_storage[:SEMANTIC_DIM]
	next_state := state_storage[SEMANTIC_DIM:2 * SEMANTIC_DIM]
	root := state_storage[2 * SEMANTIC_DIM:]
	if dim > len(state) || !rdr_normalize(query[:dim], root[:dim]) {
		return 0, .Degenerate_Vector
	}
	copy(state[:dim], root[:dim])

	phi_max_q := 1.0
	if phi_plus != nil && len(phi_plus) >= count {
		for c in 0..<count {
			if phi_plus[c] > phi_max_q && !math.is_nan(phi_plus[c]) && !math.is_inf(phi_plus[c]) {
				phi_max_q = phi_plus[c]
			}
		}
	}
	log_phi_ref := math.ln(1.0 + phi_max_q)

	is_direct := profile.z_peak >= th.z_direct_hat
	ws.branch = .Direct if is_direct else .Dwell
	ws.abstained = false

	for c in 0..<count {
		s0 := rdr_cosine(root[:dim], candidate_vectors[c * dim:(c + 1) * dim], dim)
		ws.opt_rdr.root_cos[c] = s0
		ws.root_order[c] = c
		ws.locked_mask[c] = false
		fn := 0.0
		if phi_plus != nil && len(phi_plus) >= count {
			pv := max(0.0, phi_plus[c])
			if !math.is_nan(pv) && !math.is_inf(pv) && log_phi_ref > 0.0 {
				fn = math.ln(1.0 + pv) / log_phi_ref
			}
		}
		ws.opt_rdr.flux_norm[c] = fn
		wa := clamp(well_affinity[c], 0.0, 1.0) if (well_affinity != nil && len(well_affinity) >= count) else 0.0
		rb := clamp(recip_bonus[c], 0.0, 1.0) if (recip_bonus != nil && len(recip_bonus) >= count) else 0.0
		rc := clamp(relay_cos[c], 0.0, 1.0) if (relay_cos != nil && len(relay_cos) >= count) else 0.0
		ws.relay_cos[c] = rc
		gr := 0.0
		if graph_rank != nil && len(graph_rank) >= count && graph_rank[c] >= 0 {
			gr = 1.0 / f64(graph_rank[c] + 1)
		}

		gate := 0.0
		opt := 0.0
		if is_direct {
			gate = sem_floor_gate(s0, cfg.theta_relay_floor)
			opt = gate * (cfg.direct_alpha_flux * fn + cfg.direct_alpha_well * wa + cfg.direct_alpha_recip * rb)
		} else {
			eff_floor_cos := max(s0, rc) if cfg.use_relay_coherence else s0
			gate = sem_floor_gate(eff_floor_cos, cfg.theta_relay_floor)
			opt = gate * (
				cfg.dwell_alpha_flux * fn +
				cfg.dwell_alpha_well * wa +
				cfg.dwell_alpha_recip * rb +
				cfg.dwell_alpha_graph * gr
			)
		}
		ws.dwell_gate[c] = gate
		ws.opt_rdr.sem_gate[c] = gate
		ws.opt_rdr.opt_term[c] = opt
		rdr.union_ids[c] = entity_ids[c]
		rdr.state_logits[c] = s0 + opt
	}

	// Sort root_order descending by pure root cosine s0 (for Direct-Branch top-3 MRR Shield).
	for i in 1..<count {
		j := i
		for j > 0 {
			a, b := ws.root_order[j - 1], ws.root_order[j]
			if ws.opt_rdr.root_cos[a] > ws.opt_rdr.root_cos[b] || (ws.opt_rdr.root_cos[a] == ws.opt_rdr.root_cos[b] && entity_ids[a] <= entity_ids[b]) do break
			ws.root_order[j - 1], ws.root_order[j] = b, a
			j -= 1
		}
	}

	// Run 4-state Gram-Schmidt RDR walk over the branch-specific fused logits.
	rdr.used_pivot_count = 0
	rdr.state_depths[0] = 0
	rdr.state_count = 1
	for step in 1..<RDR_DEPTH {
		prior_row := rdr.state_logits[(step - 1) * count:step * count]
		pivot_index, pick_status := rdr_select_mmr_pivot(entity_ids, prior_row, candidate_vectors, dim, rdr.used_pivots[:rdr.used_pivot_count])
		if pick_status != .Ok do return count, pick_status
		rdr.used_pivots[rdr.used_pivot_count] = entity_ids[pivot_index]
		rdr.used_pivot_count += 1
		pivot := candidate_vectors[pivot_index * dim:(pivot_index + 1) * dim]
		bridge := bridge_vectors[pivot_index * dim:(pivot_index + 1) * dim]
		update_status := rdr_update_state(state[:dim], pivot, bridge, next_state[:dim], coherent[pivot_index])
		if update_status == .Invalid_Input do return count, update_status
		copy(state[:dim], next_state[:dim])
		row_start := step * count
		for c in 0..<count {
			rdr.state_logits[row_start + c] = rdr_cosine(state[:dim], candidate_vectors[c * dim:(c + 1) * dim], dim) + ws.opt_rdr.opt_term[c]
		}
		rdr.state_depths[step] = u8(step)
		rdr.state_count = step + 1
	}

	readout := rdr.readout[:count]
	st := rdr_vacuum_depth_balanced_readout(
		rdr.state_logits[:RDR_DEPTH * count],
		rdr.state_depths[:RDR_DEPTH],
		RDR_DEPTH,
		count,
		cfg.theta_vac_fallback,
		tau,
		readout,
		&ws.p_vac,
		rdr.depth_accumulators[:],
		ws.opt_rdr.depth_vac_acc[:],
	)
	if st != .Ok do return count, st
	copy(ws.out_scores[:count], readout)
	copy(rdr.union_scores[:count], readout)

	// Build final ranking order.
	if is_direct && cfg.lock_direct_top3 {
		// MRR Protection Law: lock top-3 dense semantic winners at ranks 0, 1, 2.
		lock_n := min(3, count)
		for k in 0..<lock_n {
			idx := ws.root_order[k]
			ws.out_order[k] = idx
			ws.locked_mask[idx] = true
		}
		tail_pos := lock_n
		for c in 0..<count {
			if ws.locked_mask[c] do continue
			ws.out_order[tail_pos] = c
			tail_pos += 1
		}
		// Sort tail slots [lock_n..<count] descending by fused RDR probability.
		for i := lock_n + 1; i < count; i += 1 {
			j := i
			for j > lock_n {
				a, b := ws.out_order[j - 1], ws.out_order[j]
				if ws.out_scores[a] > ws.out_scores[b] || (ws.out_scores[a] == ws.out_scores[b] && entity_ids[a] <= entity_ids[b]) do break
				ws.out_order[j - 1], ws.out_order[j] = b, a
				j -= 1
			}
		}
	} else {
		for c in 0..<count do ws.out_order[c] = c
		for i in 1..<count {
			j := i
			for j > 0 {
				a, b := ws.out_order[j - 1], ws.out_order[j]
				if ws.out_scores[a] > ws.out_scores[b] || (ws.out_scores[a] == ws.out_scores[b] && entity_ids[a] <= entity_ids[b]) do break
				ws.out_order[j - 1], ws.out_order[j] = b, a
				j -= 1
			}
		}
	}

	for c in 0..<count do ws.belnap_labels[c] = .Unknown
	for k in 0..<min(10, count) {
		ws.belnap_labels[ws.out_order[k]] = .Supported
	}
	return count, .Ok
}
