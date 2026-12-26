package chrono_vault

import "core:testing"
import pal "../../palindromia/src"

@(test)
test_iron_vault_and_rewind_stages :: proc(t: ^testing.T) {
	// 1. Build caller-owned FEISTEL2X2 H=16 codebook (12,870 x 32 B = 411,840 B)
	book := make([]pal.Planes, pal.ORIGIN_COUNT)
	defer delete(book)
	testing.expect(t, pal.build_codebook(book, .FEISTEL2X2, 16), "build_codebook must succeed")

	// 2. Iron-Clad Vault: 0 silent miscorrections across ALL 8 flip levels + 32/32 forged swaps caught!
	rows, sw_caught, sw_tot := cv_run_iron_vault_stage(book)
	for r in rows {
		testing.expect_value(t, r.silent_wrong, u16(0))
	}
	// Up to radius=40 flips (rows 0..5), MUST heal 32/32 (100%)!
	for i in 0..<6 {
		testing.expect_value(t, rows[i].healed_auth_ok, rows[i].trials)
	}
	testing.expect_value(t, sw_caught, sw_tot)

	// 3. ANAMNESIS-KODI 5-qubit stabilizer code: 15/15 single faults repaired!
	_, c5 := cv_run_anamnesis_stage()
	testing.expect_value(t, c5.single_ok, u16(15))
	testing.expect_value(t, c5.double_tot, u16(90))
	testing.expect_value(t, c5.double_ok, u16(0))
}
