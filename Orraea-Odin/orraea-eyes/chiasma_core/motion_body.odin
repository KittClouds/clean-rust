package chiasma_core

import ar "../eye_arith"

// This seam gives future reduced-rank or Schur-complement bodies one stable
// certification boundary without changing the dynamic-eye caller.
Motion_Body_Gap_Proc :: proc "contextless" (
	body: rawptr,
	wi, cj: u32,
	query_gap_lower, required_gap: f64,
) -> Gap_Verdict

Motion_Body_Seam :: struct {
	gap_certify: Motion_Body_Gap_Proc,
	ctx:         rawptr,
}

motion_body_gap_certify :: proc "contextless" (
	body: Motion_Body_Seam,
	wi, cj: u32,
	query_gap_lower, required_gap: f64,
) -> Gap_Verdict {
	if body.gap_certify == nil || !ar.f64_is_finite_bits(query_gap_lower) || !ar.f64_is_finite_bits(required_gap) || required_gap < 0 {
		return .Unresolved
	}
	return body.gap_certify(body.ctx, wi, cj, query_gap_lower, required_gap)
}
