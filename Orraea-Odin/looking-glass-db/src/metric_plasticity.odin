package looking_glass_db

import "core:math"
import "core:mem"
import bq "../../bionic-quant/src"

// ============================================================================
// Path A · Active Lawvere-Fermat Optical Space (looking-glass-db-a008)
// 1. Centered spherical concentration R_bar_mu(h) on S^767 using bridge.mean.
// 2. Zero-stoplist Optical Refractive Impedance delta_optics(h).
// 3. Automatic conceptual lens (well) discovery + bounded Active_Metric_Overlay.
// 4. Hard plasticity circuit breaker + exact causal clock curvature rewind.
// ============================================================================

ACTIVE_MAX_WELLS          :: 16
BASE_EDGE_SCALE           :: u64(1000)
OPTICAL_D0                :: 8
OPTICAL_KAPPA_HUB         :: 2500.0
OPTICAL_WELL_MIN_DEG      :: 4
OPTICAL_WELL_MAX_DEG      :: 256
OPTICAL_WELL_MIN_R        :: 0.45
OPTICAL_DEFAULT_W         :: 1000.0
OPTICAL_DEFAULT_M_MIN     :: 250.0
OPTICAL_DEFAULT_DELTA_MAX :: u64(20_000)
OPTICAL_ETA_POS           :: 25.0
OPTICAL_ETA_NEG           :: 50.0

Plasticity_Mode :: enum u8 {
	Flat_Passive    = 0, // Arm 2: delta_optics = 0, delta_fric = 0, m_w = W
	Degree_IDF_Only = 1, // Arm 3a: delta_deg only, m_w = W
	Optical_Active  = 2, // Arm 3b: delta_optics + online friction + rent-gated wells
}

Hub_Optics_Entry :: struct {
	vertex_id:    u32,
	degree:       u32,
	r_bar_mu:     f64,
	delta_deg:    u64,
	delta_optics: u64,
	well_score:   f64,
	well_rate:    f64,
	label:        string,
}

Metric_Plasticity_Event :: struct {
	causal_clock: u64,
	epoch:        u64,
	is_well:      bool,
	index:        u32,
	prior_u64:    u64,
	prior_f64:    f64,
}

Active_Metric_Overlay :: struct {
	mode:                   Plasticity_Mode,
	edge_static_optics:     []u64,
	edge_friction:          []u64,
	well_nodes:             [ACTIVE_MAX_WELLS]u32,
	well_rates:             [ACTIVE_MAX_WELLS]f64,
	well_count:             int,
	W:                      f64,
	m_min:                  f64,
	delta_c_max:            u64,
	plasticity_epoch:       u64,
	contraction_epoch:      u64,
	log:                    [dynamic]Metric_Plasticity_Event,
	circuit_breaker_clamps: u64,
	allocator:              mem.Allocator,
}

Optical_Field_Result :: struct {
	hubs:         []Hub_Optics_Entry,
	top_walls:    [10]Hub_Optics_Entry,
	top_wall_cnt: int,
	top_wells:    [ACTIVE_MAX_WELLS]Hub_Optics_Entry,
	top_well_cnt: int,
	allocator:    mem.Allocator,
}

optical_field_destroy :: proc(res: ^Optical_Field_Result) {
	if res == nil do return
	delete(res.hubs, res.allocator)
	res^ = {}
}

overlay_destroy :: proc(ov: ^Active_Metric_Overlay) {
	if ov == nil do return
	delete(ov.edge_static_optics, ov.allocator)
	delete(ov.edge_friction, ov.allocator)
	delete(ov.log)
	ov^ = {}
}

overlay_init_empty :: proc(
	ov:          ^Active_Metric_Overlay,
	edge_count:  int,
	mode:        Plasticity_Mode,
	W:           f64 = OPTICAL_DEFAULT_W,
	delta_c_max: u64 = OPTICAL_DEFAULT_DELTA_MAX,
	allocator := context.allocator,
) -> bool {
	if ov == nil || W <= 0.0 || math.is_nan(W) || math.is_inf(W) do return false
	ov^ = Active_Metric_Overlay{
		mode        = mode,
		W           = W,
		m_min       = 0.25 * W,
		delta_c_max = delta_c_max,
		allocator   = allocator,
	}
	if edge_count > 0 {
		ov.edge_static_optics = make([]u64, edge_count, allocator)
		ov.edge_friction = make([]u64, edge_count, allocator)
		if ov.edge_static_optics == nil || ov.edge_friction == nil {
			overlay_destroy(ov)
			return false
		}
	}
	ov.log = make([dynamic]Metric_Plasticity_Event, 0, 64, allocator)
	return true
}

