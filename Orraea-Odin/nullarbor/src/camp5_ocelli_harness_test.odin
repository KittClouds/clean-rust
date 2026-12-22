package nullarbor

import "core:mem"
import "core:testing"

@(test)
test_nb4a_seven_ocelli_abi_harness_and_mirages :: proc(t: ^testing.T) {
	rep := run_nb4a_seven_ocelli_harness()
	testing.expect(t, rep.abi_exact_64_offsets, "exact 64 B Ocellus_Receipt ABI & field offsets")
	testing.expect(t, rep.zero_external_deps, "zero external orraea-eyes imports")
	testing.expect_value(t, rep.valid_accepted_count, u32(7))
	testing.expect_value(t, rep.mirage_refused_count, u32(7))
	testing.expect_value(t, rep.mirage_statuses[int(Local_Ocellus_Kind.Folded_Motion)], Intake_Status.Refused_Fail_Closed)
	testing.expect_value(t, rep.mirage_statuses[int(Local_Ocellus_Kind.Horizon_Scale)], Intake_Status.Refused_Fail_Closed)
	testing.expect_value(t, rep.mirage_statuses[int(Local_Ocellus_Kind.Wavefront_Art)], Intake_Status.Refused_Fail_Closed)
	testing.expect_value(t, rep.mirage_statuses[int(Local_Ocellus_Kind.Blind_Scout)],   Intake_Status.Refused_Causal_Violation)
	testing.expect_value(t, rep.mirage_statuses[int(Local_Ocellus_Kind.Dialectic)],     Intake_Status.Refused_Missing_Witness)
	testing.expect_value(t, rep.mirage_statuses[int(Local_Ocellus_Kind.Fiber_Time)],    Intake_Status.Refused_Reserved_Flags)
	testing.expect_value(t, rep.mirage_statuses[int(Local_Ocellus_Kind.Physical_Page)], Intake_Status.Refused_Missing_Contract)
	testing.expect_value(t, rep.baffle_dropped_count, u32(1))
	testing.expect_value(t, rep.baffle_kept_count, u32(6))
	testing.expect(t, rep.outward_q16_widened, "Physical_Page outward Q.16 rounding [65536, 65537]")
	testing.expect(t, rep.belnap_contested_ok, "Belnap True|False == Contested")
	testing.expect_value(t, rep.perm_s256_mismatches, u32(0))

	// Zero warm allocations across 256 hot cycles
	ta: mem.Tracking_Allocator
	mem.tracking_allocator_init(&ta, context.allocator)
	defer mem.tracking_allocator_destroy(&ta)
	old_alloc := context.allocator
	context.allocator = mem.tracking_allocator(&ta)
	defer context.allocator = old_alloc

	before := ta.total_allocation_count
	for _ in 0..<256 {
		_ = run_nb4a_seven_ocelli_harness()
	}
	testing.expect_value(t, ta.total_allocation_count - before, i64(0))
}
