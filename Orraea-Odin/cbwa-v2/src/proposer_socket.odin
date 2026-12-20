package cbwa_v2

import "core:mem"

Origin_Trust_Entry :: struct {
	source_id:          u32,
	claimed_origin_id:  u64,
	canonical_origin_id: u64,
}

Origin_Trust_Registry :: struct {
	entries:  [dynamic]Origin_Trust_Entry,
	allocator: mem.Allocator,
}

origin_trust_init :: proc(allocator := context.allocator) -> Origin_Trust_Registry {
	return Origin_Trust_Registry{entries = make([dynamic]Origin_Trust_Entry, 0, 16, allocator), allocator = allocator}
}

origin_trust_destroy :: proc(registry: ^Origin_Trust_Registry) {
	if registry == nil do return
	delete(registry.entries)
	registry^ = {}
}

// This registry is populated by the trusted intake controller, never by a
// proposer payload. A claim absent from it remains independent and unmerged.
origin_trust_register :: proc(registry: ^Origin_Trust_Registry, source_id: u32, claimed_id, canonical_id: u64) -> bool {
	if registry == nil || source_id == 0 || claimed_id == 0 || canonical_id == 0 do return false
	for entry in registry.entries {
		if entry.source_id == source_id && entry.claimed_origin_id == claimed_id {
			return entry.canonical_origin_id == canonical_id
		}
	}
	append(&registry.entries, Origin_Trust_Entry{source_id = source_id, claimed_origin_id = claimed_id, canonical_origin_id = canonical_id})
	return true
}

@(private)
origin_trust_resolve :: proc(registry: ^Origin_Trust_Registry, source_id: u32, claimed_id: u64) -> (canonical_id: u64, trusted: bool) {
	if registry == nil || claimed_id == 0 do return 0, false
	for entry in registry.entries {
		if entry.source_id == source_id && entry.claimed_origin_id == claimed_id do return entry.canonical_origin_id, true
	}
	return 0, false
}

Untrusted_Law_Proposal :: struct {
	source_id:        u32,
	proposal_id:      u64,
	support_psi:      Formula_Id,
	guard_psi:        Formula_Id,
	guard_mask:       u64,
	collapsed_mask:   u64,
	measure_before:   u32,
	measure_after:    u32,
	acq_cost:         i64,
	attempt_cost:     i64,
	admission_cost:   i64,
	has_origin_root:  bool,
	origin_root_var:  u16,
	claimed_origin_id: u64,
}

Proposal_Intake_Status :: enum u8 {
	Accepted,
	Duplicate_Replay,
	Rejected_Malformed,
	Rejected_Negative_Cost,
	Rejected_Non_Terminating,
	Rejected_Origin_Conflict,
	Rejected_Replay_Conflict,
}

Proposal_Origin_Status :: enum u8 {
	Not_Claimed,
	Untrusted_Claim,
	Trusted_Bound,
}

Proposal_Intake_Result :: struct {
	status:               Proposal_Intake_Status,
	origin_status:        Proposal_Origin_Status,
	law_id:               u32,
	canonical_origin_id:  u64,
	error:                Law_Error,
}

Proposal_Receipt_Entry :: struct {
	source_id:           u32,
	proposal_id:         u64,
	proposal:            Untrusted_Law_Proposal,
	law_id:              u32,
	origin_status:       Proposal_Origin_Status,
	canonical_origin_id: u64,
}

Proposal_Receipt_Registry :: struct {
	entries:   [dynamic]Proposal_Receipt_Entry,
	allocator: mem.Allocator,
}

proposal_receipts_init :: proc(allocator := context.allocator) -> Proposal_Receipt_Registry {
	return Proposal_Receipt_Registry{entries = make([dynamic]Proposal_Receipt_Entry, 0, 32, allocator), allocator = allocator}
}

proposal_receipts_destroy :: proc(registry: ^Proposal_Receipt_Registry) {
	if registry == nil do return
	delete(registry.entries)
	registry^ = {}
}

@(private)
proposals_equal :: #force_inline proc(a, b: Untrusted_Law_Proposal) -> bool {
	return a.source_id == b.source_id && a.proposal_id == b.proposal_id && a.support_psi == b.support_psi &&
		a.guard_psi == b.guard_psi && a.guard_mask == b.guard_mask && a.collapsed_mask == b.collapsed_mask &&
		a.measure_before == b.measure_before && a.measure_after == b.measure_after && a.acq_cost == b.acq_cost &&
		a.attempt_cost == b.attempt_cost && a.admission_cost == b.admission_cost &&
		a.has_origin_root == b.has_origin_root && a.origin_root_var == b.origin_root_var &&
		a.claimed_origin_id == b.claimed_origin_id
}