// Compute centered spherical dispersion R_bar_mu(h) on S^767 using immutable
// bridge.mean and exact CoW f32 span rows, populate Active_Metric_Overlay static
// penalties, and automatically promote coherent conceptual lenses to wells.
// Zero stoplists, zero LLMs, zero deleted edges.
compute_optical_field :: proc(
	bridge:     ^Semantic_Cow_Bridge,
	node_count: u32,
	edges:      []Lawvere_Edge,
	labels:     []string, // optional vertex labels (may be nil or len < node_count)
	mode:       Plasticity_Mode,
	overlay:    ^Active_Metric_Overlay,
	field_out:  ^Optical_Field_Result,
	W:          f64 = OPTICAL_DEFAULT_W,
	delta_max:  u64 = OPTICAL_DEFAULT_DELTA_MAX,
	allocator := context.allocator,
) -> bool {
	if bridge == nil || overlay == nil || field_out == nil || node_count <= bridge.row_count do return false
	if !overlay_init_empty(overlay, len(edges), mode, W, delta_max, allocator) do return false
	field_out^ = Optical_Field_Result{allocator = allocator}

	span_n := int(bridge.row_count)
	hub_n := int(node_count - bridge.row_count)
	field_out.hubs = make([]Hub_Optics_Entry, hub_n, allocator)
	if field_out.hubs == nil {
		overlay_destroy(overlay)
		return false
	}

	// Build temporary CSR of hub -> span neighbors from directed edges connecting [span, hub).
	offsets := make([]u32, hub_n + 1, allocator)
	defer delete(offsets, allocator)
	for e in edges {
		if !e.active do continue
		if e.from >= bridge.row_count && e.from < node_count && e.to < bridge.row_count {
			offsets[int(e.from - bridge.row_count) + 1] += 1
		}
	}
	for i in 1..=hub_n {
		offsets[i] += offsets[i - 1]
	}
	nbr_spans := make([]u32, int(offsets[hub_n]), allocator)
	cursor := make([]u32, hub_n, allocator)
	defer delete(nbr_spans, allocator)
	defer delete(cursor, allocator)
	copy(cursor, offsets[:hub_n])
	for e in edges {
		if !e.active do continue
		if e.from >= bridge.row_count && e.from < node_count && e.to < bridge.row_count {
			hi := int(e.from - bridge.row_count)
			nbr_spans[int(cursor[hi])] = e.to
			cursor[hi] += 1
		}
	}

	// Acquire immutable exact f32 rows once.
	handle, acquired := bq.cow_acquire(bridge.directory, 0)
	if !acquired || handle.root == nil {
		optical_field_destroy(field_out)
		overlay_destroy(overlay)
		return false
	}
	defer bq.cow_release(bridge.directory, handle)
	exact_rows := handle.root.view.exact_rows

	// Heap scratch buffers (zero large stack frames).
	sum_vec := make([]f64, SEMANTIC_DIM, allocator)
	seen_stamp := make([]u32, span_n, allocator)
	defer delete(sum_vec, allocator)
	defer delete(seen_stamp, allocator)
	cur_stamp := u32(0)

	for hi in 0..<hub_n {
		vid := bridge.row_count + u32(hi)
		start := int(offsets[hi])
		end := int(offsets[hi + 1])
		cur_stamp += 1
		if cur_stamp == 0 {
			for k in 0..<span_n do seen_stamp[k] = 0
			cur_stamp = 1
		}
		for d in 0..<SEMANTIC_DIM do sum_vec[d] = 0.0
		deg := u32(0)
		used := u32(0)
		for pos := start; pos < end; pos += 1 {
			sr := int(nbr_spans[pos])
			if seen_stamp[sr] == cur_stamp do continue
			seen_stamp[sr] = cur_stamp
			deg += 1
			row_off := int(bridge.row_ids[sr]) * SEMANTIC_DIM
			nsq := 0.0
			for d in 0..<SEMANTIC_DIM {
				diff := f64(exact_rows[row_off + d]) - bridge.mean[d]
				nsq += diff * diff
			}
			if nsq <= 1.0e-24 do continue
			inv_n := 1.0 / math.sqrt(nsq)
			for d in 0..<SEMANTIC_DIM {
				sum_vec[d] += (f64(exact_rows[row_off + d]) - bridge.mean[d]) * inv_n
			}
			used += 1
		}

		r_bar := 0.0
		if used > 0 {
			rsq := 0.0
			for d in 0..<SEMANTIC_DIM {
				rsq += sum_vec[d] * sum_vec[d]
			}
			r_bar = clamp(math.sqrt(rsq) / f64(used), 0.0, 1.0)
		}

		log_deg := 0.0
		if deg > OPTICAL_D0 {
			log_deg = math.ln(f64(deg) / f64(OPTICAL_D0))
		}
		d_deg := u64(math.floor(OPTICAL_KAPPA_HUB * log_deg))
		one_minus_r := 1.0 - r_bar
		d_opt := u64(math.floor(OPTICAL_KAPPA_HUB * log_deg * (one_minus_r * one_minus_r)))
		w_score := 0.0
		w_rate := W
		if deg >= OPTICAL_WELL_MIN_DEG && deg <= OPTICAL_WELL_MAX_DEG && r_bar >= OPTICAL_WELL_MIN_R {
			w_score = r_bar * math.ln(1.0 + f64(deg))
			w_rate = clamp(W * (1.0 - 0.5 * r_bar), overlay.m_min, W)
		}
		lbl := ""
		if labels != nil && int(vid) < len(labels) {
			lbl = labels[int(vid)]
		}
		field_out.hubs[hi] = Hub_Optics_Entry{
			vertex_id    = vid,
			degree       = deg,
			r_bar_mu     = r_bar,
			delta_deg    = d_deg,
			delta_optics = d_opt,
			well_score   = w_score,
			well_rate    = w_rate,
			label        = lbl,
		}
	}

	// Populate edge_static_optics: charge once when entering a hub (span -> hub)
	// so every 2-hop transit span1 -> hub -> span2 pays exact 1 * delta(hub).
	for e, ei in edges {
		if !e.active do continue
		penalty := u64(0)
		if e.to >= bridge.row_count && e.to < node_count {
			hi := int(e.to - bridge.row_count)
			switch mode {
			case .Flat_Passive:
				penalty = 0
			case .Degree_IDF_Only:
				penalty = field_out.hubs[hi].delta_deg
			case .Optical_Active:
				penalty = field_out.hubs[hi].delta_optics
			}
		}
		overlay.edge_static_optics[ei] = penalty
	}

	// Record top-10 highest-impedance optical walls (deterministic tie-break smaller vertex_id).
	for entry in field_out.hubs {
		if entry.degree == 0 do continue
		pos := field_out.top_wall_cnt
		if pos == 10 {
			last := field_out.top_walls[9]
			if entry.delta_optics < last.delta_optics || (entry.delta_optics == last.delta_optics && entry.vertex_id >= last.vertex_id) {
				continue
			}
			pos = 9
		} else {
			field_out.top_wall_cnt += 1
		}
		for pos > 0 {
			prev := field_out.top_walls[pos - 1]
			if prev.delta_optics > entry.delta_optics || (prev.delta_optics == entry.delta_optics && prev.vertex_id < entry.vertex_id) {
				break
			}
			if pos < 10 do field_out.top_walls[pos] = prev
			pos -= 1
		}
		field_out.top_walls[pos] = entry
	}

	// Promote up to ACTIVE_MAX_WELLS coherent conceptual lenses (wells).
	if mode == .Optical_Active {
		for entry in field_out.hubs {
			if entry.well_score <= 0.0 do continue
			pos := field_out.top_well_cnt
			if pos == ACTIVE_MAX_WELLS {
				last := field_out.top_wells[ACTIVE_MAX_WELLS - 1]
				if entry.well_score < last.well_score || (entry.well_score == last.well_score && entry.vertex_id >= last.vertex_id) {
					continue
				}
				pos = ACTIVE_MAX_WELLS - 1
			} else {
				field_out.top_well_cnt += 1
			}
			for pos > 0 {
				prev := field_out.top_wells[pos - 1]
				if prev.well_score > entry.well_score || (prev.well_score == entry.well_score && prev.vertex_id < entry.vertex_id) {
					break
				}
				if pos < ACTIVE_MAX_WELLS do field_out.top_wells[pos] = prev
				pos -= 1
			}
			field_out.top_wells[pos] = entry
		}
		overlay.well_count = field_out.top_well_cnt
		for w in 0..<overlay.well_count {
			overlay.well_nodes[w] = field_out.top_wells[w].vertex_id
			overlay.well_rates[w] = field_out.top_wells[w].well_rate
		}
	}
	return true
}

