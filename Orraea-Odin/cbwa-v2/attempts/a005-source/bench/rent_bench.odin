package main

import "core:fmt"
import cbwa "../src"

main :: proc() {
	s := cbwa.run_t10_rent_regime(false)
	r := cbwa.run_t10_rent_regime(true)
	for rep in ([2]cbwa.Rent_Regime_Report{s, r}) {
		fmt.printf("=== %s ===\n", rep.regime_name)
		for a in rep.arms {
			fmt.printf("  arm=%v net=%d ledger=%d breakeven=%d evicted=%d readmitted=%d stale_active=%d useful_active=%d truth_mismatches=%d\n",
				a.arm, a.net_payoff, a.lifetime_ledger_net, a.breakeven_n, a.evicted_count, a.readmitted_count,
				a.stale_active_count, a.active_useful_count, a.truth_mismatches)
		}
	}
}
