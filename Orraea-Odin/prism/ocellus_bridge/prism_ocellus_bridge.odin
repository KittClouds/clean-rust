package prism_ocellus_bridge

// Compile-time #assert 64 B #align(64) & 13-offset parity vs frozen ocellus_abi_v2.
// Preserves slots 0..18 verbatim; additive PRISM sibling slots 19..22.

import abi "../../orraea-eyes/ocellus_abi_v2"
import pr "../src"

#assert(size_of(pr.Ocellus_Receipt) == size_of(abi.Ocellus_Receipt))
#assert(align_of(pr.Ocellus_Receipt) == align_of(abi.Ocellus_Receipt))
#assert(offset_of(pr.Ocellus_Receipt, subject_a) == offset_of(abi.Ocellus_Receipt, subject_a))
#assert(offset_of(pr.Ocellus_Receipt, subject_b) == offset_of(abi.Ocellus_Receipt, subject_b))
#assert(offset_of(pr.Ocellus_Receipt, bound_lo) == offset_of(abi.Ocellus_Receipt, bound_lo))
#assert(offset_of(pr.Ocellus_Receipt, bound_hi) == offset_of(abi.Ocellus_Receipt, bound_hi))
#assert(offset_of(pr.Ocellus_Receipt, available_epoch) == offset_of(abi.Ocellus_Receipt, available_epoch))
#assert(offset_of(pr.Ocellus_Receipt, origin_and_witness) == offset_of(abi.Ocellus_Receipt, origin_and_witness))
#assert(offset_of(pr.Ocellus_Receipt, probe_cost) == offset_of(abi.Ocellus_Receipt, probe_cost))
#assert(offset_of(pr.Ocellus_Receipt, consult_mask) == offset_of(abi.Ocellus_Receipt, consult_mask))
#assert(offset_of(pr.Ocellus_Receipt, ocellus) == offset_of(abi.Ocellus_Receipt, ocellus))
#assert(offset_of(pr.Ocellus_Receipt, belnap) == offset_of(abi.Ocellus_Receipt, belnap))
#assert(offset_of(pr.Ocellus_Receipt, identity) == offset_of(abi.Ocellus_Receipt, identity))
#assert(offset_of(pr.Ocellus_Receipt, gear) == offset_of(abi.Ocellus_Receipt, gear))
#assert(offset_of(pr.Ocellus_Receipt, flags) == offset_of(abi.Ocellus_Receipt, flags))

MAX_EXACT_F64_INT :: i64(1 << 53)

pr_receipt_to_abi_v2 :: proc "contextless" (src: pr.Ocellus_Receipt) -> (dst: abi.Ocellus_Receipt, ok: bool) {
	if src.bound_lo < -MAX_EXACT_F64_INT || src.bound_lo > MAX_EXACT_F64_INT { return abi.Ocellus_Receipt{}, false }
	if src.bound_hi < -MAX_EXACT_F64_INT || src.bound_hi > MAX_EXACT_F64_INT { return abi.Ocellus_Receipt{}, false }
	dst = abi.Ocellus_Receipt{
		subject_a          = src.subject_a,
		subject_b          = src.subject_b,
		bound_lo           = f64(src.bound_lo),
		bound_hi           = f64(src.bound_hi),
		available_epoch    = src.available_epoch,
		origin_and_witness = src.origin_and_witness,
		probe_cost         = src.probe_cost,
		consult_mask       = src.consult_mask,
		ocellus            = abi.Ocellus_Kind(src.ocellus),
		belnap             = abi.Belnap_Val(src.belnap),
		identity           = abi.Identity_Status(src.identity),
		gear               = src.gear,
		flags              = src.flags,
	}
	return dst, true
}
