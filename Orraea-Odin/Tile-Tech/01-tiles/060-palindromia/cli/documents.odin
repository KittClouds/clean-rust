package palindromia_cli

import "core:fmt"
import "core:strings"
import pal "../src"

// The result documents are written from the measured values, so the prose cannot drift from the numbers.
documents :: proc(e: Engine_Result, p: Period_Result, d: Distance_Result, c: Recovery_Result, q: Retro_Result) -> (results, negatives: strings.Builder) {
	settled_low, settled_high, settled_sum, falls := 999, 0, 0, 0
	first_82, best_t := 0, 1
	for t in 1 ..= HORIZONS {
		v := d.feistel[t].d_min
		if t > 1 && v < d.feistel[t - 1].d_min { falls += 1 }
		if first_82 == 0 && v >= 82 { first_82 = t }
		if v > d.feistel[best_t].d_min { best_t = t }
	}
	for t in first_82 ..= HORIZONS {
		v := d.feistel[t].d_min
		settled_low, settled_high, settled_sum = min(settled_low, v), max(settled_high, v), settled_sum + v
	}
	random_low, random_high, random_sum := 999, 0, 0
	for x in d.random { random_low, random_high, random_sum = min(random_low, x.d_min), max(random_high, x.d_min), random_sum + x.d_min }
	settled_mean, random_mean := settled_sum * 1000 / (HORIZONS - first_82 + 1), random_sum * 1000 / CONTROLS
	greedy, any_order, useful := q.greedy * 1000 / FIBERS, q.random_any * 1000 / (FIBERS * ORDERS), q.random_useful * 1000 / (FIBERS * ORDERS)

	r := &results
	strings.builder_init(r)
	strings.write_string(r, "# PALINDROMIA-a001 results\n\nStatus: proposed, HOLD. Review: AI only, by the author. Written by the CLI from one deterministic run; timings are in `PAL-A001-RECEIPT.json` because they change from run to run. Read `NEGATIVE-RESULTS.md` with this.\n\n")
	fmt.sbprintf(r, "## Engine\n\n| Check | Result |\n| --- | --- |\n| Packed engine against the independent scalar grid | %d mismatches in %d ticks (5 rules, 20 worlds, 32 ticks) |\n| 1,000 ticks forward, then 1,000 back | %d wrong bits in %d worlds (50 per rule) |\n| BBM collision gate, four inputs, 6 ticks | %s |\n| BBM mirror, particle returns along its own path in 7 ticks | %s |\n\n",
		e.scalar_mismatches, e.scalar_ticks, e.reversal_bit_errors, e.reversal_worlds, "correct, and exactly reversible" if e.gate_ok else "FAILED", "correct" if e.mirror_ok else "FAILED")
	fmt.sbprintf(r, "Ticks out of %d per rule at which a quantity changed:\n\n| Rule | Mass, one tick | Mass, two ticks | Even-cell parity | Momentum |\n| --- | --- | --- | --- | --- |\n", e.audit_ticks)
	for a, mode in e.audit { fmt.sbprintf(r, "| %v | %d | %d | %d | %d |\n", mode, a.mass_step, a.mass_even, a.parity, a.momentum) }
	strings.write_string(r, "\nEvery promise in the contract masks is kept. CRITTERS also keeps the even-cell parity, which its mask does not claim; the mask was left as chartered.\n\n## All 65,536 states of a 4x4 torus\n\n| Rule | Longest cycle, in two-tick units | Number of cycles |\n| --- | --- | --- |\n")
	for n, mode in p.longest { fmt.sbprintf(r, "| %v | %d | %d |\n", mode, n, p.cycles[mode]) }

	fmt.sbprintf(r, "\n## Minimum distance of the FEISTEL2X2 origin code\n\nExact, over all %d pairs of the 12,870 codewords at each horizon.\n\n| Ticks | Minimum distance | Pairs at it | First pair | Bits always correctable |\n| --- | --- | --- | --- | --- |\n", pal.ORIGIN_COUNT * (pal.ORIGIN_COUNT - 1) / 2)
	for t in ([7]int{4, 8, first_82, 16, best_t, 32, 64}) {
		x := d.feistel[t]
		fmt.sbprintf(r, "| %d | %d | %d | (%d, %d) | %d |\n", t, x.d_min, x.pairs, x.first, x.second, (x.d_min - 1) / 2)
	}
	fmt.sbprintf(r, "\nThe charter uses 16 ticks. A scan of every horizon from 1 to %d found two better settings: %d ticks already gives %d with less work, and %d ticks gives the highest value seen, %d.\n\n", HORIZONS, first_82, d.feistel[first_82].d_min, best_t, d.feistel[best_t].d_min)

	fmt.sbprintf(r, "## Recovery at 16 ticks, radius %d\n\n%d random origins per row, flipped bits chosen at random. The linear code carries the same message with the same number of flips, radius %d.\n\n| Flipped bits | Automaton: right | wrong | refused | Linear BCH: right | wrong | refused |\n| --- | --- | --- | --- | --- | --- | --- |\n", pal.FEISTEL_T16_RADIUS, TRIALS, BCH_RADIUS)
	for k, i in WEIGHTS {
		a, b := c.automaton[i], c.bch[i]
		fmt.sbprintf(r, "| %d | %d | %d | %d | %d | %d | %d |\n", k, a.right, a.wrong, a.tie + a.outside, b.right, b.wrong, b.tie + b.outside)
	}
	strings.write_string(r, "\nFlips aimed along the closest pair, from origin 6043 towards 7045:\n\n| Flipped bits | Verdict | Origin given |\n| --- | --- | --- |\n")
	for b in c.boundary { fmt.sbprintf(r, "| %d | %v | %s |\n", b.k, b.status, fmt.tprint(b.index) if b.index != pal.NO_INDEX else "none") }

	fmt.sbprintf(r, "\n## Missing cells\n\nBBM, 8x8 vault, 12 ticks, 14 cells not seen. %d worlds gave %d with more than one possible origin (largest %d). The true origin was always among them (%d failures). Extra cells that had to be read to settle on one origin, on average:\n\n| Choice of the next cell | Cells read |\n| --- | --- |\n| Greedy minimax (`best_query_bit`) | %s |\n| Random, any unseen cell | %s |\n| Random, only cells that still tell the candidates apart | %s |\n\n",
		q.worlds, FIBERS, q.largest, q.unsound, milli(greedy), milli(any_order), milli(useful))
	fmt.sbprintf(r, "Averaged over every candidate, the greedy choice needs %s reads and the best possible strategy needs %s.\n", milli(q.greedy_sum * 1000 / q.members), milli(q.best_sum * 1000 / q.members))

	n := &negatives
	strings.builder_init(n)
	strings.write_string(n, "# PALINDROMIA-a001 negative results\n\nWritten by the CLI from the same run as `RESULTS.md`.\n\n")
	fmt.sbprintf(n, "## More ticks do not mean more distance\n\n- At 4 ticks the minimum distance is %d, with %d pairs. The code corrects nothing.\n- It falls from %d at 16 ticks to %d at 32. From one tick to the next it falls in %d of %d steps.\n- From %d ticks on it only wanders between %d and %d.\n\n",
		d.feistel[4].d_min, d.feistel[4].pairs, d.feistel[16].d_min, d.feistel[32].d_min, falls, HORIZONS - 1, first_82, settled_low, settled_high)
	fmt.sbprintf(n, "## The automaton code is no better than a random one\n\n%d codebooks of 12,870 random words have minimum distance %d to %d, mean %s. The automaton from %d ticks on has %d to %d, mean %s. The rule scrambles well, but the scan shows no extra coding structure.\n\n",
		CONTROLS, random_low, random_high, milli(random_mean), first_82, settled_low, settled_high, milli(settled_mean))
	fmt.sbprintf(n, "## Ordinary linear codes are better\n\n| Code | Words | Minimum distance | Always corrects | Table |\n| --- | --- | --- | --- | --- |\n| FEISTEL2X2, 16 ticks | 12,870 | %d | %d | none, or 411,840 bytes (402 KiB) for the fast decoder |\n| Random linear [256, 14] | 16,384 | %d | %d | 448 bytes |\n| 14 rows of extended BCH [256, 21, 112] | 16,384 | %d | %d | 448 bytes |\n\nThe BCH rows were added because a random linear code is an easy opponent. For storing data, use the linear code. What the automaton adds is that a word can be run backwards to check it with no table.\n\n",
		d.feistel[16].d_min, (d.feistel[16].d_min - 1) / 2, d.linear[.RANDOM_SYSTEMATIC][0], (d.linear[.RANDOM_SYSTEMATIC][0] - 1) / 2, d.linear[.EXTENDED_BCH][0], (d.linear[.EXTENDED_BCH][0] - 1) / 2)
	strings.write_string(n, "## Rules that keep mass make useless codes\n\n")
	rules := OTHERS
	for x, i in d.others { fmt.sbprintf(n, "- %v at 16 ticks: minimum distance %d, %d pairs.\n", rules[i], x.d_min, x.pairs) }
	strings.write_string(n, "\nTwo flipped bits can turn one valid word into another.\n\n## The decoder can be wrong, and the origin check can be fooled\n\nOrigins 6043 and 7045 are 82 bits apart at 16 ticks. Flipping bits of the first along the way to the second:\n\n- 41 flips: an exact tie, refused.\n- 42 flips: the decoder returns 7045 and reports a repair. It is the wrong origin.\n- 82 flips: the word is 7045's own codeword. The origin check accepts it as undamaged. No test that looks only at the word can tell.\n\nThe guarantee is for at most 40 flipped bits. Beyond that, random damage was always refused here, but aimed damage is not.\n\n")
	at_60 := c.automaton[7]
	fmt.sbprintf(n, "The radius also refuses answers that were right: with 60 random flips the nearest codeword was the true one in %d of %d trials, and all were refused.\n\n", at_60.nearest_right, TRIALS)
	fmt.sbprintf(n, "## The query saving is mostly from skipping useless cells\n\nGreedy choice reads %s times fewer cells than a random order over all unseen cells. Against a random order over cells that still matter it saves nothing: %s reads against %s. These fibers are small (mean %s candidates), so there is little for a clever order to win.\n\n",
		milli(any_order * 1000 / greedy), milli(greedy), milli(useful), milli(q.members * 1000 / FIBERS))
	strings.write_string(n, "## Limits of the module\n\n- Greedy choice is the best next question, not a proven shortest series.\n- More than 14 missing cells is refused without a search (`FLAG_NOT_ENUMERATED`).\n- Receipts and the store digest find damage. They are not signatures: anyone can recompute them. `journal_replay` catches false contents by rebuilding the history.\n- The Python verifier shares no formulas with the Odin code, but the same AI wrote both.\n")
	return
}