// Increase bounded friction (distance-increasing -> conservative lower bounds remain sound!).
plasticity_record_trap_friction :: proc(
	ov:         ^Active_Metric_Overlay,
	edge_idx:   u32,
	delta_fail: u64,
	clock:      u64,
) -> (new_friction: u64, clamped: bool, ok: bool) {
	if ov == nil || int(edge_idx) >= len(ov.edge_friction) do return 0, false, false
	prior := ov.edge_friction[int(edge_idx)]
	sum := ov.delta_c_max
	if delta_fail <= ov.delta_c_max - prior {
		sum = prior + delta_fail
	} else {
		clamped = true
		ov.circuit_breaker_clamps += 1
	}
	ov.plasticity_epoch += 1
	append(&ov.log, Metric_Plasticity_Event{
		causal_clock = clock,
		epoch        = ov.plasticity_epoch,
		is_well      = false,
		index        = edge_idx,
		prior_u64    = prior,
	})
	ov.edge_friction[int(edge_idx)] = sum
	return sum, clamped, true
}

// Rent-gated plasticity with hard circuit breaker on truth_mismatches > 0.
plasticity_record_verified_rent :: proc(
	ov:                ^Active_Metric_Overlay,
	well_idx:          int,
	edge_idx:          u32,
	marginal_rent_net: i64,
	truth_mismatches:  u32,
	clock:             u64,
) -> (contracted: bool, clamped: bool, ok: bool) {
	if ov == nil || well_idx < 0 || well_idx >= ov.well_count || int(edge_idx) >= len(ov.edge_friction) {
		return false, false, false
	}
	// Hard Circuit Breaker: ANY truth mismatch blocks deepening, inflates friction, and relaxes well toward W!
	if truth_mismatches > 0 {
		ov.circuit_breaker_clamps += 1
		clamped = true
		prior_r := ov.well_rates[well_idx]
		next_r := min(ov.W, prior_r + OPTICAL_ETA_NEG)
		ov.plasticity_epoch += 1
		append(&ov.log, Metric_Plasticity_Event{
			causal_clock = clock,
			epoch        = ov.plasticity_epoch,
			is_well      = true,
			index        = u32(well_idx),
			prior_f64    = prior_r,
		})
		ov.well_rates[well_idx] = next_r
		_, _, _ = plasticity_record_trap_friction(ov, edge_idx, 1000, clock)
		return false, clamped, true
	}

	if marginal_rent_net > 0 {
		prior_r := ov.well_rates[well_idx]
		target_r := prior_r - OPTICAL_ETA_POS
		next_r := max(ov.m_min, target_r)
		if target_r < ov.m_min {
			clamped = true
			ov.circuit_breaker_clamps += 1
		}
		prior_f := ov.edge_friction[int(edge_idx)]
		next_f := (prior_f * 7) / 8
		ov.plasticity_epoch += 1
		ov.contraction_epoch += 1
		append(&ov.log, Metric_Plasticity_Event{
			causal_clock = clock,
			epoch        = ov.plasticity_epoch,
			is_well      = true,
			index        = u32(well_idx),
			prior_f64    = prior_r,
		})
		append(&ov.log, Metric_Plasticity_Event{
			causal_clock = clock,
			epoch        = ov.plasticity_epoch,
			is_well      = false,
			index        = edge_idx,
			prior_u64    = prior_f,
		})
		ov.well_rates[well_idx] = next_r
		ov.edge_friction[int(edge_idx)] = next_f
		return true, clamped, true
	}

	if marginal_rent_net < 0 {
		prior_r := ov.well_rates[well_idx]
		target_r := prior_r + OPTICAL_ETA_NEG
		next_r := min(ov.W, target_r)
		if target_r > ov.W {
			clamped = true
			ov.circuit_breaker_clamps += 1
		}
		ov.plasticity_epoch += 1
		append(&ov.log, Metric_Plasticity_Event{
			causal_clock = clock,
			epoch        = ov.plasticity_epoch,
			is_well      = true,
			index        = u32(well_idx),
			prior_f64    = prior_r,
		})
		ov.well_rates[well_idx] = next_r
		return false, clamped, true
	}
	return false, false, true
}

// Reconstruct exact historical metric curvature at vantage_clock with zero warm heap allocations.
plasticity_rewind_at_clock :: proc(
	ov:            ^Active_Metric_Overlay,
	vantage_clock: u64,
	out_fric:      []u64,
	out_rates:     []f64,
) -> bool {
	if ov == nil || len(out_fric) < len(ov.edge_friction) || len(out_rates) < ov.well_count do return false
	copy(out_fric[:len(ov.edge_friction)], ov.edge_friction)
	for w in 0..<ov.well_count do out_rates[w] = ov.well_rates[w]
	for i := len(ov.log) - 1; i >= 0; i -= 1 {
		ev := ov.log[i]
		if ev.causal_clock <= vantage_clock do continue
		if ev.is_well {
			if int(ev.index) < ov.well_count do out_rates[int(ev.index)] = ev.prior_f64
		} else {
			if int(ev.index) < len(ov.edge_friction) do out_fric[int(ev.index)] = ev.prior_u64
		}
	}
	return true
}
