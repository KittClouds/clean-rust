package eye_bus

import "core:fmt"
import "core:os"
import "core:strings"

append_cooperation_batch :: proc(builder: ^strings.Builder, case_id, batch_index: int, batch: ^Eye_Batch) {
	fmt.sbprintf(builder, "COOP\t%d\t%d\t%d\t", case_id, batch_index, batch.header.k)
	for i in 0 ..< int(batch.count) {
		if i > 0 { strings.write_byte(builder, ',') }
		fmt.sbprintf(builder, "%d:%.17g:%.17g", batch.items[i].candidate_id, batch.items[i].lower, batch.items[i].upper)
	}
	strings.write_byte(builder, '\n')
}

write_cooperation_candidate :: proc(output_path: string) -> (bool, int) {
	builder: strings.Builder
	strings.builder_init(&builder)
	defer strings.builder_destroy(&builder)
	fmt.sbprintf(&builder, "#E1COOPV1\tcases=128\tpositive=64\tnegative=64\n")
	summary: Prospective_Cooperation_Summary
	for case_id in 0 ..< 128 {
		a, b := prospective_cooperation_case(case_id)
		append_cooperation_batch(&builder, case_id, 0, &a)
		append_cooperation_batch(&builder, case_id, 1, &b)
		joint := cooperative_intersect(&a, &b)
		if joint.certified { summary.joint_accepts += 1 }
		summary.cases += 1
	}
	data := strings.to_string(builder)
	write_err := os.write_entire_file(output_path, data)
	return write_err == nil && summary.cases == 128 && summary.joint_accepts == 64, summary.joint_accepts
}
