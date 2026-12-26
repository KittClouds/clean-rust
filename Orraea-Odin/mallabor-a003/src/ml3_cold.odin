package mallabor_a003

// ============================================================================
// Child-process Cold-H (0x00020500) verification helper (ML3-G4).
// Reuses frozen uni/tile_w3_child directly (reopen_bytes=0, sha_checks=0, handles=0).
// Pure integer.
// ============================================================================

import "core:fmt"
import w3  "../../uni/tile_w3_child"
import ml  "../../mallabor/src"

ml3_cold_write_cmd :: proc(dir: string, horizon: u32) -> (ok: bool, msg: string) {
	mm := ml3_mother_from_ml(ml.ml_make_mother())
	cap := ml3_make_childhood_cap(0, 0x0F, 0x4D4C_0E54_0001)
	res := w3.w3_cold_write(dir, &mm, &cap, horizon)
	if !res.ok {
		return false, "COLD_WRITE_FAIL"
	}
	return true, fmt.tprintf("COLD_WRITE_OK H=%d abi=0x%08x inc_w=%d digest=%s",
		res.horizon, res.envelope_abi, res.incarnation_written, string(res.digest_hex[:]))
}

ml3_cold_verify_cmd :: proc(dir: string, horizon: u32) -> (ok: bool, msg: string) {
	mm := ml3_mother_from_ml(ml.ml_make_mother())
	cap := ml3_make_childhood_cap(0, 0x0F, 0x4D4C_0E54_0001)
	res := w3.w3_cold_verify(dir, &mm, &cap, horizon)
	if !res.ok {
		return false, "COLD_VERIFY_FAIL"
	}
	return true, fmt.tprintf("COLD_VERIFY_OK H=%d abi=0x%08x inc_r=%d reopen_bytes=%d sha_checks=%d handles=%d digest=%s",
		res.horizon, res.envelope_abi, res.incarnation_reopened, res.reopen_payload_bytes,
		res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
}

ml3_cold_tamper_cmd :: proc(dir: string, horizon: u32) -> (caught: bool, msg: string) {
	mm := ml3_mother_from_ml(ml.ml_make_mother())
	cap := ml3_make_childhood_cap(0, 0x0F, 0x4D4C_0E54_0001)
	cap.lineage_tag ~= 0xDEAD_BEEF
	res := w3.w3_cold_verify(dir, &mm, &cap, horizon)
	if res.capsule_ok {
		return false, "COLD_TAMPER_MISSED"
	}
	return true, fmt.tprintf("COLD_TAMPER_CAUGHT H=%d capsule_ok=false", res.horizon)
}
