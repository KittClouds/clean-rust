package orraea_recall

import "core:mem"
import "core:slice"
import "core:strings"

Admission_State :: enum u8 {
	Frozen = 0,
	Diagnostic,
	Experimental,
	Admitted,
	Disabled,
	Rejected,
}

admission_state_str :: proc "contextless" (s: Admission_State) -> string {
	switch s {
	case .Frozen:       return "frozen"
	case .Diagnostic:   return "diagnostic"
	case .Experimental: return "experimental"
	case .Admitted:     return "admitted"
	case .Disabled:     return "disabled"
	case .Rejected:     return "rejected"
	}
	return "diagnostic"
}

Semantic_Backend_Spec :: struct {
	profile_id:           string,
	producer_id:          string,
	device_kind:          string,
	admission:            Admission_State,
	role:                 string,
	supported_dimensions: []u32,
	default_enabled:      bool,
	notes:                string,
}

Compatibility_Policy :: struct {
	allow_cross_backend_read: bool,
	compatible_index_spaces:  []string,
	compatible_query_spaces:  []string,
	require_same_dimension:   bool,
}

compatibility_policy_strict :: proc "contextless" () -> Compatibility_Policy {
	return Compatibility_Policy{
		allow_cross_backend_read = false,
		require_same_dimension   = true,
	}
}

compatibility_policy_explicit_bridge :: proc(
	index_spaces: []string,
	query_spaces: []string,
	allocator := context.allocator,
) -> Compatibility_Policy {
	idx_cp := make([]string, len(index_spaces), allocator)
	for s, i in index_spaces do idx_cp[i] = strings.clone(s, allocator)
	qry_cp := make([]string, len(query_spaces), allocator)
	for s, i in query_spaces do qry_cp[i] = strings.clone(s, allocator)
	return Compatibility_Policy{
		allow_cross_backend_read = true,
		compatible_index_spaces  = idx_cp,
		compatible_query_spaces  = qry_cp,
		require_same_dimension   = true,
	}
}

compatibility_policy_destroy :: proc(p: ^Compatibility_Policy, allocator := context.allocator) {
	if p == nil do return
	for s in p.compatible_index_spaces do delete(s, allocator)
	delete(p.compatible_index_spaces, allocator)
	for s in p.compatible_query_spaces do delete(s, allocator)
	delete(p.compatible_query_spaces, allocator)
	p^ = {}
}

Compatibility_Decision :: struct {
	compatible:     bool,
	same_space:     bool,
	bridged:        bool,
	query_space:    string,
	query_producer: string,
	index_space:    string,
	index_producer: string,
	reason:         string,
}

Selected_Backend_Outcome :: struct {
	requested_profile: string,
	selected_profile:  string,
	fell_back:         bool,
	admission:         Admission_State,
	reason:            string,
}

Backend_Registry :: struct {
	specs:                   map[string]Semantic_Backend_Spec,
	default_profile:         string,
	default_lexical_profile: string,
	allocator:               mem.Allocator,
}

@(private)
reg_add :: proc(r: ^Backend_Registry, spec: Semantic_Backend_Spec) {
	dims := slice.clone(spec.supported_dimensions, r.allocator)
	cp := Semantic_Backend_Spec{
		profile_id           = strings.clone(spec.profile_id, r.allocator),
		producer_id          = strings.clone(spec.producer_id, r.allocator),
		device_kind          = strings.clone(spec.device_kind, r.allocator),
		admission            = spec.admission,
		role                 = strings.clone(spec.role, r.allocator),
		supported_dimensions = dims,
		default_enabled      = spec.default_enabled,
		notes                = strings.clone(spec.notes, r.allocator),
	}
	r.specs[cp.profile_id] = cp
}

