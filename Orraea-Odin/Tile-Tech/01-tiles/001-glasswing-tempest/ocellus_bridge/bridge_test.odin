package gw_ocellus_bridge

import "core:testing"
import abi "../../orraea-eyes/ocellus_abi_v2"
import gw "../src"

@(test)
test_glasswing_ocellus_abi_v2_bridge :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(gw.Ocellus_Receipt), 64)
	testing.expect_value(t, size_of(abi.Ocellus_Receipt), 64)
	testing.expect_value(t, u8(gw.Ocellus_Kind.Quantum_Mind), u8(abi.Ocellus_Kind.Quantum_Mind))
	testing.expect_value(t, u8(gw.Ocellus_Kind.Glasswing_Moment), u8(11))
	testing.expect_value(t, u8(gw.Ocellus_Kind.Glasswing_Shortlist), u8(12))
	testing.expect_value(t, u8(gw.Ocellus_Kind.Glasswing_Shelter), u8(13))
	testing.expect_value(t, u8(gw.Ocellus_Kind.Glasswing_Meta), u8(14))

	causal := gw.Causal_Stamp{source_epoch = 4, available_epoch = 5, origin_root = 0x4757}
	r, ok := gw.gw_ocellus_emit_discovery(0x101, 10000, 10000, causal, 0xCAFE, 276, 0x3FF, true)
	testing.expect(t, ok)
	w, wok := gw_receipt_to_abi_v2(r)
	testing.expect(t, wok)
	testing.expect_value(t, w.bound_lo, f64(10000))
	testing.expect_value(t, w.bound_hi, f64(10000))
	testing.expect_value(t, w.probe_cost, u32(276))
	testing.expect_value(t, w.available_epoch, u64(5))
	testing.expect_value(t, u8(w.ocellus), u8(11))
	testing.expect_value(t, w.belnap, abi.Belnap_Val.True)
	testing.expect_value(t, w.identity, abi.Identity_Status.Confirmed_Distinct)

	// Rejects values outside exact IEEE-754 integer range [-2^53, 2^53].
	big := r
	big.bound_hi = MAX_EXACT_F64_INT + 1
	_, bok := gw_receipt_to_abi_v2(big)
	testing.expect(t, !bok)
}