// The socket accepts typed untrusted proposals only after validating every
// reference and cost. Unregistered origin claims never become equality
// constraints; registered claims are bound before empirical law admission.
proposer_socket_intake :: proc(
	reg: ^Law_Registry,
	cs: ^Conditioning_State,
	origins: ^Origin_Trust_Registry,
	receipts: ^Proposal_Receipt_Registry,
	authenticated_source_id: u32,
	proposal: Untrusted_Law_Proposal,
) -> Proposal_Intake_Result {
	rejected := Proposal_Intake_Result{status = .Rejected_Malformed, law_id = max(u32)}
	if reg == nil || cs == nil || receipts == nil || authenticated_source_id == 0 ||
		proposal.source_id != authenticated_source_id || proposal.source_id == 0 || proposal.proposal_id == 0 ||
		u32(proposal.support_psi) >= u32(len(cs.nodes)) || u32(proposal.guard_psi) >= u32(len(cs.nodes)) {
		return rejected
	}
	for entry in receipts.entries {
		if entry.source_id != proposal.source_id || entry.proposal_id != proposal.proposal_id do continue
		if proposals_equal(entry.proposal, proposal) {
			return Proposal_Intake_Result{
				status = .Duplicate_Replay,
				origin_status = entry.origin_status,
				law_id = entry.law_id,
				canonical_origin_id = entry.canonical_origin_id,
			}
		}
		return Proposal_Intake_Result{status = .Rejected_Replay_Conflict, law_id = max(u32)}
	}
	if proposal.acq_cost < 0 || proposal.attempt_cost < 0 || proposal.admission_cost < 0 {
		return Proposal_Intake_Result{status = .Rejected_Negative_Cost, law_id = max(u32)}
	}
	if proposal.measure_after >= proposal.measure_before {
		return Proposal_Intake_Result{status = .Rejected_Non_Terminating, law_id = max(u32), error = .Non_Terminating_Rule_Rejected}
	}
	origin_status := Proposal_Origin_Status.Not_Claimed
	canonical_id: u64 = 0
	if proposal.claimed_origin_id != 0 {
		origin_status = .Untrusted_Claim
		if proposal.has_origin_root {
			if proposal.origin_root_var >= cs.num_vars do return rejected
			if trusted_id, trusted := origin_trust_resolve(origins, proposal.source_id, proposal.claimed_origin_id); trusted {
				if !cond_bind_shared_origin(cs, proposal.origin_root_var, trusted_id) {
					return Proposal_Intake_Result{status = .Rejected_Origin_Conflict, origin_status = .Untrusted_Claim, law_id = max(u32)}
				}
				canonical_id = trusted_id
				origin_status = .Trusted_Bound
			}
		} else {
			return rejected
		}
	} else if proposal.has_origin_root && proposal.origin_root_var >= cs.num_vars {
		return rejected
	}
	law_id, err := law_admit_empirical(
		reg,
		cs,
		proposal.support_psi,
		proposal.guard_psi,
		proposal.guard_mask,
		proposal.collapsed_mask,
		proposal.measure_before,
		proposal.measure_after,
		acq_cost = proposal.acq_cost,
		attempt_cost = proposal.attempt_cost,
		admission_cost = proposal.admission_cost,
	)
	if err != .None do return Proposal_Intake_Result{status = .Rejected_Malformed, origin_status = origin_status, law_id = max(u32), error = err}
	append(&receipts.entries, Proposal_Receipt_Entry{
		source_id = proposal.source_id,
		proposal_id = proposal.proposal_id,
		proposal = proposal,
		law_id = law_id,
		origin_status = origin_status,
		canonical_origin_id = canonical_id,
	})
	return Proposal_Intake_Result{status = .Accepted, origin_status = origin_status, law_id = law_id, canonical_origin_id = canonical_id}
}

Untrusted_Observation :: struct {
	source_id:               u32,
	sample_id:               u64,
	state_bits:              u64,
	observed_mask:           u64,
	outcome:                 bool,
	observed_signature_hash: u64,
	gen_id:                  u64,
	causal_height:           u32,
	history_digest:          u64,
	has_origin_root:         bool,
	origin_root_var:         u16,
	claimed_origin_id:       u64,
}

Observation_Intake_Status :: enum u8 {
	Accepted,
	Rejected_Malformed,
	Rejected_Unknown_Bits,
	Rejected_Origin_Conflict,
}

Observation_Intake_Result :: struct {
	status:              Observation_Intake_Status,
	origin_status:       Proposal_Origin_Status,
	canonical_origin_id: u64,
	observation:         Observed_Outcome,
}

// Outcome evidence is written by the trusted execution/checking side, not by
// the proposer socket. The registry is the in-process boundary between
// untrusted observations and mutation of the law registry.
Outcome_Evidence_Entry :: struct {
	verifier_id: u32,
	observation: Observed_Outcome,
}

Outcome_Evidence_Registry :: struct {
	trusted_verifiers: [dynamic]u32,
	entries:           [dynamic]Outcome_Evidence_Entry,
	allocator:         mem.Allocator,
}