backend_registry_default :: proc(allocator := context.allocator) -> Backend_Registry {
	r := Backend_Registry{
		specs                   = make(map[string]Semantic_Backend_Spec, 32, allocator),
		default_profile         = strings.clone("bionic-jina-q8v", allocator),
		default_lexical_profile = strings.clone("syve-forge-syvf02", allocator),
		allocator               = allocator,
	}

	d768 := [1]u32{768}
	d_mrl := [5]u32{768, 512, 256, 128, 64}

	// Native Odin lexical engines (syve-forge SYVF02 default + syve-weave a020 fallback)
	reg_add(&r, Semantic_Backend_Spec{"syve-forge-syvf02", "syve_forge/b4-syvf02-p8", "cpu_avx2", .Admitted, "default_lexical_organ", nil, true, "Native Odin syve-forge SYVF02 zero-parse B4_P8"})
	reg_add(&r, Semantic_Backend_Spec{"syve-weave-a020", "syve_weave/a020-r2-e", "cpu_avx2", .Frozen, "fallback_lexical_organ", nil, true, "Frozen Ring 2 syve-weave a020 fallback"})

	// Native Odin bionic-jina producers (in-process GPU & CPU)
	reg_add(&r, Semantic_Backend_Spec{"bionic-jina-q8v", "bionic_jina/g5-q8v", "cuda_sm86", .Admitted, "default_inprocess_gpu", d_mrl[:], true, "Native Odin G5 Q8_Row GPU + TQ4"})
	reg_add(&r, Semantic_Backend_Spec{"bionic-jina-f16v", "bionic_jina/g5-f16v", "cuda_sm86", .Admitted, "precision_gpu", d_mrl[:], true, "Native Odin G5 F16_Row GPU + TQ4"})
	reg_add(&r, Semantic_Backend_Spec{"bionic-jina-cpu-p3", "bionic_jina/p3-packed-cpu", "cpu_avx2", .Experimental, "cpu_fallback", d_mrl[:], true, "Native Odin P3_Packed_Cpu AVX2"})

	// Preserved Rust/legacy profiles from orraea-recall contract
	reg_add(&r, Semantic_Backend_Spec{"legacy", "legacy/unquantized", "cpu", .Frozen, "baseline", d768[:], true, "Legacy frozen baseline"})
	reg_add(&r, Semantic_Backend_Spec{"sovereign", "sovereign/jina-v5", "gpu", .Frozen, "reference", d768[:], true, "Sovereign reference"})
	reg_add(&r, Semantic_Backend_Spec{"ort-cpu-fp16", "ort/cpu-fp16", "cpu", .Frozen, "portable", d768[:], true, "ORT CPU FP16"})
	reg_add(&r, Semantic_Backend_Spec{"ort-cpu-q4f16", "ort/cpu-q4f16", "cpu", .Frozen, "portable", d768[:], true, "ORT CPU Q4F16"})
	reg_add(&r, Semantic_Backend_Spec{"crystal-compact", "crystallis/g5-compact-q8", "gpu", .Admitted, "compact", d768[:], true, "Crystallis compact GPU"})
	reg_add(&r, Semantic_Backend_Spec{"crystal-ingest", "crystallis/g4-proj-local", "gpu", .Experimental, "bulk_ingest", d768[:], true, "Crystallis projection-local"})
	reg_add(&r, Semantic_Backend_Spec{"crystal-device", "crystallis/device", "gpu", .Diagnostic, "diagnostic", d768[:], false, "Diagnostic"})
	reg_add(&r, Semantic_Backend_Spec{"crystal-cpu", "crystallis/cpu", "cpu", .Experimental, "cpu", d768[:], true, "CPU diagnostic"})
	reg_add(&r, Semantic_Backend_Spec{"crystal-cpu-ingest", "crystallis/cpu-ingest", "cpu", .Experimental, "cpu", d768[:], false, "CPU ingest"})
	reg_add(&r, Semantic_Backend_Spec{"crystal-cpu-p1", "crystallis/p1", "cpu", .Diagnostic, "diagnostic", d768[:], false, "Diagnostic"})
	reg_add(&r, Semantic_Backend_Spec{"crystal-cpu-p2", "crystallis/p2", "cpu", .Diagnostic, "diagnostic", d768[:], false, "Diagnostic"})
	reg_add(&r, Semantic_Backend_Spec{"crystal-g1", "crystallis/g1", "gpu", .Diagnostic, "diagnostic", d768[:], false, "Diagnostic"})
	reg_add(&r, Semantic_Backend_Spec{"crystal-g2", "crystallis/g2", "gpu", .Diagnostic, "diagnostic", d768[:], false, "Diagnostic"})
	// Rejected experimental quantization/activation LUT producer
	reg_add(&r, Semantic_Backend_Spec{"crystal-p6", "P6_Pair_Act_Lut", "gpu", .Rejected, "rejected", d768[:], false, "Rejected producer"})

	return r
}

