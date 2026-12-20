package main

import "core:fmt"
import "core:os"
import cbwa "../src"

main :: proc() {
	report := cbwa.redteam_run_fuzz(20261218, 256)
	fmt.printf("seed=%d cases=%d auth_checked=%d intervals=%d scope=%d quarantine=%d proposer=%d false_auth=%d false_orphan=%d interval_exclusions=%d scope_failures=%d quarantine_failures=%d proposer_auth=%d spoofed_sources=%d replay_failures=%d forged_outcomes=%d\n",
		report.seed,
		report.cases_requested,
		report.authorization_cases_checked,
		report.interval_cases_checked,
		report.unrelated_conflict_checks,
		report.quarantine_checks,
		report.proposer_packets_checked,
		report.false_auth_proven,
		report.false_orphaned,
		report.interval_exclusion,
		report.conflict_scope_failures,
		report.quarantine_failures,
		report.proposer_false_authority,
		report.spoofed_source_accepts,
		report.replay_failures,
		report.forged_outcome_accepts,
	)
	if !cbwa.redteam_report_passes(report) do os.exit(1)
}
