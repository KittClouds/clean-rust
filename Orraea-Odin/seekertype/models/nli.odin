package seeker_models

// Relation adjudication: R08's NLI stage (phoenix-rel-post nli_stage.rs + worker.rs) on
// bionic-nli (UltraBERT-150M-nli, raw Vulkan 1.3, crystal UBRT01 arm B, bionic-nli-a001).
//
// R08 typed each candidate pair with GLiREL, then asked ModernBERT NLI whether the evidence
// window entails the relation's hypotheses ("{head} is a member of {tail}." …), taking the
// best-entailed template per direction. SeekerType has no GLiREL: its candidates are untyped
// co-presence pairs, so every relation type allowed by the two entities' kinds is put to the
// NLI model in both directions and the best-entailed one wins. Templates and thresholds are
// R08's: supported at entailment ≥ 0.72, review at ≥ 0.56, opposed at contradiction ≥ 0.74.
// A verdict is a proposal: owner decisions remain the only authority.
//
// Runs on the app's Vulkan worker thread only: see vkshare.odin.

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import bn "../../bionic-nli/src"

NLI_CRYSTAL_PATHS := [?]string{
	`G:\bionic-nli-a001-target\ultrabert-nli-bookendq8.ubrt01`,
	`D:\orraenix-host-target\bionic-nli-a001-target\ultrabert-nli-bookendq8.ubrt01`,
}
NLI_MAX_PAIRS :: 64
NLI_MAX_TOKENS :: 8192
NLI_PREMISE_MAX :: 1200 // bytes of evidence per candidate

NLI_SUPPORT :: f32(0.72)
NLI_REVIEW :: f32(0.56)
NLI_CONTRADICT :: f32(0.74)

Nli_Role :: enum u8 {Person, Group, Place, Other}

Nli_Call :: enum u8 {Unknown, Review, Supported, Opposed}

NLI_CALL_NAMES := [Nli_Call]string{.Unknown = "unknown", .Review = "review", .Supported = "supported", .Opposed = "opposed"}

Nli_Verdict :: struct {
	call:          Nli_Call,
	edge:          string, // static: R08 edge type (member_of, located_in, …)
	a_is_head:     bool,   // direction: the pair's first entity is the head
	entailment:    f32,
	neutral:       f32,
	contradiction: f32,
	hypotheses:    int,
}

Nli :: struct {
	ctx:     ^bn.Vk_Context,
	ps:      bn.Pipeline_Set,
	ps_ok:   bool,
	eng:     ^bn.Nli_Engine,
	ok:      bool,
	error:   string, // static
	path:    string, // static
	load_ms: f64,
	device:  string, // owned
	judged:  int,
	pairs:   int,
	last_ms: f64,
}

@(private = "file")
Rel_Spec :: struct {
	edge:      string,
	templates: []string,
}

// R08 worker.rs build_relation_hypotheses, verbatim templates
@(private = "file")
REL_WORKS_FOR := []string{"{head} works for {tail}.", "{head} is employed by {tail}.", "{head} serves {tail}."}
@(private = "file")
REL_MEMBER_OF := []string{"{head} is a member of {tail}.", "{head} belongs to {tail}.", "{head} is part of {tail}."}
@(private = "file")
REL_ALLIED := []string{"{head} is allied with {tail}.", "{head} supports {tail}.", "{head} stands with {tail}."}
@(private = "file")
REL_OPPOSES := []string{"{head} opposes {tail}.", "{head} is against {tail}.", "{head} fights {tail}."}
@(private = "file")
REL_COMMANDS := []string{"{head} commands {tail}.", "{head} leads {tail}.", "{head} is in charge of {tail}."}
@(private = "file")
REL_PROTECTS := []string{"{head} protects {tail}.", "{head} defends {tail}.", "{head} guards {tail}."}
@(private = "file")
REL_LOCATED := []string{"{head} is located in {tail}.", "{head} is in {tail}.", "{head} is based in {tail}."}
@(private = "file")
REL_RELATED := []string{"{head} is related to {tail}."}

nli_open :: proc(n: ^Nli) -> bool {
	t0 := time.tick_now()
	for p in NLI_CRYSTAL_PATHS do if os.exists(p) {
		n.path = p
		break
	}
	if n.path == "" {
		n.error = "The bionic-nli crystal was not found."
		return false
	}
	ctx, cerr := bn.vk_context_init(false)
	if cerr != .None {
		n.error = "Vulkan did not start for NLI."
		return false
	}
	n.ctx = ctx
	vk_bound(ctx.device)
	ps, perr := bn.pipelines_init(ctx)
	if perr != .None {
		n.error = "The NLI shaders did not build."
		return false
	}
	n.ps, n.ps_ok = ps, true
	eng, eerr := bn.nli_engine_init(ctx, ps, n.path, NLI_MAX_TOKENS, NLI_MAX_PAIRS, false)
	if eerr != .None {
		n.error = eerr == .Custody_Mismatch ? "The NLI crystal failed its BLAKE3 custody check." : "The NLI engine did not load."
		return false
	}
	n.eng = eng
	n.device = strings.clone(bn.vk_caps_device_name(&ctx.caps))
	n.load_ms = time.duration_milliseconds(time.tick_since(t0))
	n.ok = true
	return true
}

nli_close :: proc(n: ^Nli) {
	if n.ctx != nil do vk_bind(n.ctx.instance, n.ctx.device)
	if n.eng != nil do bn.nli_engine_destroy(n.eng)
	if n.ps_ok do bn.pipelines_destroy(n.ctx, &n.ps)
	dev := n.ctx != nil ? n.ctx.device : nil
	if n.ctx != nil do bn.vk_context_destroy(n.ctx)
	vk_unbound(dev)
	delete(n.device)
	n^ = {}
}

