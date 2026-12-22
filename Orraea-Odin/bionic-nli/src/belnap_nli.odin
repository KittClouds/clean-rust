package bionic_nli

// Forward/Reverse NLI adjudication & Belnap 4-valued logic contract
// mirroring rust-native/phoenix/crates/phoenix-rel-post/src/nli.rs.
// Designed for direct in-process tie-breaking by looking-glass-db and seekertype.

REVERSE_MIN_ENTAILMENT :: f32(0.50)

Belnap_4Val :: enum u8 {
	Unknown   = 0, // neither strong support nor strong opposition
	Supported = 1, // strong entailment, weak contradiction
	Opposed   = 2, // strong contradiction, weak entailment
	Contested = 3, // conflicting strong support & opposition (e.g. bidirectional conflict)
}

Nli_Pair_Judgment :: struct {
	forward:        Nli_Scores,
	reverse:        Nli_Scores,
	used_reverse:   bool,
	belnap:         Belnap_4Val,
	best_label:     Nli_Label,
	support_margin: f32, // entailment - contradiction
}

belnap_from_scores :: proc "contextless" (s: Nli_Scores, ent_thresh := f32(0.55), con_thresh := f32(0.55)) -> Belnap_4Val {
	has_sup := s.entailment >= ent_thresh
	has_opp := s.contradiction >= con_thresh
	if has_sup && has_opp do return .Contested
	if has_sup do return .Supported
	if has_opp do return .Opposed
	return .Unknown
}

// Combines forward (premise -> hypothesis) and optional reverse (hypothesis -> premise)
// into a deterministic Belnap 4-valued adjudication.
belnap_combine_bidirectional :: proc "contextless" (
	fwd: Nli_Scores,
	rev: Nli_Scores,
	used_rev: bool,
	ent_thresh := f32(0.55),
	con_thresh := f32(0.55),
) -> Nli_Pair_Judgment {
	b_fwd := belnap_from_scores(fwd, ent_thresh, con_thresh)
	b_out := b_fwd
	if used_rev {
		b_rev := belnap_from_scores(rev, ent_thresh, con_thresh)
		if (b_fwd == .Supported && b_rev == .Opposed) || (b_fwd == .Opposed && b_rev == .Supported) {
			b_out = .Contested
		} else if b_fwd == .Unknown && b_rev != .Unknown {
			b_out = b_rev
		} else if b_rev == .Contested {
			b_out = .Contested
		}
	}
	return Nli_Pair_Judgment{
		forward        = fwd,
		reverse        = rev,
		used_reverse   = used_rev,
		belnap         = b_out,
		best_label     = nli_argmax_label(fwd),
		support_margin = fwd.entailment - fwd.contradiction,
	}
}

// Direct high-level seam for looking-glass-db / seekertype callers.
nli_judge_bidirectional :: proc(
	eng: ^Nli_Engine,
	premise: string,
	hypothesis: string,
	ent_thresh := f32(0.55),
	con_thresh := f32(0.55),
) -> (j: Nli_Pair_Judgment, err: Nli_Error) {
	pairs := [1]Nli_Pair{{premise = premise, hypothesis = hypothesis}}
	fwd_out: [1]Nli_Scores
	if err = nli_score_pairs(eng, pairs[:], fwd_out[:]); err != .None do return {}, err
	fwd := fwd_out[0]
	rev: Nli_Scores
	used_rev := false
	if fwd.entailment >= REVERSE_MIN_ENTAILMENT || fwd.contradiction >= con_thresh {
		rpairs := [1]Nli_Pair{{premise = hypothesis, hypothesis = premise}}
		rev_out: [1]Nli_Scores
		if err = nli_score_pairs(eng, rpairs[:], rev_out[:]); err != .None do return {}, err
		rev = rev_out[0]
		used_rev = true
	}
	return belnap_combine_bidirectional(fwd, rev, used_rev, ent_thresh, con_thresh), .None
}
