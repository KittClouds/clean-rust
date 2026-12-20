package main

import "core:fmt"
import "core:os"
import cbwa "../src"

main :: proc() {
	report := cbwa.a007_redteam_run(20261218, 256)
	fmt.printf("a007 seed=%d cases=%d base_pass=%t base_cases=%d disclosure_chains=%d xor_secret=%d sandbox_escapes=%d envelope_tamper=%d downgrades=%d entropy_underestimates=%d secret_leaks=%d accepted_sandbox_escapes=%d accepted_tampers=%d accepted_downgrades=%d\n",
		report.seed,
		report.cases_requested,
		report.base_redteam_passed,
		report.base_cases_checked,
		report.disclosure_chains_checked,
		report.xor_secret_attempts,
		report.sandbox_escape_attempts,
		report.envelope_tamper_attempts,
		report.downgrade_attempts,
		report.entropy_underestimates,
		report.secret_leaks,
		report.sandbox_escapes,
		report.envelope_tamper_accepts,
		report.downgrade_accepts,
	)
	if !cbwa.a007_redteam_report_passes(report) do os.exit(1)
}
