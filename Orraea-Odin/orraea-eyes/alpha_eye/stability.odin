package alpha_eye

import ar "../eye_arith"
import cc "../chiasma_core"

MAX_NORMAL_FAN_PAIRS :: 64

Stability_Error :: enum u8 {
	None,
	Bad_Count,
	Non_Finite,
	Non_Positive_Margin,
}

Normal_Fan_Pair :: struct {
	winner_id:          u64,
	challenger_id:      u64,
	margin_lower:       f64,
	difference_norm_hi: f64,
}

Stability_Ball :: struct {
	valid:               bool,
	radius:              f64,
	wall_winner_id:      u64,
	wall_challenger_id:  u64,
	constraints_checked: u32,
}

normal_fan_stability_ball :: proc "contextless" (pairs: []Normal_Fan_Pair) -> (Stability_Ball, Stability_Error) {
	ball: Stability_Ball
	if len(pairs) == 0 || len(pairs) > MAX_NORMAL_FAN_PAIRS { return ball, .Bad_Count }
	ball.radius = 1.0e300
	for pair in pairs {
		if !ar.f64_is_finite_bits(pair.margin_lower) || !ar.f64_is_finite_bits(pair.difference_norm_hi) || pair.difference_norm_hi < 0 {
			return Stability_Ball{}, .Non_Finite
		}
		if pair.margin_lower <= 0 { return Stability_Ball{}, .Non_Positive_Margin }
		if pair.difference_norm_hi == 0 { ball.constraints_checked += 1; continue }
		radius := ar.f64_next_down(pair.margin_lower / pair.difference_norm_hi)
		if radius < ball.radius {
			ball.radius = radius
			ball.wall_winner_id = pair.winner_id
			ball.wall_challenger_id = pair.challenger_id
		}
		ball.constraints_checked += 1
	}
	if ball.constraints_checked == 0 || ball.radius == 1.0e300 { return Stability_Ball{}, .Bad_Count }
	ball.valid = true
	return ball, .None
}

stability_ball_contains :: proc "contextless" (ball: Stability_Ball, displacement_norm_hi: f64) -> bool {
	return ball.valid && ar.f64_is_finite_bits(displacement_norm_hi) && displacement_norm_hi >= 0 && displacement_norm_hi < ball.radius
}

Route_Key :: struct {
	kind: u8,
	id:   u32,
}

Sparse_Change :: struct {
	epoch:      u64,
	entity_id:  u64,
	route:      Route_Key,
	before_bits: u32,
	after_bits:  u32,
}

MAX_CHANGE_JOURNAL :: 256

Change_Journal :: struct {
	entries:       [MAX_CHANGE_JOURNAL]Sparse_Change,
	count:         u16,
	current_epoch: u64,
	retraction_watermark: u64,
}

Change_Error :: enum u8 {
	None,
	Full,
	Bad_Order,
	Bad_Identity,
}

journal_append :: proc "contextless" (journal: ^Change_Journal, change: Sparse_Change) -> Change_Error {
	if journal == nil || change.entity_id == 0 || change.route.id == 0 { return .Bad_Identity }
	if journal.count >= MAX_CHANGE_JOURNAL { return .Full }
	if change.epoch <= journal.current_epoch { return .Bad_Order }
	journal.entries[journal.count] = change
	journal.count += 1
	journal.current_epoch = change.epoch
	return .None
}

Proof_Frontier :: struct {
	birth_epoch:       u64,
	winner_id:         u64,
	runner_up_id:      u64,
	active_route:      Route_Key,
	stability:         Stability_Ball,
	fence:             cc.Lens_Fence,
	retained_lower_bound: f64,
}

Frontier_Verdict :: enum u8 {
	Preserve,
	Recompute,
	Fail_Closed,
}

frontier_validate :: proc "contextless" (
	frontier: Proof_Frontier,
	journal: ^Change_Journal,
	query_route: Route_Key,
	displacement_norm_hi: f64,
	collapsed_query_mask: u64,
	active_authority_mark: u64,
) -> Frontier_Verdict {
	if journal == nil || !frontier.stability.valid || frontier.birth_epoch < journal.retraction_watermark ||
	   !ar.f64_is_finite_bits(frontier.retained_lower_bound) || frontier.retained_lower_bound < 0 {
		return .Fail_Closed
	}
	if !cc.lens_downstream_query_allowed(frontier.fence, collapsed_query_mask, active_authority_mark) {
		return .Fail_Closed
	}
	if !stability_ball_contains(frontier.stability, displacement_norm_hi) { return .Recompute }
	for change in journal.entries[:journal.count] {
		if change.epoch <= frontier.birth_epoch { continue }
		if change.entity_id == frontier.winner_id || change.entity_id == frontier.runner_up_id { return .Recompute }
		if change.route.kind == query_route.kind && change.route.id == query_route.id { return .Recompute }
	}
	return .Preserve
}