backend_registry_destroy :: proc(r: ^Backend_Registry) {
	if r == nil do return
	for _, &v in r.specs {
		delete(v.profile_id, r.allocator)
		delete(v.producer_id, r.allocator)
		delete(v.device_kind, r.allocator)
		delete(v.role, r.allocator)
		delete(v.supported_dimensions, r.allocator)
		delete(v.notes, r.allocator)
	}
	delete(r.specs)
	delete(r.default_profile, r.allocator)
	delete(r.default_lexical_profile, r.allocator)
	r^ = {}
}

is_rejected_producer :: proc(producer_id: string) -> bool {
	if strings.contains(producer_id, "P6_Pair_Act_Lut") ||
		strings.contains(producer_id, "crystal-p6") ||
		strings.contains(producer_id, "rejected") {
		return true
	}
	return false
}

select_backend :: proc(
	r: ^Backend_Registry,
	requested_profile: string,
	available_profiles: []string,
	allow_fallback: bool,
	fallback_chain: []string,
) -> (Selected_Backend_Outcome, bool) {
	if r == nil do return {}, false
	spec, ok := r.specs[requested_profile]
	if !ok do return {}, false
	if spec.admission == .Rejected || spec.admission == .Disabled do return {}, false

	for ap in available_profiles {
		if ap == requested_profile {
			return Selected_Backend_Outcome{
				requested_profile = requested_profile,
				selected_profile  = requested_profile,
				fell_back         = false,
				admission         = spec.admission,
				reason            = "exact profile match",
			}, true
		}
	}

	if !allow_fallback do return {}, false

	for fb in fallback_chain {
		fb_spec, ok_fb := r.specs[fb]
		if !ok_fb do continue
		if fb_spec.admission == .Rejected || fb_spec.admission == .Disabled do continue
		for ap in available_profiles {
			if ap == fb {
				return Selected_Backend_Outcome{
					requested_profile = requested_profile,
					selected_profile  = fb,
					fell_back         = true,
					admission         = fb_spec.admission,
					reason            = "fallback chain match",
				}, true
			}
		}
	}
	return {}, false
}

@(private)
space_in_set :: proc "contextless" (set: []string, val: string) -> bool {
	if len(set) == 0 do return true
	for s in set {
		if s == val do return true
	}
	return false
}

evaluate_compatibility :: proc(
	r: ^Backend_Registry,
	policy: Compatibility_Policy,
	query_space: string,
	query_producer: string,
	query_dim: u32,
	index_space: string,
	index_producer: string,
	index_dim: u32,
) -> Compatibility_Decision {
	_ = r
	if is_rejected_producer(query_producer) || is_rejected_producer(index_producer) {
		return Compatibility_Decision{
			compatible     = false,
			query_space    = query_space,
			query_producer = query_producer,
			index_space    = index_space,
			index_producer = index_producer,
			reason         = "rejected producer",
		}
	}
	if policy.require_same_dimension && query_dim != index_dim {
		return Compatibility_Decision{
			compatible     = false,
			query_space    = query_space,
			query_producer = query_producer,
			index_space    = index_space,
			index_producer = index_producer,
			reason         = "dimension mismatch",
		}
	}
	if query_space == index_space {
		return Compatibility_Decision{
			compatible     = true,
			same_space     = true,
			bridged        = false,
			query_space    = query_space,
			query_producer = query_producer,
			index_space    = index_space,
			index_producer = index_producer,
			reason         = "same numerical space",
		}
	}
	if !policy.allow_cross_backend_read {
		return Compatibility_Decision{
			compatible     = false,
			query_space    = query_space,
			query_producer = query_producer,
			index_space    = index_space,
			index_producer = index_producer,
			reason         = "cross-backend reads blocked by strict policy",
		}
	}
	if space_in_set(policy.compatible_index_spaces, index_space) &&
		space_in_set(policy.compatible_query_spaces, query_space) {
		return Compatibility_Decision{
			compatible     = true,
			same_space     = false,
			bridged        = true,
			query_space    = query_space,
			query_producer = query_producer,
			index_space    = index_space,
			index_producer = index_producer,
			reason         = "explicitly bridged cross-backend read",
		}
	}
	return Compatibility_Decision{
		compatible     = false,
		query_space    = query_space,
		query_producer = query_producer,
		index_space    = index_space,
		index_producer = index_producer,
		reason         = "space pair not in explicit bridge allowlist",
	}
}
