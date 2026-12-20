package grimoire_trace_ad

import "core:fmt"
import cb "../../cbwa-v2/src"
import df "../../dragonfly-spanner/src"
import kt "../../kitsune-trace/src"

smoke :: proc() {
	fn := kt.fnf_init()
	defer kt.fnf_destroy(&fn)
	ev := kt.Trace_Event{op = 1, footprint = kt.footprint_make(1, 2)}
	_ = kt.fnf_push(&fn, ev)
	reg := cb.law_registry_init()
	defer cb.law_registry_destroy(&reg)
	pa := df.pat_arena_init()
	defer df.pat_arena_destroy(&pa)
	fmt.println("smoke ok", len(fn.events), len(reg.laws), len(pa.nodes), cb.CBWA_ABI_V2_5)
}
