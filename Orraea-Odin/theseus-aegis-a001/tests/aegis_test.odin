package aegis_tests

import "core:strings"
import "core:testing"
import th "../../theseus-a003/src"
import ae "../src"

rate :: proc(per_10000: int) -> u32 { return u32(per_10000 * 65536 / 10000) }

swap_once :: proc(text, old, new: string) -> string {
	s, ok := strings.replace(text, old, new, 1, context.temp_allocator)
	assert(ok)
	return s
}

@(test)
aegis_v4_assembles_under_96 :: proc(t: ^testing.T) {
	_, sz := th.assemble(ae.AEGIS)
	testing.expect(t, sz <= 4 * th.CODE, "AEGIS exceeds 96 instructions")
	testing.expect_value(t, sz, 94)
}

@(test)
aegis_v3_shortcut_bit_exact_all_harms :: proc(t: ^testing.T) {
	for h in th.Harm {
		for hands in ([2]int{1, 3}) {
			tr := th.Trial{
				setup = th.Setup{
					harm = h,
					side = 12,
					p = rate(300),
					wire = rate(300),
					dead = rate(300),
					spoiled = rate(1000),
					meteor_every = 8,
					meteor = 4,
					enemy = th.GREEDY if hands > 1 else th.CANCER,
					slip = 35 * 64 + 7,
					hands = hands,
					seed = 42 + u64(h) * 100 + u64(hands),
				},
				rule = ae.AEGIS,
				m = 2,
				n = 2,
				digits = 2,
				hold = 10,
				limit = 20,
			}
			fast := ae.run_trial_aegis(tr)
			defer delete(fast.answer)
			tr.slow = true
			slow := th.run_trial(tr)
			defer delete(slow.answer)
			testing.expectf(t, fast.digest == slow.digest, "harm=%v hands=%d fast=%016x slow=%016x", h, hands, fast.digest, slow.digest)
			testing.expectf(t, fast.wrong == slow.wrong && fast.turned == slow.turned,
				"harm=%v hands=%d counts differ", h, hands)
			if h != .Traitor do testing.expectf(t, fast.broken == slow.broken, "harm=%v hands=%d broken differ: fast=%d slow=%d", h, hands, fast.broken, slow.broken)
			testing.expect(t, fast.by_hand < slow.by_hand, "shortcut did not actually run")
		}
	}
}

@(test)
aegis_v3_calm_zero_astray :: proc(t: ^testing.T) {
	tr := th.Trial{
		setup = th.Setup{harm = .Noise, side = 16, seed = 16},
		rule = ae.AEGIS, m = 3, n = 10, digits = 6, hold = 30, limit = 150,
	}
	o := ae.run_trial_aegis(tr)
	defer delete(o.answer)
	testing.expect(t, o.right && o.first_wrong == 0, "calm machine failed")
	testing.expect_value(t, o.astray, 0)
	testing.expect_value(t, o.answer, "059049")
}

@(test)
aegis_v3_mutual_vs_no_hand_ablation :: proc(t: ^testing.T) {
	no_hand := swap_once(swap_once(ae.AEGIS, "put best j who", "put best j zero"), "put x j who", "put x j zero")
	tr := th.Trial{
		setup = th.Setup{harm = .Dark, side = 24, spoiled = rate(1000), seed = 8},
		rule = ae.AEGIS, m = 2, n = 2, digits = 1, hold = 60, limit = 180,
	}
	oh := ae.run_trial_aegis(tr)
	defer delete(oh.answer)
	tr.rule = no_hand
	onh := th.run_trial(tr)
	defer delete(onh.answer)
	testing.expect_value(t, oh.strikes, 271)
	testing.expect_value(t, oh.broken, 0)
	testing.expect_value(t, onh.strikes, 271)
	testing.expect_value(t, onh.broken, 271)
}

@(test)
aegis_v3_live_law_swap_fixation :: proc(t: ^testing.T) {
	other_words := swap_once(swap_once(ae.AEGIS, "x = r5", "x = r6"), "best = r6", "best = r5")
	// 10% -> converges completely to old wording; 90% -> converges completely to new wording
	tr10 := th.Trial{
		setup = th.Setup{harm = .Stranger, side = 24, spoiled = rate(1000), enemy = other_words, seed = 9},
		rule = ae.AEGIS, m = 2, n = 3, digits = 2, hold = 60, limit = 200,
	}
	o10 := th.run_trial(tr10)
	defer delete(o10.answer)
	testing.expect(t, o10.right && o10.answer == "08", "swap 10% wrong answer")
	testing.expect_value(t, o10.turned, 0)

	tr90 := tr10
	tr90.spoiled = rate(9000)
	o90 := th.run_trial(tr90)
	defer delete(o90.answer)
	testing.expect(t, o90.right && o90.answer == "08", "swap 90% wrong answer")
	testing.expect_value(t, o90.turned, o90.cells)

	// At 45% / 55%, immutable-by-vote DNA yields per-sheet stochastic voter fixation (every sheet pure, exact sum "08")
	tr45 := tr10
	tr45.spoiled = rate(4500)
	o45 := th.run_trial(tr45)
	defer delete(o45.answer)
	testing.expect(t, o45.right && o45.answer == "08", "swap 45% wrong answer")
	testing.expect_value(t, o45.turned % (24 * 24), 0) // every sheet fixed cleanly to one wording!
}