@(private = "file")
specs_for :: proc(ra, rc: Nli_Role, out: ^[dynamic]Rel_Spec) {
	clear(out)
	agent :: proc(r: Nli_Role) -> bool {return r == .Person || r == .Group}
	switch {
	case ra == .Place || rc == .Place:
		if ra == .Place && rc == .Place {
			append(out, Rel_Spec{"located_in", REL_LOCATED})
		} else {
			append(out, Rel_Spec{"located_in", REL_LOCATED})
			if agent(ra) || agent(rc) do append(out, Rel_Spec{"protects", REL_PROTECTS})
		}
	case ra == .Person && rc == .Person:
		append(out, Rel_Spec{"allied_with", REL_ALLIED}, Rel_Spec{"opposes", REL_OPPOSES}, Rel_Spec{"commands", REL_COMMANDS}, Rel_Spec{"protects", REL_PROTECTS})
	case agent(ra) && agent(rc) && ra != rc:
		append(out, Rel_Spec{"member_of", REL_MEMBER_OF}, Rel_Spec{"works_for", REL_WORKS_FOR}, Rel_Spec{"commands", REL_COMMANDS}, Rel_Spec{"opposes", REL_OPPOSES}, Rel_Spec{"allied_with", REL_ALLIED})
	case ra == .Group && rc == .Group:
		append(out, Rel_Spec{"allied_with", REL_ALLIED}, Rel_Spec{"opposes", REL_OPPOSES})
	case:
		append(out, Rel_Spec{"related_to", REL_RELATED})
	}
}

@(private = "file")
fill :: proc(t, head, tail: string) -> string {
	s, _ := strings.replace_all(t, "{head}", head, context.temp_allocator)
	s, _ = strings.replace_all(s, "{tail}", tail, context.temp_allocator)
	return s
}

// One candidate: every allowed relation in both directions (located_in only with the place
// as tail, as R08's directed spec would), one batch, best entailment wins.
nli_judge :: proc(n: ^Nli, premise, a_name: string, ra: Nli_Role, c_name: string, rc: Nli_Role) -> (v: Nli_Verdict, ok: bool) {
	if !n.ok do return {}, false
	prem := premise
	if len(prem) > NLI_PREMISE_MAX {
		cut := NLI_PREMISE_MAX
		for cut > 0 && (prem[cut] & 0xC0) == 0x80 do cut -= 1
		prem = prem[:cut]
	}
	specs := make([dynamic]Rel_Spec, 0, 8, context.temp_allocator)
	specs_for(ra, rc, &specs)
	Hyp :: struct {spec: int, a_head: bool}
	pairs := make([dynamic]bn.Nli_Pair, 0, 32, context.temp_allocator)
	meta := make([dynamic]Hyp, 0, 32, context.temp_allocator)
	for sp, si in specs {
		for dir in 0 ..< 2 {
			a_head := dir == 0
			if sp.edge == "located_in" || sp.edge == "protects" && (ra == .Place || rc == .Place) {
				// the place is always the tail
				a_head = rc == .Place
				if dir == 1 do break
			}
			if sp.edge == "related_to" || sp.edge == "allied_with" || sp.edge == "opposes" && ra == rc {
				if dir == 1 do break // symmetric
			}
			head, tail := a_head ? a_name : c_name, a_head ? c_name : a_name
			for t in sp.templates {
				append(&pairs, bn.Nli_Pair{premise = prem, hypothesis = fill(t, head, tail)})
				append(&meta, Hyp{si, a_head})
			}
		}
	}
	if len(pairs) == 0 || len(pairs) > NLI_MAX_PAIRS do return {}, false
	t0 := time.tick_now()
	vk_bind(n.ctx.instance, n.ctx.device)
	scores := make([]bn.Nli_Scores, len(pairs), context.temp_allocator)
	if bn.nli_score_pairs(n.eng, pairs[:], scores) != .None do return {}, false
	best := -1
	for s, i in scores {
		if best < 0 || s.entailment > scores[best].entailment || (s.entailment == scores[best].entailment && s.contradiction < scores[best].contradiction) do best = i
	}
	s := scores[best]
	v = Nli_Verdict{
		edge = specs[meta[best].spec].edge, a_is_head = meta[best].a_head,
		entailment = s.entailment, neutral = s.neutral, contradiction = s.contradiction, hypotheses = len(pairs),
	}
	switch {
	case s.entailment >= NLI_SUPPORT:     v.call = .Supported
	case s.entailment >= NLI_REVIEW:      v.call = .Review
	case s.contradiction >= NLI_CONTRADICT: v.call = .Opposed
	case:                                 v.call = .Unknown
	}
	n.judged += 1
	n.pairs += len(pairs)
	n.last_ms = time.duration_milliseconds(time.tick_since(t0))
	return v, true
}

// "member of", "located in" …
nli_edge_words :: proc(edge: string, buf: []u8) -> string {
	n := min(len(edge), len(buf))
	for i in 0 ..< n do buf[i] = edge[i] == '_' ? ' ' : edge[i]
	return string(buf[:n])
}

nli_verdict_text :: proc(v: Nli_Verdict, a_name, c_name: string) -> string {
	eb: [32]u8
	head, tail := v.a_is_head ? a_name : c_name, v.a_is_head ? c_name : a_name
	return fmt.tprintf("%s %s %s", head, nli_edge_words(v.edge, eb[:]), tail)
}