outcome_evidence_init :: proc(allocator := context.allocator) -> Outcome_Evidence_Registry {
	return Outcome_Evidence_Registry{
		trusted_verifiers = make([dynamic]u32, 0, 4, allocator),
		entries = make([dynamic]Outcome_Evidence_Entry, 0, 32, allocator),
		allocator = allocator,
	}
}

outcome_evidence_destroy :: proc(registry: ^Outcome_Evidence_Registry) {
	if registry == nil do return
	delete(registry.trusted_verifiers)
	delete(registry.entries)
	registry^ = {}
}

// Configure verifier identities from trusted runtime setup, never from a
// proposal packet. This is an application trust boundary, not a signature.
outcome_evidence_authorize_verifier :: proc(registry: ^Outcome_Evidence_Registry, verifier_id: u32) -> bool {
	if registry == nil || verifier_id == 0 do return false
	for existing in registry.trusted_verifiers do if existing == verifier_id do return true
	append(&registry.trusted_verifiers, verifier_id)
	return true
}

@(private)
observations_equal :: #force_inline proc(a, b: Observed_Outcome) -> bool {
	return a.sample_id == b.sample_id && a.source_id == b.source_id && a.state_bits == b.state_bits &&
		a.observed_mask == b.observed_mask && a.outcome == b.outcome &&
		a.observed_signature_hash == b.observed_signature_hash && a.gen_id == b.gen_id &&
		a.causal_height == b.causal_height && a.history_digest == b.history_digest
}

outcome_evidence_record :: proc(
	registry: ^Outcome_Evidence_Registry,
	verifier_id: u32,
	observation: Observed_Outcome,
) -> bool {
	if registry == nil || verifier_id == 0 || observation.sample_id == 0 || observation.source_id == 0 ||
		observation.observed_mask == 0 || (observation.state_bits & ~observation.observed_mask) != 0 {
		return false
	}
	trusted := false
	for id in registry.trusted_verifiers do if id == verifier_id { trusted = true; break }
	if !trusted do return false
	for entry in registry.entries {
		if entry.observation.sample_id == observation.sample_id && entry.observation.source_id == observation.source_id {
			return entry.verifier_id == verifier_id && observations_equal(entry.observation, observation)
		}
	}
	append(&registry.entries, Outcome_Evidence_Entry{verifier_id = verifier_id, observation = observation})
	return true
}

outcome_evidence_contains :: proc(registry: ^Outcome_Evidence_Registry, observation: Observed_Outcome) -> bool {
	if registry == nil do return false
	for entry in registry.entries {
		if observations_equal(entry.observation, observation) {
			for verifier_id in registry.trusted_verifiers do if verifier_id == entry.verifier_id do return true
		}
	}
	return false
}

// Missing values stay unknown. A packet cannot smuggle values outside its
// observed mask; the intake refuses that malformed encoding rather than
// silently treating absent fields as false.
proposer_socket_observation :: proc(
	cs: ^Conditioning_State,
	origins: ^Origin_Trust_Registry,
	authenticated_source_id: u32,
	raw: Untrusted_Observation,
) -> Observation_Intake_Result {
	if cs == nil || authenticated_source_id == 0 || raw.source_id != authenticated_source_id || raw.source_id == 0 || raw.sample_id == 0 || raw.observed_mask == 0 {
		return Observation_Intake_Result{status = .Rejected_Malformed}
	}
	if (raw.state_bits & ~raw.observed_mask) != 0 do return Observation_Intake_Result{status = .Rejected_Unknown_Bits}
	origin_status := Proposal_Origin_Status.Not_Claimed
	canonical_id: u64 = 0
	if raw.claimed_origin_id != 0 {
		origin_status = .Untrusted_Claim
		if !raw.has_origin_root || raw.origin_root_var >= cs.num_vars do return Observation_Intake_Result{status = .Rejected_Malformed}
		if trusted_id, trusted := origin_trust_resolve(origins, raw.source_id, raw.claimed_origin_id); trusted {
			if !cond_bind_shared_origin(cs, raw.origin_root_var, trusted_id) {
				return Observation_Intake_Result{status = .Rejected_Origin_Conflict, origin_status = .Untrusted_Claim}
			}
			canonical_id = trusted_id
			origin_status = .Trusted_Bound
		}
	} else if raw.has_origin_root && raw.origin_root_var >= cs.num_vars {
		return Observation_Intake_Result{status = .Rejected_Malformed}
	}
	return Observation_Intake_Result{
		status = .Accepted,
		origin_status = origin_status,
		canonical_origin_id = canonical_id,
		observation = Observed_Outcome{
			sample_id = raw.sample_id,
			source_id = raw.source_id,
			state_bits = raw.state_bits,
			observed_mask = raw.observed_mask,
			outcome = raw.outcome,
			observed_signature_hash = raw.observed_signature_hash,
			gen_id = raw.gen_id,
			causal_height = raw.causal_height,
			history_digest = raw.history_digest,
		},
	}
}
