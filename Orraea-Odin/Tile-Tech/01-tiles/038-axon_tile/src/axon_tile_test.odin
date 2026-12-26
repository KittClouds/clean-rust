package axon_tile

import "core:testing"

@(test)
test_axt_abi_and_suite :: proc(t: ^testing.T) {
	testing.expect(t, size_of(Axon_Event_64) == 64 && align_of(Axon_Event_64) == 64, "Axon_Event_64")
	testing.expect(t, size_of(Axon_Mother_64) == 64 && align_of(Axon_Mother_64) == 64, "Axon_Mother_64")
	testing.expect(t, size_of(Axon_State_64) == 64 && align_of(Axon_State_64) == 64, "Axon_State_64")
	testing.expect(t, size_of(Axon_Receipt_64) == 64 && align_of(Axon_Receipt_64) == 64, "Axon_Receipt_64")
	testing.expect(t, size_of(Axon_Window_16) == 16 && size_of(Axon_Lineage_16) == 16, "Window/Lineage 16B")

	_, r, st, _ := axt_run_suite(4096)
	testing.expect(t, r.xbar_delivered == 4096 && r.xbar_drops == 0, "xbar zero drops")
	testing.expect(t, r.wrap_accept_ok == 7, "RFC 1982 wrap")
	testing.expect(t, r.lin_cycle_dedup == 1 && r.lin_ambig_abstain == 1, "lineage checks")
	testing.expect(t, r.plastic_ops_ok == 7 && st.dormant_bw_bytes == 0, "plastic & dormant BW")
}

@(test)
test_axt_event_crc :: proc(t: ^testing.T) {
	ev := Axon_Event_64{seq = 9, epoch = 2, src_id = 1, dst_id = 5, op = .Data, payload = {42, -7}}
	axt_seal_event(&ev)
	testing.expect(t, axt_verify_event(&ev), "valid crc")
	ev.payload[0] = 43
	testing.expect(t, !axt_verify_event(&ev), "tampered crc must fail")
}
